extends GdUnitTestSuite

const TRAVEL_MAP_SCENE: PackedScene = preload("res://src/ui/map/travel_map_view.tscn")
const URUK_ERA: EraDef = preload("res://content/era_1_uruk/era_uruk.tres")
const EXPECTED_MAP_TEXTURE: String = "res://content/era_1_uruk/maps/uruk_city_plan.png"


func test_travel_map_renders_texture_and_normalized_landmark_pins() -> void:
	var travel_map: TravelMapView = TRAVEL_MAP_SCENE.instantiate() as TravelMapView
	assert_object(travel_map).is_not_null()
	add_child(travel_map)
	await get_tree().process_frame
	assert_bool(travel_map.configure(URUK_ERA, "storehouse", {}, {})).is_true()
	var overlay: LocationGraphMapOverlay = travel_map._overlay
	assert_str(overlay.map_texture_path()).is_equal(EXPECTED_MAP_TEXTURE)
	assert_object(overlay._map_background).is_not_null()
	assert_object(overlay._map_background.texture).is_not_null()
	var graph: LocationGraphDef = overlay._runtime.location_graph as LocationGraphDef
	assert_str(graph.map_texture_path).is_equal(EXPECTED_MAP_TEXTURE)
	var viewport_size: Vector2 = Vector2(700.0, 700.0)
	overlay._layout_map_background(viewport_size)
	var bounds: Rect2 = overlay.map_bounds_for_size(viewport_size)
	assert_bool(bounds.size.x > 0.0 and bounds.size.y > 0.0).is_true()
	assert_bool(bounds.size.x <= viewport_size.x and bounds.size.y <= viewport_size.y).is_true()
	assert_bool(overlay._map_background.position.is_equal_approx(bounds.position)).is_true()
	assert_bool(overlay._map_background.size.is_equal_approx(bounds.size)).is_true()
	assert_int(overlay._map_background.stretch_mode).is_equal(TextureRect.STRETCH_SCALE)
	assert_int(overlay._map_background.expand_mode).is_equal(TextureRect.EXPAND_IGNORE_SIZE)
	var texture_size: Vector2 = overlay._map_texture.get_size()
	var fitted_scale: float = minf(
		viewport_size.x / texture_size.x, viewport_size.y / texture_size.y
	)
	assert_bool(bounds.size.is_equal_approx(texture_size * fitted_scale)).is_true()
	assert_that(overlay.location_position("royal_palace")).is_equal(
		bounds.position + graph.get_node(&"royal_palace").map_coords * bounds.size
	)
	assert_bool(travel_map._province_map.visible).is_false()
	assert_that(travel_map._viewport.get_node("MapCamera").get("zoom")).is_equal(Vector2.ONE)
	assert_that(travel_map._map_camera.position).is_equal(Vector2.ZERO)
	assert_int(travel_map._map_camera.anchor_mode).is_equal(Camera2D.ANCHOR_MODE_FIXED_TOP_LEFT)
	for node_id: StringName in [
		&"storehouse",
		&"temple_granary",
		&"city_garrison",
		&"caravan_wharf",
		&"outer_village",
		&"marsh_reed_post",
		&"bit_akitu",
		&"royal_palace",
		&"uruk_gate"
	]:
		var node: LocationNodeDef = graph.get_node(node_id)
		var pin: Vector2 = bounds.position + node.map_coords * bounds.size
		assert_bool(bounds.has_point(pin)).is_true()
	var wide_size: Vector2 = Vector2(1440.0, 900.0)
	overlay._layout_map_background(wide_size)
	var wide_bounds: Rect2 = overlay.map_bounds_for_size(wide_size)
	var wide_pin: Vector2 = overlay.location_position("storehouse")
	assert_bool(wide_bounds.has_point(wide_pin)).is_true()
	assert_that(wide_pin).is_equal(
		wide_bounds.position + graph.get_node(&"storehouse").map_coords * wide_bounds.size
	)
	travel_map.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	assert_int(Node.get_orphan_node_ids().size()).is_equal(0)
