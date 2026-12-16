extends SceneTree
## Slice 7.2 foundation art generator (original pixel art, painted in code).
## Run headless: godot --headless --path . -s res://tools/generate_foundation_art.gd
## Deterministic (fixed seeds for scatter). Outputs the committed PNGs under
## assets/ui/* and assets/sprites/*; re-run --import afterwards in the editor.
## All artwork here is project-original (Group 8) in the Golden-Hour
## Storybook direction — see docs/golden_hour_art_direction.md.

func C(hex: String) -> Color:
	var h := hex.trim_prefix("#")
	return Color(h.substr(0, 2).hex_to_int() / 255.0, h.substr(2, 2).hex_to_int() / 255.0, h.substr(4, 2).hex_to_int() / 255.0)

func _img(w: int, h: int) -> Image:
	var im := Image.create(w, h, false, Image.FORMAT_RGBA8)
	im.fill(Color(0, 0, 0, 0))
	return im

func _px(im: Image, x: int, y: int, c: Color) -> void:
	if x >= 0 and y >= 0 and x < im.get_width() and y < im.get_height():
		im.set_pixel(x, y, c)

func _rect(im: Image, x: int, y: int, w: int, h: int, c: Color) -> void:
	im.fill_rect(Rect2i(x, y, w, h), c)

func _map(im: Image, rows: Array, palette: Dictionary, ox: int, oy: int) -> void:
	for y in rows.size():
		var row: String = rows[y]
		for x in row.length():
			var ch := row.substr(x, 1)
			if palette.has(ch):
				_px(im, ox + x, oy + y, palette[ch])

func _save(im: Image, path: String) -> void:
	var abs_path := ProjectSettings.globalize_path("res://" + path)
	var dir := abs_path.get_base_dir()
	if not DirAccess.dir_exists_absolute(dir):
		DirAccess.make_dir_recursive_absolute(dir)
	var err := im.save_png(abs_path)
	print("ART ", path, " err=", err)

