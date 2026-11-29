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


func preview_modifiers(era_id: StringName, origin_id: String, answers: Dictionary) -> Dictionary:
	if _catalog == null:
		return {}
	var era: EraDef = _catalog.eras.get(era_id)
	if era == null:
		return {}
	return _resolve_modifiers(era, origin_id, answers).duplicate(true)


func preview_starting_items(
	era_id: StringName, career_def: CareerDef, origin_id: String, answers: Dictionary
) -> Array[Dictionary]:
	if _catalog == null or career_def == null:
		return []
	var era: EraDef = _catalog.eras.get(era_id)
	if era == null:
		return []
	var modifiers: Dictionary = _resolve_modifiers(era, origin_id, answers)
	if modifiers.is_empty():
		return []
	return _starting_items(era, career_def, modifiers)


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
		var starting_location_id: String = str(era.metadata.get("starting_location_id", ""))
		if not starting_location_id.is_empty():
			success = _database._set_current_location(campaign_id, actor_id, starting_location_id)
	if success:
		success = _world.create_lineage(campaign_id, lineage_id, lineage_name, "household")
	if success:
		success = _world.create_actor(campaign_id, actor_id, actor_name, "person", lineage_id)
	if success:
		success = _seed_era_actors(campaign_id, era_id)
	if success:
		success = _career.create_career(campaign_id, career_id, actor_id, career_def_id)
	if success:
		var inventory_service: InventoryService = InventoryService.new()
		success = (
			inventory_service.configure(_database, _catalog)
			and inventory_service.initialize_starter(
				campaign_id,
				career_id,
				career_def,
				true,
				_starting_items(era, career_def, modifiers)
			)
		)
	if success:
		success = _database.set_active_career(campaign_id, actor_id, career_id)
	if success:
		success = _world.create_institution(campaign_id, institution_id, institution_def_id, era_id)
	if success:
		success = _apply_modifiers(campaign_id, actor_id, career_id, institution_id, modifiers)
	if success:
		var onboarding_assignment_id: StringName = StringName(
			str(era.metadata.get("onboarding_assignment_id", ""))
		)
		if not onboarding_assignment_id.is_empty():
			var career_record: Dictionary = _career.get_career(campaign_id, career_id)
			var career_state: Dictionary = (
				ActionValue.to_dictionary(career_record.get("career_state", {})).duplicate(true)
			)
			career_state["gate_curfew_active"] = ActionValue.to_bool(
				era.metadata.get("gate_curfew_active_on_start", true)
			)
			career_state["broken_curfew"] = false
			career_state["nabu_attitude"] = 0
			career_state["nabu_onboarding_seen"] = false
			career_state["nabu_onboarding_completed"] = false
			career_state["nabu_milestones"] = {
				"first_rank_promotion": false,
				"first_challenge_warning": false,
			}
			career_state["pending_nabu_milestone"] = ""
			career_state["pending_nabu_milestones"] = []
			career_state["last_marshland_encounter_period"] = -1
			success = _database.execute(
				"UPDATE careers SET career_state_json = ? WHERE campaign_id = ? AND id = ?;",
				[JSON.stringify(career_state), campaign_id, career_id]
			)
			if success:
				var onboarding_service: OpenFileService = OpenFileService.new()
				success = onboarding_service.configure(_database, _catalog, _career)
				if success:
					success = not (
						onboarding_service
						. accept_system_open_file(campaign_id, career_id, onboarding_assignment_id)
						. is_empty()
					)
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


func _starting_items(
	era: EraDef, career_def: CareerDef, modifiers: Dictionary
) -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	for source_value: Variant in [
		era.metadata.get("starting_items", []),
		career_def.metadata.get("starting_items", []),
		modifiers.get("starting_item_add", []),
	]:
		if not source_value is Array:
			continue
		for entry_value: Variant in source_value:
			if not entry_value is Dictionary:
				continue
			var source_entry: Dictionary = entry_value
			var entry: Dictionary = source_entry.duplicate(true)
			var item_id: String = str(entry.get("id", ""))
			if item_id.is_empty():
				continue
			var found_index: int = -1
			for index: int in entries.size():
				if str(entries[index].get("id", "")) == item_id:
					found_index = index
					break
			if found_index < 0:
				entries.append(entry)
			else:
				var merged: Dictionary = entries[found_index]
				merged["amount"] = (
					ActionValue.to_int(merged.get("amount", 1))
					+ ActionValue.to_int(entry.get("amount", 1))
				)
				merged["equip"] = (
					ActionValue.to_bool(merged.get("equip", false))
					or ActionValue.to_bool(entry.get("equip", false))
				)
				merged["replace"] = (
					ActionValue.to_bool(merged.get("replace", false))
					or ActionValue.to_bool(entry.get("replace", false))
				)
				entries[found_index] = merged
	return entries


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
			var incoming_deltas: Dictionary = incoming
			var current_deltas: Dictionary = current if current is Dictionary else {}
			var merged: Dictionary = current_deltas.duplicate(true)
			for nested_key: Variant in incoming_deltas:
				var incoming_number: Variant = incoming_deltas[nested_key]
				if incoming_number is int or incoming_number is float:
					var current_number: Variant = merged.get(nested_key, 0)
					if current_number is int or current_number is float:
						merged[nested_key] = (
							float(str(current_number)) + float(str(incoming_number))
						)
					else:
						merged[nested_key] = incoming_number
				else:
					merged[nested_key] = incoming_number
			target[key] = merged
		elif key == "obligation_add":
			if incoming is Array:
				var incoming_obligations: Array = incoming
				var merged_obligations: Array = []
				if current is Dictionary:
					var current_obligation: Dictionary = current
					merged_obligations.append(current_obligation.duplicate(true))
				elif current is Array:
					var current_obligations: Array = current
					merged_obligations.append_array(current_obligations)
				merged_obligations.append_array(incoming_obligations)
				target[key] = merged_obligations
			elif incoming is Dictionary:
				var incoming_obligation: Dictionary = incoming
				if current is Array:
					var current_obligations: Array = current
					var merged_obligations: Array = current_obligations.duplicate(true)
					merged_obligations.append(incoming_obligation.duplicate(true))
					target[key] = merged_obligations
				else:
					var current_obligation: Dictionary = current if current is Dictionary else {}
					var merged_obligation: Dictionary = current_obligation.duplicate(true)
					for obligation_key: Variant in incoming_obligation:
						merged_obligation[obligation_key] = incoming_obligation[obligation_key]
					target[key] = merged_obligation
		elif key in ["record_tags", "starting_item_add"] and incoming is Array:
			var current_entries: Array = current if current is Array else []
			var merged_entries: Array = current_entries.duplicate(true)
			var incoming_entries: Array = incoming
			merged_entries.append_array(incoming_entries)
			target[key] = merged_entries
		elif key == "xp_delta":
			if (
				(incoming is int or incoming is float)
				and (current == null or current is int or current is float)
			):
				var current_xp: float = float(str(current)) if current != null else 0.0
				target[key] = int(current_xp + float(str(incoming)))
			else:
				target[key] = incoming
		elif incoming is Dictionary and current is Dictionary:
			var incoming_fields: Dictionary = incoming
			var current_fields: Dictionary = current
			var merged_fields: Dictionary = current_fields.duplicate(true)
			for nested_key: Variant in incoming_fields:
				merged_fields[nested_key] = incoming_fields[nested_key]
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


