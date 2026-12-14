class_name ObjectiveManager
extends Node
## Data-driven objectives (F3 generalization of the original single
## harvest objective). Progress is driven only by successful
## authoritative gameplay events (host-computed harvests, sales, and
## crafts); clients mirror host snapshots and never advance locally.
## Snapshots accept both the new multi-objective shape and the legacy
## single-objective shape, so pre-F3 saves load unchanged.

signal objective_progress_changed(objective_id: StringName, current: int, target: int)
signal objective_completed(objective_id: StringName, reward_money: int)

## Legacy single-objective fallback (pre-F3 scenes).
@export var definition: ObjectiveDefinition
## Active objective list; when empty, falls back to `definition`.
@export var definitions: Array[ObjectiveDefinition] = []
@export var farming_manager_path: NodePath = NodePath("../FarmingManager")
@export var crafting_manager_path: NodePath = NodePath("../CraftingManager")

var _states: Dictionary = {}
var _farming_manager: FarmingManager
var _crafting_manager: Node

func _ready() -> void:
	_ensure_states()
	_connect_signals()

func _active_definitions() -> Array:
	if not definitions.is_empty():
		return definitions
	if definition != null:
		return [definition]
	return []

func _ensure_states() -> void:
	for def_v in _active_definitions():
		var def := def_v as ObjectiveDefinition
		if def == null or def.objective_id == &"":
			continue
		var key := str(def.objective_id)
		if not _states.has(key):
			_states[key] = {"progress": 0, "completed": false, "reward_claimed": false}

func _state_for(def: ObjectiveDefinition) -> Dictionary:
	_ensure_states()
	return _states[str(def.objective_id)]

func _definition_by_id(objective_id: String) -> ObjectiveDefinition:
	for def_v in _active_definitions():
		var def := def_v as ObjectiveDefinition
		if def != null and str(def.objective_id) == objective_id:
			return def
	return null

func _active_definition() -> ObjectiveDefinition:
	_ensure_states()
	for def_v in _active_definitions():
		var def := def_v as ObjectiveDefinition
		if def != null and not bool(_states[str(def.objective_id)]["completed"]):
			return def
	return null

func _last_completed_definition() -> ObjectiveDefinition:
	_ensure_states()
	var last: ObjectiveDefinition = null
	for def_v in _active_definitions():
		var def := def_v as ObjectiveDefinition
		if def != null and bool(_states[str(def.objective_id)]["completed"]):
			last = def
	return last

func get_definitions() -> Array:
	return _active_definitions()

func get_objective_state(objective_id: StringName) -> Dictionary:
	var def := _definition_by_id(str(objective_id))
	if def == null:
		return {}
	var st := _state_for(def)
	return {
		"definition": def,
		"progress": int(st["progress"]),
		"completed": bool(st["completed"]),
		"reward_claimed": bool(st["reward_claimed"]),
	}

# --- Legacy single-objective API (HUD compat): delegates to the active
# objective (first incomplete, else last completed).

func get_progress() -> int:
	var def := _active_definition() if _active_definition() != null else _last_completed_definition()
	if def == null:
		return 0
	return int(_state_for(def)["progress"])

func get_target_count() -> int:
	var def := _active_definition() if _active_definition() != null else _last_completed_definition()
	return def.target_count if def != null else 0

func get_reward_money() -> int:
	var done := _last_completed_definition()
	var active := _active_definition()
	if active == null and done != null:
		return done.reward_money
	if active != null:
		return active.reward_money
	return definition.reward_money if definition != null else 0

func get_objective_id() -> StringName:
	var def := _active_definition() if _active_definition() != null else _last_completed_definition()
	return def.objective_id if def != null else &""

func is_completed() -> bool:
	_ensure_states()
	var defs := _active_definitions()
	if defs.is_empty():
		return false
	for def_v in defs:
		var def := def_v as ObjectiveDefinition
		if def == null or not bool(_states[str(def.objective_id)]["completed"]):
			return false
	return true

func is_reward_claimed() -> bool:
	var def := _active_definition() if _active_definition() != null else _last_completed_definition()
	if def == null:
		return false
	return bool(_state_for(def)["reward_claimed"])

