class_name ActionResolver
extends RefCounted

var _database: CampaignDB
var _catalog: ContentCatalog
var _rng: SimRng
var _clock: SimClock
var _career_engine: CareerEngine
var _world_engine: WorldEngine
var _evaluator: ConditionEvaluator = ConditionEvaluator.new()


func configure(database: CampaignDB, catalog: ContentCatalog, rng: SimRng, clock: SimClock) -> bool:
	if database == null or not database.is_open() or catalog == null:
		return false
	if rng == null or clock == null:
		return false
	_database = database
	_catalog = catalog
	_rng = rng
	_clock = clock
	_career_engine = CareerEngine.new()
	_world_engine = WorldEngine.new()
	return (
		_career_engine.configure(database, catalog) and _world_engine.configure(database, catalog)
	)


func preview_assignment_actions(
	campaign_id: String,
	career_id: String,
	actor_id: String,
	era_id: StringName,
	institution_id: String,
	assignment_id: StringName
) -> Dictionary:
	var preview: Dictionary = {"ok": false, "message": "", "actions": []}
	var failure_message: String = ""
	var assignment: AssignmentDef = null
	var career: Dictionary = {}
	if not _ready():
		failure_message = "The action resolver is not configured."
	elif not _campaign_era_matches(campaign_id, era_id):
		failure_message = "The campaign era does not match this assignment."
	else:
		assignment = _catalog.assignments.get(assignment_id)
		if assignment == null or not assignment.era_ids.has(era_id):
			failure_message = "This assignment is unavailable in the current era."
		else:
			career = _career_engine.get_career(campaign_id, career_id)
			if career.is_empty() or str(career.get("actor_id", "")) != actor_id:
				failure_message = "The selected career does not belong to this actor."
			else:
				var career_path: StringName = StringName(str(career.get("career_path", "")))
				if (
					not assignment.career_ids.is_empty()
					and not assignment.career_ids.has(career_path)
				):
					failure_message = "This assignment is not available to this career."
				elif not _validate_assignment_institution(campaign_id, assignment, institution_id):
					failure_message = "This assignment belongs to another institution."
	if failure_message.is_empty() and assignment != null:
		var unavailable_reason: String = ""
		var skills_value: Variant = career.get("skills", {})
		var skills: Dictionary = skills_value if skills_value is Dictionary else {}
		for skill_key: Variant in assignment.required_skills:
			var required: Variant = assignment.required_skills[skill_key]
			if not required is int:
				unavailable_reason = "The assignment has an invalid skill requirement."
				break
			if _as_int(skills.get(str(skill_key), 0)) < int(str(required)):
				unavailable_reason = (
					"Required skill: %s %s." % [str(skill_key).replace("_", " "), str(required)]
				)
				break
		var context: Dictionary = _build_context(
			campaign_id, career_id, era_id, actor_id, institution_id
		)
		if unavailable_reason.is_empty() and not assignment.precondition_expr.is_empty():
			var precondition: Dictionary = _evaluator.evaluate_boolean(
				assignment.precondition_expr, context
			)
			if (
				not _as_bool(precondition.get("ok", false))
				or not _as_bool(precondition.get("value", false))
			):
				unavailable_reason = "The institution lacks the resources required for this work."
		var actions: Array[Dictionary] = []
		for action_type: StringName in assignment.allowed_actions:
			var outcome_value: Variant = assignment.action_outcomes.get(
				action_type, assignment.action_outcomes.get(str(action_type), {})
			)
			if not outcome_value is Dictionary:
				continue
			var outcome: Dictionary = outcome_value
			var official_value: Variant = outcome.get("official", outcome)
			var official: Dictionary = official_value if official_value is Dictionary else {}
			var is_forged: bool = action_type == &"forge"
			var action_reason: String = unavailable_reason
			if is_forged and not assignment.forgery_allowed:
				action_reason = "Forgery is not permitted for this assignment."
			(
				actions
				. append(
					{
						"id": str(action_type),
						"label": _action_label(action_type),
						"available": action_reason.is_empty(),
						"reason": action_reason,
						"outcome": str(official.get("outcome", "resolved")),
						"consequence": str(official.get("consequence", "")),
						"xp_delta": _as_int(official.get("xp_delta", outcome.get("xp_delta", 0))),
						"is_forged": is_forged,
						"exposure_risk": assignment.base_exposure_risk if is_forged else 0.0,
					}
				)
			)
		preview["actions"] = actions
		preview["ok"] = not actions.is_empty()
		if actions.is_empty():
			failure_message = "No valid actions are authored for this assignment."
	preview["message"] = failure_message
	return preview


