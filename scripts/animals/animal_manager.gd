class_name AnimalManager
extends Node
## F5 host-authoritative chicken flock (scene-owned under Farm).
##
## The server/SP instance simulates wandering inside the coop rect and all
## egg production; coop clients mirror authoritative snapshots and never
## simulate locally. Petting a chicken marks it for an egg at the next day
## advance; collecting is atomic (inventory-full keeps the egg).

signal egg_collected(chicken_id: StringName, egg_id: StringName, quantity: int)

const CHICKEN_COUNT := 3
const CHICKEN_IDS: Array[StringName] = [&"chicken_0", &"chicken_1", &"chicken_2"]
const CHICKEN_NAMES: Array[String] = ["Henrietta", "Penny", "Sunny"]
const TINTS: Array[Color] = [Color(1.0, 1.0, 1.0), Color(1.18, 0.98, 0.82), Color(0.9, 0.94, 1.06)]
const EGG_ITEM_ID := &"egg"
const INTERACT_RANGE := 48.0
const WALK_SPEED := 16.0
const SYNC_INTERVAL := 0.25
const VENDOR_ANIMALS := "res://vendor/thetogi/StarterVillage/16x16/animals"

@export var coop_rect: Rect2 = Rect2(10, 282, 76, 74)

var _chickens: Array[Dictionary] = []
var _sprites: Dictionary = {}
var _eggs: Dictionary = {}
var _rng := RandomNumberGenerator.new()
var _sync_accum := 0.0
var _visual_t := 0.0

func _init() -> void:
	_rng.seed = 424242
	_reset_chickens()

func _reset_chickens() -> void:
	_chickens.clear()
	for i in CHICKEN_COUNT:
		var pos := coop_rect.get_center() + Vector2(-24.0 + float(i) * 24.0, -10.0 + float(i % 2) * 20.0)
		_chickens.append({
			"id": CHICKEN_IDS[i],
			"name": CHICKEN_NAMES[i],
			"pos": pos,
			"target": pos,
			"facing": &"right" if i % 2 == 0 else &"left",
			"anim": &"idle",
			"state_t": 1.0 + float(i) * 0.7,
			"egg_ready": false,
			"petted_today": false,
		})

func _ready() -> void:
	_clamp_all_into_coop()
	for ch in _chickens:
		_make_chicken_sprite(ch)
	var dc := get_node_or_null("../DayCycleManager")
	if dc != null and dc.has_signal("day_advanced") and not dc.is_connected("day_advanced", _on_day_advanced):
		dc.connect("day_advanced", _on_day_advanced)
	var gm := get_tree().root.get_node_or_null("GameManager") if is_inside_tree() else null
	if gm != null and gm.has_signal("session_ready") and not gm.is_connected("session_ready", _on_session_ready):
		gm.connect("session_ready", _on_session_ready)
	if _is_client_replica():
		call_deferred("_request_sync")

func _clamp_all_into_coop() -> void:
	for ch in _chickens:
		ch["pos"] = _clamp_to_coop(ch["pos"] as Vector2)
		ch["target"] = ch["pos"]

func _clamp_to_coop(point: Vector2) -> Vector2:
	var inset := Rect2(coop_rect.position + Vector2(6, 8), coop_rect.size - Vector2(12, 16))
	return Vector2(clampf(point.x, inset.position.x, inset.position.x + inset.size.x), clampf(point.y, inset.position.y, inset.position.y + inset.size.y))

func _make_chicken_sprite(ch: Dictionary) -> void:
	var chicken_id := StringName(ch["id"])
	var spr := AnimatedSprite2D.new()
	spr.name = "Chicken_%s" % str(chicken_id)
	spr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	spr.sprite_frames = _build_frames()
	spr.offset = Vector2(0, -6)
	spr.modulate = TINTS[CHICKEN_IDS.find(chicken_id)]
	spr.position = ch["pos"] as Vector2
	add_child(spr)
	_sprites[chicken_id] = spr
	var egg_spr := Sprite2D.new()
	egg_spr.name = "Egg_%s" % str(chicken_id)
	egg_spr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	egg_spr.texture = load("res://assets/ui/icons/egg.png") as Texture2D
	egg_spr.visible = bool(ch.get("egg_ready", false))
	add_child(egg_spr)
	_eggs[chicken_id] = egg_spr

