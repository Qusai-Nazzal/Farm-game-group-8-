extends CanvasLayer

@export_group("Temporary Display Data")
@export var placeholder_day: int = 1
@export var placeholder_time: String = "6:00 AM"
@export var placeholder_money: int = 100
@export var placeholder_tool: String = "Hoe"
@export var placeholder_inventory_hint: String = "I"

@export_group("Gameplay References")
@export var inventory_path: NodePath = NodePath("../Farm/Player/PlayerInventory")
@export var economy_path: NodePath = NodePath("../Farm/EconomyManager")
@export var day_cycle_path: NodePath = NodePath("../Farm/DayCycleManager")
@export var farming_manager_path: NodePath = NodePath("../Farm/FarmingManager")
@export var objective_manager_path: NodePath = NodePath("../Farm/ObjectiveManager")
@export var save_service_path: NodePath = NodePath("../SaveService")

@onready var _day_value: Label = %DayValue
@onready var _time_value: Label = %TimeValue
@onready var _money_value: Label = %MoneyValue
@onready var _selected_tool_value: Label = %SelectedToolValue
@onready var _inventory_hint: Label = %InventoryHint
@onready var _objective_caption: Label = %ObjectiveCaption
@onready var _objective_label: Label = %ObjectiveLabel
@onready var _feedback_label: Label = %FeedbackLabel

var _hotbar_slots: Array[Node] = []
var _economy: Node
var _day_cycle: Node
var _objective_manager: Node
var _farming_manager: Node
var _save_service: Node
var _bound_inventory: Node
var _feedback_timer: Timer
var _feedback_panel: PanelContainer

func _ready() -> void:
	_setup_feedback_timer()
	_find_hotbar_slots()
	_connect_state_signals()
	_connect_inventory_signals()
	if not get_tree().node_added.is_connected(_on_node_added):
		get_tree().node_added.connect(_on_node_added)
	_connect_economy_signals()
	_connect_objective_signals()
	_connect_farming_signals()
	_connect_save_signals()
	set_day(_get_initial_day())
	set_time(_get_initial_time_string())
	set_money(_get_initial_money())
	set_selected_tool(placeholder_tool)
	set_inventory_hint(placeholder_inventory_hint)
	_refresh_selected_from_inventory()
	_sync_objective_from_manager()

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
	_bind_inventory_signals()

func _bind_inventory_signals() -> void:
	var inventory := _get_inventory()
	if inventory == _bound_inventory:
		return
	if _bound_inventory != null and is_instance_valid(_bound_inventory):
		var old_selected := Callable(self, "_on_inventory_selected_slot_changed")
		if _bound_inventory.is_connected("selected_slot_changed", old_selected):
			_bound_inventory.disconnect("selected_slot_changed", old_selected)
		var old_changed := Callable(self, "_refresh_selected_from_inventory")
		if _bound_inventory.is_connected("inventory_changed", old_changed):
			_bound_inventory.disconnect("inventory_changed", old_changed)
	_bound_inventory = inventory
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

func _on_node_added(node: Node) -> void:
	if node is Player:
		# Player._ready (which joins the local_player group) runs after
		# node_added; rebind next frame when group resolution is valid.
		await get_tree().process_frame
		if not is_inside_tree():
			return
		_bind_inventory_signals()
		_refresh_selected_from_inventory()

func _connect_economy_signals() -> void:
	_economy = get_node_or_null(economy_path) if not economy_path.is_empty() else null
	if _economy != null and _economy.has_signal("money_changed"):
		var money_callable := Callable(self, "set_money")
		if not _economy.is_connected("money_changed", money_callable):
			_economy.connect("money_changed", money_callable)

func _get_initial_money() -> int:
	if _economy != null and _economy.has_method("get_money"):
		return int(_economy.call("get_money"))
	if economy_path.is_empty():
		return placeholder_money
	var economy := get_node_or_null(economy_path)
	if economy != null and economy.has_method("get_money"):
		_economy = economy
		return int(economy.call("get_money"))
	return placeholder_money

func _get_initial_day() -> int:
	var day_cycle := _resolve_day_cycle()
	if day_cycle != null and day_cycle.has_method("get_day"):
		return int(day_cycle.call("get_day"))
	return placeholder_day

func _get_initial_time_string() -> String:
	var day_cycle := _resolve_day_cycle()
	if day_cycle != null and day_cycle.has_method("get_time_string"):
		return str(day_cycle.call("get_time_string"))
	return placeholder_time

func _resolve_day_cycle() -> Node:
	if _day_cycle == null and not day_cycle_path.is_empty():
		_day_cycle = get_node_or_null(day_cycle_path)
	return _day_cycle

