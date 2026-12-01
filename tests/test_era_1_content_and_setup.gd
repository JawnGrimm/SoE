extends GdUnitTestSuite

const SHARED_CIVIC_ASSIGNMENT_IDS: Array[StringName] = [
	&"apprentice_indenture",
	&"boundary_stone",
	&"canal_levy",
	&"debt_settlement",
	&"dowry_register",
	&"household_registry",
	&"market_stall_charter",
	&"witness_deposition",
]


func _load_era_1_catalog() -> ContentCatalog:
	var catalog: ContentCatalog = ContentCatalog.new()
	var loaded: bool = catalog.load_from_group_path("res://content/content_group.tres")
	assert_bool(loaded).is_true()
	return catalog


func _append_history_records(
	career_engine: CareerEngine,
	campaign_id: String,
	actor_id: String,
	institution_id: String,
	count: int,
	start_index: int = 0
) -> void:
	for index: int in range(start_index, start_index + count):
		var record: Dictionary = {
			"campaign_id": campaign_id,
			"actor_id": actor_id,
			"institution_id": institution_id,
			"document_type": "ration_ledger",
			"subject": "Archived household tally %d" % index,
			"outcome": "entered",
			"consequence": "The earlier tally remains in the archive.",
			"created_tick": index,
			"source_work_record_id": "",
			"is_forged": false,
			"action_type": "stamp",
			"payload": {"assignment_id": "grain_reckoning", "action_type": "stamp"},
			"consequences": {},
			"record_id": "%s-history-%d" % [campaign_id, index],
			"era_id": "uruk",
		}
		assert_bool(career_engine.append_work_record(record)).is_true()


func test_real_era_1_content_group_loads_and_validates_completely() -> void:
	var catalog: ContentCatalog = _load_era_1_catalog()
	var errors: PackedStringArray = ContentValidator.new().validate(catalog)
	assert_int(errors.size()).is_equal(0)
	assert_int(catalog.eras.size()).is_equal(1)
	assert_int(catalog.careers.size()).is_equal(4)
	assert_int(catalog.institutions.size()).is_equal(4)
	assert_int(catalog.assignments.size()).is_equal(20)
	assert_int(catalog.challenges.size()).is_equal(3)
	assert_int(catalog.epics.size()).is_equal(1)
	assert_int(catalog.actors.size()).is_equal(50)
	assert_str(str(catalog.challenges[&"high_audit"].dynamic_narrative_template)).is_not_empty()
	var era: EraDef = catalog.eras[&"uruk"]
	assert_that(era.metadata["choice_markers"]).is_equal(["𒁹", "𒈫", "𒐈", "𒐉"])
	var origins_value: Variant = era.metadata["origins"]
	var questions_value: Variant = era.metadata["backstory_questions"]
	assert_bool(origins_value is Array).is_true()
	assert_bool(questions_value is Array).is_true()
	var origins: Array = origins_value if origins_value is Array else []
	var questions: Array = questions_value if questions_value is Array else []
	assert_int(origins.size()).is_equal(3)
	assert_int(questions.size()).is_equal(2)
	var origin_and_backstory_item_ids: Array[String] = []
	for origin_value: Variant in origins:
		if not origin_value is Dictionary:
			continue
		var origin: Dictionary = origin_value
		var origin_modifiers: Dictionary = ActionValue.to_dictionary(origin.get("modifiers", {}))
		for origin_item_value: Variant in origin_modifiers.get("starting_item_add", []):
			if not origin_item_value is Dictionary:
				continue
			var origin_item: Dictionary = origin_item_value
			origin_and_backstory_item_ids.append(str(origin_item.get("id", "")))
	for question_value: Variant in questions:
		if not question_value is Dictionary:
			continue
		var question: Dictionary = question_value
		for option_value: Variant in question.get("options", []):
			if not option_value is Dictionary:
				continue
			var option: Dictionary = option_value
			var option_modifiers: Dictionary = ActionValue.to_dictionary(
				option.get("modifiers", {})
			)
			for option_item_value: Variant in option_modifiers.get("starting_item_add", []):
				if not option_item_value is Dictionary:
					continue
				var option_item: Dictionary = option_item_value
				origin_and_backstory_item_ids.append(str(option_item.get("id", "")))
	for thematic_item_id: String in [
		"barley_rations",
		"beer_ration",
		"clay_tablet_blank",
		"silver_shekel",
		"counterfeit_bronze_seal",
	]:
		assert_bool(origin_and_backstory_item_ids.has(thematic_item_id)).is_true()
	for premium_item_id: String in [
		"ox_bone_stylus",
		"lapis_lazuli_seal",
		"bleached_temple_linen_tunic",
		"reinforced_reed_sandals",
	]:
		assert_bool(origin_and_backstory_item_ids.has(premium_item_id)).is_false()