func _seed_era_actors(campaign_id: String, era_id: StringName) -> bool:
	var pending: Array[ActorDef] = []
	var included_definition_ids: Dictionary = {}
	for actor_definition: ActorDef in _catalog.actors.values():
		if actor_definition.era_ids.has(era_id):
			pending.append(actor_definition)
			included_definition_ids[actor_definition.id] = true
	var scan_index: int = 0
	while scan_index < pending.size():
		var actor_definition: ActorDef = pending[scan_index]
		scan_index += 1
		if actor_definition.parent_actor_id == &"":
			continue
		var parent_definition: ActorDef = _catalog.actors.get(actor_definition.parent_actor_id)
		if parent_definition == null:
			return false
		if not included_definition_ids.has(parent_definition.id):
			pending.append(parent_definition)
			included_definition_ids[parent_definition.id] = true
	var created_actor_ids: Dictionary = {}
	while not pending.is_empty():
		var made_progress: bool = false
		for actor_definition: ActorDef in pending.duplicate():
			var parent_definition_id: String = str(actor_definition.parent_actor_id)
			if (
				not parent_definition_id.is_empty()
				and not created_actor_ids.has(parent_definition_id)
			):
				continue
			var actor_id: String = campaign_id + "::" + str(actor_definition.id)
			var lineage_id: String = campaign_id + "::" + str(actor_definition.lineage_id)
			var parent_lineage_id: String = ""
			if actor_definition.parent_lineage_id != &"":
				parent_lineage_id = campaign_id + "::" + str(actor_definition.parent_lineage_id)
			elif not parent_definition_id.is_empty():
				var parent_definition: ActorDef = _catalog.actors.get(
					actor_definition.parent_actor_id
				)
				if parent_definition != null:
					parent_lineage_id = campaign_id + "::" + str(parent_definition.lineage_id)
			var lineage_rows: Array[Dictionary] = _database.query(
				"SELECT id FROM lineages WHERE campaign_id = ? AND id = ?;",
				[campaign_id, lineage_id]
			)
			if lineage_rows.is_empty():
				if not _world.create_lineage(
					campaign_id,
					lineage_id,
					actor_definition.lineage_name,
					actor_definition.lineage_type,
					parent_lineage_id
				):
					return false
			var roles: Array[String] = []
			for role_key: StringName in actor_definition.role_keys:
				roles.append(str(role_key))
			var actor_payload: Dictionary = actor_definition.metadata.duplicate(true)
			actor_payload["actor_def_id"] = str(actor_definition.id)
			actor_payload["role_keys"] = roles
			var parent_actor_id: String = (
				campaign_id + "::" + parent_definition_id
				if not parent_definition_id.is_empty()
				else ""
			)
			var existing_actor_rows: Array[Dictionary] = _database.query(
				"SELECT id FROM actors WHERE campaign_id = ? AND id = ?;", [campaign_id, actor_id]
			)
			if not existing_actor_rows.is_empty():
				created_actor_ids[str(actor_definition.id)] = actor_id
				pending.erase(actor_definition)
				made_progress = true
				continue
			if not _world.create_actor(
				campaign_id,
				actor_id,
				actor_definition.display_name,
				actor_definition.actor_kind,
				lineage_id,
				parent_actor_id,
				actor_payload,
				actor_definition.lineage_role
			):
				return false
			created_actor_ids[str(actor_definition.id)] = actor_id
			pending.erase(actor_definition)
			made_progress = true
		if not made_progress:
			return false
	return true


func ensure_era_actors(campaign_id: String, era_id: StringName) -> bool:
	if not _ready() or campaign_id.is_empty() or era_id == &"":
		return false
	if not _database.begin_transaction():
		return false
	if not _seed_era_actors(campaign_id, era_id):
		_database.rollback_transaction()
		return false
	return _database.commit_transaction()


func _ready() -> bool:
	return (
		_database != null
		and _database.is_open()
		and _catalog != null
		and _world != null
		and _career != null
	)
