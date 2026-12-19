extends CanvasLayer

signal pause_opened
signal pause_closed

const MAIN_MENU_SCENE_PATH := "res://scenes/main/MainMenu.tscn"

@export var player_path: NodePath = NodePath("../Farm/Player")
@export var inventory_menu_path: NodePath = NodePath("../InventoryMenu")
@export var shop_menu_path: NodePath = NodePath("../ShopMenu")
@export var day_summary_path: NodePath = NodePath("../DaySummary")
@export var dialogue_panel_path: NodePath = NodePath("../Farm/OliverService/DialoguePanel")
@export var save_service_path: NodePath = NodePath("../SaveService")
@export var close_action: StringName = &"pause_game"
@export var inventory_action: StringName = &"open_inventory"
@export var shop_action: StringName = &"open_shop"
@export var end_day_action: StringName = &"end_day"

var _transitioning: bool = false
var _confirming_return: bool = false

@onready var _root_view: VBoxContainer = %RootView
@onready var _confirm_view: VBoxContainer = %ConfirmView
@onready var _resume_button: Button = %ResumeButton
@onready var _save_game_button: Button = %SaveGameButton
@onready var _settings_button: Button = %SettingsButton
@onready var _settings_panel: SettingsPanel = %SettingsPanel
@onready var _return_button: Button = %ReturnToMenuButton
@onready var _confirm_return_button: Button = %ConfirmReturnButton
@onready var _cancel_return_button: Button = %CancelReturnButton
@onready var _feedback_label: Label = %FeedbackLabel
@onready var _confirm_text_label: Label = %ConfirmTextLabel
@onready var _panel: PanelContainer = $Root/Panel

var _panel_tween: Tween


func _set_panel_offsets(top: float, bottom: float) -> void:
	if _panel == null:
		return
	if _panel_tween != null and _panel_tween.is_valid():
		_panel_tween.kill()
	_panel_tween = create_tween()
	_panel_tween.set_parallel(true)
	_panel_tween.tween_property(_panel, "offset_top", top, 0.16)
	_panel_tween.tween_property(_panel, "offset_bottom", bottom, 0.16)

func _ready() -> void:
	visible = false
	_connect_buttons()
	_show_root_view()
	_set_feedback("")

func open_panel() -> void:
	if visible or _transitioning or _is_other_modal_open():
		return
	_show_root_view()
	_set_feedback("")
	visible = true
	_set_player_input_enabled(false)
	pause_opened.emit()

func close_panel(restore_player_input: bool = true) -> void:
	if not visible:
		return
	visible = false
	_confirming_return = false
	_transitioning = false
	_show_root_view()
	_set_all_buttons_enabled(true)
	if restore_player_input and not _is_other_modal_open():
		_set_player_input_enabled(true)
	pause_closed.emit()

func toggle_panel() -> void:
	if visible:
		close_panel()
	else:
		open_panel()

func is_open() -> bool:
	return visible

func _unhandled_input(event: InputEvent) -> void:
	if visible:
		if _settings_panel != null and _settings_panel.visible and event.is_action_pressed(close_action):
			_show_root_view()
			_set_feedback("")
			get_viewport().set_input_as_handled()
			return
		if event.is_action_pressed(close_action):
			if _confirming_return:
				_cancel_confirmation()
			else:
				close_panel(true)
			get_viewport().set_input_as_handled()
			return
		if event.is_action_pressed(inventory_action) or event.is_action_pressed(shop_action) or event.is_action_pressed(end_day_action):
			get_viewport().set_input_as_handled()
			return
	else:
		if event.is_action_pressed(close_action):
			if _is_other_modal_open():
				return
			open_panel()
			get_viewport().set_input_as_handled()

func _on_resume_pressed() -> void:
	close_panel(true)

func _on_save_game_pressed() -> void:
	if not visible or _transitioning or _confirming_return:
		return
	if GameManager.current_mode == GameManager.GameMode.COOP_CLIENT:
		_set_feedback("Only the host can save")
		return
	if GameManager.current_mode == GameManager.GameMode.COOP_HOST and not _has_second_player():
		_set_feedback("Second player has not joined yet")
		return
	var save_service := get_node_or_null(save_service_path) if not save_service_path.is_empty() else null
	if save_service == null or not save_service.has_method("save_game"):
		_set_feedback("Could not save game")
		return
	_set_all_buttons_enabled(false)
	var saved := bool(save_service.call("save_game"))
	_set_all_buttons_enabled(true)
	_set_feedback("Game saved" if saved else "Could not save game")

func _on_settings_pressed() -> void:
	if not visible or _transitioning or _confirming_return:
		return
	_set_feedback("")
	_show_settings_view()

func _on_settings_back_pressed() -> void:
	if _transitioning:
		return
	_show_root_view()
	_set_feedback("")

