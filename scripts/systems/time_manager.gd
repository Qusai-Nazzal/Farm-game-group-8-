class_name DayCycleManager
extends Node

signal day_advanced(new_day: int)
signal end_day_requested

const STARTING_DAY := 1
const MORNING_MINUTES := 360

@export var farming_manager_path: NodePath = NodePath("../FarmingManager")
@export var day_summary_manager_path: NodePath = NodePath("../DaySummaryManager")
@export var player_path: NodePath = NodePath("../Player")
@export var end_day_action: StringName = &"end_day"
@export var starting_day: int = STARTING_DAY
@export var starting_minutes: int = MORNING_MINUTES

var _day: int = STARTING_DAY
var _minutes_since_midnight: int = MORNING_MINUTES
var _is_advancing: bool = false
var _farming_manager: FarmingManager
var _day_summary_manager: Node

func _ready() -> void:
	_day = maxi(1, starting_day)
	_minutes_since_midnight = clampi(starting_minutes, 0, 1439)

func get_day() -> int:
	return _day

func get_time_minutes() -> int:
	return _minutes_since_midnight

func get_time_string() -> String:
	return format_minutes(_minutes_since_midnight)

func is_advancing() -> bool:
	return _is_advancing

func get_snapshot() -> Dictionary:
	return {
		"day": _day,
		"minutes": _minutes_since_midnight,
	}

func validate_snapshot(snapshot) -> bool:
	if not (snapshot is Dictionary):
		return false
	if not snapshot.has("day") or not snapshot.has("minutes"):
		return false
	var day := _integral_value(snapshot.get("day"))
	var minutes := _integral_value(snapshot.get("minutes"))
	return day >= 1 and minutes >= 0 and minutes <= 1439

func load_snapshot(snapshot) -> bool:
	if not validate_snapshot(snapshot):
		return false
	_day = _integral_value(snapshot.get("day"))
	_minutes_since_midnight = _integral_value(snapshot.get("minutes"))
	day_advanced.emit(_day)
	_emit_signalbus_day_time()
	return true

func _integral_value(value) -> int:
	if value is int:
		return value
	if value is float and is_finite(value) and value == floor(value):
		return int(value)
	return -1

func advance_to_next_day() -> bool:
	if _is_advancing:
		return false
	var manager := _get_farming_manager()
	if manager == null:
		return false

	_is_advancing = true
	manager.advance_growth_one_day()
	_day += 1
	_minutes_since_midnight = MORNING_MINUTES
	# Sleep restores every player's energy (host copies; replicated).
	var farm := get_parent()
	if farm != null:
		for child in farm.get_children():
			if child is Player:
				child.set("energy", Player.MAX_ENERGY)
	_reset_daily_counters()
	_is_advancing = false

	day_advanced.emit(_day)
	_emit_signalbus_day_time()
	return true

@rpc("authority", "call_remote")
func _receive_day_snapshot(snapshot: Dictionary) -> void:
	if multiplayer.is_server():
		return
	load_snapshot(snapshot)

@rpc("any_peer", "call_remote")
func request_advance_day(viewed_day: int, token: int) -> void:
	if not multiplayer.is_server():
		return
	if not _sender_is_spawned_player(multiplayer.get_remote_sender_id()):
		return
	if token == 0 or token != _session_token():
		return
	if viewed_day != _day:
		return
	advance_to_next_day()

func _sender_is_spawned_player(sender: int) -> bool:
	if sender <= 0 or not is_inside_tree():
		return false
	var farm := get_parent()
	if farm == null:
		return false
	for child in farm.get_children():
		if child is Player and child.get_multiplayer_authority() == sender:
			return true
	return false

func _is_client_replica() -> bool:
	return _game_mode() == 2

func _is_session_ready() -> bool:
	var game_manager := get_tree().root.get_node_or_null("GameManager") if is_inside_tree() else null
	if game_manager == null:
		return true
	return bool(game_manager.call("is_gameplay_ready"))

func _session_token() -> int:
	var game_manager := get_tree().root.get_node_or_null("GameManager") if is_inside_tree() else null
	if game_manager == null:
		return 0
	return int(game_manager.get("session_token"))

func _is_coop_host() -> bool:
	return _game_mode() == 1

func _game_mode() -> int:
	if not is_inside_tree():
		return 0
	var game_manager := get_tree().root.get_node_or_null("GameManager")
	if game_manager == null:
		return 0
	return int(game_manager.get("current_mode"))

func _unhandled_input(event: InputEvent) -> void:
	if _is_advancing or not _is_session_ready():
		return
	if not event.is_action_pressed(end_day_action):
		return
	if _is_player_input_blocked():
		return
	end_day_requested.emit()
	get_viewport().set_input_as_handled()

func _is_player_input_blocked() -> bool:
	var player: Node = null
	var game_manager := get_tree().root.get_node_or_null("GameManager") if is_inside_tree() else null
	if game_manager != null:
		player = game_manager.call("get_local_player")
	if player == null and not player_path.is_empty():
		player = get_node_or_null(player_path)
	if player == null:
		return false
	var enabled = player.get("input_enabled")
	return enabled != null and not bool(enabled)

static func format_minutes(total_minutes: int) -> String:
	var clamped := clampi(total_minutes, 0, 1439)
	var hour_24 := clamped / 60
	var minute := clamped % 60
	var suffix := "AM" if hour_24 < 12 else "PM"
	var hour_12 := hour_24 % 12
	if hour_12 == 0:
		hour_12 = 12
	return "%d:%02d %s" % [hour_12, minute, suffix]

func _reset_daily_counters() -> void:
	if _day_summary_manager == null and is_inside_tree() and not day_summary_manager_path.is_empty():
		_day_summary_manager = get_node_or_null(day_summary_manager_path)
	if _day_summary_manager != null and _day_summary_manager.has_method("reset_daily_counters"):
		_day_summary_manager.call("reset_daily_counters")

func _get_farming_manager() -> FarmingManager:
	if _farming_manager == null and is_inside_tree():
		_farming_manager = get_node_or_null(farming_manager_path) as FarmingManager
	return _farming_manager

func _emit_signalbus_day_time() -> void:
	if _is_coop_host():
		rpc("_receive_day_snapshot", get_snapshot())
	if not is_inside_tree():
		return
	var signal_bus := get_tree().root.get_node_or_null("SignalBus")
	if signal_bus == null:
		return
	if signal_bus.has_signal("day_changed"):
		signal_bus.emit_signal("day_changed", _day)
	if signal_bus.has_signal("time_changed"):
		signal_bus.emit_signal("time_changed", get_time_string())
