class_name SaveService
extends Node

const SAVE_VERSION := 1
const SAVE_VERSION_MP := 2
const MODE_SINGLE := "single"
const MODE_MULTIPLAYER := "multiplayer"
const DEFAULT_SAVE_PATH := "user://save.json"
## F7 named slots (index 0 = legacy default path, migrated by presence).
const SLOT_PATHS: Array[String] = ["user://save.json", "user://slot_1.json", "user://slot_2.json", "user://slot_3.json"]
const SLOT_LABELS: Array[String] = ["Legacy save", "Slot 1", "Slot 2", "Slot 3"]
const REQUIRED_SECTIONS := [
	"farm_grid",
	"player_inventory",
	"economy",
	"day_cycle",
	"objective",
	"day_summary",
	"player",
]

signal save_load_failed

@export var save_path: String = DEFAULT_SAVE_PATH
@export var farm_grid_path: NodePath = NodePath("../Farm/FarmGrid")
@export var player_inventory_path: NodePath = NodePath("../Farm/Player/PlayerInventory")
@export var economy_path: NodePath = NodePath("../Farm/EconomyManager")
@export var day_cycle_path: NodePath = NodePath("../Farm/DayCycleManager")
@export var objective_manager_path: NodePath = NodePath("../Farm/ObjectiveManager")
@export var day_summary_manager_path: NodePath = NodePath("../Farm/DaySummaryManager")
@export var player_path: NodePath = NodePath("../Farm/Player")

var _grid: FarmGrid
var _inventory: PlayerInventory
var _economy: EconomyManager
var _day_cycle: DayCycleManager
var _objective_manager: ObjectiveManager
var _day_summary_manager: DaySummaryManager
var _player: Player
var _pending_client_restore: Dictionary = {}
## F7: slot this session loaded/created ("" = fall back to save_path).
var current_slot_path: String = ""

func _ready() -> void:
	var game_manager := get_node_or_null("/root/GameManager")
	if game_manager != null and bool(game_manager.get("pending_load")):
		game_manager.set("pending_load", false)
		call_deferred("_load_pending_save")
	var spawner := get_node_or_null("../Farm/PlayerSpawner") as MultiplayerSpawner
	if spawner != null and not spawner.spawned.is_connected(_on_player_spawned):
		spawner.spawned.connect(_on_player_spawned)

func _load_pending_save() -> void:
	var gm := get_tree().root.get_node_or_null("GameManager") if is_inside_tree() else null
	var path := ""
	if gm != null:
		path = str(gm.get("pending_save_path"))
		gm.set("pending_save_path", "")
	if not load_game(path):
		save_load_failed.emit()

func capture_snapshot() -> Dictionary:
	var mode := _current_game_mode()
	if mode == 2:
		push_error("SaveService: clients cannot capture saves.")
		return {}
	if mode == 1:
		return _capture_multiplayer_snapshot()
	return _capture_single_snapshot()

func _capture_single_snapshot() -> Dictionary:
	if not _resolve_all():
		push_error("SaveService could not resolve all gameplay nodes for capture.")
		return {}
	var result := {
		"version": SAVE_VERSION,
		"farm_grid": _grid.get_snapshot(),
		"player_inventory": _inventory.get_snapshot(),
		"economy": _economy.get_snapshot(),
		"day_cycle": _day_cycle.get_snapshot(),
		"objective": _objective_manager.get_snapshot(),
		"day_summary": _day_summary_manager.get_snapshot(),
		"player": _player.get_snapshot(),
	}
	var oliver_service := _resolve_oliver_service()
	if oliver_service != null:
		result["oliver_memory"] = oliver_service.call("get_memory_snapshot_for_slot", "host")
	var animals := _resolve_animal_manager()
	if animals != null:
		result["animals"] = animals.call("get_snapshot")
	return result