func _on_return_pressed() -> void:
	if not visible or _transitioning:
		return
	_confirming_return = true
	_show_confirm_view()
	_set_feedback("")
	if _confirm_text_label != null:
		if GameManager.current_mode == GameManager.GameMode.COOP_HOST:
			_confirm_text_label.text = "Returning to the menu will end the session for both players."
		elif GameManager.current_mode == GameManager.GameMode.COOP_CLIENT:
			_confirm_text_label.text = "Returning to the menu will disconnect you from the host."
		else:
			_confirm_text_label.text = "Unsaved progress will be lost."

func _on_cancel_return_pressed() -> void:
	_cancel_confirmation()

func _on_confirm_return_pressed() -> void:
	if not visible or _transitioning:
		return
	_transitioning = true
	_set_all_buttons_enabled(false)
	_set_feedback("")
	GameManager.disconnect_network()
	var result := get_tree().change_scene_to_file(MAIN_MENU_SCENE_PATH)
	if result != OK:
		_transitioning = false
		_set_all_buttons_enabled(true)
		_set_feedback("Could not return to menu")
		push_error("Failed to change scene to %s: %s" % [MAIN_MENU_SCENE_PATH, result])

func _cancel_confirmation() -> void:
	_confirming_return = false
	_show_root_view()
	_set_feedback("")

func _show_root_view() -> void:
	_confirming_return = false
	_set_panel_offsets(-152.0, 152.0)
	if _root_view != null:
		_root_view.visible = true
	if _confirm_view != null:
		_confirm_view.visible = false
	if _settings_panel != null:
		_settings_panel.visible = false
	if _resume_button != null and not _resume_button.disabled:
		_resume_button.call_deferred("grab_focus")

func _show_settings_view() -> void:
	_confirming_return = false
	# Grow to near-full height so the settings scroll (accessibility
	# + key bindings) gets a usable viewport; restored on root view.
	_set_panel_offsets(-170.0, 170.0)
	if _root_view != null:
		_root_view.visible = false
	if _confirm_view != null:
		_confirm_view.visible = false
	if _settings_panel != null:
		_settings_panel.visible = true
		_settings_panel.refresh()
		var first := _first_enabled_button(_settings_panel)
		if first != null:
			first.call_deferred("grab_focus")

func _first_enabled_button(node: Node) -> Button:
	if node == null:
		return null
	if node is Button:
		var b := node as Button
		return b if not b.disabled else null
	for child in node.get_children():
		var found := _first_enabled_button(child)
		if found != null:
			return found
	return null

func _show_confirm_view() -> void:
	_set_panel_offsets(-152.0, 152.0)
	if _root_view != null:
		_root_view.visible = false
	if _confirm_view != null:
		_confirm_view.visible = true
	if _cancel_return_button != null:
		_cancel_return_button.call_deferred("grab_focus")

func _set_all_buttons_enabled(enabled: bool) -> void:
	for button in [_resume_button, _save_game_button, _settings_button, _return_button, _confirm_return_button, _cancel_return_button]:
		if button != null:
			button.disabled = not enabled

func _set_feedback(text: String) -> void:
	if _feedback_label != null:
		_feedback_label.text = text

func _connect_buttons() -> void:
	if _resume_button != null and not _resume_button.pressed.is_connected(_on_resume_pressed):
		_resume_button.pressed.connect(_on_resume_pressed)
	if _save_game_button != null and not _save_game_button.pressed.is_connected(_on_save_game_pressed):
		_save_game_button.pressed.connect(_on_save_game_pressed)
	if _settings_button != null and not _settings_button.pressed.is_connected(_on_settings_pressed):
		_settings_button.pressed.connect(_on_settings_pressed)
	if _settings_panel != null and not _settings_panel.back_pressed.is_connected(_on_settings_back_pressed):
		_settings_panel.back_pressed.connect(_on_settings_back_pressed)
	if _return_button != null and not _return_button.pressed.is_connected(_on_return_pressed):
		_return_button.pressed.connect(_on_return_pressed)
	if _confirm_return_button != null and not _confirm_return_button.pressed.is_connected(_on_confirm_return_pressed):
		_confirm_return_button.pressed.connect(_on_confirm_return_pressed)
	if _cancel_return_button != null and not _cancel_return_button.pressed.is_connected(_on_cancel_return_pressed):
		_cancel_return_button.pressed.connect(_on_cancel_return_pressed)

func _is_other_modal_open() -> bool:
	for path in [inventory_menu_path, shop_menu_path, day_summary_path, dialogue_panel_path]:
		if path.is_empty():
			continue
		var modal := get_node_or_null(path)
		if modal != null and bool(modal.get("visible")):
			return true
	return false

func _has_second_player() -> bool:
	var farm := get_node_or_null("../Farm")
	if farm == null:
		return false
	for child in farm.get_children():
		if child is Player and child.get_multiplayer_authority() != 1:
			return true
	return false

func _set_player_input_enabled(enabled: bool) -> void:
	var player := GameManager.get_local_player()
	if player == null and not player_path.is_empty():
		player = get_node_or_null(player_path)
	if player != null and player.has_method("set_input_enabled"):
		player.call("set_input_enabled", enabled)