func get_progress_text() -> String:
	var def := _active_definition()
	if def == null:
		def = _last_completed_definition()
	if def == null:
		return "No objective"
	return "%s: %d / %d" % [def.display_name, int(_state_for(def)["progress"]), def.target_count]

func get_snapshot() -> Dictionary:
	_ensure_states()
	var entries: Array = []
	for def_v in _active_definitions():
		var def := def_v as ObjectiveDefinition
		if def == null:
			continue
		var st: Dictionary = _states[str(def.objective_id)]
		entries.append({
			"objective_id": str(def.objective_id),
			"progress": int(st["progress"]),
			"completed": bool(st["completed"]),
			"reward_claimed": bool(st["reward_claimed"]),
		})
	return {"objectives": entries}

func validate_snapshot(snapshot) -> bool:
	if not (snapshot is Dictionary):
		return false
	_ensure_states()
	if snapshot.has("objectives"):
		var arr = snapshot.get("objectives")
		if not (arr is Array):
			return false
		var seen: Dictionary = {}
		for entry_v in arr:
			if not _validate_entry(entry_v, seen):
				return false
		return true
	# Legacy single-objective shape (pre-F3 saves).
	if not snapshot.has("objective_id"):
		return false
	var def := _definition_by_id(str(snapshot.get("objective_id", "")))
	if def == null or not def.is_valid():
		return false
	return _validate_state_values(snapshot, def)

func _validate_entry(entry_v, seen: Dictionary) -> bool:
	if not (entry_v is Dictionary):
		return false
	var entry: Dictionary = entry_v
	var oid := str(entry.get("objective_id", ""))
	if oid == "" or seen.has(oid):
		return false
	seen[oid] = true
	var def := _definition_by_id(oid)
	if def == null or not def.is_valid():
		return false
	return _validate_state_values(entry, def)

func _validate_state_values(entry: Dictionary, def: ObjectiveDefinition) -> bool:
	if not entry.has("progress") or not entry.has("completed") or not entry.has("reward_claimed"):
		return false
	var progress := _integral_value(entry.get("progress"))
	if entry.has("reward_money") and _integral_value(entry.get("reward_money")) != def.reward_money:
		return false
	var completed = entry.get("completed")
	var reward_claimed = entry.get("reward_claimed")
	if progress < 0 or progress > def.target_count:
		return false
	if not (completed is bool) or not (reward_claimed is bool):
		return false
	if reward_claimed and not completed:
		return false
	if completed and progress != def.target_count:
		return false
	if progress >= def.target_count and not completed:
		return false
	return true

func load_snapshot(snapshot) -> bool:
	if not validate_snapshot(snapshot):
		return false
	_ensure_states()
	if snapshot.has("objectives"):
		for entry_v in snapshot.get("objectives"):
			var entry: Dictionary = entry_v
			var def := _definition_by_id(str(entry.get("objective_id", "")))
			if def != null:
				_states[str(def.objective_id)] = {
					"progress": _integral_value(entry.get("progress")),
					"completed": bool(entry.get("completed")),
					"reward_claimed": bool(entry.get("reward_claimed")),
				}
	else:
		var legacy_def := _definition_by_id(str(snapshot.get("objective_id", "")))
		if legacy_def != null:
			_states[str(legacy_def.objective_id)] = {
				"progress": _integral_value(snapshot.get("progress")),
				"completed": bool(snapshot.get("completed")),
				"reward_claimed": bool(snapshot.get("reward_claimed")),
			}
	var active := _active_definition()
	if active != null:
		objective_progress_changed.emit(active.objective_id, int(_state_for(active)["progress"]), active.target_count)
	return true

func _integral_value(value) -> int:
	if value is int:
		return value
	if value is float and is_finite(value) and value == floor(value):
		return int(value)
	return -1

func _add_progress(def: ObjectiveDefinition, amount: int) -> void:
	if amount <= 0 or def == null or not def.is_valid():
		return
	var st := _state_for(def)
	if bool(st["reward_claimed"]):
		return
	st["progress"] = mini(int(st["progress"]) + amount, def.target_count)
	objective_progress_changed.emit(def.objective_id, int(st["progress"]), def.target_count)
	if int(st["progress"]) >= def.target_count and not bool(st["completed"]):
		st["completed"] = true
		_attempt_reward_grant(def, st)
	_broadcast_objective_state()

