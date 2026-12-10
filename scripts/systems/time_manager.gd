class_name DayCycleManager
extends Node

signal day_advanced(new_day: int)

const STARTING_DAY := 1
const MORNING_MINUTES := 360

@export var farming_manager_path: NodePath = NodePath("../FarmingManager")
@export var player_path: NodePath = NodePath("../Player")
@export var end_day_action: StringName = &"end_day"
@export var starting_day: int = STARTING_DAY
@export var starting_minutes: int = MORNING_MINUTES

var _day: int = STARTING_DAY
var _minutes_since_midnight: int = MORNING_MINUTES
var _is_advancing: bool = false
var _farming_manager: FarmingManager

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
	_is_advancing = false

	day_advanced.emit(_day)
	_emit_signalbus_day_time()
	return true

func _unhandled_input(event: InputEvent) -> void:
	if _is_advancing:
		return
	if not event.is_action_pressed(end_day_action):
		return
	if _is_player_input_blocked():
		return
	if advance_to_next_day():
		get_viewport().set_input_as_handled()

func _is_player_input_blocked() -> bool:
	if player_path.is_empty():
		return false
	var player := get_node_or_null(player_path)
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

func _get_farming_manager() -> FarmingManager:
	if _farming_manager == null and is_inside_tree():
		_farming_manager = get_node_or_null(farming_manager_path) as FarmingManager
	return _farming_manager

func _emit_signalbus_day_time() -> void:
	if not is_inside_tree():
		return
	var signal_bus := get_tree().root.get_node_or_null("SignalBus")
	if signal_bus == null:
		return
	if signal_bus.has_signal("day_changed"):
		signal_bus.emit_signal("day_changed", _day)
	if signal_bus.has_signal("time_changed"):
		signal_bus.emit_signal("time_changed", get_time_string())