func _capture_multiplayer_snapshot() -> Dictionary:
	if not _resolve_all():
		push_error("SaveService could not resolve all gameplay nodes for multiplayer capture.")
		return {}
	var client_player := _resolve_client_player()
	if client_player == null:
		push_warning("SaveService multiplayer capture requires a connected second player.")
		return {}
	var client_inventory := client_player.get_node_or_null("PlayerInventory") as PlayerInventory
	if client_inventory == null:
		return {}
	# Refuse to capture while the client is still synchronizing: its
	# authoritative inventory is not established yet.
	var farming_manager := get_node_or_null("../Farm/FarmingManager")
	if farming_manager != null:
		var ready_peers: Dictionary = farming_manager.get("_ready_peers")
		if not ready_peers.has(client_player.get_multiplayer_authority()):
			push_warning("SaveService multiplayer capture refused while client is synchronizing.")
			return {}
	var oliver_service := _resolve_oliver_service()
	var animals_manager := _resolve_animal_manager()
	var host_entry := {"role": "host", "inventory": _inventory.get_snapshot(), "player": _player.get_snapshot()}
	var client_entry := {"role": "client", "inventory": client_inventory.get_snapshot(), "player": client_player.call("get_snapshot")}
	if oliver_service != null:
		host_entry["memory"] = oliver_service.call("get_memory_snapshot_for_slot", "host")
		client_entry["memory"] = oliver_service.call("get_memory_snapshot_for_slot", "client")
	return {
		"version": SAVE_VERSION_MP,
		"mode": MODE_MULTIPLAYER,
		"farm_grid": _grid.get_snapshot(),
		"economy": _economy.get_snapshot(),
		"day_cycle": _day_cycle.get_snapshot(),
		"objective": _objective_manager.get_snapshot(),
		"day_summary": _day_summary_manager.get_snapshot(),
		"players": [host_entry, client_entry],
		"animals": animals_manager.call("get_snapshot") if animals_manager != null else {},
	}

func _resolve_oliver_service() -> Node:
	if not is_inside_tree():
		return null
	return get_node_or_null("../Farm/OliverService")

func _resolve_animal_manager() -> Node:
	if not is_inside_tree():
		return null
	return get_node_or_null("../Farm/AnimalManager")

func _resolve_client_player() -> Node:
	if _grid == null or not is_inside_tree():
		return null
	var farm := _grid.get_parent()
	if farm == null:
		return null
	for child in farm.get_children():
		if child is Player and child.get_multiplayer_authority() != 1:
			return child
	return null

func _current_game_mode() -> int:
	if not is_inside_tree():
		return 0
	var game_manager := get_tree().root.get_node_or_null("GameManager")
	if game_manager == null:
		return 0
	return int(game_manager.get("current_mode"))

func validate_snapshot(envelope) -> bool:
	if not (envelope is Dictionary):
		return false
	if envelope.has("mode") and str(envelope.get("mode")) != MODE_SINGLE:
		return false
	if _integral_value(envelope.get("version", -1)) != SAVE_VERSION:
		return false
	if envelope.has("oliver_memory"):
		var oliver_service := _resolve_oliver_service()
		if oliver_service == null or not bool(oliver_service.call("validate_memory_snapshot", envelope.get("oliver_memory"))):
			return false
	if envelope.has("animals"):
		var animals := _resolve_animal_manager()
		if animals == null or not bool(animals.call("validate_snapshot", envelope.get("animals"))):
			return false
	if not _resolve_all():
		return false

	for section_name in REQUIRED_SECTIONS:
		if not envelope.has(section_name) or not (envelope.get(section_name) is Dictionary):
			return false

	if not _grid.validate_snapshot(envelope.get("farm_grid")):
		return false
	if not _inventory.validate_snapshot(envelope.get("player_inventory")):
		return false
	if not _economy.validate_snapshot(envelope.get("economy")):
		return false
	if not _day_cycle.validate_snapshot(envelope.get("day_cycle")):
		return false
	if not _objective_manager.validate_snapshot(envelope.get("objective")):
		return false
	if not _day_summary_manager.validate_snapshot(envelope.get("day_summary")):
		return false
	if not _player.validate_snapshot(envelope.get("player")):
		return false
	return true

func restore_snapshot(envelope) -> bool:
	if not (envelope is Dictionary):
		return false
	var kind := _envelope_kind(envelope)
	if kind == MODE_MULTIPLAYER:
		return _restore_multiplayer(envelope)
	if kind == MODE_SINGLE:
		return _restore_single(envelope)
	return false

func _restore_single(envelope: Dictionary) -> bool:
	if not validate_snapshot(envelope):
		return false

	var backup := _capture_rollback_snapshot()
	if backup.is_empty():
		return false

	if not _apply_snapshot(envelope):
		_apply_rollback_snapshot(backup)
		return false
	return true

func _restore_multiplayer(envelope: Dictionary) -> bool:
	if not _validate_multiplayer_snapshot(envelope):
		return false

	var backup := _capture_rollback_snapshot()
	if backup.is_empty():
		return false

	if not _apply_multiplayer_snapshot(envelope):
		_apply_rollback_snapshot(backup)
		_pending_client_restore = {}
		return false
	return true

