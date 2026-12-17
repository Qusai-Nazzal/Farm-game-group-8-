extends Node
## Full-gameplay two-process playthrough (F5-F7 deepening).
## Run via tools/Run-MpDriver.ps1 -Scene res://tests/mp_playthrough.tscn
## Second pass (save/load restart):
##   tools/Run-MpDriver.ps1 -Scene res://tests/mp_playthrough.tscn -KeepMarkers -LoadPath user://mp_test/play_save.json
## Passes --load=<path> to both roles in load mode.

const MARKER_DIR := "user://mp_test"
const MAIN_SCENE := "res://scenes/main/Main.tscn"
const PLAY_SAVE := "user://mp_test/play_save.json"

var _role := "host"
var _load_path := ""
var _checks := 0
var _failures := 0
var _finished := false
var _client_connected_flag := false


func _ready() -> void:
	for arg_v in OS.get_cmdline_user_args():
		var arg := str(arg_v)
		if arg.begins_with("--role="):
			_role = arg.trim_prefix("--role=")
		elif arg.begins_with("--load="):
			_load_path = arg.trim_prefix("--load=")
	call_deferred("_adopt_and_start")


func _adopt_and_start() -> void:
	var parent := get_parent()
	if parent != null and parent != get_tree().root:
		parent.remove_child(self)
		get_tree().root.add_child(self)
	if get_tree().current_scene == self:
		get_tree().current_scene = null
	await get_tree().process_frame
	_watchdog()
	if _role == "client":
		_run_client()
	else:
		_run_host()


func _watchdog() -> void:
	await get_tree().create_timer(600.0).timeout
	if not _finished:
		_write_result("TIMEOUT")
		get_tree().quit(2)


func _on_client_connected() -> void:
	_client_connected_flag = true
	get_tree().change_scene_to_file(MAIN_SCENE)


# ------------------------------------------------------------------ utils
func _check(condition: bool, label: String) -> void:
	_checks += 1
	if condition:
		print("MPCHECK PASS: ", label)
	else:
		_failures += 1
		print("MPCHECK FAIL: ", label)
		push_error("MPCHECK FAIL: " + label)


func _write_result(extra: String = "") -> void:
	var suffix := "_load" if not _load_path.is_empty() else ""
	var f := FileAccess.open("%s/result_%s%s.txt" % [MARKER_DIR, _role, suffix], FileAccess.WRITE)
	if f != null:
		f.store_string("role=%s checks=%d failures=%d %s" % [_role, _checks, _failures, extra])
		f.close()


func _finish() -> void:
	_finished = true
	_write_result()
	print("MPRESULT role=%s checks=%d failures=%d" % [_role, _checks, _failures])
	get_tree().quit(0 if _failures == 0 else 1)


func _touch(name: String, content: String = "") -> void:
	var f := FileAccess.open("%s/%s" % [MARKER_DIR, name], FileAccess.WRITE)
	if f != null:
		f.store_string(content)
		f.close()


func _read_marker(name: String) -> String:
	var path := "%s/%s" % [MARKER_DIR, name]
	if not FileAccess.file_exists(path):
		return ""
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	var text := f.get_as_text()
	f.close()
	return text


func _wait_marker(name: String, timeout_sec: float) -> bool:
	var deadline := Time.get_ticks_msec() + int(timeout_sec * 1000.0)
	while Time.get_ticks_msec() < deadline and not _finished:
		if FileAccess.file_exists("%s/%s" % [MARKER_DIR, name]):
			return true
		await get_tree().create_timer(0.15).timeout
	return FileAccess.file_exists("%s/%s" % [MARKER_DIR, name])


func _marker_dict(name: String) -> Dictionary:
	var text := await _read_marker_async(name, 60.0)
	if text.is_empty():
		return {}
	var parsed = JSON.parse_string(text)
	return parsed if parsed is Dictionary else {}


func _read_marker_async(name: String, timeout_sec: float) -> String:
	var deadline := Time.get_ticks_msec() + int(timeout_sec * 1000.0)
	while Time.get_ticks_msec() < deadline:
		var text := _read_marker(name)
		if not text.is_empty():
			return text
		await get_tree().create_timer(0.15).timeout
	return _read_marker(name)


