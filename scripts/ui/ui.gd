class_name FarmUI
extends RefCounted

const THEME = preload("res://resources/themes/GameTheme.tres")
const SOUND = preload("res://scripts/audio/audio_director.gd")

static func strip() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color("233d36f7")
	style.set_corner_radius_all(5)
	style.content_margin_left = 8
	style.content_margin_right = 8
	style.content_margin_top = 2
	style.content_margin_bottom = 2
	return style

static func full(parent: Node, control: Control):
	parent.add_child(control)
	control.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	control.theme = THEME
	return control

static func card(parent: Node, width: int, shade := true) -> VBoxContainer:
	var backdrop := ColorRect.new()
	backdrop.color = Color("152c36a0") if shade else Color.TRANSPARENT
	full(parent, backdrop)
	var center := CenterContainer.new()
	full(backdrop, center)
	var panel := PanelContainer.new()
	center.add_child(panel)
	var body := VBoxContainer.new()
	body.custom_minimum_size.x = width
	body.add_theme_constant_override("separation", 6)
	panel.add_child(body)
	fade_in(body)
	return body

static func fade_in(body: Control):
	var panel := body.get_parent() as Control
	panel.modulate.a = 0
	panel.create_tween().tween_property(panel, "modulate:a", 1.0, 0.16)

static func label(parent: Node, caption: String, size := 13) -> Label:
	var l := Label.new()
	l.text = caption
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", size)
	parent.add_child(l)
	return l

static func row(parent: Node) -> HBoxContainer:
	var box := HBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	parent.add_child(box)
	return box

static func button(parent: Node, caption: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = caption
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(b)
	b.pressed.connect(func():
		SOUND.click(b)
		action.call())
	return b

static func clear(parent: Node):
	for child in parent.get_children():
		parent.remove_child(child)
		child.queue_free()

static func settings(parent: Node, back: Callable):
	var game := parent.get_node("/root/GameManager")
	label(parent, "Settings", 22)
	for channel in ["Music", "SFX"]:
		var line := row(parent)
		var caption_label := label(line, channel)
		caption_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		caption_label.custom_minimum_size.x = 50
		var slider := HSlider.new()
		slider.custom_minimum_size.x = 136
		slider.value = game._cfg_float("audio", channel, 0.65) * 100
		line.add_child(slider)
		var percent := label(line, "%d%%" % slider.value, 12)
		percent.custom_minimum_size.x = 40
		slider.value_changed.connect(func(value):
			percent.text = "%d%%" % value
			game._save_cfg_value("audio", channel, value / 100.0)
			SOUND.apply_volume(game))
	var display := CheckButton.new()
	display.text = "Fullscreen"
	for state in ["font_color","font_hover_color","font_pressed_color","font_focus_color","font_hover_pressed_color"]:
		display.add_theme_color_override(state, Color("fff9e6"))
	for state in ["normal","hover","pressed","hover_pressed"]:
		display.add_theme_stylebox_override(state, THEME.get_stylebox("hover" if state == "hover_pressed" else state, "Button"))
	display.button_pressed = DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN
	parent.add_child(display)
	display.toggled.connect(func(on):
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if on else DisplayServer.WINDOW_MODE_WINDOWED))
	label(parent, "Controls", 15)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 8)
	parent.add_child(grid)
	var actions := {"interact":"Interact","open_inventory":"Bag","open_shop":"Shop","open_quests":"Goals","end_day":"End day","pause_game":"Pause","use_tool":"Tool","hotbar_cycle_next":"Next"}
	for key in actions:
		var binding: String = game.get_binding_text(key)
		for event in InputMap.action_get_events(key):
			if event is InputEventMouseButton:
				if event.button_index == MOUSE_BUTTON_LEFT:
					binding = "Left click"
				elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
					binding = "Wheel down"
		var hint := label(grid, "%s   %s" % [actions[key], binding], 12)
		hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	button(parent, "Back", back).grab_focus()

static func leave(tree: SceneTree):
	tree.paused = false
	tree.root.get_node("GameManager").disconnect_network()
	tree.change_scene_to_file("res://scenes/main/MainMenu.tscn")
