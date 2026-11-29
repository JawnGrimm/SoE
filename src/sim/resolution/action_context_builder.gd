class_name ActionContextBuilder
extends RefCounted

var _database: CampaignDB
var _grudge_ledger: GrudgeLedgerRepository
var _catalog: ContentCatalog
var _career_engine: CareerEngine
var _clock: SimClock
var _skill_service: SkillAbilityService
var _inventory_service: InventoryService


func configure(
	database: CampaignDB,
	catalog: ContentCatalog,
	career_engine: CareerEngine,
	clock: SimClock,
	skill_service: SkillAbilityService = null,
	inventory_service: InventoryService = null
) -> bool:
	if database == null or catalog == null or career_engine == null or clock == null:
		return false
	_database = database
	_grudge_ledger = database.get_grudge_ledger_repository() as GrudgeLedgerRepository
	if _grudge_ledger == null:
		return false
	_catalog = catalog
	_career_engine = career_engine
	_clock = clock
	_skill_service = skill_service
	_inventory_service = inventory_service
	return true


func build_context(
	campaign_id: String,
	career_id: String,
	era_id: StringName,
	actor_id: String,
	institution_id: String
) -> Dictionary:
	var context: Dictionary = {
		"clock_tick": _clock.tick,
		"era_id": str(era_id),
		"career_id": career_id,
		"rank_value": 0,
		"career_xp": 0,
		"career_path": "",
		"gate_curfew_active": false,
		"broken_curfew": false,
		"nabu_attitude": 0,
		"nabu_milestones": {},
		"pending_nabu_milestone": "",
		"forged_count": 0,
		"record_count": 0,
		"open_challenge_count": 0,
		"active_epic_count": 0,
		"last_action_forged": false,
		"last_forgery_exposed": false,
		"challenge_resolved": false,
		"actor_id": actor_id,
		"institution_id": institution_id,
	}
	var career: Dictionary = _career_engine.get_career(campaign_id, career_id)
	if not career.is_empty():
		context["rank_value"] = _as_int(career["rank_value"])
		context["career_xp"] = _as_int(career["career_xp"])
		context["career_path"] = str(career.get("career_path", ""))
		var career_state_value: Variant = career.get("career_state", {})
		var career_state: Dictionary = (
			career_state_value if career_state_value is Dictionary else {}
		)
		context["gate_curfew_active"] = ActionValue.to_bool(
			career_state.get("gate_curfew_active", false)
		)
		context["broken_curfew"] = ActionValue.to_bool(career_state.get("broken_curfew", false))
		context["nabu_attitude"] = ActionValue.to_int(career_state.get("nabu_attitude", 0))
		context["nabu_milestones"] = (
			ActionValue.to_dictionary(career_state.get("nabu_milestones", {})).duplicate(true)
		)
		context["pending_nabu_milestone"] = str(career_state.get("pending_nabu_milestone", ""))
		var open_files_value: Variant = career_state.get("open_files", [])
		var open_files: Array = open_files_value if open_files_value is Array else []
		context["open_file_count"] = open_files.size()
		for open_file_value: Variant in open_files:
			if not open_file_value is Dictionary:
				continue
			var open_file: Dictionary = open_file_value
			context["open_file_%s_active" % str(open_file.get("assignment_id", ""))] = true
			var pieces_value: Variant = open_file.get("collected_pieces", [])
			if pieces_value is Array:
				for piece_value: Variant in pieces_value:
					context["piece_%s" % str(piece_value)] = true
			var flags_value: Variant = open_file.get("file_flags", {})
			if flags_value is Dictionary:
				for flag_key: Variant in flags_value:
					context["file_flag_%s" % str(flag_key)] = flags_value[flag_key]
			var completed_value: Variant = open_file.get("completed_beats", [])
			if completed_value is Array:
				for beat_value: Variant in completed_value:
					context["beat_complete_%s" % str(beat_value)] = true
		context["clock_period"] = _database._get_campaign_period(campaign_id)
		var ability_context: Dictionary = {}
		if _skill_service != null:
			ability_context = _skill_service.get_context_modifiers(campaign_id, career_id)
		var bonus_value: Variant = ability_context.get("skill_bonus", {})
		var skill_bonus: Dictionary = bonus_value if bonus_value is Dictionary else {}
		for key: Variant in career["skills"]:
			context["skill_%s" % str(key)] = (
				_as_int(career["skills"][key]) + ActionValue.to_int(skill_bonus.get(str(key), 0.0))
			)
		for key: Variant in skill_bonus:
			var context_key: String = "skill_%s" % str(key)
			if not context.has(context_key):
				context[context_key] = ActionValue.to_int(skill_bonus[key])
		context["exposure_risk_delta"] = ActionValue.to_float(
			ability_context.get("exposure_risk_delta", 0.0)
		)
		context["armed_ability_id"] = str(ability_context.get("armed_ability_id", ""))
		context["active_ability_effect_kind"] = str(ability_context.get("effect_kind", ""))
		context["active_ability_modifiers"] = ActionValue.to_dictionary(
			ability_context.get("modifiers", {})
		)
		var tags_value: Variant = ability_context.get("tags", [])
		if tags_value is Array:
			for tag_value: Variant in tags_value:
				context["action_tag_%s" % str(tag_value)] = true
		var armed_id: String = str(ability_context.get("armed_ability_id", ""))
		var armed_modifiers: Dictionary = ActionValue.to_dictionary(
			ability_context.get("modifiers", {})
		)
		context["watch_backing"] = ActionValue.to_bool(armed_modifiers.get("watch_backing", false))
		if not armed_id.is_empty():
			context["ability_%s_active" % armed_id] = true
	if _inventory_service != null:
		var inventory_flags: Dictionary = _inventory_service.get_context_flags(
			campaign_id, career_id
		)
		for flag: Variant in inventory_flags:
			context[str(flag)] = inventory_flags[flag]
		var item_modifiers: Dictionary = _inventory_service.get_passive_modifiers(
			campaign_id, career_id
		)
		context["exposure_risk_delta"] = (
			ActionValue.to_float(context.get("exposure_risk_delta", 0.0))
			+ ActionValue.to_float(item_modifiers.get("exposure_risk_delta", 0.0))
		)
		context["forgery_risk_delta"] = ActionValue.to_float(
			item_modifiers.get("forgery_risk_delta", 0.0)
		)
		context["travel_cost_delta"] = ActionValue.to_float(
			item_modifiers.get("travel_cost_delta", 0.0)
		)
		for modifier_key: Variant in item_modifiers:
			var modifier_name: String = str(modifier_key)
			if modifier_name.begins_with("skill_bonus_"):
				var skill_name: String = modifier_name.trim_prefix("skill_bonus_")
				var context_key: String = "skill_%s" % skill_name
				context[context_key] = (
					ActionValue.to_int(context.get(context_key, 0))
					+ ActionValue.to_int(item_modifiers[modifier_key])
				)
		var active_buffs: Dictionary = _inventory_service._get_active_period_buffs(
			campaign_id, career_id
		)
		context["active_period_buffs"] = active_buffs.keys()
		context["well_fed"] = active_buffs.has("well_fed")
		var buff_modifiers: Dictionary = _inventory_service._get_period_buff_modifiers(
			campaign_id, career_id
		)
		for modifier_key: Variant in buff_modifiers:
			var modifier_name: String = str(modifier_key)
			var modifier_amount: float = ActionValue.to_float(buff_modifiers[modifier_key])
			if modifier_name.begins_with("skill_bonus_"):
				var skill_name: String = modifier_name.trim_prefix("skill_bonus_")
				var context_key: String = "skill_%s" % skill_name
				context[context_key] = (
					ActionValue.to_int(context.get(context_key, 0))
					+ ActionValue.to_int(modifier_amount)
				)
			elif modifier_name == "exposure_risk_delta":
				context[modifier_name] = (
					ActionValue.to_float(context.get(modifier_name, 0.0)) + modifier_amount
				)

	context["marshland_authority"] = has_marshland_authority(context)

	if not institution_id.is_empty():
		var institution_rows: Array[Dictionary] = _database.query(
			"SELECT id FROM institutions WHERE campaign_id = ? AND id = ?;",
			[campaign_id, institution_id]
		)
		if not institution_rows.is_empty():
			var resource_rows: Array[Dictionary] = (
				_database
				. query(
					"""SELECT resource_key, quantity FROM institutional_resources
				WHERE campaign_id = ? AND institution_id = ?;""",
					[campaign_id, institution_id]
				)
			)
			for row: Dictionary in resource_rows:
				context["res_%s" % str(row["resource_key"])] = _as_float(row["quantity"])
	var actor_rows: Array[Dictionary] = _database.query(
		"SELECT actor_payload_json FROM actors WHERE campaign_id = ? AND id = ?;",
		[campaign_id, actor_id]
	)
	if not actor_rows.is_empty():
		var actor_value: Variant = JSON.parse_string(str(actor_rows[0]["actor_payload_json"]))
		if actor_value is Dictionary:
			var actor_data: Dictionary = actor_value
			var attributes_value: Variant = actor_data.get("attributes", {})
			if attributes_value is Dictionary:
				var attributes: Dictionary = attributes_value
				for key: Variant in attributes:
					context["attr_%s" % str(key)] = attributes[key]
	var current_location_id: String = _database._get_current_location(campaign_id, actor_id)
	context["current_location_id"] = current_location_id
	var era: EraDef = _catalog.eras.get(era_id)
	var location_to_province_value: Variant = {}
	if era != null:
		location_to_province_value = era.metadata.get("location_to_province", {})
	var location_to_province: Dictionary = (
		location_to_province_value if location_to_province_value is Dictionary else {}
	)
	context["current_province_id"] = str(location_to_province.get(current_location_id, ""))
	context["forged_count"] = _count(
		"SELECT COUNT(*) AS count FROM work_records WHERE campaign_id = ? AND is_forged = 1;",
		[campaign_id]
	)
	context["record_count"] = _count(
		"SELECT COUNT(*) AS count FROM work_records WHERE campaign_id = ?;", [campaign_id]
	)
	context["cooked_books_count"] = _count(
		(
			"SELECT COUNT(*) AS count FROM work_records "
			+ "WHERE campaign_id = ? AND payload_json LIKE '%cooked_books%';"
		),
		[campaign_id]
	)
	context["underworld_heat"] = _count(
		(
			"SELECT COUNT(*) AS count FROM work_records "
			+ "WHERE campaign_id = ? AND payload_json LIKE '%underworld_heat%';"
		),
		[campaign_id]
	)
	context["heavy_cooked_books"] = ActionValue.to_int(context["cooked_books_count"]) >= 2
	_aggregate_work_patterns(campaign_id, context)
	context["assignment_count"] = ActionValue.to_int(context.get("assignment_count", 0))
	context["open_challenge_count"] = _count(
		"SELECT COUNT(*) AS count FROM challenges WHERE campaign_id = ? AND status = 'open';",
		[campaign_id]
	)
	context["challenge_resolved"] = (
		_count(
			"SELECT COUNT(*) AS count FROM challenges WHERE campaign_id = ? AND status = 'completed';",
			[campaign_id]
		)
		> 0
	)
	context["completed_challenge_count"] = _count(
		"SELECT COUNT(*) AS count FROM challenges WHERE campaign_id = ? AND status = 'completed';",
		[campaign_id]
	)
	context["active_epic_count"] = _count(
		"SELECT COUNT(*) AS count FROM epics WHERE campaign_id = ? AND outcome = 'active';",
		[campaign_id]
	)
	var last_rows: Array[Dictionary] = (
		_database
		. query(
			"""SELECT is_forged FROM work_records
		WHERE campaign_id = ? ORDER BY created_tick DESC, id DESC LIMIT 1;""",
			[campaign_id]
		)
	)
	if not last_rows.is_empty():
		context["last_action_forged"] = _as_int(last_rows[0]["is_forged"]) == 1
	var forgery_rows: Array[Dictionary] = (
		_database
		. query(
			"""SELECT forgery_payload_json FROM work_records
		WHERE campaign_id = ? AND is_forged = 1
		ORDER BY created_tick DESC, id DESC LIMIT 1;""",
			[campaign_id]
		)
	)
	if not forgery_rows.is_empty():
		var forgery_value: Variant = JSON.parse_string(
			str(forgery_rows[0].get("forgery_payload_json", "{}"))
		)
		if forgery_value is Dictionary:
			var forgery_payload: Dictionary = forgery_value
			context["last_forgery_exposed"] = _as_bool(forgery_payload.get("exposed", false))
	var audit_heat: int = _grudge_ledger.get_cumulative_audit_heat(campaign_id)
	context["audit_heat"] = audit_heat
	context["cumulative_audit_heat"] = audit_heat
	context["outstanding_grudge_count"] = _grudge_ledger.get_unresolved_grudge_count(campaign_id)
	context["audit_heat_difficulty_modifier"] = _audit_heat_difficulty_modifier(era, audit_heat)
	context["challenge_difficulty_modifier"] = context["audit_heat_difficulty_modifier"]
	context["recent_grudge_weight"] = 0
	context["grudge_eligible"] = false
	return context


