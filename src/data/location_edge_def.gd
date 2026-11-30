@tool
class_name LocationEdgeDef
extends LocationEdgeData

var _from_node_id: StringName = &""
var _to_node_id: StringName = &""

@export var from_node_id: StringName:
	set(value):
		_from_node_id = value
		from_id = value
	get:
		return _from_node_id

@export var to_node_id: StringName:
	set(value):
		_to_node_id = value
		to_id = value
	get:
		return _to_node_id
