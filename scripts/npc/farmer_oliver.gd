extends Node2D
## Farmer Oliver's presentation and local interaction detection.
## Inference/conversation state lives in OliverService; this node only
## renders Oliver, shows the overhead speech indicator, and forwards
## valid local interaction presses (facing + within range) as
## talk_requested.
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

# Overhead speech indicator (presentation only, built in code so no
# scene/ReplicationConfig changes are needed): a cream bubble with
# three dots. Static dots = Oliver can be talked to right now;
# bouncing dots = a response is being generated. Purely local state
# (local range/facing + the service's generation_state_changed
# signal, which already fires on every peer) - no extra RPC traffic.
var _indicator: Node2D
var _dots: Array[Polygon2D] = []
var _generating: bool = false
var _service_connected: bool = false


func _ready() -> void:
	_setup_replication()
	_build_speech_indicator()
	_ensure_service_connected()


func _build_speech_indicator() -> void:
	_indicator = Node2D.new()
	_indicator.name = "SpeechIndicator"
	# World-space top-level layer: pinned above Oliver's head in
	# _process, drawn above environment objects but below every
	# CanvasLayer UI (HUD/dialogue render on top by layer order).
	_indicator.top_level = true
	_indicator.z_index = 90
	_indicator.visible = false
	var outline := Polygon2D.new()
	outline.polygon = _bubble_polygon(1.22)
	outline.color = Color(0.55, 0.36, 0.18)
	outline.position = Vector2(0, 1)
	outline.z_index = -2
	_indicator.add_child(outline)
	var bubble := Polygon2D.new()
	bubble.polygon = _bubble_polygon(1.0)
	bubble.color = Color(0.99, 0.945, 0.83)
	bubble.z_index = -1
	_indicator.add_child(bubble)
	for i in 3:
		var dot := Polygon2D.new()
		dot.polygon = _circle_polygon(1.7)
		dot.color = Color(0.54, 0.35, 0.16)
		dot.position = Vector2(-5.0 + float(i) * 5.0, -3.5)
		_indicator.add_child(dot)
		_dots.append(dot)
	add_child(_indicator)


static func _bubble_polygon(scale_factor: float) -> PackedVector2Array:
	var pts := PackedVector2Array([
		Vector2(-8, -10), Vector2(8, -10), Vector2(10, -8), Vector2(10, -2),
		Vector2(8, 0), Vector2(2, 0), Vector2(0, 3), Vector2(-2, 0),
		Vector2(-8, 0), Vector2(-10, -2), Vector2(-10, -8),
	])
	var scaled := PackedVector2Array()
	for p in pts:
		scaled.append(p * scale_factor)
	return scaled


static func _circle_polygon(radius: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in 8:
		var a := TAU * float(i) / 8.0
		pts.append(Vector2(cos(a), sin(a)) * radius)
	return pts


func _ensure_service_connected() -> void:
	if _service_connected:
		return
	if _service == null and get_parent() != null:
		_service = get_parent().get_node_or_null("OliverService")
	if _service != null and _service.has_signal("generation_state_changed"):
		var callable := Callable(self, "_on_generation_state_changed")
		if not _service.is_connected("generation_state_changed", callable):
			_service.connect("generation_state_changed", callable)
		_service_connected = true


func _on_generation_state_changed(busy: bool) -> void:
	_generating = busy


## Read-only indicator state for UI/tests (presentation only).
func is_speech_indicator_visible() -> bool:
	return _indicator != null and _indicator.visible


func is_speech_indicator_generating() -> bool:
	return _indicator != null and _indicator.visible and _generating


func _is_local_dialogue_panel_open() -> bool:
	if _service == null and get_parent() != null:
		_service = get_parent().get_node_or_null("OliverService")
	if _service == null:
		return false
	var panel := _service.get_node_or_null("DialoguePanel")
	return panel != null and bool(panel.get("visible"))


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
	_ensure_service_connected()
	if _service != null and _service.has_method("is_generating"):
		_generating = bool(_service.call("is_generating"))
	if _indicator != null:
		var bob := sin(_t * 2.4) * 1.2
		_indicator.global_position = global_position + Vector2(0, -30.0 + bob)
		if _indicator.visible:
			for i in _dots.size():
				var dot := _dots[i]
				dot.position.y = -3.5 + (sin(_t * 6.0 - float(i) * 1.2) * 1.4 if _generating else 0.0)
			var pulse := 1.0 + (0.06 * sin(_t * 6.0) if _generating else 0.02 * sin(_t * 2.4))
			_indicator.scale = Vector2(pulse, pulse)

func _is_dialogue_open() -> bool:
	if _service == null and get_parent() != null:
		_service = get_parent().get_node_or_null("OliverService")
	return _service != null and _service.has_method("is_conversation_open") and bool(_service.call("is_conversation_open"))

func _physics_process(_delta: float) -> void:
	_update_schedule(_delta)
	var local_player := _resolve_local_player()
	_ensure_signal_connected(local_player)
	var near_player := local_player != null and _is_local_player_near(local_player)
	var talkable := near_player and _is_facing_local_player(local_player)
	# Show only "available" (near + facing) or "generating" (service
	# busy, e.g. host generating for a remote peer), and never while
	# the local dialogue panel is open (it owns the screen centre).
	if _indicator != null:
		_indicator.visible = (talkable or _generating) and not _is_local_dialogue_panel_open()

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
