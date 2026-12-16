class_name DialoguePanel
extends CanvasLayer

signal message_submitted(text: String)
signal user_closed_dialogue

var log_view: RichTextLabel
var entry: LineEdit
var send: Button
var status: Label
var busy := false

func _ready():
	hide()
	var body := FarmUI.card(self, 436)
	var heading := FarmUI.row(body)
	var portrait := TextureRect.new()
	var atlas := AtlasTexture.new()
	atlas.atlas = preload("res://assets/sprites/characters/oliver_anim.png")
	atlas.region = Rect2(0,0,16,24)
	portrait.texture = atlas
	portrait.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	portrait.custom_minimum_size = Vector2(28,42)
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	heading.add_child(portrait)
	FarmUI.label(heading, "Farmer Oliver", 20)
	log_view = RichTextLabel.new()
	log_view.custom_minimum_size.y = 142
	log_view.scroll_following = true
	log_view.selection_enabled = true
	log_view.add_theme_color_override("default_color",Color("4c352c"))
	body.add_child(log_view)
	status = FarmUI.label(body, "", 12)
	var line := FarmUI.row(body)
	entry = LineEdit.new()
	entry.placeholder_text = "Ask about your farm..."
	entry.max_length = 500
	entry.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	entry.text_submitted.connect(_submit)
	line.add_child(entry)
	send = FarmUI.button(line, "Send", func(): _submit(entry.text))
	FarmUI.button(line, "Close", _dismiss)
	if get_parent().has_signal("message_appended"):
		get_parent().message_appended.connect(_append)
		get_parent().generation_state_changed.connect(func(active): busy = active)

func _process(_delta):
	if not visible:
		return
	send.disabled = busy or entry.text.strip_edges().is_empty()
	if busy:
		status.text = "Waiting for Oliver..."
	elif not multiplayer.is_server():
		status.text = "Via host  /  Replies may use built-in dialogue"
	elif get_parent().is_model_available():
		status.text = "Local AI available"
	elif get_parent().is_model_loading():
		status.text = "Loading AI  /  Built-in dialogue available"
	else:
		status.text = "Local AI unavailable  /  Using built-in dialogue"

func _submit(value: String):
	if busy or value.strip_edges().is_empty():
		return
	entry.clear()
	message_submitted.emit(value.strip_edges())
	entry.grab_focus()

func _append(role: String, message: String):
	log_view.push_color(Color("286254") if role == "player" else Color("864124"))
	log_view.add_text(("You" if role == "player" else "Oliver") + "   ")
	log_view.pop()
	log_view.add_text(message + "\n\n")

func reset_history(history: Array):
	log_view.clear()
	for line in history:
		_append(line.role, line.text)

func open_dialogue():
	reset_history(get_parent().get_history())
	show()
	FarmUI.fade_in(log_view.get_parent())
	entry.grab_focus()

func close_dialogue():
	busy = false
	entry.clear()
	hide()

func _dismiss():
	user_closed_dialogue.emit()
	close_dialogue()

func _input(event):
	if visible and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_dismiss()
