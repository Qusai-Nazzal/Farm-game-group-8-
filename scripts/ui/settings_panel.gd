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

func _ready() -> void:
	_connect_buttons()
	_connect_audio_controls()
	refresh()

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
	var changed := Callable(self, "_on_slider_changed").bind(bus_name, value_label)
	if not slider.value_changed.is_connected(changed):
		slider.value_changed.connect(changed)
	var ended := Callable(self, "_on_slider_drag_ended").bind(bus_name)
	if not slider.drag_ended.is_connected(ended):
		slider.drag_ended.connect(ended)

func _on_slider_changed(value: float, bus_name: String, value_label: Label) -> void:
	if value_label != null:
		value_label.text = "%d%%" % int(round(value * 100.0))
	var director := _director()
	if director != null:
		director.call("set_bus_linear", bus_name, value, false)
	else:
		var idx := AudioServer.get_bus_index(bus_name)
		if idx >= 0:
			AudioServer.set_bus_volume_db(idx, -60.0 if value <= 0.001 else linear_to_db(maxf(value, 0.001)))

func _on_slider_drag_ended(_changed: bool, bus_name: String) -> void:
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
	_current_mode = mode
	_apply_mode(mode)
	_set_feedback("" if _save_mode(mode) else "Could not save setting")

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
	if _windowed_button != null:
		_windowed_button.disabled = _current_mode == MODE_WINDOWED
	if _fullscreen_button != null:
		_fullscreen_button.disabled = _current_mode == MODE_FULLSCREEN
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
