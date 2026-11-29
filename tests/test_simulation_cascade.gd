extends GdUnitTestSuite


func test_assignment_challenge_and_epic_cascade_uses_persisted_context() -> void:
	var setup: Dictionary = _setup_campaign()
	var database: CampaignDB = setup["database"]
	var resolver: ActionResolver = setup["resolver"]
	var assignment_result: ResolutionResult = resolver.resolve_assignment(_assignment_command())
	assert_bool(assignment_result.accepted).is_true()
	var challenge_rows: Array[Dictionary] = database.query(
		"SELECT id, source_work_record_id, payload_json FROM challenges WHERE campaign_id = ?;",
		["cascade-campaign"]
	)
	assert_int(challenge_rows.size()).is_equal(1)
	var challenge_id: String = str(challenge_rows[0]["id"])
	assert_str(str(challenge_rows[0]["source_work_record_id"])).is_equal("cascade-work-record")
	var challenge_payload_value: Variant = JSON.parse_string(str(challenge_rows[0]["payload_json"]))
	assert_bool(challenge_payload_value is Dictionary).is_true()
	var challenge_payload: Dictionary = challenge_payload_value
	assert_str(str(challenge_payload["source_work_record_id"])).is_equal("cascade-work-record")
	var challenge_result: ResolutionResult = resolver.resolve_challenge(
		_challenge_command(challenge_id, "settle", 1)
	)
	assert_bool(challenge_result.accepted).is_true()
	var epic_rows: Array[Dictionary] = database.query(
		"SELECT outcome FROM epics WHERE campaign_id = ?;", ["cascade-campaign"]
	)
	assert_int(epic_rows.size()).is_equal(1)
	assert_str(str(epic_rows[0]["outcome"])).is_equal("active")
	var period_command: ActionCommand = _period_command(2)
	var period_result: ResolutionResult = resolver.advance_period(period_command)
	assert_bool(period_result.accepted).is_true()
	epic_rows = database.query(
		"SELECT outcome FROM epics WHERE campaign_id = ?;", ["cascade-campaign"]
	)
	assert_str(str(epic_rows[0]["outcome"])).is_equal("completed")
	(
		assert_float(
			float(
				str(
					(
						database
						. query(
							"""SELECT quantity FROM institutional_resources
			WHERE campaign_id = ? AND institution_id = ? AND resource_key = ?;""",
							["cascade-campaign", "cascade-institution", "grain"]
						)[0]["quantity"]
					)
				)
			)
		)
		. is_equal(15.0)
	)
	var era_rows: Array[Dictionary] = database.query(
		"SELECT meta_value FROM schema_meta WHERE meta_key = ?;", ["campaign_era:cascade-campaign"]
	)
	assert_str(str(era_rows[0]["meta_value"])).is_equal("cascade-era-next")
	var stale_command: ActionCommand = _assignment_command()
	stale_command.command_id = "stale-era-command"
	stale_command.issued_tick = 3
	var stale_result: ResolutionResult = resolver.resolve_assignment(stale_command)
	assert_bool(stale_result.accepted).is_false()
	assert_that(stale_result.result_code).is_equal(&"wrong_campaign_era")
	assert_bool(database.close_database()).is_true()


func test_assignment_resolution_advances_existing_epic_stages() -> void:
	var setup: Dictionary = _setup_campaign()
	var database: CampaignDB = setup["database"]
	var resolver: ActionResolver = setup["resolver"]
	var world_engine: WorldEngine = setup["world_engine"]
	var seeded_epics: Array[String] = world_engine.evaluate_epic_starts(
		"cascade-campaign",
		&"cascade-era",
		{"record_count": 0, "actor_id": "cascade-actor", "clock_tick": 0},
		""
	)
	assert_int(seeded_epics.size()).is_equal(1)
	var assignment_result: ResolutionResult = resolver.resolve_assignment(_assignment_command())
	assert_bool(assignment_result.accepted).is_true()
	var epic_rows: Array[Dictionary] = database.query(
		"SELECT outcome FROM epics WHERE campaign_id = ?;", ["cascade-campaign"]
	)
	assert_str(str(epic_rows[0]["outcome"])).is_equal("completed")
	var actor_rows: Array[Dictionary] = database.query(
		"SELECT actor_payload_json FROM actors WHERE campaign_id = ? AND id = ?;",
		["cascade-campaign", "cascade-actor"]
	)
	var actor_value: Variant = JSON.parse_string(str(actor_rows[0]["actor_payload_json"]))
	assert_bool(actor_value is Dictionary).is_true()
	var actor_payload: Dictionary = actor_value
	var attributes: Dictionary = actor_payload["attributes"]
	assert_float(float(str(attributes["assignment_epic"]))).is_equal(1.0)
	assert_bool(database.close_database()).is_true()