func _build_frames() -> SpriteFrames:
	var frames := SpriteFrames.new()
	for dir_name in ["left", "right"]:
		for kind in ["idle", "walk"]:
			var tex := load("%s/chicken_%s_%s.png" % [VENDOR_ANIMALS, kind, dir_name]) as Texture2D
			var anim_name := "%s_%s" % [kind, dir_name]
			frames.add_animation(anim_name)
			frames.set_animation_speed(anim_name, 8.0 if kind == "walk" else 4.0)
			frames.set_animation_loop(anim_name, true)
			if tex != null:
				for f in 4:
					var atlas := AtlasTexture.new()
					atlas.atlas = tex
					atlas.region = Rect2(float(f) * 16.0, 0.0, 16.0, 16.0)
					frames.add_frame(anim_name, atlas)
	return frames

func _physics_process(delta: float) -> void:
	if _is_client_replica():
		return
	_sync_accum += delta
	for ch in _chickens:
		ch["state_t"] = float(ch["state_t"]) - delta
		var anim := StringName(ch["anim"])
		if anim == &"idle":
			if float(ch["state_t"]) <= 0.0:
				ch["target"] = _sample_coop_point()
				ch["anim"] = &"walk"
		elif anim == &"walk":
			var pos := ch["pos"] as Vector2
			var target := ch["target"] as Vector2
			var to_target := target - pos
			var dist := to_target.length()
			if dist <= 2.0:
				ch["anim"] = &"peck"
				ch["state_t"] = _rng.randf_range(1.2, 2.4)
			else:
				if absf(to_target.x) > 1.0:
					ch["facing"] = &"left" if to_target.x < 0.0 else &"right"
				ch["pos"] = pos + to_target.normalized() * minf(WALK_SPEED * delta, dist)
		elif anim == &"peck":
			if float(ch["state_t"]) <= 0.0:
				ch["anim"] = &"idle"
				ch["state_t"] = _rng.randf_range(1.5, 4.0)
	if _sync_accum >= SYNC_INTERVAL:
		_sync_accum = 0.0
		_broadcast_snapshot()

func _process(delta: float) -> void:
	_visual_t += delta
	for ch in _chickens:
		var chicken_id := StringName(ch["id"])
		var spr := _sprites.get(chicken_id) as AnimatedSprite2D
		if spr == null:
			continue
		var pos := ch["pos"] as Vector2
		if _is_client_replica():
			spr.position = spr.position.move_toward(pos, 90.0 * delta)
		else:
			spr.position = pos
		var visual_kind := "idle" if StringName(ch["anim"]) == &"peck" else str(StringName(ch["anim"]))
		var desired := "%s_%s" % [visual_kind, str(StringName(ch["facing"]))]
		if spr.animation != desired:
			spr.play(desired)
		if not spr.is_playing():
			spr.play()
		if StringName(ch["anim"]) == &"peck":
			spr.offset = Vector2(0, -6.0 + (1.5 if fmod(_visual_t * 3.0, 1.0) < 0.5 else 0.0))
		else:
			spr.offset = Vector2(0, -6)
		var egg_spr := _eggs.get(chicken_id) as Sprite2D
		if egg_spr != null:
			egg_spr.position = spr.position + Vector2(9, 3)
			egg_spr.visible = bool(ch.get("egg_ready", false))

func _sample_coop_point() -> Vector2:
	var inset := Rect2(coop_rect.position + Vector2(8, 10), coop_rect.size - Vector2(16, 20))
	return Vector2(_rng.randf_range(inset.position.x, inset.position.x + inset.size.x), _rng.randf_range(inset.position.y, inset.position.y + inset.size.y))

func _on_day_advanced(_new_day: int) -> void:
	if _is_client_replica():
		return
	for ch in _chickens:
		if bool(ch.get("petted_today", false)) and not bool(ch.get("egg_ready", false)):
			ch["egg_ready"] = true
		ch["petted_today"] = false
	_broadcast_snapshot()

func _on_session_ready() -> void:
	if _is_client_replica():
		rpc_id(1, "request_animal_sync")

func _request_sync() -> void:
	if _is_client_replica():
		rpc_id(1, "request_animal_sync")

