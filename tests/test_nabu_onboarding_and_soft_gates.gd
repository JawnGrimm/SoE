extends GdUnitTestSuite

const DESK_SCENE: PackedScene = preload("res://src/ui/desk/storehouse_desk.tscn")
const TRAVEL_MAP_SCENE: PackedScene = preload("res://src/ui/map/travel_map_view.tscn")


func _load_catalog() -> ContentCatalog:
	var catalog := ContentCatalog.new()
	assert_bool(catalog.load_from_group_path("res://content/content_group.tres")).is_true()
	return catalog


func _create_campaign(
	database: CampaignDB, campaign_id: String, career_path: String = "civil"
) -> Dictionary:
	var catalog: ContentCatalog = _load_catalog()
	var career: CareerDef = catalog.careers[StringName(career_path)]
	var institution_id: StringName = StringName(
		str(career.metadata.get("starting_institution_id", "storehouse"))
	)
	var institution: InstitutionDef = catalog.institutions[institution_id]
	var rng := SimRng.new()
	rng.seed_rng(30030)
	var clock := SimClock.new()
	var setup := CampaignSetup.new()
	assert_bool(setup.configure(database, catalog)).is_true()
	var options: Dictionary = {
		"campaign_id": campaign_id,
		"actor_id": campaign_id + "_actor",
		"actor_name": "Test Scribe",
		"lineage_id": campaign_id + "_lineage",
		"lineage_name": "Household of the Record",
		"career_id": campaign_id + "_career",
		"career_def_id": career_path,
		"institution_id": campaign_id + "_institution",
		"institution_def_id": str(institution.id),
		"era_id": "uruk",
		"origin_id": "city",
		"backstory_answers": {"household_trade": "grain", "first_lesson": "elder"},
		"rng_seed": 30030,
		"created_at": "nabu_test",
	}
	assert_bool(setup.initialize_campaign(rng, clock, options)).is_true()
	assert_bool(setup.ensure_era_actors(campaign_id, &"uruk")).is_true()
	var result: Dictionary = options.duplicate(true)
	result["catalog"] = catalog
	result["era_def"] = catalog.eras[&"uruk"]
	result["setup"] = setup
	result["career_def"] = career
	result["institution_def"] = institution
	result["rng"] = rng
	result["clock"] = clock
	result["database"] = database
	return result


func _create_resolver(context: Dictionary) -> ActionResolver:
	var database: CampaignDB = context["database"]
	var catalog: ContentCatalog = _get_content_catalog(context.get("catalog"))
	var rng: SimRng = context["rng"]
	var clock: SimClock = context["clock"]
	var resolver := ActionResolver.new()
	assert_bool(resolver.configure(database, catalog, rng, clock)).is_true()
	return resolver


func _build_context(context: Dictionary, resolver: ActionResolver) -> Dictionary:
	var options: Dictionary = context
	var database: CampaignDB = options["database"]
	var result: Dictionary = resolver._context_builder.build_context(
		str(options["campaign_id"]),
		str(options["career_id"]),
		&"uruk",
		str(options["actor_id"]),
		str(options["institution_id"])
	)
	result["clock_period"] = database._get_campaign_period(str(options["campaign_id"]))
	return result


func _travel_command(
	context: Dictionary, destination_id: String, bribe_gate_watch: bool = false
) -> ActionCommand:
	var command := ActionCommand.new()
	command.command_id = "%s-travel-%s" % [str(context["campaign_id"]), destination_id]
	command.actor_id = str(context["actor_id"])
	command.action_type = &"travel"
	command.issued_tick = context["clock"].tick
	command.payload = {
		"campaign_id": str(context["campaign_id"]),
		"career_id": str(context["career_id"]),
		"era_id": "uruk",
		"institution_id": str(context["institution_id"]),
		"destination_location_id": destination_id,
		"bribe_gate_watch": bribe_gate_watch,
	}
	return command


func _find_bag_slot(
	inventory: InventoryService, campaign_id: String, career_id: String, item_id: StringName
) -> int:
	var bag_value: Variant = inventory.get_inventory(campaign_id, career_id).get("bag", [])
	if not bag_value is Array:
		return -1
	var bag: Array = bag_value
	for index: int in bag.size():
		if not bag[index] is Dictionary:
			continue
		var bag_entry: Dictionary = bag[index]
		if str(bag_entry.get("id", "")) == str(item_id):
			return index
	return -1


func _actor_metadata_mentions(actor: ActorDef, field: String, value: String) -> bool:
	return JSON.stringify(actor.metadata.get(field, [])).contains(value)


func _get_era_def(value: Variant) -> EraDef:
	if value is EraDef:
		return value
	return null


func _get_content_catalog(value: Variant) -> ContentCatalog:
	if value is ContentCatalog:
		return value
	return null


func test_missing_witness_uses_tabatu_and_nabu_remains_mentor() -> void:
	var catalog: ContentCatalog = _load_catalog()
	var assignment: AssignmentDef = catalog.assignments[&"missing_witness"]
	assert_str(str(assignment.metadata.get("petitioner_id", ""))).is_equal("tabatu")
	assert_str(str(assignment.metadata.get("petitioner_name", ""))).is_equal("Tabatu")
	var petitioner_seen: bool = false
	for beat: Dictionary in assignment.beats:
		for actor_value: Variant in beat.get("actor_ids", []):
			assert_bool(str(actor_value) != "nabu_kudurri_usur").is_true()
			if str(actor_value) == "tabatu":
				petitioner_seen = true
	assert_bool(petitioner_seen).is_true()
	var dialogue_text: String = FileAccess.get_file_as_string(
		"res://content/era_1_uruk/dialogue/missing_petitioner.dialogue"
	)
	assert_bool(dialogue_text.contains("Tabatu:")).is_true()
	assert_bool(dialogue_text.contains("Nabu-kudurri-usur:")).is_false()
	var nabu: ActorDef = catalog.actors[&"nabu_kudurri_usur"]
	assert_bool(nabu.role_keys.has(&"mentor")).is_true()
	assert_str(str(nabu.metadata.get("role", ""))).is_equal("player_mentor")