func _validate_multiplayer_snapshot(envelope) -> bool:
	if not (envelope is Dictionary):
		return false
	if int(envelope.get("version", -1)) != SAVE_VERSION_MP:
		return false
	if str(envelope.get("mode", "")) != MODE_MULTIPLAYER:
		return false
	if envelope.has("player_inventory") or envelope.has("player"):
		return false
	if not _resolve_all():
		return false
	for section_name in ["farm_grid", "economy", "day_cycle", "objective", "day_summary"]:
		if not envelope.has(section_name) or not (envelope.get(section_name) is Dictionary):
			return false
	if not _grid.validate_snapshot(envelope.get("farm_grid")):
		return false
	if not _economy.validate_snapshot(envelope.get("economy")):
		return false
	if not _day_cycle.validate_snapshot(envelope.get("day_cycle")):
		return false
	if not _objective_manager.validate_snapshot(envelope.get("objective")):
		return false
	if not _day_summary_manager.validate_snapshot(envelope.get("day_summary")):
		return false
	if envelope.has("animals"):
		var animals := _resolve_animal_manager()
		if animals == null or not bool(animals.call("validate_snapshot", envelope.get("animals"))):
			return false
	var players = envelope.get("players")
	if not (players is Array) or players.size() != 2:
		return false
	var roles := ["host", "client"]
	for i in 2:
		var entry = players[i]
		if not (entry is Dictionary):
			return false
		if str(entry.get("role", "")) != roles[i]:
			return false
		# Both inventories share config/class; the host instance validates
		# either entry, while loads still target each entry's own node.
		if not (entry.get("inventory") is Dictionary) or not _inventory.validate_snapshot(entry.get("inventory")):
			return false
		if not (entry.get("player") is Dictionary) or not _player.validate_snapshot(entry.get("player")):
			return false
		if entry.has("memory"):
			var oliver_service := _resolve_oliver_service()
			if oliver_service == null or not bool(oliver_service.call("validate_memory_snapshot", entry.get("memory"))):
				return false
	return true

func _apply_multiplayer_snapshot(envelope: Dictionary) -> bool:
	if not _grid.load_snapshot(envelope.get("farm_grid")):
		return false
	if not _economy.load_snapshot(envelope.get("economy")):
		return false
	if not _day_cycle.load_snapshot(envelope.get("day_cycle")):
		return false
	if not _objective_manager.load_snapshot(envelope.get("objective")):
		return false
	if not _day_summary_manager.load_snapshot(envelope.get("day_summary")):
		return false
	if envelope.has("animals"):
		var animals_mp := _resolve_animal_manager()
		if animals_mp != null:
			animals_mp.call("load_snapshot", envelope.get("animals"))
	var players: Array = envelope.get("players", [])
	var host_entry: Dictionary = players[0]
	var client_entry: Dictionary = players[1]
	if not _inventory.load_snapshot(host_entry.get("inventory", {})):
		return false
	if not _player.load_snapshot(host_entry.get("player", {})):
		return false
	var oliver_apply := _resolve_oliver_service()
	if oliver_apply != null:
		oliver_apply.call("load_memory_snapshot_for_slot", "host", host_entry.get("memory", {}))
	_pending_client_restore = {
		"inventory": client_entry.get("inventory", {}),
		"player": client_entry.get("player", {}),
		"memory": client_entry.get("memory", {}),
	}
	_try_apply_pending_client_restore()
	return true

func _apply_rollback_snapshot(backup: Dictionary) -> void:
	if _is_multiplayer_envelope(backup):
		_apply_multiplayer_snapshot(backup)
	else:
		_apply_snapshot(backup)

func _capture_rollback_snapshot() -> Dictionary:
	if _current_game_mode() == 1:
		var mp := _capture_multiplayer_snapshot()
		if not mp.is_empty():
			return mp
	return _capture_single_snapshot()

func _on_player_spawned(node: Node) -> void:
	if _pending_client_restore.is_empty():
		return
	if node is Player and node.get_multiplayer_authority() != 1:
		_try_apply_pending_client_restore()

func apply_pending_client_restore() -> void:
	_try_apply_pending_client_restore()

