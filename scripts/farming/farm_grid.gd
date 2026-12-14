class_name FarmGrid
extends Node2D

signal cell_changed(cell: Vector2i)
signal grid_reset

enum Terrain {
	GRASS,
	SOIL_BED,
	PATH,
	WATER,
	BLOCKED,
}

enum Result {
	OK,
	OUT_OF_BOUNDS,
	NOT_FARMABLE,
	NOT_TILLED,
	ALREADY_TILLED,
	CELL_OCCUPIED,
	NO_CROP,
	NOT_MATURE,
	ALREADY_WATERED,
	INVALID_CROP,
}

const DEFAULT_GRID_SIZE := Vector2i(40, 23)
const SNAPSHOT_VERSION := 1

const KEY_TERRAIN := "terrain"
const KEY_TILLED := "tilled"
const KEY_CROP_ID := "crop_id"
const KEY_GROWTH_STAGE := "growth_stage"
const KEY_WATERED_TODAY := "watered_today"
# F4 additive-optional keys (absent in legacy saves -> defaults below;
# validators tolerate absence so SNAPSHOT_VERSION stays 1).
const KEY_QUALITY := "quality"
const KEY_FERTILIZED := "fertilized"
const KEY_TREE_ID := "tree_id"
const KEY_TREE_STAGE := "tree_stage"
const KEY_FRUIT_READY := "fruit_ready"
const KEY_LAST_FRUIT_DAY := "last_fruit_day"

const TREE_TYPES: Array[StringName] = [&"apple_tree", &"orange_tree"]
const FRUIT_FOR_TREE := {&"apple_tree": &"apple", &"orange_tree": &"orange"}

@export var database: ItemDatabase
@export var grid_size: Vector2i = DEFAULT_GRID_SIZE
@export var soil_layer_path: NodePath = NodePath("../SoilLayer")
@export var ground_layer_path: NodePath = NodePath("../GroundLayer")
@export var collision_layer_path: NodePath = NodePath("../CollisionLayer")
@export var auto_initialize_from_layers: bool = true

var _cells: Dictionary = {}
var _soil_layer: TileMapLayer
var _ground_layer: TileMapLayer
var _collision_layer: TileMapLayer
var _initialized := false

func _ready() -> void:
	_resolve_layers()
	if auto_initialize_from_layers and _soil_layer != null:
		initialize_from_layers(_soil_layer, _ground_layer, _collision_layer)
	elif not _initialized:
		initialize(grid_size)

func initialize(new_grid_size: Vector2i = DEFAULT_GRID_SIZE, terrain_by_cell: Dictionary = {}) -> void:
	grid_size = Vector2i(maxi(1, new_grid_size.x), maxi(1, new_grid_size.y))
	_cells.clear()
	for y in grid_size.y:
		for x in grid_size.x:
			var cell := Vector2i(x, y)
			var terrain := int(terrain_by_cell.get(cell, Terrain.GRASS))
			_cells[cell] = _make_cell(terrain)
	_initialized = true
	grid_reset.emit()

func initialize_from_layers(soil_layer: TileMapLayer, ground_layer: TileMapLayer = null, collision_layer: TileMapLayer = null) -> void:
	_soil_layer = soil_layer
	_ground_layer = ground_layer
	_collision_layer = collision_layer
	var terrain_by_cell: Dictionary = {}
	if ground_layer != null:
		for cell in ground_layer.get_used_cells():
			terrain_by_cell[cell] = Terrain.PATH
	if soil_layer != null:
		for cell in soil_layer.get_used_cells():
			terrain_by_cell[cell] = Terrain.SOIL_BED
	if collision_layer != null:
		for cell in collision_layer.get_used_cells():
			terrain_by_cell[cell] = Terrain.BLOCKED
	initialize(grid_size, terrain_by_cell)

func world_to_cell(world_position: Vector2) -> Vector2i:
	var layer := _get_soil_layer()
	if layer != null:
		return layer.local_to_map(layer.to_local(world_position))
	var local_position := to_local(world_position) if is_inside_tree() else world_position
	return Vector2i(floori(local_position.x / float(Constants.TILE_SIZE)), floori(local_position.y / float(Constants.TILE_SIZE)))

