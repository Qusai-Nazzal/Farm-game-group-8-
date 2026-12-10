extends CanvasLayer

@export_group("Temporary Display Data")
@export var placeholder_day: int = 1
@export var placeholder_time: String = "6:00 AM"
@export var placeholder_money: int = 100
@export var placeholder_tool: String = "Hoe"
@export var placeholder_inventory_hint: String = "Inventory"

@onready var _day_value: Label = %DayValue
@onready var _time_value: Label = %TimeValue
@onready var _money_value: Label = %MoneyValue
@onready var _selected_tool_value: Label = %SelectedToolValue
@onready var _inventory_hint: Label = %InventoryHint

func _ready() -> void:
	_connect_state_signals()
	set_day(placeholder_day)
	set_time(placeholder_time)
	set_money(placeholder_money)
	set_selected_tool(placeholder_tool)
	set_inventory_hint(placeholder_inventory_hint)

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
