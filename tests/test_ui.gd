extends Node
## Run with a disposable APPDATA. Optional -- --role=host / client.
var checks := 0
var failures := 0

func _ready():
	process_mode = Node.PROCESS_MODE_ALWAYS
	call_deferred("_run")

func check(ok: bool, message: String):
	checks += 1
	if not ok:
		failures += 1
	print("PASS " if ok else "FAIL ", message)

func settle():
	for i in 4:
		await get_tree().process_frame

func inspect_resources(folder: String) -> int:
	var count := 0
	for child in DirAccess.get_directories_at(folder):
		count += inspect_resources(folder.path_join(child))
	for file in DirAccess.get_files_at(folder):
		if file.get_extension() in ["tscn","tres","gd","png","wav"]:
			var path := folder.path_join(file)
			var asset := load(path)
			if not asset or (asset is GDScript and not asset.can_instantiate()):
				check(false, "Cannot load " + path)
			count += 1
	return count

func _press(parent: Node, caption: String):
	for b in parent.find_children("*", "Button", true, false):
		if b.is_visible_in_tree() and b.text == caption and not b.disabled:
			b.pressed.emit()
			return
	check(false, "Button missing " + caption)

func fits(parent: Node):
	var viewport := get_viewport().get_visible_rect().grow(1)
	for b in parent.find_children("*", "Control", true, false):
		if b.is_visible_in_tree() and (b is PanelContainer or b is Button or b is LineEdit or b is ScrollContainer):
			# A scroll list deliberately extends beyond its clipped window.
			if b.find_parent("*ScrollContainer*") is ScrollContainer:
				continue
			if not viewport.encloses(b.get_global_rect()):
				print("Overflow ", b.get_path(), b.get_global_rect(), viewport)
				return false
	return true