func cell_to_world(cell: Vector2i) -> Vector2:
	var layer := _get_soil_layer()
	if layer != null:
		return layer.to_global(layer.map_to_local(cell))
	var local_centre := Vector2(cell.x * Constants.TILE_SIZE + Constants.TILE_SIZE * 0.5, cell.y * Constants.TILE_SIZE + Constants.TILE_SIZE * 0.5)
	return to_global(local_centre) if is_inside_tree() else local_centre

func is_in_bounds(cell: Vector2i) -> bool:
	return cell.x >= 0 and cell.y >= 0 and cell.x < grid_size.x and cell.y < grid_size.y

func get_cell(cell: Vector2i) -> Dictionary:
	_ensure_initialized()
	if not is_in_bounds(cell):
		return {}
	return (_cells[cell] as Dictionary).duplicate()

func get_terrain(cell: Vector2i) -> int:
	_ensure_initialized()
	if not is_in_bounds(cell):
		return Terrain.BLOCKED
	return int((_cells[cell] as Dictionary).get(KEY_TERRAIN, Terrain.GRASS))

func is_farmable(cell: Vector2i) -> bool:
	return is_in_bounds(cell) and get_terrain(cell) == Terrain.SOIL_BED

func can_till(cell: Vector2i) -> int:
	if not is_in_bounds(cell):
		return Result.OUT_OF_BOUNDS
	if not is_farmable(cell):
		return Result.NOT_FARMABLE
	var data := _cells[cell] as Dictionary
	if StringName(data.get(KEY_CROP_ID, &"")) != &"":
		return Result.CELL_OCCUPIED
	if bool(data.get(KEY_TILLED, false)):
		return Result.ALREADY_TILLED
	return Result.OK

func till_cell(cell: Vector2i) -> int:
	var result := can_till(cell)
	if result != Result.OK:
		return result
	var data := _cells[cell] as Dictionary
	data[KEY_TILLED] = true
	data[KEY_WATERED_TODAY] = false
	_cells[cell] = data
	cell_changed.emit(cell)
	return result

func can_plant(cell: Vector2i, crop_id: StringName) -> int:
	if _get_crop_definition(crop_id) == null:
		return Result.INVALID_CROP
	if not is_in_bounds(cell):
		return Result.OUT_OF_BOUNDS
	if not is_farmable(cell):
		return Result.NOT_FARMABLE
	var data := _cells[cell] as Dictionary
	if StringName(data.get(KEY_CROP_ID, &"")) != &"":
		return Result.CELL_OCCUPIED
	if not bool(data.get(KEY_TILLED, false)):
		return Result.NOT_TILLED
	return Result.OK

func plant_crop(cell: Vector2i, crop_id: StringName) -> int:
	var result := can_plant(cell, crop_id)
	if result != Result.OK:
		return result
	var data := _cells[cell] as Dictionary
	data[KEY_CROP_ID] = crop_id
	data[KEY_GROWTH_STAGE] = 0
	# Fertilized soil starts the crop at Silver floor quality.
	data[KEY_QUALITY] = 1 if bool(data.get(KEY_FERTILIZED, false)) else 0
	_cells[cell] = data
	cell_changed.emit(cell)
	return Result.OK

func can_water(cell: Vector2i) -> int:
	if not is_in_bounds(cell):
		return Result.OUT_OF_BOUNDS
	if not is_farmable(cell):
		return Result.NOT_FARMABLE
	var data := _cells[cell] as Dictionary
	if not bool(data.get(KEY_TILLED, false)):
		return Result.NOT_TILLED
	if bool(data.get(KEY_WATERED_TODAY, false)):
		return Result.ALREADY_WATERED
	return Result.OK

func water_cell(cell: Vector2i) -> int:
	var result := can_water(cell)
	if result != Result.OK:
		return result
	var data := _cells[cell] as Dictionary
	data[KEY_WATERED_TODAY] = true
	_cells[cell] = data
	cell_changed.emit(cell)
	return result

