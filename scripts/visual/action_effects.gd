extends Node2D
## Slice 7.9: pooled one-shot farming effects driven by existing signals.
## - action_completed (actor-local by design: fires only for this peer's
##   own successful actions, including a client's own RPC actions) drives
##   till/plant/water/harvest bursts. Rejected actions emit action_failed
##   instead, so they never show success effects. No new RPCs: an observer
##   peer does not see another player's tool bursts (documented limitation).
## - FarmGrid.cell_changed drives a one-time sparkle when a crop matures
##   (visible on both peers, since grid state replicates).
## - objective_completed adds a small sparkle burst at the local player.
## Effects are plain sprites with pooled lifetimes (max 48 alive), freed
## on expiry or scene teardown; nothing here touches gameplay state.

const MAX_ACTIVE := 48

var _tex_dirt: Texture2D
var _tex_sparkle: Texture2D
var _tex_droplet: Texture2D
var _active: Array = []
var _mature_seen: Dictionary = {}
var _grid: Node
var _farm_mgr: Node

func _ready() -> void:
	z_index = 5
	_tex_dirt = load("res://assets/sprites/environment/fx_dirt.png") as Texture2D
	_tex_sparkle = load("res://assets/sprites/environment/fx_sparkle.png") as Texture2D
	_tex_droplet = load("res://assets/sprites/environment/fx_droplet.png") as Texture2D
	_grid = get_node_or_null("../FarmGrid")
	_farm_mgr = get_node_or_null("../FarmingManager")
	if _farm_mgr != null and _farm_mgr.has_signal("action_completed"):
		var completed := Callable(self, "_on_action_completed")
		if not _farm_mgr.is_connected("action_completed", completed):
			_farm_mgr.connect("action_completed", completed)
	if _grid != null:
		if _grid.has_signal("cell_changed"):
			var changed := Callable(self, "_on_cell_changed")
			if not _grid.is_connected("cell_changed", changed):
				_grid.connect("cell_changed", changed)
		if _grid.has_signal("grid_reset"):
			var reset := Callable(self, "_on_grid_reset")
			if not _grid.is_connected("grid_reset", reset):
				_grid.connect("grid_reset", reset)
	var objective := get_node_or_null("../ObjectiveManager")
	if objective != null and objective.has_signal("objective_completed"):
		var done := Callable(self, "_on_objective_completed")
		if not objective.is_connected("objective_completed", done):
			objective.connect("objective_completed", done)
	_rescan_mature()

func _process(delta: float) -> void:
	for i in range(_active.size() - 1, -1, -1):
		var entry: Dictionary = _active[i]
		var spr: Sprite2D = entry["spr"]
		if spr == null or not is_instance_valid(spr):
			_active.remove_at(i)
			continue
		var life: float = float(entry["life"]) - delta
		var max_life: float = float(entry["max_life"])
		if life <= 0.0:
			_active.remove_at(i)
			spr.queue_free()
			continue
		entry["life"] = life
		var vel: Vector2 = entry["vel"]
		vel.y += float(entry["grav"]) * delta
		entry["vel"] = vel
		spr.position += vel * delta
		spr.modulate.a = clampf(life / max_life * 1.6, 0.0, 1.0)

func active_count() -> int:
	return _active.size()

func _cell_center(cell: Vector2i) -> Vector2:
	if _grid != null and _grid.has_method("cell_to_world"):
		return _grid.call("cell_to_world", cell)
	return global_position

func _spawn(tex: Texture2D, pos: Vector2, vel: Vector2, life: float, grav: float, tint: Color = Color.WHITE, scl: float = 1.0) -> void:
	if tex == null or _active.size() >= MAX_ACTIVE:
		return
	var spr := Sprite2D.new()
	spr.texture = tex
	spr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	spr.position = pos
	spr.modulate = tint
	spr.scale = Vector2.ONE * scl
	add_child(spr)
	_active.append({"spr": spr, "vel": vel, "life": life, "max_life": life, "grav": grav})

