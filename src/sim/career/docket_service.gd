class_name DocketService
extends RefCounted

var _database: CampaignDB
var _catalog: ContentCatalog
var _career_engine: CareerEngine
var _evaluator: ConditionEvaluator = ConditionEvaluator.new()


func configure(database: CampaignDB, catalog: ContentCatalog, career_engine: CareerEngine) -> bool:
	if database == null or not database.is_open() or catalog == null or career_engine == null:
		return false
	_database = database
	_catalog = catalog
	_career_engine = career_engine
	return true


func get_current_docket(
	campaign_id: String,
	career_id: String,
	era_id: StringName,
	institution_id: String,
	context: Dictionary
) -> Array[StringName]:
	var career: Dictionary = _career_engine.get_career(campaign_id, career_id)
	if career.is_empty():
		return []
	var state: Dictionary = career.get("career_state", {})
	var period: int = _database._get_campaign_period(campaign_id)
	var stored_value: Variant = state.get("current_docket", null)
	var location_id: String = str(context.get("current_location_id", ""))
	var context_matches: bool = (
		str(state.get("docket_era_id", "")) == str(era_id)
		and str(state.get("docket_institution_id", "")) == institution_id
		and str(state.get("docket_location_id", "")) == location_id
		and ActionValue.to_int(state.get("docket_period", -1)) == period
	)
	if stored_value is Array and context_matches:
		var stored: Array[StringName] = []
		for item: Variant in stored_value:
			var assignment_id: StringName = StringName(str(item))
			if _catalog.assignments.has(assignment_id):
				stored.append(assignment_id)
		return stored
	var draw_context: Dictionary = context.duplicate(true)
	draw_context["clock_period"] = period
	var drawn: Array[StringName] = _draw_docket(
		career, period, era_id, institution_id, draw_context
	)
	state["docket_period"] = period
	state["docket_era_id"] = str(era_id)
	state["docket_institution_id"] = institution_id
	state["docket_location_id"] = location_id
	state["current_docket"] = _to_strings(drawn)
	return drawn if _save_state(campaign_id, career_id, state) else []


func mark_resolved(campaign_id: String, career_id: String, assignment_id: StringName) -> bool:
	var career: Dictionary = _career_engine.get_career(campaign_id, career_id)
	if career.is_empty():
		return false
	var state: Dictionary = career.get("career_state", {})
	var period: int = _database._get_campaign_period(campaign_id)
	var history_value: Variant = state.get("docket_history", {})
	var history: Dictionary = history_value if history_value is Dictionary else {}
	history[str(assignment_id)] = period
	state["docket_history"] = history
	var docket_value: Variant = state.get("current_docket", [])
	var docket: Array = docket_value if docket_value is Array else []
	docket.erase(str(assignment_id))
	state["current_docket"] = docket
	return _save_state(campaign_id, career_id, state)


func advance_period(
	campaign_id: String,
	career_id: String,
	era_id: StringName,
	institution_id: String,
	context: Dictionary
) -> bool:
	var career: Dictionary = _career_engine.get_career(campaign_id, career_id)
	if career.is_empty():
		return false
	var state: Dictionary = career.get("career_state", {})
	var advance_amount: int = maxi(1, ActionValue.to_int(context.get("period_advance_amount", 1)))
	var period: int = _database._get_campaign_period(campaign_id) + advance_amount
	if not _database._set_campaign_period(campaign_id, period):
		return false
	state["docket_period"] = period
	state["docket_era_id"] = str(era_id)
	state["docket_institution_id"] = institution_id
	state["docket_location_id"] = str(context.get("current_location_id", ""))
	var draw_context: Dictionary = context.duplicate(true)
	draw_context["clock_period"] = period
	state["current_docket"] = _to_strings(
		_draw_docket(career, period, era_id, institution_id, draw_context)
	)
	return _save_state(campaign_id, career_id, state)


func get_challenge_encounter(campaign_id: String, challenge_id: String) -> Dictionary:
	if (
		_database == null
		or not _database.is_open()
		or campaign_id.is_empty()
		or challenge_id.is_empty()
	):
		return {}
	var rows: Array[Dictionary] = _database.query(
		"SELECT payload_json FROM challenges WHERE campaign_id = ? AND id = ?;",
		[campaign_id, challenge_id]
	)
	if rows.is_empty():
		return {}
	var payload_value: Variant = JSON.parse_string(str(rows[0].get("payload_json", "{}")))
	if not payload_value is Dictionary:
		return {}
	var payload: Dictionary = payload_value
	var encounter_value: Variant = payload.get("encounter", {})
	return encounter_value if encounter_value is Dictionary else {}


