extends CanvasLayer

signal summary_opened
signal summary_closed

@export var day_cycle_path: NodePath = NodePath("../Farm/DayCycleManager")
@export var day_summary_manager_path: NodePath = NodePath("../Farm/DaySummaryManager")
@export var objective_manager_path: NodePath = NodePath("../Farm/ObjectiveManager")
@export var player_path: NodePath = NodePath("../Farm/Player")
@export var inventory_menu_path: NodePath = NodePath("../InventoryMenu")
@export var shop_menu_path: NodePath = NodePath("../ShopMenu")
@export var pause_menu_path: NodePath = NodePath("../PauseMenu")
@export var dialogue_panel_path: NodePath = NodePath("../Farm/OliverService/DialoguePanel")
@export var close_action: StringName = &"pause_game"
@export var end_day_action: StringName = &"end_day"
@export var inventory_action: StringName = &"open_inventory"
@export var shop_action: StringName = &"open_shop"

var _confirming: bool = false
var _snapshot_day: int = 1
var _snapshot_harvests: int = 0
var _snapshot_sales_income: int = 0
var _snapshot_objective_text: String = "Harvest crops: 0 / 5"

@onready var _day_label: Label = %DayLabel
@onready var _harvest_label: Label = %HarvestLabel
@onready var _sales_label: Label = %SalesLabel
@onready var _objective_label: Label = %ObjectiveLabel
@onready var _feedback_label: Label = %FeedbackLabel
@onready var _continue_button: Button = %ContinueButton
@onready var _panel: PanelContainer = $Root/Panel

var _reveal_rows: Array = []
var _reveal_tween: Tween

func _ready() -> void:
	visible = false
	if _continue_button != null and not _continue_button.pressed.is_connected(_on_continue_pressed):
		_continue_button.pressed.connect(_on_continue_pressed)
	for row_path in ["Root/Panel/Margin/Body/DayLabel", "Root/Panel/Margin/Body/HarvestRow", "Root/Panel/Margin/Body/SalesRow", "Root/Panel/Margin/Body/ObjectiveRow"]:
		var row := get_node_or_null(row_path) as Control
		if row != null:
			_reveal_rows.append(row)
	_connect_day_cycle()

func open_panel() -> void:
	if visible or _confirming or _is_pause_open() or _is_dialogue_open():
		return
	_close_other_modals()
	_capture_snapshot()
	visible = true
	_set_player_input_enabled(false)
	_refresh_labels_from_snapshot()
	_set_feedback("")
	_play_reveal()
	if _continue_button != null:
		_continue_button.call_deferred("grab_focus")
	summary_opened.emit()

func _play_reveal() -> void:
	if _reveal_tween != null and _reveal_tween.is_valid():
		_reveal_tween.kill()
	_reveal_tween = create_tween()
	if _panel != null:
		_panel.modulate.a = 0.0
		_reveal_tween.tween_property(_panel, "modulate:a", 1.0, 0.15)
	for i in _reveal_rows.size():
		var row := _reveal_rows[i] as Control
		if row == null:
			continue
		row.modulate.a = 0.0
		_reveal_tween.parallel().tween_property(row, "modulate:a", 1.0, 0.16).set_delay(0.06 + float(i) * 0.09)

func close_panel(restore_player_input: bool = true) -> void:
	if not visible:
		return
	visible = false
	_confirming = false
	if _continue_button != null:
		_continue_button.disabled = false
	if restore_player_input:
		_set_player_input_enabled(true)
	summary_closed.emit()

func is_open() -> bool:
	return visible

func _on_end_day_requested() -> void:
	open_panel()

func _on_day_advanced(_new_day: int) -> void:
	if visible:
		close_panel(true)

