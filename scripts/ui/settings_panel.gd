class_name SettingsPanel
extends VBoxContainer

signal back_pressed

const SETTINGS_PATH := "user://settings.cfg"
const SECTION_DISPLAY := "display"
const KEY_MODE := "mode"
const MODE_WINDOWED := "windowed"
const MODE_FULLSCREEN := "fullscreen"

var _current_mode: String = MODE_WINDOWED

@onready var _windowed_button: Button = %WindowedButton
@onready var _fullscreen_button: Button = %FullscreenButton
@onready var _back_button: Button = %BackButton
@onready var _current_mode_label: Label = %CurrentModeLabel
@onready var _feedback_label: Label = %FeedbackLabel
@onready var _master_slider: HSlider = %MasterSlider
@onready var _music_slider: HSlider = %MusicSlider
@onready var _sfx_slider: HSlider = %SfxSlider
@onready var _ui_slider: HSlider = %UiSlider
@onready var _master_value: Label = %MasterValue
@onready var _music_value: Label = %MusicValue
@onready var _sfx_value: Label = %SfxValue
@onready var _ui_value: Label = %UiValue
@onready var _mute_check: CheckBox = %MuteCheck

var _capture_action: StringName = &""
var _capture_button: Button = null
var _binding_buttons: Dictionary = {}
var _reset_bindings_button: Button = null
var _reset_bindings_armed: bool = false
var _dragging_sliders: Dictionary = {}

func _ready() -> void:
	_connect_buttons()
	_connect_audio_controls()
	refresh()
	_build_f7_sections()

func refresh() -> void:
	_current_mode = load_saved_mode()
	_apply_mode(_current_mode)
	_refresh_audio_ui()
	_set_feedback("")

func _director() -> Node:
	return get_tree().get_first_node_in_group("audio_director") if is_inside_tree() else null

func _connect_audio_controls() -> void:
	_wire_slider(_master_slider, "Master", _master_value)
	_wire_slider(_music_slider, "Music", _music_value)
	_wire_slider(_sfx_slider, "SFX", _sfx_value)
	_wire_slider(_ui_slider, "UI", _ui_value)
	if _mute_check != null and not _mute_check.toggled.is_connected(_on_mute_toggled):
		_mute_check.toggled.connect(_on_mute_toggled)

func _wire_slider(slider: HSlider, bus_name: String, value_label: Label) -> void:
	if slider == null:
		return
	var changed := Callable(self, "_on_slider_changed").bind(bus_name, value_label, slider)
	if not slider.value_changed.is_connected(changed):
		slider.value_changed.connect(changed)
	var started := Callable(self, "_on_slider_drag_started").bind(slider)
	if not slider.drag_started.is_connected(started):
		slider.drag_started.connect(started)
	var ended := Callable(self, "_on_slider_drag_ended").bind(bus_name, slider)
	if not slider.drag_ended.is_connected(ended):
		slider.drag_ended.connect(ended)

func _on_slider_drag_started(slider: HSlider) -> void:
	_dragging_sliders[slider] = true

func _on_slider_changed(value: float, bus_name: String, value_label: Label, slider: HSlider = null) -> void:
	if value_label != null:
		value_label.text = "%d%%" % int(round(value * 100.0))
	var director := _director()
	if director != null:
		director.call("set_bus_linear", bus_name, value, false)
		# Keyboard/gamepad adjustments never emit drag_ended: persist
		# them immediately (mouse drags persist once, on release).
		if slider == null or not bool(_dragging_sliders.get(slider, false)):
			director.call("save_volumes")
	else:
		var idx := AudioServer.get_bus_index(bus_name)
		if idx >= 0:
			AudioServer.set_bus_volume_db(idx, -60.0 if value <= 0.001 else linear_to_db(maxf(value, 0.001)))

func _on_slider_drag_ended(_changed: bool, bus_name: String, slider: HSlider = null) -> void:
	if slider != null:
		_dragging_sliders[slider] = false
	var director := _director()
	if director != null:
		director.call("save_volumes")

