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
# E.8: soil and crop layers move to vendor TileSets (see
# tools/build_thetogi_soil_crop_tilesets.gd); gameplay coords/logic unchanged.
const SOIL_TILESET := "res://resources/tilesets/farm_soil_thetogi.tres"
const CROP_TILESET := "res://resources/tilesets/farm_crops_thetogi.tres"
const BLOCKER_COORD := Vector2i(3, 3)
# E.5: vendor TheTogi dressing (see docs/thetogi_vendor_setup.md). Sprites
# are placed by this builder into Farm.tscn; no pack pixels are tracked.
const VENDOR := "res://vendor/thetogi/StarterVillage/16x16"

func _add_dressing_sprite(farm: Node, node_name: String, tex_path: String, bottom_pos: Vector2) -> void:
	var tex := load(tex_path) as Texture2D
	if tex == null:
		push_error("E.5 dressing texture missing (vendor pack installed?): " + tex_path)
		return
	var spr := farm.get_node_or_null(node_name) as Sprite2D
	if spr == null:
		spr = Sprite2D.new()
		spr.name = node_name
		farm.add_child(spr)
		spr.owner = farm
	spr.texture = tex
	spr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	spr.position = Vector2(bottom_pos.x, bottom_pos.y - tex.get_height() / 2.0)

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
	grid.set("database", load("res://resources/items/item_database.tres"))
	var ground := farm.get_node("GroundLayer") as TileMapLayer
	var soil := farm.get_node("SoilLayer") as TileMapLayer
	var decor := farm.get_node("DecorationsLayer") as TileMapLayer
	var collision := farm.get_node("CollisionLayer") as TileMapLayer
	var ground_ts := load(GROUND_TILESET) as TileSet
	var soil_ts := load(SOIL_TILESET) as TileSet
	var crop_ts := load(CROP_TILESET) as TileSet
	if ground_ts == null or soil_ts == null or crop_ts == null:
		push_error("TheTogi TileSets missing — run tools/build_thetogi_ground_tileset.gd and tools/build_thetogi_soil_crop_tilesets.gd with the vendor pack installed (docs/thetogi_vendor_setup.md)")
		get_tree().quit(1)
		return
	ground.tile_set = ground_ts
	soil.tile_set = soil_ts
	decor.tile_set = crop_ts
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
	# Cobble junction corners + dirt top edge north of the house footprint
	# (softens the hard path/grass and house-yard boundaries).
	for junction in [Vector2i(13, 16), Vector2i(8, 16)]:
		ground.set_cell(junction, 0, Vector2i(9, 2))
	for x in range(33, 39):
		ground.set_cell(Vector2i(x, 15), 0, Vector2i(3, 1))

	# soil pass: untilled variants exactly on SOIL_BED terrain cells.
	# Index (y%4)*2+(x%2) matches the visualizer's untilled export below.
	var untilled_slots: Array[Vector2i] = [Vector2i(6, 0), Vector2i(7, 0), Vector2i(6, 1), Vector2i(7, 0), Vector2i(6, 0), Vector2i(7, 0), Vector2i(6, 1), Vector2i(7, 0)]
	var bed_min := Vector2i(999, 999)
	var bed_max := Vector2i(-1, -1)
	for y in size.y:
		for x in size.x:
			var cell := Vector2i(x, y)
			if int(grid.call("get_terrain", cell)) == 1:
				soil.set_cell(cell, 0, untilled_slots[(absi(y) % 4) * 2 + (x % 2)])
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
	var fence_top_y := -1
	var fence_bottom_y := -1
	if bed_max.x >= 0:
		var fx0 := bed_min.x - 1
		var fx1 := bed_max.x + 1
		var fy0 := bed_min.y - 1
		var fy1 := bed_max.y + 1
		fence_top_y = fy0
		fence_bottom_y = fy1
		for x in range(fx0, fx1 + 1):
			for fy in [fy0, fy1]:
				var c := Vector2i(x, fy)
				if not path_cells.has(c) and not house_rect.has_point(c):
					fence_cells.append(c)
		for y in range(fy0, fy1 + 1):
			for fx in [fx0, fx1]:
				var c2 := Vector2i(fx, y)
				if not path_cells.has(c2) and not house_rect.has_point(c2):
					fence_cells.append(c2)
	for fc in fence_cells:
		collision.set_cell(fc, 0, BLOCKER_COORD)
	# E.5 fences: vendor fence sprites on the exact production fence cells
	# (decor tiles replaced; collision blockers above are unchanged).
	for fc in fence_cells:
		var is_horizontal := fc.y == fence_top_y or fc.y == fence_bottom_y
		var fence_path := VENDOR + ("/props/fence_h.png" if is_horizontal else "/props/fence_v.png")
		var fence_center: Vector2 = grid.call("cell_to_world", fc)
		_add_dressing_sprite(farm, "Fence_%d_%d" % [fc.x, fc.y], fence_path, fence_center + Vector2(0, 7))
	# Farmhouse (E.5): TheTogi inn sprite bottom-anchored to the production
	# footprint rect (x33..38, bottom y=336). The old tile house painting is
	# gone (decor was cleared above); collision now covers rows 14..20 so
	# the full sprite body (roof included) blocks correctly, while the
	# entrance frontage at the bottom edge stays reachable from the south.
	# Clear any previous footprint collision first (idempotent).
	for y in range(1, 7):
		for x in range(32, 38):
			collision.erase_cell(Vector2i(x, y))
	for y in range(14, 21):
		for x in range(33, 39):
			collision.erase_cell(Vector2i(x, y))
	for y in range(14, 21):
		for x in range(33, 39):
			collision.set_cell(Vector2i(x, y), 0, BLOCKER_COORD)
	_add_dressing_sprite(farm, "FarmhouseInn", VENDOR + "/buildings/inn.png", Vector2(576, 336))
	# Trees (E.5): whole vendor sprites at the production spots plus three
	# background spots along the top rows, varied silhouettes cycled by
	# index. Single-cell trunk blockers replace the old walk-through decor.
	var tree_files: Array[String] = ["tree_oak.png", "tree_pine.png", "tree_round_blossom.png", "tree_apple.png", "tree_oak_small.png", "tree_pine_small.png", "tree_round_autumn.png", "tree_oak_large.png"]
	var tree_spots: Array[Vector2i] = [Vector2i(3, 1), Vector2i(10, 1), Vector2i(17, 1), Vector2i(24, 1), Vector2i(30, 1), Vector2i(2, 20), Vector2i(38, 20), Vector2i(5, 10), Vector2i(6, 0), Vector2i(20, 0), Vector2i(36, 1)]
	for i in tree_spots.size():
		var c: Vector2i = tree_spots[i]
		# Place on any open ground (incl. PATH-terrain cells, which render
		# as grass here); skip only beds (1) and blocked border (4).
		var spot_terrain := int(grid.call("get_terrain", c))
		if spot_terrain == 1 or spot_terrain == 4 or path_cells.has(c) or house_rect.has_point(c):
			continue
		var tree_bottom: Vector2 = grid.call("cell_to_world", c) + Vector2(0, 10)
		_add_dressing_sprite(farm, "Tree%d" % i, VENDOR + "/nature/" + tree_files[i % tree_files.size()], tree_bottom)
		collision.set_cell(c, 0, BLOCKER_COORD)
	# Seeded scatter of small vendor dressing sprites on grass, away from
	# paths/spawns/Oliver/trees/fences (same seeded candidates as before,
	# rendered as whole small sprites instead of decor tiles).
	var spawn_tiles: Array[Vector2i] = [Vector2i(13, 16), Vector2i(20, 16), Vector2i(8, 18)]
	var scatter_files: Array[String] = ["flowers_mixed.png", "rock_small.png", "mushrooms_brown.png", "bush_flowers_yellow.png", "tall_grass_a.png", "flowers_white_yellow.png", "rock_mossy.png"]
	var placed := 0
	var attempts := 0
	while placed < 26 and attempts < 240:
		attempts += 1
		var c := Vector2i(_rng.randi_range(1, 38), _rng.randi_range(1, 21))
		if int(grid.call("get_terrain", c)) != 0 or path_cells.has(c) or house_rect.has_point(c):
			continue
		if tree_spots.has(c) or fence_cells.has(c):
			continue
		if decor.get_cell_atlas_coords(c) != Vector2i(-1, -1):
			continue
		var too_close := false
		for sp in spawn_tiles:
			if absi(c.x - sp.x) + absi(c.y - sp.y) <= 2:
				too_close = true
		if too_close:
			continue
		var scatter_bottom: Vector2 = grid.call("cell_to_world", c) + Vector2(0, 7)
		_add_dressing_sprite(farm, "Scatter%d" % placed, VENDOR + "/nature/" + scatter_files[placed % scatter_files.size()], scatter_bottom)
		placed += 1
	# Two large framing trees (E.5 vendor textures; bottoms aligned to the
	# original sprite footprints at y=156 / y=152).
	var big_specs: Array = [
		[132.0, "BigTreeL", VENDOR + "/nature/tree_oak_large.png"],
		[128.0, "BigTreeR", VENDOR + "/nature/tree_pine_large.png"],
	]
	var big_xs: Array[float] = [30.0, 612.0]
	for i in big_specs.size():
		var spec: Array = big_specs[i]
		var old_center_y: float = spec[0]
		var bottom_y := old_center_y + 24.0
		_add_dressing_sprite(farm, spec[1], spec[2], Vector2(big_xs[i], bottom_y))

	# Landmark-adjacent props + bed dressing (fixed spots, vendor sprites).
	_add_dressing_sprite(farm, "WellProp", VENDOR + "/buildings/well.png", Vector2(492, 330))
	_add_dressing_sprite(farm, "CrateProp", VENDOR + "/props/crate.png", Vector2(514, 334))
	_add_dressing_sprite(farm, "SignProp", VENDOR + "/props/signpost.png", Vector2(240, 256))
	if bed_max.x >= 0:
		var scarecrow_cell := Vector2i(bed_min.x - 2, bed_min.y)
		var scarecrow_bottom: Vector2 = grid.call("cell_to_world", scarecrow_cell) + Vector2(0, 8)
		_add_dressing_sprite(farm, "ScarecrowProp", VENDOR + "/props/scarecrow.png", scarecrow_bottom)
		var hay_cell := Vector2i(bed_max.x + 2, bed_max.y + 1)
		if grid.is_in_bounds(hay_cell) and int(grid.call("get_terrain", hay_cell)) == 0:
			var hay_bottom: Vector2 = grid.call("cell_to_world", hay_cell) + Vector2(0, 8)
			_add_dressing_sprite(farm, "HayProp", VENDOR + "/props/hay_bale.png", hay_bottom)
	# Chicken coop (F5): fenced SW yard (cells x0..6, y17..22) with a gate
	# gap on the east fence at (6,20); nesting crates + hay + gate sign;
	# the scene-owned AnimalManager simulates the flock inside coop_rect.
	var coop_fence: Array[Vector2i] = []
	for cx in range(0, 7):
		coop_fence.append(Vector2i(cx, 17))
		coop_fence.append(Vector2i(cx, 22))
	for cy in range(18, 22):
		coop_fence.append(Vector2i(0, cy))
		if cy != 20:
			coop_fence.append(Vector2i(6, cy))
	for fc2 in coop_fence:
		collision.set_cell(fc2, 0, BLOCKER_COORD)
		var is_coop_h := fc2.y == 17 or fc2.y == 22
		var coop_fence_path := VENDOR + ("/props/fence_h.png" if is_coop_h else "/props/fence_v.png")
		var coop_fence_center: Vector2 = grid.call("cell_to_world", fc2)
		_add_dressing_sprite(farm, "CoopFence_%d_%d" % [fc2.x, fc2.y], coop_fence_path, coop_fence_center + Vector2(0, 7))
	_add_dressing_sprite(farm, "NestCrate0", VENDOR + "/props/crate.png", grid.call("cell_to_world", Vector2i(1, 18)) + Vector2(0, 8))
	_add_dressing_sprite(farm, "NestCrate1", VENDOR + "/props/crate.png", grid.call("cell_to_world", Vector2i(2, 18)) + Vector2(0, 8))
	_add_dressing_sprite(farm, "NestCrate2", VENDOR + "/props/crate.png", grid.call("cell_to_world", Vector2i(1, 19)) + Vector2(0, 8))
	_add_dressing_sprite(farm, "CoopHay", VENDOR + "/props/hay_bale.png", grid.call("cell_to_world", Vector2i(5, 18)) + Vector2(0, 8))
	_add_dressing_sprite(farm, "CoopSign", VENDOR + "/props/signpost.png", grid.call("cell_to_world", Vector2i(6, 20)) + Vector2(0, 8))
	var animal_mgr := farm.get_node_or_null("AnimalManager")
	if animal_mgr == null:
		animal_mgr = Node.new()
		animal_mgr.name = "AnimalManager"
		farm.add_child(animal_mgr)
		animal_mgr.owner = farm
	animal_mgr.set_script(load("res://scripts/animals/animal_manager.gd"))
	animal_mgr.set("coop_rect", Rect2(10, 282, 76, 74))
	# Weather/season presentation (F6): visuals only; authoritative state
	# lives in DayCycleManager.
	var weather_mgr := farm.get_node_or_null("WeatherManager")
	if weather_mgr == null:
		weather_mgr = Node.new()
		weather_mgr.name = "WeatherManager"
		farm.add_child(weather_mgr)
		weather_mgr.owner = farm
	weather_mgr.set_script(load("res://scripts/systems/weather_manager.gd"))

	# Objectives (F3): wire the definition list (harvest legacy first).
	var objective_mgr := farm.get_node_or_null("ObjectiveManager")
	if objective_mgr != null:
		var objective_list: Array[ObjectiveDefinition] = []
		for objective_path in [
			"res://resources/objectives/harvest_crops.tres",
			"res://resources/objectives/sell_produce.tres",
			"res://resources/objectives/craft_first.tres",
			"res://resources/objectives/earn_100.tres",
			"res://resources/objectives/collect_eggs.tres",
		]:
			objective_list.append(load(objective_path) as ObjectiveDefinition)
		objective_mgr.set("definitions", objective_list)
		objective_mgr.set("definition", load("res://resources/objectives/harvest_crops.tres"))

	# Crafting service + workbench (E.9.3): scene-owned manager wired to
	# the item database and recipe resources; bench prop with a trunk-like
	# single-cell blocker so the player stands beside it to interact.
	var crafting_mgr := farm.get_node_or_null("CraftingManager")
	if crafting_mgr == null:
		crafting_mgr = Node.new()
		crafting_mgr.name = "CraftingManager"
		crafting_mgr.set_script(load("res://scripts/systems/crafting_manager.gd"))
		farm.add_child(crafting_mgr)
		crafting_mgr.owner = farm
	crafting_mgr.set("database", load("res://resources/items/item_database.tres"))
	var recipe_list: Array[RecipeDefinition] = []
	for recipe_path in [
		"res://resources/recipes/pumpkin_pie.tres",
		"res://resources/recipes/vegetable_stew.tres",
		"res://resources/recipes/tomato_jar.tres",
		"res://resources/recipes/fodder_bundle.tres",
		"res://resources/recipes/compost.tres",
		"res://resources/recipes/omelette.tres",
	]:
		recipe_list.append(load(recipe_path) as RecipeDefinition)
	crafting_mgr.set("recipes", recipe_list)
	var workbench := farm.get_node_or_null("Workbench") as Node2D
	if workbench == null:
		workbench = Node2D.new()
		workbench.name = "Workbench"
		workbench.set_script(load("res://scripts/interaction/workbench.gd"))
		farm.add_child(workbench)
		workbench.owner = farm
	workbench.position = Vector2(470, 332)
	var bench_sprite := workbench.get_node_or_null("BenchSprite") as Sprite2D
	var bench_tex := load(VENDOR + "/props/bench.png") as Texture2D
	if bench_sprite == null:
		bench_sprite = Sprite2D.new()
		bench_sprite.name = "BenchSprite"
		workbench.add_child(bench_sprite)
		bench_sprite.owner = farm
	if bench_tex != null:
		bench_sprite.texture = bench_tex
		bench_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		bench_sprite.position = Vector2(0, -bench_tex.get_height() / 2.0 + 6.0)
	var bench_cell: Vector2i = grid.call("world_to_cell", Vector2(470, 332))
	collision.set_cell(bench_cell, 0, BLOCKER_COORD)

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
	# (E.8: point its soil exports at the vendor soil tiles).
	var visualizer := farm.get_node_or_null("FarmVisualizer")
	if visualizer != null and visualizer.has_method("refresh_all"):
		visualizer.set("tilled_dry_atlas_coords", [Vector2i(6, 1), Vector2i(6, 0)])
		visualizer.set("tilled_watered_atlas_coords", [Vector2i(7, 0), Vector2i(7, 0)])
		visualizer.set("fertilized_tilled_coords", [Vector2i(7, 0), Vector2i(7, 0)])
		visualizer.set("untilled_atlas_coords", untilled_slots)
		visualizer.call("refresh_all")
	var out := PackedScene.new()
	var pack_err := out.pack(farm)
	print("PACK err=", pack_err)
	var save_err := ResourceSaver.save(out, FARM_SCENE)
	print("BUILD-FARM done save_err=", save_err)
	get_tree().quit(0 if save_err == OK else 1)
