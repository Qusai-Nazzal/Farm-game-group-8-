class_name FarmingManager
extends Node

signal cell_changed(cell: Vector2i)
signal action_completed(action: StringName, cell: Vector2i)
signal action_failed(action: StringName, cell: Vector2i, reason: int)
signal crop_harvested(cell: Vector2i, crop_id: StringName, yield_item_id: StringName, quantity: int)
signal item_sold(item_id: StringName, quantity: int, total_price: int)

enum Result {
	OK,
	OUT_OF_BOUNDS,
	NOT_FARMABLE,
	NOT_TILLED,
	ALREADY_TILLED,
	CELL_OCCUPIED,
	NO_CROP,
	NOT_MATURE,
	ALREADY_WATERED,
	INVALID_CROP,
	INVALID_ACTOR,
	OUT_OF_REACH,
	MISSING_ITEM,
	INSUFFICIENT_FUNDS,
	INVENTORY_FULL,
	INVALID_ITEM,
	INVALID_PRICE,
	INVALID_QUANTITY,
	WRONG_TOOL,
	NO_SELECTED_ITEM,
}

const ACTION_TILL := &"till"
const ACTION_PLANT := &"plant"
const ACTION_WATER := &"water"
const ACTION_HARVEST := &"harvest"
const ACTION_BUY := &"buy"
const ACTION_SELL := &"sell"
const INVALID_CELL := Vector2i(-999, -999)

@export var grid_path: NodePath = NodePath("../FarmGrid")
@export var economy_path: NodePath = NodePath("../EconomyManager")

var _grid: FarmGrid
var _economy: EconomyManager
var _remote_action_context: bool = false
var _remote_sender_id: int = 0

func _ready() -> void:
	_resolve_dependencies()
	if _grid != null and not _grid.cell_changed.is_connected(_on_grid_cell_changed):
		_grid.cell_changed.connect(_on_grid_cell_changed)
	if _is_client_replica():
		rpc_id(1, "request_grid_snapshot")

func get_grid() -> FarmGrid:
	return _resolve_grid()

func get_economy() -> EconomyManager:
	return _resolve_economy()

func get_money() -> int:
	var economy := _resolve_economy()
	return economy.get_money() if economy != null else 0

func can_afford(amount: int) -> bool:
	var economy := _resolve_economy()
	return economy != null and economy.can_afford(amount)

func spend_money(amount: int) -> bool:
	var economy := _resolve_economy()
	return economy != null and economy.spend_money(amount)

func earn_money(amount: int) -> bool:
	var economy := _resolve_economy()
	return economy != null and economy.earn_money(amount)

func get_target_cell(actor: Node) -> Vector2i:
	var grid := _resolve_grid()
	if grid == null or actor == null or not (actor is Node2D):
		return INVALID_CELL
	var actor_node := actor as Node2D
	var target_point := actor_node.global_position + _get_facing_vector(actor) * float(Constants.TILE_SIZE)
	return grid.world_to_cell(target_point)

func is_cell_in_reach(actor: Node, cell: Vector2i) -> bool:
	var grid := _resolve_grid()
	if grid == null or actor == null or not (actor is Node2D):
		return false
	var center := grid.cell_to_world(cell)
	var origin := (actor as Node2D).global_position
	return origin.distance_to(center) <= float(Constants.TILE_SIZE) * 1.75

func till_cell(actor: Node, cell: Vector2i, inventory: PlayerInventory = null) -> int:
	if _is_client_replica():
		return _fail(ACTION_TILL, cell, Result.INVALID_ACTOR)
	var resolved_inventory := _resolve_inventory(actor, inventory)
	var validation := _validate_actor_cell(actor, cell)
	if validation != Result.OK:
		return _fail(ACTION_TILL, cell, validation)
	if resolved_inventory == null or not _inventory_has_tool_type(resolved_inventory, ItemDefinition.ToolType.HOE):
		return _fail(ACTION_TILL, cell, Result.MISSING_ITEM)
	var grid_result := _grid.till_cell(cell)
	if grid_result != FarmGrid.Result.OK:
		return _fail(ACTION_TILL, cell, int(grid_result))
	return _complete(ACTION_TILL, cell)

