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
	EXHAUSTED,
	FULL,
}

const ACTION_TILL := &"till"
const ACTION_PLANT := &"plant"
const ACTION_WATER := &"water"
const ACTION_HARVEST := &"harvest"
const ACTION_BUY := &"buy"
const ACTION_SELL := &"sell"
const ACTION_EAT := &"eat"
const ACTION_FERTILIZE := &"fertilize"
const INVALID_CELL := Vector2i(-999, -999)
const SYNC_VERSION := 1
const SYNC_TIMEOUT_SECONDS := 10.0
const HOST_SYNC_TIMEOUT_SECONDS := 15.0

@export var grid_path: NodePath = NodePath("../FarmGrid")
@export var economy_path: NodePath = NodePath("../EconomyManager")

var _grid: FarmGrid
var _economy: EconomyManager
var _remote_action_context: bool = false
var _remote_sender_id: int = 0
var _syncing_peers: Dictionary = {}
var _ready_peers: Dictionary = {}
var _sync_timers: Dictionary = {}
## Snapshot of a disconnected client's inventory/player state, kept so a
## rejoining peer (new peer id) resumes with its previous belongings
## instead of a fresh starting inventory. Single client slot
## (MAX_PLAYERS is 2); consumed by the next initial sync.
var _disconnected_client_state: Dictionary = {}
var _sync_timeout_timer: Timer
var _sync_retry_timer: Timer

func _ready() -> void:
	_resolve_dependencies()
	if _grid != null and not _grid.cell_changed.is_connected(_on_grid_cell_changed):
		_grid.cell_changed.connect(_on_grid_cell_changed)
	if multiplayer.is_server() and not multiplayer.peer_disconnected.is_connected(_on_peer_disconnected_cleanup):
		multiplayer.peer_disconnected.connect(_on_peer_disconnected_cleanup)
	if _is_client_replica():
		_show_sync_feedback("Syncing with host...")
		# Send the sync request deferred, after _ready propagation has
		# finished (PlayerSpawner sibling included). Sending it from
		# _ready flushes buffered packets mid-propagation, before the
		# spawner is registered, and their spawns are dropped.
		call_deferred("_begin_client_sync")

func _begin_client_sync() -> void:
	if multiplayer.is_server():
		return
	var game_manager := _game_manager_node()
	if game_manager == null or bool(game_manager.get("session_ready")):
		return
	_resume_multiplayer_poll()
	rpc_id(1, "request_initial_sync")
	if _sync_timeout_timer == null:
		_sync_timeout_timer = Timer.new()
		_sync_timeout_timer.one_shot = true
		_sync_timeout_timer.timeout.connect(_on_sync_timeout)
		add_child(_sync_timeout_timer)
		_sync_timeout_timer.start(SYNC_TIMEOUT_SECONDS)
	# Retrying covers a request that reaches the host before its
	# own Farm scene/FarmingManager exists (host still loading);
	# the host ignores duplicates while a sync is in flight.
	if _sync_retry_timer == null:
		_sync_retry_timer = Timer.new()
		_sync_retry_timer.wait_time = 0.75
		_sync_retry_timer.timeout.connect(_on_sync_retry_tick)
		add_child(_sync_retry_timer)
		_sync_retry_timer.start()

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

## Read-only prompt query for UI: true when harvest_cell would pass its
## actor/cell/reach and crop-maturity validation for this actor's target.
## Performs no mutation; inventory-full is intentionally not predicted.
func can_harvest_at_target(actor: Node) -> bool:
	if actor == null or not (actor is Node2D):
		return false
	var resolved_inventory := _resolve_inventory(actor, null)
	if resolved_inventory == null:
		return false
	var cell := get_target_cell(actor)
	if cell == INVALID_CELL:
		return false
	if _validate_actor_cell(actor, cell) != Result.OK:
		return false
	var grid := _resolve_grid()
	return grid != null and grid.can_harvest(cell) == FarmGrid.Result.OK

func _has_energy(actor: Node, amount: int) -> bool:
	if actor == null:
		return false
	var current = actor.get("energy")
	if current == null:
		return true
	return int(current) >= amount

func _spend_energy(actor: Node, amount: int) -> void:
	if actor == null:
		return
	var current = actor.get("energy")
	if current == null:
		return
	actor.set("energy", maxi(0, int(current) - amount))

## Eating is routed through apply_selected_item like other tool uses:
## authoritative on the host, snapshot-rollback atomic, targeted
## inventory confirmation via the existing snapshot RPCs.
func _eat(actor: Node, cell: Vector2i, inventory: PlayerInventory, definition: ItemDefinition) -> int:
	if _is_client_replica() or not (actor is Player):
		return _fail(ACTION_EAT, cell, Result.INVALID_ACTOR)
	if int(actor.get("energy")) >= Player.MAX_ENERGY:
		return _fail(ACTION_EAT, cell, Result.FULL)
	if not inventory.has_item(definition.id, 1):
		return _fail(ACTION_EAT, cell, Result.MISSING_ITEM)
	var snapshot := inventory.get_snapshot()
	if not inventory.remove_item(definition.id, 1):
		inventory.load_snapshot(snapshot)
		return _fail(ACTION_EAT, cell, Result.MISSING_ITEM)
	actor.set("energy", mini(Player.MAX_ENERGY, int(actor.get("energy")) + definition.energy_restore))
	return _complete(ACTION_EAT, cell)

