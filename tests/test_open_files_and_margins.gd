extends GdUnitTestSuite


func _load_catalog() -> ContentCatalog:
	var catalog: ContentCatalog = ContentCatalog.new()
	assert_bool(catalog.load_from_group_path("res://content/content_group.tres")).is_true()
	var errors: PackedStringArray = ContentValidator.new().validate(catalog)
	assert_int(errors.size()).is_equal(0)
	return catalog


func _create_campaign(
	database: CampaignDB, catalog: ContentCatalog, campaign_id: String
) -> Dictionary:
	var rng: SimRng = SimRng.new()
	var clock: SimClock = SimClock.new()
	var career_definition: CareerDef = catalog.careers[&"civil"]
	var institution_definition: InstitutionDef = catalog.institutions[&"storehouse"]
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
		"created_at": "open_file_test",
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
		"setup": setup,
	}


func _make_boundary_commission(assignment: AssignmentDef, deadline: int = 3) -> void:
	assignment.size = &"commission"
	assignment.deadline_periods = deadline
	assignment.beats = [
		{
			"id": "hear_petitioner",
			"label": "Hear the petitioner",
			"beat_kind": "dialogue",
			"grants_pieces": ["petition_copy"],
			"grants_flags": {"petitioner_spoken": true},
		},
		{
			"id": "find_witness",
			"label": "Find the second witness",
			"beat_kind": "dialogue",
			"location_id": "outer_village",
			"requires_expr": "piece_petition_copy == true && file_flag_petitioner_spoken == true",
			"grants_pieces": ["witness_mark"],
			"grants_flags": {"witness_located": true},
		},
	]


func _set_current_docket(
	database: CampaignDB,
	career_engine: CareerEngine,
	campaign_id: String,
	career_id: String,
	institution_id: String,
	assignment_id: StringName
) -> void:
	var career: Dictionary = career_engine.get_career(campaign_id, career_id)
	var state: Dictionary = ActionValue.to_dictionary(career.get("career_state", {}))
	state["current_docket"] = [str(assignment_id)]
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


func _advance_period(
	resolver: ActionResolver, options: Dictionary, amount: int = 1
) -> ResolutionResult:
	var clock: SimClock = options["clock"]
	var command: ActionCommand = ActionCommand.new()
	command.command_id = "open-file-period-%s-%d" % [str(options["campaign_id"]), clock.tick]
	command.actor_id = str(options["actor_id"])
	command.action_type = &"advance_period"
	command.issued_tick = clock.tick
	command.payload = {
		"campaign_id": str(options["campaign_id"]),
		"career_id": str(options["career_id"]),
		"era_id": "uruk",
		"institution_id": str(options["institution_id"]),
		"amount": amount,
	}
	return resolver.advance_period(command)


func _margin_option(preview: Dictionary, margin_id: String) -> Dictionary:
	var value: Variant = preview.get("margin_options", [])
	if not value is Array:
		return {}
	for item: Variant in value:
		if item is Dictionary:
			var margin: Dictionary = item
			if str(margin.get("id", "")) == margin_id:
				return margin
	return {}


func _ensure_grain(database: CampaignDB, campaign_id: String, institution_id: String) -> void:
	var rows: Array[Dictionary] = (
		database
		. query(
			"""SELECT id FROM institutional_resources
		WHERE campaign_id = ? AND institution_id = ? AND resource_key = 'grain';""",
			[campaign_id, institution_id]
		)
	)
	if rows.is_empty():
		(
			assert_bool(
				(
					database
					. execute(
						"""INSERT INTO institutional_resources(
				id, campaign_id, institution_id, resource_key, quantity, resource_payload_json
				) VALUES (?, ?, ?, 'grain', 20, '{}');""",
						[campaign_id + "-grain", campaign_id, institution_id]
					)
				)
			)
			. is_true()
		)
	else:
		(
			assert_bool(
				(
					database
					. execute(
						"""UPDATE institutional_resources SET quantity = 20
				WHERE campaign_id = ? AND institution_id = ? AND resource_key = 'grain';""",
						[campaign_id, institution_id]
					)
				)
			)
			. is_true()
		)


