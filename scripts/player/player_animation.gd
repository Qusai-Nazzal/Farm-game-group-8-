class_name PlayerAnimation
extends AnimatedSprite2D

var _walk_frame_count := 0

func update_state(facing: StringName, moving: bool) -> void:
	var state := "walk" if moving else "idle"
	var next_animation := StringName("%s_%s" % [state, String(facing)])
	if sprite_frames != null and sprite_frames.has_animation(next_animation):
		if animation != next_animation:
			play(next_animation)
	flip_h = facing == &"left"

	if moving:
		_walk_frame_count += 1
		var bob_y := -1.0 if (_walk_frame_count / 6) % 2 == 0 else 0.0
		offset = Vector2(offset.x, bob_y)
	else:
		_walk_frame_count = 0
		offset = Vector2(offset.x, 0.0)