func test_loss_and_descendant_handoff_come_from_authored_challenge_option() -> void:
	var setup: Dictionary = _setup_campaign()
	var database: CampaignDB = setup["database"]
	var resolver: ActionResolver = setup["resolver"]
	var assignment_result: ResolutionResult = resolver.resolve_assignment(_assignment_command())
	assert_bool(assignment_result.accepted).is_true()
	var challenge_rows: Array[Dictionary] = database.query(
		"SELECT id FROM challenges WHERE campaign_id = ?;", ["cascade-campaign"]
	)
	var challenge_id: String = str(challenge_rows[0]["id"])
	var result: ResolutionResult = resolver.resolve_challenge(
		_challenge_command(challenge_id, "succession", 1)
	)
	assert_bool(result.accepted).is_true()
	var descendant_rows: Array[Dictionary] = (
		database
		. query(
			"""SELECT actor_payload_json, lineage_id, lineage_role FROM actors
		WHERE campaign_id = ? AND id = ?;""",
			["cascade-campaign", "cascade-descendant"]
		)
	)
	assert_int(descendant_rows.size()).is_equal(1)
	assert_str(str(descendant_rows[0]["lineage_id"])).is_equal("cascade-lineage")
	assert_str(str(descendant_rows[0]["lineage_role"])).is_equal("descendant")
	var payload_value: Variant = JSON.parse_string(str(descendant_rows[0]["actor_payload_json"]))
	assert_bool(payload_value is Dictionary).is_true()
	var descendant_payload: Dictionary = payload_value
	assert_str(str(descendant_payload["parent_actor_id"])).is_equal("cascade-actor")
	var parent_rows: Array[Dictionary] = database.query(
		"SELECT actor_payload_json FROM actors WHERE campaign_id = ? AND id = ?;",
		["cascade-campaign", "cascade-actor"]
	)
	var parent_value: Variant = JSON.parse_string(str(parent_rows[0]["actor_payload_json"]))
	assert_bool(parent_value is Dictionary).is_true()
	var parent_payload: Dictionary = parent_value
	var attributes: Dictionary = parent_payload["attributes"]
	assert_float(float(str(attributes["standing"]))).is_equal(-3.0)
	assert_bool(database.close_database()).is_true()


func test_completed_non_repeatable_challenge_does_not_retrigger() -> void:
	var setup: Dictionary = _setup_campaign()
	var database: CampaignDB = setup["database"]
	var resolver: ActionResolver = setup["resolver"]
	var cascade_epic: EpicDef = resolver._catalog.epics.get(&"cascade-epic")
	cascade_epic.start_condition_expr = "false"
	var first_assignment: ResolutionResult = resolver.resolve_assignment(_assignment_command())
	assert_bool(first_assignment.accepted).is_true()
	var challenge_rows: Array[Dictionary] = database.query(
		"SELECT id FROM challenges WHERE campaign_id = ?;", ["cascade-campaign"]
	)
	assert_int(challenge_rows.size()).is_equal(1)
	var challenge_id: String = str(challenge_rows[0]["id"])
	var challenge_result: ResolutionResult = resolver.resolve_challenge(
		_challenge_command(challenge_id, "settle", 1)
	)
	assert_bool(challenge_result.accepted).is_true()
	var completed_rows: Array[Dictionary] = database.query(
		"SELECT id FROM challenges WHERE campaign_id = ? AND status = 'completed';",
		["cascade-campaign"]
	)
	assert_int(completed_rows.size()).is_equal(1)
	var period_result: ResolutionResult = resolver.advance_period(_period_command(2))
	assert_bool(period_result.accepted).is_true()
	var next_assignment: ActionCommand = _assignment_command()
	next_assignment.command_id = "cascade-work-record-second"
	next_assignment.issued_tick = 3
	next_assignment.payload["subject"] = "Second grain tally"
	var next_result: ResolutionResult = resolver.resolve_assignment(next_assignment)
	if not next_result.accepted:
		push_error(
			(
				"Second assignment failed: %s — %s"
				% [str(next_result.result_code), next_result.message]
			)
		)
	assert_bool(next_result.accepted).is_true()
	var final_rows: Array[Dictionary] = database.query(
		"SELECT id, status FROM challenges WHERE campaign_id = ?;", ["cascade-campaign"]
	)
	assert_int(final_rows.size()).is_equal(1)
	assert_str(str(final_rows[0]["status"])).is_equal("completed")
	assert_bool(database.close_database()).is_true()


