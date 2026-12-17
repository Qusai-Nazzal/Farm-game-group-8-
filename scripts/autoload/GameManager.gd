extends Node
## Central coordinator for game mode, multiplayer session, and the
## pending-load handoff. Gameplay systems (farming, economy, AI) stay in
## their scene-owned managers; this autoload only tracks mode/session
## state and owns the ENet peer lifecycle (host/client/disconnect).

signal connection_succeeded
signal connection_failed
signal server_disconnected

const MULTIPLAYER_PORT := 7000
const MAX_PLAYERS := 2
const DEFAULT_SERVER_ADDRESS := "127.0.0.1"
const LOCAL_PLAYER_GROUP := &"local_player"

enum GameMode {
	SINGLE_PLAYER,
	COOP_HOST,
	COOP_CLIENT,
}

var current_mode: GameMode = GameMode.SINGLE_PLAYER

## Host-generated per-session token (0 = no live session). Clients adopt it
## from the initial-sync bundle and echo it back in the readiness ack and
## day-advance requests; stale tokens from previous sessions are rejected.
var session_token: int = 0

## Client-side readiness: true only after a complete, validated initial
## sync has been applied. Host/single-player are always gameplay-ready.
var session_ready: bool = false

## Set by MainMenu Continue; consumed (and cleared) by SaveService when the
## gameplay scene becomes ready, so the menu never touches gameplay nodes.
var pending_load: bool = false

## F7 save-slot path handed off with pending_load ("" = default slot).
var pending_save_path: String = ""

## One-shot feedback for MainMenu after a forced return (e.g. the host
## disappeared). Consumed and cleared by MainMenu._ready.
var menu_feedback_message: String = ""

func _ready() -> void:
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)
	_apply_controller_defaults()
	_capture_default_bindings()
	_apply_saved_bindings()
	apply_accessibility_settings()

## ---------------------------------------------------------------- F7 input
## Controller defaults are added at runtime (idempotent) so the shipped
## keyboard bindings stay untouched in project.godot; per-user remaps and
## accessibility settings persist in user://settings.cfg alongside the
## display/audio settings owned by SettingsPanel/AudioDirector.
const SETTINGS_PATH := "user://settings.cfg"
const REMAPPABLE_ACTIONS: Array[StringName] = [
	&"move_up", &"move_down", &"move_left", &"move_right",
	&"use_tool", &"interact", &"open_inventory", &"open_shop", &"open_quests",
	&"end_day", &"pause_game", &"hotbar_cycle_next", &"hotbar_cycle_prev",
	&"split_stack", &"sort_inventory", &"cycle_inventory_filter",
]
var _default_bindings: Dictionary = {}

func _apply_controller_defaults() -> void:
	var axes: Array = [
		[&"move_left", 0, -1.0], [&"move_right", 0, 1.0],
		[&"move_up", 1, -1.0], [&"move_down", 1, 1.0],
		[&"ui_left", 0, -1.0], [&"ui_right", 0, 1.0],
		[&"ui_up", 1, -1.0], [&"ui_down", 1, 1.0],
	]
	for spec in axes:
		_ensure_axis_binding(spec[0], int(spec[1]), float(spec[2]))
	var buttons: Array = [
		[&"interact", 0], [&"ui_accept", 0], [&"pause_game", 1], [&"pause_game", 6],
		[&"use_tool", 2], [&"split_stack", 2],
		[&"open_inventory", 3], [&"end_day", 4], [&"open_shop", 7], [&"open_quests", 8],
		[&"hotbar_cycle_prev", 9], [&"hotbar_cycle_next", 10],
		[&"ui_left", 13], [&"ui_right", 14], [&"ui_up", 11], [&"ui_down", 12],
	]
	for spec2 in buttons:
		_ensure_button_binding(spec2[0], int(spec2[1]))

func _ensure_axis_binding(action: StringName, axis: int, value: float) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	for e in InputMap.action_get_events(action):
		if e is InputEventJoypadMotion and int(e.axis) == axis and is_equal_approx(float(e.axis_value), value):
			return
	var ev := InputEventJoypadMotion.new()
	ev.axis = axis
	ev.axis_value = value
	InputMap.action_add_event(action, ev)

func _ensure_button_binding(action: StringName, button: int) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	for e2 in InputMap.action_get_events(action):
		if e2 is InputEventJoypadButton and int(e2.button_index) == button:
			return
	var ev2 := InputEventJoypadButton.new()
	ev2.button_index = button
	ev2.pressed = true
	InputMap.action_add_event(action, ev2)

