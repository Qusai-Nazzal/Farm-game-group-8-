extends Node
## Two-process multiplayer driver (F5-F7 regression).
## Run host:  godot --headless --path . res://tests/mp_driver.tscn -- --role=host
## Run client: godot --headless --path . res://tests/mp_driver.tscn -- --role=client
## Coordination via marker files in user://mp_test/. Writes
## result_<role>.txt with CHECK lines; exit 0 = all checks passed.

const MARKER_DIR := "user://mp_test"
const MAIN_SCENE := "res://scenes/main/Main.tscn"
const MP_SAVE := "user://mp_test/mp_save.json"

var _role := "host"
var _checks := 0
var _failures := 0
var _finished := false
var _start_msec := 0


func _ready() -> void:
	_start_msec = Time.get_ticks_msec()
	for arg_v in OS.get_cmdline_user_args():
		var arg := str(arg_v)
		if arg.begins_with("--role="):
			_role = arg.trim_prefix("--role=")
	# Survive scene changes triggered by the driver itself. Adoption must
	# be deferred: remove_child is illegal during _ready propagation.
	call_deferred("_adopt_and_start")


func _adopt_and_start() -> void:
	var parent := get_parent()
	if parent != null and parent != get_tree().root:
		parent.remove_child(self)
		get_tree().root.add_child(self)
	# Detach from current_scene so change_scene_to_file() does not free us.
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
	var lines: Array[String] = []
	lines.append("role=%s checks=%d failures=%d %s" % [_role, _checks, _failures, extra])
	var f := FileAccess.open("%s/result_%s.txt" % [MARKER_DIR, _role], FileAccess.WRITE)
	if f != null:
		f.store_string("\n".join(lines))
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


func _enet_connected() -> bool:
	var peer := multiplayer.multiplayer_peer
	if peer == null or peer is OfflineMultiplayerPeer:
		return false
	return peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED


var _client_connected_flag := false


func _on_client_connected() -> void:
	_client_connected_flag = true
	get_tree().change_scene_to_file(MAIN_SCENE)


func _gm() -> Node:
	if not is_inside_tree():
		return null
	return get_tree().root.get_node_or_null("GameManager")


func _farm() -> Node:
	if not is_inside_tree():
		return null
	var main := get_tree().root.get_node_or_null("Main")
	return main.get_node_or_null("Farm") if main != null else null


func _animals() -> Node:
	var farm := _farm()
	return farm.get_node_or_null("AnimalManager") if farm != null else null


func _daycycle() -> Node:
	var farm := _farm()
	return farm.get_node_or_null("DayCycleManager") if farm != null else null


func _saver() -> Node:
	if not is_inside_tree():
		return null
	var main := get_tree().root.get_node_or_null("Main")
	return main.get_node_or_null("SaveService") if main != null else null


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
			return child
	return null


func _inv_of(player: Node) -> PlayerInventory:
	return player.get_node_or_null("PlayerInventory") as PlayerInventory if player != null else null


func _eggs(player: Node) -> int:
	var inv := _inv_of(player)
	return inv.get_count(&"egg") if inv != null else -1


func _chicken(cid: StringName) -> Dictionary:
	var animals := _animals()
	return animals.call("get_chicken", cid) if animals != null else {}


func _teleport_near_local(cid: StringName, offset := Vector2(-8, 0)) -> bool:
	var player := _local_player()
	var ch := _chicken(cid)
	if player == null or ch.is_empty() or not (player is Node2D):
		return false
	(player as Node2D).global_position = (ch["pos"] as Vector2) + offset
	(player as Node2D).velocity = Vector2.ZERO
	player.set("_facing", &"right")
	return true


func _ensure_marker_dir() -> void:
	var dir := DirAccess.open("user://")
	if dir != null and not dir.dir_exists("mp_test"):
		dir.make_dir("mp_test")


func _boot_host() -> bool:
	_ensure_marker_dir()
	if _gm().start_host() != OK:
		_check(false, "host start_host OK")
		return false
	get_tree().change_scene_to_file(MAIN_SCENE)
	return await _wait_until(func() -> bool: return _local_player() != null, 30.0)


