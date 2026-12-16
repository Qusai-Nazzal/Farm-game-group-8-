class_name FarmVisualizer
extends Node

const SOURCE_ID := 0
## Mature-crop sway variants: base -> sway. Empty since E.8: the vendor
## crop sheet has no sway-variant tiles, so mature crops hold still
## (decorative butterflies/ActionEffects still animate the world).
const SWAY_COORDS := {}

@export var grid_path: NodePath = NodePath("../FarmGrid")
@export var soil_layer_path: NodePath = NodePath("../SoilLayer")
@export var decorations_layer_path: NodePath = NodePath("../DecorationsLayer")
@export var player_path: NodePath = NodePath("../Player")
@export var farming_manager_path: NodePath = NodePath("../FarmingManager")
## Soil TileSet (farm_soil_thetogi) defines only five tiles:
## (6,0) dirt solid, (7,0) dirt solid darker, (6,1) dirt speckle,
## (2,1)/(3,1) edges. Tilled states must use those coords — the old
## (0,2)/(0,3) defaults named no tiles, so tilled plots rendered
## invisible. Ready-to-plant (tilled, empty, dry) reads dark brown.
@export var tilled_dry_atlas_coords: Array[Vector2i] = [Vector2i(6, 1)]
@export var tilled_watered_atlas_coords: Array[Vector2i] = [Vector2i(6, 0)]
## Fertilized tilled variants (dark compost soil).
@export var fertilized_tilled_coords: Array[Vector2i] = [Vector2i(7, 0)]
## Tilled + empty + dry (ready to plant): dark brown dirt.
@export var ready_to_plant_coords: Array[Vector2i] = [Vector2i(7, 0)]
## Untilled variants indexed by (y % 4) * 2 + (x % 2); the builder sets
## these to the active soil TileSet's dirt tiles (defaults preserve the
## original computed (parity, y%4) behaviour).
@export var untilled_atlas_coords: Array[Vector2i] = [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1), Vector2i(0, 2), Vector2i(1, 2), Vector2i(0, 3), Vector2i(1, 3)]

var _grid: FarmGrid
var _soil_layer: TileMapLayer
var _decorations_layer: TileMapLayer
var _player: Node2D
var _farming_manager: FarmingManager
var _target_highlight: Polygon2D
var _mature_cells: Dictionary = {}
var _tree_sprites: Dictionary = {}
var _tree_textures: Dictionary = {}
var _sway_phase: bool = false
var _sway_timer: Timer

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
	_sway_timer = Timer.new()
	_sway_timer.wait_time = 0.55
	_sway_timer.autostart = true
	_sway_timer.timeout.connect(_on_sway_tick)
	add_child(_sway_timer)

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
	# Fruit trees (F4) render as managed sprites, never soil/crop tiles.
	if StringName(data.get(FarmGrid.KEY_TREE_ID, &"")) != &"":
		_sync_tree_sprite(cell, data)
		_mature_cells.erase(cell)
		_soil_layer.erase_cell(cell)
		_decorations_layer.erase_cell(cell)
		return
	_clear_tree_sprite(cell)
	var terrain := int(data.get(FarmGrid.KEY_TERRAIN, FarmGrid.Terrain.GRASS))
	if terrain != FarmGrid.Terrain.SOIL_BED:
		_mature_cells.erase(cell)
		_soil_layer.erase_cell(cell)
		return

	_soil_layer.set_cell(cell, SOURCE_ID, _get_soil_atlas_coord(cell, data))

	var crop_id := StringName(data.get(FarmGrid.KEY_CROP_ID, &""))
	if crop_id == &"" or _grid.database == null:
		_mature_cells.erase(cell)
		_decorations_layer.erase_cell(cell)
		return

	var definition := _grid.database.get_crop(crop_id)
	if definition == null:
		_mature_cells.erase(cell)
		_decorations_layer.erase_cell(cell)
		return

	var stage := int(data.get(FarmGrid.KEY_GROWTH_STAGE, 0))
	var coord := definition.get_stage_atlas_coord(stage)
	_decorations_layer.set_cell(cell, SOURCE_ID, coord)
	if SWAY_COORDS.has(coord) and stage == definition.get_mature_stage():
		_mature_cells[cell] = coord
	else:
		_mature_cells.erase(cell)

