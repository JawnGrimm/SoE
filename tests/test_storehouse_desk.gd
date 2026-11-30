extends GdUnitTestSuite

const CAREER_IDS: Array[StringName] = [&"civil", &"commercial", &"religious", &"martial"]


func _create_catalog_and_database() -> Dictionary:
	var catalog: ContentCatalog = ContentCatalog.new()
	assert_bool(catalog.load_from_group_path("res://content/content_group.tres")).is_true()
	var database: CampaignDB = CampaignDB.new()
	assert_bool(database.open_database(":memory:")).is_true()
	var setup: CampaignSetup = CampaignSetup.new()
	assert_bool(setup.configure(database, catalog)).is_true()
	return {"catalog": catalog, "database": database, "setup": setup}


func _create_campaign_context(
	catalog: ContentCatalog, database: CampaignDB, setup: CampaignSetup, career_id: StringName
) -> Dictionary:
	var era: EraDef = catalog.eras[&"uruk"]
	var career: CareerDef = catalog.careers[career_id]
	var institution_id: StringName = StringName(
		str(career.metadata.get("starting_institution_id", ""))
	)
	var institution: InstitutionDef = catalog.institutions[institution_id]
	var suffix: String = str(career_id)
	var rng: SimRng = SimRng.new()
	var clock: SimClock = SimClock.new()
	var options: Dictionary = {
		"campaign_id": "desk-campaign-%s" % suffix,
		"actor_id": "desk-actor-%s" % suffix,
		"actor_name": "Scribe %s" % suffix,
		"lineage_id": "desk-lineage-%s" % suffix,
		"lineage_name": "Household %s" % suffix,
		"career_id": "desk-career-%s" % suffix,
		"career_def_id": str(career.id),
		"institution_id": "desk-institution-%s" % suffix,
		"institution_def_id": str(institution.id),
		"era_id": str(era.id),
		"origin_id": "city",
		"backstory_answers": {"household_trade": "grain", "first_lesson": "elder"},
		"rng_seed": 9127,
		"created_at": "campaign_start",
	}
	assert_bool(setup.initialize_campaign(rng, clock, options)).is_true()
	var context: Dictionary = options.duplicate(true)
	context["database"] = database
	context["catalog"] = catalog
	context["campaign_setup"] = setup
	context["rng"] = rng
	context["clock"] = clock
	context["era_def"] = era
	context["career_def"] = career
	context["institution_def"] = institution
	return context


func _instantiate_desk() -> StorehouseDeskPresenter:
	var scene_resource: Resource = load("res://src/ui/desk/storehouse_desk.tscn")
	if not scene_resource is PackedScene:
		return null
	var desk_scene: PackedScene = scene_resource
	return desk_scene.instantiate() as StorehouseDeskPresenter