func _speckle(im: Image, box: Rect2i, colors: Array, count: int, seed_val: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val
	for i in count:
		var c: Color = colors[rng.randi_range(0, colors.size() - 1)]
		_px(im, box.position.x + rng.randi_range(0, box.size.x - 1), box.position.y + rng.randi_range(0, box.size.y - 1), c)

# ---------------------------------------------------------------- UI textures
func _panel_texture(glow: bool) -> Image:
	var im := _img(48, 48)
	var ink := C("#2E1B0E")
	var wood_d := C("#5C3A21")
	var wood_m := C("#8A5A33")
	var wood_l := C("#B0814E")
	var cream := C("#F7E8C3")
	var gold := C("#FFC93C")
	_rect(im, 0, 0, 48, 48, ink)
	_rect(im, 1, 1, 46, 46, wood_d)
	_rect(im, 3, 3, 42, 42, wood_m)
	_rect(im, 4, 4, 40, 40, wood_l)
	_rect(im, 5, 5, 38, 38, cream)
	# bottom shade inside the cream
	_rect(im, 5, 41, 38, 2, C("#EAD9AC"))
	# corner rivets (gold with ink centre) inside the wood frame
	for corner in [Vector2i(2, 2), Vector2i(43, 2), Vector2i(2, 43), Vector2i(43, 43)]:
		_rect(im, corner.x, corner.y, 3, 3, gold)
		_px(im, corner.x + 1, corner.y + 1, ink)
	if glow:
		# dialogue variant: bright gold inner line + corner flourishes
		for i in range(6, 42):
			_px(im, i, 6, gold)
			_px(im, i, 41, gold)
			_px(im, 6, i, gold)
			_px(im, 41, i, gold)
		for corner2 in [Vector2i(5, 5), Vector2i(40, 5), Vector2i(5, 40), Vector2i(40, 40)]:
			_rect(im, corner2.x, corner2.y, 2, 2, gold)
	# wood grain dashes on the frame band + paper speckle
	_speckle(im, Rect2i(3, 3, 42, 2), [wood_d, ink], 10, 71)
	_speckle(im, Rect2i(3, 43, 42, 2), [wood_d, ink], 10, 72)
	# (no centre speckle: the centre stretches arbitrarily under 9-patch
	# and single-pixel noise would scale into blotches on large panels)
	return im

func _button_texture(kind: String) -> Image:
	var im := _img(48, 24)
	var ink := C("#2E1B0E")
	var wood_d := C("#5C3A21")
	var face := C("#F7E8C3")
	var face_hi := C("#FFF3D6")
	var gold := C("#FFC93C")
	var outer := wood_d
	match kind:
		"hover":
			face = C("#FFFBEB")
			outer = C("#D99A1F")
		"pressed":
			face = C("#EAD9AC")
		"disabled":
			face = C("#CFC4A8")
			outer = C("#8D8272")
	_rect(im, 0, 0, 48, 24, ink)
	_rect(im, 1, 1, 46, 22, outer)
	_rect(im, 2, 2, 44, 20, face)
	# top highlight / pressed inner shadow
	_rect(im, 2, 2, 44, 3, face_hi if kind != "pressed" else C("#D9C491"))
	if kind == "pressed":
		_rect(im, 2, 5, 44, 1, ink)
	# rivets
	for rx in [3, 42]:
		_rect(im, rx, 3, 2, 2, gold if kind != "disabled" else C("#A79B82"))
		_rect(im, rx, 19, 2, 2, gold if kind != "disabled" else C("#A79B82"))
	return im

func _slot_texture(selected: bool) -> Image:
	var im := _img(32, 32)
	var ink := C("#2E1B0E")
	var frame := C("#FFC93C") if selected else C("#5C3A21")
	var frame2 := C("#D99A1F") if selected else C("#8A5A33")
	_rect(im, 0, 0, 32, 32, ink)
	_rect(im, 1, 1, 30, 30, frame)
	_rect(im, 3, 3, 26, 26, frame2)
	_rect(im, 4, 4, 24, 24, C("#EAD9AC"))
	# recessed shadow top/left, highlight bottom/right
	_rect(im, 4, 4, 24, 2, C("#B49B6B"))
	_rect(im, 4, 4, 2, 24, C("#B49B6B"))
	_rect(im, 4, 26, 24, 2, C("#FFF3D6"))
	_rect(im, 26, 4, 2, 24, C("#FFF3D6"))
	return im

# ------------------------------------------------------------------- icons
func _icon(rows: Array, pal: Dictionary) -> Image:
	var im := _img(16, 16)
	_map(im, rows, pal, 0, 0)
	return im

func _make_icons() -> void:
	var ink := C("#2E1B0E")
	# coin
	_icon([
		".....KKKKKK.....",
		"...KKGGGGGGKK...",
		"..KGYYYYYYYYGK..",
		".KGYYWWWYYYYYGK.",
		".KGYYWWYYYYYYYK.",
		"KGYYYYYYYYYYYYGK",
		"KGYYYYKKYYYYYYGK",
		"KGYYYKKKKYYYYYGK",
		"KGYYYKKKKYYYYYGK",
		"KGYYYYKKYYYYYYGK",
		"KGYYYYYYYYYYYYGK",
		".KGYYYYYYYYYYGK.",
		".KGYYYYYYYYYYGK.",
		"..KGGYYYYYYGGK..",
		"...KKGGGGGGKK...",
		".....KKKKKK.....",
	], {"K": ink, "G": C("#D99A1F"), "Y": C("#FFC93C"), "W": C("#FFE9A8"), "g": C("#B87E14")}).save_png(ProjectSettings.globalize_path("res://assets/ui/icons/coin.png"))
	print("ART icon coin done")
	# hoe (diagonal)
	var hoe := _img(16, 16)
	_map(hoe, [
		"....KKKKKKK.....",
		"...KMMMMMMMK....",
		"..KMWWMMMMMKK...",
		"..KMWMMMMMMMMK..",
		"...KKKMMMMMMMK..",
		"......KKHHHK....",
		".....KHHHHK.....",
		"....KHHHK.......",
		"...KHHHK........",
		"..KHHHK.........",
		".KHHHK..........",
		"KHHHK...........",
		"HHHK............",
		"HHK.............",
		"HK..............",
		"K...............",
	], {"K": ink, "M": C("#9AA3A8"), "W": C("#D7DEE3"), "H": C("#8A5A33")}, 0, 0)
	_save(hoe, "assets/ui/icons/hoe.png")
	# watering can
	var can := _img(16, 16)
	_map(can, [
		"................",
		".....KKKKKK.....",
		"....KTTTTTTK....",
		"...KTWWTTTTTK...",
		"..KTWWTTTTTTK...",
		"..KTTTTTTTTK.K..",
		".KTTTTTTK..K.K..",
		"KTTTTTTK....K...",
		"KTTTTTTK........",
		".KTTTTTTKKKKK...",
		"..KTTTTTTTTTTK..",
		"..KTTTTTTTTTTK..",
		"..KKTTTTTTTTKK..",
		"....KKKKKKKK....",
		"................",
		"................",
	], {"K": ink, "T": C("#3E8EA6"), "W": C("#7FC4D8")}, 0, 0)
	_save(can, "assets/ui/icons/watering_can.png")
	# seed bag
	var bag := _img(16, 16)
	_map(bag, [
		".......KK.......",
		"......KGGK......",
		".....KGGGGK.....",
		"....KKKKKKKK....",
		"...KBBBBBBBBK...",
		"..KBBWWBBBBBBK..",
		"..KBWBBBBBBBBK..",
		"..KBBBBBBBBBBK..",
		"..KBBBKKKBBBBK..",
		"..KBBKWWWKBBBK..",
		"..KBBKWWWKBBBK..",
		"..KBBBKKKBBBBK..",
		"..KBBBBBBBBBBK..",
		"...KBBBBBBBBK...",
		"....KKKKKKKK....",
		"................",
	], {"K": ink, "B": C("#D9B77C"), "G": C("#8A5A33"), "W": C("#7A4A21")}, 0, 0)
	_save(bag, "assets/ui/icons/seed_bag.png")
	# carrot
	var carrot := _img(16, 16)
	_map(carrot, [
		"......K..K......",
		".....KGK.KGK....",
		"....KGGKKGGK....",
		".....KGGGGK.....",
		"......KKKK......",
		".....KOOOO K....".replace(" ", "K"),
		"....KOOOOOK.....",
		"....KOOoOOOK....",
		".....KOOOOOK....",
		".....KOOoOOK....",
		"......KOOOK.....",
		"......KOOOK.....",
		".......KOK......",
		".......KOK......",
		"........K.......",
		"................",
	], {"K": ink, "G": C("#3E7C2E"), "O": C("#F08A24"), "o": C("#C96A14")}, 0, 0)
	_save(carrot, "assets/ui/icons/carrot.png")
	# turnip
	var turnip := _img(16, 16)
	_map(turnip, [
		".....K..K..K....",
		"....KGK.KGK.K...",
		"....KGGKGGK.....",
		".....KKKKK......",
		"....KPPPPPK.....",
		"...KPPPPPPPK....",
		"..KPWWPPPPPPK...",
		"..KPWWPPPPPPK...",
		"..KWWWWWWWWK....",
		"..KWWWWWWWWK....",
		"...KWWWWWWK.....",
		"....KWWWWK......",
		".....KWWK.......",
		"......KK........",
		"................",
		"................",
	], {"K": ink, "G": C("#3E7C2E"), "P": C("#C95FA0"), "W": C("#FBF3E4")}, 0, 0)
	_save(turnip, "assets/ui/icons/turnip.png")
	# tomato
	var tomato := _img(16, 16)
	_map(tomato, [
		".......KK.......",
		"......KGGK......",
		"....KGGGGGGK....",
		"...KGRRRRRRGK...",
		"..KRWWRRRRRRRK..",
		"..KRWRRRRRRRRK..",
		".KRRRRRRRRRRRRK.",
		".KRRRRRRRRRRRRK.",
		".KRRRRRRRRRRRRK.",
		"..KRRRRRRRRRRK..",
		"..KRRRRRRRRRRK..",
		"...KRRRRRRRRK...",
		"....KKKKKKKK....",
		"................",
		"................",
		"................",
	], {"K": ink, "G": C("#3E7C2E"), "R": C("#D94F3D"), "W": C("#FFB3A0")}, 0, 0)
	_save(tomato, "assets/ui/icons/tomato.png")

# --------------------------------------------------------------- characters
func _farmer_pal() -> Dictionary:
	return {
		"K": C("#2E1B0E"), "H": C("#C9922E"), "h": C("#EFC25E"),
		"S": C("#F4C79B"), "s": C("#DEA878"), "B": C("#6E4520"), "E": C("#2E1B0E"),
		"R": C("#C94F3D"), "r": C("#9E3829"), "D": C("#3E6B8E"), "d": C("#2E5170"),
		"O": C("#5C3A21"), "o": C("#3B2314"), "W": C("#F7E8C3"), "P": C("#8A5A33"), "p": C("#6E4520"),
		"M": C("#8A4B2A"), "c": C("#EFA27E"), "n": C("#54341A"),
	}

func _farmer_down() -> Array:
	return [
		".....KKKKKK.....",
		"....KhhhhhhhK...",
		"...KhhhhhhhhhK..",
		".KhhBBBBBBBBhhK.",
		"..KSSSSSSSSSSK..",
		"..KBBSSSSBBSSK..",
		"..KSSESSSSSESK..",
		"..KcSSSSSSSScK..",
		"..KsSSSMMSsSSK..",
		"...KSSSSSSSSK...",
		"....KKssssKK....",
		"..KRRRRssRRRRK..",
		".KRRRRWWRRRRrK..",
		".KRRRRRRRRRRrK..",
		".KRRRRRRRRRRrK..",
		".KSrRRRRRRRrSK..",
		"..KrrrrrrrrrrK..",
		"..KOOOOOOOOOOK..",
		"...KDDDDDDddK...",
		"...KDDDKKDDdK...",
		"...KDDDKKDDdK...",
		"...KDDDKKDDdK...",
		"..KOOOKKKOOOOK..",
		"..KoooK.KoooK...",
	]

func _farmer_up() -> Array:
	return [
		".....KKKKKK.....",
		"....KhhhhhhhK...",
		"...KhhhhhhhhhK..",
		".KhhBBBBBBBBhhK.",
		"..KBBBBBBBBBBK..",
		"..KBBBBBBBBnnK..",
		"..KBBBBBBBBnnK..",
		"..KBBBBBBBBnnK..",
		"..KBBBBBBBBnnK..",
		"...KBBBBBBnnK...",
		"....KKssssKK....",
		"..KRRRKRRKRRRK..",
		".KRRRPPPPRRRRK..",
		".KRRRPPPPRRRRK..",
		".KRRRppppRRRRK..",
		".KSRRPPPPRRSRK..",
		"..KrrrPPPPrrK...",
		"..KOOOOOOOOOOK..",
		"...KDDDDDDDDK...",
		"...KDDDKKDDDK...",
		"...KDDDKKDDDK...",
		"...KDDDKKDDDK...",
		"..KOOOKKKOOOOK..",
		"..KoooK.KoooK...",
	]

func _farmer_side(walk: bool) -> Array:
	var legs: Array
	if walk:
		legs = [
			"....KDDDDDDDDK..",
			"....KDDDKDDDK...",
			".....KDDKDDK....",
			"....KKDDKKOOK...",
			"...KOOOK.KooK...",
		]
	else:
		legs = [
			"....KDDDDDDDDK..",
			"....KDDDKDDDK...",
			"....KDDDKDDDK...",
			"....KDDDKDDDK...",
			"...KOOOKKOOOK...",
		]
	var rows: Array = [
		"....KKKKKK......",
		"...KhhhhhhhK....",
		"..KhhhhhhhhK....",
		".KhhBBBBBBBhhK..",
		"....KSSSSSSK....",
		"....KSBSSSSK....",
		"....KSSESSESK...",
		"....KcSSSSSSK...",
		"....KSSsMMSSK...",
		".....KSSSSK.....",
		".....KKssKK.....",
		"....KRRRRRRK....",
		"....KRRRRRrrK...",
		"....KRRRRRrrK...",
		"....KRRRRRSK....",
		"....KrrrrrrK....",
		"....KOOOOOOK....",
		"....KDDDDDDK....",
	]
	rows.append_array(legs)
	return rows

func _oliver_pal() -> Dictionary:
	return {
		"K": C("#2E1B0E"), "C": C("#7A5230"), "c": C("#9A6B3F"),
		"G": C("#CFCFC4"), "g": C("#9A9A8E"), "S": C("#EFC39B"), "s": C("#D9A878"),
		"E": C("#2E1B0E"), "V": C("#3E6B34"), "v": C("#2F5226"),
		"Y": C("#E8A020"), "T": C("#6E4520"), "t": C("#54341A"), "O": C("#4A2E18"),
	}

func _oliver_down() -> Array:
	return [
		"....KKKKKKKK....",
		"...KccccccccK...",
		"...KCCCCCCCCK...",
		"...KttttttttttK...",
		"..KSggSSSSggSK..",
		"..KGSSESSSEG K..".replace(" ", "S"),
		"..KSSSSSSSSSSK..",
		"..KGgGGgGGGgGK..",
		"..KGGgGGGGgGGK..",
		"...KGgGKKgGGK...",
		"....KggggggK....",
		"..KVVVVYYVVVVK..",
		".KVVVVVYVVVVvvK.",
		".KVVVVVVVVVVvvK.",
		".KVVVVVVVVVVVVK.",
		".KSVVVVVVVVVSK..",
		"..KvvvvvvvvvvK..",
		"..KTTTTTTTTTTK..",
		"...KTTTTTTTTK...",
		"...KTTTKTTTK....",
		"...KTTTKTTTK....",
		"...KTTTKTTTK....",
		"..KOOOKKOOOOK...",
		"..KoooK.KoooK...",
	]

func _oliver_up() -> Array:
	return [
		"....KKKKKKKK....",
		"...KccccccccK...",
		"...KCCCCCCCCK...",
		"...KCCCCCCCCCK..",
		"..KGGGGGGGGGGK..",
		"..KGGGGGGGggGK..",
		"..KGGGGGGGGGGK..",
		"..KGGGGGGGggGK..",
		"..KGGGGGGGGGGK..",
		"...KGGGGGGGGK...",
		"....KggggggK....",
		"..KVVVVVVVVVVK..",
		".KVVVVVVVVVVVVK.",
		".KVVVVVVVVVVVVK.",
		".KVVVVVVVVVVVVK.",
		".KSVVVVVVVVVSK..",
		"..KvvvvvvvvvvK..",
		"..KTTTTTTTTTTK..",
		"...KTTTTTTTTK...",
		"...KTTTKTTTK....",
		"...KTTTKTTTK....",
		"...KTTTKTTTK....",
		"..KOOOKKOOOOK...",
		"..KoooK.KoooK...",
	]

func _oliver_side(walk: bool) -> Array:
	var legs: Array
	if walk:
		legs = [
			"....KTTTTTTTTK..",
			"....KTTTKTTTK...",
			".....KTTKTTK....",
			"....KKTTKKOOK...",
			"...KOOOK.KooK...",
		]
	else:
		legs = [
			"....KTTTTTTTTK..",
			"....KTTTKTTTK...",
			"....KTTTKTTTK...",
			"....KTTTKTTTK...",
			"...KOOOKKOOOK...",
		]
	var rows: Array = [
		"....KKKKKKKK....",
		"...KccccccccK...",
		"...KCCCCCCCCK...",
		"...KttttttttttK...",
		"....KSSSSSSK....",
		"....KSSESSEK....",
		"....KSSSSSSKS...",
		"....KGGGGGGK....",
		"....KGGgGGgK....",
		".....KGGGGK.....",
		".....KKggKK.....",
		"....KVVVVVVK....",
		"....KVVVYVVK....",
		"....KVVVVVVK....",
		"....KVVVVS K....".replace(" ", "K"),
		"....KvvvvvvK....",
		"....KTTTTTTK....",
		"....KTTTTTTK....",
	]
	rows.append_array(legs)
	return rows

func _make_characters() -> void:
	var farmer := _img(64, 24)
	_map(farmer, _farmer_down(), _farmer_pal(), 0, 0)
	_map(farmer, _farmer_up(), _farmer_pal(), 16, 0)
	_map(farmer, _farmer_side(false), _farmer_pal(), 32, 0)
	_map(farmer, _farmer_side(true), _farmer_pal(), 48, 0)
	_save(farmer, "assets/sprites/characters/farmer_sheet.png")
	var oliver := _img(64, 24)
	_map(oliver, _oliver_down(), _oliver_pal(), 0, 0)
	_map(oliver, _oliver_up(), _oliver_pal(), 16, 0)
	_map(oliver, _oliver_side(false), _oliver_pal(), 32, 0)
	_map(oliver, _oliver_side(true), _oliver_pal(), 48, 0)
	_save(oliver, "assets/sprites/characters/oliver_sheet.png")

# ---------------------------------------------------------- environment tiles
func _grass_tile(variant: int) -> Image:
	var im := _img(16, 16)
	_rect(im, 0, 0, 16, 16, C("#6FBF4A"))
	_speckle(im, Rect2i(0, 0, 16, 16), [C("#5CA93E"), C("#8FD45F"), C("#64B344")], 60, 100 + variant)
	var rng := RandomNumberGenerator.new()
	rng.seed = 200 + variant
	for i in 10:
		var bx := rng.randi_range(1, 14)
		var by := rng.randi_range(1, 13)
		_px(im, bx, by + 1, C("#4E9434"))
		_px(im, bx, by, C("#8FD45F"))
	if variant == 2:
		# little flower clusters
		for fp in [Vector2i(3, 4), Vector2i(11, 9), Vector2i(6, 13)]:
			_px(im, fp.x, fp.y - 1, C("#FFFFFF"))
			_px(im, fp.x - 1, fp.y, C("#FFFFFF"))
			_px(im, fp.x + 1, fp.y, C("#FFC93C"))
			_px(im, fp.x, fp.y + 1, C("#FF9EBB"))
			_px(im, fp.x, fp.y, C("#FFC93C"))
	return im

func _path_tile() -> Image:
	var im := _img(16, 16)
	_rect(im, 0, 0, 16, 16, C("#D9B77C"))
	_speckle(im, Rect2i(0, 0, 16, 16), [C("#C7A15E"), C("#EAD39B"), C("#B98F4E")], 70, 300)
	return im

func _soil_tile(wet: bool, variant: int = 0) -> Image:
	var im := _img(16, 16)
	var base := C("#654B2A") if wet else C("#8A5A33")
	var dark := C("#46331C") if wet else C("#5F3D22")
	var lite := C("#7A5A38") if wet else C("#A9764A")
	_rect(im, 0, 0, 16, 16, base)
	for ry in [3, 7, 11]:
		_rect(im, 0, ry, 16, 1, dark)
		_rect(im, 0, ry + 1, 16, 1, lite)
	_speckle(im, Rect2i(0, 0, 16, 16), [dark, lite], 26, 400 + variant * 7 + (0 if wet else 100))
	if wet:
		_speckle(im, Rect2i(0, 0, 16, 16), [C("#7A8B99")], 8, 402)
	return im

func _fence_tile() -> Image:
	var im := _img(16, 16)
	var ink := C("#2E1B0E")
	for px_x in [2, 11]:
		_rect(im, px_x, 1, 3, 15, C("#8A5A33"))
		_px(im, px_x, 1, ink)
		_px(im, px_x + 2, 1, ink)
		_rect(im, px_x, 2, 1, 13, C("#B0814E"))
	for ry in [5, 10]:
		_rect(im, 0, ry, 16, 3, C("#B0814E"))
		_rect(im, 0, ry, 16, 1, C("#C99B66"))
		_rect(im, 0, ry + 2, 16, 1, C("#8A5A33"))
	return im

func _blob(im: Image, cx: int, cy: int, r: int, c: Color) -> void:
	for y in range(cy - r, cy + r + 1):
		for x in range(cx - r, cx + r + 1):
			var dx := x - cx
			var dy := y - cy
			if dx * dx + dy * dy <= r * r:
				_px(im, x, y, c)

func _bush_tile(with_fruit: bool) -> Image:
	var im := _img(16, 16)
	_blob(im, 5, 10, 5, C("#2E5C22"))
	_blob(im, 11, 9, 5, C("#2E5C22"))
	_blob(im, 8, 7, 5, C("#2E5C22"))
	_blob(im, 5, 9, 4, C("#3E7C2E"))
	_blob(im, 11, 8, 4, C("#3E7C2E"))
	_blob(im, 8, 6, 4, C("#4E9434"))
	_speckle(im, Rect2i(2, 3, 12, 8), [C("#6FBF4A"), C("#8FD45F")], 16, 500)
	if with_fruit:
		for fp in [Vector2i(4, 8), Vector2i(9, 6), Vector2i(12, 10), Vector2i(7, 11)]:
			_px(im, fp.x, fp.y, C("#D94F3D"))
			_px(im, fp.x, fp.y - 1, C("#FF8A75"))
	return im

func _stones_tile() -> Image:
	var im := _img(16, 16)
	var ink := C("#2E1B0E")
	var stones := [Rect2i(1, 10, 6, 4), Rect2i(9, 12, 6, 3), Rect2i(6, 6, 4, 3)]
	for s in stones:
		_rect(im, s.position.x, s.position.y, s.size.x, s.size.y, C("#9AA3A8"))
		_rect(im, s.position.x, s.position.y, s.size.x, 1, C("#C9D2D8"))
		_rect(im, s.position.x, s.position.y + s.size.y - 1, s.size.x, 1, ink)
		_px(im, s.position.x, s.position.y, ink)
		_px(im, s.position.x + s.size.x - 1, s.position.y, ink)
	return im

func _sprout_tile() -> Image:
	var im := _img(16, 16)
	_rect(im, 7, 9, 2, 7, C("#3E7C2E"))
	_blob(im, 4, 7, 3, C("#57B25E"))
	_blob(im, 11, 6, 3, C("#57B25E"))
	_px(im, 3, 6, C("#A8DE7E"))
	_px(im, 10, 5, C("#A8DE7E"))
	_px(im, 8, 9, C("#A8DE7E"))
	return im

func _wall_tile() -> Image:
	var im := _img(16, 16)
	var ink := C("#2E1B0E")
	for band in range(4):
		var y0 := band * 4
		_rect(im, 0, y0, 16, 4, C("#B0814E"))
		_rect(im, 0, y0, 16, 1, C("#C99B66"))
		_rect(im, 0, y0 + 3, 16, 1, ink)
		_px(im, 1, y0 + 1, ink)
		_px(im, 14, y0 + 1, ink)
	_speckle(im, Rect2i(0, 0, 16, 16), [C("#9A6B3F")], 14, 600)
	return im

func _roof_tile() -> Image:
	var im := _img(16, 16)
	var ink := C("#2E1B0E")
	for row in range(4):
		var y0 := row * 4
		_rect(im, 0, y0, 16, 4, C("#B5543C") if row % 2 == 0 else C("#A84B35"))
		_rect(im, 0, y0, 16, 1, C("#D97B5F"))
		_rect(im, 0, y0 + 3, 16, 1, ink)
		for sx in range(0, 16, 4):
			_px(im, sx + (2 if row % 2 == 0 else 0), y0 + 2, ink)
	return im

func _door_tile() -> Image:
	var im := _img(16, 16)
	var ink := C("#2E1B0E")
	_rect(im, 0, 0, 16, 16, C("#7A5230"))
	for sx in [4, 8, 12]:
		_rect(im, sx, 0, 1, 16, ink)
	_rect(im, 0, 0, 16, 1, ink)
	_rect(im, 0, 15, 16, 1, ink)
	_px(im, 10, 8, C("#FFC93C"))
	_px(im, 1, 1, C("#9A6B3F"))
	_px(im, 13, 1, C("#9A6B3F"))
	return im

func _make_env() -> void:
	# Sheet order (8 cols x 2 rows of 16px tiles), col = index % 8, row = index / 8:
	# 0 grass_a, 1 grass_b, 2 grass_flowers, 3 path, 4 soil_dry, 5 soil_wet,
	# 6 fence, 7 bush, 8 stones, 9 sprout, 10 tomato_ripe, 11 wood_wall,
	# 12 roof, 13 door, 14 bush_fruit, 15 (unused)
	var tiles: Array = [
		_grass_tile(0), _grass_tile(1), _grass_tile(2), _path_tile(),
		_soil_tile(false), _soil_tile(true), _fence_tile(), _bush_tile(false),
		_stones_tile(), _sprout_tile(), _bush_tile(true), _wall_tile(),
		_roof_tile(), _door_tile(), _bush_tile(true), _grass_tile(0),
	]
	var sheet := _img(128, 32)
	for i in tiles.size():
		var t: Image = tiles[i]
		var ox := (i % 8) * 16
		var oy := (i / 8) * 16
		for y in 16:
			for x in 16:
				var c := t.get_pixel(x, y)
				if c.a > 0.0:
					_px(sheet, ox + x, oy + y, c)
	_save(sheet, "assets/sprites/environment/proof_tiles.png")
	# tree 32x48
	var tree := _img(32, 48)
	_rect(tree, 14, 32, 5, 16, C("#6E4520"))
	_rect(tree, 14, 32, 2, 16, C("#8A5A33"))
	_rect(tree, 12, 46, 9, 2, C("#54341A"))
	for blob in [[15, 17, 11], [7, 22, 7], [24, 21, 8], [16, 9, 8]]:
		_blob(tree, blob[0] + 1, blob[1] + 1, blob[2], C("#2E5C22"))
	for blob2 in [[15, 16, 10], [7, 21, 6], [24, 20, 7], [16, 8, 7]]:
		_blob(tree, blob2[0], blob2[1], blob2[2], C("#3E7C2E"))
	_speckle(tree, Rect2i(4, 4, 24, 24), [C("#6FBF4A"), C("#8FD45F")], 60, 700)
	for ap in [Vector2i(9, 14), Vector2i(20, 10), Vector2i(24, 18), Vector2i(13, 24)]:
		_px(tree, ap.x, ap.y, C("#D94F3D"))
		_px(tree, ap.x, ap.y - 1, C("#FF8A75"))
	_save(tree, "assets/sprites/environment/tree.png")

func _make_menu_art() -> void:
	# --- backdrop 640x360 (painted scene, rendered at native game res) ---
	var bk := _img(640, 360)
	# sky gradient bands (warm horizon)
	var sky_top := C("#6FB8DC")
	var sky_mid := C("#AEE3F5")
	var sky_low := C("#FFE3A3")
	for y in 190:
		var c: Color
		if y < 95:
			c = sky_top.lerp(sky_mid, float(y) / 95.0)
		else:
			c = sky_mid.lerp(sky_low, float(y - 95) / 95.0)
		_rect(bk, 0, y, 640, 1, c)
	# stepped colour quantization keeps the banding intentional (pixel look)
	for band_y in range(0, 190, 6):
		var bc := bk.get_pixel(0, band_y)
		_rect(bk, 0, band_y, 640, 6, bc)
	# sun with stepped glow rings (top-right)
	for ring in [[46, C("#FFF3C4")], [38, C("#FFE9A8")], [30, C("#FFD76A")], [21, C("#FFF3B0")]]:
		_blob(bk, 478, 64, ring[0], ring[1])
	# distant hills (two sine ridges)
	for x in 640:
		var far_y := int(168.0 + sin(float(x) * 0.018) * 10.0 + sin(float(x) * 0.006 + 2.0) * 7.0)
		for y in range(far_y, 360):
			_px(bk, x, y, C("#7FB069"))
		var near_y := int(192.0 + sin(float(x) * 0.011 + 1.0) * 8.0)
		for y in range(near_y, 360):
			_px(bk, x, y, C("#5CA93E"))
	# tree line along the near ridge
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	var tx := 18
	while tx < 640:
		var tr := rng.randi_range(13, 20)
		var ty := int(188.0 + sin(float(tx) * 0.011 + 1.0) * 8.0) - tr + 6
		_blob(bk, tx, ty + 1, tr, C("#2E5C22"))
		_blob(bk, tx, ty, tr - 1, C("#3E7C2E"))
		_speckle(bk, Rect2i(tx - tr, ty - tr, tr * 2, tr), [C("#6FBF4A")], 6, tx)
		tx += rng.randi_range(34, 52)
	# meadow foreground
	_rect(bk, 0, 216, 640, 144, C("#6FBF4A"))
	for y in range(216, 360):
		var shade := 0.9 + float(y - 216) / 1440.0
		for x in range(0, 640, 4):
			var c2 := C("#6FBF4A")
			c2 = Color(c2.r * shade, c2.g * shade, c2.b * shade)
			_rect(bk, x, y, 4, 1, c2)
	_speckle(bk, Rect2i(0, 220, 640, 140), [C("#5CA93E"), C("#8FD45F")], 900, 900)
	# flowers clusters in meadow
	for i in 40:
		var fx := rng.randi_range(4, 636)
		var fy := rng.randi_range(230, 352)
		var fc: Color = [C("#FFFFFF"), C("#FFC93C"), C("#FF9EBB")][rng.randi_range(0, 2)]
		_px(bk, fx, fy, fc)
		_px(bk, fx, fy - 1, fc)
		_px(bk, fx, fy + 1, C("#4E9434"))
	# dirt path from house door widening to bottom centre
	for y in range(282, 360):
		var t := float(y - 282) / 78.0
		var half := int(10.0 + t * 40.0)
		var cx := int(466.0 + t * (470.0 - 466.0))
		_rect(bk, cx - half, y, half * 2, 1, C("#D9B77C"))
	_speckle(bk, Rect2i(400, 284, 150, 76), [C("#C7A15E"), C("#EAD39B")], 260, 901)
	# farmhouse (right of centre): plank walls, shingled roof, door, lit windows
	var ink := C("#2E1B0E")
	_rect(bk, 408, 252, 116, 34, ink)
	_rect(bk, 410, 254, 112, 30, C("#B0814E"))
	for ly in range(258, 284, 6):
		_rect(bk, 410, ly, 112, 1, C("#8A5A33"))
	_rect(bk, 454, 258, 20, 28, ink)
	_rect(bk, 456, 260, 16, 26, C("#7A5230"))
	_px(bk, 468, 272, C("#FFC93C"))
	for wx in [418, 488]:
		_rect(bk, wx, 262, 16, 14, ink)
		_rect(bk, wx + 1, 263, 14, 12, C("#FFD76A"))
		_rect(bk, wx + 7, 263, 2, 12, ink)
		_rect(bk, wx + 1, 268, 14, 2, ink)
	for ry in range(10):
		var half_w := 66 - ry * 4
		_rect(bk, 466 - half_w, 216 + ry * 4, half_w * 2, 4, C("#B5543C") if ry % 2 == 0 else C("#A84B35"))
		_rect(bk, 466 - half_w, 216 + ry * 4, half_w * 2, 1, C("#D97B5F"))
	_rect(bk, 398, 254, 136, 3, ink)
	_rect(bk, 496, 204, 10, 16, C("#9AA3A8"))
	_rect(bk, 496, 204, 10, 2, C("#C9D2D8"))
	# fence rows left + right of path
	for base_x in [36, 548]:
		for fx2 in range(base_x, base_x + 58, 14):
			_rect(bk, fx2, 292, 3, 22, C("#8A5A33"))
			_px(bk, fx2, 292, ink)
		_rect(bk, base_x, 298, 58, 3, C("#B0814E"))
		_rect(bk, base_x, 298, 58, 1, C("#C99B66"))
		_rect(bk, base_x, 307, 58, 3, C("#B0814E"))
		_rect(bk, base_x, 307, 58, 1, C("#C99B66"))
	# big foreground tree (left frame)
	_rect(bk, 54, 216, 13, 144, C("#6E4520"))
	_rect(bk, 54, 216, 4, 144, C("#8A5A33"))
	_rect(bk, 48, 348, 26, 12, C("#54341A"))
	for blob in [[66, 150, 54], [118, 182, 40], [22, 196, 36]]:
		_blob(bk, blob[0] + 2, blob[1] + 2, blob[2], C("#2E5C22"))
	for blob2 in [[66, 148, 50], [118, 180, 37], [22, 194, 33]]:
		_blob(bk, blob2[0], blob2[1], blob2[2], C("#3E7C2E"))
	_speckle(bk, Rect2i(6, 104, 150, 110), [C("#6FBF4A"), C("#8FD45F")], 240, 902)
	for ap in [Vector2i(40, 160), Vector2i(96, 140), Vector2i(120, 196), Vector2i(58, 210), Vector2i(140, 168)]:
		_px(bk, ap.x, ap.y, C("#D94F3D"))
		_px(bk, ap.x, ap.y - 1, C("#FF8A75"))
	# foreground bushes framing bottom corners
	for bc in [[16, 344, 16], [624, 342, 18], [596, 352, 12]]:
		_blob(bk, bc[0], bc[1] + 2, bc[2], C("#2E5C22"))
		_blob(bk, bc[0], bc[1], bc[2] - 1, C("#3E7C2E"))
	_speckle(bk, Rect2i(0, 330, 60, 26), [C("#6FBF4A")], 20, 903)
	_speckle(bk, Rect2i(580, 328, 60, 26), [C("#6FBF4A")], 20, 904)
	_save(bk, "assets/ui/menu_backdrop.png")
	# drifting cloud sprite (transparent bg)
	var cloud := _img(96, 28)
	_blob(cloud, 26, 17, 12, C("#EAD9AC"))
	_blob(cloud, 48, 13, 15, C("#EAD9AC"))
	_blob(cloud, 70, 17, 11, C("#EAD9AC"))
	_blob(cloud, 26, 15, 11, C("#FFFDF5"))
	_blob(cloud, 48, 11, 14, C("#FFFDF5"))
	_blob(cloud, 70, 15, 10, C("#FFFDF5"))
	_rect(cloud, 14, 20, 68, 3, C("#FFF3DC"))
	_save(cloud, "assets/ui/cloud.png")

func _make_daypart_icons() -> void:
	var ink := C("#2E1B0E")
	var gold := C("#FFC93C")
	# morning: half sun rising over horizon
	_icon([
		"................",
		".......KK.......",
		"......KYYK......",
		".....KYYYYK.....",
		"....KYYWWYYK....",
		"...KYYWWYYYK....",
		"..KYYYYYYYYYK...",
		".KYYYYYYYYYYYK..",
		"KYYYYYYYYYYYYYK.",
		"KKKKKKKKKKKKKKKK",
		"HHHHHHHHHHHHHHHH",
		"HHHHHHHHHHHHHHHH",
		"................",
		"................",
		"................",
		"................",
	], {"K": ink, "Y": gold, "W": C("#FFF3B0"), "H": C("#8A5A33")}).save_png(ProjectSettings.globalize_path("res://assets/ui/icons/daypart_morning.png"))
	# day: full sun with rays
	_icon([
		"....K......K....",
		".....K....K.....",
		"..K...KKKK...K..",
		"....KYYYYYYK....",
		"...KYYWWYYYYK...",
		"..KYWYYYYYYYK...",
		"..KYYYYYYYYYK...",
		"..KYYYYYYYYYK...",
		"...KYYKKYYYK....",
		"....KYYYYYYK....",
		"..K...KKKK...K..",
		".....K....K.....",
		"....K......K....",
		"................",
		"................",
		"................",
	], {"K": ink, "Y": gold, "W": C("#FFF3B0")}).save_png(ProjectSettings.globalize_path("res://assets/ui/icons/daypart_day.png"))
	# evening: low orange sun + cloud streak
	_icon([
		"................",
		"................",
		"................",
		"................",
		"......KKKK......",
		"....KOOKKKOOK...",
		"...KOOOWOOOOOK..",
		"..KOOOWOOOOOK...",
		"..KOOOOOOOOOK...",
		".KOOOOOOOOOOOOK.",
		"KKKKKKKKKKKKKKKK",
		"PPPPPPPPPPPPPPPP",
		"................",
		"................",
		"................",
		"................",
	], {"K": ink, "O": C("#F08A24"), "W": C("#FFD76A"), "P": C("#C95FA0")}).save_png(ProjectSettings.globalize_path("res://assets/ui/icons/daypart_evening.png"))
	# night: crescent + star
	_save(_icon([
		".....KKKK.......",
		"...KKYYYYKK.....",
		"..KYWWYYYYYK....",
		".KYWYYYYYK......",
		".KYYYYYK..W.....",
		".KYYYYK...WW....",
		".KYYYYK..W......",
		".KYYYYYK........",
		"..KYWYYYYK......",
		"...KKYYYYKK.....",
		".....KKKK.......",
		"................",
		"...........W....",
		"................",
		"................",
		"................",
	], {"K": ink, "Y": C("#E8D44D"), "W": C("#FFFDF5")}), "assets/ui/icons/daypart_night.png")
	print("ART daypart icons done")

func _blit(sheet: Image, tile: Image, col: int, row: int) -> void:
	for y in 16:
		for x in 16:
			var c := tile.get_pixel(x, y)
			if c.a > 0.0:
				_px(sheet, col * 16 + x, row * 16 + y, c)

func _untilled_tile(variant: int) -> Image:
	var im := _img(16, 16)
	_rect(im, 0, 0, 16, 16, C("#8A5A33") if variant == 0 else C("#7E5230"))
	for ry in [4, 9, 14]:
		_rect(im, 0, ry, 16, 1, C("#A9764A"))
	_speckle(im, Rect2i(0, 0, 16, 16), [C("#744A28"), C("#9C6B40")], 30, 500 + variant)
	var rng := RandomNumberGenerator.new()
	rng.seed = 510 + variant
	for i in 3:
		var bx := rng.randi_range(1, 14)
		_px(im, bx, 1, C("#6FBF4A"))
		_px(im, bx, 0, C("#8FD45F"))
	return im

func _crop_tile(kind: String, stage: int) -> Image:
	if stage == 0:
		return _sprout_tile()
	if stage == 1:
		var im1 := _img(16, 16)
		_blob(im1, 8, 12, 4, C("#3E7C2E"))
		_blob(im1, 8, 11, 3, C("#57B25E"))
		_px(im1, 6, 10, C("#A8DE7E"))
		if kind == "carrot":
			_rect(im1, 7, 13, 2, 3, C("#F08A24"))
		elif kind == "turnip":
			_blob(im1, 8, 13, 2, C("#FBF3E4"))
		return im1
	var im := _img(16, 16)
	if kind == "tomato":
		return _bush_tile(true)
	_blob(im, 8, 10, 5, C("#2E5C22"))
	_blob(im, 8, 9, 4, C("#3E7C2E"))
	_speckle(im, Rect2i(3, 4, 10, 8), [C("#6FBF4A"), C("#8FD45F")], 12, 600)
	if kind == "carrot":
		_rect(im, 6, 12, 4, 2, C("#9E3829"))
		_rect(im, 6, 14, 4, 1, C("#F08A24"))
		_rect(im, 7, 15, 2, 1, C("#C96A14"))
	elif kind == "turnip":
		_blob(im, 8, 13, 3, C("#C95FA0"))
		_blob(im, 8, 14, 2, C("#FBF3E4"))
	return im

func _pine_tile() -> Image:
	var im := _img(16, 16)
	_rect(im, 7, 13, 2, 3, C("#6E4520"))
	for row in range(5):
		var y0 := 2 + row * 3
		var half := 2 + row * 2
		_rect(im, 8 - half, y0, half * 2, 3, C("#2E5C22") if row % 2 == 0 else C("#3E7C2E"))
		_rect(im, 8 - half, y0, half * 2, 1, C("#4E9434"))
	return im

func _round_tree_tile(fruit: bool) -> Image:
	var im := _img(16, 16)
	_rect(im, 7, 11, 2, 5, C("#6E4520"))
	_blob(im, 8, 7, 6, C("#2E5C22"))
	_blob(im, 8, 6, 5, C("#3E7C2E"))
	_speckle(im, Rect2i(3, 2, 10, 8), [C("#6FBF4A"), C("#8FD45F")], 14, 650)
	if fruit:
		for fp in [Vector2i(5, 6), Vector2i(10, 5), Vector2i(8, 9)]:
			_px(im, fp.x, fp.y, C("#D94F3D"))
	return im

func _fence_v_tile() -> Image:
	var src := _fence_tile()
	var im := _img(16, 16)
	for y in 16:
		for x in 16:
			_px(im, y, x, src.get_pixel(x, y))
	return im

func _make_farm_tiles() -> void:
	var sheet := _img(192, 176)
	# dirt path variants (row 0, cols 0-1)
	_blit(sheet, _path_tile(), 0, 0)
	var dirt_b := _path_tile()
	_speckle(dirt_b, Rect2i(0, 0, 16, 16), [C("#B98F4E")], 24, 302)
	_blit(sheet, dirt_b, 1, 0)
	# untilled soil beds (row 1), tilled dry (row 2), tilled wet (row 3)
	_blit(sheet, _untilled_tile(0), 0, 1)
	_blit(sheet, _untilled_tile(1), 1, 1)
	_blit(sheet, _soil_tile(false, 0), 0, 2)
	_blit(sheet, _soil_tile(false, 1), 1, 2)
	_blit(sheet, _soil_tile(true, 0), 0, 3)
	_blit(sheet, _soil_tile(true, 1), 1, 3)
	# grass variants (cols 2-3, rows 0-1)
	_blit(sheet, _grass_tile(0), 2, 0)
	_blit(sheet, _grass_tile(1), 3, 0)
	_blit(sheet, _grass_tile(2), 2, 1)
	_blit(sheet, _grass_tile(3), 3, 1)
	# crops: carrot (4,0)(5,0)(6,0), turnip (5,1)(6,1), tomato (4,3)(5,3)(6,3)
	_blit(sheet, _crop_tile("carrot", 0), 4, 0)
	_blit(sheet, _crop_tile("carrot", 1), 5, 0)
	_blit(sheet, _crop_tile("carrot", 2), 6, 0)
	_blit(sheet, _crop_tile("turnip", 0), 5, 1)
	_blit(sheet, _crop_tile("turnip", 2), 6, 1)
	_blit(sheet, _crop_tile("tomato", 0), 4, 3)
	_blit(sheet, _crop_tile("tomato", 1), 5, 3)
	_blit(sheet, _crop_tile("tomato", 2), 6, 3)
	# house kit: roof variants (7,0)(8,0), door (9,0), walls (7,1), window wall (8,1), foundation (9,1)
	var roof := _roof_tile()
	_blit(sheet, roof, 7, 0)
	_blit(sheet, roof, 8, 0)
	_blit(sheet, _door_tile(), 9, 0)
	_blit(sheet, _wall_tile(), 7, 1)
	var win_wall := _wall_tile()
	_rect(win_wall, 4, 4, 8, 7, C("#2E1B0E"))
	_rect(win_wall, 5, 5, 6, 5, C("#FFD76A"))
	_rect(win_wall, 7, 5, 1, 5, C("#2E1B0E"))
	_rect(win_wall, 5, 7, 6, 1, C("#2E1B0E"))
	_blit(sheet, win_wall, 8, 1)
	var found := _img(16, 16)
	_rect(found, 0, 0, 16, 16, C("#9AA3A8"))
	_rect(found, 0, 0, 16, 2, C("#C9D2D8"))
	_rect(found, 0, 7, 16, 1, C("#6E777D"))
	_rect(found, 0, 15, 16, 1, C("#2E1B0E"))
	_blit(sheet, found, 9, 1)
	# decor slots (same coords as previous Kenney placements where kept)
	_blit(sheet, _fence_tile(), 0, 6)
	_blit(sheet, _fence_v_tile(), 1, 6)
	_blit(sheet, _stones_tile(), 2, 10)
	_blit(sheet, _bush_tile(false), 0, 10)
	_blit(sheet, _pine_tile(), 6, 2)
	_blit(sheet, _round_tree_tile(false), 6, 4)
	_blit(sheet, _round_tree_tile(true), 6, 5)
	_blit(sheet, _bush_tile(true), 6, 3)
	var flower_bush := _bush_tile(false)
	_speckle(flower_bush, Rect2i(2, 3, 12, 8), [C("#FFFFFF"), C("#FF9EBB"), C("#FFC93C")], 10, 660)
	_blit(sheet, flower_bush, 8, 5)
	var boulder := _img(16, 16)
	_blob(boulder, 8, 10, 6, C("#6E777D"))
	_blob(boulder, 8, 9, 5, C("#9AA3A8"))
	_speckle(boulder, Rect2i(4, 5, 8, 6), [C("#C9D2D8")], 8, 661)
	_speckle(boulder, Rect2i(7, 6, 9, 8), [C("#57B25E")], 5, 662)
	_blit(sheet, boulder, 8, 6)
	var stump := _img(16, 16)
	_rect(stump, 4, 8, 8, 8, C("#8A5A33"))
	_rect(stump, 4, 8, 2, 8, C("#B0814E"))
	_rect(stump, 4, 15, 8, 1, C("#2E1B0E"))
	_blob(stump, 8, 8, 4, C("#C99B66"))
	_px(stump, 8, 8, C("#8A5A33"))
	_blit(sheet, stump, 7, 6)
	_blit(sheet, _fence_tile(), 11, 6)
	var tuft := _img(16, 16)
	for bx in [3, 6, 9, 12]:
		_rect(tuft, bx, 10, 1, 6, C("#4E9434"))
		_rect(tuft, bx, 9, 1, 2, C("#8FD45F"))
	_blit(sheet, tuft, 4, 4)
	var flowers := _img(16, 16)
	for fp in [Vector2i(3, 6), Vector2i(8, 4), Vector2i(12, 8), Vector2i(6, 11)]:
		_px(flowers, fp.x, fp.y + 2, C("#3E7C2E"))
		_px(flowers, fp.x, fp.y + 1, C("#3E7C2E"))
		_px(flowers, fp.x, fp.y, C("#FF9EBB"))
		_px(flowers, fp.x - 1, fp.y, C("#FFFFFF"))
		_px(flowers, fp.x + 1, fp.y, C("#FFC93C"))
	_blit(sheet, flowers, 5, 4)
	var shrooms := _img(16, 16)
	for mp in [Vector2i(4, 11), Vector2i(10, 9)]:
		_rect(shrooms, mp.x, mp.y + 2, 2, 3, C("#FBF3E4"))
		_blob(shrooms, mp.x + 1, mp.y + 1, 2, C("#D94F3D"))
		_px(shrooms, mp.x + 1, mp.y, C("#FFFFFF"))
	_blit(sheet, shrooms, 4, 5)
	_blit(sheet, _fence_tile(), 10, 6)
	# mature-crop sway variants (visualizer alternates these at runtime)
	_blit(sheet, _sway_of(_crop_tile("carrot", 2)), 7, 0)
	_blit(sheet, _sway_of(_crop_tile("turnip", 2)), 7, 1)
	_blit(sheet, _sway_of(_crop_tile("tomato", 2)), 7, 3)
	_save(sheet, "assets/sprites/environment/farm_tiles.png")

func _frame_from_map(map_rows: Array, pal: Dictionary) -> Image:
	var im := _img(16, 24)
	_map(im, map_rows, pal, 0, 0)
	return im

func _shift_rows(img: Image, y0: int, y1: int, dy: int) -> Image:
	var out := img.duplicate() as Image
	out.fill_rect(Rect2i(0, y0, 16, y1 - y0), Color(0, 0, 0, 0))
	out.blit_rect(img, Rect2i(0, y0, 16, y1 - y0), Vector2i(0, y0 + dy))
	return out

func _draw_legs(img: Image, leg: Color, leg_d: Color, boot: Color, sole: Color, variant: int, side: bool) -> void:
	img.fill_rect(Rect2i(0, 18, 16, 6), Color(0, 0, 0, 0))
	if side:
		if variant == 1:
			_rect(img, 10, 18, 3, 3, leg)
			_rect(img, 11, 21, 4, 2, boot)
			_rect(img, 4, 18, 3, 3, leg_d)
			_rect(img, 2, 21, 4, 2, boot)
		elif variant == 2:
			_rect(img, 7, 18, 2, 4, leg)
			_rect(img, 10, 18, 2, 4, leg_d)
			_rect(img, 6, 22, 3, 2, boot)
			_rect(img, 10, 22, 3, 2, boot)
		elif variant == 3:
			_rect(img, 4, 18, 3, 3, leg)
			_rect(img, 2, 21, 4, 2, boot)
			_rect(img, 10, 18, 3, 3, leg_d)
			_rect(img, 11, 21, 4, 2, boot)
		else:
			_rect(img, 6, 18, 3, 4, leg)
			_rect(img, 9, 18, 2, 4, leg_d)
			_rect(img, 5, 22, 4, 2, boot)
			_rect(img, 9, 22, 3, 2, boot)
	else:
		if variant == 1:
			_rect(img, 5, 18, 3, 4, leg)
			_rect(img, 3, 22, 5, 2, boot)
			_rect(img, 10, 18, 3, 2, leg_d)
			_rect(img, 11, 20, 4, 2, boot)
		elif variant == 2:
			_rect(img, 6, 18, 2, 4, leg)
			_rect(img, 9, 18, 2, 4, leg_d)
			_rect(img, 5, 22, 3, 2, boot)
			_rect(img, 9, 22, 3, 2, boot)
		elif variant == 3:
			_rect(img, 9, 18, 3, 4, leg)
			_rect(img, 8, 22, 5, 2, boot)
			_rect(img, 3, 18, 3, 2, leg_d)
			_rect(img, 2, 20, 4, 2, boot)
		else:
			_rect(img, 4, 18, 3, 4, leg)
			_rect(img, 9, 18, 3, 4, leg_d)
			_rect(img, 3, 22, 4, 2, boot)
			_rect(img, 9, 22, 4, 2, boot)
	# sole row drawn over boot bottoms (only where boots exist)
	for x in 16:
		var below := img.get_pixel(x, 22)
		if below.a > 0.5 and below == boot:
			_px(img, x, 23, sole)

func _line_px(im: Image, a: Vector2i, b: Vector2i, c: Color) -> void:
	var steps := maxi(absi(b.x - a.x), absi(b.y - a.y))
	for i in steps + 1:
		var t := float(i) / float(maxi(steps, 1))
		_px(im, int(round(lerp(float(a.x), float(b.x), t))), int(round(lerp(float(a.y), float(b.y), t))), c)

func _tool_overlay(img: Image, kind: String, frame: int, side: bool) -> void:
	var ink := C("#2E1B0E")
	var hand := Vector2i(11, 15) if side else Vector2i(12, 15)
	if kind == "hoe":
		var wood := C("#8A5A33")
		var steel := C("#9AA3A8")
		var edge := C("#D7DEE3")
		var tip := Vector2i(15, 9) if frame == 0 else (Vector2i(15, 14) if frame == 1 else Vector2i(13, 20))
		_line_px(img, hand, tip, wood)
		if frame == 2:
			_rect(img, 9, 21, 6, 1, steel)
			_rect(img, 10, 20, 4, 1, edge)
		else:
			_rect(img, tip.x - 1, tip.y - 1, 3, 2, steel)
			_rect(img, tip.x - 1, tip.y - 1, 3, 1, edge)
	elif kind == "water":
		var teal := C("#3E8EA6")
		var drop := C("#7FC4D8")
		var ox := frame
		_rect(img, 11 + ox, 12, 5, 5, ink)
		_rect(img, 12 + ox, 13, 3, 3, teal)
		_px(img, 12 + ox, 13, drop)
		_px(img, 11 + ox, 12, drop)
		if frame >= 1:
			_px(img, 10 + ox, 18, drop)
			_px(img, 12 + ox, 19 + frame, drop)
			_px(img, 11 + ox, 20 + frame, drop)
	else: # plant / harvest bend
		_px(img, hand.x, 19, C("#F4C79B"))
		_px(img, hand.x - 1, 20, C("#F4C79B"))
		_px(img, 9, 21, C("#7A4A21"))
		_px(img, 12, 22, C("#7A4A21"))

func _farmer_anim_sheet() -> void:
	var pal := _farmer_pal()
	var sheet := _img(256, 72)
	var dirs: Array = [
		[_farmer_down(), false],
		[_farmer_up(), false],
		[_farmer_side(false), true],
	]
	for r in 3:
		var base_map: Array = dirs[r][0]
		var side: bool = dirs[r][1]
		var base := _frame_from_map(base_map, pal)
		var frames: Array = []
		frames.append(base)
		frames.append(_shift_rows(base, 4, 18, 1))
		for v in [1, 2, 3, 2]:
			var wf := base.duplicate() as Image
			_draw_legs(wf, pal["D"], pal["d"], pal["O"], pal["o"], v, side)
			frames.append(wf)
		for tf in 3:
			var hf := base.duplicate() as Image
			_tool_overlay(hf, "hoe", tf, side)
			frames.append(hf)
		for tf in 3:
			var wf2 := base.duplicate() as Image
			_tool_overlay(wf2, "water", tf, side)
			frames.append(wf2)
		for tf in 2:
			var pf := _shift_rows(base, 4, 17, 1 + tf)
			_tool_overlay(pf, "plant", tf, side)
			frames.append(pf)
		for i in frames.size():
			var fr: Image = frames[i]
			for y in 24:
				for x in 16:
					var c := fr.get_pixel(x, y)
					if c.a > 0.0:
						_px(sheet, i * 16 + x, r * 24 + y, c)
	_save(sheet, "assets/sprites/characters/farmer_anim.png")

func _oliver_anim_sheet() -> void:
	var pal := _oliver_pal()
	var sheet := _img(128, 48)
	var down_base := _frame_from_map(_oliver_down(), pal)
	var down_frames: Array = [down_base, _shift_rows(down_base, 4, 18, 1)]
	for v in [1, 2]:
		var wf := down_base.duplicate() as Image
		_draw_legs(wf, pal["T"], pal["t"], pal["O"], C("#2E1B0E"), v, false)
		down_frames.append(wf)
	var side_base := _frame_from_map(_oliver_side(false), pal)
	var side_frames: Array = [side_base, _shift_rows(side_base, 4, 18, 1)]
	var talk1 := side_base.duplicate() as Image
	_px(talk1, 11, 9, pal["K"])
	side_frames.append(talk1)
	var talk2 := talk1.duplicate() as Image
	_px(talk2, 11, 9, pal["K"])
	_rect(talk2, 12, 12, 2, 3, pal["V"])
	_px(talk2, 12, 15, pal["S"])
	side_frames.append(talk2)
	var talk3 := side_base.duplicate() as Image
	_rect(talk3, 12, 14, 2, 2, pal["V"])
	_px(talk3, 12, 16, pal["S"])
	side_frames.append(talk3)
	for v in [1, 2]:
		var wf2 := side_base.duplicate() as Image
		_draw_legs(wf2, pal["T"], pal["t"], pal["O"], C("#2E1B0E"), v, true)
		side_frames.append(wf2)
	for i in down_frames.size():
		var fr: Image = down_frames[i]
		for y in 24:
			for x in 16:
				var c := fr.get_pixel(x, y)
				if c.a > 0.0:
					_px(sheet, i * 16 + x, y, c)
	for j in side_frames.size():
		var fr2: Image = side_frames[j]
		for y in 24:
			for x in 16:
				var c2 := fr2.get_pixel(x, y)
				if c2.a > 0.0:
					_px(sheet, j * 16 + x, 24 + y, c2)
	_save(sheet, "assets/sprites/characters/oliver_anim.png")

func _butterfly_sheet() -> void:
	var sheet := _img(32, 16)
	var ink := C("#2E1B0E")
	var orange := C("#F08A24")
	# frame 0: wings up
	_rect(sheet, 7, 5, 2, 8, ink)
	_rect(sheet, 1, 2, 6, 5, orange)
	_rect(sheet, 9, 2, 6, 5, orange)
	_rect(sheet, 2, 3, 2, 2, C("#FFC93C"))
	_rect(sheet, 11, 3, 2, 2, C("#FFC93C"))
	# frame 1: wings down
	_rect(sheet, 23, 7, 2, 8, ink)
	_rect(sheet, 17, 9, 6, 5, orange)
	_rect(sheet, 25, 9, 6, 5, orange)
	_rect(sheet, 18, 11, 2, 2, C("#FFC93C"))
	_rect(sheet, 27, 11, 2, 2, C("#FFC93C"))
	_save(sheet, "assets/sprites/environment/butterfly.png")

func _sway_of(src: Image) -> Image:
	var out := src.duplicate() as Image
	out.fill_rect(Rect2i(0, 2, 16, 9), Color(0, 0, 0, 0))
	out.blit_rect(src, Rect2i(0, 2, 15, 9), Vector2i(1, 2))
	return out

func _make_effects() -> void:
	# dirt burst: mound of soil pixels with stray specks above
	var dirt := _img(16, 16)
	_blob(dirt, 8, 13, 5, C("#8A5A33"))
	_blob(dirt, 6, 12, 3, C("#A9764A"))
	_speckle(dirt, Rect2i(2, 6, 12, 10), [C("#744A28"), C("#B0814E"), C("#5F3D22")], 22, 1101)
	for p in [Vector2i(4, 4), Vector2i(11, 3), Vector2i(8, 6), Vector2i(13, 7)]:
		_px(dirt, p.x, p.y, C("#8A5A33"))
	_save(dirt, "assets/sprites/environment/fx_dirt.png")
	# sparkle: 4-point star, white core
	var spark := _img(8, 8)
	_map(spark, [
		"...XX...",
		"...XX...",
		".X.XX.X.",
		"..XWWX..",
		"..XWWX..",
		".X.XX.X.",
		"...XX...",
		"...XX...",
	], {"X": C("#FFC93C"), "W": C("#FFFDF5")}, 0, 0)
	_save(spark, "assets/sprites/environment/fx_sparkle.png")
	# droplet: teardrop
	var drop := _img(6, 10)
	for y in 10:
		var half := 0.0
		if y == 0:
			half = 0.5
		elif y == 1:
			half = 1.0
		elif y <= 5:
			half = 1.5
		elif y <= 8:
			half = 2.0
		else:
			half = 1.0
		for x in range(int(3.0 - half), int(3.0 + half) + 1):
			_px(drop, x, y, C("#7FC4D8"))
	_px(drop, 2, 5, C("#EAF7FF"))
	_save(drop, "assets/sprites/environment/fx_droplet.png")

func _make_menu_art_v2() -> void:
	# Richer key-art backdrop (Slice 7.10), overwrites menu_backdrop.png.
	var bk := _img(640, 360)
	var sky_top := C("#5FB2DC")
	var sky_mid := C("#AEE3F5")
	var sky_low := C("#FFE3A3")
	for y in 190:
		var c: Color
		if y < 95:
			c = sky_top.lerp(sky_mid, float(y) / 95.0)
		else:
			c = sky_mid.lerp(sky_low, float(y - 95) / 95.0)
		_rect(bk, 0, y, 640, 1, c)
	for band_y in range(0, 190, 6):
		_rect(bk, 0, band_y, 640, 6, bk.get_pixel(0, band_y))
	# sun with stepped glow + short rays (top-right, clear of the title)
	for ring in [[52, C("#FFF6D8")], [44, C("#FFE9A8")], [34, C("#FFD76A")], [24, C("#FFF3B0")]]:
		_blob(bk, 486, 62, ring[0], ring[1])
	for ray in [Vector2i(-46, -20), Vector2i(-52, 6), Vector2i(-40, 30), Vector2i(30, -44), Vector2i(48, -18)]:
		_line_px(bk, Vector2i(486, 62), Vector2i(486 + ray.x, 62 + ray.y), C("#FFE9A8"))
	# distant birds (tiny dark arcs)
	for bp in [Vector2i(150, 52), Vector2i(176, 44), Vector2i(330, 66)]:
		_px(bk, bp.x - 3, bp.y, C("#3B2314"))
		_px(bk, bp.x - 2, bp.y - 1, C("#3B2314"))
		_px(bk, bp.x - 1, bp.y - 2, C("#3B2314"))
		_px(bk, bp.x, bp.y - 1, C("#3B2314"))
		_px(bk, bp.x + 1, bp.y - 2, C("#3B2314"))
		_px(bk, bp.x + 2, bp.y - 1, C("#3B2314"))
		_px(bk, bp.x + 3, bp.y, C("#3B2314"))
	# far + near hill ridges
	for x in 640:
		var far_y := int(166.0 + sin(float(x) * 0.018) * 10.0 + sin(float(x) * 0.006 + 2.0) * 7.0)
		for y in range(far_y, 360):
			_px(bk, x, y, C("#7FB069"))
		var near_y := int(194.0 + sin(float(x) * 0.011 + 1.0) * 8.0)
		for y in range(near_y, 360):
			_px(bk, x, y, C("#5CA93E"))
	# mixed tree line along the near ridge (round + pine silhouettes)
	var rng := RandomNumberGenerator.new()
	rng.seed = 777
	var tx := 14
	while tx < 640:
		var tr := rng.randi_range(11, 17)
		var ty := int(194.0 + sin(float(tx) * 0.011 + 1.0) * 8.0) - tr + 5
		if rng.randi_range(0, 2) == 0:
			for row in range(4):
				var half_w := 2 + row * 3
				_rect(bk, tx - half_w, ty + row * 4, half_w * 2, 4, C("#2E5C22"))
				_rect(bk, tx - half_w, ty + row * 4, half_w * 2, 1, C("#4E9434"))
			_rect(bk, tx - 1, ty + 16, 3, 5, C("#6E4520"))
		else:
			_blob(bk, tx, ty + 1, tr, C("#2E5C22"))
			_blob(bk, tx, ty, tr - 1, C("#3E7C2E"))
			_speckle(bk, Rect2i(tx - tr, ty - tr, tr * 2, tr), [C("#6FBF4A")], 6, tx)
		tx += rng.randi_range(38, 58)
	# meadow base + crop-row field stripes at the bottom
	_rect(bk, 0, 222, 640, 138, C("#6FBF4A"))
	var field_rows: Array = [C("#64B344"), C("#74C255"), C("#8A5A33"), C("#64B344"), C("#74C255"), C("#8A5A33")]
	for i in field_rows.size():
		var fy0 := 268 + i * 15
		_rect(bk, 0, fy0, 640, 15, field_rows[i])
		for fx in range(6, 640, 24):
			for dy in 3:
				_px(bk, fx + (i % 2) * 6, fy0 + 4 + dy * 4, C("#4E9434") if i % 3 != 2 else C("#744A28"))
				_px(bk, fx + 2 + (i % 2) * 6, fy0 + 4 + dy * 4, C("#4E9434") if i % 3 != 2 else C("#744A28"))
	_speckle(bk, Rect2i(0, 222, 640, 46), [C("#5CA93E"), C("#8FD45F")], 420, 901)
	# farmhouse (right-centre, larger): walls, roof, chimney smoke, lit windows, door
	var ink := C("#2E1B0E")
	_rect(bk, 404, 238, 128, 52, ink)
	_rect(bk, 406, 240, 124, 48, C("#B0814E"))
	for ly in range(246, 288, 8):
		_rect(bk, 406, ly, 124, 1, C("#8A5A33"))
	_rect(bk, 458, 258, 20, 32, ink)
	_rect(bk, 460, 260, 16, 30, C("#7A5230"))
	_px(bk, 472, 274, C("#FFC93C"))
	for wx in [416, 500]:
		_rect(bk, wx, 248, 18, 16, ink)
		_rect(bk, wx + 1, 249, 16, 14, C("#FFD76A"))
		_rect(bk, wx + 8, 249, 2, 14, ink)
		_rect(bk, wx + 1, 255, 16, 2, ink)
	for ry in range(11):
		var half_w := 76 - ry * 5
		_rect(bk, 468 - half_w, 202 + ry * 4, half_w * 2, 4, C("#B5543C") if ry % 2 == 0 else C("#A84B35"))
		_rect(bk, 468 - half_w, 202 + ry * 4, half_w * 2, 1, C("#D97B5F"))
	_rect(bk, 392, 244, 152, 4, ink)
	_rect(bk, 502, 192, 12, 18, C("#9AA3A8"))
	_rect(bk, 502, 192, 12, 2, C("#C9D2D8"))
	_blob(bk, 508, 184, 5, C("#E8E4DA"))
	_blob(bk, 514, 176, 6, C("#EFEBE0"))
	_blob(bk, 522, 168, 7, C("#F6F2E6"))
	# fences flanking the house + path
	for base_x in [330, 552]:
		for fx2 in range(base_x, base_x + 58, 14):
			_rect(bk, fx2, 282, 3, 20, C("#8A5A33"))
			_px(bk, fx2, 282, ink)
		_rect(bk, base_x, 288, 58, 3, C("#B0814E"))
		_rect(bk, base_x, 288, 58, 1, C("#C99B66"))
		_rect(bk, base_x, 297, 58, 3, C("#B0814E"))
		_rect(bk, base_x, 297, 58, 1, C("#C99B66"))
	# dirt path from the door widening to bottom-centre
	for y in range(290, 360):
		var t := float(y - 290) / 70.0
		var half2 := int(12.0 + t * 46.0)
		var cx2 := int(468.0 - t * 60.0)
		_rect(bk, cx2 - half2, y, half2 * 2, 1, C("#D9B77C"))
	_speckle(bk, Rect2i(360, 292, 170, 68), [C("#C7A15E"), C("#EAD39B")], 300, 902)
	# big foreground tree (left) with a rope swing
	_rect(bk, 52, 214, 14, 146, C("#6E4520"))
	_rect(bk, 52, 214, 5, 146, C("#8A5A33"))
	_rect(bk, 44, 344, 30, 16, C("#54341A"))
	for blob in [[64, 148, 58], [122, 182, 42], [20, 198, 38]]:
		_blob(bk, blob[0] + 2, blob[1] + 2, blob[2], C("#2E5C22"))
	for blob2 in [[64, 146, 54], [122, 180, 39], [20, 196, 35]]:
		_blob(bk, blob2[0], blob2[1], blob2[2], C("#3E7C2E"))
	_speckle(bk, Rect2i(2, 100, 170, 120), [C("#6FBF4A"), C("#8FD45F")], 300, 903)
	for ap in [Vector2i(38, 158), Vector2i(98, 138), Vector2i(124, 196), Vector2i(56, 212), Vector2i(144, 166), Vector2i(84, 120)]:
		_px(bk, ap.x, ap.y, C("#D94F3D"))
		_px(bk, ap.x, ap.y - 1, C("#FF8A75"))
	# swing hanging from the right branch
	_line_px(bk, Vector2i(118, 196), Vector2i(112, 248), C("#8A5A33"))
	_line_px(bk, Vector2i(134, 194), Vector2i(132, 248), C("#8A5A33"))
	_rect(bk, 106, 248, 32, 4, C("#B0814E"))
	_rect(bk, 106, 248, 32, 1, C("#C99B66"))
	# flower meadow foreground band
	for i in 90:
		var fx3 := rng.randi_range(4, 636)
		var fy3 := rng.randi_range(312, 356)
		var fc: Color = [C("#FFFFFF"), C("#FFC93C"), C("#FF9EBB")][rng.randi_range(0, 2)]
		_px(bk, fx3, fy3, fc)
		_px(bk, fx3, fy3 - 1, fc)
		_px(bk, fx3, fy3 + 1, C("#4E9434"))
	# foreground bushes framing bottom corners
	for bc in [[16, 344, 16], [624, 342, 18], [596, 352, 12]]:
		_blob(bk, bc[0], bc[1] + 2, bc[2], C("#2E5C22"))
		_blob(bk, bc[0], bc[1], bc[2] - 1, C("#3E7C2E"))
	_speckle(bk, Rect2i(0, 330, 60, 26), [C("#6FBF4A")], 20, 904)
	_speckle(bk, Rect2i(580, 328, 60, 26), [C("#6FBF4A")], 20, 905)
	_save(bk, "assets/ui/menu_backdrop.png")

func _make_menu_art_v3() -> void:
	# E.6 original title illustration (overwrites menu_backdrop.png): layered
	# golden-hour countryside vista composed AROUND the centred menu panel
	# (panel covers x170-470, y84-360): farmhouse focal point in the left
	# strip, big oak with swing in the right strip, winding path from the
	# door, rolling fields, warm sky. Painted from scratch in code; no
	# third-party assets. Drifting cloud sprites remain scene nodes above.
	var bk := _img(640, 360)
	var ink := C("#2E1B0E")
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	# Sky: three-stop gradient, banded every 4 rows for a matte pixel feel.
	var sky_top := C("#4FA8DC")
	var sky_mid := C("#8FD0EE")
	var sky_low := C("#F7DFA8")
	for y in 210:
		var c: Color
		if y < 84:
			c = sky_top.lerp(sky_mid, float(y) / 84.0)
		elif y < 168:
			c = sky_mid.lerp(sky_low, float(y - 84) / 84.0)
		else:
			c = sky_low
		_rect(bk, 0, y, 640, 4, c)
	# Sun top-right (clear of the centred title), stepped glow + short rays.
	for ring in [[48, C("#FFF3C4")], [39, C("#FFE9A8")], [29, C("#FFD76A")], [19, C("#FFF6D8")]]:
		_blob(bk, 578, 54, ring[0], ring[1])
	for ray in [Vector2i(0, -56), Vector2i(38, -36), Vector2i(52, -6), Vector2i(40, 26), Vector2i(-14, 52)]:
		_line_px(bk, Vector2i(578, 54), Vector2i(578 + ray.x, 54 + ray.y), C("#FFE9A8"))
	# Painted clouds (static layer under the drifting cloud sprites):
	# puffy clusters, shaded bellies, kept out of the central title band.
	for cl in [[92, 66, 26], [150, 78, 18], [452, 120, 16], [520, 108, 20]]:
		_rect(bk, cl[0] - cl[2], cl[1] + 4, cl[2] * 2, 7, C("#CFE8F5"))
		_blob(bk, cl[0] - cl[2] + 8, cl[1] + 2, 10, C("#FFFFFF"))
		_blob(bk, cl[0], cl[1] - 4, cl[2], C("#FFFFFF"))
		_blob(bk, cl[0] + cl[2] - 8, cl[1] + 2, 11, C("#FFFFFF"))
	# Distant birds.
	for bp in [Vector2i(150, 58), Vector2i(180, 46), Vector2i(300, 84), Vector2i(452, 68)]:
		_px(bk, bp.x - 3, bp.y, ink)
		_px(bk, bp.x - 2, bp.y - 1, ink)
		_px(bk, bp.x - 1, bp.y - 2, ink)
		_px(bk, bp.x, bp.y - 1, ink)
		_px(bk, bp.x + 1, bp.y - 2, ink)
		_px(bk, bp.x + 2, bp.y - 1, ink)
		_px(bk, bp.x + 3, bp.y, ink)
	# Far + near hill ridges.
	for x in 640:
		var far_y := int(170.0 + sin(float(x) * 0.016) * 9.0 + sin(float(x) * 0.005 + 2.0) * 8.0)
		for y in range(far_y, 360):
			_px(bk, x, y, C("#86B872"))
		var near_y := int(202.0 + sin(float(x) * 0.010 + 1.2) * 9.0)
		for y in range(near_y, 360):
			_px(bk, x, y, C("#5CA93E"))
	# Tree line on the near ridge: mixed silhouettes at authored spots.
	for spot in [[36, 0], [88, 1], [150, 0], [300, 1], [420, 0], [552, 1], [604, 0]]:
		var tx: int = spot[0]
		var base_y := int(202.0 + sin(float(tx) * 0.010 + 1.2) * 9.0)
		if int(spot[1]) == 0:
			for row in range(5):
				var half_w := 3 + row * 3
				_rect(bk, tx - half_w, base_y - 22 + row * 4, half_w * 2, 4, C("#2E5C22"))
				_rect(bk, tx - half_w, base_y - 22 + row * 4, half_w * 2, 1, C("#4E9434"))
			_rect(bk, tx - 1, base_y - 2, 3, 6, C("#6E4520"))
		else:
			_blob(bk, tx, base_y - 10, 13, C("#2E5C22"))
			_blob(bk, tx, base_y - 12, 11, C("#3E7C2E"))
			_speckle(bk, Rect2i(tx - 11, base_y - 22, 22, 12), [C("#6FBF4A")], 7, tx)
			_rect(bk, tx - 1, base_y - 2, 3, 5, C("#6E4520"))
	# Meadow base.
	_rect(bk, 0, 240, 640, 120, C("#69B447"))
	_speckle(bk, Rect2i(0, 240, 640, 50), [C("#5CA93E"), C("#8FD45F")], 380, 910)
	# Golden wheat field (right-mid) with curved top edge + row striping.
	for x in range(468, 640):
		var top_y := int(256.0 + sin(float(x - 468) * 0.05) * 5.0)
		for y in range(top_y, 322):
			_px(bk, x, y, C("#E3B341"))
	for fy in range(264, 322, 9):
		for fx in range(474, 638, 7):
			_px(bk, fx, fy, C("#C9962E"))
			_px(bk, fx + 3, fy + 4, C("#C9962E"))
	# Hay bales in the wheat field.
	for bale in [Vector2i(522, 298), Vector2i(592, 312)]:
		_blob(bk, bale.x, bale.y, 11, C("#C9962E"))
		_blob(bk, bale.x, bale.y, 9, C("#E3B341"))
		_blob(bk, bale.x - 2, bale.y - 2, 5, C("#EFC65E"))
	# Winding dirt path: house door (x~92,y292) curving toward bottom edge.
	for y in range(290, 360):
		var t := float(y - 290) / 70.0
		var cx := int(92.0 + t * 88.0 + sin(t * 5.2) * 7.0)
		var half_w := int(8.0 + t * 20.0)
		_rect(bk, cx - half_w, y, half_w * 2, 1, C("#D9B77C"))
	_speckle(bk, Rect2i(74, 292, 150, 68), [C("#C7A15E"), C("#EAD39B")], 260, 911)
	# Farmhouse focal point (left strip): stone base, timber walls, steep
	# shingled roof, lit windows with flower boxes, plank door, lantern.
	_rect(bk, 34, 276, 114, 16, C("#9AA3A8"))
	_speckle(bk, Rect2i(36, 278, 110, 12), [C("#7C868E"), C("#B9C2C8")], 60, 912)
	_rect(bk, 38, 228, 106, 48, C("#F2E3C2"))
	for bx in [38, 58, 78, 98, 118, 141]:
		_rect(bk, bx, 228, 3, 48, C("#7A5230"))
	_rect(bk, 38, 228, 106, 3, C("#7A5230"))
	_rect(bk, 38, 252, 106, 3, C("#7A5230"))
	_rect(bk, 38, 226, 106, 3, C("#8A5A33"))
	# Roof: trapezoid rows, alternating shingle shades + ridge highlight.
	for ry in range(12):
		var half_w2 := int(lerp(20.0, 62.0, float(ry) / 11.0))
		var ry_y := 182 + ry * 4
		_rect(bk, 91 - half_w2, ry_y, half_w2 * 2, 4, C("#B5543C") if ry % 2 == 0 else C("#A84B35"))
		_rect(bk, 91 - half_w2, ry_y, half_w2 * 2, 1, C("#D97B5F"))
	_rect(bk, 68, 178, 46, 4, C("#7A3B2A"))
	# Chimney + drifting smoke.
	_rect(bk, 118, 168, 12, 32, C("#9AA3A8"))
	_rect(bk, 118, 168, 12, 3, C("#C9D2D8"))
	_blob(bk, 126, 160, 5, C("#E8E4DA"))
	_blob(bk, 134, 150, 6, C("#EFEBE0"))
	_blob(bk, 144, 140, 7, C("#F6F2E6"))
	# Door with mini-gable, stone step, handle; lantern beside it.
	_rect(bk, 82, 252, 18, 40, ink)
	_rect(bk, 83, 253, 16, 39, C("#7A5230"))
	for lx in [87, 92, 97]:
		_rect(bk, lx, 253, 1, 39, C("#5C3A21"))
	_px(bk, 96, 274, C("#FFC93C"))
	_rect(bk, 76, 246, 30, 3, C("#A84B35"))
	_rect(bk, 78, 292, 26, 4, C("#9AA3A8"))
	_rect(bk, 104, 258, 3, 26, C("#54341A"))
	_rect(bk, 102, 250, 8, 10, ink)
	_rect(bk, 103, 251, 6, 8, C("#FFE9A8"))
	_px(bk, 105, 254, C("#FFC93C"))
	_px(bk, 107, 254, C("#FFC93C"))
	# Lit windows with cross frames + flower boxes.
	for wx in [48, 112]:
		_rect(bk, wx, 240, 16, 14, ink)
		_rect(bk, wx + 1, 241, 14, 12, C("#FFD76A"))
		_rect(bk, wx + 7, 241, 2, 12, ink)
		_rect(bk, wx + 1, 246, 14, 2, ink)
		_rect(bk, wx - 1, 254, 18, 4, C("#8A5A33"))
		for fdx in [wx + 1, wx + 6, wx + 11]:
			_px(bk, fdx, 253, C("#D94F3D"))
			_px(bk, fdx + 2, 252, C("#FF9EBB"))
	# Woodpile right of the house + barrel on its left.
	for ly in range(3):
		_rect(bk, 150, 278 + ly * 5, 18, 4, C("#8A5A33") if ly % 2 == 0 else C("#7A5230"))
		_px(bk, 151, 279 + ly * 5, C("#E3C98F"))
		_px(bk, 166, 279 + ly * 5, C("#E3C98F"))
	_rect(bk, 18, 268, 13, 24, C("#B0814E"))
	_rect(bk, 18, 272, 13, 2, C("#5C3A21"))
	_rect(bk, 18, 284, 13, 2, C("#5C3A21"))
	# Big foreground oak (right strip) with swing.
	_rect(bk, 556, 248, 20, 112, C("#6E4520"))
	_rect(bk, 556, 248, 7, 112, C("#8A5A33"))
	_rect(bk, 546, 344, 40, 16, C("#54341A"))
	_line_px(bk, Vector2i(566, 256), Vector2i(522, 216), C("#6E4520"))
	_line_px(bk, Vector2i(566, 256), Vector2i(522, 217), C("#6E4520"))
	_line_px(bk, Vector2i(570, 254), Vector2i(612, 222), C("#6E4520"))
	for blob in [[560, 150, 54], [505, 188, 40], [618, 182, 42], [568, 208, 38]]:
		_blob(bk, blob[0] + 3, blob[1] + 3, blob[2], C("#2E5C22"))
	for blob2 in [[560, 148, 51], [505, 186, 37], [618, 180, 39], [568, 206, 35]]:
		_blob(bk, blob2[0], blob2[1], blob2[2], C("#3E7C2E"))
	_speckle(bk, Rect2i(476, 104, 150, 90), [C("#6FBF4A"), C("#8FD45F")], 340, 913)
	for ap in [Vector2i(520, 170), Vector2i(548, 140), Vector2i(596, 166), Vector2i(530, 210), Vector2i(606, 205), Vector2i(566, 126)]:
		_px(bk, ap.x, ap.y, C("#D94F3D"))
		_px(bk, ap.x, ap.y - 1, C("#FF8A75"))
	_line_px(bk, Vector2i(522, 222), Vector2i(514, 272), C("#8A5A33"))
	_line_px(bk, Vector2i(542, 220), Vector2i(538, 272), C("#8A5A33"))
	_rect(bk, 508, 272, 36, 4, C("#B0814E"))
	_rect(bk, 508, 272, 36, 1, C("#C99B66"))
	# Foreground fence receding at bottom-right + post lantern by the path.
	for i in 5:
		var fx4 := 478 + i * 36
		var fh := 22 - i * 2
		_rect(bk, fx4, 330 - i * 3, 4, fh, C("#8A5A33"))
		_px(bk, fx4, 330 - i * 3, ink)
	_line_px(bk, Vector2i(480, 336), Vector2i(634, 322), C("#B0814E"))
	_line_px(bk, Vector2i(480, 337), Vector2i(634, 323), C("#B0814E"))
	_line_px(bk, Vector2i(480, 346), Vector2i(634, 332), C("#B0814E"))
	_line_px(bk, Vector2i(480, 347), Vector2i(634, 333), C("#B0814E"))
	_rect(bk, 196, 296, 3, 34, C("#54341A"))
	_rect(bk, 193, 288, 9, 11, ink)
	_rect(bk, 194, 289, 7, 9, C("#FFE9A8"))
	_px(bk, 196, 292, C("#FFC93C"))
	_px(bk, 199, 292, C("#FFC93C"))
	_px(bk, 197, 295, C("#FFC93C"))
	# Foreground band: darker grass, tufts, flower clusters, corner bushes.
	_rect(bk, 0, 332, 640, 28, C("#4E9434"))
	for i in 70:
		var gx := rng.randi_range(2, 636)
		var gy := rng.randi_range(334, 354)
		_px(bk, gx, gy, C("#3E7C2E"))
		_px(bk, gx - 1, gy - 2, C("#6FBF4A"))
		_px(bk, gx + 1, gy - 3, C("#6FBF4A"))
	for i in 46:
		var fx5 := rng.randi_range(4, 636)
		var fy5 := rng.randi_range(336, 356)
		var fc2: Color = [C("#FFFFFF"), C("#FFC93C"), C("#FF9EBB")][rng.randi_range(0, 2)]
		_px(bk, fx5, fy5, fc2)
		_px(bk, fx5, fy5 - 1, fc2)
		_px(bk, fx5, fy5 + 1, C("#3E7C2E"))
	for bc in [[16, 346, 16], [624, 344, 18], [592, 354, 12]]:
		_blob(bk, bc[0], bc[1] + 2, bc[2], C("#2E5C22"))
		_blob(bk, bc[0], bc[1], bc[2] - 1, C("#3E7C2E"))
	_speckle(bk, Rect2i(0, 332, 60, 26), [C("#6FBF4A")], 20, 914)
	_speckle(bk, Rect2i(580, 330, 60, 26), [C("#6FBF4A")], 20, 915)
	_save(bk, "assets/ui/menu_backdrop.png")

func _make_crafting_icons() -> void:
	# E.9.3 original output icons (16x16), drawn with rects/blobs in the
	# established icon style (dark outline, flat tones, warm palette).
	var ink := C("#2E1B0E")
	# Pumpkin pie: golden crust dome over a dish, lattice marks, cherry.
	var pie := _img(16, 16)
	_blob(pie, 8, 9, 6, C("#C97B3D"))
	_blob(pie, 8, 7, 5, C("#E08A3C"))
	_rect(pie, 2, 11, 12, 3, C("#B0814E"))
	_rect(pie, 2, 11, 12, 1, C("#8A5A33"))
	for lx in [5, 8, 11]:
		_px(pie, lx, 6, C("#B0814E"))
		_px(pie, lx, 8, C("#B0814E"))
	_px(pie, 8, 4, C("#D94F3D"))
	_save(pie, "assets/ui/icons/pumpkin_pie.png")
	# Vegetable stew: brown bowl, broth surface, veg dots, steam wisps.
	var stew := _img(16, 16)
	_rect(stew, 3, 10, 10, 4, C("#8A5A33"))
	_rect(stew, 3, 10, 10, 1, C("#6E4520"))
	_blob(stew, 8, 9, 5, C("#C97B3D"))
	_px(stew, 5, 8, C("#E08A3C"))
	_px(stew, 10, 8, C("#6FBF4A"))
	_px(stew, 8, 9, C("#F7E8C3"))
	_px(stew, 6, 3, C("#E8E4DA"))
	_px(stew, 6, 5, C("#E8E4DA"))
	_px(stew, 10, 4, C("#E8E4DA"))
	_px(stew, 10, 6, C("#E8E4DA"))
	_save(stew, "assets/ui/icons/vegetable_stew.png")
	# Preserved tomatoes: glass jar, red contents, wooden lid.
	var jar := _img(16, 16)
	_rect(jar, 4, 3, 8, 3, C("#8A5A33"))
	_rect(jar, 4, 3, 8, 1, C("#B0814E"))
	_rect(jar, 5, 6, 6, 8, C("#C94F3D"))
	_rect(jar, 5, 6, 2, 8, C("#E06A52"))
	_px(jar, 6, 7, C("#F7E8C3"))
	_rect(jar, 4, 13, 8, 1, ink)
	_save(jar, "assets/ui/icons/tomato_jar.png")
	# Fodder bundle: golden stalks tied with a brown band.
	var fod := _img(16, 16)
	for sx in [4, 6, 8, 10, 12]:
		_line_px(fod, Vector2i(sx, 15), Vector2i(sx + (sx - 8) / 2, 2), C("#E3B341") if sx % 4 == 0 else C("#C9962E"))
	_rect(fod, 4, 9, 9, 3, C("#8A5A33"))
	_rect(fod, 4, 9, 9, 1, C("#6E4520"))
	_save(fod, "assets/ui/icons/fodder_bundle.png")

func _make_tool_icons() -> void:
	# E.9.4 upgraded-tool icons (16x16): copper/steel variants of the hoe
	# and watering can silhouettes, drawn in the established flat style.
	for spec in [[&"copper_hoe", C("#B87333"), C("#8A5A33")], [&"steel_hoe", C("#C9D2D8"), C("#9AA3A8")]]:
		var im := _img(16, 16)
		var metal: Color = spec[1]
		var metal_d: Color = spec[2]
		_line_px(im, Vector2i(3, 13), Vector2i(10, 6), C("#8A5A33"))
		_line_px(im, Vector2i(4, 13), Vector2i(11, 6), C("#6E4520"))
		_rect(im, 9, 2, 6, 4, metal)
		_rect(im, 9, 2, 6, 1, metal_d)
		_rect(im, 9, 5, 6, 1, metal_d)
		_save(im, "assets/ui/icons/%s.png" % str(spec[0]))
	for spec2 in [[&"copper_can", C("#B87333"), C("#8A5A33")], [&"steel_can", C("#C9D2D8"), C("#9AA3A8")]]:
		var im2 := _img(16, 16)
		var metal2: Color = spec2[1]
		var metal_d2: Color = spec2[2]
		_rect(im2, 3, 7, 8, 7, metal2)
		_rect(im2, 3, 7, 8, 2, metal_d2)
		_rect(im2, 5, 5, 4, 2, metal_d2)
		_line_px(im2, Vector2i(11, 9), Vector2i(15, 5), metal2)
		_line_px(im2, Vector2i(11, 10), Vector2i(15, 6), metal_d2)
		_px(im2, 6, 4, metal2)
		_px(im2, 8, 3, metal2)
		_px(im2, 14, 8, C("#5FB2DC"))
		_px(im2, 13, 11, C("#5FB2DC"))
		_save(im2, "assets/ui/icons/%s.png" % str(spec2[0]))

func _make_farming_icons() -> void:
	# E.F4 original icons (16x16): fertilizer bag, saplings, fruits, and
	# the transparent fruit-ready overlay drawn over mature tree sprites.
	var ink := C("#2E1B0E")
	# Fertilizer bag: brown sack, tied top, green leaf mark.
	var fert := _img(16, 16)
	_rect(fert, 4, 3, 8, 3, C("#8A5A33"))
	_rect(fert, 3, 6, 10, 8, C("#6E4520"))
	_rect(fert, 3, 6, 10, 1, C("#54341A"))
	_rect(fert, 3, 13, 10, 1, C("#54341A"))
	_px(fert, 7, 4, C("#6FBF4A"))
	_px(fert, 8, 3, C("#6FBF4A"))
	_px(fert, 9, 4, C("#4E9434"))
	_save(fert, "assets/ui/icons/fertilizer.png")
	# Saplings: stem + two leaves over a soil mound; fruit dot by type.
	for spec in [[&"apple_sapling", C("#D94F3D")], [&"orange_sapling", C("#F08A24")]]:
		var sap := _img(16, 16)
		_rect(sap, 3, 13, 10, 2, C("#8A5A33"))
		_rect(sap, 7, 7, 2, 6, C("#6E4520"))
		_blob(sap, 5, 6, 3, C("#4E9434"))
		_blob(sap, 11, 5, 3, C("#6FBF4A"))
		_px(sap, 11, 7, spec[1])
		_px(sap, 5, 8, spec[1])
		_save(sap, "assets/ui/icons/%s.png" % str(spec[0]))
	# Fruits: round body, highlight, leaf + stem.
	for spec2 in [[&"apple", C("#D94F3D"), C("#FF8A75")], [&"orange", C("#F08A24"), C("#FFB35C")]]:
		var fr := _img(16, 16)
		_blob(fr, 8, 10, 5, spec2[1])
		_blob(fr, 6, 8, 2, spec2[2])
		_rect(fr, 7, 3, 2, 3, C("#6E4520"))
		_blob(fr, 10, 4, 2, C("#4E9434"))
		_save(fr, "assets/ui/icons/%s.png" % str(spec2[0]))
	# Fruit-ready overlay (transparent; red/orange dots over canopy area).
	var overlay := _img(16, 16)
	overlay.fill(Color(0, 0, 0, 0))
	for dp in [Vector2i(3, 3), Vector2i(8, 2), Vector2i(12, 4), Vector2i(5, 7), Vector2i(10, 8), Vector2i(7, 11)]:
		_px(overlay, dp.x, dp.y, C("#D94F3D"))
		_px(overlay, dp.x, dp.y - 1, C("#FF8A75"))
	_save(overlay, "assets/ui/icons/fruit_overlay.png")
	# Egg: warm white oval with soft shading + highlight.
	var egg := _img(16, 16)
	_blob(egg, 8, 8, 4, C("#F5EEDC"))
	_px(egg, 8, 4, C("#F5EEDC"))
	_px(egg, 7, 6, C("#FFFFFF"))
	_px(egg, 6, 8, C("#FFFFFF"))
	_px(egg, 10, 11, C("#E3D7BC"))
	_save(egg, "assets/ui/icons/egg.png")
	# Omelette: grey plate, golden folded egg, tomato flecks.
	var om := _img(16, 16)
	_rect(om, 1, 9, 14, 3, C("#B9BDC4"))
	_rect(om, 2, 11, 12, 1, C("#8E949D"))
	_blob(om, 8, 8, 4, C("#F2C14E"))
	_blob(om, 7, 7, 2, C("#F7D774"))
	_px(om, 10, 9, C("#D94F3D"))
	_px(om, 6, 10, C("#D94F3D"))
	_save(om, "assets/ui/icons/omelette.png")
	# Heart (pet feedback FX, transparent background).
	var heart := _img(16, 16)
	heart.fill(Color(0, 0, 0, 0))
	for hp in [Vector2i(4, 4), Vector2i(5, 3), Vector2i(9, 3), Vector2i(10, 4), Vector2i(4, 5), Vector2i(10, 5), Vector2i(5, 6), Vector2i(9, 6), Vector2i(6, 8), Vector2i(8, 8), Vector2i(7, 9), Vector2i(7, 7)]:
		_px(heart, hp.x, hp.y, C("#E8556B"))
	_px(heart, 5, 4, C("#FFB3C0"))
	_save(heart, "assets/ui/icons/heart.png")
	# F6 weather particles: rain streak + soft snowflake (transparent).
	var rain := _img(4, 12)
	rain.fill(Color(0, 0, 0, 0))
	for ry in range(1, 11):
		_px(rain, 1, ry, Color(0.75, 0.85, 1.0, 0.85))
	_save(rain, "assets/ui/rain_drop.png")
	var snow := _img(8, 8)
	snow.fill(Color(0, 0, 0, 0))
	_blob(snow, 4, 4, 2, Color(1, 1, 1, 0.9))
	_save(snow, "assets/ui/snow_flake.png")

func _init() -> void:
	_save(_panel_texture(false), "assets/ui/panels/panel.png")
	_save(_panel_texture(true), "assets/ui/panels/dialogue_panel.png")
	_save(_button_texture("normal"), "assets/ui/buttons/button_normal.png")
	_save(_button_texture("hover"), "assets/ui/buttons/button_hover.png")
	_save(_button_texture("pressed"), "assets/ui/buttons/button_pressed.png")
	_save(_button_texture("disabled"), "assets/ui/buttons/button_disabled.png")
	_save(_slot_texture(false), "assets/ui/slots/slot.png")
	_save(_slot_texture(true), "assets/ui/slots/slot_selected.png")
	_make_icons()
	_make_characters()
	_make_env()
	_make_menu_art()
	_make_menu_art_v2()
	_make_menu_art_v3()
	_make_crafting_icons()
	_make_tool_icons()
	_make_farming_icons()
	_make_daypart_icons()
	_make_farm_tiles()
	_farmer_anim_sheet()
	_oliver_anim_sheet()
	_butterfly_sheet()
	_make_effects()
	print("ART-GENERATION-DONE")
	quit()
