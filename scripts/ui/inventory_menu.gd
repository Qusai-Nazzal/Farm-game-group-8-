extends CanvasLayer

signal inventory_opened
signal inventory_closed

@export var inventory_path: NodePath = NodePath("../Farm/Player/PlayerInventory")
@export var player_path: NodePath = NodePath("../Farm/Player")
@export var open_action: StringName = &"open_inventory"
@export var close_action: StringName = &"pause_game"
@export var day_summary_path: NodePath = NodePath("../DaySummary")
@export var pause_menu_path: NodePath = NodePath("../PauseMenu")
@export var dialogue_panel_path: NodePath = NodePath("../Farm/OliverService/DialoguePanel")

var _slots: Array[Node] = []
var _bound_inventory: Node
## Slot picked up by the first click of a click-click move, -1 when idle.
var _pending_move_from := -1

## Keyboard focus frame over the slot grid (presentation-only state:
## never sent over the network, selection itself stays authoritative).
## Highlight priority per slot: pending-move (warm) > focus (cool) >
## selected-slot theme beneath both.
const FOCUS_MODULATE := Color(0.8, 1.45, 1.6)
const PENDING_MODULATE := Color(1.35, 1.22, 0.8)
var _focus_index := 0

@onready var _slot_grid: GridContainer = %SlotGrid
@onready var _selected_item_label: Label = %SelectedItemLabel
const FILTER_NAMES: Array[String] = ["All", "Tools", "Seeds", "Crops", "Food", "Materials"]
var _filter_index: int = 0

@onready var _detail_panel: VBoxContainer = %DetailPanel
@onready var _detail_meta_label: Label = %DetailMetaLabel
@onready var _detail_desc_label: Label = %DetailDescLabel
@onready var _empty_label: Label = %EmptyLabel
@onready var _panel: PanelContainer = $Root/Panel

var _open_tween: Tween

func _ready() -> void:
	visible = false
	_find_slots()
	_connect_inventory_signals()
	refresh_inventory()

func open_panel() -> void:
	if visible or _is_day_summary_open() or _is_pause_open() or _is_dialogue_open():
		return
	if GameManager.current_mode == GameManager.GameMode.COOP_CLIENT and not GameManager.session_ready:
		return
	_connect_inventory_signals()
	_pending_move_from = -1
	# Keyboard focus starts on the authoritative selection each open.
	var focus_inventory := _get_inventory()
	var focus_count := maxi(1, _slots.size())
	if focus_inventory != null:
		focus_count = maxi(1, int(focus_inventory.get("slot_count")))
		if focus_inventory.has_method("get_selected_slot_index"):
			_focus_index = int(focus_inventory.call("get_selected_slot_index"))
	_focus_index = clampi(_focus_index, 0, focus_count - 1)
	visible = true
	refresh_inventory()
	if _panel != null:
		_panel.modulate.a = 0.0
		if _open_tween != null and _open_tween.is_valid():
			_open_tween.kill()
		_open_tween = create_tween()
		_open_tween.tween_property(_panel, "modulate:a", 1.0, 0.14)
	_set_player_input_enabled(false)
	inventory_opened.emit()

func close_panel(restore_player_input: bool = true) -> void:
	if not visible:
		return
	_pending_move_from = -1
	visible = false
	if restore_player_input:
		_set_player_input_enabled(true)
	inventory_closed.emit()

func toggle_panel() -> void:
	if visible:
		close_panel()
	else:
		open_panel()

func is_open() -> bool:
	return visible

func refresh_inventory() -> void:
	if _slots.is_empty():
		_find_slots()
	var inventory := _get_inventory()
	var snapshot: Array = []
	var selected_index := -1
	var database = null
	if inventory != null:
		if inventory.has_method("get_slots_snapshot"):
			snapshot = inventory.call("get_slots_snapshot")
		if inventory.has_method("get_selected_slot_index"):
			selected_index = int(inventory.call("get_selected_slot_index"))
		database = inventory.get("database")

	var inventory_is_empty := true
	var defs: Array = []
	for index in _slots.size():
		var slot_snapshot: Dictionary = {"item_id": &"", "quantity": 0}
		if index < snapshot.size() and snapshot[index] is Dictionary:
			slot_snapshot = snapshot[index]
		var item_id := StringName(slot_snapshot.get("item_id", &""))
		var quantity := int(slot_snapshot.get("quantity", 0))
		if item_id != &"" and quantity > 0:
			inventory_is_empty = false
		var definition = null
		if database != null and database.has_method("get_item"):
			definition = database.call("get_item", item_id)
		defs.append(definition)
		var key_text := str(index + 1) if index < 4 else ""
		_slots[index].call("set_slot", slot_snapshot, definition, index == selected_index, key_text)

	# Pending click-click source stays highlighted until the move lands
	# or is cancelled; the keyboard focus frame is a distinct cool tint.
	# Pending wins over focus when both sit on the same slot.
	for index in _slots.size():
		var slot_control := _slots[index] as Control
		if index == _pending_move_from:
			slot_control.modulate = PENDING_MODULATE
		elif visible and index == _focus_index:
			slot_control.modulate = FOCUS_MODULATE
		elif _filter_mismatch(defs[index] if index < defs.size() else null):
			slot_control.modulate = Color(0.35, 0.35, 0.35, 0.6)
		else:
			slot_control.modulate = Color.WHITE

	if _empty_label != null:
		_empty_label.visible = inventory_is_empty and inventory != null
	# The detail panel describes the focused slot while the menu is open
	# (keyboard navigation accuracy); when closed it tracks selection.
	var display_index := _focus_index if visible else selected_index
	_update_footer(inventory, snapshot, display_index, inventory_is_empty)

