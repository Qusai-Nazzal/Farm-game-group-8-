extends CanvasLayer
## Crafting panel (Phase 9.3), mirroring ShopMenu patterns: recipe rows
## built from the CraftingManager's registered recipes, availability
## refreshed from live inventory, Esc closes, native button focus for
## keyboard navigation. Clients craft only via CraftingManager RPC.

signal crafting_opened
signal crafting_closed

const SLOT_SCENE_PATH := "res://scenes/items/InventorySlot.tscn"

@export var crafting_manager_path: NodePath = NodePath("../Farm/CraftingManager")
@export var economy_path: NodePath = NodePath("../Farm/EconomyManager")
@export var farming_manager_path: NodePath = NodePath("../Farm/FarmingManager")
@export var inventory_path: NodePath = NodePath("../Farm/Player/PlayerInventory")
@export var player_path: NodePath = NodePath("../Farm/Player")
@export var inventory_menu_path: NodePath = NodePath("../InventoryMenu")
@export var shop_menu_path: NodePath = NodePath("../ShopMenu")
@export var day_summary_path: NodePath = NodePath("../DaySummary")
@export var pause_menu_path: NodePath = NodePath("../PauseMenu")
@export var dialogue_panel_path: NodePath = NodePath("../Farm/OliverService/DialoguePanel")
@export var close_action: StringName = &"pause_game"

var _rows: Array[Dictionary] = []
var _rows_built := false
var _rows_manager: Node = null
var _pending_recipe: StringName = &""
var _pending_upgrade: StringName = &""
var _open_tween: Tween

@onready var _rows_box: VBoxContainer = %RowsBox
@onready var _upgrade_box: VBoxContainer = %UpgradeBox
@onready var _feedback_label: Label = %FeedbackLabel
@onready var _close_button: Button = %CloseButton
@onready var _panel: PanelContainer = $Root/Panel

func _ready() -> void:
	visible = false
	_connect_close_button()
	_connect_signals()

func _connect_close_button() -> void:
	if _close_button != null and not _close_button.pressed.is_connected(close_panel):
		_close_button.pressed.connect(func() -> void: close_panel())

func open_panel() -> void:
	if visible or _is_day_summary_open() or _is_pause_open() or _is_dialogue_open() or _is_inventory_open() or _is_shop_open():
		return
	if GameManager.current_mode == GameManager.GameMode.COOP_CLIENT and not GameManager.session_ready:
		return
	_close_other_menus()
	_ensure_rows_built()
	visible = true
	if _panel != null:
		_panel.modulate.a = 0.0
		if _open_tween != null and _open_tween.is_valid():
			_open_tween.kill()
		_open_tween = create_tween()
		_open_tween.tween_property(_panel, "modulate:a", 1.0, 0.14)
	refresh_crafting()
	# Keyboard focus: first craftable recipe, else the close button.
	var grabbed := false
	for row_data in _rows:
		var btn: Button = row_data.get("button")
		if btn != null and not btn.disabled:
			btn.call_deferred("grab_focus")
			grabbed = true
			break
	if not grabbed and _close_button != null:
		_close_button.call_deferred("grab_focus")
	_set_player_input_enabled(false)
	crafting_opened.emit()

func close_panel(restore_player_input: bool = true) -> void:
	if not visible:
		return
	visible = false
	if restore_player_input:
		_set_player_input_enabled(true)
	crafting_closed.emit()

func is_open() -> bool:
	return visible

func _get_economy() -> EconomyManager:
	return get_node_or_null(economy_path) as EconomyManager

