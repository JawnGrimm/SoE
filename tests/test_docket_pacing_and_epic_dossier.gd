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


func _load_catalog() -> ContentCatalog:
	var catalog: ContentCatalog = ContentCatalog.new()
	assert_bool(catalog.load_from_group_path("res://content/content_group.tres")).is_true()
	assert_int(ContentValidator.new().validate(catalog).size()).is_equal(0)
	# Keep cooldown assertions focused on the original Storehouse assignment pair.
	for assignment_id: StringName in SHARED_CIVIC_ASSIGNMENT_IDS:
		catalog.assignments.erase(assignment_id)
	return catalog


func _create_campaign(
	database: CampaignDB, catalog: ContentCatalog, campaign_id: String
) -> Dictionary:
	assert_bool(database.create_campaign(campaign_id, "docket-test", 91)).is_true()
	var actor_id: String = "actor-" + campaign_id
	var career_id: String = "career-" + campaign_id
	(
		assert_bool(
			(
				database
				. execute(
					"INSERT INTO actors(id, campaign_id, display_name, actor_kind) VALUES (?, ?, ?, ?);",
					[actor_id, campaign_id, "Test Scribe", "person"]
				)
			)
		)
		. is_true()
	)
	var career_engine: CareerEngine = CareerEngine.new()
	assert_bool(career_engine.configure(database, catalog)).is_true()
	assert_bool(career_engine.create_career(campaign_id, career_id, actor_id, &"civil")).is_true()
	assert_bool(database.set_active_career(campaign_id, actor_id, career_id)).is_true()
	var world_engine: WorldEngine = WorldEngine.new()
	assert_bool(world_engine.configure(database, catalog)).is_true()
	(
		assert_bool(
			world_engine.create_institution(
				campaign_id, "institution-" + campaign_id, &"storehouse", &"uruk"
			)
		)
		. is_true()
	)
	var campaign_setup: CampaignSetup = CampaignSetup.new()
	assert_bool(campaign_setup.configure(database, catalog)).is_true()
	assert_bool(campaign_setup.ensure_era_actors(campaign_id, &"uruk")).is_true()
	return {
		"actor_id": actor_id,
		"career_id": career_id,
		"institution_id": "institution-" + campaign_id,
		"career_engine": career_engine,
		"world_engine": world_engine,
	}


func _append_record(
	career_engine: CareerEngine,
	campaign_id: String,
	actor_id: String,
	index: int,
	action_type: String,
	tags: Array[String]
) -> String:
	var record_id: String = "record-%s-%d" % [campaign_id, index]
	var record: Dictionary = {
		"campaign_id": campaign_id,
		"actor_id": actor_id,
		"institution_id": "",
		"document_type": "test_tablet",
		"subject": "Accumulated test record %d" % index,
		"outcome": "entered",
		"consequence": "The record remains in the archive.",
		"created_tick": index,
		"source_work_record_id": "",
		"is_forged": action_type == "forge",
		"action_type": action_type,
		"payload":
		{
			"assignment_id": "grain_reckoning",
			"action_type": action_type,
		},
		"consequences": {"record_tags": tags},
		"record_id": record_id,
		"era_id": "uruk",
		"created_period": 0,
	}
	assert_bool(career_engine.append_work_record(record)).is_true()
	return record_id


