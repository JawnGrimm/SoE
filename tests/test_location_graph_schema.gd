extends GdUnitTestSuite

const URUK_GRAPH_PATH: String = "res://content/era_1_uruk/location_graph_uruk.tres"


func test_uruk_graph_def_preserves_landmarks_and_normalized_coordinates() -> void:
	var graph_resource: Resource = load(URUK_GRAPH_PATH)
	assert_object(graph_resource).is_not_null()
	assert_bool(graph_resource is LocationGraphDef).is_true()
	if not graph_resource is LocationGraphDef:
		return
	var graph: LocationGraphDef = graph_resource as LocationGraphDef
	assert_int(graph.nodes.size()).is_equal(9)
	assert_int(graph.edges.size()).is_equal(10)
	assert_bool(graph.has_node(&"storehouse")).is_true()
	assert_bool(graph.has_node(&"temple_granary")).is_true()
	assert_bool(graph.has_node(&"city_garrison")).is_true()
	assert_bool(graph.has_node(&"caravan_wharf")).is_true()
	assert_bool(graph.has_node(&"outer_village")).is_true()
	assert_bool(graph.has_node(&"marsh_reed_post")).is_true()
	assert_bool(graph.has_node(&"bit_akitu")).is_true()
	assert_bool(graph.has_node(&"royal_palace")).is_true()
	assert_bool(graph.has_node(&"uruk_gate")).is_true()
	assert_str(graph.get_node(&"storehouse").display_name).is_equal("Temple of Inanna / Storehouse")
	assert_str(graph.get_node(&"city_garrison").display_name).is_equal("North Gate")
	assert_str(graph.get_node(&"caravan_wharf").display_name).is_equal("Canal Quays / Wharf")
	assert_str(graph.get_node(&"royal_palace").display_name).is_equal("Royal Palace")
	assert_str(graph.get_node(&"bit_akitu").display_name).is_equal("Bīt Akītu")
	assert_str(graph.get_node(&"uruk_gate").display_name).is_equal("Uruk Gate")
	assert_bool(graph.get_node(&"storehouse").aliases.has("Storehouse")).is_true()
	assert_bool(graph.has_edge(&"storehouse", &"temple_granary")).is_true()
	assert_bool(graph.has_edge(&"city_garrison", &"outer_village")).is_true()
	assert_bool(graph.has_edge(&"city_garrison", &"bit_akitu")).is_true()
	assert_bool(graph.has_edge(&"outer_village", &"marsh_reed_post")).is_true()
	for node: LocationNodeDef in graph.nodes:
		assert_bool(node.has_valid_map_coords()).is_true()
		assert_bool(node.position != Vector2.ZERO).is_true()
	var storehouse: LocationNodeDef = graph.get_node(&"storehouse")
	assert_object(storehouse).is_not_null()
	assert_that(storehouse.position).is_equal(Vector2(50, 50))
	assert_bool(storehouse.has_valid_map_coords()).is_true()
	assert_bool(graph.get_node(&"royal_palace").map_coords.x < storehouse.map_coords.x).is_true()
	assert_bool(storehouse.map_coords.x < graph.get_node(&"bit_akitu").map_coords.x).is_true()
	assert_bool(graph.get_node(&"city_garrison").map_coords.y < storehouse.map_coords.y).is_true()
	assert_bool(storehouse.map_coords.y < graph.get_node(&"uruk_gate").map_coords.y).is_true()


func test_overlay_adapts_project_graph_to_runtime_navigation_contract() -> void:
	var overlay: LocationGraphMapOverlay = LocationGraphMapOverlay.new()
	add_child(overlay)
	assert_bool(overlay.configure(URUK_GRAPH_PATH, null, {}, {}, "storehouse")).is_true()
	var graph_resource: LocationGraphDef = load(URUK_GRAPH_PATH) as LocationGraphDef
	var storehouse: LocationNodeDef = graph_resource.get_node(&"storehouse")
	var map_bounds: Rect2 = overlay.map_bounds_for_size(overlay.get_viewport_rect().size)
	var expected_storehouse_position: Vector2 = (
		map_bounds.position + storehouse.map_coords * map_bounds.size
	)
	assert_that(overlay.location_position("storehouse")).is_equal(expected_storehouse_position)
	assert_bool(overlay.location_position("storehouse") != storehouse.position).is_true()
	assert_str(overlay.travel_status("storehouse", "temple_granary")).is_equal("Reachable")
	assert_str(overlay.travel_status("storehouse", "marsh_reed_post")).is_equal("Reachable")
	assert_str(overlay.travel_status("storehouse", "bit_akitu")).is_equal("Reachable")
	for location_id: StringName in graph_resource.get_node_ids():
		assert_str(overlay.travel_status("storehouse", str(location_id))).is_not_equal(
			"Locked or unreachable"
		)
	overlay.free()
	await get_tree().process_frame
	assert_int(Node.get_orphan_node_ids().size()).is_equal(0)