func _resolve_campaign_loop(context: Dictionary) -> void:
	var desk: StorehouseDeskPresenter = _instantiate_desk()
	add_child(desk)
	await get_tree().process_frame
	assert_bool(desk.configure(context)).is_true()
	var catalog: ContentCatalog = context["catalog"]
	var database_value: Variant = context.get("database")
	assert_bool(database_value is CampaignDB).is_true()
	if not database_value is CampaignDB:
		return
	var database: CampaignDB = database_value
	var campaign_id: String = str(context["campaign_id"])
	var career_id: String = str(context["career_id"])
	assert_bool(database._set_campaign_period(campaign_id, 10)).is_true()
	var record_count: int = 0
	var empty_periods: int = 0
	while record_count < 24:
		var assignment_ids: Array = desk._assignment_cards.keys()
		if assignment_ids.is_empty():
			desk._advance_period_button.pressed.emit()
			await get_tree().process_frame
			empty_periods += 1
			assert_bool(empty_periods <= 3).is_true()
			continue
		empty_periods = 0
		var assignment_id: StringName = StringName(str(assignment_ids[0]))
		var assignment: AssignmentDef = catalog.assignments[assignment_id]
		var assignment_card: DocketCard = desk.get_assignment_card(assignment_id)
		assert_object(assignment_card).is_not_null()
		assignment_card.card_clicked.emit(assignment_card)
		await get_tree().process_frame
		var selected_action_id: String = ""
		var action_button: Button = null
		for action_type: StringName in assignment.allowed_actions:
			if action_type != &"stamp" and action_type != &"ally":
				continue
			var preferred_button: Button = desk.get_assignment_action_button(str(action_type))
			if preferred_button != null and not preferred_button.disabled:
				selected_action_id = str(action_type)
				action_button = preferred_button
				break
		if action_button == null:
			for action_type: StringName in assignment.allowed_actions:
				var candidate_button: Button = desk.get_assignment_action_button(str(action_type))
				if candidate_button != null and not candidate_button.disabled:
					selected_action_id = str(action_type)
					action_button = candidate_button
					break
		if action_button == null:
			desk._advance_period_button.pressed.emit()
			await get_tree().process_frame
			empty_periods += 1
			assert_bool(empty_periods <= 3).is_true()
			continue
		assert_bool(not selected_action_id.is_empty()).is_true()
		action_button.pressed.emit()
		await get_tree().process_frame
		record_count += 1
	assert_int(record_count).is_equal(24)
	var challenge_period: int = desk._resolver.get_assignment_period(campaign_id, career_id)
	while challenge_period < 10:
		desk._advance_period_button.pressed.emit()
		await get_tree().process_frame
		challenge_period = desk._resolver.get_assignment_period(campaign_id, career_id)
	var open_challenges: Array[Dictionary] = database.query(
		"SELECT id, payload_json FROM challenges WHERE campaign_id = ? AND status = 'open';",
		[campaign_id]
	)
	assert_bool(open_challenges.is_empty()).is_false()
	assert_int(open_challenges.size()).is_greater(0)
	if open_challenges.is_empty():
		return
	var challenge_id: String = ""
	for challenge_row: Dictionary in open_challenges:
		var payload_value: Variant = JSON.parse_string(str(challenge_row.get("payload_json", "{}")))
		var payload: Dictionary = payload_value if payload_value is Dictionary else {}
		if str(payload.get("definition_id", "")) == "storehouse_dispute":
			challenge_id = str(challenge_row.get("id", ""))
			break
	if challenge_id.is_empty():
		challenge_id = str(open_challenges[0]["id"])
	# Fast-forward to retirement eligibility before presenting the succession choice.
	assert_bool(database._set_campaign_period(campaign_id, 60)).is_true()
	assert_bool(desk._career_engine.add_xp(campaign_id, career_id, 1200)).is_true()
	var challenge_card: DocketCard = desk.get_challenge_card(challenge_id)
	assert_object(challenge_card).is_not_null()
	challenge_card.card_clicked.emit(challenge_card)
	await get_tree().process_frame
	var resolution_button: Button = desk.get_challenge_option_button("settle_loss")
	if resolution_button == null or resolution_button.disabled:
		resolution_button = desk.get_challenge_option_button("succession")
	assert_object(resolution_button).is_not_null()
	assert_bool(resolution_button.disabled).is_false()
	resolution_button.pressed.emit()
	await get_tree().process_frame

	var epics: Array[Dictionary] = database.query(
		"SELECT id, outcome FROM epics WHERE campaign_id = ?;", [campaign_id]
	)
	assert_bool(epics.is_empty()).is_false()
	assert_int(epics.size()).is_equal(1)
	if epics.is_empty():
		return
	var epic_id: String = str(epics[0]["id"])
	var epic_card: DocketCard = desk.get_epic_card(epic_id)
	assert_object(epic_card).is_not_null()
	epic_card.card_clicked.emit(epic_card)
	await get_tree().process_frame
	assert_bool(desk._epic_dossier_panel.visible).is_true()
	assert_str((desk._epic_dossier_panel.get_node("%EpicTitle") as Label).text).is_equal(
		"The Storehouse Reckoning"
	)
	assert_str((desk._epic_dossier_panel.get_node("%StageTitle") as Label).text).is_equal(
		"A Ledger Reopened"
	)
	assert_int((desk._stage.get_node("EpicCamera") as PhantomCamera2D).priority).is_equal(1)
	(desk._epic_dossier_panel.get_node("%ReturnButton") as Button).pressed.emit()
	await get_tree().process_frame
	assert_bool(desk._epic_dossier_panel.visible).is_false()
	assert_int((desk._stage.get_node("OverviewCamera") as PhantomCamera2D).priority).is_equal(1)
	var epic_data_value: Variant = epic_card.card_data
	assert_bool(epic_data_value is DocketCardData).is_true()
	if not epic_data_value is DocketCardData:
		return
	var epic_data: DocketCardData = epic_data_value
	assert_int(epic_data.progress).is_equal(0)
	for index: int in range(24, 30):
		(
			assert_bool(
				(
					desk
					. _career_engine
					. append_work_record(
						{
							"campaign_id": campaign_id,
							"actor_id": str(context["actor_id"]),
							"institution_id": str(context["institution_id"]),
							"document_type": "grain_ledger",
							"subject": "Honest archive entry %d" % index,
							"outcome": "entered",
							"consequence": "The measure is faithfully recorded.",
							"created_tick": index,
							"source_work_record_id": "",
							"is_forged": false,
							"action_type": "stamp",
							"payload": {"assignment_id": "grain_reckoning", "action_type": "stamp"},
							"consequences": {},
							"record_id": "desk-honest-extra-%s-%d" % [career_id, index],
							"era_id": "uruk",
							"created_period": 24,
						}
					)
				)
			)
			. is_true()
		)
	var current_period: int = desk._resolver.get_assignment_period(campaign_id, career_id)
	while current_period < 32:
		desk._advance_period_button.pressed.emit()
		await get_tree().process_frame
		current_period = desk._resolver.get_assignment_period(campaign_id, career_id)
	desk._advance_period_button.pressed.emit()
	await get_tree().process_frame
	var stage_rows: Array[Dictionary] = (
		database
		. query(
			"""SELECT stage_status FROM epic_stages
			WHERE campaign_id = ? AND epic_id = ? ORDER BY stage_order;""",
			[campaign_id, epic_id]
		)
	)
	assert_bool(stage_rows.is_empty()).is_false()
	assert_int(stage_rows.size()).is_equal(2)
	if stage_rows.is_empty():
		return
	assert_str(str(stage_rows[0].get("stage_status", ""))).is_equal("completed")
	assert_str(str(stage_rows[1].get("stage_status", ""))).is_equal("active")
	var completed_epics: Array[Dictionary] = database.query(
		"SELECT id, outcome FROM epics WHERE campaign_id = ? AND id = ?;", [campaign_id, epic_id]
	)
	assert_bool(completed_epics.is_empty()).is_false()
	assert_int(completed_epics.size()).is_equal(1)
	if completed_epics.is_empty():
		return
	assert_str(str(completed_epics[0].get("outcome", ""))).is_equal("active")

	var restored_desk: StorehouseDeskPresenter = _instantiate_desk()
	add_child(restored_desk)
	await get_tree().process_frame
	assert_bool(restored_desk.configure(context)).is_true()
	assert_object(restored_desk.get_challenge_card(challenge_id)).is_not_null()
	assert_object(restored_desk.get_epic_card(epic_id)).is_not_null()
	restored_desk.queue_free()
	desk.queue_free()
	await get_tree().process_frame


