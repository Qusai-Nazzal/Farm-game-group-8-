extends CanvasLayer

@export_group("Temporary Display Data")
@export var placeholder_day: int = 1
@export var placeholder_time: String = "6:00 AM"
@export var placeholder_money: int = 100

@export_group("Gameplay References")
@export var inventory_path: NodePath = NodePath("../Farm/Player/PlayerInventory")
@export var economy_path: NodePath = NodePath("../Farm/EconomyManager")
@export var day_cycle_path: NodePath = NodePath("../Farm/DayCycleManager")
@export var farming_manager_path: NodePath = NodePath("../Farm/FarmingManager")
@export var objective_manager_path: NodePath = NodePath("../Farm/ObjectiveManager")
@export var save_service_path: NodePath = NodePath("../SaveService")
@export var oliver_path: NodePath = NodePath("../Farm/FarmerOliver")
@export var workbench_path: NodePath = NodePath("../Farm/Workbench")

@onready var _day_value: Label = %DayValue
@onready var _time_value: Label = %TimeValue
@onready var _money_value: Label = %MoneyValue
@onready var _daypart_icon: TextureRect = %DaypartIcon
@onready var _prompt_label: Label = %PromptLabel
@onready var _objective_caption: Label = %ObjectiveCaption
@onready var _objective_label: Label = %ObjectiveLabel
@onready var _money_panel: PanelContainer = $HUDRoot/MoneyPanel
@onready var _energy_fill: ColorRect = %EnergyFill
@onready var _objective_panel: PanelContainer = $HUDRoot/ObjectivePanel
@onready var _prompt_panel: PanelContainer = $HUDRoot/PromptPanel

var _hotbar_slots: Array[Node] = []
var _economy: Node
var _day_cycle: Node
var _objective_manager: Node
var _farming_manager: Node
var _save_service: Node
var _bound_inventory: Node
var _toast_stack: VBoxContainer
var _toasts: Array = []
var _daypart_textures: Dictionary = {}
var _last_money: int = 0
var _money_initialized: bool = false
var _money_panel_tween: Tween
var _money_delta_tween: Tween
var _money_delta_label: Label
var _money_delta_base_y: float = -1.0
var _objective_tween: Tween
var _prompt_accum: float = 0.0
var _prompt_text: String = ""
var _prompt_tween: Tween
var _oliver: Node
var _workbench: Node
var _weather_warning: Label

func _ready() -> void:
	_setup_toast_stack()
	_setup_money_delta()
	_setup_weather_warning()
	_daypart_textures = {
		0: load("res://assets/ui/icons/daypart_morning.png") as Texture2D,
		1: load("res://assets/ui/icons/daypart_day.png") as Texture2D,
		2: load("res://assets/ui/icons/daypart_evening.png") as Texture2D,
		3: load("res://assets/ui/icons/daypart_night.png") as Texture2D,
	}
	_find_hotbar_slots()
	_connect_state_signals()
	_connect_inventory_signals()
	if not get_tree().node_added.is_connected(_on_node_added):
		get_tree().node_added.connect(_on_node_added)
	_connect_economy_signals()
	_connect_objective_signals()
	_connect_farming_signals()
	_connect_save_signals()
	set_day(_get_initial_day())
	set_time(_get_initial_time_string())
	set_money(_get_initial_money())
	_refresh_selected_from_inventory()
	_sync_objective_from_manager()

func set_day(value: int) -> void:
	var suffix := ""
	var dc := _resolve_day_cycle()
	if dc != null and dc.has_method("weather_name") and dc.has_method("season_name"):
		suffix = "  ·  %s · %s" % [str(dc.call("weather_name")), str(dc.call("season_name"))]
	_day_value.text = "Day %d%s" % [value, suffix]
	_update_season_warning(dc)

func _setup_weather_warning() -> void:
	_weather_warning = Label.new()
	_weather_warning.offset_left = 8.0
	_weather_warning.offset_top = 92.0
	_weather_warning.offset_right = 420.0
	_weather_warning.offset_bottom = 108.0
	_weather_warning.add_theme_font_size_override("font_size", 11)
	_weather_warning.add_theme_color_override("font_color", Color(1.0, 0.85, 0.55))
	_weather_warning.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.6))
	_weather_warning.add_theme_constant_override("shadow_offset_x", 1)
	_weather_warning.add_theme_constant_override("shadow_offset_y", 1)
	_weather_warning.visible = false
	add_child(_weather_warning)

