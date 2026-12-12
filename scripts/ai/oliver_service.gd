extends Node
## Scene-owned conversation service for Farmer Oliver.
## Backend: NobodyWho local GGUF inference (Slice 6.4) with the original
## deterministic canned responder as fallback whenever the model is
## loading, unavailable, cancelled, or timed out. The public API
## (start/submit/close, message_appended + generation_state_changed
## signals) is the stable seam for the future NobodyWho streaming and
## Slice 6.7 host-routed multiplayer inference. In multiplayer, only
## single-player and the host-local conversation run inference; clients
## receive an explicit host-only notice until Slice 6.7.

signal conversation_opened(peer_id: int)
signal message_appended(role: String, text: String)
signal conversation_closed(peer_id: int)
signal generation_state_changed(busy: bool)

const BREAK_RANGE := 96.0
const MEMORY_SCHEMA_VERSION := 1
const MAX_RECENT_TOPICS := 4
const TOPICS_ALLOWLIST: Array[String] = ["farming", "planting", "watering", "harvesting", "crops", "inventory", "shop", "objectives", "daily_routine", "general_conversation"]
const MODEL_PATH := "hf://NobodyWho/Qwen_Qwen3-0.6B-GGUF/Qwen_Qwen3-0.6B-Q4_K_M.gguf"
const GENERATION_TIMEOUT_SECONDS := 20.0
const SYSTEM_PROMPT := "You are Farmer Oliver, a friendly retired farmer mentor in a cozy farming game. Answer in 1-3 short warm sentences. Only use facts from the supplied game context; never invent prices, items, weather, crops, or events. If you are unsure, say so kindly. The context may include a Relationship memory line summarizing real saved facts (how often you have spoken, when you met, when you last spoke, recent topics). Use it naturally and sparingly; never invent specific past words or events beyond those facts."
const CLIENT_ONLY_LINE := "Oliver is listening on the host's farm for now — full conversations arrive in a later update."

@export var prompt_resource: OliverPrompt

var _active_peer_id: int = 0
var _is_open: bool = false
var _greeted: bool = false
var _turn_index: int = 0
var _history: Array[Dictionary] = []
var _chat: Variant = null
var _model_loading: bool = false
var _model_ready: bool = false
var _model_failed: bool = false
var _generating: bool = false
var _generation_id: int = 0
var _generation_timer: Timer
var _pending_player_text: String = ""
var _memories: Dictionary = {}
var _memory_at_open: Dictionary = {}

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
	# A successfully opened conversation counts exactly once (guarded by
	# _is_open above); topic/day updates happen per submitted message.
	var slot := _slot_for_peer(peer_id)
	_memory_at_open = (_record_for_slot(slot) as Dictionary).duplicate(true)
	var record := _record_for_slot(slot)
	record["conversation_count"] = int(record.get("conversation_count", 0)) + 1
	var today := _today()
	if int(record.get("first_met_day", 0)) == 0 and today > 0:
		record["first_met_day"] = today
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
	_update_memory_topics(trimmed)
	if _game_mode() == 2:
		_append_message("oliver", CLIENT_ONLY_LINE)
	elif _model_ready and _chat != null and not _generating:
		_start_generation(trimmed)
	else:
		if not _model_failed and not _model_loading:
			_start_model_load()
		_append_message("oliver", _respond(trimmed))
	_turn_index += 1

func _start_model_load() -> void:
	if _model_loading or _model_ready or _model_failed:
		return
	if not ClassDB.class_exists("NobodyWhoChat"):
		_model_failed = true
		return
	_model_loading = true
	_load_model_async()

func _load_model_async() -> void:
	var chat = await NobodyWhoChat.create(MODEL_PATH, {
		"n_ctx": 2048,
		"system_prompt": _system_prompt_text(),
		"template_variables": {"enable_thinking": false},
		"sampler": NobodyWhoSamplerPresets.temperature(0.3),
	})
	_model_loading = false
	if chat == null:
		_model_failed = true
		return
	_chat = chat
	_model_ready = true

func _start_generation(player_text: String) -> void:
	_generation_id += 1
	var request_id := _generation_id
	_generating = true
	_pending_player_text = player_text
	generation_state_changed.emit(true)
	if _generation_timer == null:
		_generation_timer = Timer.new()
		_generation_timer.one_shot = true
		_generation_timer.timeout.connect(_on_generation_timeout)
		add_child(_generation_timer)
	_generation_timer.start(GENERATION_TIMEOUT_SECONDS)
	var prompt := _build_model_prompt(player_text)
	_generate_async(prompt, player_text, request_id)