func preview_challenge_options(
	campaign_id: String,
	challenge_id: String,
	career_id: String,
	actor_id: String,
	era_id: StringName
) -> Dictionary:
	var preview: Dictionary = {"ok": false, "message": "", "options": []}
	var failure_message: String = ""
	var options: Array[Dictionary] = []
	if not _ready():
		failure_message = "The action resolver is not configured."
	elif not _campaign_era_matches(campaign_id, era_id):
		failure_message = "The campaign era does not match this challenge."
	else:
		var challenge_rows: Array[Dictionary] = (
			_database
			. query(
				"""SELECT actor_id, status, payload_json, institution_id
			FROM challenges WHERE campaign_id = ? AND id = ?;""",
				[campaign_id, challenge_id]
			)
		)
		if challenge_rows.is_empty() or str(challenge_rows[0].get("actor_id", "")) != actor_id:
			failure_message = "This challenge does not belong to the current actor."
		else:
			var challenge_row: Dictionary = challenge_rows[0]
			if str(challenge_row.get("status", "")) != "open":
				failure_message = "This challenge has already been resolved."
			else:
				var career: Dictionary = _career_engine.get_career(campaign_id, career_id)
				if career.is_empty() or str(career.get("actor_id", "")) != actor_id:
					failure_message = "The selected career does not belong to this actor."
				else:
					var payload_value: Variant = JSON.parse_string(
						str(challenge_row.get("payload_json", "{}"))
					)
					if not payload_value is Dictionary:
						failure_message = "The challenge record is malformed."
					else:
						var challenge_payload: Dictionary = payload_value
						var definition_id: StringName = StringName(
							str(challenge_payload.get("definition_id", ""))
						)
						var definition: ChallengeDef = _catalog.challenges.get(definition_id)
						if definition == null or not definition.era_ids.has(era_id):
							failure_message = "The challenge definition is unavailable."
						else:
							var institution_id: String = str(
								challenge_row.get("institution_id", "")
							)
							var context: Dictionary = _build_context(
								campaign_id, career_id, era_id, actor_id, institution_id
							)
							for option: Dictionary in definition.resolution_options:
								var condition_expr: String = str(option.get("condition_expr", ""))
								var available: bool = true
								var reason: String = ""
								if not condition_expr.is_empty():
									var condition: Dictionary = _evaluator.evaluate_boolean(
										condition_expr, context
									)
									available = (
										_as_bool(condition.get("ok", false))
										and _as_bool(condition.get("value", false))
									)
									if not available:
										reason = ("The conditions for this resolution are not met.")
								var effects_value: Variant = option.get("effects", {})
								var effects: Dictionary = (
									effects_value if effects_value is Dictionary else {}
								)
								(
									options
									. append(
										{
											"id": str(option.get("id", "")),
											"label":
											str(option.get("label", option.get("id", "Resolve"))),
											"available": available,
											"reason": reason,
											"outcome": str(effects.get("outcome", "resolved")),
											"consequence": str(effects.get("consequence", "")),
										}
									)
								)
	preview["options"] = options
	preview["ok"] = not options.is_empty()
	if options.is_empty() and failure_message.is_empty():
		failure_message = "No resolution options are authored for this challenge."
	preview["message"] = failure_message
	return preview


func _action_label(action_type: StringName) -> String:
	match action_type:
		&"stamp":
			return "Stamp the official record"
		&"forge":
			return "Alter the record"
		&"ally":
			return "Seek a witness"
		&"silence":
			return "Leave the matter unrecorded"
		_:
			return str(action_type).replace("_", " ").capitalize()