func test_docket_removes_resolved_work_and_obeys_two_period_cooldown() -> void:
	var catalog: ContentCatalog = _load_catalog()
	catalog.eras[&"uruk"] = catalog.eras[&"uruk"].duplicate(true) as EraDef
	catalog.eras[&"uruk"].metadata["dynamic_slip_slots"] = 0
	var database: CampaignDB = CampaignDB.new()
	assert_bool(database.open_database()).is_true()
	var campaign_id: String = "docket-cooldown"
	var setup: Dictionary = _create_campaign(database, catalog, campaign_id)
	var career_engine: CareerEngine = setup["career_engine"]
	var career_id: String = str(setup["career_id"])
	var institution_id: String = str(setup["institution_id"])
	var docket_service: DocketService = DocketService.new()
	assert_bool(docket_service.configure(database, catalog, career_engine)).is_true()
	var context: Dictionary = {
		"campaign_id": campaign_id,
		"current_location_id": "",
		"res_grain": 20,
		"has_item_barley_rations": true,
		"item_count_barley_rations": 1,
	}
	var first_docket: Array[StringName] = docket_service.get_current_docket(
		campaign_id, career_id, &"uruk", institution_id, context
	)
	assert_bool(first_docket.has(&"grain_reckoning")).is_true()
	assert_bool(first_docket.has(&"ration_appeal")).is_true()
	assert_bool(docket_service.mark_resolved(campaign_id, career_id, &"grain_reckoning")).is_true()
	var remaining_docket: Array[StringName] = docket_service.get_current_docket(
		campaign_id, career_id, &"uruk", institution_id, context
	)
	assert_bool(remaining_docket.has(&"grain_reckoning")).is_false()
	assert_bool(remaining_docket.has(&"ration_appeal")).is_true()
	(
		assert_bool(
			docket_service.advance_period(campaign_id, career_id, &"uruk", institution_id, context)
		)
		. is_true()
	)
	var period_one_docket: Array[StringName] = docket_service.get_current_docket(
		campaign_id, career_id, &"uruk", institution_id, context
	)
	assert_bool(period_one_docket.has(&"grain_reckoning")).is_false()
	assert_bool(period_one_docket.has(&"ration_appeal")).is_true()
	(
		assert_bool(
			docket_service.advance_period(campaign_id, career_id, &"uruk", institution_id, context)
		)
		. is_true()
	)
	var period_two_docket: Array[StringName] = docket_service.get_current_docket(
		campaign_id, career_id, &"uruk", institution_id, context
	)
	assert_bool(period_two_docket.has(&"grain_reckoning")).is_false()
	(
		assert_bool(
			docket_service.advance_period(campaign_id, career_id, &"uruk", institution_id, context)
		)
		. is_true()
	)
	var renewed_docket: Array[StringName] = docket_service.get_current_docket(
		campaign_id, career_id, &"uruk", institution_id, context
	)
	assert_bool(renewed_docket.has(&"grain_reckoning")).is_true()
	assert_bool(database.close_database()).is_true()


func test_one_shot_assignment_never_returns_after_resolution() -> void:
	var catalog: ContentCatalog = _load_catalog()
	var database: CampaignDB = CampaignDB.new()
	assert_bool(database.open_database()).is_true()
	var campaign_id: String = "docket-one-shot"
	var setup: Dictionary = _create_campaign(database, catalog, campaign_id)
	var career_engine: CareerEngine = setup["career_engine"]
	var assignment: AssignmentDef = catalog.assignments[&"grain_reckoning"]
	assignment.metadata["one_shot"] = true
	var career_id: String = str(setup["career_id"])
	var institution_id: String = str(setup["institution_id"])
	var docket_service: DocketService = DocketService.new()
	assert_bool(docket_service.configure(database, catalog, career_engine)).is_true()
	var context: Dictionary = {
		"campaign_id": campaign_id,
		"current_location_id": "",
		"res_grain": 20,
	}
	var first_docket: Array[StringName] = docket_service.get_current_docket(
		campaign_id, career_id, &"uruk", institution_id, context
	)
	assert_bool(first_docket.has(&"grain_reckoning")).is_true()
	assert_bool(docket_service.mark_resolved(campaign_id, career_id, &"grain_reckoning")).is_true()
	for period_index: int in range(4):
		(
			assert_bool(
				docket_service.advance_period(
					campaign_id, career_id, &"uruk", institution_id, context
				)
			)
			. is_true()
		)
		var next_docket: Array[StringName] = docket_service.get_current_docket(
			campaign_id, career_id, &"uruk", institution_id, context
		)
		assert_bool(next_docket.has(&"grain_reckoning")).is_false()
	assert_bool(database.close_database()).is_true()