func test_campaign_setup_and_real_era_1_cascade_execute_headlessly() -> void:
	var catalog: ContentCatalog = _load_era_1_catalog()
	# This test covers the established Storehouse cascade, independent of the expanded civic pool.
	for assignment_id: StringName in SHARED_CIVIC_ASSIGNMENT_IDS:
		catalog.assignments.erase(assignment_id)
	var database: CampaignDB = CampaignDB.new()
	assert_bool(database.open_database()).is_true()
	var rng: SimRng = SimRng.new()
	var clock: SimClock = SimClock.new()
	var setup: CampaignSetup = CampaignSetup.new()
	assert_bool(setup.configure(database, catalog)).is_true()
	var options: Dictionary = {
		"campaign_id": "uruk-content-campaign",
		"actor_id": "uruk-content-scribe",
		"actor_name": "Enlil-barni",
		"lineage_id": "uruk-content-household",
		"lineage_name": "Household of the River Landing",
		"career_id": "uruk-content-career",
		"career_def_id": "civil",
		"institution_id": "uruk-content-storehouse",
		"institution_def_id": "storehouse",
		"era_id": "uruk",
		"origin_id": "city",
		"backstory_answers": {"household_trade": "grain", "first_lesson": "elder"},
		"rng_seed": 3200,
		"created_at": "campaign_start"
	}
	assert_bool(setup.initialize_campaign(rng, clock, options)).is_true()
	assert_bool(setup.ensure_era_actors("uruk-content-campaign", &"uruk")).is_true()
	var authored_actor_rows: Array[Dictionary] = database.query(
		"SELECT id FROM actors WHERE campaign_id = ? AND id LIKE ? ORDER BY id;",
		["uruk-content-campaign", "uruk-content-campaign::%"]
	)
	assert_int(authored_actor_rows.size()).is_equal(50)
	var era_rows: Array[Dictionary] = database.query(
		"SELECT meta_value FROM schema_meta WHERE meta_key = ?;",
		["campaign_era:uruk-content-campaign"]
	)
	assert_bool(era_rows.is_empty()).is_false()
	assert_int(era_rows.size()).is_equal(1)
	if era_rows.is_empty():
		return
	assert_str(str(era_rows[0]["meta_value"])).is_equal("uruk")
	var career_rows: Array[Dictionary] = database.query(
		"SELECT skills_json FROM careers WHERE campaign_id = ?;", ["uruk-content-campaign"]
	)
	assert_bool(career_rows.is_empty()).is_false()
	assert_int(career_rows.size()).is_equal(1)
	if career_rows.is_empty():
		return
	var skills_value: Variant = JSON.parse_string(str(career_rows[0]["skills_json"]))
	assert_bool(skills_value is Dictionary).is_true()
	var skills: Dictionary = skills_value if skills_value is Dictionary else {}
	assert_int(int(str(skills["accounting"]))).is_equal(2)
	assert_int(int(str(skills["administration"]))).is_equal(1)
	var backstory_answers: Dictionary = options["backstory_answers"]
	var merged_modifiers: Dictionary = setup._resolve_modifiers(
		catalog.eras[&"uruk"], "city", backstory_answers
	)
	var merged_obligations: Variant = merged_modifiers.get("obligation_add", null)
	assert_bool(merged_obligations is Array).is_true()
	var obligation_list: Array = merged_obligations if merged_obligations is Array else []
	assert_int(obligation_list.size()).is_equal(2)
	var origin_obligation: Dictionary = obligation_list[0]
	var backstory_obligation: Dictionary = obligation_list[1]
	assert_str(str(origin_obligation.get("kind", ""))).is_equal("institutional_service")
	assert_str(str(origin_obligation.get("description", ""))).is_equal(
		"Attend the storehouse tally when called."
	)
	assert_str(str(origin_obligation.get("beneficiary", ""))).is_equal("storehouse")
	assert_str(str(backstory_obligation.get("kind", ""))).is_equal("household_obligation")
	assert_str(str(backstory_obligation.get("description", ""))).is_equal(
		"Keep the household grain measure in good order."
	)
	assert_str(str(backstory_obligation.get("beneficiary", ""))).is_equal("household")
	var merged_tags: Variant = merged_modifiers.get("record_tags", null)
	assert_bool(merged_tags is Array).is_true()
	var tag_list: Array = merged_tags if merged_tags is Array else []
	assert_int(tag_list.size()).is_equal(2)
	assert_str(str(tag_list[0])).is_equal("origin:city")
	assert_str(str(tag_list[1])).is_equal("backstory:grain")
	var obligation_rows: Array[Dictionary] = database.query(
		"SELECT obligations_json FROM careers WHERE campaign_id = ?;", ["uruk-content-campaign"]
	)
	assert_bool(obligation_rows.is_empty()).is_false()
	if obligation_rows.is_empty():
		return
	var persisted_obligations: Variant = JSON.parse_string(
		str(obligation_rows[0]["obligations_json"])
	)
	assert_bool(persisted_obligations is Array).is_true()
	var persisted_list: Array = persisted_obligations if persisted_obligations is Array else []
	assert_int(persisted_list.size()).is_equal(2)
	var persisted_origin: Dictionary = persisted_list[0]
	var persisted_backstory: Dictionary = persisted_list[1]
	assert_str(str(persisted_origin.get("description", ""))).is_equal(
		"Attend the storehouse tally when called."
	)
	assert_str(str(persisted_backstory.get("beneficiary", ""))).is_equal("household")
	var resolver: ActionResolver = ActionResolver.new()
	assert_bool(resolver.configure(database, catalog, rng, clock)).is_true()
	var career_engine: CareerEngine = CareerEngine.new()
	assert_bool(career_engine.configure(database, catalog)).is_true()
	(
		assert_bool(
			career_engine.apply_skill_deltas(
				"uruk-content-campaign", "uruk-content-career", {"logistics": 2}
			)
		)
		. is_true()
	)
	_append_history_records(
		career_engine, "uruk-content-campaign", "uruk-content-scribe", "uruk-content-storehouse", 23
	)
	for period_index: int in range(10):
		var early_period: ActionCommand = ActionCommand.new()
		early_period.command_id = "uruk-content-early-period-%d" % period_index
		early_period.actor_id = "uruk-content-scribe"
		early_period.action_type = &"advance_period"
		early_period.issued_tick = clock.tick
		early_period.payload = {
			"campaign_id": "uruk-content-campaign",
			"career_id": "uruk-content-career",
			"era_id": "uruk",
			"institution_id": "uruk-content-storehouse",
			"amount": 1,
		}
		assert_bool(resolver.advance_period(early_period).accepted).is_true()
	var campaign_career: Dictionary = career_engine.get_career(
		"uruk-content-campaign", "uruk-content-career"
	)
	var campaign_state: Dictionary = (
		ActionValue.to_dictionary(campaign_career.get("career_state", {})).duplicate(true)
	)
	campaign_state["current_docket"] = ["grain_reckoning"]
	campaign_state["docket_period"] = database._get_campaign_period("uruk-content-campaign")
	campaign_state["docket_era_id"] = "uruk"
	campaign_state["docket_institution_id"] = "uruk-content-storehouse"
	var campaign_location: String = database._get_current_location(
		"uruk-content-campaign", "uruk-content-scribe"
	)
	campaign_state["docket_location_id"] = campaign_location
	var campaign_update: bool = database.execute(
		"UPDATE careers SET career_state_json = ? WHERE campaign_id = ? AND id = ?;",
		[JSON.stringify(campaign_state), "uruk-content-campaign", "uruk-content-career"]
	)
	assert_bool(campaign_update).is_true()
	var assignment_command: ActionCommand = ActionCommand.new()
	assignment_command.command_id = "uruk-content-grain-record"
	assignment_command.actor_id = "uruk-content-scribe"
	assignment_command.action_type = &"resolve_assignment"
	assignment_command.issued_tick = clock.tick
	assignment_command.payload = {
		"campaign_id": "uruk-content-campaign",
		"career_id": "uruk-content-career",
		"assignment_id": "grain_reckoning",
		"era_id": "uruk",
		"action_type": "stamp",
		"institution_id": "uruk-content-storehouse",
		"subject": "Household grain tally",
		"has_authority": true
	}
	# The stamp consumes one grain; leave one for the challenge condition.
	resolver._world_engine.set_resource(
		"uruk-content-campaign", "uruk-content-storehouse", "grain", 2.0
	)
	var assignment_result: ResolutionResult = resolver.resolve_assignment(assignment_command)
	assert_bool(assignment_result.accepted).is_true()
	var challenge_rows: Array[Dictionary] = database.query(
		"SELECT id, source_work_record_id FROM challenges WHERE campaign_id = ?;",
		["uruk-content-campaign"]
	)
	assert_bool(challenge_rows.is_empty()).is_false()
	assert_int(challenge_rows.size()).is_equal(1)
	if challenge_rows.is_empty():
		return
	var challenge_id: String = str(challenge_rows[0]["id"])
	assert_str(str(challenge_rows[0]["source_work_record_id"])).is_equal(
		"uruk-content-grain-record"
	)
	(
		assert_bool(career_engine.add_xp("uruk-content-campaign", "uruk-content-career", 1200))
		. is_true()
	)
	assert_bool(database._set_campaign_period("uruk-content-campaign", 24)).is_true()
	var challenge_command: ActionCommand = ActionCommand.new()
	challenge_command.command_id = "uruk-content-resolve-dispute"
	challenge_command.actor_id = "uruk-content-scribe"
	challenge_command.action_type = &"resolve_challenge"
	challenge_command.issued_tick = clock.tick
	challenge_command.payload = {
		"campaign_id": "uruk-content-campaign",
		"career_id": "uruk-content-career",
		"challenge_id": challenge_id,
		"option_id": "settle_loss",
		"era_id": "uruk"
	}
	var challenge_result: ResolutionResult = resolver.resolve_challenge(challenge_command)
	assert_bool(challenge_result.accepted).is_true()
	var period_command: ActionCommand = ActionCommand.new()
	period_command.command_id = "uruk-content-next-period"
	period_command.actor_id = "uruk-content-scribe"
	period_command.action_type = &"advance_period"
	period_command.issued_tick = clock.tick
	period_command.payload = {
		"campaign_id": "uruk-content-campaign",
		"career_id": "uruk-content-career",
		"era_id": "uruk",
		"institution_id": "uruk-content-storehouse",
		"amount": 1
	}
	var period_result: ResolutionResult = resolver.advance_period(period_command)
	assert_bool(period_result.accepted).is_true()
	_append_history_records(
		career_engine,
		"uruk-content-campaign",
		"uruk-content-scribe",
		"uruk-content-storehouse",
		6,
		23
	)
	for period_index: int in range(7):
		var later_period: ActionCommand = ActionCommand.new()
		later_period.command_id = "uruk-content-stage-one-period-%d" % period_index
		later_period.actor_id = "uruk-content-scribe"
		later_period.action_type = &"advance_period"
		later_period.issued_tick = clock.tick
		later_period.payload = {
			"campaign_id": "uruk-content-campaign",
			"career_id": "uruk-content-career",
			"era_id": "uruk",
			"institution_id": "uruk-content-storehouse",
			"amount": 1,
		}
		assert_bool(resolver.advance_period(later_period).accepted).is_true()
	_append_history_records(
		career_engine,
		"uruk-content-campaign",
		"uruk-content-scribe",
		"uruk-content-storehouse",
		6,
		29
	)
	for period_index: int in range(8):
		var final_period: ActionCommand = ActionCommand.new()
		final_period.command_id = "uruk-content-stage-two-period-%d" % period_index
		final_period.actor_id = "uruk-content-scribe"
		final_period.action_type = &"advance_period"
		final_period.issued_tick = clock.tick
		final_period.payload = {
			"campaign_id": "uruk-content-campaign",
			"career_id": "uruk-content-career",
			"era_id": "uruk",
			"institution_id": "uruk-content-storehouse",
			"amount": 1,
		}
		assert_bool(resolver.advance_period(final_period).accepted).is_true()
	var epic_rows: Array[Dictionary] = database.query(
		"SELECT outcome FROM epics WHERE campaign_id = ?;", ["uruk-content-campaign"]
	)
	assert_bool(epic_rows.is_empty()).is_false()
	assert_int(epic_rows.size()).is_equal(1)
	if epic_rows.is_empty():
		return
	assert_str(str(epic_rows[0]["outcome"])).is_equal("completed")
	var record_rows: Array[Dictionary] = database.query(
		"SELECT id FROM work_records WHERE campaign_id = ?;", ["uruk-content-campaign"]
	)
	assert_bool(record_rows.is_empty()).is_false()
	assert_int(record_rows.size()).is_equal(37)
	assert_bool(database.close_database()).is_true()