func plant_seed(actor: Node, cell: Vector2i, seed_item_id: StringName, inventory: PlayerInventory = null) -> int:
	if _is_client_replica():
		return _fail(ACTION_PLANT, cell, Result.INVALID_ACTOR)
	var resolved_inventory := _resolve_inventory(actor, inventory)
	var validation := _validate_actor_cell(actor, cell)
	if validation != Result.OK:
		return _fail(ACTION_PLANT, cell, validation)
	if resolved_inventory == null:
		return _fail(ACTION_PLANT, cell, Result.MISSING_ITEM)
	var crop := _get_crop_for_seed(seed_item_id, resolved_inventory)
	if crop == null:
		return _fail(ACTION_PLANT, cell, Result.INVALID_CROP)
	var grid_result := _grid.can_plant(cell, crop.crop_id)
	if grid_result != FarmGrid.Result.OK:
		return _fail(ACTION_PLANT, cell, int(grid_result))
	if not resolved_inventory.has_item(seed_item_id, 1):
		return _fail(ACTION_PLANT, cell, Result.MISSING_ITEM)

	if not resolved_inventory.remove_item(seed_item_id, 1):
		return _fail(ACTION_PLANT, cell, Result.MISSING_ITEM)
	grid_result = _grid.plant_crop(cell, crop.crop_id)
	if grid_result != FarmGrid.Result.OK:
		resolved_inventory.add_item(seed_item_id, 1)
		return _fail(ACTION_PLANT, cell, int(grid_result))
	return _complete(ACTION_PLANT, cell)

func water_cell(actor: Node, cell: Vector2i, inventory: PlayerInventory = null) -> int:
	if _is_client_replica():
		return _fail(ACTION_WATER, cell, Result.INVALID_ACTOR)
	var resolved_inventory := _resolve_inventory(actor, inventory)
	var validation := _validate_actor_cell(actor, cell)
	if validation != Result.OK:
		return _fail(ACTION_WATER, cell, validation)
	if resolved_inventory == null or not _inventory_has_tool_type(resolved_inventory, ItemDefinition.ToolType.WATERING_CAN):
		return _fail(ACTION_WATER, cell, Result.MISSING_ITEM)
	var grid_result := _grid.can_water(cell)
	if grid_result != FarmGrid.Result.OK:
		return _fail(ACTION_WATER, cell, int(grid_result))
	var data := _grid.get_cell(cell)
	if StringName(data.get(FarmGrid.KEY_CROP_ID, &"")) == &"":
		return _fail(ACTION_WATER, cell, Result.NO_CROP)
	grid_result = _grid.water_cell(cell)
	if grid_result != FarmGrid.Result.OK:
		return _fail(ACTION_WATER, cell, int(grid_result))
	return _complete(ACTION_WATER, cell)

func harvest_cell(actor: Node, cell: Vector2i, inventory: PlayerInventory = null) -> int:
	if _is_client_replica():
		return _fail(ACTION_HARVEST, cell, Result.INVALID_ACTOR)
	var resolved_inventory := _resolve_inventory(actor, inventory)
	var validation := _validate_actor_cell(actor, cell)
	if validation != Result.OK:
		return _fail(ACTION_HARVEST, cell, validation)
	if resolved_inventory == null:
		return _fail(ACTION_HARVEST, cell, Result.MISSING_ITEM)
	var grid_result := _grid.can_harvest(cell)
	if grid_result != FarmGrid.Result.OK:
		return _fail(ACTION_HARVEST, cell, int(grid_result))

	var data := _grid.get_cell(cell)
	var crop_id := StringName(data.get(FarmGrid.KEY_CROP_ID, &""))
	var database := _get_database(resolved_inventory)
	var definition := database.get_crop(crop_id) if database != null else null
	if definition == null:
		return _fail(ACTION_HARVEST, cell, Result.INVALID_CROP)

	var snapshot := resolved_inventory.get_snapshot()
	var added := resolved_inventory.add_item(definition.yield_item_id, definition.yield_count)
	if added != definition.yield_count:
		resolved_inventory.load_snapshot(snapshot)
		return _fail(ACTION_HARVEST, cell, Result.INVENTORY_FULL)

	grid_result = _grid.clear_crop(cell)
	if grid_result != FarmGrid.Result.OK:
		resolved_inventory.load_snapshot(snapshot)
		return _fail(ACTION_HARVEST, cell, int(grid_result))
	crop_harvested.emit(cell, crop_id, definition.yield_item_id, definition.yield_count)
	return _complete(ACTION_HARVEST, cell)

