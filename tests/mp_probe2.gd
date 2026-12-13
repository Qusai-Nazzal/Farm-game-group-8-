extends Node
## Edge-probe two-process driver (F5-F7 deepening pass).
## Run via tools/Run-MpDriver.ps1 -Scene res://tests/mp_probe2.tscn
## Covers: live rain-on-crop + season survival + fruit dormancy (MP),
## egg sell/craft/objective updates (MP), invalid-token + duplicate
## day-advance spam, disconnect-mid-collect egg conservation.

const MARKER_DIR := "user://mp_test"
const MAIN_SCENE := "res://scenes/main/Main.tscn"

var _role := "host"
var _checks := 0
var _failures := 0
var _finished := false
var _client_connected_flag := false


func _ready() -> void:
	for arg_v in OS.get_cmdline_user_args():
		var arg := str(arg_v)
		if arg.begins_with("--role="):
			_role = arg.trim_prefix("--role=")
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
	await get_tree().create_timer(420.0).timeout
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
	var f := FileAccess.open("%s/result_%s.txt" % [MARKER_DIR, _role], FileAccess.WRITE)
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


func _animals() -> Node:
	return _node("AnimalManager")


func _daycycle() -> Node:
	return _node("DayCycleManager")


func _farming() -> Node:
	return _node("FarmingManager")


func _grid() -> Node:
	return _node("FarmGrid")


func _objective() -> Node:
	return _node("ObjectiveManager")


func _local_player() -> Node:
	var gm := _gm()
	if gm == null or not gm.has_method("get_local_player"):
		return null
	return gm.call("get_local_player")


func _player_by_authority(peer_id: int) -> Node:
	var farm := _farm()
	if farm == null:
		return null
	for child in farm.get_children():
		if child is Player and child.get_multiplayer_authority() == peer_id:
			return child
	return null


func _client_player_host_side() -> Node:
	var farm := _farm()
	if farm == null:
		return null
	for child in farm.get_children():
		if child is Player and child.get_multiplayer_authority() != 1:
			return null if false else child
	return null


func _inv_of(player: Node) -> PlayerInventory:
	return player.get_node_or_null("PlayerInventory") as PlayerInventory if player != null else null


func _count(player: Node, item_id: StringName) -> int:
	var inv := _inv_of(player)
	return inv.get_count(item_id) if inv != null else -1


func _money() -> int:
	var eco := _node("EconomyManager")
	return int(eco.call("get_money")) if eco != null else -1


func _chicken(cid: StringName) -> Dictionary:
	var animals := _animals()
	return animals.call("get_chicken", cid) if animals != null else {}


func _teleport_near_local(cid: StringName) -> bool:
	var player := _local_player()
	var ch := _chicken(cid)
	if player == null or ch.is_empty() or not (player is Node2D):
		return false
	(player as Node2D).global_position = (ch["pos"] as Vector2) + Vector2(-8, 0)
	(player as Node2D).velocity = Vector2.ZERO
	player.set("_facing", &"right")
	return true


func _ensure_marker_dir() -> void:
	var dir := DirAccess.open("user://")
	if dir != null and not dir.dir_exists("mp_test"):
		dir.make_dir("mp_test")


func _find_cells() -> Array:
	# Returns [crop_cell, tree_cell]: crop needs SOIL_BED (terrain 1),
	# trees need GRASS (terrain 0; plant_tree rejects SOIL_BED).
	var grid := _grid()
	var found: Array = []
	if grid == null:
		return found
	var snap: Dictionary = grid.call("get_snapshot")
	var size: Array = snap.get("grid_size", [40, 23])
	var crop_cell := Vector2i(-1, -1)
	var tree_cell := Vector2i(-1, -1)
	var histogram := {}
	for y in int(size[1]):
		for x in int(size[0]):
			var cell := Vector2i(x, y)
			var data: Dictionary = grid.call("get_cell", cell)
			var terrain := int(data.get("terrain", 0))
			histogram[terrain] = int(histogram.get(terrain, 0)) + 1
			var free := str(data.get("crop_id", "")).is_empty() \
				and str(data.get("tree_id", "")).is_empty()
			if not free:
				continue
			# Terrain: GRASS=0 SOIL_BED=1 PATH=2 WATER=3 BLOCKED=4.
			# Crops need SOIL_BED; trees need non-SOIL_BED, non-BLOCKED.
			if crop_cell.x < 0 and terrain == 1 and bool(grid.call("is_farmable", cell)):
				crop_cell = cell
			elif tree_cell.x < 0 and terrain != 1 and terrain != 4:
				tree_cell = cell
			if crop_cell.x >= 0 and tree_cell.x >= 0:
				print("TIMELINE2 cells crop=%s tree=%s terrain_hist=%s" % [str(crop_cell), str(tree_cell), str(histogram)])
				return [crop_cell, tree_cell]
	print("TIMELINE2 cell search incomplete crop=%s tree=%s terrain_hist=%s" % [str(crop_cell), str(tree_cell), str(histogram)])
	if crop_cell.x >= 0:
		found.append(crop_cell)
	if tree_cell.x >= 0:
		found.append(tree_cell)
	return found


