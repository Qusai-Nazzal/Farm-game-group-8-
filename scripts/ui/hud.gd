extends CanvasLayer

const SLOT = preload("res://scenes/ui/InventorySlot.tscn")
const ACTIONS = {"open_inventory":"InventoryMenu","open_shop":"ShopMenu","open_quests":"QuestLog","end_day":"DaySummary","pause_game":"PauseMenu"}
const CAPTIONS = {"open_inventory":"Bag","open_shop":"Shop","open_quests":"Goals","end_day":"Sleep","pause_game":"Menu"}
var player: Node
var inventory: PlayerInventory
var active: CanvasLayer
var stats: Label
var selected: Label
var feedback: Label
var prompt: Label
var bar: HBoxContainer
var timer: Timer
var lobby: VBoxContainer
var lobby_layer: Control
var host_ready := false
var guest_ready := false
var guest_id := 0
var started := false
var ready_button: Button
var start_button: Button
var host_card: VBoxContainer
var guest_card: VBoxContainer
const FARMER = preload("res://assets/sprites/characters/farmer_anim.png")
var root: Control
@onready var farm := $"../Farm"
@onready var clock := $"../Farm/DayCycleManager"
@onready var chat := $"../Farm/OliverService/DialoguePanel"

func _ready():
	process_mode = Node.PROCESS_MODE_ALWAYS
	$"../SaveService".save_load_failed.connect(_load_failed)
	farm.get_node("FarmingManager").action_failed.connect(_action_failed)
	root = FarmUI.full(self, Control.new())
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var top := HBoxContainer.new()
	root.add_child(top)
	top.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	top.offset_top = 5
	top.offset_left = 6
	top.offset_right = -6
	var ribbon := PanelContainer.new()
	ribbon.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ribbon.add_theme_stylebox_override("panel", FarmUI.strip())
	top.add_child(ribbon)
	stats = FarmUI.label(ribbon, "Finding farmer...", 12)
	stats.add_theme_color_override("font_color", Color("fff4cf"))
	for action in ACTIONS:
		var b := FarmUI.button(top, CAPTIONS[action], _open.bind(action))
		b.tooltip_text = "%s   [%s]" % [action.capitalize(),GameManager.get_binding_text(action)]
		b.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var bottom := VBoxContainer.new()
	root.add_child(bottom)
	bottom.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	bottom.grow_horizontal = Control.GROW_DIRECTION_BOTH
	bottom.grow_vertical = Control.GROW_DIRECTION_BEGIN
	bottom.offset_bottom = -5
	feedback = FarmUI.label(bottom, "")
	prompt = FarmUI.label(bottom, "", 12)
	var caption := PanelContainer.new()
	caption.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	caption.add_theme_stylebox_override("panel", FarmUI.strip())
	bottom.add_child(caption)
	selected = FarmUI.label(caption, "", 12)
	selected.add_theme_color_override("font_color", Color("fff4cf"))
	for l in [feedback,prompt]:
		_outline(l)
	bar = FarmUI.row(bottom)
	timer = Timer.new()
	timer.one_shot = true
	timer.timeout.connect(func(): feedback.text = "")
	add_child(timer)
	if GameManager.get_meta("show_lobby", false):
		GameManager.remove_meta("show_lobby")
		_lobby()
		GameManager.connection_failed.connect(_connection_failed)
	multiplayer.peer_disconnected.connect(_departed)

func _connection_failed():
	GameManager.menu_feedback_message = "Connection failed. Check host and IP."
	FarmUI.leave.call_deferred(get_tree())

func _load_failed():
	GameManager.menu_feedback_message = "Could not restore the saved farm."
	FarmUI.leave.call_deferred(get_tree())

func _outline(l: Label):
	l.add_theme_color_override("font_color", Color("fff5cf"))
	l.add_theme_color_override("font_outline_color", Color("332623"))
	l.add_theme_constant_override("outline_size", 4)

