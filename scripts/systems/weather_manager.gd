class_name WeatherManager
extends Node
## F6 presentation layer for weather/seasons (scene-owned under Farm).
## Gameplay state (weather roll, season) lives in DayCycleManager and is
## host-authoritative; this node only renders rain/snow particles, the
## composed world tint, seasonal ground/tree tints, storm flashes, and
## ambient rain audio. Visual flash timing may differ slightly per peer;
## the authoritative weather/season state never does.

const WEATHER_TINTS: Array[Color] = [
	Color(1.0, 1.0, 1.0), Color(0.82, 0.86, 0.95), Color(0.72, 0.78, 0.90), Color(0.55, 0.60, 0.78),
]
const SEASON_GROUND_TINTS: Array[Color] = [
	Color(0.98, 1.02, 0.95), Color(1.0, 1.0, 1.0), Color(1.12, 0.92, 0.74), Color(0.88, 0.93, 1.06),
]
const SEASON_TREE_TINTS: Array[Color] = [
	Color(1.0, 1.0, 1.0), Color(1.0, 1.0, 1.0), Color(1.12, 0.86, 0.68), Color(0.86, 0.91, 1.05),
]

var _dc: Node = null
var _rain: GPUParticles2D = null
var _rain_mat: ParticleProcessMaterial = null
var _snow: GPUParticles2D = null
var _rain_player: AudioStreamPlayer = null
var _flash := 0.0
var _flash_timer := 4.0
var _rng := RandomNumberGenerator.new()
var _applied_weather := -1
var _applied_season := -1

func _ready() -> void:
	_rng.seed = 777
	_dc = get_node_or_null("../DayCycleManager")
	_build_particles()
	if _dc != null and _dc.has_signal("weather_changed"):
		_dc.connect("weather_changed", _on_weather_changed)
	if _dc != null and _dc.has_signal("day_advanced") and not _dc.is_connected("day_advanced", _on_day_advanced):
		_dc.connect("day_advanced", _on_day_advanced)
	_refresh(true)

func _build_particles() -> void:
	_rain_mat = _make_rain_material()
	_rain = _make_emitter(_rain_mat, load("res://assets/ui/rain_drop.png") as Texture2D, 350)
	_rain.position = Vector2(320, -12)
	add_child(_rain)
	_snow = _make_emitter(_make_snow_material(), load("res://assets/ui/snow_flake.png") as Texture2D, 180)
	_snow.position = Vector2(320, -12)
	_snow.visible = false
	add_child(_snow)
	_rain_player = AudioStreamPlayer.new()
	_rain_player.bus = "SFX"
	var loop_stream := load("res://assets/audio/sfx/rain_loop.wav") as AudioStreamWAV
	if loop_stream != null:
		loop_stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
		loop_stream.loop_begin = 0
		loop_stream.loop_end = int(loop_stream.get_length() * float(loop_stream.mix_rate))
		_rain_player.stream = loop_stream
	add_child(_rain_player)

func _make_emitter(mat: ParticleProcessMaterial, tex: Texture2D, amount: int) -> GPUParticles2D:
	var p := GPUParticles2D.new()
	p.amount = amount
	p.lifetime = 1.5
	p.preprocess = 1.5
	p.explosiveness = 0.0
	p.process_material = mat
	p.texture = tex
	p.emitting = false
	return p

func _make_rain_material() -> ParticleProcessMaterial:
	var m := ParticleProcessMaterial.new()
	m.particle_flag_disable_z = true
	m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	m.emission_box_extents = Vector3(340, 4, 1)
	m.direction = Vector3(0, 1, 0)
	m.spread = 4.0
	m.initial_velocity_min = 250.0
	m.initial_velocity_max = 290.0
	m.gravity = Vector3.ZERO
	return m

func _make_snow_material() -> ParticleProcessMaterial:
	var m := ParticleProcessMaterial.new()
	m.particle_flag_disable_z = true
	m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	m.emission_box_extents = Vector3(340, 4, 1)
	m.direction = Vector3(0.3, 1, 0)
	m.spread = 38.0
	m.initial_velocity_min = 32.0
	m.initial_velocity_max = 55.0
	m.gravity = Vector3(0, 6, 0)
	return m

