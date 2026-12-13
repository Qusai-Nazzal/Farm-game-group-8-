class_name CropDefinition
extends Resource

@export var crop_id: StringName = &""
@export var display_name: String = ""
@export var seed_item_id: StringName = &""
@export var yield_item_id: StringName = &""
@export var growth_days: int = 2
@export var yield_count: int = 1
@export var regrows: bool = false
@export var regrow_days: int = 0
@export var stage_atlas_coords: Array[Vector2i] = []
## F6 growing seasons (0=Spring, 1=Summer, 2=Autumn, 3=Winter).
## Empty means every season (legacy definitions).
@export var seasons: Array[int] = []

func is_in_season(season: int) -> bool:
	return seasons.is_empty() or seasons.has(season)

func is_valid() -> bool:
	return crop_id != &"" and seed_item_id != &"" and yield_item_id != &"" and growth_days >= 0 and yield_count > 0

func get_stage_count() -> int:
	if not stage_atlas_coords.is_empty():
		return stage_atlas_coords.size()
	return growth_days + 1

func get_mature_stage() -> int:
	return maxi(0, get_stage_count() - 1)

func get_stage_atlas_coord(stage: int) -> Vector2i:
	if stage_atlas_coords.is_empty():
		return Vector2i(-1, -1)
	return stage_atlas_coords[clampi(stage, 0, stage_atlas_coords.size() - 1)]
