extends Node
## Scene-owned conversation service for Farmer Oliver.
## Slice 6.2 backend is a deterministic canned responder; the public API
## (start/submit/cancel via close, message_appended signal) is the stable
## seam that Slice 6.4 will back with NobodyWho inference without UI or
## interaction changes. In multiplayer this slice, only single-player and
## the host-local conversation run the canned backend against live state;
## clients receive an explicit host-only notice (real host-routed
## inference arrives in Slice 6.7).

signal conversation_opened(peer_id: int)
signal message_appended(role: String, text: String)
signal conversation_closed(peer_id: int)

const BREAK_RANGE := 96.0
const CLIENT_ONLY_LINE := "Oliver is listening on the host's farm for now — full conversations arrive in a later update."

var _active_peer_id: int = 0
var _is_open: bool = false
var _greeted: bool = false
var _turn_index: int = 0
var _history: Array[Dictionary] = []

@onready var _panel: DialoguePanel = $DialoguePanel

func _ready() -> void:
	if _panel != null:
		if not _panel.message_submitted.is_connected(_on_panel_message_submitted):
			_panel.message_submitted.connect(_on_panel_message_submitted)
		if not _panel.user_closed_dialogue.is_connected(_on_panel_user_closed):
			_panel.user_closed_dialogue.connect(_on_panel_user_closed)
	var oliver := get_parent().get_node_or_null("FarmerOliver") if get_parent() != null else null
	if oliver != null and oliver.has_signal("talk_requested"):
		var callable := Callable(self, "_on_talk_requested")
		if not oliver.is_connected("talk_requested", callable):
			oliver.connect("talk_requested", callable)

func _process(_delta: float) -> void:
	if not _is_open:
		return
	var local_player := _resolve_local_player()
	if local_player == null:
		return
	var oliver := get_parent().get_node_or_null("FarmerOliver") if get_parent() != null else null
	if oliver == null:
		return
	if (oliver as Node2D).global_position.distance_to((local_player as Node2D).global_position) > BREAK_RANGE:
		close_conversation()

func start_conversation(peer_id: int) -> bool:
	if _is_open or _is_other_modal_open():
		return false
	_active_peer_id = peer_id
	_is_open = true
	_set_local_input_enabled(false)
	conversation_opened.emit(peer_id)
	if _panel != null:
		_panel.open_dialogue()
	if not _greeted:
		_greeted = true
		_append_message("oliver", _greeting_text())
	return true

func submit_message(text: String) -> void:
	if not _is_open:
		return
	var trimmed := text.strip_edges()
	if trimmed.is_empty():
		return
	_append_message("player", trimmed)
	_append_message("oliver", _respond(trimmed))
	_turn_index += 1

func close_conversation() -> void:
	if not _is_open:
		return
	_is_open = false
	if _panel != null:
		_panel.close_dialogue()
	_set_local_input_enabled(true)
	conversation_closed.emit(_active_peer_id)
	_active_peer_id = 0

func is_conversation_open() -> bool:
	return _is_open

func get_history() -> Array:
	return _history.duplicate()

func _is_other_modal_open() -> bool:
	var farm := get_parent()
	var main_node := farm.get_parent() if farm != null else null
	if main_node == null:
		return false
	for modal_name in ["InventoryMenu", "ShopMenu", "DaySummary", "PauseMenu"]:
		var modal := main_node.get_node_or_null(modal_name)
		if modal != null and bool(modal.get("visible")):
			return true
	return false

func _on_talk_requested() -> void:
	var peer_id := 1
	var game_manager := _game_manager_node()
	if game_manager != null:
		peer_id = int(game_manager.get_multiplayer().get_unique_id())
	start_conversation(peer_id)

func _on_panel_message_submitted(text: String) -> void:
	submit_message(text)

func _on_panel_user_closed() -> void:
	close_conversation()