func _process(delta: float) -> void:
	if _dc == null:
		return
	# Keep emitters over the visible farm area (default particle AABB
	# culling would otherwise hide rain when the camera is far west/east).
	var cam := get_viewport().get_camera_2d() if is_inside_tree() else null
	if cam != null:
		var cx := cam.get_screen_center_position().x
		if _rain != null:
			_rain.position.x = cx
		if _snow != null:
			_snow.position.x = cx
	_flash = maxf(0.0, _flash - delta * 3.0)
	var weather_now := int(_dc.call("get_weather")) if _dc.has_method("get_weather") else 0
	if weather_now == 3:
		_flash_timer -= delta
		if _flash_timer <= 0.0:
			_flash_timer = _rng.randf_range(3.0, 9.0)
			_flash = 0.4
			var director := _resolve_audio_director()
			if director != null and director.has_method("play_sfx"):
				director.call("play_sfx", "thunder")
	var golden := _resolve_golden()
	if golden != null and _dc.has_method("get_current_tint"):
		var base: Color = _dc.call("get_current_tint")
		var wt: Color = WEATHER_TINTS[clampi(weather_now, 0, 3)]
		var f := 1.0 + _flash
		golden.color = Color(minf(base.r * wt.r * f, 1.6), minf(base.g * wt.g * f, 1.6), minf(base.b * wt.b * f, 1.6))
	_refresh(false)

func _refresh(force: bool) -> void:
	if _dc == null or not _dc.has_method("get_weather"):
		return
	var w := int(_dc.call("get_weather"))
	var season := int(_dc.call("get_season")) if _dc.has_method("get_season") else 0
	if not force and w == _applied_weather and season == _applied_season:
		return
	_applied_weather = w
	_applied_season = season
	var snowing := season == 3 and w >= 1
	var raining := (w == 2 or w == 3) and not snowing
	if _rain != null and _rain_mat != null:
		_rain.emitting = raining
		if w == 3:
			_rain.amount = 650
			_rain_mat.direction = Vector3(-0.3, 1, 0).normalized()
			_rain_mat.initial_velocity_min = 330.0
			_rain_mat.initial_velocity_max = 380.0
		else:
			_rain.amount = 350
			_rain_mat.direction = Vector3(0, 1, 0)
			_rain_mat.initial_velocity_min = 250.0
			_rain_mat.initial_velocity_max = 290.0
	if _snow != null:
		_snow.emitting = snowing
		_snow.visible = snowing
	if _rain_player != null and _rain_player.stream != null:
		var should_play := raining or snowing
		if should_play and not _rain_player.playing:
			_rain_player.play()
		elif not should_play and _rain_player.playing:
			_rain_player.stop()
		if _rain_player.playing:
			_rain_player.volume_db = -14.0 if w == 3 else -20.0
	_apply_season_tints(season)

func _apply_season_tints(season: int) -> void:
	var farm := get_parent()
	if farm == null:
		return
	var ground := farm.get_node_or_null("GroundLayer") as CanvasItem
	if ground != null:
		ground.modulate = SEASON_GROUND_TINTS[clampi(season, 0, 3)]
	var tree_tint: Color = SEASON_TREE_TINTS[clampi(season, 0, 3)]
	for child in farm.get_children():
		if child is Sprite2D and (child.name.begins_with("Tree") or child.name.begins_with("BigTree") or child.name.begins_with("FruitTree")):
			(child as CanvasItem).modulate = tree_tint

func _on_weather_changed(_w: int) -> void:
	_refresh(true)

func _on_day_advanced(_day: int) -> void:
	_refresh(true)

func _resolve_golden() -> CanvasModulate:
	if _dc != null:
		var g := _dc.get_node_or_null("GoldenGrade") as CanvasModulate
		if g != null:
			return g
	var farm := get_parent()
	if farm != null:
		return farm.get_node_or_null("GoldenGrade") as CanvasModulate
	return null

func _resolve_audio_director() -> Node:
	if not is_inside_tree():
		return null
	var farm := get_parent()
	if farm != null and farm.get_parent() != null:
		var found := farm.get_parent().get_node_or_null("AudioDirector")
		if found != null:
			return found
	return null
