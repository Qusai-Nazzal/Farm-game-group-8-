extends CanvasLayer

signal shop_opened
signal shop_closed

const SEED_ITEM_ID: StringName = &"carrot_seed"
const CARROT_ITEM_ID: StringName = &"carrot"

@export var farming_manager_path: NodePath = NodePath("../Farm/FarmingManager")
@export var inventory_path: NodePath = NodePath("../Farm/Player/PlayerInventory")
@export var economy_path: NodePath = NodePath("../Farm/EconomyManager")
@export var player_path: NodePath = NodePath("../Farm/Player")
@export var inventory_menu_path: NodePath = NodePath("../InventoryMenu")
@export var open_action: StringName = &"open_shop"
@export var close_action: StringName = &"pause_game"
@export var inventory_action: StringName = &"open_inventory"

@onready var _money_value: Label = %MoneyValue
@onready var _seed_slot: Node = %SeedSlot
@onready var _seed_name_label: Label = %SeedNameLabel
@onready var _seed_detail_label: Label = %SeedDetailLabel
@onready var _buy_seed_button: Button = %BuySeedButton
@onready var _carrot_slot: Node = %CarrotSlot
@onready var _carrot_name_label: Label = %CarrotNameLabel
@onready var _carrot_detail_label: Label = %CarrotDetailLabel
@onready var _sell_carrot_button: Button = %SellCarrotButton
@onready var _feedback_label: Label = %FeedbackLabel

func _ready() -> void:
	visible = false
	if _buy_seed_button != null and not _buy_seed_button.pressed.is_connected(_on_buy_seed_pressed):
		_buy_seed_button.pressed.connect(_on_buy_seed_pressed)
	if _sell_carrot_button != null and not _sell_carrot_button.pressed.is_connected(_on_sell_carrot_pressed):
		_sell_carrot_button.pressed.connect(_on_sell_carrot_pressed)
	_connect_signals()
	refresh_shop()

func open_panel() -> void:
	if visible:
		return
	_close_inventory_menu()
	refresh_shop()
	visible = true
	_set_player_input_enabled(false)
	shop_opened.emit()

func close_panel(restore_player_input: bool = true) -> void:
	if not visible:
		return
	visible = false
	if restore_player_input:
		_set_player_input_enabled(true)
	shop_closed.emit()

func toggle_panel() -> void:
	if visible:
		close_panel()
	else:
		open_panel()

func is_open() -> bool:
	return visible

func refresh_shop() -> void:
	var inventory := _get_inventory()
	var economy := _get_economy()
	var database := _get_database(inventory)
	_refresh_money_label(economy)
	_refresh_row(_seed_slot, _seed_name_label, _seed_detail_label, _buy_seed_button, database, inventory, SEED_ITEM_ID, true)
	_refresh_row(_carrot_slot, _carrot_name_label, _carrot_detail_label, _sell_carrot_button, database, inventory, CARROT_ITEM_ID, false)

func _unhandled_input(event: InputEvent) -> void:
	if visible:
		if event.is_action_pressed(open_action) or event.is_action_pressed(close_action):
			close_panel()
			get_viewport().set_input_as_handled()
			return
		if event.is_action_pressed(inventory_action):
			close_panel(false)
			var inventory_menu := get_node_or_null(inventory_menu_path)
			if inventory_menu != null and inventory_menu.has_method("open_panel"):
				inventory_menu.call("open_panel")
			get_viewport().set_input_as_handled()
			return
	else:
		if event.is_action_pressed(open_action):
			open_panel()
			get_viewport().set_input_as_handled()

func _on_buy_seed_pressed() -> void:
	var manager := _get_farming_manager()
	var inventory := _get_inventory()
	if manager == null or inventory == null:
		_set_feedback("Shop unavailable")
		return
	var result := manager.buy_item(inventory, SEED_ITEM_ID, 1)
	_set_feedback_for_result(true, result, SEED_ITEM_ID)
	refresh_shop()

func _on_sell_carrot_pressed() -> void:
	var manager := _get_farming_manager()
	var inventory := _get_inventory()
	if manager == null or inventory == null:
		_set_feedback("Shop unavailable")
		return
	var result := manager.sell_item(inventory, CARROT_ITEM_ID, 1)
	_set_feedback_for_result(false, result, CARROT_ITEM_ID)
	refresh_shop()

func _refresh_row(slot_node: Node, name_label: Label, detail_label: Label, button: Button, database: ItemDatabase, inventory: PlayerInventory, item_id: StringName, is_buy: bool) -> void:
	var definition: ItemDefinition = database.get_item(item_id) if database != null else null
	var owned := 0
	if inventory != null and inventory.has_method("get_count"):
		owned = int(inventory.call("get_count", item_id))

	if slot_node != null and slot_node.has_method("set_slot"):
		var snapshot := {"item_id": item_id if definition != null else &"", "quantity": owned}
		slot_node.call("set_slot", snapshot, definition, false, "")

	if name_label != null:
		name_label.text = definition.display_name if definition != null else str(item_id)

	var price := -1
	if definition != null:
		price = definition.buy_price if is_buy else definition.sell_price
	if detail_label != null:
		var price_text := "%dg" % price if price >= 0 else "Not tradable"
		detail_label.text = "Owned: %d • %s" % [owned, price_text]
	if button != null:
		button.disabled = definition == null or price < 0