func has_marshland_authority(context: Dictionary) -> bool:
	return (
		ActionValue.to_bool(context.get("has_equipped_footwear", false))
		or ActionValue.to_int(context.get("rank_value", 0)) >= 1
		or ActionValue.to_int(context.get("skill_negotiation", 0)) >= 3
		or ActionValue.to_int(context.get("skill_logistics", 0)) >= 3
		or ActionValue.to_bool(context.get("watch_backing", false))
	)


func build_character_sheet(
	campaign_id: String,
	career_id: String,
	era_id: StringName,
	actor_id: String,
	institution_id: String
) -> Dictionary:
	var career: Dictionary = _career_engine.get_career(campaign_id, career_id)
	if career.is_empty():
		return {}
	var context: Dictionary = build_context(
		campaign_id, career_id, era_id, actor_id, institution_id
	)
	var era: EraDef = _catalog.eras.get(era_id)
	var actor_rows: Array[Dictionary] = _database.query(
		"SELECT actor_payload_json FROM actors WHERE campaign_id = ? AND id = ?;",
		[campaign_id, actor_id]
	)
	var actor_payload: Dictionary = {}
	if not actor_rows.is_empty():
		var payload_value: Variant = JSON.parse_string(
			str(actor_rows[0].get("actor_payload_json", "{}"))
		)
		if payload_value is Dictionary:
			actor_payload = payload_value
	var origin_id: String = str(actor_payload.get("origin_id", ""))
	var answers: Dictionary = ActionValue.to_dictionary(actor_payload.get("backstory_answers", {}))
	var origin_data: Dictionary = _find_origin(era, origin_id)
	var origin_modifiers: Dictionary = ActionValue.to_dictionary(origin_data.get("modifiers", {}))
	var origin_skill_deltas: Dictionary = ActionValue.to_dictionary(
		origin_modifiers.get("skill_deltas", {})
	)
	var background_skill_deltas: Dictionary = _background_skill_deltas(era, answers)
	var career_skills: Dictionary = ActionValue.to_dictionary(career.get("skills", {}))
	var tree_skill_sources: Dictionary = {}
	var tree_exposure_sources: Array[Dictionary] = []
	var tree_object: TKSkills = (
		_skill_service.get_skills(campaign_id, career_id) if _skill_service != null else null
	)
	if tree_object != null:
		for tree: TKSkillTree in tree_object.trees:
			for node: TKSkill in tree.skills:
				var rank: int = tree_object.get_rank(node.id)
				if rank <= 0:
					continue
				for effect_key: Variant in node.effects:
					var effect_amount: float = (
						ActionValue.to_float(node.effects[effect_key]) * float(rank)
					)
					var effect_name: String = str(effect_key)
					if effect_name.begins_with("skill_"):
						var skill_name: String = effect_name.trim_prefix("skill_")
						var sources: Array = tree_skill_sources.get(skill_name, [])
						sources.append({"label": "Tree · %s" % node.title, "amount": effect_amount})
						tree_skill_sources[skill_name] = sources
					elif effect_name == "exposure_risk_reduction":
						tree_exposure_sources.append(
							{"label": "Tree · %s" % node.title, "amount": -effect_amount}
						)
	var ability_skill_bonus: Dictionary = {}
	var ability_exposure_delta: float = 0.0
	var armed_ability: Dictionary = {}
	var armed_id: StringName = StringName(str(context.get("armed_ability_id", "")))
	if not armed_id.is_empty() and _skill_service != null:
		var ability: AbilityDef = _skill_service.get_ability_definition(armed_id)
		if ability != null:
			ability_skill_bonus = ability.skill_bonus.duplicate(true)
			var extra_bonus: Variant = ability.modifiers.get("skill_bonus", {})
			if extra_bonus is Dictionary:
				for key: Variant in extra_bonus:
					ability_skill_bonus[str(key)] = (
						ActionValue.to_float(ability_skill_bonus.get(str(key), 0.0))
						+ ActionValue.to_float(extra_bonus[key])
					)
			ability_exposure_delta = (
				ability.exposure_risk_delta
				+ ActionValue.to_float(ability.modifiers.get("exposure_risk_delta", 0.0))
			)
			armed_ability = {
				"id": str(ability.id),
				"name": ability.display_name,
				"effect_kind": str(ability.effect_kind),
				"unlocks_action_tag": str(ability.unlocks_action_tag),
				"skill_bonus": ability_skill_bonus.duplicate(true),
				"exposure_risk_delta": ability_exposure_delta,
				"effects": ability.effects.duplicate(true),
				"modifiers": ability.modifiers.duplicate(true),
			}
	var equipment_sources: Array[Dictionary] = []
	var equipment_skill_sources: Dictionary = {}
	var equipment_exposure_sources: Array[Dictionary] = []
	var travel_sources: Array[Dictionary] = []
	var active_buffs: Dictionary = {}
	if _inventory_service != null:
		var inventory: Dictionary = _inventory_service.get_inventory(campaign_id, career_id)
		var equipped_value: Variant = inventory.get("equipped", [])
		if equipped_value is Array:
			for stack_value: Variant in equipped_value:
				if not stack_value is Dictionary:
					continue
				var stack: Dictionary = stack_value
				if stack.is_empty():
					continue
				var item: ItemDef = _inventory_service.get_item_definition(
					StringName(str(stack.get("id", "")))
				)
				if item == null:
					continue
				var amount: int = ActionValue.to_int(stack.get("amount", 1))
				equipment_sources.append(
					{"name": item.display_name, "amount": amount, "status": "Equipped"}
				)
				for modifier_key: Variant in item.passive_modifiers:
					var modifier_name: String = str(modifier_key)
					var modifier_amount: float = (
						ActionValue.to_float(item.passive_modifiers[modifier_key]) * float(amount)
					)
					if modifier_name.begins_with("skill_bonus_"):
						var skill_name: String = modifier_name.trim_prefix("skill_bonus_")
						var sources: Array = equipment_skill_sources.get(skill_name, [])
						sources.append(
							{"label": "Gear · %s" % item.display_name, "amount": modifier_amount}
						)
						equipment_skill_sources[skill_name] = sources
					elif modifier_name == "exposure_risk_delta":
						equipment_exposure_sources.append(
							{"label": "Gear · %s" % item.display_name, "amount": modifier_amount}
						)
					elif modifier_name == "travel_cost_delta":
						travel_sources.append(
							{"label": "Gear · %s" % item.display_name, "amount": modifier_amount}
						)
			var bag_value: Variant = inventory.get("bag", [])
			if bag_value is Array:
				for stack_value: Variant in bag_value:
					if not stack_value is Dictionary:
						continue
					var bag_stack: Dictionary = stack_value
					if bag_stack.is_empty():
						continue
					var bag_item: ItemDef = _inventory_service.get_item_definition(
						StringName(str(bag_stack.get("id", "")))
					)
					if bag_item == null:
						continue
					(
						equipment_sources
						. append(
							{
								"name": bag_item.display_name,
								"amount": ActionValue.to_int(bag_stack.get("amount", 1)),
								"status": "Satchel",
							}
						)
					)
			active_buffs = _inventory_service._get_active_period_buffs(campaign_id, career_id)
	var buff_skill_sources: Dictionary = {}
	var buff_exposure_sources: Array[Dictionary] = []
	for buff_id: Variant in active_buffs:
		var buff: Dictionary = ActionValue.to_dictionary(active_buffs[buff_id])
		var buff_name: String = str(buff.get("display_name", str(buff_id).capitalize()))
		var modifiers: Dictionary = ActionValue.to_dictionary(buff.get("modifiers", {}))
		for modifier_key: Variant in modifiers:
			var modifier_name: String = str(modifier_key)
			var modifier_amount: float = ActionValue.to_float(modifiers[modifier_key])
			if modifier_name.begins_with("skill_bonus_"):
				var skill_name: String = modifier_name.trim_prefix("skill_bonus_")
				var sources: Array = buff_skill_sources.get(skill_name, [])
				sources.append({"label": buff_name, "amount": modifier_amount})
				buff_skill_sources[skill_name] = sources
			elif modifier_name == "exposure_risk_delta":
				buff_exposure_sources.append({"label": buff_name, "amount": modifier_amount})
	var skill_rows: Array[Dictionary] = []
	var core_skills: Array[Dictionary] = [
		{"id": "accounting", "label": "Accounting"},
		{"id": "administration", "label": "Administration"},
		{"id": "logistics", "label": "Logistics"},
		{"id": "negotiation", "label": "Negotiation"},
		{"id": "literacy", "label": "Literacy"},
		{"id": "ritual_knowledge", "label": "Ritual Knowledge"},
	]
	for skill_data: Dictionary in core_skills:
		var key: String = str(skill_data["id"])
		var origin_amount: int = ActionValue.to_int(origin_skill_deltas.get(key, 0))
		var background_amount: int = ActionValue.to_int(background_skill_deltas.get(key, 0))
		var career_amount: int = (
			ActionValue.to_int(career_skills.get(key, 0)) - origin_amount - background_amount
		)
		var sources: Array[Dictionary] = []
		if origin_amount != 0:
			(
				sources
				. append(
					{
						"label": "Origin · %s" % str(origin_data.get("display_name", origin_id)),
						"amount": origin_amount,
					}
				)
			)
		if background_amount != 0:
			sources.append({"label": "Apprenticeship", "amount": background_amount})
		if career_amount != 0:
			sources.append({"label": "Career history", "amount": career_amount})
		for source: Dictionary in tree_skill_sources.get(key, []):
			sources.append(source)
		if ability_skill_bonus.has(key):
			sources.append(
				{
					"label": "Ability · %s" % str(armed_ability.get("name", "Armed Ability")),
					"amount": ActionValue.to_float(ability_skill_bonus[key])
				}
			)
		for source: Dictionary in equipment_skill_sources.get(key, []):
			sources.append(source)
		for source: Dictionary in buff_skill_sources.get(key, []):
			sources.append(source)
		(
			skill_rows
			. append(
				{
					"id": key,
					"label": str(skill_data["label"]),
					"value": ActionValue.to_int(context.get("skill_%s" % key, 0)),
					"sources": sources,
				}
			)
		)
	var exposure_sources: Array[Dictionary] = []
	exposure_sources.append_array(tree_exposure_sources)
	if not armed_ability.is_empty() and ability_exposure_delta != 0.0:
		exposure_sources.append(
			{
				"label": "Ability · %s" % str(armed_ability.get("name", "")),
				"amount": ability_exposure_delta
			}
		)
	exposure_sources.append_array(equipment_exposure_sources)
	exposure_sources.append_array(buff_exposure_sources)
	var traits: Array[String] = []
	var attributes: Dictionary = ActionValue.to_dictionary(actor_payload.get("attributes", {}))
	for key: Variant in attributes:
		var amount: float = ActionValue.to_float(attributes[key])
		if amount == 0.0:
			continue
		var prefix: String = "+" if amount > 0.0 else ""
		traits.append("%s %s%s" % [str(key).replace("_", " ").capitalize(), prefix, str(amount)])
	var backgrounds: Array[String] = _background_labels(era, answers)
	return {
		"origin_name": str(origin_data.get("display_name", origin_id)),
		"origin_description": str(origin_data.get("description", "")),
		"backgrounds": backgrounds,
		"traits": traits,
		"skills": skill_rows,
		"exposure_risk_delta": ActionValue.to_float(context.get("exposure_risk_delta", 0.0)),
		"exposure_sources": exposure_sources,
		"travel_cost_delta": ActionValue.to_float(context.get("travel_cost_delta", 0.0)),
		"travel_sources": travel_sources,
		"gear": equipment_sources,
		"armed_ability": armed_ability,
		"well_fed": ActionValue.to_bool(context.get("well_fed", false)),
	}


