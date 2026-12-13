extends Node
## Slice 7.10 audio director: owns buses (created at runtime), music
## crossfade between menu/gameplay tracks, and SFX playback for existing
## gameplay signals. One instance persists under the root viewport across
## scene changes (reparented on first load, NOT an autoload); scene-local
## instances created by later scenes hand over to it and free themselves.
## All triggers come from existing signals — no new gameplay RPCs. Action
## sounds are actor-local because action_completed is actor-local by
## design; observer peers therefore don't hear other players' tool sounds
## (documented limitation, intentionally not replicated for audio).

const SETTINGS_PATH := "user://settings.cfg"
const SECTION_AUDIO := "audio"
const BUS_NAMES: Array[String] = ["Music", "SFX", "UI"]
const DEFAULT_VOLUMES := {"Master": 1.0, "Music": 0.65, "SFX": 0.9, "UI": 0.85}
const MUSIC_FILES := {"menu": "res://assets/audio/music/menu.wav", "gameplay": "res://assets/audio/music/gameplay.wav"}
const SFX_FILES := {
	"till": "res://assets/audio/sfx/till.wav",
	"plant": "res://assets/audio/sfx/plant.wav",
	"water": "res://assets/audio/sfx/water.wav",
	"harvest": "res://assets/audio/sfx/harvest.wav",
	"coin": "res://assets/audio/sfx/coin.wav",
	"click": "res://assets/audio/sfx/click.wav",
	"hover": "res://assets/audio/sfx/hover.wav",
	"confirm": "res://assets/audio/sfx/confirm.wav",
	"panel_open": "res://assets/audio/sfx/panel_open.wav",
	"panel_close": "res://assets/audio/sfx/panel_close.wav",
	"objective": "res://assets/audio/sfx/objective.wav",
	"blip": "res://assets/audio/sfx/blip.wav",
	"send": "res://assets/audio/sfx/send.wav",
	"day_chime": "res://assets/audio/sfx/day_chime.wav",
	"error": "res://assets/audio/sfx/error.wav",
	"cluck": "res://assets/audio/sfx/cluck.wav",
	"egg_pop": "res://assets/audio/sfx/egg_pop.wav",
	"thunder": "res://assets/audio/sfx/thunder.wav",
}

var _volumes: Dictionary = {}
var _muted: bool = false
var _streams: Dictionary = {}
var _music_players: Array[AudioStreamPlayer] = []
var _active_idx: int = 0
var _current_track: String = ""
var _crossfade: Tween
var _bindings: Array = []
var _last_sfx: String = ""
var _last_chime_day: int = -1
var _last_hover_msec: int = 0
var _sfx_players: Array = []
var _handed_over: bool = false

func _ready() -> void:
	add_to_group("audio_director", true)
	var existing: Node = null
	for member in get_tree().get_nodes_in_group("audio_director"):
		if member != self:
			existing = member
			break
	if existing != null:
		# A persistent director from an earlier scene owns audio now.
		_handed_over = true
		existing.call("bind_to_current_scene")
		existing.call("set_track", _initial_track_name())
		queue_free()
		return
	_ensure_buses()
	_load_volumes()
	_apply_volumes()
	_load_streams()
	for i in 2:
		var p := AudioStreamPlayer.new()
		p.bus = "Music"
		add_child(p)
		_music_players.append(p)
	bind_to_current_scene()
	set_track(_initial_track_name(), true)
	call_deferred("_persist_to_root")

func _initial_track_name() -> String:
	# Decide from the scene this instance was instanced into (robust when
	# scenes are loaded as children, e.g. in test harnesses).
	var ancestor: Node = self
	while ancestor != null:
		var path := ancestor.scene_file_path
		if path.ends_with("MainMenu.tscn"):
			return "menu"
		if path.ends_with("/Main.tscn"):
			return "gameplay"
		ancestor = ancestor.get_parent()
	var scene := get_tree().current_scene
	if scene != null and scene.name == &"MainMenu":
		return "menu"
	return "gameplay"

func _persist_to_root() -> void:
	var root_viewport := get_tree().root
	if get_parent() == root_viewport:
		return
	var parent := get_parent()
	if parent != null:
		parent.remove_child(self)
	root_viewport.add_child(self)

# ------------------------------------------------------------------ buses
func _ensure_buses() -> void:
	for bus_name in BUS_NAMES:
		if AudioServer.get_bus_index(bus_name) == -1:
			var idx := AudioServer.bus_count
			AudioServer.add_bus(idx)
			AudioServer.set_bus_name(idx, bus_name)
			AudioServer.set_bus_send(idx, "Master")

func _load_volumes() -> void:
	_volumes = DEFAULT_VOLUMES.duplicate()
	_muted = false
	var config := ConfigFile.new()
	if config.load(SETTINGS_PATH) != OK:
		return
	for bus_name in ["Master", "Music", "SFX", "UI"]:
		var key: String = String(bus_name).to_lower()
		var value = config.get_value(SECTION_AUDIO, key, _volumes.get(bus_name, 1.0))
		if value is float or value is int:
			_volumes[bus_name] = clampf(float(value), 0.0, 1.0)
	var muted_value = config.get_value(SECTION_AUDIO, "muted", false)
	_muted = muted_value is bool and muted_value