func _wait_until(pred: Callable, timeout_sec: float) -> bool:
	var deadline := Time.get_ticks_msec() + int(timeout_sec * 1000.0)
	while Time.get_ticks_msec() < deadline and not _finished:
		if bool(pred.call()):
			return true
		await get_tree().create_timer(0.1).timeout
	return bool(pred.call())


func _sleep(sec: float) -> void:
	await get_tree().create_timer(sec).timeout


func _gm() -> Node:
	if not is_inside_tree():
		return null
	return get_tree().root.get_node_or_null("GameManager")


func _farm() -> Node:
	if not is_inside_tree():
		return null
	var main := get_tree().root.get_node_or_null("Main")
	return main.get_node_or_null("Farm") if main != null else null


func _node(name: String) -> Node:
	var farm := _farm()
	return farm.get_node_or_null(name) if farm != null else null


func _local_player() -> Node:
	var gm := _gm()
	if gm == null or not gm.has_method("get_local_player"):
		return null
	return gm.call("get_local_player")


func _client_player_host_side() -> Node:
	var farm := _farm()
	if farm == null:
		return null
	for child in farm.get_children():
		if child is Player and child.get_multiplayer_authority() != 1:
			return child
	return null


func _inv_of(player: Node) -> PlayerInventory:
	return player.get_node_or_null("PlayerInventory") as PlayerInventory if player != null else null


func _count(player: Node, item_id: StringName) -> int:
	var inv := _inv_of(player)
	return inv.get_count(item_id) if inv != null else -1


func _money() -> int:
	var eco := _node("EconomyManager")
	return int(eco.call("get_money")) if eco != null else -1


func _ensure_dir() -> void:
	var dir := DirAccess.open("user://")
	if dir != null and not dir.dir_exists("mp_test"):
		dir.make_dir("mp_test")


func _boot_host() -> bool:
	_ensure_dir()
	if _gm().call("start_host") != OK:
		_check(false, "host start_host OK")
		return false
	get_tree().change_scene_to_file(MAIN_SCENE)
	return await _wait_until(func() -> bool: return _local_player() != null, 30.0)


func _boot_client() -> bool:
	_ensure_dir()
	_client_connected_flag = false
	if _gm().call("start_client", "127.0.0.1") == OK:
		_gm().connection_succeeded.connect(_on_client_connected, CONNECT_ONE_SHOT)
	else:
		_check(false, "client start_client OK")
		return false
	return await _wait_until(
		func() -> bool: return bool(_gm().get("session_ready")), 30.0)


func _find_soil_cell() -> Vector2i:
	var grid := _node("FarmGrid")
	if grid == null:
		return Vector2i(-1, -1)
	var snap: Dictionary = grid.call("get_snapshot")
	var size: Array = snap.get("grid_size", [40, 23])
	for y in int(size[1]):
		for x in int(size[0]):
			var cell := Vector2i(x, y)
			var data: Dictionary = grid.call("get_cell", cell)
			if int(data.get("terrain", 0)) == 1 \
					and str(data.get("crop_id", "")).is_empty() \
					and bool(grid.call("is_farmable", cell)):
				return cell
	return Vector2i(-1, -1)


func _place_at_cell(cell: Vector2i) -> void:
	var player := _local_player()
	var grid := _node("FarmGrid")
	if player == null or grid == null or not (player is Node2D):
		return
	var center: Vector2 = grid.call("cell_to_world", cell)
	(player as Node2D).global_position = center + Vector2(-16, 0)
	(player as Node2D).velocity = Vector2.ZERO
	player.set("_facing", &"right")


func _press_use_tool(player: Node) -> void:
	var ev := InputEventAction.new()
	ev.action = &"use_tool"
	ev.pressed = true
	player.call("_unhandled_input", ev)


func _press_interact(player: Node) -> void:
	var ev := InputEventKey.new()
	ev.physical_keycode = KEY_E
	ev.pressed = true
	player.call("_unhandled_input", ev)


func _slot_of(player: Node, item_id: StringName) -> int:
	var inv := _inv_of(player)
	if inv == null:
		return -1
	for i in inv.slot_count:
		var s := inv.get_slot(i)
		if StringName(s.get("item_id", &"")) == item_id and int(s.get("quantity", 0)) > 0:
			return i
	return -1


