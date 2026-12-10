extends CanvasLayer

@export_group("Temporary Display Data")
@export var placeholder_day: int = 1
@export var placeholder_time: String = "6:00 AM"
@export var placeholder_money: int = 100
@export var placeholder_tool: String = "Hoe"
@export var placeholder_inventory_hint: String = "Inventory"

@export_group("Gameplay References")
@export var inventory_path: NodePath = NodePath("../Farm/Player/PlayerInventory")

@onready var _day_value: Label = %DayValue
@onready var _time_value: Label = %TimeValue
@onready var _money_value: Label = %MoneyValue
@onready var _selected_tool_value: Label = %SelectedToolValue
@onready var _inventory_hint: Label = %InventoryHint

func _ready() -> void:
	_connect_state_signals()
	_connect_inventory_signals()
	set_day(placeholder_day)
	set_time(placeholder_time)
	set_money(placeholder_money)
	set_selected_tool(placeholder_tool)
	set_inventory_hint(placeholder_inventory_hint)
	_refresh_selected_from_inventory()

func set_day(value: int) -> void:
	_day_value.text = str(value)

func set_time(value: String) -> void:
	_time_value.text = value

func set_money(value: int) -> void:
	_money_value.text = "%d g" % value

func set_selected_tool(tool_name: String) -> void:
	_selected_tool_value.text = tool_name

func set_inventory_hint(text: String) -> void:
	_inventory_hint.text = text

func _connect_state_signals() -> void:
	if not SignalBus.day_changed.is_connected(set_day):
		SignalBus.day_changed.connect(set_day)
	if not SignalBus.time_changed.is_connected(set_time):
		SignalBus.time_changed.connect(set_time)
	if not SignalBus.money_changed.is_connected(set_money):
		SignalBus.money_changed.connect(set_money)
	if not SignalBus.inventory_updated.is_connected(_refresh_selected_from_inventory):
		SignalBus.inventory_updated.connect(_refresh_selected_from_inventory)

func _connect_inventory_signals() -> void:
	if inventory_path.is_empty():
		return
	var inventory := get_node_or_null(inventory_path)
	if inventory == null:
		return
	if inventory.has_signal("selected_slot_changed"):
		var selected_callable := Callable(self, "_on_inventory_selected_slot_changed")
		if not inventory.is_connected("selected_slot_changed", selected_callable):
			inventory.connect("selected_slot_changed", selected_callable)
	if inventory.has_signal("inventory_changed"):
		var changed_callable := Callable(self, "_refresh_selected_from_inventory")
		if not inventory.is_connected("inventory_changed", changed_callable):
			inventory.connect("inventory_changed", changed_callable)

func _on_inventory_selected_slot_changed(_slot_index: int) -> void:
	_refresh_selected_from_inventory()

func _refresh_selected_from_inventory() -> void:
	if inventory_path.is_empty():
		return
	var inventory := get_node_or_null(inventory_path)
	if inventory == null or not inventory.has_method("get_selected_item_id"):
		return
	var item_id := StringName(inventory.call("get_selected_item_id"))
	if item_id == &"":
		set_selected_tool("None")
		return
	var display_name := str(item_id)
	if inventory.has_method("get_selected_item"):
		var selected_item = inventory.call("get_selected_item")
		if selected_item != null:
			display_name = str(selected_item.display_name)
	set_selected_tool(display_name)