func till_cell(actor: Node, cell: Vector2i, inventory: PlayerInventory = null) -> int:
	if _is_client_replica():
		return _fail(ACTION_TILL, cell, Result.INVALID_ACTOR)
	var resolved_inventory := _resolve_inventory(actor, inventory)
	var validation := _validate_actor_cell(actor, cell)
	if validation != Result.OK:
		return _fail(ACTION_TILL, cell, validation)
	if resolved_inventory == null or not _inventory_has_tool_type(resolved_inventory, ItemDefinition.ToolType.HOE):
		return _fail(ACTION_TILL, cell, Result.MISSING_ITEM)
	if not _has_energy(actor, 2):
		return _fail(ACTION_TILL, cell, Result.EXHAUSTED)
	var grid_result := _grid.till_cell(cell)
	if grid_result != FarmGrid.Result.OK:
		return _fail(ACTION_TILL, cell, int(grid_result))
	_spend_energy(actor, 2)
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
	# F6 seasonal eligibility: out-of-season planting is refused (existing
	# growing crops are never destroyed; they merely cap at Silver).
	var plant_season := _current_season()
	if plant_season >= 0 and not crop.is_in_season(plant_season):
		return _fail(ACTION_PLANT, cell, Result.INVALID_CROP)
	var grid_result := _grid.can_plant(cell, crop.crop_id)
	if grid_result != FarmGrid.Result.OK:
		return _fail(ACTION_PLANT, cell, int(grid_result))
	if not resolved_inventory.has_item(seed_item_id, 1):
		return _fail(ACTION_PLANT, cell, Result.MISSING_ITEM)
	if not _has_energy(actor, 1):
		return _fail(ACTION_PLANT, cell, Result.EXHAUSTED)

	if not resolved_inventory.remove_item(seed_item_id, 1):
		return _fail(ACTION_PLANT, cell, Result.MISSING_ITEM)
	grid_result = _grid.plant_crop(cell, crop.crop_id)
	if grid_result != FarmGrid.Result.OK:
		resolved_inventory.add_item(seed_item_id, 1)
		return _fail(ACTION_PLANT, cell, int(grid_result))
	_spend_energy(actor, 1)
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
	if not _has_energy(actor, 1):
		return _fail(ACTION_WATER, cell, Result.EXHAUSTED)
	grid_result = _grid.water_cell(cell)
	if grid_result != FarmGrid.Result.OK:
		return _fail(ACTION_WATER, cell, int(grid_result))
	_spend_energy(actor, 1)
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

	if not _has_energy(actor, 1):
		return _fail(ACTION_HARVEST, cell, Result.EXHAUSTED)
	# Quality yield mapping (F4): Silver/Gold variants when registered.
	var yield_id: StringName = definition.yield_item_id
	var quality_tier: int = int(data.get(FarmGrid.KEY_QUALITY, 0))
	if quality_tier >= 2 and database != null and database.get_item(StringName(str(definition.yield_item_id) + "_gold")) != null:
		yield_id = StringName(str(definition.yield_item_id) + "_gold")
	elif quality_tier == 1 and database != null and database.get_item(StringName(str(definition.yield_item_id) + "_silver")) != null:
		yield_id = StringName(str(definition.yield_item_id) + "_silver")
	var snapshot := resolved_inventory.get_snapshot()
	var added := resolved_inventory.add_item(yield_id, definition.yield_count)
	if added != definition.yield_count:
		resolved_inventory.load_snapshot(snapshot)
		return _fail(ACTION_HARVEST, cell, Result.INVENTORY_FULL)

	if definition.regrows:
		# Regrowth stage = mature_stage - regrow_days (clamped >= 0), so
		# exactly regrow_days watered advances return to maturity.
		var regrow_stage := maxi(0, definition.get_mature_stage() - maxi(1, definition.regrow_days))
		grid_result = _grid.regrow_crop(cell, crop_id, regrow_stage)
	else:
		grid_result = _grid.clear_crop(cell)
	if grid_result != FarmGrid.Result.OK:
		resolved_inventory.load_snapshot(snapshot)
		return _fail(ACTION_HARVEST, cell, int(grid_result))
	_spend_energy(actor, 1)
	crop_harvested.emit(cell, crop_id, yield_id, definition.yield_count)
	return _complete(ACTION_HARVEST, cell)

func _current_day() -> int:
	var dc := _find_sibling("DayCycleManager")
	if dc != null and dc.has_method("get_day"):
		return int(dc.call("get_day"))
	return 1

