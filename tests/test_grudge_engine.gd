extends GdUnitTestSuite


func test_campaign_db_close_releases_grudge_repository_back_reference() -> void:
	var database: CampaignDB = CampaignDB.new()
	assert_bool(database.open_database()).is_true()
	var repository: GrudgeLedgerRepository = database.get_grudge_ledger_repository()
	assert_object(repository).is_not_null()
	assert_bool(database.close_database()).is_true()
	assert_bool(repository.get_recent_history("closed-campaign", 1, 1).is_empty()).is_true()
	assert_int(repository.get_cumulative_audit_heat("closed-campaign")).is_equal(0)
	assert_int(repository.get_unresolved_grudge_count("closed-campaign")).is_equal(0)
	assert_bool(database.get_grudge_ledger_repository() == null).is_true()
	assert_bool(database.open_database()).is_true()
	var reopened_repository: GrudgeLedgerRepository = database.get_grudge_ledger_repository()
	assert_object(reopened_repository).is_not_null()
	assert_bool(reopened_repository != repository).is_true()
	assert_bool(database.close_database()).is_true()


func test_recent_grievance_creates_one_personalized_encounter_and_heat_is_idempotent() -> void:
	var setup: Dictionary = _create_fixture(2, false)
	var database: CampaignDB = setup["database"]
	var ledger: GrudgeLedgerRepository = (
		database.get_grudge_ledger_repository() as GrudgeLedgerRepository
	)
	var engine: GrudgeEngine = setup["engine"]
	var challenge: ChallengeDef = setup["challenge"]
	var first: Dictionary = engine.prepare_encounter("grudge-campaign", &"uruk", challenge, 7)
	assert_bool(first.get("eligible", false)).is_true()
	assert_int(ActionValue.to_int(first.get("recent_grudge_weight", 0))).is_equal(7)
	assert_int(ledger.get_cumulative_audit_heat("grudge-campaign")).is_equal(7)
	var encounter: Dictionary = first["encounter"]
	assert_str(str(encounter.get("auditor_name", ""))).is_equal(
		"Lugal-kisal, City Accounts Examiner"
	)
	assert_str(str(encounter.get("petitioner_name", ""))).is_equal("Naram, Storehouse Measurer")
	assert_str(str(encounter.get("relationship", ""))).is_equal("the appointed examiner for")
	assert_str(str(encounter.get("assignment_name", ""))).is_equal("The Grain Reckoning")
	assert_int(ActionValue.to_int(encounter.get("periods_ago", -1))).is_equal(5)
	assert_bool(str(encounter.get("narrative", "")).contains("The Grain Reckoning")).is_true()
	var second: Dictionary = engine.prepare_encounter("grudge-campaign", &"uruk", challenge, 7)
	assert_bool(second.get("eligible", false)).is_true()
	assert_int(ledger.get_cumulative_audit_heat("grudge-campaign")).is_equal(7)
	assert_int(ledger.get_unresolved_grudge_count("grudge-campaign")).is_equal(1)
	(
		assert_bool(
			ledger.link_grudge_to_challenge(
				"grudge-campaign", str(encounter.get("grudge_id", "")), "audit-challenge-1"
			)
		)
		. is_true()
	)
	var challenged: Dictionary = engine.prepare_encounter("grudge-campaign", &"uruk", challenge, 8)
	assert_bool(challenged.get("eligible", false)).is_false()
	assert_int(ledger.get_unresolved_grudge_count("grudge-campaign")).is_equal(1)
	assert_bool(database.close_database()).is_true()


func test_authored_family_tree_is_required_for_nephew_relationship() -> void:
	var setup: Dictionary = _create_fixture(2, true)
	var database: CampaignDB = setup["database"]
	var ledger: GrudgeLedgerRepository = (
		database.get_grudge_ledger_repository() as GrudgeLedgerRepository
	)
	var engine: GrudgeEngine = setup["engine"]
	var challenge: ChallengeDef = setup["challenge"]
	var result: Dictionary = engine.prepare_encounter("grudge-campaign", &"uruk", challenge, 7)
	assert_bool(result.get("eligible", false)).is_true()
	var encounter: Dictionary = result["encounter"]
	assert_str(str(encounter.get("relationship", ""))).is_equal("nephew or niece of")
	assert_bool(str(encounter.get("narrative", "")).contains("nephew or niece of")).is_true()
	assert_bool(database.close_database()).is_true()