func test_origin_and_backstory_modifiers_are_data_driven_and_transactional() -> void:
	var catalog: ContentCatalog = _load_era_1_catalog()
	var database: CampaignDB = CampaignDB.new()
	assert_bool(database.open_database()).is_true()
	var rng: SimRng = SimRng.new()
	rng.seed_rng(77)
	var clock: SimClock = SimClock.new()
	var setup: CampaignSetup = CampaignSetup.new()
	assert_bool(setup.configure(database, catalog)).is_true()
	var options: Dictionary = {
		"campaign_id": "uruk-marsh-campaign",
		"actor_id": "uruk-marsh-scribe",
		"actor_name": "A Scribe",
		"lineage_id": "uruk-marsh-household",
		"career_id": "uruk-marsh-career",
		"career_def_id": "commercial",
		"institution_id": "uruk-marsh-trade-house",
		"institution_def_id": "trade_house",
		"era_id": "uruk",
		"origin_id": "marshy_hinterlands",
		"backstory_answers": {"household_trade": "boats", "first_lesson": "merchant"},
		"rng_seed": 77
	}
	assert_bool(setup.initialize_campaign(rng, clock, options)).is_true()
	var actor_rows: Array[Dictionary] = database.query(
		"SELECT actor_payload_json FROM actors WHERE campaign_id = ?;", ["uruk-marsh-campaign"]
	)
	assert_bool(actor_rows.is_empty()).is_false()
	if actor_rows.is_empty():
		return
	var actor_payload_value: Variant = JSON.parse_string(str(actor_rows[0]["actor_payload_json"]))
	var actor_payload: Dictionary = actor_payload_value if actor_payload_value is Dictionary else {}
	var attributes_value: Variant = actor_payload.get("attributes", {})
	var attributes: Dictionary = attributes_value if attributes_value is Dictionary else {}
	assert_float(float(str(attributes["rivercraft"]))).is_equal(3.0)
	assert_float(ActionValue.to_float(attributes.get("trade_connections", 0.0))).is_equal(1.0)
	var career_rows: Array[Dictionary] = database.query(
		"SELECT skills_json FROM careers WHERE campaign_id = ?;", ["uruk-marsh-campaign"]
	)
	assert_bool(career_rows.is_empty()).is_false()
	if career_rows.is_empty():
		return
	var career_skills_value: Variant = JSON.parse_string(str(career_rows[0]["skills_json"]))
	var career_skills: Dictionary = ActionValue.to_dictionary(career_skills_value)
	assert_int(ActionValue.to_int(career_skills.get("negotiation", 0))).is_equal(3)
	var resolver := ActionResolver.new()
	assert_bool(resolver.configure(database, catalog, rng, clock)).is_true()
	var inventory: InventoryService = resolver.get_inventory_service()
	var campaign_id: String = str(options["campaign_id"])
	var career_id: String = str(options["career_id"])
	assert_int(inventory.item_count(campaign_id, career_id, &"beer_ration")).is_equal(1)
	assert_int(inventory.item_count(campaign_id, career_id, &"silver_shekel")).is_equal(4)
	assert_int(inventory.item_count(campaign_id, career_id, &"counterfeit_bronze_seal")).is_equal(1)
	assert_bool(inventory.is_equipped(campaign_id, career_id, &"counterfeit_bronze_seal")).is_true()
	for premium_item_id: StringName in [
		&"ox_bone_stylus",
		&"lapis_lazuli_seal",
		&"bleached_temple_linen_tunic",
		&"reinforced_reed_sandals",
	]:
		assert_int(inventory.item_count(campaign_id, career_id, premium_item_id)).is_equal(0)
	(
		assert_int(
			database.query("SELECT id FROM campaigns WHERE id = ?;", ["uruk-marsh-campaign"]).size()
		)
		. is_equal(1)
	)
	var invalid_options: Dictionary = options.duplicate(true)
	invalid_options["campaign_id"] = "invalid-origin-campaign"
	invalid_options["origin_id"] = "hard_coded_missing_origin"
	assert_bool(setup.initialize_campaign(rng, clock, invalid_options)).is_false()
	(
		assert_int(
			(
				database
				. query("SELECT id FROM campaigns WHERE id = ?;", ["invalid-origin-campaign"])
				. size()
			)
		)
		. is_equal(0)
	)
	assert_bool(database.close_database()).is_true()