## Builder path network (fixed 40x23 layout): saplings may not plant on it.
func _is_path_cell(cell: Vector2i) -> bool:
	if cell.y == 16 and cell.x >= 3 and cell.x < 38:
		return true
	if cell.x == 13 and cell.y >= 6 and cell.y < 23:
		return true
	if (cell.x == 8 or cell.x == 35) and cell.y >= 16 and cell.y < 20:
		return true
	return false

func _fertilize(actor: Node, cell: Vector2i, inventory: PlayerInventory) -> int:
	if _is_client_replica():
		return _fail(ACTION_FERTILIZE, cell, Result.INVALID_ACTOR)
	var validation := _validate_actor_cell(actor, cell)
	if validation != Result.OK:
		return _fail(ACTION_FERTILIZE, cell, validation)
	if inventory == null or not inventory.has_item(&"fertilizer", 1):
		return _fail(ACTION_FERTILIZE, cell, Result.MISSING_ITEM)
	if not _has_energy(actor, 1):
		return _fail(ACTION_FERTILIZE, cell, Result.EXHAUSTED)
	var snapshot := inventory.get_snapshot()
	if not inventory.remove_item(&"fertilizer", 1):
		inventory.load_snapshot(snapshot)
		return _fail(ACTION_FERTILIZE, cell, Result.MISSING_ITEM)
	if not _grid.apply_fertilizer(cell):
		inventory.load_snapshot(snapshot)
		return _fail(ACTION_FERTILIZE, cell, Result.NOT_FARMABLE)
	_spend_energy(actor, 1)
	return _complete(ACTION_FERTILIZE, cell)

func _plant_tree_action(actor: Node, cell: Vector2i, inventory: PlayerInventory, sapling_id: StringName) -> int:
	if _is_client_replica():
		return _fail(ACTION_PLANT, cell, Result.INVALID_ACTOR)
	var validation := _validate_actor_cell(actor, cell)
	if validation != Result.OK:
		return _fail(ACTION_PLANT, cell, validation)
	if _is_path_cell(cell):
		return _fail(ACTION_PLANT, cell, Result.NOT_FARMABLE)
	if inventory == null or not inventory.has_item(sapling_id, 1):
		return _fail(ACTION_PLANT, cell, Result.MISSING_ITEM)
	if not _has_energy(actor, 1):
		return _fail(ACTION_PLANT, cell, Result.EXHAUSTED)
	var tree_type: StringName = &"apple_tree" if sapling_id == &"apple_sapling" else &"orange_tree"
	var snapshot := inventory.get_snapshot()
	if not inventory.remove_item(sapling_id, 1):
		inventory.load_snapshot(snapshot)
		return _fail(ACTION_PLANT, cell, Result.MISSING_ITEM)
	var grid_result := _grid.plant_tree(cell, tree_type, _current_day())
	if grid_result != FarmGrid.Result.OK:
		inventory.load_snapshot(snapshot)
		return _fail(ACTION_PLANT, cell, int(grid_result))
	_spend_energy(actor, 1)
	return _complete(ACTION_PLANT, cell)

func _harvest_fruit(actor: Node, cell: Vector2i, inventory: PlayerInventory) -> int:
	if _is_client_replica():
		return _fail(ACTION_HARVEST, cell, Result.INVALID_ACTOR)
	var validation := _validate_actor_cell(actor, cell)
	if validation != Result.OK:
		return _fail(ACTION_HARVEST, cell, validation)
	if inventory == null:
		return _fail(ACTION_HARVEST, cell, Result.MISSING_ITEM)
	if not _has_energy(actor, 1):
		return _fail(ACTION_HARVEST, cell, Result.EXHAUSTED)
	var saved_cell: Dictionary = _grid.get_cell(cell)
	var fruit_id: StringName = _grid.harvest_fruit(cell, _current_day())
	if fruit_id == &"":
		return _fail(ACTION_HARVEST, cell, Result.NO_CROP)
	var snapshot := inventory.get_snapshot()
	if inventory.add_item(fruit_id, 1) != 1:
		inventory.load_snapshot(snapshot)
		_grid.apply_cell_snapshot(cell, saved_cell)
		return _fail(ACTION_HARVEST, cell, Result.INVENTORY_FULL)
	_spend_energy(actor, 1)
	return _complete(ACTION_HARVEST, cell)

## Read-only HUD prompt query: a fruit-ready tree is the interact target.
func can_pick_fruit_at_target(actor: Node) -> bool:
	if _grid == null or actor == null:
		return false
	var cell := get_target_cell(actor)
	if not _grid.is_in_bounds(cell):
		return false
	return bool((_grid.get_cell(cell) as Dictionary).get(FarmGrid.KEY_FRUIT_READY, false))

