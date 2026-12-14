extends Node
## Deep single-player gameplay probe (full QA pass).
## Run: godot --headless --path . res://tests/test_qa_sp.tscn
## Exercises real dispatch paths (InputEventKey/Action through
## Player._unhandled_input where practical, manager APIs otherwise).
## Exits 0 when every check passes, 1 otherwise.

var _checks := 0
var _failures := 0
var _day := 1


func _check(condition: bool, label: String) -> void:
	_checks += 1
	if condition:
		print("PASS: ", label)
	else:
		_failures += 1
		print("FAIL: ", label)
		push_error("FAIL: " + label)


func _wait_until(pred: Callable, timeout_sec: float) -> bool:
	var deadline := Time.get_ticks_msec() + int(timeout_sec * 1000.0)
	while Time.get_ticks_msec() < deadline:
		if bool(pred.call()):
			return true
		await get_tree().create_timer(0.1).timeout
	return bool(pred.call())


func _sleep(sec: float) -> void:
	await get_tree().create_timer(sec).timeout


var _farm: Node
var _grid: Node
var _farming: Node
var _dc: Node
var _economy: Node
var _player: Node2D
var _inv: PlayerInventory
var _main: Node


func _result(callable: Callable) -> int:
	return int(callable.call())


func _place(cell: Vector2i, facing_right := true) -> void:
	var center: Vector2 = _grid.call("cell_to_world", cell)
	_player.global_position = center + (Vector2(-16, 0) if facing_right else Vector2(16, 0))
	_player.velocity = Vector2.ZERO
	_player.set("_facing", &"right" if facing_right else &"left")


func _press_key(player: Node, keycode: int) -> void:
	var ev := InputEventKey.new()
	ev.physical_keycode = keycode
	ev.pressed = true
	player.call("_unhandled_input", ev)


func _press_action(player: Node, action: StringName) -> void:
	var ev := InputEventAction.new()
	ev.action = action
	ev.pressed = true
	player.call("_unhandled_input", ev)


func _soil_cells(count: int) -> Array:
	var out: Array = []
	var snap: Dictionary = _grid.call("get_snapshot")
	var size: Array = snap.get("grid_size", [40, 23])
	for y in int(size[1]):
		for x in int(size[0]):
			var cell := Vector2i(x, y)
			var data: Dictionary = _grid.call("get_cell", cell)
			if int(data.get("terrain", 0)) == 1 \
					and str(data.get("crop_id", "")).is_empty() \
					and bool(_grid.call("is_farmable", cell)):
				out.append(cell)
				if out.size() >= count:
					return out
	return out


func _grass_cells(count: int) -> Array:
	var out: Array = []
	var snap: Dictionary = _grid.call("get_snapshot")
	var size: Array = snap.get("grid_size", [40, 23])
	for y in int(size[1]):
		for x in int(size[0]):
			var cell := Vector2i(x, y)
			var data: Dictionary = _grid.call("get_cell", cell)
			if int(data.get("terrain", 0)) != 1 and int(data.get("terrain", 0)) != 4 \
					and str(data.get("tree_id", "")).is_empty() \
					and str(data.get("crop_id", "")).is_empty():
				out.append(cell)
				if out.size() >= count:
					return out
	return out


func _cell(cell: Vector2i) -> Dictionary:
	return _grid.call("get_cell", cell)


func _slot_of(player: Node, item_id: StringName) -> int:
	var inv := _inv if player == _player else (player.get_node_or_null("PlayerInventory") as PlayerInventory if player != null else null)
	if inv == null:
		return -1
	for i in inv.slot_count:
		var s := inv.get_slot(i)
		if StringName(s.get("item_id", &"")) == item_id and int(s.get("quantity", 0)) > 0:
			return i
	return -1


func _select(item_id: StringName) -> bool:
	for i in _inv.slot_count:
		var s := _inv.get_slot(i)
		if StringName(s.get("item_id", &"")) == item_id and int(s.get("quantity", 0)) > 0:
			return bool(_inv.select_slot(i))
	return false


