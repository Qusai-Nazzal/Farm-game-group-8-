extends SceneTree
## E.4 production TileSet authoring tool (run headless before the farm
## builder): builds resources/tilesets/farm_ground_thetogi.tres from the
## locally acquired TheTogi Starter Village v2.0.1 ground atlas.
##
## The saved TileSet references the vendor PNG by path
## (vendor/thetogi/StarterVillage/... — gitignored, never committed).
## No pack pixels are embedded in tracked files. If the vendor folder is
## missing this tool fails loudly instead of embedding anything.
##
## Tile roles were identified by zoomed inspection of the 256x96 ground
## atlas (see eval/E3_ART_DIRECTION_DECISION.md). Sand tiles from the
## atlas are grass-patch decals, not solid sand, and are deliberately
## excluded until original solid-sand artwork exists.

const VENDOR_GROUND := "res://vendor/thetogi/StarterVillage/16x16/tilesets/ground_tileset.png"
const OUT_PATH := "res://resources/tilesets/farm_ground_thetogi.tres"

# Ground atlas (256x96, 16px cells) coordinates by role.
const TILES: Dictionary = {
	Vector2i(0, 0): "grass_a",
	Vector2i(1, 0): "grass_b",
	Vector2i(2, 0): "grass_c",
	Vector2i(0, 4): "grass_dense",
	Vector2i(6, 0): "dirt_solid",
	Vector2i(7, 0): "dirt_solid_b",
	Vector2i(6, 1): "dirt_speckle",
	Vector2i(3, 1): "dirt_top_edge",
	Vector2i(2, 1): "grass_dirt_edge",
	Vector2i(8, 0): "cobble",
	Vector2i(1, 2): "cobble_band",
	Vector2i(2, 2): "cobble_band_b",
	Vector2i(9, 2): "cobble_grass_corner",
	Vector2i(0, 5): "wood_floor",
	Vector2i(1, 5): "wood_floor_b",
	Vector2i(8, 4): "stone_dark",
	Vector2i(9, 4): "stone_dark_b",
}

func _init() -> void:
	var tex := load(VENDOR_GROUND) as Texture2D
	if tex == null:
		push_error("Vendor ground atlas missing or unimported: " + VENDOR_GROUND + " — see docs/thetogi_vendor_setup.md")
		quit(1)
		return
	var tileset := TileSet.new()
	tileset.tile_size = Vector2i(16, 16)
	var src := TileSetAtlasSource.new()
	src.texture = tex
	src.texture_region_size = Vector2i(16, 16)
	var source_id := tileset.add_source(src)
	for coord in TILES.keys():
		src.create_tile(coord)
	print("THETOGI-GROUND tileset source=", source_id, " tiles=", TILES.size(), " texture=", tex.get_size())
	var err := ResourceSaver.save(tileset, OUT_PATH)
	print("THETOGI-GROUND save_err=", err, " -> ", OUT_PATH)
	quit(0 if err == OK else 1)
