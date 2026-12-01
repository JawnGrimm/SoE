extends GdUnitTestSuite

const ASSIGNMENT_MODAL_SCENE: PackedScene = preload(
	"res://src/ui/desk/assignment_dialogue_modal.tscn"
)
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


func _create_campaign(
	database: CampaignDB,
	campaign_id: String,
	career_def_id: String = "civil",
	institution_def_id: String = "storehouse",
	origin_id: String = "city",
	household_trade: String = "grain",
	first_lesson: String = "elder"
) -> Dictionary:
	var catalog: ContentCatalog = ContentCatalog.new()
	assert_bool(catalog.load_from_group_path("res://content/content_group.tres")).is_true()
	# Skill tests target the established grain_reckoning workflow, not random docket selection.
	for assignment_id: StringName in SHARED_CIVIC_ASSIGNMENT_IDS:
		catalog.assignments.erase(assignment_id)
	var setup: CampaignSetup = CampaignSetup.new()
	assert_bool(setup.configure(database, catalog)).is_true()
	var career_def: CareerDef = catalog.careers[StringName(career_def_id)]
	var institution_def: InstitutionDef = catalog.institutions[StringName(institution_def_id)]
	var rng: SimRng = SimRng.new()
	var clock: SimClock = SimClock.new()
	var options: Dictionary = {
		"campaign_id": campaign_id,
		"actor_id": campaign_id + "_actor",
		"actor_name": "Test Scribe",
		"lineage_id": campaign_id + "_lineage",
		"lineage_name": "Test Household",
		"career_id": campaign_id + "_career",
		"career_def_id": career_def_id,
		"institution_id": campaign_id + "_institution",
		"institution_def_id": institution_def_id,
		"era_id": "uruk",
		"origin_id": origin_id,
		"backstory_answers":
		{
			"household_trade": household_trade,
			"first_lesson": first_lesson,
		},
		"rng_seed": 81273,
		"created_at": "skills_test",
	}
	assert_bool(setup.initialize_campaign(rng, clock, options)).is_true()
	var resolver: ActionResolver = ActionResolver.new()
	assert_bool(resolver.configure(database, catalog, rng, clock)).is_true()
	var service: SkillAbilityService = resolver.get_skill_ability_service()
	var skills: TKSkills = service.get_skills(campaign_id, str(options["career_id"]))
	assert_object(skills).is_not_null()
	if skills != null and skills.get_parent() == null:
		add_child(skills)
	var career_engine: CareerEngine = CareerEngine.new()
	assert_bool(career_engine.configure(database, catalog)).is_true()
	return {
		"catalog": catalog,
		"setup": setup,
		"career_def": career_def,
		"institution_def": institution_def,
		"rng": rng,
		"clock": clock,
		"options": options,
		"resolver": resolver,
		"service": service,
		"skills": skills,
		"career_engine": career_engine,
	}


func _assignment_command(context: Dictionary, action_id: String = "stamp") -> ActionCommand:
	var options: Dictionary = context["options"]
	var clock: SimClock = context["clock"]
	var command: ActionCommand = ActionCommand.new()
	command.command_id = str(options["campaign_id"]) + "_assignment_" + str(clock.tick)
	command.actor_id = str(options["actor_id"])
	command.action_type = &"resolve_assignment"
	command.issued_tick = clock.tick
	command.payload = {
		"campaign_id": str(options["campaign_id"]),
		"career_id": str(options["career_id"]),
		"assignment_id": "grain_reckoning",
		"era_id": "uruk",
		"institution_id": str(options["institution_id"]),
		"action_type": action_id,
		"is_forged": action_id == "forge",
		"has_authority": false,
		"document_type": "ration_ledger",
		"subject": "Grain Reckoning",
	}
	return command


func _challenge_command(
	context: Dictionary, challenge_id: String, option_id: String
) -> ActionCommand:
	var options: Dictionary = context["options"]
	var clock: SimClock = context["clock"]
	var command: ActionCommand = ActionCommand.new()
	command.command_id = str(options["campaign_id"]) + "_challenge_" + option_id
	command.actor_id = str(options["actor_id"])
	command.action_type = &"resolve_challenge"
	command.issued_tick = clock.tick
	command.payload = {
		"campaign_id": str(options["campaign_id"]),
		"career_id": str(options["career_id"]),
		"challenge_id": challenge_id,
		"option_id": option_id,
		"era_id": "uruk",
	}
	return command


func _period_command(context: Dictionary) -> ActionCommand:
	var options: Dictionary = context["options"]
	var clock: SimClock = context["clock"]
	var command: ActionCommand = ActionCommand.new()
	command.command_id = str(options["campaign_id"]) + "_period_" + str(clock.tick)
	command.actor_id = str(options["actor_id"])
	command.action_type = &"advance_period"
	command.issued_tick = clock.tick
	command.payload = {
		"campaign_id": str(options["campaign_id"]),
		"career_id": str(options["career_id"]),
		"era_id": "uruk",
		"institution_id": str(options["institution_id"]),
		"amount": 1,
	}
	return command


func _learn_civil_witness(context: Dictionary) -> bool:
	var service: SkillAbilityService = context["service"]
	var options: Dictionary = context["options"]
	var campaign_id: String = str(options["campaign_id"])
	var career_id: String = str(options["career_id"])
	var career_engine: CareerEngine = context["career_engine"]
	assert_bool(career_engine.add_xp(campaign_id, career_id, 340)).is_true()
	for _rank in 3:
		if not service.learn_skill(campaign_id, career_id, &"civil_accounting"):
			return false
	if not service.learn_skill(campaign_id, career_id, &"civil_administration"):
		return false
	return service.learn_skill(campaign_id, career_id, &"civil_discretion")