# ---------------------------------------------------------------- queries
func get_chickens() -> Array:
	return _chickens

func get_chicken(chicken_id: StringName) -> Dictionary:
	var ch := _find_chicken(chicken_id)
	return ch.duplicate() if not ch.is_empty() else {}

func _find_chicken(chicken_id: StringName) -> Dictionary:
	for ch in _chickens:
		if StringName(ch["id"]) == chicken_id:
			return ch
	return {}

func find_interact_chicken(player: Node) -> Dictionary:
	if player == null or not (player is Node2D):
		return {}
	var ppos := (player as Node2D).global_position
	var facing := _facing_vector(player)
	var best: Dictionary = {}
	var best_dist := INTERACT_RANGE
	for ch in _chickens:
		var pos := ch["pos"] as Vector2
		var dist := ppos.distance_to(pos)
		if dist > INTERACT_RANGE:
			continue
		if dist > 14.0:
			var to_ch := (pos - ppos).normalized()
			if to_ch.dot(facing) < -0.1:
				continue
		if dist < best_dist:
			best = ch
			best_dist = dist
	return best.duplicate() if not best.is_empty() else {}

func get_interact_prompt(player: Node) -> String:
	var ch := find_interact_chicken(player)
	if ch.is_empty():
		return ""
	if bool(ch.get("egg_ready", false)):
		return "[E] Collect Egg (%s)" % str(ch.get("name", ""))
	return "[E] Pet %s" % str(ch.get("name", ""))

func _facing_vector(player: Node) -> Vector2:
	if player != null and player.has_method("get_facing"):
		match StringName(player.call("get_facing")):
			&"up":
				return Vector2.UP
			&"down":
				return Vector2.DOWN
			&"left":
				return Vector2.LEFT
			&"right":
				return Vector2.RIGHT
	return Vector2.DOWN

func _validate_actor_chicken(player: Node, ch: Dictionary) -> bool:
	# Distance + facing against the SPECIFIC requested chicken (the coop
	# is small: another hen may be nearer without invalidating this one).
	if player == null or ch.is_empty() or not (player is Node2D):
		return false
	var ppos := (player as Node2D).global_position
	var cpos := ch["pos"] as Vector2
	var dist := ppos.distance_to(cpos)
	if dist > INTERACT_RANGE:
		return false
	if dist > 14.0:
		var to_ch := (cpos - ppos).normalized()
		if to_ch.dot(_facing_vector(player)) < -0.1:
			return false
	return true

# ------------------------------------------------------------- interactions
func try_interact(player: Node) -> bool:
	if _is_client_replica() or player == null:
		return false
	var ch := find_interact_chicken(player)
	if ch.is_empty():
		return false
	var chicken_id := StringName(ch["id"])
	if bool(ch.get("egg_ready", false)):
		var inv := player.get_node_or_null("PlayerInventory") as PlayerInventory
		return collect_egg(player, inv, chicken_id)
	return pet_chicken(player, chicken_id)

func pet_chicken(player: Node, chicken_id: StringName) -> bool:
	if _is_client_replica():
		return false
	var ch := _find_chicken(chicken_id)
	if not _validate_actor_chicken(player, ch):
		return false
	ch["petted_today"] = true
	_broadcast_effect("pet", ch["pos"] as Vector2)
	_broadcast_snapshot()
	return true

func collect_egg(player: Node, inventory: PlayerInventory, chicken_id: StringName) -> bool:
	if _is_client_replica():
		return false
	var ch := _find_chicken(chicken_id)
	if ch.is_empty() or inventory == null:
		return false
	if not _validate_actor_chicken(player, ch):
		return false
	if not bool(ch.get("egg_ready", false)):
		return false
	var snapshot := inventory.get_snapshot()
	if inventory.add_item(EGG_ITEM_ID, 1) != 1:
		inventory.load_snapshot(snapshot)
		return false
	ch["egg_ready"] = false
	egg_collected.emit(chicken_id, EGG_ITEM_ID, 1)
	_broadcast_effect("collect", ch["pos"] as Vector2)
	if player.get_multiplayer_authority() != 1:
		rpc_id(player.get_multiplayer_authority(), "_receive_animal_inventory", inventory.get_snapshot())
	_broadcast_snapshot()
	return true

