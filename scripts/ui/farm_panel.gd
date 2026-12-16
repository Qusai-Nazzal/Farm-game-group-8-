extends CanvasLayer

var body: VBoxContainer
var grid: GridContainer
var info: Label
var inv: PlayerInventory
var viewed_day: int
var source_index := -1
var splitting := false
@onready var hud := $"../HUD"
@onready var farm := $"../Farm"
@onready var clock := $"../Farm/DayCycleManager"

func _ready():
	process_mode = Node.PROCESS_MODE_ALWAYS
	hide()
	body = FarmUI.card(self, 300)

func open_panel():
	if visible or not hud.player or hud.lobby or hud.chat.visible or not GameManager.is_gameplay_ready():
		return
	if hud.active:
		hud.active.close_panel(true)
	hud.active = self
	inv = hud.inventory
	hud.player.set_input_enabled(false)
	if name == &"PauseMenu" and not GameManager.is_multiplayer_session_active():
		get_tree().paused = true
	show()
	FarmUI.fade_in(body)
	_build()

func close_panel(_instant := false):
	if not visible:
		return
	hide()
	get_tree().paused = false
	hud.active = null
	hud.player.set_input_enabled(true)

func _build():
	FarmUI.clear(body)
	grid = null
	info = null
	source_index = -1
	match name:
		&"InventoryMenu":
			FarmUI.label(body, "Backpack", 20)
			grid = GridContainer.new()
			grid.columns = 6
			grid.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			body.add_child(grid)
			hud.populate(grid, inv.slot_count)
			info = FarmUI.label(body, "")
			refresh()
			var actions := FarmUI.row(body)
			FarmUI.button(actions,"Move",_begin_move.bind(false))
			FarmUI.button(actions,"Split half",_begin_move.bind(true))
			FarmUI.button(actions,"Sort",_sort)
		&"PauseMenu":
			FarmUI.label(body,"Farm break" if GameManager.is_multiplayer_session_active() else "Paused",21)
			if GameManager.is_multiplayer_session_active():
				FarmUI.label(body,"Other players stay connected",12)
			FarmUI.button(body,"Resume",close_panel).grab_focus()
			FarmUI.button(body,"Settings",func():
				FarmUI.clear(body)
				FarmUI.settings(body,_build))
			if multiplayer.is_server():
				FarmUI.button(body,"Save",_save)
			FarmUI.button(body,"Return to Main Menu",_confirm)
			info = FarmUI.label(body,"")
			return
		&"DaySummary":
			viewed_day = clock.get_day()
			var daily := farm.get_node("DaySummaryManager")
			FarmUI.label(body,"Day %d  /  Farm journal" % viewed_day,20)
			FarmUI.label(body,"Harvested    %d\nSales    %dg" % [daily.get_daily_harvest_count(),daily.get_daily_sales_income()],16)
			FarmUI.button(body,"Sleep until tomorrow",_on_continue_pressed)
		&"QuestLog":
			FarmUI.label(body,"Farm goals",20)
			var manager := farm.get_node("ObjectiveManager")
			for def in manager.get_definitions():
				var state: Dictionary = manager.get_objective_state(def.objective_id)
				FarmUI.label(body,"%s    %d / %d    +%dg" % [def.display_name,state.progress,def.target_count,def.reward_money])
		&"CraftingMenu", &"ShopMenu":
			_catalogue()
	FarmUI.button(body,"Close",close_panel).grab_focus()

func _sort():
	source_index = -1
	hud.player.request_sort_inventory()

func _begin_move(split: bool):
	if inv.get_selected_count() < (2 if split else 1):
		info.text = "Choose a stack of at least two" if split else "Choose an item first"
		return
	source_index = inv.get_selected_slot_index()
	splitting = split
	info.text = "Choose a destination or select the same slot to cancel"
	info.add_theme_font_size_override("font_size", 11)
	grid.get_child(source_index).grab_focus()

func choose_destination(index: int):
	var source := source_index
	source_index = -1
	if source == index:
		refresh()
		return
	var ok: bool
	if splitting:
		var count := floori(inv.get_selected_count() / 2.0)
		ok = hud.player.request_split_slot(source, index, count)
	else:
		ok = hud.player.request_move_slot(source, index)
	if not ok:
		info.text = "Cannot move there"

