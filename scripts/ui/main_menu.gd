extends Control

const GAME_SCENE_PATH := "res://scenes/main/Main.tscn"

var _transitioning: bool = false
var _confirming_new_game: bool = false
var _join_in_progress: bool = false

@onready var _root_view: VBoxContainer = %RootView
@onready var _confirm_view: VBoxContainer = %ConfirmView
@onready var _new_game_button: Button = %NewGameButton
@onready var _continue_button: Button = %ContinueButton
@onready var _quit_button: Button = %QuitButton
@onready var _settings_button: Button = %SettingsButton
@onready var _settings_panel: SettingsPanel = %SettingsPanel
@onready var _confirm_new_game_button: Button = %ConfirmNewGameButton
@onready var _cancel_new_game_button: Button = %CancelNewGameButton
@onready var _feedback_label: Label = %FeedbackLabel
@onready var _multiplayer_view: VBoxContainer = %MultiplayerView
@onready var _multiplayer_button: Button = %MultiplayerButton
@onready var _host_button: Button = %HostButton
@onready var _join_button: Button = %JoinButton
@onready var _mp_back_button: Button = %MpBackButton
@onready var _address_edit: LineEdit = %AddressEdit

func _ready() -> void:
	_connect_buttons()
	_connect_session_signals()
	_show_root_view()
	_refresh_continue_button()
	if not GameManager.menu_feedback_message.is_empty():
		_set_feedback(GameManager.menu_feedback_message)
		GameManager.menu_feedback_message = ""
	else:
		_set_feedback("")

func _unhandled_input(event: InputEvent) -> void:
	if not (event.is_action_pressed("ui_cancel") or event.is_action_pressed("pause_game")):
		return
	if _multiplayer_view != null and _multiplayer_view.visible:
		_on_mp_back_pressed()
		get_viewport().set_input_as_handled()
		return
	if _transitioning:
		return
	if _settings_panel != null and _settings_panel.visible:
		_show_root_view()
		_set_feedback("")
		get_viewport().set_input_as_handled()
	elif _confirming_new_game:
		_cancel_confirmation()
		get_viewport().set_input_as_handled()

func _on_new_game_pressed() -> void:
	if _transitioning or _confirming_new_game:
		return
	_set_feedback("")
	if SaveService.has_save_file():
		_confirming_new_game = true
		_show_confirm_view()
		return
	_start_game(false)

func _on_continue_pressed() -> void:
	if _transitioning or _confirming_new_game:
		return
	var kind := SaveService.peek_save_kind()
	if kind == SaveService.MODE_MULTIPLAYER:
		if GameManager.start_host() != OK:
			_set_feedback("Could not start host (port %d may be in use)" % GameManager.MULTIPLAYER_PORT)
			return
		_set_feedback("")
		_start_game(true)
		return
	if kind != SaveService.MODE_SINGLE or not SaveService.validate_save_file():
		_set_feedback("Save file is invalid" if SaveService.has_save_file() else "No save found")
		_refresh_continue_button()
		return
	_set_feedback("")
	_start_game(true)

func _on_settings_pressed() -> void:
	if _transitioning or _confirming_new_game:
		return
	_set_feedback("")
	_show_settings_view()

func _on_settings_back_pressed() -> void:
	if _transitioning:
		return
	_show_root_view()
	_set_feedback("")

func _on_multiplayer_pressed() -> void:
	if _transitioning or _confirming_new_game or _join_in_progress:
		return
	_set_feedback("")
	_show_multiplayer_view()

func _on_mp_back_pressed() -> void:
	if _join_in_progress:
		_cancel_join()
		return
	if _transitioning:
		return
	_show_root_view()
	_set_feedback("")

func _on_host_pressed() -> void:
	if _transitioning or _join_in_progress or _confirming_new_game:
		return
	var err := GameManager.start_host()
	if err != OK:
		_set_feedback("Could not start host (port %d may be in use)" % GameManager.MULTIPLAYER_PORT)
		return
	_set_feedback("")
	_start_game(false)

func _on_join_pressed() -> void:
	if _transitioning or _join_in_progress or _confirming_new_game:
		return
	var address := _address_edit.text.strip_edges() if _address_edit != null else ""
	if address.is_empty():
		_set_feedback("Enter a server address")
		return
	var err := GameManager.start_client(address)
	if err != OK:
		_set_feedback("Could not connect to host")
		return
	_join_in_progress = true
	_transitioning = true
	_set_all_buttons_enabled(false)
	_set_mp_buttons_enabled(false)
	_set_feedback("Connecting...")

func _on_connection_succeeded() -> void:
	if not _join_in_progress:
		return
	_join_in_progress = false
	if _address_edit != null:
		_address_edit.editable = true
	_set_feedback("")
	_start_game(false)

func _on_connection_failed() -> void:
	if not _join_in_progress:
		return
	_join_in_progress = false
	_transitioning = false
	_set_all_buttons_enabled(true)
	_set_mp_buttons_enabled(true)
	_set_feedback("Could not connect to host")

func _on_server_disconnected() -> void:
	if _join_in_progress:
		_on_connection_failed()
		return
	_set_feedback("Connection to host lost")

func _cancel_join() -> void:
	GameManager.disconnect_network()
	_join_in_progress = false
	_transitioning = false
	_set_all_buttons_enabled(true)
	_set_mp_buttons_enabled(true)
	_set_feedback("")
	_show_root_view()

