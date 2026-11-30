extends GdUnitTestSuite

const URUK_GRAPH_PATH: String = "res://content/era_1_uruk/location_graph_uruk.tres"


func _create_campaign(database: CampaignDB, campaign_id: String) -> Dictionary:
	var catalog: ContentCatalog = ContentCatalog.new()
	assert_bool(catalog.load_from_group_path("res://content/content_group.tres")).is_true()
	var setup: CampaignSetup = CampaignSetup.new()
	assert_bool(setup.configure(database, catalog)).is_true()
	var career_def: CareerDef = catalog.careers[&"civil"]
	var institution_def_id: StringName = &"storehouse"
	var institution_def: InstitutionDef = catalog.institutions[institution_def_id]
	var rng: SimRng = SimRng.new()
	var clock: SimClock = SimClock.new()
	var options: Dictionary = {
		"campaign_id": campaign_id,
		"actor_id": campaign_id + "_actor",
		"actor_name": "Test Scribe",
		"lineage_id": campaign_id + "_lineage",
		"lineage_name": "Test Household",
		"career_id": campaign_id + "_career",
		"career_def_id": str(career_def.id),
		"institution_id": campaign_id + "_institution",
		"institution_def_id": str(institution_def.id),
		"era_id": "uruk",
		"origin_id": "city",
		"backstory_answers": {"household_trade": "grain", "first_lesson": "elder"},
		"rng_seed": 81273,
		"created_at": "travel_test",
	}
	assert_bool(setup.initialize_campaign(rng, clock, options)).is_true()
	return {
		"catalog": catalog,
		"setup": setup,
		"career_def": career_def,
		"institution_def": institution_def,
		"rng": rng,
		"clock": clock,
		"options": options,
	}


func _make_travel_command(context: Dictionary, destination_id: String) -> ActionCommand:
	var options: Dictionary = context["options"]
	var clock: SimClock = context["clock"]
	var command: ActionCommand = ActionCommand.new()
	command.command_id = str(options["campaign_id"]) + "_travel_" + destination_id
	command.actor_id = str(options["actor_id"])
	command.action_type = &"travel"
	command.issued_tick = clock.tick
	command.payload = {
		"campaign_id": str(options["campaign_id"]),
		"career_id": str(options["career_id"]),
		"era_id": "uruk",
		"institution_id": str(options["institution_id"]),
		"destination_location_id": destination_id,
	}
	return command


func test_location_graph_addon_runtime_and_locked_gate() -> void:
	var runtime: LocationGraphRuntime = LocationGraphRuntime.new()
	add_child(runtime)
	runtime.load_graph_instanced(URUK_GRAPH_PATH)
	assert_object(runtime.location_graph).is_not_null()
	assert_bool(runtime.is_edge_locked("city_garrison", "outer_village")).is_true()
	assert_bool(runtime.is_edge_locked("outer_village", "marsh_reed_post")).is_true()
	assert_bool(runtime.unlock_edge("city_garrison", "outer_village")).is_true()
	assert_bool(runtime.get_neighbors("city_garrison").has("outer_village")).is_true()
	runtime.free()


func test_travel_to_current_location_is_rejected_without_advancing_clock() -> void:
	var database: CampaignDB = CampaignDB.new()
	assert_bool(database.open_database(":memory:")).is_true()
	var context: Dictionary = _create_campaign(database, "same_location_travel")
	var resolver: ActionResolver = ActionResolver.new()
	var catalog: ContentCatalog = context["catalog"]
	var rng: SimRng = context["rng"]
	var clock: SimClock = context["clock"]
	assert_bool(resolver.configure(database, catalog, rng, clock)).is_true()
	var result: ResolutionResult = resolver.resolve_travel(
		_make_travel_command(context, "storehouse")
	)
	assert_bool(result.accepted).is_false()
	assert_str(str(result.result_code)).is_equal("already_at_destination")
	assert_int(context["clock"].tick).is_equal(0)
	(
		assert_str(
			database._get_current_location(
				str(context["options"]["campaign_id"]), str(context["options"]["actor_id"])
			)
		)
		. is_equal("storehouse")
	)
	database.close_database()


func test_travel_locked_route_fails_without_mutation() -> void:
	var database: CampaignDB = CampaignDB.new()
	assert_bool(database.open_database(":memory:")).is_true()
	var context: Dictionary = _create_campaign(database, "locked_travel")
	var catalog: ContentCatalog = context["catalog"]
	var rng: SimRng = context["rng"]
	var clock: SimClock = context["clock"]
	var options: Dictionary = context["options"]
	var resolver: ActionResolver = ActionResolver.new()
	assert_bool(resolver.configure(database, catalog, rng, clock)).is_true()
	var rng_before: Dictionary = rng.save_state()
	var result: ResolutionResult = resolver.resolve_travel(
		_make_travel_command(context, "marsh_reed_post")
	)
	assert_bool(result.accepted).is_false()
	(
		assert_str(
			database._get_current_location(str(options["campaign_id"]), str(options["actor_id"]))
		)
		. is_equal("storehouse")
	)
	assert_int(clock.tick).is_equal(0)
	assert_bool(rng.save_state() == rng_before).is_true()
	database.close_database()