# ------------------------------------------------------------------- rpcs
@rpc("any_peer", "call_remote")
func request_pet(chicken_id: StringName) -> void:
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	if not _sender_ready(sender):
		return
	var actor := _resolve_sender_player(sender)
	if actor != null:
		pet_chicken(actor, chicken_id)

@rpc("any_peer", "call_remote")
func request_collect(chicken_id: StringName) -> void:
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	if not _sender_ready(sender):
		return
	var actor := _resolve_sender_player(sender)
	if actor != null:
		var inv := actor.get_node_or_null("PlayerInventory") as PlayerInventory
		collect_egg(actor, inv, chicken_id)

@rpc("any_peer", "call_remote")
func request_animal_sync() -> void:
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	if sender > 0:
		rpc_id(sender, "_receive_animal_snapshot", _net_snapshot())

@rpc("authority", "call_remote")
func _receive_animal_snapshot(data) -> void:
	if not (data is Array):
		return
	for entry_v in data:
		if not (entry_v is Dictionary):
			continue
		var entry: Dictionary = entry_v
		var ch := _find_chicken(StringName(str(entry.get("id", ""))))
		if ch.is_empty():
			continue
		ch["pos"] = Vector2(float(entry.get("x", 0.0)), float(entry.get("y", 0.0)))
		ch["facing"] = StringName(str(entry.get("facing", "right")))
		ch["anim"] = StringName(str(entry.get("anim", "idle")))
		ch["egg_ready"] = bool(entry.get("egg_ready", false))
		ch["petted_today"] = bool(entry.get("petted_today", false))

@rpc("authority", "call_remote")
func _receive_animal_inventory(snapshot) -> void:
	var gm := get_tree().root.get_node_or_null("GameManager") if is_inside_tree() else null
	if gm == null or not gm.has_method("get_local_player"):
		return
	var local: Node = gm.call("get_local_player")
	if local == null:
		return
	var inv := local.get_node_or_null("PlayerInventory") as PlayerInventory
	if inv != null and snapshot is Dictionary and inv.validate_snapshot(snapshot):
		inv.load_snapshot(snapshot)

@rpc("authority", "call_remote")
func _receive_effect(kind: String, pos_x: float, pos_y: float) -> void:
	_play_effect(kind, Vector2(pos_x, pos_y))

func _broadcast_snapshot() -> void:
	if not multiplayer.is_server():
		return
	for peer in multiplayer.get_peers():
		rpc_id(peer, "_receive_animal_snapshot", _net_snapshot())

func _broadcast_effect(kind: String, pos: Vector2) -> void:
	_play_effect(kind, pos)
	if multiplayer.is_server():
		for peer in multiplayer.get_peers():
			rpc_id(peer, "_receive_effect", kind, pos.x, pos.y)

func _net_snapshot() -> Array:
	var out: Array = []
	for ch in _chickens:
		var pos := ch["pos"] as Vector2
		out.append({
			"id": str(StringName(ch["id"])),
			"x": pos.x,
			"y": pos.y,
			"facing": str(StringName(ch["facing"])),
			"anim": str(StringName(ch["anim"])),
			"egg_ready": bool(ch.get("egg_ready", false)),
			"petted_today": bool(ch.get("petted_today", false)),
		})
	return out

## Players spawn as direct Farm children (PlayerSpawner spawn_path=".."),
## so sender resolution scans Farm's children (same pattern as
## FarmingManager/DayCycleManager/CraftingManager). There is no
## "Players" container node in Farm.tscn.
func _resolve_sender_player(peer_id: int) -> Node:
	if peer_id <= 0:
		return null
	var farm := get_parent()
	if farm == null:
		return null
	for child in farm.get_children():
		if child is Player and child.get_multiplayer_authority() == peer_id:
			return child
	return null


## Host-side readiness gate (mirrors FarmingManager): requests from a
## peer whose initial sync has not completed are dropped, so a collect
## can never land on the pre-sync inventory and then be overwritten by
## the initial bundle (which would destroy the egg).
func _sender_ready(sender: int) -> bool:
	if sender <= 0 or not is_inside_tree():
		return false
	var farm := get_parent()
	if farm == null:
		return false
	var fm := farm.get_node_or_null("FarmingManager")
	if fm == null:
		return false
	var ready_peers = fm.get("_ready_peers")
	return ready_peers is Dictionary and ready_peers.has(sender)

