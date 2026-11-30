extends GdUnitTestSuite

const CAREER_IDS: Array[StringName] = [&"civil", &"commercial", &"religious", &"martial"]
const SHARED_ASSIGNMENT_IDS: Array[StringName] = [
	&"boundary_stone",
	&"apprentice_indenture",
	&"debt_settlement",
	&"dowry_register",
	&"canal_levy",
	&"witness_deposition",
	&"market_stall_charter",
	&"household_registry",
]


func _load_catalog() -> ContentCatalog:
	var catalog := ContentCatalog.new()
	assert_bool(catalog.load_from_group_path("res://content/content_group.tres")).is_true()
	assert_int(ContentValidator.new().validate(catalog).size()).is_equal(0)
	return catalog


func _create_context(
	catalog: ContentCatalog, database: CampaignDB, career_id: StringName, suffix: String
) -> Dictionary:
	var career: CareerDef = catalog.careers[career_id]
	var starting_institution_id: String = str(career.metadata.get("starting_institution_id", ""))
	var institution_id: StringName = StringName(starting_institution_id)
	var institution: InstitutionDef = catalog.institutions[institution_id]
	var rng := SimRng.new()
	rng.seed_rng(1800 + CAREER_IDS.find(career_id))
	var clock := SimClock.new()
	var setup := CampaignSetup.new()
	assert_bool(setup.configure(database, catalog)).is_true()
	var options: Dictionary = {
		"campaign_id": "pr18-%s" % suffix,
		"actor_id": "scribe-%s" % suffix,
		"actor_name": "Uruk Scribe",
		"lineage_id": "lineage-%s" % suffix,
		"lineage_name": "Household of the Record",
		"career_id": "career-%s" % suffix,
		"career_def_id": str(career.id),
		"institution_id": "institution-%s" % suffix,
		"institution_def_id": str(institution.id),
		"era_id": "uruk",
		"origin_id": "city",
		"backstory_answers": {"household_trade": "grain", "first_lesson": "elder"},
		"rng_seed": 1800 + CAREER_IDS.find(career_id),
		"created_at": "pr18_test",
	}
	assert_bool(setup.initialize_campaign(rng, clock, options)).is_true()
	var context: Dictionary = options.duplicate(true)
	context["database"] = database
	context["catalog"] = catalog
	context["campaign_setup"] = setup
	context["rng"] = rng
	context["clock"] = clock
	context["era_def"] = catalog.eras[&"uruk"]
	context["career_def"] = career
	context["institution_def"] = institution
	return context


func _instantiate_desk() -> StorehouseDeskPresenter:
	var scene := load("res://src/ui/desk/storehouse_desk.tscn") as PackedScene
	assert_object(scene).is_not_null()
	return scene.instantiate() as StorehouseDeskPresenter


func test_all_era_one_assignments_use_pay_profiles_without_silver_stamp_grants() -> void:
	var catalog: ContentCatalog = _load_catalog()
	var era: EraDef = catalog.eras[&"uruk"]
	var pay_profiles: Dictionary = ActionValue.to_dictionary(era.metadata.get("pay_profiles", {}))
	var era_assignment_count: int = 0
	for assignment_id: StringName in catalog.assignments:
		var assignment: AssignmentDef = catalog.assignments.get(assignment_id)
		if assignment == null or not assignment.era_ids.has(&"uruk"):
			continue
		era_assignment_count += 1
		var profile_id: String = str(assignment.metadata.get("pay_profile", "")).strip_edges()
		assert_bool(not profile_id.is_empty()).is_true()
		assert_bool(pay_profiles.has(profile_id)).is_true()
		var stamp: Dictionary = ActionValue.to_dictionary(
			assignment.action_outcomes.get(&"stamp", {})
		)
		var official: Dictionary = ActionValue.to_dictionary(stamp.get("official", {}))
		var grant_value: Variant = official.get("grant_item", null)
		if grant_value is Dictionary:
			var grant: Dictionary = grant_value
			var item_id: String = str(grant.get("id", grant.get("item_id", "")))
			assert_bool(item_id != "silver_shekel").is_true()
		elif grant_value is Array:
			for grant_value_entry: Variant in grant_value:
				if not grant_value_entry is Dictionary:
					continue
				var grant_entry: Dictionary = grant_value_entry
				var item_id_entry: String = str(
					grant_entry.get("id", grant_entry.get("item_id", ""))
				)
				assert_bool(item_id_entry != "silver_shekel").is_true()
	assert_int(era_assignment_count).is_equal(20)


