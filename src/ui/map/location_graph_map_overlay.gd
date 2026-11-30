class_name LocationGraphMapOverlay
extends Node2D

signal location_selected(location_id: String)

var _runtime: LocationGraphRuntime
var _province_map: ProvinceMap2D
var _location_to_province: Dictionary = {}
var _selected_location_id: String = ""
var _current_location_id: String = ""


func configure(
	graph_path: String,
	province_map: ProvinceMap2D,
	mapping: Dictionary,
	overrides: Dictionary,
	current_location_id: String
) -> bool:
	if _runtime != null:
		if _province_map != null and _province_map.region_clicked.is_connected(_on_region_clicked):
			_province_map.region_clicked.disconnect(_on_region_clicked)
		_runtime.free()
	_location_to_province = mapping.duplicate(true)
	_current_location_id = current_location_id
	_province_map = province_map
	var graph_resource: Resource = load(graph_path)
	if not graph_resource is LocationGraphDef:
		push_error("Expected LocationGraphDef at: %s" % graph_path)
		return false
	_runtime = LocationGraphRuntime.new()
	add_child(_runtime)
	_runtime.load_graph_instanced(graph_path)
	if _runtime.location_graph == null:
		return false
	for route_key: Variant in overrides.keys():
		var parts: PackedStringArray = str(route_key).split("|", false, 1)
		if parts.size() != 2:
			continue
		var override_value: Variant = overrides[route_key]
		var should_lock: bool = (
			str(override_value).to_lower() == "true" or str(override_value) == "1"
		)
		if should_lock:
			_runtime.lock_edge(parts[0], parts[1])
		else:
			_runtime.unlock_edge(parts[0], parts[1])
	if _province_map != null and not _province_map.region_clicked.is_connected(_on_region_clicked):
		_province_map.region_clicked.connect(_on_region_clicked)
	queue_redraw()
	return true


func location_position(location_id: String) -> Vector2:
	if _runtime == null:
		return Vector2.ZERO
	var node: LocationNodeData = _runtime.get_location_node(location_id)
	return node.position if node != null else Vector2.ZERO


func travel_status(from_location_id: String, to_location_id: String) -> String:
	if _runtime == null or _runtime.location_graph == null:
		return "Unavailable"
	if (
		_runtime.get_location_node(from_location_id) == null
		or _runtime.get_location_node(to_location_id) == null
	):
		return "Unknown location"
	if from_location_id == to_location_id:
		return "Current location"
	if not _runtime.find_path_bfs(from_location_id, to_location_id).is_empty():
		return "Reachable"
	return "Locked or unreachable"


func set_current_location(location_id: String) -> void:
	_current_location_id = location_id
	queue_redraw()


func _draw() -> void:
	if _runtime == null or _runtime.location_graph == null:
		return
	for edge_value: Variant in _runtime.location_graph.edges:
		if not edge_value is LocationEdgeData:
			continue
		var edge: LocationEdgeData = edge_value
		if _runtime.is_edge_hidden(str(edge.from_id), str(edge.to_id)):
			continue
		var from_node: LocationNodeData = _runtime.get_location_node(str(edge.from_id))
		var to_node: LocationNodeData = _runtime.get_location_node(str(edge.to_id))
		if from_node == null or to_node == null:
			continue
		var color: Color = Color(0.72, 0.75, 0.70, 1.0)
		if _runtime.is_edge_locked(str(edge.from_id), str(edge.to_id)):
			color = Color(0.75, 0.35, 0.30, 1.0)
		draw_line(from_node.position, to_node.position, color, 3.0, true)
	for node_value: Variant in _runtime.location_graph.nodes:
		if not node_value is LocationNodeData:
			continue
		var node: LocationNodeData = node_value
		var location_id: String = str(node.id)
		var node_color: Color = Color(0.86, 0.70, 0.40, 1.0)
		if location_id == _current_location_id:
			node_color = Color(0.35, 0.78, 0.55, 1.0)
		elif location_id == _selected_location_id:
			node_color = Color(0.95, 0.88, 0.55, 1.0)
		draw_circle(node.position, 11.0, node_color)
		draw_arc(node.position, 11.0, 0.0, TAU, 24, Color(0.12, 0.12, 0.10, 1.0), 2.0, true)
		draw_string(
			ThemeDB.fallback_font,
			node.position + Vector2(16, 5),
			node.title,
			HORIZONTAL_ALIGNMENT_LEFT,
			-1,
			13,
			Color(0.95, 0.93, 0.86, 1.0)
		)


func _unhandled_input(event: InputEvent) -> void:
	if not event is InputEventMouseButton:
		return
	var mouse_event: InputEventMouseButton = event
	if not mouse_event.pressed or mouse_event.button_index != MOUSE_BUTTON_LEFT:
		return
	if _runtime == null or _runtime.location_graph == null:
		return
	var local_position: Vector2 = to_local(get_global_mouse_position())
	for node_value: Variant in _runtime.location_graph.nodes:
		if not node_value is LocationNodeData:
			continue
		var node: LocationNodeData = node_value
		if local_position.distance_to(node.position) <= 16.0:
			_select_location(str(node.id))
			get_viewport().set_input_as_handled()
			return


func _on_region_clicked(region: Region, _layer: MapLayer, _button: MouseButton) -> void:
	if region == null or region.data == null:
		return
	var province_value: Variant = region.data.get("province_id")
	var province_id: String = str(province_value)
	for location_value: Variant in _location_to_province.keys():
		if str(_location_to_province[location_value]) == province_id:
			_select_location(str(location_value))
			return


func _select_location(location_id: String) -> void:
	_selected_location_id = location_id
	location_selected.emit(location_id)
	queue_redraw()