func _update_footer(inventory: Node, snapshot: Array, selected_index: int, inventory_is_empty: bool) -> void:
	if _selected_item_label == null:
		return
	var has_item := false
	var definition = null
	var quantity := 0
	if inventory != null and not inventory_is_empty and selected_index >= 0 and selected_index < snapshot.size():
		var selected_snapshot: Dictionary = snapshot[selected_index]
		quantity = int(selected_snapshot.get("quantity", 0))
		if quantity > 0:
			has_item = true
			var database = inventory.get("database")
			if database != null and database.has_method("get_item"):
				definition = database.call("get_item", StringName(selected_snapshot.get("item_id", &"")))
	if _detail_panel != null:
		_detail_panel.visible = has_item
	if not has_item:
		_selected_item_label.text = "None" if inventory != null else "No inventory"
		if inventory_is_empty and inventory != null:
			_selected_item_label.text = "No items"
		if _filter_index > 0:
			_selected_item_label.text += " · Filter: " + FILTER_NAMES[_filter_index]
		if _detail_meta_label != null:
			_detail_meta_label.text = ""
		if _detail_desc_label != null:
			_detail_desc_label.text = ""
		return
	var display_text := str(snapshot[selected_index].get("item_id", ""))
	if definition != null:
		display_text = str(definition.display_name)
	_selected_item_label.text = display_text
	if _detail_meta_label != null:
		var meta := _category_text(definition) if definition != null else "Item"
		if definition != null and definition.tier > 0:
			meta += " · Tier %d" % definition.tier
		meta += " · ×%d" % quantity
		if definition != null and definition.energy_restore > 0:
			meta += " · +%d Energy" % definition.energy_restore
		_detail_meta_label.text = meta
	if _detail_desc_label != null:
		var desc := str(definition.description) if definition != null else ""
		if definition != null and definition.energy_restore > 0:
			desc += "\nClick to eat (+%d energy)" % definition.energy_restore
		_detail_desc_label.text = desc

func _category_text(definition) -> String:
	if definition == null:
		return "Item"
	match definition.category:
		ItemDefinition.Category.SEED:
			return "Seed"
		ItemDefinition.Category.CROP:
			return "Crop"
		ItemDefinition.Category.TOOL:
			return "Tool"
		ItemDefinition.Category.MATERIAL:
			return "Material"
		_:
			return "Item"

func _unhandled_input(event: InputEvent) -> void:
	if visible:
		if event.is_action_pressed(open_action) or event.is_action_pressed(close_action):
			close_panel()
			get_viewport().set_input_as_handled()
			return
		for hotbar_index in 4:
			var action := StringName("select_hotbar_%d" % (hotbar_index + 1))
			if event.is_action_pressed(action):
				_request_selection(hotbar_index)
				_focus_index = hotbar_index
				refresh_inventory()
				get_viewport().set_input_as_handled()
				return
		if event.is_action_pressed(&"sort_inventory"):
			_request_sort()
			get_viewport().set_input_as_handled()
			return
		if event.is_action_pressed(&"split_stack"):
			_request_split_half(_focus_index)
			get_viewport().set_input_as_handled()
			return
		if event.is_action_pressed(&"cycle_inventory_filter"):
			_filter_index = (_filter_index + 1) % FILTER_NAMES.size()
			refresh_inventory()
			get_viewport().set_input_as_handled()
			return
		if event is InputEventMouseButton and event.pressed and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_RIGHT:
			var right_index := _slot_index_at_mouse((event as InputEventMouseButton).position)
			if right_index >= 0:
				_focus_index = right_index
				_request_split_half(right_index)
				refresh_inventory()
				get_viewport().set_input_as_handled()
				return
		if event.is_action_pressed(&"ui_left"):
			_move_focus(-1, 0)
			get_viewport().set_input_as_handled()
			return
		if event.is_action_pressed(&"ui_right"):
			_move_focus(1, 0)
			get_viewport().set_input_as_handled()
			return
		if event.is_action_pressed(&"ui_up"):
			_move_focus(0, -1)
			get_viewport().set_input_as_handled()
			return
		if event.is_action_pressed(&"ui_down"):
			_move_focus(0, 1)
			get_viewport().set_input_as_handled()
			return
		if event.is_action_pressed(&"ui_accept"):
			_activate_slot(_focus_index)
			get_viewport().set_input_as_handled()
			return
	else:
		if event.is_action_pressed(open_action):
			open_panel()
			get_viewport().set_input_as_handled()