func _refresh_upgrade_row() -> void:
	if _upgrade_box == null:
		return
	for child in _upgrade_box.get_children():
		_upgrade_box.remove_child(child)
		child.queue_free()
	var manager := _get_crafting_manager()
	var inventory := _get_inventory()
	var offer: Dictionary = manager.call("get_upgrade_offer", inventory) if manager != null and inventory != null else {}
	if offer.is_empty():
		var hint := Label.new()
		hint.text = "Select a hoe or watering can to upgrade it."
		hint.theme_type_variation = &"Caption"
		hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_upgrade_box.add_child(hint)
		return
	var database := _get_database(inventory)
	var base_id := StringName(offer["base_item_id"])
	var next_id := StringName(offer["next_item_id"])
	var cost: int = int(offer["cost"])
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 6)
	_upgrade_box.add_child(row)
	var cur_slot := _make_slot(26)
	var cur_def: ItemDefinition = database.get_item(base_id) if database != null else null
	row.add_child(cur_slot)
	cur_slot.call("set_slot", {"item_id": base_id, "quantity": 1}, cur_def, false, "")
	var next_slot := _make_slot(26)
	var next_def: ItemDefinition = database.get_item(next_id) if database != null else null
	row.add_child(next_slot)
	next_slot.call("set_slot", {"item_id": next_id, "quantity": 1}, next_def, false, "")
	var names := Label.new()
	var cur_name := cur_def.display_name if cur_def != null else str(base_id)
	var next_name := next_def.display_name if next_def != null else str(next_id)
	names.text = "%s → %s\nTier %d · %dg" % [cur_name, next_name, int(offer["next_tier"]), cost]
	names.mouse_filter = Control.MOUSE_FILTER_IGNORE
	names.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(names)
	var econ := _get_economy()
	var money: int = int(econ.call("get_money")) if econ != null and econ.has_method("get_money") else 0
	var button := Button.new()
	button.text = "Upgrade"
	button.custom_minimum_size = Vector2(76, 26)
	button.focus_mode = Control.FOCUS_ALL
	button.disabled = money < cost
	button.pressed.connect(_on_upgrade_pressed.bind(base_id))
	row.add_child(button)

func _on_upgrade_pressed(base_item_id: StringName) -> void:
	var manager := _get_crafting_manager()
	var inventory := _get_inventory()
	var economy := _get_economy()
	if manager == null or inventory == null or economy == null:
		_set_feedback("Upgrades unavailable")
		return
	if GameManager.current_mode == GameManager.GameMode.COOP_CLIENT:
		_pending_upgrade = base_item_id
		manager.rpc_id(1, "request_upgrade", base_item_id)
		_set_feedback("Processing...")
		return
	var result: int = int(manager.call("upgrade_item", inventory, economy, base_item_id))
	_set_upgrade_feedback(result)
	refresh_crafting()

func _set_upgrade_feedback(result: int) -> void:
	match result:
		FarmingManager.Result.OK:
			_set_feedback("Tool upgraded")
		FarmingManager.Result.WRONG_TOOL:
			_set_feedback("Select that tool first")
		FarmingManager.Result.INSUFFICIENT_FUNDS:
			_set_feedback("Not enough money")
		FarmingManager.Result.INVENTORY_FULL:
			_set_feedback("Inventory full")
		FarmingManager.Result.MISSING_ITEM:
			_set_feedback("Tool not in inventory")
		_:
			_set_feedback("Upgrade failed")

func refresh_crafting() -> void:
	_refresh_upgrade_row()
	var manager := _get_crafting_manager()
	var inventory := _get_inventory()
	for row_data in _rows:
		var recipe_id := StringName(row_data.get("recipe_id", &""))
		var recipe: RecipeDefinition = manager.get_recipe(recipe_id) if manager != null else null
		var btn: Button = row_data.get("button")
		var can := manager != null and inventory != null and recipe != null and bool(manager.call("can_craft", inventory, recipe))
		if btn != null:
			btn.disabled = not can
		if recipe != null and inventory != null:
			var labels: Dictionary = row_data.get("ing_labels", {})
			for ingredient in recipe.get_ingredients():
				var item_id := StringName(ingredient["item_id"])
				var required: int = int(ingredient["quantity"])
				var owned: int = int(inventory.call("get_count", item_id))
				var lbl: Label = labels.get(item_id)
				if lbl != null:
					lbl.text = "×%d" % required
					lbl.add_theme_color_override("font_color", Color(0.30, 0.50, 0.22) if owned >= required else Color(0.72, 0.31, 0.18))

func _ensure_rows_built() -> void:
	var manager := _get_crafting_manager()
	if manager == null or _rows_box == null:
		return
	if _rows_built and _rows_manager == manager:
		return
	for child in _rows_box.get_children():
		_rows_box.remove_child(child)
		child.queue_free()
	_rows.clear()
	var database := _get_database(_get_inventory())
	for recipe_v in manager.call("get_recipes"):
		var recipe := recipe_v as RecipeDefinition
		if recipe != null:
			_add_row(recipe, database)
	_rows_manager = manager
	_rows_built = true