func get_period(campaign_id: String, career_id: String) -> int:
	var career: Dictionary = _career_engine.get_career(campaign_id, career_id)
	var state_value: Variant = career.get("career_state", {}) if not career.is_empty() else {}
	var state: Dictionary = state_value if state_value is Dictionary else {}
	return _database._get_campaign_period(campaign_id)


func _draw_docket(
	career: Dictionary, period: int, era_id: StringName, institution_id: String, context: Dictionary
) -> Array[StringName]:
	var candidates: Array[StringName] = []
	var career_path: StringName = StringName(str(career.get("career_path", "")))
	var campaign_id: String = str(context.get("campaign_id", ""))
	var state: Dictionary = career.get("career_state", {})
	var history_value: Variant = state.get("docket_history", {})
	var history: Dictionary = history_value if history_value is Dictionary else {}
	for assignment_id: StringName in _catalog.assignments:
		var definition: AssignmentDef = _catalog.assignments[assignment_id]
		if not definition.era_ids.has(era_id):
			continue
		if not definition.career_ids.is_empty() and not definition.career_ids.has(career_path):
			continue
		if not definition.institution_ids.is_empty():
			var institution_rows: Array[Dictionary] = (
				_database
				. query(
					"SELECT institution_payload_json FROM institutions WHERE campaign_id = ? AND id = ?;",
					[campaign_id, institution_id]
				)
			)
			if institution_rows.is_empty():
				continue
			var institution_value: Variant = JSON.parse_string(
				str(institution_rows[0].get("institution_payload_json", "{}"))
			)
			var institution_payload: Dictionary = (
				institution_value if institution_value is Dictionary else {}
			)
			if not definition.institution_ids.has(
				StringName(str(institution_payload.get("institution_def_id", institution_id)))
			):
				continue
		var location_ids_value: Variant = definition.metadata.get("location_ids", [])
		var location_ids: Array = location_ids_value if location_ids_value is Array else []
		if not location_ids.is_empty():
			if not location_ids.has(str(context.get("current_location_id", ""))):
				continue
		var last_period: int = ActionValue.to_int(history.get(str(assignment_id), -100000))
		var one_shot: bool = ActionValue.to_bool(definition.metadata.get("one_shot", false))
		if one_shot and history.has(str(assignment_id)):
			continue
		var cooldown: int = maxi(
			0, ActionValue.to_int(definition.metadata.get("cooldown_periods", 0))
		)
		if history.has(str(assignment_id)) and period - last_period <= cooldown:
			continue
		if not definition.precondition_expr.is_empty():
			var condition: Dictionary = _evaluator.evaluate_boolean(
				definition.precondition_expr, context
			)
			if (
				not ActionValue.to_bool(condition.get("ok", false))
				or not ActionValue.to_bool(condition.get("value", false))
			):
				continue
		candidates.append(assignment_id)
	candidates.sort()
	if candidates.is_empty():
		return []
	var offset: int = period % candidates.size()
	var rotated: Array[StringName] = []
	for index: int in candidates.size():
		rotated.append(candidates[(index + offset) % candidates.size()])
	var era: EraDef = _catalog.eras.get(era_id)
	var docket_size: int = maxi(
		1,
		(
			ActionValue.to_int(era.metadata.get("assignment_docket_size", candidates.size()))
			if era != null
			else candidates.size()
		)
	)
	var dealt: Array[StringName] = []
	for index: int in mini(docket_size, rotated.size()):
		dealt.append(rotated[index])
	return dealt


func _save_state(campaign_id: String, career_id: String, state: Dictionary) -> bool:
	return _database.execute(
		"UPDATE careers SET career_state_json = ? WHERE campaign_id = ? AND id = ?;",
		[JSON.stringify(state), campaign_id, career_id]
	)


func _to_strings(values: Array[StringName]) -> Array[String]:
	var result: Array[String] = []
	for value: StringName in values:
		result.append(str(value))
	return result