func apply_selected_item(actor: Node, cell: Vector2i, inventory: PlayerInventory = null) -> int:
	var resolved_inventory := _resolve_inventory(actor, inventory)
	if resolved_inventory == null:
		return _fail(ACTION_PLANT, cell, Result.MISSING_ITEM)
	# Fruit picking takes precedence on ready trees (any/no tool).
	if _grid != null and _grid.is_in_bounds(cell) and bool((_grid.get_cell(cell) as Dictionary).get(FarmGrid.KEY_FRUIT_READY, false)):
		return _harvest_fruit(actor, cell, resolved_inventory)
	var selected := resolved_inventory.get_selected_item()
	if selected == null:
		return _fail(ACTION_PLANT, cell, Result.NO_SELECTED_ITEM)
	if selected.energy_restore > 0:
		return _eat(actor, cell, resolved_inventory, selected)
	if selected.id == &"fertilizer":
		return _fertilize(actor, cell, resolved_inventory)
	if selected.id == &"apple_sapling" or selected.id == &"orange_sapling":
		return _plant_tree_action(actor, cell, resolved_inventory, selected.id)
	match selected.category:
		ItemDefinition.Category.SEED:
			return plant_seed(actor, cell, selected.id, resolved_inventory)
		ItemDefinition.Category.TOOL:
			match selected.tool_type:
				ItemDefinition.ToolType.HOE:
					# Tier comes from the SELECTED tool definition only:
					# merely owning an upgraded hoe never boosts a basic one.
					if selected.tier >= 1:
						return _till_area(actor, cell, resolved_inventory, selected.tier)
					return till_cell(actor, cell, resolved_inventory)
				ItemDefinition.ToolType.WATERING_CAN:
					if selected.tier >= 1:
						return _water_area(actor, cell, resolved_inventory, selected.tier)
					return water_cell(actor, cell, resolved_inventory)
				ItemDefinition.ToolType.HAND:
					return harvest_cell(actor, cell, resolved_inventory)
				_:
					return _fail(ACTION_TILL, cell, Result.WRONG_TOOL)
		_:
			return _fail(ACTION_PLANT, cell, Result.WRONG_TOOL)

## Tiered area till: primary cell goes through the fully-validated
## single-cell path; secondary cells are best-effort per-cell (bounds,
## soil terrain, tier-extended reach) via the grid's own validation.
func _till_area(actor: Node, cell: Vector2i, inventory: PlayerInventory, tier: int) -> int:
	var primary := till_cell(actor, cell, inventory)
	if primary != Result.OK:
		return primary
	for extra in _tier_cells(actor, cell, tier).slice(1):
		if _can_affect_secondary(actor, extra, tier):
			_grid.till_cell(extra)
	return Result.OK

## Tiered area water, mirroring _till_area.
func _water_area(actor: Node, cell: Vector2i, inventory: PlayerInventory, tier: int) -> int:
	var primary := water_cell(actor, cell, inventory)
	if primary != Result.OK:
		return primary
	for extra in _tier_cells(actor, cell, tier).slice(1):
		if _can_affect_secondary(actor, extra, tier):
			_grid.water_cell(extra)
	return Result.OK

## Tier 1: plus around the target (forward + perpendicular pair), which
## matches the columnar production beds. Tier 2: full 3x3 around the
## target. Primary cell first; invalid-effect cells are skipped by the
## per-cell validation in the area actions.
func _tier_cells(actor: Node, target: Vector2i, tier: int) -> Array[Vector2i]:
	var dir_v := _get_facing_vector(actor)
	var d := Vector2i(int(round(dir_v.x)), int(round(dir_v.y)))
	var perp := Vector2i(-d.y, d.x)
	var cells: Array[Vector2i] = [target, target + d, target + perp, target - perp]
	if tier >= 2:
		for a in [-1, 0, 1]:
			for b in [-1, 0, 1]:
				var c: Vector2i = target + perp * a + d * b
				if not cells.has(c):
					cells.append(c)
	return cells

func _can_affect_secondary(actor: Node, cell: Vector2i, tier: int) -> bool:
	if not _grid.is_in_bounds(cell):
		return false
	if _grid.get_terrain(cell) != FarmGrid.Terrain.SOIL_BED:
		return false
	if not (actor is Node2D):
		return false
	# Tier reach extends modestly for secondary cells only (primary cell
	# always uses the standard validation in till_cell/water_cell).
	var reach := float(Constants.TILE_SIZE) * (1.75 + 0.75 * float(tier))
	return (actor as Node2D).global_position.distance_to(_grid.cell_to_world(cell)) <= reach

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

func advance_growth_one_day(new_day: int = -1, season: int = -1) -> void:
	if _is_client_replica():
		return
	var grid := _resolve_grid()
	if grid != null:
		grid.advance_growth_one_day(new_day, season)

## F6: rain/storm waters all planted tilled plots (host/SP authority).
func water_crops_for_rain() -> void:
	if _is_client_replica() or _grid == null:
		return
	_grid.water_all_crops()

## F6: season transitions never destroy crops; fruit trees go dormant
## from Autumn onward (readiness cleared, trees themselves persist).
func apply_season_transition(new_season: int) -> void:
	if _is_client_replica() or _grid == null:
		return
	if new_season >= 2:
		_grid.clear_fruit_readiness()