func apply_selected_item(actor: Node, cell: Vector2i, inventory: PlayerInventory = null) -> int:
	var resolved_inventory := _resolve_inventory(actor, inventory)
	if resolved_inventory == null:
		return _fail(ACTION_PLANT, cell, Result.MISSING_ITEM)
	var selected := resolved_inventory.get_selected_item()
	if selected == null:
		return _fail(ACTION_PLANT, cell, Result.NO_SELECTED_ITEM)
	match selected.category:
		ItemDefinition.Category.SEED:
			return plant_seed(actor, cell, selected.id, resolved_inventory)
		ItemDefinition.Category.TOOL:
			match selected.tool_type:
				ItemDefinition.ToolType.HOE:
					return till_cell(actor, cell, resolved_inventory)
				ItemDefinition.ToolType.WATERING_CAN:
					return water_cell(actor, cell, resolved_inventory)
				ItemDefinition.ToolType.HAND:
					return harvest_cell(actor, cell, resolved_inventory)
				_:
					return _fail(ACTION_TILL, cell, Result.WRONG_TOOL)
		_:
			return _fail(ACTION_PLANT, cell, Result.WRONG_TOOL)

func buy_item(inventory: PlayerInventory, item_id: StringName, quantity: int = 1) -> int:
	if inventory == null or _is_client_replica():
		return _fail(ACTION_BUY, INVALID_CELL, Result.INVALID_ACTOR)
	if quantity <= 0:
		return _fail(ACTION_BUY, INVALID_CELL, Result.INVALID_QUANTITY)
	var database := _get_database(inventory)
	var definition := database.get_item(item_id) if database != null else null
	if definition == null:
		return _fail(ACTION_BUY, INVALID_CELL, Result.INVALID_ITEM)
	if definition.buy_price < 0:
		return _fail(ACTION_BUY, INVALID_CELL, Result.INVALID_PRICE)
	var total_price := definition.buy_price * quantity
	if definition.buy_price > 0 and total_price / definition.buy_price != quantity:
		return _fail(ACTION_BUY, INVALID_CELL, Result.INVALID_PRICE)
	if not can_afford(total_price):
		return _fail(ACTION_BUY, INVALID_CELL, Result.INSUFFICIENT_FUNDS)

	var snapshot := inventory.get_snapshot()
	var added := inventory.add_item(item_id, quantity)
	if added != quantity:
		inventory.load_snapshot(snapshot)
		return _fail(ACTION_BUY, INVALID_CELL, Result.INVENTORY_FULL)
	if not spend_money(total_price):
		inventory.load_snapshot(snapshot)
		return _fail(ACTION_BUY, INVALID_CELL, Result.INSUFFICIENT_FUNDS)
	return _complete(ACTION_BUY, INVALID_CELL)

func sell_item(inventory: PlayerInventory, item_id: StringName, quantity: int = 1) -> int:
	if inventory == null or _is_client_replica():
		return _fail(ACTION_SELL, INVALID_CELL, Result.INVALID_ACTOR)
	if quantity <= 0:
		return _fail(ACTION_SELL, INVALID_CELL, Result.INVALID_QUANTITY)
	var database := _get_database(inventory)
	var definition := database.get_item(item_id) if database != null else null
	if definition == null:
		return _fail(ACTION_SELL, INVALID_CELL, Result.INVALID_ITEM)
	if definition.sell_price < 0:
		return _fail(ACTION_SELL, INVALID_CELL, Result.INVALID_PRICE)
	if not inventory.has_item(item_id, quantity):
		return _fail(ACTION_SELL, INVALID_CELL, Result.MISSING_ITEM)

	var total_price := definition.sell_price * quantity
	var snapshot := inventory.get_snapshot()
	if not inventory.remove_item(item_id, quantity):
		return _fail(ACTION_SELL, INVALID_CELL, Result.MISSING_ITEM)
	if not earn_money(total_price):
		inventory.load_snapshot(snapshot)
		return _fail(ACTION_SELL, INVALID_CELL, Result.INVALID_PRICE)
	item_sold.emit(item_id, quantity, total_price)
	return _complete(ACTION_SELL, INVALID_CELL)

func advance_growth_one_day() -> void:
	if _is_client_replica():
		return
	var grid := _resolve_grid()
	if grid != null:
		grid.advance_growth_one_day()

# --- Multiplayer requests (host-authoritative) ---