func _process(_delta):
	if not is_instance_valid(player):
		player = GameManager.get_local_player()
		if player == null:
			return
		inventory = player.get_node("PlayerInventory")
		inventory.inventory_changed.connect(_refresh)
		inventory.selected_slot_changed.connect(_refresh)
		FarmUI.clear(bar)
		populate(bar, inventory.hotbar_slot_count)
		_refresh()
		if lobby:
			player.set_input_enabled(false)
	if lobby:
		_update_lobby()
		return
	root.visible = active == null and not chat.visible
	if not root.visible:
		return
	stats.text = "Day %d  %s   |   %s  %s   |   %dg   Energy %d" % [clock.get_day(),clock.season_name(),clock.get_time_string(),clock.weather_name(),farm.get_node("EconomyManager").get_money(),player.energy]
	prompt.text = player.get_prop_prompt()
	if prompt.text.is_empty():
		prompt.text = farm.get_node("AnimalManager").get_interact_prompt(player)
	if farm.get_node("FarmingManager").can_pick_fruit_at_target(player):
		prompt.text = "%s   Pick fruit" % GameManager.get_binding_text("interact")
	if farm.get_node("Workbench").can_use_to_local_player():
		prompt.text = "%s   Craft" % GameManager.get_binding_text("interact")
	if farm.get_node("FarmerOliver").can_talk_to_local_player():
		prompt.text = "%s   Talk to Oliver" % GameManager.get_binding_text("interact")

func populate(parent: Control, count: int):
	for i in count:
		var slot := SLOT.instantiate()
		slot.slot_index = i
		slot.slot_clicked.connect(_select)
		slot.gui_input.connect(func(event):
			if event.is_action_pressed("ui_accept"):
				_select(i)
				slot.accept_event())
		slot.focus_entered.connect(func(): slot.modulate = Color(1.3,1.3,1.3))
		slot.focus_exited.connect(func(): slot.modulate = Color.WHITE)
		parent.add_child(slot)
	fill_slots(parent)

func _select(index: int):
	if chat.visible or lobby:
		return
	if active and active.source_index >= 0:
		active.choose_destination(index)
	else:
		player.request_select_slot(index)
	FarmUI.SOUND.click(self,1.2)

func fill_slots(parent: Control):
	for slot in parent.get_children():
		var data := inventory.get_slot(slot.slot_index)
		var def := inventory.database.get_item(data.item_id)
		slot.set_slot(data, def, slot.slot_index == inventory.get_selected_slot_index(), str(slot.slot_index+1) if slot.slot_index < inventory.hotbar_slot_count else "")

func _refresh(_index := -1):
	fill_slots(bar)
	var item := inventory.get_selected_item()
	selected.text = item.display_name if item else "Empty slot"
	if active:
		active.refresh()

func _action_failed(_action, _cell, reason: int):
	var message := str(FarmingManager.Result.keys()[reason]).capitalize()
	if active and active.info:
		active.info.text = message
	else:
		_show_feedback(message)

func _show_feedback(message: String):
	if feedback:
		feedback.text = message
		timer.start(3)

func _open(action: String):
	if not player or chat.visible or lobby or not GameManager.is_gameplay_ready():
		return
	var panel := get_parent().get_node(ACTIONS[action])
	if active == panel:
		panel.close_panel()
	elif not active:
		panel.open_panel()

func _input(event):
	if lobby and event.is_action_pressed("pause_game"):
		get_viewport().set_input_as_handled()
		FarmUI.leave(get_tree())
		return
	if chat.visible or lobby or not player:
		return
	if active and (event.is_action_pressed("ui_cancel") or event.is_action_pressed("pause_game")):
		active.close_panel()
		get_viewport().set_input_as_handled()
		return
	for action in ACTIONS:
		if event.is_action_pressed(action):
			_open(action)
			get_viewport().set_input_as_handled()
			return

func _lobby():
	root.hide()
	lobby_layer = FarmUI.full(self, Control.new())
	lobby = FarmUI.card(lobby_layer, 354)
	FarmUI.label(lobby, "Farm lobby", 23)
	var host := multiplayer.is_server()
	FarmUI.label(lobby, "Both farmers must be ready   /   UDP %d" % GameManager.MULTIPLAYER_PORT if host else "The host starts once both farmers are ready", 12)
	var cards := FarmUI.row(lobby)
	cards.add_theme_constant_override("separation", 10)
	host_card = _player_card(cards, "Host", host)
	guest_card = _player_card(cards, "Guest", not host)
	_set_card(host_card, 1, false)
	_set_card(guest_card, 0, false)
	ready_button = FarmUI.button(lobby, "Ready", _toggle)
	ready_button.disabled = true
	if host:
		start_button = FarmUI.button(lobby, "Start farming", _start)
		start_button.disabled = true
	FarmUI.button(lobby, "Leave", func(): FarmUI.leave(get_tree())).grab_focus()

