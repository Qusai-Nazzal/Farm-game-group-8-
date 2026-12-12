extends Sprite2D
## Ambient butterfly (Slice 7.8). Purely decorative: gentle sine wander
## around a fixed home point with a two-frame wing flap. No gameplay state.

var _home := Vector2.ZERO
var _t: float = 0.0
var _phase: float = 0.0
var _tex_a: AtlasTexture
var _tex_b: AtlasTexture

func _ready() -> void:
	_home = global_position
	_phase = randf() * 20.0
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var sheet := load("res://assets/sprites/environment/butterfly.png") as Texture2D
	if sheet != null:
		_tex_a = AtlasTexture.new()
		_tex_a.atlas = sheet
		_tex_a.region = Rect2(0, 0, 16, 16)
		_tex_b = AtlasTexture.new()
		_tex_b.atlas = sheet
		_tex_b.region = Rect2(16, 0, 16, 16)
		texture = _tex_a

func _process(delta: float) -> void:
	_t += delta
	global_position = _home + Vector2(sin(_t * 0.6 + _phase) * 46.0, sin(_t * 1.9 + _phase * 2.0) * 13.0 - 6.0)
	if _tex_a != null and _tex_b != null:
		texture = _tex_b if int(_t * 9.0) % 2 == 0 else _tex_a