func test_spawn_descendant_disambiguates_reused_authored_ids() -> void:
	var setup: Dictionary = _setup_campaign()
	var database: CampaignDB = setup["database"]
	var resolver: ActionResolver = setup["resolver"]
	(
		assert_bool(
			database.set_active_career("cascade-campaign", "cascade-actor", "cascade-career")
		)
		. is_true()
	)
	var first_spawn: bool = resolver._spawn_descendant(
		"cascade-campaign",
		"cascade-actor",
		{"actor_id": "reused-successor", "display_name": "First Successor"}
	)
	var second_spawn: bool = resolver._spawn_descendant(
		"cascade-campaign",
		"cascade-actor",
		{"actor_id": "reused-successor", "display_name": "Second Successor"}
	)
	assert_bool(first_spawn).is_true()
	assert_bool(second_spawn).is_true()
	var descendant_rows: Array[Dictionary] = (
		database
		. query(
			"""SELECT id FROM actors
		WHERE campaign_id = ? AND id IN (?, ?) ORDER BY id;""",
			["cascade-campaign", "reused-successor", "reused-successor_2"]
		)
	)
	assert_int(descendant_rows.size()).is_equal(2)
	assert_str(str(descendant_rows[0]["id"])).is_equal("reused-successor")
	assert_str(str(descendant_rows[1]["id"])).is_equal("reused-successor_2")
	var actor_count: Array[Dictionary] = database.query(
		"SELECT COUNT(*) AS count FROM actors WHERE campaign_id = ?;", ["cascade-campaign"]
	)
	assert_int(int(str(actor_count[0]["count"]))).is_equal(3)
	var descendant_careers: Array[Dictionary] = (
		database
		. query(
			"""SELECT actor_id, career_path, career_xp, skills_json FROM careers
			WHERE campaign_id = ? AND actor_id IN (?, ?) ORDER BY actor_id;""",
			["cascade-campaign", "reused-successor", "reused-successor_2"]
		)
	)
	assert_int(descendant_careers.size()).is_equal(2)
	for descendant_career: Dictionary in descendant_careers:
		assert_str(str(descendant_career.get("career_path", ""))).is_equal("cascade-path")
		assert_int(int(str(descendant_career.get("career_xp", -1)))).is_equal(0)
		var skills_value: Variant = JSON.parse_string(
			str(descendant_career.get("skills_json", "{}"))
		)
		assert_bool(skills_value is Dictionary).is_true()
		if skills_value is Dictionary:
			var skills: Dictionary = skills_value
			assert_int(str(skills.get("accounting", -1)).to_int()).is_equal(0)
	(
		assert_bool(
			database.set_active_career(
				"cascade-campaign", "reused-successor", "reused-successor_career"
			)
		)
		. is_true()
	)
	var active_career: Dictionary = database.get_active_career("cascade-campaign")
	assert_str(str(active_career.get("actor_id", ""))).is_equal("reused-successor")
	assert_str(str(active_career.get("career_id", ""))).is_equal("reused-successor_career")
	assert_bool(database.close_database()).is_true()


func test_forgery_exposure_is_rolled_and_available_to_authored_conditions() -> void:
	var setup: Dictionary = _setup_campaign(true)
	var database: CampaignDB = setup["database"]
	var resolver: ActionResolver = setup["resolver"]
	var command: ActionCommand = _assignment_command()
	command.payload["is_forged"] = true
	command.command_id = "forged-work-record"
	var assignment_result: ResolutionResult = resolver.resolve_assignment(command)
	assert_bool(assignment_result.accepted).is_true()
	var work_rows: Array[Dictionary] = database.query(
		"SELECT forgery_payload_json, payload_json FROM work_records WHERE id = ?;",
		["forged-work-record"]
	)
	var forgery_value: Variant = JSON.parse_string(str(work_rows[0]["forgery_payload_json"]))
	assert_bool(forgery_value is Dictionary).is_true()
	var forgery_payload: Dictionary = forgery_value
	assert_bool(forgery_payload["exposed"]).is_true()
	var challenge_rows: Array[Dictionary] = database.query(
		"SELECT id FROM challenges WHERE campaign_id = ?;", ["cascade-campaign"]
	)
	var challenge_result: ResolutionResult = resolver.resolve_challenge(
		_challenge_command(str(challenge_rows[0]["id"]), "settle", 1)
	)
	assert_bool(challenge_result.accepted).is_true()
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
	var first_resolver: ActionResolver = first["resolver"]
	var second_resolver: ActionResolver = second["resolver"]
	var first_rng: SimRng = first["rng"]
	var second_rng: SimRng = second["rng"]
	var first_clock: SimClock = first["clock"]
	var second_clock: SimClock = second["clock"]
	var first_result: ResolutionResult = first_resolver.resolve_assignment(_assignment_command())
	var second_result: ResolutionResult = second_resolver.resolve_assignment(_assignment_command())
	assert_bool(first_result.accepted).is_true()
	assert_bool(second_result.accepted).is_true()
	var first_database: CampaignDB = first["database"]
	var second_database: CampaignDB = second["database"]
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


