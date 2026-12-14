class_name Player
extends CharacterBody2D

signal interaction_requested
signal facing_changed(new_facing: StringName)

enum Facing { DOWN, UP, LEFT, RIGHT }

const MAX_ENERGY := 100

@export_group("Movement")
@export var max_speed: float = 80.0
@export var acceleration: float = 720.0
@export var deceleration: float = 960.0
@export var walk_speed_threshold: float = 4.0

@export_group("Input")
@export var input_enabled: bool = true
@export var move_up_action: StringName = &"move_up"
@export var move_down_action: StringName = &"move_down"
@export var move_left_action: StringName = &"move_left"
@export var move_right_action: StringName = &"move_right"
@export var interact_action: StringName = &"interact"
@export var use_tool_action: StringName = &"use_tool"
@export var hotbar_cycle_next_action: StringName = &"hotbar_cycle_next"
@export var hotbar_cycle_prev_action: StringName = &"hotbar_cycle_prev"

@export_group("Farming Interaction")
@export var farming_manager_path: NodePath = NodePath("../FarmingManager")

var _facing: StringName = &"down"
## Authoritative on the host; replicated to clients via the synchronizer
## and persisted in player snapshots (absent in old saves -> full).
var energy: int = MAX_ENERGY
var _inventory: PlayerInventory
var _farming_manager: FarmingManager

## Coop-client only: absolute slot of the most recent selection request
## that the host has not yet confirmed with a snapshot. Lets rapid wheel
## inputs advance from the last requested target instead of a stale
## replica. Cleared on confirmation, on modal input-disable, and by
## timeout; never used in single-player/host mode.
const PENDING_SELECTION_TIMEOUT_MSEC := 1000
var _pending_selection := -1
var _pending_selection_msec := 0

@onready var _sprite: AnimatedSprite2D = $AnimatedSprite2D

func _enter_tree() -> void:
	# Assign the replication config before the child synchronizer starts
	# replicating on spawn (avoids ERR_UNCONFIGURED on remote instances).
	_setup_replication()

func _ready() -> void:
	_resolve_inventory()
	if is_multiplayer_authority():
		add_to_group(&"local_player")

func _is_session_ready() -> bool:
	var game_manager := get_tree().root.get_node_or_null("GameManager") if is_inside_tree() else null
	if game_manager == null:
		return true
	return bool(game_manager.call("is_gameplay_ready"))

func _game_mode() -> int:
	if not is_inside_tree():
		return 0
	var game_manager := get_tree().root.get_node_or_null("GameManager")
	if game_manager == null:
		return 0
	return int(game_manager.get("current_mode"))

func _setup_replication() -> void:
	# The synchronizer's config is built in code: SceneReplicationConfig
	# stores its property list internally, so TSCN serialization of the
	# path list is not reliable across versions.
	var synchronizer := get_node_or_null("MultiplayerSynchronizer") as MultiplayerSynchronizer
	if synchronizer == null:
		return
	var config := SceneReplicationConfig.new()
	config.add_property(NodePath(".:position"))
	config.add_property(NodePath(".:velocity"))
	config.add_property(NodePath(".:_facing"))
	# NOTE: energy is deliberately NOT synchronized here — Player nodes
	# replicate FROM their owning peer, but energy is host-authoritative.
	# It rides the targeted inventory snapshots + initial-sync bundle
	# instead (FarmingManager._receive_inventory_snapshot applies it).
	synchronizer.replication_config = config

func _physics_process(delta: float) -> void:
	if not is_multiplayer_authority():
		_update_animation()
		return
	if not _is_session_ready():
		velocity = velocity.move_toward(Vector2.ZERO, deceleration * delta)
		_update_animation()
		return
	var input_vector := _read_movement_input() if input_enabled else Vector2.ZERO
	input_vector = input_vector.limit_length(1.0)

	if input_vector.length_squared() > 0.0:
		_set_facing_from_vector(input_vector)

	var target_velocity := input_vector * max_speed
	var change_rate := acceleration if input_vector.length_squared() > 0.0 else deceleration
	velocity = velocity.move_toward(target_velocity, change_rate * delta)
	move_and_slide()
	# Keep the player inside the farm world (40x23 cells of 16px);
	# the collision layer has no border tiles, so clamp explicitly.
	global_position = global_position.clamp(Vector2(8, 8), Vector2(632, 360))
	_update_animation()

