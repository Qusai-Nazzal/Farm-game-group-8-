class_name EconomyManager
extends Node

signal money_changed(new_amount: int)

const DEFAULT_STARTING_MONEY := 100

@export var starting_money: int = DEFAULT_STARTING_MONEY

var _money: int = DEFAULT_STARTING_MONEY

func _ready() -> void:
	_money = maxi(0, starting_money)
	if _is_client_replica():
		rpc_id(1, "request_money_sync")

func get_money() -> int:
	return _money

func get_snapshot() -> Dictionary:
	return {"money": _money}

func validate_snapshot(snapshot) -> bool:
	if not (snapshot is Dictionary):
		return false
	if not snapshot.has("money"):
		return false
	return _integral_value(snapshot.get("money")) >= 0

func load_snapshot(snapshot) -> bool:
	if not validate_snapshot(snapshot):
		return false
	_money = _integral_value(snapshot.get("money"))
	_emit_money_changed()
	return true

func _integral_value(value) -> int:
	if value is int:
		return value
	if value is float and is_finite(value) and value == floor(value):
		return int(value)
	return -1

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
	if _is_coop_host():
		rpc("_receive_money", _money)

@rpc("any_peer", "call_remote")
func request_money_sync() -> void:
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	if sender <= 0:
		return
	rpc_id(sender, "_receive_money", _money)

@rpc("authority", "call_remote")
func _receive_money(amount: int) -> void:
	if multiplayer.is_server() or amount < 0:
		return
	_money = amount
	_emit_money_changed()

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
