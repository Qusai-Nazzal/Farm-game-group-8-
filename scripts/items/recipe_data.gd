class_name RecipeDefinition
extends Resource
## Data-driven crafting recipe (Phase 9.3). Ingredients are a plain
## item_id -> quantity dictionary; validation resolves every reference
## against the ItemDatabase so recipes stay data, never code.

@export var recipe_id: StringName = &""
@export var display_name: String = ""
@export_multiline var description: String = ""
@export var ingredients: Dictionary = {}
@export var output_item_id: StringName = &""
@export var output_quantity: int = 1
@export var category: StringName = &""

func is_valid(database: ItemDatabase) -> bool:
	if recipe_id == &"" or output_item_id == &"" or output_quantity <= 0:
		return false
	if ingredients.is_empty() or database == null:
		return false
	if database.get_item(output_item_id) == null:
		return false
	for item_id in ingredients.keys():
		if database.get_item(StringName(str(item_id))) == null:
			return false
		if int(ingredients[item_id]) <= 0:
			return false
	return true

## Ingredients as {item_id, quantity} dictionaries sorted by item id,
## so UI row construction is deterministic.
func get_ingredients() -> Array:
	var out: Array = []
	var ids: Array = ingredients.keys()
	ids.sort()
	for key in ids:
		out.append({"item_id": StringName(str(key)), "quantity": int(ingredients[key])})
	return out