func test_docket_mix_deals_two_slips_one_errand_and_one_commission() -> void:
	var catalog: ContentCatalog = _load_catalog()
	var commission: AssignmentDef = catalog.assignments[&"boundary_stone"]
	_make_boundary_commission(commission)
	var errand: AssignmentDef = catalog.assignments[&"missing_witness"]
	errand.size = &"errand"
	errand.deadline_periods = 2
	errand.beats = [
		{
			"id": "hear_petitioner",
			"label": "Hear the petitioner",
			"beat_kind": "dialogue",
			"grants_pieces": ["petition_copy"],
		}
	]
	var database: CampaignDB = CampaignDB.new()
	assert_bool(database.open_database()).is_true()
	var options: Dictionary = _create_campaign(database, catalog, "open-file-mix")
	var rng: SimRng = options["rng"]
	var clock: SimClock = options["clock"]
	var resolver: ActionResolver = ActionResolver.new()
	assert_bool(resolver.configure(database, catalog, rng, clock)).is_true()
	var docket: Array[StringName] = resolver.get_assignment_docket(
		str(options["campaign_id"]),
		str(options["career_id"]),
		&"uruk",
		str(options["actor_id"]),
		str(options["institution_id"])
	)
	assert_int(docket.size()).is_equal(4)
	var size_counts: Dictionary = {"slip": 0, "errand": 0, "commission": 0}
	for assignment_id: StringName in docket:
		var assignment: AssignmentDef = catalog.assignments[assignment_id]
		size_counts[str(assignment.size)] = (
			ActionValue.to_int(size_counts.get(str(assignment.size), 0)) + 1
		)
	assert_int(size_counts["slip"]).is_equal(2)
	assert_int(size_counts["errand"]).is_equal(1)
	assert_int(size_counts["commission"]).is_equal(1)
	assert_bool(database.close_database()).is_true()


func test_open_file_beats_are_location_and_piece_gated_and_survive_period_advance() -> void:
	var catalog: ContentCatalog = _load_catalog()
	var assignment: AssignmentDef = catalog.assignments[&"boundary_stone"]
	_make_boundary_commission(assignment)
	var database: CampaignDB = CampaignDB.new()
	assert_bool(database.open_database()).is_true()
	var options: Dictionary = _create_campaign(database, catalog, "open-file-beats")
	var campaign_id: String = str(options["campaign_id"])
	var career_id: String = str(options["career_id"])
	var institution_id: String = str(options["institution_id"])
	var career_engine: CareerEngine = options["career_engine"]
	var rng: SimRng = options["rng"]
	var clock: SimClock = options["clock"]
	_set_current_docket(
		database, career_engine, campaign_id, career_id, institution_id, assignment.id
	)
	var resolver: ActionResolver = ActionResolver.new()
	assert_bool(resolver.configure(database, catalog, rng, clock)).is_true()
	var service: OpenFileService = resolver.get_open_file_service()
	var opened: Dictionary = service.accept_open_file(campaign_id, career_id, assignment.id)
	assert_bool(opened.is_empty()).is_false()
	assert_int(ActionValue.to_int(opened.get("remaining_periods", 0))).is_equal(3)

	var storehouse_context: Dictionary = resolver._context_builder.build_context(
		campaign_id, career_id, &"uruk", str(options["actor_id"]), institution_id
	)
	(
		assert_bool(
			service.complete_beat(
				campaign_id, career_id, assignment.id, "find_witness", storehouse_context
			)
		)
		. is_false()
	)
	(
		assert_bool(
			service.complete_beat(
				campaign_id, career_id, assignment.id, "hear_petitioner", storehouse_context
			)
		)
		. is_true()
	)
	(
		assert_bool(
			service.complete_beat(
				campaign_id, career_id, assignment.id, "find_witness", storehouse_context
			)
		)
		. is_false()
	)
	var arrived_context: Dictionary = storehouse_context.duplicate(true)
	arrived_context["current_location_id"] = "outer_village"
	(
		assert_bool(
			service.complete_beat(
				campaign_id, career_id, assignment.id, "find_witness", arrived_context
			)
		)
		. is_true()
	)

	var advanced: ResolutionResult = _advance_period(resolver, options)
	assert_bool(advanced.accepted).is_true()
	var open_file: Dictionary = service.get_open_file(campaign_id, career_id, assignment.id)
	assert_int(ActionValue.to_int(open_file.get("remaining_periods", 0))).is_equal(2)
	var injected: Dictionary = resolver._context_builder.build_context(
		campaign_id, career_id, &"uruk", str(options["actor_id"]), institution_id
	)
	assert_bool(ActionValue.to_bool(injected.get("piece_petition_copy", false))).is_true()
	assert_bool(ActionValue.to_bool(injected.get("file_flag_petitioner_spoken", false))).is_true()
	assert_bool(ActionValue.to_bool(injected.get("beat_complete_hear_petitioner", false))).is_true()
	injected["current_location_id"] = "outer_village"
	(
		assert_bool(
			service.complete_beat(campaign_id, career_id, assignment.id, "find_witness", injected)
		)
		. is_true()
	)
	assert_bool(service.is_ready_to_resolve(campaign_id, career_id, assignment.id)).is_true()
	assert_bool(database.close_database()).is_true()


