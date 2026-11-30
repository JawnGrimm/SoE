@tool
class_name LocationGraphDef
extends LocationGraph


func get_node(node_id: StringName) -> LocationNodeDef:
	for node_value: Variant in nodes:
		var node: LocationNodeDef = node_value as LocationNodeDef
		if node != null and node.id == node_id:
			return node
	return null


func has_node(node_id: StringName) -> bool:
	return get_node(node_id) != null


func get_edge(from_node_id: StringName, to_node_id: StringName) -> LocationEdgeDef:
	for edge_value: Variant in edges:
		var edge: LocationEdgeDef = edge_value as LocationEdgeDef
		if edge == null:
			continue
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
	for node_value: Variant in nodes:
		var node: LocationNodeDef = node_value as LocationNodeDef
		if node != null:
			result.append(node.id)
	return result