func _on_slot_clicked(slot_index: int) -> void:
	if slot_index < 0:
		return
	var inventory := _get_inventory()
	if inventory != null and slot_index >= int(inventory.get("slot_count")):
		return
	_activate_slot(slot_index)

## Shared click-click activation used by mouse clicks and keyboard
## ui_accept: first activation picks up + selects, second on the source
## cancels, second on a target moves/swaps/merges and selects the target.
func _activate_slot(slot_index: int) -> void:
	_focus_index = slot_index
	var inventory := _get_inventory()
	if _pending_move_from == slot_index:
		# Second click on the picked-up slot cancels the pending move.
		_pending_move_from = -1
		refresh_inventory()
		return
	if _pending_move_from >= 0:
		# Second click on a target: move/swap/merge, then select the target
		# so the relocated stack is immediately usable.
		var from_index := _pending_move_from
		_pending_move_from = -1
		_request_move(from_index, slot_index)
		_request_selection(slot_index)
		refresh_inventory()
		return
	# First click: pick up a populated stack (and select it, preserving
	# the pre-8.3 click-to-select behavior); empty slots only select.
	_pending_move_from = slot_index if _slot_is_populated(inventory, slot_index) else -1
	_request_selection(slot_index)
	refresh_inventory()

## Directional focus movement clamped to the grid: no wraparound at any
## boundary, and the frame can never land outside the slot count.
func _move_focus(delta_col: int, delta_row: int) -> void:
	var total: int = _slots.size()
	if total <= 0:
		return
	var cols := 4
	if _slot_grid != null and _slot_grid.columns > 0:
		cols = _slot_grid.columns
	var row := _focus_index / cols
	var col := _focus_index % cols
	var max_row := (total - 1) / cols
	var new_col := clampi(col + delta_col, 0, cols - 1)
	var new_row := clampi(row + delta_row, 0, max_row)
	_focus_index = mini(new_row * cols + new_col, total - 1)
	refresh_inventory()

func _slot_is_populated(inventory: Node, slot_index: int) -> bool:
	if inventory == null or not inventory.has_method("get_slot"):
		return false
	var slot: Dictionary = inventory.call("get_slot", slot_index)
	return int(slot.get("quantity", 0)) > 0 and StringName(slot.get("item_id", &"")) != &""

func _filter_mismatch(definition) -> bool:
	if _filter_index == 0 or definition == null:
		return false
	match _filter_index:
		1:
			return int(definition.category) != ItemDefinition.Category.TOOL
		2:
			return int(definition.category) != ItemDefinition.Category.SEED
		3:
			return int(definition.category) != ItemDefinition.Category.CROP
		4:
			return int(definition.category) != ItemDefinition.Category.CROP or int(definition.energy_restore) <= 0
		5:
			var c := int(definition.category)
			return c != ItemDefinition.Category.MATERIAL and c != ItemDefinition.Category.OTHER
	return false

func _request_sort() -> void:
	var player := GameManager.get_local_player()
	if player != null and player.has_method("request_sort_inventory"):
		player.call("request_sort_inventory")
	refresh_inventory()

func _slot_index_at_mouse(pos: Vector2) -> int:
	for i in _slots.size():
		var c := _slots[i] as Control
		if c != null and c.get_global_rect().has_point(pos):
			return i
	return -1

func _request_split_half(slot_index: int) -> void:
	var inventory := _get_inventory()
	if inventory == null or slot_index < 0 or slot_index >= _slots.size():
		return
	if not inventory.has_method("get_slots_snapshot"):
		return
	var snapshot: Array = inventory.call("get_slots_snapshot")
	if slot_index >= snapshot.size():
		return
	var slot: Dictionary = snapshot[slot_index]
	var quantity := int(slot.get("quantity", 0))
	if StringName(slot.get("item_id", &"")) == &"" or quantity < 2:
		return
	var target := -1
	for i in snapshot.size():
		var s: Dictionary = snapshot[i]
		if StringName(s.get("item_id", &"")) == &"" or int(s.get("quantity", 0)) <= 0:
			target = i
			break
	if target < 0:
		return
	var player := GameManager.get_local_player()
	if player != null and player.has_method("request_split_slot"):
		player.call("request_split_slot", slot_index, target, quantity / 2)
	refresh_inventory()