func _apply_volumes() -> void:
	for bus_name in _volumes.keys():
		var idx := AudioServer.get_bus_index(bus_name)
		if idx >= 0:
			AudioServer.set_bus_volume_db(idx, _linear_to_db(float(_volumes[bus_name])))
	AudioServer.set_bus_mute(0, _muted)

func _linear_to_db(v: float) -> float:
	return -60.0 if v <= 0.001 else linear_to_db(maxf(v, 0.001))

func get_bus_linear(bus_name: String) -> float:
	return float(_volumes.get(bus_name, 1.0))

func set_bus_linear(bus_name: String, value: float, persist: bool = true) -> void:
	var clamped := clampf(value, 0.0, 1.0)
	_volumes[bus_name] = clamped
	var idx := AudioServer.get_bus_index(bus_name)
	if idx >= 0:
		AudioServer.set_bus_volume_db(idx, _linear_to_db(clamped))
	if persist:
		save_volumes()

func is_muted() -> bool:
	return _muted

func set_muted(muted: bool) -> void:
	_muted = muted
	AudioServer.set_bus_mute(0, muted)
	save_volumes()

func save_volumes() -> void:
	var config := ConfigFile.new()
	config.load(SETTINGS_PATH)
	for bus_name in _volumes.keys():
		config.set_value(SECTION_AUDIO, String(bus_name).to_lower(), float(_volumes[bus_name]))
	config.set_value(SECTION_AUDIO, "muted", _muted)
	config.save(SETTINGS_PATH)

# ------------------------------------------------------------------ music
func _load_streams() -> void:
	for track_name in MUSIC_FILES.keys():
		var stream := load(MUSIC_FILES[track_name]) as AudioStreamWAV
		if stream != null:
			stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
			stream.loop_begin = 0
			stream.loop_end = int(stream.get_length() * float(stream.mix_rate))
			_streams[track_name] = stream
	for sfx_name in SFX_FILES.keys():
		var sfx := load(SFX_FILES[sfx_name]) as AudioStreamWAV
		if sfx != null:
			_streams[sfx_name] = sfx

func current_track() -> String:
	return _current_track

func is_music_playing() -> bool:
	return not _music_players.is_empty() and _music_players[_active_idx].playing

func set_track(track_name: String, immediate: bool = false) -> void:
	if _music_players.size() < 2:
		return
	var next_player: AudioStreamPlayer = _music_players[1 - _active_idx]
	var current_player: AudioStreamPlayer = _music_players[_active_idx]
	if track_name == _current_track and current_player.playing:
		return
	var stream: AudioStreamWAV = _streams.get(track_name, null)
	if stream == null:
		return
	if _crossfade != null and _crossfade.is_valid():
		_crossfade.kill()
	next_player.stream = stream
	next_player.volume_db = -40.0
	next_player.play()
	_active_idx = 1 - _active_idx
	_current_track = track_name
	var fade_in_dur := 0.8 if immediate else 1.1
	_crossfade = create_tween()
	_crossfade.set_parallel(true)
	_crossfade.tween_property(next_player, "volume_db", 0.0, fade_in_dur)
	if current_player.playing and current_player != next_player:
		_crossfade.tween_property(current_player, "volume_db", -40.0, 0.9)
		_crossfade.set_parallel(false)
		_crossfade.tween_callback(func() -> void:
			current_player.stop()
			current_player.volume_db = 0.0)

# -------------------------------------------------------------------- sfx
func play_sfx(sfx_name: String) -> void:
	var stream: AudioStreamWAV = _streams.get(sfx_name, null)
	if stream == null:
		return
	if _sfx_players.size() >= 12:
		return
	_last_sfx = sfx_name
	var player := AudioStreamPlayer.new()
	player.stream = stream
	# Per-effect trim for the two hottest clips (measured peaks).
	match sfx_name:
		"till":
			player.volume_db = -3.0
		"objective":
			player.volume_db = -2.0
	player.bus = "UI" if sfx_name in ["click", "hover", "confirm", "panel_open", "panel_close", "blip", "send"] else "SFX"
	add_child(player)
	_sfx_players.append(player)
	player.finished.connect(func() -> void:
		_sfx_players.erase(player)
		player.queue_free())
	player.play()

func last_sfx() -> String:
	return _last_sfx

