extends Node2D
## Workbench interaction point (Phase 9.3): presentation + local
## interaction detection only, mirroring FarmerOliver's pattern. The
## bench sprite is a child placed by the environment builder; opening
## the crafting panel is delegated via craft_requested.

signal craft_requested

const INTERACT_RANGE := 44.0

var _connected_player: Node

func _physics_process(_delta: float) -> void:
	_ensure_signal_connected(_resolve_local_player())

func _resolve_local_player() -> Node:
	if not is_inside_tree():
		return null
	var game_manager := get_tree().root.get_node_or_null("GameManager")
	if game_manager == null:
		return null
	return game_manager.call("get_local_player")

func _ensure_signal_connected(local_player: Node) -> void:
	if local_player != null and is_instance_valid(local_player) and local_player == _connected_player:
		return
	_connected_player = local_player
	if local_player != null and local_player.has_signal("interaction_requested"):
		if not local_player.is_connected("interaction_requested", _on_interaction_requested):
			local_player.connect("interaction_requested", _on_interaction_requested)

func _on_interaction_requested() -> void:
	if can_use_to_local_player():
		craft_requested.emit()

## Read-only prompt query for UI: true exactly when an interaction press
## would emit craft_requested for the local player.
func can_use_to_local_player() -> bool:
	var local_player := _resolve_local_player()
	return local_player != null and _is_local_player_near(local_player) and _is_facing_local_player(local_player)

func _is_local_player_near(local_player: Node) -> bool:
	return global_position.distance_to((local_player as Node2D).global_position) <= INTERACT_RANGE

func _is_facing_local_player(local_player: Node) -> bool:
	var facing: StringName = &"down"
	if local_player.has_method("get_facing"):
		facing = StringName(local_player.call("get_facing"))
	var dir := Vector2.DOWN
	match facing:
		&"up":
			dir = Vector2.UP
		&"left":
			dir = Vector2.LEFT
		&"right":
			dir = Vector2.RIGHT
	var to_bench := (global_position - (local_player as Node2D).global_position).normalized()
	return dir.dot(to_bench) > 0.25