func is_crop_mature(cell: Vector2i) -> bool:
	if not is_in_bounds(cell):
		return false
	var data := _cells[cell] as Dictionary
	var crop_id := StringName(data.get(KEY_CROP_ID, &""))
	if crop_id == &"":
		return false
	var definition := _get_crop_definition(crop_id)
	if definition == null:
		return false
	return int(data.get(KEY_GROWTH_STAGE, -1)) >= definition.get_mature_stage()

func can_harvest(cell: Vector2i) -> int:
	if not is_in_bounds(cell):
		return Result.OUT_OF_BOUNDS
	var data := _cells[cell] as Dictionary
	if StringName(data.get(KEY_CROP_ID, &"")) == &"":
		return Result.NO_CROP
	if not is_crop_mature(cell):
		return Result.NOT_MATURE
	return Result.OK

func clear_crop(cell: Vector2i) -> int:
	if not is_in_bounds(cell):
		return Result.OUT_OF_BOUNDS
	var data := _cells[cell] as Dictionary
	if StringName(data.get(KEY_CROP_ID, &"")) == &"":
		return Result.NO_CROP
	data[KEY_CROP_ID] = &""
	data[KEY_GROWTH_STAGE] = -1
	data[KEY_WATERED_TODAY] = false
	data[KEY_QUALITY] = 0
	data[KEY_FERTILIZED] = false
	_cells[cell] = data
	cell_changed.emit(cell)
	return Result.OK

## Resets a harvested regrowing crop to an earlier stage on the same
## tilled cell (watered flag cleared: regrowth needs fresh watering).
## Validates before mutating so callers can roll back inventory safely.
func regrow_crop(cell: Vector2i, crop_id: StringName, stage: int) -> int:
	if not is_in_bounds(cell):
		return Result.OUT_OF_BOUNDS
	var definition := _get_crop_definition(crop_id)
	if definition == null:
		return Result.INVALID_CROP
	if stage < 0 or stage > definition.get_mature_stage():
		return Result.INVALID_CROP
	var data := _cells[cell] as Dictionary
	if StringName(data.get(KEY_CROP_ID, &"")) != crop_id:
		return Result.NO_CROP
	if not bool(data.get(KEY_TILLED, false)):
		return Result.NOT_TILLED
	data[KEY_GROWTH_STAGE] = stage
	data[KEY_WATERED_TODAY] = false
	# Fertilizer is consumed by the harvested cycle; regrowth restarts
	# at base quality until re-fertilized.
	data[KEY_QUALITY] = 0
	data[KEY_FERTILIZED] = false
	_cells[cell] = data
	cell_changed.emit(cell)
	return Result.OK

## Fertilizer application (F4): tilled soil only. Sets the fertilized
## flag and lifts a growing crop to at least Silver quality.
func apply_fertilizer(cell: Vector2i) -> bool:
	if not is_in_bounds(cell):
		return false
	var data := _cells[cell] as Dictionary
	if int(data.get(KEY_TERRAIN, Terrain.GRASS)) != Terrain.SOIL_BED:
		return false
	if not bool(data.get(KEY_TILLED, false)):
		return false
	if bool(data.get(KEY_FERTILIZED, false)):
		return false
	data[KEY_FERTILIZED] = true
	if StringName(data.get(KEY_CROP_ID, &"")) != &"":
		data[KEY_QUALITY] = maxi(1, int(data.get(KEY_QUALITY, 0)))
	_cells[cell] = data
	cell_changed.emit(cell)
	return true

## Fruit-tree planting (F4): open ground only (never beds/blocked, no
## overlapping crop/tree). Fruit cadence is handled in the day advance.
func plant_tree(cell: Vector2i, tree_id: StringName, day: int) -> int:
	if not is_in_bounds(cell):
		return Result.OUT_OF_BOUNDS
	if not TREE_TYPES.has(tree_id):
		return Result.INVALID_CROP
	var data := _cells[cell] as Dictionary
	var terrain := int(data.get(KEY_TERRAIN, Terrain.GRASS))
	if terrain == Terrain.SOIL_BED or terrain == Terrain.BLOCKED:
		return Result.NOT_FARMABLE
	if StringName(data.get(KEY_TREE_ID, &"")) != &"" or StringName(data.get(KEY_CROP_ID, &"")) != &"":
		return Result.CELL_OCCUPIED
	data[KEY_TREE_ID] = tree_id
	data[KEY_TREE_STAGE] = 0
	data[KEY_FRUIT_READY] = false
	data[KEY_LAST_FRUIT_DAY] = day
	_cells[cell] = data
	cell_changed.emit(cell)
	return Result.OK