# ------------------------------------------------------------------ binds
func bind_to_current_scene() -> void:
	for binding in _bindings:
		# Keep these untyped: entries may reference objects freed with the
		# previous scene, and typed assignment of a freed ref errors out.
		var obj = binding[0]
		var sig: StringName = binding[1]
		var cb: Callable = binding[2]
		if is_instance_valid(obj) and obj.has_signal(sig) and obj.is_connected(sig, cb):
			obj.disconnect(sig, cb)
	_bindings.clear()
	var scene := get_tree().current_scene
	if scene == null:
		return
	var farm_mgr := scene.find_child("FarmingManager", true, false)
	if farm_mgr != null:
		_bind(farm_mgr, "action_completed", Callable(self, "_on_action_completed"))
		_bind(farm_mgr, "action_failed", Callable(self, "_on_action_failed"))
	var objective := scene.find_child("ObjectiveManager", true, false)
	if objective != null:
		_bind(objective, "objective_completed", Callable(self, "_on_objective_completed"))
	var crafting := scene.find_child("CraftingManager", true, false)
	if crafting != null:
		_bind(crafting, "craft_completed", Callable(self, "_on_craft_completed"))
	var day_cycle := scene.find_child("DayCycleManager", true, false)
	if day_cycle != null:
		_bind(day_cycle, "day_advanced", Callable(self, "_on_day_advanced"))
	var service := scene.find_child("OliverService", true, false)
	if service != null:
		_bind(service, "conversation_opened", Callable(self, "_on_conversation_opened"))
		_bind(service, "conversation_closed", Callable(self, "_on_conversation_closed"))
		_bind(service, "message_appended", Callable(self, "_on_message_appended"))
	var panel := scene.find_child("DialoguePanel", true, false)
	if panel != null:
		_bind(panel, "message_submitted", Callable(self, "_on_dialogue_submitted"))
	_bind_panel_signals(scene, "InventoryMenu", "inventory_opened", "inventory_closed")
	_bind_panel_signals(scene, "ShopMenu", "shop_opened", "shop_closed")
	_bind_panel_signals(scene, "DaySummary", "summary_opened", "summary_closed")
	_bind_panel_signals(scene, "PauseMenu", "pause_opened", "pause_closed")
	_bind_buttons(scene)

func _bind(obj: Object, sig: StringName, cb: Callable) -> void:
	if obj != null and obj.has_signal(sig) and not obj.is_connected(sig, cb):
		obj.connect(sig, cb)
		_bindings.append([obj, sig, cb])

func _bind_panel_signals(scene: Node, node_name: String, opened_sig: StringName, closed_sig: StringName) -> void:
	var panel := scene.find_child(node_name, true, false)
	if panel == null:
		return
	_bind(panel, opened_sig, Callable(self, "_on_panel_opened"))
	_bind(panel, closed_sig, Callable(self, "_on_panel_closed"))

func _bind_buttons(node: Node) -> void:
	if node is Button:
		var b := node as Button
		_bind(b, "pressed", Callable(self, "_on_any_button_pressed"))
		_bind(b, "mouse_entered", Callable(self, "_on_any_button_hover"))
	for child in node.get_children():
		_bind_buttons(child)

# --------------------------------------------------------------- handlers
func _on_action_completed(action: StringName, _cell: Vector2i) -> void:
	match action:
		FarmingManager.ACTION_TILL:
			play_sfx("till")
		FarmingManager.ACTION_PLANT:
			play_sfx("plant")
		FarmingManager.ACTION_WATER:
			play_sfx("water")
		FarmingManager.ACTION_HARVEST:
			play_sfx("harvest")
		&"buy", &"sell", &"upgrade":
			play_sfx("coin")
		&"craft":
			play_sfx("confirm")
		FarmingManager.ACTION_EAT:
			play_sfx("plant")
		FarmingManager.ACTION_FERTILIZE:
			play_sfx("plant")

func _on_action_failed(_action: StringName, _cell: Vector2i, _reason: int) -> void:
	play_sfx("error")

func _on_craft_completed(_recipe_id: StringName) -> void:
	play_sfx("confirm")


func _on_objective_completed(_objective_id: StringName, _reward_money: int) -> void:
	play_sfx("objective")

func _on_day_advanced(new_day: int) -> void:
	# Clients receive a day snapshot every game minute (load_snapshot
	# re-emits day_advanced); chime only on an actual day change.
	if new_day == _last_chime_day:
		return
	_last_chime_day = new_day
	play_sfx("day_chime")

func _on_conversation_opened(_peer_id: int) -> void:
	play_sfx("panel_open")

func _on_conversation_closed(_peer_id: int) -> void:
	play_sfx("panel_close")

func _on_message_appended(role: String, _text: String) -> void:
	if role == "oliver":
		play_sfx("blip")

func _on_dialogue_submitted(_text: String) -> void:
	play_sfx("send")

func _on_panel_opened() -> void:
	play_sfx("panel_open")

func _on_panel_closed() -> void:
	play_sfx("panel_close")

func _on_any_button_pressed() -> void:
	play_sfx("click")

func _on_any_button_hover() -> void:
	var now := Time.get_ticks_msec()
	if now - _last_hover_msec < 70:
		return
	_last_hover_msec = now
	play_sfx("hover")
