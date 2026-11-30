extends GdUnitTestSuite


func _load_catalog() -> ContentCatalog:
	var catalog: ContentCatalog = ContentCatalog.new()
	assert_bool(catalog.load_from_group_path("res://content/content_group.tres")).is_true()
	var errors: PackedStringArray = ContentValidator.new().validate(catalog)
	assert_int(errors.size()).is_equal(0)
	return catalog


func _create_campaign(
	database: CampaignDB,
	catalog: ContentCatalog,
	campaign_id: String,
	career_key: StringName = &"civil",
	institution_key: StringName = &"storehouse"
) -> Dictionary:
	var rng: SimRng = SimRng.new()
	var clock: SimClock = SimClock.new()
	var career_definition: CareerDef = catalog.careers[career_key]
	var institution_definition: InstitutionDef = catalog.institutions[institution_key]
	var setup: CampaignSetup = CampaignSetup.new()
	assert_bool(setup.configure(database, catalog)).is_true()
	var options: Dictionary = {
		"campaign_id": campaign_id,
		"actor_id": "scribe-" + campaign_id,
		"actor_name": "Enlil-barni",
		"lineage_id": "lineage-" + campaign_id,
		"lineage_name": "Household of the Measure",
		"career_id": "career-" + campaign_id,
		"career_def_id": str(career_definition.id),
		"institution_id": "institution-" + campaign_id,
		"institution_def_id": str(institution_definition.id),
		"era_id": "uruk",
		"origin_id": "city",
		"backstory_answers": {"household_trade": "grain", "first_lesson": "elder"},
		"rng_seed": 2801,
		"created_at": "dynamic_slips_test",
	}
	assert_bool(setup.initialize_campaign(rng, clock, options)).is_true()
	var career_engine: CareerEngine = CareerEngine.new()
	assert_bool(career_engine.configure(database, catalog)).is_true()
	return {
		"campaign_id": campaign_id,
		"actor_id": str(options["actor_id"]),
		"career_id": str(options["career_id"]),
		"institution_id": str(options["institution_id"]),
		"career_engine": career_engine,
		"rng": rng,
		"clock": clock,
	}


func _set_docket(
	database: CampaignDB,
	campaign_id: String,
	career_id: String,
	assignment_ids: Array[StringName],
	institution_id: String
) -> void:
	var rows: Array[Dictionary] = database.query(
		"SELECT career_state_json FROM careers WHERE campaign_id = ? AND id = ?;",
		[campaign_id, career_id]
	)
	assert_int(rows.size()).is_equal(1)
	var parsed: Variant = JSON.parse_string(str(rows[0].get("career_state_json", "{}")))
	var state: Dictionary = parsed if parsed is Dictionary else {}
	var ids: Array[String] = []
	for assignment_id: StringName in assignment_ids:
		ids.append(str(assignment_id))
	state["current_docket"] = ids
	state["docket_period"] = database._get_campaign_period(campaign_id)
	state["docket_era_id"] = "uruk"
	state["docket_institution_id"] = institution_id
	state["docket_location_id"] = "storehouse"
	(
		assert_bool(
			database.execute(
				"UPDATE careers SET career_state_json = ? WHERE campaign_id = ? AND id = ?;",
				[JSON.stringify(state), campaign_id, career_id]
			)
		)
		. is_true()
	)


func _resolve(
	resolver: ActionResolver,
	options: Dictionary,
	assignment: AssignmentDef,
	action_type: StringName,
	command_id: String,
	margin_id: String = ""
) -> ResolutionResult:
	var command: ActionCommand = ActionCommand.new()
	command.command_id = command_id
	command.actor_id = str(options["actor_id"])
	command.action_type = &"resolve_assignment"
	var clock: SimClock = options["clock"]
	command.issued_tick = clock.tick
	command.payload = {
		"campaign_id": str(options["campaign_id"]),
		"career_id": str(options["career_id"]),
		"assignment_id": str(assignment.id),
		"era_id": "uruk",
		"institution_id": str(options["institution_id"]),
		"action_type": str(action_type),
		"is_forged": action_type == &"forge",
		"has_authority": false,
		"document_type": str(assignment.metadata.get("document_type", "test_record")),
		"subject": assignment.display_name,
		"margin_id": margin_id,
	}
	return resolver.resolve_assignment(command)