## Harvests a ready fruit: clears readiness, stamps the day, and returns
## the fruit item id ("" when nothing is ready).
func harvest_fruit(cell: Vector2i, day: int) -> StringName:
	if not is_in_bounds(cell):
		return &""
	var data := _cells[cell] as Dictionary
	if not bool(data.get(KEY_FRUIT_READY, false)):
		return &""
	var tree_id := StringName(data.get(KEY_TREE_ID, &""))
	if not FRUIT_FOR_TREE.has(tree_id):
		return &""
	data[KEY_FRUIT_READY] = false
	data[KEY_LAST_FRUIT_DAY] = day
	_cells[cell] = data
	cell_changed.emit(cell)
	return FRUIT_FOR_TREE[tree_id]

func advance_growth_one_day(new_day: int = -1, season: int = -1) -> void:
	_ensure_initialized()
	var changed_cells: Array[Vector2i] = []
	for cell_value in _cells.keys():
		var cell := cell_value as Vector2i
		var data := _cells[cell] as Dictionary
		var was_watered := bool(data.get(KEY_WATERED_TODAY, false))
		var changed := false
		var crop_id := StringName(data.get(KEY_CROP_ID, &""))
		var fertilized := bool(data.get(KEY_FERTILIZED, false))
		if crop_id != &"":
			var definition := _get_crop_definition(crop_id)
			if definition != null:
				var old_stage := int(data.get(KEY_GROWTH_STAGE, -1))
				# Out-of-season crops keep growing (never destroyed) but
				# cannot gain Gold quality; fertilizer floor holds at Silver.
				var effective_fertilized := fertilized and (season < 0 or definition.is_in_season(season))
				if was_watered:
					var new_stage := mini(old_stage + 1, definition.get_mature_stage())
					if new_stage != old_stage:
						data[KEY_GROWTH_STAGE] = new_stage
						changed = true
					# Fertilized care earns quality only on the first growth
					# step (stage 0 -> 1): fertilize-before-planting plus
					# first watering earns Gold; later fertilizer or a
					# missed day caps the crop at Silver.
					if effective_fertilized and old_stage == 0:
						var q := mini(2, int(data.get(KEY_QUALITY, 0)) + 1)
						if q != int(data.get(KEY_QUALITY, 0)):
							data[KEY_QUALITY] = q
							changed = true
				elif old_stage < definition.get_mature_stage():
					# Missed watering while growing: quality decays to the
					# fertilized floor (Silver) or Normal.
					var floor_q := 1 if effective_fertilized else 0
					var q2 := maxi(floor_q, int(data.get(KEY_QUALITY, 0)) - 1)
					if q2 != int(data.get(KEY_QUALITY, 0)):
						data[KEY_QUALITY] = q2
						changed = true
		# Fruit trees age by day regardless of watering.
		if StringName(data.get(KEY_TREE_ID, &"")) != &"":
			var tstage := int(data.get(KEY_TREE_STAGE, -1))
			if tstage >= 0 and tstage < 2:
				data[KEY_TREE_STAGE] = tstage + 1
				changed = true
			elif tstage == 2 and not bool(data.get(KEY_FRUIT_READY, false)) and (season < 0 or season <= 1):
				var last_fruit := int(data.get(KEY_LAST_FRUIT_DAY, -3))
				if new_day >= 0 and new_day - last_fruit >= 3:
					data[KEY_FRUIT_READY] = true
					changed = true
		if was_watered:
			data[KEY_WATERED_TODAY] = false
			changed = true
		_cells[cell] = data
		if changed:
			changed_cells.append(cell)
	for cell in changed_cells:
		cell_changed.emit(cell)