func test_era_one_actor_relationships_and_supervisor_roles_are_authored() -> void:
	var catalog: ContentCatalog = _load_catalog()
	var ea: ActorDef = catalog.actors[&"ea_nasir"]
	var shamash: ActorDef = catalog.actors[&"shamash_hazir"]
	var gudea: ActorDef = catalog.actors[&"gudea"]
	assert_str(str(ea.metadata.get("supervises_career", ""))).is_equal("commercial")
	assert_bool(_actor_metadata_mentions(ea, "relationships", "shamash_hazir")).is_true()
	assert_bool(_actor_metadata_mentions(shamash, "relationships", "ea_nasir")).is_true()
	assert_bool(_actor_metadata_mentions(gudea, "relationships", "ea_nasir")).is_true()
	var iddin: ActorDef = catalog.actors[&"iddin_sin"]
	var warad: ActorDef = catalog.actors[&"warad_sin"]
	var rim: ActorDef = catalog.actors[&"rim_sin"]
	var ahassunu: ActorDef = catalog.actors[&"ahassunu"]
	var sin_iddinam: ActorDef = catalog.actors[&"sin_iddinam"]
	var amar_sin: ActorDef = catalog.actors[&"amar_sin"]
	var ahat_abisha: ActorDef = catalog.actors[&"ahat_abisha"]
	var marduk: ActorDef = catalog.actors[&"marduk_nadin_ahhe"]
	var riminni: ActorDef = catalog.actors[&"riminni_ishtar"]
	assert_bool(_actor_metadata_mentions(iddin, "relationships", "warad_sin")).is_true()
	assert_bool(_actor_metadata_mentions(iddin, "relationships", "rim_sin")).is_true()
	assert_bool(_actor_metadata_mentions(warad, "relationships", "iddin_sin")).is_true()
	assert_bool(_actor_metadata_mentions(rim, "relationships", "iddin_sin")).is_true()
	assert_bool(_actor_metadata_mentions(ahassunu, "relationships", "iddin_sin")).is_true()
	assert_bool(_actor_metadata_mentions(sin_iddinam, "affiliations", "criminal_network")).is_true()
	assert_bool(_actor_metadata_mentions(amar_sin, "relationships", "ahat_abisha")).is_true()
	assert_bool(_actor_metadata_mentions(ahat_abisha, "relationships", "amar_sin")).is_true()
	var ur_ningirsu: ActorDef = catalog.actors[&"ur_ningirsu"]
	assert_str(str(ur_ningirsu.metadata.get("supervises_career", ""))).is_equal("martial")
	assert_bool(catalog.actors[&"kubaba"].role_keys.has(&"tavern_keeper")).is_true()
	assert_bool(_actor_metadata_mentions(marduk, "relationships", "riminni_ishtar")).is_true()
	assert_bool(_actor_metadata_mentions(riminni, "relationships", "marduk_nadin_ahhe")).is_true()


func test_campaign_start_opens_nabu_errand_and_supervisor_lifts_curfew_after_three_periods(
) -> void:
	var database := CampaignDB.new()
	assert_bool(database.open_database(":memory:")).is_true()
	var context: Dictionary = _create_campaign(database, "nabu-onboarding-sequence")
	var resolver: ActionResolver = _create_resolver(context)
	var service: OpenFileService = resolver.get_open_file_service()
	var campaign_id: String = str(context["campaign_id"])
	var career_id: String = str(context["career_id"])
	var career: Dictionary = resolver._career_engine.get_career(campaign_id, career_id)
	var career_state: Dictionary = career.get("career_state", {})
	assert_bool(ActionValue.to_bool(career_state.get("gate_curfew_active", false))).is_true()
	(
		assert_bool(ActionValue.to_bool(career_state.get("nabu_onboarding_completed", false)))
		. is_false()
	)
	var open_file: Dictionary = service.get_open_file(
		campaign_id, career_id, &"onboarding_grain_bay"
	)
	assert_bool(open_file.is_empty()).is_false()
	var daily_docket: Array[StringName] = resolver.get_assignment_docket(
		campaign_id, career_id, &"uruk", str(context["actor_id"]), str(context["institution_id"])
	)
	assert_bool(daily_docket.has(&"onboarding_grain_bay")).is_false()
	(
		assert_bool(
			service.is_ready_to_resolve(
				campaign_id, career_id, &"onboarding_grain_bay", str(open_file.get("file_id", ""))
			)
		)
		. is_false()
	)
	var file_id: String = str(open_file["file_id"])
	for beat_id: String in ["arrival", "inventory_grain", "mark_drying", "clean_bay"]:
		var beat_context: Dictionary = _build_context(context, resolver)
		(
			assert_bool(
				service.complete_beat(
					campaign_id, career_id, &"onboarding_grain_bay", beat_id, beat_context, file_id
				)
			)
			. is_true()
		)
	var opened_period: int = ActionValue.to_int(open_file.get("opened_period", 0))
	var early_context: Dictionary = _build_context(context, resolver)
	var early_gate: Dictionary = service.can_complete_beat(
		campaign_id,
		career_id,
		&"onboarding_grain_bay",
		"supervisor_inspection",
		early_context,
		file_id
	)
	assert_bool(ActionValue.to_bool(early_gate.get("ok", false))).is_false()
	assert_bool(database._set_campaign_period(campaign_id, opened_period + 3)).is_true()
	var inspection_context: Dictionary = _build_context(context, resolver)
	var inspection_gate: Dictionary = service.can_complete_beat(
		campaign_id,
		career_id,
		&"onboarding_grain_bay",
		"supervisor_inspection",
		inspection_context,
		file_id
	)
	assert_bool(ActionValue.to_bool(inspection_gate.get("ok", false))).is_true()
	(
		assert_bool(
			service.complete_beat(
				campaign_id,
				career_id,
				&"onboarding_grain_bay",
				"supervisor_inspection",
				inspection_context,
				file_id
			)
		)
		. is_true()
	)
	career = resolver._career_engine.get_career(campaign_id, career_id)
	career_state = career.get("career_state", {})
	assert_bool(ActionValue.to_bool(career_state.get("gate_curfew_active", true))).is_false()
	assert_bool(ActionValue.to_bool(career_state.get("nabu_onboarding_completed", false))).is_true()
	assert_bool(database.close_database()).is_true()


