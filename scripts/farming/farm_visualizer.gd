class_name FarmVisualizer
extends Node

const SOURCE_ID := 0

@export var grid_path: NodePath = NodePath("../FarmGrid")
@export var soil_layer_path: NodePath = NodePath("../SoilLayer")
@export var decorations_layer_path: NodePath = NodePath("../DecorationsLayer")
@export var player_path: NodePath = NodePath("../Player")
@export var farming_manager_path: NodePath = NodePath("../FarmingManager")
@export var tilled_dry_atlas_coords: Array[Vector2i] = [Vector2i(0, 2), Vector2i(1, 2)]
@export var tilled_watered_atlas_coords: Array[Vector2i] = [Vector2i(0, 3), Vector2i(1, 3)]

var _grid: FarmGrid
var _soil_layer: TileMapLayer
var _decorations_layer: TileMapLayer
var _player: Node2D
var _farming_manager: FarmingManager
var _target_highlight: Polygon2D

func _ready() -> void:
	_resolve_dependencies()
	if _grid != null:
		if not _grid.cell_changed.is_connected(refresh_cell):
			_grid.cell_changed.connect(refresh_cell)
		if not _grid.grid_reset.is_connected(refresh_all):
			_grid.grid_reset.connect(refresh_all)
	refresh_all()
	_create_target_highlight()
	_update_target_highlight()

func _process(_delta: float) -> void:
	_update_target_highlight()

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

func _create_target_highlight() -> void:
	if _target_highlight != null:
		return
	_target_highlight = Polygon2D.new()
	_target_highlight.name = "TargetHighlight"
	_target_highlight.polygon = PackedVector2Array([Vector2(-7, -7), Vector2(7, -7), Vector2(7, 7), Vector2(-7, 7)])
	_target_highlight.color = Color(0.8980392, 0.72156864, 0.3019608, 0.28)
	_target_highlight.antialiased = false
	_target_highlight.visible = false
	add_child(_target_highlight)

func _update_target_highlight() -> void:
	if _target_highlight == null:
		_create_target_highlight()
	if not _resolve_dependencies():
		_target_highlight.visible = false
		return
	var player := _get_player()
	var manager := _get_farming_manager()
	if player == null or manager == null or not manager.has_method("get_target_cell"):
		_target_highlight.visible = false
		return
	var enabled = player.get("input_enabled")
	if enabled != null and not bool(enabled):
		_target_highlight.visible = false
		return
	var cell: Vector2i = manager.call("get_target_cell", player)
	if cell == Vector2i(-999, -999) or not _grid.is_in_bounds(cell):
		_target_highlight.visible = false
		return
	_target_highlight.position = _grid.cell_to_world(cell)
	_target_highlight.visible = true

func _get_player() -> Node2D:
	var local_player := GameManager.get_local_player() as Node2D
	if local_player != null:
		_player = local_player
		return _player
	if _player == null and is_inside_tree():
		_player = get_node_or_null(player_path) as Node2D
	return _player

func _get_farming_manager() -> FarmingManager:
	if _farming_manager == null and is_inside_tree():
		_farming_manager = get_node_or_null(farming_manager_path) as FarmingManager
	return _farming_manager

func _resolve_dependencies() -> bool:
	if _grid == null and is_inside_tree():
		_grid = get_node_or_null(grid_path) as FarmGrid
	if _soil_layer == null and is_inside_tree():
		_soil_layer = get_node_or_null(soil_layer_path) as TileMapLayer
	if _decorations_layer == null and is_inside_tree():
		_decorations_layer = get_node_or_null(decorations_layer_path) as TileMapLayer
	return _grid != null and _soil_layer != null and _decorations_layer != null
