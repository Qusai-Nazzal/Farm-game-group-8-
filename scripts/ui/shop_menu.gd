extends CanvasLayer

signal shop_opened
signal shop_closed

const SLOT_SCENE_PATH := "res://scenes/items/InventorySlot.tscn"

@export var farming_manager_path: NodePath = NodePath("../Farm/FarmingManager")
@export var inventory_path: NodePath = NodePath("../Farm/Player/PlayerInventory")
@export var economy_path: NodePath = NodePath("../Farm/EconomyManager")
@export var player_path: NodePath = NodePath("../Farm/Player")
@export var inventory_menu_path: NodePath = NodePath("../InventoryMenu")
@export var day_summary_path: NodePath = NodePath("../DaySummary")
@export var pause_menu_path: NodePath = NodePath("../PauseMenu")
@export var dialogue_panel_path: NodePath = NodePath("../Farm/OliverService/DialoguePanel")
@export var open_action: StringName = &"open_shop"
@export var close_action: StringName = &"pause_game"
@export var inventory_action: StringName = &"open_inventory"

var _buy_rows: Array[Dictionary] = []
var _sell_rows: Array[Dictionary] = []
var _rows_database: ItemDatabase
var _rows_built := false
var _pending_shop_item: StringName = &""
var _pending_shop_is_buy: bool = true
var _pending_shop_quantity: int = 1

@onready var _money_value: Label = %MoneyValue
@onready var _rows_container: HBoxContainer = %RowsContainer
@onready var _buy_column: VBoxContainer = %BuyColumn
@onready var _sell_column: VBoxContainer = %SellColumn
@onready var _feedback_label: Label = %FeedbackLabel
@onready var _panel: PanelContainer = $Root/Panel

var _open_tween: Tween

func _ready() -> void:
	visible = false
	_connect_signals()
	refresh_shop()

func open_panel() -> void:
	if visible or _is_day_summary_open() or _is_pause_open() or _is_dialogue_open():
		return
	if GameManager.current_mode == GameManager.GameMode.COOP_CLIENT and not GameManager.session_ready:
		return
	_close_inventory_menu()
	refresh_shop()
	visible = true
	if _panel != null:
		_panel.modulate.a = 0.0
		if _open_tween != null and _open_tween.is_valid():
			_open_tween.kill()
		_open_tween = create_tween()
		_open_tween.tween_property(_panel, "modulate:a", 1.0, 0.14)
	if not _buy_rows.is_empty():
		var first_button: Button = _buy_rows[0].get("button", null)
		if first_button != null:
			first_button.call_deferred("grab_focus")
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
	_ensure_rows_built(database)
	_refresh_rows(_buy_rows, inventory, database, true)
	_refresh_rows(_sell_rows, inventory, database, false)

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

func _on_buy_pressed(item_id: StringName) -> void:
	var manager := _get_farming_manager()
	var inventory := _get_inventory()
	if manager == null or inventory == null:
		_set_feedback("Shop unavailable")
		return
	var quantity := _row_quantity(item_id, true)
	if GameManager.current_mode == GameManager.GameMode.COOP_CLIENT:
		_pending_shop_item = item_id
		_pending_shop_is_buy = true
		_pending_shop_quantity = quantity
		manager.rpc_id(1, "request_buy", item_id, quantity)
		_set_feedback("Processing...")
		return
	var result := manager.buy_item(inventory, item_id, quantity)
	_set_feedback_for_result(true, result, item_id, quantity)
	refresh_shop()

func _on_sell_pressed(item_id: StringName) -> void:
	var manager := _get_farming_manager()
	var inventory := _get_inventory()
	if manager == null or inventory == null:
		_set_feedback("Shop unavailable")
		return
	var quantity := _row_quantity(item_id, false)
	if GameManager.current_mode == GameManager.GameMode.COOP_CLIENT:
		_pending_shop_item = item_id
		_pending_shop_is_buy = false
		_pending_shop_quantity = quantity
		manager.rpc_id(1, "request_sell", item_id, quantity)
		_set_feedback("Processing...")
		return
	var result := manager.sell_item(inventory, item_id, quantity)
	_set_feedback_for_result(false, result, item_id, quantity)
	refresh_shop()

func _row_data_for(item_id: StringName, is_buy: bool) -> Dictionary:
	var rows: Array = _buy_rows if is_buy else _sell_rows
	for row_data in rows:
		if StringName(row_data.get("item_id", &"")) == item_id:
			return row_data
	return {}

func _row_quantity(item_id: StringName, is_buy: bool) -> int:
	var row_data := _row_data_for(item_id, is_buy)
	if row_data.is_empty():
		return 1
	return clampi(int(row_data.get("quantity", 1)), 1, 999)

func _on_quantity_changed(item_id: StringName, is_buy: bool, delta: int) -> void:
	var row_data := _row_data_for(item_id, is_buy)
	if row_data.is_empty():
		return
	row_data["quantity"] = clampi(int(row_data.get("quantity", 1)) + delta, 1, 999)
	refresh_shop()