func test_curfew_blocks_routine_travel_and_counterfeit_bypass_is_logged() -> void:
	var database := CampaignDB.new()
	assert_bool(database.open_database(":memory:")).is_true()
	var context: Dictionary = _create_campaign(database, "nabu-curfew-bypass")
	var resolver: ActionResolver = _create_resolver(context)
	var campaign_id: String = str(context["campaign_id"])
	var career_id: String = str(context["career_id"])
	var inventory: InventoryService = resolver.get_inventory_service()
	assert_bool(inventory.consume_item(campaign_id, career_id, &"silver_shekel", 3, true)).is_true()
	var blocked: ResolutionResult = resolver.resolve_travel(
		_travel_command(context, "outer_village")
	)
	assert_bool(blocked.accepted).is_false()
	assert_str(str(blocked.result_code)).is_equal("gate_curfew_active")
	(
		assert_bool(inventory.add_item(campaign_id, career_id, &"counterfeit_bronze_seal", 1, true))
		. is_true()
	)
	var bypassed: ResolutionResult = resolver.resolve_travel(
		_travel_command(context, "outer_village")
	)
	assert_bool(bypassed.accepted).is_true()
	var career: Dictionary = resolver._career_engine.get_career(campaign_id, career_id)
	var career_state: Dictionary = career.get("career_state", {})
	assert_bool(ActionValue.to_bool(career_state.get("broken_curfew", false))).is_true()
	assert_int(ActionValue.to_int(career_state.get("nabu_attitude", 0))).is_equal(-1)
	var records: Array[Dictionary] = database.query(
		(
			"SELECT payload_json FROM work_records "
			+ "WHERE campaign_id = ? AND document_type = 'gate_watch_notice';"
		),
		[campaign_id]
	)
	assert_int(records.size()).is_equal(1)
	assert_bool(str(records[0].get("payload_json", "")).contains("broken_curfew")).is_true()
	assert_bool(database.close_database()).is_true()


func test_gate_bribe_requires_explicit_choice_and_costs_two_shekels() -> void:
	var database := CampaignDB.new()
	assert_bool(database.open_database(":memory:")).is_true()
	var context: Dictionary = _create_campaign(database, "nabu-curfew-bribe")
	var resolver: ActionResolver = _create_resolver(context)
	var campaign_id: String = str(context["campaign_id"])
	var career_id: String = str(context["career_id"])
	var inventory: InventoryService = resolver.get_inventory_service()
	assert_bool(inventory.add_item(campaign_id, career_id, &"silver_shekel", 2, true)).is_true()
	var preview_unchosen: Dictionary = resolver.preview_travel(
		campaign_id,
		career_id,
		str(context["actor_id"]),
		&"uruk",
		str(context["institution_id"]),
		"outer_village",
		false
	)
	assert_bool(ActionValue.to_bool(preview_unchosen.get("reachable", true))).is_false()
	assert_str(str(preview_unchosen.get("status", ""))).is_equal("Bribe required")
	assert_bool(ActionValue.to_bool(preview_unchosen.get("bribe_available", false))).is_true()
	var preview_chosen: Dictionary = resolver.preview_travel(
		campaign_id,
		career_id,
		str(context["actor_id"]),
		&"uruk",
		str(context["institution_id"]),
		"outer_village",
		true
	)
	assert_bool(ActionValue.to_bool(preview_chosen.get("reachable", false))).is_true()
	var before: int = inventory.item_count(campaign_id, career_id, &"silver_shekel")
	var unchosen: ResolutionResult = resolver.resolve_travel(
		_travel_command(context, "outer_village")
	)
	assert_bool(unchosen.accepted).is_false()
	assert_int(inventory.item_count(campaign_id, career_id, &"silver_shekel")).is_equal(before)
	var chosen: ResolutionResult = resolver.resolve_travel(
		_travel_command(context, "outer_village", true)
	)
	assert_bool(chosen.accepted).is_true()
	assert_int(inventory.item_count(campaign_id, career_id, &"silver_shekel")).is_equal(before - 2)
	var career: Dictionary = resolver._career_engine.get_career(campaign_id, career_id)
	var career_state: Dictionary = career.get("career_state", {})
	assert_bool(ActionValue.to_bool(career_state.get("broken_curfew", false))).is_true()
	assert_int(ActionValue.to_int(career_state.get("nabu_attitude", 0))).is_equal(-1)
	assert_bool(database.close_database()).is_true()


func test_travel_map_preview_requires_explicit_two_shekel_bribe() -> void:
	var database := CampaignDB.new()
	assert_bool(database.open_database(":memory:")).is_true()
	var context: Dictionary = _create_campaign(database, "nabu-travel-map-bribe")
	var resolver: ActionResolver = _create_resolver(context)
	var campaign_id: String = str(context["campaign_id"])
	var career_id: String = str(context["career_id"])
	var inventory: InventoryService = resolver.get_inventory_service()
	assert_bool(inventory.add_item(campaign_id, career_id, &"silver_shekel", 2, true)).is_true()
	var silver_before_preview: int = inventory.item_count(campaign_id, career_id, &"silver_shekel")
	var travel_map: TravelMapView = TRAVEL_MAP_SCENE.instantiate() as TravelMapView
	assert_object(travel_map).is_not_null()
	add_child(travel_map)
	await get_tree().process_frame
	var actor_id: String = str(context["actor_id"])
	var era_id: StringName = &"uruk"
	var institution_id: String = str(context["institution_id"])
	var preview_callable: Callable = func(
		destination_id: String, bribe_gate_watch: bool
	) -> Dictionary:
		return resolver.preview_travel(
			campaign_id,
			career_id,
			actor_id,
			era_id,
			institution_id,
			destination_id,
			bribe_gate_watch
		)
	(
		assert_bool(
			travel_map.configure(
				_get_era_def(context.get("era_def")), "city_garrison", {}, {}, preview_callable
			)
		)
		. is_true()
	)
	travel_map._on_location_selected("outer_village")
	assert_bool(travel_map._bribe_toggle.visible).is_true()
	assert_bool(travel_map._travel_button.disabled).is_true()
	assert_bool(travel_map._selected_label.text.contains("Bribe required")).is_true()
	assert_int(inventory.item_count(campaign_id, career_id, &"silver_shekel")).is_equal(
		silver_before_preview
	)
	travel_map._on_bribe_toggled(true)
	assert_bool(travel_map.requires_gate_bribe()).is_true()
	assert_bool(travel_map._travel_button.disabled).is_false()
	assert_int(inventory.item_count(campaign_id, career_id, &"silver_shekel")).is_equal(
		silver_before_preview
	)
	travel_map.queue_free()
	resolver.dispose()
	await get_tree().process_frame
	await get_tree().process_frame
	assert_bool(database.close_database()).is_true()
	assert_int(Node.get_orphan_node_ids().size()).is_equal(0)


