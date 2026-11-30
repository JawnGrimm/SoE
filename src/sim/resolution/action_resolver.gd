# gdlint: disable=max-public-methods
class_name ActionResolver
extends RefCounted

const ACTION_LABELS: Dictionary = {
	&"stamp": "Stamp the official record",
	&"forge": "Alter the record",
	&"ally": "Seek a witness",
	&"silence": "Leave the matter unrecorded",
}

var _database: CampaignDB
var _grudge_ledger: GrudgeLedgerRepository
var _catalog: ContentCatalog
var _rng: SimRng
var _clock: SimClock
var _career_engine: CareerEngine
var _world_engine: WorldEngine
var _context_builder: ActionContextBuilder
var _skill_service: SkillAbilityService
var _inventory_service: InventoryService
var _challenge_preview: ChallengePreviewService
var _docket_service: DocketService
var _open_file_service: OpenFileService
var _evaluator: ConditionEvaluator = ConditionEvaluator.new()


func configure(database: CampaignDB, catalog: ContentCatalog, rng: SimRng, clock: SimClock) -> bool:
	if (
		database == null
		or not database.is_open()
		or catalog == null
		or rng == null
		or clock == null
	):
		return false
	_database = database
	_catalog = catalog
	_rng = rng
	_clock = clock
	return _configure_simulation_services()


func _configure_simulation_services() -> bool:
	_grudge_ledger = _database.get_grudge_ledger_repository() as GrudgeLedgerRepository
	if _grudge_ledger == null:
		return false
	_career_engine = CareerEngine.new()
	_world_engine = WorldEngine.new()
	if not (
		_career_engine.configure(_database, _catalog)
		and _world_engine.configure(_database, _catalog)
	):
		return false
	_skill_service = SkillAbilityService.new()
	_inventory_service = InventoryService.new()
	if not (
		_skill_service.configure(_database, _catalog, _career_engine)
		and _inventory_service.configure(_database, _catalog)
	):
		return false
	return _configure_docket_services()


func _configure_docket_services() -> bool:
	_docket_service = DocketService.new()
	if not _docket_service.configure(_database, _catalog, _career_engine):
		return false
	_open_file_service = _docket_service.get_open_file_service()
	_context_builder = ActionContextBuilder.new()
	if not _context_builder.configure(
		_database, _catalog, _career_engine, _clock, _skill_service, _inventory_service
	):
		return false
	_challenge_preview = ChallengePreviewService.new()
	return _challenge_preview.configure(_database, _catalog, _career_engine, _context_builder)


# gdlint: disable=max-returns
func retire_succession(campaign_id: String, career_id: String, actor_id: String) -> bool:
	if not _ready() or campaign_id.is_empty() or career_id.is_empty() or actor_id.is_empty():
		return false
	var career: Dictionary = _career_engine.get_career(campaign_id, career_id)
	if career.is_empty() or str(career.get("actor_id", "")) != actor_id:
		return false
	var state_value: Variant = career.get("career_state", {})
	var state: Dictionary = state_value if state_value is Dictionary else {}
	if str(state.get("status", "active")) != "active":
		return false
	var career_definition: CareerDef = _catalog.careers.get(
		StringName(str(career.get("career_path", "")))
	)
	if (
		career_definition == null
		or not ActionValue.to_bool(career_definition.metadata.get("retirement_enabled", false))
	):
		return false
	var minimum_periods: int = ActionValue.to_int(
		career_definition.metadata.get("retirement_min_periods", -1)
	)
	if minimum_periods < 0 or _database._get_campaign_period(campaign_id) < minimum_periods:
		return false
	if not _database.begin_transaction():
		return false
	if not _career_engine.set_status(campaign_id, career_id, "retired"):
		_database.rollback_transaction()
		return false
	if not _world_engine._record_career_end_summary(campaign_id, actor_id, career_id):
		_database.rollback_transaction()
		return false
	if not _database.save_simulation_state(campaign_id, _rng, _clock):
		_database.rollback_transaction()
		return false
	if not _database.commit_transaction():
		_database.rollback_transaction()
		return false
	return true


# gdlint: enable=max-returns
func spawn_successor(
	campaign_id: String, parent_actor_id: String, display_name: String, career_path: String = ""
) -> Dictionary:
	var request: Dictionary = _prepare_successor_request(
		campaign_id, parent_actor_id, display_name, career_path
	)
	if request.is_empty() or not _database.begin_transaction():
		return {}
	var successor: Dictionary = _spawn_successor_in_transaction(
		campaign_id, parent_actor_id, request
	)
	if successor.is_empty():
		_database.rollback_transaction()
		return {}
	if not _database.commit_transaction():
		_database.rollback_transaction()
		return {}
	return successor


func _prepare_successor_request(
	campaign_id: String, parent_actor_id: String, display_name: String, career_path: String
) -> Dictionary:
	if not _ready() or campaign_id.is_empty() or parent_actor_id.is_empty():
		return {}
	var parent_rows: Array[Dictionary] = (
		_database
		. query(
			"""SELECT career_path, career_state_json FROM careers
		WHERE campaign_id = ? AND actor_id = ? ORDER BY rowid DESC LIMIT 1;""",
			[campaign_id, parent_actor_id]
		)
	)
	if parent_rows.is_empty():
		return {}
	var state_value: Variant = JSON.parse_string(str(parent_rows[0].get("career_state_json", "{}")))
	var state: Dictionary = state_value if state_value is Dictionary else {}
	if str(state.get("status", "active")) not in ["ended", "exiled", "executed", "retired"]:
		return {}
	var heir_name: String = display_name.strip_edges()
	if heir_name.is_empty():
		return {}
	var requested_path: String = career_path.strip_edges()
	if requested_path.is_empty():
		requested_path = str(parent_rows[0].get("career_path", ""))
	return {"display_name": heir_name, "career_path": requested_path}


func _spawn_successor_in_transaction(
	campaign_id: String, parent_actor_id: String, request: Dictionary
) -> Dictionary:
	var heir_name: String = str(request.get("display_name", ""))
	var requested_path: String = str(request.get("career_path", ""))
	if not _world_engine.spawn_descendant_career(
		campaign_id, parent_actor_id, {"display_name": heir_name, "career_path": requested_path}
	):
		return {}
	var actor_rows: Array[Dictionary] = _database.query(
		"SELECT id, actor_payload_json FROM actors WHERE campaign_id = ?;", [campaign_id]
	)
	var successor_actor_id: String = ""
	var successor_generation: int = -1
	for actor_row: Dictionary in actor_rows:
		var payload_value: Variant = JSON.parse_string(
			str(actor_row.get("actor_payload_json", "{}"))
		)
		var payload: Dictionary = payload_value if payload_value is Dictionary else {}
		if str(payload.get("parent_actor_id", "")) != parent_actor_id:
			continue
		var generation: int = ActionValue.to_int(payload.get("generation_index", 0))
		if generation > successor_generation:
			successor_generation = generation
			successor_actor_id = str(actor_row.get("id", ""))
	if successor_actor_id.is_empty():
		return {}
	var career_rows: Array[Dictionary] = (
		_database
		. query(
			"""SELECT id FROM careers WHERE campaign_id = ? AND actor_id = ?
		ORDER BY rowid DESC LIMIT 1;""",
			[campaign_id, successor_actor_id]
		)
	)
	if career_rows.is_empty():
		return {}
	var successor_career_id: String = str(career_rows[0].get("id", ""))
	if not _database.set_active_career(campaign_id, successor_actor_id, successor_career_id):
		return {}
	if not _database.save_simulation_state(campaign_id, _rng, _clock):
		return {}
	return {
		"actor_id": successor_actor_id,
		"career_id": successor_career_id,
		"display_name": heir_name,
		"generation_index": successor_generation,
	}


func _record_terminal_career_summary(
	campaign_id: String, career_id: String, actor_id: String
) -> bool:
	var career: Dictionary = _career_engine.get_career(campaign_id, career_id)
	if career.is_empty() or str(career.get("actor_id", "")) != actor_id:
		return false
	var state_value: Variant = career.get("career_state", {})
	var state: Dictionary = state_value if state_value is Dictionary else {}
	var status: String = str(state.get("status", "active"))
	if status not in ["ended", "exiled", "executed", "retired"]:
		return true
	return _world_engine._record_career_end_summary(campaign_id, actor_id, career_id)


