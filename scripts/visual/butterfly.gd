extends Sprite2D

@onready var origin := position
var phase := 0.0

func _process(delta):
	phase += delta
	position = origin + Vector2(sin(phase) * 15, cos(phase * 2.3) * 5)
	scale.x = 0.3 + abs(sin(phase * 9)) * 0.7