func _try_apply_pending_client_restore() -> void:
	if _pending_client_restore.is_empty():
		return
	var client_player := _resolve_client_player()
	if client_player == null:
		return
	var inventory := client_player.get_node_or_null("PlayerInventory") as PlayerInventory
	if inventory == null:
		return
	var inv_snap: Dictionary = _pending_client_restore.get("inventory", {})
	var player_snap: Dictionary = _pending_client_restore.get("player", {})
	if inventory.validate_snapshot(inv_snap) and bool(client_player.call("validate_snapshot", player_snap)):
		inventory.load_snapshot(inv_snap)
		client_player.call("load_snapshot", player_snap)
		var oliver_service := _resolve_oliver_service()
		if oliver_service != null and _pending_client_restore.has("memory"):
			oliver_service.call("load_memory_snapshot_for_slot", "client", _pending_client_restore.get("memory", {}))
		_pending_client_restore = {}
	else:
		push_error("SaveService pending client restore failed validation; keeping pending state.")

func _is_multiplayer_envelope(envelope: Dictionary) -> bool:
	return str(envelope.get("mode", "")) == MODE_MULTIPLAYER or int(envelope.get("version", -1)) == SAVE_VERSION_MP

func _envelope_kind(envelope: Dictionary) -> String:
	var version := int(envelope.get("version", -1))
	var mode_value := str(envelope.get("mode", ""))
	if mode_value == MODE_MULTIPLAYER or version == SAVE_VERSION_MP:
		return MODE_MULTIPLAYER if (mode_value == MODE_MULTIPLAYER and version == SAVE_VERSION_MP) else "invalid"
	if version == SAVE_VERSION and (mode_value == "" or mode_value == MODE_SINGLE):
		return MODE_SINGLE
	return "invalid"

func save_game(path_override: String = "") -> bool:
	var envelope := capture_snapshot()
	if envelope.is_empty():
		return false
	var path := _resolve_path(path_override)
	var text := JSON.stringify(envelope)
	if text.is_empty():
		return false
	var temp_path := path + ".tmp"
	var file := FileAccess.open(temp_path, FileAccess.WRITE)
	if file == null:
		return false
	if not file.store_string(text):
		file.close()
		DirAccess.remove_absolute(temp_path)
		return false
	file.flush()
	var write_error := file.get_error()
	file.close()
	if write_error != OK:
		DirAccess.remove_absolute(temp_path)
		return false
	if DirAccess.rename_absolute(temp_path, path) != OK:
		DirAccess.remove_absolute(temp_path)
		return false
	_write_slot_meta(path, envelope)
	return true

## F7 slot-preview sidecar (does not alter the versioned envelope).
func _write_slot_meta(path: String, envelope: Dictionary) -> void:
	var day_cycle: Dictionary = envelope.get("day_cycle", {})
	var economy: Dictionary = envelope.get("economy", {})
	var meta := {
		"saved_at": int(Time.get_unix_time_from_system()),
		"day": int(day_cycle.get("day", 1)) if day_cycle is Dictionary else 1,
		"money": int(economy.get("money", 0)) if economy is Dictionary else 0,
		"mode": str(envelope.get("mode", MODE_SINGLE)),
	}
	var f := FileAccess.open(path + ".meta.json", FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(meta))
		f.close()

static func read_slot_meta(path: String) -> Dictionary:
	var meta_path := path + ".meta.json"
	if not FileAccess.file_exists(meta_path):
		return {}
	var f := FileAccess.open(meta_path, FileAccess.READ)
	if f == null:
		return {}
	var text := f.get_as_text()
	f.close()
	var json := JSON.new()
	if json.parse(text) != OK or not (json.data is Dictionary):
		return {}
	return json.data

## F7 preview for slots without a meta sidecar (legacy saves): reads the
## day/money straight from the envelope without restoring any state.
static func peek_slot_preview(path: String) -> Dictionary:
	var meta := read_slot_meta(path)
	if meta.has("day"):
		return meta
	if not FileAccess.file_exists(path):
		return {}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var text := f.get_as_text()
	f.close()
	var json := JSON.new()
	if json.parse(text) != OK or not (json.data is Dictionary):
		return {}
	var env: Dictionary = json.data
	var day_cycle: Dictionary = env.get("day_cycle", {})
	var economy: Dictionary = env.get("economy", {})
	return {
		"saved_at": 0,
		"day": int(day_cycle.get("day", 1)) if day_cycle is Dictionary else 1,
		"money": int(economy.get("money", 0)) if economy is Dictionary else 0,
	}

