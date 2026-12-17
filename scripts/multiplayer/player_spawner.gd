extends MultiplayerSpawner
## Spawns one Player instance per peer under the Farm scene via the
## explicit spawn() API, so instances also replicate to clients that load
## the Farm scene after connecting. Offline and on the host, the local
## player (peer 1) is spawned here; remote players arrive replicated.
## The camera is retargeted to whichever player this peer actually owns.
## Movement replication is handled by each Player's MultiplayerSynchronizer.

const PLAYER_SCENE_PATH := "res://scenes/player/Player.tscn"
const MAIN_MENU_SCENE_PATH := "res://scenes/main/MainMenu.tscn"

var _player_scene: PackedScene

func _ready() -> void:
	_player_scene = load(PLAYER_SCENE_PATH) as PackedScene
	spawn_function = _spawn_custom
	if not spawned.is_connected(_on_spawned):
		spawned.connect(_on_spawned)
	if not GameManager.server_disconnected.is_connected(_on_server_disconnected):
		GameManager.server_disconnected.connect(_on_server_disconnected)
	if multiplayer.is_server():
		# Remote players are spawned from FarmingManager when their
		# loaded Farm scene requests the initial sync. Spawning here on
		# peer_connected is too early: a menu-join client is still
		# fading/loading, has no PlayerSpawner replica yet, and drops
		# the spawn replication (then fails initial-sync validation).
		multiplayer.peer_disconnected.connect(_on_peer_disconnected)
		# Farm is still setting up its children during _ready; spawning
		# must wait until scene setup has completed.
		call_deferred("_spawn_local_player")

func _spawn_custom(data: Variant) -> Node:
	var peer_id := int(data)
	var player := _player_scene.instantiate() as Node2D
	player.name = _player_name_for_peer(peer_id)
	player.set_multiplayer_authority(peer_id)
	player.global_position = _get_spawn_position(get_parent(), peer_id)
	return player

func _spawn_local_player() -> void:
	_spawn_player(multiplayer.get_unique_id())

func _on_peer_disconnected(peer_id: int) -> void:
	var spawn_parent := _get_spawn_parent()
	if spawn_parent == null:
		return
	var existing := spawn_parent.get_node_or_null(_player_name_for_peer(peer_id))
	if existing != null:
		spawn_parent.remove_child(existing)
		existing.queue_free()

func _on_spawned(node: Node) -> void:
	if node is Player and node.get_multiplayer_authority() == multiplayer.get_unique_id():
		var camera := get_parent().get_node_or_null("PlayerCamera") as PlayerCamera
		if camera != null:
			camera.set_target(node as Node2D)

func _on_server_disconnected() -> void:
	var result := get_tree().change_scene_to_file(MAIN_MENU_SCENE_PATH)
	if result != OK:
		push_error("PlayerSpawner failed to return to MainMenu: %s" % result)

func _spawn_player(peer_id: int) -> void:
	var spawn_parent := _get_spawn_parent()
	if spawn_parent == null:
		return
	if spawn_parent.get_node_or_null(_player_name_for_peer(peer_id)) != null:
		return
	spawn(peer_id)
	var spawned_node := spawn_parent.get_node_or_null(_player_name_for_peer(peer_id))
	if spawned_node != null:
		_on_spawned(spawned_node)

## Spawn the peer's player if it does not exist yet and return it.
## Called by the host's FarmingManager when the client's loaded Farm
## scene requests the initial sync (see request_initial_sync).
func ensure_player_spawned(peer_id: int) -> Node:
	if not multiplayer.is_server():
		return null
	_spawn_player(peer_id)
	var spawn_parent := _get_spawn_parent()
	if spawn_parent == null:
		return null
	return spawn_parent.get_node_or_null(_player_name_for_peer(peer_id))

func _get_spawn_parent() -> Node:
	if spawn_path.is_empty():
		return null
	return get_node_or_null(spawn_path)

func _player_name_for_peer(peer_id: int) -> String:
	return "Player" if peer_id == 1 else "Player_%d" % peer_id

func _get_spawn_position(spawn_parent: Node, peer_id: int) -> Vector2:
	var marker_name := "Player1Spawn" if peer_id == 1 else "Player2Spawn"
	var spawn_points := spawn_parent.get_node_or_null("SpawnPoints") if spawn_parent != null else null
	if spawn_points != null:
		var marker := spawn_points.get_node_or_null(marker_name) as Node2D
		if marker != null:
			return marker.global_position
	return Vector2(216, 264) if peer_id == 1 else Vector2(328, 264)
