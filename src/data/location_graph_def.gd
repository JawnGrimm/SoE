@tool
class_name LocationGraphDef
extends LocationGraph

@export var map_texture_path: String = "res://content/era_1_uruk/maps/uruk_city_plan.png"


func get_node(node_id: StringName) -> LocationNodeDef:
	for node_value: Variant in nodes:
		if not node_value is LocationNodeDef:
			continue
		var node: LocationNodeDef = node_value
		if node.id == node_id:
			return node
	return null


func has_node(node_id: StringName) -> bool:
	return get_node(node_id) != null


func get_edge(from_node_id: StringName, to_node_id: StringName) -> LocationEdgeDef:
	for edge_value: Variant in edges:
		if not edge_value is LocationEdgeDef:
			continue
		var edge: LocationEdgeDef = edge_value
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
		if not node_value is LocationNodeDef:
			continue
		var node: LocationNodeDef = node_value
		result.append(node.id)
	return result