func _input(event):
	if visible and grid:
		if event.is_action_pressed("sort_inventory"):
			_sort()
			get_viewport().set_input_as_handled()
		elif event.is_action_pressed("split_stack"):
			_begin_move(true)
			get_viewport().set_input_as_handled()

func refresh():
	if not visible:
		return
	if grid:
		hud.fill_slots(grid)
		var item := inv.get_selected_item()
		info.text = item.display_name if item else "Empty slot"
	elif name in [&"ShopMenu",&"CraftingMenu"]:
		call_deferred("_refresh_catalogue")

func _refresh_catalogue():
	if visible:
		var scroll := body.get_child(1) as ScrollContainer
		var scroll_position := scroll.scroll_vertical
		var message := info.text
		_build()
		body.get_child(1).set_deferred("scroll_vertical",scroll_position)
		info.text = message

func _catalogue():
	var shop := name == &"ShopMenu"
	FarmUI.label(body, "Farm market" if shop else "Workbench",20)
	var scroll := ScrollContainer.new()
	scroll.follow_focus = true
	scroll.custom_minimum_size = Vector2(366,168)
	body.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)
	if shop:
		for item in inv.database.items:
			var count := inv.get_count(item.id)
			if item.buy_price < 0 and (item.sell_price < 0 or count == 0):
				continue
			var line := FarmUI.row(list)
			FarmUI.label(line,"%s  x%d" % [item.display_name,count],12).custom_minimum_size.x = 145
			if item.buy_price >= 0:
				FarmUI.button(line,"Buy %dg" % item.buy_price,_act.bind("buy",item.id))
			if item.sell_price >= 0 and count:
				FarmUI.button(line,"Sell %dg" % item.sell_price,_act.bind("sell",item.id))
	else:
		var manager := farm.get_node("CraftingManager")
		var offer: Dictionary = manager.get_upgrade_offer(inv)
		if offer:
			FarmUI.button(list,"Upgrade to %s   %dg" % [str(offer.next_item_id).capitalize(),offer.cost],_act.bind("upgrade",offer.base_item_id))
		for recipe in manager.get_recipes():
			var b := FarmUI.button(list,recipe.display_name,_act.bind("craft",recipe.recipe_id))
			b.disabled = not manager.can_craft(inv,recipe)
			var needs := PackedStringArray()
			for id in recipe.ingredients:
				needs.append("%s %d/%d" % [str(id).capitalize(), inv.get_count(id),recipe.ingredients[id]])
			FarmUI.label(list,"    ".join(needs),11)
	info = FarmUI.label(body,"Balance  %dg" % farm.get_node("EconomyManager").get_money())

func _act(action: String, id: StringName):
	var trade := action in ["buy","sell"]
	var manager := farm.get_node("FarmingManager" if trade else "CraftingManager")
	if not multiplayer.is_server():
		if trade:
			manager.rpc_id(1,"request_"+action,id,1)
		else:
			manager.rpc_id(1,"request_"+action,id)
		info.text = "Requested from host"
		return
	var result: int
	if action == "upgrade":
		result = manager.upgrade_item(inv,farm.get_node("EconomyManager"),id)
	else:
		result = manager.call(action+"_item",inv,id)
	info.text = "Balance  %dg" % farm.get_node("EconomyManager").get_money() if result == 0 else str(FarmingManager.Result.keys()[result]).capitalize()

func _on_continue_pressed():
	close_panel()
	if multiplayer.is_server():
		if viewed_day == clock.get_day():
			clock.advance_to_next_day()
	else:
		clock.rpc_id(1,"request_advance_day",viewed_day,GameManager.session_token)

func _save():
	info.text = "Farm saved" if $"../SaveService".save_game() else "Unable to save"

func _confirm():
	FarmUI.clear(body)
	FarmUI.label(body,"Leave the farm?",20)
	FarmUI.label(body,"Unsaved changes will be lost.")
	FarmUI.button(body,"Stay",_build).grab_focus()
	FarmUI.button(body,"Leave",func(): FarmUI.leave(get_tree()))