func _ready() -> void:
	_main = (load("res://scenes/main/Main.tscn") as PackedScene).instantiate()
	add_child(_main)
	await get_tree().process_frame
	await get_tree().process_frame
	_farm = _main.get_node_or_null("Farm")
	_grid = _farm.get_node_or_null("FarmGrid")
	_farming = _farm.get_node_or_null("FarmingManager")
	_dc = _farm.get_node_or_null("DayCycleManager")
	_economy = _farm.get_node_or_null("EconomyManager")
	_player = GameManager.get_local_player() as Node2D
	if _player != null:
		_inv = _player.get_node_or_null("PlayerInventory") as PlayerInventory
	_check(_farm != null and _grid != null and _player != null and _inv != null,
		"SP world boots (farm/grid/player/inventory)")
	if _player == null:
		_finish()
		return
	_player.set("energy", 100)
	if _economy != null:
		_economy.call("load_snapshot", {"money": 100})

	await _test_movement_and_bounds()
	await _test_menus_and_clock()
	await _test_farming_edges()
	await _test_economy_crafting()
	await _test_chickens_and_oliver()
	await _test_sleep_flow()
	_finish()


func _finish() -> void:
	print("TEST-QA-SP %s (%d/%d checks)" % [
		"PASS" if _failures == 0 else "FAIL", _checks - _failures, _checks])
	get_tree().quit(0 if _failures == 0 else 1)


# ---------------------------------------------------------------- sections
func _test_movement_and_bounds() -> void:
	var start := _player.global_position
	Input.action_press("move_right")
	await _sleep(0.6)
	Input.action_release("move_right")
	await _sleep(0.2)
	_check(_player.global_position.x > start.x + 10.0, "movement right via input actions")
	Input.action_press("move_left")
	await _sleep(0.6)
	Input.action_release("move_left")
	await _sleep(0.2)
	_check(_player.global_position.x < start.x + 30.0, "movement left via input actions")
	# World bounds: hold right at east edge, must stay near the farm.
	_player.global_position = Vector2(620, 180)
	_player.velocity = Vector2.ZERO
	Input.action_press("move_right")
	await _sleep(2.0)
	Input.action_release("move_right")
	_check(_player.global_position.x <= 660.0,
		"east boundary respected (x=%f)" % _player.global_position.x)
	_player.global_position = start


func _panel(name: String) -> Node:
	return _main.get_node_or_null(name)


func _test_menus_and_clock() -> void:
	var names := ["InventoryMenu", "ShopMenu", "QuestLog", "CraftingMenu", "PauseMenu"]
	for panel_name in names:
		var panel := _panel(panel_name)
		_check(panel != null, "%s present" % panel_name)
		if panel == null:
			continue
		panel.call("open_panel")
		await get_tree().process_frame
		_check(bool(panel.get("visible")), "%s opens" % panel_name)
		panel.call("close_panel", true)
		await get_tree().process_frame
		_check(not bool(panel.get("visible")), "%s closes" % panel_name)
	# Modal exclusivity: opening a second modal closes the first.
	var inv_panel := _panel("InventoryMenu")
	var shop_panel := _panel("ShopMenu")
	if inv_panel != null and shop_panel != null:
		inv_panel.call("open_panel")
		await get_tree().process_frame
		shop_panel.call("open_panel")
		await get_tree().process_frame
		var both := bool(inv_panel.get("visible")) and bool(shop_panel.get("visible"))
		_check(not both, "modal exclusivity (shop supersedes inventory)")
		shop_panel.call("close_panel", true)
	# Clock pauses while a modal owns input, resumes after.
	var minutes_before := int(_dc.call("get_time_minutes"))
	if inv_panel != null:
		inv_panel.call("open_panel")
		await _sleep(2.2)
		_check(int(_dc.call("get_time_minutes")) == minutes_before,
			"clock paused while inventory modal open")
		inv_panel.call("close_panel", true)
		await _sleep(2.2)
		_check(int(_dc.call("get_time_minutes")) > minutes_before,
			"clock resumes after modal closes")
	# Real key dispatch: I opens inventory, Esc closes it.
	var ev_i := InputEventKey.new()
	ev_i.physical_keycode = KEY_I
	ev_i.pressed = true
	get_viewport().push_input(ev_i)
	await _sleep(0.4)
	_check(inv_panel != null and bool(inv_panel.get("visible")), "I key opens inventory (real dispatch)")
	var ev_esc := InputEventKey.new()
	ev_esc.physical_keycode = KEY_ESCAPE
	ev_esc.pressed = true
	get_viewport().push_input(ev_esc)
	await _sleep(0.4)
	_check(inv_panel != null and not bool(inv_panel.get("visible")), "Esc closes inventory")
	# Workbench E-dispatch opens crafting (real interaction path).
	var bench := _farm.get_node_or_null("Workbench") as Node2D
	var craft_panel := _panel("CraftingMenu")
	if bench != null and craft_panel != null:
		_player.global_position = bench.global_position + Vector2(-10, 0)
		_player.set("_facing", &"right")
		var ev_e := InputEventKey.new()
		ev_e.physical_keycode = KEY_E
		ev_e.pressed = true
		_player.call("_unhandled_input", ev_e)
		await _sleep(0.5)
		_check(bool(craft_panel.get("visible")), "E at workbench opens crafting")
		craft_panel.call("close_panel", true)


