class_name PlayerInventory
extends Node

signal inventory_changed
signal selected_slot_changed(slot_index: int)

const DEFAULT_SLOT_COUNT := 12
const DEFAULT_HOTBAR_SLOT_COUNT := 4
const STARTING_HOE_ID: StringName = &"hoe"
const STARTING_WATERING_CAN_ID: StringName = &"watering_can"
const STARTING_CARROT_SEED_ID: StringName = &"carrot_seed"
const STARTING_CARROT_SEED_COUNT := 5

@export var database: ItemDatabase
@export var slot_count: int = DEFAULT_SLOT_COUNT
@export var hotbar_slot_count: int = DEFAULT_HOTBAR_SLOT_COUNT
@export var populate_starting_inventory_on_ready: bool = false

var _slots: Array[Dictionary] = []
var _selected_slot: int = 0

func _init() -> void:
	_ensure_slots()

func _ready() -> void:
	if populate_starting_inventory_on_ready:
		populate_starting_inventory()

func configure(new_database: ItemDatabase, new_slot_count: int = DEFAULT_SLOT_COUNT, new_hotbar_slot_count: int = DEFAULT_HOTBAR_SLOT_COUNT) -> void:
	database = new_database
	slot_count = maxi(1, new_slot_count)
	hotbar_slot_count = clampi(new_hotbar_slot_count, 1, slot_count)
	_ensure_slots()
	_selected_slot = clampi(_selected_slot, 0, slot_count - 1)

func clear() -> void:
	_ensure_slots()
	for index in _slots.size():
		_slots[index] = _empty_slot()
	_selected_slot = 0
	_emit_inventory_changed()

func populate_starting_inventory() -> void:
	clear()
	add_item(STARTING_HOE_ID, 1)
	add_item(STARTING_WATERING_CAN_ID, 1)
	add_item(STARTING_CARROT_SEED_ID, STARTING_CARROT_SEED_COUNT)
	select_slot(0)

func add_item(item_id: StringName, quantity: int = 1) -> int:
	if quantity <= 0:
		return 0
	var max_stack := _get_max_stack(item_id)
	if max_stack <= 0:
		return 0

	_ensure_slots()
	var remaining := quantity
	for index in _slots.size():
		if remaining <= 0:
			break
		var slot := _slots[index]
		if StringName(slot.get("item_id", &"")) == item_id:
			var current_quantity := int(slot.get("quantity", 0))
			if current_quantity > 0 and current_quantity < max_stack:
				var added := mini(remaining, max_stack - current_quantity)
				slot["quantity"] = current_quantity + added
				_slots[index] = slot
				remaining -= added

	for index in _slots.size():
		if remaining <= 0:
			break
		var slot := _slots[index]
		if int(slot.get("quantity", 0)) <= 0:
			var added := mini(remaining, max_stack)
			slot["item_id"] = item_id
			slot["quantity"] = added
			_slots[index] = slot
			remaining -= added

	var added_total := quantity - remaining
	if added_total > 0:
		_emit_inventory_changed()
	return added_total

func remove_item(item_id: StringName, quantity: int = 1) -> bool:
	if quantity <= 0 or get_count(item_id) < quantity:
		return false

	var remaining := quantity
	for index in _slots.size():
		if remaining <= 0:
			break
		var slot := _slots[index]
		if StringName(slot.get("item_id", &"")) != item_id:
			continue
		var current_quantity := int(slot.get("quantity", 0))
		if current_quantity <= 0:
			continue
		var removed := mini(remaining, current_quantity)
		var new_quantity := current_quantity - removed
		if new_quantity <= 0:
			slot = _empty_slot()
		else:
			slot["quantity"] = new_quantity
		_slots[index] = slot
		remaining -= removed

	_emit_inventory_changed()
	return true