func _on_mute_toggled(pressed: bool) -> void:
	var director := _director()
	if director != null:
		director.call("set_muted", pressed)
	else:
		AudioServer.set_bus_mute(0, pressed)

func _refresh_audio_ui() -> void:
	var director := _director()
	var buses: Array = [
		[_master_slider, "Master", _master_value],
		[_music_slider, "Music", _music_value],
		[_sfx_slider, "SFX", _sfx_value],
		[_ui_slider, "UI", _ui_value],
	]
	for entry in buses:
		var slider: HSlider = entry[0]
		var bus_name: String = entry[1]
		var value_label: Label = entry[2]
		if slider == null:
			continue
		var v := 1.0
		if director != null:
			v = float(director.call("get_bus_linear", bus_name))
		slider.set_value_no_signal(clampf(v, 0.0, 1.0))
		if value_label != null:
			value_label.text = "%d%%" % int(round(clampf(v, 0.0, 1.0) * 100.0))
	if _mute_check != null:
		var muted := false
		if director != null:
			muted = bool(director.call("is_muted"))
		_mute_check.set_pressed_no_signal(muted)

func get_current_mode() -> String:
	return _current_mode

static func load_saved_mode() -> String:
	var config := ConfigFile.new()
	if config.load(SETTINGS_PATH) != OK:
		return MODE_WINDOWED
	var value = config.get_value(SECTION_DISPLAY, KEY_MODE, MODE_WINDOWED)
	if value is String and (value == MODE_WINDOWED or value == MODE_FULLSCREEN):
		return str(value)
	return MODE_WINDOWED

func _on_windowed_pressed() -> void:
	_select_mode(MODE_WINDOWED)

func _on_fullscreen_pressed() -> void:
	_select_mode(MODE_FULLSCREEN)

func _on_back_pressed() -> void:
	back_pressed.emit()

func _select_mode(mode: String) -> void:
	if mode != MODE_WINDOWED and mode != MODE_FULLSCREEN:
		return
	if mode == _current_mode:
		_set_feedback("Already using %s" % ("Fullscreen" if mode == MODE_FULLSCREEN else "Windowed"))
		return
	_current_mode = mode
	_apply_mode(mode)
	if _save_mode(mode):
		_set_feedback("Display saved: %s" % ("Fullscreen" if mode == MODE_FULLSCREEN else "Windowed"))
	else:
		_set_feedback("Could not save setting")

func _apply_mode(mode: String) -> void:
	if mode == MODE_FULLSCREEN:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	else:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	_refresh_ui()

func _save_mode(mode: String) -> bool:
	var config := ConfigFile.new()
	config.load(SETTINGS_PATH)
	config.set_value(SECTION_DISPLAY, KEY_MODE, mode)
	return config.save(SETTINGS_PATH) == OK

func _refresh_ui() -> void:
	# Both modes stay clickable (a disabled "current" button reads as
	# unavailable); the active mode carries a check mark instead.
	if _windowed_button != null:
		_windowed_button.disabled = false
		_windowed_button.text = "Windowed ✓" if _current_mode == MODE_WINDOWED else "Windowed"
	if _fullscreen_button != null:
		_fullscreen_button.disabled = false
		_fullscreen_button.text = "Fullscreen ✓" if _current_mode == MODE_FULLSCREEN else "Fullscreen"
	if _current_mode_label != null:
		_current_mode_label.text = "Current: Fullscreen" if _current_mode == MODE_FULLSCREEN else "Current: Windowed"

func _set_feedback(text: String) -> void:
	if _feedback_label != null:
		_feedback_label.text = text