func test_marshland_dialogue_ui_dispatches_to_resolver_command() -> void:
	var database := CampaignDB.new()
	assert_bool(database.open_database(":memory:")).is_true()
	var context: Dictionary = _create_campaign(database, "marshland-ui-command")
	var campaign_id: String = str(context["campaign_id"])
	var career_id: String = str(context["career_id"])
	var actor_id: String = str(context["actor_id"])
	var career_engine := CareerEngine.new()
	var content_catalog: ContentCatalog = _get_content_catalog(context.get("catalog"))
	assert_object(content_catalog).is_not_null()
	assert_bool(career_engine.configure(database, content_catalog)).is_true()
	(
		assert_bool(
			career_engine.set_career_state_value(
				campaign_id, career_id, "gate_curfew_active", false
			)
		)
		. is_true()
	)
	(
		assert_bool(
			career_engine.set_career_state_value(
				campaign_id, career_id, "nabu_onboarding_seen", true
			)
		)
		. is_true()
	)
	(
		assert_bool(
			career_engine.set_career_state_value(
				campaign_id, career_id, "nabu_onboarding_completed", true
			)
		)
		. is_true()
	)
	assert_bool(database._set_current_location(campaign_id, actor_id, "outer_village")).is_true()
	var desk: StorehouseDeskPresenter = DESK_SCENE.instantiate() as StorehouseDeskPresenter
	assert_object(desk).is_not_null()
	add_child(desk)
	await get_tree().process_frame
	assert_bool(desk.configure(context)).is_true()
	var inventory: InventoryService = desk._resolver.get_inventory_service()
	assert_bool(inventory.add_item(campaign_id, career_id, &"silver_shekel", 1, true)).is_true()
	var silver_before_toll: int = inventory.item_count(campaign_id, career_id, &"silver_shekel")
	desk._maybe_start_marshland_encounter()
	assert_bool(is_instance_valid(desk._open_file_dialogue_balloon)).is_true()
	(
		assert_bool(
			ActionValue.to_bool(desk._open_file_dialogue_state.read_context("marshland_authority"))
		)
		. is_false()
	)
	assert_bool(desk._resolve_marshland_encounter("pay_toll")).is_true()
	assert_int(inventory.item_count(campaign_id, career_id, &"silver_shekel")).is_equal(
		silver_before_toll - 1
	)
	var records: Array[Dictionary] = (
		database
		. query(
			"SELECT id FROM work_records WHERE campaign_id = ? AND document_type = 'marshland_encounter';",
			[campaign_id]
		)
	)
	assert_int(records.size()).is_equal(1)
	desk._close_open_file_dialogue()
	desk._resolver.dispose()
	desk.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	assert_bool(database.close_database()).is_true()
	assert_int(Node.get_orphan_node_ids().size()).is_equal(0)


func test_marshland_authority_uses_footwear_rank_and_armed_watch_ability() -> void:
	var database := CampaignDB.new()
	assert_bool(database.open_database(":memory:")).is_true()
	var context: Dictionary = _create_campaign(database, "nabu-marshland-gear")
	var resolver: ActionResolver = _create_resolver(context)
	var campaign_id: String = str(context["campaign_id"])
	var career_id: String = str(context["career_id"])
	var gear_context: Dictionary = _build_context(context, resolver)
	assert_bool(ActionValue.to_bool(gear_context.get("has_equipped_footwear", false))).is_false()
	assert_bool(ActionValue.to_bool(gear_context.get("marshland_authority", true))).is_false()
	var inventory: InventoryService = resolver.get_inventory_service()
	(
		assert_bool(inventory.add_item(campaign_id, career_id, &"reinforced_reed_sandals", 1, true))
		. is_true()
	)
	var sandals_slot: int = _find_bag_slot(
		inventory, campaign_id, career_id, &"reinforced_reed_sandals"
	)
	assert_bool(sandals_slot >= 0).is_true()
	assert_bool(inventory.equip(campaign_id, career_id, sandals_slot)).is_true()
	gear_context = _build_context(context, resolver)
	assert_bool(ActionValue.to_bool(gear_context.get("has_equipped_footwear", false))).is_true()
	assert_bool(ActionValue.to_bool(gear_context.get("marshland_authority", false))).is_true()
	assert_bool(inventory.unequip(campaign_id, career_id, &"footwear")).is_true()
	(
		assert_bool(
			database.execute(
				"UPDATE careers SET rank_value = 1 WHERE campaign_id = ? AND id = ?;",
				[campaign_id, career_id]
			)
		)
		. is_true()
	)
	gear_context = _build_context(context, resolver)
	assert_int(ActionValue.to_int(gear_context.get("rank_value", 0))).is_equal(1)
	assert_bool(ActionValue.to_bool(gear_context.get("marshland_authority", false))).is_true()
	assert_bool(database.close_database()).is_true()

	var watch_database := CampaignDB.new()
	assert_bool(watch_database.open_database(":memory:")).is_true()
	var watch_context: Dictionary = _create_campaign(
		watch_database, "nabu-marshland-watch", "martial"
	)
	var watch_resolver: ActionResolver = _create_resolver(watch_context)
	var watch_campaign: String = str(watch_context["campaign_id"])
	var watch_career: String = str(watch_context["career_id"])
	var watch_engine: CareerEngine = CareerEngine.new()
	var watch_catalog: ContentCatalog = watch_context["catalog"]
	assert_bool(watch_engine.configure(watch_database, watch_catalog)).is_true()
	var career: Dictionary = watch_engine.get_career(watch_campaign, watch_career)
	var state: Dictionary = ActionValue.to_dictionary(career.get("career_state", {})).duplicate(
		true
	)
	var ability_value: Variant = state.get("skill_ability", {})
	var ability_state: Dictionary = ActionValue.to_dictionary(ability_value).duplicate(true)
	var tree_value: Variant = ability_state.get("tree_data", {})
	var tree_data: Dictionary = ActionValue.to_dictionary(tree_value).duplicate(true)
	tree_data["points"] = 0
	tree_data["ranks"] = {
		"military_records": 3,
		"military_testimony": 1,
	}
	ability_state["tree_data"] = tree_data
	state["skill_ability"] = ability_state
	(
		assert_bool(
			watch_database.execute(
				"UPDATE careers SET career_state_json = ? WHERE campaign_id = ? AND id = ?;",
				[JSON.stringify(state), watch_campaign, watch_career]
			)
		)
		. is_true()
	)
	var skill_service: SkillAbilityService = watch_resolver.get_skill_ability_service()
	(
		assert_bool(
			skill_service.arm_ability(
				watch_campaign,
				watch_career,
				&"ability_military_witness",
				str(watch_context["institution_id"])
			)
		)
		. is_true()
	)

	var watch_flags: Dictionary = _build_context(watch_context, watch_resolver)
	assert_bool(ActionValue.to_bool(watch_flags.get("watch_backing", false))).is_true()
	assert_bool(ActionValue.to_bool(watch_flags.get("marshland_authority", false))).is_true()
	assert_bool(watch_database.close_database()).is_true()