func _find_origin(era: EraDef, origin_id: String) -> Dictionary:
	if era == null:
		return {}
	var origins_value: Variant = era.metadata.get("origins", [])
	if not origins_value is Array:
		return {}
	for origin_value: Variant in origins_value:
		if not origin_value is Dictionary:
			continue
		var origin: Dictionary = origin_value
		if str(origin.get("id", "")) == origin_id:
			return origin
	return {}


func _background_skill_deltas(era: EraDef, answers: Dictionary) -> Dictionary:
	var result: Dictionary = {}
	if era == null:
		return result
	var questions_value: Variant = era.metadata.get("backstory_questions", [])
	if not questions_value is Array:
		return result
	for question_value: Variant in questions_value:
		if not question_value is Dictionary:
			continue
		var question: Dictionary = question_value
		var question_id: String = str(question.get("id", ""))
		if not answers.has(question_id):
			continue
		var options_value: Variant = question.get("options", [])
		if not options_value is Array:
			continue
		for option_value: Variant in options_value:
			if not option_value is Dictionary:
				continue
			var option: Dictionary = option_value
			if str(option.get("id", "")) != str(answers[question_id]):
				continue
			var modifiers: Dictionary = ActionValue.to_dictionary(option.get("modifiers", {}))
			var deltas: Dictionary = ActionValue.to_dictionary(modifiers.get("skill_deltas", {}))
			for key: Variant in deltas:
				result[str(key)] = (
					ActionValue.to_int(result.get(str(key), 0)) + ActionValue.to_int(deltas[key])
				)
			break
	return result