func _boot_client() -> bool:
	_ensure_marker_dir()
	if _gm().start_client("127.0.0.1") != OK:
		_check(false, "client start_client OK")
		return false
	get_tree().change_scene_to_file(MAIN_SCENE)
	return await _wait_until(
		func() -> bool: return bool(_gm().get("session_ready")), 30.0)


# ------------------------------------------------------------------- host
func _run_host() -> void:
	if not await _boot_host():
		_check(false, "host boots and spawns local player")
		_finish()
		return
	_check(true, "host boots and spawns local player")

	# Pre-seed an egg solo (before any client joins) for the join-race probe.
	var animals := _animals()
	_check(animals != null, "host: AnimalManager present")
	var host_player := _local_player()
	_teleport_near_local(&"chicken_2")
	var petted := bool(animals.call("pet_chicken", host_player, &"chicken_2"))
	_check(petted, "host solo pet chicken_2 (egg preseed)")
	var dc := _daycycle()
	var advanced := bool(dc.call("advance_to_next_day"))
	_check(advanced, "host solo advance day (egg preseed)")
	_check(bool(_chicken(&"chicken_2").get("egg_ready", false)), "host solo: egg_ready after advance")
	_touch("grid_hash_preseed", _grid_hash())
	_touch("server_up")

	# Client joins (normal late-join path).
	var saw_client := await _wait_until(
		func() -> bool: return _client_player_host_side() != null, 30.0)
	_check(saw_client, "host sees client player spawned")
	var client_ready := await _wait_marker("client_ready", 30.0)
	_check(client_ready, "client reports session_ready")
	await _wait_marker("probe_done", 30.0)
	var probe_host_egg := bool(_chicken(&"chicken_2").get("egg_ready", false))
	var probe_client_eggs := _eggs(_client_player_host_side())
	_touch("probe_host_state", JSON.stringify({
		"chicken_2_egg_ready": probe_host_egg, "client_eggs_hostcopy": probe_client_eggs}))
	_check(probe_host_egg, "join-race probe: egg conserved (still ready, not destroyed)")
	_check(probe_client_eggs == 0, "join-race probe: no premature egg grant")

	# Main collect flow on chicken_0: host pets (host-authoritative), advances.
	_teleport_near_local(&"chicken_0")
	_check(bool(animals.call("pet_chicken", host_player, &"chicken_0")), "host pet chicken_0")
	_check(bool(dc.call("advance_to_next_day")), "host advance day for chicken_0 egg")
	_check(bool(_chicken(&"chicken_0").get("egg_ready", false)), "host: chicken_0 egg_ready")
	_touch("egg_ready_1", JSON.stringify({
		"day": int(dc.call("get_day")), "weather": int(dc.call("get_weather")),
		"season": int(dc.call("get_season"))}))
	var saver0 := _saver()
	_check(saver0 != null and str(saver0.call("peek_save_kind", "user://save.json")) == "multiplayer",
		"host autosave at day boundary wrote MP envelope to default slot")

	await _wait_marker("collect_attempted_1", 30.0)
	await _sleep(1.0)
	var c1 := _client_player_host_side()
	_touch("host_state_1", JSON.stringify({
		"egg_ready": bool(_chicken(&"chicken_0").get("egg_ready", false)),
		"client_eggs": _eggs(c1)}))
	_check(not bool(_chicken(&"chicken_0").get("egg_ready", false)),
		"client collect consumed egg (host authoritative state)")
	_check(_eggs(c1) == 1, "client egg granted exactly once (host copy)")

	# Full-inventory safety on chicken_1.
	_fill_client_inventory()
	await _wait_marker("fullinv_confirmed", 20.0)
	_teleport_near_local(&"chicken_1")
	animals.call("pet_chicken", host_player, &"chicken_1")
	dc.call("advance_to_next_day")
	_touch("egg_ready_2")
	await _wait_marker("collect_attempted_2", 30.0)
	await _sleep(1.0)
	var c2 := _client_player_host_side()
	_touch("host_state_2", JSON.stringify({
		"egg_ready": bool(_chicken(&"chicken_1").get("egg_ready", false)),
		"client_eggs": _eggs(c2)}))
	_check(bool(_chicken(&"chicken_1").get("egg_ready", false)),
		"full inventory: egg NOT lost (still ready)")
	# Note: the fill snapshot replaces the client inventory (egg purged),
	# so the no-grant baseline here is 0 eggs.
	_check(_eggs(c1) == 0, "full inventory: no egg granted")

	# Free one slot, client collects successfully.
	_free_client_slot()
	_touch("inv_freed")
	await _wait_marker("collect_attempted_3", 30.0)
	await _sleep(1.0)
	var c3 := _client_player_host_side()
	_touch("host_state_3", JSON.stringify({
		"egg_ready": bool(_chicken(&"chicken_1").get("egg_ready", false)),
		"client_eggs": _eggs(c3)}))
	_check(not bool(_chicken(&"chicken_1").get("egg_ready", false)),
		"after freeing slot: collect succeeds")
	_check(_eggs(c3) == 1, "client eggs == 1 after recovery collect")

	# Invalid/distant/duplicate requests on chicken_2 (egg may still be
	# ready from preseed; ensure one is ready, then let client attack it).
	if not bool(_chicken(&"chicken_2").get("egg_ready", false)):
		_teleport_near_local(&"chicken_2")
		animals.call("pet_chicken", host_player, &"chicken_2")
		dc.call("advance_to_next_day")
	_check(bool(_chicken(&"chicken_2").get("egg_ready", false)), "setup: chicken_2 egg_ready for invalid tests")
	_touch("egg_ready_3")
	await _wait_marker("invalid_done", 40.0)
	await _sleep(1.0)
	var c4 := _client_player_host_side()
	_touch("host_state_4", JSON.stringify({
		"egg_ready": bool(_chicken(&"chicken_2").get("egg_ready", false)),
		"client_eggs": _eggs(c4)}))
	_check(_eggs(c4) == 2, "distant+duplicate attacks granted exactly one egg total (2)")
	_check(not bool(_chicken(&"chicken_2").get("egg_ready", false)),
		"chicken_2 egg consumed exactly once")

	# Weather/season sync: jump host to day 27, then advance twice (28, 29-season).
	dc.call("load_snapshot", {"day": 27, "minutes": 360})
	await _sleep(0.5)
	_touch("wx_day27", JSON.stringify(_wx_state(dc)))
	await _wait_marker("wx_ack_27", 30.0)
	dc.call("advance_to_next_day")
	await _sleep(0.5)
	_touch("wx_day28", JSON.stringify(_wx_state(dc)))
	await _wait_marker("wx_ack_28", 30.0)
	# Client opens a modal (input blocked) while the host advances the day.
	await _wait_marker("modal_blocked", 30.0)
	dc.call("advance_to_next_day")
	await _sleep(0.5)
	_touch("wx_day29", JSON.stringify(_wx_state(dc)))
	_check(int(dc.call("get_day")) == 29 and int(dc.call("get_season")) == 1,
		"host: day 29 is Summer (season boundary crossed)")

	# Save: host writes MP envelope; record fingerprint for client-attempt check.
	var saver := _saver()
	_check(saver != null and bool(saver.call("save_game", MP_SAVE)), "host save_game (MP envelope)")
	_check(str(saver.call("peek_save_kind", MP_SAVE)) == "multiplayer", "saved envelope kind == multiplayer")
	var save_md5_before := _file_md5(MP_SAVE)
	var host_cp := _client_player_host_side()
	_touch("saved", JSON.stringify({
		"day": int(dc.call("get_day")), "weather": int(dc.call("get_weather")),
		"season": int(dc.call("get_season")), "money": _money(),
		"host_eggs": _eggs(_local_player()), "client_eggs": _eggs(host_cp),
		"client_pos": _pos_of(host_cp), "host_pos": _pos_of(_local_player())}))
	await _wait_marker("client_save_attempted", 30.0)
	_check(_file_md5(MP_SAVE) == save_md5_before, "client save attempt did not modify save file")

	# Disconnect + rejoin.
	var disc_seen := await _wait_until(
		func() -> bool: return _client_player_host_side() == null, 25.0)
	_check(disc_seen, "host: client player removed after disconnect")
	var rejoin_seen := await _wait_until(
		func() -> bool: return _client_player_host_side() != null, 40.0)
	_check(rejoin_seen, "host: client rejoined and respawned")
	await _wait_marker("client_rejoined", 30.0)
	await _sleep(1.0)
	var c5 := _client_player_host_side()
	_touch("host_state_rejoin", JSON.stringify({
		"client_eggs": _eggs(c5), "day": int(dc.call("get_day"))}))
	_check(_eggs(c5) == 2, "rejoin: client inventory restored (2 eggs)")
	var host_text_before := str(_gm().call("get_binding_text", &"interact"))
	await _wait_marker("binding_done", 30.0)
	var host_text_after := str(_gm().call("get_binding_text", &"interact"))
	_check(host_text_before == host_text_after,
		"host binding unchanged by client remap (%s)" % host_text_after)

	# F7 split setup: client inv := carrot x5 in slot 0, host-authoritative.
	var c6 := _client_player_host_side()
	var inv6 := _inv_of(c6)
	if inv6 != null:
		var slots6: Array = []
		slots6.append({"item_id": "carrot", "quantity": 5})
		for i in 11:
			slots6.append({"item_id": "", "quantity": 0})
		inv6.load_snapshot({"slot_count": 12, "hotbar_slot_count": 4,
			"selected_slot": 0, "slots": slots6})
		var animals6 := _animals()
		if animals6 != null and c6.get_multiplayer_authority() != 1:
			animals6.rpc_id(c6.get_multiplayer_authority(), "_receive_animal_inventory", inv6.get_snapshot())
	_touch("split_setup")
	await _wait_marker("split_done", 30.0)
	await _sleep(0.5)
	var inv6_after := _inv_of(_client_player_host_side())
	_check(inv6_after != null and int(inv6_after.get_slot(0).get("quantity", 0)) == 3 \
		and int(inv6_after.get_slot(1).get("quantity", 0)) == 2,
		"host copy reflects client split (authoritative)")

	# Simultaneous collect race on chicken_0.
	_teleport_near_local(&"chicken_0")
	animals.call("pet_chicken", host_player, &"chicken_0")
	dc.call("advance_to_next_day")
	await _wait_marker("sim_ready", 30.0)
	# Re-place the host player next to the (possibly wandered) chicken and
	# count eggs by explicit authority (local-player group order is not
	# a reliable way to tell the two inventories apart on the host).
	_teleport_near_local(&"chicken_0")
	var sim_client_id := 0
	var sim_peers := multiplayer.get_peers()
	if not sim_peers.is_empty():
		sim_client_id = int(sim_peers[0])
	var sim_eggs_before := _eggs(_player_by_authority(1)) + _eggs(_player_by_authority(sim_client_id))
	_touch("sim_go")
	animals.call("try_interact", host_player)
	await _wait_marker("sim_done", 30.0)
	await _sleep(1.0)
	var sim_eggs_after := _eggs(_player_by_authority(1)) + _eggs(_player_by_authority(sim_client_id))
	_touch("host_state_sim", JSON.stringify({
		"total_eggs_granted": sim_eggs_after - sim_eggs_before,
		"egg_ready": bool(_chicken(&"chicken_0").get("egg_ready", false))}))
	_check(sim_eggs_after - sim_eggs_before == 1, "simultaneous collect: exactly one egg granted total")
	_finish()