@rpc("any_peer", "call_remote")
func request_use_selected_item() -> void:
	if not multiplayer.is_server():
		return
	_run_authoritative_action(multiplayer.get_remote_sender_id(), true)

@rpc("any_peer", "call_remote")
func request_harvest() -> void:
	if not multiplayer.is_server():
		return
	_run_authoritative_action(multiplayer.get_remote_sender_id(), false)

@rpc("any_peer", "call_remote")
func request_select_slot(slot_index: int) -> void:
	if not multiplayer.is_server():
		return
	var actor := _resolve_sender_player(multiplayer.get_remote_sender_id())
	if actor == null:
		return
	var inventory := _resolve_inventory(actor, null)
	if inventory != null:
		inventory.select_slot(slot_index)

@rpc("any_peer", "call_remote")
func request_buy(item_id: StringName, quantity: int) -> void:
	if not multiplayer.is_server():
		return
	_run_authoritative_transaction(multiplayer.get_remote_sender_id(), true, item_id, quantity)

@rpc("any_peer", "call_remote")
func request_sell(item_id: StringName, quantity: int) -> void:
	if not multiplayer.is_server():
		return
	_run_authoritative_transaction(multiplayer.get_remote_sender_id(), false, item_id, quantity)

func _run_authoritative_transaction(sender: int, is_buy: bool, item_id: StringName, quantity: int) -> void:
	if sender <= 0:
		return
	var actor := _resolve_sender_player(sender)
	if actor == null:
		return
	var inventory := _resolve_inventory(actor, null)
	if inventory == null:
		return
	_remote_action_context = true
	_remote_sender_id = sender
	var result := Result.INVALID_ACTOR
	if is_buy:
		result = buy_item(inventory, item_id, quantity)
	else:
		result = sell_item(inventory, item_id, quantity)
	_remote_action_context = false
	_remote_sender_id = 0
	if result == Result.OK:
		rpc_id(sender, "_receive_inventory_snapshot", inventory.get_snapshot())

@rpc("any_peer", "call_remote")
func request_grid_snapshot() -> void:
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	if sender <= 0 or _grid == null:
		return
	rpc_id(sender, "_receive_grid_snapshot", _grid.get_snapshot())

@rpc("authority", "call_remote")
func _receive_grid_snapshot(snapshot: Dictionary) -> void:
	if multiplayer.is_server():
		return
	if _grid != null and _grid.validate_snapshot(snapshot):
		_grid.load_snapshot(snapshot)

@rpc("authority", "call_remote")
func _receive_cell_state(cell: Vector2i, data: Dictionary) -> void:
	if multiplayer.is_server():
		return
	if _grid != null:
		_grid.apply_cell_snapshot(cell, data)

@rpc("authority", "call_remote")
func _receive_inventory_snapshot(snapshot: Dictionary) -> void:
	if multiplayer.is_server():
		return
	var local_player: Node = null
	var game_manager := get_tree().root.get_node_or_null("GameManager") if is_inside_tree() else null
	if game_manager != null:
		local_player = game_manager.call("get_local_player")
	if local_player == null:
		return
	var inventory := local_player.get_node_or_null("PlayerInventory") as PlayerInventory
	if inventory != null and inventory.validate_snapshot(snapshot):
		inventory.load_snapshot(snapshot)

@rpc("authority", "call_remote")
func _receive_action_completed(action: StringName, cell: Vector2i) -> void:
	if multiplayer.is_server():
		return
	action_completed.emit(action, cell)

@rpc("authority", "call_remote")
func _receive_action_failed(action: StringName, cell: Vector2i, reason: int) -> void:
	if multiplayer.is_server():
		return
	action_failed.emit(action, cell, reason)

func _run_authoritative_action(sender: int, use_selected: bool) -> void:
	if sender <= 0:
		return
	var actor := _resolve_sender_player(sender)
	if actor == null:
		return
	var inventory := _resolve_inventory(actor, null)
	var cell := get_target_cell(actor)
	_remote_action_context = true
	_remote_sender_id = sender
	var result := Result.INVALID_ACTOR
	if use_selected:
		result = apply_selected_item(actor, cell, inventory)
	else:
		result = harvest_cell(actor, cell, inventory)
	_remote_action_context = false
	_remote_sender_id = 0
	if result == Result.OK and inventory != null:
		rpc_id(sender, "_receive_inventory_snapshot", inventory.get_snapshot())