func _on_continue_pressed() -> void:
	if not visible or _confirming:
		return
	_confirming = true
	if _continue_button != null:
		_continue_button.disabled = true

	if GameManager.current_mode == GameManager.GameMode.COOP_CLIENT:
		if not GameManager.session_ready:
			_confirming = false
			if _continue_button != null:
				_continue_button.disabled = false
			_set_feedback("Still connecting...")
			return
		var client_cycle := _get_day_cycle()
		if client_cycle != null:
			client_cycle.rpc_id(1, "request_advance_day", _snapshot_day, GameManager.session_token)
		return

	var cycle := _get_day_cycle()
	var advanced := false
	if cycle != null and cycle.has_method("advance_to_next_day"):
		advanced = bool(cycle.call("advance_to_next_day"))

	if advanced:
		close_panel(true)
	else:
		_confirming = false
		if _continue_button != null:
			_continue_button.disabled = false
		_set_feedback("Could not advance day")

func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed(close_action):
		close_panel(true)
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed(end_day_action) or event.is_action_pressed(inventory_action) or event.is_action_pressed(shop_action):
		get_viewport().set_input_as_handled()
		return

func _capture_snapshot() -> void:
	var cycle := _get_day_cycle()
	_snapshot_day = int(cycle.call("get_day")) if cycle != null and cycle.has_method("get_day") else 1

	var summary_manager := _get_day_summary_manager()
	_snapshot_harvests = int(summary_manager.call("get_daily_harvest_count")) if summary_manager != null and summary_manager.has_method("get_daily_harvest_count") else 0
	_snapshot_sales_income = int(summary_manager.call("get_daily_sales_income")) if summary_manager != null and summary_manager.has_method("get_daily_sales_income") else 0

	var objective_manager := _get_objective_manager()
	if objective_manager != null and objective_manager.has_method("get_progress_text"):
		_snapshot_objective_text = str(objective_manager.call("get_progress_text"))
		if objective_manager.has_method("is_completed") and bool(objective_manager.call("is_completed")):
			_snapshot_objective_text += " complete"
	else:
		_snapshot_objective_text = "Harvest crops: 0 / 5"

func _refresh_labels_from_snapshot() -> void:
	if _day_label != null:
		_day_label.text = "Day %d complete" % _snapshot_day
	if _harvest_label != null:
		_harvest_label.text = "Crops harvested: %d" % _snapshot_harvests
	if _sales_label != null:
		_sales_label.text = "Money earned from sales: %dg" % _snapshot_sales_income
	if _objective_label != null:
		_objective_label.text = _snapshot_objective_text

func _set_feedback(text: String) -> void:
	if _feedback_label != null:
		_feedback_label.text = text

func _connect_day_cycle() -> void:
	var cycle := _get_day_cycle()
	if cycle != null and cycle.has_signal("end_day_requested"):
		var callable := Callable(self, "_on_end_day_requested")
		if not cycle.is_connected("end_day_requested", callable):
			cycle.connect("end_day_requested", callable)
	if cycle != null and cycle.has_signal("day_advanced"):
		var advanced_callable := Callable(self, "_on_day_advanced")
		if not cycle.is_connected("day_advanced", advanced_callable):
			cycle.connect("day_advanced", advanced_callable)

func _close_other_modals() -> void:
	for path in [inventory_menu_path, shop_menu_path]:
		if path.is_empty():
			continue
		var modal := get_node_or_null(path)
		if modal != null and bool(modal.get("visible")) and modal.has_method("close_panel"):
			modal.call("close_panel", false)

func _get_day_cycle() -> Node:
	if day_cycle_path.is_empty():
		return null
	return get_node_or_null(day_cycle_path)

func _get_day_summary_manager() -> Node:
	if day_summary_manager_path.is_empty():
		return null
	return get_node_or_null(day_summary_manager_path)

func _get_objective_manager() -> Node:
	if objective_manager_path.is_empty():
		return null
	return get_node_or_null(objective_manager_path)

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

func _set_player_input_enabled(enabled: bool) -> void:
	var player := GameManager.get_local_player()
	if player == null and not player_path.is_empty():
		player = get_node_or_null(player_path)
	if player != null and player.has_method("set_input_enabled"):
		player.call("set_input_enabled", enabled)