func _refresh_money_label(economy: EconomyManager = null) -> void:
	if _money_value == null:
		return
	var resolved_economy := economy if economy != null else _get_economy()
	if resolved_economy != null and resolved_economy.has_method("get_money"):
		_money_value.text = "%d g" % int(resolved_economy.call("get_money"))
	else:
		_money_value.text = "-- g"

func _set_feedback(text: String) -> void:
	if _feedback_label != null:
		_feedback_label.text = text

func _set_feedback_for_result(is_buy: bool, result: int, item_id: StringName) -> void:
	var database := _get_database(_get_inventory())
	var definition: ItemDefinition = database.get_item(item_id) if database != null else null
	var display_name := str(item_id)
	if definition != null:
		display_name = definition.display_name

	if result == FarmingManager.Result.OK:
		if is_buy:
			_set_feedback("Bought %s" % display_name)
		else:
			var price: int = definition.sell_price if definition != null else 0
			_set_feedback("Sold %s +%dg" % [display_name, price])
	elif result == FarmingManager.Result.INSUFFICIENT_FUNDS:
		_set_feedback("Not enough money")
	elif result == FarmingManager.Result.INVENTORY_FULL:
		_set_feedback("Inventory full")
	elif result == FarmingManager.Result.MISSING_ITEM:
		_set_feedback("No %s to sell" % display_name)
	elif result == FarmingManager.Result.INVALID_PRICE:
		_set_feedback("Not tradable")
	elif result == FarmingManager.Result.INVALID_ITEM:
		_set_feedback("Item unavailable")
	elif result == FarmingManager.Result.INVALID_QUANTITY:
		_set_feedback("Invalid quantity")
	else:
		_set_feedback("Transaction failed")

func _connect_signals() -> void:
	var inventory := _get_inventory()
	if inventory != null:
		if inventory.has_signal("inventory_changed"):
			var inventory_callable := Callable(self, "refresh_shop")
			if not inventory.is_connected("inventory_changed", inventory_callable):
				inventory.connect("inventory_changed", inventory_callable)

	var economy := _get_economy()
	if economy != null and economy.has_signal("money_changed"):
		var money_callable := Callable(self, "_on_money_changed")
		if not economy.is_connected("money_changed", money_callable):
			economy.connect("money_changed", money_callable)

	var manager := _get_farming_manager()
	if manager != null:
		if manager.has_signal("action_completed"):
			var completed_callable := Callable(self, "_on_farming_action_completed")
			if not manager.is_connected("action_completed", completed_callable):
				manager.connect("action_completed", completed_callable)
		if manager.has_signal("action_failed"):
			var failed_callable := Callable(self, "_on_farming_action_failed")
			if not manager.is_connected("action_failed", failed_callable):
				manager.connect("action_failed", failed_callable)

	var signal_bus := get_tree().root.get_node_or_null("SignalBus") if is_inside_tree() else null
	if signal_bus != null:
		if signal_bus.has_signal("money_changed"):
			var bus_money_callable := Callable(self, "_on_money_changed")
			if not signal_bus.is_connected("money_changed", bus_money_callable):
				signal_bus.connect("money_changed", bus_money_callable)
		if signal_bus.has_signal("inventory_updated"):
			var bus_inventory_callable := Callable(self, "refresh_shop")
			if not signal_bus.is_connected("inventory_updated", bus_inventory_callable):
				signal_bus.connect("inventory_updated", bus_inventory_callable)

	var inventory_menu := get_node_or_null(inventory_menu_path)
	if inventory_menu != null and inventory_menu.has_signal("inventory_opened"):
		var opened_callable := Callable(self, "_on_inventory_menu_opened")
		if not inventory_menu.is_connected("inventory_opened", opened_callable):
			inventory_menu.connect("inventory_opened", opened_callable)

func _on_money_changed(_new_amount: int) -> void:
	refresh_shop()

func _on_farming_action_completed(_action: StringName, _cell: Vector2i) -> void:
	refresh_shop()

func _on_farming_action_failed(_action: StringName, _cell: Vector2i, _reason: int) -> void:
	refresh_shop()

func _on_inventory_menu_opened() -> void:
	if visible:
		close_panel(false)

func _close_inventory_menu() -> void:
	if inventory_menu_path.is_empty():
		return
	var inventory_menu := get_node_or_null(inventory_menu_path)
	if inventory_menu != null and bool(inventory_menu.get("visible")):
		inventory_menu.call("close_panel", false)

func _get_farming_manager() -> FarmingManager:
	if farming_manager_path.is_empty():
		return null
	return get_node_or_null(farming_manager_path) as FarmingManager

func _get_inventory() -> PlayerInventory:
	if inventory_path.is_empty():
		return null
	return get_node_or_null(inventory_path) as PlayerInventory

func _get_economy() -> EconomyManager:
	if economy_path.is_empty():
		return null
	return get_node_or_null(economy_path) as EconomyManager

func _get_database(inventory: PlayerInventory) -> ItemDatabase:
	if inventory != null and inventory.database != null:
		return inventory.database
	var manager := _get_farming_manager()
	if manager != null and manager.get_grid() != null:
		return manager.get_grid().database
	return null

func _set_player_input_enabled(enabled: bool) -> void:
	if player_path.is_empty():
		return
	var player := get_node_or_null(player_path)
	if player != null and player.has_method("set_input_enabled"):
		player.call("set_input_enabled", enabled)