func _update_season_warning(dc: Node) -> void:
	if _weather_warning == null:
		return
	_weather_warning.visible = false
	if dc == null or not dc.has_method("get_season") or not dc.has_method("get_day_in_season"):
		return
	var remaining: int = DayCycleManager.DAYS_PER_SEASON - int(dc.call("get_day_in_season"))
	if remaining < 0 or remaining > 3:
		return
	var season_label := str(dc.call("season_name")) if dc.has_method("season_name") else "Season"
	if remaining == 0:
		_weather_warning.text = "%s ends tonight! Fruit trees go dormant." % season_label
	elif remaining == 1:
		_weather_warning.text = "%s ends tomorrow!" % season_label
	else:
		_weather_warning.text = "%s ends in %d days!" % [season_label, remaining]
	_weather_warning.visible = true

func set_time(value: String) -> void:
	_time_value.text = value
	_update_daypart_icon()

func set_money(value: int) -> void:
	_money_value.text = "%d g" % value
	if _money_initialized and value != _last_money:
		_pulse_money(value - _last_money)
	_last_money = value
	_money_initialized = true

func _update_daypart_icon() -> void:
	if _daypart_icon == null:
		return
	var day_cycle := _resolve_day_cycle()
	if day_cycle == null or not day_cycle.has_method("get_time_minutes"):
		return
	var minutes := int(day_cycle.call("get_time_minutes"))
	var bucket := 3
	if minutes >= 360 and minutes < 720:
		bucket = 0
	elif minutes >= 720 and minutes < 1080:
		bucket = 1
	elif minutes >= 1080 and minutes < 1260:
		bucket = 2
	var tex: Texture2D = _daypart_textures.get(bucket, null)
	if tex != null:
		_daypart_icon.texture = tex

func _setup_money_delta() -> void:
	_money_delta_label = Label.new()
	_money_delta_label.anchor_left = 1.0
	_money_delta_label.anchor_right = 1.0
	_money_delta_label.offset_left = -124.0
	_money_delta_label.offset_top = 58.0
	_money_delta_label.offset_right = -16.0
	_money_delta_label.offset_bottom = 76.0
	_money_delta_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_money_delta_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_money_delta_label.visible = false
	_money_delta_label.add_theme_color_override("font_color", Color(0.85, 0.6, 0.12))
	var root := get_node_or_null("HUDRoot")
	if root != null:
		root.add_child(_money_delta_label)