# ------------------------------------------------------------------- host
func _run_host() -> void:
	if not await _boot_host():
		_check(false, "host boots and spawns local player")
		_finish()
		return
	_check(true, "host boots and spawns local player")
	if not _load_path.is_empty():
		_run_host_load()
		return
	_touch("server_up")
	var saw_client := await _wait_until(
		func() -> bool: return _client_player_host_side() != null, 30.0)
	_check(saw_client, "host sees client player spawned")
	_check(await _wait_marker("client_ready_play", 30.0), "client session_ready")

	var grid := _node("FarmGrid")
	var dc := _node("DayCycleManager")
	var client_p := _client_player_host_side()

	# Movement replication evidence.
	var moved := await _wait_until(
		func() -> bool:
			var cp := _client_player_host_side()
			return cp != null and (cp as Node2D).global_position.x > 220.0, 20.0)
	_check(moved, "host sees client movement replicate (x>220)")

	# Farming: till -> plant -> water x2 (host advances) -> mature -> harvest.
	var till_data: Dictionary = await _marker_dict("tilled")
	var cell_arr: Array = till_data.get("cell", [-1, -1])
	var cell := Vector2i(int(cell_arr[0]), int(cell_arr[1]))
	var host_tilled := await _wait_until(
		func() -> bool:
			if grid == null or cell.x < 0:
				return false
			var d: Dictionary = grid.call("get_cell", cell)
			return bool(d.get("tilled", false)), 10.0)
	_check(host_tilled, "host: client till replicated to authoritative grid")
	_touch("till_ok")
	await _wait_marker("planted", 40.0)
	await _sleep(0.5)
	_check(str((grid.call("get_cell", cell) as Dictionary).get("crop_id", "")) == "carrot",
		"host: client plant replicated")
	for i in [1, 2]:
		await _wait_marker("watered_%d" % i, 40.0)
		dc.call("advance_to_next_day")
		await _sleep(0.5)
		_touch("advance_done_%d" % i, JSON.stringify(
			grid.call("get_cell", cell) as Dictionary))
	var mature := await _wait_until(
		func() -> bool:
			var fm := _node("FarmingManager")
			return fm != null and bool(grid.call("is_crop_mature", cell)), 10.0)
	_check(mature, "host: carrot mature after 2 watered advances")
	_touch("mature_ready")
	await _wait_marker("harvested", 40.0)
	await _sleep(0.5)
	client_p = _client_player_host_side()
	_check(_count(client_p, &"carrot") >= 1, "host: harvested carrot in client inventory (host copy)")

	# Shop: buy seeds (-20), then sell carrot (+15). sell_go gate keeps
	# the host's buy-delta read ahead of the client's sell RPC; the
	# baseline comes from the client's pre-buy wallet (single source).
	await _wait_marker("bought", 40.0)
	await _sleep(0.3)
	var money_bought := _money()
	var bought_data: Dictionary = await _marker_dict("bought")
	_check(money_bought == int(bought_data.get("money_before", -999)) - 20,
		"host: buy 2 carrot_seed charged 20 (money=%d)" % money_bought)
	_touch("sell_go")
	await _wait_marker("sold_carrot", 40.0)
	await _sleep(0.5)
	_check(_money() == money_bought + 15, "host: sell carrot paid +15 (money=%d)" % _money())
	_check(_count(client_p, &"carrot") == 0, "host: sold carrot deducted")

	# Eat: energy preset on host copy + one carrot pushed, client eats via RPC.
	client_p.set("energy", 10)
	var animals_eat := _node("AnimalManager")
	var inv_eat := _inv_of(client_p)
	if inv_eat != null:
		inv_eat.call("add_item", &"carrot", 1)
		animals_eat.rpc_id(client_p.get_multiplayer_authority(),
			"_receive_animal_inventory", inv_eat.get_snapshot())
	await _sleep(0.5)
	_touch("eat_setup")
	await _wait_marker("ate", 40.0)
	await _sleep(0.5)
	_check(int(client_p.get("energy")) == 15, "host: eat restored energy 10 -> 15 (host copy)")

	# Craft compost: push wheat x2, client crafts.
	var animals := _node("AnimalManager")
	var inv_c := _inv_of(client_p)
	if inv_c != null:
		inv_c.call("add_item", &"wheat", 2)
		animals.rpc_id(client_p.get_multiplayer_authority(),
			"_receive_animal_inventory", inv_c.get_snapshot())
	await _sleep(0.5)
	_touch("craft_setup2")
	await _wait_marker("crafted2", 40.0)
	await _sleep(0.5)
	_check(_count(client_p, &"fertilizer") >= 1 and _count(client_p, &"wheat") == 0,
		"host: compost crafted (wheat consumed)")

	# Upgrade hoe -> copper (cost 60).
	var money_before_up := _money()
	await _wait_marker("upgraded", 40.0)
	await _sleep(0.5)
	_check(_count(client_p, &"copper_hoe") >= 1, "host: copper_hoe granted")
	_check(_count(client_p, &"hoe") == 0, "host: base hoe consumed by upgrade")
	_check(_money() == money_before_up - 60, "host: upgrade charged 60 (money=%d)" % _money())

	# Oliver: host-side client-slot memory records the conversation.
	var service := _node("OliverService")
	var mem_before: Dictionary = service.call("get_memory_snapshot_for_slot", "client") if service != null else {}
	var count_before := int(mem_before.get("conversation_count", 0))
	await _wait_marker("oliver_done", 40.0)
	await _sleep(0.5)
	var mem_after: Dictionary = service.call("get_memory_snapshot_for_slot", "client") if service != null else {}
	_check(int(mem_after.get("conversation_count", 0)) >= 1,
		"host: Oliver client conversation recorded (count=%d, read_before=%d)"
		% [int(mem_after.get("conversation_count", 0)), count_before])

	# Well: host energy grant visible on host copy after client drink.
	client_p = _client_player_host_side()
	client_p.set("energy", 20)
	await _wait_marker("well_done", 40.0)
	await _sleep(0.5)
	_check(int(client_p.get("energy")) == 45,
		"host: well drink granted +25 (energy=%d)" % int(client_p.get("energy")))

	# Save for restart-load pass.
	var saver := get_tree().root.get_node_or_null("Main/SaveService")
	_check(saver != null and bool(saver.call("save_game", PLAY_SAVE)), "host saves playthrough save")
	_touch("saved_play", JSON.stringify({
		"day": int(dc.call("get_day")), "money": _money(),
		"client_carrot": _count(client_p, &"carrot"), "client_egg": _count(client_p, &"egg"),
		"client_pos": _pos_of(client_p)}))
	_finish()