func _generate_async(prompt: String, player_text: String, request_id: int) -> void:
	var stream = await _chat.ask(prompt)
	if stream == null:
		_finish_generation(request_id, _respond(player_text))
		return
	var full: String = await stream.completed()
	if request_id != _generation_id or not _is_open:
		return
	_finish_generation(request_id, full)

func _finish_generation(request_id: int, text: String) -> void:
	if request_id != _generation_id:
		return
	_generating = false
	if _generation_timer != null:
		_generation_timer.stop()
	generation_state_changed.emit(false)
	var cleaned := _clean_model_reply(text)
	if cleaned.is_empty() or cleaned == _previous_oliver_text():
		cleaned = _respond(_pending_player_text)
	_append_message("oliver", cleaned)

func _cancel_generation() -> void:
	if not _generating:
		return
	_generation_id += 1
	_generating = false
	if _generation_timer != null:
		_generation_timer.stop()
	if _chat != null and _chat.has_method("stop_generation"):
		_chat.stop_generation()
	generation_state_changed.emit(false)

func _on_generation_timeout() -> void:
	if not _generating:
		return
	_generation_id += 1
	_generating = false
	if _chat != null and _chat.has_method("stop_generation"):
		_chat.stop_generation()
	generation_state_changed.emit(false)
	_append_message("oliver", _respond(_pending_player_text))

func _build_model_prompt(player_text: String) -> String:
	var ctx := _build_context(_active_peer_id)
	var lines: Array[String] = ["[Game context — use only these facts]"]
	if ctx.has("day"):
		lines.append("Day: %d" % int(ctx["day"]))
	if ctx.has("time"):
		lines.append("Time: %s" % str(ctx["time"]))
	if ctx.has("money"):
		lines.append("Shared money: %d coins" % int(ctx["money"]))
	if ctx.has("objective_text"):
		lines.append("Objective: %s" % str(ctx["objective_text"]))
	if ctx.has("daily_harvests"):
		lines.append("Today so far: %d harvests, %dg sales income" % [int(ctx["daily_harvests"]), int(ctx["daily_sales"])])
	if ctx.has("farm_tilled"):
		lines.append("Farm: %d tilled plots, %d planted, %d ripe, %d thirsty" % [int(ctx["farm_tilled"]), int(ctx["farm_planted"]), int(ctx["farm_mature"]), int(ctx["farm_unwatered"])])
	if ctx.has("prices"):
		var price_parts: Array[String] = []
		for item_id in (ctx["prices"] as Dictionary).keys():
			var p: Dictionary = ctx["prices"][item_id]
			var buy_txt := str(int(p["buy"])) + "g" if int(p["buy"]) >= 0 else "not sold"
			var sell_txt := str(int(p["sell"])) + "g" if int(p["sell"]) >= 0 else "can't be sold"
			price_parts.append("%s: buy %s, sell %s" % [str(p["name"]), buy_txt, sell_txt])
		if not price_parts.is_empty():
			lines.append("Shop prices — " + "; ".join(price_parts))
	if ctx.has("crops"):
		var crop_parts: Array[String] = []
		for c in ctx["crops"]:
			crop_parts.append("%s (from %s seeds, %d watered days to ripen)" % [str(c["yield_name"]), str(c["seed_name"]), int(c["growth_days"])])
		if not crop_parts.is_empty():
			lines.append("Crops on this farm: " + "; ".join(crop_parts))
	if ctx.has("relationship"):
		var rel: Dictionary = ctx["relationship"]
		var rel_bits: Array[String] = []
		rel_bits.append("You and this player: %s" % str(rel.get("familiarity", "first meeting")))
		if int(rel.get("conversations_before", 0)) > 0:
			rel_bits.append("conversations before today: %d" % int(rel["conversations_before"]))
			if int(rel.get("first_met_day", 0)) > 0:
				rel_bits.append("first met on day %d" % int(rel["first_met_day"]))
			if int(rel.get("last_conversation_day", 0)) > 0:
				rel_bits.append("last spoke on day %d" % int(rel["last_conversation_day"]))
		var recent: Array = rel.get("recent_topics", [])
		if not recent.is_empty():
			var topic_names: Array[String] = []
			for t in recent:
				topic_names.append(str(t))
			rel_bits.append("recent topics: " + ", ".join(topic_names))
		lines.append("Relationship memory: " + "; ".join(rel_bits) + ". Refer to this naturally and sparingly; never invent specific past words or events beyond these facts.")
	if ctx.has("inventory_summary"):
		lines.append("Player inventory: %s" % str(ctx["inventory_summary"]))
	lines.append("[/Game context]")
	return "\n".join(lines) + "\n\n" + player_text