func test_grudge_engine_registers_assignment_beneficiary_and_victim_from_work_records() -> void:
	var database := CampaignDB.new()
	assert_bool(database.open_database(":memory:")).is_true()
	var context: Dictionary = _create_campaign(database, "nabu-grudge-provenance")
	var catalog: ContentCatalog = context["catalog"]
	for assignment_id: StringName in [
		&"boundary_stone",
		&"requisition_shortfall",
		&"missing_witness",
		&"apprentice_indenture",
		&"dowry_register",
		&"muster_tablet",
	]:
		var assignment: AssignmentDef = catalog.assignments[assignment_id]
		var beneficiary_id: StringName = StringName(
			str(assignment.metadata.get("beneficiary_actor_id", ""))
		)
		var victim_id: StringName = StringName(str(assignment.metadata.get("victim_actor_id", "")))
		assert_bool(catalog.actors.has(beneficiary_id)).is_true()
		assert_bool(catalog.actors.has(victim_id)).is_true()
	var career_engine := CareerEngine.new()
	assert_bool(career_engine.configure(database, catalog)).is_true()
	var campaign_id: String = str(context["campaign_id"])
	var institution_id: String = str(context["institution_id"])
	for index: int in range(24):
		var tags: Array[String] = []
		if index == 23:
			tags.append("cooked_books")
		(
			assert_bool(
				(
					career_engine
					. append_work_record(
						{
							"campaign_id": campaign_id,
							"actor_id": str(context["actor_id"]),
							"institution_id": institution_id,
							"document_type": "boundary_deed",
							"subject": "The Boundary Stone Dispute",
							"outcome": "entered",
							"consequence": "A household's claim was written into the record.",
							"created_tick": index,
							"source_work_record_id": "",
							"is_forged": false,
							"action_type": "stamp",
							"payload":
							{
								"assignment_id": "boundary_stone",
								"beneficiary_actor_id": "amar_sin",
								"victim_actor_id": "ninkalla_date_grower",
							},
							"consequences": {"record_tags": tags},
							"record_id": "%s-grudge-work-%d" % [campaign_id, index],
							"era_id": "uruk",
							"petitioner_id": "amar_sin",
							"created_period": 10,
						}
					)
				)
			)
			. is_true()
		)
	assert_bool(database._set_campaign_period(campaign_id, 10)).is_true()
	var grudge_engine := GrudgeEngine.new()
	assert_bool(grudge_engine.configure(database, catalog)).is_true()
	var result: Dictionary = grudge_engine.prepare_encounter(
		campaign_id, &"uruk", catalog.challenges[&"high_audit"], 10
	)
	assert_bool(ActionValue.to_bool(result.get("eligible", false))).is_true()
	var ledger: GrudgeLedgerRepository = database.get_grudge_ledger_repository()
	var grudges: Array[Dictionary] = ledger.get_unresolved_grudges(campaign_id)
	assert_int(grudges.size()).is_equal(1)
	assert_str(str(grudges[0].get("beneficiary_actor_id", ""))).is_equal("amar_sin")
	assert_str(str(grudges[0].get("victim_actor_id", ""))).is_equal("ninkalla_date_grower")
	assert_bool(database.close_database()).is_true()


func test_onboarding_expiry_clears_curfew_and_persists_negligence_and_grudge() -> void:
	var campaign_id: String = "nabu-expiry-recovery"
	var manager: SaveManager = SaveManager.new()
	manager.delete_save(campaign_id)
	var database: CampaignDB = manager.prepare_new_campaign()
	assert_object(database).is_not_null()
	if database == null:
		return
	var context: Dictionary = _create_campaign(database, campaign_id)
	var catalog: ContentCatalog = context["catalog"]
	var resolver: ActionResolver = _create_resolver(context)
	var career_id: String = str(context["career_id"])
	var period_before: int = database._get_campaign_period(campaign_id)
	var open_file: Dictionary = resolver.get_open_file_service().get_open_file(
		campaign_id, career_id, &"onboarding_grain_bay"
	)
	assert_int(ActionValue.to_int(open_file.get("remaining_periods", 0))).is_equal(6)
	var advance_command: ActionCommand = ActionCommand.new()
	advance_command.command_id = "expire-onboarding-seven-periods"
	advance_command.actor_id = str(context["actor_id"])
	advance_command.action_type = &"advance_period"
	advance_command.issued_tick = context["clock"].tick
	advance_command.payload = {
		"campaign_id": campaign_id,
		"career_id": career_id,
		"era_id": "uruk",
		"institution_id": str(context["institution_id"]),
		"amount": 7,
	}
	var advanced: ResolutionResult = resolver.advance_period(advance_command)
	assert_bool(advanced.accepted).is_true()
	assert_int(database._get_campaign_period(campaign_id)).is_equal(period_before + 7)
	(
		assert_bool(
			(
				resolver
				. get_open_file_service()
				. get_open_file(campaign_id, career_id, &"onboarding_grain_bay")
				. is_empty()
			)
		)
		. is_true()
	)
	var career: Dictionary = resolver._career_engine.get_career(campaign_id, career_id)
	var career_state: Dictionary = career.get("career_state", {})
	assert_bool(ActionValue.to_bool(career_state.get("gate_curfew_active", true))).is_false()
	assert_bool(ActionValue.to_bool(career_state.get("nabu_onboarding_completed", false))).is_true()
	var records: Array[Dictionary] = database.query(
		"SELECT document_type, outcome FROM work_records WHERE campaign_id = ?;", [campaign_id]
	)
	assert_int(records.size()).is_equal(1)
	assert_str(str(records[0].get("document_type", ""))).is_equal("negligence_notice")
	assert_str(str(records[0].get("outcome", ""))).is_equal("expired")
	var grudges: Array[Dictionary] = database.query(
		"SELECT event_kind, grudge_weight FROM grudge_ledger WHERE campaign_id = ?;", [campaign_id]
	)
	assert_int(grudges.size()).is_equal(1)
	assert_str(str(grudges[0].get("event_kind", ""))).is_equal("open_file_negligence")
	assert_int(ActionValue.to_int(grudges[0].get("grudge_weight", 0))).is_equal(1)
	(
		assert_int(database.get_grudge_ledger_repository().get_cumulative_audit_heat(campaign_id))
		. is_equal(1)
	)
	assert_bool(manager.finalize_new_campaign(campaign_id)).is_true()
	assert_bool(manager.close_database()).is_true()

	database = manager.load_campaign(campaign_id)
	assert_object(database).is_not_null()
	if database != null:
		var restored_engine: CareerEngine = CareerEngine.new()
		assert_bool(restored_engine.configure(database, catalog)).is_true()
		var restored_career: Dictionary = restored_engine.get_career(campaign_id, career_id)
		var restored_state: Dictionary = restored_career.get("career_state", {})
		assert_bool(ActionValue.to_bool(restored_state.get("gate_curfew_active", true))).is_false()
		(
			assert_bool(ActionValue.to_bool(restored_state.get("nabu_onboarding_completed", false)))
			. is_true()
		)
		var restored_files_value: Variant = restored_state.get("open_files", [])
		var restored_files: Array = restored_files_value if restored_files_value is Array else []
		assert_int(restored_files.size()).is_equal(0)
		(
			assert_int(
				(
					database
					. query(
						"SELECT id FROM work_records WHERE campaign_id = ? AND document_type = 'negligence_notice';",
						[campaign_id]
					)
					. size()
				)
			)
			. is_equal(1)
		)
		(
			assert_int(
				(
					database
					. query("SELECT id FROM grudge_ledger WHERE campaign_id = ?;", [campaign_id])
					. size()
				)
			)
			. is_equal(1)
		)
	assert_bool(manager.close_database()).is_true()
	assert_bool(manager.delete_save(campaign_id)).is_true()