func _connect_buttons() -> void:
	if _windowed_button != null and not _windowed_button.pressed.is_connected(_on_windowed_pressed):
		_windowed_button.pressed.connect(_on_windowed_pressed)
	if _fullscreen_button != null and not _fullscreen_button.pressed.is_connected(_on_fullscreen_pressed):
		_fullscreen_button.pressed.connect(_on_fullscreen_pressed)
	if _back_button != null and not _back_button.pressed.is_connected(_on_back_pressed):
		_back_button.pressed.connect(_on_back_pressed)

# -------------------------------------------------------------------- F7 UI
func _build_f7_sections() -> void:
	var scroll := ScrollContainer.new()
	# Take whatever panel space remains (never overflow the panel):
	# display/audio stay pinned, accessibility + bindings scroll.
	scroll.custom_minimum_size = Vector2(0, 0)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 6)
	scroll.add_child(box)
	add_child(scroll)
	if _back_button != null:
		move_child(scroll, _back_button.get_index())
	_add_section_label(box, "Accessibility")
	_add_slider_row(box, "Text size", 1.0, 1.5, 0.25, _cfg_float("accessibility", "text_scale", 1.0), "text_scale")
	_add_slider_row(box, "Controller deadzone", 0.1, 0.6, 0.05, _cfg_float("accessibility", "joy_deadzone", 0.5), "joy_deadzone")
	var auto_check := CheckBox.new()
	auto_check.text = "Autosave at day start"
	auto_check.button_pressed = _cfg_bool("accessibility", "autosave", true)
	auto_check.toggled.connect(_on_autosave_toggled)
	box.add_child(auto_check)
	_add_section_label(box, "Controls (click a binding, then press a key or pad button)")
	for action_v in GameManager.REMAPPABLE_ACTIONS:
		var action := action_v as StringName
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		var lab := Label.new()
		lab.text = _action_display_name(action)
		lab.custom_minimum_size = Vector2(120, 0)
		row.add_child(lab)
		var btn := Button.new()
		btn.text = GameManager.get_binding_text(action)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.pressed.connect(_begin_capture.bind(action, btn))
		row.add_child(btn)
		box.add_child(row)
		_binding_buttons[action] = btn
	var reset_btn := Button.new()
	_reset_bindings_button = reset_btn
	reset_btn.text = "Reset bindings to defaults"
	reset_btn.set_meta("is_reset_bindings_button", true)
	reset_btn.pressed.connect(_on_reset_bindings_pressed.bind(reset_btn))
	box.add_child(reset_btn)

func _add_section_label(box: VBoxContainer, text: String) -> void:
	var lab := Label.new()
	lab.text = text
	box.add_child(lab)

func _add_slider_row(box: VBoxContainer, label_text: String, min_v: float, max_v: float, step: float, value: float, cfg_key: String) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	var lab := Label.new()
	lab.text = label_text
	lab.custom_minimum_size = Vector2(120, 0)
	row.add_child(lab)
	var slider := HSlider.new()
	slider.min_value = min_v
	slider.max_value = max_v
	slider.step = step
	slider.value = value
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(slider)
	var val := Label.new()
	val.text = _format_slider_value(cfg_key, value)
	val.custom_minimum_size = Vector2(38, 0)
	val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(val)
	slider.drag_started.connect(func() -> void:
		_dragging_sliders[slider] = true)
	slider.value_changed.connect(func(v: float) -> void:
		val.text = _format_slider_value(cfg_key, v)
		# Keyboard/gamepad steps never emit drag_ended: save+apply now.
		if not bool(_dragging_sliders.get(slider, false)):
			_save_cfg_value("accessibility", cfg_key, v)
			GameManager.apply_accessibility_settings()
			_set_feedback("Setting saved"))
	slider.drag_ended.connect(func(_changed: bool) -> void:
		_dragging_sliders[slider] = false
		_save_cfg_value("accessibility", cfg_key, slider.value)
		GameManager.apply_accessibility_settings()
		_set_feedback("Setting saved"))
	box.add_child(row)

func _format_slider_value(cfg_key: String, v: float) -> String:
	if cfg_key == "text_scale":
		return "%d%%" % int(round(v * 100.0))
	return "%.2f" % v

