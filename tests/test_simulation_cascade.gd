extends GdUnitTestSuite


func test_assignment_challenge_and_epic_cascade_is_persisted() -> void:
	var setup: Dictionary = _setup_campaign()
	var database: CampaignDB = setup["database"]
	var resolver: ActionResolver = setup["resolver"]
	var command: ActionCommand = _assignment_command()
	var assignment_result: ResolutionResult = resolver.resolve_assignment(command)
	assert_bool(assignment_result.accepted).is_true()
	var challenge_rows: Array[Dictionary] = database.query(
		"SELECT id, status FROM challenges WHERE campaign_id = ?;", ["cascade-campaign"]
	)
	assert_int(challenge_rows.size()).is_equal(1)
	var challenge_id: String = str(challenge_rows[0]["id"])
	var challenge_command: ActionCommand = ActionCommand.new()
	challenge_command.command_id = "resolve-cascade-challenge"
	challenge_command.actor_id = "cascade-actor"
	challenge_command.action_type = &"resolve_challenge"
	challenge_command.issued_tick = 1
	challenge_command.payload = {
		"campaign_id": "cascade-campaign",
		"career_id": "cascade-career",
		"challenge_id": challenge_id,
		"option_id": "settle",
		"era_id": "cascade-era",
		"institution_id": "cascade-institution",
		"challenge_resolved": true,
		"institution_stable": true,
	}
	var challenge_result: ResolutionResult = resolver.resolve_challenge(challenge_command)
	assert_bool(challenge_result.accepted).is_true()
	var epic_rows: Array[Dictionary] = database.query(
		"SELECT outcome FROM epics WHERE campaign_id = ?;", ["cascade-campaign"]
	)
	assert_int(epic_rows.size()).is_equal(1)
	assert_str(str(epic_rows[0]["outcome"])).is_equal("completed")
	assert_bool(database.close_database()).is_true()


func test_loss_and_descendant_handoff_use_existing_actor_lineage_schema() -> void:
	var setup: Dictionary = _setup_campaign()
	var database: CampaignDB = setup["database"]
	var resolver: ActionResolver = setup["resolver"]
	var command: ActionCommand = _assignment_command()
	command.payload["effects"] = {
		"actor_attribute_deltas": {"standing": -3},
		"spawn_descendant": {
			"actor_id": "cascade-descendant",
			"display_name": "Successor",
		},
	}
	var result: ResolutionResult = resolver.resolve_assignment(command)
	assert_bool(result.accepted).is_true()
	var descendant_rows: Array[Dictionary] = database.query(
		"""SELECT actor_payload_json, lineage_id, lineage_role FROM actors
		WHERE campaign_id = ? AND id = ?;""",
		["cascade-campaign", "cascade-descendant"]
	)
	assert_int(descendant_rows.size()).is_equal(1)
	assert_str(str(descendant_rows[0]["lineage_id"])).is_equal("cascade-lineage")
	assert_str(str(descendant_rows[0]["lineage_role"])).is_equal("descendant")
	var payload_value: Variant = JSON.parse_string(
		str(descendant_rows[0]["actor_payload_json"])
	)
	assert_bool(payload_value is Dictionary).is_true()
	var payload: Dictionary = payload_value
	assert_str(str(payload["parent_actor_id"])).is_equal("cascade-actor")
	assert_bool(database.close_database()).is_true()


func test_invalid_command_rolls_back_database_rng_and_clock() -> void:
	var setup: Dictionary = _setup_campaign()
	var database: CampaignDB = setup["database"]
	var resolver: ActionResolver = setup["resolver"]
	var rng: SimRng = setup["rng"]
	var clock: SimClock = setup["clock"]
	var before_rng: Dictionary = rng.save_state()
	var before_clock: Dictionary = clock.save_state()
	var invalid: ActionCommand = _assignment_command()
	invalid.payload["assignment_id"] = "missing_assignment"
	var result: ResolutionResult = resolver.resolve_assignment(invalid)
	assert_bool(result.accepted).is_false()
	assert_that(rng.save_state()).is_equal(before_rng)
	assert_that(clock.save_state()).is_equal(before_clock)
	var record_rows: Array[Dictionary] = database.query(
		"SELECT id FROM work_records WHERE campaign_id = ?;", ["cascade-campaign"]
	)
	assert_int(record_rows.size()).is_equal(0)
	assert_bool(database.close_database()).is_true()


func test_seeded_replay_produces_identical_records_and_random_state() -> void:
	var first: Dictionary = _setup_campaign()
	var second: Dictionary = _setup_campaign()
	var first_command: ActionCommand = _assignment_command()
	var second_command: ActionCommand = _assignment_command()
	var first_resolver: ActionResolver = first["resolver"] as ActionResolver
	var second_resolver: ActionResolver = second["resolver"] as ActionResolver
	var first_result: ResolutionResult = first_resolver.resolve_assignment(first_command)
	var second_result: ResolutionResult = second_resolver.resolve_assignment(second_command)
	assert_bool(first_result.accepted).is_true()
	assert_bool(second_result.accepted).is_true()
	var first_database: CampaignDB = first["database"] as CampaignDB
	var second_database: CampaignDB = second["database"] as CampaignDB
	var first_rng: SimRng = first["rng"] as SimRng
	var second_rng: SimRng = second["rng"] as SimRng
	var first_clock: SimClock = first["clock"] as SimClock
	var second_clock: SimClock = second["clock"] as SimClock
	var first_rows: Array[Dictionary] = first_database.query(
		"SELECT payload_json, created_tick FROM work_records ORDER BY id;"
	)
	var second_rows: Array[Dictionary] = second_database.query(
		"SELECT payload_json, created_tick FROM work_records ORDER BY id;"
	)
	assert_that(first_rows).is_equal(second_rows)
	assert_that(first_rng.save_state()).is_equal(second_rng.save_state())
	assert_that(first_clock.save_state()).is_equal(second_clock.save_state())
	first_database.close_database()
	second_database.close_database()