func _capture_default_bindings() -> void:
	_default_bindings.clear()
	for action_v in REMAPPABLE_ACTIONS:
		var action := action_v as StringName
		var entries: Array = []
		if InputMap.has_action(action):
			for e in InputMap.action_get_events(action):
				var b := _event_binding(e)
				if not b.is_empty():
					entries.append(b)
		_default_bindings[action] = entries

func _event_binding(e: InputEvent) -> Dictionary:
	if e is InputEventKey:
		return {"kind": "key", "code": int(e.physical_keycode)}
	if e is InputEventJoypadButton:
		return {"kind": "joy", "code": int(e.button_index)}
	return {}

func _add_binding_event(action: StringName, kind: String, code: int) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	if kind == "key":
		var ev := InputEventKey.new()
		ev.physical_keycode = code
		InputMap.action_add_event(action, ev)
	elif kind == "joy":
		var ev2 := InputEventJoypadButton.new()
		ev2.button_index = code
		ev2.pressed = true
		InputMap.action_add_event(action, ev2)

func _replace_binding(action: StringName, kind: String, code: int) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	for e in InputMap.action_get_events(action).duplicate():
		if e is InputEventKey or e is InputEventJoypadButton:
			InputMap.action_erase_event(action, e)
	_add_binding_event(action, kind, code)

## Applies a captured event to an action, clearing the same binding from
## any other remappable action. Returns the conflicting action ("" if none).
func set_binding(action: StringName, event: InputEvent) -> String:
	var binding := _event_binding(event)
	if binding.is_empty():
		return ""
	var kind := str(binding["kind"])
	var code := int(binding["code"])
	var conflict := ""
	for other_v in REMAPPABLE_ACTIONS:
		var other := other_v as StringName
		if other == action or not InputMap.has_action(other):
			continue
		for e in InputMap.action_get_events(other):
			var b := _event_binding(e)
			if not b.is_empty() and str(b["kind"]) == kind and int(b["code"]) == code:
				InputMap.action_erase_event(other, e)
				conflict = str(other)
	_replace_binding(action, kind, code)
	_save_cfg_value("input", str(action), "%s:%d" % [kind, code])
	return conflict

func reset_input_bindings() -> void:
	for action_v in REMAPPABLE_ACTIONS:
		var action := action_v as StringName
		if not InputMap.has_action(action):
			continue
		for e in InputMap.action_get_events(action).duplicate():
			if e is InputEventKey or e is InputEventJoypadButton:
				InputMap.action_erase_event(action, e)
		for entry_v in _default_bindings.get(action, []):
			var entry: Dictionary = entry_v
			_add_binding_event(action, str(entry.get("kind", "")), int(entry.get("code", 0)))
	var cfg := _load_cfg()
	cfg.erase_section("input")
	cfg.save(SETTINGS_PATH)

func get_binding_text(action: StringName) -> String:
	if not InputMap.has_action(action):
		return "—"
	for e in InputMap.action_get_events(action):
		if e is InputEventKey:
			return OS.get_keycode_string(int(e.physical_keycode))
	for e2 in InputMap.action_get_events(action):
		if e2 is InputEventJoypadButton:
			return "Pad Button %d" % int(e2.button_index)
	return "—"

func _apply_saved_bindings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) != OK or not cfg.has_section("input"):
		return
	for action_v in REMAPPABLE_ACTIONS:
		var action := action_v as StringName
		var raw := str(cfg.get_value("input", str(action), ""))
		var parts := raw.split(":")
		if parts.size() != 2:
			continue
		var kind := parts[0]
		var code := parts[1].to_int()
		if (kind != "key" and kind != "joy") or code <= 0:
			continue
		for other_v in REMAPPABLE_ACTIONS:
			var other := other_v as StringName
			if other == action or not InputMap.has_action(other):
				continue
			for e in InputMap.action_get_events(other):
				var b := _event_binding(e)
				if not b.is_empty() and str(b["kind"]) == kind and int(b["code"]) == code:
					InputMap.action_erase_event(other, e)
		_replace_binding(action, kind, code)

## ---------------------------------------------------------- accessibility
func is_autosave_enabled() -> bool:
	return _cfg_bool("accessibility", "autosave", true)

