class_name DaySummaryManager
extends Node

signal daily_counters_changed(harvest_count: int, sales_income: int)
signal daily_counters_reset

@export var farming_manager_path: NodePath = NodePath("../FarmingManager")

var _harvests_today: int = 0
var _sales_income_today: int = 0
var _farming_manager: FarmingManager

func _ready() -> void:
	_connect_farming_manager()
	if _is_client_replica():
		rpc_id(1, "request_daily_sync")

func get_daily_harvest_count() -> int:
	return _harvests_today

func get_daily_sales_income() -> int:
	return _sales_income_today

func get_snapshot() -> Dictionary:
	return {
		"harvest_count": _harvests_today,
		"sales_income": _sales_income_today,
	}

func validate_snapshot(snapshot) -> bool:
	if not (snapshot is Dictionary):
		return false
	if not snapshot.has("harvest_count") or not snapshot.has("sales_income"):
		return false
	return _integral_value(snapshot.get("harvest_count")) >= 0 and _integral_value(snapshot.get("sales_income")) >= 0

func load_snapshot(snapshot) -> bool:
	if not validate_snapshot(snapshot):
		return false
	_harvests_today = _integral_value(snapshot.get("harvest_count"))
	_sales_income_today = _integral_value(snapshot.get("sales_income"))
	daily_counters_changed.emit(_harvests_today, _sales_income_today)
	_broadcast_daily_state()
	return true

func _integral_value(value) -> int:
	if value is int:
		return value
	if value is float and is_finite(value) and value == floor(value):
		return int(value)
	return -1

func reset_daily_counters() -> void:
	_harvests_today = 0
	_sales_income_today = 0
	daily_counters_changed.emit(_harvests_today, _sales_income_today)
	daily_counters_reset.emit()
	_broadcast_daily_state()

func _on_crop_harvested(_cell: Vector2i, _crop_id: StringName, _yield_item_id: StringName, _quantity: int) -> void:
	_harvests_today += 1
	daily_counters_changed.emit(_harvests_today, _sales_income_today)
	_broadcast_daily_state()

func _on_item_sold(_item_id: StringName, _quantity: int, total_price: int) -> void:
	_sales_income_today += maxi(0, total_price)
	daily_counters_changed.emit(_harvests_today, _sales_income_today)
	_broadcast_daily_state()

@rpc("any_peer", "call_remote")
func request_daily_sync() -> void:
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	if sender <= 0:
		return
	rpc_id(sender, "_receive_daily_snapshot", get_snapshot())

@rpc("authority", "call_remote")
func _receive_daily_snapshot(snapshot: Dictionary) -> void:
	if multiplayer.is_server():
		return
	load_snapshot(snapshot)

func _broadcast_daily_state() -> void:
	if _is_coop_host():
		rpc("_receive_daily_snapshot", get_snapshot())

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

func _connect_farming_manager() -> void:
	var manager := _get_farming_manager()
	if manager == null:
		return
	if manager.has_signal("crop_harvested"):
		var harvest_callable := Callable(self, "_on_crop_harvested")
		if not manager.is_connected("crop_harvested", harvest_callable):
			manager.connect("crop_harvested", harvest_callable)
	if manager.has_signal("item_sold"):
		var sold_callable := Callable(self, "_on_item_sold")
		if not manager.is_connected("item_sold", sold_callable):
			manager.connect("item_sold", sold_callable)

func _get_farming_manager() -> FarmingManager:
	if _farming_manager == null and is_inside_tree():
		_farming_manager = get_node_or_null(farming_manager_path) as FarmingManager
		if _farming_manager != null:
			if _farming_manager.has_signal("crop_harvested"):
				var harvest_callable := Callable(self, "_on_crop_harvested")
				if not _farming_manager.is_connected("crop_harvested", harvest_callable):
					_farming_manager.connect("crop_harvested", harvest_callable)
			if _farming_manager.has_signal("item_sold"):
				var sold_callable := Callable(self, "_on_item_sold")
				if not _farming_manager.is_connected("item_sold", sold_callable):
					_farming_manager.connect("item_sold", sold_callable)
	return _farming_manager