## Moves the stack at from_index to to_index: empty destination receives
## the whole stack, a different item swaps stacks, and an identical item
## merges up to max_stack with any remainder staying in the source slot.
## Returns false (without mutating) for invalid indices, same-slot moves,
## empty sources, and merges into an already-full stack.
func move_slot(from_index: int, to_index: int) -> bool:
	_ensure_slots()
	if from_index < 0 or from_index >= slot_count or to_index < 0 or to_index >= slot_count:
		return false
	if from_index == to_index:
		return false
	var source: Dictionary = _slots[from_index]
	var source_item := StringName(source.get("item_id", &""))
	var source_quantity := int(source.get("quantity", 0))
	if source_item == &"" or source_quantity <= 0:
		return false

	var destination: Dictionary = _slots[to_index]
	var destination_item := StringName(destination.get("item_id", &""))
	var destination_quantity := int(destination.get("quantity", 0))

	if destination_item == &"" or destination_quantity <= 0:
		_slots[to_index] = source
		_slots[from_index] = _empty_slot()
	elif destination_item == source_item:
		var max_stack := _get_max_stack(source_item)
		if max_stack <= 0:
			return false
		var moved := mini(source_quantity, max_stack - destination_quantity)
		if moved <= 0:
			return false
		destination["quantity"] = destination_quantity + moved
		_slots[to_index] = destination
		var remaining := source_quantity - moved
		if remaining <= 0:
			_slots[from_index] = _empty_slot()
		else:
			source["quantity"] = remaining
			_slots[from_index] = source
	else:
		_slots[to_index] = source
		_slots[from_index] = destination

	_emit_inventory_changed()
	return true

## F7 stack split: moves `count` units (1 <= count < source quantity)
## from one slot to another (empty or same-item with room). Atomic:
## invalid requests change nothing.
func split_slot(from_index: int, to_index: int, count: int) -> bool:
	_ensure_slots()
	if from_index < 0 or from_index >= slot_count or to_index < 0 or to_index >= slot_count:
		return false
	if from_index == to_index or count < 1:
		return false
	var source: Dictionary = _slots[from_index]
	var item := StringName(source.get("item_id", &""))
	var source_quantity := int(source.get("quantity", 0))
	if item == &"" or source_quantity <= 0 or count >= source_quantity:
		return false
	var destination: Dictionary = _slots[to_index]
	var dest_item := StringName(destination.get("item_id", &""))
	var dest_quantity := int(destination.get("quantity", 0))
	if dest_item == &"" or dest_quantity <= 0:
		_slots[to_index] = {"item_id": item, "quantity": count}
	elif dest_item == item:
		var max_stack := _get_max_stack(item)
		if max_stack <= 0:
			return false
		var moved := mini(count, max_stack - dest_quantity)
		if moved <= 0:
			return false
		destination["quantity"] = dest_quantity + moved
		_slots[to_index] = destination
		source["quantity"] = source_quantity - moved
		_slots[from_index] = source
		_emit_inventory_changed()
		return true
	else:
		return false
	source["quantity"] = source_quantity - count
	_slots[from_index] = source
	_emit_inventory_changed()
	return true

## F7 auto-stack + sort: merges same-item stacks (respecting max_stack)
## and orders slots by (category, item id). Returns false when the
## inventory is already in sorted/merged form (no snapshot churn).
func sort_inventory() -> bool:
	_ensure_slots()
	var totals: Dictionary = {}
	for slot in _slots:
		var item := StringName(slot.get("item_id", &""))
		var qty := int(slot.get("quantity", 0))
		if item == &"" or qty <= 0:
			continue
		totals[item] = int(totals.get(item, 0)) + qty
	if totals.is_empty():
		return false
	var ids: Array = totals.keys()
	ids.sort_custom(func(a, b) -> bool: return _sort_key(a) < _sort_key(b))
	var rebuilt: Array[Dictionary] = []
	for id_v in ids:
		var item_id := id_v as StringName
		var remaining := int(totals[item_id])
		var max_stack := maxi(1, _get_max_stack(item_id))
		while remaining > 0:
			var take := mini(max_stack, remaining)
			rebuilt.append({"item_id": item_id, "quantity": take})
			remaining -= take
	while rebuilt.size() < slot_count:
		rebuilt.append(_empty_slot())
	rebuilt.resize(slot_count)
	if rebuilt == _slots:
		return false
	_slots = rebuilt
	_selected_slot = clampi(_selected_slot, 0, slot_count - 1)
	_emit_inventory_changed()
	return true

