extends Node
## Persistence stress probe: save/load roundtrips, slot handling,
## corruption safety, legacy compatibility, autosave behaviour.
## Run: godot --headless --path . res://tests/test_qa_save.tscn

const SLOT := "user://qa_test/slot_a.json"

var _checks := 0
var _failures := 0
var _main: Node
var _farm: Node
var _grid: Node
var _dc: Node
var _economy: Node
var _player: Node2D
var _inv: PlayerInventory
var _saver: Node
var _animals: Node
var _objective: Node


func _check(condition: bool, label: String) -> void:
	_checks += 1
	if condition:
		print("PASS: ", label)
	else:
		_failures += 1
		print("FAIL: ", label)
		push_error("FAIL: " + label)


func _sleep(sec: float) -> void:
	await get_tree().create_timer(sec).timeout


func _cell(cell: Vector2i) -> Dictionary:
	return _grid.call("get_cell", cell)


func _ready() -> void:
	var dir := DirAccess.open("user://")
	if dir != null and not dir.dir_exists("qa_test"):
		dir.make_dir("qa_test")
	_main = (load("res://scenes/main/Main.tscn") as PackedScene).instantiate()
	add_child(_main)
	await get_tree().process_frame
	await get_tree().process_frame
	_farm = _main.get_node_or_null("Farm")
	_grid = _farm.get_node_or_null("FarmGrid")
	_dc = _farm.get_node_or_null("DayCycleManager")
	_economy = _farm.get_node_or_null("EconomyManager")
	_animals = _farm.get_node_or_null("AnimalManager")
	_objective = _farm.get_node_or_null("ObjectiveManager")
	_saver = _main.get_node_or_null("SaveService")
	_player = GameManager.get_local_player() as Node2D
	_inv = _player.get_node_or_null("PlayerInventory") as PlayerInventory if _player != null else null
	_check(_saver != null and _player != null, "save world boots")
	if _saver == null or _player == null:
		_finish()
		return

	# Progress the state: tilled+watered carrot, partial stacks, egg
	# ready (petted), tree planted, day 37 rainy spring.
	_economy.call("load_snapshot", {"money": 777})
	_player.set("energy", 42)
	_player.global_position = Vector2(300, 200)
	var snap0: Dictionary = _grid.call("get_snapshot")
	var size: Array = snap0.get("grid_size", [40, 23])
	var soil: Array = []
	var grass: Array = []
	for y in int(size[1]):
		for x in int(size[0]):
			var cell := Vector2i(x, y)
			var data: Dictionary = _grid.call("get_cell", cell)
			if int(data.get("terrain", 0)) == 1 and str(data.get("crop_id", "")).is_empty() \
					and bool(_grid.call("is_farmable", cell)):
				soil.append(cell)
			elif int(data.get("terrain", 0)) != 1 and int(data.get("terrain", 0)) != 4 \
					and str(data.get("tree_id", "")).is_empty() \
					and str(data.get("crop_id", "")).is_empty():
				grass.append(cell)
	if _grid.get("database") == null and _inv != null:
		_grid.set("database", _inv.database)
	if soil.size() >= 2 and not grass.is_empty():
		var c0: Vector2i = soil[0]
		print("DIAG save setup: till=%d plant=%d water=%d tree=%d cell=%s" % [
			int(_grid.call("till_cell", c0)), int(_grid.call("plant_crop", c0, &"carrot")),
			int(_grid.call("water_cell", c0)), int(_grid.call("plant_tree", grass[0], &"apple_tree", 30)),
			str(c0)])
		print("DIAG save setup cell after: %s" % str(_cell(c0)))
	_disc_setup(soil[0] if not soil.is_empty() else Vector2i(0, 0))
	_inv.call("clear")
	_inv.call("add_item", &"hoe", 1)
	_inv.call("add_item", &"carrot", 7)
	_inv.call("add_item", &"egg", 3)
	_inv.select_slot(2)
	_dc.call("load_snapshot", {"day": 37, "minutes": 500, "weather": 2})
	await _sleep(0.4)

	var expected_cell: Dictionary = _cell(soil[0]) if not soil.is_empty() else {}
	var expected_inv: Dictionary = _inv.get_snapshot()
	var expected_money := int(_economy.call("get_money"))
	var expected_day := int(_dc.call("get_day"))
	var expected_weather := int(_dc.call("get_weather"))
	var expected_pos := _player.global_position
	var expected_energy := int(_player.get("energy"))
	var expected_chicken: Dictionary = _animals.call("get_chicken", &"chicken_0")

	_check(bool(_saver.call("save_game", SLOT)), "manual save writes slot")
	_check(String(SaveService.peek_save_kind(SLOT)) == "single", "slot kind is single")
	var meta: Dictionary = SaveService.peek_slot_preview(SLOT)
	_check(int(meta.get("day", -1)) == expected_day and int(meta.get("money", -1)) == expected_money,
		"slot preview day/money match (%s)" % str(meta))

	# Mutate everything, then load back and compare.
	_economy.call("load_snapshot", {"money": 5})
	_dc.call("load_snapshot", {"day": 90, "minutes": 100, "weather": 0})
	_inv.call("clear")
	_player.set("energy", 3)
	_player.global_position = Vector2(100, 100)
	_check(bool(_saver.call("load_game", SLOT)), "load_game roundtrip")
	await _sleep(0.4)
	_check(int(_economy.call("get_money")) == expected_money, "money restored (%d)" % expected_money)
	_check(int(_dc.call("get_day")) == expected_day and int(_dc.call("get_weather")) == expected_weather,
		"day/weather restored (day=%d weather=%d)" % [expected_day, expected_weather])
	_check(int(_indirect_energy()) == expected_energy, "energy restored (%d)" % expected_energy)
	# Player pos restored via snapshot (allow 1px tolerance).
	_check(_player.global_position.distance_to(expected_pos) < 1.5,
		"player position restored (%s)" % str(_player.global_position))
	var restored_inv: Dictionary = _inv.get_snapshot()
	_check(str(JSON.stringify(restored_inv)) == str(JSON.stringify(expected_inv)),
		"inventory snapshot byte-identical after load")
	var restored_cell: Dictionary = _cell(soil[0]) if not soil.is_empty() else {}
	print("DIAG save restored cell (%s): %s expected_crop_cell=%s" % [str(soil[0]) if not soil.is_empty() else "none", str(restored_cell), str(expected_cell)])
	_check(str(restored_cell.get("crop_id", "")) == "carrot"
		and bool(restored_cell.get("tilled", false)),
		"grid cell restored (carrot planted, tilled)")
	var restored_chicken: Dictionary = _animals.call("get_chicken", &"chicken_0")
	_check(bool(restored_chicken.get("egg_ready", false)) == bool(expected_chicken.get("egg_ready", false)),
		"chicken egg state restored (ready=%s)" % str(restored_chicken.get("egg_ready", false)))

	# Corruption safety: garbage / truncated / wrong-version files.
	var money_keep := int(_economy.call("get_money"))
	_write_file(SLOT + ".bad", "this is not json{{{")
	_check(not bool(_saver.call("load_game", SLOT + ".bad")), "garbage save rejected")
	_check(int(_economy.call("get_money")) == money_keep, "state untouched after garbage load")
	var good_text := _read_file(SLOT)
	_write_file(SLOT + ".trunc", good_text.substr(0, 60))
	_check(not bool(_saver.call("load_game", SLOT + ".trunc")), "truncated save rejected")
	var env: Dictionary = JSON.parse_string(good_text)
	env["version"] = 99
	_write_file(SLOT + ".v99", JSON.stringify(env))
	_check(not bool(_saver.call("load_game", SLOT + ".v99")), "future-version save rejected")
	_check(not bool(_saver.call("load_game", "user://qa_test/missing.json")), "missing save rejected cleanly")

	# Legacy compatibility: strip F4+ keys and animal state.
	var legacy: Dictionary = JSON.parse_string(good_text)
	var cells: Dictionary = (legacy["farm_grid"] as Dictionary)["cells"]
	for key in cells.keys():
		var cell_data: Dictionary = (cells[key] as Dictionary).duplicate()
		for opt_key in ["quality", "fertilized", "tree_id", "tree_stage", "fruit_ready", "last_fruit_day"]:
			cell_data.erase(opt_key)
		cells[key] = cell_data
	legacy.erase("animals")
	legacy.erase("oliver_memory")
	var legacy_path := "user://qa_test/legacy.json"
	_write_file(legacy_path, JSON.stringify(legacy))
	_economy.call("load_snapshot", {"money": 1})
	_check(bool(_saver.call("load_game", legacy_path)), "legacy-shaped save loads")
	var legacy_cell: Dictionary = _cell(soil[0]) if not soil.is_empty() else {}
	_check(str(legacy_cell.get("crop_id", "")) == "carrot"
		and int(legacy_cell.get("quality", -1)) == 0,
		"legacy grid defaults applied (quality=%d)" % int(legacy_cell.get("quality", -1)))

	# Autosave: day advance writes the session slot; manual save after
	# autosave stays consistent (day never goes backwards in file).
	_saver.set("current_slot_path", SLOT)
	var day_before := int(_dc.call("get_day"))
	_dc.call("advance_to_next_day")
	await _sleep(0.6)
	var after_auto: Dictionary = SaveService.peek_slot_preview(SLOT)
	_check(int(after_auto.get("day", -1)) == day_before + 1,
		"autosave wrote advanced day (%s)" % str(after_auto))
	_check(bool(_saver.call("save_game")), "manual save after autosave OK")
	var after_manual: Dictionary = SaveService.peek_slot_preview(SLOT)
	_check(int(after_manual.get("day", -1)) == day_before + 1,
		"manual save consistent with autosave day")

	# Slot lifecycle: has_save + delete.
	_check(bool(SaveService.has_save_file(SLOT)), "has_save_file true for slot")
	DirAccess.remove_absolute(_globalize(SLOT))
	_check(not SaveService.has_save_file(SLOT), "deleted slot reports missing")
	_finish()


func _disc_setup(_cell: Vector2i) -> void:
	# Pet chicken_0 via local player teleport (SP direct path).
	var ch: Dictionary = _animals.call("get_chicken", &"chicken_0")
	_player.global_position = (ch["pos"] as Vector2) + Vector2(-8, 0)
	_player.set("_facing", &"right")
	_animals.call("pet_chicken", _player, &"chicken_0")
	# Produce egg via DayCycle day_advanced consumption by loading a
	# snapshot for the next day (animals convert petted -> egg_ready).
	_dc.call("load_snapshot", {"day": 38, "minutes": 360, "weather": 2})


func _indirect_energy() -> int:
	return int(_player.get("energy"))


func _write_file(path: String, text: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_string(text)
		f.close()


func _read_file(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	var t := f.get_as_text()
	f.close()
	return t


func _globalize(path: String) -> String:
	return ProjectSettings.globalize_path(path)


func _finish() -> void:
	print("TEST-QA-SAVE %s (%d/%d checks)" % [
		"PASS" if _failures == 0 else "FAIL", _checks - _failures, _checks])
	get_tree().quit(0 if _failures == 0 else 1)