## F6 rain watering: marks every planted, tilled cell watered for the
## coming growth tick. Untiled/empty cells are never affected.
func water_all_crops() -> void:
	_ensure_initialized()
	var changed_cells: Array[Vector2i] = []
	for cell_value in _cells.keys():
		var cell := cell_value as Vector2i
		var data := _cells[cell] as Dictionary
		if StringName(data.get(KEY_CROP_ID, &"")) != &"" and bool(data.get(KEY_TILLED, false)) and not bool(data.get(KEY_WATERED_TODAY, false)):
			data[KEY_WATERED_TODAY] = true
			_cells[cell] = data
			changed_cells.append(cell)
	for cell in changed_cells:
		cell_changed.emit(cell)

## F6 seasonal dormancy: fruit readiness clears when Autumn/Winter begins.
func clear_fruit_readiness() -> void:
	_ensure_initialized()
	var changed_cells: Array[Vector2i] = []
	for cell_value in _cells.keys():
		var cell := cell_value as Vector2i
		var data := _cells[cell] as Dictionary
		if bool(data.get(KEY_FRUIT_READY, false)):
			data[KEY_FRUIT_READY] = false
			_cells[cell] = data
			changed_cells.append(cell)
	for cell in changed_cells:
		cell_changed.emit(cell)

func get_snapshot() -> Dictionary:
	_ensure_initialized()
	var cells: Dictionary = {}
	for cell_value in _cells.keys():
		var cell := cell_value as Vector2i
		var data := (_cells[cell] as Dictionary).duplicate()
		data[KEY_CROP_ID] = str(StringName(data.get(KEY_CROP_ID, &"")))
		data[KEY_TREE_ID] = str(StringName(data.get(KEY_TREE_ID, &"")))
		cells["%d,%d" % [cell.x, cell.y]] = data
	return {
		"version": SNAPSHOT_VERSION,
		"grid_size": [grid_size.x, grid_size.y],
		"cells": cells,
	}

func load_snapshot(snapshot: Dictionary) -> bool:
	if int(snapshot.get("version", 0)) != SNAPSHOT_VERSION:
		return false
	var new_size := _to_vector2i(snapshot.get("grid_size", grid_size))
	if new_size.x <= 0 or new_size.y <= 0:
		return false
	initialize(new_size)
	var serialized_cells = snapshot.get("cells", {})
	if not (serialized_cells is Dictionary):
		return false
	for key_value in serialized_cells.keys():
		var cell := _parse_cell_key(str(key_value))
		if not is_in_bounds(cell):
			continue
		var serialized = serialized_cells[key_value]
		if not (serialized is Dictionary):
			continue
		var data := _make_cell(int(serialized.get(KEY_TERRAIN, Terrain.GRASS)))
		data[KEY_TILLED] = bool(serialized.get(KEY_TILLED, false))
		data[KEY_CROP_ID] = StringName(str(serialized.get(KEY_CROP_ID, "")))
		data[KEY_GROWTH_STAGE] = int(serialized.get(KEY_GROWTH_STAGE, -1))
		data[KEY_WATERED_TODAY] = bool(serialized.get(KEY_WATERED_TODAY, false))
		data[KEY_QUALITY] = clampi(int(serialized.get(KEY_QUALITY, 0)), 0, 2)
		data[KEY_FERTILIZED] = bool(serialized.get(KEY_FERTILIZED, false))
		data[KEY_TREE_ID] = StringName(str(serialized.get(KEY_TREE_ID, "")))
		data[KEY_TREE_STAGE] = int(serialized.get(KEY_TREE_STAGE, -1))
		data[KEY_FRUIT_READY] = bool(serialized.get(KEY_FRUIT_READY, false))
		data[KEY_LAST_FRUIT_DAY] = int(serialized.get(KEY_LAST_FRUIT_DAY, -3))
		_cells[cell] = data
	grid_reset.emit()
	return true