func resolve_assignment(command: ActionCommand) -> ResolutionResult:
	var result: ResolutionResult = _new_result()
	if not _valid_command(command, &"resolve_assignment"):
		return _reject(result, &"invalid_command", "Assignment command is invalid.")
	var snapshot: Dictionary = _snapshot()
	if not _database.begin_transaction():
		return _reject(result, &"transaction_failed", "Could not begin transaction.")
	var failure_code: StringName = &""
	var failure_message: String = ""
	var payload: Dictionary = command.payload
	var campaign_id: String = str(payload.get("campaign_id", ""))
	var career_id: String = str(payload.get("career_id", ""))
	var assignment_id: StringName = StringName(str(payload.get("assignment_id", "")))
	var assignment: AssignmentDef = _catalog.assignments.get(assignment_id)
	var era_id: StringName = StringName(str(payload.get("era_id", "")))
	var action_type: StringName = StringName(str(payload.get("action_type", "")))
	var is_forged: bool = _as_bool(payload.get("is_forged", false))
	var institution_id: String = str(payload.get("institution_id", ""))
	var record_id: String = _command_record_id(command)
	var failure_context: Dictionary = {}
	var challenges: Array[String] = []
	var epics: Array[String] = []
	var advanced: Array[Dictionary] = []
	while true:
		if assignment == null or campaign_id.is_empty() or career_id.is_empty():
			failure_code = &"invalid_assignment"
			failure_message = "Assignment definition or career missing."
			break
		if not _campaign_era_matches(campaign_id, era_id):
			failure_code = &"wrong_campaign_era"
			failure_message = "Command era does not match the active campaign era."
			break
		var career: Dictionary = _career_engine.get_career(campaign_id, career_id)
		if career.is_empty() or str(career["actor_id"]) != command.actor_id:
			failure_code = &"career_missing"
			failure_message = "Career does not belong to actor."
			break
		if not assignment.era_ids.has(era_id):
			failure_code = &"wrong_era"
			failure_message = "Assignment is unavailable in this era."
			break
		var career_path: StringName = StringName(str(career["career_path"]))
		if not assignment.career_ids.is_empty() and not assignment.career_ids.has(career_path):
			failure_code = &"wrong_career"
			failure_message = "Assignment is unavailable to this career."
			break
		if not _validate_assignment_institution(campaign_id, assignment, institution_id):
			failure_code = &"wrong_institution"
			failure_message = "Assignment institution is invalid or unavailable."
			break
		if not assignment.allowed_actions.has(action_type):
			failure_code = &"action_not_allowed"
			failure_message = "Action is not allowed."
			break
		if is_forged and not assignment.forgery_allowed:
			failure_code = &"forgery_not_allowed"
			failure_message = "Forgery is not permitted."
			break
		var career_skills: Dictionary = career["skills"]
		for skill_key: Variant in assignment.required_skills:
			var required: Variant = assignment.required_skills[skill_key]
			if not required is int:
				failure_code = &"invalid_skill_requirement"
				failure_message = "Skill requirement is invalid."
				break
			if _as_int(career_skills.get(str(skill_key), 0)) < _as_int(required):
				failure_code = &"skill_check_failed"
				failure_message = "Required skill level not met."
				break
		if not failure_code.is_empty():
			break
		failure_context = _build_context(
			campaign_id, career_id, era_id, command.actor_id, institution_id
		)
		failure_context["has_authority"] = _as_bool(payload.get("has_authority", false))
		if not assignment.precondition_expr.is_empty():
			var precondition: Dictionary = _evaluator.evaluate_boolean(
				assignment.precondition_expr, failure_context
			)
			if (
				not _as_bool(precondition.get("ok", false))
				or not _as_bool(precondition.get("value", false))
			):
				failure_code = &"precondition_failed"
				failure_message = "Assignment precondition failed."
				break
		var outcome_value: Variant = assignment.action_outcomes.get(
			action_type, assignment.action_outcomes.get(str(action_type), {})
		)
		if not outcome_value is Dictionary:
			failure_code = &"invalid_outcome"
			failure_message = "Assignment outcome is invalid."
			break
		var outcome: Dictionary = outcome_value
		var effects: Dictionary = _effects_for_action(outcome, is_forged)
		if not _apply_effects(campaign_id, career_id, command.actor_id, institution_id, effects):
			failure_code = &"effect_failed"
			failure_message = "Assignment effects could not be applied."
			break
		var exposed: bool = false
		if is_forged:
			exposed = _rng.randf() < assignment.base_exposure_risk
		var record_payload: Dictionary = payload.duplicate(true)
		record_payload["exposed"] = exposed
		var record: Dictionary = {
			"campaign_id": campaign_id,
			"actor_id": command.actor_id,
			"institution_id": institution_id,
			"document_type": str(payload.get("document_type", "record")),
			"subject": str(payload.get("subject", assignment.display_name)),
			"outcome": str(effects.get("outcome", "resolved")),
			"consequence": str(effects.get("consequence", "")),
			"created_tick": _clock.tick,
			"source_work_record_id": str(payload.get("source_work_record_id", "")),
			"is_forged": is_forged,
			"action_type": str(action_type),
			"payload": record_payload,
			"consequences": effects,
			"record_id": record_id,
			"era_id": str(era_id),
		}
		if not _career_engine.append_work_record(record):
			failure_code = &"record_failed"
			failure_message = "Could not append work record."
			break
		_clock.advance()
		var context: Dictionary = _build_context(
			campaign_id, career_id, era_id, command.actor_id, institution_id
		)
		context["source_work_record_id"] = record_id
		challenges = _world_engine.evaluate_challenge_triggers(campaign_id, era_id, context)
		epics = _world_engine.evaluate_epic_starts(
			campaign_id, era_id, context, challenges[0] if not challenges.is_empty() else ""
		)
		context = _build_context(campaign_id, career_id, era_id, command.actor_id, institution_id)
		advanced = _world_engine.advance_epics(campaign_id, context)
		if not _apply_epic_advances(campaign_id, career_id, institution_id, advanced):
			failure_code = &"epic_effect_failed"
			failure_message = "Epic stage effects could not be applied."
			break
		break
	if not failure_code.is_empty():
		return _fail(result, snapshot, failure_code, failure_message)
	if not _database.save_simulation_state(campaign_id, _rng, _clock):
		return _fail(result, snapshot, &"state_save_failed", "Could not save simulation state.")
	if not _database.commit_transaction():
		return _fail(result, snapshot, &"commit_failed", "Could not commit assignment.")
	result.accepted = true
	result.result_code = &"assignment_resolved"
	result.resolved_tick = _clock.tick
	result.affected_record_ids.append_array(challenges)
	result.affected_record_ids.append_array(epics)
	for advanced_epic: Dictionary in advanced:
		result.affected_record_ids.append(str(advanced_epic.get("epic_id", "")))
	result.affected_record_ids.append(record_id)
	return result