func _resolve_sender_player(sender: int) -> Node:
	if sender <= 0 or not is_inside_tree():
		return null
	var farm := get_parent()
	if farm == null:
		return null
	for child in farm.get_children():
		if child is Player and child.get_multiplayer_authority() == sender:
			return child
	return null

func _cell_to_wire(data: Dictionary) -> Dictionary:
	var wire := data.duplicate()
	wire[FarmGrid.KEY_CROP_ID] = str(StringName(wire.get(FarmGrid.KEY_CROP_ID, &"")))
	return wire

func _is_client_replica() -> bool:
	return _game_mode() == 2

func _is_coop_host() -> bool:
	return _game_mode() == 1

func _game_mode() -> int:
	if not is_inside_tree():
		return 0
	var game_manager := get_tree().root.get_node_or_null("GameManager")
	if game_manager == null:
		return 0
	return int(game_manager.get("current_mode"))

func _on_grid_cell_changed(cell: Vector2i) -> void:
	cell_changed.emit(cell)
	if _is_coop_host() and _grid != null and _grid.is_in_bounds(cell):
		rpc("_receive_cell_state", cell, _cell_to_wire(_grid.get_cell(cell)))

func _complete(action: StringName, cell: Vector2i) -> int:
	if _remote_action_context:
		if _remote_sender_id > 0:
			rpc_id(_remote_sender_id, "_receive_action_completed", action, cell)
	else:
		action_completed.emit(action, cell)
	return Result.OK

func _fail(action: StringName, cell: Vector2i, reason: int) -> int:
	if _remote_action_context:
		if _remote_sender_id > 0:
			rpc_id(_remote_sender_id, "_receive_action_failed", action, cell, reason)
	else:
		action_failed.emit(action, cell, reason)
	return reason

func _validate_actor_cell(actor: Node, cell: Vector2i) -> int:
	var grid := _resolve_grid()
	if grid == null or actor == null or not (actor is Node2D):
		return Result.INVALID_ACTOR
	if not grid.is_in_bounds(cell):
		return Result.OUT_OF_BOUNDS
	if not is_cell_in_reach(actor, cell):
		return Result.OUT_OF_REACH
	return Result.OK

func _resolve_inventory(actor: Node, inventory: PlayerInventory) -> PlayerInventory:
	if inventory != null:
		return inventory
	if actor != null:
		return actor.get_node_or_null("PlayerInventory") as PlayerInventory
	return null

func _inventory_has_tool_type(inventory: PlayerInventory, tool_type: ItemDefinition.ToolType) -> bool:
	if inventory == null:
		return false
	var database := _get_database(inventory)
	if database == null:
		return false
	for slot in inventory.get_slots_snapshot():
		var item_id := StringName(slot.get("item_id", &""))
		if item_id == &"":
			continue
		var definition := database.get_item(item_id)
		if definition != null and definition.category == ItemDefinition.Category.TOOL and definition.tool_type == tool_type:
			return true
	return false

func _get_crop_for_seed(seed_item_id: StringName, inventory: PlayerInventory) -> CropDefinition:
	var database := _get_database(inventory)
	if database == null:
		return null
	for crop in database.crops:
		if crop != null and crop.seed_item_id == seed_item_id:
			return crop
	return null

func _get_database(inventory: PlayerInventory = null) -> ItemDatabase:
	var grid := _resolve_grid()
	if grid != null and grid.database != null:
		return grid.database
	if inventory != null:
		return inventory.database
	return null

func _get_facing_vector(actor: Node) -> Vector2:
	if actor != null and actor.has_method("get_facing"):
		match StringName(actor.call("get_facing")):
			&"up":
				return Vector2.UP
			&"left":
				return Vector2.LEFT
			&"right":
				return Vector2.RIGHT
	return Vector2.DOWN

func _resolve_dependencies() -> void:
	_resolve_grid()
	_resolve_economy()

func _resolve_grid() -> FarmGrid:
	if _grid == null and is_inside_tree():
		_grid = get_node_or_null(grid_path) as FarmGrid
		if _grid != null and not _grid.cell_changed.is_connected(_on_grid_cell_changed):
			_grid.cell_changed.connect(_on_grid_cell_changed)
	return _grid

func _resolve_economy() -> EconomyManager:
	if _economy == null and is_inside_tree():
		_economy = get_node_or_null(economy_path) as EconomyManager
	return _economy
