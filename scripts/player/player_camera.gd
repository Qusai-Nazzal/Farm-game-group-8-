class_name PlayerCamera
extends Camera2D

@export var target_path: NodePath
@export var follow_smoothing_speed: float = 8.0

var _target: Node2D

func _ready() -> void:
	position_smoothing_enabled = true
	position_smoothing_speed = follow_smoothing_speed
	_resolve_target()
	if is_instance_valid(_target):
		global_position = _target.global_position

func _physics_process(_delta: float) -> void:
	if is_instance_valid(_target):
		global_position = _target.global_position

func set_target(target: Node2D) -> void:
	_target = target
	if is_instance_valid(_target):
		global_position = _target.global_position

func _resolve_target() -> void:
	_target = null
	if target_path.is_empty():
		return
	_target = get_node_or_null(target_path) as Node2D
