class_name TravelMapView
extends Control

signal travel_requested(destination_location_id: String)

var _era: EraDef
var _selected_location_id: String = ""
var _current_location_id: String = ""
var _travel_context: Dictionary = {}
var _travel_preview: Callable = Callable()
var _base_route_overrides: Dictionary = {}
var _active_preview_overrides: Dictionary = {}
var _bribe_selected: bool = false

@onready var _map_viewport_container: SubViewportContainer = $MapViewportContainer
@onready var _viewport: SubViewport = _map_viewport_container.get_child(0) as SubViewport
@onready var _overlay: LocationGraphMapOverlay = (
	_viewport.get_node("MapWorld/LocationOverlay") as LocationGraphMapOverlay
)
@onready var _province_map: ProvinceMap2D = _viewport.get_node("MapWorld/ProvinceMap2D")
@onready var _camera_target: Marker2D = _viewport.get_node("MapWorld/CameraTarget")
@onready var _map_camera: Camera2D = _viewport.get_node("MapCamera")
@onready var _selected_label: Label = %SelectedLocation
@onready var _travel_button: Button = %TravelButton
@onready var _bribe_toggle: CheckButton = %BribeGateWatch


func _ready() -> void:
	_overlay.location_selected.connect(_on_location_selected)
	_travel_button.pressed.connect(_on_travel_pressed)
	_bribe_toggle.toggled.connect(_on_bribe_toggled)
	_map_viewport_container.resized.connect(_on_map_viewport_resized)
	_on_map_viewport_resized()
	_travel_button.disabled = true
	_bribe_toggle.hide()
	visibility_changed.connect(_on_visibility_changed)


func _on_map_viewport_resized() -> void:
	var container_size: Vector2 = _map_viewport_container.size
	if container_size.x <= 0.0 or container_size.y <= 0.0:
		return
	_viewport.size = Vector2i(maxi(1, int(container_size.x)), maxi(1, int(container_size.y)))
	_map_camera.position = Vector2.ZERO


func _on_visibility_changed() -> void:
	if visible:
		_map_camera.position = Vector2.ZERO
		_on_map_viewport_resized()


func configure(
	era: EraDef,
	current_location_id: String,
	route_overrides: Dictionary,
	travel_context: Dictionary = {},
	travel_preview: Callable = Callable()
) -> bool:
	if era == null:
		return false
	_era = era
	_current_location_id = current_location_id
	_travel_context = travel_context.duplicate(true)
	_travel_preview = travel_preview
	_base_route_overrides = route_overrides.duplicate(true)
	_active_preview_overrides = _base_route_overrides.duplicate(true)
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
		graph_path, _province_map, mapping, _active_preview_overrides, current_location_id
	)
	if configured:
		_camera_target.position = _overlay.location_position(current_location_id)
	_selected_location_id = ""
	_bribe_selected = false
	_bribe_toggle.set_pressed_no_signal(false)
	_bribe_toggle.hide()
	_travel_button.disabled = true
	_map_camera.position = Vector2.ZERO
	return configured


func set_current_location(
	location_id: String,
	route_overrides: Dictionary,
	travel_context: Dictionary = {},
	travel_preview: Callable = Callable()
) -> void:
	_current_location_id = location_id
	_travel_context = travel_context.duplicate(true)
	if travel_preview.is_valid():
		_travel_preview = travel_preview
	_base_route_overrides = route_overrides.duplicate(true)
	_apply_preview_overrides(_base_route_overrides)
	_camera_target.position = _overlay.location_position(location_id)
	_overlay.set_current_location(location_id)
	_selected_location_id = ""
	_bribe_selected = false
	_bribe_toggle.set_pressed_no_signal(false)
	_bribe_toggle.hide()
	_travel_button.disabled = true


func _apply_preview_overrides(overrides: Dictionary) -> void:
	var combined: Dictionary = _base_route_overrides.duplicate(true)
	for key: Variant in overrides:
		combined[key] = overrides[key]
	if combined == _active_preview_overrides:
		return
	var graph_path: String = str(_era.metadata.get("location_graph_path", ""))
	var mapping_value: Variant = _era.metadata.get("location_to_province", {})
	var mapping: Dictionary = mapping_value if mapping_value is Dictionary else {}
	if _overlay.configure(graph_path, _province_map, mapping, combined, _current_location_id):
		_active_preview_overrides = combined


func _on_location_selected(location_id: String) -> void:
	if location_id != _selected_location_id:
		_bribe_selected = false
		_bribe_toggle.set_pressed_no_signal(false)
	_selected_location_id = location_id
	_camera_target.position = _overlay.location_position(location_id)
	_refresh_selected_location()


func _refresh_selected_location() -> void:
	if _selected_location_id.is_empty():
		_travel_button.disabled = true
		_bribe_toggle.hide()
		return
	var display_name: String = _overlay.location_display_name(_selected_location_id)
	var preview: Dictionary = {}
	if _travel_preview.is_valid():
		var preview_value: Variant = _travel_preview.call(_selected_location_id, _bribe_selected)
		if preview_value is Dictionary:
			preview = preview_value
	var route_status: String = _overlay.travel_status(_current_location_id, _selected_location_id)
	var reachable: bool = route_status == "Reachable"
	if not preview.is_empty():
		reachable = ActionValue.to_bool(preview.get("reachable", false))
		route_status = str(preview.get("status", route_status))
		var overrides_value: Variant = preview.get("route_overrides", {})
		if overrides_value is Dictionary:
			var preview_overrides: Dictionary = overrides_value
			_apply_preview_overrides(preview_overrides)
	var bribe_available: bool = ActionValue.to_bool(preview.get("bribe_available", false))
	_bribe_toggle.visible = bribe_available
	_bribe_toggle.disabled = not bribe_available
	_bribe_toggle.set_pressed_no_signal(_bribe_selected)
	var selected_text: String = "Selected: %s · %s" % [display_name, route_status]
	if bribe_available:
		selected_text += "\nPay 2 silver shekels to pass the gate watch. This is optional."
	var advisories_value: Variant = _era.metadata.get("location_advisories", {})
	if advisories_value is Dictionary:
		var advisories: Dictionary = advisories_value
		var advisory_value: Variant = advisories.get(_selected_location_id, {})
		if advisory_value is Dictionary:
			var advisory: Dictionary = advisory_value
			var advisory_text: String = str(advisory.get("advisory", ""))
			var recommendation: String = str(advisory.get("recommended_note", ""))
			if not advisory_text.is_empty():
				selected_text += "\n⚠ " + advisory_text
			if not recommendation.is_empty():
				selected_text += "\nRecommended: " + recommendation
	_selected_label.text = selected_text
	_travel_button.disabled = not reachable or _selected_location_id == _current_location_id


func requires_gate_bribe() -> bool:
	return _bribe_selected


func _on_bribe_toggled(pressed: bool) -> void:
	_bribe_selected = pressed
	_refresh_selected_location()


func _on_travel_pressed() -> void:
	if not _selected_location_id.is_empty() and _selected_location_id != _current_location_id:
		travel_requested.emit(_selected_location_id)