func test_history_outside_authored_period_window_does_not_create_grudge() -> void:
	var setup: Dictionary = _create_fixture(1, false)
	var database: CampaignDB = setup["database"]
	var ledger: GrudgeLedgerRepository = (
		database.get_grudge_ledger_repository() as GrudgeLedgerRepository
	)
	var engine: GrudgeEngine = setup["engine"]
	var challenge: ChallengeDef = setup["challenge"]
	var result: Dictionary = engine.prepare_encounter("grudge-campaign", &"uruk", challenge, 7)
	assert_bool(result.get("eligible", false)).is_false()
	assert_int(ledger.get_cumulative_audit_heat("grudge-campaign")).is_equal(0)
	assert_int(ledger.get_unresolved_grudge_count("grudge-campaign")).is_equal(0)
	assert_bool(database.close_database()).is_true()


func test_restitution_redresses_grievance_without_erasing_cumulative_heat() -> void:
	var setup: Dictionary = _create_fixture(2, false)
	var database: CampaignDB = setup["database"]
	var ledger: GrudgeLedgerRepository = (
		database.get_grudge_ledger_repository() as GrudgeLedgerRepository
	)
	var engine: GrudgeEngine = setup["engine"]
	var challenge: ChallengeDef = setup["challenge"]
	var result: Dictionary = engine.prepare_encounter("grudge-campaign", &"uruk", challenge, 7)
	var encounter: Dictionary = result["encounter"]
	(
		assert_bool(
			ledger.mark_grudge_redressed(
				"grudge-campaign", str(encounter.get("grudge_id", "")), "high-audit:restitution", 7
			)
		)
		. is_true()
	)
	assert_int(ledger.get_unresolved_grudge_count("grudge-campaign")).is_equal(0)
	assert_int(ledger.get_cumulative_audit_heat("grudge-campaign")).is_equal(7)
	assert_bool(database.close_database()).is_true()