func _on_autosave_toggled(pressed: bool) -> void:
	_save_cfg_value("accessibility", "autosave", pressed)
	_set_feedback("Autosave on" if pressed else "Autosave off")

func _begin_capture(action: StringName, btn: Button) -> void:
	_reset_bindings_armed = false
	if _reset_bindings_button != null:
		_reset_bindings_button.text = "Reset bindings to defaults"
	_capture_action = action
	_capture_button = btn
	if btn != null:
		btn.text = "Press a key/button…"
		btn.grab_focus()
	_set_feedback("Rebinding %s — press a key or pad button (Esc cancels)" % _action_display_name(action))

func _unhandled_input(event: InputEvent) -> void:
	if _capture_action == &"" or not visible:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var key_event := event as InputEventKey
		if int(key_event.physical_keycode) == KEY_ESCAPE:
			_cancel_capture()
		else:
			_finish_capture(key_event)
		get_viewport().set_input_as_handled()
	elif event is InputEventJoypadButton and event.pressed:
		_finish_capture(event)
		get_viewport().set_input_as_handled()

func _cancel_capture() -> void:
	_capture_action = &""
	_capture_button = null
	_refresh_binding_labels()
	_set_feedback("Rebind cancelled")

func _finish_capture(event: InputEvent) -> void:
	var conflict: String = GameManager.set_binding(_capture_action, event)
	var action_name := _action_display_name(_capture_action)
	_capture_action = &""
	_capture_button = null
	_refresh_binding_labels()
	if conflict == "":
		_set_feedback("%s binding updated" % action_name)
	else:
		_set_feedback("Replaced %s — it now uses that binding" % _action_display_name(StringName(conflict)))

func _refresh_binding_labels() -> void:
	for action_v in _binding_buttons.keys():
		var btn := _binding_buttons[action_v] as Button
		if btn != null:
			btn.text = GameManager.get_binding_text(action_v as StringName)

func _on_reset_bindings_pressed(btn: Button = null) -> void:
	# Two-step like save deletion: one stray click must not wipe binds.
	if not _reset_bindings_armed:
		_reset_bindings_armed = true
		if btn != null:
			btn.text = "Press again to reset bindings"
		_set_feedback("Press the reset button again to confirm")
		return
	_reset_bindings_armed = false
	GameManager.reset_input_bindings()
	_refresh_binding_labels()
	if btn != null:
		btn.text = "Reset bindings to defaults"
	_set_feedback("Bindings reset to defaults")

func _action_display_name(action: StringName) -> String:
	match action:
		&"move_up":
			return "Move up"
		&"move_down":
			return "Move down"
		&"move_left":
			return "Move left"
		&"move_right":
			return "Move right"
		&"use_tool":
			return "Use tool / eat"
		&"interact":
			return "Interact / harvest"
		&"open_inventory":
			return "Inventory"
		&"open_shop":
			return "Shop"
		&"open_quests":
			return "Quest log"
		&"end_day":
			return "End day"
		&"pause_game":
			return "Pause / close"
		&"hotbar_cycle_next":
			return "Hotbar next"
		&"hotbar_cycle_prev":
			return "Hotbar previous"
		&"split_stack":
			return "Split stack (in bag)"
		&"sort_inventory":
			return "Sort bag"
		&"cycle_inventory_filter":
			return "Cycle bag filter"
	return str(action).replace("_", " ").capitalize()

func _cfg_float(section: String, key: String, def: float) -> float:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	var v = cfg.get_value(section, key, def)
	return float(v) if (v is float or v is int) else def

func _cfg_bool(section: String, key: String, def: bool) -> bool:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	var v = cfg.get_value(section, key, def)
	return bool(v) if v is bool else def

func _save_cfg_value(section: String, key: String, value) -> bool:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	cfg.set_value(section, key, value)
	return cfg.save(SETTINGS_PATH) == OK
