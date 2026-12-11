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

func get_daily_harvest_count() -> int:
	return _harvests_today

func get_daily_sales_income() -> int:
	return _sales_income_today

func get_snapshot() -> Dictionary:
	return {
		"harvest_count": _harvests_today,
		"sales_income": _sales_income_today,
	}

func reset_daily_counters() -> void:
	_harvests_today = 0
	_sales_income_today = 0
	daily_counters_changed.emit(_harvests_today, _sales_income_today)
	daily_counters_reset.emit()

func _on_crop_harvested(_cell: Vector2i, _crop_id: StringName, _yield_item_id: StringName, _quantity: int) -> void:
	_harvests_today += 1
	daily_counters_changed.emit(_harvests_today, _sales_income_today)

func _on_item_sold(_item_id: StringName, _quantity: int, total_price: int) -> void:
	_sales_income_today += maxi(0, total_price)
	daily_counters_changed.emit(_harvests_today, _sales_income_today)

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