func _append_history_records(
	career_engine: CareerEngine,
	campaign_id: String,
	actor_id: String,
	institution_id: String,
	count: int
) -> void:
	for index: int in range(count):
		var record: Dictionary = {
			"campaign_id": campaign_id,
			"actor_id": actor_id,
			"institution_id": institution_id,
			"document_type": "ration_ledger",
			"subject": "Archived household tally %d" % index,
			"outcome": "entered",
			"consequence": "The earlier tally remains in the archive.",
			"created_tick": index,
			"source_work_record_id": "",
			"is_forged": false,
			"action_type": "stamp",
			"payload": {"assignment_id": "grain_reckoning", "action_type": "stamp"},
			"consequences": {},
			"record_id": "%s-history-%d" % [campaign_id, index],
			"era_id": "uruk",
		}
		assert_bool(career_engine.append_work_record(record)).is_true()


func test_skill_tree_kit_and_bundled_inventory_addon_load() -> void:
	var skill_plugin: ConfigFile = ConfigFile.new()
	var inventory_plugin: ConfigFile = ConfigFile.new()
	assert_int(skill_plugin.load("res://addons/skill_tree_kit/plugin.cfg")).is_equal(OK)
	assert_int(inventory_plugin.load("res://addons/inventory_kit/plugin.cfg")).is_equal(OK)
	assert_object(load("res://addons/skill_tree_kit/core/skill.gd")).is_not_null()
	assert_object(load("res://addons/skill_tree_kit/core/skill_tree.gd")).is_not_null()
	assert_object(load("res://addons/skill_tree_kit/nodes/skills.gd")).is_not_null()
	assert_object(load("res://addons/skill_tree_kit/ui/tree_view.gd")).is_not_null()
	var catalog: ContentCatalog = ContentCatalog.new()
	assert_bool(catalog.load_from_group_path("res://content/content_group.tres")).is_true()
	assert_int(ContentValidator.new().validate(catalog).size()).is_equal(0)
	assert_int(catalog.abilities.size()).is_equal(8)
	assert_int(catalog.skill_trees.size()).is_equal(4)


func test_learning_obeys_prerequisites_row_gates_and_exclusive_branches() -> void:
	var tree: TKSkillTree = load("res://content/era_1_uruk/tree_civil.tres") as TKSkillTree
	assert_object(tree).is_not_null()
	var skills: TKSkills = TKSkills.new()
	add_child(skills)
	skills.trees = [tree]
	skills.points = 20
	assert_bool(skills.can_learn(&"civil_administration").ok).is_false()
	assert_bool(skills.learn(&"civil_accounting").ok).is_true()
	assert_bool(skills.learn(&"civil_accounting").ok).is_true()
	assert_bool(skills.can_learn(&"civil_administration").ok).is_true()
	assert_bool(skills.learn(&"civil_administration").ok).is_true()
	assert_bool(skills.can_learn(&"civil_precision").ok).is_false()
	assert_bool(skills.learn(&"civil_accounting").ok).is_true()
	assert_bool(skills.can_learn(&"civil_precision").ok).is_true()
	assert_bool(skills.learn(&"civil_precision").ok).is_true()
	assert_bool(skills.can_learn(&"civil_discretion").ok).is_false()
	assert_bool(skills.can_unlearn(&"civil_accounting").ok).is_false()
	skills.free()


func test_passive_bonuses_and_rank_up_points_enter_action_context() -> void:
	var database: CampaignDB = CampaignDB.new()
	assert_bool(database.open_database(":memory:")).is_true()
	var context: Dictionary = _create_campaign(database, "skill_rank_points")
	var service: SkillAbilityService = context["service"]
	var options: Dictionary = context["options"]
	var career_id: String = str(options["career_id"])
	var campaign_id: String = str(options["campaign_id"])
	var resolver: ActionResolver = context["resolver"]
	var skills: TKSkills = context["skills"]
	var career_engine: CareerEngine = context["career_engine"]
	assert_bool(career_engine.add_xp(campaign_id, career_id, 340)).is_true()
	skills = service.get_skills(campaign_id, career_id)
	assert_int(skills.points).is_equal(5)
	var catalog: ContentCatalog = context["catalog"]
	var assignment: AssignmentDef = catalog.assignments[&"grain_reckoning"]
	assignment.required_skills = {&"accounting": 4}
	var before_preview: Dictionary = resolver.preview_assignment_actions(
		campaign_id,
		career_id,
		str(options["actor_id"]),
		&"uruk",
		str(options["institution_id"]),
		&"grain_reckoning"
	)
	assert_bool(ActionValue.to_bool(before_preview["actions"][0]["available"])).is_false()
	assert_bool(service.learn_skill(campaign_id, career_id, &"civil_accounting")).is_true()
	assert_bool(service.learn_skill(campaign_id, career_id, &"civil_accounting")).is_true()
	skills = service.get_skills(campaign_id, career_id)
	assert_int(skills.points).is_equal(3)
	var after_preview: Dictionary = resolver.preview_assignment_actions(
		campaign_id,
		career_id,
		str(options["actor_id"]),
		&"uruk",
		str(options["institution_id"]),
		&"grain_reckoning"
	)
	assert_bool(ActionValue.to_bool(after_preview["actions"][0]["available"])).is_true()
	assert_bool(career_engine.add_xp(campaign_id, career_id, 360)).is_true()
	skills = service.get_skills(campaign_id, career_id)
	assert_int(skills.points).is_equal(5)
	var clock: SimClock = context["clock"]
	var builder: ActionContextBuilder = ActionContextBuilder.new()
	assert_bool(builder.configure(database, catalog, career_engine, clock, service)).is_true()
	var action_context: Dictionary = builder.build_context(
		campaign_id, career_id, &"uruk", str(options["actor_id"]), str(options["institution_id"])
	)
	assert_int(ActionValue.to_int(action_context["skill_accounting"])).is_equal(4)
	assert_bool(database.close_database()).is_true()