func test_expired_open_file_creates_negligence_record_and_grudge() -> void:
	var catalog: ContentCatalog = _load_catalog()
	var assignment: AssignmentDef = catalog.assignments[&"boundary_stone"]
	_make_boundary_commission(assignment, 1)
	var database: CampaignDB = CampaignDB.new()
	assert_bool(database.open_database()).is_true()
	var options: Dictionary = _create_campaign(database, catalog, "open-file-expired")
	var campaign_id: String = str(options["campaign_id"])
	var career_id: String = str(options["career_id"])
	var institution_id: String = str(options["institution_id"])
	var career_engine: CareerEngine = options["career_engine"]
	var rng: SimRng = options["rng"]
	var clock: SimClock = options["clock"]
	_set_current_docket(
		database, career_engine, campaign_id, career_id, institution_id, assignment.id
	)
	var resolver: ActionResolver = ActionResolver.new()
	assert_bool(resolver.configure(database, catalog, rng, clock)).is_true()
	var service: OpenFileService = resolver.get_open_file_service()
	(
		assert_bool(service.accept_open_file(campaign_id, career_id, assignment.id).is_empty())
		. is_false()
	)
	var advanced: ResolutionResult = _advance_period(resolver, options)
	assert_bool(advanced.accepted).is_true()
	assert_int(service.get_open_files(campaign_id, career_id).size()).is_equal(0)
	var records: Array[Dictionary] = (
		database
		. query(
			"""SELECT outcome, document_type, payload_json FROM work_records
		WHERE campaign_id = ? AND document_type = 'negligence_notice';""",
			[campaign_id]
		)
	)
	assert_int(records.size()).is_equal(1)
	assert_str(str(records[0].get("outcome", ""))).is_equal("expired")
	var ledger_rows: Array[Dictionary] = database.query(
		"""SELECT event_kind, grudge_weight FROM grudge_ledger WHERE campaign_id = ?;""",
		[campaign_id]
	)
	assert_int(ledger_rows.size()).is_equal(1)
	assert_str(str(ledger_rows[0].get("event_kind", ""))).is_equal("open_file_negligence")
	assert_int(ActionValue.to_int(ledger_rows[0].get("grudge_weight", 0))).is_equal(1)
	(
		assert_int(database.get_grudge_ledger_repository().get_cumulative_audit_heat(campaign_id))
		. is_equal(1)
	)
	assert_bool(database.close_database()).is_true()


