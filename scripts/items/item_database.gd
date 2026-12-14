class_name ItemDatabase
extends Resource

@export var items: Array[ItemDefinition] = []
@export var crops: Array[CropDefinition] = []

func get_item(item_id: StringName) -> ItemDefinition:
	for item in items:
		if item != null and item.id == item_id:
			return item
	return null

func get_crop(crop_id: StringName) -> CropDefinition:
	for crop in crops:
		if crop != null and crop.crop_id == crop_id:
			return crop
	return null

func has_item(item_id: StringName) -> bool:
	return get_item(item_id) != null

func has_crop(crop_id: StringName) -> bool:
	return get_crop(crop_id) != null

func validate() -> bool:
	var valid := true
	var seen_items: Dictionary = {}
	for item in items:
		if item == null or not item.is_valid():
			push_error("ItemDatabase contains an invalid item definition.")
			valid = false
			continue
		if seen_items.has(item.id):
			push_error("ItemDatabase contains duplicate item id: %s" % item.id)
			valid = false
		seen_items[item.id] = true

	var seen_crops: Dictionary = {}
	for crop in crops:
		if crop == null or not crop.is_valid():
			push_error("ItemDatabase contains an invalid crop definition.")
			valid = false
			continue
		if seen_crops.has(crop.crop_id):
			push_error("ItemDatabase contains duplicate crop id: %s" % crop.crop_id)
			valid = false
		seen_crops[crop.crop_id] = true
		if not has_item(crop.seed_item_id):
			push_error("Crop %s references missing seed item: %s" % [crop.crop_id, crop.seed_item_id])
			valid = false
		if not has_item(crop.yield_item_id):
			push_error("Crop %s references missing yield item: %s" % [crop.crop_id, crop.yield_item_id])
			valid = false
	return valid