func test_all_four_career_paths_play_assignments_challenges_and_epics() -> void:
	var setup_data: Dictionary = _create_catalog_and_database()
	var catalog_value: Variant = setup_data.get("catalog")
	var database_value: Variant = setup_data.get("database")
	var setup_value: Variant = setup_data.get("setup")
	assert_bool(catalog_value is ContentCatalog).is_true()
	assert_bool(database_value is CampaignDB).is_true()
	assert_bool(setup_value is CampaignSetup).is_true()
	if (
		not catalog_value is ContentCatalog
		or not database_value is CampaignDB
		or not setup_value is CampaignSetup
	):
		return
	var catalog: ContentCatalog = catalog_value
	catalog.eras[&"uruk"] = catalog.eras[&"uruk"].duplicate(true) as EraDef
	catalog.eras[&"uruk"].metadata["dynamic_slip_slots"] = 0
	catalog.eras[&"uruk"].metadata["docket_mix"] = {"slip": 4, "errand": 0, "commission": 0}
	var database: CampaignDB = database_value
	var setup: CampaignSetup = setup_value
	for career_id: StringName in CAREER_IDS:
		var context: Dictionary = _create_campaign_context(catalog, database, setup, career_id)
		await _resolve_campaign_loop(context)
	database.close_database()


