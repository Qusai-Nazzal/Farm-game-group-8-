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
@onready var _panel: PanelContainer = $Panel
@onready var _title_label: Label = $Title
@onready var _subtitle_label: Label = $Subtitle

var _clouds: Array = []
var _cloud_speeds: Array[float] = [7.0, 5.0, 9.0]
var _slot_box: VBoxContainer = null
var _confirm_delete_path: String = ""

var _view_tween: Tween

func _ready() -> void:
	_connect_buttons()
	_connect_session_signals()
	for cloud_name in ["Cloud1", "Cloud2", "Cloud3"]:
		var cloud := get_node_or_null(cloud_name) as TextureRect
		if cloud != null:
			_clouds.append(cloud)
	_show_root_view()
	_refresh_continue_button()
	_build_slots_ui()
	_grab_root_focus()
	_animate_appearance()
	if not GameManager.menu_feedback_message.is_empty():
		_set_feedback(GameManager.menu_feedback_message)
		GameManager.menu_feedback_message = ""
	else:
		_set_feedback("")

func _process(delta: float) -> void:
	for i in _clouds.size():
		var cloud: TextureRect = _clouds[i]
		if cloud == null:
			continue
		cloud.position.x += _cloud_speeds[i % _cloud_speeds.size()] * delta
		if cloud.position.x > 660.0:
			cloud.position.x = -110.0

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
	if _any_slot_exists():
		_confirming_new_game = true
		_show_confirm_view()
		return
	_start_game(false, _first_empty_slot_path())

func _on_continue_pressed() -> void:
	if _transitioning or _confirming_new_game:
		return
	var best_path := ""
	var best_time := -1
	for path_v in SaveService.SLOT_PATHS:
		var p := String(path_v)
		if not FileAccess.file_exists(p):
			continue
		var t := int(SaveService.read_slot_meta(p).get("saved_at", 0))
		if t >= best_time:
			best_time = t
			best_path = p
	if best_path == "":
		_set_feedback("No save found")
		_refresh_continue_button()
		return
	var kind := SaveService.peek_save_kind(best_path)
	if kind == SaveService.MODE_MULTIPLAYER:
		if GameManager.start_host() != OK:
			_set_feedback("Could not start host (port %d may be in use)" % GameManager.MULTIPLAYER_PORT)
			return
		_set_feedback("")
		_start_game(true, best_path)
		return
	if kind != SaveService.MODE_SINGLE or not SaveService.validate_save_file(best_path):
		_set_feedback("Save file is invalid")
		_refresh_continue_button()
		_refresh_slots()
		return
	_set_feedback("")
	_start_game(true, best_path)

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
	# Freeze network processing while the menu fades and the Farm
	# scene loads. Packets stay buffered in ENet instead of being
	# processed before Main/Farm (and its PlayerSpawner) exist on
	# this peer, which dropped spawns/RPCs and poisoned the scene
	# cache ("spawner is null"). FarmingManager re-enables polling
	# (deferred) once the client Farm scene is ready.
	get_tree().multiplayer_poll = false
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
	get_tree().multiplayer_poll = true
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
	var tw := create_tween()
	tw.tween_property(_panel, "modulate:a", 0.0, 0.18)
	tw.tween_callback(func() -> void: get_tree().quit())

func _on_confirm_new_game_pressed() -> void:
	if _transitioning or not _confirming_new_game:
		return
	_confirming_new_game = false
	_show_root_view()
	_start_game(false, _first_empty_slot_path())

func _on_cancel_new_game_pressed() -> void:
	if _transitioning:
		return
	_cancel_confirmation()

func _start_game(load_save: bool, path: String = "") -> void:
	_transitioning = true
	_set_all_buttons_enabled(false)
	_set_feedback("Loading...")
	GameManager.pending_load = load_save
	GameManager.pending_save_path = path if load_save else ""
	var tw := create_tween()
	tw.tween_property(_panel, "modulate:a", 0.0, 0.2)
	tw.tween_callback(_change_to_game_scene)

func _change_to_game_scene() -> void:
	var result := get_tree().change_scene_to_file(GAME_SCENE_PATH)
	if result != OK:
		_transitioning = false
		GameManager.pending_load = false
		GameManager.pending_save_path = ""
		_set_all_buttons_enabled(true)
		if _panel != null:
			_panel.modulate.a = 1.0
		_set_feedback("Could not start game")
		push_error("Failed to change scene to %s: %s" % [GAME_SCENE_PATH, result])

func _cancel_confirmation() -> void:
	_confirming_new_game = false
	_show_root_view()
	_set_feedback("")

var _title_tween: Tween


func _set_title_alpha(alpha: float) -> void:
	if _title_label == null and _subtitle_label == null:
		return
	if _title_tween != null and _title_tween.is_valid():
		_title_tween.kill()
	_title_tween = create_tween()
	for ctrl in [_title_label, _subtitle_label]:
		var c := ctrl as Control
		if c != null:
			_title_tween.parallel().tween_property(c, "modulate:a", alpha, 0.16)