## Route moves through the local player's single entry point so a
## multiplayer client never mutates its replica locally: the host applies
## the move and confirms it with an authoritative snapshot.
func _request_move(from_index: int, to_index: int) -> void:
	var player := GameManager.get_local_player()
	if player != null and player.has_method("request_move_slot"):
		player.call("request_move_slot", from_index, to_index)
		return
	var inventory := _get_inventory()
	if inventory != null and inventory.has_method("move_slot"):
		inventory.call("move_slot", from_index, to_index)

## Route selection through the local player's single entry point so a
## multiplayer client never mutates its replica locally: the host applies
## the selection and confirms it with an authoritative snapshot.
func _request_selection(slot_index: int) -> void:
	var player := GameManager.get_local_player()
	if player != null and player.has_method("request_select_slot"):
		player.call("request_select_slot", slot_index)
		return
	var inventory := _get_inventory()
	if inventory != null and inventory.has_method("select_slot"):
		inventory.call("select_slot", slot_index)

func _connect_inventory_signals() -> void:
	var inventory := _get_inventory()
	# The local player spawns after this menu's _ready, so (re)bind lazily:
	# on open, swap from any stale inventory instance to the live one.
	if inventory != _bound_inventory:
		if _bound_inventory != null and is_instance_valid(_bound_inventory):
			var old_changed := Callable(self, "refresh_inventory")
			if _bound_inventory.is_connected("inventory_changed", old_changed):
				_bound_inventory.disconnect("inventory_changed", old_changed)
			var old_selected := Callable(self, "_on_inventory_selected_slot_changed")
			if _bound_inventory.is_connected("selected_slot_changed", old_selected):
				_bound_inventory.disconnect("selected_slot_changed", old_selected)
		_bound_inventory = inventory
	if inventory != null:
		if inventory.has_signal("inventory_changed"):
			var changed_callable := Callable(self, "refresh_inventory")
			if not inventory.is_connected("inventory_changed", changed_callable):
				inventory.connect("inventory_changed", changed_callable)
		if inventory.has_signal("selected_slot_changed"):
			var selected_callable := Callable(self, "_on_inventory_selected_slot_changed")
			if not inventory.is_connected("selected_slot_changed", selected_callable):
				inventory.connect("selected_slot_changed", selected_callable)
	var signal_bus := get_tree().root.get_node_or_null("SignalBus") if is_inside_tree() else null
	if signal_bus != null and signal_bus.has_signal("inventory_updated"):
		var bus_callable := Callable(self, "refresh_inventory")
		if not signal_bus.is_connected("inventory_updated", bus_callable):
			signal_bus.connect("inventory_updated", bus_callable)

func _on_inventory_selected_slot_changed(_slot_index: int) -> void:
	refresh_inventory()

func _find_slots() -> void:
	_slots.clear()
	if _slot_grid == null:
		return
	for child in _slot_grid.get_children():
		if child.has_method("set_slot"):
			_slots.append(child)
			if child.has_signal("slot_clicked"):
				var clicked_callable := Callable(self, "_on_slot_clicked")
				if not child.is_connected("slot_clicked", clicked_callable):
					child.connect("slot_clicked", clicked_callable)

func _get_inventory() -> Node:
	var local_player := GameManager.get_local_player()
	if local_player != null:
		var inventory := local_player.get_node_or_null("PlayerInventory")
		if inventory != null:
			return inventory
	if inventory_path.is_empty():
		return null
	return get_node_or_null(inventory_path)

func _is_dialogue_open() -> bool:
	if dialogue_panel_path.is_empty():
		return false
	var dialogue_panel := get_node_or_null(dialogue_panel_path)
	return dialogue_panel != null and bool(dialogue_panel.get("visible"))

func _is_pause_open() -> bool:
	if pause_menu_path.is_empty():
		return false
	var pause_menu := get_node_or_null(pause_menu_path)
	return pause_menu != null and bool(pause_menu.get("visible"))

func _is_day_summary_open() -> bool:
	if day_summary_path.is_empty():
		return false
	var summary := get_node_or_null(day_summary_path)
	return summary != null and bool(summary.get("visible"))

func _set_player_input_enabled(enabled: bool) -> void:
	var player := GameManager.get_local_player()
	if player == null and not player_path.is_empty():
		player = get_node_or_null(player_path)
	if player != null and player.has_method("set_input_enabled"):
		player.call("set_input_enabled", enabled)