func test_phantom_camera_frames_the_desk_and_switches_to_work_focus() -> void:
	var stage_resource: Resource = load("res://src/ui/desk/desk_stage.tscn")
	assert_bool(stage_resource is PackedScene).is_true()
	if not stage_resource is PackedScene:
		return
	var stage_scene: PackedScene = stage_resource
	var stage_node: Node = stage_scene.instantiate()
	assert_bool(stage_node is DeskStageController).is_true()
	if not stage_node is DeskStageController:
		return
	var stage: DeskStageController = stage_node
	add_child(stage)
	await get_tree().process_frame
	var overview_node: Node = stage.get_node("OverviewCamera")
	var assignment_node: Node = stage.get_node("AssignmentCamera")
	var challenge_node: Node = stage.get_node("ChallengeCamera")
	assert_bool(overview_node is PhantomCamera2D).is_true()
	assert_bool(assignment_node is PhantomCamera2D).is_true()
	assert_bool(challenge_node is PhantomCamera2D).is_true()
	if (
		not overview_node is PhantomCamera2D
		or not assignment_node is PhantomCamera2D
		or not challenge_node is PhantomCamera2D
	):
		return
	var overview: PhantomCamera2D = overview_node
	var assignment: PhantomCamera2D = assignment_node
	var challenge: PhantomCamera2D = challenge_node
	assert_bool(Engine.has_singleton("PhantomCameraManager")).is_true()
	assert_int(overview.priority).is_equal(1)
	assert_int(assignment.priority).is_equal(0)
	stage.focus_assignment()
	assert_int(assignment.priority).is_equal(1)
	assert_int(overview.priority).is_equal(0)
	stage.focus_challenge()
	assert_int(challenge.priority).is_equal(1)
	assert_int(assignment.priority).is_equal(0)
	stage.queue_free()
	await get_tree().process_frame


func test_storehouse_stage_is_viewport_isolated_from_control_transform() -> void:
	var setup_data: Dictionary = _create_catalog_and_database()
	var catalog: ContentCatalog = setup_data["catalog"]
	var database: CampaignDB = setup_data["database"]
	var setup: CampaignSetup = setup_data["setup"]
	var context: Dictionary = _create_campaign_context(catalog, database, setup, &"civil")
	var desk: StorehouseDeskPresenter = _instantiate_desk()
	desk.position = Vector2(37.0, 51.0)
	desk.scale = Vector2(1.1, 0.9)
	add_child(desk)
	await get_tree().process_frame
	assert_bool(desk.configure(context)).is_true()
	var stage: DeskStageController = (
		desk.find_child("DeskStage", true, false) as DeskStageController
	)
	assert_object(stage).is_not_null()
	if stage == null:
		return
	assert_bool(stage.get_viewport() is SubViewport).is_true()
	assert_bool(stage.get_parent() is SubViewport).is_true()
	assert_bool(stage.get_parent().get_parent() is SubViewportContainer).is_true()
	var control_transform: Transform2D = desk.get_global_transform()
	stage.focus_assignment()
	await get_tree().process_frame
	assert_bool(desk.get_global_transform().is_equal_approx(control_transform)).is_true()
	stage.focus_challenge()
	await get_tree().process_frame
	assert_bool(desk.get_global_transform().is_equal_approx(control_transform)).is_true()
	desk.queue_free()
	database.close_database()
	await get_tree().process_frame


func test_docket_slots_accept_only_their_configured_card_kind() -> void:
	var assignment_slot: DocketCardSlot = DocketCardSlot.new()
	assignment_slot.accepted_kind = &"assignment"
	var challenge_slot: DocketCardSlot = DocketCardSlot.new()
	challenge_slot.accepted_kind = &"challenge"
	var assignment_card: DocketCard = DocketCard.new()
	var assignment_data: DocketCardData = DocketCardData.new()
	assignment_data.kind = &"assignment"
	assignment_card.card_data = assignment_data
	var challenge_card: DocketCard = DocketCard.new()
	var challenge_data: DocketCardData = DocketCardData.new()
	challenge_data.kind = &"challenge"
	challenge_card.card_data = challenge_data
	assert_bool(assignment_slot._check_conditions(assignment_card)).is_true()
	assert_bool(assignment_slot._check_conditions(challenge_card)).is_false()
	assert_bool(challenge_slot._check_conditions(challenge_card)).is_true()
	assert_bool(challenge_slot._check_conditions(assignment_card)).is_false()
	assignment_slot.free()
	challenge_slot.free()
	assignment_card.free()
	challenge_card.free()