func _sort_key(item_id: StringName) -> String:
	return "%02d:%s" % [_sort_category(item_id), str(item_id)]

func _sort_category(item_id: StringName) -> int:
	if database != null and database.has_method("get_item"):
		var definition = database.call("get_item", item_id)
		if definition != null:
			return int(definition.category)
	return 9

## How many more of item_id would fit right now: remaining space in
## matching stacks plus max_stack per empty slot. Mirrors add_item's
## fill order (existing stacks first, then empty slots).
func capacity_for(item_id: StringName) -> int:
	_ensure_slots()
	var max_stack := _get_max_stack(item_id)
	if max_stack <= 0:
		return 0
	var capacity := 0
	for slot in _slots:
		var slot_item := StringName(slot.get("item_id", &""))
		var slot_quantity := int(slot.get("quantity", 0))
		if slot_item == item_id and slot_quantity > 0:
			capacity += maxi(0, max_stack - slot_quantity)
		elif slot_quantity <= 0:
			capacity += max_stack
	return capacity

func get_count(item_id: StringName) -> int:
	_ensure_slots()
	var total := 0
	for slot in _slots:
		if StringName(slot.get("item_id", &"")) == item_id:
			total += int(slot.get("quantity", 0))
	return total

func has_item(item_id: StringName, quantity: int = 1) -> bool:
	return quantity > 0 and get_count(item_id) >= quantity

func get_slot(index: int) -> Dictionary:
	_ensure_slots()
	if index < 0 or index >= _slots.size():
		return _empty_slot()
	return (_slots[index] as Dictionary).duplicate()

func get_slots_snapshot() -> Array[Dictionary]:
	_ensure_slots()
	var snapshot: Array[Dictionary] = []
	for slot in _slots:
		snapshot.append((slot as Dictionary).duplicate())
	return snapshot

func get_hotbar_snapshot() -> Array[Dictionary]:
	_ensure_slots()
	var snapshot: Array[Dictionary] = []
	for index in mini(hotbar_slot_count, _slots.size()):
		snapshot.append((_slots[index] as Dictionary).duplicate())
	return snapshot

func select_slot(index: int) -> bool:
	_ensure_slots()
	if index < 0 or index >= slot_count:
		return false
	_selected_slot = index
	selected_slot_changed.emit(_selected_slot)
	return true

func select_hotbar_slot(hotbar_index: int) -> bool:
	if hotbar_index < 0 or hotbar_index >= hotbar_slot_count:
		return false
	return select_slot(hotbar_index)

func cycle_selected_hotbar_slot(direction: int = 1) -> void:
	if hotbar_slot_count <= 0:
		return
	var next_index := wrapi(_selected_slot + signi(direction), 0, hotbar_slot_count)
	select_slot(next_index)

func get_selected_slot_index() -> int:
	_ensure_slots()
	return _selected_slot

func get_selected_item_id() -> StringName:
	var slot := get_slot(_selected_slot)
	return StringName(slot.get("item_id", &""))

func get_selected_count() -> int:
	var slot := get_slot(_selected_slot)
	return int(slot.get("quantity", 0))

func get_selected_item() -> ItemDefinition:
	if database == null:
		return null
	return database.get_item(get_selected_item_id())