func _setup_campaign() -> Dictionary:
	var database: CampaignDB = CampaignDB.new()
	database.open_database()
	database.create_campaign("cascade-campaign", "fixture-date", 1337)
	database.execute(
		"""INSERT INTO lineages(id, campaign_id, name, lineage_type)
		VALUES ('cascade-lineage', 'cascade-campaign', 'Household', 'family');"""
	)
	database.execute(
		"""INSERT INTO actors(
			id, campaign_id, display_name, actor_kind, lineage_id
		) VALUES ('cascade-actor', 'cascade-campaign', 'Scribe', 'person', 'cascade-lineage');"""
	)
	database.execute(
		"""INSERT INTO institutions(id, campaign_id, name, institution_type)
		VALUES ('cascade-institution', 'cascade-campaign', 'Storehouse', 'institution');"""
	)
	var rng: SimRng = SimRng.new()
	rng.seed_rng(1337)
	var clock: SimClock = SimClock.new()
	var catalog: ContentCatalog = ContentCatalog.new()
	var era: EraDef = EraDef.new()
	era.id = &"cascade-era"
	era.display_name = "Cascade Era"
	era.order_index = 0
	era.resource_keys = [&"grain"]
	era.skill_keys = [&"accounting"]
	var career_def: CareerDef = CareerDef.new()
	career_def.id = &"cascade-path"
	career_def.display_name = "Storehouse Scribe"
	career_def.available_era_ids = [&"cascade-era"]
	career_def.ranks = [
		{"id": "junior", "display_name": "Junior", "min_xp": 0},
		{"id": "senior", "display_name": "Senior", "min_xp": 10},
	]
	career_def.primary_skill_keys = [&"accounting"]
	var assignment: AssignmentDef = AssignmentDef.new()
	assignment.id = &"cascade-assignment"
	assignment.display_name = "Reconcile Storehouse"
	assignment.era_ids = [&"cascade-era"]
	assignment.career_ids = [&"cascade-path"]
	assignment.institution_ids = [&"cascade-institution"]
	assignment.allowed_actions = [&"stamp"]
	assignment.precondition_expr = "true"
	assignment.action_outcomes = {
		"stamp": {
			"official": {
				"xp_delta": 10,
				"outcome": "balanced",
				"consequence": "Ledger reconciled",
			},
			"hidden": {},
		},
	}
	var challenge: ChallengeDef = ChallengeDef.new()
	challenge.id = &"cascade-challenge"
	challenge.display_name = "Missing Grain"
	challenge.era_ids = [&"cascade-era"]
	challenge.trigger_expr = "record_count > 0"
	challenge.resolution_options = [
		{"id": "settle", "label": "Settle", "condition_expr": "", "effects": {}},
	]
	var epic: EpicDef = EpicDef.new()
	epic.id = &"cascade-epic"
	epic.display_name = "Storehouse Recovery"
	epic.era_ids = [&"cascade-era"]
	epic.start_condition_expr = "challenge_resolved"
	epic.stages = [
		{"id": "recover", "advance_expr": "institution_stable", "effects": {}},
	]
	var resources: Array[Resource] = [era, career_def, assignment, challenge, epic]
	catalog.load_from_resources(resources)
	var career_engine: CareerEngine = CareerEngine.new()
	career_engine.configure(database, catalog)
	career_engine.create_career(
		"cascade-campaign", "cascade-career", "cascade-actor", &"cascade-path"
	)
	var world_engine: WorldEngine = WorldEngine.new()
	world_engine.configure(database, catalog)
	world_engine.set_resource("cascade-campaign", "cascade-institution", "grain", 10.0)
	var resolver: ActionResolver = ActionResolver.new()
	resolver.configure(database, catalog, rng, clock)
	return {
		"database": database,
		"resolver": resolver,
		"rng": rng,
		"clock": clock,
	}


func _assignment_command() -> ActionCommand:
	var command: ActionCommand = ActionCommand.new()
	command.command_id = "cascade-work-record"
	command.actor_id = "cascade-actor"
	command.action_type = &"resolve_assignment"
	command.issued_tick = 0
	command.payload = {
		"campaign_id": "cascade-campaign",
		"career_id": "cascade-career",
		"assignment_id": "cascade-assignment",
		"era_id": "cascade-era",
		"action_type": "stamp",
		"institution_id": "cascade-institution",
		"has_authority": true,
		"subject": "Grain tally",
	}
	return command
