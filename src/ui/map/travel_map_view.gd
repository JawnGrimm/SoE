class_name TravelMapView
extends Control

signal travel_requested(destination_location_id: String)

var _era: EraDef
var _selected_location_id: String = ""
var _current_location_id: String = ""

@onready var _map_viewport_container: SubViewportContainer = $MapViewportContainer
@onready var _viewport: SubViewport = _map_viewport_container.get_child(0) as SubViewport
@onready var _overlay: LocationGraphMapOverlay = (
	_viewport.get_node("MapWorld/LocationOverlay") as LocationGraphMapOverlay
)
@onready var _province_map: ProvinceMap2D = _viewport.get_node("MapWorld/ProvinceMap2D")
@onready var _camera_target: Marker2D = _viewport.get_node("MapWorld/CameraTarget")
@onready var _selected_label: Label = %SelectedLocation
@onready var _travel_button: Button = %TravelButton


func _ready() -> void:
	_overlay.location_selected.connect(_on_location_selected)
	_travel_button.pressed.connect(_on_travel_pressed)
	_travel_button.disabled = true


func configure(era: EraDef, current_location_id: String, route_overrides: Dictionary) -> bool:
	if era == null:
		return false
	_era = era
	_current_location_id = current_location_id
	var graph_path: String = str(era.metadata.get("location_graph_path", ""))
	var map_path: String = str(era.metadata.get("province_map_path", ""))
	var mapping_value: Variant = era.metadata.get("location_to_province", {})
	var mapping: Dictionary = mapping_value if mapping_value is Dictionary else {}
	if graph_path.is_empty() or map_path.is_empty():
		return false
	var map_resource: Resource = load(map_path)
	if not map_resource is ProvinceMap:
		return false
	_province_map.province_map = map_resource
	_province_map.render_source = "Locations"
	var configured: bool = _overlay.configure(
		graph_path, _province_map, mapping, route_overrides, current_location_id
	)
	if configured:
		_camera_target.position = _overlay.location_position(current_location_id)
	return configured


func set_current_location(location_id: String, route_overrides: Dictionary) -> void:
	_current_location_id = location_id
	_camera_target.position = _overlay.location_position(location_id)
	_overlay.set_current_location(location_id)
	if not _selected_location_id.is_empty():
		_on_location_selected(_selected_location_id)
	if _era != null:
		var graph_path: String = str(_era.metadata.get("location_graph_path", ""))
		var mapping_value: Variant = _era.metadata.get("location_to_province", {})
		var mapping: Dictionary = mapping_value if mapping_value is Dictionary else {}
		_overlay.configure(graph_path, _province_map, mapping, route_overrides, location_id)


func _on_location_selected(location_id: String) -> void:
	_selected_location_id = location_id
	_camera_target.position = _overlay.location_position(location_id)
	var display_name: String = location_id.replace("_", " ").capitalize()
	var route_status: String = _overlay.travel_status(_current_location_id, location_id)
	_selected_label.text = "Selected: %s · %s" % [display_name, route_status]
	_travel_button.disabled = route_status != "Reachable"


func _on_travel_pressed() -> void:
	if not _selected_location_id.is_empty() and _selected_location_id != _current_location_id:
		travel_requested.emit(_selected_location_id)