func _insert_test_record(
	database: CampaignDB,
	campaign_id: String,
	actor_id: String,
	institution_id: String,
	index: int,
	action_type: String,
	tags: Array[String],
	created_period: int = 10
) -> String:
	var record_id: String = "record-%s-%d" % [campaign_id, index]
	var payload: Dictionary = {
		"assignment_id": "grain_reckoning",
		"action_type": action_type,
		"record_tags": tags,
	}
	var inserted: bool = (
		database
		. execute(
			"""INSERT INTO work_records(
			id, campaign_id, actor_id, institution_id, document_type, subject,
			outcome, consequence, created_tick, source_work_record_id, era_id,
			petitioner_id, created_period, is_forged, payload_json
			) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);""",
			[
				record_id,
				campaign_id,
				actor_id,
				institution_id,
				"test_tablet",
				"Accumulated test record %d" % index,
				"entered",
				"The record remains in the archive.",
				index,
				null,
				"uruk",
				"",
				created_period,
				1 if action_type == "forge" else 0,
				JSON.stringify(payload),
			]
		)
	)
	assert_bool(inserted).is_true()
	return record_id


func test_challenges_wait_for_sustained_paper_trails_and_pattern_counts() -> void:
	var catalog: ContentCatalog = _load_catalog()
	var database: CampaignDB = CampaignDB.new()
	assert_bool(database.open_database()).is_true()
	var campaign_id: String = "pattern-audit"
	var setup: Dictionary = _create_campaign(database, catalog, campaign_id)
	var career_engine: CareerEngine = setup["career_engine"]
	var actor_id: String = str(setup["actor_id"])
	var career_id: String = str(setup["career_id"])
	var institution_id: String = str(setup["institution_id"])
	for index: int in range(23):
		var tags: Array[String] = []
		if index < 3:
			tags.append("cooked_books")
		var action_type: String = "forge" if index < 2 else "stamp"
		_insert_test_record(
			database, campaign_id, actor_id, institution_id, index, action_type, tags
		)
	assert_bool(database._set_campaign_period(campaign_id, 9)).is_true()
	var clock: SimClock = SimClock.new()
	var builder: ActionContextBuilder = ActionContextBuilder.new()
	assert_bool(builder.configure(database, catalog, career_engine, clock)).is_true()
	var context: Dictionary = builder.build_context(
		campaign_id, career_id, &"uruk", actor_id, institution_id
	)
	assert_int(context.get("record_count", 0)).is_equal(23)
	var world_engine: WorldEngine = setup["world_engine"]
	context["source_work_record_id"] = "record-%s-22" % campaign_id
	(
		assert_bool(
			world_engine.evaluate_challenge_triggers(campaign_id, &"uruk", context).is_empty()
		)
		. is_true()
	)
	assert_bool(database._set_campaign_period(campaign_id, 10)).is_true()
	context = builder.build_context(campaign_id, career_id, &"uruk", actor_id, institution_id)
	context["source_work_record_id"] = "record-%s-22" % campaign_id
	(
		assert_bool(
			world_engine.evaluate_challenge_triggers(campaign_id, &"uruk", context).is_empty()
		)
		. is_true()
	)
	_insert_test_record(database, campaign_id, actor_id, institution_id, 23, "stamp", [])
	context = builder.build_context(campaign_id, career_id, &"uruk", actor_id, institution_id)
	assert_int(context.get("record_count", 0)).is_equal(24)
	assert_int(context.get("assignment_count", 0)).is_equal(24)
	context["source_work_record_id"] = "record-%s-23" % campaign_id
	var created: Array = world_engine.evaluate_challenge_triggers(campaign_id, &"uruk", context)
	assert_int(created.size()).is_greater_equal(2)
	var high_audit_found: bool = false
	var storehouse_found: bool = false
	for challenge_row: Dictionary in database.query(
		"SELECT payload_json FROM challenges WHERE campaign_id = ?;", [campaign_id]
	):
		var payload_value: Variant = JSON.parse_string(str(challenge_row.get("payload_json", "{}")))
		if not payload_value is Dictionary:
			continue
		var payload: Dictionary = payload_value if payload_value is Dictionary else {}
		var definition_id: String = str(payload.get("definition_id", ""))
		high_audit_found = high_audit_found or definition_id == "high_audit"
		storehouse_found = storehouse_found or definition_id == "storehouse_dispute"
	assert_bool(high_audit_found).is_true()
	assert_bool(storehouse_found).is_true()
	assert_bool(database.close_database()).is_true()


