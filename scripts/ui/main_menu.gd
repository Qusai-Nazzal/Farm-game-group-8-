extends Control

const FARM := "res://scenes/main/Main.tscn"
# The draw list stores RIDs. Keep the textures alive after _draw returns.
const OAK = preload("res://assets/sprites/farm/tree_oak_large.png")
const BLOSSOM = preload("res://assets/sprites/farm/tree_round_blossom.png")
const PINE = preload("res://assets/sprites/farm/tree_pine_large.png")
const HOUSE = preload("res://assets/sprites/farm/inn.png")
const FENCE = preload("res://assets/sprites/farm/fence_h.png")
const HEN = preload("res://assets/sprites/farm/chicken_idle_left.png")
const SUNLIGHT := Color("fff2bc")
var body: VBoxContainer
var status: Label
var connecting := false
var loading := false
var page := "home"
var target_ip := ""
var pending_farm: PackedScene
var timeout: Timer

func _ready():
	add_child(FarmUI.SOUND.new())
	texture_filter = TEXTURE_FILTER_NEAREST
	var split := HBoxContainer.new()
	FarmUI.full(self, split)
	var title := CenterContainer.new()
	title.size_flags_vertical = SIZE_SHRINK_BEGIN
	title.custom_minimum_size.y = 228
	title.size_flags_horizontal = SIZE_EXPAND_FILL
	split.add_child(title)
	var logo := VBoxContainer.new()
	title.add_child(logo)
	logo.add_theme_constant_override("separation", 0)
	FarmUI.label(logo, "G R O U P    8", 12)
	var heading := FarmUI.label(logo, "Farm Game", 43)
	heading.add_theme_color_override("font_color", Color("234739"))
	heading.add_theme_color_override("font_outline_color", SUNLIGHT)
	heading.add_theme_constant_override("outline_size", 6)
	FarmUI.label(logo, "Grow together", 15)
	var side := Control.new()
	side.size_flags_horizontal = SIZE_EXPAND_FILL
	side.custom_minimum_size.x = 290
	split.add_child(side)
	body = FarmUI.card(side, 236, false)
	body.add_theme_constant_override("separation", 8)
	GameManager.connection_succeeded.connect(_connected)
	GameManager.connection_failed.connect(_failed)
	timeout = Timer.new()
	timeout.one_shot = true
	add_child(timeout)
	timeout.timeout.connect(_failed)
	_home()

func _draw():
	draw_set_transform(Vector2.ZERO, 0, size / Vector2(640, 360))
	for i in 24:
		draw_rect(Rect2(0, i*9, 640, 9), Color("f48f72").lerp(Color("ffe5a9"), i/23.0))
	draw_circle(Vector2(266, 63), 32, SUNLIGHT)
	for cloud in [Vector2(-18,48), Vector2(179,28), Vector2(280,76), Vector2(545,41)]:
		for part in [Rect2(0,0,84,6),Rect2(10,-6,57,6),Rect2(21,-12,25,6)]:
			draw_rect(Rect2(cloud + part.position, part.size), Color("fff2c6ca"))
	for bird in [Vector2(54,68),Vector2(67,61),Vector2(309,115)]:
		for i in 5:
			draw_rect(Rect2(bird + Vector2(i*2, 4-abs(i-2)*2), Vector2(2,2)),Color("804d40"))

	# Stepped hills, orchard and field rows on the project's logical canvas.
	var hills := [Color("c7c16b"),Color("89ad5c"),Color("588950")]
	for layer in 3:
		for x in range(0,640,5):
			var y := 200 + 18*layer + roundf(4*sin(x*0.023 + layer*2))*3
			draw_rect(Rect2(x,y,5,360-y),hills[layer])
	for x in range(0,640,32):
		draw_texture_rect(PINE,Rect2(x,202 + 7*sin(x),28,42),false)
	draw_rect(Rect2(0,239,640,121),Color("9bb951"))
	for i in 41:
		var width: int = 18 + i
		var center: int = 145 + roundi(sin(i*0.12)*18) + i
		draw_rect(Rect2(center-width,239+i*3,width*2,3),Color("efbd75"))
	for x in range(0,640,24):
		if x < 115 or x > 178:
			draw_texture_rect(FENCE,Rect2(x,242,24,24),false)
	draw_texture_rect(OAK, Rect2(-18,154,82,123),false)
	draw_texture_rect(BLOSSOM,Rect2(208,182,60,90),false)
	draw_texture_rect(PINE,Rect2(566,164,94,141),false)
	draw_rect(Rect2(162,179,11,28), Color("994939"))
	draw_texture_rect(HOUSE,Rect2(100,167,90,90),false)
	draw_texture_rect_region(HEN,Rect2(86,268,32,32),Rect2(0,0,16,16))
	draw_texture_rect_region(HEN,Rect2(65,283,22,22),Rect2(16,0,16,16))
	for i in 3:
		draw_rect(Rect2(224+i*12,289+i*24,416,16),Color("946039"))
		for x in range(236+i*12,640,22):
			_sprout(Vector2(x,294+i*24),i)
	for i in 38:
		_sprout(Vector2((i*43)%115,308+(i*17)%52),i%3)