func test_app_root_enters_active_campaign_with_configured_desk_and_no_orphans() -> void:
	var app_scene: PackedScene = load("res://src/ui/app_root.tscn") as PackedScene
	assert_object(app_scene).is_not_null()
	if app_scene == null:
		return
	var app_root: SoeAppRoot = app_scene.instantiate() as SoeAppRoot
	assert_object(app_root).is_not_null()
	if app_root == null:
		return
	app_root.campaign_database_path = ":memory:"
	add_child(app_root)
	await get_tree().process_frame
	await get_tree().process_frame
	assert_bool(app_root._database != null and app_root._database.is_open()).is_true()
	var career: CareerDef = app_root._catalog.careers[&"civil"]
	var institution_id: StringName = StringName(
		str(career.metadata.get("starting_institution_id", ""))
	)
	var institution: InstitutionDef = app_root._catalog.institutions[institution_id]
	var options: Dictionary = {
		"campaign_id": "app-root-desk-campaign",
		"actor_id": "app-root-desk-actor",
		"actor_name": "Scribe AppRoot",
		"lineage_id": "app-root-desk-lineage",
		"lineage_name": "Household AppRoot",
		"career_id": "app-root-desk-career",
		"career_def_id": str(career.id),
		"institution_id": "app-root-desk-institution",
		"institution_def_id": str(institution.id),
		"era_id": str(app_root._era.id),
		"origin_id": "city",
		"backstory_answers": {"household_trade": "grain", "first_lesson": "elder"},
		"rng_seed": 9127,
		"created_at": "campaign_start",
	}
	(
		assert_bool(
			app_root._campaign_setup.initialize_campaign(app_root._rng, app_root._clock, options)
		)
		. is_true()
	)
	app_root._intro_state.state_entered.disconnect(app_root._show_intro)
	app_root._state_chart.send_event(&"begin_intro")
	await get_tree().process_frame
	app_root._state_chart.send_event(&"intro_complete")
	await get_tree().process_frame
	app_root._on_campaign_created(options)
	await get_tree().process_frame
	var desk: StorehouseDeskPresenter = (
		app_root.get_node("StorehouseDesk") as StorehouseDeskPresenter
	)
	assert_object(desk).is_not_null()
	if desk != null:
		assert_bool(desk.visible).is_true()
		(
			assert_bool(str(desk._context.get("campaign_id", "")) == str(options["campaign_id"]))
			. is_true()
		)
		assert_bool(desk._context.has("database") and desk._context.has("catalog")).is_true()
	app_root.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	assert_int(Node.get_orphan_node_ids().size()).is_equal(0)