func test_passive_exposure_reduction_and_active_ability_modifiers() -> void:
	var database: CampaignDB = CampaignDB.new()
	assert_bool(database.open_database(":memory:")).is_true()
	var context: Dictionary = _create_campaign(database, "skill_exposure")
	var service: SkillAbilityService = context["service"]
	var options: Dictionary = context["options"]
	var campaign_id: String = str(options["campaign_id"])
	var career_id: String = str(options["career_id"])
	var career_engine: CareerEngine = context["career_engine"]
	assert_bool(career_engine.add_xp(campaign_id, career_id, 340)).is_true()
	for _rank in 3:
		assert_bool(service.learn_skill(campaign_id, career_id, &"civil_accounting")).is_true()
	assert_bool(service.learn_skill(campaign_id, career_id, &"civil_administration")).is_true()
	assert_bool(service.learn_skill(campaign_id, career_id, &"civil_precision")).is_true()
	var resolver: ActionResolver = context["resolver"]
	var actor_id: String = str(options["actor_id"])
	var institution_id: String = str(options["institution_id"])
	var base_context: Dictionary = resolver._context_builder.build_context(
		campaign_id, career_id, &"uruk", actor_id, institution_id
	)
	assert_float(ActionValue.to_float(base_context["exposure_risk_delta"])).is_equal(-0.22)
	var before_preview: Dictionary = resolver.preview_assignment_actions(
		campaign_id, career_id, actor_id, &"uruk", institution_id, &"grain_reckoning"
	)
	assert_float(ActionValue.to_float(before_preview["actions"][1]["exposure_risk"])).is_equal(0.13)
	(
		assert_bool(
			resolver.arm_ability(
				campaign_id, career_id, actor_id, &"uruk", institution_id, &"ability_civil_audit"
			)
		)
		. is_true()
	)
	var active_context: Dictionary = resolver._context_builder.build_context(
		campaign_id, career_id, &"uruk", actor_id, institution_id
	)
	assert_float(ActionValue.to_float(active_context["exposure_risk_delta"])).is_equal(-0.47)
	assert_bool(ActionValue.to_bool(active_context["ability_ability_civil_audit_active"])).is_true()
	var active_preview: Dictionary = resolver.preview_assignment_actions(
		campaign_id, career_id, actor_id, &"uruk", institution_id, &"grain_reckoning"
	)
	assert_float(ActionValue.to_float(active_preview["actions"][1]["exposure_risk"])).is_equal(0.0)
	assert_bool(database.close_database()).is_true()


func test_armed_ability_is_consumed_on_challenge_and_cooldown_ticks() -> void:
	var database: CampaignDB = CampaignDB.new()
	assert_bool(database.open_database(":memory:")).is_true()
	var context: Dictionary = _create_campaign(database, "skill_challenge_ability")
	assert_bool(_learn_civil_witness(context)).is_true()
	var resolver: ActionResolver = context["resolver"]
	var service: SkillAbilityService = context["service"]
	var options: Dictionary = context["options"]
	var campaign_id: String = str(options["campaign_id"])
	var career_id: String = str(options["career_id"])
	var actor_id: String = str(options["actor_id"])
	var institution_id: String = str(options["institution_id"])
	assert_bool(resolver.resolve_assignment(_assignment_command(context)).accepted).is_true()
	var career_engine: CareerEngine = context["career_engine"]
	var empty_tags: Array[String] = []
	for index: int in range(24):
		var record_id: String = "skill-challenge-record-%d" % index
		var record: Dictionary = {
			"campaign_id": campaign_id,
			"actor_id": actor_id,
			"institution_id": institution_id,
			"document_type": "ration_ledger",
			"subject": "Accumulated ration record %d" % index,
			"outcome": "entered",
			"consequence": "The record remains in the storehouse archive.",
			"created_tick": index + 1,
			"created_period": 10,
			"source_work_record_id": "",
			"is_forged": false,
			"action_type": "stamp",
			"payload": {"assignment_id": "grain_reckoning", "action_type": "stamp"},
			"consequences": {"record_tags": empty_tags},
			"record_id": record_id,
			"era_id": "uruk",
		}
		assert_bool(career_engine.append_work_record(record)).is_true()
	assert_bool(database._set_campaign_period(campaign_id, 10)).is_true()
	var pattern_context: Dictionary = resolver._context_builder.build_context(
		campaign_id, career_id, &"uruk", actor_id, institution_id
	)
	pattern_context["source_work_record_id"] = "skill-challenge-record-23"
	var generated: Array[String] = resolver._world_engine.evaluate_challenge_triggers(
		campaign_id, &"uruk", pattern_context
	)
	assert_int(generated.size()).is_equal(1)
	var rows: Array[Dictionary] = database.query(
		"SELECT id FROM challenges WHERE campaign_id = ?;", [campaign_id]
	)
	assert_bool(rows.is_empty()).is_false()
	assert_int(rows.size()).is_equal(1)
	if rows.is_empty():
		return
	var challenge_id: String = str(rows[0]["id"])
	var blocked_preview: Dictionary = resolver.preview_challenge_options(
		campaign_id, challenge_id, career_id, actor_id, &"uruk"
	)
	var blocked_options: Array = blocked_preview.get("options", [])
	var logistics_gate_seen: bool = false
	for blocked_option_value: Variant in blocked_options:
		if not blocked_option_value is Dictionary:
			continue
		var blocked_option: Dictionary = blocked_option_value
		if str(blocked_option.get("id", "")) == "settle_loss":
			logistics_gate_seen = true
			assert_bool(ActionValue.to_bool(blocked_option.get("available", true))).is_false()
			assert_bool(str(blocked_option.get("reason", "")).contains("Logistics 2")).is_true()
	assert_bool(logistics_gate_seen).is_true()
	var blocked_resolution: ResolutionResult = resolver.resolve_challenge(
		_challenge_command(context, challenge_id, "settle_loss")
	)
	assert_bool(blocked_resolution.accepted).is_false()
	assert_that(blocked_resolution.result_code).is_equal(&"skill_check_failed")
	(
		assert_bool(
			resolver.arm_ability(
				campaign_id, career_id, actor_id, &"uruk", institution_id, &"ability_civil_witness"
			)
		)
		. is_true()
	)
	var preview: Dictionary = resolver.preview_challenge_options(
		campaign_id, challenge_id, career_id, actor_id, &"uruk"
	)
	var options_value: Variant = preview.get("options", [])
	var options_array: Array = options_value if options_value is Array else []
	var option_available: bool = false
	for option: Dictionary in options_array:
		if str(option.get("id", "")) == "call_witness":
			option_available = ActionValue.to_bool(option.get("available", false))
	assert_bool(option_available).is_true()
	var resolved: ResolutionResult = resolver.resolve_challenge(
		_challenge_command(context, challenge_id, "call_witness")
	)
	assert_bool(resolved.accepted).is_true()
	var ui_state: Dictionary = service.get_ability_ui_state(campaign_id, career_id)
	assert_str(str(ui_state.get("armed_ability_id", ""))).is_empty()
	var cooldowns: Dictionary = ActionValue.to_dictionary(ui_state.get("cooldowns", {}))
	assert_int(ActionValue.to_int(cooldowns.get("ability_civil_witness", 0))).is_equal(1)
	assert_bool(resolver.advance_period(_period_command(context)).accepted).is_true()
	ui_state = service.get_ability_ui_state(campaign_id, career_id)
	cooldowns = ActionValue.to_dictionary(ui_state.get("cooldowns", {}))
	assert_int(ActionValue.to_int(cooldowns.get("ability_civil_witness", 0))).is_equal(0)
	assert_bool(database.close_database()).is_true()


