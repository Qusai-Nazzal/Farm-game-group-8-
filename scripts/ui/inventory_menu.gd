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

@onready var _slot_grid: GridContainer = %SlotGrid
@onready var _selected_item_label: Label = %SelectedItemLabel
@onready var _empty_label: Label = %EmptyLabel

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
	refresh_inventory()
	visible = true
	_set_player_input_enabled(false)
	inventory_opened.emit()

func close_panel(restore_player_input: bool = true) -> void:
	if not visible:
		return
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
		var key_text := str(index + 1) if index < 4 else ""
		_slots[index].call("set_slot", slot_snapshot, definition, index == selected_index, key_text)

	if _empty_label != null:
		_empty_label.visible = inventory_is_empty and inventory != null
	_update_footer(inventory, snapshot, selected_index, inventory_is_empty)

func _update_footer(inventory: Node, snapshot: Array, selected_index: int, inventory_is_empty: bool) -> void:
	if _selected_item_label == null:
		return
	if inventory == null:
		_selected_item_label.text = "No inventory"
		return
	if inventory_is_empty:
		_selected_item_label.text = "No items"
		return
	if selected_index < 0 or selected_index >= snapshot.size():
		_selected_item_label.text = "None"
		return
	var selected_snapshot: Dictionary = snapshot[selected_index]
	var quantity := int(selected_snapshot.get("quantity", 0))
	if quantity <= 0:
		_selected_item_label.text = "None"
		return
	var database = inventory.get("database")
	var definition = database.call("get_item", StringName(selected_snapshot.get("item_id", &""))) if database != null and database.has_method("get_item") else null
	var display_text := str(selected_snapshot.get("item_id", ""))
	if definition != null:
		display_text = str(definition.display_name)
	if quantity > 1:
		display_text += " ×%d" % quantity
	_selected_item_label.text = display_text

func _unhandled_input(event: InputEvent) -> void:
	if visible:
		if event.is_action_pressed(open_action) or event.is_action_pressed(close_action):
			close_panel()
			get_viewport().set_input_as_handled()
			return
		var inventory := _get_inventory()
		if inventory != null and inventory.has_method("select_hotbar_slot"):
			for hotbar_index in 4:
				var action := StringName("select_hotbar_%d" % (hotbar_index + 1))
				if event.is_action_pressed(action):
					inventory.call("select_hotbar_slot", hotbar_index)
					get_viewport().set_input_as_handled()
					return
	else:
		if event.is_action_pressed(open_action):
			open_panel()
			get_viewport().set_input_as_handled()

func _on_slot_clicked(slot_index: int) -> void:
	if slot_index < 0 or slot_index >= 4:
		return
	var inventory := _get_inventory()
	if inventory != null and inventory.has_method("select_hotbar_slot"):
		inventory.call("select_hotbar_slot", slot_index)
		refresh_inventory()

func _connect_inventory_signals() -> void:
	var inventory := _get_inventory()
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