func _setup_feedback_timer() -> void:
	_feedback_panel = get_node_or_null("HUDRoot/FeedbackPanel") as PanelContainer
	if _feedback_panel != null:
		_feedback_panel.visible = false
	_feedback_timer = Timer.new()
	_feedback_timer.wait_time = 2.5
	_feedback_timer.one_shot = true
	_feedback_timer.timeout.connect(_clear_feedback)
	add_child(_feedback_timer)

func _connect_farming_signals() -> void:
	var manager := _resolve_farming_manager()
	if manager == null:
		return
	if manager.has_signal("action_completed"):
		var completed_callable := Callable(self, "_on_farming_action_completed")
		if not manager.is_connected("action_completed", completed_callable):
			manager.connect("action_completed", completed_callable)
	if manager.has_signal("action_failed"):
		var failed_callable := Callable(self, "_on_farming_action_failed")
		if not manager.is_connected("action_failed", failed_callable):
			manager.connect("action_failed", failed_callable)

func _connect_save_signals() -> void:
	if save_service_path.is_empty():
		return
	_save_service = get_node_or_null(save_service_path)
	if _save_service != null and _save_service.has_signal("save_load_failed"):
		var failed_callable := Callable(self, "_on_save_load_failed")
		if not _save_service.is_connected("save_load_failed", failed_callable):
			_save_service.connect("save_load_failed", failed_callable)

func _on_save_load_failed() -> void:
	_show_feedback("Save could not be loaded")

func _resolve_farming_manager() -> Node:
	if _farming_manager == null and not farming_manager_path.is_empty():
		_farming_manager = get_node_or_null(farming_manager_path)
	return _farming_manager

func _on_farming_action_completed(action: StringName, _cell: Vector2i) -> void:
	match action:
		FarmingManager.ACTION_TILL:
			_show_feedback("Soil prepared")
		FarmingManager.ACTION_PLANT:
			_show_feedback("Seeds planted")
		FarmingManager.ACTION_WATER:
			_show_feedback("Crop watered")
		FarmingManager.ACTION_HARVEST:
			_show_feedback("Crop harvested")

func _on_farming_action_failed(action: StringName, _cell: Vector2i, reason: int) -> void:
	if action == FarmingManager.ACTION_BUY or action == FarmingManager.ACTION_SELL:
		return
	_show_feedback(_failure_message(action, reason))

func _failure_message(action: StringName, reason: int) -> String:
	match reason:
		FarmingManager.Result.OUT_OF_BOUNDS:
			return "Out of bounds"
		FarmingManager.Result.NOT_FARMABLE:
			match action:
				FarmingManager.ACTION_TILL:
					return "Cannot till here"
				FarmingManager.ACTION_PLANT:
					return "Cannot plant here"
				FarmingManager.ACTION_WATER:
					return "Cannot water here"
				FarmingManager.ACTION_HARVEST:
					return "No crop here"
				_:
					return "Cannot do that"
		FarmingManager.Result.NOT_TILLED:
			return "Soil is not tilled"
		FarmingManager.Result.ALREADY_TILLED:
			return "Soil already prepared"
		FarmingManager.Result.CELL_OCCUPIED:
			return "Already planted"
		FarmingManager.Result.NO_CROP:
			return "No crop here"
		FarmingManager.Result.NOT_MATURE:
			return "Crop is not ready yet"
		FarmingManager.Result.ALREADY_WATERED:
			return "Already watered"
		FarmingManager.Result.INVALID_CROP:
			return "Invalid crop"
		FarmingManager.Result.INVALID_ACTOR:
			return "Action failed"
		FarmingManager.Result.OUT_OF_REACH:
			return "Out of reach"
		FarmingManager.Result.MISSING_ITEM:
			match action:
				FarmingManager.ACTION_TILL:
					return "Select the hoe"
				FarmingManager.ACTION_PLANT:
					return "Select seeds first"
				FarmingManager.ACTION_WATER:
					return "Select the watering can"
				_:
					return "Missing item"
		FarmingManager.Result.INVENTORY_FULL:
			return "Inventory is full"
		FarmingManager.Result.WRONG_TOOL:
			return "Wrong tool selected"
		FarmingManager.Result.NO_SELECTED_ITEM:
			return "Select an item first"
		_:
			return "Action failed"

func _show_feedback(text: String) -> void:
	if _feedback_label != null:
		_feedback_label.text = text
	if _feedback_panel != null:
		_feedback_panel.visible = true
	if _feedback_timer != null:
		_feedback_timer.start()

func _clear_feedback() -> void:
	if _feedback_label != null:
		_feedback_label.text = ""
	if _feedback_panel != null:
		_feedback_panel.visible = false