func _clean_model_reply(text: String) -> String:
	var cleaned := text.strip_edges()
	if cleaned.contains("<think"):
		var end_idx := cleaned.find("</think>")
		if end_idx >= 0:
			cleaned = cleaned.substr(end_idx + "</think>".length()).strip_edges()
		else:
			cleaned = cleaned.replace("<think>", "").strip_edges()
	for prefix in ["Oliver: ", "Farmer Oliver: "]:
		if cleaned.begins_with(prefix):
			cleaned = cleaned.substr(prefix.length()).strip_edges()
			break
	while cleaned.contains("\n\n\n"):
		cleaned = cleaned.replace("\n\n\n", "\n\n")
	if cleaned.length() > 600:
		var cut := cleaned.substr(0, 600)
		var last_space := cut.rfind(" ")
		if last_space > 400:
			cut = cut.substr(0, last_space)
		cleaned = cut.strip_edges() + "..."
	return cleaned

func _exit_tree() -> void:
	if _generating and _chat != null and _chat.has_method("stop_generation"):
		_chat.stop_generation()
	_generating = false

func close_conversation() -> void:
	_cancel_generation()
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

func get_memory_snapshot_for_slot(slot: String) -> Dictionary:
	return (_record_for_slot(slot) as Dictionary).duplicate(true)

func load_memory_snapshot_for_slot(slot: String, data) -> bool:
	if not (data is Dictionary):
		return false
	if (data as Dictionary).is_empty():
		_memories[slot] = _default_memory()
		return true
	if not validate_memory_snapshot(data):
		return false
	_memories[slot] = _normalize_memory(data)
	return true

func validate_memory_snapshot(data) -> bool:
	if not (data is Dictionary):
		return false
	if (data as Dictionary).is_empty():
		return true
	if int(data.get("schema_version", -1)) != MEMORY_SCHEMA_VERSION:
		return false
	var count := _memory_int(data.get("conversation_count", -1))
	if count < 0 or count > 100000:
		return false
	var first_day := _memory_int(data.get("first_met_day", -1))
	if first_day < 0 or first_day > 100000:
		return false
	var last_day := _memory_int(data.get("last_conversation_day", -1))
	if last_day < 0 or last_day > 100000:
		return false
	var last_topics = data.get("last_topics", [])
	if not (last_topics is Array) or last_topics.size() > MAX_RECENT_TOPICS:
		return false
	for t in last_topics:
		if not TOPICS_ALLOWLIST.has(str(t)):
			return false
	var known = data.get("known_topics", [])
	if not (known is Array) or known.size() > TOPICS_ALLOWLIST.size():
		return false
	for t2 in known:
		if not TOPICS_ALLOWLIST.has(str(t2)):
			return false
	return true

func _normalize_memory(data: Dictionary) -> Dictionary:
	var normalized := _default_memory()
	normalized["conversation_count"] = _memory_int(data.get("conversation_count", 0))
	normalized["first_met_day"] = _memory_int(data.get("first_met_day", 0))
	normalized["last_conversation_day"] = _memory_int(data.get("last_conversation_day", 0))
	normalized["last_topics"] = _normalized_topics(data.get("last_topics", []), MAX_RECENT_TOPICS)
	normalized["known_topics"] = _normalized_topics(data.get("known_topics", []), TOPICS_ALLOWLIST.size())
	return normalized

func _normalized_topics(values, cap: int) -> Array:
	var result: Array = []
	if not (values is Array):
		return result
	for v in values:
		var t := str(v)
		if TOPICS_ALLOWLIST.has(t) and not result.has(t):
			result.append(t)
		if result.size() >= cap:
			break
	return result

