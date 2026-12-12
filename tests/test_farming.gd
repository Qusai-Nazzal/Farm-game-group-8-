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

	print("TEST-FARMING %s (%d/%d checks)" % ["PASS" if _failures == 0 else "FAIL", _checks - _failures, _checks])
	quit(0 if _failures == 0 else 1)
