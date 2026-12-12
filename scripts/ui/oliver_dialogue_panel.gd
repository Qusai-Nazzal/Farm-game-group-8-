class_name DialoguePanel
extends CanvasLayer

signal message_submitted(text: String)
signal user_closed_dialogue

@onready var _history_label: RichTextLabel = %HistoryLabel
@onready var _input_line: LineEdit = %InputLine
@onready var _send_button: Button = %SendButton
@onready var _close_button: Button = %CloseButton
@onready var _thinking_label: Label = %ThinkingLabel

func _ready() -> void:
	visible = false
	if _send_button != null and not _send_button.pressed.is_connected(_on_send_pressed):
		_send_button.pressed.connect(_on_send_pressed)
	if _close_button != null and not _close_button.pressed.is_connected(_on_close_pressed):
		_close_button.pressed.connect(_on_close_pressed)
	if _input_line != null and not _input_line.text_submitted.is_connected(_on_input_submitted):
		_input_line.text_submitted.connect(_on_input_submitted)
	var service := get_parent()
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
	if _input_line != null:
		_input_line.grab_focus()

func close_dialogue() -> void:
	if _thinking_label != null:
		_thinking_label.visible = false
	if _input_line != null:
		if _input_line.has_focus():
			_input_line.release_focus()
		_input_line.text = ""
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
		_history_label.append_text("[color=#ffcf87]Oliver:[/color] " + escaped + "\n\n")
	else:
		_history_label.append_text("[color=#9fd8ff]You:[/color] " + escaped + "\n\n")

func _on_message_appended(role: String, text: String) -> void:
	append_message(role, text)

func _on_generation_state_changed(busy: bool) -> void:
	if _thinking_label != null:
		_thinking_label.visible = busy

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
