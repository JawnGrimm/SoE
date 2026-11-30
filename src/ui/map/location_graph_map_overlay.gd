class_name LocationGraphMapOverlay
extends Node2D

signal location_selected(location_id: String)

const DEFAULT_MAP_TEXTURE_PATH: String = "res://content/era_1_uruk/maps/uruk_city_plan.png"
const MAP_MARKER_RADIUS: float = 16.0
@export var show_route_lines: bool = false
@export var show_node_labels: bool = false
var _runtime: LocationGraphRuntime
var _province_map: ProvinceMap2D
var _location_to_province: Dictionary = {}
var _selected_location_id: String = ""
var _current_location_id: String = ""
var _map_texture: Texture2D
var _map_texture_path: String = ""
var _map_background: TextureRect
var _map_bounds: Rect2 = Rect2()


func _ready() -> void:
	var viewport: Viewport = get_viewport()
	if not viewport.size_changed.is_connected(_on_viewport_size_changed):
		viewport.size_changed.connect(_on_viewport_size_changed)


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
	_runtime = null
	_location_to_province = mapping.duplicate(true)
	_current_location_id = current_location_id
	_province_map = province_map
	var graph_resource: Resource = load(graph_path)
	if not graph_resource is LocationGraphDef:
		push_error("Expected LocationGraphDef at: %s" % graph_path)
		return false
	_map_texture_path = _get_graph_map_texture_path(graph_resource)
	_map_texture = load(_map_texture_path) as Texture2D
	if _map_texture == null:
		push_error("Unable to load map texture at: %s" % _map_texture_path)
		return false
	_ensure_map_background()
	_layout_map_background(get_viewport_rect().size)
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


func _get_graph_map_texture_path(graph_resource: Resource) -> String:
	for property: Dictionary in graph_resource.get_property_list():
		if str(property.get("name", "")) == "map_texture_path":
			var path: String = str(graph_resource.get("map_texture_path"))
			if not path.is_empty():
				return path
	return DEFAULT_MAP_TEXTURE_PATH


func _ensure_map_background() -> void:
	if _map_background == null:
		_map_background = TextureRect.new()
		_map_background.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
		_map_background.name = "MapTextureBackground"
		_map_background.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_map_background.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_map_background.stretch_mode = TextureRect.STRETCH_SCALE
		_map_background.show_behind_parent = true
		_map_background.z_index = -1
		add_child(_map_background)
	_map_background.texture = _map_texture


func _layout_map_background(viewport_size: Vector2) -> void:
	if _map_background == null or _map_texture == null:
		return
	var texture_size: Vector2 = _map_texture.get_size()
	if texture_size.x <= 0.0 or texture_size.y <= 0.0:
		_map_bounds = Rect2()
		_map_background.position = Vector2.ZERO
		_map_background.size = Vector2.ZERO
		return
	var scale_factor: float = minf(
		viewport_size.x / texture_size.x, viewport_size.y / texture_size.y
	)
	var fitted_size: Vector2 = texture_size * scale_factor
	_map_bounds = Rect2((viewport_size - fitted_size) * 0.5, fitted_size)
	_map_background.position = _map_bounds.position
	_map_background.size = _map_bounds.size
	queue_redraw()


func map_bounds_for_size(viewport_size: Vector2) -> Rect2:
	if _map_texture == null:
		return Rect2()
	var texture_size: Vector2 = _map_texture.get_size()
	if texture_size.x <= 0.0 or texture_size.y <= 0.0:
		return Rect2()
	var scale_factor: float = minf(
		viewport_size.x / texture_size.x, viewport_size.y / texture_size.y
	)
	var fitted_size: Vector2 = texture_size * scale_factor
	return Rect2((viewport_size - fitted_size) * 0.5, fitted_size)


func map_texture_path() -> String:
	return _map_texture_path


func map_position(location_id: String) -> Vector2:
	if _runtime == null:
		return Vector2.ZERO
	var graph: LocationGraphDef = _runtime.location_graph as LocationGraphDef
	var node: LocationNodeDef = graph.get_node(StringName(location_id))
	if node == null:
		return Vector2.ZERO
	if not node.has_valid_map_coords():
		return node.position
	return _map_bounds.position + node.map_coords * _map_bounds.size


func location_display_name(location_id: String) -> String:
	if _runtime == null:
		return location_id.replace("_", " ").capitalize()
	var graph: LocationGraphDef = _runtime.location_graph as LocationGraphDef
	var node: LocationNodeDef = graph.get_node(StringName(location_id))
	return node.display_name if node != null else location_id.replace("_", " ").capitalize()


func location_position(location_id: String) -> Vector2:
	return map_position(location_id)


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
	if show_route_lines:
		for edge_value: Variant in _runtime.location_graph.edges:
			if not edge_value is LocationEdgeDef:
				continue
			var edge: LocationEdgeDef = edge_value
			if _runtime.is_edge_hidden(str(edge.from_id), str(edge.to_id)):
				continue
			var graph: LocationGraphDef = _runtime.location_graph as LocationGraphDef
			var from_node: LocationNodeDef = graph.get_node(edge.from_node_id)
			var to_node: LocationNodeDef = graph.get_node(edge.to_node_id)
			if from_node == null or to_node == null:
				continue
			var color: Color = Color(0.34, 0.25, 0.17, 0.62)
			if _runtime.is_edge_locked(str(edge.from_id), str(edge.to_id)):
				color = Color(0.55, 0.22, 0.16, 0.78)
			draw_line(
				_map_position_for_node(from_node),
				_map_position_for_node(to_node),
				color,
				2.0,
				true
			)
	for node_value: Variant in _runtime.location_graph.nodes:
		if not node_value is LocationNodeDef:
			continue
		var node: LocationNodeDef = node_value
		var location_id: String = str(node.id)
		var node_color: Color = Color(0.72, 0.52, 0.30, 1.0)
		if location_id == _current_location_id:
			node_color = Color(0.34, 0.56, 0.38, 1.0)
		elif location_id == _selected_location_id:
			node_color = Color(0.95, 0.88, 0.55, 1.0)
		var marker_position: Vector2 = _map_position_for_node(node)
		draw_circle(marker_position, 11.0, node_color)
		draw_arc(marker_position, 11.0, 0.0, TAU, 24, Color(0.12, 0.12, 0.10, 1.0), 2.0, true)
		if show_node_labels:
			var label_offset: Vector2 = Vector2(16, 5)
			var label_alignment: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT
			if location_id == "storehouse":
				label_offset = Vector2(-16, 24)
				label_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			elif location_id == "bit_akitu":
				label_offset = Vector2(-16, 5)
				label_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			draw_string(
				ThemeDB.fallback_font,
				marker_position + label_offset,
				node.display_name,
				label_alignment,
				-1,
				13,
				Color(0.95, 0.93, 0.86, 1.0),
				2
			)


func _map_position_for_node(node: LocationNodeDef) -> Vector2:
	if node.has_valid_map_coords():
		return _map_bounds.position + node.map_coords * _map_bounds.size
	return node.position


func _on_viewport_size_changed() -> void:
	_layout_map_background(get_viewport_rect().size)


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
		if not node_value is LocationNodeDef:
			continue
		var node: LocationNodeDef = node_value
		if local_position.distance_to(_map_position_for_node(node)) <= MAP_MARKER_RADIUS:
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
