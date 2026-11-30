extends GdUnitTestSuite


func _catalog() -> ContentCatalog:
	var catalog: ContentCatalog = ContentCatalog.new()
	assert_bool(catalog.load_from_group_path("res://content/content_group.tres")).is_true()
	assert_int(ContentValidator.new().validate(catalog).size()).is_equal(0)
	return catalog


func _setup_campaign(
	database: CampaignDB, catalog: ContentCatalog, campaign_id: String
) -> Dictionary:
	assert_bool(database.create_campaign(campaign_id, "pacing-test", 101)).is_true()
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
	(
		assert_bool(
			database.execute(
				"INSERT INTO schema_meta(meta_key, meta_value) VALUES (?, ?);",
				["campaign_era:" + campaign_id, "uruk"]
			)
		)
		. is_true()
	)
	var world_engine: WorldEngine = WorldEngine.new()
	assert_bool(world_engine.configure(database, catalog)).is_true()
	var institution_id: String = "institution-" + campaign_id
	(
		assert_bool(
			world_engine.create_institution(campaign_id, institution_id, &"storehouse", &"uruk")
		)
		. is_true()
	)
	var inventory: InventoryService = InventoryService.new()
	assert_bool(inventory.configure(database, catalog)).is_true()
	var starter: Variant = catalog.eras[&"uruk"].metadata.get("starting_items", [])
	(
		assert_bool(
			inventory.initialize_starter(
				campaign_id, career_id, catalog.careers[&"civil"], false, starter
			)
		)
		. is_true()
	)
	return {
		"actor_id": actor_id,
		"career_id": career_id,
		"institution_id": institution_id,
		"career_engine": career_engine,
		"world_engine": world_engine,
		"inventory": inventory,
	}


func test_calendar_career_curve_and_grace_metadata() -> void:
	var catalog: ContentCatalog = _catalog()
	var era: EraDef = catalog.eras[&"uruk"]
	assert_int(ActionValue.to_int(era.metadata.get("periods_per_year", 0))).is_equal(4)
	assert_str(CalendarFormatter.format_period(0, era.metadata)).is_equal(
		"Year 1 · Inundation (Period 1)"
	)
	assert_str(CalendarFormatter.format_period(3, era.metadata)).is_equal(
		"Year 1 · Annual Reckoning (Period 4)"
	)
	assert_str(CalendarFormatter.format_period(4, era.metadata)).is_equal(
		"Year 2 · Inundation (Period 5)"
	)
	var thresholds: Array[int] = [0, 120, 340, 700, 1200]
	for career_id: StringName in [&"civil", &"commercial", &"martial", &"religious"]:
		var career: CareerDef = catalog.careers[career_id]
		assert_int(career.ranks.size()).is_equal(5)
		for rank_index: int in thresholds.size():
			assert_int(ActionValue.to_int(career.ranks[rank_index].get("min_xp", -1))).is_equal(
				thresholds[rank_index]
			)
		assert_int(ActionValue.to_int(career.metadata.get("starting_skill_points", 0))).is_equal(1)
		assert_int(ActionValue.to_int(career.metadata.get("skill_points_per_rank", 0))).is_equal(2)
		assert_int(ActionValue.to_int(career.metadata.get("retirement_min_periods", 0))).is_equal(
			60
		)
	var high_audit: ChallengeDef = catalog.challenges[&"high_audit"]
	assert_int(ActionValue.to_int(high_audit.metadata.get("minimum_trigger_period", 0))).is_equal(
		10
	)
	assert_int(ActionValue.to_int(high_audit.metadata.get("minimum_record_count", 0))).is_equal(24)
	assert_int(ActionValue.to_int(high_audit.metadata.get("repeat_cooldown_periods", 0))).is_equal(
		10
	)
	var epic: EpicDef = catalog.epics[&"storehouse_reckoning"]
	assert_bool(epic.start_condition_expr.contains("clock_period >= 24")).is_true()
	assert_bool(epic.start_condition_expr.contains("rank_value >= 4")).is_true()
	var ration: ItemDef = catalog.items[&"barley_rations"]
	assert_str(str(ration.item_kind)).is_equal("consumable")
	assert_int(ration.max_stack).is_equal(10)
	var muster: AssignmentDef = catalog.assignments[&"muster_tablet"]
	assert_str(str(muster.metadata.get("document_type", ""))).is_equal("clay_muster_bulla")


