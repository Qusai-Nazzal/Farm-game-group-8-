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

## One-shot feedback for MainMenu after a forced return (e.g. the host
## disappeared). Consumed and cleared by MainMenu._ready.
var menu_feedback_message: String = ""

func _ready() -> void:
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)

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
	if multiplayer.multiplayer_peer != null:
		multiplayer.multiplayer_peer.close()
		multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	current_mode = GameMode.SINGLE_PLAYER
	pending_load = false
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
