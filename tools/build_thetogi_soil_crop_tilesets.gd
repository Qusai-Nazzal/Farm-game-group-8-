extends SceneTree
## E.8 production TileSet authoring tool (run headless): builds
## resources/tilesets/farm_soil_thetogi.tres and
## resources/tilesets/farm_crops_thetogi.tres from the locally acquired
## TheTogi Starter Village v2.0.1 vendor pack (see
## docs/thetogi_vendor_setup.md). Both TileSets reference vendor PNGs by
## path only — no pack pixels are embedded in tracked files. Fails loudly
## if the vendor pack is absent.
##
## Soil TileSet (source 0 = vendor ground atlas): dirt family tiles used
## for untilled / tilled-dry / tilled-wet soil states. The pack has no
## dedicated furrow tiles; tilled states use speckled vs solid dirt.
## Crop TileSet (source 0 = vendor crops_growth_sheet.png, 64x144 =
## 4 stage columns x 9 species rows): rows 0-4 are single-tile crops
## (wheat, carrot, cabbage, pumpkin, tomato). Rows 5-8 (corn/sunflower)
## span multiple cells and are deliberately excluded.

const VENDOR_GROUND := "res://vendor/thetogi/StarterVillage/16x16/tilesets/ground_tileset.png"
const VENDOR_CROPS := "res://vendor/thetogi/StarterVillage/16x16/farming/crops_growth_sheet.png"

func _make_tileset(tex_path: String, coords: Array, out_path: String, label: String) -> bool:
	var tex := load(tex_path) as Texture2D
	if tex == null:
		push_error("Vendor texture missing or unimported: " + tex_path + " — see docs/thetogi_vendor_setup.md")
		return false
	var tileset := TileSet.new()
	tileset.tile_size = Vector2i(16, 16)
	var src := TileSetAtlasSource.new()
	src.texture = tex
	src.texture_region_size = Vector2i(16, 16)
	var source_id := tileset.add_source(src)
	for coord in coords:
		src.create_tile(coord)
	var err := ResourceSaver.save(tileset, out_path)
	print("E8-TILESET ", label, " source=", source_id, " tiles=", coords.size(), " save_err=", err, " -> ", out_path)
	return err == OK

func _init() -> void:
	var soil_coords: Array = [
		Vector2i(6, 0), # dirt_solid (untilled / wet-dark base)
		Vector2i(7, 0), # dirt_solid_b (darker speckle)
		Vector2i(6, 1), # dirt_speckle (tilled dry)
		Vector2i(2, 1), # grass_dirt_edge (untilled variant)
		Vector2i(3, 1), # dirt_top_edge (untilled variant)
	]
	var ok := _make_tileset(VENDOR_GROUND, soil_coords, "res://resources/tilesets/farm_soil_thetogi.tres", "soil")
	var crop_coords: Array = []
	for row in 5:
		for col in 4:
			crop_coords.append(Vector2i(col, row))
	ok = _make_tileset(VENDOR_CROPS, crop_coords, "res://resources/tilesets/farm_crops_thetogi.tres", "crops") and ok
	quit(0 if ok else 1)