func _add_row(recipe: RecipeDefinition, database: ItemDatabase) -> void:
	var card := PanelContainer.new()
	card.theme_type_variation = &"Card"
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rows_box.add_child(card)
	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_left", 3)
	margin.add_theme_constant_override("margin_right", 3)
	margin.add_theme_constant_override("margin_top", 3)
	margin.add_theme_constant_override("margin_bottom", 3)
	card.add_child(margin)
	var body := VBoxContainer.new()
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_theme_constant_override("separation", 2)
	margin.add_child(body)
	var top_row := HBoxContainer.new()
	top_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_row.add_theme_constant_override("separation", 6)
	body.add_child(top_row)
	# Output slot (static display).
	var out_slot := _make_slot(26)
	var out_def: ItemDefinition = database.get_item(recipe.output_item_id) if database != null else null
	top_row.add_child(out_slot)
	out_slot.call("set_slot", {"item_id": recipe.output_item_id, "quantity": recipe.output_quantity}, out_def, false, "")
	# Name + ingredient mini slots with explicit quantities.
	var info := VBoxContainer.new()
	info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_theme_constant_override("separation", 2)
	top_row.add_child(info)
	var name_label := Label.new()
	name_label.text = "%s ×%d" % [recipe.display_name, recipe.output_quantity]
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info.add_child(name_label)
	var ing_row := HBoxContainer.new()
	ing_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ing_row.add_theme_constant_override("separation", 4)
	info.add_child(ing_row)
	var ing_labels: Dictionary = {}
	for ingredient in recipe.get_ingredients():
		var item_id := StringName(ingredient["item_id"])
		var def: ItemDefinition = database.get_item(item_id) if database != null else null
		var mini := _make_slot(18)
		ing_row.add_child(mini)
		mini.call("set_slot", {"item_id": item_id, "quantity": int(ingredient["quantity"])}, def, false, "")
		var qty_label := Label.new()
		qty_label.text = "×%d" % int(ingredient["quantity"])
		qty_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		qty_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		ing_row.add_child(qty_label)
		ing_labels[item_id] = qty_label
	var button := Button.new()
	button.text = "Craft"
	button.custom_minimum_size = Vector2(0, 22)
	button.focus_mode = Control.FOCUS_ALL
	button.pressed.connect(_on_craft_pressed.bind(recipe.recipe_id))
	body.add_child(button)
	_rows.append({"recipe_id": recipe.recipe_id, "button": button, "ing_labels": ing_labels})

func _make_slot(size_px: int) -> Node:
	var slot_scene := load(SLOT_SCENE_PATH) as PackedScene
	var slot: Node = slot_scene.instantiate()
	slot.set("slot_index", -1)
	slot.set("clickable", false)
	slot.set("custom_minimum_size", Vector2(size_px, size_px))
	slot.set("mouse_filter", Control.MOUSE_FILTER_IGNORE)
	return slot

func _on_craft_pressed(recipe_id: StringName) -> void:
	var manager := _get_crafting_manager()
	var inventory := _get_inventory()
	if manager == null or inventory == null:
		_set_feedback("Crafting unavailable")
		return
	if GameManager.current_mode == GameManager.GameMode.COOP_CLIENT:
		_pending_recipe = recipe_id
		manager.rpc_id(1, "request_craft", recipe_id)
		_set_feedback("Processing...")
		return
	var result: int = int(manager.call("craft_item", inventory, recipe_id))
	_set_feedback_for_result(recipe_id, result)
	refresh_crafting()

func _set_feedback_for_result(recipe_id: StringName, result: int) -> void:
	var manager := _get_crafting_manager()
	var recipe: RecipeDefinition = manager.get_recipe(recipe_id) if manager != null else null
	var display_name := str(recipe_id)
	if recipe != null:
		display_name = recipe.display_name
	if result == FarmingManager.Result.OK:
		_set_feedback("Crafted %s" % display_name)
	elif result == FarmingManager.Result.MISSING_ITEM:
		_set_feedback("Missing ingredients")
	elif result == FarmingManager.Result.INVENTORY_FULL:
		_set_feedback("Inventory full")
	elif result == FarmingManager.Result.INVALID_ITEM:
		_set_feedback("Unknown recipe")
	else:
		_set_feedback("Crafting failed")

func _set_feedback(text: String) -> void:
	if _feedback_label != null:
		_feedback_label.text = text

