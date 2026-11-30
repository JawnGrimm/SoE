@tool
class_name LocationGraphDef
extends Resource

@export var nodes: Array[LocationNodeDef] = []
@export var edges: Array[LocationEdgeDef] = []
@export var start_node_id: StringName = &""
@export var version: int = 1


func get_node(node_id: StringName) -> LocationNodeDef:
	for node: LocationNodeDef in nodes:
		if node.id == node_id:
			return node
	return null


func has_node(node_id: StringName) -> bool:
	return get_node(node_id) != null


func get_edge(from_node_id: StringName, to_node_id: StringName) -> LocationEdgeDef:
	for edge: LocationEdgeDef in edges:
		if edge.from_node_id == from_node_id and edge.to_node_id == to_node_id:
			return edge
		if (
			edge.bidirectional
			and edge.from_node_id == to_node_id
			and edge.to_node_id == from_node_id
		):
			return edge
	return null


func has_edge(from_node_id: StringName, to_node_id: StringName) -> bool:
	return get_edge(from_node_id, to_node_id) != null


func get_node_ids() -> Array[StringName]:
	var result: Array[StringName] = []
	for node: LocationNodeDef in nodes:
		result.append(node.id)
	return result
