class_name DialoguePanel
extends CanvasLayer

signal message_submitted(text: String)
signal user_closed_dialogue

@onready var _history_label: RichTextLabel = %HistoryLabel
@onready var _input_line: LineEdit = %InputLine
@onready var _send_button: Button = %SendButton
@onready var _close_button: Button = %CloseButton
@onready var _thinking_label: Label = %ThinkingLabel
@onready var _status_label: Label = %StatusLabel
@onready var _panel: PanelContainer = $Root/Panel

var _service: Node
var _fade_tween: Tween
var _status_tween: Tween

func _ready() -> void:
	visible = false
	if _send_button != null and not _send_button.pressed.is_connected(_on_send_pressed):
		_send_button.pressed.connect(_on_send_pressed)
	if _close_button != null and not _close_button.pressed.is_connected(_on_close_pressed):
		_close_button.pressed.connect(_on_close_pressed)
	if _input_line != null and not _input_line.text_submitted.is_connected(_on_input_submitted):
		_input_line.text_submitted.connect(_on_input_submitted)
	_service = get_parent()
	var service := _service
	if service != null and service.has_signal("message_appended"):
		var callable := Callable(self, "_on_message_appended")
		if not service.is_connected("message_appended", callable):
			service.connect("message_appended", callable)
	if service != null and service.has_signal("generation_state_changed"):
		var gen_callable := Callable(self, "_on_generation_state_changed")
		if not service.is_connected("generation_state_changed", gen_callable):
			service.connect("generation_state_changed", gen_callable)

func open_dialogue() -> void:
	visible = true
	if _panel != null:
		if _fade_tween != null and _fade_tween.is_valid():
			_fade_tween.kill()
		_panel.modulate.a = 0.0
		_fade_tween = create_tween()
		_fade_tween.tween_property(_panel, "modulate:a", 1.0, 0.16).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	if _input_line != null:
		_input_line.grab_focus()

func close_dialogue() -> void:
	if _thinking_label != null:
		_thinking_label.visible = false
	if _input_line != null:
		if _input_line.has_focus():
			_input_line.release_focus()
		_input_line.text = ""
	if _panel != null and is_inside_tree():
		if _fade_tween != null and _fade_tween.is_valid():
			_fade_tween.kill()
		_fade_tween = create_tween()
		_fade_tween.tween_property(_panel, "modulate:a", 0.0, 0.12)
		_fade_tween.tween_callback(func() -> void: visible = false)
	else:
		visible = false

func reset_history(entries: Array) -> void:
	if _history_label == null:
		return
	_history_label.text = ""
	for entry in entries:
		append_message(str(entry.get("role", "")), str(entry.get("text", "")))

func append_message(role: String, text: String) -> void:
	if _history_label == null:
		return
	var escaped := text.replace("[", "\\[")
	if role == "oliver":
		_history_label.append_text("[color=#a8742c]Oliver:[/color] " + escaped + "\n\n")
	else:
		_history_label.append_text("[color=#9fd8ff]You:[/color] " + escaped + "\n\n")

func _on_message_appended(role: String, text: String) -> void:
	append_message(role, text)

func _on_generation_state_changed(busy: bool) -> void:
	if _thinking_label != null:
		_thinking_label.visible = busy
	if busy:
		if _status_label != null:
			_status_label.visible = false
	else:
		_update_status_note()

func _update_status_note() -> void:
	if _status_label == null or _service == null:
		return
	# Clients never load the model; the host's generation state drives
	# their thinking label, and no offline note applies to them.
	if GameManager.current_mode == GameManager.GameMode.COOP_CLIENT:
		return
	if not _service.has_method("is_model_available") or bool(_service.call("is_model_available")):
		return
	var loading := _service.has_method("is_model_loading") and bool(_service.call("is_model_loading"))
	_show_status("Oliver is warming up..." if loading else "Offline - Oliver answers from memory")

func _show_status(text: String) -> void:
	if _status_label == null:
		return
	_status_label.text = text
	_status_label.visible = true
	_status_label.modulate.a = 1.0
	if _status_tween != null and _status_tween.is_valid():
		_status_tween.kill()
	_status_tween = create_tween()
	_status_tween.tween_interval(2.2)
	_status_tween.tween_property(_status_label, "modulate:a", 0.0, 0.4)
	_status_tween.tween_callback(func() -> void: _status_label.visible = false)

func _on_send_pressed() -> void:
	_handle_submit()

func _on_input_submitted(_text: String) -> void:
	_handle_submit()

func _handle_submit() -> void:
	if _input_line == null:
		return
	var trimmed := _input_line.text.strip_edges()
	if trimmed.is_empty():
		return
	_input_line.text = ""
	message_submitted.emit(trimmed)
	_input_line.grab_focus()

func _on_close_pressed() -> void:
	user_closed_dialogue.emit()

func _input(event: InputEvent) -> void:
	# _input runs before GUI handling, so Esc closes in one press even
	# while the LineEdit has focus (which would otherwise consume it).
	if visible and (event.is_action_pressed("pause_game") or event.is_action_pressed("ui_cancel")):
		user_closed_dialogue.emit()
		get_viewport().set_input_as_handled()