func test_invalid_assignment_rolls_back_armed_ability_rng_and_clock() -> void:
	var database: CampaignDB = CampaignDB.new()
	assert_bool(database.open_database(":memory:")).is_true()
	var context: Dictionary = _create_campaign(database, "skill_rollback")
	assert_bool(_learn_civil_witness(context)).is_true()
	var resolver: ActionResolver = context["resolver"]
	var options: Dictionary = context["options"]
	var campaign_id: String = str(options["campaign_id"])
	var career_id: String = str(options["career_id"])
	(
		assert_bool(
			resolver.arm_ability(
				campaign_id,
				career_id,
				str(options["actor_id"]),
				&"uruk",
				str(options["institution_id"]),
				&"ability_civil_witness"
			)
		)
		. is_true()
	)
	var rng: SimRng = context["rng"]
	var before_rng: Dictionary = rng.save_state()
	var command: ActionCommand = _assignment_command(context, "not_authored")
	var result: ResolutionResult = resolver.resolve_assignment(command)
	assert_bool(result.accepted).is_false()
	assert_that(result.result_code).is_equal(&"action_not_allowed")
	var clock: SimClock = context["clock"]
	assert_int(clock.tick).is_equal(0)
	assert_that(rng.save_state()).is_equal(before_rng)
	var skill_service: SkillAbilityService = resolver.get_skill_ability_service()
	var ui_state: Dictionary = skill_service.get_ability_ui_state(campaign_id, career_id)
	assert_str(str(ui_state.get("armed_ability_id", ""))).is_equal("ability_civil_witness")
	var record_rows: Array[Dictionary] = database.query(
		"SELECT COUNT(*) AS count FROM work_records WHERE campaign_id = ?;", [campaign_id]
	)
	assert_bool(record_rows.is_empty()).is_false()
	if record_rows.is_empty():
		return
	assert_int(ActionValue.to_int(record_rows[0]["count"])).is_equal(0)
	assert_bool(database.close_database()).is_true()


func test_assignment_skill_check_failure_names_skill_and_threshold() -> void:
	var database: CampaignDB = CampaignDB.new()
	assert_bool(database.open_database(":memory:")).is_true()
	var context: Dictionary = _create_campaign(database, "assignment-skill-message")
	var assignment: AssignmentDef = context["catalog"].assignments[&"grain_reckoning"]
	assignment.required_skills = {&"accounting": 99}
	var resolver: ActionResolver = context["resolver"]
	var result: ResolutionResult = resolver.resolve_assignment(_assignment_command(context))
	assert_bool(result.accepted).is_false()
	assert_that(result.result_code).is_equal(&"skill_check_failed")
	assert_str(result.message).is_equal("Required skill: Accounting 99.")
	resolver.dispose()
	await get_tree().process_frame
	assert_bool(database.close_database()).is_true()