func _cell_json(cell: Vector2i) -> Dictionary:
	var grid := _grid()
	if grid == null:
		return {}
	var data: Dictionary = grid.call("get_cell", cell)
	var out := {}
	for key in data.keys():
		out[str(key)] = data[key]
	return out


func _obj_progress(objective_id: StringName) -> int:
	var obj := _objective()
	if obj == null or not obj.has_method("get_objective_state"):
		return -1
	var state: Dictionary = obj.call("get_objective_state", objective_id)
	return int(state.get("progress", -1))


# ------------------------------------------------------------------- host
func _run_host() -> void:
	_ensure_marker_dir()
	if _gm().start_host() != OK:
		_check(false, "host start_host OK")
		_finish()
		return
	get_tree().change_scene_to_file(MAIN_SCENE)
	var booted := await _wait_until(func() -> bool: return _local_player() != null, 30.0)
	_check(booted, "host boots and spawns local player")
	if not booted:
		_finish()
		return
	var dc := _daycycle()
	var animals := _animals()
	var grid := _grid()
	var host_player := _local_player()
	_touch("server_up")
	var saw_client := await _wait_until(
		func() -> bool: return _client_player_host_side() != null, 30.0)
	_check(saw_client, "host sees client player spawned")
	_check(await _wait_marker("client_ready2", 30.0), "client session_ready")

	# --- Rain waters crops (live MP) + season survival + fruit dormancy ---
	var rain_day := 3
	for d in range(1, 28):
		if DayCycleManager.weather_for_day(d) == DayCycleManager.WEATHER_RAIN:
			rain_day = d
			break
	dc.call("load_snapshot", {"day": rain_day, "minutes": 360})
	await _sleep(0.5)
	var inv_host := _inv_of(host_player)
	if grid != null and grid.get("database") == null and inv_host != null:
		grid.set("database", inv_host.database)
	var cells := _find_cells()
	_check(cells.size() >= 2, "found two free farmable cells")
	if cells.size() < 2:
		_finish()
		return
	var crop_cell: Vector2i = cells[0]
	var tree_cell: Vector2i = cells[1]
	_check(int(grid.call("till_cell", crop_cell)) == FarmGrid.Result.OK, "host tills crop cell")
	_check(int(grid.call("plant_crop", crop_cell, &"carrot")) == FarmGrid.Result.OK,
		"host plants carrot on rain day")
	_check(int(grid.call("plant_tree", tree_cell, &"apple_tree", rain_day)) == FarmGrid.Result.OK,
		"host plants apple tree")
	_touch("rain_ready", JSON.stringify({
		"cell": [crop_cell.x, crop_cell.y], "tree_cell": [tree_cell.x, tree_cell.y],
		"day": rain_day}))
	dc.call("advance_to_next_day")
	await _sleep(0.5)
	_touch("rain_done", JSON.stringify({
		"crop": _cell_json(crop_cell), "tree": _cell_json(tree_cell)}))
	var hc: Dictionary = _cell_json(crop_cell)
	_check(str(hc.get("crop_id", "")) == "carrot" and int(hc.get("growth_stage", -1)) >= 1,
		"host: rain advance grew carrot (growth=%d)" % int(hc.get("growth_stage", -1)))

	dc.call("load_snapshot", {"day": 28, "minutes": 360})
	await _sleep(0.5)
	dc.call("advance_to_next_day")
	await _sleep(0.5)
	_touch("season_done", JSON.stringify({"crop": _cell_json(crop_cell)}))
	_check(str(_cell_json(crop_cell).get("crop_id", "")) == "carrot",
		"host: crop survives season transition 28->29")

	# Grow tree to fruiting (bounded loop), then dormancy at Autumn (day 57).
	var fruit_ready := false
	for i in 4:
		dc.call("advance_to_next_day")
		await _sleep(0.3)
		if bool(_cell_json(tree_cell).get("fruit_ready", false)):
			fruit_ready = true
			break
	_check(fruit_ready, "host: tree fruited after advances")
	_touch("fruit_state", JSON.stringify({"tree": _cell_json(tree_cell)}))
	dc.call("load_snapshot", {"day": 56, "minutes": 360})
	await _sleep(0.5)
	dc.call("advance_to_next_day")
	await _sleep(0.5)
	_touch("dormancy_done", JSON.stringify({"tree": _cell_json(tree_cell)}))
	_check(str(_cell_json(tree_cell).get("tree_id", "")) == "apple_tree"
		and not bool(_cell_json(tree_cell).get("fruit_ready", true)),
		"host: Autumn transition clears fruit readiness, tree persists")

	# --- Egg economy: collect -> sell -> craft (MP) ---
	_teleport_near_local(&"chicken_0")
	animals.call("pet_chicken", host_player, &"chicken_0")
	dc.call("advance_to_next_day")
	await _sleep(0.5)
	_touch("egg_ready_p")
	await _wait_marker("collect_attempted_p", 40.0)
	await _sleep(0.5)
	var client_p := _client_player_host_side()
	for i in 8:
		print("TIMELINE2 host eggs=%d money=%d at +%ds" % [_count(client_p, &"egg"), _money(), i])
		await _sleep(0.5)
	_check(_count(client_p, &"egg") >= 1, "client collected egg (host copy)")
	_check(_obj_progress(&"collect_eggs") >= 0, "host objective state readable")

	var money_before := _money()
	_touch("sell_setup", JSON.stringify({"money_before": money_before}))
	await _wait_marker("sell_attempted", 40.0)
	await _sleep(0.5)
	_touch("sell_state", JSON.stringify({
		"money_after": _money(), "client_eggs": _count(client_p, &"egg")}))
	_check(_money() == money_before + 12, "host: egg sale paid +12 shared money")
	_check(_count(client_p, &"egg") == 0, "host: sold egg deducted from client inventory")

	# Craft setup: ensure client has egg x2 + tomato x1 (host-authoritative push).
	var inv_c := _inv_of(client_p)
	if inv_c != null:
		inv_c.call("add_item", &"egg", 2)
		inv_c.call("add_item", &"tomato", 1)
		animals.rpc_id(client_p.get_multiplayer_authority(),
			"_receive_animal_inventory", inv_c.get_snapshot())
	await _sleep(0.5)
	_touch("craft_setup", JSON.stringify({
		"eggs": _count(client_p, &"egg"), "tomato": _count(client_p, &"tomato")}))
	await _wait_marker("craft_attempted", 40.0)
	await _sleep(0.5)
	_touch("craft_state", JSON.stringify({
		"omelette": _count(client_p, &"omelette"), "eggs": _count(client_p, &"egg"),
		"tomato": _count(client_p, &"tomato")}))
	_check(_count(client_p, &"omelette") == 1, "host: omelette crafted for client")
	_check(_count(client_p, &"egg") == 0 and _count(client_p, &"tomato") == 0,
		"host: craft consumed egg x2 + tomato x1")

	await _wait_marker("craft2_attempted", 40.0)
	await _sleep(0.5)
	_check(_count(client_p, &"omelette") == 1 and _count(client_p, &"egg") == 0,
		"repeat craft with missing ingredients denied (no dup)")

	# --- Day-advance spam: bad token no-op, 5x correct = exactly +1 ---
	var day_before_spam := int(dc.call("get_day"))
	await _wait_marker("spam_done", 40.0)
	await _sleep(0.5)
	_check(int(dc.call("get_day")) == day_before_spam + 1,
		"spam: exactly one day advanced (bad token + duplicates rejected)")

	# --- Disconnect mid-collect conservation ---
	_teleport_near_local(&"chicken_0")
	animals.call("pet_chicken", host_player, &"chicken_0")
	dc.call("advance_to_next_day")
	await _sleep(0.5)
	var eggs_before_disc := _count(client_p, &"egg")
	_touch("disc_egg", JSON.stringify({"eggs_before": eggs_before_disc}))
	var gone := await _wait_until(
		func() -> bool: return _client_player_host_side() == null, 30.0)
	_check(gone, "host: client player removed after mid-collect disconnect")
	await _sleep(1.5)
	var fm := _farming()
	var stash: Dictionary = fm.get("_disconnected_client_state") if fm != null else {}
	var stash_eggs := 0
	var stash_inv: Dictionary = stash.get("inventory", {})
	for slot_v in (stash_inv.get("slots", []) as Array):
		var slot := slot_v as Dictionary
		if str(slot.get("item_id", "")) == "egg":
			stash_eggs += int(slot.get("quantity", 0))
	var egg_still_ready := bool(_chicken(&"chicken_0").get("egg_ready", false))
	_touch("disc_state", JSON.stringify({
		"egg_ready": egg_still_ready, "stash_eggs": stash_eggs,
		"eggs_before": eggs_before_disc}))
	_check((1 if egg_still_ready else 0) + (stash_eggs - eggs_before_disc) == 1,
		"disconnect-mid-collect: egg conserved (ready=%s stash=%d before=%d)"
		% [str(egg_still_ready), stash_eggs, eggs_before_disc])
	await _wait_marker("client_rejoined2", 40.0)
	await _sleep(1.0)
	_check(_count(_client_player_host_side(), &"egg") == stash_eggs,
		"rejoin after mid-collect disconnect restores stashed eggs")
	_finish()


