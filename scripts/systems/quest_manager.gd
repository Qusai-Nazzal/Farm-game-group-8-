class_name ObjectiveManager
extends Node

signal objective_progress_changed(objective_id: StringName, current: int, target: int)
signal objective_completed(objective_id: StringName, reward_money: int)

@export var definition: ObjectiveDefinition
@export var farming_manager_path: NodePath = NodePath("../FarmingManager")

var _progress: int = 0
var _completed: bool = false
var _reward_claimed: bool = false
var _farming_manager: FarmingManager

func _ready() -> void:
	_connect_farming_manager()
	if _is_client_replica():
		rpc_id(1, "request_objective_sync")

func get_progress() -> int:
	return _progress

func get_target_count() -> int:
	return definition.target_count if definition != null else 0

func get_reward_money() -> int:
	return definition.reward_money if definition != null else 0

func get_objective_id() -> StringName:
	return definition.objective_id if definition != null else &""

func is_completed() -> bool:
	return _completed

func is_reward_claimed() -> bool:
	return _reward_claimed

func get_progress_text() -> String:
	if definition == null:
		return "No objective"
	return "%s: %d / %d" % [definition.display_name, _progress, get_target_count()]

func get_snapshot() -> Dictionary:
	return {
		"objective_id": str(get_objective_id()),
		"display_name": definition.display_name if definition != null else "",
		"progress": _progress,
		"target": get_target_count(),
		"completed": _completed,
		"reward_claimed": _reward_claimed,
		"reward_money": get_reward_money(),
		"progress_text": get_progress_text(),
	}

func validate_snapshot(snapshot) -> bool:
	if not (snapshot is Dictionary):
		return false
	if definition == null or not definition.is_valid():
		return false
	if not snapshot.has("objective_id") or str(snapshot.get("objective_id", "")) != str(definition.objective_id):
		return false
	if not snapshot.has("progress") or not snapshot.has("completed") or not snapshot.has("reward_claimed"):
		return false
	var progress := _integral_value(snapshot.get("progress"))
	var reward_money := _integral_value(snapshot.get("reward_money", definition.reward_money))
	var completed = snapshot.get("completed")
	var reward_claimed = snapshot.get("reward_claimed")
	if progress < 0 or progress > definition.target_count:
		return false
	if reward_money != definition.reward_money:
		return false
	if not (completed is bool) or not (reward_claimed is bool):
		return false
	if reward_claimed and not completed:
		return false
	if completed and progress != definition.target_count:
		return false
	if progress >= definition.target_count and not completed:
		return false
	return true

func load_snapshot(snapshot) -> bool:
	if not validate_snapshot(snapshot):
		return false
	_progress = _integral_value(snapshot.get("progress"))
	_completed = bool(snapshot.get("completed"))
	_reward_claimed = bool(snapshot.get("reward_claimed"))
	objective_progress_changed.emit(definition.objective_id, _progress, definition.target_count)
	return true

func _integral_value(value) -> int:
	if value is int:
		return value
	if value is float and is_finite(value) and value == floor(value):
		return int(value)
	return -1

func _on_crop_harvested(_cell: Vector2i, crop_id: StringName, _yield_item_id: StringName, _quantity: int) -> void:
	if definition == null or not definition.is_valid():
		return
	if _reward_claimed:
		return
	if not definition.matches_crop(crop_id):
		return

	if _completed:
		_attempt_reward_grant()
		_broadcast_objective_state()
		return

	_progress = mini(_progress + 1, definition.target_count)
	objective_progress_changed.emit(definition.objective_id, _progress, definition.target_count)
	_broadcast_objective_state()

	if _progress >= definition.target_count:
		_completed = true
		_attempt_reward_grant()
		_broadcast_objective_state()

@rpc("any_peer", "call_remote")
func request_objective_sync() -> void:
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	if sender <= 0:
		return
	rpc_id(sender, "_receive_objective_snapshot", get_snapshot())

@rpc("authority", "call_remote")
func _receive_objective_snapshot(snapshot: Dictionary) -> void:
	if multiplayer.is_server():
		return
	load_snapshot(snapshot)

func _broadcast_objective_state() -> void:
	if _is_coop_host():
		rpc("_receive_objective_snapshot", get_snapshot())

func _is_client_replica() -> bool:
	return _game_mode() == 2

func _is_coop_host() -> bool:
	return _game_mode() == 1

func _game_mode() -> int:
	if not is_inside_tree():
		return 0
	var game_manager := get_tree().root.get_node_or_null("GameManager")
	if game_manager == null:
		return 0
	return int(game_manager.get("current_mode"))

func _attempt_reward_grant() -> void:
	if _reward_claimed or definition == null:
		return
	_reward_claimed = true
	var manager := _get_farming_manager()
	var granted := false
	if manager != null:
		granted = manager.earn_money(definition.reward_money)
	if granted:
		objective_completed.emit(definition.objective_id, definition.reward_money)
	else:
		_reward_claimed = false

func _connect_farming_manager() -> void:
	var manager := _get_farming_manager()
	if manager != null and manager.has_signal("crop_harvested"):
		var callable := Callable(self, "_on_crop_harvested")
		if not manager.is_connected("crop_harvested", callable):
			manager.connect("crop_harvested", callable)

func _get_farming_manager() -> FarmingManager:
	if _farming_manager == null and is_inside_tree():
		_farming_manager = get_node_or_null(farming_manager_path) as FarmingManager
		if _farming_manager != null and _farming_manager.has_signal("crop_harvested"):
			var callable := Callable(self, "_on_crop_harvested")
			if not _farming_manager.is_connected("crop_harvested", callable):
				_farming_manager.connect("crop_harvested", callable)
	return _farming_manager
