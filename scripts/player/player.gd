class_name Player
extends CharacterBody2D

signal interaction_requested
signal facing_changed(new_facing: StringName)

enum Facing { DOWN, UP, LEFT, RIGHT }

@export_group("Movement")
@export var max_speed: float = 80.0
@export var acceleration: float = 720.0
@export var deceleration: float = 960.0
@export var walk_speed_threshold: float = 4.0

@export_group("Input")
@export var input_enabled: bool = true
@export var move_up_action: StringName = &"move_up"
@export var move_down_action: StringName = &"move_down"
@export var move_left_action: StringName = &"move_left"
@export var move_right_action: StringName = &"move_right"
@export var interact_action: StringName = &"interact"

var _facing: StringName = &"down"

@onready var _sprite: AnimatedSprite2D = $AnimatedSprite2D

func _physics_process(delta: float) -> void:
	var input_vector := _read_movement_input() if input_enabled else Vector2.ZERO
	input_vector = input_vector.limit_length(1.0)

	if input_vector.length_squared() > 0.0:
		_set_facing_from_vector(input_vector)

	var target_velocity := input_vector * max_speed
	var change_rate := acceleration if input_vector.length_squared() > 0.0 else deceleration
	velocity = velocity.move_toward(target_velocity, change_rate * delta)
	move_and_slide()
	_update_animation()

func _unhandled_input(event: InputEvent) -> void:
	if not input_enabled:
		return
	if event.is_action_pressed(interact_action):
		interaction_requested.emit()
		get_viewport().set_input_as_handled()

func _read_movement_input() -> Vector2:
	return Input.get_vector(move_left_action, move_right_action, move_up_action, move_down_action)

func _set_facing_from_vector(input_vector: Vector2) -> void:
	var next_facing := _facing
	if absf(input_vector.x) >= absf(input_vector.y):
		next_facing = &"left" if input_vector.x < 0.0 else &"right"
	else:
		next_facing = &"up" if input_vector.y < 0.0 else &"down"

	if next_facing == _facing:
		return
	_facing = next_facing
	facing_changed.emit(_facing)

func _update_animation() -> void:
	var moving := velocity.length_squared() > walk_speed_threshold * walk_speed_threshold
	_sprite.update_state(_facing, moving)

func get_facing() -> StringName:
	return _facing

func set_input_enabled(enabled: bool) -> void:
	input_enabled = enabled