func _append_message(role: String, text: String) -> void:
	_history.append({"role": role, "text": text})
	message_appended.emit(role, text)

func _greeting_text() -> String:
	if _game_mode() == 2:
		return CLIENT_ONLY_LINE
	var ctx := _build_context(_active_peer_id)
	var day_text := ""
	if ctx.has("day"):
		day_text = " Day %d, eh?" % int(ctx["day"])
	return "Well hello there, friend! Name's Oliver — been farming this valley a good spell.%s Fine weather for growing, eh?" % day_text

func _respond(text: String) -> String:
	if _game_mode() == 2:
		return CLIENT_ONLY_LINE
	var ctx := _build_context(_active_peer_id)
	var lower := text.to_lower()
	if lower.contains("hello") or lower.begins_with("hi") or lower.begins_with("hey"):
		return "Hello hello! Good to see a friendly face out in the fields."
	if lower.contains("bye") or lower.contains("thank"):
		return "Any time, friend. Happy farming — and mind those crops!"
	if lower.contains("objective") or lower.contains("goal") or lower.contains("progress"):
		if ctx.has("objective_text"):
			return "Here's how you're doing: %s. One harvest at a time, that's the way." % str(ctx["objective_text"])
		return "No objective on my mind right now, friend."
	if lower.contains("water"):
		return "Water your planted crops each day and they'll grow on the overnight change. Right now %d of your crops are thirsty." % int(ctx.get("farm_unwatered", 0))
	if lower.contains("plant") or lower.contains("seed") or lower.contains("sow") or lower.contains("grow"):
		return "You've got %d tilled plots, %d planted, and %d ready to harvest. Seeds in your pocket: %d." % [int(ctx.get("farm_tilled", 0)), int(ctx.get("farm_planted", 0)), int(ctx.get("farm_mature", 0)), int(ctx.get("seed_count", 0))]
	if lower.contains("harvest") or lower.contains("ripe") or lower.contains("mature"):
		return "You've got %d crops ripe and ready. Crops ripen after a couple of watered days." % int(ctx.get("farm_mature", 0))
	if lower.contains("money") or lower.contains("coin") or lower.contains("afford") or lower.contains("buy") or lower.contains("sell") or lower.contains("shop"):
		return "You've got %d coins in the shared purse. Press B to visit the shop when you need seeds." % int(ctx.get("money", 0))
	if lower.contains("inventory") or lower.contains("carry") or lower.contains("holding"):
		return "Here's what you're carrying: %s." % str(ctx.get("inventory_summary", "nothing much"))
	if lower.contains("day") or lower.contains("time") or lower.contains("today"):
		return "It's day %d, around %s. You've harvested %d crops today and made %dg from sales." % [int(ctx.get("day", 1)), str(ctx.get("time", "morning")), int(ctx.get("daily_harvests", 0)), int(ctx.get("daily_sales", 0))]
	if lower.contains("farm") or lower.contains("field") or lower.contains("crop"):
		return "Your fields stand at %d tilled plots, %d planted, %d ripe. Steady work makes a fine farm." % [int(ctx.get("farm_tilled", 0)), int(ctx.get("farm_planted", 0)), int(ctx.get("farm_mature", 0))]
	if lower.contains("help") or lower.contains("advice") or lower.contains("tip") or lower.contains("should"):
		var tips := [
			"Water your crops every day — thirsty crops don't grow overnight.",
			"Press E near a ripe crop to harvest it, and B to visit the shop.",
			"Keep a few seeds in your pocket so a sunny morning never goes to waste.",
		]
		return tips[_turn_index % tips.size()]
	var fallbacks := [
		"Ha! Can't say I know much about that, but I do know my turnips. Ask me about crops, water, or the shop.",
		"Well now, that's a bit beyond this old farmer. How are your fields coming along?",
		"Mm, interesting. Around here we mostly talk crops, coins, and weather. Try me on one of those!",
	]
	return fallbacks[_turn_index % fallbacks.size()]