func _sprout(at: Vector2, kind: int):
	draw_rect(Rect2(at,Vector2(3,8)),Color("365934"))
	draw_rect(Rect2(at+Vector2(-5,0),Vector2(6,4)),Color("48753c"))
	draw_rect(Rect2(at+Vector2(2,-3),Vector2(6,5)),Color("6d9736"))
	draw_rect(Rect2(at+Vector2(-1,-6),Vector2(5,5)),[Color("ffc444"),Color("e55631"),SUNLIGHT][kind])

func _notification(what):
	if what == NOTIFICATION_RESIZED:
		queue_redraw()

func _home():
	timeout.stop()
	if connecting:
		GameManager.disconnect_network()
	pending_farm = null
	target_ip = ""
	connecting = false
	page = "home"
	FarmUI.clear(body)
	FarmUI.label(body, "Welcome home", 23)
	FarmUI.button(body, "New Game  /  Single Player", _play).grab_focus()
	FarmUI.button(body, "Continue", _continue).disabled = not FileAccess.file_exists(SaveService.DEFAULT_SAVE_PATH)
	FarmUI.button(body, "Multiplayer", _network)
	FarmUI.button(body, "Settings", func():
		page = "settings"
		FarmUI.clear(body)
		FarmUI.settings(body, _home))
	FarmUI.button(body, "Exit", get_tree().quit)
	status = FarmUI.label(body, GameManager.menu_feedback_message, 12)
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status.visible = not status.text.is_empty()
	GameManager.menu_feedback_message = ""

func _continue():
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(SaveService.DEFAULT_SAVE_PATH)) != OK or not json.data is Dictionary:
		status.show()
		status.text = "Unable to read this save."
		return
	if json.data.get("mode","") == SaveService.MODE_MULTIPLAYER:
		_host(true)
	else:
		GameManager.pending_load = true
		_play()

func _network():
	page = "network"
	FarmUI.clear(body)
	FarmUI.label(body, "Two-player farm", 21)
	FarmUI.label(body, "Play on the same network   /   UDP %d" % GameManager.MULTIPLAYER_PORT, 12)
	FarmUI.button(body, "Host Game", _host).grab_focus()
	FarmUI.label(body, "Join with a host IP", 13)
	var address := LineEdit.new()
	address.placeholder_text = "Host IP address"
	address.text = GameManager.DEFAULT_SERVER_ADDRESS
	body.add_child(address)
	address.text_submitted.connect(_join)
	FarmUI.button(body, "Join Game", func(): _join(address.text))
	FarmUI.button(body, "Back", _home)
	status = FarmUI.label(body, "", 12)

func _host(resume := false):
	if connecting:
		return
	var err := GameManager.start_host()
	if err != OK:
		status.show()
		status.text = error_string(err)
		return
	GameManager.pending_load = resume
	_play()

func _join(address: String):
	if connecting:
		return
	if loading:
		return
	if not address.strip_edges().is_valid_ip_address():
		status.text = "Enter a valid host IP address."
		return
	target_ip = address.strip_edges()
	connecting = true
	_play()

func _play():
	if loading:
		return
	loading = true
	status.show()
	status.text = "Loading farm..."
	for node in body.get_children():
		if node is Button:
			node.disabled = true
	if GameManager.is_multiplayer_session_active():
		GameManager.set_meta("show_lobby", true)
	if ResourceLoader.load_threaded_request(FARM) != OK:
		_abort()

func _process(_delta):
	if not loading:
		return
	match ResourceLoader.load_threaded_get_status(FARM):
		ResourceLoader.THREAD_LOAD_LOADED:
			loading = false
			var packed := ResourceLoader.load_threaded_get(FARM) as PackedScene
			# Finish loading before ENet connects, so replication never waits on disk.
			if connecting:
				pending_farm = packed
				var err := GameManager.start_client(target_ip)
				if err != OK:
					_home()
					status.show()
					status.text = error_string(err)
					return
				status.text = "Connecting..."
				FarmUI.button(body, "Cancel", _home).grab_focus()
				timeout.start(12)
				return
			if get_tree().change_scene_to_packed(packed) != OK:
				_abort()
		ResourceLoader.THREAD_LOAD_FAILED, ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
			_abort()

func _connected():
	if not connecting:
		return
	timeout.stop()
	connecting = false
	GameManager.set_meta("show_lobby", true)
	if get_tree().change_scene_to_packed(pending_farm) != OK:
		_abort()

func _failed():
	_home()
	status.show()
	status.text = "Unable to connect. Check IP and host."

func _abort():
	loading = false
	GameManager.set_meta("show_lobby", false)
	GameManager.disconnect_network()
	_home()
	status.show()
	status.text = "Farm could not load."

func _unhandled_input(event):
	if event.is_action_pressed("ui_cancel") and page != "home" and not loading:
		_home()
