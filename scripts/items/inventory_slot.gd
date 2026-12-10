class_name InventorySlot
extends PanelContainer

signal slot_clicked(slot_index: int)

@export var slot_index: int = -1
@export var clickable: bool = false

var _item_id: StringName = &""

@onready var _icon: TextureRect = %Icon
@onready var _fallback_label: Label = %FallbackLabel
@onready var _quantity_label: Label = %QuantityLabel
@onready var _key_label: Label = %KeyLabel

func _ready() -> void:
	if custom_minimum_size == Vector2.ZERO:
		custom_minimum_size = Vector2(32, 32)
	_apply_mouse_filters()
	set_selected(false)

func set_empty(key_text: String = "", selected: bool = false) -> void:
	_item_id = &""
	tooltip_text = ""
	if _icon != null:
		_icon.texture = null
		_icon.visible = false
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

	_item_id = definition.id
	tooltip_text = definition.display_name
	if definition.icon != null:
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