func test_save_manager_restores_learned_ranks_and_points() -> void:
	var manager: SaveManager = SaveManager.new()
	manager.delete_save("skill-tree-persistence")
	var database: CampaignDB = manager.prepare_new_campaign()
	assert_object(database).is_not_null()
	var context: Dictionary = _create_campaign(database, "skill-tree-persistence")
	var service: SkillAbilityService = context["service"]
	var options: Dictionary = context["options"]
	var campaign_id: String = str(options["campaign_id"])
	var career_id: String = str(options["career_id"])
	var career_engine: CareerEngine = context["career_engine"]
	assert_bool(career_engine.add_xp(campaign_id, career_id, 340)).is_true()
	assert_bool(service.learn_skill(campaign_id, career_id, &"civil_accounting")).is_true()
	assert_bool(service.learn_skill(campaign_id, career_id, &"civil_accounting")).is_true()
	assert_bool(manager.finalize_new_campaign(campaign_id)).is_true()
	assert_bool(manager.close_database()).is_true()
	var loader: SaveManager = SaveManager.new()
	var loaded_database: CampaignDB = loader.load_campaign(campaign_id)
	assert_object(loaded_database).is_not_null()
	var catalog: ContentCatalog = context["catalog"]
	var loaded_career_engine: CareerEngine = CareerEngine.new()
	assert_bool(loaded_career_engine.configure(loaded_database, catalog)).is_true()
	var loaded_service: SkillAbilityService = SkillAbilityService.new()
	assert_bool(loaded_service.configure(loaded_database, catalog, loaded_career_engine)).is_true()
	var loaded_skills: TKSkills = loaded_service.get_skills(campaign_id, career_id)
	add_child(loaded_skills)
	assert_int(loaded_skills.get_rank(&"civil_accounting")).is_equal(2)
	assert_int(loaded_skills.points).is_equal(3)
	loaded_service.dispose()
	assert_bool(loader.close_database()).is_true()
	assert_bool(loader.delete_save(campaign_id)).is_true()


func test_descendant_succession_starts_with_fresh_skill_tree() -> void:
	var database: CampaignDB = CampaignDB.new()
	assert_bool(database.open_database(":memory:")).is_true()
	var context: Dictionary = _create_campaign(database, "skill_succession")
	var service: SkillAbilityService = context["service"]
	(
		assert_bool(
			service.learn_skill("skill_succession", "skill_succession_career", &"civil_accounting")
		)
		. is_true()
	)
	var career_engine: CareerEngine = context["career_engine"]
	assert_bool(career_engine.add_xp("skill_succession", "skill_succession_career", 120)).is_true()
	(
		assert_bool(
			service.learn_skill("skill_succession", "skill_succession_career", &"civil_accounting")
		)
		. is_true()
	)
	var resolver: ActionResolver = context["resolver"]
	_append_history_records(
		career_engine,
		"skill_succession",
		"skill_succession_actor",
		"skill_succession_institution",
		24
	)
	assert_bool(database._set_campaign_period("skill_succession", 10)).is_true()
	var succession_career: Dictionary = career_engine.get_career(
		"skill_succession", "skill_succession_career"
	)
	var succession_state: Dictionary = (
		ActionValue.to_dictionary(succession_career.get("career_state", {})).duplicate(true)
	)
	succession_state["current_docket"] = ["grain_reckoning"]
	succession_state["docket_period"] = 10
	succession_state["docket_era_id"] = "uruk"
	succession_state["docket_institution_id"] = "skill_succession_institution"
	var succession_location: String = database._get_current_location(
		"skill_succession", "skill_succession_actor"
	)
	succession_state["docket_location_id"] = succession_location
	var succession_update: bool = database.execute(
		"UPDATE careers SET career_state_json = ? WHERE campaign_id = ? AND id = ?;",
		[JSON.stringify(succession_state), "skill_succession", "skill_succession_career"]
	)
	assert_bool(succession_update).is_true()
	resolver._world_engine.set_resource(
		"skill_succession", "skill_succession_institution", "grain", 1.0
	)
	var succession_assignment: ActionCommand = _assignment_command(context)
	succession_assignment.payload["assignment_id"] = "grain_reckoning"
	var succession_assignment_result: ResolutionResult = resolver.resolve_assignment(
		succession_assignment
	)
	print(
		"SUCCESSION ASSIGNMENT DIAGNOSTIC: ",
		succession_assignment_result.result_code,
		" | ",
		succession_assignment_result.message
	)
	assert_bool(succession_assignment_result.accepted).is_true()
	var rows: Array[Dictionary] = database.query(
		"SELECT id FROM challenges WHERE campaign_id = ?;", ["skill_succession"]
	)
	assert_bool(rows.is_empty()).is_false()
	if rows.is_empty():
		return
	var result: ResolutionResult = resolver.resolve_challenge(
		_challenge_command(context, str(rows[0]["id"]), "succession")
	)
	assert_bool(result.accepted).is_true()
	var descendant_rows: Array[Dictionary] = (
		database
		. query(
			"""SELECT c.career_state_json FROM careers c
		INNER JOIN actors a ON a.id = c.actor_id AND a.campaign_id = c.campaign_id
		WHERE c.campaign_id = ? AND a.lineage_role = 'descendant';""",
			["skill_succession"]
		)
	)
	assert_bool(descendant_rows.is_empty()).is_false()
	assert_int(descendant_rows.size()).is_equal(1)
	if descendant_rows.is_empty():
		return
	var state_value: Variant = JSON.parse_string(str(descendant_rows[0]["career_state_json"]))
	assert_bool(state_value is Dictionary).is_true()
	var career_state: Dictionary = ActionValue.to_dictionary(state_value)
	var skill_state: Dictionary = ActionValue.to_dictionary(career_state.get("skill_ability", {}))
	var tree_data: Dictionary = ActionValue.to_dictionary(skill_state.get("tree_data", {}))
	assert_int(ActionValue.to_int(tree_data["points"])).is_equal(1)
	assert_that(tree_data["ranks"]).is_equal({})
	assert_bool(database.close_database()).is_true()