func _current_season() -> int:
	var dc := _find_sibling("DayCycleManager")
	if dc != null and dc.has_method("get_season"):
		return int(dc.call("get_season"))
	return -1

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
	var sender := multiplayer.get_remote_sender_id()
	if not _ready_peers.has(sender):
		return
	var actor := _resolve_sender_player(sender)
	if actor == null:
		return
	var inventory := _resolve_inventory(actor, null)
	if inventory != null and inventory.select_slot(slot_index):
		# Return the authoritative selection so the client replica converges
		# on the host value instead of any local-only guess.
		rpc_id(sender, "_receive_inventory_snapshot", _snapshot_with_energy(actor, inventory))

@rpc("any_peer", "call_remote")
func request_move_slot(from_index: int, to_index: int) -> void:
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	if not _ready_peers.has(sender):
		return
	var actor := _resolve_sender_player(sender)
	if actor == null:
		return
	var inventory := _resolve_inventory(actor, null)
	if inventory != null and inventory.move_slot(from_index, to_index):
		rpc_id(sender, "_receive_inventory_snapshot", _snapshot_with_energy(actor, inventory))

@rpc("any_peer", "call_remote")
func request_split_slot(from_index: int, to_index: int, count: int) -> void:
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	if not _ready_peers.has(sender):
		return
	var actor := _resolve_sender_player(sender)
	if actor == null:
		return
	var inventory := _resolve_inventory(actor, null)
	if inventory != null and inventory.split_slot(from_index, to_index, count):
		rpc_id(sender, "_receive_inventory_snapshot", _snapshot_with_energy(actor, inventory))

@rpc("any_peer", "call_remote")
func request_sort_inventory() -> void:
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	if not _ready_peers.has(sender):
		return
	var actor := _resolve_sender_player(sender)
	if actor == null:
		return
	var inventory := _resolve_inventory(actor, null)
	if inventory != null and inventory.sort_inventory():
		rpc_id(sender, "_receive_inventory_snapshot", _snapshot_with_energy(actor, inventory))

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


## Well drink (host-authoritative energy): ready peer + spawned actor +
## near/facing validated against the host's replica positions; the
## energy grant rides the standard inventory snapshot reply.
@rpc("any_peer", "call_remote")
func request_drink_from_well() -> void:
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	if sender <= 0 or not _ready_peers.has(sender):
		return
	var actor := _resolve_sender_player(sender)
	if actor == null or not (actor is Node2D):
		return
	var farm := get_parent()
	var well := farm.get_node_or_null("WellProp") as Node2D if farm != null else null
	if well == null:
		return
	var apos := (actor as Node2D).global_position
	var dist := apos.distance_to(well.global_position)
	if dist > 44.0:
		return
	if dist > 14.0:
		var to_well := (well.global_position - apos).normalized()
		if to_well.dot(_get_facing_vector(actor)) <= 0.25:
			return
	actor.set("energy", mini(Player.MAX_ENERGY, int(actor.get("energy")) + 25))
	var inventory := _resolve_inventory(actor, null)
	if inventory != null:
		rpc_id(sender, "_receive_inventory_snapshot", _snapshot_with_energy(actor, inventory))

func _run_authoritative_transaction(sender: int, is_buy: bool, item_id: StringName, quantity: int) -> void:
	if sender <= 0 or not _ready_peers.has(sender):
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
		rpc_id(sender, "_receive_inventory_snapshot", _snapshot_with_energy(actor, inventory))

@rpc("any_peer", "call_remote")
func request_initial_sync() -> void:
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	if sender <= 0 or _syncing_peers.has(sender) or _ready_peers.has(sender):
		return
	var actor := _resolve_sender_player(sender)
	if actor == null:
		# This request is sent by the client's FarmingManager _ready,
		# so its Farm scene (and PlayerSpawner replica) exists now and
		# spawn replication will be received. Spawning on ENet
		# peer_connected instead raced the menu->Farm scene load: the
		# spawn was dropped and the client then failed validation for
		# having no local player, kicking it back to the menu.
		var spawner := _find_sibling("PlayerSpawner")
		if spawner != null and spawner.has_method("ensure_player_spawned"):
			spawner.call("ensure_player_spawned", sender)
		actor = _resolve_sender_player(sender)
	if actor == null:
		return
	var inventory := _resolve_inventory(actor, null)
	if inventory == null or _session_token() == 0:
		return
	var main_node := get_parent().get_parent() if get_parent() != null else null
	var save_service := main_node.get_node_or_null("SaveService") if main_node != null else null
	if save_service != null:
		save_service.call("apply_pending_client_restore")
	_apply_disconnected_client_state(actor, inventory, save_service)
	_ensure_starting_tools(inventory)
	_syncing_peers[sender] = _session_token()
	var timer := Timer.new()
	timer.one_shot = true
	timer.timeout.connect(_on_host_sync_timeout.bind(sender))
	add_child(timer)
	timer.start(HOST_SYNC_TIMEOUT_SECONDS)
	_sync_timers[sender] = timer
	rpc_id(sender, "_receive_initial_sync", _build_initial_bundle(actor, inventory))