func test_shared_civic_docket_rotates_through_eight_assignments_for_all_careers() -> void:
	var catalog := _load_catalog()
	assert_int(catalog.assignments.size()).is_equal(20)
	for assignment_id: StringName in SHARED_ASSIGNMENT_IDS:
		var assignment: AssignmentDef = catalog.assignments.get(assignment_id)
		assert_object(assignment).is_not_null()
		if assignment == null:
			continue
		assert_bool(assignment.career_ids.is_empty()).is_true()
		assert_bool(assignment.institution_ids.is_empty()).is_true()
		assert_int(ActionValue.to_int(assignment.metadata.get("cooldown_periods", -1))).is_equal(2)
		(
			assert_bool(
				(
					assignment.precondition_expr
					in [
						"res_grain >= 1",
						"res_silver >= 1",
						"res_grain >= 1 and item_count_barley_rations >= 1",
					]
				)
			)
			. is_true()
		)
		assert_bool(assignment.metadata.has("pay_profile")).is_true()
		var profile_id: String = str(assignment.metadata.get("pay_profile", ""))
		assert_bool(profile_id in ["civic_mixed", "merchant_silver"]).is_true()
		var stamp_value: Variant = assignment.action_outcomes.get("stamp", {})
		assert_bool(stamp_value is Dictionary).is_true()
		if stamp_value is Dictionary:
			var stamp: Dictionary = stamp_value
			var official_value: Variant = stamp.get("official", {})
			assert_bool(official_value is Dictionary).is_true()
			if official_value is Dictionary:
				var official: Dictionary = official_value
				assert_bool(official.has("grant_item")).is_false()
		for action_id: StringName in assignment.action_outcomes:
			if action_id == &"stamp":
				continue
			var action_value: Variant = assignment.action_outcomes[action_id]
			if action_value is Dictionary:
				var action_dict: Dictionary = action_value
				var other_official_value: Variant = action_dict.get("official", {})
				if other_official_value is Dictionary:
					var other_official: Dictionary = other_official_value
					assert_bool(other_official.has("grant_item")).is_false()

	var database := CampaignDB.new()
	assert_bool(database.open_database(":memory:")).is_true()
	for career_index: int in CAREER_IDS.size():
		var career_id: StringName = CAREER_IDS[career_index]
		var suffix: String = "docket-%s" % str(career_id)
		var context: Dictionary = _create_context(catalog, database, career_id, suffix)
		var career_engine := CareerEngine.new()
		assert_bool(career_engine.configure(database, catalog)).is_true()
		var docket_service := DocketService.new()
		assert_bool(docket_service.configure(database, catalog, career_engine)).is_true()
		var campaign_id: String = str(context["campaign_id"])
		var career_record_id: String = str(context["career_id"])
		var institution_id: String = str(context["institution_id"])
		var draw_context: Dictionary = {
			"campaign_id": campaign_id,
			"current_location_id":
			database._get_current_location(campaign_id, str(context["actor_id"])),
			"res_grain": 20,
			"res_silver": 20,
		}
		var seen: Dictionary = {}
		for period_index: int in range(8):
			var docket: Array[StringName] = docket_service.get_current_docket(
				campaign_id, career_record_id, &"uruk", institution_id, draw_context
			)
			for drawn_id: StringName in docket:
				if SHARED_ASSIGNMENT_IDS.has(drawn_id):
					seen[str(drawn_id)] = true
			if period_index < 7:
				(
					assert_bool(
						docket_service.advance_period(
							campaign_id, career_record_id, &"uruk", institution_id, draw_context
						)
					)
					. is_true()
				)
		assert_int(seen.size()).is_greater_equal(6)
	assert_bool(database.close_database()).is_true()