func test_succession_closes_parent_onboarding_and_gen_two_starts_fresh() -> void:
	var database: CampaignDB = CampaignDB.new()
	assert_bool(database.open_database(":memory:")).is_true()
	var campaign_id: String = "nabu-succession-reset"
	var context: Dictionary = _create_campaign(database, campaign_id)
	var resolver: ActionResolver = _create_resolver(context)
	var career_id: String = str(context["career_id"])
	var parent: Dictionary = resolver._career_engine.get_career(campaign_id, career_id)
	var parent_state: Dictionary = parent.get("career_state", {})
	assert_bool(ActionValue.to_bool(parent_state.get("gate_curfew_active", false))).is_true()
	(
		assert_bool(
			(
				resolver
				. get_open_file_service()
				. get_open_file(campaign_id, career_id, &"onboarding_grain_bay")
				. is_empty()
			)
		)
		. is_false()
	)
	assert_bool(database._set_campaign_period(campaign_id, 60)).is_true()
	context["clock"].tick = 60
	(
		assert_bool(resolver.retire_succession(campaign_id, career_id, str(context["actor_id"])))
		. is_true()
	)
	var successor: Dictionary = resolver.spawn_successor(
		campaign_id, str(context["actor_id"]), "Enlil-barni II"
	)
	assert_bool(successor.is_empty()).is_false()
	var parent_after: Dictionary = resolver._career_engine.get_career(campaign_id, career_id)
	var parent_after_state: Dictionary = parent_after.get("career_state", {})
	var parent_files_value: Variant = parent_after_state.get("open_files", [])
	var parent_files: Array = parent_files_value if parent_files_value is Array else []
	assert_int(parent_files.size()).is_equal(0)
	assert_bool(ActionValue.to_bool(parent_after_state.get("gate_curfew_active", true))).is_false()
	assert_str(str(parent_after_state.get("pending_nabu_milestone", "x"))).is_empty()
	var pending_value: Variant = parent_after_state.get("pending_nabu_milestones", [])
	var pending: Array = pending_value if pending_value is Array else []
	assert_int(pending.size()).is_equal(0)
	var successor_actor_id: String = str(successor.get("actor_id", ""))
	var successor_career_id: String = str(successor.get("career_id", ""))
	var successor_career: Dictionary = resolver._career_engine.get_career(
		campaign_id, successor_career_id
	)
	var successor_state: Dictionary = successor_career.get("career_state", {})
	assert_bool(ActionValue.to_bool(successor_state.get("gate_curfew_active", false))).is_false()
	assert_bool(ActionValue.to_bool(successor_state.get("nabu_onboarding_seen", false))).is_false()
	(
		assert_bool(ActionValue.to_bool(successor_state.get("nabu_onboarding_completed", false)))
		. is_false()
	)
	(
		assert_bool(
			(
				resolver
				. get_open_file_service()
				. get_open_file(campaign_id, successor_career_id, &"onboarding_grain_bay")
				. is_empty()
			)
		)
		. is_true()
	)
	assert_str(str(database.get_active_career(campaign_id).get("actor_id", ""))).is_equal(
		successor_actor_id
	)
	resolver.dispose()
	assert_bool(database.close_database()).is_true()
	assert_int(Node.get_orphan_node_ids().size()).is_equal(0)