func test_minor_npc_generation_is_repeatable_and_persists_on_resolution() -> void:
	var catalog: ContentCatalog = _load_catalog()
	var database: CampaignDB = CampaignDB.new()
	assert_bool(database.open_database()).is_true()
	var options: Dictionary = _create_campaign(database, catalog, "minor-npc-memory")
	var rng: SimRng = options["rng"]
	var clock: SimClock = options["clock"]
	var campaign_id: String = str(options["campaign_id"])
	var era: EraDef = catalog.eras[&"uruk"]
	var generator: NpcGeneratorService = NpcGeneratorService.new()
	assert_bool(generator.configure(database)).is_true()
	var first: Dictionary = generator.generate_minor_actor(
		campaign_id, era, "caravan_wharf", "weaver"
	)
	var second: Dictionary = generator.generate_minor_actor(
		campaign_id, era, "caravan_wharf", "weaver"
	)
	assert_str(str(first.get("id", ""))).is_equal(str(second.get("id", "")))
	assert_str(str(first.get("display_name", ""))).is_equal(str(second.get("display_name", "")))
	var authentic_names: Array[String] = [
		"Nanni",
		"Puzur",
		"Zuzu",
		"Ahu",
		"Dada",
		"Lugal-kug",
		"Ses-kalla",
		"Ur-abzu",
		"Ahaha",
		"Dushshuptu",
		"Immertu",
		"Aya",
		"Nin-kalla",
		"Geme-Sin",
		"Tabatu"
	]
	assert_bool(authentic_names.has(str(first.get("display_name", "")))).is_true()

	var resolver: ActionResolver = ActionResolver.new()
	assert_bool(resolver.configure(database, catalog, rng, clock)).is_true()
	var slip_service: SlipGeneratorService = SlipGeneratorService.new()
	assert_bool(slip_service.configure(database)).is_true()
	resolver._world_engine.set_resource(campaign_id, str(options["institution_id"]), "grain", 18.0)
	resolver._world_engine.set_resource(campaign_id, str(options["institution_id"]), "beer", 4.0)
	resolver._world_engine.set_resource(campaign_id, str(options["institution_id"]), "silver", 5.0)
	resolver._world_engine.set_resource(campaign_id, str(options["institution_id"]), "clay", 6.0)
	resolver._world_engine.set_resource(campaign_id, str(options["institution_id"]), "reed", 7.0)
	var slips: Array[AssignmentDef] = slip_service.generate_dynamic_slips(
		campaign_id, era, str(options["institution_id"]), "storehouse", 0
	)
	var intake: AssignmentDef
	for slip: AssignmentDef in slips:
		if str(slip.metadata.get("dynamic_category", "")) == "intake":
			intake = slip
	assert_bool(intake != null).is_true()
	var stockpile_value: Variant = intake.metadata.get("stockpile_snapshot", {})
	var stockpile: Dictionary = stockpile_value if stockpile_value is Dictionary else {}
	assert_bool(stockpile.has("grain")).is_true()
	assert_bool(stockpile.has("beer")).is_true()
	assert_bool(stockpile.has("clay")).is_true()
	assert_bool(stockpile.has("reed")).is_true()
	assert_bool(stockpile.has("silver")).is_true()
	catalog.assignments[intake.id] = intake
	_set_docket(
		database,
		campaign_id,
		str(options["career_id"]),
		[intake.id],
		str(options["institution_id"])
	)
	var resource_key: String = str(intake.metadata.get("intake_resource", "grain"))
	var before: float = resolver._world_engine.get_resource(
		campaign_id, str(options["institution_id"]), resource_key
	)
	var result: ResolutionResult = _resolve(
		resolver, options, intake, &"stamp", "minor-npc-resolution"
	)
	assert_bool(result.accepted).is_true()
	var after: float = resolver._world_engine.get_resource(
		campaign_id, str(options["institution_id"]), resource_key
	)
	assert_float(after - before).is_greater_equal(2.0)
	assert_float(after - before).is_less_equal(6.0)
	var actor_rows: Array[Dictionary] = database.query(
		"SELECT id, actor_kind FROM actors WHERE campaign_id = ? AND id = ?;",
		[campaign_id, str(intake.metadata.get("petitioner_id", ""))]
	)
	assert_int(actor_rows.size()).is_equal(1)
	assert_str(str(actor_rows[0].get("actor_kind", ""))).is_equal("minor_citizen")
	resolver.dispose()
	assert_bool(database.close_database()).is_true()
	assert_int(Node.get_orphan_node_ids().size()).is_equal(0)