func _setup_campaign(use_forgery_condition: bool = false) -> Dictionary:
	var database: CampaignDB = CampaignDB.new()
	assert_bool(database.open_database()).is_true()
	assert_bool(database.create_campaign("cascade-campaign", "fixture-date", 1337)).is_true()
	(
		assert_bool(
			(
				database
				. execute(
					"""INSERT INTO schema_meta(meta_key, meta_value)
		VALUES ('campaign_era:cascade-campaign', 'cascade-era');"""
				)
			)
		)
		. is_true()
	)
	(
		assert_bool(
			(
				database
				. execute(
					"""INSERT INTO lineages(id, campaign_id, name, lineage_type)
		VALUES ('cascade-lineage', 'cascade-campaign', 'Household', 'family');"""
				)
			)
		)
		. is_true()
	)
	(
		assert_bool(
			(
				database
				. execute(
					"""INSERT INTO actors(
			id, campaign_id, display_name, actor_kind, lineage_id, actor_payload_json
		) VALUES (
			'cascade-actor', 'cascade-campaign', 'Scribe', 'person',
			'cascade-lineage', '{"attributes":{"standing":0}}'
		);"""
				)
			)
		)
		. is_true()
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
	var next_era: EraDef = EraDef.new()
	next_era.id = &"cascade-era-next"
	next_era.display_name = "Next Cascade Era"
	next_era.order_index = 1
	next_era.resource_keys = [&"grain"]
	next_era.skill_keys = [&"accounting"]
	var career_def: CareerDef = CareerDef.new()
	career_def.id = &"cascade-path"
	career_def.display_name = "Storehouse Scribe"
	career_def.available_era_ids = [&"cascade-era", &"cascade-era-next"]
	career_def.ranks = [
		{"id": "junior", "display_name": "Junior", "min_xp": 0},
		{"id": "senior", "display_name": "Senior", "min_xp": 10},
	]
	career_def.primary_skill_keys = [&"accounting"]
	var institution_def: InstitutionDef = InstitutionDef.new()
	institution_def.id = &"cascade-institution-def"
	institution_def.display_name = "Storehouse"
	institution_def.era_ids = [&"cascade-era"]
	institution_def.starting_resources = {"grain": 10.0}
	var assignment: AssignmentDef = AssignmentDef.new()
	assignment.id = &"cascade-assignment"
	assignment.display_name = "Reconcile Storehouse"
	assignment.era_ids = [&"cascade-era"]
	assignment.career_ids = [&"cascade-path"]
	assignment.institution_ids = [&"cascade-institution-def"]
	assignment.allowed_actions = [&"stamp"]
	assignment.precondition_expr = ""
	assignment.forgery_allowed = true
	assignment.base_exposure_risk = 1.0
	assignment.action_outcomes = {
		"stamp":
		{
			"official":
			{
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
	var option_condition: String = (
		"last_forgery_exposed == true" if use_forgery_condition else "res_grain >= 10"
	)
	challenge.resolution_options = [
		{
			"id": "settle",
			"label": "Settle",
			"condition_expr": option_condition,
			"effects":
			{
				"resource_deltas": {"grain": 2},
			},
		},
		{
			"id": "succession",
			"label": "Recognize successor",
			"condition_expr": "record_count >= 1",
			"effects":
			{
				"actor_attribute_deltas": {"standing": -3},
				"spawn_descendant":
				{
					"actor_id": "cascade-descendant",
					"display_name": "Successor",
				},
			},
		},
	]
	var epic: EpicDef = EpicDef.new()
	epic.id = &"cascade-epic"
	epic.display_name = "Storehouse Recovery"
	epic.era_ids = [&"cascade-era"]
	epic.start_condition_expr = "challenge_resolved == true"
	epic.stages = [
		{
			"id": "recover",
			"advance_expr": "res_grain >= 12",
			"effects":
			{
				"resource_deltas": {"grain": 3},
				"career_status": "recovered",
			},
		},
		{
			"id": "ratify",
			"advance_expr": "res_grain >= 15",
			"effects": {"next_era_id": "cascade-era-next"},
		},
	]
	var assignment_epic: EpicDef = EpicDef.new()
	assignment_epic.id = &"assignment-epic"
	assignment_epic.display_name = "Assignment Follow-through"
	assignment_epic.era_ids = [&"cascade-era"]
	assignment_epic.start_condition_expr = "record_count == 0"
	assignment_epic.stages = [
		{
			"id": "recorded",
			"advance_expr": "record_count > 0",
			"effects": {"actor_attribute_deltas": {"assignment_epic": 1}},
		},
	]
	(
		catalog
		. load_from_resources(
			[
				era,
				next_era,
				career_def,
				institution_def,
				assignment,
				challenge,
				epic,
				assignment_epic,
			]
		)
	)
	var career_engine: CareerEngine = CareerEngine.new()
	assert_bool(career_engine.configure(database, catalog)).is_true()
	(
		assert_bool(
			career_engine.create_career(
				"cascade-campaign", "cascade-career", "cascade-actor", &"cascade-path"
			)
		)
		. is_true()
	)
	var world_engine: WorldEngine = WorldEngine.new()
	assert_bool(world_engine.configure(database, catalog)).is_true()
	(
		assert_bool(
			world_engine.create_institution(
				"cascade-campaign",
				"cascade-institution",
				&"cascade-institution-def",
				&"cascade-era"
			)
		)
		. is_true()
	)
	var resolver: ActionResolver = ActionResolver.new()
	assert_bool(resolver.configure(database, catalog, rng, clock)).is_true()
	return {
		"database": database,
		"resolver": resolver,
		"rng": rng,
		"clock": clock,
		"world_engine": world_engine,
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


func _period_command(issued_tick: int) -> ActionCommand:
	var command: ActionCommand = ActionCommand.new()
	command.command_id = "advance-cascade-period"
	command.actor_id = "cascade-actor"
	command.action_type = &"advance_period"
	command.issued_tick = issued_tick
	command.payload = {
		"campaign_id": "cascade-campaign",
		"career_id": "cascade-career",
		"era_id": "cascade-era",
		"institution_id": "cascade-institution",
		"amount": 1,
	}
	return command


func _challenge_command(challenge_id: String, option_id: String, issued_tick: int) -> ActionCommand:
	var command: ActionCommand = ActionCommand.new()
	command.command_id = "resolve-%s" % option_id
	command.actor_id = "cascade-actor"
	command.action_type = &"resolve_challenge"
	command.issued_tick = issued_tick
	command.payload = {
		"campaign_id": "cascade-campaign",
		"career_id": "cascade-career",
		"challenge_id": challenge_id,
		"option_id": option_id,
		"era_id": "cascade-era",
	}
	return command


func test_epic_start_evaluation_is_idempotent_for_campaign_and_definition() -> void:
	var setup: Dictionary = _setup_campaign()
	var database: CampaignDB = setup["database"]
	var world_engine: WorldEngine = setup["world_engine"]
	var context: Dictionary = {
		"record_count": 0,
		"actor_id": "cascade-actor",
		"clock_tick": 0,
	}
	var first: Array[String] = world_engine.evaluate_epic_starts(
		"cascade-campaign", &"cascade-era", context, ""
	)
	var repeated_same_source: Array[String] = world_engine.evaluate_epic_starts(
		"cascade-campaign", &"cascade-era", context, "source-challenge-one"
	)
	var repeated_new_source: Array[String] = world_engine.evaluate_epic_starts(
		"cascade-campaign", &"cascade-era", context, ""
	)
	assert_int(first.size()).is_equal(1)
	assert_int(repeated_same_source.size()).is_equal(0)
	assert_int(repeated_new_source.size()).is_equal(0)
	var epic_rows: Array[Dictionary] = database.query(
		"SELECT id FROM epics WHERE campaign_id = ? AND title = ?;",
		["cascade-campaign", "Assignment Follow-through"]
	)
	assert_int(epic_rows.size()).is_equal(1)
	assert_bool(database.close_database()).is_true()