func _background_labels(era: EraDef, answers: Dictionary) -> Array[String]:
	var result: Array[String] = []
	if era == null:
		return result
	var questions_value: Variant = era.metadata.get("backstory_questions", [])
	if not questions_value is Array:
		return result
	for question_value: Variant in questions_value:
		if not question_value is Dictionary:
			continue
		var question: Dictionary = question_value
		var question_id: String = str(question.get("id", ""))
		if not answers.has(question_id):
			continue
		var options_value: Variant = question.get("options", [])
		if not options_value is Array:
			continue
		for option_value: Variant in options_value:
			if not option_value is Dictionary:
				continue
			var option: Dictionary = option_value
			if str(option.get("id", "")) == str(answers[question_id]):
				result.append(str(option.get("label", option.get("id", ""))))
				break
	return result


func _audit_heat_difficulty_modifier(era: EraDef, audit_heat: int) -> int:
	if era == null:
		return 0
	var curve_value: Variant = era.metadata.get("audit_heat_difficulty_curve", [])
	if not curve_value is Array:
		return 0
	var modifier: int = 0
	for point_value: Variant in curve_value:
		if not point_value is Dictionary:
			continue
		var point: Dictionary = point_value
		var minimum_heat: int = ActionValue.to_int(point.get("minimum_heat", -1))
		if minimum_heat >= 0 and audit_heat >= minimum_heat:
			modifier = maxi(modifier, ActionValue.to_int(point.get("modifier", 0)))
	return maxi(0, modifier)