func _player_card(parent: Control, role: String, local: bool) -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(panel)
	var style := FarmUI.strip()
	style.bg_color = Color("ffdf99") if local else Color("f6e3bd")
	style.set_border_width_all(2)
	style.border_color = Color("ad682d") if local else Color("b9a17c")
	style.content_margin_top = 6
	style.content_margin_bottom = 6
	panel.add_theme_stylebox_override("panel", style)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 2)
	panel.add_child(column)
	FarmUI.label(column, role + ("  (you)" if local else ""), 15)
	var portrait := TextureRect.new()
	portrait.name = "Portrait"
	var frame := AtlasTexture.new()
	frame.atlas = FARMER
	frame.region = Rect2(0,0,16,24)
	portrait.texture = frame
	portrait.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	portrait.custom_minimum_size = Vector2(32,48)
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	column.add_child(portrait)
	FarmUI.label(column, "", 11).name = "Peer"
	FarmUI.label(column, "", 14).name = "State"
	return column

func _set_card(card: VBoxContainer, peer_id: int, is_ready: bool):
	if card.get_meta("peer_id", -1) == peer_id and card.get_meta("ready", false) == is_ready:
		return
	card.set_meta("peer_id", peer_id)
	card.set_meta("ready", is_ready)
	var state := card.get_node("State") as Label
	var peer := card.get_node("Peer") as Label
	var portrait := card.get_node("Portrait") as TextureRect
	if peer_id == 0:
		portrait.modulate = Color("74695967")
		peer.text = "Open slot"
		state.text = "Waiting..."
		state.add_theme_color_override("font_color", Color("744423"))
	else:
		portrait.modulate = Color.WHITE if peer_id == 1 else Color("c6e5ff")
		peer.text = "Player #%d" % peer_id
		state.text = "Ready!" if is_ready else "Connected"
		state.add_theme_color_override("font_color", Color("155433") if is_ready else Color("29496c"))

func _update_lobby():
	var host := multiplayer.is_server()
	if not host and GameManager.session_ready and guest_id == 0:
		guest_id = multiplayer.get_unique_id()
		_register.rpc_id(1)
	ready_button.disabled = not host and not GameManager.session_ready
	var mine := host_ready if host else guest_ready
	ready_button.text = "Cancel ready" if mine else "Ready"
	_set_card(host_card, 1, host_ready)
	_set_card(guest_card, guest_id, guest_ready)
	if start_button:
		start_button.disabled = not (host_ready and guest_ready and guest_id != 0)

@rpc("any_peer","reliable")
func _register():
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	if guest_id and guest_id != sender:
		_full.rpc_id(sender)
		return
	guest_id = sender
	if started:
		_begin.rpc_id(sender)
	else:
		_publish()

@rpc("authority","reliable")
func _full():
	GameManager.menu_feedback_message = "This farm already has two players."
	FarmUI.leave.call_deferred(get_tree())

func _toggle():
	if multiplayer.is_server():
		host_ready = not host_ready
		_publish()
	else:
		_vote.rpc_id(1, not guest_ready)

@rpc("any_peer","reliable")
func _vote(value: bool):
	if multiplayer.is_server() and multiplayer.get_remote_sender_id() == guest_id and lobby:
		guest_ready = value
		_publish()

func _publish():
	if guest_id:
		_state.rpc_id(guest_id, host_ready, guest_ready)

@rpc("authority","reliable")
func _state(host: bool, guest: bool):
	host_ready = host
	guest_ready = guest

func _start():
	if host_ready and guest_ready and guest_id:
		_begin.rpc_id(guest_id)
		_begin()

@rpc("authority","reliable")
func _begin():
	started = true
	if lobby:
		lobby_layer.queue_free()
		lobby = null
		player.set_input_enabled(true)
		root.show()

func _departed(id: int):
	if id == guest_id:
		guest_id = 0
		guest_ready = false
		_show_feedback("Guest disconnected")