func _append_honest_record(
	career_engine: CareerEngine,
	campaign_id: String,
	actor_id: String,
	institution_id: String,
	index: int,
	period: int
) -> bool:
	return (
		career_engine
		. append_work_record(
			{
				"campaign_id": campaign_id,
				"actor_id": actor_id,
				"institution_id": institution_id,
				"document_type": "grain_ledger",
				"subject": "Honest period record %d" % index,
				"outcome": "entered",
				"consequence": "The measure is entered without alteration.",
				"created_tick": index,
				"source_work_record_id": "",
				"is_forged": false,
				"action_type": "stamp",
				"payload": {"assignment_id": "grain_reckoning", "action_type": "stamp"},
				"consequences": {"record_tags": []},
				"record_id": "honest-epic-record-%d" % index,
				"era_id": "uruk",
				"created_period": period,
			}
		)
	)


func test_pay_profiles_and_ration_appeal_resolve_end_to_end() -> void:
	var catalog: ContentCatalog = _catalog()
	var database: CampaignDB = CampaignDB.new()
	assert_bool(database.open_database()).is_true()
	var campaign_id: String = "pay-profile-test"
	var setup: Dictionary = _setup_campaign(database, catalog, campaign_id)
	var career_id: String = str(setup["career_id"])
	var actor_id: String = str(setup["actor_id"])
	var institution_id: String = str(setup["institution_id"])
	var inventory: InventoryService = setup["inventory"]
	var era: EraDef = catalog.eras[&"uruk"]
	var silver_before: int = inventory.item_count(campaign_id, career_id, &"silver_shekel")
	var rations_before: int = inventory.item_count(campaign_id, career_id, &"barley_rations")
	var storehouse: AssignmentDef = catalog.assignments[&"grain_reckoning"]
	assert_str(PayProfileHelper.compensation_label(era, storehouse)).is_equal("Pay: Rations")
	(
		assert_bool(
			PayProfileHelper.apply(era, storehouse, &"stamp", inventory, campaign_id, career_id)
		)
		. is_true()
	)
	assert_int(inventory.item_count(campaign_id, career_id, &"silver_shekel")).is_equal(
		silver_before
	)
	assert_int(inventory.item_count(campaign_id, career_id, &"barley_rations")).is_equal(
		rations_before + 1
	)
	var merchant: AssignmentDef = catalog.assignments[&"market_stall_charter"]
	assert_str(PayProfileHelper.compensation_label(era, merchant)).is_equal("Pay: Silver")
	(
		assert_bool(
			PayProfileHelper.apply(era, merchant, &"stamp", inventory, campaign_id, career_id)
		)
		. is_true()
	)
	assert_int(inventory.item_count(campaign_id, career_id, &"silver_shekel")).is_equal(
		silver_before + 2
	)
	assert_int(inventory.item_count(campaign_id, career_id, &"barley_rations")).is_equal(
		rations_before + 1
	)
	var civic: AssignmentDef = catalog.assignments[&"canal_levy"]
	assert_str(PayProfileHelper.compensation_label(era, civic)).is_equal("Pay: Mixed")
	civic.metadata["silver_delta"] = 1
	civic.metadata["ration_delta"] = 1
	(
		assert_bool(PayProfileHelper.apply(era, civic, &"stamp", inventory, campaign_id, career_id))
		. is_true()
	)
	assert_int(inventory.item_count(campaign_id, career_id, &"silver_shekel")).is_equal(
		silver_before + 4
	)
	civic.metadata.erase("silver_delta")
	var world_engine: WorldEngine = setup["world_engine"]
	(
		assert_bool(world_engine.apply_resource_deltas(campaign_id, institution_id, {"grain": 5}))
		. is_true()
	)
	assert_bool(inventory.add_item(campaign_id, career_id, &"barley_rations", 1)).is_true()
	for assignment_key: Variant in catalog.assignments.keys():
		if StringName(str(assignment_key)) != &"ration_appeal":
			catalog.assignments.erase(StringName(str(assignment_key)))
	var rng: SimRng = SimRng.new()
	rng.seed_rng(41)
	var clock: SimClock = SimClock.new()
	var resolver: ActionResolver = ActionResolver.new()
	assert_bool(resolver.configure(database, catalog, rng, clock)).is_true()
	var context_builder: ActionContextBuilder = ActionContextBuilder.new()
	var career_engine: CareerEngine = setup["career_engine"]
	(
		assert_bool(
			context_builder.configure(
				database,
				catalog,
				career_engine,
				clock,
				resolver.get_skill_ability_service(),
				resolver.get_inventory_service()
			)
		)
		. is_true()
	)
	var context: Dictionary = context_builder.build_context(
		campaign_id, career_id, &"uruk", actor_id, institution_id
	)
	assert_bool(ActionValue.to_bool(context.get("has_item_barley_rations", false))).is_true()
	assert_int(ActionValue.to_int(context.get("item_count_barley_rations", 0))).is_equal(3)
	var appeal: AssignmentDef = catalog.assignments[&"ration_appeal"]
	var condition: Dictionary = ConditionEvaluator.new().evaluate_boolean(
		appeal.precondition_expr, context
	)
	assert_bool(ActionValue.to_bool(condition.get("ok", false))).is_true()
	assert_bool(ActionValue.to_bool(condition.get("value", false))).is_true()
	var career_rows: Array[Dictionary] = database.query(
		"SELECT career_state_json FROM careers WHERE campaign_id = ? AND id = ?;",
		[campaign_id, career_id]
	)
	var state_value: Variant = JSON.parse_string(str(career_rows[0].get("career_state_json", "{}")))
	var career_state: Dictionary = state_value if state_value is Dictionary else {}
	career_state["current_docket"] = ["ration_appeal"]
	career_state["docket_period"] = database._get_campaign_period(campaign_id)
	career_state["docket_era_id"] = "uruk"
	career_state["docket_institution_id"] = institution_id
	career_state["docket_location_id"] = str(context.get("current_location_id", ""))
	(
		assert_bool(
			database.execute(
				"UPDATE careers SET career_state_json = ? WHERE campaign_id = ? AND id = ?;",
				[JSON.stringify(career_state), campaign_id, career_id]
			)
		)
		. is_true()
	)
	(
		assert_bool(
			(
				resolver
				. get_assignment_docket(campaign_id, career_id, &"uruk", actor_id, institution_id)
				. has(&"ration_appeal")
			)
		)
		. is_true()
	)
	var ration_count_before: int = inventory.item_count(campaign_id, career_id, &"barley_rations")
	var silver_count_before: int = inventory.item_count(campaign_id, career_id, &"silver_shekel")
	var command: ActionCommand = ActionCommand.new()
	command.command_id = "resolve-ration-appeal"
	command.actor_id = actor_id
	command.action_type = &"resolve_assignment"
	command.issued_tick = clock.tick
	command.payload = {
		"campaign_id": campaign_id,
		"career_id": career_id,
		"assignment_id": "ration_appeal",
		"era_id": "uruk",
		"institution_id": institution_id,
		"action_type": "stamp",
		"is_forged": false,
		"document_type": "ration_petition",
		"subject": "Ration appeal",
	}
	assert_bool(resolver.resolve_assignment(command).accepted).is_true()
	assert_int(inventory.item_count(campaign_id, career_id, &"barley_rations")).is_equal(
		ration_count_before - 1
	)
	assert_int(inventory.item_count(campaign_id, career_id, &"silver_shekel")).is_equal(
		silver_count_before + 1
	)
	resolver.dispose()
	assert_bool(database.close_database()).is_true()