func _on_crop_harvested(_cell: Vector2i, crop_id: StringName, _yield_item_id: StringName, _quantity: int) -> void:
	if _is_client_replica():
		return
	_ensure_states()
	for def_v in _active_definitions():
		var def := def_v as ObjectiveDefinition
		if def != null and def.action == &"harvest" and def.is_valid() and def.matches_crop(crop_id):
			_add_progress(def, 1)

func _on_item_sold(item_id: StringName, quantity: int, total_price: int) -> void:
	if _is_client_replica():
		return
	_ensure_states()
	for def_v in _active_definitions():
		var def := def_v as ObjectiveDefinition
		if def == null or not def.is_valid():
			continue
		if def.action == &"sell" and def.matches_item(item_id):
			_add_progress(def, quantity)
		elif def.action == &"earn":
			_add_progress(def, total_price)

func _on_craft_completed(recipe_id: StringName) -> void:
	if _is_client_replica():
		return
	var cm := _resolve_crafting_manager()
	if cm == null:
		return
	var recipe: RecipeDefinition = cm.call("get_recipe", recipe_id) as RecipeDefinition
	if recipe == null:
		return
	_ensure_states()
	for def_v in _active_definitions():
		var def := def_v as ObjectiveDefinition
		if def != null and def.action == &"craft" and def.is_valid() and def.matches_item(recipe.output_item_id):
			_add_progress(def, recipe.output_quantity)

func _on_egg_collected(chicken_id: StringName, egg_id: StringName, quantity: int) -> void:
	if _is_client_replica():
		return
	_ensure_states()
	for def_v in _active_definitions():
		var def := def_v as ObjectiveDefinition
		if def != null and def.action == &"collect" and def.is_valid() and def.matches_item(egg_id):
			_add_progress(def, maxi(1, quantity))

@rpc("authority", "call_remote")
func _receive_objective_snapshot(snapshot: Dictionary) -> void:
	if multiplayer.is_server():
		return
	load_snapshot(snapshot)

func _broadcast_objective_state() -> void:
	if _is_coop_host():
		rpc("_receive_objective_snapshot", get_snapshot())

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

func _attempt_reward_grant(def: ObjectiveDefinition, st: Dictionary) -> void:
	if bool(st["reward_claimed"]) or def == null:
		return
	st["reward_claimed"] = true
	var manager := _get_farming_manager()
	var granted := false
	if manager != null:
		granted = manager.earn_money(def.reward_money)
	if granted:
		objective_completed.emit(def.objective_id, def.reward_money)
	else:
		st["reward_claimed"] = false

func _connect_signals() -> void:
	var manager := _get_farming_manager()
	if manager != null:
		if manager.has_signal("crop_harvested") and not manager.is_connected("crop_harvested", _on_crop_harvested):
			manager.connect("crop_harvested", _on_crop_harvested)
		if manager.has_signal("item_sold") and not manager.is_connected("item_sold", _on_item_sold):
			manager.connect("item_sold", _on_item_sold)
	var cm := _resolve_crafting_manager()
	if cm != null and cm.has_signal("craft_completed") and not cm.is_connected("craft_completed", _on_craft_completed):
		cm.connect("craft_completed", _on_craft_completed)
	_resolve_animal_manager()

func _get_farming_manager() -> FarmingManager:
	if _farming_manager == null and is_inside_tree():
		_farming_manager = get_node_or_null(farming_manager_path) as FarmingManager
		if _farming_manager != null:
			_connect_signals()
	return _farming_manager

func _resolve_animal_manager() -> Node:
	var animals := get_node_or_null("../AnimalManager")
	if animals != null and animals.has_signal("egg_collected") and not animals.is_connected("egg_collected", _on_egg_collected):
		animals.connect("egg_collected", _on_egg_collected)
	return animals

func _resolve_crafting_manager() -> Node:
	if _crafting_manager != null:
		return _crafting_manager
	if is_inside_tree():
		_crafting_manager = get_node_or_null(crafting_manager_path)
		if _crafting_manager != null and _crafting_manager.has_signal("craft_completed") and not _crafting_manager.is_connected("craft_completed", _on_craft_completed):
			_crafting_manager.connect("craft_completed", _on_craft_completed)
	return _crafting_manager