func test_assignment_preview_uses_parent_xp_fallback_and_action_forgery_flag() -> void:
	var setup_data: Dictionary = _create_catalog_and_database()
	var catalog: ContentCatalog = setup_data["catalog"]
	var database: CampaignDB = setup_data["database"]
	var setup: CampaignSetup = setup_data["setup"]
	var context: Dictionary = _create_campaign_context(catalog, database, setup, &"civil")
	var resolver: ActionResolver = ActionResolver.new()
	var rng: SimRng = context["rng"]
	var clock: SimClock = context["clock"]
	assert_bool(resolver.configure(database, catalog, rng, clock)).is_true()
	var career_def: CareerDef = context["career_def"]
	var career_path: StringName = career_def.id
	var assignment: AssignmentDef = null
	for candidate_id: StringName in catalog.assignments:
		var candidate: AssignmentDef = catalog.assignments[candidate_id]
		if not candidate.era_ids.has(&"uruk"):
			continue
		if not candidate.career_ids.is_empty() and not candidate.career_ids.has(career_path):
			continue
		if candidate.allowed_actions.is_empty():
			continue
		assignment = candidate
		break
	assert_object(assignment).is_not_null()
	if assignment == null:
		return
	var action_type: StringName = assignment.allowed_actions[0]
	var outcome_key: Variant = (
		action_type if assignment.action_outcomes.has(action_type) else str(action_type)
	)
	var original_value: Variant = assignment.action_outcomes.get(outcome_key, {})
	assert_bool(original_value is Dictionary).is_true()
	if not original_value is Dictionary:
		return
	var original_outcome: Dictionary = original_value
	var modified_outcome: Dictionary = original_outcome.duplicate(true)
	var official_value: Variant = modified_outcome.get("official", modified_outcome)
	var official: Dictionary = {}
	if official_value is Dictionary:
		var official_dictionary: Dictionary = official_value
		official = official_dictionary.duplicate(true)
	official.erase("xp_delta")
	modified_outcome["xp_delta"] = 37
	modified_outcome["official"] = official
	assignment.action_outcomes[outcome_key] = modified_outcome
	var preview: Dictionary = resolver.preview_assignment_actions(
		str(context["campaign_id"]),
		str(context["career_id"]),
		str(context["actor_id"]),
		&"uruk",
		str(context["institution_id"]),
		assignment.id
	)
	assert_bool(preview.get("ok", false)).is_true()
	var preview_actions: Array = preview.get("actions", [])
	var saw_forge: bool = false
	var selected_action_found: bool = false
	for action_value: Variant in preview_actions:
		if not action_value is Dictionary:
			continue
		var action: Dictionary = action_value
		if str(action.get("id", "")) == str(action_type):
			var xp_value: Variant = action.get("xp_delta", 0)
			assert_int(str(xp_value).to_int()).is_equal(37)
			selected_action_found = true
		if str(action.get("id", "")) == "forge":
			assert_bool(action.get("is_forged", false)).is_true()
			saw_forge = true
		else:
			assert_bool(action.get("is_forged", false)).is_false()
	assert_bool(selected_action_found).is_true()
	if assignment.allowed_actions.has(&"forge"):
		assert_bool(saw_forge).is_true()
	assignment.action_outcomes[outcome_key] = original_outcome
	database.close_database()


func test_work_record_period_uses_campaign_period_not_sim_clock_tick() -> void:
	var setup_data: Dictionary = _create_catalog_and_database()
	var catalog: ContentCatalog = setup_data["catalog"]
	var database: CampaignDB = setup_data["database"]
	var setup: CampaignSetup = setup_data["setup"]
	var context: Dictionary = _create_campaign_context(catalog, database, setup, &"civil")
	var campaign_id: String = str(context["campaign_id"])
	assert_bool(database._set_campaign_period(campaign_id, 6)).is_true()
	var engine: CareerEngine = CareerEngine.new()
	assert_bool(engine.configure(database, catalog)).is_true()
	(
		assert_bool(
			(
				engine
				. append_work_record(
					{
						"record_id": "period-display-regression",
						"campaign_id": campaign_id,
						"actor_id": str(context["actor_id"]),
						"institution_id": str(context["institution_id"]),
						"document_type": "ledger",
						"subject": "Period label regression",
						"outcome": "entered",
						"consequence": "Display uses the campaign period.",
						"created_tick": 24,
						"created_period": 6,
						"payload": {},
						"consequences": {},
					}
				)
			)
		)
		. is_true()
	)
	var desk: StorehouseDeskPresenter = _instantiate_desk()
	add_child(desk)
	await get_tree().process_frame
	assert_bool(desk.configure(context)).is_true()
	desk._refresh_work_log()
	assert_bool(desk._work_log.text.contains("Year 2 · Harvest (Period 7)")).is_true()
	assert_bool(desk._work_log.text.contains("Period 24")).is_false()
	assert_bool(desk._work_log.text.contains("Entry #1")).is_true()
	desk.queue_free()
	database.close_database()
	await get_tree().process_frame