func _pulse_money(delta: int) -> void:
	if _money_panel != null and _money_panel.size.x > 0.0:
		_money_panel.pivot_offset = _money_panel.size / 2.0
		if _money_panel_tween != null and _money_panel_tween.is_valid():
			_money_panel_tween.kill()
		_money_panel.scale = Vector2.ONE * 1.07
		_money_panel_tween = create_tween()
		_money_panel_tween.tween_property(_money_panel, "scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	if _money_delta_label != null:
		if _money_delta_base_y < 0.0:
			_money_delta_base_y = _money_delta_label.position.y
		_money_delta_label.position.y = _money_delta_base_y
		_money_delta_label.text = "+%d g" % delta if delta > 0 else "%d g" % delta
		_money_delta_label.add_theme_color_override("font_color", Color(0.85, 0.6, 0.12) if delta > 0 else Color(0.72, 0.31, 0.24))
		_money_delta_label.modulate.a = 1.0
		_money_delta_label.visible = true
		if _money_delta_tween != null and _money_delta_tween.is_valid():
			_money_delta_tween.kill()
		_money_delta_tween = create_tween()
		_money_delta_tween.set_parallel(true)
		_money_delta_tween.tween_property(_money_delta_label, "position:y", _money_delta_base_y - 14.0, 0.9)
		_money_delta_tween.tween_property(_money_delta_label, "modulate:a", 0.0, 0.9).set_delay(0.15)
		_money_delta_tween.set_parallel(false)
		_money_delta_tween.tween_callback(func() -> void: _money_delta_label.visible = false)

func _process(delta: float) -> void:
	_prompt_accum += delta
	if _prompt_accum >= 0.1:
		_prompt_accum = 0.0
		_update_prompt()
		_update_energy_bar()

func _update_energy_bar() -> void:
	if _energy_fill == null:
		return
	var player := GameManager.get_local_player()
	var energy_val: int = Player.MAX_ENERGY
	if player != null:
		var e = player.get("energy")
		if e != null:
			energy_val = int(e)
	var frac := clampf(float(energy_val) / float(Player.MAX_ENERGY), 0.0, 1.0)
	_energy_fill.scale.x = frac
	if frac < 0.3:
		_energy_fill.color = Color(0.85, 0.35, 0.25)
	elif frac < 0.6:
		_energy_fill.color = Color(0.92, 0.65, 0.25)
	else:
		_energy_fill.color = Color(0.435, 0.749, 0.29)

func _update_prompt() -> void:
	var text := ""
	var player := GameManager.get_local_player()
	if player != null and _player_input_enabled(player):
		var manager := _resolve_farming_manager()
		if manager != null and manager.has_method("can_harvest_at_target") and bool(manager.call("can_harvest_at_target", player)):
			text = "[E] Harvest"
		else:
			var oliver := _resolve_oliver()
			if oliver != null and oliver.has_method("can_talk_to_local_player") and bool(oliver.call("can_talk_to_local_player")):
				text = "[E] Talk to Oliver"
			else:
				var bench := _resolve_workbench()
				if bench != null and bench.has_method("can_use_to_local_player") and bool(bench.call("can_use_to_local_player")):
					text = "[E] Craft"
				elif manager != null and manager.has_method("can_pick_fruit_at_target") and bool(manager.call("can_pick_fruit_at_target", player)):
					text = "[E] Pick Fruit"
				elif _animal_interact_prompt(manager) != "":
					text = _animal_interact_prompt(manager)
				elif player.has_method("get_prop_prompt"):
					text = str(player.call("get_prop_prompt"))
	_set_prompt_text(text)

func _player_input_enabled(player: Node) -> bool:
	var enabled = player.get("input_enabled")
	return enabled == null or bool(enabled)

func _resolve_oliver() -> Node:
	if _oliver == null and not oliver_path.is_empty():
		_oliver = get_node_or_null(oliver_path)
	return _oliver

func _animal_interact_prompt(manager: Node) -> String:
	if manager == null or manager.get_parent() == null:
		return ""
	var animals := manager.get_parent().get_node_or_null("AnimalManager")
	if animals == null or not animals.has_method("get_interact_prompt"):
		return ""
	return str(animals.call("get_interact_prompt", GameManager.get_local_player()))

func _resolve_workbench() -> Node:
	if _workbench == null and not workbench_path.is_empty():
		_workbench = get_node_or_null(workbench_path)
	return _workbench

func _set_prompt_text(text: String) -> void:
	if text == _prompt_text:
		return
	_prompt_text = text
	if _prompt_panel == null or _prompt_label == null:
		return
	if _prompt_tween != null and _prompt_tween.is_valid():
		_prompt_tween.kill()
	if text.is_empty():
		_prompt_tween = create_tween()
		_prompt_tween.tween_property(_prompt_panel, "modulate:a", 0.0, 0.1)
		_prompt_tween.tween_callback(func() -> void: _prompt_panel.visible = false)
	else:
		_prompt_label.text = text
		_prompt_panel.visible = true
		_prompt_panel.modulate.a = 0.0
		_prompt_tween = create_tween()
		_prompt_tween.tween_property(_prompt_panel, "modulate:a", 1.0, 0.12)

func _connect_state_signals() -> void:
	if not SignalBus.day_changed.is_connected(set_day):
		SignalBus.day_changed.connect(set_day)
	if not SignalBus.time_changed.is_connected(set_time):
		SignalBus.time_changed.connect(set_time)
	if not SignalBus.money_changed.is_connected(set_money):
		SignalBus.money_changed.connect(set_money)
	if not SignalBus.inventory_updated.is_connected(_refresh_selected_from_inventory):
		SignalBus.inventory_updated.connect(_refresh_selected_from_inventory)

func _connect_inventory_signals() -> void:
	_bind_inventory_signals()

func _bind_inventory_signals() -> void:
	var inventory := _get_inventory()
	if inventory == _bound_inventory:
		return
	if _bound_inventory != null and is_instance_valid(_bound_inventory):
		var old_selected := Callable(self, "_on_inventory_selected_slot_changed")
		if _bound_inventory.is_connected("selected_slot_changed", old_selected):
			_bound_inventory.disconnect("selected_slot_changed", old_selected)
		var old_changed := Callable(self, "_refresh_selected_from_inventory")
		if _bound_inventory.is_connected("inventory_changed", old_changed):
			_bound_inventory.disconnect("inventory_changed", old_changed)
	_bound_inventory = inventory
	if inventory == null:
		return
	if inventory.has_signal("selected_slot_changed"):
		var selected_callable := Callable(self, "_on_inventory_selected_slot_changed")
		if not inventory.is_connected("selected_slot_changed", selected_callable):
			inventory.connect("selected_slot_changed", selected_callable)
	if inventory.has_signal("inventory_changed"):
		var changed_callable := Callable(self, "_refresh_selected_from_inventory")
		if not inventory.is_connected("inventory_changed", changed_callable):
			inventory.connect("inventory_changed", changed_callable)

func _on_node_added(node: Node) -> void:
	if node is Player:
		# Player._ready (which joins the local_player group) runs after
		# node_added; rebind next frame when group resolution is valid.
		await get_tree().process_frame
		if not is_inside_tree():
			return
		_bind_inventory_signals()
		_refresh_selected_from_inventory()

func _connect_economy_signals() -> void:
	_economy = get_node_or_null(economy_path) if not economy_path.is_empty() else null
	if _economy != null and _economy.has_signal("money_changed"):
		var money_callable := Callable(self, "set_money")
		if not _economy.is_connected("money_changed", money_callable):
			_economy.connect("money_changed", money_callable)

func _get_initial_money() -> int:
	if _economy != null and _economy.has_method("get_money"):
		return int(_economy.call("get_money"))
	if economy_path.is_empty():
		return placeholder_money
	var economy := get_node_or_null(economy_path)
	if economy != null and economy.has_method("get_money"):
		_economy = economy
		return int(economy.call("get_money"))
	return placeholder_money

func _get_initial_day() -> int:
	var day_cycle := _resolve_day_cycle()
	if day_cycle != null and day_cycle.has_method("get_day"):
		return int(day_cycle.call("get_day"))
	return placeholder_day

func _get_initial_time_string() -> String:
	var day_cycle := _resolve_day_cycle()
	if day_cycle != null and day_cycle.has_method("get_time_string"):
		return str(day_cycle.call("get_time_string"))
	return placeholder_time

func _resolve_day_cycle() -> Node:
	if _day_cycle == null and not day_cycle_path.is_empty():
		_day_cycle = get_node_or_null(day_cycle_path)
	return _day_cycle

func _setup_toast_stack() -> void:
	_toast_stack = get_node_or_null("HUDRoot/FeedbackPanel") as VBoxContainer

func _show_toast(text: String, icon_path: String) -> void:
	if _toast_stack == null:
		return
	for entry in _toasts:
		var existing_label: Label = entry.get("label", null)
		if existing_label != null and existing_label.text == text:
			var existing_timer: Timer = entry.get("timer", null)
			if existing_timer != null:
				existing_timer.start()
			return
	while _toasts.size() >= 3:
		_remove_toast_now(_toasts[0])
	var panel := PanelContainer.new()
	panel.theme_type_variation = &"Card"
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 6)
	panel.add_child(row)
	if not icon_path.is_empty():
		var tr := TextureRect.new()
		tr.texture = load(icon_path) as Texture2D
		tr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.custom_minimum_size = Vector2(16, 16)
		tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(tr)
	var label := Label.new()
	label.text = text
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(label)
	_toast_stack.add_child(panel)
	panel.modulate.a = 0.0
	var tw := create_tween()
	tw.tween_property(panel, "modulate:a", 1.0, 0.15)
	var timer := Timer.new()
	timer.one_shot = true
	timer.wait_time = 2.6
	timer.timeout.connect(_dismiss_toast.bind(panel))
	add_child(timer)
	timer.start()
	_toasts.append({"panel": panel, "label": label, "timer": timer})