func resolve_challenge(command: ActionCommand) -> ResolutionResult:
	var result: ResolutionResult = _new_result()
	if not _valid_command(command, &"resolve_challenge"):
		return _reject(result, &"invalid_command", "Challenge command is invalid.")
	var snapshot: Dictionary = _snapshot()
	if not _database.begin_transaction():
		return _reject(result, &"transaction_failed", "Could not begin transaction.")
	var payload: Dictionary = command.payload
	var campaign_id: String = str(payload.get("campaign_id", ""))
	var challenge_id: String = str(payload.get("challenge_id", ""))
	var option_id: String = str(payload.get("option_id", ""))
	var career_id: String = str(payload.get("career_id", ""))
	var era_id: StringName = StringName(str(payload.get("era_id", "")))
	var failure_code: StringName = &""
	var failure_message: String = ""
	var epics: Array[String] = []
	var advanced: Array[Dictionary] = []
	var institution_id: String = ""
	while true:
		if campaign_id.is_empty() or challenge_id.is_empty() or career_id.is_empty():
			failure_code = &"invalid_challenge"
			failure_message = "Challenge command is missing required identifiers."
			break
		if not _campaign_era_matches(campaign_id, era_id):
			failure_code = &"wrong_campaign_era"
			failure_message = "Command era does not match the active campaign era."
			break
		var challenge_rows: Array[Dictionary] = (
			_database
			. query(
				"""SELECT actor_id, status, payload_json, institution_id
			FROM challenges WHERE campaign_id = ? AND id = ?;""",
				[campaign_id, challenge_id]
			)
		)
		if challenge_rows.is_empty() or str(challenge_rows[0]["actor_id"]) != command.actor_id:
			failure_code = &"challenge_missing"
			failure_message = "Challenge does not exist for actor."
			break
		var challenge_row: Dictionary = challenge_rows[0]
		if str(challenge_row["status"]) != "open":
			failure_code = &"challenge_closed"
			failure_message = "Challenge is not open."
			break
		institution_id = str(challenge_row.get("institution_id", ""))
		var career: Dictionary = _career_engine.get_career(campaign_id, career_id)
		if career.is_empty() or str(career["actor_id"]) != command.actor_id:
			failure_code = &"career_missing"
			failure_message = "Career does not belong to actor."
			break
		var challenge_value: Variant = JSON.parse_string(str(challenge_row["payload_json"]))
		if not challenge_value is Dictionary:
			failure_code = &"challenge_invalid"
			failure_message = "Challenge payload is invalid."
			break
		var challenge_payload: Dictionary = challenge_value
		var definition_id: StringName = StringName(str(challenge_payload.get("definition_id", "")))
		var definition: ChallengeDef = _catalog.challenges.get(definition_id)
		if definition == null or not definition.era_ids.has(era_id):
			failure_code = &"challenge_definition_missing"
			failure_message = "Challenge definition is missing or unavailable in this era."
			break
		var selected_option: Dictionary = {}
		for option: Dictionary in definition.resolution_options:
			if str(option.get("id", "")) == option_id:
				selected_option = option
				break
		if selected_option.is_empty():
			failure_code = &"option_missing"
			failure_message = "Resolution option is not defined."
			break
		var context: Dictionary = _build_context(
			campaign_id, career_id, era_id, command.actor_id, institution_id
		)
		var condition_expr: String = str(selected_option.get("condition_expr", ""))
		if not condition_expr.is_empty():
			var condition: Dictionary = _evaluator.evaluate_boolean(condition_expr, context)
			if (
				not _as_bool(condition.get("ok", false))
				or not _as_bool(condition.get("value", false))
			):
				failure_code = &"option_condition_failed"
				failure_message = "Resolution option condition failed."
				break
		var effects_value: Variant = selected_option.get("effects", {})
		if not effects_value is Dictionary:
			failure_code = &"invalid_effects"
			failure_message = "Challenge effects are invalid."
			break
		var challenge_effects: Dictionary = effects_value
		if not _apply_effects(
			campaign_id, career_id, command.actor_id, institution_id, challenge_effects
		):
			failure_code = &"effect_failed"
			failure_message = "Challenge effects could not be applied."
			break
		if not (
			_database
			. execute(
				"UPDATE challenges SET status = 'completed', resolution = ? WHERE campaign_id = ? AND id = ?;",
				[option_id, campaign_id, challenge_id]
			)
		):
			failure_code = &"challenge_update_failed"
			failure_message = "Challenge could not be completed."
			break
		_clock.advance()
		context = _build_context(campaign_id, career_id, era_id, command.actor_id, institution_id)
		epics = _world_engine.evaluate_epic_starts(campaign_id, era_id, context, challenge_id)
		advanced = _world_engine.advance_epics(campaign_id, context)
		if not _apply_epic_advances(campaign_id, career_id, institution_id, advanced):
			failure_code = &"epic_effect_failed"
			failure_message = "Epic stage effects could not be applied."
			break
		break
	if not failure_code.is_empty():
		return _fail(result, snapshot, failure_code, failure_message)
	if not _database.save_simulation_state(campaign_id, _rng, _clock):
		return _fail(result, snapshot, &"state_save_failed", "Could not save simulation state.")
	if not _database.commit_transaction():
		return _fail(result, snapshot, &"commit_failed", "Could not commit challenge.")
	result.accepted = true
	result.result_code = &"challenge_resolved"
	result.resolved_tick = _clock.tick
	result.affected_record_ids.append(challenge_id)
	result.affected_record_ids.append_array(epics)
	for advanced_epic: Dictionary in advanced:
		result.affected_record_ids.append(str(advanced_epic.get("epic_id", "")))
	return result