func _unhandled_input(event: InputEvent) -> void:
	if not is_multiplayer_authority():
		return
	if not _is_session_ready():
		return
	if not input_enabled:
		return
	if _try_select_hotbar(event):
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed(hotbar_cycle_next_action):
		_cycle_hotbar(1)
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed(hotbar_cycle_prev_action):
		_cycle_hotbar(-1)
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed(use_tool_action):
		_use_selected_item_on_target()
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed(interact_action):
		if _try_harvest_target():
			get_viewport().set_input_as_handled()
			return
		if _try_animal_interact():
			get_viewport().set_input_as_handled()
			return
		if _try_prop_interact():
			get_viewport().set_input_as_handled()
			return
		interaction_requested.emit()
		get_viewport().set_input_as_handled()

func _read_movement_input() -> Vector2:
	return Input.get_vector(move_left_action, move_right_action, move_up_action, move_down_action)

## Single selection entry point for gameplay input, HUD clicks, and the
## inventory menu. In single-player/coop-host the local inventory is
## authoritative and is mutated directly; in coop-client the replica is
## never mutated locally — the host validates via request_select_slot and
## returns an authoritative snapshot.
func request_select_slot(slot_index: int) -> bool:
	_inventory = _resolve_inventory()
	if _inventory == null:
		return false
	if slot_index < 0 or slot_index >= _inventory.slot_count:
		return false
	if _game_mode() == 2:
		var manager := _get_farming_manager()
		if manager == null:
			return false
		manager.rpc_id(1, "request_select_slot", slot_index)
		_pending_selection = slot_index
		_pending_selection_msec = Time.get_ticks_msec()
		return true
	return _inventory.select_slot(slot_index)

## Single move entry point mirroring request_select_slot: authoritative
## locally in SP/host, an RPC to the host in coop-client (which applies
## the move and confirms with a snapshot). Never mutates a client replica.
func request_move_slot(from_index: int, to_index: int) -> bool:
	_inventory = _resolve_inventory()
	if _inventory == null:
		return false
	if from_index < 0 or from_index >= _inventory.slot_count or to_index < 0 or to_index >= _inventory.slot_count:
		return false
	if _game_mode() == 2:
		var manager := _get_farming_manager()
		if manager == null:
			return false
		manager.rpc_id(1, "request_move_slot", from_index, to_index)
		return true
	return _inventory.move_slot(from_index, to_index)

## F7 split entry point (mirrors request_move_slot authority rules).
func request_split_slot(from_index: int, to_index: int, count: int) -> bool:
	_inventory = _resolve_inventory()
	if _inventory == null:
		return false
	if from_index < 0 or from_index >= _inventory.slot_count or to_index < 0 or to_index >= _inventory.slot_count or count < 1:
		return false
	if _game_mode() == 2:
		var manager := _get_farming_manager()
		if manager == null:
			return false
		manager.rpc_id(1, "request_split_slot", from_index, to_index, count)
		return true
	return _inventory.split_slot(from_index, to_index, count)

## F7 sort entry point (mirrors request_move_slot authority rules).
func request_sort_inventory() -> bool:
	_inventory = _resolve_inventory()
	if _inventory == null:
		return false
	if _game_mode() == 2:
		var manager := _get_farming_manager()
		if manager == null:
			return false
		manager.rpc_id(1, "request_sort_inventory")
		return true
	return _inventory.sort_inventory()

func _resolve_inventory() -> PlayerInventory:
	if _inventory == null:
		_inventory = get_node_or_null("PlayerInventory") as PlayerInventory
		if _inventory != null and not _inventory.selected_slot_changed.is_connected(_on_selection_confirmed):
			_inventory.selected_slot_changed.connect(_on_selection_confirmed)
	return _inventory

func _on_selection_confirmed(_slot_index: int) -> void:
	# Any selection change observed on this inventory is authoritative
	# (local in SP/host, host snapshot on a coop client): a pending
	# client prediction is now confirmed or superseded.
	_pending_selection = -1

func _cycle_hotbar(direction: int) -> void:
	_inventory = _resolve_inventory()
	if _inventory == null or _inventory.hotbar_slot_count <= 0:
		return
	if _game_mode() == 2:
		# Base the target on the last requested slot when a prediction is
		# still fresh, so rapid wheel inputs advance predictably instead
		# of re-reading the stale replica. The host remains authoritative:
		# it applies each absolute request in order and confirms with a
		# snapshot, which clears the prediction.
		var base := _inventory.get_selected_slot_index()
		if _pending_selection >= 0 and Time.get_ticks_msec() - _pending_selection_msec <= PENDING_SELECTION_TIMEOUT_MSEC:
			base = _pending_selection
		else:
			_pending_selection = -1
		var next_index := wrapi(base + signi(direction), 0, _inventory.hotbar_slot_count)
		request_select_slot(next_index)
	else:
		_inventory.cycle_selected_hotbar_slot(direction)

