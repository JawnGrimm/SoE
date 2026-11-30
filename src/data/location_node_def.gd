@tool
class_name LocationNodeDef
extends Resource

@export var id: StringName = &""
@export var display_name: String = ""
@export var position: Vector2 = Vector2.ZERO
@export var map_coords: Vector2 = Vector2.ZERO
@export var size: Vector2 = Vector2.ZERO
@export var tags: Array[String] = []


func has_valid_map_coords() -> bool:
	var x_is_normalized: bool = map_coords.x >= 0.0 and map_coords.x <= 1.0
	var y_is_normalized: bool = map_coords.y >= 0.0 and map_coords.y <= 1.0
	return x_is_normalized and y_is_normalized
