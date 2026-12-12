class_name ItemDefinition
extends Resource

enum Category {
	SEED,
	CROP,
	TOOL,
	MATERIAL,
	OTHER,
}

enum ToolType {
	NONE,
	HOE,
	WATERING_CAN,
	HAND,
}

@export var id: StringName = &""
@export var display_name: String = ""
@export_multiline var description: String = ""
@export var icon: Texture2D
@export var category: Category = Category.OTHER
@export var tool_type: ToolType = ToolType.NONE
@export var max_stack: int = 1
@export var buy_price: int = -1
@export var sell_price: int = -1
## Tool upgrade tier (0 = baseline). Static definition data only, so
## existing saves/resources stay compatible without schema changes.
@export var tier: int = 0

func is_valid() -> bool:
	return id != &"" and max_stack > 0 and tier >= 0

func is_tool() -> bool:
	return category == Category.TOOL and tool_type != ToolType.NONE