func _dismiss_toast(panel: PanelContainer) -> void:
	for entry in _toasts:
		if entry.get("panel", null) == panel:
			var tw := create_tween()
			tw.tween_property(panel, "modulate:a", 0.0, 0.22)
			tw.tween_callback(_remove_toast_now.bind(entry))
			return

func _remove_toast_now(entry: Dictionary) -> void:
	_toasts.erase(entry)
	var timer: Timer = entry.get("timer", null)
	if timer != null and is_instance_valid(timer):
		timer.stop()
		timer.queue_free()
	var panel: PanelContainer = entry.get("panel", null)
	if panel != null and is_instance_valid(panel):
		panel.queue_free()

func _connect_farming_signals() -> void:
	var manager := _resolve_farming_manager()
	if manager == null:
		return
	if manager.has_signal("action_completed"):
		var completed_callable := Callable(self, "_on_farming_action_completed")
		if not manager.is_connected("action_completed", completed_callable):
			manager.connect("action_completed", completed_callable)
	if manager.has_signal("action_failed"):
		var failed_callable := Callable(self, "_on_farming_action_failed")
		if not manager.is_connected("action_failed", failed_callable):
			manager.connect("action_failed", failed_callable)

func _connect_save_signals() -> void:
	if save_service_path.is_empty():
		return
	_save_service = get_node_or_null(save_service_path)
	if _save_service != null and _save_service.has_signal("save_load_failed"):
		var failed_callable := Callable(self, "_on_save_load_failed")
		if not _save_service.is_connected("save_load_failed", failed_callable):
			_save_service.connect("save_load_failed", failed_callable)