func test_all_career_trees_branch_and_unlock_all_authored_abilities() -> void:
	var tree_paths: Array[String] = [
		"res://content/era_1_uruk/tree_civil.tres",
		"res://content/era_1_uruk/tree_religious.tres",
		"res://content/era_1_uruk/tree_martial.tres",
		"res://content/era_1_uruk/tree_commercial.tres",
	]
	var unlocked_abilities: Dictionary = {}
	for tree_path: String in tree_paths:
		var tree: TKSkillTree = load(tree_path) as TKSkillTree
		assert_object(tree).is_not_null()
		assert_int(tree.skills.size()).is_equal(6)
		var node_ids: Dictionary = {}
		for node: TKSkill in tree.skills:
			node_ids[str(node.id)] = true
			if not node.ability.is_empty():
				unlocked_abilities[str(node.ability)] = true
		for node: TKSkill in tree.skills:
			for prerequisite_id: Variant in node.requires:
				assert_bool(node_ids.has(str(prerequisite_id))).is_true()
	assert_int(unlocked_abilities.size()).is_equal(8)
	for ability_id: String in [
		"ability_civil_audit",
		"ability_civil_witness",
		"ability_temple_counsel",
		"ability_temple_omen",
		"ability_merchant_ledger",
		"ability_merchant_bargain",
		"ability_military_witness",
		"ability_military_dispatch",
	]:
		assert_bool(unlocked_abilities.has(ability_id)).is_true()


func test_character_creation_kit_gear_ration_and_skill_check_stack_live() -> void:
	var database: CampaignDB = CampaignDB.new()
	assert_bool(database.open_database(":memory:")).is_true()
	var context: Dictionary = _create_campaign(
		database, "skill_sheet_gear", "civil", "storehouse", "city", "craft", "merchant"
	)
	var options: Dictionary = context["options"]
	var campaign_id: String = str(options["campaign_id"])
	var career_id: String = str(options["career_id"])
	var actor_id: String = str(options["actor_id"])
	var institution_id: String = str(options["institution_id"])
	var resolver: ActionResolver = context["resolver"]
	var inventory: InventoryService = resolver.get_inventory_service()
	assert_bool(inventory.is_equipped(campaign_id, career_id, &"ox_bone_stylus")).is_false()
	assert_bool(inventory.is_equipped(campaign_id, career_id, &"counterfeit_bronze_seal")).is_true()
	assert_int(inventory.item_count(campaign_id, career_id, &"clay_tablet_blank")).is_equal(1)
	assert_int(inventory.item_count(campaign_id, career_id, &"barley_rations")).is_equal(1)
	for premium_item_id: StringName in [
		&"ox_bone_stylus",
		&"lapis_lazuli_seal",
		&"bleached_temple_linen_tunic",
		&"reinforced_reed_sandals",
	]:
		assert_int(inventory.item_count(campaign_id, career_id, premium_item_id)).is_equal(0)
	var career_engine: CareerEngine = context["career_engine"]
	var service: SkillAbilityService = context["service"]
	assert_bool(career_engine.add_xp(campaign_id, career_id, 340)).is_true()
	assert_bool(service.learn_skill(campaign_id, career_id, &"civil_accounting")).is_true()
	var catalog: ContentCatalog = context["catalog"]
	var assignment: AssignmentDef = catalog.assignments[&"grain_reckoning"]
	assignment.required_skills = {&"accounting": 3}
	var before: Dictionary = resolver.preview_assignment_actions(
		campaign_id, career_id, actor_id, &"uruk", institution_id, &"grain_reckoning"
	)
	var actions_before: Array = before.get("actions", [])
	var first_action_before: Dictionary = actions_before[0]
	assert_bool(ActionValue.to_bool(first_action_before.get("available", false))).is_false()
	assert_str(str(before["skill_checks"][0]["text"])).is_equal("[Accounting 3 — Need 1 more]")
	var command: ActionCommand = ActionCommand.new()
	command.command_id = "eat-ration-skill-sheet"
	command.actor_id = actor_id
	command.action_type = &"consume_item"
	command.issued_tick = 0
	command.payload = {
		"campaign_id": campaign_id,
		"career_id": career_id,
		"item_id": "barley_rations",
		"amount": 1,
	}
	assert_bool(resolver.consume_item(command).accepted).is_true()
	var after: Dictionary = resolver.preview_assignment_actions(
		campaign_id, career_id, actor_id, &"uruk", institution_id, &"grain_reckoning"
	)
	var actions_after: Array = after.get("actions", [])
	var first_action_after: Dictionary = actions_after[0]
	assert_bool(ActionValue.to_bool(first_action_after.get("available", false))).is_true()
	assert_str(str(after["skill_checks"][0]["text"])).is_equal("[Accounting 3 ✓]")
	var profile: Dictionary = resolver.build_character_sheet(
		campaign_id, career_id, &"uruk", actor_id, institution_id
	)
	assert_bool(ActionValue.to_bool(profile.get("well_fed", false))).is_true()
	var accounting_sources: Array = []
	for skill_value: Variant in profile.get("skills", []):
		if not skill_value is Dictionary:
			continue
		var skill: Dictionary = skill_value
		if str(skill.get("id", "")) == "accounting":
			accounting_sources = skill.get("sources", [])
	assert_int(accounting_sources.size()).is_greater(2)
	var source_labels: PackedStringArray = []
	for source_value: Variant in accounting_sources:
		if source_value is Dictionary:
			var source: Dictionary = source_value
			source_labels.append(str(source.get("label", "")))
	assert_bool(source_labels.has("Gear · Ox-Bone Stylus")).is_false()
	assert_bool(source_labels.has("Well Fed")).is_true()
	var live_context: Dictionary = resolver._context_builder.build_context(
		campaign_id, career_id, &"uruk", actor_id, institution_id
	)
	(
		assert_bool(ActionValue.to_bool(live_context.get("item_equipped_ox_bone_stylus", false)))
		. is_false()
	)
	assert_bool(profile.get("origin_name", "") != "").is_true()
	var background_labels: Array = profile.get("backgrounds", [])
	assert_int(background_labels.size()).is_equal(2)
	var trait_labels: Array = profile.get("traits", [])
	assert_bool(trait_labels.has("Urban Connections +2.0")).is_true()
	assert_bool(trait_labels.has("Trade Connections +1.0")).is_true()
	var modal_scene: PackedScene = ASSIGNMENT_MODAL_SCENE
	var modal: AssignmentDialogueModal = modal_scene.instantiate() as AssignmentDialogueModal
	add_child(modal)
	assert_bool(modal.configure(assignment, after)).is_true()
	var check_label: Label = modal.get_node("%SkillCheckSummary")
	assert_bool(check_label.text.contains("[Accounting 3 ✓]")).is_true()
	modal.queue_free()
	await get_tree().process_frame
	assert_bool(database.close_database()).is_true()