func get_skill_ability_service() -> SkillAbilityService:
	return _skill_service


func get_inventory_service() -> InventoryService:
	return _inventory_service


func get_open_file_service() -> OpenFileService:
	return _open_file_service


func get_assignment_period(campaign_id: String, career_id: String) -> int:
	return _docket_service.get_period(campaign_id, career_id) if _docket_service != null else 0


func get_assignment_docket(
	campaign_id: String,
	career_id: String,
	era_id: StringName,
	actor_id: String,
	institution_id: String
) -> Array[StringName]:
	if not _ready():
		return []
	var context: Dictionary = _context_builder.build_context(
		campaign_id, career_id, era_id, actor_id, institution_id
	)
	context["campaign_id"] = campaign_id
	return _docket_service.get_current_docket(
		campaign_id, career_id, era_id, institution_id, context
	)


func dispose() -> void:
	if _skill_service != null:
		_skill_service.dispose()
		_skill_service = null


func arm_ability(
	campaign_id: String,
	career_id: String,
	actor_id: String,
	era_id: StringName,
	institution_id: String,
	ability_id: StringName
) -> bool:
	if not _ready():
		return false
	var ability: AbilityDef = _catalog.abilities.get(ability_id)
	var career: Dictionary = _career_engine.get_career(campaign_id, career_id)
	if ability == null or career.is_empty() or str(career.get("actor_id", "")) != actor_id:
		return false
	if not ability.precondition_expr.is_empty():
		var context: Dictionary = _context_builder.build_context(
			campaign_id, career_id, era_id, actor_id, institution_id
		)
		var condition: Dictionary = _evaluator.evaluate_boolean(ability.precondition_expr, context)
		if (
			not ActionValue.to_bool(condition.get("ok", false))
			or not ActionValue.to_bool(condition.get("value", false))
		):
			return false
	return _skill_service.arm_ability(campaign_id, career_id, ability_id, institution_id)


func disarm_ability(campaign_id: String, career_id: String) -> bool:
	return _skill_service.disarm_ability(campaign_id, career_id) if _ready() else false


func preview_assignment_actions(
	campaign_id: String,
	career_id: String,
	actor_id: String,
	era_id: StringName,
	institution_id: String,
	assignment_id: StringName,
	open_file_id: String = ""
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
				elif not _context_builder.validate_assignment_institution(
					campaign_id, assignment, institution_id
				):
					failure_message = "This assignment belongs to another institution."
	if failure_message.is_empty() and assignment != null:
		var unavailable_reason: String = ""
		var context: Dictionary = _context_builder.build_context(
			campaign_id, career_id, era_id, actor_id, institution_id
		)
		if assignment.size != &"slip" and not open_file_id.is_empty():
			var open_file: Dictionary = _open_file_service.get_open_file(
				campaign_id, career_id, assignment.id, open_file_id
			)
			if open_file.is_empty():
				failure_message = "This Open File is no longer active."
				unavailable_reason = failure_message
			else:
				context = _open_file_service.add_context_fields(context, open_file)
		var skill_checks: Array[Dictionary] = _build_skill_checks(
			assignment.required_skills, context
		)
		for check: Dictionary in skill_checks:
			if not ActionValue.to_bool(check.get("passed", false)):
				unavailable_reason = str(check.get("text", "A required skill is missing."))
				break
		var ability_preview: Dictionary = _ability_preview(context)
		preview["skill_checks"] = skill_checks
		preview["ability_preview"] = ability_preview
		preview["margin_options"] = _preview_margin_options(assignment, context)
		var required_tag: String = str(assignment.metadata.get("required_action_tag", ""))
		if (
			unavailable_reason.is_empty()
			and not required_tag.is_empty()
			and not ActionValue.to_bool(context.get("action_tag_%s" % required_tag, false))
		):
			unavailable_reason = "Requires action tag: %s." % required_tag.replace("_", " ")
		if unavailable_reason.is_empty() and not assignment.precondition_expr.is_empty():
			var precondition: Dictionary = _evaluator.evaluate_boolean(
				assignment.precondition_expr, context
			)
			if (
				not ActionValue.to_bool(precondition.get("ok", false))
				or not ActionValue.to_bool(precondition.get("value", false))
			):
				unavailable_reason = "The institution lacks the resources required for this work."
		var actions: Array[Dictionary] = []
		var preview_era: EraDef = _catalog.eras.get(era_id)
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
						"label":
						str(
							ACTION_LABELS.get(
								action_type, str(action_type).replace("_", " ").capitalize()
							)
						),
						"available": action_reason.is_empty(),
						"reason": action_reason,
						"outcome": str(official.get("outcome", "resolved")),
						"consequence": str(official.get("consequence", "")),
						"xp_delta":
						ActionValue.to_int(official.get("xp_delta", outcome.get("xp_delta", 0))),
						"payout_summary":
						PayProfileHelper.preview_summary(
							preview_era, assignment, action_type, outcome, _catalog.items
						),
						"is_forged": is_forged,
						"skill_checks": skill_checks.duplicate(true),
						"ability_preview": ability_preview.duplicate(true),
						"exposure_risk":
						(
							clampf(
								(
									assignment.base_exposure_risk
									+ ActionValue.to_float(context.get("exposure_risk_delta", 0.0))
								),
								0.0,
								1.0
							)
							if is_forged
							else 0.0
						),
					}
				)
			)
		preview["actions"] = actions
		preview["ok"] = not actions.is_empty()
		if actions.is_empty():
			failure_message = "No valid actions are authored for this assignment."
	preview["message"] = failure_message
	return preview


