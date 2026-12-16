class_name InventorySlot
extends PanelContainer

signal slot_clicked(slot_index: int)

@export var slot_index: int = -1
@export var clickable: bool = false

var _item_id: StringName = &""
var _last_quantity: int = -1
var _was_selected: bool = false
var _ready_done: bool = false
var _pop_tween: Tween
var _icon_overrides: Dictionary = {}

const ICON_PATHS: Dictionary = {
	&"hoe": "res://assets/ui/icons/hoe.png",
	&"watering_can": "res://assets/ui/icons/watering_can.png",
	&"seed_bag": "res://assets/ui/icons/seed_bag.png",
	&"pumpkin": "res://assets/ui/icons/pumpkin.png",
	&"cabbage": "res://assets/ui/icons/cabbage.png",
	&"wheat": "res://assets/ui/icons/wheat.png",
	&"carrot": "res://assets/ui/icons/carrot.png",
	&"turnip": "res://assets/ui/icons/turnip.png",
	&"tomato": "res://assets/ui/icons/tomato.png",
	&"pumpkin_pie": "res://assets/ui/icons/pumpkin_pie.png",
	&"vegetable_stew": "res://assets/ui/icons/vegetable_stew.png",
	&"tomato_jar": "res://assets/ui/icons/tomato_jar.png",
	&"fodder_bundle": "res://assets/ui/icons/fodder_bundle.png",
	&"copper_hoe": "res://assets/ui/icons/copper_hoe.png",
	&"steel_hoe": "res://assets/ui/icons/steel_hoe.png",
	&"copper_watering_can": "res://assets/ui/icons/copper_can.png",
	&"steel_watering_can": "res://assets/ui/icons/steel_can.png",
}

@onready var _icon: TextureRect = %Icon
@onready var _seed_crop: TextureRect = $Art/SeedCrop
@onready var _fallback_label: Label = %FallbackLabel
@onready var _quantity_label: Label = %QuantityLabel
@onready var _key_label: Label = %KeyLabel

func _ready() -> void:
	if custom_minimum_size == Vector2.ZERO:
		custom_minimum_size = Vector2(32, 32)
	# Quantity/key numerals must stay readable over item art.
	for lbl in [_quantity_label, _key_label]:
		if lbl != null:
			lbl.add_theme_color_override("font_outline_color", Color(0.12, 0.08, 0.04, 0.9))
			lbl.add_theme_constant_override("outline_size", 3)
			lbl.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.45))
			lbl.add_theme_constant_override("shadow_offset_x", 1)
			lbl.add_theme_constant_override("shadow_offset_y", 1)
	for item_key in ICON_PATHS.keys():
		_icon_overrides[item_key] = load(ICON_PATHS[item_key]) as Texture2D
	_apply_mouse_filters()
	set_selected(false)
	_ready_done = true

func set_empty(key_text: String = "", selected: bool = false) -> void:
	_seed_crop.hide()
	_item_id = &""
	_last_quantity = -1
	tooltip_text = ""
	if _icon != null:
		_icon.texture = null
		_icon.visible = false
		_icon.modulate = Color.WHITE
	if _fallback_label != null:
		_fallback_label.text = ""
		_fallback_label.visible = false
	if _quantity_label != null:
		_quantity_label.text = ""
		_quantity_label.visible = false
	if _key_label != null:
		_key_label.text = key_text
		_key_label.visible = key_text != ""
	set_selected(selected)

func set_item(definition: ItemDefinition, quantity: int, selected: bool = false, key_text: String = "") -> void:
	if definition == null or quantity <= 0:
		set_empty(key_text, selected)
		return

	var previous_id := _item_id
	var previous_quantity := _last_quantity
	_item_id = definition.id
	_last_quantity = quantity
	tooltip_text = definition.display_name
	var override_tex: Texture2D = _icon_overrides.get(definition.id, null)
	_seed_crop.hide()
	if str(definition.id).ends_with("_seed"):
		var crop := StringName(str(definition.id).trim_suffix("_seed"))
		_seed_crop.texture = _icon_overrides.get(crop)
		if _seed_crop.texture:
			_seed_crop.show()
			override_tex = _icon_overrides[&"seed_bag"]
	if override_tex != null:
		_icon.texture = override_tex
		_icon.visible = true
		_fallback_label.visible = false
		_fallback_label.text = ""
	elif definition.icon != null:
		_icon.texture = definition.icon
		_icon.visible = true
		_fallback_label.visible = false
		_fallback_label.text = ""
	else:
		_icon.texture = null
		_icon.visible = false
		_fallback_label.text = definition.display_name
		_fallback_label.visible = true

	_quantity_label.text = str(quantity) if quantity > 1 else ""
	_quantity_label.visible = quantity > 1
	_key_label.text = key_text
	_key_label.visible = key_text != ""
	# Quality tint on the icon only (slot modulate stays free for menu highlights).
	if _icon != null:
		if str(definition.id).ends_with("_silver"):
			_icon.modulate = Color(1.12, 1.15, 1.25)
		elif str(definition.id).ends_with("_gold"):
			_icon.modulate = Color(1.25, 1.08, 0.72)
		else:
			_icon.modulate = Color.WHITE
	if _ready_done and previous_quantity > 0 and (quantity != previous_quantity or definition.id != previous_id):
		_pop_slot(0.12)
	set_selected(selected)

func set_slot(snapshot: Dictionary, definition: ItemDefinition, selected: bool = false, key_text: String = "") -> void:
	var item_id := StringName(snapshot.get("item_id", &""))
	var quantity := int(snapshot.get("quantity", 0))
	if item_id == &"" or quantity <= 0 or definition == null:
		set_empty(key_text, selected)
		return
	set_item(definition, quantity, selected, key_text)

func set_selected(selected: bool) -> void:
	theme_type_variation = &"InventorySlotSelected" if selected else &"InventorySlot"
	if selected and not _was_selected and _ready_done:
		_pop_slot(0.18)
	_was_selected = selected

func _pop_slot(magnitude: float) -> void:
	if size.x <= 0.0 or size.y <= 0.0:
		return
	pivot_offset = size / 2.0
	if _pop_tween != null and _pop_tween.is_valid():
		_pop_tween.kill()
	scale = Vector2.ONE * (1.0 + magnitude)
	_pop_tween = create_tween()
	_pop_tween.tween_property(self, "scale", Vector2.ONE, 0.16).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)

func get_item_id() -> StringName:
	return _item_id

func _gui_input(event: InputEvent) -> void:
	if not clickable:
		return
	if event is InputEventMouseButton:
		var mouse_event := event as InputEventMouseButton
		if mouse_event.pressed and mouse_event.button_index == MOUSE_BUTTON_LEFT and slot_index >= 0:
			slot_clicked.emit(slot_index)
			accept_event()

func _apply_mouse_filters() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP if clickable else Control.MOUSE_FILTER_IGNORE
	_ignore_mouse_recursive(self)

func _ignore_mouse_recursive(node: Node) -> void:
	for child in node.get_children():
		if child is Control:
			(child as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
		_ignore_mouse_recursive(child)