## The hoe and watering can are essential, non-consumable starting
## tools. A joining client's authoritative inventory can miss them
## when a continued multiplayer save recorded a tool-less client
## inventory (pending restore above) — that left Player 2 unable to
## till/water while harvesting still worked. Re-grant any missing
## starting tool on the host copy before the bundle is built, so it
## replicates to the client and is captured by the next save.
func _ensure_starting_tools(inventory: PlayerInventory) -> void:
	if inventory == null:
		return
	if inventory.get_count(PlayerInventory.STARTING_HOE_ID) <= 0:
		inventory.add_item(PlayerInventory.STARTING_HOE_ID, 1)
	if inventory.get_count(PlayerInventory.STARTING_WATERING_CAN_ID) <= 0:
		inventory.add_item(PlayerInventory.STARTING_WATERING_CAN_ID, 1)

## Restores a rejoining client's stashed belongings onto its fresh
## player node before the initial bundle is built. Skipped when a
## loaded-save restore is pending (the save wins over the stash).
func _apply_disconnected_client_state(actor: Node, inventory: PlayerInventory, save_service: Node) -> void:
	if _disconnected_client_state.is_empty() or actor == null or inventory == null:
		return
	if save_service != null:
		var pending = save_service.get("_pending_client_restore")
		if pending is Dictionary and not (pending as Dictionary).is_empty():
			return
	var inv_snap: Dictionary = _disconnected_client_state.get("inventory", {})
	var player_snap: Dictionary = _disconnected_client_state.get("player", {})
	if inventory.validate_snapshot(inv_snap) \
			and bool(actor.call("validate_snapshot", player_snap)):
		inventory.load_snapshot(inv_snap)
		actor.call("load_snapshot", player_snap)
	_disconnected_client_state = {}


## Instantiate any player replicas from the initial bundle that are
## missing on this peer. MultiplayerSpawner spawn packets that arrive
## before the Farm scene/scene-cache exists on a joining client are
## dropped by the engine ("spawner is null"), for the host player and
## (in the old peer_connected flow) for the client player too. The
## bundle already carries every player's peer/name/state, so build
## the missing replicas from it exactly as the spawner would; their
## MultiplayerSynchronizers then replicate normally by path.
func _ensure_replicated_players(players: Array) -> void:
	var farm := get_parent()
	if farm == null:
		return
	var spawner := _find_sibling("PlayerSpawner")
	for entry in players:
		if not (entry is Dictionary):
			continue
		var peer_id := int((entry as Dictionary).get("peer_id", 0))
		if peer_id <= 0:
			continue
		if _resolve_sender_player(peer_id) != null:
			continue
		if farm.get_node_or_null(_player_name_for_peer(peer_id)) != null:
			continue
		var node: Node = null
		if spawner != null and spawner.has_method("_spawn_custom"):
			node = spawner.call("_spawn_custom", peer_id) as Node
		if node == null:
			continue
		farm.add_child(node)

@rpc("authority", "call_remote")
func _receive_initial_sync(bundle: Dictionary) -> void:
	if multiplayer.is_server():
		return
	var game_manager := _game_manager_node()
	if game_manager == null or bool(game_manager.get("session_ready")):
		return
	# The local replica may still be spawning when the bundle arrives;
	# give replication a brief window before validating against it.
	var wait_deadline := Time.get_ticks_msec() + 2000
	while game_manager.call("get_local_player") == null and Time.get_ticks_msec() < wait_deadline:
		await get_tree().process_frame
	if bool(game_manager.get("session_ready")):
		return
	_ensure_replicated_players(bundle.get("players", []))
	if not _validate_initial_bundle(bundle):
		_fail_initial_sync("Could not sync with host")
		return
	var economy := _find_sibling("EconomyManager")
	var day_cycle := _find_sibling("DayCycleManager")
	var objective := _find_sibling("ObjectiveManager")
	var daily := _find_sibling("DaySummaryManager")
	_grid.load_snapshot(bundle["farm_grid"])
	if economy != null:
		economy.call("load_snapshot", {"money": bundle["money"]})
	if day_cycle != null:
		day_cycle.call("load_snapshot", bundle["day_cycle"])
	if objective != null:
		objective.call("load_snapshot", bundle["objective"])
	if daily != null:
		daily.call("load_snapshot", bundle["day_summary"])
	var local_player: Node = game_manager.call("get_local_player")
	if local_player != null:
		var inventory := local_player.get_node_or_null("PlayerInventory") as PlayerInventory
		if inventory != null:
			inventory.load_snapshot(bundle["inventory"])
	var oliver_service := _find_sibling("OliverService")
	if oliver_service != null and bundle.has("memory"):
		oliver_service.call("load_memory_snapshot_for_slot", "client", bundle.get("memory", {}))
	_apply_players_state(bundle["players"] as Array)
	game_manager.set("session_token", int(bundle["token"]))
	game_manager.set("session_ready", true)
	if _sync_timeout_timer != null:
		_sync_timeout_timer.stop()
	if _sync_retry_timer != null:
		_sync_retry_timer.stop()
	rpc_id(1, "_complete_initial_sync", int(bundle["token"]))
	_show_sync_feedback("Connected to host")