func _on_quit_pressed() -> void:
	if _transitioning:
		return
	_transitioning = true
	get_tree().quit()

func _on_confirm_new_game_pressed() -> void:
	if _transitioning or not _confirming_new_game:
		return
	_confirming_new_game = false
	_show_root_view()
	_start_game(false)

func _on_cancel_new_game_pressed() -> void:
	if _transitioning:
		return
	_cancel_confirmation()

func _start_game(load_save: bool) -> void:
	_transitioning = true
	_set_all_buttons_enabled(false)
	GameManager.pending_load = load_save
	var result := get_tree().change_scene_to_file(GAME_SCENE_PATH)
	if result != OK:
		_transitioning = false
		GameManager.pending_load = false
		_set_all_buttons_enabled(true)
		_set_feedback("Could not start game")
		push_error("Failed to change scene to %s: %s" % [GAME_SCENE_PATH, result])

func _cancel_confirmation() -> void:
	_confirming_new_game = false
	_show_root_view()
	_set_feedback("")

func _show_root_view() -> void:
	_confirming_new_game = false
	if _root_view != null:
		_root_view.visible = true
	if _confirm_view != null:
		_confirm_view.visible = false
	if _settings_panel != null:
		_settings_panel.visible = false
	if _multiplayer_view != null:
		_multiplayer_view.visible = false

func _show_settings_view() -> void:
	_confirming_new_game = false
	if _root_view != null:
		_root_view.visible = false
	if _confirm_view != null:
		_confirm_view.visible = false
	if _multiplayer_view != null:
		_multiplayer_view.visible = false
	if _settings_panel != null:
		_settings_panel.visible = true
		_settings_panel.refresh()

func _show_multiplayer_view() -> void:
	_confirming_new_game = false
	if _root_view != null:
		_root_view.visible = false
	if _confirm_view != null:
		_confirm_view.visible = false
	if _settings_panel != null:
		_settings_panel.visible = false
	if _multiplayer_view != null:
		_multiplayer_view.visible = true

func _show_confirm_view() -> void:
	if _root_view != null:
		_root_view.visible = false
	if _confirm_view != null:
		_confirm_view.visible = true

func _refresh_continue_button() -> void:
	if _continue_button != null:
		_continue_button.disabled = not SaveService.has_save_file()

func _set_all_buttons_enabled(enabled: bool) -> void:
	for button in [_continue_button, _new_game_button, _settings_button, _multiplayer_button, _quit_button, _confirm_new_game_button, _cancel_new_game_button]:
		if button != null:
			button.disabled = not enabled

func _set_feedback(text: String) -> void:
	if _feedback_label != null:
		_feedback_label.text = text

func _connect_buttons() -> void:
	if _new_game_button != null and not _new_game_button.pressed.is_connected(_on_new_game_pressed):
		_new_game_button.pressed.connect(_on_new_game_pressed)
	if _continue_button != null and not _continue_button.pressed.is_connected(_on_continue_pressed):
		_continue_button.pressed.connect(_on_continue_pressed)
	if _quit_button != null and not _quit_button.pressed.is_connected(_on_quit_pressed):
		_quit_button.pressed.connect(_on_quit_pressed)
	if _settings_button != null and not _settings_button.pressed.is_connected(_on_settings_pressed):
		_settings_button.pressed.connect(_on_settings_pressed)
	if _settings_panel != null and not _settings_panel.back_pressed.is_connected(_on_settings_back_pressed):
		_settings_panel.back_pressed.connect(_on_settings_back_pressed)
	if _confirm_new_game_button != null and not _confirm_new_game_button.pressed.is_connected(_on_confirm_new_game_pressed):
		_confirm_new_game_button.pressed.connect(_on_confirm_new_game_pressed)
	if _cancel_new_game_button != null and not _cancel_new_game_button.pressed.is_connected(_on_cancel_new_game_pressed):
		_cancel_new_game_button.pressed.connect(_on_cancel_new_game_pressed)
	if _multiplayer_button != null and not _multiplayer_button.pressed.is_connected(_on_multiplayer_pressed):
		_multiplayer_button.pressed.connect(_on_multiplayer_pressed)
	if _host_button != null and not _host_button.pressed.is_connected(_on_host_pressed):
		_host_button.pressed.connect(_on_host_pressed)
	if _join_button != null and not _join_button.pressed.is_connected(_on_join_pressed):
		_join_button.pressed.connect(_on_join_pressed)
	if _mp_back_button != null and not _mp_back_button.pressed.is_connected(_on_mp_back_pressed):
		_mp_back_button.pressed.connect(_on_mp_back_pressed)

func _connect_session_signals() -> void:
	if not GameManager.connection_succeeded.is_connected(_on_connection_succeeded):
		GameManager.connection_succeeded.connect(_on_connection_succeeded)
	if not GameManager.connection_failed.is_connected(_on_connection_failed):
		GameManager.connection_failed.connect(_on_connection_failed)
	if not GameManager.server_disconnected.is_connected(_on_server_disconnected):
		GameManager.server_disconnected.connect(_on_server_disconnected)

func _set_mp_buttons_enabled(enabled: bool) -> void:
	for button in [_host_button, _join_button]:
		if button != null:
			button.disabled = not enabled
	if _address_edit != null:
		_address_edit.editable = enabled