func _play_effect(kind: String, pos: Vector2) -> void:
	var director := _resolve_audio_director()
	if director != null and director.has_method("play_sfx"):
		director.call("play_sfx", "cluck" if kind == "pet" else "egg_pop")
	if kind == "pet":
		_spawn_heart(pos)

func _spawn_heart(pos: Vector2) -> void:
	if not is_inside_tree():
		return
	var spr := Sprite2D.new()
	spr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	spr.texture = load("res://assets/ui/icons/heart.png") as Texture2D
	spr.scale = Vector2(1.5, 1.5)
	spr.position = pos + Vector2(0, -18)
	add_child(spr)
	var tw := create_tween()
	tw.tween_property(spr, "position:y", spr.position.y - 10.0, 0.7)
	tw.parallel().tween_property(spr, "modulate:a", 0.0, 0.7)
	tw.tween_callback(spr.queue_free)

func _resolve_audio_director() -> Node:
	if not is_inside_tree():
		return null
	var farm := get_parent()
	if farm != null and farm.get_parent() != null:
		var found := farm.get_parent().get_node_or_null("AudioDirector")
		if found != null:
			return found
	return get_tree().root.get_node_or_null("Main/AudioDirector")

# -------------------------------------------------------------------- modes
func _game_mode() -> int:
	if not is_inside_tree():
		return 0
	var gm := get_tree().root.get_node_or_null("GameManager")
	return int(gm.get("current_mode")) if gm != null else 0

func _is_client_replica() -> bool:
	return _game_mode() == 2 and not multiplayer.is_server()

# --------------------------------------------------------------------- save
func get_snapshot() -> Dictionary:
	var out: Array = []
	for ch in _chickens:
		var pos := ch["pos"] as Vector2
		out.append({
			"id": str(StringName(ch["id"])),
			"name": str(ch.get("name", "")),
			"x": pos.x,
			"y": pos.y,
			"facing": str(StringName(ch["facing"])),
			"egg_ready": bool(ch.get("egg_ready", false)),
			"petted_today": bool(ch.get("petted_today", false)),
		})
	return {"chickens": out}

func validate_snapshot(snapshot) -> bool:
	if not (snapshot is Dictionary):
		return false
	var chickens_v = snapshot.get("chickens")
	if not (chickens_v is Array) or chickens_v.size() != CHICKEN_COUNT:
		return false
	var seen: Dictionary = {}
	for entry_v in chickens_v:
		if not (entry_v is Dictionary):
			return false
		var entry: Dictionary = entry_v
		var cid := StringName(str(entry.get("id", "")))
		if not CHICKEN_IDS.has(cid) or seen.has(cid):
			return false
		seen[cid] = true
		if str(entry.get("name", "")).is_empty():
			return false
		var x_v = entry.get("x")
		var y_v = entry.get("y")
		if not ((x_v is int or x_v is float) and (y_v is int or y_v is float)):
			return false
		if not is_finite(float(x_v)) or not is_finite(float(y_v)):
			return false
		if float(x_v) < -32.0 or float(x_v) > 672.0 or float(y_v) < -32.0 or float(y_v) > 400.0:
			return false
		var facing := str(entry.get("facing", ""))
		if facing != "left" and facing != "right":
			return false
		if not (entry.get("egg_ready") is bool) or not (entry.get("petted_today") is bool):
			return false
	return true

func load_snapshot(snapshot) -> bool:
	if not validate_snapshot(snapshot):
		return false
	for entry_v in snapshot["chickens"]:
		var entry: Dictionary = entry_v
		var ch := _find_chicken(StringName(str(entry["id"])))
		if ch.is_empty():
			continue
		ch["name"] = str(entry["name"])
		ch["pos"] = _clamp_to_coop(Vector2(float(entry["x"]), float(entry["y"])))
		ch["target"] = ch["pos"]
		ch["facing"] = StringName(str(entry["facing"]))
		ch["egg_ready"] = bool(entry["egg_ready"])
		ch["petted_today"] = bool(entry["petted_today"])
		ch["anim"] = &"idle"
		ch["state_t"] = 1.0
	return true
