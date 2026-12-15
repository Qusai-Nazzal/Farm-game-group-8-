extends Node2D
## Farmer Oliver's presentation and local interaction detection.
## Inference/conversation state lives in OliverService; this node only
## renders Oliver, shows the talk prompt, and forwards valid local
## interaction presses (facing + within range) as talk_requested.
## Oliver also keeps a simple daily schedule: he ambles between spots
## already on the farm (fields, well yard, coop, farmhouse) by daypart.
## The host simulates the walk and replicates position/flip (code-built
## synchronizer like Player's), so every peer sees the SAME Oliver the
## host validates dialogue range/facing against; clients never simulate
## locally. He never walks off mid-conversation.

signal talk_requested

const INTERACT_RANGE := 44.0
const WALK_SPEED := 26.0
# Daypart spots on the existing farm layout (fields sign / well yard /
# coop sign / farmhouse door).
const SPOT_MORNING := Vector2(210, 250)
const SPOT_DAY := Vector2(488, 300)
const SPOT_EVENING := Vector2(104, 318)
const SPOT_NIGHT := Vector2(556, 302)

var _connected_player: Node
var _t: float = 0.0
var _service: Node
var _day_cycle: Node

@onready var _sprite: AnimatedSprite2D = $AnimatedSprite2D
@onready var _prompt: Node2D = $PromptMarker


func _ready() -> void:
	_setup_replication()


func _setup_replication() -> void:
	var synchronizer := MultiplayerSynchronizer.new()
	# Deterministic name: replication paths are resolved per peer, and
	# auto-generated unique names differ between host and client.
	synchronizer.name = "MultiplayerSynchronizer"
	var config := SceneReplicationConfig.new()
	config.add_property(NodePath(".:position"))
	config.add_property(NodePath("AnimatedSprite2D:flip_h"))
	synchronizer.replication_config = config
	add_child(synchronizer)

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
	_update_schedule(_delta)
	var local_player := _resolve_local_player()
	_ensure_signal_connected(local_player)
	var near_player := local_player != null and _is_local_player_near(local_player)
	_prompt.visible = near_player
	if near_player and _prompt is Polygon2D:
		var talkable := _is_facing_local_player(local_player)
		(_prompt as Polygon2D).color = Color(0.95, 0.75, 0.25) if talkable else Color(0.85, 0.82, 0.7)

## Amble toward the current daypart spot (stays put while talking).
## Host/SP only: coop clients receive the replicated position.
func _update_schedule(delta: float) -> void:
	if _is_client_replica():
		return
	if _is_dialogue_open():
		return
	var target := _schedule_target()
	var to_target := target - global_position
	if to_target.length() <= 2.0:
		return
	global_position += to_target.normalized() * minf(WALK_SPEED * delta, to_target.length())
	if _sprite != null and absf(to_target.x) > 1.0:
		_sprite.flip_h = to_target.x < 0.0


func _schedule_target() -> Vector2:
	if _day_cycle == null and get_parent() != null:
		_day_cycle = get_parent().get_node_or_null("DayCycleManager")
	if _day_cycle == null or not _day_cycle.has_method("get_time_minutes"):
		return global_position
	var minutes := int(_day_cycle.call("get_time_minutes"))
	if minutes >= 360 and minutes < 720:
		return SPOT_MORNING
	if minutes >= 720 and minutes < 1080:
		return SPOT_DAY
	if minutes >= 1080 and minutes < 1260:
		return SPOT_EVENING
	return SPOT_NIGHT


func _is_client_replica() -> bool:
	if not is_inside_tree():
		return false
	var gm := get_tree().root.get_node_or_null("GameManager")
	if gm == null:
		return false
	return int(gm.get("current_mode")) == 2 and not multiplayer.is_server()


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
