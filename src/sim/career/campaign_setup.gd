"[0m
[36;1mcat src/sim/career/campaign_setup.gd[0m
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
1 file reformatted, 24 files left unchanged.
=== CAMPAIGN SETUP FORMAT ===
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
	var effects: Dictionary = value
	var numeric_delta_keys: Array[StringName] = [
		&"skill_deltas", &"resource_deltas", &"actor_attribute_deltas"
	]
	for key: Variant in effects:
		var incoming: Variant = effects[key]
		var current: Variant = target.get(key, null)
		if StringName(str(key)) in numeric_delta_keys and incoming is Dictionary:
			var merged: Dictionary = current.duplicate(true) if current is Dictionary else {}
			for nested_key: Variant in incoming:
				var incoming_number: Variant = incoming[nested_key]
				if incoming_number is int or incoming_number is float:
					var current_number: Variant = merged.get(nested_key, 0)
					if current_number is int or current_number is float:
						merged[nested_key] = float(current_number) + float(incoming_number)
					else:
						merged[nested_key] = incoming_number
				else:
					merged[nested_key] = incoming_number
			target[key] = merged
		elif key == "obligation_add":
			if incoming is Array:
				var merged_obligations: Array = []
				if current is Dictionary:
					merged_obligations.append(current.duplicate(true))
				elif current is Array:
					merged_obligations.append_array(current)
				merged_obligations.append_array(incoming)
				target[key] = merged_obligations
			elif incoming is Dictionary:
				if current is Array:
					var merged_obligations: Array = current.duplicate(true)
					merged_obligations.append(incoming.duplicate(true))
					target[key] = merged_obligations
				else:
					var merged_obligation: Dictionary = (
						current.duplicate(true) if current is Dictionary else {}
					)
					for obligation_key: Variant in incoming:
						merged_obligation[obligation_key] = incoming[obligation_key]
					target[key] = merged_obligation
		elif key == "record_tags" and incoming is Array:
			var merged_tags: Array = current.duplicate(true) if current is Array else []
			merged_tags.append_array(incoming)
			target[key] = merged_tags
		elif key == "xp_delta":
			if (
				(incoming is int or incoming is float)
				and (current == null or current is int or current is float)
			):
				target[key] = int(float(current if current != null else 0) + float(incoming))
			else:
				target[key] = incoming
		elif incoming is Dictionary and current is Dictionary:
			var merged_fields: Dictionary = current.duplicate(true)
			for nested_key: Variant in incoming:
				merged_fields[nested_key] = incoming[nested_key]
			target[key] = merged_fields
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
	if not _apply_obligations(campaign_id, career_id, modifiers.get("obligation_add", null)):
		return false
	var xp_delta: int = int(float(str(modifiers.get("xp_delta", 0))))
	if xp_delta > 0 and not _career.add_xp(campaign_id, career_id, xp_delta):
		return false
	return true


func _apply_obligations(campaign_id: String, career_id: String, value: Variant) -> bool:
	if value == null:
		return true
	if value is Dictionary:
		return _career.add_obligation(campaign_id, career_id, value)
	if not value is Array:
		return false
	for entry: Variant in value:
		if not entry is Dictionary:
			return false
		if not _career.add_obligation(campaign_id, career_id, entry):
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