func load_game(path_override: String = "") -> bool:
	var path := _resolve_path(path_override)
	if not FileAccess.file_exists(path):
		return false
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return false
	var text := file.get_as_text()
	file.close()
	var json := JSON.new()
	if json.parse(text) != OK:
		return false
	var parsed = json.data
	if not (parsed is Dictionary):
		return false
	var kind := _envelope_kind(parsed)
	if kind == "invalid":
		return false
	var mode := _current_game_mode()
	if kind == MODE_MULTIPLAYER and mode != 1:
		return false
	if kind == MODE_SINGLE and mode != 0:
		return false
	var ok := restore_snapshot(parsed)
	if ok:
		current_slot_path = _resolve_path(path_override)
	return ok

func has_save(path_override: String = "") -> bool:
	return has_save_file(_resolve_path(path_override))

static func has_save_file(path_override: String = "") -> bool:
	return FileAccess.file_exists(path_override if path_override != "" else DEFAULT_SAVE_PATH)

static func validate_save_file(path_override: String = "") -> bool:
	var path := path_override if path_override != "" else DEFAULT_SAVE_PATH
	if not FileAccess.file_exists(path):
		return false
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return false
	var text := file.get_as_text()
	file.close()
	if text.strip_edges().is_empty():
		return false
	var json := JSON.new()
	if json.parse(text) != OK:
		return false
	var parsed = json.data
	if not (parsed is Dictionary):
		return false
	if _integral_value(parsed.get("version", -1)) != SAVE_VERSION:
		return false
	for section_name in REQUIRED_SECTIONS:
		if not parsed.has(section_name) or not (parsed.get(section_name) is Dictionary):
			return false
	return true

static func peek_save_kind(path_override: String = "") -> String:
	var path := path_override if path_override != "" else DEFAULT_SAVE_PATH
	if not FileAccess.file_exists(path):
		return "none"
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return "invalid"
	var text := file.get_as_text()
	file.close()
	if text.strip_edges().is_empty():
		return "invalid"
	var json := JSON.new()
	if json.parse(text) != OK:
		return "invalid"
	var parsed = json.data
	if not (parsed is Dictionary):
		return "invalid"
	var version := int(parsed.get("version", -1))
	var mode_value := str(parsed.get("mode", ""))
	if mode_value == MODE_MULTIPLAYER and version == SAVE_VERSION_MP:
		return MODE_MULTIPLAYER
	if version == SAVE_VERSION and (mode_value == "" or mode_value == MODE_SINGLE):
		return MODE_SINGLE
	return "invalid"

func _apply_snapshot(envelope: Dictionary) -> bool:
	if not _grid.load_snapshot(envelope.get("farm_grid")):
		return false
	if not _inventory.load_snapshot(envelope.get("player_inventory")):
		return false
	if not _economy.load_snapshot(envelope.get("economy")):
		return false
	if not _day_cycle.load_snapshot(envelope.get("day_cycle")):
		return false
	if not _objective_manager.load_snapshot(envelope.get("objective")):
		return false
	if not _day_summary_manager.load_snapshot(envelope.get("day_summary")):
		return false
	if not _player.load_snapshot(envelope.get("player")):
		return false
	var oliver_service := _resolve_oliver_service()
	if oliver_service != null:
		# Legacy saves without the section reset to a clean default record.
		oliver_service.call("load_memory_snapshot_for_slot", "host", envelope.get("oliver_memory", {}))
	var animals := _resolve_animal_manager()
	if animals != null and envelope.has("animals"):
		animals.call("load_snapshot", envelope.get("animals"))
	return true

func _resolve_all() -> bool:
	_grid = _resolve_node(farm_grid_path) as FarmGrid
	_inventory = _resolve_node(player_inventory_path) as PlayerInventory
	_economy = _resolve_node(economy_path) as EconomyManager
	_day_cycle = _resolve_node(day_cycle_path) as DayCycleManager
	_objective_manager = _resolve_node(objective_manager_path) as ObjectiveManager
	_day_summary_manager = _resolve_node(day_summary_manager_path) as DaySummaryManager
	_player = _resolve_node(player_path) as Player
	return _grid != null and _inventory != null and _economy != null and _day_cycle != null and _objective_manager != null and _day_summary_manager != null and _player != null

func _resolve_node(path: NodePath) -> Node:
	if path.is_empty() or not is_inside_tree():
		return null
	return get_node_or_null(path)

func _resolve_path(path_override: String) -> String:
	if path_override != "":
		return path_override
	return current_slot_path if current_slot_path != "" else save_path

static func _integral_value(value) -> int:
	if value is int:
		return value
	if value is float and is_finite(value) and value == floor(value):
		return int(value)
	return -1