func test_caravan_and_festival_use_pay_profile_without_silver_double_dipping() -> void:
	var catalog: ContentCatalog = _catalog()
	var database: CampaignDB = CampaignDB.new()
	assert_bool(database.open_database()).is_true()
	var campaign_id: String = "pay-profile-clean-assignments"
	var setup: Dictionary = _setup_campaign(database, catalog, campaign_id)
	var career_id: String = str(setup["career_id"])
	var inventory: InventoryService = setup["inventory"]
	var era: EraDef = catalog.eras[&"uruk"]
	var silver_before: int = inventory.item_count(campaign_id, career_id, &"silver_shekel")
	var rations_before: int = inventory.item_count(campaign_id, career_id, &"barley_rations")
	var caravan: AssignmentDef = catalog.assignments[&"caravan_credit"]
	var caravan_stamp: Dictionary = ActionValue.to_dictionary(
		caravan.action_outcomes.get(&"stamp", {})
	)
	var caravan_official: Dictionary = ActionValue.to_dictionary(caravan_stamp.get("official", {}))
	assert_bool(caravan_official.has("grant_item")).is_false()
	(
		assert_str(
			PayProfileHelper.preview_summary(era, caravan, &"stamp", caravan_stamp, catalog.items)
		)
		. is_equal("+2 Silver")
	)
	(
		assert_bool(
			PayProfileHelper.apply(era, caravan, &"stamp", inventory, campaign_id, career_id)
		)
		. is_true()
	)
	assert_int(inventory.item_count(campaign_id, career_id, &"silver_shekel")).is_equal(
		silver_before + 2
	)
	var festival: AssignmentDef = catalog.assignments[&"festival_offerings"]
	var festival_stamp: Dictionary = ActionValue.to_dictionary(
		festival.action_outcomes.get(&"stamp", {})
	)
	var festival_official: Dictionary = ActionValue.to_dictionary(
		festival_stamp.get("official", {})
	)
	assert_bool(festival_official.has("grant_item")).is_false()
	(
		assert_str(
			PayProfileHelper.preview_summary(era, festival, &"stamp", festival_stamp, catalog.items)
		)
		. is_equal("+1 Barley Rations")
	)
	(
		assert_bool(
			PayProfileHelper.apply(era, festival, &"stamp", inventory, campaign_id, career_id)
		)
		. is_true()
	)
	assert_int(inventory.item_count(campaign_id, career_id, &"silver_shekel")).is_equal(
		silver_before + 2
	)
	assert_int(inventory.item_count(campaign_id, career_id, &"barley_rations")).is_equal(
		rations_before + 1
	)
	assert_bool(database.close_database()).is_true()


