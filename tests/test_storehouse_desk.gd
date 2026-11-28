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


func _resolve_campaign_loop(context: Dictionary) -> void:
	var desk: StorehouseDeskPresenter = StorehouseDeskPresenter.new()
	add_child(desk)
	await get_tree().process_frame
	assert_bool(desk.configure(context)).is_true()
	var assignment_ids: Array = desk._assignment_cards.keys()
	assert_int(assignment_ids.size()).is_greater(0)
	var assignment_id: StringName = StringName(str(assignment_ids[0]))
	var catalog_value: Variant = context.get("catalog")
	assert_bool(catalog_value is ContentCatalog).is_true()
	if not catalog_value is ContentCatalog:
		return
	var catalog: ContentCatalog = catalog_value
	var assignment: AssignmentDef = catalog.assignments[assignment_id]
	var assignment_card: DocketCard = desk.get_assignment_card(assignment_id)
	assert_object(assignment_card).is_not_null()
	assignment_card.card_clicked.emit(assignment_card)
	await get_tree().process_frame
	assert_object(desk._assignment_slot.get_card()).is_not_null()
	var selected_action_id: String = ""
	for action_type: StringName in assignment.allowed_actions:
		var action_button: Button = desk.get_assignment_action_button(str(action_type))
		if action_button != null and not action_button.disabled:
			selected_action_id = str(action_type)
			action_button.pressed.emit()
			break
	assert_bool(not selected_action_id.is_empty()).is_true()
	await get_tree().process_frame

	var campaign_id: String = str(context["campaign_id"])
	var database_value: Variant = context.get("database")
	assert_bool(database_value is CampaignDB).is_true()
	if not database_value is CampaignDB:
		return
	var database: CampaignDB = database_value
	var open_challenges: Array[Dictionary] = database.query(
		"SELECT id FROM challenges WHERE campaign_id = ? AND status = 'open';",
		[campaign_id]
	)
	assert_int(open_challenges.size()).is_equal(1)
	var challenge_id: String = str(open_challenges[0]["id"])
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
		"SELECT id, outcome FROM epics WHERE campaign_id = ?;",
		[campaign_id]
	)
	assert_int(epics.size()).is_equal(1)
	var epic_id: String = str(epics[0]["id"])
	var epic_card: DocketCard = desk.get_epic_card(epic_id)
	assert_object(epic_card).is_not_null()
	var epic_data_value: Variant = epic_card.card_data
	assert_bool(epic_data_value is DocketCardData).is_true()
	if not epic_data_value is DocketCardData:
		return
	var epic_data: DocketCardData = epic_data_value
	assert_int(epic_data.progress).is_greater(0)
	var advance_button_node: Node = desk.find_child("AdvancePeriod", true, false)
	assert_bool(advance_button_node is Button).is_true()
	if not advance_button_node is Button:
		return
	var advance_button: Button = advance_button_node
	advance_button.pressed.emit()
	await get_tree().process_frame
	var completed_epics: Array[Dictionary] = database.query(
		"SELECT id, outcome FROM epics WHERE campaign_id = ? AND id = ?;",
		[campaign_id, epic_id]
	)
	assert_int(completed_epics.size()).is_equal(1)
	assert_bool(str(completed_epics[0].get("outcome", "")) != "active").is_true()

	var restored_desk: StorehouseDeskPresenter = StorehouseDeskPresenter.new()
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
	var database: CampaignDB = database_value
	var setup: CampaignSetup = setup_value
	for career_id: StringName in CAREER_IDS:
		var context: Dictionary = _create_campaign_context(
			catalog, database, setup, career_id
		)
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