func _show_root_view() -> void:
	_confirming_new_game = false
	_set_title_alpha(1.0)
	_refresh_slots()
	if _root_view != null:
		_root_view.visible = true
	if _confirm_view != null:
		_confirm_view.visible = false
	if _settings_panel != null:
		_settings_panel.visible = false
	if _multiplayer_view != null:
		_multiplayer_view.visible = false
	_set_panel_top(-108.0)
	_animate_view_in(_root_view, null)
	call_deferred("_grab_root_focus")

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
	# Settings needs the full height: grow the panel into the title
	# band (title fades out) so the accessibility/bindings scroll
	# gets a usable viewport instead of being squeezed/clipped.
	_set_title_alpha(0.0)
	_set_panel_top(-170.0)
	_animate_view_in(_settings_panel, _first_button(_settings_panel))

func _show_multiplayer_view() -> void:
	_confirming_new_game = false
	_set_title_alpha(1.0)
	if _root_view != null:
		_root_view.visible = false
	if _confirm_view != null:
		_confirm_view.visible = false
	if _settings_panel != null:
		_settings_panel.visible = false
	if _multiplayer_view != null:
		_multiplayer_view.visible = true
	_set_panel_top(-108.0)
	_animate_view_in(_multiplayer_view, _host_button)

func _show_confirm_view() -> void:
	_set_title_alpha(1.0)
	if _root_view != null:
		_root_view.visible = false
	if _confirm_view != null:
		_confirm_view.visible = true
	_set_panel_top(-108.0)
	_animate_view_in(_confirm_view, _cancel_new_game_button)

func _animate_view_in(view: Control, focus_target: Control) -> void:
	if _view_tween != null and _view_tween.is_valid():
		_view_tween.kill()
	if view != null:
		view.modulate.a = 0.0
		_view_tween = create_tween()
		_view_tween.tween_property(view, "modulate:a", 1.0, 0.16).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	if focus_target != null:
		focus_target.call_deferred("grab_focus")

func _animate_appearance() -> void:
	var tw := create_tween()
	for ctrl in [_panel, _title_label, _subtitle_label]:
		var c := ctrl as Control
		if c != null:
			c.modulate.a = 0.0
			tw.parallel().tween_property(c, "modulate:a", 1.0, 0.35).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)

func _grab_root_focus() -> void:
	if _continue_button != null and not _continue_button.disabled:
		_continue_button.grab_focus()
	elif _new_game_button != null:
		_new_game_button.grab_focus()

func _first_button(node: Node) -> Button:
	var enabled := _find_button(node, true)
	if enabled != null:
		return enabled
	return _find_button(node, false)

func _find_button(node: Node, require_enabled: bool) -> Button:
	if node == null:
		return null
	if node is Button:
		var b := node as Button
		if not require_enabled or not b.disabled:
			return b
		return null
	for child in node.get_children():
		var found := _find_button(child, require_enabled)
		if found != null:
			return found
	return null

var _panel_tween: Tween

func _set_panel_top(top: float) -> void:
	if _panel == null:
		return
	if _panel_tween != null and _panel_tween.is_valid():
		_panel_tween.kill()
	_panel_tween = create_tween()
	_panel_tween.tween_property(_panel, "offset_top", top, 0.16)

func _refresh_continue_button() -> void:
	if _continue_button != null:
		_continue_button.disabled = not _any_slot_exists()

func _any_slot_exists() -> bool:
	for path_v in SaveService.SLOT_PATHS:
		if FileAccess.file_exists(path_v):
			return true
	return false

func _first_empty_slot_path() -> String:
	for i in range(1, SaveService.SLOT_PATHS.size()):
		if not FileAccess.file_exists(SaveService.SLOT_PATHS[i]):
			return SaveService.SLOT_PATHS[i]
	return SaveService.SLOT_PATHS[1]

func _build_slots_ui() -> void:
	_root_view.add_theme_constant_override("separation", 4)
	var heading := Label.new()
	heading.text = "Saved games"
	heading.theme_type_variation = &"Caption"
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_root_view.add_child(heading)
	_slot_box = VBoxContainer.new()
	_slot_box.add_theme_constant_override("separation", 4)
	_slot_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 44)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	# Keep the keyboard/gamepad-focused slot row scrolled into view.
	scroll.follow_focus = true
	scroll.add_child(_slot_box)
	_root_view.add_child(scroll)
	_refresh_slots()