func apply_accessibility_settings() -> void:
	var dz := _cfg_float("accessibility", "joy_deadzone", 0.5)
	for a in [&"move_left", &"move_right", &"move_up", &"move_down", &"ui_left", &"ui_right", &"ui_up", &"ui_down"]:
		if InputMap.has_action(a):
			InputMap.action_set_deadzone(a, dz)
	var scale := _cfg_float("accessibility", "text_scale", 1.0)
	if is_equal_approx(scale, 1.0):
		get_tree().root.theme = null
		return
	var base := load("res://resources/themes/GameTheme.tres") as Theme
	if base == null:
		return
	var scaled := base.duplicate() as Theme
	for type_name in ["Label", "Button", "RichTextLabel", "LineEdit", "CheckBox"]:
		if base.has_font_size("font_size", type_name):
			var base_size := base.get_font_size("font_size", type_name)
			scaled.set_font_size("font_size", type_name, maxi(8, int(round(float(base_size) * scale))))
	get_tree().root.theme = scaled

func _load_cfg() -> ConfigFile:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	return cfg

func _cfg_float(section: String, key: String, def: float) -> float:
	var v = _load_cfg().get_value(section, key, def)
	return float(v) if (v is float or v is int) else def

func _cfg_bool(section: String, key: String, def: bool) -> bool:
	var v = _load_cfg().get_value(section, key, def)
	return bool(v) if v is bool else def

func _save_cfg_value(section: String, key: String, value) -> bool:
	var cfg := _load_cfg()
	cfg.set_value(section, key, value)
	return cfg.save(SETTINGS_PATH) == OK

func is_multiplayer_session_active() -> bool:
	var peer := multiplayer.multiplayer_peer
	if peer == null or peer is OfflineMultiplayerPeer:
		return false
	return peer.get_connection_status() != MultiplayerPeer.CONNECTION_DISCONNECTED

func start_host() -> Error:
	if is_multiplayer_session_active():
		return ERR_ALREADY_EXISTS
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(MULTIPLAYER_PORT, MAX_PLAYERS)
	if err != OK:
		peer.close()
		return err
	multiplayer.multiplayer_peer = peer
	current_mode = GameMode.COOP_HOST
	session_token = randi()
	while session_token == 0:
		session_token = randi()
	session_ready = false
	return OK

func start_client(address: String) -> Error:
	if is_multiplayer_session_active():
		return ERR_ALREADY_EXISTS
	var trimmed := address.strip_edges()
	if trimmed.is_empty():
		return ERR_INVALID_PARAMETER
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(trimmed, MULTIPLAYER_PORT)
	if err != OK:
		peer.close()
		return err
	multiplayer.multiplayer_peer = peer
	current_mode = GameMode.COOP_CLIENT
	session_token = 0
	session_ready = false
	return OK

func disconnect_network() -> void:
	_reset_peer_to_offline()

func get_local_player() -> Node:
	if not is_inside_tree():
		return null
	return get_tree().get_first_node_in_group(LOCAL_PLAYER_GROUP)

func _reset_peer_to_offline() -> void:
	# Safety: never leave SceneTree polling disabled (client join
	# pauses it during the menu->Farm transition; see MainMenu).
	if is_inside_tree() and get_tree() != null:
		get_tree().multiplayer_poll = true
	if multiplayer.multiplayer_peer != null:
		multiplayer.multiplayer_peer.close()
		multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	current_mode = GameMode.SINGLE_PLAYER
	pending_load = false
	pending_save_path = ""
	session_token = 0
	session_ready = false

func is_gameplay_ready() -> bool:
	return current_mode != GameMode.COOP_CLIENT or session_ready

func _on_peer_connected(peer_id: int) -> void:
	_emit_bus_signal("player_connected", peer_id)

func _on_peer_disconnected(peer_id: int) -> void:
	_emit_bus_signal("player_disconnected", peer_id)

func _emit_bus_signal(signal_name: StringName, peer_id: int) -> void:
	if not is_inside_tree():
		return
	var signal_bus := get_tree().root.get_node_or_null("SignalBus")
	if signal_bus != null and signal_bus.has_signal(signal_name):
		signal_bus.emit_signal(signal_name, peer_id)

func _on_connected_to_server() -> void:
	connection_succeeded.emit()

func _on_connection_failed() -> void:
	_reset_peer_to_offline()
	connection_failed.emit()

func _on_server_disconnected() -> void:
	_reset_peer_to_offline()
	menu_feedback_message = "Connection to host lost"
	server_disconnected.emit()