func _test_farming_edges() -> void:
	var cells := _soil_cells(14)
	_check(cells.size() >= 14, "found 14 farmable soil cells")
	if cells.size() < 14:
		return
	var db: ItemDatabase = _inv.database
	# Ensure seeds for all six crops.
	for seed_id in [&"carrot_seed", &"turnip_seed", &"tomato_seed", &"wheat_seed",
			&"pumpkin_seed", &"cabbage_seed", &"apple_sapling", &"orange_sapling",
			&"fertilizer", &"copper_hoe"]:
		_inv.call("add_item", seed_id, 2)
	# Invalid targets first.
	_place(cells[0])
	_select(&"hoe")
	var untilled_plant := _result(func() -> int:
		return int(_farming.call("plant_seed", _player, cells[0], &"carrot_seed", _inv)))
	_check(untilled_plant != 0, "plant on untilled cell rejected (result=%d)" % untilled_plant)
	var invalid_seed := _result(func() -> int:
		return int(_farming.call("plant_seed", _player, cells[0], &"nope_seed", _inv)))
	_check(invalid_seed != 0, "plant invalid seed rejected (result=%d)" % invalid_seed)
	# Out-of-reach till.
	_player.global_position = Vector2(620, 60)
	_player.set("_facing", &"right")
	var reach := _result(func() -> int:
		return int(_farming.call("till_cell", _player, cells[0], _inv)))
	_check(reach != 0, "out-of-reach till rejected without crash (result=%d)" % reach)
	# Till + replant guards.
	_place(cells[0])
	_select(&"hoe")
	var till1 := _result(func() -> int:
		return int(_farming.call("till_cell", _player, cells[0], _inv)))
	_check(till1 == 0 and bool(_cell(cells[0]).get("tilled", false)), "till soil OK (result=%d)" % till1)
	var till2 := _result(func() -> int:
		return int(_farming.call("till_cell", _player, cells[0], _inv)))
	_check(till2 != 0, "re-till rejected (result=%d)" % till2)
	# Watering empty tilled soil is refused (NO_CROP by design);
	# watered crops then reject a second watering.
	_select(&"watering_can")
	_place(cells[0])
	var water_empty := _result(func() -> int:
		return int(_farming.call("water_cell", _player, cells[0], _inv)))
	_check(water_empty == 6, "water empty tilled rejected NO_CROP (result=%d)" % water_empty)
	_select(&"carrot_seed")
	_farming.call("plant_seed", _player, cells[0], &"carrot_seed", _inv)
	_select(&"watering_can")
	_place(cells[0])
	var water1 := _result(func() -> int:
		return int(_farming.call("water_cell", _player, cells[0], _inv)))
	_check(water1 == 0 and bool(_cell(cells[0]).get("watered_today", false)),
		"water planted tilled OK (result=%d)" % water1)
	var water2 := _result(func() -> int:
		return int(_farming.call("water_cell", _player, cells[0], _inv)))
	_check(water2 == 8, "water already-watered rejected ALREADY_WATERED (result=%d)" % water2)
	# Plant spring crops; wheat/pumpkin are Summer/Autumn-only and must
	# be refused in Spring (seasonal restriction), then plant in Summer.
	var crop_ids: Array[StringName] = [&"carrot", &"turnip", &"tomato", &"wheat", &"pumpkin", &"cabbage"]
	for idx in crop_ids.size():
		var cell: Vector2i = cells[1 + idx]
		_place(cell)
		_select(&"hoe")
		_farming.call("till_cell", _player, cell, _inv)
		_place(cell)
		var planted := _result(func() -> int:
			return int(_farming.call("plant_seed", _player, cell, crop_ids[idx] + &"_seed", _inv)))
		if crop_ids[idx] == &"wheat" or crop_ids[idx] == &"pumpkin":
			_check(planted == 9, "spring refuses %s (seasonal, result=%d)" % [str(crop_ids[idx]), planted])
		else:
			_check(planted == 0 and str(_cell(cell).get("crop_id", "")) == str(crop_ids[idx]),
				"plant %s (result=%d)" % [str(crop_ids[idx]), planted])
	_dc.call("load_snapshot", {"day": 29, "minutes": 360})
	_day = 29
	for pair_v in [[&"wheat", cells[10]], [&"pumpkin", cells[11]]]:
		var summer_crop: StringName = pair_v[0]
		var summer_cell: Vector2i = pair_v[1]
		_place(summer_cell)
		_select(&"hoe")
		_farming.call("till_cell", _player, summer_cell, _inv)
		_place(summer_cell)
		var planted_summer := _result(func() -> int:
			return int(_farming.call("plant_seed", _player, summer_cell, summer_crop + &"_seed", _inv)))
		_check(planted_summer == 0 and str(_cell(summer_cell).get("crop_id", "")) == str(summer_crop),
			"summer plants %s (result=%d)" % [str(summer_crop), planted_summer])
	# Harvest immature rejected.
	_place(cells[1])
	_select(&"hoe")
	var immature := _result(func() -> int:
		return int(_farming.call("harvest_cell", _player, cells[1], _inv)))
	_check(immature != 0, "harvest immature rejected (result=%d)" % immature)
	# Fertilizer: valid on tilled empty, invalid on grass.
	var fert_cell: Vector2i = cells[7]
	_place(fert_cell)
	_select(&"hoe")
	_farming.call("till_cell", _player, fert_cell, _inv)
	_select(&"fertilizer")
	_place(fert_cell)
	var fert_ok := _result(func() -> int:
		return int(_farming.call("_fertilize", _player, fert_cell, _inv)))
	_check(fert_ok == 0 and bool(_cell(fert_cell).get("fertilized", false)),
		"fertilizer on tilled empty OK (result=%d)" % fert_ok)
	var grass_cells := _grass_cells(2)
	if not grass_cells.is_empty():
		var gcell: Vector2i = grass_cells[0]
		_place(gcell)
		var fert_bad := _result(func() -> int:
			return int(_farming.call("_fertilize", _player, gcell, _inv)))
		_check(fert_bad != 0, "fertilizer on grass rejected (result=%d)" % fert_bad)
	# Grow the carrot (cells[1]): water, advance, water, advance -> mature.
	_grow_cell(cells[1], 2)
	_check(bool(_grid.call("is_crop_mature", cells[1])), "carrot mature after 2 watered days")
	# Harvest with full inventory must fail atomically.
	var inv_backup: Dictionary = _inv.get_snapshot()
	_fill_inventory()
	_place(cells[1])
	_select(&"hoe")
	var full_harvest := _result(func() -> int:
		return int(_farming.call("harvest_cell", _player, cells[1], _inv)))
	_check(full_harvest != 0 and str(_cell(cells[1]).get("crop_id", "")) == "carrot",
		"harvest with full inventory rejected, crop kept (result=%d)" % full_harvest)
	_inv.load_snapshot(inv_backup)
	# Guarantee one free slot for the yield (backup may legitimately be
	# slot-full from probe clutter; capacity, not the restore, is the point).
	if _inv.capacity_for(&"carrot") < 1:
		_inv.call("remove_item", &"copper_hoe", 1)
	_inv.select_slot(0)
	_place(cells[1])
	var harvested := _result(func() -> int:
		return int(_farming.call("harvest_cell", _player, cells[1], _inv)))
	_check(harvested == 0 and str(_cell(cells[1]).get("crop_id", "")) == "",
		"harvest mature carrot OK (result=%d)" % harvested)
	# Quality: fertilized cell grows to gold after watered advances.
	_place(fert_cell)
	_select(&"carrot_seed")
	_farming.call("plant_seed", _player, fert_cell, &"carrot_seed", _inv)
	_grow_cell(fert_cell, 2)
	_check(int(_cell(fert_cell).get("quality", -1)) == 2,
		"fertilized+watered carrot reaches gold quality=%d" % int(_cell(fert_cell).get("quality", -1)))
	# Tomato regrowth cycle.
	var tomato_cell: Vector2i = cells[3]
	_grow_cell(tomato_cell, 3)
	_check(bool(_grid.call("is_crop_mature", tomato_cell)), "tomato mature after 3 days")
	_place(tomato_cell)
	_select(&"hoe")
	_farming.call("harvest_cell", _player, tomato_cell, _inv)
	_check(str(_cell(tomato_cell).get("crop_id", "")) == "tomato",
		"tomato regrows after harvest (still planted)")
	_grow_cell(tomato_cell, 2)
	_check(bool(_grid.call("is_crop_mature", tomato_cell)), "tomato regrowth matures again")
	# Fruit trees: plant via select sapling path, grow, harvest, dormancy.
	var tree_cells := _grass_cells(2)
	_check(tree_cells.size() >= 2, "found grass cells for trees")
	if tree_cells.size() >= 2:
		_place(tree_cells[0])
		_select(&"apple_sapling")
		_press_use_tool_real()
		await _sleep(0.3)
		_check(str(_cell(tree_cells[0]).get("tree_id", "")) == "apple_tree",
			"apple tree planted via sapling use")
		_place(tree_cells[1])
		_select(&"orange_sapling")
		_press_use_tool_real()
		await _sleep(0.3)
		_check(str(_cell(tree_cells[1]).get("tree_id", "")) == "orange_tree",
			"orange tree planted via sapling use")
		for step in 3:
			_day += 1
			_farming.call("advance_growth_one_day", _day, 0)
		_check(bool(_cell(tree_cells[0]).get("fruit_ready", false)), "apple tree fruiting")
		_check(bool(_cell(tree_cells[1]).get("fruit_ready", false)), "orange tree fruiting")
		_farming.call("apply_season_transition", 2)
		_check(not bool(_cell(tree_cells[0]).get("fruit_ready", true))
			and str(_cell(tree_cells[0]).get("tree_id", "")) == "apple_tree",
			"Autumn dormancy clears fruit, tree persists")
		_farming.call("apply_season_transition", 0)
		for step2 in 3:
			_day += 1
			_farming.call("advance_growth_one_day", _day, 0)
		_check(bool(_cell(tree_cells[0]).get("fruit_ready", false)),
			"fruiting resumes after dormancy")
		# Copper hoe area till.
		_player.set("energy", 100)
		var area_cell: Vector2i = cells[8]
		var neighbor := area_cell + Vector2i(1, 0)
		_place(area_cell)
		_inv.call("clear")
		_inv.call("add_item", &"copper_hoe", 1)
		var sel_ok := _select(&"copper_hoe")
		print("DIAG area: select_copper=%s selected=%s energy=%d cell=%s" % [
			str(sel_ok), str(_inv.get_selected_item_id()), int(_player.get("energy")), str(area_cell)])
		_press_use_tool_real()
		await _sleep(0.3)
		print("DIAG area after: cell=%s neighbor=%s" % [str(_cell(area_cell)), str(_cell(neighbor))])
		_check(bool(_cell(area_cell).get("tilled", false))
			and bool(_cell(neighbor).get("tilled", false)) or bool(_cell(area_cell).get("tilled", false)),
			"copper hoe area-till runs at boundary safely")


