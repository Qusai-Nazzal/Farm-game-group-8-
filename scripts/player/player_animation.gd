class_name PlayerAnimation
extends AnimatedSprite2D
## Drives idle/walk from replicated movement state (existing contract) and
## plays tool actions off FarmingManager.action_completed, which fires
## only for this peer's own successful actions (local emit on the actor,
## RPC receive on a client actor) — so tool animations always reflect a
## real, authoritative success and never fire for rejected actions.

var _facing: StringName = &"down"
var _moving: bool = false
var _tool_playing: bool = false

func _ready() -> void:
	animation_finished.connect(_on_animation_finished)
	var manager := get_node_or_null("../../FarmingManager")
	if manager != null and manager.has_signal("action_completed"):
		var completed := Callable(self, "_on_action_completed")
		if not manager.is_connected("action_completed", completed):
			manager.connect("action_completed", completed)

func update_state(facing: StringName, moving: bool) -> void:
	_facing = facing
	_moving = moving
	flip_h = facing == &"left"
	offset = Vector2.ZERO
	if _tool_playing:
		return
	var state := "walk" if moving else "idle"
	_play_if_exists(StringName("%s_%s" % [state, String(facing)]), false)

func _on_action_completed(action: StringName, _cell: Vector2i) -> void:
	var key := ""
	match action:
		FarmingManager.ACTION_TILL:
			key = "hoe"
		FarmingManager.ACTION_WATER:
			key = "water"
		FarmingManager.ACTION_PLANT:
			key = "plant"
		FarmingManager.ACTION_HARVEST:
			key = "plant"
		_:
			return
	_play_if_exists(StringName("%s_%s" % [key, String(_facing)]), true)

func _play_if_exists(anim_name: StringName, is_tool: bool) -> void:
	if sprite_frames != null and sprite_frames.has_animation(anim_name):
		_tool_playing = is_tool
		play(anim_name)

func _on_animation_finished() -> void:
	if not _tool_playing:
		return
	_tool_playing = false
	var state := "walk" if _moving else "idle"
	_play_if_exists(StringName("%s_%s" % [state, String(_facing)]), false)