func _on_save_load_failed() -> void:
	_show_feedback("Save could not be loaded")

func _resolve_farming_manager() -> Node:
	if _farming_manager == null and not farming_manager_path.is_empty():
		_farming_manager = get_node_or_null(farming_manager_path)
	return _farming_manager

func _on_farming_action_completed(action: StringName, _cell: Vector2i) -> void:
	match action:
		FarmingManager.ACTION_TILL:
			_show_toast("Soil prepared", "res://assets/ui/icons/hoe.png")
		FarmingManager.ACTION_PLANT:
			_show_toast("Seeds planted", "res://assets/ui/icons/seed_bag.png")
		FarmingManager.ACTION_WATER:
			_show_toast("Crop watered", "res://assets/ui/icons/watering_can.png")
		FarmingManager.ACTION_HARVEST:
			_show_toast("Crop harvested", "")

func _on_farming_action_failed(action: StringName, _cell: Vector2i, reason: int) -> void:
	if action == FarmingManager.ACTION_BUY or action == FarmingManager.ACTION_SELL:
		return
	_show_feedback(_failure_message(action, reason))

func _failure_message(action: StringName, reason: int) -> String:
	match reason:
		FarmingManager.Result.OUT_OF_BOUNDS:
			return "Out of bounds"
		FarmingManager.Result.NOT_FARMABLE:
			match action:
				FarmingManager.ACTION_TILL:
					return "Cannot till here"
				FarmingManager.ACTION_PLANT:
					return "Cannot plant here"
				FarmingManager.ACTION_WATER:
					return "Cannot water here"
				FarmingManager.ACTION_HARVEST:
					return "No crop here"
				_:
					return "Cannot do that"
		FarmingManager.Result.NOT_TILLED:
			return "Soil is not tilled"
		FarmingManager.Result.ALREADY_TILLED:
			return "Soil already prepared"
		FarmingManager.Result.CELL_OCCUPIED:
			return "Already planted"
		FarmingManager.Result.NO_CROP:
			return "No crop here"
		FarmingManager.Result.NOT_MATURE:
			return "Crop is not ready yet"
		FarmingManager.Result.ALREADY_WATERED:
			return "Already watered"
		FarmingManager.Result.INVALID_CROP:
			return "Invalid crop"
		FarmingManager.Result.INVALID_ACTOR:
			return "Action failed"
		FarmingManager.Result.OUT_OF_REACH:
			return "Out of reach"
		FarmingManager.Result.MISSING_ITEM:
			match action:
				FarmingManager.ACTION_TILL:
					return "Select the hoe"
				FarmingManager.ACTION_PLANT:
					return "Select seeds first"
				FarmingManager.ACTION_WATER:
					return "Select the watering can"
				_:
					return "Missing item"
		FarmingManager.Result.INVENTORY_FULL:
			return "Inventory is full"
		FarmingManager.Result.EXHAUSTED:
			return "Too tired — eat or sleep"
		FarmingManager.Result.FULL:
			return "Too full to eat"
		FarmingManager.Result.WRONG_TOOL:
			return "Wrong tool selected"
		FarmingManager.Result.NO_SELECTED_ITEM:
			return "Select an item first"
		_:
			return "Action failed"

func _show_feedback(text: String) -> void:
	_show_toast(text, "")

func _connect_objective_signals() -> void:
	var manager := _resolve_objective_manager()
	if manager == null:
		return
	if manager.has_signal("objective_progress_changed"):
		var progress_callable := Callable(self, "_on_objective_progress_changed")
		if not manager.is_connected("objective_progress_changed", progress_callable):
			manager.connect("objective_progress_changed", progress_callable)
	if manager.has_signal("objective_completed"):
		var completed_callable := Callable(self, "_on_objective_completed")
		if not manager.is_connected("objective_completed", completed_callable):
			manager.connect("objective_completed", completed_callable)

func _resolve_objective_manager() -> Node:
	if _objective_manager == null and not objective_manager_path.is_empty():
		_objective_manager = get_node_or_null(objective_manager_path)
	return _objective_manager

