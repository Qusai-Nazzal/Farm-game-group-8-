extends SceneTree
## Persistent PlayerInventory model tests (Phase 8.2).
## Run: godot --headless --path . --script res://tests/test_inventory.gd
## Exits 0 when every check passes, 1 otherwise.

var _checks := 0
var _failures := 0

func _check(condition: bool, label: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL: " + label)
		print("FAIL: ", label)

func _make_inventory(database: ItemDatabase) -> PlayerInventory:
	var inv := PlayerInventory.new()
	inv.database = database
	inv.configure(database, PlayerInventory.DEFAULT_SLOT_COUNT, PlayerInventory.DEFAULT_HOTBAR_SLOT_COUNT)
	return inv

func _init() -> void:
	var database := load("res://resources/items/item_database.tres") as ItemDatabase
	_check(database != null, "item database loads")
	if database == null:
		print("TEST-INVENTORY FAIL (no database)")
		quit(1)
		return
	_check(database.validate(), "database validates (8 items, 3 crops)")

	var inv := _make_inventory(database)

	# --- Selection bounds: every slot 0..11 selectable, others rejected ---
	_check(inv.slot_count == 12, "slot_count is 12")
	_check(inv.hotbar_slot_count == 4, "hotbar_slot_count is 4")
	_check(inv.select_slot(0), "select_slot(0) accepted")
	_check(inv.get_selected_slot_index() == 0, "slot 0 selected")
	_check(inv.select_slot(11), "select_slot(11) accepted (backpack last slot)")
	_check(inv.get_selected_slot_index() == 11, "slot 11 selected")
	_check(not inv.select_slot(12), "select_slot(12) rejected")
	_check(inv.get_selected_slot_index() == 11, "selection unchanged after 12")
	_check(not inv.select_slot(-1), "select_slot(-1) rejected")
	_check(inv.get_selected_slot_index() == 11, "selection unchanged after -1")

	# --- Hotbar bounds ---
	_check(inv.select_hotbar_slot(0), "select_hotbar_slot(0) accepted")
	_check(inv.select_hotbar_slot(3), "select_hotbar_slot(3) accepted")
	_check(not inv.select_hotbar_slot(4), "select_hotbar_slot(4) rejected")
	_check(not inv.select_hotbar_slot(-1), "select_hotbar_slot(-1) rejected")
	_check(inv.get_selected_slot_index() == 3, "selection still 3 after hotbar rejections")

	# --- Hotbar cycling wraps within 0..3 ---
	inv.cycle_selected_hotbar_slot(1)
	_check(inv.get_selected_slot_index() == 0, "cycle next wraps 3 -> 0")
	inv.cycle_selected_hotbar_slot(-1)
	_check(inv.get_selected_slot_index() == 3, "cycle prev wraps 0 -> 3")
	inv.cycle_selected_hotbar_slot(1)
	_check(inv.get_selected_slot_index() == 0, "cycle next 3 -> 0 again")

	# --- Starting layout + stacking behavior ---
	inv.clear()
	inv.add_item(&"hoe", 1)
	inv.add_item(&"watering_can", 1)
	inv.add_item(&"carrot_seed", 5)
	_check(StringName(inv.get_slot(0).get("item_id", &"")) == &"hoe", "hoe in slot 0")
	_check(StringName(inv.get_slot(1).get("item_id", &"")) == &"watering_can", "watering can in slot 1")
	_check(int(inv.get_slot(2).get("quantity", 0)) == 5, "5 carrot seeds stacked in slot 2")
	var added := inv.add_item(&"carrot", 25)
	_check(added == 25, "add 25 carrots fully accepted (stacks of 20 + 5)")
	_check(inv.get_count(&"carrot") == 25, "carrot count is 25")
	_check(inv.remove_item(&"carrot", 25), "remove all 25 carrots")
	_check(inv.get_count(&"carrot") == 0, "carrot count back to 0")
	_check(not inv.remove_item(&"carrot", 1), "remove from empty rejected")

	# --- Snapshot round-trip (direct) ---
	inv.clear()
	inv.add_item(&"hoe", 1)
	inv.add_item(&"watering_can", 1)
	inv.add_item(&"turnip_seed", 7)
	inv.add_item(&"tomato", 3)
	inv.select_slot(11)
	var snap := inv.get_snapshot()
	_check(inv.validate_snapshot(snap), "own snapshot validates")
	var inv2 := _make_inventory(database)
	_check(inv2.load_snapshot(snap), "snapshot loads into fresh inventory")
	_check(inv2.get_selected_slot_index() == 11, "selected_slot 11 survives round-trip")
	_check(inv2.get_slots_snapshot() == inv.get_slots_snapshot(), "slots identical after round-trip")
	_check(inv2.get_count(&"turnip_seed") == 7, "turnip seeds survive round-trip")
	_check(inv2.get_count(&"tomato") == 3, "tomatoes survive round-trip")

	# --- Snapshot round-trip through JSON (the on-disk save format) ---
	var parsed = JSON.parse_string(JSON.stringify(snap))
	_check(parsed is Dictionary, "JSON snapshot parses to Dictionary")
	_check(inv2.validate_snapshot(parsed), "JSON snapshot validates (save-schema regression)")
	var inv3 := _make_inventory(database)
	_check(inv3.load_snapshot(parsed), "JSON snapshot loads")
	_check(inv3.get_selected_slot_index() == 11, "selection 11 survives JSON round-trip")
	_check(inv3.get_slots_snapshot() == inv.get_slots_snapshot(), "slots identical after JSON round-trip")

	# --- Older-shape snapshot (all counts at current config) still validates ---
	var legacy := {
		"slot_count": 12,
		"hotbar_slot_count": 4,
		"selected_slot": 5,
		"slots": _empty_slots(12),
	}
	legacy["slots"][5] = {"item_id": "carrot_seed", "quantity": 3}
	_check(inv.validate_snapshot(legacy), "legacy-shape snapshot with selected_slot=5 validates")

	# --- Validation rejections (save/MP bundle safety net) ---
	var bad_count: Dictionary = snap.duplicate(true)
	bad_count["slot_count"] = 11
	_check(not inv.validate_snapshot(bad_count), "slot_count mismatch rejected")

	var bad_selected: Dictionary = snap.duplicate(true)
	bad_selected["selected_slot"] = 12
	_check(not inv.validate_snapshot(bad_selected), "selected_slot=12 rejected")

	var bad_short: Dictionary = snap.duplicate(true)
	(bad_short["slots"] as Array).resize(11)
	_check(not inv.validate_snapshot(bad_short), "11-entry slots array rejected")

	var bad_qty: Dictionary = snap.duplicate(true)
	(bad_qty["slots"] as Array)[0] = {"item_id": "carrot", "quantity": 21}
	_check(not inv.validate_snapshot(bad_qty), "quantity above max_stack rejected")

	var bad_item: Dictionary = snap.duplicate(true)
	(bad_item["slots"] as Array)[0] = {"item_id": "does_not_exist", "quantity": 1}
	_check(not inv.validate_snapshot(bad_item), "unknown item id rejected")

	# --- Selected item identity through backpack selection ---
	inv.clear()
	inv.add_item(&"hoe", 1)
	inv.add_item(&"carrot_seed", 4)
	inv.select_slot(1)
	_check(inv.get_selected_item_id() == &"carrot_seed", "selected item id follows backpack selection")
	_check(inv.get_selected_count() == 4, "selected count follows backpack selection")

	print("TEST-INVENTORY %s (%d/%d checks)" % ["PASS" if _failures == 0 else "FAIL", _checks - _failures, _checks])
	inv.free()
	inv2.free()
	inv3.free()
	quit(0 if _failures == 0 else 1)

func _empty_slots(count: int) -> Array:
	var slots: Array = []
	for i in count:
		slots.append({"item_id": "", "quantity": 0})
	return slots
