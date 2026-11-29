class_name ChallengePreviewService
extends RefCounted

var _database: CampaignDB
var _catalog: ContentCatalog
var _career_engine: CareerEngine
var _context_builder: ActionContextBuilder
var _evaluator: ConditionEvaluator = ConditionEvaluator.new()


func configure(
	database: CampaignDB,
	catalog: ContentCatalog,
	career_engine: CareerEngine,
	context_builder: ActionContextBuilder
) -> bool:
	if database == null or catalog == null or career_engine == null or context_builder == null:
		return false
	_database = database
	_catalog = catalog
	_career_engine = career_engine
	_context_builder = context_builder
	return true


func preview_options(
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
							var context: Dictionary = _context_builder.build_challenge_context(
								campaign_id, career_id, era_id, actor_id, institution_id
							)
							var ability_preview: Dictionary = _ability_preview(context)
							preview["ability_preview"] = ability_preview
							for option: Dictionary in definition.resolution_options:
								var condition_expr: String = str(option.get("condition_expr", ""))
								var available: bool = true
								var reason: String = ""
								var required_skills: Dictionary = ActionValue.to_dictionary(
									option.get("required_skills", {})
								)
								var skill_checks: Array[Dictionary] = _build_skill_checks(
									required_skills, context
								)
								for check: Dictionary in skill_checks:
									if not ActionValue.to_bool(check.get("passed", false)):
										available = false
										reason = str(check.get("text", "A required skill is missing."))
										break
								if not condition_expr.is_empty():
									var condition: Dictionary = _evaluator.evaluate_boolean(
										condition_expr, context
									)
									available = (
										ActionValue.to_bool(condition.get("ok", false))
										and ActionValue.to_bool(condition.get("value", false))
									)
									if not condition_expr.is_empty():
										var condition: Dictionary = _evaluator.evaluate_boolean(
											condition_expr, context
										)
										available = (
											ActionValue.to_bool(condition.get("ok", false))
											and ActionValue.to_bool(condition.get("value", false))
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
											"skill_checks": skill_checks,
											"ability_preview": ability_preview,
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


func _build_skill_checks(required_skills: Dictionary, context: Dictionary) -> Array[Dictionary]:
	var checks: Array[Dictionary] = []
	for skill_key: Variant in required_skills:
		var key: String = str(skill_key)
		var required_value: Variant = required_skills[skill_key]
		var current: int = ActionValue.to_int(context.get("skill_%s" % key, 0))
		var required: int = ActionValue.to_int(required_value)
		var valid_requirement: bool = required_value is int and required >= 0
		var passed: bool = valid_requirement and current >= required
		var shortfall: int = maxi(0, required - current)
		var label: String = key.replace("_", " ").capitalize()
		var status: String = ""
		if passed:
			status = "✓"
		elif valid_requirement:
			status = "— Need %d more" % shortfall
		else:
			status = "— Invalid requirement"
		checks.append(
			{
				"key": key,
				"label": label,
				"current": current,
				"required": required,
				"passed": passed,
				"shortfall": shortfall,
				"text": "[%s %d %s]" % [label, required, status],
			}
		)
	return checks


func _ability_preview(context: Dictionary) -> Dictionary:
	var ability_id: StringName = StringName(str(context.get("armed_ability_id", "")))
	if ability_id.is_empty():
		return {}
	var ability: AbilityDef = _catalog.abilities.get(ability_id)
	if ability == null:
		return {}
	var effects: PackedStringArray = []
	var skill_bonus: Dictionary = ability.skill_bonus.duplicate(true)
	var extra_bonus: Variant = ability.modifiers.get("skill_bonus", {})
	if extra_bonus is Dictionary:
		for key: Variant in extra_bonus:
			skill_bonus[str(key)] = (
				ActionValue.to_int(skill_bonus.get(str(key), 0))
				+ ActionValue.to_int(extra_bonus[key])
			)
	for key: Variant in skill_bonus:
		var amount: int = ActionValue.to_int(skill_bonus[key])
		if amount != 0:
			effects.append(
				"%s%s %s"
				% [
					"+" if amount > 0 else "",
					str(amount),
					str(key).replace("_", " ").capitalize(),
				]
			)
	var exposure: float = (
		ability.exposure_risk_delta
		+ ActionValue.to_float(ability.modifiers.get("exposure_risk_delta", 0.0))
	)
	if exposure != 0.0:
		effects.append(
			"%s%d%% Exposure Risk"
			% ["−" if exposure < 0.0 else "+", roundi(absf(exposure) * 100.0)]
		)
	if not ability.unlocks_action_tag.is_empty():
		effects.append("Enables %s action" % str(ability.unlocks_action_tag).replace("_", " "))
	return {
		"id": str(ability.id),
		"name": ability.display_name,
		"summary": " · ".join(effects) if not effects.is_empty() else str(ability.effect_kind).capitalize(),
		"effect_kind": str(ability.effect_kind),
	}


func _campaign_era_matches(campaign_id: String, era_id: StringName) -> bool:
	var rows: Array[Dictionary] = _database.query(
		"SELECT meta_value FROM schema_meta WHERE meta_key = ?;", ["campaign_era:%s" % campaign_id]
	)
	return rows.is_empty() or str(rows[0].get("meta_value", "")) == str(era_id)


func _ready() -> bool:
	return _database != null and _database.is_open() and _catalog != null