func advance_period(command: ActionCommand) -> ResolutionResult:
	var result: ResolutionResult = _new_result()
	if not _valid_command(command, &"advance_period"):
		return _reject(result, &"invalid_command", "Period command is invalid.")
	var snapshot: Dictionary = _snapshot()
	if not _database.begin_transaction():
		return _reject(result, &"transaction_failed", "Could not begin transaction.")
	var campaign_id: String = str(command.payload.get("campaign_id", ""))
	var career_id: String = str(command.payload.get("career_id", ""))
	var era_id: StringName = StringName(str(command.payload.get("era_id", "")))
	var institution_id: String = str(command.payload.get("institution_id", ""))
	var amount: int = _as_int(command.payload.get("amount", 1))
	var failure_code: StringName = &""
	var failure_message: String = ""
	var advanced: Array[Dictionary] = []
	while true:
		if amount < 1 or campaign_id.is_empty():
			failure_code = &"invalid_period"
			failure_message = "Period advance amount is invalid."
			break
		if not _campaign_era_matches(campaign_id, era_id):
			failure_code = &"wrong_campaign_era"
			failure_message = "Command era does not match the active campaign era."
			break
		_clock.advance(amount)
		var context: Dictionary = _build_context(
			campaign_id, career_id, era_id, command.actor_id, institution_id
		)
		advanced = _world_engine.advance_epics(campaign_id, context)
		if not _apply_epic_advances(campaign_id, career_id, institution_id, advanced):
			failure_code = &"epic_effect_failed"
			failure_message = "Epic stage effects could not be applied."
			break
		if not _database.save_simulation_state(campaign_id, _rng, _clock):
			failure_code = &"state_save_failed"
			failure_message = "Could not save simulation state."
			break
		break
	if not failure_code.is_empty():
		return _fail(result, snapshot, failure_code, failure_message)
	if not _database.commit_transaction():
		return _fail(result, snapshot, &"commit_failed", "Could not commit period advance.")
	result.accepted = true
	result.result_code = &"period_advanced"
	result.resolved_tick = _clock.tick
	for advanced_epic: Dictionary in advanced:
		result.affected_record_ids.append(str(advanced_epic.get("epic_id", "")))
	return result