func test_marshland_encounter_survives_save_manager_round_trip() -> void:
	var campaign_id: String = "marshland-save-roundtrip"
	var manager: SaveManager = SaveManager.new()
	manager.delete_save(campaign_id)
	var database: CampaignDB = manager.prepare_new_campaign()
	assert_object(database).is_not_null()
	if database == null:
		return
	var context: Dictionary = _create_campaign(database, campaign_id)
	var catalog: ContentCatalog = context["catalog"]
	var career_id: String = str(context["career_id"])
	var resolver: ActionResolver = _create_resolver(context)
	var career: Dictionary = resolver._career_engine.get_career(campaign_id, career_id)
	var career_state: Dictionary = (
		ActionValue.to_dictionary(career.get("career_state", {})).duplicate(true)
	)
	career_state["gate_curfew_active"] = false
	career_state["nabu_onboarding_seen"] = true
	career_state["nabu_onboarding_completed"] = true
	(
		assert_bool(
			database.execute(
				"UPDATE careers SET career_state_json = ? WHERE campaign_id = ? AND id = ?;",
				[JSON.stringify(career_state), campaign_id, career_id]
			)
		)
		. is_true()
	)
	(
		assert_bool(
			database._set_current_location(campaign_id, str(context["actor_id"]), "outer_village")
		)
		. is_true()
	)
	var inventory: InventoryService = resolver.get_inventory_service()
	if inventory.item_count(campaign_id, career_id, &"silver_shekel") < 1:
		assert_bool(inventory.add_item(campaign_id, career_id, &"silver_shekel", 1, true)).is_true()
	var silver_before: int = inventory.item_count(campaign_id, career_id, &"silver_shekel")
	var expected_silver: int = silver_before - 1
	(
		assert_bool(
			resolver.resolve_marshland_encounter(
				campaign_id,
				career_id,
				str(context["actor_id"]),
				&"uruk",
				str(context["institution_id"]),
				"pay_toll"
			)
		)
		. is_true()
	)
	assert_int(inventory.item_count(campaign_id, career_id, &"silver_shekel")).is_equal(
		expected_silver
	)
	var resolved_career: Dictionary = resolver._career_engine.get_career(campaign_id, career_id)
	var resolved_state: Dictionary = resolved_career.get("career_state", {})
	(
		assert_bool(ActionValue.to_bool(resolved_state.get("marshland_encounter_resolved", false)))
		. is_true()
	)
	(
		assert_int(ActionValue.to_int(resolved_state.get("last_marshland_encounter_period", -1)))
		. is_equal(database._get_campaign_period(campaign_id))
	)
	resolver.dispose()
	await get_tree().process_frame
	assert_int(Node.get_orphan_node_ids().size()).is_equal(0)
	assert_bool(manager.finalize_new_campaign(campaign_id)).is_true()
	assert_bool(manager.close_database()).is_true()
	database = manager.load_campaign(campaign_id)
	assert_object(database).is_not_null()
	if database != null:
		var restored_engine: CareerEngine = CareerEngine.new()
		assert_bool(restored_engine.configure(database, catalog)).is_true()
		var restored: Dictionary = restored_engine.get_career(campaign_id, career_id)
		var restored_state: Dictionary = restored.get("career_state", {})
		(
			assert_bool(
				ActionValue.to_bool(restored_state.get("marshland_encounter_resolved", false))
			)
			. is_true()
		)
		(
			assert_bool(ActionValue.to_bool(restored_state.get("marshland_humiliated", false)))
			. is_true()
		)
		(
			assert_int(
				ActionValue.to_int(restored_state.get("last_marshland_encounter_period", -1))
			)
			. is_equal(database._get_campaign_period(campaign_id))
		)
		assert_str(database._get_current_location(campaign_id, str(context["actor_id"]))).is_equal(
			"outer_village"
		)
		var restored_inventory: InventoryService = InventoryService.new()
		assert_bool(restored_inventory.configure(database, catalog)).is_true()
		(
			assert_int(restored_inventory.item_count(campaign_id, career_id, &"silver_shekel"))
			. is_equal(expected_silver)
		)
		(
			assert_int(
				(
					database
					. query(
						(
							"SELECT id FROM work_records WHERE campaign_id = ? "
							+ "AND document_type = 'marshland_encounter';"
						),
						[campaign_id]
					)
					. size()
				)
			)
			. is_equal(1)
		)
	assert_bool(manager.close_database()).is_true()
	assert_bool(manager.delete_save(campaign_id)).is_true()


func test_nabu_milestones_are_one_shot_and_survive_save_reload() -> void:
	var manager := SaveManager.new()
	var database: CampaignDB = manager.prepare_new_campaign()
	assert_object(database).is_not_null()
	if database == null:
		return
	var catalog: ContentCatalog = _load_catalog()
	var setup := CampaignSetup.new()
	assert_bool(setup.configure(database, catalog)).is_true()
	var career: CareerDef = catalog.careers[&"civil"]
	var institution: InstitutionDef = catalog.institutions[StringName(
		str(career.metadata.get("starting_institution_id", "storehouse"))
	)]
	var rng := SimRng.new()
	rng.seed_rng(30031)
	var clock := SimClock.new()
	var campaign_id := "nabu-milestone-save"
	var career_id := "nabu-milestone-career"
	var actor_id := "nabu-milestone-actor"
	var options: Dictionary = {
		"campaign_id": campaign_id,
		"actor_id": actor_id,
		"actor_name": "Test Scribe",
		"lineage_id": "nabu-milestone-lineage",
		"lineage_name": "Household of the Record",
		"career_id": career_id,
		"career_def_id": "civil",
		"institution_id": "nabu-milestone-institution",
		"institution_def_id": str(institution.id),
		"era_id": "uruk",
		"origin_id": "city",
		"backstory_answers": {"household_trade": "grain", "first_lesson": "elder"},
		"rng_seed": 30031,
		"created_at": "nabu_milestone_save",
	}
	assert_bool(setup.initialize_campaign(rng, clock, options)).is_true()
	var resolver := ActionResolver.new()
	assert_bool(resolver.configure(database, catalog, rng, clock)).is_true()
	(
		assert_bool(resolver._queue_nabu_milestone(campaign_id, career_id, "first_rank_promotion"))
		. is_true()
	)
	(
		assert_bool(resolver._queue_nabu_milestone(campaign_id, career_id, "first_rank_promotion"))
		. is_true()
	)
	var career_engine := CareerEngine.new()
	assert_bool(career_engine.configure(database, catalog)).is_true()
	var current: Dictionary = career_engine.get_career(campaign_id, career_id)
	var career_state: Dictionary = current.get("career_state", {})
	var pending_value: Variant = career_state.get("pending_nabu_milestones", [])
	var pending: Array = pending_value if pending_value is Array else []
	assert_int(pending.size()).is_equal(1)
	assert_str(str(career_state.get("pending_nabu_milestone", ""))).is_equal("first_rank_promotion")
	career_state["broken_curfew"] = true
	career_state["nabu_attitude"] = -1
	career_state["heavy_cooked_books"] = true
	(
		assert_bool(
			database.execute(
				"UPDATE careers SET career_state_json = ? WHERE campaign_id = ? AND id = ?;",
				[JSON.stringify(career_state), campaign_id, career_id]
			)
		)
		. is_true()
	)
	assert_bool(manager.finalize_new_campaign(campaign_id)).is_true()
	assert_bool(manager.close_database()).is_true()
	database = manager.load_campaign(campaign_id)
	assert_object(database).is_not_null()
	if database != null:
		var restored := CareerEngine.new()
		assert_bool(restored.configure(database, catalog)).is_true()
		var restored_career: Dictionary = restored.get_career(campaign_id, career_id)
		var restored_state: Dictionary = restored_career.get("career_state", {})
		assert_bool(ActionValue.to_bool(restored_state.get("gate_curfew_active", false))).is_true()
		assert_bool(ActionValue.to_bool(restored_state.get("broken_curfew", false))).is_true()
		assert_bool(ActionValue.to_bool(restored_state.get("heavy_cooked_books", false))).is_true()
		(
			assert_bool(
				ActionValue.to_bool(
					ActionValue.to_dictionary(restored_state.get("nabu_milestones", {})).get(
						"first_rank_promotion", false
					)
				)
			)
			. is_true()
		)
		assert_str(str(restored_state.get("pending_nabu_milestone", ""))).is_equal(
			"first_rank_promotion"
		)
	assert_bool(manager.close_database()).is_true()
	assert_bool(manager.delete_save(campaign_id)).is_true()


