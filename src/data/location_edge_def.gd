@tool
class_name LocationEdgeDef
extends LocationEdgeData

@export var from_node_id: StringName:
	set(value):
		_from_node_id = value
		from_id = value
	get:
		return _from_node_id if not _from_node_id.is_empty() else StringName(from_id)

@export var to_node_id: StringName:
	set(value):
		_to_node_id = value
		to_id = value
	get:
		return _to_node_id if not _to_node_id.is_empty() else StringName(to_id)

var _from_node_id: StringName = &""
var _to_node_id: StringName = &""