func test_unlock_route_effect_then_travel_updates_location_and_clock() -> void:
	var database: CampaignDB = CampaignDB.new()
	assert_bool(database.open_database(":memory:")).is_true()
	var context: Dictionary = _create_campaign(database, "unlocked_travel")
	var catalog: ContentCatalog = context["catalog"]
	var rng: SimRng = context["rng"]
	var clock: SimClock = context["clock"]
	var options: Dictionary = context["options"]
	var resolver: ActionResolver = ActionResolver.new()
	assert_bool(resolver.configure(database, catalog, rng, clock)).is_true()
	var campaign_id: String = str(options["campaign_id"])
	var actor_id: String = str(options["actor_id"])
	var career_id: String = str(options["career_id"])
	var career_engine := CareerEngine.new()
	assert_bool(career_engine.configure(database, catalog)).is_true()
	var career: Dictionary = career_engine.get_career(campaign_id, career_id)
	var career_state: Dictionary = (
		ActionValue.to_dictionary(career.get("career_state", {})).duplicate(true)
	)
	career_state["gate_curfew_active"] = false
	(
		assert_bool(
			database.execute(
				"UPDATE careers SET career_state_json = ? WHERE campaign_id = ? AND id = ?;",
				[JSON.stringify(career_state), campaign_id, career_id]
			)
		)
		. is_true()
	)
	assert_bool(database._set_current_location(campaign_id, actor_id, "outer_village")).is_true()
	var route: Dictionary = {"from_id": "outer_village", "to_id": "marsh_reed_post"}
	(
		assert_bool(
			resolver._apply_effects(
				str(options["campaign_id"]),
				str(options["career_id"]),
				str(options["actor_id"]),
				str(options["institution_id"]),
				{"lock_route": route}
			)
		)
		. is_true()
	)
	var effects: Dictionary = {"unlock_route": route}
	(
		assert_bool(
			resolver._apply_effects(
				str(options["campaign_id"]),
				str(options["career_id"]),
				str(options["actor_id"]),
				str(options["institution_id"]),
				effects
			)
		)
		. is_true()
	)
	(
		assert_bool(
			database._get_route_overrides(str(options["campaign_id"])).has(
				"outer_village|marsh_reed_post"
			)
		)
		. is_true()
	)
	var result: ResolutionResult = resolver.resolve_travel(
		_make_travel_command(context, "marsh_reed_post")
	)
	assert_bool(result.accepted).is_true()
	(
		assert_str(
			database._get_current_location(str(options["campaign_id"]), str(options["actor_id"]))
		)
		. is_equal("marsh_reed_post")
	)
	assert_int(clock.tick).is_greater(0)
	database.close_database()


func test_travel_failure_rolls_back_rng_clock_and_location() -> void:
	var database: CampaignDB = CampaignDB.new()
	assert_bool(database.open_database(":memory:")).is_true()
	var context: Dictionary = _create_campaign(database, "rollback_travel")
	var catalog: ContentCatalog = context["catalog"]
	var rng: SimRng = context["rng"]
	var clock: SimClock = context["clock"]
	var options: Dictionary = context["options"]
	var resolver: ActionResolver = ActionResolver.new()
	assert_bool(resolver.configure(database, catalog, rng, clock)).is_true()
	var rng_before: Dictionary = rng.save_state()
	var route_before: Dictionary = database._get_route_overrides(str(options["campaign_id"]))
	var result: ResolutionResult = resolver.resolve_travel(
		_make_travel_command(context, "not_a_location")
	)
	assert_bool(result.accepted).is_false()
	assert_object(rng.save_state()).is_equal(rng_before)
	assert_int(clock.tick).is_equal(0)
	(
		assert_bool(database._get_route_overrides(str(options["campaign_id"])) == route_before)
		. is_true()
	)
	(
		assert_str(
			database._get_current_location(str(options["campaign_id"]), str(options["actor_id"]))
		)
		. is_equal("storehouse")
	)
	database.close_database()


func test_location_and_province_are_condition_context_values() -> void:
	var database: CampaignDB = CampaignDB.new()
	assert_bool(database.open_database(":memory:")).is_true()
	var context: Dictionary = _create_campaign(database, "location_context")
	var catalog: ContentCatalog = context["catalog"]
	var rng: SimRng = context["rng"]
	var clock: SimClock = context["clock"]
	var options: Dictionary = context["options"]
	var resolver: ActionResolver = ActionResolver.new()
	assert_bool(resolver.configure(database, catalog, rng, clock)).is_true()
	var evaluation_context: Dictionary = resolver._context_builder.build_context(
		str(options["campaign_id"]),
		str(options["career_id"]),
		&"uruk",
		str(options["actor_id"]),
		str(options["institution_id"])
	)
	var condition: Dictionary = ConditionEvaluator.new().evaluate_boolean(
		'current_location_id == "storehouse" and current_province_id == "storehouse_quarter"',
		evaluation_context
	)
	assert_bool(condition["ok"]).is_true()
	assert_bool(condition["value"]).is_true()
	database.close_database()