func _unhandled_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed(close_action):
		close_panel()
		get_viewport().set_input_as_handled()

func _connect_signals() -> void:
	var manager := _get_farming_manager()
	if manager != null:
		if manager.has_signal("action_completed") and not manager.is_connected("action_completed", _on_farming_action_completed):
			manager.connect("action_completed", _on_farming_action_completed)
		if manager.has_signal("action_failed") and not manager.is_connected("action_failed", _on_farming_action_failed):
			manager.connect("action_failed", _on_farming_action_failed)
	var signal_bus := get_tree().root.get_node_or_null("SignalBus") if is_inside_tree() else null
	if signal_bus != null and signal_bus.has_signal("inventory_updated"):
		var bus_callable := Callable(self, "refresh_crafting")
		if not signal_bus.is_connected("inventory_updated", bus_callable):
			signal_bus.connect("inventory_updated", bus_callable)
	# Self-close when inventory/shop opens (modal exclusivity without
	# touching those panels' code).
	for path_str in [inventory_menu_path, shop_menu_path]:
		var other := get_node_or_null(path_str)
		if other != null and other.has_signal("inventory_opened") and not other.is_connected("inventory_opened", _on_other_menu_opened):
			other.connect("inventory_opened", _on_other_menu_opened)
		if other != null and other.has_signal("shop_opened") and not other.is_connected("shop_opened", _on_other_menu_opened):
			other.connect("shop_opened", _on_other_menu_opened)

func _on_other_menu_opened() -> void:
	if visible:
		close_panel(false)

func _on_farming_action_completed(action: StringName, _cell: Vector2i) -> void:
	if action == &"craft" and _pending_recipe != &"":
		_set_feedback_for_result(_pending_recipe, FarmingManager.Result.OK)
		_pending_recipe = &""
	elif action == &"upgrade" and _pending_upgrade != &"":
		_set_upgrade_feedback(FarmingManager.Result.OK)
		_pending_upgrade = &""
	refresh_crafting()

func _on_farming_action_failed(action: StringName, _cell: Vector2i, reason: int) -> void:
	if action == &"craft" and _pending_recipe != &"":
		_set_feedback_for_result(_pending_recipe, reason)
		_pending_recipe = &""
	elif action == &"upgrade" and _pending_upgrade != &"":
		_set_upgrade_feedback(reason)
		_pending_upgrade = &""
	refresh_crafting()

func _close_other_menus() -> void:
	for path_str in [inventory_menu_path, shop_menu_path]:
		var other := get_node_or_null(path_str)
		if other != null and bool(other.get("visible")) and other.has_method("close_panel"):
			other.call("close_panel", false)

func _is_inventory_open() -> bool:
	var node := get_node_or_null(inventory_menu_path)
	return node != null and bool(node.get("visible"))

func _is_shop_open() -> bool:
	var node := get_node_or_null(shop_menu_path)
	return node != null and bool(node.get("visible"))

func _is_day_summary_open() -> bool:
	var node := get_node_or_null(day_summary_path)
	return node != null and bool(node.get("visible"))

func _is_pause_open() -> bool:
	var node := get_node_or_null(pause_menu_path)
	return node != null and bool(node.get("visible"))

func _is_dialogue_open() -> bool:
	var node := get_node_or_null(dialogue_panel_path)
	return node != null and bool(node.get("visible"))

func _get_crafting_manager() -> Node:
	return get_node_or_null(crafting_manager_path)

func _get_farming_manager() -> FarmingManager:
	return get_node_or_null(farming_manager_path) as FarmingManager

func _get_inventory() -> PlayerInventory:
	var local_player := GameManager.get_local_player()
	if local_player != null:
		var inventory := local_player.get_node_or_null("PlayerInventory") as PlayerInventory
		if inventory != null:
			return inventory
	return get_node_or_null(inventory_path) as PlayerInventory

func _get_database(inventory: PlayerInventory) -> ItemDatabase:
	if inventory != null and inventory.database != null:
		return inventory.database
	var manager := _get_crafting_manager()
	if manager != null:
		return manager.get("database") as ItemDatabase
	return null

func _set_player_input_enabled(enabled: bool) -> void:
	var player := GameManager.get_local_player()
	if player == null and not player_path.is_empty():
		player = get_node_or_null(player_path)
	if player != null and player.has_method("set_input_enabled"):
		player.call("set_input_enabled", enabled)
