@tool
class_name LocationNodeDef
extends LocationNodeData

@export var display_name: String:
	set(value):
		_display_name = value
		title = value
	get:
		return _display_name

@export var map_coords: Vector2 = Vector2.ZERO
@export var aliases: PackedStringArray = PackedStringArray()

var _display_name: String = ""


func has_valid_map_coords() -> bool:
	var x_is_normalized: bool = map_coords.x >= 0.0 and map_coords.x <= 1.0
	var y_is_normalized: bool = map_coords.y >= 0.0 and map_coords.y <= 1.0
	return x_is_normalized and y_is_normalized