func test_honest_final_rank_scribe_starts_and_advances_storehouse_epic() -> void:
	var catalog: ContentCatalog = _catalog()
	var database: CampaignDB = CampaignDB.new()
	assert_bool(database.open_database()).is_true()
	var campaign_id: String = "honest-storehouse-epic"
	var setup: Dictionary = _setup_campaign(database, catalog, campaign_id)
	var actor_id: String = str(setup["actor_id"])
	var career_id: String = str(setup["career_id"])
	var institution_id: String = str(setup["institution_id"])
	var career_engine: CareerEngine = setup["career_engine"]
	assert_bool(career_engine.add_xp(campaign_id, career_id, 1200)).is_true()
	for index: int in range(24):
		(
			assert_bool(
				_append_honest_record(
					career_engine, campaign_id, actor_id, institution_id, index, 24
				)
			)
			. is_true()
		)
	assert_bool(database._set_campaign_period(campaign_id, 24)).is_true()
	var clock: SimClock = SimClock.new()
	var builder: ActionContextBuilder = ActionContextBuilder.new()
	assert_bool(builder.configure(database, catalog, career_engine, clock)).is_true()
	var world_engine: WorldEngine = setup["world_engine"]
	var context: Dictionary = builder.build_context(
		campaign_id, career_id, &"uruk", actor_id, institution_id
	)
	assert_int(ActionValue.to_int(context.get("rank_value", 0))).is_equal(4)
	assert_int(ActionValue.to_int(context.get("forged_count", -1))).is_equal(0)
	assert_int(ActionValue.to_int(context.get("underworld_heat", 0))).is_equal(0)
	assert_int(ActionValue.to_int(context.get("outstanding_grudge_count", -1))).is_equal(0)
	var started: Array[String] = world_engine.evaluate_epic_starts(
		campaign_id, &"uruk", context, ""
	)
	assert_int(started.size()).is_equal(1)
	for index: int in range(24, 30):
		(
			assert_bool(
				_append_honest_record(
					career_engine, campaign_id, actor_id, institution_id, index, 32
				)
			)
			. is_true()
		)
	assert_bool(database._set_campaign_period(campaign_id, 32)).is_true()
	context = builder.build_context(campaign_id, career_id, &"uruk", actor_id, institution_id)
	assert_int(world_engine.advance_epics(campaign_id, context).size()).is_equal(1)
	for index: int in range(30, 36):
		(
			assert_bool(
				_append_honest_record(
					career_engine, campaign_id, actor_id, institution_id, index, 40
				)
			)
			. is_true()
		)
	assert_bool(database._set_campaign_period(campaign_id, 40)).is_true()
	context = builder.build_context(campaign_id, career_id, &"uruk", actor_id, institution_id)
	assert_int(world_engine.advance_epics(campaign_id, context).size()).is_equal(1)
	var epic_rows: Array[Dictionary] = database.query(
		"SELECT outcome FROM epics WHERE campaign_id = ?;", [campaign_id]
	)
	assert_int(epic_rows.size()).is_equal(1)
	assert_str(str(epic_rows[0].get("outcome", ""))).is_equal("completed")
	assert_bool(database.close_database()).is_true()