func _build_context(peer_id: int) -> Dictionary:
	var ctx: Dictionary = {}
	var farm := get_parent()
	if farm == null:
		return ctx
	var day_cycle := farm.get_node_or_null("DayCycleManager")
	if day_cycle != null:
		ctx["day"] = int(day_cycle.call("get_day"))
		ctx["time"] = str(day_cycle.call("get_time_string"))
	var economy := farm.get_node_or_null("EconomyManager")
	if economy != null:
		ctx["money"] = int(economy.call("get_money"))
	var objective := farm.get_node_or_null("ObjectiveManager")
	if objective != null:
		ctx["objective_text"] = str(objective.call("get_progress_text"))
	var daily := farm.get_node_or_null("DaySummaryManager")
	if daily != null:
		ctx["daily_harvests"] = int(daily.call("get_daily_harvest_count"))
		ctx["daily_sales"] = int(daily.call("get_daily_sales_income"))
	var grid := farm.get_node_or_null("FarmGrid")
	if grid != null:
		var tilled := 0
		var planted := 0
		var mature := 0
		var unwatered := 0
		var snapshot: Dictionary = grid.call("get_snapshot")
		var cells: Dictionary = snapshot.get("cells", {})
		for key in cells.keys():
			var data: Dictionary = cells[key]
			if bool(data.get("tilled", false)):
				tilled += 1
			var crop := str(data.get("crop_id", ""))
			if crop != "":
				planted += 1
				if not bool(data.get("watered_today", false)):
					unwatered += 1
				var parts := str(key).split(",")
				if parts.size() == 2 and bool(grid.call("is_crop_mature", Vector2i(int(parts[0]), int(parts[1])))):
					mature += 1
		ctx["farm_tilled"] = tilled
		ctx["farm_planted"] = planted
		ctx["farm_mature"] = mature
		ctx["farm_unwatered"] = unwatered
	var requester := _resolve_player_by_peer(peer_id)
	if requester != null:
		var inventory := requester.get_node_or_null("PlayerInventory")
		if inventory != null:
			var summary_parts: Array[String] = []
			var seed_count := 0
			for slot in inventory.call("get_slots_snapshot"):
				var item_id := StringName(str(slot.get("item_id", "")))
				var qty := int(slot.get("quantity", 0))
				if item_id == &"" or qty <= 0:
					continue
				if item_id == &"carrot_seed" or item_id == &"turnip_seed" or item_id == &"tomato_seed":
					seed_count += qty
				var display := str(item_id)
				var database = inventory.get("database")
				if database != null and database.has_method("get_item"):
					var definition = database.call("get_item", item_id)
					if definition != null:
						display = str(definition.display_name)
				summary_parts.append("%s ×%d" % [display, qty])
			ctx["seed_count"] = seed_count
			ctx["inventory_summary"] = ", ".join(summary_parts) if not summary_parts.is_empty() else "nothing much"
	return ctx

func _resolve_player_by_peer(peer_id: int) -> Node:
	var farm := get_parent()
	if farm == null:
		return null
	for child in farm.get_children():
		if child is Player and child.get_multiplayer_authority() == peer_id:
			return child
	return null

func _resolve_local_player() -> Node:
	var game_manager := _game_manager_node()
	if game_manager == null:
		return null
	return game_manager.call("get_local_player")

func _set_local_input_enabled(enabled: bool) -> void:
	var local_player := _resolve_local_player()
	if local_player != null and local_player.has_method("set_input_enabled"):
		local_player.call("set_input_enabled", enabled)

func _game_manager_node() -> Node:
	if not is_inside_tree():
		return null
	return get_tree().root.get_node_or_null("GameManager")

func _game_mode() -> int:
	var game_manager := _game_manager_node()
	if game_manager == null:
		return 0
	return int(game_manager.get("current_mode"))