func apply_cell_snapshot(cell: Vector2i, serialized) -> bool:
	if not is_in_bounds(cell) or not (serialized is Dictionary):
		return false
	for required_key in [KEY_TERRAIN, KEY_TILLED, KEY_CROP_ID, KEY_GROWTH_STAGE, KEY_WATERED_TODAY]:
		if not serialized.has(required_key):
			return false
	var terrain := _integral_value(serialized.get(KEY_TERRAIN))
	if terrain < Terrain.GRASS or terrain > Terrain.BLOCKED:
		return false
	if not (serialized.get(KEY_TILLED) is bool) or not (serialized.get(KEY_WATERED_TODAY) is bool):
		return false
	var tilled := bool(serialized.get(KEY_TILLED))
	var watered := bool(serialized.get(KEY_WATERED_TODAY))
	if watered and not tilled:
		return false
	var crop_id := StringName(str(serialized.get(KEY_CROP_ID, "")))
	var growth_stage := _integral_value(serialized.get(KEY_GROWTH_STAGE))
	if crop_id == &"":
		if growth_stage != -1:
			return false
	else:
		if database == null:
			return false
		var definition := database.get_crop(crop_id)
		if definition == null:
			return false
		if terrain != Terrain.SOIL_BED or not tilled:
			return false
		if growth_stage < 0 or growth_stage > definition.get_mature_stage():
			return false
	var candidate := {
		KEY_TERRAIN: terrain,
		KEY_TILLED: tilled,
		KEY_CROP_ID: crop_id,
		KEY_GROWTH_STAGE: growth_stage,
		KEY_WATERED_TODAY: watered,
		KEY_QUALITY: int(serialized.get(KEY_QUALITY, 0)),
		KEY_FERTILIZED: bool(serialized.get(KEY_FERTILIZED, false)),
		KEY_TREE_ID: StringName(str(serialized.get(KEY_TREE_ID, ""))),
		KEY_TREE_STAGE: int(serialized.get(KEY_TREE_STAGE, -1)),
		KEY_FRUIT_READY: bool(serialized.get(KEY_FRUIT_READY, false)),
		KEY_LAST_FRUIT_DAY: int(serialized.get(KEY_LAST_FRUIT_DAY, -3)),
	}
	if not _optional_cell_ok(candidate, terrain, crop_id):
		return false
	_ensure_initialized()
	_cells[cell] = candidate
	cell_changed.emit(cell)
	return true

## Validates F4 optional cell keys when present (absent = defaults,
## legacy-compatible). Shared by validate_snapshot and cell replication.
func _optional_cell_ok(data: Dictionary, terrain: int, crop_id: StringName) -> bool:
	var quality_v = data.get(KEY_QUALITY, 0)
	if not (quality_v is int or quality_v is float) or not is_finite(float(quality_v)):
		return false
	var q := int(quality_v)
	if float(quality_v) != float(q) or q < 0 or q > 2:
		return false
	if not (data.get(KEY_FERTILIZED, false) is bool):
		return false
	var tree_id := StringName(str(data.get(KEY_TREE_ID, &"")))
	var tstage_v = data.get(KEY_TREE_STAGE, -1)
	if not (tstage_v is int or tstage_v is float) or not is_finite(float(tstage_v)):
		return false
	var tstage := int(tstage_v)
	if float(tstage_v) != float(tstage):
		return false
	if tree_id == &"":
		if tstage != -1:
			return false
	else:
		if not TREE_TYPES.has(tree_id):
			return false
		if tstage < 0 or tstage > 2:
			return false
		if terrain == Terrain.SOIL_BED or terrain == Terrain.BLOCKED:
			return false
		if crop_id != &"":
			return false
	var ready_v = data.get(KEY_FRUIT_READY, false)
	if not (ready_v is bool):
		return false
	if bool(ready_v) and tstage != 2:
		return false
	var last_v = data.get(KEY_LAST_FRUIT_DAY, -3)
	if not (last_v is int or last_v is float) or not is_finite(float(last_v)):
		return false
	return true