func test_ration_buff_survives_save_and_clears_on_advance() -> void:
	var catalog: ContentCatalog = _catalog()
	var campaign_id: String = "rations-persist"
	var manager: SaveManager = SaveManager.new()
	manager.delete_save(campaign_id)
	var database: CampaignDB = manager.prepare_new_campaign()
	assert_object(database).is_not_null()
	var setup: Dictionary = _setup_campaign(database, catalog, campaign_id)
	var actor_id: String = str(setup["actor_id"])
	var career_id: String = str(setup["career_id"])
	var institution_id: String = str(setup["institution_id"])
	var inventory: InventoryService = setup["inventory"]
	assert_bool(inventory.add_item(campaign_id, career_id, &"barley_rations", 2)).is_true()
	var rng: SimRng = SimRng.new()
	rng.seed_rng(101)
	var clock: SimClock = SimClock.new()
	var resolver: ActionResolver = ActionResolver.new()
	assert_bool(resolver.configure(database, catalog, rng, clock)).is_true()
	var command: ActionCommand = ActionCommand.new()
	command.command_id = "eat-ration-" + campaign_id
	command.actor_id = actor_id
	command.action_type = &"consume_item"
	command.issued_tick = clock.tick
	command.payload = {
		"campaign_id": campaign_id,
		"career_id": career_id,
		"item_id": "barley_rations",
		"amount": 1,
	}
	assert_bool(resolver.consume_item(command).accepted).is_true()
	assert_int(inventory.item_count(campaign_id, career_id, &"barley_rations")).is_equal(1)
	var context_builder: ActionContextBuilder = ActionContextBuilder.new()
	var career_engine: CareerEngine = CareerEngine.new()
	assert_bool(career_engine.configure(database, catalog)).is_true()
	(
		assert_bool(
			context_builder.configure(
				database,
				catalog,
				career_engine,
				clock,
				resolver.get_skill_ability_service(),
				inventory
			)
		)
		. is_true()
	)
	var context: Dictionary = context_builder.build_context(
		campaign_id, career_id, &"uruk", actor_id, institution_id
	)
	assert_bool(ActionValue.to_bool(context.get("well_fed", false))).is_true()
	assert_int(ActionValue.to_int(context.get("skill_accounting", 0))).is_equal(2)
	assert_int(ActionValue.to_int(context.get("skill_negotiation", 0))).is_equal(1)
	(
		assert_bool(
			absf(ActionValue.to_float(context.get("exposure_risk_delta", 0.0)) + 0.17) < 0.001
		)
		. is_true()
	)
	assert_bool(inventory.add_item(campaign_id, career_id, &"barley_rations", 1)).is_true()
	var panel_scene: PackedScene = (
		load("res://src/ui/inventory/inventory_panel.tscn") as PackedScene
	)
	assert_object(panel_scene).is_not_null()
	var panel: InventoryPanel = panel_scene.instantiate() as InventoryPanel
	add_child(panel)
	assert_bool(panel.configure(inventory, campaign_id, career_id)).is_true()
	panel.configure_action_resolver(resolver, clock, actor_id, &"uruk", institution_id)
	var eat_button_found: bool = false
	for button: Button in panel.find_children("*", "Button", true, false):
		eat_button_found = eat_button_found or button.text == "Eat Ration (+1 Period Buff)"
	assert_bool(eat_button_found).is_true()
	await get_tree().process_frame
	panel.free()
	await get_tree().process_frame
	await get_tree().process_frame
	assert_bool(database.save_simulation_state(campaign_id, rng, clock)).is_true()
	assert_bool(manager.finalize_new_campaign(campaign_id)).is_true()
	assert_bool(manager.close_database()).is_true()
	var loaded: CampaignDB = manager.load_campaign(campaign_id)
	assert_object(loaded).is_not_null()
	var loaded_inventory: InventoryService = InventoryService.new()
	assert_bool(loaded_inventory.configure(loaded, catalog)).is_true()
	var saved_buffs: Dictionary = loaded_inventory._get_active_period_buffs(campaign_id, career_id)
	assert_bool(saved_buffs.has("well_fed")).is_true()
	var loaded_rng: SimRng = SimRng.new()
	var loaded_clock: SimClock = SimClock.new()
	assert_bool(loaded.restore_simulation_state(campaign_id, loaded_rng, loaded_clock)).is_true()
	var loaded_resolver: ActionResolver = ActionResolver.new()
	assert_bool(loaded_resolver.configure(loaded, catalog, loaded_rng, loaded_clock)).is_true()
	var advance: ActionCommand = ActionCommand.new()
	advance.command_id = "advance-period-" + campaign_id
	advance.actor_id = actor_id
	advance.action_type = &"advance_period"
	advance.issued_tick = loaded_clock.tick
	advance.payload = {
		"campaign_id": campaign_id,
		"career_id": career_id,
		"era_id": "uruk",
		"institution_id": institution_id,
		"amount": 1,
	}
	assert_bool(loaded_resolver.advance_period(advance).accepted).is_true()
	(
		assert_bool(loaded_inventory._get_active_period_buffs(campaign_id, career_id).is_empty())
		. is_true()
	)
	var loaded_career: CareerEngine = CareerEngine.new()
	assert_bool(loaded_career.configure(loaded, catalog)).is_true()
	var after_builder: ActionContextBuilder = ActionContextBuilder.new()
	(
		assert_bool(
			after_builder.configure(
				loaded,
				catalog,
				loaded_career,
				loaded_clock,
				loaded_resolver.get_skill_ability_service(),
				loaded_inventory
			)
		)
		. is_true()
	)
	var after_context: Dictionary = after_builder.build_context(
		campaign_id, career_id, &"uruk", actor_id, institution_id
	)
	assert_bool(ActionValue.to_bool(after_context.get("well_fed", false))).is_false()
	assert_int(ActionValue.to_int(after_context.get("skill_accounting", 0))).is_equal(1)
	assert_int(ActionValue.to_int(after_context.get("skill_negotiation", 0))).is_equal(0)
	assert_bool(manager.close_database()).is_true()
	assert_bool(manager.delete_save(campaign_id)).is_true()
