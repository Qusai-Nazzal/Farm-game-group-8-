extends Node2D
## Farmer Oliver's presentation and local interaction detection.
## Inference/conversation state lives in OliverService; this node only
## renders Oliver, shows the talk prompt, and forwards valid local
## interaction presses (facing + within range) as talk_requested.

signal talk_requested

const INTERACT_RANGE := 44.0

var _connected_player: Node
var _t: float = 0.0
var _service: Node

@onready var _sprite: AnimatedSprite2D = $AnimatedSprite2D
@onready var _prompt: Node2D = $PromptMarker

func _process(delta: float) -> void:
	_t += delta
	if _sprite != null:
		_sprite.position.y = -10.0 + sin(Time.get_ticks_msec() / 1000.0 * 2.2) * 1.2
		var talking := _is_dialogue_open()
		if talking and _sprite.animation != &"talk":
			_sprite.play(&"talk")
		elif not talking and _sprite.animation != &"idle":
			_sprite.play(&"idle")
	if _prompt != null and _prompt.visible:
		_prompt.position.y = -30.0 + sin(_t * 4.0) * 1.5

func _is_dialogue_open() -> bool:
	if _service == null and get_parent() != null:
		_service = get_parent().get_node_or_null("OliverService")
	return _service != null and _service.has_method("is_conversation_open") and bool(_service.call("is_conversation_open"))

func _physics_process(_delta: float) -> void:
	var local_player := _resolve_local_player()
	_ensure_signal_connected(local_player)
	var near_player := local_player != null and _is_local_player_near(local_player)
	_prompt.visible = near_player
	if near_player and _prompt is Polygon2D:
		var talkable := _is_facing_local_player(local_player)
		(_prompt as Polygon2D).color = Color(0.95, 0.75, 0.25) if talkable else Color(0.85, 0.82, 0.7)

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
	var local_player := _resolve_local_player()
	if local_player == null:
		return
	if not _is_local_player_near(local_player):
		return
	if not _is_facing_local_player(local_player):
		return
	talk_requested.emit()

## Read-only prompt query for UI: true exactly when the interaction
## press would emit talk_requested for the local player.
func can_talk_to_local_player() -> bool:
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
	var to_oliver := (global_position - (local_player as Node2D).global_position).normalized()
	return dir.dot(to_oliver) > 0.25
