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
	_cells[cell] = data
	cell_changed.emit(cell)
	return result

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
	_cells[cell] = data
	cell_changed.emit(cell)
	return Result.OK

func advance_growth_one_day() -> void:
	_ensure_initialized()
	var changed_cells: Array[Vector2i] = []
	for cell_value in _cells.keys():
		var cell := cell_value as Vector2i
		var data := _cells[cell] as Dictionary
		var was_watered := bool(data.get(KEY_WATERED_TODAY, false))
		var changed := false
		var crop_id := StringName(data.get(KEY_CROP_ID, &""))
		if was_watered and crop_id != &"":
			var definition := _get_crop_definition(crop_id)
			if definition != null:
				var old_stage := int(data.get(KEY_GROWTH_STAGE, -1))
				var new_stage := mini(old_stage + 1, definition.get_mature_stage())
				if new_stage != old_stage:
					data[KEY_GROWTH_STAGE] = new_stage
					changed = true
		if was_watered:
			data[KEY_WATERED_TODAY] = false
			changed = true
		_cells[cell] = data
		if changed:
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
		cells["%d,%d" % [cell.x, cell.y]] = data
	return {
		"version": SNAPSHOT_VERSION,
		"grid_size": grid_size,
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
		_cells[cell] = data
	grid_reset.emit()
	return true

func _make_cell(terrain: int) -> Dictionary:
	return {
		KEY_TERRAIN: terrain,
		KEY_TILLED: false,
		KEY_CROP_ID: &"",
		KEY_GROWTH_STAGE: -1,
		KEY_WATERED_TODAY: false,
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
	if value is Array and value.size() >= 2:
		return Vector2i(int(value[0]), int(value[1]))
	return grid_size

func _parse_cell_key(key: String) -> Vector2i:
	var parts := key.split(",")
	if parts.size() != 2:
		return Vector2i(-1, -1)
	return Vector2i(int(parts[0]), int(parts[1]))