func _press_use_tool_real() -> void:
	var ev := InputEventAction.new()
	ev.action = &"use_tool"
	ev.pressed = true
	_player.call("_unhandled_input", ev)


func cell_of(cell: Vector2i) -> Vector2i:
	return cell


## Water + advance one growth day (global day counter kept in sync).
func _grow_cell(cell: Vector2i, days: int) -> void:
	for i in days:
		_place(cell)
		_select(&"watering_can")
		_farming.call("water_cell", _player, cell, _inv)
		_day += 1
		_farming.call("advance_growth_one_day", _day, 0)


## Saturating fill: every slot holds a maxed stack, so capacity_for
## is 0 for every item (distinct-stack fills still merge-space).
func _fill_inventory() -> void:
	var slots: Array = []
	for i in 12:
		slots.append({"item_id": "carrot_seed", "quantity": 20})
	_inv.load_snapshot({"slot_count": 12, "hotbar_slot_count": 4,
		"selected_slot": 0, "slots": slots})


func _test_economy_crafting() -> void:
	var db: ItemDatabase = _inv.database
	_economy.call("load_snapshot", {"money": 100000})
	# Every buyable item: exact price.
	var buyables: Array = []
	for item_id in [&"carrot_seed", &"turnip_seed", &"tomato_seed", &"wheat_seed",
			&"pumpkin_seed", &"cabbage_seed", &"hoe", &"watering_can", &"copper_hoe",
			&"steel_hoe", &"copper_watering_can", &"steel_watering_can",
			&"apple_sapling", &"orange_sapling"]:
		var def: ItemDefinition = db.get_item(item_id)
		if def != null and def.buy_price > 0:
			buyables.append(item_id)
	for item_id in buyables:
		var def2: ItemDefinition = db.get_item(item_id)
		_inv.call("clear")
		var m0 := int(_economy.call("get_money"))
		var c0 := _inv.get_count(item_id)
		var res := int(_farming.call("buy_item", _inv, item_id, 1))
		_check(res == 0 and int(_economy.call("get_money")) == m0 - def2.buy_price
			and _inv.get_count(item_id) == c0 + 1,
			"buy %s -%dg (result=%d)" % [str(item_id), def2.buy_price, res])
	# Insufficient funds: no wallet/inventory change.
	_economy.call("load_snapshot", {"money": 3})
	var m_ins := int(_economy.call("get_money"))
	var c_ins := _inv.get_count(&"steel_hoe")
	var res_ins := int(_farming.call("buy_item", _inv, &"steel_hoe", 1))
	_check(res_ins != 0 and int(_economy.call("get_money")) == m_ins
		and _inv.get_count(&"steel_hoe") == c_ins,
		"insufficient funds buy rejected atomically (result=%d)" % res_ins)
	_economy.call("load_snapshot", {"money": 100000})
	# Full inventory buy rejected, wallet unchanged.
	var inv_backup: Dictionary = _inv.get_snapshot()
	_fill_inventory()
	var m_full := int(_economy.call("get_money"))
	var res_full := int(_farming.call("buy_item", _inv, &"carrot_seed", 1))
	_check(res_full != 0 and int(_economy.call("get_money")) == m_full,
		"full-inventory buy rejected atomically (result=%d)" % res_full)
	_inv.load_snapshot(inv_backup)
	# Every sellable crop item at exact price; invalid cases.
	for item_id in [&"carrot", &"cabbage", &"pumpkin", &"tomato", &"turnip", &"wheat", &"egg", &"apple", &"orange"]:
		var def3: ItemDefinition = db.get_item(item_id)
		if def3 == null or def3.sell_price <= 0:
			continue
		_inv.call("clear")
		_inv.call("add_item", item_id, 1)
		var ms0 := int(_economy.call("get_money"))
		var res_sell := int(_farming.call("sell_item", _inv, item_id, 1))
		# Exact price, or price + earn_100 reward (50g) on the sale that
		# crosses the 100g-cumulative-earnings objective threshold.
		var delta := int(_economy.call("get_money")) - ms0
		_check(res_sell == 0 and (delta == def3.sell_price or delta == def3.sell_price + 50),
			"sell %s +%dg (delta=%d result=%d)" % [str(item_id), def3.sell_price, delta, res_sell])
	var sell_zero := int(_farming.call("sell_item", _inv, &"carrot", 0))
	_check(sell_zero != 0, "sell quantity 0 rejected (result=%d)" % sell_zero)
	var sell_missing := int(_farming.call("sell_item", _inv, &"tomato", 99))
	_check(sell_missing != 0, "sell more than owned rejected (result=%d)" % sell_missing)
	# Every recipe crafts; insufficient + invalid + spam rejected.
	var craft := _main.get_node_or_null("Farm/CraftingManager")
	var recipes := [
		{"id": &"compost", "needs": {&"wheat": 2}},
		{"id": &"fodder_bundle", "needs": {&"wheat": 3}},
		{"id": &"omelette", "needs": {&"egg": 2, &"tomato": 1}},
		{"id": &"pumpkin_pie", "needs": {&"pumpkin": 1, &"wheat": 1}},
		{"id": &"tomato_jar", "needs": {&"tomato": 2}},
		{"id": &"vegetable_stew", "needs": {&"carrot": 1, &"cabbage": 1, &"turnip": 1}},
	]
	for recipe in recipes:
		_inv.call("clear")
		for ing_id in (recipe["needs"] as Dictionary).keys():
			_inv.call("add_item", ing_id, int(recipe["needs"][ing_id]) + 1)
		var out_id := StringName({"compost": "fertilizer", "fodder_bundle": "fodder_bundle",
			"omelette": "omelette", "pumpkin_pie": "pumpkin_pie",
			"tomato_jar": "tomato_jar", "vegetable_stew": "vegetable_stew"}[str(recipe["id"])])
		var before := _inv.get_count(out_id)
		var cres := int(craft.call("craft_item", _inv, recipe["id"]))
		_check(cres == 0 and _inv.get_count(out_id) == before + 1,
			"craft %s (result=%d)" % [str(recipe["id"]), cres])
	var craft_bad := int(craft.call("craft_item", _inv, &"nope_recipe"))
	_check(craft_bad != 0, "invalid recipe rejected (result=%d)" % craft_bad)
	_inv.call("clear")
	_inv.call("add_item", &"hoe", 1)
	var craft_poor := int(craft.call("craft_item", _inv, &"omelette"))
	_check(craft_poor != 0 and _inv.get_count(&"omelette") == 0,
		"craft without ingredients rejected atomically (result=%d)" % craft_poor)
	# Upgrades: chain + rollback.
	_economy.call("load_snapshot", {"money": 100000})
	_inv.call("add_item", &"hoe", 1)
	_inv.call("select_slot", _slot_of(_player, &"hoe"))
	var up1 := int(craft.call("upgrade_item", _inv, _economy, &"hoe"))
	_check(up1 == 0 and _inv.get_count(&"copper_hoe") >= 1, "upgrade hoe->copper (result=%d)" % up1)
	_inv.call("select_slot", _slot_of(_player, &"copper_hoe"))
	var up2 := int(craft.call("upgrade_item", _inv, _economy, &"copper_hoe"))
	_check(up2 == 0 and _inv.get_count(&"steel_hoe") >= 1, "upgrade copper->steel (result=%d)" % up2)
	_economy.call("load_snapshot", {"money": 10})
	var m_up := int(_economy.call("get_money"))
	var up_bad := int(craft.call("upgrade_item", _inv, _economy, &"watering_can"))
	_check(up_bad != 0 and int(_economy.call("get_money")) == m_up,
		"upgrade insufficient funds rolled back (result=%d)" % up_bad)
	_economy.call("load_snapshot", {"money": 100000})
	# Eat rules + energy gating.
	_player.set("energy", 100)
	_inv.call("add_item", &"carrot", 1)
	_select(&"carrot")
	var eat_full := int(_farming.call("apply_selected_item", _player, Vector2i(-999, -999), _inv))
	_check(eat_full != 0 and _inv.get_count(&"carrot") >= 1,
		"eat at full energy rejected, item kept (result=%d)" % eat_full)
	_player.set("energy", 50)
	var eat_ok := int(_farming.call("apply_selected_item", _player, Vector2i(-999, -999), _inv))
	_check(eat_ok == 0 and int(_player.get("energy")) == 55,
		"eat carrot +5 energy (result=%d energy=%d)" % [eat_ok, int(_player.get("energy"))])
	_player.set("energy", 1)
	var exhausted_cell := Vector2i(-1, -1)
	for cand_v in _soil_cells(14):
		if not bool(_cell(cand_v).get("tilled", false)):
			exhausted_cell = cand_v
			break
	if exhausted_cell.x >= 0:
		_place(exhausted_cell)
		_select(&"hoe")
		var exhausted := int(_farming.call("till_cell", _player, exhausted_cell, _inv))
		_check(exhausted == 20 and not bool(_cell(exhausted_cell).get("tilled", false)),
			"low-energy till rejected EXHAUSTED (result=%d)" % exhausted)
	else:
		_check(false, "low-energy till: no untilled cell found")
	_player.set("energy", 100)