func validate_snapshot(snapshot) -> bool:
	if not (snapshot is Dictionary):
		return false
	if _integral_value(snapshot.get("version", -1)) != SNAPSHOT_VERSION:
		return false
	if _parse_snapshot_grid_size(snapshot.get("grid_size")) != grid_size:
		return false
	var cells = snapshot.get("cells")
	if not (cells is Dictionary):
		return false
	for key_value in cells.keys():
		var cell := _parse_cell_key(str(key_value))
		if not is_in_bounds(cell):
			return false
		var serialized = cells[key_value]
		if not (serialized is Dictionary):
			return false
		for required_key in [KEY_TERRAIN, KEY_TILLED, KEY_CROP_ID, KEY_GROWTH_STAGE, KEY_WATERED_TODAY]:
			if not serialized.has(required_key):
				return false
		var terrain := _integral_value(serialized.get(KEY_TERRAIN))
		if terrain < Terrain.GRASS or terrain > Terrain.BLOCKED:
			return false
		if not (serialized.get(KEY_TILLED) is bool) or not (serialized.get(KEY_WATERED_TODAY) is bool):
			return false
		var tilled := bool(serialized.get(KEY_TILLED))
		var watered := bool(serialized.get(KEY_WATERED_TODAY))
		if watered and not tilled:
			return false
		var crop_id := StringName(str(serialized.get(KEY_CROP_ID, "")))
		var growth_stage := _integral_value(serialized.get(KEY_GROWTH_STAGE))
		if crop_id == &"":
			if growth_stage != -1:
				return false
		else:
			if database == null:
				return false
			var definition := database.get_crop(crop_id)
			if definition == null:
				return false
			if terrain != Terrain.SOIL_BED or not tilled:
				return false
			if growth_stage < 0 or growth_stage > definition.get_mature_stage():
				return false
		if not _optional_cell_ok(serialized, terrain, crop_id):
			return false
	return true

func _parse_snapshot_grid_size(value) -> Vector2i:
	if value is Vector2i:
		return value
	if value is Vector2:
		var vx := _integral_value(value.x)
		var vy := _integral_value(value.y)
		if vx >= 0 and vy >= 0:
			return Vector2i(vx, vy)
		return Vector2i(-1, -1)
	if value is Array and value.size() == 2:
		var x := _integral_value(value[0])
		var y := _integral_value(value[1])
		if x >= 0 and y >= 0:
			return Vector2i(x, y)
	return Vector2i(-1, -1)

func _integral_value(value) -> int:
	if value is int:
		return value
	if value is float and is_finite(value) and value == floor(value):
		return int(value)
	return -1

func _make_cell(terrain: int) -> Dictionary:
	return {
		KEY_TERRAIN: terrain,
		KEY_TILLED: false,
		KEY_CROP_ID: &"",
		KEY_GROWTH_STAGE: -1,
		KEY_WATERED_TODAY: false,
		KEY_QUALITY: 0,
		KEY_FERTILIZED: false,
		KEY_TREE_ID: &"",
		KEY_TREE_STAGE: -1,
		KEY_FRUIT_READY: false,
		KEY_LAST_FRUIT_DAY: -3,
	}

func _ensure_initialized() -> void:
	if not _initialized or _cells.is_empty():
		initialize(grid_size)

func _resolve_layers() -> void:
	if not is_inside_tree():
		return
	if _soil_layer == null:
		_soil_layer = get_node_or_null(soil_layer_path) as TileMapLayer
	if _ground_layer == null:
		_ground_layer = get_node_or_null(ground_layer_path) as TileMapLayer
	if _collision_layer == null:
		_collision_layer = get_node_or_null(collision_layer_path) as TileMapLayer

func _get_soil_layer() -> TileMapLayer:
	if _soil_layer == null:
		_resolve_layers()
	return _soil_layer

func _get_crop_definition(crop_id: StringName) -> CropDefinition:
	if database == null or crop_id == &"":
		return null
	return database.get_crop(crop_id)

func _to_vector2i(value) -> Vector2i:
	if value is Vector2i:
		return value
	if value is Vector2:
		return Vector2i(int(round(value.x)), int(round(value.y)))
	if value is Array and value.size() >= 2:
		return Vector2i(int(value[0]), int(value[1]))
	return grid_size

func _parse_cell_key(key: String) -> Vector2i:
	var parts := key.split(",")
	if parts.size() != 2:
		return Vector2i(-1, -1)
	return Vector2i(int(parts[0]), int(parts[1]))
