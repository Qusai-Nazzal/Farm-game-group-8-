extends SceneTree
## Persistent DayCycle clock tests (Phase F2).
## Run: godot --headless --path . --script res://tests/test_farming.gd
## Exits 0 when every check passes, 1 otherwise.

var _checks := 0
var _failures := 0

func _check(condition: bool, label: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL: " + label)
		print("FAIL: ", label)

func _col_eq(a: Color, b: Color) -> bool:
	return a.is_equal_approx(b)

func _init() -> void:
	# --- Daypart boundaries (must match hud.gd buckets exactly) ---
	_check(DayCycleManager.daypart_for_minutes(0) == 3, "00:00 is night bucket")
	_check(DayCycleManager.daypart_for_minutes(359) == 3, "05:59 is night bucket")
	_check(DayCycleManager.daypart_for_minutes(360) == 0, "06:00 is morning bucket")
	_check(DayCycleManager.daypart_for_minutes(719) == 0, "11:59 is morning bucket")
	_check(DayCycleManager.daypart_for_minutes(720) == 1, "12:00 is day bucket")
	_check(DayCycleManager.daypart_for_minutes(1079) == 1, "17:59 is day bucket")
	_check(DayCycleManager.daypart_for_minutes(1080) == 2, "18:00 is evening bucket")
	_check(DayCycleManager.daypart_for_minutes(1259) == 2, "20:59 is evening bucket")
	_check(DayCycleManager.daypart_for_minutes(1260) == 3, "21:00 is night bucket")
	_check(DayCycleManager.daypart_for_minutes(1439) == 3, "23:59 is night bucket")

	# --- Tint keyframes + interpolation ---
	_check(_col_eq(DayCycleManager.tint_for_minutes(360), Color(1.0, 0.95, 0.86)), "morning keyframe tint exact")
	_check(_col_eq(DayCycleManager.tint_for_minutes(720), Color(1.0, 1.0, 0.97)), "midday keyframe tint exact")
	_check(_col_eq(DayCycleManager.tint_for_minutes(0), Color(0.42, 0.50, 0.72)), "midnight keyframe tint exact")
	var mid_morning := DayCycleManager.tint_for_minutes(540)
	_check(mid_morning.g > 0.95 and mid_morning.b < mid_morning.g, "morning->midday lerp stays warm-bright (g=%f b=%f)" % [mid_morning.g, mid_morning.b])
	var evening := DayCycleManager.tint_for_minutes(1140)
	_check(evening.r > evening.b + 0.2, "evening tint is golden (r=%f b=%f)" % [evening.r, evening.b])

	# --- Minute stepping + midnight rollover (no tree needed) ---
	var dc := DayCycleManager.new()
	_check(dc.load_snapshot({"day": 2, "minutes": 400}), "snapshot at 06:40 loads")
	_check(int(dc.call("get_day")) == 2 and int(dc.call("get_time_minutes")) == 400, "day/minutes restored")
	dc.call("_step_minute")
	_check(int(dc.call("get_time_minutes")) == 401 and int(dc.call("get_day")) == 2, "step_minute advances one game minute")
	_check(dc.load_snapshot({"day": 5, "minutes": 1439}), "snapshot at 23:59 loads")
	dc.call("_step_minute")
	_check(int(dc.call("get_day")) == 6 and int(dc.call("get_time_minutes")) == 0, "step at 23:59 rolls over to day 6, minute 0")
	_check(float(dc.get("_minute_accum")) == 0.0, "accumulator cleared by rollover (no carry-over burst)")

	# --- Manual sleep resets to morning with no double advance ---
	# (advance_to_next_day's FarmingManager guard is covered in-tree by
	# the SP harness; here we exercise the shared advance core directly.)
	_check(dc.load_snapshot({"day": 6, "minutes": 900}), "snapshot at 15:00 loads")
	dc.call("_do_day_advance", 360)
	_check(int(dc.call("get_day")) == 7 and int(dc.call("get_time_minutes")) == 360, "sleep core -> next day 06:00 exactly")
	_check(float(dc.get("_minute_accum")) == 0.0, "accumulator cleared by sleep")

	# --- Save compatibility: legacy snapshot without new fields loads ---
	_check(dc.load_snapshot({"day": 9, "minutes": 360}), "legacy-shaped snapshot (day+minutes only) loads")
	_check(dc.validate_snapshot({"day": 9, "minutes": 360}), "legacy snapshot validates")
	_check(not dc.validate_snapshot({"day": 9, "minutes": 1440}), "minutes=1440 rejected")
	_check(not dc.validate_snapshot({"day": 0, "minutes": 360}), "day 0 rejected")
	dc.free()

	# --- Phase F3 generalized objectives ---
	var harvest_def := ObjectiveDefinition.new()
	harvest_def.objective_id = &"harvest_crops"
	harvest_def.action = &"harvest"
	harvest_def.target_count = 5
	harvest_def.reward_money = 25
	_check(harvest_def.is_valid(), "harvest definition valid")
	var sell_def := ObjectiveDefinition.new()
	sell_def.objective_id = &"sell_produce"
	sell_def.action = &"sell"
	sell_def.target_count = 10
	sell_def.reward_money = 30
	_check(sell_def.is_valid(), "sell definition valid")
	var bad_action := ObjectiveDefinition.new()
	bad_action.objective_id = &"bad"
	bad_action.action = &"fish"
	bad_action.target_count = 1
	_check(not bad_action.is_valid(), "unknown action rejected")
	var zero_target := ObjectiveDefinition.new()
	zero_target.objective_id = &"zero"
	zero_target.action = &"earn"
	zero_target.target_count = 0
	_check(not zero_target.is_valid(), "zero target rejected")
	var pie_filter := ObjectiveDefinition.new()
	pie_filter.objective_id = &"sell_pies"
	pie_filter.action = &"sell"
	pie_filter.item_id = &"pumpkin_pie"
	pie_filter.target_count = 2
	_check(pie_filter.matches_item(&"pumpkin_pie") and not pie_filter.matches_item(&"carrot"), "item filter matches selectively")

	var om := ObjectiveManager.new()
	om.definitions = [harvest_def, sell_def] as Array[ObjectiveDefinition]
	for i in 7:
		om.call("_on_crop_harvested", Vector2i.ZERO, &"carrot", &"carrot", 1)
	var hstate: Dictionary = om.get_objective_state(&"harvest_crops")
	_check(int(hstate["progress"]) == 5 and bool(hstate["completed"]), "harvest progresses to target and completes (clamped)")
	_check(not bool(hstate["reward_claimed"]), "reward unclaimed without farming manager in tree (grant deferred)")
	_check(om.get_objective_id() == &"sell_produce", "active objective advances to sell after harvest completes")
	om.call("_on_item_sold", &"carrot", 3, 45)
	_check(int(om.get_objective_state(&"sell_produce")["progress"]) == 3, "sell progress +3 by quantity")
	var legacy := {"objective_id": "harvest_crops", "progress": 2, "completed": false, "reward_claimed": false, "reward_money": 25}
	_check(om.validate_snapshot(legacy), "legacy single-objective snapshot validates")
	_check(om.load_snapshot(legacy), "legacy snapshot loads")
	_check(int(om.get_objective_state(&"harvest_crops")["progress"]) == 2, "legacy progress 2 restored")
	var new_snap: Dictionary = om.get_snapshot()
	_check(om.validate_snapshot(new_snap), "new multi-objective snapshot validates")
	var corrupt := {"objectives": [{"objective_id": "harvest_crops", "progress": 99, "completed": false, "reward_claimed": false}]}
	_check(not om.validate_snapshot(corrupt), "over-target progress rejected")
	var dup_snap := {"objectives": [{"objective_id": "harvest_crops", "progress": 1, "completed": false, "reward_claimed": false}, {"objective_id": "harvest_crops", "progress": 1, "completed": false, "reward_claimed": false}]}
	_check(not om.validate_snapshot(dup_snap), "duplicate objective entries rejected")
	om.free()

	# --- Phase F4 quality / fertilizer / fruit trees (grid level) ---
	var database := load("res://resources/items/item_database.tres") as ItemDatabase
	_check(database != null and database.validate(), "database validates with F4 content")
	var grid := FarmGrid.new()
	grid.database = database
	var soil_by_cell: Dictionary = {}
	for gx in range(0, 6):
		soil_by_cell[Vector2i(gx, 0)] = FarmGrid.Terrain.SOIL_BED
	grid.initialize(Vector2i(40, 23), soil_by_cell)
	# Normal carrot: no fertilizer -> quality stays 0 through growth.
	_check(grid.till_cell(Vector2i(0, 0)) == FarmGrid.Result.OK, "grid tills normal cell")
	_check(grid.plant_crop(Vector2i(0, 0), &"carrot") == FarmGrid.Result.OK, "grid plants normal carrot")
	grid.water_cell(Vector2i(0, 0))
	grid.advance_growth_one_day(2)
	var ncell: Dictionary = grid.get_cell(Vector2i(0, 0))
	_check(int(ncell["growth_stage"]) == 1 and int(ncell.get("quality", -1)) == 0, "unfertilized carrot grows at Normal quality")
	# Fertilized carrot: Silver at plant, Gold after one watered advance.
	_check(grid.till_cell(Vector2i(1, 0)) == FarmGrid.Result.OK, "grid tills fertilized cell")
	_check(grid.apply_fertilizer(Vector2i(1, 0)), "fertilizer applies to tilled soil")
	_check(not grid.apply_fertilizer(Vector2i(1, 0)), "second fertilizer application rejected")
	_check(grid.plant_crop(Vector2i(1, 0), &"carrot") == FarmGrid.Result.OK, "fertilized carrot planted")
	_check(int((grid.get_cell(Vector2i(1, 0)) as Dictionary)["quality"]) == 1, "fertilized planting starts at Silver")
	grid.water_cell(Vector2i(1, 0))
	grid.advance_growth_one_day(2)
	_check(int((grid.get_cell(Vector2i(1, 0)) as Dictionary)["quality"]) == 2, "fertilized+watered advance raises quality to Gold")
	# Missed watering decays toward the fertilized floor (Silver held).
	_check(grid.till_cell(Vector2i(2, 0)) == FarmGrid.Result.OK, "grid tills decay-test cell")
	grid.apply_fertilizer(Vector2i(2, 0))
	_check(grid.plant_crop(Vector2i(2, 0), &"carrot") == FarmGrid.Result.OK, "decay-test carrot planted")
	grid.advance_growth_one_day(3) # no watering this day
	_check(int((grid.get_cell(Vector2i(2, 0)) as Dictionary)["quality"]) == 1, "missed watering decays to fertilized floor (Silver held)")
	# Regrow resets quality + fertilizer (consumed cycle).
	_check(grid.regrow_crop(Vector2i(1, 0), &"carrot", 1) == FarmGrid.Result.OK, "regrow_crop resets fertilized gold carrot")
	var regrown: Dictionary = grid.get_cell(Vector2i(1, 0))
	_check(int(regrown["quality"]) == 0 and not bool(regrown["fertilized"]), "regrow clears quality+fertilizer")
	# Fruit tree lifecycle: plant day 2 -> mature day 4 -> fruit day 5.
	_check(grid.plant_tree(Vector2i(10, 10), &"apple_tree", 2) == FarmGrid.Result.OK, "grid plants apple tree")
	_check(grid.plant_tree(Vector2i(10, 10), &"apple_tree", 2) == FarmGrid.Result.CELL_OCCUPIED, "second tree on same cell rejected")
	grid.advance_growth_one_day(3)
	grid.advance_growth_one_day(4)
	var tcell: Dictionary = grid.get_cell(Vector2i(10, 10))
	_check(int(tcell["tree_stage"]) == 2 and not bool(tcell["fruit_ready"]), "tree mature at day 4, not yet fruiting")
	grid.advance_growth_one_day(5)
	_check(bool((grid.get_cell(Vector2i(10, 10)) as Dictionary)["fruit_ready"]), "fruit ready 3 days after planting")
	_check(grid.harvest_fruit(Vector2i(10, 10), 5) == &"apple", "harvest_fruit returns apple")
	_check(not bool((grid.get_cell(Vector2i(10, 10)) as Dictionary)["fruit_ready"]), "readiness cleared after harvest")
	# Legacy snapshot (F4 keys stripped) still validates and loads defaults.
	var snap: Dictionary = grid.get_snapshot()
	_check(grid.validate_snapshot(snap), "F4 snapshot validates")
	var stripped_cells: Dictionary = {}
	for key in (snap["cells"] as Dictionary).keys():
		var cell_data: Dictionary = (snap["cells"][key] as Dictionary).duplicate()
		for opt_key in ["quality", "fertilized", "tree_id", "tree_stage", "fruit_ready", "last_fruit_day"]:
			cell_data.erase(opt_key)
		stripped_cells[key] = cell_data
	var legacy_snap := {"version": 1, "grid_size": snap["grid_size"], "cells": stripped_cells}
	_check(grid.validate_snapshot(legacy_snap), "legacy snapshot without F4 keys validates")
	_check(grid.load_snapshot(legacy_snap), "legacy snapshot loads")
	var loaded_cell: Dictionary = grid.get_cell(Vector2i(0, 0))
	_check(int(loaded_cell.get("quality", -1)) == 0 and StringName(loaded_cell.get("tree_id", &"")) == &"", "legacy load defaults quality/tree keys")
	grid.free()

	# --- Phase F5 chickens (manager snapshot level) ---
	var animals := AnimalManager.new()
	_check(animals.get_chickens().size() == 3, "flock of three created")
	var asnap: Dictionary = animals.get_snapshot()
	_check(animals.validate_snapshot(asnap), "default animal snapshot validates")
	_check(animals.load_snapshot(asnap), "animal snapshot loads")
	_check(not animals.validate_snapshot({"chickens": []}), "wrong flock size rejected")
	var dup_chickens: Array = (asnap["chickens"] as Array).duplicate()
	(dup_chickens[1] as Dictionary)["id"] = str(AnimalManager.CHICKEN_IDS[0])
	_check(not animals.validate_snapshot({"chickens": dup_chickens}), "duplicate chicken id rejected")
	var collect_def := ObjectiveDefinition.new()
	collect_def.objective_id = &"collect_eggs"
	collect_def.action = &"collect"
	collect_def.target_count = 3
	_check(collect_def.is_valid(), "collect objective definition valid")
	animals.free()

	# --- Phase F6 calendar, weather, seasons ---
	_check(DayCycleManager.season_for_day(1) == 0 and DayCycleManager.season_for_day(28) == 0 and DayCycleManager.season_for_day(29) == 1 and DayCycleManager.season_for_day(113) == 0, "season boundaries (28-day seasons)")
	_check(DayCycleManager.day_in_season(29) == 1 and DayCycleManager.day_in_season(56) == 28, "day-in-season derivation")
	_check(DayCycleManager.weather_for_day(37) == DayCycleManager.weather_for_day(37), "weather deterministic per day")
	var storm_ok := true
	for d in range(1, 200):
		if DayCycleManager.weather_for_day(d) == 3 and DayCycleManager.season_for_day(d) > 1:
			storm_ok = false
	_check(storm_ok, "storms only in Spring/Summer over 200 days")
	var dc2 := DayCycleManager.new()
	_check(dc2.load_snapshot({"day": 5, "minutes": 360, "weather": 2}), "weather snapshot loads")
	_check(int(dc2.call("get_weather")) == 2, "weather restored from snapshot")
	_check(dc2.load_snapshot({"day": 5, "minutes": 360}), "legacy snapshot without weather loads")
	_check(not dc2.validate_snapshot({"day": 5, "minutes": 360, "weather": 9}), "invalid weather rejected")
	dc2.free()
	var turnip_def := load("res://resources/crops/turnip.tres") as CropDefinition
	_check(turnip_def != null and turnip_def.is_in_season(0) and turnip_def.is_in_season(3) and not turnip_def.is_in_season(1), "turnip season eligibility Spring/Winter")
	var carrot_def := load("res://resources/crops/carrot.tres") as CropDefinition
	_check(carrot_def != null and carrot_def.is_in_season(2), "carrot grows year-round (legacy default)")
	var grid2 := FarmGrid.new()
	grid2.database = database
	grid2.initialize(Vector2i(40, 23), {Vector2i(0, 0): FarmGrid.Terrain.SOIL_BED})
	grid2.till_cell(Vector2i(0, 0))
	grid2.apply_fertilizer(Vector2i(0, 0))
	_check(grid2.plant_crop(Vector2i(0, 0), &"turnip") == FarmGrid.Result.OK, "grid2 fertilized turnip planted")
	grid2.water_cell(Vector2i(0, 0))
	grid2.advance_growth_one_day(40, 1)
	_check(int((grid2.get_cell(Vector2i(0, 0)) as Dictionary)["quality"]) == 1, "out-of-season quality capped below Gold")
	grid2.water_all_crops()
	_check(bool((grid2.get_cell(Vector2i(0, 0)) as Dictionary)["watered_today"]), "rain watering marks planted tilled cell")
	grid2.clear_fruit_readiness()
	grid2.free()

	print("TEST-FARMING %s (%d/%d checks)" % ["PASS" if _failures == 0 else "FAIL", _checks - _failures, _checks])
	quit(0 if _failures == 0 else 1)