func build_character_sheet(
	campaign_id: String,
	career_id: String,
	era_id: StringName,
	actor_id: String,
	institution_id: String
) -> Dictionary:
	if not _ready():
		return {}
	return _context_builder.build_character_sheet(
		campaign_id, career_id, era_id, actor_id, institution_id
	)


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
		(
			checks
			. append(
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
		)
	return checks


func _preview_margin_options(assignment: AssignmentDef, context: Dictionary) -> Array[Dictionary]:
	var previews: Array[Dictionary] = []
	for margin: Dictionary in assignment.margin_options:
		var condition: Dictionary = _evaluate_margin(margin, context)
		var available: bool = (
			ActionValue.to_bool(condition.get("ok", false))
			and ActionValue.to_bool(condition.get("value", false))
		)
		(
			previews
			. append(
				{
					"id": str(margin.get("id", "")),
					"label": str(margin.get("label", margin.get("id", "Margin"))),
					"description": str(margin.get("description", margin.get("summary", ""))),
					"available": available,
					"reason":
					(
						""
						if available
						else str(
							margin.get(
								"locked_reason", "Requires a skill, tool, or circumstance you lack."
							)
						)
					),
				}
			)
		)
	return previews


func _find_margin_option(assignment: AssignmentDef, margin_id: String) -> Dictionary:
	for margin: Dictionary in assignment.margin_options:
		if str(margin.get("id", "")) == margin_id:
			return margin
	return {}


func _evaluate_margin(margin: Dictionary, context: Dictionary) -> Dictionary:
	var expression: String = str(margin.get("requires_expr", ""))
	if expression.is_empty():
		return {"ok": true, "value": true, "error": ""}
	return _evaluator.evaluate_boolean(expression, context)


func _merge_margin_effects(base_effects: Dictionary, margin: Dictionary) -> Dictionary:
	var result: Dictionary = base_effects.duplicate(true)
	var margin_effects: Dictionary = ActionValue.to_dictionary(margin.get("effects", {}))
	for numeric_key: String in ["xp_delta", "exposure_risk_delta"]:
		var margin_value: Variant = margin_effects.get(numeric_key, margin.get(numeric_key, 0))
		if margin_value is int or margin_value is float:
			result[numeric_key] = (
				ActionValue.to_float(result.get(numeric_key, 0.0))
				+ ActionValue.to_float(margin_value)
			)
	for delta_key: String in ["skill_deltas", "resource_deltas", "actor_attribute_deltas"]:
		var merged: Dictionary = ActionValue.to_dictionary(result.get(delta_key, {})).duplicate(
			true
		)
		var additions: Dictionary = ActionValue.to_dictionary(margin_effects.get(delta_key, {}))
		for key: Variant in additions:
			if delta_key == "skill_deltas":
				merged[str(key)] = (
					ActionValue.to_int(merged.get(str(key), 0)) + ActionValue.to_int(additions[key])
				)
			else:
				merged[str(key)] = (
					ActionValue.to_float(merged.get(str(key), 0.0))
					+ ActionValue.to_float(additions[key])
				)
		if not merged.is_empty():
			result[delta_key] = merged
	var record_tags: Array = []
	var base_tags_value: Variant = result.get("record_tags", [])
	if base_tags_value is Array:
		var base_tags: Array = base_tags_value
		record_tags.append_array(base_tags)
	var margin_tags_value: Variant = margin_effects.get(
		"record_tags", margin.get("record_tags", [])
	)
	if margin_tags_value is Array:
		for tag_value: Variant in margin_tags_value:
			if not record_tags.has(tag_value):
				record_tags.append(tag_value)
	if not record_tags.is_empty():
		result["record_tags"] = record_tags
	for key: Variant in margin_effects:
		if (
			str(key)
			in [
				"xp_delta",
				"exposure_risk_delta",
				"skill_deltas",
				"resource_deltas",
				"actor_attribute_deltas",
				"record_tags"
			]
		):
			continue
		result[key] = margin_effects[key]
	return result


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
			(
				effects
				. append(
					(
						"%s%s %s"
						% [
							"+" if amount > 0 else "",
							str(amount),
							str(key).replace("_", " ").capitalize(),
						]
					)
				)
			)
	var exposure: float = (
		ability.exposure_risk_delta
		+ ActionValue.to_float(ability.modifiers.get("exposure_risk_delta", 0.0))
	)
	if exposure != 0.0:
		effects.append(
			(
				"%s%d%% Exposure Risk"
				% ["−" if exposure < 0.0 else "+", roundi(absf(exposure) * 100.0)]
			)
		)
	if not ability.unlocks_action_tag.is_empty():
		effects.append("Enables %s action" % str(ability.unlocks_action_tag).replace("_", " "))
	return {
		"id": str(ability.id),
		"name": ability.display_name,
		"summary":
		" · ".join(effects) if not effects.is_empty() else str(ability.effect_kind).capitalize(),
		"effect_kind": str(ability.effect_kind),
	}


func preview_challenge_options(
	campaign_id: String,
	challenge_id: String,
	career_id: String,
	actor_id: String,
	era_id: StringName
) -> Dictionary:
	return _challenge_preview.preview_options(
		campaign_id, challenge_id, career_id, actor_id, era_id
	)


func get_challenge_encounter(campaign_id: String, challenge_id: String) -> Dictionary:
	return _docket_service.get_challenge_encounter(campaign_id, challenge_id) if _ready() else {}


func preview_travel(
	campaign_id: String,
	career_id: String,
	actor_id: String,
	era_id: StringName,
	institution_id: String,
	destination_id: String,
	bribe_gate_watch: bool = false
) -> Dictionary:
	if not _ready():
		return {
			"reachable": false,
			"status": "Unavailable",
			"message": "Travel services are unavailable."
		}
	return _preview_travel_route(
		campaign_id, career_id, actor_id, era_id, institution_id, destination_id, bribe_gate_watch
	)


# gdlint: disable=max-returns
func _preview_travel_route(
	campaign_id: String,
	career_id: String,
	actor_id: String,
	era_id: StringName,
	institution_id: String,
	destination_id: String,
	bribe_gate_watch: bool
) -> Dictionary:
	var failure_code: StringName = &""
	var failure_message: String = ""
	var current_id: String = ""
	var initialize_current_location: bool = false
	var bypass_method: String = ""
	var bribe_available: bool = false
	var path: Array[String] = []
	var route_overrides: Dictionary = {}
	var runtime: LocationGraphRuntime = null
	var needs_bribe_selection: bool = false
	while true:
		if (
			campaign_id.is_empty()
			or career_id.is_empty()
			or actor_id.is_empty()
			or destination_id.is_empty()
		):
			failure_code = &"invalid_travel"
			failure_message = "Travel preview is missing campaign, career, actor, or destination."
			break
		if not _campaign_era_matches(campaign_id, era_id):
			failure_code = &"wrong_campaign_era"
			failure_message = "Travel era does not match the active campaign."
			break
		var career: Dictionary = _career_engine.get_career(campaign_id, career_id)
		if career.is_empty() or str(career.get("actor_id", "")) != actor_id:
			failure_code = &"career_missing"
			failure_message = "Travel career does not belong to the actor."
			break
		var era: EraDef = _catalog.eras.get(era_id)
		var graph_path: String = (
			str(era.metadata.get("location_graph_path", "")) if era != null else ""
		)
		if graph_path.is_empty():
			failure_code = &"travel_graph_missing"
			failure_message = "The current era has no location graph."
			break
		runtime = LocationGraphRuntime.new()
		runtime.load_graph_instanced(graph_path)
		if runtime.location_graph == null:
			failure_code = &"travel_graph_invalid"
			failure_message = "The era location graph could not be loaded."
			break
		route_overrides = _database._get_route_overrides(campaign_id)
		LocationGraphState.apply_overrides(runtime, route_overrides)
		for route_unlock: Dictionary in _inventory_service.get_route_unlocks(
			campaign_id, career_id
		):
			var route_from: String = str(route_unlock.get("from_id", ""))
			var route_to: String = str(route_unlock.get("to_id", ""))
			if route_from.is_empty() or route_to.is_empty():
				continue
			route_overrides[route_from + "|" + route_to] = false
			runtime.unlock_edge(route_from, route_to)
			if ActionValue.to_bool(route_unlock.get("bidirectional", false)):
				route_overrides[route_to + "|" + route_from] = false
				runtime.unlock_edge(route_to, route_from)
		current_id = _database._get_current_location(campaign_id, actor_id)
		if current_id.is_empty():
			current_id = str(
				era.metadata.get("starting_location_id", runtime.get_start_or_first_id())
			)
			initialize_current_location = not current_id.is_empty()
		if current_id.is_empty():
			failure_code = &"travel_start_missing"
			failure_message = "The actor has no valid current location."
			break
		if destination_id == current_id:
			failure_code = &"already_at_destination"
			failure_message = "The actor is already at this location."
			break
		if (
			runtime.get_location_node(current_id) == null
			or runtime.get_location_node(destination_id) == null
		):
			failure_code = &"travel_location_missing"
			failure_message = "The current location or destination is not in this era's graph."
			break
		var context: Dictionary = _context_builder.build_context(
			campaign_id, career_id, era_id, actor_id, institution_id
		)
		if (
			destination_id in ["outer_village", "marsh_reed_post"]
			and ActionValue.to_bool(context.get("gate_curfew_active", false))
		):
			var carries_counterfeit_seal: bool = (
				ActionValue.to_bool(context.get("has_item_counterfeit_bronze_seal", false))
				or ActionValue.to_bool(context.get("item_equipped_counterfeit_bronze_seal", false))
			)
			var carries_forged_pass: bool = ActionValue.to_bool(
				context.get("has_item_forged_gate_pass", false)
			)
			var has_authority: bool = (
				ActionValue.to_int(context.get("skill_negotiation", 0)) >= 3
				or ActionValue.to_int(context.get("skill_logistics", 0)) >= 3
				or ActionValue.to_bool(context.get("watch_backing", false))
			)
			if carries_counterfeit_seal:
				bypass_method = "counterfeit_bronze_seal"
			elif carries_forged_pass:
				bypass_method = "forged_gate_pass"
			elif has_authority:
				bypass_method = "authority"
			else:
				var silver_count: int = ActionValue.to_int(
					context.get("item_count_silver_shekel", 0)
				)
				bribe_available = silver_count >= 2
				if bribe_gate_watch and bribe_available:
					bypass_method = "bribe"
				elif bribe_available:
					needs_bribe_selection = true
				else:
					failure_code = &"gate_curfew_active"
					failure_message = (
						"Nabu's curfew is still in force. "
						+ "The city gate watch will not let you pass."
					)
			if failure_code.is_empty() and not bypass_method.is_empty():
				_unlock_gate_route(runtime, route_overrides, destination_id)
			elif failure_code.is_empty() and needs_bribe_selection:
				_unlock_gate_route(runtime, {}, destination_id)
		if failure_code.is_empty():
			path = runtime.find_path_bfs(current_id, destination_id)
			if path.is_empty():
				failure_code = &"route_locked_or_unreachable"
				failure_message = "No unlocked route reaches the selected destination."
		break
	if runtime != null:
		runtime.free()
	var bribe_selection_required: bool = needs_bribe_selection and not path.is_empty()
	bribe_available = ((needs_bribe_selection or bypass_method == "bribe") and not path.is_empty())
	var reachable: bool = failure_code.is_empty() and not bribe_selection_required
	var status: String = "Reachable" if reachable else "Locked or unreachable"
	if failure_code == &"gate_curfew_active":
		status = "Curfew active"
	elif bribe_selection_required:
		status = "Bribe required"
		failure_code = &"gate_bribe_selection_required"
		failure_message = "Select the two-shekel gate bribe to authorize this passage."
	elif failure_code == &"already_at_destination":
		status = "Current location"
	elif failure_code == &"travel_graph_missing" or failure_code == &"travel_graph_invalid":
		status = "Unavailable"
	return {
		"reachable": reachable,
		"status": status,
		"result_code": str(failure_code),
		"message": failure_message,
		"path": path,
		"current_location_id": current_id,
		"initialize_current_location": initialize_current_location,
		"bypass_method": bypass_method,
		"bribe_available": bribe_available,
		"route_overrides": route_overrides,
	}


func _unlock_gate_route(
	runtime: LocationGraphRuntime, overrides: Dictionary, destination_id: String
) -> void:
	runtime.unlock_edge("city_garrison", "outer_village")
	runtime.unlock_edge("outer_village", "city_garrison")
	overrides["city_garrison|outer_village"] = false
	overrides["outer_village|city_garrison"] = false
	if destination_id == "marsh_reed_post":
		runtime.unlock_edge("outer_village", "marsh_reed_post")
		runtime.unlock_edge("marsh_reed_post", "outer_village")
		overrides["outer_village|marsh_reed_post"] = false
		overrides["marsh_reed_post|outer_village"] = false


# gdlint: disable=max-returns
func resolve_travel(command: ActionCommand) -> ResolutionResult:
	var result: ResolutionResult = _new_result()
	if not ActionCommandValidator.is_valid(command, &"travel", _clock, _ready()):
		return _reject(result, &"invalid_command", "Travel command is invalid.")
	var snapshot: Dictionary = _snapshot()
	if not _database.begin_transaction():
		return _reject(result, &"transaction_failed", "Could not begin travel transaction.")
	var payload: Dictionary = command.payload
	var campaign_id: String = str(payload.get("campaign_id", ""))
	var career_id: String = str(payload.get("career_id", ""))
	var era_id: StringName = StringName(str(payload.get("era_id", "")))
	var destination_id: String = str(payload.get("destination_location_id", ""))
	var institution_id: String = str(payload.get("institution_id", ""))
	var failure_code: StringName = &""
	var failure_message: String = ""
	var created_challenges: Array[String] = []
	var created_epics: Array[String] = []
	var advanced_epics: Array[Dictionary] = []
	while true:
		var preview: Dictionary = _preview_travel_route(
			campaign_id,
			career_id,
			command.actor_id,
			era_id,
			institution_id,
			destination_id,
			ActionValue.to_bool(payload.get("bribe_gate_watch", false))
		)
		if not ActionValue.to_bool(preview.get("reachable", false)):
			failure_code = StringName(
				str(preview.get("result_code", "route_locked_or_unreachable"))
			)
			failure_message = str(
				preview.get("message", "No unlocked route reaches the selected destination.")
			)
			break
		var current_id: String = str(preview.get("current_location_id", ""))
		if ActionValue.to_bool(preview.get("initialize_current_location", false)):
			if not _database._set_current_location(campaign_id, command.actor_id, current_id):
				failure_code = &"travel_start_missing"
				failure_message = "The actor's starting location could not be initialized."
				break
		var bypass_method: String = str(preview.get("bypass_method", ""))
		if (
			bypass_method == "bribe"
			and not _inventory_service.consume_item(
				campaign_id, career_id, &"silver_shekel", 2, true
			)
		):
			failure_code = &"gate_bribe_failed"
			failure_message = "The gate watch's two-shekel price could not be paid."
			break
		if (
			not bypass_method.is_empty()
			and not _record_broken_curfew(
				campaign_id,
				career_id,
				command.actor_id,
				era_id,
				institution_id,
				destination_id,
				bypass_method
			)
		):
			failure_code = &"curfew_record_failed"
			failure_message = "The gate passage could not be entered in the work record."
			break
		var path_value: Variant = preview.get("path", [])
		var path: Array = path_value if path_value is Array else []
		var era: EraDef = _catalog.eras.get(era_id)
		var travel_costs: Dictionary = ActionValue.to_dictionary(
			era.metadata.get("travel_costs", {})
		)
		var default_cost: int = maxi(1, ActionValue.to_int(travel_costs.get("default", 1)))
		var total_travel_cost: int = 0
		for hop_index: int in range(1, path.size()):
			var route_key: String = str(path[hop_index - 1]) + "|" + str(path[hop_index])
			var reverse_key: String = str(path[hop_index]) + "|" + str(path[hop_index - 1])
			var hop_cost: int = maxi(
				1,
				ActionValue.to_int(
					travel_costs.get(route_key, travel_costs.get(reverse_key, default_cost))
				)
			)
			total_travel_cost += hop_cost
		var equipment_modifiers: Dictionary = _inventory_service.get_passive_modifiers(
			campaign_id, career_id
		)
		var travel_cost_delta: int = ActionValue.to_int(
			equipment_modifiers.get("travel_cost_delta", 0)
		)
		_clock.advance(maxi(1, total_travel_cost + travel_cost_delta))
		if not _database._set_current_location(campaign_id, command.actor_id, destination_id):
			failure_code = &"location_save_failed"
			failure_message = "Could not update the actor's location."
			break
		var context: Dictionary = _context_builder.build_context(
			campaign_id, career_id, era_id, command.actor_id, institution_id
		)
		context["travel_origin_location_id"] = current_id
		context["travel_destination_location_id"] = destination_id
		context["travel_hops"] = maxi(0, path.size() - 1)
		created_challenges = _world_engine.evaluate_challenge_triggers(campaign_id, era_id, context)
		if (
			not created_challenges.is_empty()
			and not _queue_nabu_milestone(campaign_id, career_id, "first_challenge_warning")
		):
			failure_code = &"mentor_milestone_failed"
			failure_message = "The first challenge warning could not be recorded."
			break
		created_epics = _world_engine.evaluate_epic_starts(
			campaign_id,
			era_id,
			context,
			created_challenges[0] if not created_challenges.is_empty() else ""
		)
		context = _context_builder.build_context(
			campaign_id, career_id, era_id, command.actor_id, institution_id
		)
		advanced_epics = _world_engine.advance_epics(campaign_id, context)
		if not _apply_epic_advances(campaign_id, career_id, institution_id, advanced_epics):
			failure_code = &"epic_effect_failed"
			failure_message = "Travel-triggered epic effects could not be applied."
			break
		break
	if not failure_code.is_empty():
		return _fail(result, snapshot, failure_code, failure_message)
	if not _database.save_simulation_state(campaign_id, _rng, _clock):
		return _fail(result, snapshot, &"state_save_failed", "Could not save travel state.")
	if not _database.commit_transaction():
		return _fail(result, snapshot, &"commit_failed", "Could not commit travel.")
	result.accepted = true
	result.result_code = &"travel_resolved"
	result.resolved_tick = _clock.tick
	result.affected_record_ids.append_array(created_challenges)
	result.affected_record_ids.append_array(created_epics)
	for advanced: Dictionary in advanced_epics:
		result.affected_record_ids.append(str(advanced.get("epic_id", "")))
	return result


# gdlint: enable=max-returns


func _queue_nabu_milestone(campaign_id: String, career_id: String, milestone_id: String) -> bool:
	var career: Dictionary = _career_engine.get_career(campaign_id, career_id)
	if career.is_empty() or milestone_id.is_empty():
		return false
	var career_state: Dictionary = (
		ActionValue.to_dictionary(career.get("career_state", {})).duplicate(true)
	)
	if not career_state.has("nabu_milestones"):
		return true
	var milestone_value: Variant = career_state.get("nabu_milestones", {})
	var milestones: Dictionary = ActionValue.to_dictionary(milestone_value).duplicate(true)
	if ActionValue.to_bool(milestones.get(milestone_id, false)):
		return true
	milestones[milestone_id] = true
	career_state["nabu_milestones"] = milestones
	var pending_value: Variant = career_state.get("pending_nabu_milestones", [])
	var pending: Array = []
	if pending_value is Array:
		var stored_pending: Array = pending_value
		pending = stored_pending.duplicate()
	if not pending.has(milestone_id):
		pending.append(milestone_id)
	career_state["pending_nabu_milestones"] = pending
	if str(career_state.get("pending_nabu_milestone", "")).is_empty():
		career_state["pending_nabu_milestone"] = str(pending[0])
	return _database.execute(
		"UPDATE careers SET career_state_json = ? WHERE campaign_id = ? AND id = ?;",
		[JSON.stringify(career_state), campaign_id, career_id]
	)


func _record_broken_curfew(
	campaign_id: String,
	career_id: String,
	actor_id: String,
	era_id: StringName,
	institution_id: String,
	destination_id: String,
	bypass_method: String
) -> bool:
	var career: Dictionary = _career_engine.get_career(campaign_id, career_id)
	if career.is_empty():
		return false
	var career_state: Dictionary = (
		ActionValue.to_dictionary(career.get("career_state", {})).duplicate(true)
	)
	career_state["broken_curfew"] = true
	career_state["nabu_attitude"] = mini(
		-1, ActionValue.to_int(career_state.get("nabu_attitude", 0)) - 1
	)
	if not _database.execute(
		"UPDATE careers SET career_state_json = ? WHERE campaign_id = ? AND id = ?;",
		[JSON.stringify(career_state), campaign_id, career_id]
	):
		return false
	var record_tags: Array[String] = ["broken_curfew", "underworld_heat"]
	var period: int = _database._get_campaign_period(campaign_id)
	var record_id: String = "broken-curfew-%s-%d" % [campaign_id, _clock.tick]
	var record: Dictionary = {
		"campaign_id": campaign_id,
		"actor_id": actor_id,
		"institution_id": institution_id,
		"document_type": "gate_watch_notice",
		"subject": "Passage beyond the city gate during curfew",
		"outcome": "passed without permission",
		"consequence":
		(
			"The scribe crossed the gate while Nabu's restriction was active. "
			+ "The watch recorded the bypass method: %s." % bypass_method
		),
		"created_tick": _clock.tick,
		"source_work_record_id": "",
		"is_forged": bypass_method in ["counterfeit_bronze_seal", "forged_gate_pass"],
		"action_type": bypass_method,
		"payload":
		{
			"destination_location_id": destination_id,
			"bypass_method": bypass_method,
			"record_tags": record_tags,
		},
		"consequences": {"record_tags": record_tags, "grudge_weight": 1},
		"record_id": record_id,
		"era_id": str(era_id),
		"petitioner_id": "nabu_kudurri_usur",
		"created_period": period,
	}
	return _career_engine.append_work_record(record)


func resolve_marshland_encounter(
	campaign_id: String,
	career_id: String,
	actor_id: String,
	era_id: StringName,
	institution_id: String,
	choice_id: String
) -> bool:
	var succeeded: bool = false
	var transaction_started: bool = false
	var committed: bool = false
	var snapshot: Dictionary = {}
	while true:
		if not _ready() or campaign_id.is_empty() or career_id.is_empty() or actor_id.is_empty():
			break
		if not _campaign_era_matches(campaign_id, era_id):
			break
		var career: Dictionary = _career_engine.get_career(campaign_id, career_id)
		if career.is_empty() or str(career.get("actor_id", "")) != actor_id:
			break
		var current_location: String = _database._get_current_location(campaign_id, actor_id)
		if current_location not in ["outer_village", "marsh_reed_post"]:
			break
		var period: int = _database._get_campaign_period(campaign_id)
		var career_state: Dictionary = ActionValue.to_dictionary(career.get("career_state", {}))
		if ActionValue.to_int(career_state.get("last_marshland_encounter_period", -1)) == period:
			break
		if choice_id not in ["authority", "pay_toll", "surrender_ration", "retreat"]:
			break
		var context: Dictionary = _context_builder.build_context(
			campaign_id, career_id, era_id, actor_id, institution_id
		)
		var authority: bool = _context_builder.has_marshland_authority(context)
		if choice_id == "authority" and not authority:
			break
		if (
			choice_id == "pay_toll"
			and (
				authority
				or _inventory_service.item_count(campaign_id, career_id, &"silver_shekel") < 1
			)
		):
			break
		if (
			choice_id == "surrender_ration"
			and (
				authority
				or _inventory_service.item_count(campaign_id, career_id, &"barley_rations") < 1
			)
		):
			break
		snapshot = _snapshot()
		if not _database.begin_transaction():
			break
		transaction_started = true
		var outcome: String = "held the crossing by authority"
		var action_type: String = "authority"
		var consequence: String = (
			"Iddin-Sin and his brothers accepted the scribe's standing "
			+ "and cleared the crossing."
		)
		var record_tags: Array[String] = ["marshland_authority_shown"]
		var beneficiary_id: String = ""
		var victim_id: String = ""
		var retreat: bool = false
		if choice_id == "pay_toll":
			if not _inventory_service.consume_item(
				campaign_id, career_id, &"silver_shekel", 1, true
			):
				break
			outcome = "paid a marshland toll"
			action_type = "pay_toll"
			consequence = "The barefoot junior clerk surrendered a silver shekel to cross the marsh path."
			record_tags = ["marshland_toll_paid", "underworld_heat"]
			beneficiary_id = "iddin_sin"
			victim_id = actor_id
		elif choice_id == "surrender_ration":
			if not _inventory_service.consume_item(
				campaign_id, career_id, &"barley_rations", 1, true
			):
				break
			outcome = "surrendered a ration"
			action_type = "surrender_ration"
			consequence = "The scribe surrendered a ration rather than risk a fight on the muddy path."
			record_tags = ["marshland_toll_paid", "rations_lost", "underworld_heat"]
			beneficiary_id = "iddin_sin"
			victim_id = actor_id
		elif choice_id == "retreat":
			outcome = "retreated to the city gate"
			action_type = "retreat"
			consequence = (
				"The scribe left the marsh crossing without paying or trying to "
				+ "intimidate the brothers."
			)
			record_tags = ["marshland_retreat"]
			victim_id = actor_id
			retreat = true
		career = _career_engine.get_career(campaign_id, career_id)
		if career.is_empty():
			break
		career_state = ActionValue.to_dictionary(career.get("career_state", {})).duplicate(true)
		career_state["last_marshland_encounter_period"] = period
		career_state["marshland_encounter_resolved"] = true
		career_state["marshland_humiliated"] = (
			not authority and choice_id in ["pay_toll", "surrender_ration", "retreat"]
		)
		if not _database.execute(
			"UPDATE careers SET career_state_json = ? WHERE campaign_id = ? AND id = ?;",
			[JSON.stringify(career_state), campaign_id, career_id]
		):
			break
		if retreat and not _database._set_current_location(campaign_id, actor_id, "city_garrison"):
			break
		var record_id: String = "marshland-encounter-%s-%d" % [campaign_id, period]
		var record: Dictionary = {
			"campaign_id": campaign_id,
			"actor_id": actor_id,
			"institution_id": institution_id,
			"document_type": "marshland_encounter",
			"subject": "Iddin-Sin's marshland toll",
			"outcome": outcome,
			"consequence": consequence,
			"created_tick": _clock.tick,
			"source_work_record_id": "",
			"is_forged": false,
			"action_type": action_type,
			"payload":
			{
				"record_tags": record_tags,
				"beneficiary_actor_id": beneficiary_id,
				"victim_actor_id": victim_id,
				"location_id": "outer_village",
			},
			"consequences": {"record_tags": record_tags},
			"record_id": record_id,
			"era_id": str(era_id),
			"petitioner_id": "iddin_sin",
			"created_period": period,
		}
		if not _career_engine.append_work_record(record):
			break
		if not _database.commit_transaction():
			break
		committed = true
		succeeded = true
		break
	if transaction_started and not committed:
		_database.rollback_transaction()
		_restore(snapshot)
	return succeeded


func resolve_assignment(command: ActionCommand) -> ResolutionResult:
	var result: ResolutionResult = _new_result()
	if not ActionCommandValidator.is_valid(command, &"resolve_assignment", _clock, _ready()):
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
	var is_forged: bool = ActionValue.to_bool(payload.get("is_forged", false))
	var institution_id: String = str(payload.get("institution_id", ""))
	var open_file_id: String = str(payload.get("open_file_id", ""))
	var margin_id: String = str(payload.get("margin_id", ""))
	var selected_margin: Dictionary = {}
	var active_open_file: Dictionary = {}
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
		if not _context_builder.validate_assignment_institution(
			campaign_id, assignment, institution_id
		):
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
		failure_context = _context_builder.build_context(
			campaign_id, career_id, era_id, command.actor_id, institution_id
		)
		if assignment.size != &"slip":
			active_open_file = _open_file_service.get_open_file(
				campaign_id, career_id, assignment_id, open_file_id
			)
			if active_open_file.is_empty():
				failure_code = &"open_file_missing"
				failure_message = "This Errand or Commission must be accepted into Open Files first."
				break
			if not _open_file_service.is_ready_to_resolve(
				campaign_id, career_id, assignment_id, open_file_id
			):
				failure_code = &"open_file_incomplete"
				failure_message = "The file still has required beats to complete."
				break
			var required_pieces_value: Variant = assignment.metadata.get("required_pieces", [])
			var required_pieces: Array = (
				required_pieces_value if required_pieces_value is Array else []
			)
			var collected_value: Variant = active_open_file.get("collected_pieces", [])
			var collected_pieces: Array = collected_value if collected_value is Array else []
			for required_piece_value: Variant in required_pieces:
				if not collected_pieces.has(str(required_piece_value)):
					failure_code = &"open_file_pieces_missing"
					failure_message = (
						"The file is missing required evidence: %s." % str(required_piece_value)
					)
					break
			if not failure_code.is_empty():
				break
			failure_context = _open_file_service.add_context_fields(
				failure_context, active_open_file
			)
		var career_skills: Dictionary = career["skills"]
		for skill_key: Variant in assignment.required_skills:
			var required: Variant = assignment.required_skills[skill_key]
			if not required is int:
				failure_code = &"invalid_skill_requirement"
				failure_message = "Skill requirement is invalid."
				break
			var skill_name: String = str(skill_key).replace("_", " ").capitalize()
			var required_level: int = ActionValue.to_int(required)
			var current_level: int = ActionValue.to_int(
				failure_context.get(
					"skill_%s" % str(skill_key), career_skills.get(str(skill_key), 0)
				)
			)
			if current_level < required_level:
				failure_code = &"skill_check_failed"
				failure_message = "Required skill: %s %d." % [skill_name, required_level]
				break
		if not failure_code.is_empty():
			break
		failure_context["has_authority"] = ActionValue.to_bool(payload.get("has_authority", false))
		var required_tag: String = str(assignment.metadata.get("required_action_tag", ""))
		if (
			not required_tag.is_empty()
			and not ActionValue.to_bool(failure_context.get("action_tag_%s" % required_tag, false))
		):
			failure_code = &"action_tag_locked"
			failure_message = "Required action tag is not active."
			break
		if not assignment.precondition_expr.is_empty():
			var precondition: Dictionary = _evaluator.evaluate_boolean(
				assignment.precondition_expr, failure_context
			)
			if (
				not ActionValue.to_bool(precondition.get("ok", false))
				or not ActionValue.to_bool(precondition.get("value", false))
			):
				failure_code = &"precondition_failed"
				failure_message = "Assignment precondition failed."
				break
		if assignment.size == &"slip":
			var docket_context: Dictionary = failure_context.duplicate(true)
			docket_context["campaign_id"] = campaign_id
			var current_docket: Array[StringName] = _docket_service.get_current_docket(
				campaign_id, career_id, era_id, institution_id, docket_context
			)
			if not current_docket.has(assignment_id):
				failure_code = &"assignment_not_in_docket"
				failure_message = "This assignment is not available on the current period docket."
				break
		if not margin_id.is_empty():
			selected_margin = _find_margin_option(assignment, margin_id)
			if selected_margin.is_empty():
				failure_code = &"margin_invalid"
				failure_message = "The selected Margin does not belong to this assignment."
				break
			var margin_condition: Dictionary = _evaluate_margin(selected_margin, failure_context)
			if (
				not ActionValue.to_bool(margin_condition.get("ok", false))
				or not ActionValue.to_bool(margin_condition.get("value", false))
			):
				failure_code = &"margin_locked"
				failure_message = "The selected Margin requires a skill, tool, or circumstance you lack."
				break
		var outcome_value: Variant = assignment.action_outcomes.get(
			action_type, assignment.action_outcomes.get(str(action_type), {})
		)
		if not outcome_value is Dictionary:
			failure_code = &"invalid_outcome"
			failure_message = "Assignment outcome is invalid."
			break
		var outcome: Dictionary = outcome_value
		var effects: Dictionary = ActionValue.effects_for_action(outcome, is_forged)
		if not selected_margin.is_empty():
			effects = _merge_margin_effects(effects, selected_margin)
		var minor_actor_value: Variant = assignment.metadata.get("minor_actor", {})
		var minor_actor: Dictionary = minor_actor_value if minor_actor_value is Dictionary else {}
		if (
			not minor_actor.is_empty()
			and not _database.persist_minor_actor(campaign_id, minor_actor)
		):
			failure_code = &"minor_actor_persist_failed"
			failure_message = "The generated petitioner could not be committed to the campaign."
			break
		if not _apply_effects(campaign_id, career_id, command.actor_id, institution_id, effects):
			failure_code = &"effect_failed"
			failure_message = "Assignment effects could not be applied."
			break
		var era: EraDef = _catalog.eras.get(era_id)
		if not PayProfileHelper.apply(
			era, assignment, action_type, _inventory_service, campaign_id, career_id
		):
			failure_code = &"pay_profile_failed"
			failure_message = "The authored employer compensation could not be issued."
			break
		var ability_effects: Dictionary = _skill_service.get_armed_effects(campaign_id, career_id)
		if (
			not ability_effects.is_empty()
			and not _apply_effects(
				campaign_id, career_id, command.actor_id, institution_id, ability_effects
			)
		):
			failure_code = &"ability_effect_failed"
			failure_message = "Armed ability effects could not be applied."
			break
		var exposed: bool = false
		var exposure_risk: float = clampf(
			(
				assignment.base_exposure_risk
				+ ActionValue.to_float(failure_context.get("exposure_risk_delta", 0.0))
				+ (
					ActionValue.to_float(failure_context.get("forgery_risk_delta", 0.0))
					if is_forged
					else 0.0
				)
				+ ActionValue.to_float(effects.get("exposure_risk_delta", 0.0))
			),
			0.0,
			1.0
		)
		if is_forged:
			exposed = _rng.randf() < exposure_risk
		var record_payload: Dictionary = payload.duplicate(true)
		record_payload["exposed"] = exposed
		if not selected_margin.is_empty():
			record_payload["margin_id"] = margin_id
		if not active_open_file.is_empty():
			record_payload["open_file_id"] = str(active_open_file.get("file_id", ""))
			record_payload["collected_pieces"] = active_open_file.get("collected_pieces", [])
		var petitioner_id: String = str(assignment.metadata.get("petitioner_id", ""))
		var petitioner_name: String = str(assignment.metadata.get("petitioner_name", ""))
		record_payload["petitioner_id"] = petitioner_id
		record_payload["petitioner_name"] = petitioner_name
		record_payload["beneficiary_actor_id"] = str(
			effects.get("beneficiary_actor_id", assignment.metadata.get("beneficiary_actor_id", ""))
		)
		record_payload["victim_actor_id"] = str(
			effects.get("victim_actor_id", assignment.metadata.get("victim_actor_id", ""))
		)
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
			"petitioner_id": petitioner_id,
			"created_period": ActionValue.to_int(failure_context.get("clock_period", 0)),
		}
		if not _career_engine.append_work_record(record):
			failure_code = &"record_failed"
			failure_message = "Could not append work record."
			break
		if not _docket_service.mark_resolved(campaign_id, career_id, assignment_id):
			failure_code = &"docket_update_failed"
			failure_message = "Could not update the current assignment docket."
			break
		if (
			assignment.size != &"slip"
			and not _open_file_service.close_open_file(
				campaign_id, career_id, assignment_id, open_file_id
			)
		):
			failure_code = &"open_file_close_failed"
			failure_message = "The resolved Open File could not be closed."
			break
		_clock.advance()
		var context: Dictionary = _context_builder.build_context(
			campaign_id, career_id, era_id, command.actor_id, institution_id
		)
		context["source_work_record_id"] = record_id
		challenges = _world_engine.evaluate_challenge_triggers(campaign_id, era_id, context)
		if not challenges.is_empty():
			if not _queue_nabu_milestone(campaign_id, career_id, "first_challenge_warning"):
				failure_code = &"mentor_milestone_failed"
				failure_message = "The first challenge warning could not be recorded."
				break
		epics = _world_engine.evaluate_epic_starts(
			campaign_id, era_id, context, challenges[0] if not challenges.is_empty() else ""
		)
		context = _context_builder.build_context(
			campaign_id, career_id, era_id, command.actor_id, institution_id
		)
		advanced = _world_engine.advance_epics(campaign_id, context)
		if not _apply_epic_advances(campaign_id, career_id, institution_id, advanced):
			failure_code = &"epic_effect_failed"
			failure_message = "Epic stage effects could not be applied."
			break
		if not _skill_service.consume_armed_ability(campaign_id, career_id):
			failure_code = &"ability_consume_failed"
			failure_message = "Armed ability could not be consumed."
			break
		break
	if (
		failure_code.is_empty()
		and not _record_terminal_career_summary(campaign_id, career_id, command.actor_id)
	):
		failure_code = &"career_legacy_failed"
		failure_message = "Could not preserve the career-end legacy."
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
	if not ActionCommandValidator.is_valid(command, &"resolve_challenge", _clock, _ready()):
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
		var context: Dictionary = _context_builder.build_challenge_context(
			campaign_id, career_id, era_id, command.actor_id, institution_id
		)
		var required_skills: Dictionary = ActionValue.to_dictionary(
			selected_option.get("required_skills", {})
		)
		for skill_key: Variant in required_skills:
			var required_value: Variant = required_skills[skill_key]
			if not required_value is int or ActionValue.to_int(required_value) < 0:
				failure_code = &"invalid_skill_requirement"
				failure_message = "Challenge skill requirement is invalid."
				break
			var skill_name: String = str(skill_key)
			var current_skill: int = ActionValue.to_int(context.get("skill_%s" % skill_name, 0))
			if current_skill < ActionValue.to_int(required_value):
				failure_code = &"skill_check_failed"
				failure_message = (
					"Required skill level not met: %s %d."
					% [
						skill_name.replace("_", " ").capitalize(),
						ActionValue.to_int(required_value)
					]
				)
				break
		if not failure_code.is_empty():
			break
		var condition_expr: String = str(selected_option.get("condition_expr", ""))
		if not condition_expr.is_empty():
			var condition: Dictionary = _evaluator.evaluate_boolean(condition_expr, context)
			if (
				not ActionValue.to_bool(condition.get("ok", false))
				or not ActionValue.to_bool(condition.get("value", false))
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
		if ActionValue.to_bool(challenge_effects.get("redress_grudge", false)):
			var encounter_value: Variant = challenge_payload.get("encounter", {})
			var encounter: Dictionary = encounter_value if encounter_value is Dictionary else {}
			var grudge_id: String = str(encounter.get("grudge_id", ""))
			var resolution_id: String = "%s:%s" % [challenge_id, option_id]
			if (
				grudge_id.is_empty()
				or not _grudge_ledger.mark_grudge_redressed(
					campaign_id,
					grudge_id,
					resolution_id,
					ActionValue.to_int(context.get("clock_period", 0))
				)
			):
				failure_code = &"grudge_redress_failed"
				failure_message = "The grievance could not be marked as redressed."
				break
		var ability_effects: Dictionary = _skill_service.get_armed_effects(campaign_id, career_id)
		if (
			not ability_effects.is_empty()
			and not _apply_effects(
				campaign_id, career_id, command.actor_id, institution_id, ability_effects
			)
		):
			failure_code = &"ability_effect_failed"
			failure_message = "Armed ability effects could not be applied."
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
		context = _context_builder.build_context(
			campaign_id, career_id, era_id, command.actor_id, institution_id
		)
		epics = _world_engine.evaluate_epic_starts(campaign_id, era_id, context, challenge_id)
		advanced = _world_engine.advance_epics(campaign_id, context)
		if not _apply_epic_advances(campaign_id, career_id, institution_id, advanced):
			failure_code = &"epic_effect_failed"
			failure_message = "Epic stage effects could not be applied."
			break
		if not _skill_service.consume_armed_ability(campaign_id, career_id):
			failure_code = &"ability_consume_failed"
			failure_message = "Armed ability could not be consumed."
			break
		break
	if (
		failure_code.is_empty()
		and not _record_terminal_career_summary(campaign_id, career_id, command.actor_id)
	):
		failure_code = &"career_legacy_failed"
		failure_message = "Could not preserve the career-end legacy."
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


func consume_item(command: ActionCommand) -> ResolutionResult:
	var result: ResolutionResult = _new_result()
	if not ActionCommandValidator.is_valid(command, &"consume_item", _clock, _ready()):
		return _reject(result, &"invalid_command", "Consumable command is invalid.")
	var snapshot: Dictionary = _snapshot()
	if not _database.begin_transaction():
		return _reject(result, &"transaction_failed", "Could not begin transaction.")
	var campaign_id: String = str(command.payload.get("campaign_id", ""))
	var career_id: String = str(command.payload.get("career_id", ""))
	var item_id: StringName = StringName(str(command.payload.get("item_id", "")))
	var amount: int = ActionValue.to_int(command.payload.get("amount", 1))
	var failure_code: StringName = &""
	var failure_message: String = ""
	while true:
		var career: Dictionary = _career_engine.get_career(campaign_id, career_id)
		var item: ItemDef = _inventory_service.get_item_definition(item_id)
		if (
			career.is_empty()
			or str(career.get("actor_id", "")) != command.actor_id
			or item == null
			or item.item_kind != &"consumable"
			or amount != 1
		):
			failure_code = &"invalid_consumable"
			failure_message = "This item cannot be consumed."
			break
		var effect_value: Variant = item.metadata.get("consumable_effect", {})
		if not effect_value is Dictionary:
			failure_code = &"consumable_effect_missing"
			failure_message = "This consumable has no authored effect."
			break
		var effect: Dictionary = effect_value if effect_value is Dictionary else {}
		var buff_id: String = str(effect.get("buff_id", ""))
		var duration_periods: int = ActionValue.to_int(effect.get("duration_periods", 0))
		var modifiers_value: Variant = effect.get("modifiers", {})
		if buff_id.is_empty() or duration_periods < 1 or not modifiers_value is Dictionary:
			failure_code = &"invalid_consumable_effect"
			failure_message = "The consumable effect is invalid."
			break
		var modifiers: Dictionary = modifiers_value if modifiers_value is Dictionary else {}
		if not _inventory_service.consume_item(campaign_id, career_id, item_id, amount, true):
			failure_code = &"item_consume_failed"
			failure_message = "The item is not in the satchel."
			break
		if not _inventory_service._activate_period_buff(
			campaign_id,
			career_id,
			buff_id,
			duration_periods,
			modifiers,
			str(effect.get("display_name", buff_id.capitalize()))
		):
			failure_code = &"period_buff_failed"
			failure_message = "The temporary benefit could not be applied."
			break
		break
	if not failure_code.is_empty():
		return _fail(result, snapshot, failure_code, failure_message)
	if not _database.save_simulation_state(campaign_id, _rng, _clock):
		return _fail(result, snapshot, &"state_save_failed", "Could not save consumable use.")
	if not _database.commit_transaction():
		return _fail(result, snapshot, &"commit_failed", "Could not commit consumable use.")
	result.accepted = true
	result.result_code = &"item_consumed"
	result.resolved_tick = _clock.tick
	result.affected_record_ids.append(str(item_id))
	return result


func advance_period(command: ActionCommand) -> ResolutionResult:
	var result: ResolutionResult = _new_result()
	if not ActionCommandValidator.is_valid(command, &"advance_period", _clock, _ready()):
		return _reject(result, &"invalid_command", "Period command is invalid.")
	var snapshot: Dictionary = _snapshot()
	if not _database.begin_transaction():
		return _reject(result, &"transaction_failed", "Could not begin transaction.")
	var campaign_id: String = str(command.payload.get("campaign_id", ""))
	var career_id: String = str(command.payload.get("career_id", ""))
	var era_id: StringName = StringName(str(command.payload.get("era_id", "")))
	var institution_id: String = str(command.payload.get("institution_id", ""))
	var amount: int = ActionValue.to_int(command.payload.get("amount", 1))
	var failure_code: StringName = &""
	var failure_message: String = ""
	var advanced: Array[Dictionary] = []
	var started_epics: Array[String] = []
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
		if not career_id.is_empty():
			var docket_context: Dictionary = _context_builder.build_context(
				campaign_id, career_id, era_id, command.actor_id, institution_id
			)
			docket_context["campaign_id"] = campaign_id
			docket_context["period_advance_amount"] = amount
			if not _docket_service.advance_period(
				campaign_id, career_id, era_id, institution_id, docket_context
			):
				failure_code = &"docket_advance_failed"
				failure_message = "The next assignment docket could not be dealt."
				break
		else:
			var next_period: int = _database._get_campaign_period(campaign_id) + amount
			if not _database._set_campaign_period(campaign_id, next_period):
				failure_code = &"campaign_period_advance_failed"
				failure_message = "The campaign period could not be advanced."
				break
		if (
			not career_id.is_empty()
			and not _inventory_service._clear_period_buffs(campaign_id, career_id)
		):
			failure_code = &"period_buff_clear_failed"
			failure_message = "Temporary period benefits could not be cleared."
			break
		if (
			not career_id.is_empty()
			and not _skill_service.advance_cooldowns(campaign_id, career_id, amount)
		):
			failure_code = &"cooldown_tick_failed"
			failure_message = "Ability cooldowns could not be advanced."
			break
		var context: Dictionary = _context_builder.build_context(
			campaign_id, career_id, era_id, command.actor_id, institution_id
		)
		var completed_challenge_rows: Array[Dictionary] = (
			_database
			. query(
				"""SELECT id FROM challenges
				WHERE campaign_id = ? AND status = 'completed'
				ORDER BY created_tick DESC, id DESC LIMIT 1;""",
				[campaign_id]
			)
		)
		var source_challenge_id: String = (
			str(completed_challenge_rows[0].get("id", ""))
			if not completed_challenge_rows.is_empty()
			else ""
		)
		started_epics = _world_engine.evaluate_epic_starts(
			campaign_id, era_id, context, source_challenge_id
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
	result.affected_record_ids.append_array(started_epics)
	for advanced_epic: Dictionary in advanced:
		result.affected_record_ids.append(str(advanced_epic.get("epic_id", "")))
	return result


func _apply_effects(
	campaign_id: String,
	career_id: String,
	actor_id: String,
	institution_id: String,
	effects: Dictionary
) -> bool:
	var success: bool = true
	var xp_delta: int = ActionValue.to_int(effects.get("xp_delta", 0))
	if xp_delta < 0:
		success = false
	elif xp_delta > 0:
		var career_before_xp: Dictionary = _career_engine.get_career(campaign_id, career_id)
		var rank_before_xp: int = ActionValue.to_int(career_before_xp.get("rank_value", 0))
		success = _career_engine.add_xp(campaign_id, career_id, xp_delta)
		if success:
			var career_after_xp: Dictionary = _career_engine.get_career(campaign_id, career_id)
			if ActionValue.to_int(career_after_xp.get("rank_value", 0)) > rank_before_xp:
				success = _queue_nabu_milestone(campaign_id, career_id, "first_rank_promotion")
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
		success = _world_engine.set_actor_status(
			campaign_id, actor_id, str(effects["actor_status"])
		)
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
	if success and effects.has("travel_to_location"):
		var destination_id: String = str(effects["travel_to_location"])
		var active_era_id: StringName = StringName(_get_campaign_era(campaign_id))
		var active_era: EraDef = _catalog.eras.get(active_era_id)
		var graph_path: String = ""
		if active_era != null:
			graph_path = str(active_era.metadata.get("location_graph_path", ""))
		if graph_path.is_empty():
			success = false
		else:
			var graph_runtime: LocationGraphRuntime = LocationGraphRuntime.new()
			graph_runtime.load_graph_instanced(graph_path)
			var destination_node: LocationNodeData = graph_runtime.get_location_node(destination_id)
			success = (
				destination_node != null
				and _database._set_current_location(campaign_id, actor_id, destination_id)
			)
			graph_runtime.free()
	if success and (effects.has("lock_route") or effects.has("unlock_route")):
		var active_era_id: StringName = StringName(_get_campaign_era(campaign_id))
		var active_era: EraDef = _catalog.eras.get(active_era_id)
		var graph_path: String = ""
		if active_era != null:
			graph_path = str(active_era.metadata.get("location_graph_path", ""))
		var route_lock: bool = effects.has("lock_route")
		var route_spec: Variant = effects.get("lock_route", effects.get("unlock_route", {}))
		var route_specs: Array = route_spec if route_spec is Array else [route_spec]
		if graph_path.is_empty():
			success = false
		else:
			var graph_runtime: LocationGraphRuntime = LocationGraphRuntime.new()
			graph_runtime.load_graph_instanced(graph_path)
			var overrides: Dictionary = _database._get_route_overrides(campaign_id)
			for route_value: Variant in route_specs:
				if not route_value is Dictionary:
					success = false
					break
				var route: Dictionary = route_value
				var from_id: String = str(route.get("from_id", ""))
				var to_id: String = str(route.get("to_id", ""))
				if from_id.is_empty() or to_id.is_empty():
					success = false
					break
				var route_key: String = from_id + "|" + to_id
				if route_lock:
					success = graph_runtime.lock_edge(from_id, to_id)
					overrides[route_key] = true
				else:
					success = graph_runtime.unlock_edge(from_id, to_id)
					overrides[route_key] = false
				if not success:
					break
			if success:
				success = _database._set_route_overrides(campaign_id, overrides)
			graph_runtime.free()
	if success and effects.has("grant_item"):
		success = _apply_inventory_item_effect(
			campaign_id, career_id, effects.get("grant_item", null), false
		)
	if success and effects.has("consume_item"):
		success = _apply_inventory_item_effect(
			campaign_id, career_id, effects.get("consume_item", null), true
		)
	if success and effects.has("next_era_id"):
		success = _set_campaign_era(campaign_id, str(effects["next_era_id"]))
	return success


func _apply_inventory_item_effect(
	campaign_id: String, career_id: String, effect_value: Variant, consume: bool
) -> bool:
	var entries: Array = effect_value if effect_value is Array else [effect_value]
	for entry_value: Variant in entries:
		if not entry_value is Dictionary:
			return false
		var entry: Dictionary = entry_value
		var item_id: StringName = StringName(str(entry.get("id", entry.get("item_id", ""))))
		var amount: int = ActionValue.to_int(entry.get("amount", entry.get("quantity", 1)))
		if item_id == &"" or amount <= 0:
			return false
		var applied: bool = (
			_inventory_service.consume_item(campaign_id, career_id, item_id, amount, true)
			if consume
			else _inventory_service.add_item(campaign_id, career_id, item_id, amount, true)
		)
		if not applied:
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
	var attributes_value: Variant = payload.get("attributes", {})
	var attributes: Dictionary = attributes_value if attributes_value is Dictionary else {}
	for key: Variant in deltas:
		var delta: Variant = deltas[key]
		if not delta is int and not delta is float:
			return false
		attributes[str(key)] = (
			ActionValue.to_float(attributes.get(str(key), 0.0)) + ActionValue.to_float(delta)
		)
	payload["attributes"] = attributes
	return _database.execute(
		"UPDATE actors SET actor_payload_json = ? WHERE campaign_id = ? AND id = ?;",
		[JSON.stringify(payload), campaign_id, actor_id]
	)


func _spawn_descendant(campaign_id: String, actor_id: String, spec: Dictionary) -> bool:
	return _world_engine.spawn_descendant_career(campaign_id, actor_id, spec)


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
	return ActionValue.to_int(rows[0].get("count", 0)) if not rows.is_empty() else 0


func _command_record_id(command: ActionCommand) -> String:
	if not command.command_id.is_empty():
		return command.command_id
	return "work-%s" % str(_rng.next_uint32())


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
	if _skill_service != null:
		_skill_service._reload_current()
		_skill_service._notify_state_changed()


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
		and _skill_service != null
		and _challenge_preview != null
		and _docket_service != null
	)
