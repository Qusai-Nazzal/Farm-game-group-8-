extends Node2D
## Slice 7.2 isolated art proof (dev showcase, not part of gameplay flow).
## Builds a representative farm vignette + themed UI from the foundation
## assets produced by tools/generate_foundation_art.gd, at the game's
## native 640x360 so screenshots show true pixel density.

const TILE_GRASS_A := 0
const TILE_GRASS_B := 1
const TILE_FLOWERS := 2
const TILE_PATH := 3
const TILE_SOIL_DRY := 4
const TILE_SOIL_WET := 5
const TILE_FENCE := 6
const TILE_BUSH := 7
const TILE_STONES := 8
const TILE_SPROUT := 9
const TILE_TOMATO := 10
const TILE_WALL := 11
const TILE_ROOF := 12
const TILE_DOOR := 13
const TILE_BUSH_FRUIT := 14

var _farmer: Sprite2D
var _oliver: Sprite2D
var _ground: Node2D
var _t := 0.0

func _atlas(path: String, rect: Rect2) -> AtlasTexture:
	var tex := AtlasTexture.new()
	tex.atlas = load(path) as Texture2D
	tex.region = rect
	return tex

func _tile_tex(index: int) -> AtlasTexture:
	return _atlas("res://assets/sprites/environment/proof_tiles.png", Rect2((index % 8) * 16, (index / 8) * 16, 16, 16))

func _sprite(tex: Texture2D, pos: Vector2, parent: Node = null) -> Sprite2D:
	var s := Sprite2D.new()
	s.texture = tex
	s.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	s.position = pos
	s.centered = true
	(parent if parent != null else self).add_child(s)
	return s

func _tile_at(tx: int, ty: int, index: int) -> void:
	_sprite(_tile_tex(index), Vector2(tx * 16 + 8, ty * 16 + 8), _ground)

func _build_world() -> void:
	_ground = Node2D.new()
	_ground.z_index = -10
	add_child(_ground)
	for ty in 23:
		for tx in 40:
			var h := absi(hash(Vector2i(tx, ty))) % 10
			var idx := TILE_GRASS_A
			if h >= 9:
				idx = TILE_FLOWERS
			elif h >= 7:
				idx = TILE_GRASS_B
			_tile_at(tx, ty, idx)
	# dirt path: vertical spine + horizontal branch
	for ty in 23:
		_tile_at(19, ty, TILE_PATH)
		_tile_at(20, ty, TILE_PATH)
	for tx in range(8, 31):
		_tile_at(tx, 15, TILE_PATH)
	# soil beds with crops
	for tx in range(25, 32):
		for ty in range(5, 9):
			_tile_at(tx, ty, TILE_SOIL_DRY)
		_tile_at(tx, 9, TILE_SOIL_WET)
	for tx in range(25, 32):
		_tile_at(tx, 5, TILE_SPROUT)
		_tile_at(tx, 7, TILE_TOMATO)
	# fences framing path and beds
	for ty in range(3, 15):
		_tile_at(18, ty, TILE_FENCE)
	for ty in range(16, 21):
		_tile_at(21, ty, TILE_FENCE)
	for tx in range(24, 32):
		_tile_at(tx, 4, TILE_FENCE)
	# house: roof row, plank walls, door
	for tx in range(33, 39):
		_tile_at(tx, 2, TILE_ROOF)
		for ty in range(3, 6):
			_tile_at(tx, ty, TILE_WALL)
	_tile_at(35, 5, TILE_DOOR)
	# scattered dressing
	_tile_at(3, 3, TILE_BUSH)
	_tile_at(36, 12, TILE_BUSH)
	_tile_at(30, 13, TILE_BUSH_FRUIT)
	_tile_at(4, 10, TILE_STONES)
	_tile_at(30, 17, TILE_STONES)
	_tile_at(12, 5, TILE_STONES)
	# trees (anchor: trunk base at tile bottom)
	var tree_tex: Texture2D = load("res://assets/sprites/environment/tree.png") as Texture2D
	var t1 := _sprite(tree_tex, Vector2(2 * 16 + 8, 8 * 16 + 8))
	t1.position.y -= 16
	var t2 := _sprite(tree_tex, Vector2(35 * 16 + 8, 19 * 16 + 8))
	t2.position.y -= 16
	# characters
	_farmer = _sprite(_atlas("res://assets/sprites/characters/farmer_sheet.png", Rect2(0, 0, 16, 24)), Vector2(19 * 16 + 8, 12 * 16 + 8))
	_farmer.position.y -= 4
	_oliver = _sprite(_atlas("res://assets/sprites/characters/oliver_sheet.png", Rect2(0, 0, 16, 24)), Vector2(27 * 16 + 8, 12 * 16 + 8))
	_oliver.position.y -= 4