func test_location_and_route_overrides_survive_save_manager_reload() -> void:
	var save_manager: SaveManager = SaveManager.new()
	var database: CampaignDB = save_manager.prepare_new_campaign()
	assert_object(database).is_not_null()
	var context: Dictionary = _create_campaign(database, "travel_persist_campaign")
	var options: Dictionary = context["options"]
	(
		assert_bool(
			database._set_current_location(
				str(options["campaign_id"]), str(options["actor_id"]), "outer_village"
			)
		)
		. is_true()
	)
	(
		assert_bool(
			database._set_route_overrides(
				str(options["campaign_id"]), {"outer_village|marsh_reed_post": false}
			)
		)
		. is_true()
	)
	assert_bool(save_manager.finalize_new_campaign(str(options["campaign_id"]))).is_true()
	assert_bool(save_manager.close_database()).is_true()
	var loader: SaveManager = SaveManager.new()
	var loaded: CampaignDB = loader.load_campaign(str(options["campaign_id"]))
	assert_object(loaded).is_not_null()
	(
		assert_str(
			loaded._get_current_location(str(options["campaign_id"]), str(options["actor_id"]))
		)
		. is_equal("outer_village")
	)
	(
		assert_bool(
			(
				loaded._get_route_overrides(str(options["campaign_id"]))
				== {"outer_village|marsh_reed_post": false}
			)
		)
		. is_true()
	)
	assert_bool(loader.delete_save(str(options["campaign_id"]))).is_true()


func test_province_map_and_camera_are_isolated_from_control_ui() -> void:
	var era_resource: Resource = load("res://content/era_1_uruk/era_uruk.tres")
	assert_object(era_resource).is_not_null()
	assert_bool(era_resource is EraDef).is_true()
	if not era_resource is EraDef:
		return
	var era: EraDef = era_resource as EraDef
	var map_scene: PackedScene = load("res://src/ui/map/travel_map_view.tscn") as PackedScene
	var map_view: TravelMapView = map_scene.instantiate() as TravelMapView
	add_child(map_view)
	await get_tree().process_frame
	assert_bool(map_view.configure(era, "storehouse", {})).is_true()
	var viewport: SubViewport = map_view._viewport
	var province_map: ProvinceMap2D = viewport.get_node("MapWorld/ProvinceMap2D")
	assert_bool(province_map is ProvinceMap2D).is_true()
	var locations_layer: MapLayer = province_map.get_layer_by_name("Locations")
	province_map.region_clicked.emit(locations_layer.regions[5], locations_layer, MOUSE_BUTTON_LEFT)
	var camera_target: Marker2D = viewport.get_node("MapWorld/CameraTarget")
	var region_location_id: String = map_view._overlay._selected_location_id
	assert_bool(not region_location_id.is_empty()).is_true()
	assert_that(camera_target.position).is_equal(
		map_view._overlay.location_position(region_location_id)
	)
	map_view._overlay._select_location("temple_granary")
	assert_that(camera_target.position).is_equal(
		map_view._overlay.location_position("temple_granary")
	)
	var phantom_camera: Node = viewport.get_node("PhantomCamera2D")
	assert_object(viewport).is_not_null()
	assert_object(phantom_camera).is_not_null()
	assert_object(phantom_camera.get_parent()).is_equal(viewport)
	assert_bool(map_view.get_node("Footer/TravelButton").get_viewport() != viewport).is_true()
	map_view.free()
	await get_tree().process_frame
	assert_int(Node.get_orphan_node_ids().size()).is_equal(0)


func test_travel_to_location_effect_sets_location_and_province_context() -> void:
	var database: CampaignDB = CampaignDB.new()
	assert_bool(database.open_database(":memory:")).is_true()
	var context: Dictionary = _create_campaign(database, "travel_effect_location")
	var catalog: ContentCatalog = context["catalog"]
	var rng: SimRng = context["rng"]
	var clock: SimClock = context["clock"]
	var options: Dictionary = context["options"]
	var resolver: ActionResolver = ActionResolver.new()
	assert_bool(resolver.configure(database, catalog, rng, clock)).is_true()
	(
		assert_bool(
			resolver._apply_effects(
				str(options["campaign_id"]),
				str(options["career_id"]),
				str(options["actor_id"]),
				str(options["institution_id"]),
				{"travel_to_location": "outer_village"}
			)
		)
		. is_true()
	)
	(
		assert_str(
			database._get_current_location(str(options["campaign_id"]), str(options["actor_id"]))
		)
		. is_equal("outer_village")
	)
	var condition: Dictionary = ConditionEvaluator.new().evaluate_boolean(
		'current_location_id == "outer_village" and current_province_id == "outer_village"',
		resolver._context_builder.build_context(
			str(options["campaign_id"]),
			str(options["career_id"]),
			&"uruk",
			str(options["actor_id"]),
			str(options["institution_id"])
		)
	)
	assert_bool(condition["ok"]).is_true()
	assert_bool(condition["value"]).is_true()
	database.close_database()