func test_save_manager_round_trips_mid_commission_open_file() -> void:
	var catalog: ContentCatalog = _load_catalog()
	var assignment: AssignmentDef = catalog.assignments[&"boundary_stone"]
	_make_boundary_commission(assignment, 3)
	var campaign_id: String = "open-file-save-roundtrip"
	var save_path: String = ProjectSettings.globalize_path(
		SaveManager.SAVE_DIRECTORY.path_join(campaign_id + ".sqlite")
	)
	if FileAccess.file_exists(save_path):
		assert_bool(DirAccess.remove_absolute(save_path) == OK).is_true()
	var manager: SaveManager = SaveManager.new()
	var database: CampaignDB = manager.prepare_new_campaign()
	assert_object(database).is_not_null()
	var options: Dictionary = _create_campaign(database, catalog, campaign_id)
	var career_engine: CareerEngine = options["career_engine"]
	_set_current_docket(
		database,
		career_engine,
		campaign_id,
		str(options["career_id"]),
		str(options["institution_id"]),
		assignment.id
	)
	var service: OpenFileService = OpenFileService.new()
	assert_bool(service.configure(database, catalog, career_engine)).is_true()
	var opened: Dictionary = service.accept_open_file(
		campaign_id, str(options["career_id"]), assignment.id
	)
	assert_bool(opened.is_empty()).is_false()
	var actor_context: Dictionary = {
		"current_location_id": "storehouse",
		"era_id": "uruk",
		"institution_id": str(options["institution_id"]),
		"clock_tick": 0,
	}
	(
		assert_bool(
			service.complete_beat(
				campaign_id,
				str(options["career_id"]),
				assignment.id,
				"hear_petitioner",
				actor_context
			)
		)
		. is_true()
	)
	assert_bool(manager.finalize_new_campaign(campaign_id)).is_true()
	assert_bool(manager.close_database()).is_true()
	database = manager.load_campaign(campaign_id)
	assert_object(database).is_not_null()
	var restored_career_engine: CareerEngine = CareerEngine.new()
	assert_bool(restored_career_engine.configure(database, catalog)).is_true()
	var restored_service: OpenFileService = OpenFileService.new()
	assert_bool(restored_service.configure(database, catalog, restored_career_engine)).is_true()
	var restored: Dictionary = restored_service.get_open_file(
		campaign_id, str(options["career_id"]), assignment.id
	)
	assert_bool(restored.is_empty()).is_false()
	assert_int(ActionValue.to_int(restored.get("remaining_periods", 0))).is_equal(3)
	var collected_value: Variant = restored.get("collected_pieces", [])
	var collected: Array = collected_value if collected_value is Array else []
	assert_bool(collected.has("petition_copy")).is_true()
	assert_bool(manager.close_database()).is_true()
	if FileAccess.file_exists(save_path):
		assert_bool(DirAccess.remove_absolute(save_path) == OK).is_true()


