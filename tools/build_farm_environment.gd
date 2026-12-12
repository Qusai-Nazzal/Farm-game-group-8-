extends Node
## Slice 7.7 farm composition builder (dev tool, run via
## tools/build_farm_environment.tscn). Rebuilds Farm.tscn presentation
## layers on the original farm_tileset_v2 atlas without touching gameplay
## semantics: FarmGrid cell data, crop stages (same atlas coords), soil
## tilled dry/wet coords (visualizer exports), collision shapes (the
## CollisionLayer keeps the Kenney tileset and only gains matching
## blocker cells under new fences/house), spawns and Oliver placement.
## Deterministic (seeded scatter).

const FARM_SCENE := "res://scenes/world/Farm.tscn"
const NEW_TILESET := "res://resources/tilesets/farm_tileset_v2.tres"
# E.4: ground terrain comes from the vendor TheTogi TileSet (see
# docs/thetogi_vendor_setup.md); soil/decorations keep farm_tileset_v2
# (soil, crops, fences, house, trees unchanged this slice).
const GROUND_TILESET := "res://resources/tilesets/farm_ground_thetogi.tres"
const BLOCKER_COORD := Vector2i(3, 3)

var _rng := RandomNumberGenerator.new()

func _ready() -> void:
	_rng.seed = 77
	var packed := load(FARM_SCENE) as PackedScene
	var farm := packed.instantiate()
	add_child(farm)
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	var grid: Node = farm.get_node("FarmGrid")
	var ground := farm.get_node("GroundLayer") as TileMapLayer
	var soil := farm.get_node("SoilLayer") as TileMapLayer
	var decor := farm.get_node("DecorationsLayer") as TileMapLayer
	var collision := farm.get_node("CollisionLayer") as TileMapLayer
	var new_ts := load(NEW_TILESET) as TileSet
	var ground_ts := load(GROUND_TILESET) as TileSet
	if ground_ts == null:
		push_error("TheTogi ground TileSet missing (%s) — run tools/build_thetogi_ground_tileset.gd with the vendor pack installed (docs/thetogi_vendor_setup.md)" % GROUND_TILESET)
		get_tree().quit(1)
		return
	ground.tile_set = ground_ts
	soil.tile_set = new_ts
	decor.tile_set = new_ts
	# Collision stays physical but must not render (its Kenney tiles would
	# draw straight over the new decor layer).
	if collision != null:
		collision.visible = false
	# GrassBase flat polygon now sits under a full original ground pass;
	# tint it to the same base green so any edge gaps stay invisible.
	var grass_base := farm.get_node_or_null("GrassBase") as Polygon2D
	if grass_base != null:
		# Matched to the TheTogi grass base tone (edge gaps only).
		grass_base.color = Color(0.36, 0.64, 0.30)

	var size: Vector2i = grid.get("grid_size")
	var path_cells: Dictionary = {}
	var house_rect := Rect2i(33, 16, 6, 5)
	# path network: horizontal spine, spawn/Oliver spurs, house approach
	for x in range(3, 38):
		path_cells[Vector2i(x, 16)] = true
	for y in range(6, 23):
		path_cells[Vector2i(13, y)] = true
	for y in range(16, 20):
		path_cells[Vector2i(8, y)] = true
	for y in range(16, 20):
		path_cells[Vector2i(35, y)] = true
	# ground pass (TheTogi vendor atlas coords, see
	# tools/build_thetogi_ground_tileset.gd): cobble paths, dirt house
	# footprint, near-uniform grass (75/25 two-tile scatter avoids the
	# quilting the contrastier dense grass tile caused in E.3).
	var cobble_slots: Array[Vector2i] = [Vector2i(8, 0), Vector2i(1, 2)]
	var dirt_slots: Array[Vector2i] = [Vector2i(6, 0), Vector2i(7, 0)]
	var grass_slots: Array[Vector2i] = [Vector2i(0, 0), Vector2i(0, 0), Vector2i(0, 0), Vector2i(1, 0)]
	for y in size.y:
		for x in size.x:
			var cell := Vector2i(x, y)
			var coord: Vector2i
			if house_rect.has_point(cell):
				coord = dirt_slots[(x + y) % 2]
			elif path_cells.has(cell):
				coord = cobble_slots[(x + y) % 2]
			else:
				coord = grass_slots[absi(hash(cell)) % grass_slots.size()]
			ground.set_cell(cell, 0, coord)
	# soil pass: untilled variants exactly on SOIL_BED terrain cells
	var bed_min := Vector2i(999, 999)
	var bed_max := Vector2i(-1, -1)
	for y in size.y:
		for x in size.x:
			var cell := Vector2i(x, y)
			if int(grid.call("get_terrain", cell)) == 1:
				soil.set_cell(cell, 0, Vector2i(x % 2, 1))
				bed_min.x = mini(bed_min.x, x)
				bed_min.y = mini(bed_min.y, y)
				bed_max.x = maxi(bed_max.x, x)
				bed_max.y = maxi(bed_max.y, y)
			else:
				soil.erase_cell(cell)
	# decorations: clear, then fences around the bed block (gaps at paths)
	for cell in decor.get_used_cells():
		decor.erase_cell(cell)
	var fence_cells: Array[Vector2i] = []
	if bed_max.x >= 0:
		var fx0 := bed_min.x - 1
		var fx1 := bed_max.x + 1
		var fy0 := bed_min.y - 1
		var fy1 := bed_max.y + 1
		for x in range(fx0, fx1 + 1):
			for fy in [fy0, fy1]:
				var c := Vector2i(x, fy)
				if not path_cells.has(c) and not house_rect.has_point(c):
					decor.set_cell(c, 0, Vector2i(0, 6))
					fence_cells.append(c)
		for y in range(fy0, fy1 + 1):
			for fx in [fx0, fx1]:
				var c2 := Vector2i(fx, y)
				if not path_cells.has(c2) and not house_rect.has_point(c2):
					decor.set_cell(c2, 0, Vector2i(1, 6))
					fence_cells.append(c2)
	for fc in fence_cells:
		collision.set_cell(fc, 0, BLOCKER_COORD)
	# farmhouse at the top-right (decor tiles + matching collision footprint);
	# shifted one row down from the first build so the roof clears the HUD
	# money pill. Clear any previous footprint collision first (idempotent).
	for y in range(1, 7):
		for x in range(32, 38):
			collision.erase_cell(Vector2i(x, y))
	for y in range(16, 21):
		for x in range(33, 39):
			collision.erase_cell(Vector2i(x, y))
	for x in range(33, 39):
		decor.set_cell(Vector2i(x, 16), 0, Vector2i(7 + (x % 2), 0))
		decor.set_cell(Vector2i(x, 20), 0, Vector2i(9, 1))
		for y in range(17, 20):
			decor.set_cell(Vector2i(x, y), 0, Vector2i(7 + (x % 2), 1))
	decor.set_cell(Vector2i(34, 17), 0, Vector2i(8, 1))
	decor.set_cell(Vector2i(37, 17), 0, Vector2i(8, 1))
	decor.set_cell(Vector2i(35, 19), 0, Vector2i(9, 0))
	for y in range(16, 21):
		for x in range(33, 39):
			collision.set_cell(Vector2i(x, y), 0, BLOCKER_COORD)
	# trees along the top edge and corners (grass cells only, off paths)
	var tree_spots: Array[Vector2i] = [Vector2i(3, 1), Vector2i(10, 1), Vector2i(17, 1), Vector2i(24, 1), Vector2i(30, 1), Vector2i(2, 20), Vector2i(38, 20), Vector2i(5, 10)]
	for i in tree_spots.size():
		var c: Vector2i = tree_spots[i]
		if int(grid.call("get_terrain", c)) != 0 or path_cells.has(c) or house_rect.has_point(c):
			continue
		var slot: Vector2i = Vector2i(6, 4) if i % 3 == 0 else (Vector2i(6, 5) if i % 3 == 1 else Vector2i(6, 2))
		decor.set_cell(c, 0, slot)
	# seeded scatter of small dressing on grass, away from paths/spawns/Oliver
	var spawn_tiles: Array[Vector2i] = [Vector2i(13, 16), Vector2i(20, 16), Vector2i(8, 18)]
	var scatter_slots: Array[Vector2i] = [Vector2i(8, 5), Vector2i(0, 10), Vector2i(2, 10), Vector2i(5, 4), Vector2i(4, 5), Vector2i(4, 4), Vector2i(8, 6)]
	var placed := 0
	var attempts := 0
	while placed < 26 and attempts < 240:
		attempts += 1
		var c := Vector2i(_rng.randi_range(1, 38), _rng.randi_range(1, 21))
		if int(grid.call("get_terrain", c)) != 0 or path_cells.has(c) or house_rect.has_point(c):
			continue
		if decor.get_cell_atlas_coords(c) != Vector2i(-1, -1):
			continue
		var too_close := false
		for sp in spawn_tiles:
			if absi(c.x - sp.x) + absi(c.y - sp.y) <= 2:
				too_close = true
		if too_close:
			continue
		decor.set_cell(c, 0, scatter_slots[_rng.randi_range(0, scatter_slots.size() - 1)])
		placed += 1
	# two large framing trees (original tree.png sprites)
	var tree_tex: Texture2D = load("res://assets/sprites/environment/tree.png") as Texture2D
	for spec in [[Vector2(30, 132), "BigTreeL"], [Vector2(612, 128), "BigTreeR"]]:
		var existing := farm.get_node_or_null(spec[1]) as Sprite2D
		if existing != null:
			existing.position = spec[0]
			continue
		var spr := Sprite2D.new()
		spr.name = spec[1]
		spr.texture = tree_tex
		spr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		spr.position = spec[0]
		farm.add_child(spr)
		spr.owner = farm
	# ambient butterflies (decorative sprites; see scripts/visual/butterfly.gd)
	var butterfly_script := load("res://scripts/visual/butterfly.gd") as GDScript
	for spec2 in [[Vector2(150, 190), "Butterfly1"], [Vector2(470, 130), "Butterfly2"]]:
		var existing_b := farm.get_node_or_null(spec2[1]) as Sprite2D
		if existing_b != null:
			existing_b.position = spec2[0]
			continue
		var bf := Sprite2D.new()
		bf.name = spec2[1]
		bf.position = spec2[0]
		bf.set_script(butterfly_script)
		farm.add_child(bf)
		bf.owner = farm
	# pooled action-effects node (Slice 7.9; signal-driven, no gameplay state)
	if farm.get_node_or_null("ActionEffects") == null:
		var fx := Node2D.new()
		fx.name = "ActionEffects"
		fx.set_script(load("res://scripts/visual/action_effects.gd") as GDScript)
		farm.add_child(fx)
		fx.owner = farm
	# warm golden-hour grade for the world layer (HUD layer unaffected)
	if farm.get_node_or_null("GoldenGrade") == null:
		var grade := CanvasModulate.new()
		grade.name = "GoldenGrade"
		grade.color = Color(1.0, 0.98, 0.93, 1.0)
		farm.add_child(grade)
		grade.owner = farm
	# refresh soil visuals through the visualizer so initial state is coherent
	var visualizer := farm.get_node_or_null("FarmVisualizer")
	if visualizer != null and visualizer.has_method("refresh_all"):
		visualizer.call("refresh_all")
	var out := PackedScene.new()
	var pack_err := out.pack(farm)
	print("PACK err=", pack_err)
	var save_err := ResourceSaver.save(out, FARM_SCENE)
	print("BUILD-FARM done save_err=", save_err)
	get_tree().quit(0 if save_err == OK else 1)
