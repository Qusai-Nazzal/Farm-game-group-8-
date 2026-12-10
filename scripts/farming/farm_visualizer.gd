class_name FarmVisualizer
extends Node

const SOURCE_ID := 0

@export var grid_path: NodePath = NodePath("../FarmGrid")
@export var soil_layer_path: NodePath = NodePath("../SoilLayer")
@export var decorations_layer_path: NodePath = NodePath("../DecorationsLayer")
@export var tilled_dry_atlas_coords: Array[Vector2i] = [Vector2i(0, 2), Vector2i(1, 2)]
@export var tilled_watered_atlas_coords: Array[Vector2i] = [Vector2i(0, 3), Vector2i(1, 3)]

var _grid: FarmGrid
var _soil_layer: TileMapLayer
var _decorations_layer: TileMapLayer

func _ready() -> void:
	_resolve_dependencies()
	if _grid != null:
		if not _grid.cell_changed.is_connected(refresh_cell):
			_grid.cell_changed.connect(refresh_cell)
		if not _grid.grid_reset.is_connected(refresh_all):
			_grid.grid_reset.connect(refresh_all)
	refresh_all()

func refresh_all() -> void:
	if not _resolve_dependencies():
		return
	for y in _grid.grid_size.y:
		for x in _grid.grid_size.x:
			refresh_cell(Vector2i(x, y))

func refresh_cell(cell: Vector2i) -> void:
	if not _resolve_dependencies():
		return
	if not _grid.is_in_bounds(cell):
		return

	var data := _grid.get_cell(cell)
	var terrain := int(data.get(FarmGrid.KEY_TERRAIN, FarmGrid.Terrain.GRASS))
	if terrain != FarmGrid.Terrain.SOIL_BED:
		_soil_layer.erase_cell(cell)
		return

	_soil_layer.set_cell(cell, SOURCE_ID, _get_soil_atlas_coord(cell, data))

	var crop_id := StringName(data.get(FarmGrid.KEY_CROP_ID, &""))
	if crop_id == &"" or _grid.database == null:
		_decorations_layer.erase_cell(cell)
		return

	var definition := _grid.database.get_crop(crop_id)
	if definition == null:
		_decorations_layer.erase_cell(cell)
		return

	var stage := int(data.get(FarmGrid.KEY_GROWTH_STAGE, 0))
	_decorations_layer.set_cell(cell, SOURCE_ID, definition.get_stage_atlas_coord(stage))

func _get_soil_atlas_coord(cell: Vector2i, data: Dictionary) -> Vector2i:
	var parity := absi(cell.x) % 2
	if not bool(data.get(FarmGrid.KEY_TILLED, false)):
		var existing := _soil_layer.get_cell_atlas_coords(cell)
		if existing != Vector2i(-1, -1):
			return existing
		return Vector2i(parity, absi(cell.y) % 4)
	if bool(data.get(FarmGrid.KEY_WATERED_TODAY, false)):
		if not tilled_watered_atlas_coords.is_empty():
			return tilled_watered_atlas_coords[parity % tilled_watered_atlas_coords.size()]
	else:
		if not tilled_dry_atlas_coords.is_empty():
			return tilled_dry_atlas_coords[parity % tilled_dry_atlas_coords.size()]
	return Vector2i(parity, 2)

func _resolve_dependencies() -> bool:
	if _grid == null and is_inside_tree():
		_grid = get_node_or_null(grid_path) as FarmGrid
	if _soil_layer == null and is_inside_tree():
		_soil_layer = get_node_or_null(soil_layer_path) as TileMapLayer
	if _decorations_layer == null and is_inside_tree():
		_decorations_layer = get_node_or_null(decorations_layer_path) as TileMapLayer
	return _grid != null and _soil_layer != null and _decorations_layer != null