## Largest quantity the UI should offer right now: buys clamp by both
## inventory capacity and funds; sells clamp by owned count. The host
## revalidates everything authoritatively on the transaction itself.
func _max_quantity(definition: ItemDefinition, is_buy: bool, inventory: PlayerInventory, owned: int) -> int:
	if definition == null or inventory == null:
		return 0
	if not is_buy:
		return owned
	if definition.buy_price < 0:
		return 0
	var capacity := 0
	if inventory.has_method("capacity_for"):
		capacity = int(inventory.call("capacity_for", definition.id))
	if definition.buy_price > 0:
		var econ := _get_economy()
		var money := 0
		if econ != null and econ.has_method("get_money"):
			money = int(econ.call("get_money"))
		capacity = mini(capacity, money / definition.buy_price)
	return capacity

func _ensure_rows_built(database: ItemDatabase) -> void:
	if database == null or _rows_container == null:
		return
	if _rows_built and _rows_database == database:
		return

	for column in [_buy_column, _sell_column]:
		if column == null:
			continue
		for child in column.get_children():
			column.remove_child(child)
			child.queue_free()
	_buy_rows.clear()
	_sell_rows.clear()
	_add_section_caption(_buy_column, "BUY")
	_add_section_caption(_sell_column, "SELL")

	for definition in database.items:
		if definition != null and definition.buy_price >= 0:
			_add_row(definition, true)
	for definition in database.items:
		if definition != null and definition.sell_price >= 0:
			_add_row(definition, false)

	_rows_database = database
	_rows_built = true

func _add_section_caption(column: VBoxContainer, text: String) -> void:
	if column == null:
		return
	var caption := Label.new()
	caption.theme_type_variation = &"Caption"
	caption.text = text
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(caption)

func _add_row(definition: ItemDefinition, is_buy: bool) -> void:
	var column: VBoxContainer = _buy_column if is_buy else _sell_column
	if column == null:
		return
	var card := PanelContainer.new()
	card.theme_type_variation = &"Card"
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(card)

	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_left", 4)
	margin.add_theme_constant_override("margin_top", 4)
	margin.add_theme_constant_override("margin_right", 4)
	margin.add_theme_constant_override("margin_bottom", 4)
	card.add_child(margin)

	var body := VBoxContainer.new()
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_theme_constant_override("separation", 2)
	margin.add_child(body)

	var top_row := HBoxContainer.new()
	top_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_row.add_theme_constant_override("separation", 6)
	body.add_child(top_row)

	var slot_scene := load(SLOT_SCENE_PATH) as PackedScene
	var slot: Node = slot_scene.instantiate()
	slot.set("slot_index", -1)
	slot.set("clickable", false)
	slot.set("custom_minimum_size", Vector2(36, 36))
	top_row.add_child(slot)

	var info := VBoxContainer.new()
	info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_theme_constant_override("separation", 0)
	top_row.add_child(info)

	var name_label := Label.new()
	name_label.text = definition.display_name
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info.add_child(name_label)

	var detail_label := Label.new()
	detail_label.theme_type_variation = &"Caption"
	detail_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info.add_child(detail_label)

	var qty_row := HBoxContainer.new()
	qty_row.add_theme_constant_override("separation", 4)
	qty_row.alignment = BoxContainer.ALIGNMENT_CENTER
	qty_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_child(qty_row)

	var minus_button := Button.new()
	minus_button.text = "-"
	minus_button.custom_minimum_size = Vector2(26, 24)
	minus_button.focus_mode = Control.FOCUS_ALL
	minus_button.pressed.connect(_on_quantity_changed.bind(definition.id, is_buy, -1))
	qty_row.add_child(minus_button)

	var quantity_label := Label.new()
	quantity_label.text = "1"
	quantity_label.custom_minimum_size = Vector2(36, 24)
	quantity_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	quantity_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	quantity_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	qty_row.add_child(quantity_label)

	var plus_button := Button.new()
	plus_button.text = "+"
	plus_button.custom_minimum_size = Vector2(26, 24)
	plus_button.focus_mode = Control.FOCUS_ALL
	plus_button.pressed.connect(_on_quantity_changed.bind(definition.id, is_buy, 1))
	qty_row.add_child(plus_button)

	var button := Button.new()
	button.text = "Buy" if is_buy else "Sell"
	button.custom_minimum_size = Vector2(0, 26)
	button.focus_mode = Control.FOCUS_ALL
	body.add_child(button)
	if is_buy:
		button.pressed.connect(_on_buy_pressed.bind(definition.id))
	else:
		button.pressed.connect(_on_sell_pressed.bind(definition.id))

	var row_data := {
		"item_id": definition.id,
		"slot": slot,
		"detail_label": detail_label,
		"button": button,
		"quantity": 1,
		"quantity_label": quantity_label,
		"minus_button": minus_button,
		"plus_button": plus_button,
	}
	if is_buy:
		_buy_rows.append(row_data)
	else:
		_sell_rows.append(row_data)