func test_assignment_card_opens_cuneiform_dialogue_and_stamp_grants_shekel() -> void:
	var catalog := _load_catalog()
	catalog.eras[&"uruk"] = catalog.eras[&"uruk"].duplicate(true) as EraDef
	catalog.eras[&"uruk"].metadata["dynamic_slip_slots"] = 0
	var database := CampaignDB.new()
	assert_bool(database.open_database(":memory:")).is_true()
	var context: Dictionary = _create_context(catalog, database, &"civil", "dialogue")
	var desk := _instantiate_desk()
	add_child(desk)
	await get_tree().process_frame
	assert_bool(desk.configure(context)).is_true()
	var selected_id: StringName = &""
	for assignment_id: StringName in SHARED_ASSIGNMENT_IDS:
		var assignment: AssignmentDef = catalog.assignments.get(assignment_id)
		if (
			assignment != null
			and assignment.size == &"slip"
			and desk.get_assignment_card(assignment_id) != null
		):
			selected_id = assignment_id
			break
	assert_bool(selected_id != &"").is_true()
	var card: DocketCard = desk.get_assignment_card(selected_id)
	assert_object(card).is_not_null()
	var card_data_value: Variant = card.card_data
	assert_bool(card_data_value is DocketCardData).is_true()
	if not card_data_value is DocketCardData:
		return
	var card_data: DocketCardData = card_data_value
	assert_bool(card_data.subtitle.contains("Pay:")).is_true()
	card.card_clicked.emit(card)
	await get_tree().process_frame
	var modal: AssignmentDialogueModal = desk._assignment_dialogue_modal
	assert_object(modal).is_not_null()
	if modal == null:
		desk.queue_free()
		database.close_database()
		await get_tree().process_frame
		return
	var tablet: Label = modal.get_node("%TabletBody") as Label
	assert_bool(tablet.text.contains("𒁹")).is_true()
	assert_bool(tablet.text.contains("𒐈")).is_true()
	var tablet_font: Font = tablet.get_theme_font("font")
	var expected_font: Resource = load("res://assets/fonts/NotoSansCuneiform-Regular.ttf")
	assert_bool(tablet_font == expected_font).is_true()
	var stamp_button: Button = desk.get_assignment_action_button("stamp")
	assert_object(stamp_button).is_not_null()
	assert_bool(stamp_button.disabled).is_false()
	var inventory: InventoryService = desk._resolver.get_inventory_service()
	var campaign_id: String = str(context["campaign_id"])
	var career_record_id: String = str(context["career_id"])
	var before_count: int = inventory.item_count(campaign_id, career_record_id, &"silver_shekel")
	stamp_button.pressed.emit()
	await get_tree().process_frame
	var after_count: int = inventory.item_count(campaign_id, career_record_id, &"silver_shekel")
	assert_int(after_count).is_greater(before_count)
	assert_bool(desk._assignment_dialogue_modal == null).is_true()
	desk.queue_free()
	await get_tree().process_frame
	assert_bool(database.close_database()).is_true()
	assert_int(Node.get_orphan_node_ids().size()).is_equal(0)


func test_resolved_challenge_is_archived_and_deleted_rows_are_freed() -> void:
	var catalog := _load_catalog()
	var database := CampaignDB.new()
	assert_bool(database.open_database(":memory:")).is_true()
	var context: Dictionary = _create_context(catalog, database, &"civil", "challenge")
	var desk := _instantiate_desk()
	add_child(desk)
	await get_tree().process_frame
	assert_bool(desk.configure(context)).is_true()
	var challenge_id := "pr18-challenge-row"
	(
		assert_bool(
			(
				database
				. execute(
					"""INSERT INTO challenges(
				id, campaign_id, actor_id, source_work_record_id, status, resolution,
				created_tick, institution_id, conditions_json, payload_json
			) VALUES (?, ?, ?, NULL, 'open', '', 0, ?, '[]', ?);""",
					[
						challenge_id,
						str(context["campaign_id"]),
						str(context["actor_id"]),
						str(context["institution_id"]),
						JSON.stringify({"definition_id": "storehouse_dispute"}),
					]
				)
			)
		)
		. is_true()
	)
	desk._refresh_challenges()
	await get_tree().process_frame
	var card: DocketCard = desk.get_challenge_card(challenge_id)
	assert_object(card).is_not_null()
	assert_bool(card.get_parent() == desk._challenge_hand).is_true()
	(
		assert_bool(
			(
				database
				. execute(
					"""UPDATE challenges SET status = 'resolved', resolution = 'settled'
				WHERE campaign_id = ? AND id = ?;""",
					[str(context["campaign_id"]), challenge_id]
				)
			)
		)
		. is_true()
	)
	desk._refresh_challenges()
	await get_tree().create_timer(0.25).timeout
	assert_bool(card.get_parent() == desk._challenge_archive).is_true()
	assert_bool(card.get_parent() != desk._challenge_hand).is_true()
	assert_bool(card.get_parent() != desk._challenge_slot).is_true()
	assert_bool(card.undraggable).is_true()
	(
		assert_bool(
			database.execute(
				"""DELETE FROM challenges WHERE campaign_id = ? AND id = ?;""",
				[str(context["campaign_id"]), challenge_id]
			)
		)
		. is_true()
	)
	desk._refresh_challenges()
	await get_tree().process_frame
	assert_bool(desk.get_challenge_card(challenge_id) == null).is_true()
	assert_bool(is_instance_valid(card)).is_false()
	desk.queue_free()
	await get_tree().process_frame
	assert_bool(database.close_database()).is_true()
	assert_int(Node.get_orphan_node_ids().size()).is_equal(0)