func _panel_at(parent: Control, pos: Vector2, size: Vector2) -> PanelContainer:
	var p := PanelContainer.new()
	p.position = pos
	p.custom_minimum_size = size
	p.size = size
	parent.add_child(p)
	return p

func _label(parent: Control, text: String, variation: StringName = &"") -> Label:
	var l := Label.new()
	if variation != &"":
		l.theme_type_variation = variation
	l.text = text
	parent.add_child(l)
	return l

func _icon_rect(parent: Control, path: String, px: int) -> TextureRect:
	var tr := TextureRect.new()
	tr.texture = load(path) as Texture2D
	tr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.custom_minimum_size = Vector2(px, px)
	tr.size = Vector2(px, px)
	parent.add_child(tr)
	return tr

func _build_ui() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 5
	add_child(layer)
	var ui := Control.new()
	ui.set_anchors_preset(Control.PRESET_FULL_RECT)
	ui.theme = load("res://resources/themes/GameTheme.tres") as Theme
	layer.add_child(ui)
	# title card (top-left)
	var title := _panel_at(ui, Vector2(8, 8), Vector2(232, 64))
	var tv := VBoxContainer.new()
	title.add_child(tv)
	_label(tv, "Golden-Hour Storybook", &"Heading")
	_label(tv, "Foundation proof - Slice 7.2")
	# money pill (top-right)
	var money := _panel_at(ui, Vector2(640 - 8 - 112, 8), Vector2(112, 36))
	var mh := HBoxContainer.new()
	money.add_child(mh)
	_icon_rect(mh, "res://assets/ui/icons/coin.png", 16)
	_label(mh, "100 g")
	# buttons + slots card (bottom-left)
	var card := _panel_at(ui, Vector2(8, 360 - 8 - 104), Vector2(252, 104))
	var cv := VBoxContainer.new()
	card.add_child(cv)
	_label(cv, "Buttons and slots")
	var bh := HBoxContainer.new()
	cv.add_child(bh)
	var b1 := Button.new()
	b1.text = "Confirm"
	bh.add_child(b1)
	var b2 := Button.new()
	b2.text = "Disabled"
	b2.disabled = true
	bh.add_child(b2)
	var sh := HBoxContainer.new()
	cv.add_child(sh)
	var icons: Array = [
		"res://assets/ui/icons/hoe.png",
		"res://assets/ui/icons/watering_can.png",
		"res://assets/ui/icons/seed_bag.png",
		"res://assets/ui/icons/carrot.png",
	]
	for i in icons.size():
		var slot := PanelContainer.new()
		slot.theme_type_variation = &"InventorySlotSelected" if i == 0 else &"InventorySlot"
		slot.custom_minimum_size = Vector2(40, 40)
		sh.add_child(slot)
		var center := CenterContainer.new()
		slot.add_child(center)
		_icon_rect(center, icons[i], 24)
	# dialogue card (bottom-right)
	var dlg := PanelContainer.new()
	dlg.position = Vector2(640 - 8 - 272, 360 - 8 - 104)
	dlg.custom_minimum_size = Vector2(272, 104)
	dlg.size = Vector2(272, 104)
	var sb := StyleBoxTexture.new()
	sb.texture = load("res://assets/ui/panels/dialogue_panel.png") as Texture2D
	sb.texture_margin_left = 10.0
	sb.texture_margin_top = 10.0
	sb.texture_margin_right = 10.0
	sb.texture_margin_bottom = 10.0
	sb.content_margin_left = 6.0
	sb.content_margin_top = 6.0
	sb.content_margin_right = 6.0
	sb.content_margin_bottom = 6.0
	dlg.add_theme_stylebox_override("panel", sb)
	ui.add_child(dlg)
	var dh := HBoxContainer.new()
	dlg.add_child(dh)
	var portrait := TextureRect.new()
	portrait.texture = _atlas("res://assets/sprites/characters/oliver_sheet.png", Rect2(0, 0, 16, 16))
	portrait.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait.custom_minimum_size = Vector2(40, 40)
	dh.add_child(portrait)
	var dv := VBoxContainer.new()
	dh.add_child(dv)
	_label(dv, "Farmer Oliver", &"Heading")
	var rt := RichTextLabel.new()
	rt.bbcode_enabled = true
	rt.fit_content = true
	rt.scroll_active = false
	rt.text = "[color=#8A5A33]Oliver:[/color] Well hello there, friend! Fine weather for growing, eh?"
	dv.add_child(rt)

func _ready() -> void:
	_build_world()
	_build_ui()

func _process(delta: float) -> void:
	_t += delta
	var bob := int(sin(_t * 6.0))
	if _farmer != null:
		_farmer.offset.y = float(bob)
	if _oliver != null:
		_oliver.offset.y = float(-bob)