func _default_memory() -> Dictionary:
	return {
		"schema_version": MEMORY_SCHEMA_VERSION,
		"conversation_count": 0,
		"first_met_day": 0,
		"last_conversation_day": 0,
		"last_topics": [],
		"known_topics": [],
	}

func _record_for_slot(slot: String) -> Dictionary:
	if not _memories.has(slot):
		_memories[slot] = _default_memory()
	return _memories[slot]

func _slot_for_peer(peer_id: int) -> String:
	return "host" if peer_id == 1 else "client"

func _memory_int(value) -> int:
	if value is int:
		return value
	if value is float and is_finite(value) and value == floor(value):
		return int(value)
	return -1

func _today() -> int:
	var farm := get_parent()
	var day_cycle := farm.get_node_or_null("DayCycleManager") if farm != null else null
	if day_cycle == null:
		return 0
	return int(day_cycle.call("get_day"))

func _update_memory_topics(text: String) -> void:
	var record := _record_for_slot(_slot_for_peer(_active_peer_id))
	var today := _today()
	if today > 0:
		record["last_conversation_day"] = today
	var matched := _classify_topics(text.to_lower())
	if matched.is_empty():
		return
	var known: Array = (record.get("known_topics", []) as Array).duplicate()
	for topic in matched:
		if not known.has(topic):
			known.append(topic)
	record["known_topics"] = known
	var new_last: Array = []
	for topic in matched:
		new_last.append(topic)
	for topic in (record.get("last_topics", []) as Array):
		if not new_last.has(topic):
			new_last.append(topic)
	record["last_topics"] = new_last.slice(0, MAX_RECENT_TOPICS)

func _classify_topics(lower: String) -> Array:
	var matched: Array = []
	var checks: Array = [
		["planting", ["plant", "seed", "sow"]],
		["watering", ["water", "thirsty"]],
		["harvesting", ["harvest", "ripe", "mature"]],
		["crops", ["crop", "carrot", "turnip", "tomato", "grow", "growing"]],
		["inventory", ["inventory", "carry", "carrying", "holding", "pocket"]],
		["shop", ["shop", "buy", "sell", "money", "coin", "price", "cost"]],
		["objectives", ["objective", "goal", "quest", "progress"]],
		["farming", ["farm", "field", "soil", "till", "hoe"]],
		["daily_routine", ["today", "morning", "routine"]],
		["general_conversation", ["hello", "hey", "bye", "thank", "yourself", "who are you"]],
	]
	for entry in checks:
		for keyword in entry[1]:
			if lower.contains(keyword):
				matched.append(entry[0])
				break
	return matched

func _familiarity_text(count_before: int) -> String:
	if count_before <= 0:
		return "first meeting"
	if count_before == 1:
		return "returning after one earlier conversation"
	if count_before <= 3:
		return "getting familiar"
	return "old friend"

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
	var rel: Dictionary = ctx.get("relationship", {})
	var before := int(rel.get("conversations_before", 0))
	if before >= 2:
		return "Well hello there, friend! Back again — always good to see you.%s" % day_text
	if before == 1:
		return "Well hello again, friend! Good to see you back.%s" % day_text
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
	if lower.contains("potato"):
		return "No potatoes on this farm, friend — carrots, turnips and tomatoes are what grows here."
	if lower.contains("how much") or lower.contains("cost") or lower.contains("price"):
		return _price_reply(lower, ctx)
	if lower.contains("how many days") or lower.contains("grow"):
		return _growth_reply(lower, ctx)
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
	if lower.contains("yourself") or lower.contains("who are you") or lower.contains("your name"):
		return "Oliver's the name — retired farmer, forty years in this valley. Happy to talk crops and farm work any day."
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
	return _fallback_line()

func _price_reply(lower: String, ctx: Dictionary) -> String:
	var prices: Dictionary = ctx.get("prices", {})
	if lower.contains("turnip"):
		return _single_price_line(prices, "turnip_seed")
	if lower.contains("tomato"):
		return _single_price_line(prices, "tomato_seed")
	if lower.contains("carrot"):
		return _single_price_line(prices, "carrot_seed")
	var parts: Array[String] = []
	for item_id in ["carrot_seed", "turnip_seed", "tomato_seed"]:
		if prices.has(item_id):
			var p: Dictionary = prices[item_id]
			parts.append("%s %dg" % [str(p.get("name", item_id)), int(p.get("buy", -1))])
	if not parts.is_empty():
		return "Shop prices: %s." % "; ".join(parts)
	return "Visit the shop with B and you'll see the prices posted there, friend."