func test_skills_toggle_label_matches_panel_visibility_and_desk_teardown_has_no_orphans() -> void:
	var setup_data: Dictionary = _create_catalog_and_database()
	var catalog: ContentCatalog = setup_data["catalog"]
	var database: CampaignDB = setup_data["database"]
	var setup: CampaignSetup = setup_data["setup"]
	var context: Dictionary = _create_campaign_context(catalog, database, setup, &"civil")
	var desk: StorehouseDeskPresenter = _instantiate_desk()
	add_child(desk)
	await get_tree().process_frame
	assert_bool(desk.configure(context)).is_true()
	assert_int(desk._assignment_cards.size()).is_less_equal(4)
	assert_bool(desk._skills_panel.visible).is_false()
	assert_str(desk._skills_toggle_button.text).is_equal("Show Skills")
	assert_str(desk._map_toggle_button.text).is_equal("Show Map")
	assert_str(desk._inventory_toggle_button.text).is_equal("Show Satchel")
	assert_str(desk._bazaar_toggle_button.text).is_equal("Show Bazaar")
	var dynasty_button: Button = desk.get_node("%DynastyToggleButton") as Button
	assert_str(dynasty_button.text).is_equal("Show Dynasty")
	assert_object(desk.get_node_or_null("Scroll")).is_null()
	assert_object(desk.get_node_or_null("DrawerOverlay")).is_not_null()
	desk._dynasty_toggle_button.pressed.emit()
	assert_bool(desk._drawer_overlay.visible).is_true()
	assert_bool(desk._dynasty_panel.visible).is_true()
	assert_str(desk._dynasty_toggle_button.text).is_equal("Hide Dynasty")
	desk._drawer_close_button.pressed.emit()
	assert_bool(desk._drawer_overlay.visible).is_false()
	desk._map_toggle_button.pressed.emit()
	assert_bool(desk._map_view.visible).is_true()
	assert_str(desk._map_toggle_button.text).is_equal("Hide Map")
	desk._map_toggle_button.pressed.emit()
	assert_bool(desk._map_view.visible).is_false()
	desk._inventory_toggle_button.pressed.emit()
	assert_bool(desk._inventory_panel.visible).is_true()
	assert_str(desk._inventory_toggle_button.text).is_equal("Hide Satchel")
	desk._inventory_toggle_button.pressed.emit()
	desk._bazaar_toggle_button.pressed.emit()
	assert_bool(desk._bazaar_panel.visible).is_true()
	assert_str(desk._bazaar_toggle_button.text).is_equal("Hide Bazaar")
	desk._bazaar_toggle_button.pressed.emit()
	desk._skills_toggle_button.pressed.emit()
	await get_tree().process_frame
	assert_bool(desk._skills_panel.visible).is_true()
	assert_str(desk._skills_toggle_button.text).is_equal("Hide Skills")
	desk._skills_toggle_button.pressed.emit()
	await get_tree().process_frame
	assert_bool(desk._skills_panel.visible).is_false()
	assert_str(desk._skills_toggle_button.text).is_equal("Show Skills")
	desk.queue_free()
	await get_tree().process_frame
	database.close_database()
	await get_tree().process_frame
	assert_int(Node.get_orphan_node_ids().size()).is_equal(0)

func test_docket_card_text_is_clipped_to_fixed_card_bounds() -> void:
	var card_scene: PackedScene = load("res://src/ui/desk/docket_card.tscn") as PackedScene
	assert_object(card_scene).is_not_null()
	if card_scene == null:
		return
	var card: DocketCard = card_scene.instantiate() as DocketCard
	add_child(card)
	await get_tree().process_frame
	var data: DocketCardData = DocketCardData.new()
	data.kind = &"assignment"
	data.title = "A very long assignment title that must not escape the card frame"
	data.subtitle = "An extended subtitle containing much more text than a compact card should display"
	data.body = (
		"Long body copy repeats institutional details, names, commodities, and consequences "
		+ "beyond the available vertical space."
	)
	data.footer = "Period 1 · A very long institution label"
	card.apply_data(data)
	assert_that(card.custom_minimum_size).is_equal(Vector2(184.0, 145.0))
	assert_bool((card.get_node("%Title") as Label).clip_text).is_true()
	assert_bool((card.get_node("%Subtitle") as Label).clip_text).is_true()
	assert_bool((card.get_node("%Body") as Label).clip_text).is_true()
	assert_bool((card.get_node("%Footer") as Label).clip_text).is_true()
	card.queue_free()
	await get_tree().process_frame
	assert_int(Node.get_orphan_node_ids().size()).is_equal(0)