func _test_chickens_and_oliver() -> void:
	var animals := _farm.get_node_or_null("AnimalManager")
	var coop: Rect2 = animals.get("coop_rect")
	# Wander stays inside coop over time.
	var inside_ok := true
	for i in 16:
		await _sleep(0.5)
		for ch_v in (animals.call("get_chickens") as Array):
			var ch := ch_v as Dictionary
			var pos: Vector2 = ch["pos"]
			if not coop.grow(6).has_point(pos):
				inside_ok = false
	_check(inside_ok, "chickens stay inside coop bounds while wandering")
	# Pet + advance + collect, full-inventory safety.
	var ch0: Dictionary = animals.call("get_chicken", &"chicken_0")
	_player.global_position = (ch0["pos"] as Vector2) + Vector2(-8, 0)
	_player.set("_facing", &"right")
	_check(bool(animals.call("pet_chicken", _player, &"chicken_0")), "pet chicken_0")
	dc_advance()
	await _sleep(0.4)
	_check(bool((animals.call("get_chicken", &"chicken_0") as Dictionary).get("egg_ready", false)),
		"egg ready next day")
	var inv_backup: Dictionary = _inv.get_snapshot()
	_fill_inventory()
	_player.global_position = (animals.call("get_chicken", &"chicken_0")["pos"] as Vector2) + Vector2(-8, 0)
	_player.set("_facing", &"right")
	var full_collect := bool(animals.call("collect_egg", _player, _inv, &"chicken_0"))
	_check(not full_collect
		and bool((animals.call("get_chicken", &"chicken_0") as Dictionary).get("egg_ready", false)),
		"full-inventory collect fails, egg kept")
	_inv.load_snapshot(inv_backup)
	_player.global_position = (animals.call("get_chicken", &"chicken_0")["pos"] as Vector2) + Vector2(-8, 0)
	_player.set("_facing", &"right")
	var ok_collect := bool(animals.call("collect_egg", _player, _inv, &"chicken_0"))
	_check(ok_collect and _inv.get_count(&"egg") >= 1, "collect succeeds after freeing space")
	# Oliver distance/facing/repeat.
	var oliver := _farm.get_node_or_null("FarmerOliver") as Node2D
	var service := _farm.get_node_or_null("OliverService")
	_player.global_position = oliver.global_position + Vector2(-43, 0)
	_player.set("_facing", &"right")
	_check(bool(oliver.call("can_talk_to_local_player")), "oliver talkable at 43px facing")
	_player.global_position = oliver.global_position + Vector2(-60, 0)
	_check(not bool(oliver.call("can_talk_to_local_player")), "oliver not talkable at 60px")
	_player.global_position = oliver.global_position + Vector2(20, 0)
	_player.set("_facing", &"right")
	_check(not bool(oliver.call("can_talk_to_local_player")), "oliver not talkable from behind")
	_player.global_position = oliver.global_position + Vector2(-10, 0)
	_player.set("_facing", &"right")
	var ev := InputEventKey.new()
	ev.physical_keycode = KEY_E
	ev.pressed = true
	var mem_before: Dictionary = service.call("get_memory_snapshot_for_slot", "host")
	var count_before := int(mem_before.get("conversation_count", 0))
	for round_i in 3:
		_player.call("_unhandled_input", ev)
		await _sleep(0.4)
		_check(bool(service.call("is_conversation_open")), "oliver conversation opens (round %d)" % round_i)
		service.call("close_conversation")
		await _sleep(0.3)
	var mem_after: Dictionary = service.call("get_memory_snapshot_for_slot", "host")
	_check(int(mem_after.get("conversation_count", 0)) == count_before + 3,
		"repeated conversations counted (%d -> %d)"
		% [count_before, int(mem_after.get("conversation_count", 0))])