func _run():
	get_tree().current_scene = null
	var args := OS.get_cmdline_user_args()
	var role := args[0] if args.size() else ""
	if role.begins_with("--canvas="):
		var parts := role.trim_prefix("--canvas=").split("x")
		get_window().content_scale_size = Vector2i(int(parts[0]),int(parts[1]))
		role = ""
		await settle()
	print("Window ",get_window().size," viewport ",get_viewport().get_visible_rect().size)
	get_tree().change_scene_to_file("res://scenes/main/MainMenu.tscn")
	await settle()
	var menu := get_tree().current_scene
	check(fits(menu),"Main menu fits")
	var retained := true
	for sprite in ["inn","tree_oak_large","tree_round_blossom","tree_pine_large"]:
		retained = retained and ResourceLoader.has_cached("res://assets/sprites/farm/%s.png" % sprite)
	check(retained, "Menu retains scenery textures between frames")
	if not role:
		var count := 0
		for folder in ["assets","resources","scenes","scripts","tests"]:
			count += inspect_resources("res://" + folder)
		print("Resources inspected ",count)
	_press(menu,"Settings")
	await settle()
	check(menu.page == "settings" and fits(menu),"Settings fits")
	var toggle := menu.find_children("*","CheckButton",true,false)[0] as CheckButton
	var background := toggle.get_theme_stylebox("normal") as StyleBoxFlat
	var ratio := (toggle.get_theme_color("font_color").srgb_to_linear().get_luminance() + 0.05) / (background.bg_color.srgb_to_linear().get_luminance() + 0.05)
	check(ratio >= 4.5, "Fullscreen text contrast %.1f:1" % ratio)
	var slider := menu.find_children("*","HSlider",true,false)[0] as HSlider
	var original := slider.value
	slider.value = 37
	check(is_equal_approx(AudioServer.get_bus_volume_linear(AudioServer.get_bus_index("Music")),0.37),"Music slider changes bus")
	slider.value = original
	_press(menu,"Back")
	_press(menu,"Multiplayer")
	await settle()
	check(fits(menu),"Multiplayer form fits")
	menu._join("bad")
	check(not menu.connecting and menu.status.text.contains("valid"),"Invalid address rejected")
	if role == "--role=host":
		_press(menu,"Host Game")
	elif role == "--role=client":
		_press(menu,"Join Game")
	elif role == "--role=unavailable":
		_press(menu, "Join Game")
		await get_tree().create_timer(14.0).timeout
		check(menu == get_tree().current_scene and not menu.connecting and menu.status.text.contains("Unable"), "Unavailable host returns to menu")
		finish()
		return
	else:
		_press(menu,"Back")
		_press(menu,"New Game  /  Single Player")
	for i in 200:
		await get_tree().create_timer(0.05).timeout
		var scene := get_tree().current_scene
		if scene and scene.name == &"Main" and scene.get_node("HUD").player and GameManager.is_gameplay_ready():
			break
	var main := get_tree().current_scene
	if not main or main.name != &"Main":
		check(false,"Farm failed to start")
		finish()
		return
	await settle()
	var hud := main.get_node("HUD")
	check(hud.player != null,"Local player")
	if role:
		check(hud.lobby != null and fits(hud),"Lobby fits")
		check(not hud.host_card.get_global_rect().intersects(hud.guest_card.get_global_rect()),"Separate farmer cards")
		check(hud.host_card.get_node("State").text in ["Connected","Ready!"],"Host connected")
		if role == "--role=host":
			check(hud.guest_card.get_node("State").text == "Waiting..." and hud.start_button.disabled,"Wait for a guest before start")
		_press(hud,"Ready")
		for i in 250:
			await get_tree().create_timer(0.06).timeout
			if hud.started:
				break
			if role == "--role=host" and not hud.start_button.disabled:
				check(hud.host_card.get_node("State").text == "Ready!" and hud.guest_card.get_node("State").text == "Ready!","Both ready indicators")
				_press(hud,"Start farming")
		check(hud.started and hud.player.input_enabled,"Both ready, farm active")
		if role == "--role=host":
			await get_tree().create_timer(2).timeout
			check(hud.guest_id == 0,"Guest departure")
		finish()
		return
	check(fits(hud) and hud.bar.get_child_count() == 4,"HUD and hotbar fit")
	var badge := hud.bar.get_child(2).get_node("Art/SeedCrop") as TextureRect
	check(badge.visible and badge.texture == load("res://assets/ui/icons/carrot.png"), "Starter seed packet identifies carrot")
	var farm := main.get_node("Farm")
	for layer_name in ["GroundLayer","SoilLayer","CollisionLayer","DecorationsLayer"]:
		var layer := farm.get_node(layer_name) as TileMapLayer
		var valid := layer.tile_set.tile_size == Vector2i(16,16)
		for cell in layer.get_used_cells():
			var tile := layer.get_cell_tile_data(cell)
			if not tile or not tile.get_custom_data("surface"):
				valid = false
			elif layer_name == "CollisionLayer" and tile.get_collision_polygons_count(0) == 0:
				valid = false
		check(valid,layer_name + " atlas and metadata")
	hud.player.energy = 65
	await settle()
	check(hud.stats.text.contains("65"),"HUD energy")
	hud.bar.get_child(1).slot_clicked.emit(1)
	check(hud.inventory.get_selected_slot_index() == 1,"Hotbar selection")
	var first_bed := Vector2i(8,5)
	var center: Vector2 = farm.get_node("FarmGrid").cell_to_world(first_bed)
	hud.player.global_position = center - Vector2(16,0)
	hud.player.set("_facing", &"right")
	for i in 12:
		await get_tree().physics_frame
	var target: Vector2i = farm.get_node("FarmingManager").get_target_cell(hud.player)
	check(target == first_bed, "Fence approach targets first bed %s" % target)
	hud.player.global_position = Vector2(216,264)
	for panel in ["InventoryMenu","ShopMenu","CraftingMenu","QuestLog","DaySummary","PauseMenu"]:
		var node := main.get_node(panel)
		node.open_panel()
		await settle()
		check(node.visible and fits(node),panel + " fits")
		if panel == "InventoryMenu":
			node.grid.get_child(2).slot_clicked.emit(2)
			_press(node,"Split half")
			node.grid.get_child(3).slot_clicked.emit(3)
			check(hud.inventory.get_slot(3).quantity > 0,"Split stack")
			_press(node,"Move")
			node.grid.get_child(4).slot_clicked.emit(4)
			check(hud.inventory.get_slot(4).quantity > 0,"Move stack")
		if panel == "CraftingMenu":
			var scroll := node.body.get_child(1) as ScrollContainer
			scroll.scroll_vertical = 1000
			await settle()
			check(scroll.scroll_vertical > 0, "Crafting list scrolls")
		if panel == "PauseMenu":
			check(get_tree().paused,"Pause")
			_press(node,"Settings")
			await settle()
			check(fits(node),"Pause settings fit")
			_press(node,"Back")
			_press(node,"Resume")
			check(not get_tree().paused,"Resume")
		else:
			node.close_panel()
	var service := main.get_node("Farm/OliverService")
	# On machines with a cache, keep this test deterministic and offline.
	if not service._model_source().is_empty():
		service._model_failed = true
		service._last_load_attempt_msec = Time.get_ticks_msec()
	service.start_conversation(1)
	await settle()
	var chat: Node = hud.chat
	check(chat.visible and fits(chat) and not chat.status.text.is_empty(),"Dialogue status and layout")
	var before: int = service.get_history().size()
	chat.entry.text = "How is the weather?"
	await settle()
	_press(chat,"Send")
	check(service.get_history().size() > before,"Oliver service received input")
	check(chat.status.text.contains("unavailable") and service.get_history().size() == before + 2, "Offline dialogue explicitly labeled")
	_press(chat,"Close")
	check(not service.is_conversation_open() and hud.player.input_enabled,"Dialogue closed")
	main.get_node("PauseMenu").open_panel()
	var fresh := not FileAccess.file_exists(SaveService.DEFAULT_SAVE_PATH)
	if fresh:
		_press(main,"Save")
		check(FileAccess.file_exists(SaveService.DEFAULT_SAVE_PATH), "Pause saves farm")
	_press(main,"Return to Main Menu")
	_press(main,"Leave")
	await settle()
	check(get_tree().current_scene.name == &"MainMenu","Return to menu")
	if fresh:
		_press(get_tree().current_scene,"Continue")
		for i in 70:
			await get_tree().create_timer(0.05).timeout
			if get_tree().current_scene and get_tree().current_scene.name == &"Main":
				break
		await settle()
		var restored := GameManager.get_local_player()
		check(restored != null and restored.energy == 65, "Continue restores player state")
	await get_tree().create_timer(0.4).timeout
	finish()

func finish():
	print("UIRESULT checks=%d failures=%d" % [checks,failures])
	get_tree().quit(1 if failures else 0)
