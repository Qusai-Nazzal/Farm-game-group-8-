extends SceneTree
## Persistent PlayerInventory model tests (Phase 8.2).
## Run: godot --headless --path . --script res://tests/test_inventory.gd
## Exits 0 when every check passes, 1 otherwise.

var _checks := 0
var _failures := 0
var _changed_count := 0

func _on_inventory_changed_counted() -> void:
	_changed_count += 1

func _setup_inventory(database: ItemDatabase, entries: Dictionary) -> PlayerInventory:
	var inv := _make_inventory(database)
	var slots := _empty_slots(12)
	for slot_index in entries.keys():
		slots[int(slot_index)] = entries[slot_index]
	inv.load_snapshot({"slot_count": 12, "hotbar_slot_count": 4, "selected_slot": 0, "slots": slots})
	inv.inventory_changed.connect(_on_inventory_changed_counted)
	_changed_count = 0
	return inv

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

	# --- move_slot: move to empty slot ---
	var mv := _setup_inventory(database, {
		0: {"item_id": "hoe", "quantity": 1},
		2: {"item_id": "carrot_seed", "quantity": 5},
	})
	mv.select_slot(5)
	_check(mv.move_slot(2, 9), "move to empty slot accepted")
	_check(int(mv.get_slot(9).get("quantity", 0)) == 5 and StringName(mv.get_slot(9).get("item_id", &"")) == &"carrot_seed", "stack relocated to slot 9")
	_check(int(mv.get_slot(2).get("quantity", 0)) == 0, "source slot emptied")
	_check(_changed_count == 1, "move emitted exactly one inventory_changed")
	_check(mv.get_selected_slot_index() == 5, "selection index preserved through move")
	mv.free()

	# --- move_slot: swap different items ---
	mv = _setup_inventory(database, {
		0: {"item_id": "hoe", "quantity": 1},
		7: {"item_id": "turnip_seed", "quantity": 3},
	})
	_check(mv.move_slot(0, 7), "swap accepted")
	_check(StringName(mv.get_slot(0).get("item_id", &"")) == &"turnip_seed" and int(mv.get_slot(0).get("quantity", 0)) == 3, "destination stack swapped into source")
	_check(StringName(mv.get_slot(7).get("item_id", &"")) == &"hoe" and int(mv.get_slot(7).get("quantity", 0)) == 1, "source stack swapped into destination")
	_check(mv.get_count(&"hoe") == 1 and mv.get_count(&"turnip_seed") == 3, "swap conserves items")
	mv.free()

	# --- move_slot: full merge ---
	mv = _setup_inventory(database, {
		3: {"item_id": "carrot", "quantity": 15},
		5: {"item_id": "carrot", "quantity": 5},
	})
	_check(mv.move_slot(5, 3), "full merge accepted")
	_check(int(mv.get_slot(3).get("quantity", 0)) == 20, "merged stack reaches max_stack 20")
	_check(int(mv.get_slot(5).get("quantity", 0)) == 0, "source emptied by full merge")
	_check(mv.validate_snapshot(mv.get_snapshot()), "post-merge snapshot validates")
	mv.free()

	# --- move_slot: partial merge keeps remainder ---
	mv = _setup_inventory(database, {
		3: {"item_id": "carrot", "quantity": 15},
		6: {"item_id": "carrot", "quantity": 10},
	})
	_check(mv.move_slot(6, 3), "partial merge accepted")
	_check(int(mv.get_slot(3).get("quantity", 0)) == 20, "destination filled to max_stack")
	_check(int(mv.get_slot(6).get("quantity", 0)) == 5, "remainder preserved in source slot")
	_check(mv.get_count(&"carrot") == 25, "partial merge conserves total")
	mv.free()

	# --- move_slot: no-ops and rejections leave inventory untouched ---
	mv = _setup_inventory(database, {
		3: {"item_id": "carrot", "quantity": 20},
		6: {"item_id": "carrot", "quantity": 5},
		7: {"item_id": "hoe", "quantity": 1},
	})
	var before := mv.get_slots_snapshot()
	_check(not mv.move_slot(3, 3), "same-slot move rejected")
	_check(not mv.move_slot(9, 0), "empty-source move rejected")
	_check(not mv.move_slot(6, 3), "merge into full stack rejected")
	_check(not mv.move_slot(-1, 0), "move from -1 rejected")
	_check(not mv.move_slot(0, 12), "move to 12 rejected")
	_check(not mv.move_slot(12, 0), "move from 12 rejected")
	_check(not mv.move_slot(0, -1), "move to -1 rejected")
	_check(mv.get_slots_snapshot() == before, "rejected moves leave slots untouched")
	_check(_changed_count == 0, "rejected moves emit no inventory_changed")
	mv.free()

	# --- capacity_for: shop/transaction capacity accounting ---
	var cap_inv := _make_inventory(database)
	cap_inv.clear()
	_check(cap_inv.capacity_for(&"carrot") == 240, "empty inventory fits 12x20 carrots")
	cap_inv.add_item(&"hoe", 1)
	cap_inv.add_item(&"watering_can", 1)
	cap_inv.add_item(&"carrot_seed", 5)
	_check(cap_inv.capacity_for(&"carrot") == 180, "three occupied slots leave 9 empty for carrots")
	_check(cap_inv.capacity_for(&"carrot_seed") == 195, "seed capacity counts partial stack space (15) + 9 empty")
	cap_inv.add_item(&"carrot", 25)
	_check(cap_inv.capacity_for(&"carrot") == 155, "capacity drops by exactly the 25 added (180-25)")
	_check(cap_inv.capacity_for(&"does_not_exist") == 0, "unknown item capacity is 0")
	cap_inv.free()

	# --- F7 split_slot: partial splits, capped merges, rejections ---
	var sp_inv := _setup_inventory(database, {
		0: {"item_id": "hoe", "quantity": 1},
		2: {"item_id": "carrot", "quantity": 10},
		5: {"item_id": "carrot", "quantity": 18},
	})
	_check(sp_inv.split_slot(2, 8, 4), "split to empty slot accepted")
	_check(int(sp_inv.get_slot(2).get("quantity", 0)) == 6, "split source keeps remainder 6")
	_check(int(sp_inv.get_slot(8).get("quantity", 0)) == 4, "split destination receives 4")
	_check(sp_inv.split_slot(2, 5, 4), "split merge into same-item stack accepted (capped)")
	_check(int(sp_inv.get_slot(5).get("quantity", 0)) == 20, "split merge fills to max_stack")
	_check(int(sp_inv.get_slot(2).get("quantity", 0)) == 4, "split merge remainder preserved")
	_check(not sp_inv.split_slot(2, 0, 1), "split into different item rejected")
	_check(not sp_inv.split_slot(2, 3, 4), "split of full source quantity rejected")
	_check(not sp_inv.split_slot(2, 3, 0), "split of zero rejected")
	_check(sp_inv.get_count(&"carrot") == 28, "split conserves total (28)")
	sp_inv.free()

	# --- F7 sort_inventory: merge + category/id order ---
	var so_inv := _setup_inventory(database, {
		0: {"item_id": "hoe", "quantity": 1},
		1: {"item_id": "carrot", "quantity": 7},
		2: {"item_id": "carrot_seed", "quantity": 3},
		3: {"item_id": "wheat", "quantity": 20},
		4: {"item_id": "carrot", "quantity": 9},
		5: {"item_id": "carrot_seed", "quantity": 4},
	})
	_check(so_inv.sort_inventory(), "sort applies to scrambled inventory")
	_check(StringName(so_inv.get_slot(0).get("item_id", &"")) == &"carrot_seed", "seeds sort first")
	_check(int(so_inv.get_slot(0).get("quantity", 0)) == 7, "seed stacks merged to 7")
	_check(StringName(so_inv.get_slot(1).get("item_id", &"")) == &"carrot", "crops after seeds")
	_check(int(so_inv.get_slot(1).get("quantity", 0)) == 16, "carrot stacks merged to 16")
	_check(StringName(so_inv.get_slot(2).get("item_id", &"")) == &"wheat", "wheat after carrot (id order)")
	_check(StringName(so_inv.get_slot(3).get("item_id", &"")) == &"hoe", "tools last")
	_check(so_inv.get_count(&"carrot") == 16 and so_inv.get_count(&"wheat") == 20, "sort conserves totals")
	_check(not so_inv.sort_inventory(), "second sort is a no-op")
	so_inv.free()

	var full := _setup_inventory(database, {
		0: {"item_id": "carrot", "quantity": 20}, 1: {"item_id": "carrot", "quantity": 20},
		2: {"item_id": "carrot", "quantity": 20}, 3: {"item_id": "carrot", "quantity": 20},
		4: {"item_id": "carrot", "quantity": 20}, 5: {"item_id": "carrot", "quantity": 20},
		6: {"item_id": "carrot", "quantity": 20}, 7: {"item_id": "carrot", "quantity": 20},
		8: {"item_id": "carrot", "quantity": 20}, 9: {"item_id": "carrot", "quantity": 20},
		10: {"item_id": "carrot", "quantity": 20}, 11: {"item_id": "carrot", "quantity": 20},
	})
	_check(full.capacity_for(&"carrot") == 0, "completely full inventory has zero capacity")
	_check(full.capacity_for(&"turnip_seed") == 0, "no empty slot means zero capacity for other items")
	_check(not full.add_item(&"turnip_seed", 1) > 0, "add into full inventory adds nothing")
	_check(full.get_count(&"carrot") == 240, "full inventory contents intact after rejected add")
	full.free()

	# --- Phase 9.2 crop expansion registration (additive only) ---
	for new_crop in [&"wheat", &"pumpkin", &"cabbage"]:
		_check(database.get_crop(new_crop) != null, "crop registered: %s" % str(new_crop))
	for new_item in [&"wheat_seed", &"wheat", &"pumpkin_seed", &"pumpkin", &"cabbage_seed", &"cabbage"]:
		_check(database.get_item(new_item) != null, "item registered: %s" % str(new_item))
	for old_id in [&"carrot", &"turnip", &"tomato", &"carrot_seed", &"turnip_seed", &"tomato_seed", &"hoe", &"watering_can"]:
		_check(database.get_item(old_id) != null, "pre-9.2 item still registered: %s" % str(old_id))
	var wheat_def := database.get_crop(&"wheat")
	_check(wheat_def != null and wheat_def.get_stage_count() == 4, "wheat has 4 stages")
	var pumpkin_def := database.get_crop(&"pumpkin")
	_check(pumpkin_def != null and pumpkin_def.get_stage_count() == 4, "pumpkin has 4 stages")
	var cabbage_def := database.get_crop(&"cabbage")
	_check(cabbage_def != null and cabbage_def.get_stage_count() == 3, "cabbage has 3 stages")
	var tomato_def := database.get_crop(&"tomato")
	_check(tomato_def != null and tomato_def.regrows and tomato_def.regrow_days == 2, "tomato regrows with regrow_days=2")
	var turnip_def := database.get_crop(&"turnip")
	_check(turnip_def != null and not turnip_def.regrows, "turnip does not regrow")
	_check(database.validate(), "database still validates with 9.2 content")

	# --- Phase 9.3 crafting: recipe validation + atomic transactions ---
	var valid_recipe := RecipeDefinition.new()
	valid_recipe.recipe_id = &"test_pie"
	valid_recipe.display_name = "Test Pie"
	valid_recipe.ingredients = {&"pumpkin": 1, &"wheat": 1}
	valid_recipe.output_item_id = &"pumpkin_pie"
	valid_recipe.output_quantity = 1
	_check(valid_recipe.is_valid(database), "valid recipe passes validation")
	var bad_ing := RecipeDefinition.new()
	bad_ing.recipe_id = &"bad_ing"
	bad_ing.ingredients = {&"nope_item": 1}
	bad_ing.output_item_id = &"pumpkin_pie"
	_check(not bad_ing.is_valid(database), "unknown ingredient rejected")
	var bad_out := RecipeDefinition.new()
	bad_out.recipe_id = &"bad_out"
	bad_out.ingredients = {&"wheat": 1}
	bad_out.output_item_id = &"nope_out"
	_check(not bad_out.is_valid(database), "unknown output rejected")
	var zero_qty := RecipeDefinition.new()
	zero_qty.recipe_id = &"zero_qty"
	zero_qty.ingredients = {&"wheat": 0}
	zero_qty.output_item_id = &"pumpkin_pie"
	_check(not zero_qty.is_valid(database), "zero ingredient quantity rejected")
	var neg_out := RecipeDefinition.new()
	neg_out.recipe_id = &"neg_out"
	neg_out.ingredients = {&"wheat": 1}
	neg_out.output_item_id = &"pumpkin_pie"
	neg_out.output_quantity = -1
	_check(not neg_out.is_valid(database), "negative output quantity rejected")
	var empty_ing := RecipeDefinition.new()
	empty_ing.recipe_id = &"empty_ing"
	empty_ing.output_item_id = &"pumpkin_pie"
	_check(not empty_ing.is_valid(database), "empty ingredients rejected")

	var cm := CraftingManager.new()
	var dup_recipe := valid_recipe.duplicate() as RecipeDefinition
	_check(cm.register_recipes([valid_recipe, dup_recipe, bad_ing], database) == 1, "registration accepts only valid unique recipes")
	_check(cm.get_recipe(&"test_pie") != null and cm.get_recipe(&"nope") == null, "recipe lookup by id")

	var cinv := _make_inventory(database)
	cinv.add_item(&"pumpkin", 1)
	cinv.add_item(&"wheat", 3)
	_check(int(cm.craft_item(cinv, &"test_pie")) == 0, "craft succeeds with ingredients present")
	_check(cinv.get_count(&"pumpkin") == 0 and cinv.get_count(&"wheat") == 2 and cinv.get_count(&"pumpkin_pie") == 1, "craft consumed exactly inputs and added output")
	_check(int(cm.craft_item(cinv, &"test_pie")) == FarmingManager.Result.MISSING_ITEM, "insufficient ingredients rejected")
	_check(cinv.get_count(&"pumpkin_pie") == 1 and cinv.get_count(&"wheat") == 2, "rejected craft changed nothing")
	# Full-inventory output failure rolls ingredients back.
	var full_slots: Array = []
	for i in 12:
		full_slots.append({"item_id": "wheat", "quantity": 20})
	full_slots[11] = {"item_id": "pumpkin", "quantity": 2}
	cinv.load_snapshot({"slot_count": 12, "hotbar_slot_count": 4, "selected_slot": 0, "slots": full_slots})
	_check(int(cm.craft_item(cinv, &"test_pie")) == FarmingManager.Result.INVENTORY_FULL, "craft into full inventory rejected")
	_check(cinv.get_count(&"pumpkin") == 2 and cinv.get_count(&"wheat") == 220 and cinv.get_count(&"pumpkin_pie") == 0, "full-inventory rollback kept ingredients, added nothing")
	cinv.free()
	cm.free()

	# --- Phase 9.4 tool tiers + upgrade transactions ---
	var hoe_def := database.get_item(&"hoe")
	_check(hoe_def != null and hoe_def.tier == 0, "baseline hoe is tier 0 (default)")
	var copper_hoe := database.get_item(&"copper_hoe")
	_check(copper_hoe != null and copper_hoe.tier == 1 and copper_hoe.tool_type == ItemDefinition.ToolType.HOE, "copper hoe is tier 1")
	var steel_hoe := database.get_item(&"steel_hoe")
	_check(steel_hoe != null and steel_hoe.tier == 2, "steel hoe is tier 2")
	var steel_can := database.get_item(&"steel_watering_can")
	_check(steel_can != null and steel_can.tier == 2 and steel_can.tool_type == ItemDefinition.ToolType.WATERING_CAN, "steel watering can is tier 2")

	var ucm := CraftingManager.new()
	var econ := EconomyManager.new()
	econ.load_snapshot({"money": 100})
	var uinv := _make_inventory(database)
	uinv.add_item(&"hoe", 1)
	uinv.select_slot(0)
	_check(int(ucm.upgrade_item(uinv, econ, &"hoe")) == 0, "hoe -> copper upgrade succeeds")
	_check(uinv.get_count(&"hoe") == 0 and uinv.get_count(&"copper_hoe") == 1, "upgrade swapped tool item exactly")
	_check(uinv.get_selected_item_id() == &"copper_hoe", "upgraded tool occupies the selected slot")
	_check(int(econ.call("get_money")) == 40, "upgrade charged exactly 60g (money=40)")
	_check(int(ucm.upgrade_item(uinv, econ, &"hoe")) == FarmingManager.Result.WRONG_TOOL, "upgrade requires the selected tool (base mismatch rejected)")
	_check(int(ucm.upgrade_item(uinv, econ, &"copper_hoe")) == FarmingManager.Result.INSUFFICIENT_FUNDS, "tier-2 upgrade rejected when broke")
	_check(uinv.get_count(&"copper_hoe") == 1 and int(econ.call("get_money")) == 40, "insufficient-funds upgrade changed nothing")
	econ.earn_money(200)
	_check(int(ucm.upgrade_item(uinv, econ, &"copper_hoe")) == 0, "copper -> steel upgrade succeeds")
	_check(uinv.get_count(&"steel_hoe") == 1 and int(econ.call("get_money")) == 90, "tier-2 charged exactly 150g (money=90)")
	_check(ucm.get_upgrade_offer(uinv).is_empty(), "no offer beyond max tier")
	uinv.free()
	econ.free()
	ucm.free()

	# --- Phase F1 energy snapshot compatibility ---
	var probe := Player.new()
	probe.energy = 37
	var psnap: Dictionary = probe.get_snapshot()
	_check(int(psnap.get("energy", -1)) == 37, "player snapshot carries energy")
	_check(probe.validate_snapshot(psnap), "energy snapshot validates")
	var legacy_snap := {"position": [100.0, 100.0], "facing": "down"}
	_check(probe.validate_snapshot(legacy_snap), "legacy snapshot without energy still validates")
	var bad_energy := {"position": [100.0, 100.0], "facing": "down", "energy": 150}
	_check(not probe.validate_snapshot(bad_energy), "energy above max rejected")
	var bad_energy_type := {"position": [100.0, 100.0], "facing": "down", "energy": "full"}
	_check(not probe.validate_snapshot(bad_energy_type), "non-numeric energy rejected")
	probe.free()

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
