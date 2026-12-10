class_name EconomyManager
extends Node

signal money_changed(new_amount: int)

const DEFAULT_STARTING_MONEY := 100

@export var starting_money: int = DEFAULT_STARTING_MONEY

var _money: int = DEFAULT_STARTING_MONEY

func _ready() -> void:
	_money = maxi(0, starting_money)

func get_money() -> int:
	return _money

func can_afford(amount: int) -> bool:
	return amount >= 0 and _money >= amount

func spend(amount: int) -> bool:
	return spend_money(amount)

func spend_money(amount: int) -> bool:
	if amount < 0 or _money < amount:
		return false
	_money -= amount
	_emit_money_changed()
	return true

func earn(amount: int) -> bool:
	return earn_money(amount)

func earn_money(amount: int) -> bool:
	if amount < 0:
		return false
	_money += amount
	_emit_money_changed()
	return true

func reset_to_starting_money() -> void:
	_money = maxi(0, starting_money)
	_emit_money_changed()

func _emit_money_changed() -> void:
	money_changed.emit(_money)
	if is_inside_tree():
		var signal_bus := get_tree().root.get_node_or_null("SignalBus")
		if signal_bus != null and signal_bus.has_signal("money_changed"):
			signal_bus.emit_signal("money_changed", _money)