func test_assignment_preview_and_dialogue_show_item_payouts_with_xp() -> void:
	var database: CampaignDB = CampaignDB.new()
	assert_bool(database.open_database(":memory:")).is_true()
	var context: Dictionary = _create_campaign(database, "action_payout_preview")
	var options: Dictionary = context["options"]
	var campaign_id: String = str(options["campaign_id"])
	var career_id: String = str(options["career_id"])
	var actor_id: String = str(options["actor_id"])
	var institution_id: String = str(options["institution_id"])
	var resolver: ActionResolver = context["resolver"]
	var catalog: ContentCatalog = context["catalog"]
	var era: EraDef = catalog.eras[&"uruk"]
	var quartermaster: AssignmentDef = catalog.assignments[&"quartermaster_exchange"]
	assert_str(PayProfileHelper.compensation_label(era, quartermaster)).is_equal("Pay: Supplies")
	var preview: Dictionary = resolver.preview_assignment_actions(
		campaign_id, career_id, actor_id, &"uruk", institution_id, &"quartermaster_exchange"
	)
	assert_bool(ActionValue.to_bool(preview.get("ok", false))).is_true()
	var stamp_summary: String = ""
	var ally_summary: String = ""
	for action_value: Variant in preview.get("actions", []):
		if not action_value is Dictionary:
			continue
		var action: Dictionary = action_value
		if str(action.get("id", "")) == "stamp":
			stamp_summary = str(action.get("payout_summary", ""))
			assert_int(ActionValue.to_int(action.get("xp_delta", 0))).is_equal(7)
		elif str(action.get("id", "")) == "ally":
			ally_summary = str(action.get("payout_summary", ""))
			assert_int(ActionValue.to_int(action.get("xp_delta", 0))).is_equal(3)
	assert_bool(stamp_summary.contains("−1 Silver")).is_true()
	assert_bool(stamp_summary.contains("+2 Fresh Clay Tablets")).is_true()
	assert_bool(ally_summary.contains("−2 Silver")).is_true()
	assert_bool(ally_summary.contains("+1 Counterfeit Bronze Seal")).is_true()
	var modal_scene: PackedScene = ASSIGNMENT_MODAL_SCENE
	var modal: AssignmentDialogueModal = modal_scene.instantiate() as AssignmentDialogueModal
	add_child(modal)
	assert_bool(modal.configure(quartermaster, preview)).is_true()
	var stamp_description: Label = (
		modal.get_action_button("stamp").find_child("ActionDescription", true, false) as Label
	)
	assert_object(stamp_description).is_not_null()
	assert_bool(stamp_description.text.contains("+7 XP")).is_true()
	assert_bool(stamp_description.text.contains("−1 Silver")).is_true()
	assert_bool(stamp_description.text.contains("+2 Fresh Clay Tablets")).is_true()
	var storehouse_preview: Dictionary = resolver.preview_assignment_actions(
		campaign_id, career_id, actor_id, &"uruk", institution_id, &"grain_reckoning"
	)
	var ration_summary: String = ""
	for action_value: Variant in storehouse_preview.get("actions", []):
		if not action_value is Dictionary:
			continue
		var storehouse_action: Dictionary = action_value
		if str(storehouse_action.get("id", "")) == "stamp":
			ration_summary = str(storehouse_action.get("payout_summary", ""))
	assert_bool(ration_summary.contains("+1 Barley Rations")).is_true()
	modal.queue_free()
	await get_tree().process_frame
	assert_bool(database.close_database()).is_true()