func test_scarcity_doubles_ration_slip_probability() -> void:
	var catalog: ContentCatalog = _load_catalog()
	var database: CampaignDB = CampaignDB.new()
	assert_bool(database.open_database()).is_true()
	var options: Dictionary = _create_campaign(database, catalog, "ration-bias")
	var campaign_id: String = str(options["campaign_id"])
	var institution_id: String = str(options["institution_id"])
	var era: EraDef = catalog.eras[&"uruk"]
	var world: WorldEngine = WorldEngine.new()
	assert_bool(world.configure(database, catalog)).is_true()
	var generator: SlipGeneratorService = SlipGeneratorService.new()
	assert_bool(generator.configure(database)).is_true()
	world.set_resource(campaign_id, institution_id, "grain", 8.0)
	world.set_resource(campaign_id, institution_id, "beer", 2.0)
	var scarce_count: int = 0
	for period: int in range(80):
		for slip: AssignmentDef in generator.generate_dynamic_slips(
			campaign_id, era, institution_id, "storehouse", period
		):
			if str(slip.metadata.get("dynamic_category", "")) == "ration":
				scarce_count += 1
	world.set_resource(campaign_id, institution_id, "grain", 20.0)
	var plentiful_count: int = 0
	for period: int in range(100, 180):
		for slip: AssignmentDef in generator.generate_dynamic_slips(
			campaign_id, era, institution_id, "storehouse", period
		):
			if str(slip.metadata.get("dynamic_category", "")) == "ration":
				plentiful_count += 1
	assert_int(scarce_count).is_greater(plentiful_count)
	assert_bool(database.close_database()).is_true()


func test_flagship_errand_and_commission_collect_evidence_and_resolve() -> void:
	var catalog: ContentCatalog = _load_catalog()
	var commission: AssignmentDef = catalog.assignments[&"requisition_shortfall"]
	var errand: AssignmentDef = catalog.assignments[&"muster_tablet"]
	assert_str(str(commission.size)).is_equal("commission")
	assert_int(commission.deadline_periods).is_equal(3)
	assert_int(commission.beats.size()).is_equal(3)
	assert_str(str(errand.size)).is_equal("errand")
	assert_int(errand.deadline_periods).is_equal(2)
	assert_int(errand.beats.size()).is_equal(2)

	var database: CampaignDB = CampaignDB.new()
	assert_bool(database.open_database()).is_true()
	var options: Dictionary = _create_campaign(
		database, catalog, "flagship-files", &"martial", &"guard_house"
	)
	var rng: SimRng = options["rng"]
	var clock: SimClock = options["clock"]
	var campaign_id: String = str(options["campaign_id"])
	var career_id: String = str(options["career_id"])
	var institution_id: String = str(options["institution_id"])
	var resolver: ActionResolver = ActionResolver.new()
	assert_bool(resolver.configure(database, catalog, rng, clock)).is_true()
	resolver._world_engine.set_resource(campaign_id, institution_id, "grain", 24.0)
	var career_engine: CareerEngine = options["career_engine"]
	(
		assert_bool(career_engine.apply_skill_deltas(campaign_id, career_id, {"logistics": 5}))
		. is_true()
	)
	_set_docket(database, campaign_id, career_id, [commission.id, errand.id], institution_id)
	var service: OpenFileService = resolver.get_open_file_service()
	(
		assert_bool(service.accept_open_file(campaign_id, career_id, commission.id).is_empty())
		. is_false()
	)
	assert_bool(service.accept_open_file(campaign_id, career_id, errand.id).is_empty()).is_false()
	for beat: Dictionary in commission.beats:
		(
			assert_bool(
				service.complete_beat(
					campaign_id,
					career_id,
					commission.id,
					str(beat.get("id", "")),
					{"current_location_id": str(beat.get("location_id", ""))}
				)
			)
			. is_true()
		)
	for beat: Dictionary in errand.beats:
		(
			assert_bool(
				service.complete_beat(
					campaign_id,
					career_id,
					errand.id,
					str(beat.get("id", "")),
					{"current_location_id": str(beat.get("location_id", ""))}
				)
			)
			. is_true()
		)
	assert_bool(service.is_ready_to_resolve(campaign_id, career_id, commission.id)).is_true()
	assert_bool(service.is_ready_to_resolve(campaign_id, career_id, errand.id)).is_true()
	var commission_file: Dictionary = service.get_open_file(campaign_id, career_id, commission.id)
	var errand_file: Dictionary = service.get_open_file(campaign_id, career_id, errand.id)
	var commission_pieces_value: Variant = commission_file.get("collected_pieces", [])
	var commission_pieces: Array = (
		commission_pieces_value if commission_pieces_value is Array else []
	)
	var errand_pieces_value: Variant = errand_file.get("collected_pieces", [])
	var errand_pieces: Array = errand_pieces_value if errand_pieces_value is Array else []
	assert_int(commission_pieces.size()).is_equal(3)
	assert_int(errand_pieces.size()).is_equal(2)
	(
		assert_bool(
			(
				_resolve(resolver, options, commission, &"stamp", "commission-evidence-resolution")
				. accepted
			)
		)
		. is_true()
	)
	(
		assert_bool(
			_resolve(resolver, options, errand, &"ally", "errand-evidence-resolution").accepted
		)
		. is_true()
	)
	resolver.dispose()
	assert_bool(database.close_database()).is_true()
	assert_int(Node.get_orphan_node_ids().size()).is_equal(0)