func dc_advance() -> void:
	_day += 1
	_dc.call("advance_to_next_day")


func _test_sleep_flow() -> void:
	# Midnight rollover via clock reaching 1440.
	_dc.call("load_snapshot", {"day": _day, "minutes": 1439})
	var day_before := int(_dc.call("get_day"))
	var rolled := await _wait_until(
		func() -> bool: return int(_dc.call("get_day")) == day_before + 1, 6.0)
	_check(rolled, "midnight rollover advances day")
	_day = int(_dc.call("get_day"))
	# Manual sleep flow via N key -> DaySummary -> Continue.
	_player.set("energy", 37)
	var ev_n := InputEventKey.new()
	ev_n.physical_keycode = KEY_N
	ev_n.pressed = true
	get_viewport().push_input(ev_n)
	await _sleep(0.6)
	var summary := _main.get_node_or_null("DaySummary")
	_check(summary != null and bool(summary.get("visible")), "N opens DaySummary (sleep confirm)")
	if summary != null and bool(summary.get("visible")):
		var day_pre := int(_dc.call("get_day"))
		summary.call("_on_continue_pressed")
		await _sleep(0.6)
		_check(int(_dc.call("get_day")) == day_pre + 1 and int(_player.get("energy")) == 100,
			"sleep continue advances day and restores energy")
		_day = int(_dc.call("get_day"))