func test_skills_panel_instantiates_native_tree_and_sheet_without_orphans() -> void:
	var database: CampaignDB = CampaignDB.new()
	assert_bool(database.open_database(":memory:")).is_true()
	var context: Dictionary = _create_campaign(database, "skill_ui")
	var panel_scene: PackedScene = load("res://src/ui/skills/skills_panel.tscn") as PackedScene
	var panel: SkillsPanel = panel_scene.instantiate() as SkillsPanel
	add_child(panel)
	var options: Dictionary = context["options"]
	var service: SkillAbilityService = context["service"]
	var resolver: ActionResolver = context["resolver"]
	(
		assert_bool(
			panel.configure(
				service,
				resolver,
				str(options["campaign_id"]),
				str(options["career_id"]),
				str(options["actor_id"]),
				&"uruk",
				str(options["institution_id"])
			)
		)
		. is_true()
	)
	await get_tree().process_frame
	panel.size = Vector2(2346, 1320)
	await get_tree().process_frame
	var tree_host: ScrollContainer = panel.get_node("Margin/Column/Body/TreeColumn/TreeHost")
	assert_int(tree_host.get_child_count()).is_equal(1)
	assert_bool(tree_host.size.y >= 900.0).is_true()
	var tree_canvas: Control = tree_host.get_child(0) as Control
	assert_bool(tree_canvas.custom_minimum_size.y >= 900.0).is_true()
	assert_int(tree_canvas.get_child_count()).is_greater(10)
	var points_label: Label = panel.get_node("%SkillPointsLabel") as Label
	assert_that(points_label.get_theme_color("font_color")).is_equal(Color("#EDE3D0"))
	var sheet_panel: PanelContainer = (
		panel.get_node("Margin/Column/Body/SheetPanel") as PanelContainer
	)
	var sheet_panel_style: StyleBoxFlat = sheet_panel.get_theme_stylebox("panel") as StyleBoxFlat
	assert_object(sheet_panel_style).is_not_null()
	assert_that(sheet_panel_style.bg_color).is_equal(Color("#D8B98E"))
	var sheet_heading: Label = (
		panel.get_node("Margin/Column/Body/SheetPanel/SheetMargin/SheetColumn/SheetHeading")
		as Label
	)
	assert_that(sheet_heading.get_theme_color("font_color")).is_equal(Color("#1E1610"))
	var reset_button: Button = panel.get_node("%ResetTreeButton") as Button
	assert_bool(points_label.text.contains("SKILL POINTS: 1 AVAILABLE")).is_true()
	assert_bool(reset_button.disabled).is_true()
	var accounting_card: PanelContainer = (
		tree_canvas.get_node("SkillNode_civil_accounting") as PanelContainer
	)
	var card_style: StyleBoxFlat = accounting_card.get_theme_stylebox("panel") as StyleBoxFlat
	assert_that(card_style.bg_color).is_equal(Color("#D8B98E"))
	var title_label: Label = accounting_card.find_child("Title", true, false) as Label
	var rank_label: Label = accounting_card.find_child("RankCost", true, false) as Label
	var now_label: Label = accounting_card.find_child("Now", true, false) as Label
	var next_label: Label = accounting_card.find_child("Next", true, false) as Label
	assert_bool(title_label.visible and rank_label.visible and now_label.visible).is_true()
	assert_bool(next_label.visible).is_true()
	var learn_button: Button = accounting_card.find_child("LearnButton", true, false) as Button
	var unlearn_button: Button = accounting_card.find_child("UnlearnButton", true, false) as Button
	assert_bool(learn_button.visible and not learn_button.disabled).is_true()
	assert_bool(unlearn_button.visible and unlearn_button.disabled).is_true()
	assert_that(learn_button.get_theme_color("font_color")).is_equal(Color("#EDE3D0"))
	learn_button.pressed.emit()
	await get_tree().process_frame
	(
		assert_int(
			service.get_skills(str(options["campaign_id"]), str(options["career_id"])).get_rank(
				&"civil_accounting"
			)
		)
		. is_equal(1)
	)
	assert_bool(points_label.text.contains("SKILL POINTS: 0 AVAILABLE")).is_true()
	accounting_card = tree_canvas.get_node("SkillNode_civil_accounting") as PanelContainer
	unlearn_button = accounting_card.find_child("UnlearnButton", true, false) as Button
	assert_bool(unlearn_button.disabled).is_false()
	unlearn_button.pressed.emit()
	await get_tree().process_frame
	(
		assert_int(
			service.get_skills(str(options["campaign_id"]), str(options["career_id"])).get_rank(
				&"civil_accounting"
			)
		)
		. is_equal(0)
	)
	assert_bool(points_label.text.contains("SKILL POINTS: 1 AVAILABLE")).is_true()
	learn_button = (
		(tree_canvas.get_node("SkillNode_civil_accounting") as PanelContainer).find_child(
			"LearnButton", true, false
		)
		as Button
	)
	learn_button.pressed.emit()
	await get_tree().process_frame
	assert_bool(reset_button.disabled).is_false()
	reset_button.pressed.emit()
	await get_tree().process_frame
	(
		assert_int(
			service.get_skills(str(options["campaign_id"]), str(options["career_id"])).get_rank(
				&"civil_accounting"
			)
		)
		. is_equal(0)
	)
	assert_bool(points_label.text.contains("SKILL POINTS: 1 AVAILABLE")).is_true()
	var sheet: RichTextLabel = panel.get_node(
		"Margin/Column/Body/SheetPanel/SheetMargin/SheetColumn/SheetScroll/SheetText"
	)
	for skill_label: String in [
		"Accounting:",
		"Administration:",
		"Logistics:",
		"Negotiation:",
		"Literacy:",
		"Ritual Knowledge:",
	]:
		assert_bool(sheet.text.contains(skill_label)).is_true()
	assert_bool(sheet.text.contains("ORIGIN")).is_true()
	assert_bool(sheet.text.contains("CORE SKILLS")).is_true()
	assert_bool(sheet.custom_minimum_size.y >= 880.0).is_true()
	panel.queue_free()
	await get_tree().process_frame
	(
		assert_int(
			ActionValue.to_int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
		)
		. is_equal(0)
	)
	assert_bool(database.close_database()).is_true()
