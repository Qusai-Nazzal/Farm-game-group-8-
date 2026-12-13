class_name ObjectiveDefinition
extends Resource

@export var objective_id: StringName = &""
@export var display_name: String = ""
@export_multiline var description: String = ""
@export var action: StringName = &"harvest"
@export var crop_id: StringName = &""
## Optional item filter for sell/craft objectives (empty = any item).
@export var item_id: StringName = &""
@export var target_count: int = 1
@export var reward_money: int = 0

const ACTIONS: Array[StringName] = [&"harvest", &"sell", &"craft", &"earn", &"collect"]

func is_valid() -> bool:
	return objective_id != &"" and ACTIONS.has(action) and target_count > 0 and reward_money >= 0

func matches_crop(test_crop_id: StringName) -> bool:
	return crop_id == &"" or crop_id == test_crop_id

func matches_item(test_item_id: StringName) -> bool:
	return item_id == &"" or item_id == test_item_id