func test_nabu_milestone_dialogues_are_one_shot_and_reflect_record_history() -> void:
	var database := CampaignDB.new()
	assert_bool(database.open_database(":memory:")).is_true()
	var context: Dictionary = _create_campaign(database, "nabu-milestone-dialogue")
	var resolver: ActionResolver = _create_resolver(context)
	var campaign_id: String = str(context["campaign_id"])
	var career_id: String = str(context["career_id"])
	var career_engine := CareerEngine.new()
	var catalog: ContentCatalog = context["catalog"]
	assert_bool(career_engine.configure(database, catalog)).is_true()
	for index: int in range(2):
		(
			assert_bool(
				(
					career_engine
					. append_work_record(
						{
							"campaign_id": campaign_id,
							"actor_id": str(context["actor_id"]),
							"institution_id": str(context["institution_id"]),
							"document_type": "altered_storehouse_tally",
							"subject": "A quiet Margin",
							"outcome": "figures amended",
							"consequence": "The record was made to look cleaner than the grain.",
							"created_tick": index + 1,
							"source_work_record_id": "",
							"is_forged": false,
							"action_type": "silence",
							"payload": {},
							"consequences": {"record_tags": ["cooked_books", "underworld_heat"]},
							"record_id": "%s-cooked-books-%d" % [campaign_id, index],
							"era_id": "uruk",
							"petitioner_id": "gudea",
							"created_period": 1,
						}
					)
				)
			)
			. is_true()
		)
	var career: Dictionary = career_engine.get_career(campaign_id, career_id)
	var state: Dictionary = ActionValue.to_dictionary(career.get("career_state", {})).duplicate(
		true
	)
	state["broken_curfew"] = true
	state["nabu_attitude"] = -1
	(
		assert_bool(
			database.execute(
				"UPDATE careers SET career_state_json = ? WHERE campaign_id = ? AND id = ?;",
				[JSON.stringify(state), campaign_id, career_id]
			)
		)
		. is_true()
	)
	(
		assert_bool(resolver._queue_nabu_milestone(campaign_id, career_id, "first_rank_promotion"))
		. is_true()
	)
	(
		assert_bool(resolver._queue_nabu_milestone(campaign_id, career_id, "first_rank_promotion"))
		. is_true()
	)
	(
		assert_bool(
			resolver._queue_nabu_milestone(campaign_id, career_id, "first_challenge_warning")
		)
		. is_true()
	)
	var desk_scene: PackedScene = DESK_SCENE
	assert_object(desk_scene).is_not_null()
	var desk := desk_scene.instantiate() as StorehouseDeskPresenter
	add_child(desk)
	await get_tree().process_frame
	assert_bool(desk.configure(context)).is_true()
	desk._close_open_file_dialogue()
	desk._maybe_start_pending_nabu_milestone()
	assert_bool(is_instance_valid(desk._open_file_dialogue_balloon)).is_true()
	var first_state: OpenFileDialogueState = desk._open_file_dialogue_state
	assert_str(str(first_state.read_context("mentor_milestone_kind"))).is_equal(
		"first_rank_promotion"
	)
	assert_bool(ActionValue.to_bool(first_state.read_context("broken_curfew"))).is_true()
	assert_int(ActionValue.to_int(first_state.read_context("nabu_attitude"))).is_equal(-1)
	assert_bool(ActionValue.to_bool(first_state.read_context("heavy_cooked_books"))).is_true()
	assert_int(ActionValue.to_int(first_state.read_context("underworld_heat"))).is_equal(2)
	assert_bool(first_state.complete_current_beat()).is_true()
	desk._close_open_file_dialogue()
	await get_tree().process_frame
	desk._maybe_start_pending_nabu_milestone()
	assert_bool(is_instance_valid(desk._open_file_dialogue_balloon)).is_true()
	var second_state: OpenFileDialogueState = desk._open_file_dialogue_state
	assert_str(str(second_state.read_context("mentor_milestone_kind"))).is_equal(
		"first_challenge_warning"
	)
	assert_bool(second_state.complete_current_beat()).is_true()
	desk._close_open_file_dialogue()
	await get_tree().process_frame
	desk._maybe_start_pending_nabu_milestone()
	assert_bool(is_instance_valid(desk._open_file_dialogue_balloon)).is_false()
	career = career_engine.get_career(campaign_id, career_id)
	state = ActionValue.to_dictionary(career.get("career_state", {}))
	var queued_value: Variant = state.get("pending_nabu_milestones", [])
	var queued: Array = queued_value if queued_value is Array else []
	assert_int(queued.size()).is_equal(0)
	assert_str(str(state.get("pending_nabu_milestone", ""))).is_equal("")
	(
		assert_bool(
			ActionValue.to_bool(
				ActionValue.to_dictionary(state.get("nabu_milestones", {})).get(
					"first_rank_promotion", false
				)
			)
		)
		. is_true()
	)
	(
		assert_bool(
			ActionValue.to_bool(
				ActionValue.to_dictionary(state.get("nabu_milestones", {})).get(
					"first_challenge_warning", false
				)
			)
		)
		. is_true()
	)
	desk.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	assert_bool(database.close_database()).is_true()
	assert_int(Node.get_orphan_node_ids().size()).is_equal(0)


func test_open_file_dialogue_teardown_leaves_no_orphan_nodes() -> void:
	var database := CampaignDB.new()
	assert_bool(database.open_database(":memory:")).is_true()
	var context: Dictionary = _create_campaign(database, "nabu-dialogue-teardown")
	var desk_scene: PackedScene = DESK_SCENE
	assert_object(desk_scene).is_not_null()
	var desk := desk_scene.instantiate() as StorehouseDeskPresenter
	add_child(desk)
	await get_tree().process_frame
	assert_bool(desk.configure(context)).is_true()
	assert_bool(is_instance_valid(desk._open_file_dialogue_balloon)).is_true()
	desk._close_open_file_dialogue()
	desk.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	assert_bool(database.close_database()).is_true()
	assert_int(Node.get_orphan_node_ids().size()).is_equal(0)