func test_civic_margins_have_skill_gear_and_well_fed_gates() -> void:
	var catalog: ContentCatalog = _load_catalog()
	var canal: AssignmentDef = catalog.assignments[&"canal_levy"]
	var ration: AssignmentDef = catalog.assignments[&"ration_appeal"]
	var market: AssignmentDef = catalog.assignments[&"market_stall_charter"]
	assert_str(str(canal.margin_options[0].get("id", ""))).is_equal("quiet_silt_resurvey")
	assert_str(str(ration.margin_options[0].get("id", ""))).is_equal("pity_ration_slip")
	assert_str(str(market.margin_options[0].get("id", ""))).is_equal("omit_market_fee_wedge")
	var evaluator: ConditionEvaluator = ConditionEvaluator.new()
	var canal_gate: Dictionary = evaluator.evaluate_boolean(
		str(canal.margin_options[0].get("requires_expr", "")),
		{"skill_logistics": 2, "item_equipped_reed_stylus_sharpened": false}
	)
	assert_bool(ActionValue.to_bool(canal_gate.get("value", true))).is_false()
	var ration_gate: Dictionary = evaluator.evaluate_boolean(
		str(ration.margin_options[0].get("requires_expr", "")),
		{"skill_negotiation": 2, "well_fed": false, "item_count_barley_rations": 1}
	)
	assert_bool(ActionValue.to_bool(ration_gate.get("value", true))).is_false()
	var market_gate: Dictionary = evaluator.evaluate_boolean(
		str(market.margin_options[0].get("requires_expr", "")), {"skill_accounting": 2}
	)
	assert_bool(ActionValue.to_bool(market_gate.get("value", false))).is_true()


func test_market_margin_resolves_and_persists_its_effects() -> void:
	var catalog: ContentCatalog = _load_catalog()
	var assignment: AssignmentDef = catalog.assignments[&"market_stall_charter"]
	var database: CampaignDB = CampaignDB.new()
	assert_bool(database.open_database()).is_true()
	var options: Dictionary = _create_campaign(database, catalog, "market-margin-record")
	var rng: SimRng = options["rng"]
	var clock: SimClock = options["clock"]
	var campaign_id: String = str(options["campaign_id"])
	var career_id: String = str(options["career_id"])
	var institution_id: String = str(options["institution_id"])
	var resolver: ActionResolver = ActionResolver.new()
	assert_bool(resolver.configure(database, catalog, rng, clock)).is_true()
	var career_engine: CareerEngine = options["career_engine"]
	(
		assert_bool(career_engine.apply_skill_deltas(campaign_id, career_id, {"accounting": 5}))
		. is_true()
	)
	(
		assert_bool(resolver._world_engine.set_resource(campaign_id, institution_id, "silver", 5.0))
		. is_true()
	)
	_set_docket(database, campaign_id, career_id, [assignment.id], institution_id)
	var result: ResolutionResult = _resolve(
		resolver, options, assignment, &"stamp", "market-margin-effect", "omit_market_fee_wedge"
	)
	assert_bool(result.accepted).is_true()
	var rows: Array[Dictionary] = database.query(
		"SELECT payload_json FROM work_records WHERE campaign_id = ? AND id = ?;",
		[campaign_id, "market-margin-effect"]
	)
	assert_int(rows.size()).is_equal(1)
	var parsed: Variant = JSON.parse_string(str(rows[0].get("payload_json", "{}")))
	assert_bool(parsed is Dictionary).is_true()
	var payload: Dictionary = parsed if parsed is Dictionary else {}
	assert_str(str(payload.get("margin_id", ""))).is_equal("omit_market_fee_wedge")
	var consequences: Dictionary = ActionValue.to_dictionary(payload.get("consequences", {}))
	assert_float(ActionValue.to_float(consequences.get("exposure_risk_delta", 0.0))).is_equal(0.08)
	assert_bool(ActionValue.to_dictionary(consequences.get("grant_item", {})).has("id")).is_true()
	resolver.dispose()
	assert_bool(database.close_database()).is_true()
	assert_int(Node.get_orphan_node_ids().size()).is_equal(0)