# ----------------------------------------------------------------- client
func _run_client() -> void:
	_ensure_marker_dir()
	_check(await _wait_marker("server_up", 60.0), "client: host server up")
	var gm := _gm()
	if gm.start_client("127.0.0.1") == OK:
		gm.connection_succeeded.connect(_on_client_connected, CONNECT_ONE_SHOT)
	else:
		_check(false, "client start_client OK")
		_finish()
		return
	var ready := await _wait_until(
		func() -> bool: return bool(_gm().get("session_ready")), 30.0)
	_check(ready, "client session_ready")
	if not ready:
		_finish()
		return
	await _sleep(1.5)
	_touch("client_ready2")

	var rain_data: Dictionary = await _marker_dict("rain_ready")
	var cell_arr: Array = rain_data.get("cell", [0, 0])
	var crop_cell := Vector2i(int(cell_arr[0]), int(cell_arr[1]))
	var tree_arr: Array = rain_data.get("tree_cell", [0, 0])
	var tree_cell := Vector2i(int(tree_arr[0]), int(tree_arr[1]))
	var grid := _grid()
	var planted := await _wait_until(
		func() -> bool:
			if grid == null:
				return false
			var d: Dictionary = grid.call("get_cell", crop_cell)
			return str(d.get("crop_id", "")) == "carrot", 20.0)
	_check(planted, "client mirrors planted carrot (cell_changed)")
	var rain_done: Dictionary = await _marker_dict("rain_done")
	var host_growth := int((rain_done.get("crop", {}) as Dictionary).get("growth_stage", -99))
	var grew := await _wait_until(
		func() -> bool:
			if grid == null:
				return false
			var d2: Dictionary = grid.call("get_cell", crop_cell)
			return int(d2.get("growth_stage", -1)) == host_growth and host_growth >= 1, 20.0)
	_check(grew, "client: rain-advance growth mirrors host (stage=%d)" % host_growth)

	await _read_marker_async("season_done", 40.0)
	var survived := await _wait_until(
		func() -> bool:
			if grid == null:
				return false
			var d3: Dictionary = grid.call("get_cell", crop_cell)
			return str(d3.get("crop_id", "")) == "carrot", 20.0)
	_check(survived, "client: crop survives season transition (mirrored)")

	await _read_marker_async("fruit_state", 40.0)
	var fruited := await _wait_until(
		func() -> bool:
			if grid == null:
				return false
			var d4: Dictionary = grid.call("get_cell", tree_cell)
			return bool(d4.get("fruit_ready", false)), 25.0)
	_check(fruited, "client mirrors fruit readiness")
	await _read_marker_async("dormancy_done", 40.0)
	var dormant := await _wait_until(
		func() -> bool:
			if grid == null:
				return false
			var d5: Dictionary = grid.call("get_cell", tree_cell)
			return str(d5.get("tree_id", "")) == "apple_tree" \
				and not bool(d5.get("fruit_ready", true)), 20.0)
	_check(dormant, "client mirrors Autumn dormancy (ready cleared, tree persists)")

	# Egg collect -> sell -> craft (MP).
	await _read_marker_async("egg_ready_p", 40.0)
	var animals := _animals()
	_teleport_near_local(&"chicken_0")
	await _sleep(1.0)
	animals.rpc_id(1, "request_collect", &"chicken_0")
	await _sleep(2.0)
	_touch("collect_attempted_p")
	var got_egg := await _wait_until(
		func() -> bool: return _count(_local_player(), &"egg") >= 1, 10.0)
	_check(got_egg, "client received egg (probe2)")
	var obj_collect := await _wait_until(
		func() -> bool: return _obj_progress(&"collect_eggs") >= 1, 10.0)
	_check(obj_collect, "client objective collect_eggs progressed")

	var sell_setup: Dictionary = await _marker_dict("sell_setup")
	var money_before := int(sell_setup.get("money_before", -1))
	var farming := _farming()
	farming.rpc_id(1, "request_sell", &"egg", 1)
	await _sleep(2.0)
	_touch("sell_attempted")
	var sold := await _wait_until(
		func() -> bool: return _money() == money_before + 12, 10.0)
	_check(sold, "client money +12 after egg sale (shared wallet synced)")
	_check(_count(_local_player(), &"egg") == 0, "client egg deducted after sale")
	var obj_sell := await _wait_until(
		func() -> bool: return _obj_progress(&"sell_produce") >= 1, 10.0)
	_check(obj_sell, "client objective sell_produce progressed")

	await _read_marker_async("craft_setup", 40.0)
	var craft := _node("CraftingManager")
	craft.rpc_id(1, "request_craft", &"omelette")
	await _sleep(2.0)
	_touch("craft_attempted")
	var crafted := await _wait_until(
		func() -> bool: return _count(_local_player(), &"omelette") >= 1, 10.0)
	_check(crafted, "client crafted omelette via RPC")
	_check(_count(_local_player(), &"egg") == 0 and _count(_local_player(), &"tomato") == 0,
		"client ingredients consumed (egg x2, tomato x1)")
	var obj_craft := await _wait_until(
		func() -> bool: return _obj_progress(&"craft_first") >= 1, 10.0)
	_check(obj_craft, "client objective craft_first progressed")
	craft.rpc_id(1, "request_craft", &"omelette")
	await _sleep(1.5)
	_touch("craft2_attempted")
	_check(_count(_local_player(), &"omelette") == 1,
		"repeat craft denied client-side (no duplicate)")

	# Day-advance spam: bad token, then correct token x5 same tick.
	var dc := _daycycle()
	var day_now := int(dc.call("get_day"))
	var token := int(_gm().get("session_token"))
	dc.rpc_id(1, "request_advance_day", day_now, token + 991)
	await _sleep(1.2)
	for i in 5:
		dc.rpc_id(1, "request_advance_day", day_now, token)
	await _sleep(2.0)
	_touch("spam_done")
	var day_ok := await _wait_until(
		func() -> bool: return int(_daycycle().call("get_day")) == day_now + 1, 10.0)
	_check(day_ok, "client day advanced exactly once under spam")

	# Disconnect mid-collect, then rejoin and check conservation.
	var disc_data: Dictionary = await _marker_dict("disc_egg")
	var eggs_before_disc := int(disc_data.get("eggs_before", _count(_local_player(), &"egg")))
	_teleport_near_local(&"chicken_0")
	await _sleep(1.0)
	animals = _animals()
	animals.rpc_id(1, "request_collect", &"chicken_0")
	_gm().call("disconnect_network")
	await _sleep(3.0)
	_client_connected_flag = false
	if _gm().start_client("127.0.0.1") == OK:
		_gm().connection_succeeded.connect(_on_client_connected, CONNECT_ONE_SHOT)
	else:
		_check(false, "probe2 rejoin start_client OK")
		_finish()
		return
	var re_ready := await _wait_until(
		func() -> bool: return bool(_gm().get("session_ready")), 30.0)
	_check(re_ready, "probe2 rejoin session_ready")
	await _sleep(2.0)
	_touch("client_rejoined2")
	var eggs_now := _count(_local_player(), &"egg")
	var replica_ready := bool(_chicken(&"chicken_0").get("egg_ready", false))
	_check(eggs_now + (1 if replica_ready else 0) == eggs_before_disc + 1,
		"client conservation after mid-collect disconnect (eggs=%d ready=%s before=%d)"
		% [eggs_now, str(replica_ready), eggs_before_disc])
	var to_menu := await _wait_until(
		func() -> bool:
			var cs := get_tree().current_scene
			return cs != null and str(cs.name) == "MainMenu", 25.0)
	_check(to_menu, "host leave: client returned to MainMenu (probe2)")
	_finish()


func _marker_dict(name: String) -> Dictionary:
	var text := await _read_marker_async(name, 40.0)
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
