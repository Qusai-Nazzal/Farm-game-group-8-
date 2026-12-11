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

func _ready() -> void:
	_connect_buttons()
	refresh()

func refresh() -> void:
	_current_mode = load_saved_mode()
	_apply_mode(_current_mode)
	_set_feedback("")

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