func _refresh_rows(rows: Array[Dictionary], inventory: PlayerInventory, database: ItemDatabase, is_buy: bool) -> void:
	for row_data in rows:
		var item_id := StringName(row_data.get("item_id", &""))
		var definition: ItemDefinition = database.get_item(item_id) if database != null else null
		var owned := 0
		if inventory != null and inventory.has_method("get_count"):
			owned = int(inventory.call("get_count", item_id))
		var slot_node: Node = row_data.get("slot")
		if slot_node != null and slot_node.has_method("set_slot"):
			var display_quantity := maxi(owned, 1)
			var snapshot := {"item_id": item_id if definition != null else &"", "quantity": display_quantity}
			slot_node.call("set_slot", snapshot, definition, false, "")
		var detail_label: Label = row_data.get("detail_label")
		var button: Button = row_data.get("button")
		var price := -1
		if definition != null:
			price = definition.buy_price if is_buy else definition.sell_price
		if detail_label != null:
			var price_text := "%dg" % price if price >= 0 else "Not tradable"
			detail_label.text = "Owned: %d • %s" % [owned, price_text]
			var tint := Color(0.529, 0.314, 0.184)
			if is_buy and price >= 0:
				var econ := _get_economy()
				var money_now := int(econ.call("get_money")) if econ != null and econ.has_method("get_money") else 0
				if money_now < price:
					tint = Color(0.72, 0.31, 0.18)
			elif not is_buy and owned <= 0:
				tint = Color(0.55, 0.48, 0.38)
			detail_label.add_theme_color_override("font_color", tint)
		var max_quantity := _max_quantity(definition, is_buy, inventory, owned)
		var quantity := clampi(int(row_data.get("quantity", 1)), 1, maxi(1, max_quantity))
		row_data["quantity"] = quantity
		var quantity_label: Label = row_data.get("quantity_label")
		if quantity_label != null:
			quantity_label.text = str(quantity)
		var minus_button: Button = row_data.get("minus_button")
		if minus_button != null:
			minus_button.disabled = definition == null or max_quantity <= 0 or quantity <= 1
		var plus_button: Button = row_data.get("plus_button")
		if plus_button != null:
			plus_button.disabled = definition == null or max_quantity <= 0 or quantity >= max_quantity
		if is_buy and max_quantity <= 0 and detail_label != null:
			detail_label.add_theme_color_override("font_color", Color(0.72, 0.31, 0.18))
		if button != null:
			button.disabled = definition == null or price < 0 or max_quantity <= 0
			if definition != null and price >= 0:
				button.text = ("Buy %d • %dg" % [quantity, price * quantity]) if is_buy else ("Sell %d • +%dg" % [quantity, price * quantity])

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

func _set_feedback_for_result(is_buy: bool, result: int, item_id: StringName, quantity: int = 1) -> void:
	var database := _get_database(_get_inventory())
	var definition: ItemDefinition = database.get_item(item_id) if database != null else null
	var display_name := str(item_id)
	if definition != null:
		display_name = definition.display_name

	if result == FarmingManager.Result.OK:
		if is_buy:
			_set_feedback("Bought %d × %s" % [quantity, display_name])
		else:
			var price: int = definition.sell_price if definition != null else 0
			_set_feedback("Sold %d × %s +%dg" % [quantity, display_name, price * quantity])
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
	if inventory != null and inventory.has_signal("inventory_changed"):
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

func _on_farming_action_completed(action: StringName, _cell: Vector2i) -> void:
	if GameManager.current_mode == GameManager.GameMode.COOP_CLIENT and (action == &"buy" or action == &"sell") and _pending_shop_item != &"":
		_set_feedback_for_result(_pending_shop_is_buy, FarmingManager.Result.OK, _pending_shop_item, _pending_shop_quantity)
		_pending_shop_item = &""
	refresh_shop()

func _on_farming_action_failed(action: StringName, _cell: Vector2i, reason: int) -> void:
	if GameManager.current_mode == GameManager.GameMode.COOP_CLIENT and (action == &"buy" or action == &"sell") and _pending_shop_item != &"":
		_set_feedback_for_result(_pending_shop_is_buy, reason, _pending_shop_item, _pending_shop_quantity)
		_pending_shop_item = &""
	refresh_shop()

func _on_inventory_menu_opened() -> void:
	if visible:
		close_panel(false)

func _is_dialogue_open() -> bool:
	if dialogue_panel_path.is_empty():
		return false
	var dialogue_panel := get_node_or_null(dialogue_panel_path)
	return dialogue_panel != null and bool(dialogue_panel.get("visible"))

func _is_pause_open() -> bool:
	if pause_menu_path.is_empty():
		return false
	var pause_menu := get_node_or_null(pause_menu_path)
	return pause_menu != null and bool(pause_menu.get("visible"))

func _is_day_summary_open() -> bool:
	if day_summary_path.is_empty():
		return false
	var summary := get_node_or_null(day_summary_path)
	return summary != null and bool(summary.get("visible"))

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
	var local_player := GameManager.get_local_player()
	if local_player != null:
		var inventory := local_player.get_node_or_null("PlayerInventory") as PlayerInventory
		if inventory != null:
			return inventory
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
	var player := GameManager.get_local_player()
	if player == null and not player_path.is_empty():
		player = get_node_or_null(player_path)
	if player != null and player.has_method("set_input_enabled"):
		player.call("set_input_enabled", enabled)
