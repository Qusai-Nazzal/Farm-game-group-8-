extends SceneTree
## Multiplayer regression tests for the F5-F7 hardening pass.
## Run: godot --headless --path . --script res://tests/test_multiplayer.gd
## Exits 0 when every check passes, 1 otherwise.
##
## Covers off-tree logic (sender resolution against the real Farm layout,
## chicken interaction validation, animal snapshot validation, save
## envelope kinds). The full host/client flows (egg grant path, join-race
## probe, weather mirroring, disconnect/rejoin restore, simultaneous
## collect) are covered by the two-process driver:
##   tests/mp_driver.gd + tests/mp_driver.tscn via tools/Run-MpDriver.ps1

var _checks := 0
var _failures := 0


func _check(condition: bool, label: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL: " + label)
		print("FAIL: ", label)


func _init() -> void:
	# --- AnimalManager sender resolution (regression: players spawn as
	# Farm children via spawn_path="..", there is no "Players" node) ---
	var farm := Node.new()
	var animals := AnimalManager.new()
	farm.add_child(animals)
	var player := Player.new()
	player.set_multiplayer_authority(4242)
	farm.add_child(player)
	_check(animals.call("_resolve_sender_player", 4242) == player,
		"sender resolution finds Farm-child player by authority")
	_check(animals.call("_resolve_sender_player", 9999) == null,
		"unknown sender resolves to null")
	_check(animals.call("_resolve_sender_player", 0) == null,
		"sender 0 resolves to null")
	_check(not bool(animals.call("_sender_ready", 4242)),
		"readiness gate closed without FarmingManager peer record")

	# --- Chicken interaction validation (distance + facing) ---
	var ch0: Dictionary = animals.call("get_chicken", &"chicken_0")
	_check(not ch0.is_empty(), "chicken_0 exists")
	var cpos := ch0["pos"] as Vector2
	player.global_position = cpos + Vector2(-8, 0)
	player.set("_facing", &"right")
	_check(bool(animals.call("_validate_actor_chicken", player, ch0)),
		"near + facing chicken validates")
	player.global_position = Vector2(600, 40)
	_check(not bool(animals.call("_validate_actor_chicken", player, ch0)),
		"distant player rejected")
	player.global_position = cpos + Vector2(20, 0)
	player.set("_facing", &"right")
	_check(not bool(animals.call("_validate_actor_chicken", player, ch0)),
		"behind-facing player (>14px, facing away) rejected")
	player.global_position = cpos + Vector2(8, 0)
	_check(bool(animals.call("_validate_actor_chicken", player, ch0)),
		"within 14px validates regardless of facing")
	_check(not bool(animals.call("_validate_actor_chicken", player, {})),
		"empty chicken dict rejected")
	_check(not bool(animals.call("_validate_actor_chicken", null, ch0)),
		"null player rejected")

	# --- Collect with no inventory fails safely (no grant, no crash) ---
	_check(not bool(animals.call("collect_egg", player, null, &"chicken_0")),
		"collect with null inventory fails safely")
	_check(not bool(animals.call("collect_egg", player, null, &"nope")),
		"collect unknown chicken fails safely")

	# --- Animal snapshot roundtrip + validation ---
	var snap: Dictionary = animals.call("get_snapshot")
	_check(bool(animals.call("validate_snapshot", snap)), "own snapshot validates")
	var animals2 := AnimalManager.new()
	_check(bool(animals2.call("load_snapshot", snap)), "snapshot loads into fresh manager")
	var loaded: Dictionary = animals2.call("get_chicken", &"chicken_1")
	_check(not loaded.is_empty() and str(loaded["name"]) == "Penny",
		"snapshot preserves chicken identity")
	var bad_count := snap.duplicate()
	(bad_count["chickens"] as Array).pop_back()
	_check(not bool(animals.call("validate_snapshot", bad_count)),
		"wrong chicken count rejected")
	var bad_pos := snap.duplicate()
	var bad_entries: Array = (bad_pos["chickens"] as Array).duplicate()
	var first: Dictionary = (bad_entries[0] as Dictionary).duplicate()
	first["x"] = 99999.0
	bad_entries[0] = first
	bad_pos["chickens"] = bad_entries
	_check(not bool(animals.call("validate_snapshot", bad_pos)),
		"out-of-bounds position rejected")
	var dup_ids := snap.duplicate()
	var dup_entries: Array = (dup_ids["chickens"] as Array).duplicate()
	var second: Dictionary = (dup_entries[1] as Dictionary).duplicate()
	second["id"] = (dup_entries[0] as Dictionary)["id"]
	dup_entries[1] = second
	dup_ids["chickens"] = dup_entries
	_check(not bool(animals.call("validate_snapshot", dup_ids)),
		"duplicate chicken ids rejected")

	# --- Save envelope kind matrix (host-only MP saves) ---
	var saver := SaveService.new()
	_check(str(saver.call("_envelope_kind", {"version": 1})) == "single",
		"v1 envelope is single")
	_check(str(saver.call("_envelope_kind", {"version": 2, "mode": "multiplayer"})) == "multiplayer",
		"v2 multiplayer envelope recognised")
	_check(str(saver.call("_envelope_kind", {"version": 2})) == "invalid",
		"v2 without mode rejected")
	_check(str(saver.call("_envelope_kind", {"version": 99})) == "invalid",
		"unknown version rejected")
	_check(str(saver.call("_envelope_kind", {})) == "invalid",
		"empty envelope rejected")

	farm.free()
	animals2.free()
	saver.free()
	print("TEST-MULTIPLAYER %s (%d/%d checks)" % [
		"PASS" if _failures == 0 else "FAIL", _checks - _failures, _checks])
	quit(0 if _failures == 0 else 1)