func test_world_engine_builds_a_history_specific_audit_and_heat_changes_its_check() -> void:
	var catalog: ContentCatalog = ContentCatalog.new()
	assert_bool(catalog.load_from_group_path("res://content/content_group.tres")).is_true()
	var database: CampaignDB = CampaignDB.new()
	assert_bool(database.open_database()).is_true()
	var ledger: GrudgeLedgerRepository = (
		database.get_grudge_ledger_repository() as GrudgeLedgerRepository
	)
	var rng: SimRng = SimRng.new()
	var clock: SimClock = SimClock.new()
	var setup: CampaignSetup = CampaignSetup.new()
	assert_bool(setup.configure(database, catalog)).is_true()
	var options: Dictionary = {
		"campaign_id": "grudge-live-campaign",
		"actor_id": "grudge-live-scribe",
		"actor_name": "Enlil-barni",
		"lineage_id": "grudge-live-household",
		"lineage_name": "Household of the River Landing",
		"career_id": "grudge-live-career",
		"career_def_id": "civil",
		"institution_id": "grudge-live-storehouse",
		"institution_def_id": "storehouse",
		"era_id": "uruk",
		"origin_id": "city",
		"backstory_answers": {"household_trade": "grain", "first_lesson": "elder"},
		"rng_seed": 3200,
		"created_at": "campaign_start",
	}
	assert_bool(setup.initialize_campaign(rng, clock, options)).is_true()
	var career_engine: CareerEngine = CareerEngine.new()
	assert_bool(career_engine.configure(database, catalog)).is_true()
	for index: int in range(7):
		(
			assert_bool(
				_append_campaign_record(
					career_engine,
					options,
					"grudge-live-base-%d" % index,
					index,
					"grain_reckoning",
					"",
					[]
				)
			)
			. is_true()
		)
	(
		assert_bool(
			_append_campaign_record(
				career_engine,
				options,
				"grudge-live-cooked-books",
				7,
				"grain_reckoning",
				"naram_storehouse_measurer",
				["cooked_books"]
			)
		)
		. is_true()
	)
	(
		assert_bool(
			_append_campaign_record(
				career_engine,
				options,
				"grudge-live-bribe",
				8,
				"quartermaster_exchange",
				"nin_igi_quartermaster",
				["bribe_accepted"]
			)
		)
		. is_true()
	)
	for index: int in range(9, 24):
		(
			assert_bool(
				_append_campaign_record(
					career_engine,
					options,
					"grudge-live-extra-%d" % index,
					index,
					"grain_reckoning",
					"",
					[]
				)
			)
			. is_true()
		)
	(
		assert_bool(
			database.execute(
				"UPDATE work_records SET created_period = 10 WHERE campaign_id = ?;",
				["grudge-live-campaign"]
			)
		)
		. is_true()
	)
	assert_bool(database._set_campaign_period("grudge-live-campaign", 10)).is_true()
	var context_builder: ActionContextBuilder = ActionContextBuilder.new()
	assert_bool(context_builder.configure(database, catalog, career_engine, clock)).is_true()
	var context: Dictionary = context_builder.build_context(
		"grudge-live-campaign",
		"grudge-live-career",
		&"uruk",
		"grudge-live-scribe",
		"grudge-live-storehouse"
	)
	context["source_work_record_id"] = "grudge-live-bribe"
	var world: WorldEngine = WorldEngine.new()
	assert_bool(world.configure(database, catalog)).is_true()
	var generated: Array[String] = world.evaluate_challenge_triggers(
		"grudge-live-campaign", &"uruk", context
	)

	assert_bool(not generated.is_empty()).is_true()
	var challenge_id: String = ""
	for generated_id: String in generated:
		var generated_payload_rows: Array[Dictionary] = database.query(
			"SELECT payload_json FROM challenges WHERE campaign_id = ? AND id = ?;",
			["grudge-live-campaign", generated_id]
		)
		if generated_payload_rows.is_empty():
			continue
		var generated_payload: Variant = JSON.parse_string(
			str(generated_payload_rows[0].get("payload_json", "{}"))
		)
		var generated_payload_data: Dictionary = (
			generated_payload if generated_payload is Dictionary else {}
		)
		if str(generated_payload_data.get("definition_id", "")) == "high_audit":
			challenge_id = generated_id
			break
	assert_bool(not challenge_id.is_empty()).is_true()
	var docket: DocketService = DocketService.new()
	assert_bool(docket.configure(database, catalog, career_engine)).is_true()
	var encounter: Dictionary = docket.get_challenge_encounter("grudge-live-campaign", challenge_id)
	assert_str(str(encounter.get("auditor_name", ""))).is_equal(
		"Lugal-kisal, City Accounts Examiner"
	)
	assert_str(str(encounter.get("petitioner_name", ""))).is_equal(
		"Nin-igi, Storehouse Quartermaster"
	)
	assert_str(str(encounter.get("relationship", ""))).is_equal("the appointed examiner for")
	assert_str(str(encounter.get("assignment_name", ""))).is_equal(
		"The Quartermaster's Private Drawer"
	)
	assert_str(str(encounter.get("event_kind", ""))).is_equal("bribe_accepted")
	assert_bool(str(encounter.get("narrative", "")).contains("Nin-igi")).is_true()
	assert_int(ledger.get_cumulative_audit_heat("grudge-live-campaign")).is_equal(15)
	var grudge_engine: GrudgeEngine = GrudgeEngine.new()
	assert_bool(grudge_engine.configure(database, catalog)).is_true()
	var next_encounter: Dictionary = grudge_engine.prepare_encounter(
		"grudge-live-campaign", &"uruk", catalog.challenges[&"high_audit"], 10
	)
	assert_bool(next_encounter.get("eligible", false)).is_true()
	var next_encounter_value: Variant = next_encounter.get("encounter", {})
	var next_encounter_data: Dictionary = (
		next_encounter_value if next_encounter_value is Dictionary else {}
	)
	assert_str(str(next_encounter_data.get("petitioner_name", ""))).is_equal(
		"Naram, Storehouse Measurer"
	)
	var repeated: Array[String] = world.evaluate_challenge_triggers(
		"grudge-live-campaign", &"uruk", context
	)
	assert_bool(repeated.is_empty()).is_true()
	var resolver: ActionResolver = ActionResolver.new()
	assert_bool(resolver.configure(database, catalog, rng, clock)).is_true()
	var preview: Dictionary = resolver.preview_challenge_options(
		"grudge-live-campaign", challenge_id, "grudge-live-career", "grudge-live-scribe", &"uruk"
	)
	assert_bool(preview.get("ok", false)).is_true()
	var audit_defense_available: bool = true
	for option_value: Variant in preview.get("options", []):
		if not option_value is Dictionary:
			continue
		var option_data: Dictionary = option_value
		if str(option_data.get("id", "")) == "burn_perk":
			audit_defense_available = ActionValue.to_bool(option_data.get("available", false))
	assert_bool(audit_defense_available).is_false()
	var challenge_rows: Array[Dictionary] = database.query(
		"SELECT id FROM challenges WHERE campaign_id = ?;", ["grudge-live-campaign"]
	)
	assert_bool(challenge_rows.size() >= 1).is_true()
	resolver.dispose()
	assert_bool(database.close_database()).is_true()