func _on_action_completed(action: StringName, cell: Vector2i) -> void:
	var center := _cell_center(cell)
	match action:
		FarmingManager.ACTION_TILL:
			for i in 6:
				var off := Vector2(randf_range(-5.0, 5.0), randf_range(1.0, 6.0))
				_spawn(_tex_dirt, center + off, Vector2(randf_range(-26.0, 26.0), randf_range(-46.0, -16.0)), randf_range(0.32, 0.45), 190.0, Color(1, 0.95, 0.9), 0.8)
		FarmingManager.ACTION_PLANT:
			for i in 4:
				var off2 := Vector2(randf_range(-4.0, 4.0), randf_range(-2.0, 3.0))
				_spawn(_tex_dirt, center + off2, Vector2(randf_range(-8.0, 8.0), randf_range(-14.0, -4.0)), randf_range(0.24, 0.34), 130.0, Color(1, 0.9, 0.8), 0.45)
			_spawn(_tex_sparkle, center + Vector2(0, -6), Vector2(0, -8), 0.35, 0.0, Color.WHITE, 0.8)
		FarmingManager.ACTION_WATER:
			for i in 5:
				var off3 := Vector2(randf_range(-6.0, 6.0), -14.0)
				_spawn(_tex_droplet, center + off3, Vector2(randf_range(-6.0, 6.0), randf_range(30.0, 48.0)), randf_range(0.3, 0.42), 60.0, Color.WHITE, 1.0)
		FarmingManager.ACTION_HARVEST:
			for i in 3:
				_spawn(_tex_sparkle, center + Vector2(randf_range(-6.0, 6.0), randf_range(-8.0, 0.0)), Vector2(randf_range(-12.0, 12.0), randf_range(-34.0, -18.0)), 0.45, 30.0, Color.WHITE, 1.0)
			for j in 4:
				_spawn(_tex_dirt, center + Vector2(randf_range(-5.0, 5.0), randf_range(0.0, 5.0)), Vector2(randf_range(-18.0, 18.0), randf_range(-30.0, -12.0)), 0.38, 170.0, Color(1, 0.95, 0.9), 0.65)

func _crop_is_mature(cell: Vector2i) -> bool:
	if _grid == null or not _grid.has_method("get_cell"):
		return false
	var data: Dictionary = _grid.call("get_cell", cell)
	var crop_id := StringName(data.get("crop_id", &""))
	if crop_id == &"":
		return false
	var database = _grid.get("database")
	if database == null or not database.has_method("get_crop"):
		return false
	var definition = database.call("get_crop", crop_id)
	if definition == null or not definition.has_method("get_mature_stage"):
		return false
	return int(data.get("growth_stage", 0)) >= int(definition.call("get_mature_stage"))

func _on_cell_changed(cell: Vector2i) -> void:
	if _crop_is_mature(cell):
		if not _mature_seen.has(cell):
			_mature_seen[cell] = true
			var center := _cell_center(cell)
			_spawn(_tex_sparkle, center + Vector2(0, -8), Vector2(0, -6), 0.5, 0.0, Color(1, 1, 1, 1), 0.9)
			_spawn(_tex_sparkle, center + Vector2(-5, -3), Vector2(-4, -10), 0.42, 0.0, Color(1, 0.95, 0.8), 0.7)
	else:
		_mature_seen.erase(cell)

func _on_grid_reset() -> void:
	_rescan_mature()

func _rescan_mature() -> void:
	_mature_seen.clear()
	if _grid == null or not _grid.has_method("get_cell"):
		return
	var size: Vector2i = _grid.get("grid_size")
	for y in size.y:
		for x in size.x:
			var cell := Vector2i(x, y)
			if _crop_is_mature(cell):
				_mature_seen[cell] = true

func _on_objective_completed(_objective_id: StringName, _reward_money: int) -> void:
	var player := GameManager.get_local_player() as Node2D
	if player == null:
		return
	for i in 8:
		var ang := TAU * float(i) / 8.0
		var vel := Vector2(cos(ang), sin(ang) - 0.6) * randf_range(18.0, 34.0)
		_spawn(_tex_sparkle, player.global_position + Vector2(0, -14), vel, randf_range(0.4, 0.6), 24.0, Color(1, 0.95, 0.8), 1.0)