func _sync_objective_from_manager() -> void:
	var manager := _resolve_objective_manager()
	if manager == null or not manager.has_method("get_progress_text"):
		_objective_caption.text = "OBJECTIVE"
		_objective_label.text = "Harvest crops: 0 / 5"
		return
	var progress_text := str(manager.call("get_progress_text"))
	var completed := false
	var reward_money := 0
	if manager.has_method("is_completed"):
		completed = bool(manager.call("is_completed"))
	if manager.has_method("get_reward_money"):
		reward_money = int(manager.call("get_reward_money"))
	if completed:
		_objective_caption.text = "COMPLETE"
		_objective_label.text = "%s +%dg" % [progress_text, reward_money]
	else:
		_objective_caption.text = "OBJECTIVE"
		_objective_label.text = progress_text

func _on_objective_progress_changed(_objective_id: StringName, _current: int, _target: int) -> void:
	_sync_objective_from_manager()

func _on_objective_completed(_objective_id: StringName, reward_money: int) -> void:
	_sync_objective_from_manager()
	_show_toast("Objective complete! +%d g" % reward_money, "res://assets/ui/icons/coin.png")
	if _objective_panel != null and _objective_panel.size.x > 0.0:
		_objective_panel.pivot_offset = _objective_panel.size / 2.0
		if _objective_tween != null and _objective_tween.is_valid():
			_objective_tween.kill()
		_objective_panel.scale = Vector2.ONE * 1.06
		_objective_tween = create_tween()
		_objective_tween.tween_property(_objective_panel, "scale", Vector2.ONE, 0.3).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)

func _on_inventory_selected_slot_changed(_slot_index: int) -> void:
	_refresh_selected_from_inventory()

func _refresh_selected_from_inventory() -> void:
	var inventory := _get_inventory()
	if inventory == null:
		_refresh_hotbar(null, [], -1)
		return

	var selected_index := -1
	var hotbar_snapshot: Array = []
	if inventory.has_method("get_hotbar_snapshot"):
		hotbar_snapshot = inventory.call("get_hotbar_snapshot")
	if inventory.has_method("get_selected_slot_index"):
		selected_index = int(inventory.call("get_selected_slot_index"))

	_refresh_hotbar(inventory, hotbar_snapshot, selected_index)

func _refresh_hotbar(inventory: Node, hotbar_snapshot: Array, selected_index: int) -> void:
	if _hotbar_slots.is_empty():
		_find_hotbar_slots()
	var database = inventory.get("database") if inventory != null else null
	for index in _hotbar_slots.size():
		var slot_node := _hotbar_slots[index]
		var snapshot: Dictionary = {"item_id": &"", "quantity": 0}
		if index < hotbar_snapshot.size() and hotbar_snapshot[index] is Dictionary:
			snapshot = hotbar_snapshot[index]
		var item_id := StringName(snapshot.get("item_id", &""))
		var definition = null
		if database != null and database.has_method("get_item"):
			definition = database.call("get_item", item_id)
		slot_node.call("set_slot", snapshot, definition, index == selected_index, str(index + 1))

func _find_hotbar_slots() -> void:
	_hotbar_slots.clear()
	var row := get_node_or_null("HUDRoot/HotbarPanel/HotbarMargin/HotbarRow") as Node
	if row == null:
		return
	for child in row.get_children():
		if child.has_method("set_slot"):
			_hotbar_slots.append(child)
			if child.has_signal("slot_clicked"):
				var clicked := Callable(self, "_on_hotbar_slot_clicked")
				if not child.is_connected("slot_clicked", clicked):
					child.connect("slot_clicked", clicked)

func _on_hotbar_slot_clicked(slot_index: int) -> void:
	var player := GameManager.get_local_player()
	if player != null and not bool(player.get("input_enabled")):
		# A modal (inventory/shop/pause/dialogue/day summary) owns input.
		return
	if player != null and player.has_method("request_select_slot"):
		player.call("request_select_slot", slot_index)
		return
	var inventory := _get_inventory()
	if inventory != null and inventory.has_method("select_hotbar_slot"):
		inventory.call("select_hotbar_slot", slot_index)

func _get_inventory() -> Node:
	var local_player := GameManager.get_local_player()
	if local_player != null:
		var inventory := local_player.get_node_or_null("PlayerInventory")
		if inventory != null:
			return inventory
	if inventory_path.is_empty():
		return null
	return get_node_or_null(inventory_path)