func get_snapshot() -> Dictionary:
	_ensure_slots()
	var slots: Array = []
	for slot in _slots:
		var copy := (slot as Dictionary).duplicate()
		copy["item_id"] = str(StringName(copy.get("item_id", &"")))
		slots.append(copy)
	return {
		"slot_count": slot_count,
		"hotbar_slot_count": hotbar_slot_count,
		"selected_slot": _selected_slot,
		"slots": slots,
	}

func load_snapshot(snapshot: Dictionary) -> bool:
	var serialized_slots = snapshot.get("slots", null)
	if not (serialized_slots is Array):
		return false

	slot_count = maxi(1, int(snapshot.get("slot_count", slot_count)))
	hotbar_slot_count = clampi(int(snapshot.get("hotbar_slot_count", hotbar_slot_count)), 1, slot_count)
	clear()
	var slots_to_load: Array = serialized_slots
	for index in mini(slots_to_load.size(), slot_count):
		var serialized = slots_to_load[index]
		if not (serialized is Dictionary):
			continue
		var item_id := StringName(str(serialized.get("item_id", "")))
		var quantity := int(serialized.get("quantity", 0))
		var max_stack := _get_max_stack(item_id)
		if item_id == &"" or quantity <= 0 or max_stack <= 0:
			continue
		_slots[index] = {
			"item_id": item_id,
			"quantity": mini(quantity, max_stack),
		}

	_selected_slot = clampi(int(snapshot.get("selected_slot", 0)), 0, slot_count - 1)
	_emit_inventory_changed()
	selected_slot_changed.emit(_selected_slot)
	return true

func validate_snapshot(snapshot) -> bool:
	if not (snapshot is Dictionary):
		return false
	if not snapshot.has("slot_count") or not snapshot.has("hotbar_slot_count") or not snapshot.has("selected_slot") or not snapshot.has("slots"):
		return false
	if _integral_value(snapshot.get("slot_count")) != slot_count:
		return false
	if _integral_value(snapshot.get("hotbar_slot_count")) != hotbar_slot_count:
		return false
	var selected_slot := _integral_value(snapshot.get("selected_slot"))
	if selected_slot < 0 or selected_slot >= slot_count:
		return false
	var slots = snapshot.get("slots")
	if not (slots is Array) or slots.size() != slot_count:
		return false
	if database == null:
		return false
	for serialized in slots:
		if not (serialized is Dictionary):
			return false
		if not serialized.has("item_id") or not serialized.has("quantity"):
			return false
		var item_id := StringName(str(serialized.get("item_id", "")))
		var quantity := _integral_value(serialized.get("quantity"))
		if item_id == &"":
			if quantity != 0:
				return false
			continue
		var definition := database.get_item(item_id)
		if definition == null:
			return false
		if quantity < 1 or quantity > definition.max_stack:
			return false
	return true

func _integral_value(value) -> int:
	if value is int:
		return value
	if value is float and is_finite(value) and value == floor(value):
		return int(value)
	return -1

func _ensure_slots() -> void:
	slot_count = maxi(1, slot_count)
	hotbar_slot_count = clampi(hotbar_slot_count, 1, slot_count)
	while _slots.size() < slot_count:
		_slots.append(_empty_slot())
	if _slots.size() > slot_count:
		_slots.resize(slot_count)
	_selected_slot = clampi(_selected_slot, 0, slot_count - 1)

func _empty_slot() -> Dictionary:
	return {
		"item_id": &"",
		"quantity": 0,
	}

func _get_max_stack(item_id: StringName) -> int:
	if database == null or item_id == &"":
		return 0
	var definition := database.get_item(item_id)
	if definition == null:
		return 0
	return maxi(0, definition.max_stack)

func _emit_inventory_changed() -> void:
	inventory_changed.emit()
	if is_inside_tree():
		var signal_bus := get_tree().root.get_node_or_null("SignalBus")
		if signal_bus != null and signal_bus.has_signal("inventory_updated"):
			signal_bus.emit_signal("inventory_updated")