func _connect_objective_signals() -> void:
	var manager := _resolve_objective_manager()
	if manager == null:
		return
	if manager.has_signal("objective_progress_changed"):
		var progress_callable := Callable(self, "_on_objective_progress_changed")
		if not manager.is_connected("objective_progress_changed", progress_callable):
			manager.connect("objective_progress_changed", progress_callable)
	if manager.has_signal("objective_completed"):
		var completed_callable := Callable(self, "_on_objective_completed")
		if not manager.is_connected("objective_completed", completed_callable):
			manager.connect("objective_completed", completed_callable)

func _resolve_objective_manager() -> Node:
	if _objective_manager == null and not objective_manager_path.is_empty():
		_objective_manager = get_node_or_null(objective_manager_path)
	return _objective_manager

func _sync_objective_from_manager() -> void:
	var manager := _resolve_objective_manager()
	if manager == null or not manager.has_method("get_progress_text"):
		_objective_caption.text = "OBJECTIVE"
		_objective_label.text = "Harvest crops: 0 / 5"
		return
	var progress_text := str(manager.call("get_progress_text"))
	var completed := false
	var reward_money := 0
	if manager.has_method("is_completed"):
		completed = bool(manager.call("is_completed"))
	if manager.has_method("get_reward_money"):
		reward_money = int(manager.call("get_reward_money"))
	if completed:
		_objective_caption.text = "OBJECTIVE COMPLETE"
		_objective_label.text = "%s +%dg" % [progress_text, reward_money]
	else:
		_objective_caption.text = "OBJECTIVE"
		_objective_label.text = progress_text

func _on_objective_progress_changed(_objective_id: StringName, _current: int, _target: int) -> void:
	_sync_objective_from_manager()

func _on_objective_completed(_objective_id: StringName, _reward_money: int) -> void:
	_sync_objective_from_manager()

func _on_inventory_selected_slot_changed(_slot_index: int) -> void:
	_refresh_selected_from_inventory()

func _refresh_selected_from_inventory() -> void:
	var inventory := _get_inventory()
	if inventory == null:
		_refresh_hotbar(null, [], -1)
		set_selected_tool(placeholder_tool)
		return

	var selected_index := -1
	var hotbar_snapshot: Array = []
	var selected_item_id: StringName = &""
	var selected_count := 0
	var selected_definition = null
	if inventory.has_method("get_hotbar_snapshot"):
		hotbar_snapshot = inventory.call("get_hotbar_snapshot")
	if inventory.has_method("get_selected_slot_index"):
		selected_index = int(inventory.call("get_selected_slot_index"))
	if inventory.has_method("get_selected_item_id"):
		selected_item_id = StringName(inventory.call("get_selected_item_id"))
	if inventory.has_method("get_selected_count"):
		selected_count = int(inventory.call("get_selected_count"))
	if inventory.has_method("get_selected_item"):
		selected_definition = inventory.call("get_selected_item")

	_refresh_hotbar(inventory, hotbar_snapshot, selected_index)

	if selected_item_id == &"" or selected_definition == null:
		set_selected_tool("None" if selected_item_id == &"" else str(selected_item_id))
		return
	var display_text := str(selected_definition.display_name)
	if selected_count > 1:
		display_text += " ×%d" % selected_count
	set_selected_tool(display_text)

func _refresh_hotbar(inventory: Node, hotbar_snapshot: Array, selected_index: int) -> void:
	if _hotbar_slots.is_empty():
		_find_hotbar_slots()
	var database = inventory.get("database") if inventory != null else null
	for index in _hotbar_slots.size():
		var slot_node := _hotbar_slots[index]
		var snapshot: Dictionary = {"item_id": &"", "quantity": 0}
		if index < hotbar_snapshot.size() and hotbar_snapshot[index] is Dictionary:
			snapshot = hotbar_snapshot[index]
		var item_id := StringName(snapshot.get("item_id", &""))
		var definition = null
		if database != null and database.has_method("get_item"):
			definition = database.call("get_item", item_id)
		slot_node.call("set_slot", snapshot, definition, index == selected_index, str(index + 1))

func _find_hotbar_slots() -> void:
	_hotbar_slots.clear()
	var row := get_node_or_null("HUDRoot/BottomBar/HotbarPanel/HotbarMargin/HotbarRow") as Node
	if row == null:
		return
	for child in row.get_children():
		if child.has_method("set_slot"):
			_hotbar_slots.append(child)

func _get_inventory() -> Node:
	var local_player := GameManager.get_local_player()
	if local_player != null:
		var inventory := local_player.get_node_or_null("PlayerInventory")
		if inventory != null:
			return inventory
	if inventory_path.is_empty():
		return null
	return get_node_or_null(inventory_path)