func build_challenge_context(
	campaign_id: String,
	career_id: String,
	era_id: StringName,
	actor_id: String,
	institution_id: String
) -> Dictionary:
	var context: Dictionary = build_context(
		campaign_id, career_id, era_id, actor_id, institution_id
	)
	var difficulty_modifier: int = ActionValue.to_int(
		context.get("challenge_difficulty_modifier", 0)
	)
	if difficulty_modifier > 0:
		for context_key: Variant in context.keys():
			var key: String = str(context_key)
			if key.begins_with("skill_"):
				context[key] = maxi(0, ActionValue.to_int(context[key]) - difficulty_modifier)
	return context


func _aggregate_work_patterns(campaign_id: String, context: Dictionary) -> void:
	var rows: Array[Dictionary] = _database.query(
		"SELECT payload_json FROM work_records WHERE campaign_id = ? ORDER BY created_tick, id;",
		[campaign_id]
	)
	for row: Dictionary in rows:
		var payload_value: Variant = JSON.parse_string(str(row.get("payload_json", "{}")))
		if not payload_value is Dictionary:
			continue
		var payload: Dictionary = payload_value
		var assignment_id: String = str(payload.get("assignment_id", ""))
		if not assignment_id.is_empty():
			context["assignment_count"] = ActionValue.to_int(context.get("assignment_count", 0)) + 1
			var completed_key: String = "work_completed_%s" % assignment_id
			context[completed_key] = ActionValue.to_int(context.get(completed_key, 0)) + 1
		var action_type: String = str(payload.get("action_type", ""))
		if not action_type.is_empty():
			var action_key: String = "action_count_%s" % action_type
			context[action_key] = ActionValue.to_int(context.get(action_key, 0)) + 1
		var tags_value: Variant = payload.get("record_tags", [])
		if tags_value is Array:
			for tag_value: Variant in tags_value:
				var tag: String = str(tag_value).strip_edges()
				if tag.is_empty():
					continue
				var tag_key: String = "series_tag_%s" % tag
				context[tag_key] = ActionValue.to_int(context.get(tag_key, 0)) + 1


