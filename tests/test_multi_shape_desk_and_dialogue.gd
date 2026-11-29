extends GdUnitTestSuite

var _probe_callback_called: bool = false


func _create_context(suffix: String) -> Dictionary:
	var catalog: ContentCatalog = ContentCatalog.new()
	assert_bool(catalog.load_from_group_path("res://content/content_group.tres")).is_true()
	var database: CampaignDB = CampaignDB.new()
	assert_bool(database.open_database(":memory:")).is_true()
	var setup: CampaignSetup = CampaignSetup.new()
	assert_bool(setup.configure(database, catalog)).is_true()
	var era: EraDef = catalog.eras[&"uruk"]
	var career: CareerDef = catalog.careers[&"civil"]
	var institution_id: StringName = StringName(
		str(career.metadata.get("starting_institution_id", "storehouse"))
	)
	var institution: InstitutionDef = catalog.institutions[institution_id]
	var rng: SimRng = SimRng.new()
	var clock: SimClock = SimClock.new()
	var options: Dictionary = {
		"campaign_id": "multi-shape-%s" % suffix,
		"actor_id": "multi-shape-actor-%s" % suffix,
		"actor_name": "Enlil-barni",
		"lineage_id": "multi-shape-lineage-%s" % suffix,
		"lineage_name": "Household of the Measure",
		"career_id": "multi-shape-career-%s" % suffix,
		"career_def_id": str(career.id),
		"institution_id": "multi-shape-institution-%s" % suffix,
		"institution_def_id": str(institution.id),
		"era_id": str(era.id),
		"origin_id": "city",
		"backstory_answers": {"household_trade": "grain", "first_lesson": "elder"},
		"rng_seed": 28028,
		"created_at": "pr_28b_test",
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


func _set_docket(context: Dictionary, assignment_ids: Array[String]) -> void:
	var database: CampaignDB = context["database"]
	var catalog: ContentCatalog = context["catalog"]
	var engine := CareerEngine.new()
	assert_bool(engine.configure(database, catalog)).is_true()
	var campaign_id: String = str(context["campaign_id"])
	var career_id: String = str(context["career_id"])
	var career: Dictionary = engine.get_career(campaign_id, career_id)
	var state: Dictionary = ActionValue.to_dictionary(career.get("career_state", {}))
	state["current_docket"] = assignment_ids.duplicate()
	state["docket_period"] = database._get_campaign_period(campaign_id)
	state["docket_era_id"] = "uruk"
	state["docket_institution_id"] = str(context["institution_id"])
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


func _instantiate_desk(context: Dictionary) -> StorehouseDeskPresenter:
	var packed: PackedScene = load("res://src/ui/desk/storehouse_desk.tscn") as PackedScene
	assert_object(packed).is_not_null()
	var desk: StorehouseDeskPresenter = packed.instantiate() as StorehouseDeskPresenter
	assert_object(desk).is_not_null()
	add_child(desk)
	await get_tree().process_frame
	assert_bool(desk.configure(context)).is_true()
	if is_instance_valid(desk._open_file_dialogue_balloon):
		await _finish_dialogue(desk)
	return desk


func _set_location(context: Dictionary, location_id: String) -> void:
	var database: CampaignDB = context["database"]
	(
		assert_bool(
			database._set_current_location(
				str(context["campaign_id"]), str(context["actor_id"]), location_id
			)
		)
		. is_true()
	)


func _finish_dialogue(desk: StorehouseDeskPresenter) -> void:
	var balloon: SoeDialogueBalloon = desk._open_file_dialogue_balloon
	assert_object(balloon).is_not_null()
	if balloon == null:
		return
	await get_tree().process_frame
	if not is_instance_valid(balloon):
		assert_bool(desk._open_file_dialogue_state == null).is_true()
		return
	var continue_button: Button = balloon.get_node("Panel/Margin/Content/Continue") as Button
	var responses: VBoxContainer = (
		balloon.get_node("Panel/Margin/Content/Responses") as VBoxContainer
	)
	var steps: int = 0
	while is_instance_valid(balloon) and steps < 40:
		var previous_text: String = balloon.dialogue_label.text
		if continue_button.visible:
			continue_button.pressed.emit()
		elif responses.get_child_count() > 0:
			var response_button: Button = responses.get_child(0) as Button
			if response_button != null:
				response_button.pressed.emit()
		var wait_frames: int = 0
		while (
			is_instance_valid(balloon)
			and balloon.dialogue_label.text == previous_text
			and wait_frames < 10
		):
			await get_tree().process_frame
			wait_frames += 1
		await get_tree().process_frame
		steps += 1
	assert_bool(not is_instance_valid(balloon)).is_true()
	assert_bool(desk._open_file_dialogue_state == null).is_true()


func _run_dialogue_beat(
	desk: StorehouseDeskPresenter,
	context: Dictionary,
	file_id: String,
	assignment_id: StringName,
	beat_id: String,
	location_id: String
) -> void:
	var service: OpenFileService = desk._resolver.get_open_file_service()
	for attempt: int in range(2):
		_set_location(context, location_id)
		desk._refresh_open_files()
		var button: Button = desk.get_open_file_beat_button(file_id, beat_id)
		assert_object(button).is_not_null()
		if button == null:
			return
		assert_bool(button.disabled).is_false()
		button.pressed.emit()
		await get_tree().process_frame
		await _finish_dialogue(desk)
		var open_file: Dictionary = service.get_open_file(
			str(context["campaign_id"]), str(context["career_id"]), assignment_id, file_id
		)
		var completed_value: Variant = open_file.get("completed_beats", [])
		var completed: Array = completed_value if completed_value is Array else []
		if completed.has(beat_id):
			return
	assert_bool(false).is_true()


func _probe_completion() -> bool:
	_probe_callback_called = true
	return true


func test_docket_cards_show_shape_and_open_files_persist_across_periods() -> void:
	var context: Dictionary = _create_context("cards")
	_set_docket(context, ["boundary_stone", "missing_witness"])
	var desk: StorehouseDeskPresenter = await _instantiate_desk(context)
	var boundary_card: DocketCard = desk.get_assignment_card(&"boundary_stone")
	var errand_card: DocketCard = desk.get_assignment_card(&"missing_witness")
	assert_object(boundary_card).is_not_null()
	assert_object(errand_card).is_not_null()
	if boundary_card == null or errand_card == null:
		return
	var commission_data: DocketCardData = boundary_card.card_data as DocketCardData
	var errand_data: DocketCardData = errand_card.card_data as DocketCardData
	assert_str(str(commission_data.assignment_size)).is_equal("commission")
	assert_str(str(errand_data.assignment_size)).is_equal("errand")
	assert_str((boundary_card.get_node("Face/Content/SizeBadge") as Label).text).is_equal(
		"Commission"
	)
	assert_str((errand_card.get_node("Face/Content/SizeBadge") as Label).text).is_equal("Errand")
	assert_bool(commission_data.footer.contains("Deadline: 3 periods")).is_true()
	assert_bool(errand_data.footer.contains("Deadline: 2 periods")).is_true()
	boundary_card.card_clicked.emit(boundary_card)
	await get_tree().process_frame
	var service: OpenFileService = desk._resolver.get_open_file_service()
	var campaign_id: String = str(context["campaign_id"])
	var career_id: String = str(context["career_id"])
	var commission_file: Dictionary = service.get_open_file(
		campaign_id, career_id, &"boundary_stone"
	)
	assert_bool(not commission_file.is_empty()).is_true()
	assert_object(desk.get_assignment_card(&"boundary_stone")).is_null()
	errand_card = desk.get_assignment_card(&"missing_witness")
	assert_object(errand_card).is_not_null()
	if errand_card != null:
		errand_card.card_clicked.emit(errand_card)
	await get_tree().process_frame
	var errand_file: Dictionary = service.get_open_file(campaign_id, career_id, &"missing_witness")
	assert_bool(not errand_file.is_empty()).is_true()
	assert_int(service.get_open_files(campaign_id, career_id).size()).is_equal(3)
	var commission_id: String = str(commission_file.get("file_id", ""))
	var errand_id: String = str(errand_file.get("file_id", ""))
	var commission_ruling_button: Button = desk.get_open_file_final_ruling_button(commission_id)
	assert_object(commission_ruling_button).is_not_null()
	if commission_ruling_button != null:
		assert_bool(commission_ruling_button.disabled).is_true()
	desk._advance_period_button.pressed.emit()
	await get_tree().process_frame
	commission_file = service.get_open_file(
		campaign_id, career_id, &"boundary_stone", commission_id
	)
	errand_file = service.get_open_file(campaign_id, career_id, &"missing_witness", errand_id)
	assert_int(ActionValue.to_int(commission_file.get("remaining_periods", 0))).is_equal(2)
	assert_int(ActionValue.to_int(errand_file.get("remaining_periods", 0))).is_equal(1)
	desk.queue_free()
	await get_tree().process_frame
	var database: CampaignDB = context["database"]
	database.close_database()


func test_dialogue_beats_gate_by_place_collect_evidence_and_resolve_with_margin() -> void:
	var context: Dictionary = _create_context("commission")
	_set_docket(context, ["boundary_stone"])
	var desk: StorehouseDeskPresenter = await _instantiate_desk(context)
	var card: DocketCard = desk.get_assignment_card(&"boundary_stone")
	assert_object(card).is_not_null()
	if card == null:
		return
	card.card_clicked.emit(card)
	await get_tree().process_frame
	var service: OpenFileService = desk._resolver.get_open_file_service()
	var campaign_id: String = str(context["campaign_id"])
	var career_id: String = str(context["career_id"])
	var open_file: Dictionary = service.get_open_file(campaign_id, career_id, &"boundary_stone")
	_set_location(context, "storehouse")
	desk._refresh_open_files()
	var file_id: String = str(open_file.get("file_id", ""))
	assert_bool(not file_id.is_empty()).is_true()
	var gated_button: Button = desk.get_open_file_beat_button(file_id, "inspect_corner")
	assert_object(gated_button).is_not_null()
	if gated_button != null:
		assert_bool(gated_button.disabled).is_true()
		assert_bool(gated_button.tooltip_text.begins_with("Travel to ")).is_true()
	var first_button: Button = desk.get_open_file_beat_button(file_id, "hear_claimants")
	assert_object(first_button).is_not_null()
	if first_button == null:
		return
	first_button.pressed.emit()
	await get_tree().process_frame
	await _finish_dialogue(desk)
	open_file = service.get_open_file(campaign_id, career_id, &"boundary_stone", file_id)
	var collected_pieces_value: Variant = open_file.get("collected_pieces", [])
	var collected_pieces: Array = collected_pieces_value if collected_pieces_value is Array else []
	assert_bool(collected_pieces.has("petition_copy")).is_true()
	var file_flags: Dictionary = ActionValue.to_dictionary(open_file.get("file_flags", {}))
	assert_bool(ActionValue.to_bool(file_flags.get("claimants_heard", false))).is_true()
	var inspect_context: OpenFileDialogueState = OpenFileDialogueState.new()
	(
		inspect_context
		. configure(
			{
				"campaign_id": campaign_id,
				"skill_accounting": 3,
				"well_fed": true,
				"piece_petition_copy": true,
			},
			Callable(self, "_probe_completion")
		)
	)
	assert_int(ActionValue.to_int(inspect_context.read_context("skill_accounting"))).is_equal(3)
	assert_int(ActionValue.to_int(inspect_context.read_context("skill_negotiation"))).is_equal(0)
	assert_bool(ActionValue.to_bool(inspect_context.read_context("well_fed"))).is_true()
	assert_bool(ActionValue.to_bool(inspect_context.read_context("piece_petition_copy"))).is_true()
	assert_object(inspect_context.read_context("campaign_id")).is_null()
	_probe_callback_called = false
	assert_bool(inspect_context.complete_current_beat()).is_true()
	assert_bool(inspect_context.complete_current_beat()).is_true()
	assert_bool(_probe_callback_called).is_true()
	var database_for_marsh: CampaignDB = context["database"]
	(
		assert_bool(
			database_for_marsh.execute(
				"UPDATE careers SET rank_value = 1 WHERE campaign_id = ? AND id = ?;",
				[campaign_id, career_id]
			)
		)
		. is_true()
	)
	await _run_dialogue_beat(
		desk, context, file_id, &"boundary_stone", "inspect_corner", "outer_village"
	)
	await _run_dialogue_beat(
		desk, context, file_id, &"boundary_stone", "check_register", "temple_granary"
	)
	await _run_dialogue_beat(desk, context, file_id, &"boundary_stone", "hear_scribe", "storehouse")
	(
		assert_bool(service.is_ready_to_resolve(campaign_id, career_id, &"boundary_stone", file_id))
		. is_true()
	)
	var final_button: Button = desk.get_open_file_final_ruling_button(file_id)
	assert_object(final_button).is_not_null()
	assert_bool(final_button.disabled).is_false()
	final_button.pressed.emit()
	await get_tree().process_frame
	var modal: AssignmentDialogueModal = desk._assignment_dialogue_modal
	assert_object(modal).is_not_null()
	if modal == null:
		return
	assert_bool(modal._evidence_summary.visible).is_true()
	assert_bool(modal._evidence_summary.text.contains("Register Copy")).is_true()
	var margin_button: Button = modal.get_margin_option_button("concordance_margin")
	assert_object(margin_button).is_not_null()
	if margin_button == null:
		return
	assert_bool(margin_button.disabled).is_false()
	margin_button.button_pressed = true
	assert_str(modal.get_selected_margin_id()).is_equal("concordance_margin")
	var stamp_button: Button = desk.get_assignment_action_button("stamp")
	assert_object(stamp_button).is_not_null()
	if stamp_button == null:
		return
	assert_bool(stamp_button.disabled).is_false()
	stamp_button.pressed.emit()
	await get_tree().process_frame
	await get_tree().process_frame
	var database: CampaignDB = context["database"]
	var records: Array[Dictionary] = database.query(
		(
			"SELECT payload_json FROM work_records "
			+ "WHERE campaign_id = ? AND document_type = 'boundary_deed';"
		),
		[campaign_id]
	)
	assert_bool(not records.is_empty()).is_true()
	if not records.is_empty():
		var payload_value: Variant = JSON.parse_string(str(records[0].get("payload_json", "{}")))
		assert_bool(payload_value is Dictionary).is_true()
		if payload_value is Dictionary:
			var payload: Dictionary = payload_value
			assert_str(str(payload.get("margin_id", "")).strip_edges()).is_equal(
				"concordance_margin"
			)
			var payload_pieces_value: Variant = payload.get("collected_pieces", [])
			var payload_pieces: Array = (
				payload_pieces_value if payload_pieces_value is Array else []
			)
			assert_bool(payload_pieces.has("petition_copy")).is_true()
			assert_bool(payload_pieces.has("register_copy")).is_true()
	(
		assert_bool(service.get_open_file(campaign_id, career_id, &"boundary_stone").is_empty())
		. is_true()
	)
	desk.queue_free()
	await get_tree().process_frame
	database.close_database()


func test_modal_and_active_balloon_are_freed_when_desk_is_torn_down() -> void:
	var context: Dictionary = _create_context("teardown")
	_set_docket(context, ["grain_reckoning", "boundary_stone"])
	var desk: StorehouseDeskPresenter = await _instantiate_desk(context)
	var slip_card: DocketCard = desk.get_assignment_card(&"grain_reckoning")
	assert_object(slip_card).is_not_null()
	if slip_card == null:
		return
	slip_card.card_clicked.emit(slip_card)
	await get_tree().process_frame
	var modal: AssignmentDialogueModal = desk._assignment_dialogue_modal
	assert_object(modal).is_not_null()
	if modal != null:
		var close_button: Button = modal.get_node("%CloseButton") as Button
		close_button.pressed.emit()
		await get_tree().process_frame
		await get_tree().process_frame
		assert_bool(desk._assignment_dialogue_modal == null).is_true()
	var commission_card: DocketCard = desk.get_assignment_card(&"boundary_stone")
	assert_object(commission_card).is_not_null()
	if commission_card == null:
		return
	commission_card.card_clicked.emit(commission_card)
	await get_tree().process_frame
	var service: OpenFileService = desk._resolver.get_open_file_service()
	var open_file: Dictionary = service.get_open_file(
		str(context["campaign_id"]), str(context["career_id"]), &"boundary_stone"
	)
	_set_location(context, "storehouse")
	desk._refresh_open_files()
	var button: Button = desk.get_open_file_beat_button(
		str(open_file.get("file_id", "")), "hear_claimants"
	)
	assert_object(button).is_not_null()
	if button != null:
		button.pressed.emit()
	await get_tree().process_frame
	assert_object(desk._open_file_dialogue_balloon).is_not_null()
	desk.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	var database: CampaignDB = context["database"]
	database.close_database()
	await get_tree().process_frame
	assert_int(Node.get_orphan_node_ids().size()).is_equal(0)