func _run_host_load() -> void:
	var saver := get_tree().root.get_node_or_null("Main/SaveService")
	var dc := _node("DayCycleManager")
	_check(saver != null and bool(saver.call("load_game", _load_path)),
		"host load_game (MP envelope) after restart")
	_touch("load_ready2", JSON.stringify({
		"day": int(dc.call("get_day")) if dc != null else -1, "money": _money()}))
	var restored := await _wait_until(
		func() -> bool: return _client_player_host_side() != null, 40.0)
	_check(restored, "host: client respawned after load")
	await _wait_marker("client_loaded", 40.0)
	await _sleep(1.0)
	var saved: Dictionary = await _marker_dict("saved_play")
	var cp := _client_player_host_side()
	_check(_count(cp, &"carrot") == int(saved.get("client_carrot", -99)),
		"host: loaded client carrot restored (%d)" % _count(cp, &"carrot"))
	_check(_count(cp, &"egg") == int(saved.get("client_egg", -99)),
		"host: loaded client egg restored (%d)" % _count(cp, &"egg"))
	_finish()


func _pos_of(player: Node) -> Array:
	if player == null or not (player is Node2D):
		return [0.0, 0.0]
	var p := (player as Node2D).global_position
	return [p.x, p.y]


# ----------------------------------------------------------------- client
func _run_client() -> void:
	_ensure_dir()
	if not _load_path.is_empty():
		_client_load()
		return
	_check(await _wait_marker("server_up", 60.0), "client: host server up")
	if not await _boot_client():
		_check(false, "client session_ready")
		_finish()
		return
	_check(true, "client session_ready")
	await _sleep(1.5)
	_touch("client_ready_play")
	var player := _local_player()
	var farming := _node("FarmingManager")

	# Movement via real input actions.
	var start_x := (player as Node2D).global_position.x
	Input.action_press("move_right")
	await _sleep(0.8)
	Input.action_release("move_right")
	await _sleep(0.3)
	_check((player as Node2D).global_position.x > start_x + 10.0,
		"client movement via input actions (x %f -> %f)"
		% [start_x, (player as Node2D).global_position.x])

	# Farming loop on a real soil cell.
	var cell := _find_soil_cell()
	_check(cell.x >= 0, "found farmable soil cell %s" % str(cell))
	_place_at_cell(cell)
	await _sleep(0.8)
	farming.rpc_id(1, "request_select_slot", 0)
	await _sleep(0.8)
	_press_use_tool(player)
	var tilled_ok := await _wait_until(
		func() -> bool:
			var g := _node("FarmGrid")
			if g == null:
				return false
			var d: Dictionary = g.call("get_cell", cell)
			return bool(d.get("tilled", false)), 15.0)
	_check(tilled_ok, "client till via use_tool replicated locally")
	_touch("tilled", JSON.stringify({"cell": [cell.x, cell.y]}))
	await _wait_marker("till_ok", 40.0)
	farming.rpc_id(1, "request_select_slot", 2)
	await _sleep(0.8)
	_press_use_tool(player)
	var planted_ok := await _wait_until(
		func() -> bool:
			var g2 := _node("FarmGrid")
			if g2 == null:
				return false
			var d2: Dictionary = g2.call("get_cell", cell)
			return str(d2.get("crop_id", "")) == "carrot", 15.0)
	_check(planted_ok, "client plant carrot via use_tool")
	_touch("planted")
	for i in [1, 2]:
		farming.rpc_id(1, "request_select_slot", 1)
		await _sleep(0.8)
		_press_use_tool(player)
		await _sleep(0.8)
		_touch("watered_%d" % i)
		await _wait_marker("advance_done_%d" % i, 40.0)
		await _sleep(0.5)
	var can_harvest := await _wait_until(
		func() -> bool:
			var fm2 := _node("FarmingManager")
			return fm2 != null and bool(fm2.call("can_harvest_at_target", player)), 15.0)
	_check(can_harvest, "carrot mature at target (can_harvest)")
	_press_interact(player)
	var got_carrot := await _wait_until(
		func() -> bool: return _count(player, &"carrot") >= 1, 15.0)
	_check(got_carrot, "harvest via E dispatch grants carrot")
	_touch("harvested")

	# Shop: buy 2 carrot seeds (10g each), sell 1 carrot (+15g).
	var money_before := _money()
	farming.rpc_id(1, "request_buy", &"carrot_seed", 2)
	var bought := await _wait_until(
		func() -> bool: return _money() == money_before - 20, 15.0)
	_check(bought, "buy 2 seeds charged 20 (money=%d)" % _money())
	_touch("bought", JSON.stringify({"money_before": money_before}))
	await _wait_marker("sell_go", 40.0)
	farming.rpc_id(1, "request_sell", &"carrot", 1)
	var sold := await _wait_until(
		func() -> bool: return _money() == money_before - 20 + 15, 15.0)
	_check(sold, "sell carrot paid +15 (money=%d)" % _money())
	_touch("sold_carrot")

	# Eat: host preset energy=10 and pushed one carrot via eat_setup.
	await _wait_marker("eat_setup", 40.0)
	await _sleep(0.5)
	var carrot_slot := _slot_of(player, &"carrot")
	_check(carrot_slot >= 0, "carrot available to eat (slot %d)" % carrot_slot)
	if carrot_slot >= 0:
		farming.rpc_id(1, "request_select_slot", carrot_slot)
		await _sleep(0.8)
		var energy_before := int(player.get("energy"))
		farming.rpc_id(1, "request_use_selected_item")
		var ate := await _wait_until(
			func() -> bool: return int(player.get("energy")) == 15, 15.0)
		_check(ate, "eat carrot: energy %d -> %d (expected 15)" % [energy_before, int(player.get("energy"))])
	_touch("ate")

	# Craft compost (host pushed wheat x2).
	await _wait_marker("craft_setup2", 40.0)
	await _wait_until(
		func() -> bool: return _count(player, &"wheat") >= 2, 15.0)
	var craft := _node("CraftingManager")
	craft.rpc_id(1, "request_craft", &"compost")
	var crafted := await _wait_until(
		func() -> bool: return _count(player, &"fertilizer") >= 1, 15.0)
	_check(crafted, "craft compost via RPC")
	_touch("crafted2")

	# Upgrade hoe (select hoe slot first).
	var hoe_slot := _slot_of(player, &"hoe")
	_check(hoe_slot >= 0, "hoe present for upgrade (slot %d)" % hoe_slot)
	if hoe_slot >= 0:
		farming.rpc_id(1, "request_select_slot", hoe_slot)
		await _sleep(0.8)
		craft.rpc_id(1, "request_upgrade", &"hoe")
		var upgraded := await _wait_until(
			func() -> bool: return _count(player, &"copper_hoe") >= 1, 15.0)
		_check(upgraded, "hoe upgraded to copper via RPC")
	_touch("upgraded")

	# Oliver dialogue: E dispatch opens, submit, reply lands, close.
	# Oliver ambles on his schedule, so place head-on to his current
	# walking direction and retry briefly (facing check is intentional).
	var oliver := _node("FarmerOliver") as Node2D
	var service := _node("OliverService")
	var opened := false
	var prev_oliver_pos := Vector2.ZERO
	for attempt in 10:
		if oliver == null or not (player is Node2D):
			break
		if attempt > 0:
			await _sleep(0.6)
		var cur := oliver.global_position
		var dir_sign := -1.0
		if attempt > 0 and absf(cur.x - prev_oliver_pos.x) > 0.5:
			dir_sign = signf(cur.x - prev_oliver_pos.x)
		prev_oliver_pos = cur
		(player as Node2D).global_position = cur + Vector2(dir_sign * 10.0, 0)
		(player as Node2D).velocity = Vector2.ZERO
		# Face back toward Oliver (opposite the placement side).
		player.set("_facing", &"right" if dir_sign < 0.0 else &"left")
		# Let the position replicate before the host validates range.
		await _sleep(0.4)
		_press_interact(player)
		opened = await _wait_until(
			func() -> bool: return service != null and bool(service.call("is_conversation_open")), 1.2)
		if opened:
			break
	_check(opened, "Oliver conversation opens via E dispatch (client)")
	if opened and service != null:
		service.call("submit_message", "hello oliver, how are the fields?")
		var replied := await _wait_until(
			func() -> bool:
				var hist: Array = service.call("get_history")
				for entry_v in hist:
					var e := entry_v as Dictionary
					if str(e.get("role", "")) == "oliver":
						return true
				return false, 20.0)
		_check(replied, "Oliver canned reply received (offline path)")
		service.call("close_conversation")
	_touch("oliver_done")

	# Well drink via E dispatch.
	var well := _node("WellProp") as Node2D
	if well != null and player is Node2D:
		(player as Node2D).global_position = well.global_position + Vector2(-10, 0)
		player.set("_facing", &"right")
	await _sleep(1.0)
	_press_interact(player)
	await _sleep(1.5)
	_touch("well_done")

	# Host quits after save -> menu return.
	var to_menu := await _wait_until(
		func() -> bool:
			var cs := get_tree().current_scene
			return cs != null and str(cs.name) == "MainMenu", 30.0)
	_check(to_menu, "host leave: client returned to MainMenu")
	_finish()