func test_wharf_challenge_requires_sustained_records_and_repeated_heat() -> void:
	var catalog: ContentCatalog = _load_catalog()
	var database: CampaignDB = CampaignDB.new()
	assert_bool(database.open_database()).is_true()
	var campaign_id: String = "pattern-wharf"
	var setup: Dictionary = _create_campaign(database, catalog, campaign_id)
	var career_engine: CareerEngine = setup["career_engine"]
	var actor_id: String = str(setup["actor_id"])
	var career_id: String = str(setup["career_id"])
	var institution_id: String = str(setup["institution_id"])
	var world_engine: WorldEngine = setup["world_engine"]
	for index: int in range(24):
		var tags: Array[String] = []
		if index < 2:
			tags.append("underworld_heat")
		_insert_test_record(database, campaign_id, actor_id, institution_id, index, "stamp", tags)
	assert_bool(database._set_campaign_period(campaign_id, 10)).is_true()
	var builder: ActionContextBuilder = ActionContextBuilder.new()
	assert_bool(builder.configure(database, catalog, career_engine, SimClock.new())).is_true()
	var context: Dictionary = builder.build_context(
		campaign_id, career_id, &"uruk", actor_id, institution_id
	)
	assert_int(context.get("record_count", 0)).is_equal(24)
	assert_int(context.get("series_tag_underworld_heat", 0)).is_equal(2)
	context["source_work_record_id"] = "record-%s-23" % campaign_id
	var created: Array = world_engine.evaluate_challenge_triggers(campaign_id, &"uruk", context)
	assert_bool(not created.is_empty()).is_true()
	var wharf_found: bool = false
	for payload_row: Dictionary in database.query(
		"SELECT payload_json FROM challenges WHERE campaign_id = ?;", [campaign_id]
	):
		var payload_value: Variant = JSON.parse_string(str(payload_row.get("payload_json", "{}")))
		if payload_value is Dictionary:
			var payload_data: Dictionary = payload_value if payload_value is Dictionary else {}
			wharf_found = (
				wharf_found or str(payload_data.get("definition_id", "")) == "wharf_shakedown"
			)
	assert_bool(wharf_found).is_true()
	assert_bool(database.close_database()).is_true()