func _single_price_line(prices: Dictionary, item_id: String) -> String:
	if not prices.has(item_id):
		return "That isn't sold at the shop, friend."
	var p: Dictionary = prices[item_id]
	var item_name := str(p.get("name", item_id))
	var buy := int(p.get("buy", -1))
	var sell := int(p.get("sell", -1))
	if buy < 0 and sell < 0:
		return "%s aren't traded at the shop, friend." % item_name
	if buy >= 0 and sell >= 0:
		return "%s cost %dg at the shop and sell for %dg." % [item_name, buy, sell]
	if buy >= 0:
		return "%s cost %dg at the shop." % [item_name, buy]
	return "%s sell for %dg." % [item_name, sell]

func _growth_reply(lower: String, ctx: Dictionary) -> String:
	var crops: Array = ctx.get("crops", [])
	for c in crops:
		var cd: Dictionary = c
		if lower.contains(str(cd.get("name", "")).to_lower()) or lower.contains(str(cd.get("yield_name", "")).to_lower()) or lower.contains(str(cd.get("seed_name", "")).to_lower()):
			return "%s take %d watered days to ripen, friend." % [str(cd.get("name", "Crops")), int(cd.get("growth_days", 0))]
	if not crops.is_empty():
		var parts: Array[String] = []
		for c2 in crops:
			parts.append("%s: %d days" % [str(c2.get("name", "Crop")), int(c2.get("growth_days", 0))])
		return "Ripening takes a little patience: %s, watered each day." % "; ".join(parts)
	return "Crops ripen after a few watered days — keep them watered and check back."

func _previous_oliver_text() -> String:
	for i in range(_history.size() - 1, -1, -1):
		if str(_history[i].get("role", "")) == "oliver":
			return str(_history[i].get("text", ""))
	return ""

func _system_prompt_text() -> String:
	if prompt_resource != null and not prompt_resource.system_prompt.strip_edges().is_empty():
		return prompt_resource.system_prompt
	return SYSTEM_PROMPT

func _fallback_line() -> String:
	if prompt_resource != null and not prompt_resource.fallback_lines.is_empty():
		return prompt_resource.fallback_lines[_turn_index % prompt_resource.fallback_lines.size()]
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
	var database = null
	if requester != null:
		var req_inv := requester.get_node_or_null("PlayerInventory")
		if req_inv != null:
			database = req_inv.get("database")
	if database == null and grid != null:
		database = grid.get("database")
	if database != null:
		var prices: Dictionary = {}
		for item in database.items:
			if item == null:
				continue
			if item.buy_price >= 0 or item.sell_price >= 0:
				prices[str(item.id)] = {"name": item.display_name, "buy": item.buy_price, "sell": item.sell_price}
		if not prices.is_empty():
			ctx["prices"] = prices
		var crops: Array = []
		for crop in database.crops:
			if crop == null:
				continue
			var seed_def = database.get_item(crop.seed_item_id)
			var yield_def = database.get_item(crop.yield_item_id)
			crops.append({
				"name": crop.display_name if crop.display_name != "" else str(crop.crop_id),
				"seed_name": seed_def.display_name if seed_def != null else str(crop.seed_item_id),
				"seed_buy": seed_def.buy_price if seed_def != null else -1,
				"yield_name": yield_def.display_name if yield_def != null else str(crop.yield_item_id),
				"yield_sell": yield_def.sell_price if yield_def != null else -1,
				"growth_days": crop.growth_days,
				"yield_count": crop.yield_count,
			})
		if not crops.is_empty():
			ctx["crops"] = crops
	var rel_source: Dictionary = _memory_at_open if _is_open and not _memory_at_open.is_empty() else _record_for_slot(_slot_for_peer(peer_id))
	var count_before := int(rel_source.get("conversation_count", 0))
	ctx["relationship"] = {
		"conversations_before": count_before,
		"first_met_day": int(rel_source.get("first_met_day", 0)),
		"last_conversation_day": int(rel_source.get("last_conversation_day", 0)),
		"recent_topics": (rel_source.get("last_topics", []) as Array).duplicate(),
		"familiarity": _familiarity_text(count_before),
	}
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