func _client_load() -> void:
	_ensure_dir()
	_check(await _wait_marker("load_ready2", 90.0), "client: host loaded save")
	if not await _boot_client():
		_check(false, "client session_ready after load")
		_finish()
		return
	_check(true, "client session_ready after load")
	await _sleep(2.0)
	var saved: Dictionary = await _marker_dict("saved_play")
	var load_state: Dictionary = await _marker_dict("load_ready2")
	var dc := _daycycle()
	_check(int(dc.call("get_day")) == int(saved.get("day", -99)),
		"loaded day matches saved (%d)" % int(saved.get("day", -1)))
	_check(_money() == int(saved.get("money", -99)),
		"loaded money matches saved (%d)" % int(saved.get("money", -1)))
	_check(_count(_local_player(), &"carrot") == int(saved.get("client_carrot", -99)),
		"loaded client carrot restored (%d)" % _count(_local_player(), &"carrot"))
	_check(_count(_local_player(), &"egg") == int(saved.get("client_egg", -99)),
		"loaded client egg restored (%d)" % _count(_local_player(), &"egg"))
	_touch("client_loaded")
	var to_menu := await _wait_until(
		func() -> bool:
			var cs := get_tree().current_scene
			return cs != null and str(cs.name) == "MainMenu", 30.0)
	_check(to_menu, "host leave after load: client returned to MainMenu")
	_finish()


func _daycycle() -> Node:
	return _node("DayCycleManager")