func _try_select_hotbar(event: InputEvent) -> bool:
	_inventory = _resolve_inventory()
	if _inventory == null:
		return false
	for hotbar_index in 4:
		var action := StringName("select_hotbar_%d" % (hotbar_index + 1))
		if event.is_action_pressed(action):
			return request_select_slot(hotbar_index)
	return false

func _use_selected_item_on_target() -> bool:
	var manager := _get_farming_manager()
	if manager == null or _inventory == null:
		return false
	if _game_mode() == 2:
		manager.rpc_id(1, "request_use_selected_item")
		return true
	var cell := manager.get_target_cell(self)
	return manager.apply_selected_item(self, cell, _inventory) == FarmingManager.Result.OK

func _try_harvest_target() -> bool:
	var manager := _get_farming_manager()
	if manager == null or _inventory == null:
		return false
	if _game_mode() == 2:
		# Only dispatch when the replica crop is actually harvestable;
		# otherwise fall through so interaction_requested can reach NPCs.
		var cell := manager.get_target_cell(self)
		var grid := manager.get_grid()
		if cell != FarmingManager.INVALID_CELL and grid != null and grid.can_harvest(cell) == FarmGrid.Result.OK:
			manager.rpc_id(1, "request_harvest")
			return true
		return false
	var cell := manager.get_target_cell(self)
	return manager.harvest_cell(self, cell, _inventory) == FarmingManager.Result.OK

func _try_animal_interact() -> bool:
	var manager := _get_farming_manager()
	if manager == null or manager.get_parent() == null:
		return false
	var animals := manager.get_parent().get_node_or_null("AnimalManager")
	if animals == null or not animals.has_method("find_interact_chicken"):
		return false
	var ch: Dictionary = animals.call("find_interact_chicken", self)
	if ch.is_empty():
		return false
	if _game_mode() == 2:
		var cid := StringName(str(ch.get("id", &"")))
		if bool(ch.get("egg_ready", false)):
			animals.rpc_id(1, "request_collect", cid)
		else:
			animals.rpc_id(1, "request_pet", cid)
		return true
	return bool(animals.call("try_interact", self))

## Farm-prop interactions (well + field sign), mirroring the animal
## pattern: near + facing checks run locally; the well's energy grant
## is host-authoritative (RPC in coop-client, direct in SP/host).
## Returns the prop under the local player's nose, or "".
func find_prop_target() -> StringName:
	var farm := get_parent()
	if farm == null:
		return &""
	for prop_name in ["WellProp", "SignProp"]:
		var prop := farm.get_node_or_null(prop_name) as Node2D
		if prop == null:
			continue
		var dist := global_position.distance_to(prop.global_position)
		if dist > 44.0:
			continue
		if dist > 14.0:
			var facing := Vector2.DOWN
			match _facing:
				&"up":
					facing = Vector2.UP
				&"left":
					facing = Vector2.LEFT
				&"right":
					facing = Vector2.RIGHT
			var to_prop := (prop.global_position - global_position).normalized()
			if facing.dot(to_prop) <= 0.25:
				continue
		return StringName(prop_name)
	return &""


## Read-only prompt query for HUD (mirrors AnimalManager's prompt).
func get_prop_prompt() -> String:
	match find_prop_target():
		&"WellProp":
			return "[E] Drink from the Well"
		&"SignProp":
			return "[E] Read Sign"
	return ""


func _try_prop_interact() -> bool:
	# Characters/benches outrank scenery props: when Oliver can be talked
	# to or the workbench can be used from here, fall through to the
	# interaction_requested listeners instead of consuming the press
	# (sign/well zones overlap theirs on the current layout).
	var farm := get_parent()
	if farm != null:
		var oliver := farm.get_node_or_null("FarmerOliver")
		if oliver != null and oliver.has_method("can_talk_to_local_player") \
				and bool(oliver.call("can_talk_to_local_player")):
			return false
		var bench := farm.get_node_or_null("Workbench")
		if bench != null and bench.has_method("can_use_to_local_player") \
				and bool(bench.call("can_use_to_local_player")):
			return false
	var target := find_prop_target()
	if target == &"":
		return false
	if target == &"WellProp":
		if _game_mode() == 2:
			var manager := _get_farming_manager()
			if manager == null:
				return false
			manager.rpc_id(1, "request_drink_from_well")
			_show_local_feedback("You drink deeply from the well.")
		else:
			if energy >= MAX_ENERGY:
				_show_local_feedback("You're already refreshed — the water tastes sweet anyway.")
			else:
				energy = mini(MAX_ENERGY, energy + 25)
				_show_local_feedback("You drink deeply from the well. (+%d energy)" % 25)
		return true
	_show_local_feedback(_sign_text())
	return true