func _count(sql: String, bindings: Array) -> int:
	var rows: Array[Dictionary] = _database.query(sql, bindings)
	return _as_int(rows[0].get("count", 0)) if not rows.is_empty() else 0


func _as_int(value: Variant) -> int:
	return int(str(value))


func _as_float(value: Variant) -> float:
	return float(str(value))


func _as_bool(value: Variant) -> bool:
	var normalized: String = str(value).to_lower()
	return normalized == "true" or normalized == "1"


func validate_assignment_institution(
	campaign_id: String, assignment: AssignmentDef, institution_id: String
) -> bool:
	if institution_id.is_empty():
		return assignment.institution_ids.is_empty()
	var rows: Array[Dictionary] = (
		_database
		. query(
			"""SELECT institution_payload_json FROM institutions
		WHERE campaign_id = ? AND id = ?;""",
			[campaign_id, institution_id]
		)
	)
	if rows.is_empty():
		return false
	if assignment.institution_ids.is_empty():
		return true
	var parsed: Variant = JSON.parse_string(str(rows[0]["institution_payload_json"]))
	var institution_payload: Dictionary = parsed if parsed is Dictionary else {}
	var definition_id: String = str(institution_payload.get("institution_def_id", institution_id))
	for allowed_id: StringName in assignment.institution_ids:
		if str(allowed_id) == definition_id:
			return true
	return false
