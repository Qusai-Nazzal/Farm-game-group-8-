extends Node
## Farm-life regression probe (SP): Oliver daily schedule movement,
## weather/season dialogue context, well drink + field-sign reading.
## Run: godot --headless --path . res://tests/test_farm_life.tscn
## Exits 0 when every check passes, 1 otherwise.

var _checks := 0
var _failures := 0


func _check(condition: bool, label: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		print("FAIL: ", label)
		push_error("FAIL: " + label)
	else:
		print("PASS: ", label)


func _wait_until(pred: Callable, timeout_sec: float) -> bool:
	var deadline := Time.get_ticks_msec() + int(timeout_sec * 1000.0)
	while Time.get_ticks_msec() < deadline:
		if bool(pred.call()):
			return true
		await get_tree().create_timer(0.1).timeout
	return bool(pred.call())


func _ready() -> void:
	var main: Node = (load("res://scenes/main/Main.tscn") as PackedScene).instantiate()
	add_child(main)
	await get_tree().process_frame
	await get_tree().process_frame

	var farm := main.get_node_or_null("Farm")
	_check(farm != null, "farm present")
	if farm == null:
		_finish()
		return
	var oliver := farm.get_node_or_null("FarmerOliver") as Node2D
	var dc := farm.get_node_or_null("DayCycleManager")
	var service := farm.get_node_or_null("OliverService")
	var well := farm.get_node_or_null("WellProp") as Node2D
	var sign := farm.get_node_or_null("SignProp") as Node2D
	_check(oliver != null and dc != null and service != null and well != null and sign != null,
		"oliver/daycycle/service/well/sign present")
	var player: Node = GameManager.get_local_player()
	_check(player != null, "local player spawned")
	if player == null:
		_finish()
		return

	# --- Oliver schedule: morning spot, then night spot ---
	dc.call("load_snapshot", {"day": 3, "minutes": 400, "weather": 2})
	var morning := farm.get_node_or_null("FarmerOliver") as Node2D
	var start_pos := morning.global_position
	var reached_morning := await _wait_until(
		func() -> bool: return morning.global_position.distance_to(Vector2(210, 250)) < 24.0,
		15.0)
	_check(reached_morning and morning.global_position.distance_to(start_pos) > 20.0,
		"oliver ambles to morning fields spot (%s -> %s)"
		% [str(start_pos), str(morning.global_position)])
	dc.call("load_snapshot", {"day": 3, "minutes": 1250, "weather": 2})
	var reached_night := await _wait_until(
		func() -> bool: return morning.global_position.distance_to(Vector2(556, 302)) < 24.0,
		30.0)
	_check(reached_night, "oliver ambles to night farmhouse spot (%s)"
		% str(morning.global_position))

	# --- Contextual dialogue (canned fallback path, offline) ---
	dc.call("load_snapshot", {"day": 9, "minutes": 500, "weather": 2})
	var weather_line := str(service.call("_respond", "how is the weather today?", 1))
	_check(weather_line.contains("Rain"),
		"weather reply mentions rain: %s" % weather_line)
	var season_line := str(service.call("_respond", "what season is it?", 1))
	_check(season_line.contains("spring"),
		"season reply names spring: %s" % season_line)
	var greeting := str(service.call("_greeting_text_for_peer", 1))
	_check(greeting.contains("Rain today"),
		"greeting carries weather tail: %s" % greeting)

	# --- Well drink (SP authoritative path) ---
	(player as Node2D).global_position = well.global_position + Vector2(-10, 0)
	(player as Node2D).velocity = Vector2.ZERO
	player.set("_facing", &"right")
	player.set("energy", 10)
	_check(str(player.call("get_prop_prompt")) == "[E] Drink from the Well",
		"well prompt shown when near+facing")
	_check(bool(player.call("_try_prop_interact")), "well interact accepted")
	_check(int(player.get("energy")) == 35, "well restored +25 energy (10 -> 35)")
	player.set("energy", 100)
	_check(bool(player.call("_try_prop_interact")) and int(player.get("energy")) == 100,
		"well at full energy stays capped")

	# --- Field sign reading ---
	(player as Node2D).global_position = sign.global_position + Vector2(-10, 0)
	player.set("_facing", &"right")
	_check(str(player.call("get_prop_prompt")) == "[E] Read Sign",
		"sign prompt shown when near+facing")
	_check(bool(player.call("_try_prop_interact")), "sign interact accepted")
	var sign_text := str(player.call("_sign_text"))
	_check(sign_text.contains("Field sign"), "sign text rendered: %s" % sign_text)

	_finish()


func _finish() -> void:
	print("TEST-FARM-LIFE %s (%d/%d checks)" % [
		"PASS" if _failures == 0 else "FAIL", _checks - _failures, _checks])
	get_tree().quit(0 if _failures == 0 else 1)