func test_dynamic_slips_fill_docket_when_authored_slips_are_unavailable() -> void:
	var catalog: ContentCatalog = _load_catalog()
	for assignment_id: StringName in catalog.assignments.keys():
		var assignment: AssignmentDef = catalog.assignments[assignment_id]
		if str(assignment.size) == "slip":
			catalog.assignments.erase(assignment_id)
	var database: CampaignDB = CampaignDB.new()
	assert_bool(database.open_database()).is_true()
	var options: Dictionary = _create_campaign(database, catalog, "dynamic-docket-fill")
	var campaign_id: String = str(options["campaign_id"])
	var career_id: String = str(options["career_id"])
	var institution_id: String = str(options["institution_id"])
	var career_engine: CareerEngine = options["career_engine"]
	var docket_service: DocketService = DocketService.new()
	assert_bool(docket_service.configure(database, catalog, career_engine)).is_true()
	var context: Dictionary = {
		"campaign_id": campaign_id,
		"current_location_id": "storehouse",
		"res_grain": 20,
		"res_beer": 4,
		"res_silver": 5,
	}
	var docket: Array[StringName] = docket_service.get_current_docket(
		campaign_id, career_id, &"uruk", institution_id, context
	)
	var dynamic_count: int = 0
	for assignment_id: StringName in docket:
		var assignment: AssignmentDef = catalog.assignments.get(assignment_id)
		if (
			assignment != null
			and ActionValue.to_bool(assignment.metadata.get("dynamic_slip", false))
		):
			dynamic_count += 1
			assert_str(str(assignment.metadata.get("generated_campaign_id", ""))).is_equal(
				campaign_id
			)
	assert_int(dynamic_count).is_greater(0)
	assert_int(ContentValidator.new().validate(catalog).size()).is_equal(0)
	assert_bool(database.close_database()).is_true()


func test_dynamic_slip_has_a_slot_alongside_authored_docket_content() -> void:
	var catalog: ContentCatalog = _load_catalog()
	var database: CampaignDB = CampaignDB.new()
	assert_bool(database.open_database()).is_true()
	var options: Dictionary = _create_campaign(database, catalog, "dynamic-docket-sidecar")
	var campaign_id: String = str(options["campaign_id"])
	var career_id: String = str(options["career_id"])
	var institution_id: String = str(options["institution_id"])
	var career_engine: CareerEngine = options["career_engine"]
	var docket_service: DocketService = DocketService.new()
	assert_bool(docket_service.configure(database, catalog, career_engine)).is_true()
	var context: Dictionary = {
		"campaign_id": campaign_id,
		"current_location_id": "storehouse",
		"res_grain": 20,
		"res_beer": 4,
		"res_silver": 5,
	}
	var docket: Array[StringName] = docket_service.get_current_docket(
		campaign_id, career_id, &"uruk", institution_id, context
	)
	var dynamic_count: int = 0
	var authored_slip_count: int = 0
	for assignment_id: StringName in docket:
		var assignment: AssignmentDef = catalog.assignments.get(assignment_id)
		if assignment == null:
			continue
		if ActionValue.to_bool(assignment.metadata.get("dynamic_slip", false)):
			dynamic_count += 1
		elif str(assignment.size) == "slip":
			authored_slip_count += 1
	assert_int(dynamic_count).is_greater_equal(1)
	assert_int(authored_slip_count).is_greater_equal(1)
	assert_bool(database.close_database()).is_true()