func _build_context(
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
		for key: Variant in career["skills"]:
			context["skill_%s" % str(key)] = _as_int(career["skills"][key])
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
	context["forged_count"] = _count(
		"SELECT COUNT(*) AS count FROM work_records WHERE campaign_id = ? AND is_forged = 1;",
		[campaign_id]
	)
	context["record_count"] = _count(
		"SELECT COUNT(*) AS count FROM work_records WHERE campaign_id = ?;", [campaign_id]
	)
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
	return context


func _apply_effects(
	campaign_id: String,
	career_id: String,
	actor_id: String,
	institution_id: String,
	effects: Dictionary
) -> bool:
	var success: bool = true
	var xp_delta: int = _as_int(effects.get("xp_delta", 0))
	if xp_delta < 0:
		success = false
	elif xp_delta > 0:
		success = _career_engine.add_xp(campaign_id, career_id, xp_delta)
	var skill_deltas: Variant = effects.get("skill_deltas", {})
	if success and skill_deltas is Dictionary:
		var skill_dictionary: Dictionary = skill_deltas
		if not skill_dictionary.is_empty():
			success = _career_engine.apply_skill_deltas(campaign_id, career_id, skill_dictionary)
	var resource_deltas: Variant = effects.get("resource_deltas", {})
	if success and resource_deltas is Dictionary:
		var resource_dictionary: Dictionary = resource_deltas
		if not resource_dictionary.is_empty():
			success = not institution_id.is_empty()
			if success:
				success = _world_engine.apply_resource_deltas(
					campaign_id, institution_id, resource_dictionary
				)
	var attribute_deltas: Variant = effects.get("actor_attribute_deltas", {})
	if success and attribute_deltas is Dictionary:
		var attribute_dictionary: Dictionary = attribute_deltas
		if not attribute_dictionary.is_empty():
			success = _apply_actor_attributes(campaign_id, actor_id, attribute_dictionary)
	if success and effects.has("actor_status"):
		success = _set_actor_status(campaign_id, actor_id, str(effects["actor_status"]))
	if success and effects.has("obligation_add"):
		success = _career_engine.add_obligation(campaign_id, career_id, effects["obligation_add"])
	if success and effects.has("obligation_clear"):
		success = _career_engine.clear_obligation(
			campaign_id, career_id, str(effects["obligation_clear"])
		)
	if success and effects.has("career_status"):
		success = _career_engine.set_status(campaign_id, career_id, str(effects["career_status"]))
	if success and effects.has("spawn_descendant"):
		var descendant: Variant = effects["spawn_descendant"]
		success = descendant is Dictionary
		if success:
			var descendant_spec: Dictionary = descendant
			success = _spawn_descendant(campaign_id, actor_id, descendant_spec)
	if success and effects.has("next_era_id"):
		success = _set_campaign_era(campaign_id, str(effects["next_era_id"]))
	return success


func _apply_actor_attributes(campaign_id: String, actor_id: String, deltas: Dictionary) -> bool:
	var rows: Array[Dictionary] = _database.query(
		"SELECT actor_payload_json FROM actors WHERE campaign_id = ? AND id = ?;",
		[campaign_id, actor_id]
	)
	if rows.is_empty():
		return false
	var parsed: Variant = JSON.parse_string(str(rows[0]["actor_payload_json"]))
	var payload: Dictionary = parsed if parsed is Dictionary else {}
	var attributes_value: Variant = payload.get("attributes", {})
	var attributes: Dictionary = attributes_value if attributes_value is Dictionary else {}
	for key: Variant in deltas:
		var delta: Variant = deltas[key]
		if not delta is int and not delta is float:
			return false
		attributes[str(key)] = _as_float(attributes.get(str(key), 0.0)) + _as_float(delta)
	payload["attributes"] = attributes
	return _database.execute(
		"UPDATE actors SET actor_payload_json = ? WHERE campaign_id = ? AND id = ?;",
		[JSON.stringify(payload), campaign_id, actor_id]
	)


func _set_actor_status(campaign_id: String, actor_id: String, status: String) -> bool:
	var rows: Array[Dictionary] = _database.query(
		"SELECT actor_payload_json FROM actors WHERE campaign_id = ? AND id = ?;",
		[campaign_id, actor_id]
	)
	if rows.is_empty():
		return false
	var parsed: Variant = JSON.parse_string(str(rows[0]["actor_payload_json"]))
	var payload: Dictionary = parsed if parsed is Dictionary else {}
	payload["status"] = status
	return _database.execute(
		"UPDATE actors SET actor_payload_json = ? WHERE campaign_id = ? AND id = ?;",
		[JSON.stringify(payload), campaign_id, actor_id]
	)


func _spawn_descendant(campaign_id: String, actor_id: String, spec: Dictionary) -> bool:
	var rows: Array[Dictionary] = (
		_database
		. query(
			"""SELECT actor_kind, lineage_id FROM actors
		WHERE campaign_id = ? AND id = ?;""",
			[campaign_id, actor_id]
		)
	)
	if rows.is_empty():
		return false
	var lineage_id: String = str(rows[0].get("lineage_id", ""))
	var descendant_base_id: String = str(spec.get("actor_id", "")).strip_edges()
	if descendant_base_id.is_empty():
		descendant_base_id = "%s_descendant" % actor_id
	var descendant_id: String = descendant_base_id
	var descendant_name: String = str(spec.get("display_name", ""))
	if lineage_id.is_empty() or descendant_name.is_empty():
		return false
	var generation: int = 2
	while not (
		_database
		. query(
			"SELECT id FROM actors WHERE campaign_id = ? AND id = ?;",
			[campaign_id, descendant_id]
		)
		. is_empty()
	):
		descendant_id = "%s_%d" % [descendant_base_id, generation]
		generation += 1
	return _world_engine.create_actor(
		campaign_id,
		descendant_id,
		descendant_name,
		str(spec.get("actor_kind", str(rows[0]["actor_kind"]))),
		lineage_id,
		actor_id
	)


func _get_campaign_era(campaign_id: String) -> String:
	var key: String = "campaign_era:%s" % campaign_id
	var rows: Array[Dictionary] = _database.query(
		"SELECT meta_value FROM schema_meta WHERE meta_key = ?;", [key]
	)
	return str(rows[0]["meta_value"]) if not rows.is_empty() else ""


func _set_campaign_era(campaign_id: String, era_id: String) -> bool:
	if _catalog.eras.get(StringName(era_id)) == null:
		return false
	var key: String = "campaign_era:%s" % campaign_id
	var rows: Array[Dictionary] = _database.query(
		"SELECT meta_value FROM schema_meta WHERE meta_key = ?;", [key]
	)
	if rows.is_empty():
		return _database.execute(
			"INSERT INTO schema_meta(meta_key, meta_value) VALUES (?, ?);", [key, era_id]
		)
	return _database.execute(
		"UPDATE schema_meta SET meta_value = ? WHERE meta_key = ?;", [era_id, key]
	)


func _campaign_era_matches(campaign_id: String, command_era_id: StringName) -> bool:
	var active_era: String = _get_campaign_era(campaign_id)
	return active_era.is_empty() or active_era == str(command_era_id)


func _validate_assignment_institution(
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


func _effects_for_action(outcome: Dictionary, is_forged: bool) -> Dictionary:
	var selected: Variant = outcome.get("official", outcome)
	var effects: Dictionary = {}
	if selected is Dictionary:
		var selected_dictionary: Dictionary = selected
		effects = selected_dictionary.duplicate(true)
	if is_forged:
		var hidden: Variant = outcome.get("hidden", {})
		if hidden is Dictionary:
			var hidden_effects: Dictionary = hidden
			for key: Variant in hidden_effects:
				effects[key] = hidden_effects[key]
		effects["is_forged"] = true
	return effects


func _apply_epic_advances(
	campaign_id: String, career_id: String, institution_id: String, advances: Array[Dictionary]
) -> bool:
	for advance: Dictionary in advances:
		var actor_id: String = str(advance.get("actor_id", ""))
		var effects_value: Variant = advance.get("effects", {})
		if actor_id.is_empty() or not effects_value is Dictionary:
			return false
		var effects: Dictionary = effects_value
		if not _apply_effects(campaign_id, career_id, actor_id, institution_id, effects):
			return false
	return true


func _count(sql: String, bindings: Array) -> int:
	var rows: Array[Dictionary] = _database.query(sql, bindings)
	return _as_int(rows[0].get("count", 0)) if not rows.is_empty() else 0


func _command_record_id(command: ActionCommand) -> String:
	if not command.command_id.is_empty():
		return command.command_id
	return "work-%s" % str(_rng.next_uint32())


func _valid_command(command: ActionCommand, expected: StringName) -> bool:
	return (
		_ready()
		and command != null
		and command.action_type == expected
		and not command.actor_id.is_empty()
		and command.issued_tick == _clock.tick
	)


func _snapshot() -> Dictionary:
	return {"rng": _rng.save_state(), "clock": _clock.save_state()}


func _restore(snapshot: Dictionary) -> void:
	var rng_value: Variant = snapshot.get("rng", {})
	var clock_value: Variant = snapshot.get("clock", {})
	if rng_value is Dictionary:
		var rng_snapshot: Dictionary = rng_value
		_rng.load_state(rng_snapshot)
	if clock_value is Dictionary:
		var clock_snapshot: Dictionary = clock_value
		_clock.load_state(clock_snapshot)


func _fail(
	result: ResolutionResult, snapshot: Dictionary, code: StringName, message: String
) -> ResolutionResult:
	_database.rollback_transaction()
	_restore(snapshot)
	return _reject(result, code, message)


func _reject(result: ResolutionResult, code: StringName, message: String) -> ResolutionResult:
	result.accepted = false
	result.result_code = code
	result.message = message
	result.resolved_tick = _clock.tick if _clock != null else 0
	return result


func _new_result() -> ResolutionResult:
	return ResolutionResult.new()


func _ready() -> bool:
	return (
		_database != null
		and _database.is_open()
		and _catalog != null
		and _rng != null
		and _clock != null
		and _career_engine != null
		and _world_engine != null
	)


func _as_int(value: Variant) -> int:
	return int(str(value))


func _as_float(value: Variant) -> float:
	return float(str(value))


func _as_bool(value: Variant) -> bool:
	var normalized: String = str(value).to_lower()
	return normalized == "true" or normalized == "1"
