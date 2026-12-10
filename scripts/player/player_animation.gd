class_name PlayerAnimation
extends AnimatedSprite2D

func update_state(facing: StringName, moving: bool) -> void:
	var state := "walk" if moving else "idle"
	var next_animation := StringName("%s_%s" % [state, String(facing)])
	if sprite_frames != null and sprite_frames.has_animation(next_animation):
		if animation != next_animation:
			play(next_animation)
	flip_h = facing == &"left"