func _grid_hash() -> String:
	var farm := _farm()
	var grid: Node = farm.get_node_or_null("FarmGrid") if farm != null else null
	if grid == null or not grid.has_method("get_snapshot"):
		return ""
	var text := JSON.stringify(grid.call("get_snapshot"))
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_MD5)
	ctx.update(text.to_utf8_buffer())
	return ctx.finish().hex_encode()


func _wx_state(dc: Node) -> Dictionary:
	return {"day": int(dc.call("get_day")), "weather": int(dc.call("get_weather")),
		"season": int(dc.call("get_season"))}


func _money() -> int:
	var farm := _farm()
	var eco: Node = farm.get_node_or_null("EconomyManager") if farm != null else null
	return int(eco.call("get_money")) if eco != null else -1


func _pos_of(player: Node) -> Array:
	if player == null or not (player is Node2D):
		return [0.0, 0.0]
	var p := (player as Node2D).global_position
	return [p.x, p.y]


func _file_md5(path: String) -> String:
	if not FileAccess.file_exists(path):
		return ""
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	var data := f.get_buffer(f.get_length())
	f.close()
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_MD5)
	ctx.update(data)
	return ctx.finish().hex_encode()


func _full_inventory_snapshot(player: Node) -> Dictionary:
	var inv := _inv_of(player)
	var db: ItemDatabase = inv.database if inv != null else null
	if inv == null or db == null:
		return {}
	var candidates: Array[StringName] = [
		&"hoe", &"watering_can", &"carrot_seed", &"cabbage_seed", &"pumpkin_seed",
		&"tomato_seed", &"turnip_seed", &"wheat_seed", &"carrot", &"cabbage",
		&"pumpkin", &"tomato", &"copper_hoe", &"steel_hoe", &"egg"]
	var slots: Array = []
	for cid in candidates:
		if slots.size() >= 12:
			break
		var def: ItemDefinition = db.get_item(cid)
		if def != null:
			slots.append({"item_id": str(cid), "quantity": 1})
	while slots.size() < 12:
		slots.append({"item_id": "carrot", "quantity": 1})
	return {"slot_count": 12, "hotbar_slot_count": 4, "selected_slot": 0, "slots": slots}