@rpc("any_peer", "call_remote")
func _complete_initial_sync(token: int) -> void:
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	if not _syncing_peers.has(sender):
		return
	if int(_syncing_peers[sender]) != token or token != _session_token():
		return
	_syncing_peers.erase(sender)
	_ready_peers[sender] = true
	var timer: Timer = _sync_timers.get(sender)
	if timer != null:
		timer.stop()
		timer.queue_free()
		_sync_timers.erase(sender)

func _on_peer_disconnected_cleanup(peer_id: int) -> void:
	# Stash the departing client's belongings before its player node is
	# freed (PlayerSpawner frees on the same signal). A rejoining peer
	# arrives with a new peer id and a fresh starting inventory; without
	# this stash its progress would be silently lost.
	if peer_id != 1 and _ready_peers.has(peer_id):
		var departing := _resolve_sender_player(peer_id)
		if departing != null:
			var inv := _resolve_inventory(departing, null)
			if inv != null and inv.validate_snapshot(inv.get_snapshot()) \
					and bool(departing.call("validate_snapshot", departing.call("get_snapshot"))):
				_disconnected_client_state = {
					"inventory": inv.get_snapshot(),
					"player": departing.call("get_snapshot"),
				}
	_syncing_peers.erase(peer_id)
	_ready_peers.erase(peer_id)
	var timer: Timer = _sync_timers.get(peer_id)
	if timer != null:
		timer.stop()
		timer.queue_free()
		_sync_timers.erase(peer_id)

func _on_host_sync_timeout(peer_id: int) -> void:
	_syncing_peers.erase(peer_id)
	var timer: Timer = _sync_timers.get(peer_id)
	_sync_timers.erase(peer_id)
	if timer != null:
		timer.queue_free()
	if multiplayer.is_server():
		multiplayer.disconnect_peer(peer_id)

func _resume_multiplayer_poll() -> void:
	if is_inside_tree() and get_tree() != null:
		get_tree().multiplayer_poll = true

func _on_sync_retry_tick() -> void:
	if multiplayer.is_server():
		return
	var game_manager := _game_manager_node()
	if game_manager == null or bool(game_manager.get("session_ready")):
		if _sync_retry_timer != null:
			_sync_retry_timer.stop()
		return
	rpc_id(1, "request_initial_sync")

func _on_sync_timeout() -> void:
	var game_manager := _game_manager_node()
	if game_manager == null or bool(game_manager.get("session_ready")):
		return
	_fail_initial_sync("Sync timed out")

func _fail_initial_sync(message: String) -> void:
	var game_manager := _game_manager_node()
	if game_manager != null:
		game_manager.set("menu_feedback_message", message)
		game_manager.call("disconnect_network")
	var result := get_tree().change_scene_to_file("res://scenes/main/MainMenu.tscn")
	if result != OK:
		push_error("FarmingManager failed to return to MainMenu after sync failure: %s" % result)

func _build_initial_bundle(actor: Node, inventory: PlayerInventory) -> Dictionary:
	var economy := _find_sibling("EconomyManager")
	var day_cycle := _find_sibling("DayCycleManager")
	var objective := _find_sibling("ObjectiveManager")
	var daily := _find_sibling("DaySummaryManager")
	var oliver_service := _find_sibling("OliverService")
	var memory_snap: Dictionary = {}
	if oliver_service != null:
		memory_snap = oliver_service.call("get_memory_snapshot_for_slot", "client")
	return {
		"version": SYNC_VERSION,
		"token": _session_token(),
		"farm_grid": _grid.get_snapshot(),
		"money": int(economy.call("get_money")) if economy != null else 0,
		"day_cycle": day_cycle.call("get_snapshot") if day_cycle != null else {},
		"objective": objective.call("get_snapshot") if objective != null else {},
		"day_summary": daily.call("get_snapshot") if daily != null else {},
		"inventory": inventory.get_snapshot(),
		"memory": memory_snap,
		"players": _players_state_snapshot(),
	}

func _players_state_snapshot() -> Array:
	var result: Array = []
	var farm := get_parent()
	if farm == null:
		return result
	for child in farm.get_children():
		if child is Player:
			result.append({
				"peer_id": child.get_multiplayer_authority(),
				"name": str(child.name),
				"position": [(child as Node2D).global_position.x, (child as Node2D).global_position.y],
				"facing": str(child.call("get_facing")),
				"energy": (child as Player).energy,
			})
	return result