func test_epic_dossier_focus_return_and_teardown_leave_no_orphans() -> void:
	var catalog: ContentCatalog = _load_catalog()
	var database: CampaignDB = CampaignDB.new()
	assert_bool(database.open_database()).is_true()
	var campaign_id: String = "epic-dossier"
	var setup: Dictionary = _create_campaign(database, catalog, campaign_id)
	var actor_id: String = str(setup["actor_id"])
	var world_engine: WorldEngine = setup["world_engine"]
	var start_context: Dictionary = {
		"actor_id": actor_id,
		"clock_tick": 23,
		"clock_period": 23,
		"challenge_resolved": true,
		"rank_value": 4,
		"record_count": 24,
		"completed_challenge_count": 2,
		"res_grain": 20,
	}
	(
		assert_bool(
			world_engine.evaluate_epic_starts(campaign_id, &"uruk", start_context, "").is_empty()
		)
		. is_true()
	)
	start_context["clock_tick"] = 24
	start_context["clock_period"] = 24
	var created_epics: Array[String] = world_engine.evaluate_epic_starts(
		campaign_id, &"uruk", start_context, ""
	)
	assert_int(created_epics.size()).is_equal(1)
	var epic_id: String = created_epics[0]
	var stage_context: Dictionary = {
		"clock_tick": 32,
		"clock_period": 32,
		"record_count": 30,
		"completed_challenge_count": 0,
	}
	assert_int(world_engine.advance_epics(campaign_id, stage_context).size()).is_equal(1)
	var stage_rows: Array[Dictionary] = (
		database
		. query(
			"""SELECT stage_key, stage_order, stage_status, stage_payload_json
		FROM epic_stages WHERE campaign_id = ? AND epic_id = ? ORDER BY stage_order;""",
			[campaign_id, epic_id]
		)
	)
	assert_int(stage_rows.size()).is_equal(2)
	assert_str(str(stage_rows[0].get("stage_status", ""))).is_equal("completed")
	assert_str(str(stage_rows[1].get("stage_status", ""))).is_equal("active")
	var completed_value: Variant = JSON.parse_string(
		str(stage_rows[0].get("stage_payload_json", "{}"))
	)
	var completed_stage: Dictionary = completed_value if completed_value is Dictionary else {}
	assert_str(str(completed_stage.get("recorded_outcome", ""))).is_equal("account reopened")
	var active_value: Variant = JSON.parse_string(
		str(stage_rows[1].get("stage_payload_json", "{}"))
	)
	var active_stage: Dictionary = active_value if active_value is Dictionary else {}
	var definition: EpicDef = catalog.epics[&"storehouse_reckoning"]
	var history_line: String = (
		"Period %s · A Ledger Reopened\n%s — %s"
		% [
			str(completed_stage.get("completed_period", "unknown")),
			str(completed_stage.get("recorded_outcome", "")),
			str(completed_stage.get("recorded_consequence", "")),
		]
	)
	assert_bool(database.close_database()).is_true()
	var stage_scene: PackedScene = load("res://src/ui/desk/desk_stage.tscn") as PackedScene
	var panel_scene: PackedScene = load("res://src/ui/desk/epic_dossier_panel.tscn") as PackedScene
	assert_object(stage_scene).is_not_null()
	assert_object(panel_scene).is_not_null()
	var stage: DeskStageController = stage_scene.instantiate() as DeskStageController
	var panel: EpicDossierPanel = panel_scene.instantiate() as EpicDossierPanel
	add_child(stage)
	add_child(panel)
	(
		panel
		. configure(
			{
				"title": definition.display_name,
				"background": definition.metadata.get("historical_background", ""),
				"stage_title": active_stage.get("title", ""),
				"stage_narrative": active_stage.get("narrative", ""),
				"pressures": active_stage.get("pressure_conditions", []),
				"history": [history_line],
			}
		)
	)
	panel.return_requested.connect(
		func() -> void:
			panel.hide()
			stage.focus_overview()
	)
	panel.show()
	stage.focus_epic()
	assert_int((stage.get_node("EpicCamera") as PhantomCamera2D).priority).is_equal(1)
	assert_bool(panel.visible).is_true()
	assert_str((panel.get_node("%EpicTitle") as Label).text).is_equal("The Storehouse Reckoning")
	assert_str((panel.get_node("%StageTitle") as Label).text).is_equal("An Obligation Inherited")
	(
		assert_bool(
			(panel.get_node("%HistoricalRecord") as RichTextLabel).text.contains("account reopened")
		)
		. is_true()
	)
	(panel.get_node("Center/Dossier/Layout/ReturnButton") as Button).pressed.emit()
	assert_bool(panel.visible).is_false()
	assert_int((stage.get_node("OverviewCamera") as PhantomCamera2D).priority).is_equal(1)
	panel.queue_free()
	stage.queue_free()
	await get_tree().process_frame
	assert_int(Node.get_orphan_node_ids().size()).is_equal(0)