func _fill_client_inventory() -> void:
	var client := _client_player_host_side()
	var inv := _inv_of(client)
	if client == null or inv == null:
		_check(false, "host: fill client inventory (client present)")
		return
	var snap := _full_inventory_snapshot(client)
	var ok := bool(inv.load_snapshot(snap))
	_check(ok, "host: client inventory filled (12 slots)")
	var animals := _animals()
	if animals != null and client.get_multiplayer_authority() != 1:
		animals.rpc_id(client.get_multiplayer_authority(), "_receive_animal_inventory", inv.get_snapshot())


func _free_client_slot() -> void:
	var client := _client_player_host_side()
	var inv := _inv_of(client)
	if inv == null:
		return
	var snap: Dictionary = inv.get_snapshot()
	var slots: Array = (snap["slots"] as Array).duplicate()
	slots[5] = {"item_id": "", "quantity": 0}
	snap["slots"] = slots
	inv.load_snapshot(snap)
	var animals := _animals()
	if animals != null and client.get_multiplayer_authority() != 1:
		animals.rpc_id(client.get_multiplayer_authority(), "_receive_animal_inventory", inv.get_snapshot())


# ----------------------------------------------------------------- client
func _run_client() -> void:
	_ensure_marker_dir()
	var server_up := await _wait_marker("server_up", 60.0)
	_check(server_up, "client: host server up (preseeded)")
	if not server_up:
		_finish()
		return
	if _gm().start_client("127.0.0.1") == OK:
		_gm().connection_succeeded.connect(_on_client_connected, CONNECT_ONE_SHOT)
	else:
		_check(false, "client start_client OK")
		_finish()
		return
	# Mirror the real menu flow: load the game scene from the
	# connection_succeeded callback itself. Polling first (even per-frame)
	# lets host replication packets arrive before Main exists, which
	# drops spawns/RPCs ("Node not found: Main/Farm/...").
	var connected := await _wait_until(
		func() -> bool: return _client_connected_flag, 30.0)
	_check(connected, "client ENet connected before scene load")
	if not connected:
		_finish()
		return

	# Join-race probe: hammer collect BEFORE session_ready applies.
	var probe_deadline := Time.get_ticks_msec() + 8000
	while Time.get_ticks_msec() < probe_deadline and not bool(_gm().get("session_ready")):
		var lp := _local_player()
		var animals0 := _animals()
		if lp != null and animals0 != null:
			_teleport_near_local(&"chicken_2")
			animals0.rpc_id(1, "request_collect", &"chicken_2")
		await get_tree().create_timer(0.15).timeout
	var ready := await _wait_until(
		func() -> bool: return bool(_gm().get("session_ready")), 30.0)
	_check(ready, "client session_ready (initial sync applied)")
	if not ready:
		_touch("probe_done")
		_finish()
		return
	await _sleep(2.0)
	_touch("probe_done")
	# Conservation (client view): preseeded egg still ready on the replica
	# and no egg in inventory. A pre-sync grant destroyed by the bundle
	# would show egg_ready=false here with eggs==0 as well, so also wait
	# briefly for the host verdict marker to arrive before judging.
	await _wait_marker("probe_host_state", 20.0)
	_check(bool(_chicken(&"chicken_2").get("egg_ready", false)),
		"client replica: preseeded egg conserved through join")
	_check(_eggs(_local_player()) == 0, "client side: no phantom egg after join probe")

	# Animal snapshot visibility: three chickens, ids stable.
	var animals := _animals()
	_check(animals != null and (animals.call("get_chickens") as Array).size() == 3,
		"client sees three chickens")
	# Farm-state sync: bundle grid snapshot must match the host's
	# post-preseed grid exactly (F6/farming state transfer on join).
	var want_grid_hash := _read_marker("grid_hash_preseed")
	_check(not want_grid_hash.is_empty() and _grid_hash() == want_grid_hash,
		"initial bundle farm_grid matches host (hash %s)" % want_grid_hash.substr(0, 8))
	_touch("client_ready")

	# Main collect (chicken_0).
	var egg1 := await _wait_marker("egg_ready_1", 40.0)
	_check(egg1, "client: egg_ready_1 signalled")
	var saw_egg1 := await _wait_until(
		func() -> bool: return bool(_chicken(&"chicken_0").get("egg_ready", false)), 15.0)
	_check(saw_egg1, "client mirrors chicken_0 egg_ready=true")
	_teleport_near_local(&"chicken_0")
	await _sleep(1.0)
	animals.rpc_id(1, "request_collect", &"chicken_0")
	await _sleep(2.0)
	_touch("collect_attempted_1")
	var got1 := await _wait_until(
		func() -> bool: return _eggs(_local_player()) == 1, 10.0)
	_check(got1, "client inventory received egg via collect grant path")

	# Full inventory (chicken_1): wait until filled snapshot arrives.
	await _wait_marker("egg_ready_2", 60.0)
	var saw_egg2 := await _wait_until(
		func() -> bool: return bool(_chicken(&"chicken_1").get("egg_ready", false)), 15.0)
	_check(saw_egg2, "client mirrors chicken_1 egg_ready=true")
	await _wait_until(func() -> bool: return _occupied_slots() == 12, 15.0)
	_touch("fullinv_confirmed")
	await _sleep(0.5)
	_teleport_near_local(&"chicken_1")
	await _sleep(1.0)
	animals.rpc_id(1, "request_collect", &"chicken_1")
	await _sleep(2.0)
	_touch("collect_attempted_2")
	_check(_eggs(_local_player()) == 0, "full inventory: collect failed safely (eggs still 0 after fill)")
	_check(bool(_chicken(&"chicken_1").get("egg_ready", false)), "full inventory: egg still ready client-side")

	# Freed slot -> collect succeeds.
	await _wait_marker("inv_freed", 40.0)
	await _wait_until(func() -> bool: return _occupied_slots() < 12, 15.0)
	_teleport_near_local(&"chicken_1")
	await _sleep(1.0)
	animals.rpc_id(1, "request_collect", &"chicken_1")
	await _sleep(2.0)
	_touch("collect_attempted_3")
	var got2 := await _wait_until(
		func() -> bool: return _eggs(_local_player()) == 1, 10.0)
	_check(got2, "after freeing slot: client eggs == 1")

	# Distant + duplicate attacks (chicken_2).
	await _wait_marker("egg_ready_3", 40.0)
	var lp2 := _local_player()
	if lp2 != null and lp2 is Node2D:
		(lp2 as Node2D).global_position = Vector2(600, 40)
	await _sleep(1.0)
	animals.rpc_id(1, "request_collect", &"chicken_2")
	await _sleep(1.0)
	_teleport_near_local(&"chicken_2")
	await _sleep(1.0)
	for i in 4:
		animals.rpc_id(1, "request_collect", &"chicken_2")
	await _sleep(2.0)
	_touch("invalid_done")
	var got3 := await _wait_until(
		func() -> bool: return _eggs(_local_player()) == 2, 10.0)
	_check(got3, "distant rejected + duplicates collapsed: eggs == 2")

	# Weather mirror checks.
	for marker in ["wx_day27", "wx_day28", "wx_day29"]:
		await _wait_marker(marker, 40.0)
		var data_v = JSON.parse_string(_read_marker(marker))
		if data_v is Dictionary:
			var want: Dictionary = data_v
			var day := int(want.get("day", -1))
			var ok := await _wait_wx(day, int(want.get("weather", -99)),
				int(want.get("season", -99)), 15.0)
			_check(ok, "client mirrors %s (day=%d weather=%d season=%d)" % [
				marker, day, int(want.get("weather", -1)), int(want.get("season", -1))])
			_touch("wx_ack_%d" % day)
			if marker == "wx_day28":
				# Simulate an open modal: local input blocked while the
				# host advances the day; client must still mirror it.
				var lp_modal := _local_player()
				if lp_modal != null:
					lp_modal.call("set_input_enabled", false)
				_touch("modal_blocked")
			if marker == "wx_day29":
				var lp_free := _local_player()
				if lp_free != null:
					lp_free.call("set_input_enabled", true)

	# Client must not write saves.
	var saved := await _read_marker_async("saved", 40.0)
	var saver := _saver()
	_check(saver != null, "client: SaveService present")
	if saver != null:
		var cap: Dictionary = saver.call("capture_snapshot")
		_check(cap.is_empty(), "client capture_snapshot refused (host-only saves)")
		_check(not bool(saver.call("save_game", MP_SAVE)), "client save_game refused")
	_touch("client_save_attempted")

	# Disconnect (mid-session) and rejoin.
	_gm().call("disconnect_network")
	_touch("client_disconnected")
	await _sleep(4.0)
	_client_connected_flag = false
	if _gm().start_client("127.0.0.1") == OK:
		_gm().connection_succeeded.connect(_on_client_connected, CONNECT_ONE_SHOT)
	else:
		_check(false, "client rejoin start_client OK")
		_finish()
		return
	var reconnected := await _wait_until(
		func() -> bool: return _client_connected_flag, 30.0)
	_check(reconnected, "client rejoin: ENet reconnected before scene load")
	var re_ready := await _wait_until(
		func() -> bool: return bool(_gm().get("session_ready")), 30.0)
	_check(re_ready, "client rejoin: session_ready after reconnect")
	await _sleep(2.0)
	var saved_data = JSON.parse_string(saved) if not saved.is_empty() else {}
	var want_day := 29
	var want_eggs := 2
	if saved_data is Dictionary:
		want_day = int(saved_data.get("day", 29))
		want_eggs = int(saved_data.get("client_eggs", 2))
	var dc2 := _daycycle()
	_check(dc2 != null and int(dc2.call("get_day")) == want_day,
		"rejoin: day restored (=%d)" % want_day)
	_check(_eggs(_local_player()) == want_eggs,
		"rejoin: inventory restored (eggs=%d)" % want_eggs)
	_touch("client_rejoined")

	# F7: per-process input independence. Remap interact->F6 locally;
	# the host process binding must remain untouched (separate InputMap).
	var gm_client := _gm()
	var binding_before := str(gm_client.call("get_binding_text", &"interact"))
	# Toggle so reruns are not defeated by the persisted settings.cfg
	# already containing last run's remap (shared user:// on this host).
	var target_key := KEY_F7 if binding_before == "F6" else KEY_F6
	var ev := InputEventKey.new()
	ev.physical_keycode = target_key
	gm_client.call("set_binding", &"interact", ev)
	var binding_after := str(gm_client.call("get_binding_text", &"interact"))
	_check(binding_after != binding_before,
		"client remap applied locally (%s -> %s)" % [binding_before, binding_after])
	_touch("binding_done")
	# Restore defaults so the shared user:// profile is left clean for
	# interactive sessions (bindings persist in settings.cfg).
	gm_client.call("reset_input_bindings")

	# F7: inventory split over RPC (host-authoritative).
	await _wait_marker("split_setup", 40.0)
	var inv_now := await _wait_until(
		func() -> bool:
			var inv := _inv_of(_local_player())
			return inv != null and inv.get_count(&"carrot") == 5, 15.0)
	_check(inv_now, "split setup: client received carrot x5")
	var farm_c := _farm()
	var farming_c: Node = farm_c.get_node_or_null("FarmingManager") if farm_c != null else null
	if farming_c != null:
		farming_c.rpc_id(1, "request_split_slot", 0, 1, 2)
	var split_ok := await _wait_until(
		func() -> bool:
			var inv2 := _inv_of(_local_player())
			if inv2 == null:
				return false
			return int(inv2.get_slot(0).get("quantity", 0)) == 3 \
				and int(inv2.get_slot(1).get("quantity", 0)) == 2, 15.0)
	_check(split_ok, "client split_slot RPC applied (3 + 2)")
	_touch("split_done")

	# Simultaneous collect (chicken_0 fresh egg via host prep).
	# Scene reloaded on rejoin: re-resolve nodes (stale refs are freed).
	animals = _animals()
	var sim_prep := await _wait_until(
		func() -> bool: return bool(_chicken(&"chicken_0").get("egg_ready", false)), 30.0)
	_check(sim_prep, "sim: client sees fresh chicken_0 egg")
	_teleport_near_local(&"chicken_0")
	await _sleep(1.0)
	_touch("sim_ready")
	await _wait_marker("sim_go", 30.0)
	animals.rpc_id(1, "request_collect", &"chicken_0")
	await _sleep(2.0)
	_touch("sim_done")
	# Stay connected briefly so the host can count both inventories,
	# then verify host-leave returns this client to the main menu.
	var to_menu := await _wait_until(
		func() -> bool:
			var cs := get_tree().current_scene
			return cs != null and str(cs.name) == "MainMenu", 20.0)
	_check(to_menu, "host leave: client returned to MainMenu")
	_finish()


func _wait_wx(day: int, weather: int, season: int, timeout_sec: float) -> bool:
	var deadline := Time.get_ticks_msec() + int(timeout_sec * 1000.0)
	while Time.get_ticks_msec() < deadline and not _finished:
		var dc := _daycycle()
		if dc != null and int(dc.call("get_day")) == day \
				and int(dc.call("get_weather")) == weather \
				and int(dc.call("get_season")) == season:
			return true
		await get_tree().create_timer(0.1).timeout
	return false


func _occupied_slots() -> int:
	var inv := _inv_of(_local_player())
	if inv == null:
		return -1
	var n := 0
	for i in inv.slot_count:
		var s := inv.get_slot(i)
		if int(s.get("quantity", 0)) > 0:
			n += 1
	return n


func _read_marker_async(name: String, timeout_sec: float) -> String:
	var deadline := Time.get_ticks_msec() + int(timeout_sec * 1000.0)
	while Time.get_ticks_msec() < deadline:
		var text := _read_marker(name)
		if not text.is_empty():
			return text
		await get_tree().create_timer(0.15).timeout
	return _read_marker(name)
