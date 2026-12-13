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
	if not _sender_ready(sender):
		return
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
		var snap := inventory.get_snapshot()
		snap["energy"] = int(actor.get("energy")) if actor.get("energy") != null else Player.MAX_ENERGY
		manager.rpc_id(sender, "_receive_inventory_snapshot", snap)
		manager.rpc_id(sender, "_receive_action_completed", &"craft", FarmingManager.INVALID_CELL)
	else:
		manager.rpc_id(sender, "_receive_action_failed", &"craft", FarmingManager.INVALID_CELL, result)

## --- Tool upgrades (Phase 9.4) ---
## Tier lives on ItemDefinition (static data): the selected tool's tier
## drives area effects in FarmingManager. Upgrades exchange the selected
## tool for the next tier item for shared money, atomically.

const UPGRADE_COSTS := {1: 60, 2: 150}
const UPGRADE_NEXT := {
	&"hoe": &"copper_hoe",
	&"copper_hoe": &"steel_hoe",
	&"watering_can": &"copper_watering_can",
	&"copper_watering_can": &"steel_watering_can",
}

func _database_for(inventory: PlayerInventory) -> ItemDatabase:
	if database != null:
		return database
	if inventory != null:
		return inventory.database
	return null

## Offer for the SELECTED tool, or {} when the selection is not an
## upgradeable tool (or is already top tier).
func get_upgrade_offer(inventory: PlayerInventory) -> Dictionary:
	if inventory == null:
		return {}
	var base_id := inventory.get_selected_item_id()
	if not UPGRADE_NEXT.has(base_id):
		return {}
	var db := _database_for(inventory)
	if db == null:
		return {}
	var next_id: StringName = UPGRADE_NEXT[base_id]
	var next_def := db.get_item(next_id)
	if next_def == null or not UPGRADE_COSTS.has(next_def.tier):
		return {}
	return {
		"base_item_id": base_id,
		"next_item_id": next_id,
		"next_tier": next_def.tier,
		"cost": int(UPGRADE_COSTS[next_def.tier]),
	}

## Atomic upgrade: selected tool must match base_item_id (host copies
## are authoritative in MP), money must cover the cost; any failure
## restores both inventory and money snapshots exactly.
func upgrade_item(inventory: PlayerInventory, economy: EconomyManager, base_item_id: StringName) -> int:
	if inventory == null or economy == null or _is_client_replica():
		return FarmingManager.Result.INVALID_ACTOR
	if inventory.get_selected_item_id() != base_item_id:
		return FarmingManager.Result.WRONG_TOOL
	if not inventory.has_item(base_item_id, 1):
		return FarmingManager.Result.MISSING_ITEM
	var offer := get_upgrade_offer(inventory)
	if offer.is_empty() or StringName(offer["base_item_id"]) != base_item_id:
		return FarmingManager.Result.INVALID_ITEM
	var cost: int = int(offer["cost"])
	if not economy.can_afford(cost):
		return FarmingManager.Result.INSUFFICIENT_FUNDS
	var inv_snapshot := inventory.get_snapshot()
	var econ_snapshot := economy.get_snapshot()
	if not inventory.remove_item(base_item_id, 1):
		return FarmingManager.Result.MISSING_ITEM
	if inventory.add_item(StringName(offer["next_item_id"]), 1) != 1:
		inventory.load_snapshot(inv_snapshot)
		return FarmingManager.Result.INVENTORY_FULL
	if not economy.spend_money(cost):
		inventory.load_snapshot(inv_snapshot)
		economy.load_snapshot(econ_snapshot)
		return FarmingManager.Result.INSUFFICIENT_FUNDS
	return FarmingManager.Result.OK

@rpc("any_peer", "call_remote")
func request_upgrade(base_item_id: StringName) -> void:
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	if not _sender_ready(sender):
		return
	if not _sender_is_spawned_player(sender):
		return
	var actor := _resolve_sender_player(sender)
	if actor == null:
		return
	var inventory := actor.get_node_or_null("PlayerInventory") as PlayerInventory
	var economy := get_node_or_null("../EconomyManager") as EconomyManager
	if inventory == null or economy == null:
		return
	var result := upgrade_item(inventory, economy, base_item_id)
	var manager := _resolve_farming_manager()
	if manager == null:
		return
	if result == FarmingManager.Result.OK:
		var snap := inventory.get_snapshot()
		snap["energy"] = int(actor.get("energy")) if actor.get("energy") != null else Player.MAX_ENERGY
		manager.rpc_id(sender, "_receive_inventory_snapshot", snap)
		manager.rpc_id(sender, "_receive_action_completed", &"upgrade", FarmingManager.INVALID_CELL)
	else:
		manager.rpc_id(sender, "_receive_action_failed", &"upgrade", FarmingManager.INVALID_CELL, result)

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


## Same host readiness gate as FarmingManager: pre-sync requests must
## not mutate the not-yet-synced inventory copy (the initial bundle
## would overwrite the result).
func _sender_ready(sender: int) -> bool:
	if sender <= 0 or not is_inside_tree():
		return false
	var manager := _resolve_farming_manager()
	if manager == null:
		return false
	var ready_peers = manager.get("_ready_peers")
	return ready_peers is Dictionary and ready_peers.has(sender)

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
