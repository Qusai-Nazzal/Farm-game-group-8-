extends Node2D

func _ready():
	$"../FarmingManager".action_completed.connect(_sparkle)

func _sparkle(_action, cell):
	var spark := Polygon2D.new()
	spark.polygon = PackedVector2Array([Vector2(0,-4), Vector2(2,0), Vector2(0,4), Vector2(-2,0)])
	spark.position = Vector2(cell) * Constants.TILE_SIZE + Vector2(8, 4)
	spark.color = Color("ffdf76")
	add_child(spark)
	var tween := spark.create_tween()
	tween.tween_property(spark, "position:y", spark.position.y - 12, 0.35)
	tween.parallel().tween_property(spark, "modulate:a", 0.0, 0.35)
	tween.tween_callback(spark.queue_free)
