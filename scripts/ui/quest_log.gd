extends CanvasLayer
## Quest/objective log (Phase F3), mirroring CraftingMenu patterns:
## read-only display of ObjectiveManager state, J toggles, Esc closes,
## modal exclusivity with inventory/shop/crafting/dialogue/pause.

signal quest_log_opened
signal quest_log_closed

@export var objective_manager_path: NodePath = NodePath("../Farm/ObjectiveManager")
@export var player_path: NodePath = NodePath("../Farm/Player")
@export var inventory_menu_path: NodePath = NodePath("../InventoryMenu")
@export var shop_menu_path: NodePath = NodePath("../ShopMenu")
@export var crafting_menu_path: NodePath = NodePath("../CraftingMenu")
@export var day_summary_path: NodePath = NodePath("../DaySummary")
@export var pause_menu_path: NodePath = NodePath("../PauseMenu")
@export var dialogue_panel_path: NodePath = NodePath("../Farm/OliverService/DialoguePanel")
@export var close_action: StringName = &"pause_game"
@export var toggle_action: StringName = &"open_quests"

var _open_tween: Tween

@onready var _rows_box: VBoxContainer = %RowsBox
@onready var _close_button: Button = %CloseButton
@onready var _panel: PanelContainer = $Root/Panel

func _ready() -> void:
	visible = false
	if _close_button != null and not _close_button.pressed.is_connected(close_panel):
		_close_button.pressed.connect(func() -> void: close_panel())
	_connect_objective_signals()
	_connect_self_close_signals()

func open_panel() -> void:
	if visible or _is_day_summary_open() or _is_pause_open() or _is_dialogue_open() or _is_inventory_open() or _is_shop_open() or _is_crafting_open():
		return
	if GameManager.current_mode == GameManager.GameMode.COOP_CLIENT and not GameManager.session_ready:
		return
	visible = true
	if _panel != null:
		_panel.modulate.a = 0.0
		if _open_tween != null and _open_tween.is_valid():
			_open_tween.kill()
		_open_tween = create_tween()
		_open_tween.tween_property(_panel, "modulate:a", 1.0, 0.14)
	refresh_quest_log()
	if _close_button != null:
		_close_button.call_deferred("grab_focus")
	_set_player_input_enabled(false)
	quest_log_opened.emit()

func close_panel(restore_player_input: bool = true) -> void:
	if not visible:
		return
	visible = false
	if restore_player_input:
		_set_player_input_enabled(true)
	quest_log_closed.emit()

func is_open() -> bool:
	return visible

func refresh_quest_log() -> void:
	if _rows_box == null:
		return
	for child in _rows_box.get_children():
		_rows_box.remove_child(child)
		child.queue_free()
	var manager := _get_objective_manager()
	if manager == null:
		var empty := Label.new()
		empty.text = "No objectives yet."
		empty.theme_type_variation = &"Caption"
		empty.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_rows_box.add_child(empty)
		return
	for def_v in manager.call("get_definitions"):
		var def := def_v as ObjectiveDefinition
		if def == null:
			continue
		var state: Dictionary = manager.call("get_objective_state", def.objective_id)
		_add_row(def, state)

func _add_row(def: ObjectiveDefinition, state: Dictionary) -> void:
	var completed: bool = bool(state.get("completed", false))
	var progress: int = int(state.get("progress", 0))
	var card := PanelContainer.new()
	card.theme_type_variation = &"Card"
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if completed:
		card.modulate = Color(0.85, 0.85, 0.8)
	_rows_box.add_child(card)
	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_left", 6)
	margin.add_theme_constant_override("margin_right", 6)
	margin.add_theme_constant_override("margin_top", 4)
	margin.add_theme_constant_override("margin_bottom", 4)
	card.add_child(margin)
	var body := VBoxContainer.new()
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_theme_constant_override("separation", 1)
	margin.add_child(body)
	var head_row := HBoxContainer.new()
	head_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head_row.add_theme_constant_override("separation", 8)
	body.add_child(head_row)
	var name_label := Label.new()
	name_label.text = def.display_name
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head_row.add_child(name_label)
	var progress_label := Label.new()
	progress_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if completed:
		progress_label.text = "Complete ✓ +%dg" % def.reward_money
	else:
		progress_label.text = "%d / %d" % [progress, def.target_count]
	head_row.add_child(progress_label)
	if def.description != "":
		var desc_label := Label.new()
		desc_label.text = def.description
		desc_label.theme_type_variation = &"Caption"
		desc_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		desc_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		body.add_child(desc_label)

func _unhandled_input(event: InputEvent) -> void:
	if visible:
		if event.is_action_pressed(close_action) or event.is_action_pressed(toggle_action):
			close_panel()
			get_viewport().set_input_as_handled()
	else:
		if event.is_action_pressed(toggle_action):
			open_panel()
			get_viewport().set_input_as_handled()

func _connect_objective_signals() -> void:
	var manager := _get_objective_manager()
	if manager == null:
		return
	if manager.has_signal("objective_progress_changed") and not manager.is_connected("objective_progress_changed", _on_objective_progress_changed):
		manager.connect("objective_progress_changed", _on_objective_progress_changed)
	if manager.has_signal("objective_completed") and not manager.is_connected("objective_completed", _on_objective_completed):
		manager.connect("objective_completed", _on_objective_completed)

func _connect_self_close_signals() -> void:
	for path_str in [inventory_menu_path, shop_menu_path, crafting_menu_path]:
		var other := get_node_or_null(path_str)
		if other == null:
			continue
		for sig_name in ["inventory_opened", "shop_opened", "crafting_opened"]:
			if other.has_signal(sig_name) and not other.is_connected(sig_name, _on_other_menu_opened):
				other.connect(sig_name, _on_other_menu_opened)

func _on_other_menu_opened() -> void:
	if visible:
		close_panel(false)

func _on_objective_progress_changed(_id: StringName, _current: int, _target: int) -> void:
	if visible:
		refresh_quest_log()

func _on_objective_completed(_id: StringName, _reward: int) -> void:
	if visible:
		refresh_quest_log()

func _get_objective_manager() -> Node:
	return get_node_or_null(objective_manager_path)

func _is_inventory_open() -> bool:
	var node := get_node_or_null(inventory_menu_path)
	return node != null and bool(node.get("visible"))

func _is_shop_open() -> bool:
	var node := get_node_or_null(shop_menu_path)
	return node != null and bool(node.get("visible"))

func _is_crafting_open() -> bool:
	var node := get_node_or_null(crafting_menu_path)
	return node != null and bool(node.get("visible"))

func _is_day_summary_open() -> bool:
	var node := get_node_or_null(day_summary_path)
	return node != null and bool(node.get("visible"))

func _is_pause_open() -> bool:
	var node := get_node_or_null(pause_menu_path)
	return node != null and bool(node.get("visible"))

func _is_dialogue_open() -> bool:
	var node := get_node_or_null(dialogue_panel_path)
	return node != null and bool(node.get("visible"))

func _set_player_input_enabled(enabled: bool) -> void:
	var player := GameManager.get_local_player()
	if player == null and not player_path.is_empty():
		player = get_node_or_null(player_path)
	if player != null and player.has_method("set_input_enabled"):
		player.call("set_input_enabled", enabled)