func test_slip_margin_requires_skill_and_equipped_stylus_and_records_effects() -> void:
	var catalog: ContentCatalog = _load_catalog()
	var assignment: AssignmentDef = catalog.assignments[&"grain_reckoning"]
	var database: CampaignDB = CampaignDB.new()
	assert_bool(database.open_database()).is_true()
	var options: Dictionary = _create_campaign(database, catalog, "slip-margin")
	var campaign_id: String = str(options["campaign_id"])
	var career_id: String = str(options["career_id"])
	var institution_id: String = str(options["institution_id"])
	var rng: SimRng = options["rng"]
	var clock: SimClock = options["clock"]
	_ensure_grain(database, campaign_id, institution_id)
	var resolver: ActionResolver = ActionResolver.new()
	assert_bool(resolver.configure(database, catalog, rng, clock)).is_true()
	var career_engine: CareerEngine = CareerEngine.new()
	assert_bool(career_engine.configure(database, catalog)).is_true()
	(
		assert_bool(career_engine.apply_skill_deltas(campaign_id, career_id, {"accounting": -20}))
		. is_true()
	)
	var inventory: InventoryService = resolver.get_inventory_service()
	if inventory.is_equipped(campaign_id, career_id, &"reed_stylus_sharpened"):
		assert_bool(inventory.unequip(campaign_id, career_id, &"stylus")).is_true()
	assert_bool(inventory.has_item(campaign_id, career_id, &"reed_stylus_sharpened")).is_true()
	(
		assert_bool(career_engine.apply_skill_deltas(campaign_id, career_id, {"accounting": 5}))
		. is_true()
	)
	var gear_locked_preview: Dictionary = resolver.preview_assignment_actions(
		campaign_id, career_id, str(options["actor_id"]), &"uruk", institution_id, assignment.id
	)
	(
		assert_bool(
			ActionValue.to_bool(
				_margin_option(gear_locked_preview, "quiet_recount").get("available", false)
			)
		)
		. is_false()
	)
	var inventory_state: Dictionary = inventory.get_inventory(campaign_id, career_id)
	var bag_value: Variant = inventory_state.get("bag", [])
	var bag: Array = bag_value if bag_value is Array else []
	var stylus_slot: int = -1
	for index: int in bag.size():
		var stack_value: Variant = bag[index]
		if stack_value is Dictionary:
			var stack: Dictionary = stack_value
			if str(stack.get("id", "")) == "reed_stylus_sharpened":
				stylus_slot = index
				break
	assert_int(stylus_slot).is_greater_equal(0)
	assert_bool(inventory.equip(campaign_id, career_id, stylus_slot)).is_true()
	assert_bool(inventory.is_equipped(campaign_id, career_id, &"reed_stylus_sharpened")).is_true()
	var equipped_context: Dictionary = resolver._context_builder.build_context(
		campaign_id, career_id, &"uruk", str(options["actor_id"]), institution_id
	)
	assert_int(ActionValue.to_int(equipped_context.get("skill_accounting", 0))).is_greater_equal(3)
	(
		assert_bool(
			ActionValue.to_bool(equipped_context.get("item_equipped_reed_stylus_sharpened", false))
		)
		. is_true()
	)
	var margin_condition: Dictionary = ConditionEvaluator.new().evaluate_boolean(
		str(assignment.margin_options[0].get("requires_expr", "")), equipped_context
	)
	assert_bool(ActionValue.to_bool(margin_condition.get("ok", false))).is_true()
	assert_bool(ActionValue.to_bool(margin_condition.get("value", false))).is_true()
	var available_preview: Dictionary = resolver.preview_assignment_actions(
		campaign_id, career_id, str(options["actor_id"]), &"uruk", institution_id, assignment.id
	)
	(
		assert_bool(
			ActionValue.to_bool(
				_margin_option(available_preview, "quiet_recount").get("available", false)
			)
		)
		. is_true()
	)
	_set_current_docket(
		database, career_engine, campaign_id, career_id, institution_id, assignment.id
	)
	var command: ActionCommand = ActionCommand.new()
	command.command_id = "slip-margin-resolve"
	command.actor_id = str(options["actor_id"])
	command.action_type = &"resolve_assignment"
	command.issued_tick = clock.tick
	command.payload = {
		"campaign_id": campaign_id,
		"career_id": career_id,
		"assignment_id": str(assignment.id),
		"era_id": "uruk",
		"institution_id": institution_id,
		"action_type": "stamp",
		"is_forged": false,
		"has_authority": false,
		"document_type": "ration_ledger",
		"subject": assignment.display_name,
		"margin_id": "quiet_recount",
	}
	var result: ResolutionResult = resolver.resolve_assignment(command)
	print("SLIP_MARGIN_RESOLVE: ", result.result_code, " / ", result.message)
	assert_bool(result.accepted).is_true()
	var record_rows: Array[Dictionary] = database.query(
		"SELECT payload_json FROM work_records WHERE campaign_id = ? AND id = ?;",
		[campaign_id, command.command_id]
	)
	assert_int(record_rows.size()).is_equal(1)
	var payload_value: Variant = JSON.parse_string(str(record_rows[0].get("payload_json", "{}")))
	assert_bool(payload_value is Dictionary).is_true()
	var record_payload: Dictionary = payload_value if payload_value is Dictionary else {}
	assert_str(str(record_payload.get("margin_id", ""))).is_equal("quiet_recount")
	var consequence_tags_value: Variant = record_payload.get("record_tags", [])
	var consequence_tags: Array = consequence_tags_value if consequence_tags_value is Array else []
	assert_bool(consequence_tags.has("margin:quiet_recount")).is_true()
	var consequences: Dictionary = ActionValue.to_dictionary(record_payload.get("consequences", {}))
	assert_float(ActionValue.to_float(consequences.get("exposure_risk_delta", 0.0))).is_equal(-0.10)
	assert_bool(database.close_database()).is_true()
	var orphan_ids: PackedInt64Array = Node.get_orphan_node_ids()
	for orphan_id: int in orphan_ids:
		var orphan_object: Object = instance_from_id(orphan_id)
		if orphan_object is Node:
			var orphan_node: Node = orphan_object
			print(
				"OPEN_FILE_MARGIN_ORPHAN: ",
				orphan_id,
				" | ",
				orphan_node.get_class(),
				" | ",
				orphan_node.name
			)
	assert_int(orphan_ids.size()).is_equal(0)