func _append_campaign_record(
	career_engine: CareerEngine,
	options: Dictionary,
	record_id: String,
	created_tick: int,
	assignment_id: String,
	petitioner_id: String,
	record_tags: Array
) -> bool:
	return (
		career_engine
		. append_work_record(
			{
				"campaign_id": str(options["campaign_id"]),
				"actor_id": str(options["actor_id"]),
				"institution_id": str(options["institution_id"]),
				"document_type": "ration_ledger",
				"subject": record_id,
				"outcome": "entered",
				"consequence": "The work record preserves the decision.",
				"created_tick": created_tick,
				"source_work_record_id": "",
				"is_forged": false,
				"action_type": "stamp",
				"payload": {"assignment_id": assignment_id},
				"consequences": {"record_tags": record_tags},
				"record_id": record_id,
				"era_id": "uruk",
				"petitioner_id": petitioner_id,
				"created_period": 0,
			}
		)
	)


func _create_fixture(created_period: int, authored_kinship: bool) -> Dictionary:
	var database: CampaignDB = CampaignDB.new()
	assert_bool(database.open_database()).is_true()
	assert_bool(database.create_campaign("grudge-campaign", "fixture-date", 1337)).is_true()
	(
		assert_bool(
			(
				database
				. execute(
					"""INSERT INTO institutions(id, campaign_id, name, institution_type)
			VALUES (?, ?, ?, ?);""",
					["accounts-office", "grudge-campaign", "Accounts Office", "bureau"]
				)
			)
		)
		. is_true()
	)
	var lineage_ids: Array[String] = []
	if authored_kinship:
		lineage_ids.append("family-lineage")
	else:
		lineage_ids.append_array(["player-lineage", "merchant-lineage", "auditor-lineage"])
	for lineage_id: String in lineage_ids:
		(
			assert_bool(
				(
					database
					. execute(
						"INSERT INTO lineages(id, campaign_id, name, lineage_type) VALUES (?, ?, ?, ?);",
						[lineage_id, "grudge-campaign", lineage_id, "household"]
					)
				)
			)
			. is_true()
		)
	var player_lineage: String = "family-lineage" if authored_kinship else "player-lineage"
	var merchant_lineage: String = "family-lineage" if authored_kinship else "merchant-lineage"
	var auditor_lineage: String = "family-lineage" if authored_kinship else "auditor-lineage"
	assert_bool(_insert_actor(database, "player", "Player Scribe", player_lineage, {})).is_true()
	if authored_kinship:
		(
			assert_bool(_insert_actor(database, "family-root", "Family Root", "family-lineage", {}))
			. is_true()
		)
		(
			assert_bool(
				_insert_actor(
					database,
					"merchant",
					"Naram, Storehouse Measurer",
					merchant_lineage,
					{"parent_actor_id": "grudge-campaign::family-root"}
				)
			)
			. is_true()
		)
		(
			assert_bool(
				_insert_actor(
					database,
					"auditor-parent",
					"Auditor's Parent",
					auditor_lineage,
					{"parent_actor_id": "grudge-campaign::family-root"}
				)
			)
			. is_true()
		)
		(
			assert_bool(
				_insert_actor(
					database,
					"auditor",
					"Lugal-kisal, City Accounts Examiner",
					auditor_lineage,
					{"parent_actor_id": "grudge-campaign::auditor-parent"}
				)
			)
			. is_true()
		)
	else:
		(
			assert_bool(
				_insert_actor(
					database, "merchant", "Naram, Storehouse Measurer", merchant_lineage, {}
				)
			)
			. is_true()
		)
		(
			assert_bool(
				_insert_actor(
					database, "auditor", "Lugal-kisal, City Accounts Examiner", auditor_lineage, {}
				)
			)
			. is_true()
		)
	(
		assert_bool(
			(
				database
				. execute(
					"""INSERT INTO work_records(
			id, campaign_id, actor_id, institution_id, document_type, subject,
			outcome, consequence, created_tick, era_id, petitioner_id, created_period, payload_json
		) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);""",
					[
						"work-record-grudge",
						"grudge-campaign",
						"grudge-campaign::player",
						"accounts-office",
						"ration_ledger",
						"The Grain Reckoning",
						"altered",
						"The shortage was concealed from the household.",
						3,
						"uruk",
						"merchant",
						created_period,
						(
							JSON
							. stringify(
								{
									"assignment_id": "grain_reckoning",
									"petitioner_id": "merchant",
									"petitioner_name": "Naram, Storehouse Measurer",
									"record_tags": ["cooked_books"],
								}
							)
						),
					]
				)
			)
		)
		. is_true()
	)
	var era: EraDef = EraDef.new()
	era.id = &"uruk"
	era.display_name = "Uruk"
	var petitioner: ActorDef = ActorDef.new()
	petitioner.id = &"merchant"
	petitioner.display_name = "Naram, Storehouse Measurer"
	petitioner.era_ids = [&"uruk"]
	petitioner.lineage_id = &"merchant-lineage"
	petitioner.lineage_name = "Naram's Household"
	petitioner.role_keys = [&"petitioner"]
	var auditor: ActorDef = ActorDef.new()
	auditor.id = &"auditor"
	auditor.display_name = "Lugal-kisal, City Accounts Examiner"
	auditor.era_ids = [&"uruk"]
	auditor.lineage_id = &"auditor-lineage"
	auditor.lineage_name = "City Accounts Office"
	auditor.role_keys = [&"auditor"]
	var assignment: AssignmentDef = AssignmentDef.new()
	assignment.id = &"grain_reckoning"
	assignment.display_name = "The Grain Reckoning"
	assignment.era_ids = [&"uruk"]
	var challenge: ChallengeDef = ChallengeDef.new()
	challenge.id = &"high_audit"
	challenge.display_name = "The High Audit"
	challenge.era_ids = [&"uruk"]
	challenge.dynamic_narrative_template = (
		"I am {auditor_name}, {relationship} {petitioner_name}. "
		+ "The record for {assignment_name}, entered {periods_ago} periods ago, "
		+ "documents {event_kind}."
	)
	challenge.metadata = {
		"grudge_ledger":
		{
			"history_periods": 6,
			"max_unresolved_grudges": 64,
			"minimum_group_weight": 7,
			"auditor_actor_id": "auditor",
			"institutional_relationship_label": "the appointed examiner for",
			"institutional_claimant_label": "the institution",
			"relationship_terms":
			{
				"child": "child of",
				"parent": "parent of",
				"sibling": "sibling of",
				"nibling_of": "nephew or niece of",
				"avuncular_to": "aunt or uncle of",
			},
			"event_weights": {"cooked_books": 7, "bribe_accepted": 8},
		},
	}
	var catalog: ContentCatalog = ContentCatalog.new()
	(
		assert_bool(catalog.load_from_resources([era, petitioner, auditor, assignment, challenge]))
		. is_true()
	)
	var engine: GrudgeEngine = GrudgeEngine.new()
	assert_bool(engine.configure(database, catalog)).is_true()
	return {
		"database": database,
		"engine": engine,
		"challenge": challenge,
	}


func _insert_actor(
	database: CampaignDB,
	actor_id: String,
	display_name: String,
	lineage_id: String,
	payload: Dictionary
) -> bool:
	return (
		database
		. execute(
			"""INSERT INTO actors(
		id, campaign_id, display_name, actor_kind, lineage_id, actor_payload_json
	) VALUES (?, ?, ?, ?, ?, ?);""",
			[
				"grudge-campaign::" + actor_id,
				"grudge-campaign",
				display_name,
				"person",
				lineage_id,
				JSON.stringify(payload),
			]
		)
	)