func _tree_texture(tree_id: StringName, stage: int) -> Texture2D:
	var key := "%s:%d" % [str(tree_id), stage]
	if _tree_textures.has(key):
		return _tree_textures[key] as Texture2D
	var tex: Texture2D = null
	if stage == 0:
		tex = load("res://assets/ui/icons/apple_sapling.png") as Texture2D
	elif stage == 1:
		tex = load("res://vendor/thetogi/StarterVillage/16x16/nature/tree_oak_small.png") as Texture2D
	else:
		var path := "res://vendor/thetogi/StarterVillage/16x16/nature/tree_apple.png" if tree_id == &"apple_tree" else "res://vendor/thetogi/StarterVillage/16x16/nature/tree_round_autumn.png"
		tex = load(path) as Texture2D
	_tree_textures[key] = tex
	return tex

func _sync_tree_sprite(cell: Vector2i, data: Dictionary) -> void:
	var tree_id := StringName(data.get(FarmGrid.KEY_TREE_ID, &""))
	var stage: int = clampi(int(data.get(FarmGrid.KEY_TREE_STAGE, 0)), 0, 2)
	var tex := _tree_texture(tree_id, stage)
	if tex == null:
		return
	var spr := _tree_sprites.get(cell) as Sprite2D
	if spr == null or not is_instance_valid(spr):
		spr = Sprite2D.new()
		spr.name = "FruitTree_%d_%d" % [cell.x, cell.y]
		spr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		get_parent().add_child(spr)
		_tree_sprites[cell] = spr
	var scales: Array[float] = [1.0, 0.8, 1.0]
	spr.texture = tex
	spr.scale = Vector2.ONE * scales[stage]
	var center: Vector2 = _grid.cell_to_world(cell)
	spr.position = Vector2(center.x, center.y + 8.0 - tex.get_height() * scales[stage] / 2.0)
	var overlay := spr.get_node_or_null("FruitOverlay") as Sprite2D
	if overlay == null:
		overlay = Sprite2D.new()
		overlay.name = "FruitOverlay"
		overlay.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		overlay.texture = load("res://assets/ui/icons/fruit_overlay.png") as Texture2D
		overlay.scale = Vector2(2, 2)
		overlay.position = Vector2(0, -10)
		spr.add_child(overlay)
	overlay.visible = bool(data.get(FarmGrid.KEY_FRUIT_READY, false))

func _clear_tree_sprite(cell: Vector2i) -> void:
	var spr := _tree_sprites.get(cell) as Sprite2D
	if spr != null:
		_tree_sprites.erase(cell)
		if is_instance_valid(spr):
			spr.queue_free()

func _get_soil_atlas_coord(cell: Vector2i, data: Dictionary) -> Vector2i:
	var parity := absi(cell.x) % 2
	if not bool(data.get(FarmGrid.KEY_TILLED, false)):
		var existing := _soil_layer.get_cell_atlas_coords(cell)
		if existing != Vector2i(-1, -1):
			return existing
		var untilled_index := (absi(cell.y) % 4) * 2 + parity
		if untilled_index < untilled_atlas_coords.size():
			return untilled_atlas_coords[untilled_index]
		return Vector2i(parity, absi(cell.y) % 4)
	if bool(data.get(FarmGrid.KEY_FERTILIZED, false)) and not fertilized_tilled_coords.is_empty():
		return fertilized_tilled_coords[parity % fertilized_tilled_coords.size()]
	if bool(data.get(FarmGrid.KEY_WATERED_TODAY, false)):
		if not tilled_watered_atlas_coords.is_empty():
			return tilled_watered_atlas_coords[parity % tilled_watered_atlas_coords.size()]
	else:
		# Tilled, dry and empty = ready to plant: dark brown dirt.
		if StringName(data.get(FarmGrid.KEY_CROP_ID, &"")) == &"" \
				and not ready_to_plant_coords.is_empty():
			return ready_to_plant_coords[parity % ready_to_plant_coords.size()]
		if not tilled_dry_atlas_coords.is_empty():
			return tilled_dry_atlas_coords[parity % tilled_dry_atlas_coords.size()]
	return Vector2i(6, 1)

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

func _on_sway_tick() -> void:
	if _mature_cells.is_empty() or _decorations_layer == null:
		return
	_sway_phase = not _sway_phase
	for cell in _mature_cells.keys():
		var base_coord: Vector2i = _mature_cells[cell]
		var sway_coord: Vector2i = SWAY_COORDS[base_coord]
		_decorations_layer.set_cell(cell, SOURCE_ID, sway_coord if _sway_phase else base_coord)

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