func _sign_text() -> String:
	var farm := get_parent()
	var day_cycle := farm.get_node_or_null("DayCycleManager") if farm != null else null
	var season := 0
	var minutes := 360
	if day_cycle != null:
		if day_cycle.has_method("get_season"):
			season = int(day_cycle.call("get_season"))
		if day_cycle.has_method("get_time_minutes"):
			minutes = int(day_cycle.call("get_time_minutes"))
	var season_name: String = ["Spring", "Summer", "Autumn", "Winter"][clampi(season, 0, 3)]
	if minutes >= 360 and minutes < 720:
		return "Field sign: %s mornings — water before the sun climbs." % season_name
	if minutes >= 720 and minutes < 1080:
		return "Field sign: %s middays — the shop (B) rests stock at fair prices." % season_name
	if minutes >= 1080 and minutes < 1260:
		return "Field sign: %s evenings — pet the hens before dark; eggs come at dawn." % season_name
	return "Field sign: %s nights — sleep (N) and let the fields dream." % season_name


func _show_local_feedback(text: String) -> void:
	var main_node := get_parent().get_parent() if get_parent() != null else null
	var hud := main_node.get_node_or_null("HUD") if main_node != null else null
	if hud != null and hud.has_method("_show_feedback"):
		hud.call("_show_feedback", text)


func _get_farming_manager() -> FarmingManager:
	if _farming_manager == null:
		_farming_manager = get_node_or_null(farming_manager_path) as FarmingManager
	return _farming_manager

func _set_facing_from_vector(input_vector: Vector2) -> void:
	var next_facing := _facing
	if absf(input_vector.x) >= absf(input_vector.y):
		next_facing = &"left" if input_vector.x < 0.0 else &"right"
	else:
		next_facing = &"up" if input_vector.y < 0.0 else &"down"

	if next_facing == _facing:
		return
	_facing = next_facing
	facing_changed.emit(_facing)

func _update_animation() -> void:
	var moving := velocity.length_squared() > walk_speed_threshold * walk_speed_threshold
	_sprite.update_state(_facing, moving)

func get_facing() -> StringName:
	return _facing

func set_input_enabled(enabled: bool) -> void:
	input_enabled = enabled
	if not enabled:
		# A modal is taking over input; drop any unconfirmed client
		# selection prediction so no stale state survives the modal.
		_pending_selection = -1

func get_snapshot() -> Dictionary:
	return {
		"position": [global_position.x, global_position.y],
		"facing": str(_facing),
		"energy": energy,
	}

func validate_snapshot(snapshot) -> bool:
	if not (snapshot is Dictionary):
		return false
	if not snapshot.has("position") or not snapshot.has("facing"):
		return false
	var position = snapshot.get("position")
	if not (position is Array) or position.size() != 2:
		return false
	var x = position[0]
	var y = position[1]
	if not (x is int or x is float) or not (y is int or y is float):
		return false
	if not is_finite(float(x)) or not is_finite(float(y)):
		return false
	if float(x) < 0.0 or float(x) > 640.0 or float(y) < 0.0 or float(y) > 368.0:
		return false
	var facing := str(snapshot.get("facing", ""))
	if not (facing == "down" or facing == "up" or facing == "left" or facing == "right"):
		return false
	# Optional in old saves (absent -> full); strict when present.
	if snapshot.has("energy"):
		var energy_value = snapshot.get("energy")
		if not (energy_value is int or energy_value is float):
			return false
		if not is_finite(float(energy_value)):
			return false
		var energy_int := int(energy_value)
		if float(energy_value) != float(energy_int) or energy_int < 0 or energy_int > MAX_ENERGY:
			return false
	return true

func load_snapshot(snapshot) -> bool:
	if not validate_snapshot(snapshot):
		return false
	var position: Array = snapshot.get("position")
	global_position = Vector2(float(position[0]), float(position[1]))
	_facing = StringName(str(snapshot.get("facing")))
	energy = clampi(int(snapshot.get("energy", MAX_ENERGY)), 0, MAX_ENERGY)
	velocity = Vector2.ZERO
	_update_animation()
	return true
