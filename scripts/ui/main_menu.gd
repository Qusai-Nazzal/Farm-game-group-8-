extends Control

const GAME_SCENE_PATH := "res://scenes/main/Main.tscn"

var _transitioning: bool = false

@onready var _new_game_button: Button = %NewGameButton
@onready var _quit_button: Button = %QuitButton

func _ready() -> void:
	if _new_game_button != null and not _new_game_button.pressed.is_connected(_on_new_game_pressed):
		_new_game_button.pressed.connect(_on_new_game_pressed)
	if _quit_button != null and not _quit_button.pressed.is_connected(_on_quit_pressed):
		_quit_button.pressed.connect(_on_quit_pressed)

func _on_new_game_pressed() -> void:
	if _transitioning:
		return
	_transitioning = true
	var result := get_tree().change_scene_to_file(GAME_SCENE_PATH)
	if result != OK:
		_transitioning = false
		push_error("Failed to change scene to %s: %s" % [GAME_SCENE_PATH, result])

func _on_quit_pressed() -> void:
	if _transitioning:
		return
	_transitioning = true
	get_tree().quit()