func _refresh_slots() -> void:
	if _slot_box == null:
		return
	for child in _slot_box.get_children():
		child.queue_free()
	_confirm_delete_path = ""
	for i in SaveService.SLOT_PATHS.size():
		var path: String = SaveService.SLOT_PATHS[i]
		var exists := FileAccess.file_exists(path)
		if i == 0 and not exists:
			continue
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		var lab := Label.new()
		lab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lab.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		# Wrap instead of forcing width: a long save label must never
		# widen the panel past its anchored rect (minimum-size clamp
		# grows the rect rightward and de-centers the whole menu).
		lab.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		var peek_kind := SaveService.peek_save_kind(path)
		var valid := exists and (SaveService.validate_save_file(path) or peek_kind == SaveService.MODE_MULTIPLAYER)
		if not exists:
			lab.text = "%s — Empty" % SaveService.SLOT_LABELS[i]
			lab.add_theme_color_override("font_color", Color(0.62, 0.52, 0.42))
		elif not valid:
			lab.text = "%s — Corrupt save" % SaveService.SLOT_LABELS[i]
			lab.add_theme_color_override("font_color", Color(0.72, 0.31, 0.24))
		else:
			var meta := SaveService.peek_slot_preview(path)
			var stamp := _format_save_stamp(meta)
			var kind_tag := " · Multiplayer" if peek_kind == SaveService.MODE_MULTIPLAYER else ""
			lab.text = "%s%s — Day %d · %dg%s" % [SaveService.SLOT_LABELS[i], kind_tag, int(meta.get("day", 1)), int(meta.get("money", 0)), stamp]
			if meta.has("saved_at") and int(meta["saved_at"]) > 0:
				lab.tooltip_text = Time.get_datetime_string_from_unix_time(int(meta["saved_at"]), true)
		row.add_child(lab)
		var load_btn := Button.new()
		load_btn.text = "Load"
		load_btn.custom_minimum_size = Vector2(58, 26)
		load_btn.disabled = not valid
		# Remember the idle state so re-enabling after a cancelled
		# transition never resurrects Load on empty/corrupt slots.
		load_btn.set_meta("idle_disabled", not valid)
		load_btn.pressed.connect(_on_slot_load_pressed.bind(path))
		row.add_child(load_btn)
		var del_btn := Button.new()
		del_btn.text = "Delete"
		del_btn.custom_minimum_size = Vector2(58, 26)
		del_btn.disabled = not exists
		del_btn.visible = exists
		del_btn.set_meta("idle_disabled", not exists)
		del_btn.set_meta("is_delete_button", true)
		del_btn.pressed.connect(_on_slot_delete_pressed.bind(path, del_btn))
		row.add_child(del_btn)
		_slot_box.add_child(row)

func _format_save_stamp(meta: Dictionary) -> String:
	if not meta.has("saved_at") or int(meta["saved_at"]) <= 0:
		return ""
	var dt := Time.get_datetime_dict_from_unix_time(int(meta["saved_at"]))
	var months: Array[String] = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
	var month := months[clampi(int(dt.get("month", 1)) - 1, 0, 11)]
	return " · %d %s %02d:%02d" % [int(dt.get("day", 1)), month, int(dt.get("hour", 0)), int(dt.get("minute", 0))]


func _on_slot_load_pressed(path: String) -> void:
	if _transitioning or _confirming_new_game:
		return
	var kind := SaveService.peek_save_kind(path)
	if kind == SaveService.MODE_MULTIPLAYER:
		if GameManager.start_host() != OK:
			_set_feedback("Could not start host (port %d may be in use)" % GameManager.MULTIPLAYER_PORT)
			return
		_set_feedback("")
		_start_game(true, path)
		return
	if kind != SaveService.MODE_SINGLE or not SaveService.validate_save_file(path):
		_set_feedback("Save file is invalid")
		_refresh_slots()
		return
	_set_feedback("")
	_start_game(true, path)

func _on_slot_delete_pressed(path: String, btn: Button) -> void:
	if _transitioning:
		return
	if _confirm_delete_path != path:
		_confirm_delete_path = path
		_reset_delete_buttons()
		if btn != null:
			btn.text = "Sure?"
		_set_feedback("Press Delete again to erase this save")
		return
	_confirm_delete_path = ""
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)
	if FileAccess.file_exists(path + ".meta.json"):
		DirAccess.remove_absolute(path + ".meta.json")
	_set_feedback("Save deleted")
	_refresh_slots()
	_refresh_continue_button()
	# Rows were rebuilt (the focused button is gone): restore focus.
	call_deferred("_grab_root_focus")


func _reset_delete_buttons() -> void:
	if _slot_box == null:
		return
	for child in _slot_box.get_children():
		_reset_delete_buttons_deep(child)


func _reset_delete_buttons_deep(node: Node) -> void:
	if node is Button and (node as Button).has_meta("is_delete_button"):
		(node as Button).text = "Delete"
	for child in node.get_children():
		_reset_delete_buttons_deep(child)

func _set_all_buttons_enabled(enabled: bool) -> void:
	for button in [_continue_button, _new_game_button, _settings_button, _multiplayer_button, _quit_button, _confirm_new_game_button, _cancel_new_game_button]:
		if button != null:
			button.disabled = not enabled
	_set_slot_buttons_enabled(enabled)
	if enabled:
		# Re-enabling must not resurrect Continue without a save.
		_refresh_continue_button()

func _set_slot_buttons_enabled(enabled: bool) -> void:
	if _slot_box == null:
		return
	for child in _slot_box.get_children():
		_set_buttons_enabled_deep(child, enabled)

func _set_buttons_enabled_deep(node: Node, enabled: bool) -> void:
	if node is Button:
		var b := node as Button
		if enabled and b.has_meta("idle_disabled"):
			b.disabled = bool(b.get_meta("idle_disabled"))
		else:
			b.disabled = not enabled
	for child in node.get_children():
		_set_buttons_enabled_deep(child, enabled)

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