func _validate_initial_bundle(bundle) -> bool:
	if not (bundle is Dictionary):
		return false
	if int(bundle.get("version", -1)) != SYNC_VERSION:
		return false
	if int(bundle.get("token", 0)) == 0:
		return false
	if _grid == null or not _grid.validate_snapshot(bundle.get("farm_grid")):
		return false
	var money_value = bundle.get("money", -1)
	var money_ok: bool = (money_value is int and money_value >= 0) or (money_value is float and is_finite(money_value) and money_value == floor(money_value) and money_value >= 0)
	if not money_ok:
		return false
	var day_cycle := _find_sibling("DayCycleManager")
	if day_cycle == null or not bool(day_cycle.call("validate_snapshot", bundle.get("day_cycle"))):
		return false
	var objective := _find_sibling("ObjectiveManager")
	if objective == null or not bool(objective.call("validate_snapshot", bundle.get("objective"))):
		return false
	var daily := _find_sibling("DaySummaryManager")
	if daily == null or not bool(daily.call("validate_snapshot", bundle.get("day_summary"))):
		return false
	var game_manager := _game_manager_node()
	if game_manager == null:
		return false
	var local_player: Node = game_manager.call("get_local_player")
	if local_player == null:
		return false
	var inventory := local_player.get_node_or_null("PlayerInventory") as PlayerInventory
	if inventory == null or not inventory.validate_snapshot(bundle.get("inventory")):
		return false
	if bundle.has("memory"):
		var memory_value = bundle.get("memory")
		if not (memory_value is Dictionary):
			return false
		if not (memory_value as Dictionary).is_empty():
			var oliver_service := _find_sibling("OliverService")
			if oliver_service == null or not bool(oliver_service.call("validate_memory_snapshot", memory_value)):
				return false
	var players = bundle.get("players")
	if not (players is Array):
		return false
	for entry in players:
		if not _is_valid_player_state(entry):
			return false
	return true

func _is_valid_player_state(entry) -> bool:
	if not (entry is Dictionary):
		return false
	if int(entry.get("peer_id", 0)) <= 0:
		return false
	var position = entry.get("position")
	if not (position is Array) or position.size() != 2:
		return false
	if not (position[0] is int or position[0] is float) or not (position[1] is int or position[1] is float):
		return false
	if not is_finite(float(position[0])) or not is_finite(float(position[1])):
		return false
	if float(position[0]) < 0.0 or float(position[0]) > 640.0 or float(position[1]) < 0.0 or float(position[1]) > 368.0:
		return false
	var facing := str(entry.get("facing", ""))
	if not (facing == "down" or facing == "up" or facing == "left" or facing == "right"):
		return false
	if entry.has("energy"):
		var ev = entry.get("energy")
		if not (ev is int or ev is float) or not is_finite(float(ev)):
			return false
		var ei := int(ev)
		if float(ev) != float(ei) or ei < 0 or ei > Player.MAX_ENERGY:
			return false
	return true

func _apply_players_state(players: Array) -> void:
	var farm := get_parent()
	if farm == null:
		return
	for entry in players:
		if not (entry is Dictionary):
			continue
		var node := farm.get_node_or_null(_player_name_for_peer(int(entry.get("peer_id", 0)))) as Node2D
		if node == null:
			continue
		var position: Array = entry.get("position", [])
		if position.size() == 2:
			node.global_position = Vector2(float(position[0]), float(position[1]))
		node.set("_facing", StringName(str(entry.get("facing", "down"))))
		if entry.has("energy"):
			node.set("energy", clampi(int(entry.get("energy")), 0, Player.MAX_ENERGY))

func _player_name_for_peer(peer_id: int) -> String:
	return "Player" if peer_id == 1 else "Player_%d" % peer_id

func _find_sibling(node_name: String) -> Node:
	if not is_inside_tree():
		return null
	var farm := get_parent()
	if farm == null:
		return null
	return farm.get_node_or_null(node_name)

func _game_manager_node() -> Node:
	if not is_inside_tree():
		return null
	return get_tree().root.get_node_or_null("GameManager")

func _session_token() -> int:
	var game_manager := _game_manager_node()
	if game_manager == null:
		return 0
	return int(game_manager.get("session_token"))

func _show_sync_feedback(text: String) -> void:
	if not is_inside_tree():
		return
	var farm := get_parent()
	var main_node := farm.get_parent() if farm != null else null
	var hud := main_node.get_node_or_null("HUD") if main_node != null else null
	if hud != null and hud.has_method("_show_feedback"):
		hud.call("_show_feedback", text)

@rpc("authority", "call_remote")
func _receive_cell_state(cell: Vector2i, data: Dictionary) -> void:
	if multiplayer.is_server():
		return
	if _grid != null:
		_grid.apply_cell_snapshot(cell, data)

## Inventory snapshot plus the actor's authoritative energy (F1): the
## synchronizer replicates FROM the owning peer, so host-authoritative
## energy rides the targeted snapshot instead (validated if present,
## ignored by PlayerInventory's own snapshot validation).
func _snapshot_with_energy(actor: Node, inventory: PlayerInventory) -> Dictionary:
	var snap := inventory.get_snapshot()
	if actor != null:
		var e = actor.get("energy")
		if e != null:
			snap["energy"] = int(e)
	return snap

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
		if snapshot.has("energy"):
			local_player.set("energy", clampi(int(snapshot["energy"]), 0, Player.MAX_ENERGY))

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
	if sender <= 0 or not _ready_peers.has(sender):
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
		rpc_id(sender, "_receive_inventory_snapshot", _snapshot_with_energy(actor, inventory))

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
