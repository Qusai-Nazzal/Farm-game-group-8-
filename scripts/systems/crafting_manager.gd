class_name CraftingManager
extends Node
## Scene-owned crafting service (Phase 9.3), following the established
## patterns: FarmingManager owns authoritative transactions with
## snapshot rollback; DayCycleManager owns sender resolution. Crafting
## reuses FarmingManager's result enum and its inventory-snapshot RPC
## for client confirmation — clients send only a recipe ID, never
## quantities, and the host revalidates everything.

signal craft_completed(recipe_id: StringName)

@export var database: ItemDatabase
@export var recipes: Array[RecipeDefinition] = []
@export var farming_manager_path: NodePath = NodePath("../FarmingManager")
@export var workbench_path: NodePath = NodePath("../Workbench")
@export var crafting_menu_path: NodePath = NodePath("../../CraftingMenu")

var _recipes_by_id: Dictionary = {}
var _farming_manager: FarmingManager

func _ready() -> void:
	var db := _resolve_database()
	var accepted := register_recipes(recipes, db)
	print("CRAFTING registered ", accepted, "/", recipes.size(), " recipes")
	var bench := get_node_or_null(workbench_path)
	if bench != null and bench.has_signal("craft_requested") and not bench.is_connected("craft_requested", _on_workbench_craft_requested):
		bench.connect("craft_requested", _on_workbench_craft_requested)

## Registers valid recipes (invalid or duplicate IDs are rejected with
## an error and skipped). Returns the number accepted.
func register_recipes(new_recipes: Array, db: ItemDatabase) -> int:
	_recipes_by_id.clear()
	var accepted := 0
	for recipe_v in new_recipes:
		var recipe := recipe_v as RecipeDefinition
		if recipe == null or not recipe.is_valid(db):
			push_error("CraftingManager: invalid recipe skipped: %s" % (str(recipe.recipe_id) if recipe != null else "<null>"))
			continue
		if _recipes_by_id.has(recipe.recipe_id):
			push_error("CraftingManager: duplicate recipe id skipped: %s" % str(recipe.recipe_id))
			continue
		_recipes_by_id[recipe.recipe_id] = recipe
		accepted += 1
	return accepted

func get_recipes() -> Array:
	var out: Array = _recipes_by_id.values()
	out.sort_custom(func(a: RecipeDefinition, b: RecipeDefinition) -> bool: return str(a.recipe_id) < str(b.recipe_id))
	return out

func get_recipe(recipe_id: StringName) -> RecipeDefinition:
	return _recipes_by_id.get(recipe_id) as RecipeDefinition

func can_craft(inventory: PlayerInventory, recipe: RecipeDefinition) -> bool:
	if inventory == null or recipe == null:
		return false
	for ingredient in recipe.get_ingredients():
		if not inventory.has_item(StringName(ingredient["item_id"]), int(ingredient["quantity"])):
			return false
	return true

## Atomic craft transaction (shared SP/host path): verify all
## ingredients, snapshot, remove ingredients, add output; any failure
## rolls the whole inventory back to the pre-craft snapshot.
func craft_item(inventory: PlayerInventory, recipe_id: StringName) -> int:
	if inventory == null or _is_client_replica():
		return FarmingManager.Result.INVALID_ACTOR
	var recipe := get_recipe(recipe_id)
	if recipe == null:
		return FarmingManager.Result.INVALID_ITEM
	for ingredient in recipe.get_ingredients():
		if not inventory.has_item(StringName(ingredient["item_id"]), int(ingredient["quantity"])):
			return FarmingManager.Result.MISSING_ITEM
	var snapshot := inventory.get_snapshot()
	for ingredient in recipe.get_ingredients():
		if not inventory.remove_item(StringName(ingredient["item_id"]), int(ingredient["quantity"])):
			inventory.load_snapshot(snapshot)
			return FarmingManager.Result.MISSING_ITEM
	var added := inventory.add_item(recipe.output_item_id, recipe.output_quantity)
	if added != recipe.output_quantity:
		inventory.load_snapshot(snapshot)
		return FarmingManager.Result.INVENTORY_FULL
	craft_completed.emit(recipe_id)
	return FarmingManager.Result.OK

@rpc("any_peer", "call_remote")
func request_craft(recipe_id: StringName) -> void:
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	if not _sender_is_spawned_player(sender):
		return
	var actor := _resolve_sender_player(sender)
	if actor == null:
		return
	var inventory := actor.get_node_or_null("PlayerInventory") as PlayerInventory
	if inventory == null:
		return
	var result := craft_item(inventory, recipe_id)
	var manager := _resolve_farming_manager()
	if manager == null:
		return
	if result == FarmingManager.Result.OK:
		manager.rpc_id(sender, "_receive_inventory_snapshot", inventory.get_snapshot())
		manager.rpc_id(sender, "_receive_action_completed", &"craft", FarmingManager.INVALID_CELL)
	else:
		manager.rpc_id(sender, "_receive_action_failed", &"craft", FarmingManager.INVALID_CELL, result)

func _on_workbench_craft_requested() -> void:
	var panel := get_node_or_null(crafting_menu_path)
	if panel != null and panel.has_method("open_panel"):
		panel.call("open_panel")

func _resolve_database() -> ItemDatabase:
	if database != null:
		return database
	# String-based autoload lookup (codebase convention): keeps this
	# script compilable in --script test mode where autoload globals
	# are not registered.
	var game_manager := get_tree().root.get_node_or_null("GameManager") if is_inside_tree() else null
	var local_player: Node = game_manager.call("get_local_player") if game_manager != null and game_manager.has_method("get_local_player") else null
	if local_player != null:
		var inv := local_player.get_node_or_null("PlayerInventory") as PlayerInventory
		if inv != null:
			return inv.database
	return null

func _resolve_farming_manager() -> FarmingManager:
	if _farming_manager == null and is_inside_tree():
		_farming_manager = get_node_or_null(farming_manager_path) as FarmingManager
	return _farming_manager

func _sender_is_spawned_player(sender: int) -> bool:
	return _resolve_sender_player(sender) != null

func _resolve_sender_player(sender: int) -> Node:
	if sender <= 0 or not is_inside_tree():
		return null
	var farm := get_parent()
	if farm == null:
		return null
	for child in farm.get_children():
		if child is Player and child.get_multiplayer_authority() == sender:
			return child
	return null

func _is_client_replica() -> bool:
	return _game_mode() == 2

func _game_mode() -> int:
	if not is_inside_tree():
		return 0
	var game_manager := get_tree().root.get_node_or_null("GameManager")
	if game_manager == null:
		return 0
	return int(game_manager.get("current_mode"))
