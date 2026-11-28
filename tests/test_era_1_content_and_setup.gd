"[0m
[36;1mcat tests/test_era_1_content_and_setup.gd[0m
shell: /usr/bin/bash --noprofile --norc -e -o pipefail {0}
env:
  pythonLocation: /opt/hostedtoolcache/Python/3.12.16/x64
  PKG_CONFIG_PATH: /opt/hostedtoolcache/Python/3.12.16/x64/lib/pkgconfig
  Python_ROOT_DIR: /opt/hostedtoolcache/Python/3.12.16/x64
  Python2_ROOT_DIR: /opt/hostedtoolcache/Python/3.12.16/x64
  Python3_ROOT_DIR: /opt/hostedtoolcache/Python/3.12.16/x64
  LD_LIBRARY_PATH: /opt/hostedtoolcache/Python/3.12.16/x64/lib
##[endgroup]
reformatted src/sim/career/campaign_setup.gd
reformatted tests/test_era_1_content_and_setup.gd
2 files reformatted, 23 files left unchanged.
=== FORMAT OUTPUT: campaign_setup.gd ===
class_name CampaignSetup
extends RefCounted

var _database: CampaignDB
var _catalog: ContentCatalog
var _world: WorldEngine
var _career: CareerEngine


func configure(database: CampaignDB, catalog: ContentCatalog) -> bool:
	if database == null or not database.is_open() or catalog == null:
		return false
	var errors: PackedStringArray = ContentValidator.new().validate(catalog)
	if not errors.is_empty():
		return false
	_database = database
	_catalog = catalog
	_world = WorldEngine.new()
	_career = CareerEngine.new()
	return _world.configure(database, catalog) and _career.configure(database, catalog)


func initialize_campaign(rng: SimRng, clock: SimClock, options: Dictionary) -> bool:
	if not _ready() or rng == null or clock == null:
		return false
	var campaign_id: String = str(options.get("campaign_id", ""))
	var actor_id: String = str(options.get("actor_id", ""))
	var actor_name: String = str(options.get("actor_name", ""))
	var lineage_id: String = str(options.get("lineage_id", ""))
	var lineage_name: String = str(options.get("lineage_name", actor_name))
	var career_id: String = str(options.get("career_id", ""))
	var institution_id: String = str(options.get("institution_id", ""))
	var era_id: StringName = StringName(str(options.get("era_id", "")))
	var career_def_id: StringName = StringName(str(options.get("career_def_id", "")))
	var institution_def_id: StringName = StringName(str(options.get("institution_def_id", "")))
	var origin_id: String = str(options.get("origin_id", ""))
	var answers_value: Variant = options.get("backstory_answers", {})
	var era: EraDef = _catalog.eras.get(era_id)
	var career_def: CareerDef = _catalog.careers.get(career_def_id)
	var institution_def: InstitutionDef = _catalog.institutions.get(institution_def_id)
	if (
		campaign_id.is_empty()
		or actor_id.is_empty()
		or actor_name.is_empty()
		or lineage_id.is_empty()
		or career_id.is_empty()
		or institution_id.is_empty()
		or not answers_value is Dictionary
		or era == null
		or career_def == null
		or institution_def == null
	):
		return false
	var answers: Dictionary = answers_value
	if not career_def.available_era_ids.has(era_id) or not institution_def.era_ids.has(era_id):
		return false
	var modifiers: Dictionary = _resolve_modifiers(era, origin_id, answers)
	if modifiers.is_empty():
		return false
	var rng_snapshot: Dictionary = rng.save_state()
	var clock_snapshot: Dictionary = clock.save_state()
	if not _database.begin_transaction():
		return false
	var seed: int = int(str(options.get("rng_seed", 1)))
	rng.seed_rng(seed)
	clock.tick = 0
	var success: bool = _database.create_campaign(
		campaign_id, str(options.get("created_at", "campaign_start")), seed
	)
	if success:
		success = _database.execute(
			"INSERT INTO schema_meta(meta_key, meta_value) VALUES (?, ?);",
			["campaign_era:%s" % campaign_id, str(era_id)]
		)
	if success:
		success = _world.create_lineage(campaign_id, lineage_id, lineage_name, "household")
	if success:
		success = _world.create_actor(campaign_id, actor_id, actor_name, "person", lineage_id)
	if success:
		success = _career.create_career(campaign_id, career_id, actor_id, career_def_id)
	if success:
		success = _world.create_institution(campaign_id, institution_id, institution_def_id, era_id)
	if success:
		success = _apply_modifiers(campaign_id, actor_id, career_id, institution_id, modifiers)
	if success:
		var actor_rows: Array[Dictionary] = _database.query(
			"SELECT actor_payload_json FROM actors WHERE campaign_id = ? AND id = ?;",
			[campaign_id, actor_id]
		)
		if actor_rows.is_empty():
			success = false
		else:
			var actor_value: Variant = JSON.parse_string(
				str(actor_rows[0].get("actor_payload_json", "{}"))
			)
			var actor_payload: Dictionary = actor_value if actor_value is Dictionary else {}
			actor_payload["origin_id"] = origin_id
			actor_payload["backstory_answers"] = answers.duplicate(true)
			success = _database.execute(
				"UPDATE actors SET actor_payload_json = ? WHERE campaign_id = ? AND id = ?;",
				[JSON.stringify(actor_payload), campaign_id, actor_id]
			)
	if success:
		success = _database.save_simulation_state(campaign_id, rng, clock)
	if success:
		success = _database.commit_transaction()
	if not success:
		_database.rollback_transaction()
		rng.load_state(rng_snapshot)
		clock.load_state(clock_snapshot)
	return success


func _resolve_modifiers(era: EraDef, origin_id: String, answers: Dictionary) -> Dictionary:
	var origins_value: Variant = era.metadata.get("origins", [])
	if not origins_value is Array:
		return {}
	var origins: Array = origins_value
	var selected_origin: Dictionary = {}
	for origin: Variant in origins:
		var origin_data: Dictionary = origin if origin is Dictionary else {}
		if not origin_data.is_empty() and str(origin_data.get("id", "")) == origin_id:
			selected_origin = origin_data
			break
	if selected_origin.is_empty():
		return {}
	var combined: Dictionary = {}
	_merge_effects(combined, selected_origin.get("modifiers", {}))
	var questions_value: Variant = era.metadata.get("backstory_questions", [])
	var valid: bool = questions_value is Array
	var questions: Array = questions_value if questions_value is Array else []
	if valid:
		for question: Variant in questions:
			var question_data: Dictionary = question if question is Dictionary else {}
			if question_data.is_empty():
				valid = false
				break
			var question_id: String = str(question_data.get("id", ""))
			if not answers.has(question_id):
				valid = false
				break
			var chosen_id: String = str(answers[question_id])
			var options_value: Variant = question_data.get("options", [])
			if not options_value is Array:
				valid = false
				break
			var option_list: Array = options_value
			var found: bool = false
			for answer_option: Variant in option_list:
				var option_data: Dictionary = answer_option if answer_option is Dictionary else {}
				if not option_data.is_empty() and str(option_data.get("id", "")) == chosen_id:
					_merge_effects(combined, option_data.get("modifiers", {}))
					found = true
					break
			if not found:
				valid = false
				break
	return combined if valid else {}


func _merge_effects(target: Dictionary, value: Variant) -> void:
	if not value is Dictionary:
		return
	var effects: Dictionary = value if value is Dictionary else {}
	for key: Variant in effects:
		var incoming: Variant = effects[key]
		if incoming is Dictionary:
			var current: Variant = target.get(key, {})
			var merged: Dictionary = current.duplicate(true) if current is Dictionary else {}
			for nested_key: Variant in incoming:
				merged[nested_key] = (
					float(str(merged.get(nested_key, 0))) + float(str(incoming[nested_key]))
				)
			target[key] = merged
		elif key == "xp_delta":
			target[key] = int(float(str(target.get(key, 0)))) + int(float(str(incoming)))
		else:
			target[key] = incoming


func _apply_modifiers(
	campaign_id: String,
	actor_id: String,
	career_id: String,
	institution_id: String,
	modifiers: Dictionary
) -> bool:
	var attributes: Variant = modifiers.get("actor_attribute_deltas", {})
	var attribute_deltas: Dictionary = attributes if attributes is Dictionary else {}
	if not attribute_deltas.is_empty():
		if not _apply_actor_attributes(campaign_id, actor_id, attribute_deltas):
			return false
	var skills: Variant = modifiers.get("skill_deltas", {})
	var skill_values: Dictionary = skills if skills is Dictionary else {}
	if not skill_values.is_empty():
		var skill_deltas: Dictionary = {}
		for key: Variant in skill_values:
			skill_deltas[key] = int(float(str(skill_values[key])))
		if not _career.apply_skill_deltas(campaign_id, career_id, skill_deltas):
			return false
	var resources: Variant = modifiers.get("resource_deltas", {})
	var resource_deltas: Dictionary = resources if resources is Dictionary else {}
	if not resource_deltas.is_empty():
		if not _world.apply_resource_deltas(campaign_id, institution_id, resource_deltas):
			return false
	var obligation: Variant = modifiers.get("obligation_add", null)
	if obligation != null and not _career.add_obligation(campaign_id, career_id, obligation):
		return false
	var xp_delta: int = int(float(str(modifiers.get("xp_delta", 0))))
	if xp_delta > 0 and not _career.add_xp(campaign_id, career_id, xp_delta):
		return false
	return true


func _apply_actor_attributes(campaign_id: String, actor_id: String, deltas: Dictionary) -> bool:
	var rows: Array[Dictionary] = _database.query(
		"SELECT actor_payload_json FROM actors WHERE campaign_id = ? AND id = ?;",
		[campaign_id, actor_id]
	)
	if rows.is_empty():
		return false
	var parsed: Variant = JSON.parse_string(str(rows[0]["actor_payload_json"]))
	var payload: Dictionary = parsed if parsed is Dictionary else {}
	var values: Variant = payload.get("attributes", {})
	var attributes: Dictionary = values if values is Dictionary else {}
	for key: Variant in deltas:
		var delta: Variant = deltas[key]
		if not delta is int and not delta is float:
			return false
		attributes[str(key)] = (float(str(attributes.get(str(key), 0.0))) + float(str(delta)))
	payload["attributes"] = attributes
	return _database.execute(
		"UPDATE actors SET actor_payload_json = ? WHERE campaign_id = ? AND id = ?;",
		[JSON.stringify(payload), campaign_id, actor_id]
	)


func _ready() -> bool:
	return (
		_database != null
		and _database.is_open()
		and _catalog != null
		and _world != null
		and _career != null
	)
=== FORMAT OUTPUT: test_era_1_content_and_setup.gd ===
extends GdUnitTestSuite


func _load_era_1_catalog() -> ContentCatalog:
	var catalog: ContentCatalog = ContentCatalog.new()
	var loaded: bool = catalog.load_from_group_path("res://content/content_group.tres")
	assert_bool(loaded).is_true()
	return catalog


func test_real_era_1_content_group_loads_and_validates_completely() -> void:
	var catalog: ContentCatalog = _load_era_1_catalog()
	var errors: PackedStringArray = ContentValidator.new().validate(catalog)
	assert_int(errors.size()).is_equal(0)
	assert_int(catalog.eras.size()).is_equal(1)
	assert_int(catalog.careers.size()).is_equal(4)
	assert_int(catalog.institutions.size()).is_equal(4)
	assert_int(catalog.assignments.size()).is_equal(4)
	assert_int(catalog.challenges.size()).is_equal(1)
	assert_int(catalog.epics.size()).is_equal(1)
	var era: EraDef = catalog.eras[&"uruk"]
	assert_that(era.metadata["choice_markers"]).is_equal(["𒁹", "𒈫", "𒐈", "𒐉"])
	var origins_value: Variant = era.metadata["origins"]
	var questions_value: Variant = era.metadata["backstory_questions"]
	assert_bool(origins_value is Array).is_true()
	assert_bool(questions_value is Array).is_true()
	var origins: Array = origins_value
	var questions: Array = questions_value
	assert_int(origins.size()).is_equal(3)
	assert_int(questions.size()).is_equal(2)


func test_campaign_setup_and_real_era_1_cascade_execute_headlessly() -> void:
	var catalog: ContentCatalog = _load_era_1_catalog()
	var database: CampaignDB = CampaignDB.new()
	assert_bool(database.open_database()).is_true()
	var rng: SimRng = SimRng.new()
	var clock: SimClock = SimClock.new()
	var setup: CampaignSetup = CampaignSetup.new()
	assert_bool(setup.configure(database, catalog)).is_true()
	var options: Dictionary = {
		"campaign_id": "uruk-content-campaign",
		"actor_id": "uruk-content-scribe",
		"actor_name": "Enlil-barni",
		"lineage_id": "uruk-content-household",
		"lineage_name": "Household of the River Landing",
		"career_id": "uruk-content-career",
		"career_def_id": "civil",
		"institution_id": "uruk-content-storehouse",
		"institution_def_id": "storehouse",
		"era_id": "uruk",
		"origin_id": "city",
		"backstory_answers": {"household_trade": "grain", "first_lesson": "elder"},
		"rng_seed": 3200,
		"created_at": "campaign_start"
	}
	assert_bool(setup.initialize_campaign(rng, clock, options)).is_true()
	var era_rows: Array[Dictionary] = database.query(
		"SELECT meta_value FROM schema_meta WHERE meta_key = ?;",
		["campaign_era:uruk-content-campaign"]
	)
	assert_int(era_rows.size()).is_equal(1)
	assert_str(str(era_rows[0]["meta_value"])).is_equal("uruk")
	var career_rows: Array[Dictionary] = database.query(
		"SELECT skills_json FROM careers WHERE campaign_id = ?;", ["uruk-content-campaign"]
	)
	assert_int(career_rows.size()).is_equal(1)
	var skills_value: Variant = JSON.parse_string(str(career_rows[0]["skills_json"]))
	assert_bool(skills_value is Dictionary).is_true()
	var skills: Dictionary = skills_value if skills_value is Dictionary else {}
	assert_int(int(str(skills["accounting"]))).is_equal(2)
	assert_int(int(str(skills["administration"]))).is_equal(1)
	var resolver: ActionResolver = ActionResolver.new()
	assert_bool(resolver.configure(database, catalog, rng, clock)).is_true()
	var assignment_command: ActionCommand = ActionCommand.new()
	assignment_command.command_id = "uruk-content-grain-record"
	assignment_command.actor_id = "uruk-content-scribe"
	assignment_command.action_type = &"resolve_assignment"
	assignment_command.issued_tick = clock.tick
	assignment_command.payload = {
		"campaign_id": "uruk-content-campaign",
		"career_id": "uruk-content-career",
		"assignment_id": "grain_reckoning",
		"era_id": "uruk",
		"action_type": "stamp",
		"institution_id": "uruk-content-storehouse",
		"subject": "Household grain tally",
		"has_authority": true
	}
	var assignment_result: ResolutionResult = resolver.resolve_assignment(assignment_command)
	assert_bool(assignment_result.accepted).is_true()
	var challenge_rows: Array[Dictionary] = database.query(
		"SELECT id, source_work_record_id FROM challenges WHERE campaign_id = ?;",
		["uruk-content-campaign"]
	)
	assert_int(challenge_rows.size()).is_equal(1)
	assert_str(str(challenge_rows[0]["source_work_record_id"])).is_equal(
		"uruk-content-grain-record"
	)
	var challenge_command: ActionCommand = ActionCommand.new()
	challenge_command.command_id = "uruk-content-resolve-dispute"
	challenge_command.actor_id = "uruk-content-scribe"
	challenge_command.action_type = &"resolve_challenge"
	challenge_command.issued_tick = clock.tick
	challenge_command.payload = {
		"campaign_id": "uruk-content-campaign",
		"career_id": "uruk-content-career",
		"challenge_id": str(challenge_rows[0]["id"]),
		"option_id": "settle_loss",
		"era_id": "uruk"
	}
	var challenge_result: ResolutionResult = resolver.resolve_challenge(challenge_command)
	assert_bool(challenge_result.accepted).is_true()
	var period_command: ActionCommand = ActionCommand.new()
	period_command.command_id = "uruk-content-next-period"
	period_command.actor_id = "uruk-content-scribe"
	period_command.action_type = &"advance_period"
	period_command.issued_tick = clock.tick
	period_command.payload = {
		"campaign_id": "uruk-content-campaign",
		"career_id": "uruk-content-career",
		"era_id": "uruk",
		"institution_id": "uruk-content-storehouse",
		"amount": 1
	}
	var period_result: ResolutionResult = resolver.advance_period(period_command)
	assert_bool(period_result.accepted).is_true()
	var epic_rows: Array[Dictionary] = database.query(
		"SELECT outcome FROM epics WHERE campaign_id = ?;", ["uruk-content-campaign"]
	)
	assert_int(epic_rows.size()).is_equal(1)
	assert_str(str(epic_rows[0]["outcome"])).is_equal("completed")
	var record_rows: Array[Dictionary] = database.query(
		"SELECT id FROM work_records WHERE campaign_id = ?;", ["uruk-content-campaign"]
	)
	assert_int(record_rows.size()).is_equal(1)
	assert_bool(database.close_database()).is_true()


func test_origin_and_backstory_modifiers_are_data_driven_and_transactional() -> void:
	var catalog: ContentCatalog = _load_era_1_catalog()
	var database: CampaignDB = CampaignDB.new()
	assert_bool(database.open_database()).is_true()
	var rng: SimRng = SimRng.new()
	rng.seed_rng(77)
	var clock: SimClock = SimClock.new()
	var setup: CampaignSetup = CampaignSetup.new()
	assert_bool(setup.configure(database, catalog)).is_true()
	var options: Dictionary = {
		"campaign_id": "uruk-marsh-campaign",
		"actor_id": "uruk-marsh-scribe",
		"actor_name": "A Scribe",
		"lineage_id": "uruk-marsh-household",
		"career_id": "uruk-marsh-career",
		"career_def_id": "commercial",
		"institution_id": "uruk-marsh-trade-house",
		"institution_def_id": "trade_house",
		"era_id": "uruk",
		"origin_id": "marshy_hinterlands",
		"backstory_answers": {"household_trade": "boats", "first_lesson": "merchant"},
		"rng_seed": 77
	}
	assert_bool(setup.initialize_campaign(rng, clock, options)).is_true()
	var actor_rows: Array[Dictionary] = database.query(
		"SELECT actor_payload_json FROM actors WHERE campaign_id = ?;", ["uruk-marsh-campaign"]
	)
	var actor_payload_value: Variant = JSON.parse_string(str(actor_rows[0]["actor_payload_json"]))
	var actor_payload: Dictionary = (
		actor_payload_value if actor_payload_value is Dictionary else {}
	)
	var attributes_value: Variant = actor_payload.get("attributes", {})
	var attributes: Dictionary = attributes_value if attributes_value is Dictionary else {}
	assert_float(float(str(attributes["rivercraft"]))).is_equal(3.0)
	(
		assert_int(
			database.query("SELECT id FROM campaigns WHERE id = ?;", ["uruk-marsh-campaign"]).size()
		)
		. is_equal(1)
	)
	var invalid_options: Dictionary = options.duplicate(true)
	invalid_options["campaign_id"] = "invalid-origin-campaign"
	invalid_options["origin_id"] = "hard_coded_missing_origin"
	assert_bool(setup.initialize_campaign(rng, clock, invalid_options)).is_false()
	(
		assert_int(
			(
				database
				. query("SELECT id FROM campaigns WHERE id = ?;", ["invalid-origin-campaign"])
				. size()
			)
		)
		. is_equal(0)
	)
	assert_bool(database.close_database()).is_true()
2026-11-28T18:23:27.6780198Z
