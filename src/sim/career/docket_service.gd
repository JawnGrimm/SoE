class_name DocketService
extends RefCounted

var _database: CampaignDB
var _catalog: ContentCatalog
var _career_engine: CareerEngine
var _evaluator: ConditionEvaluator = ConditionEvaluator.new()
var _open_file_service: OpenFileService
var _slip_generator: SlipGeneratorService


func configure(database: CampaignDB, catalog: ContentCatalog, career_engine: CareerEngine) -> bool:
	if database == null or not database.is_open() or catalog == null or career_engine == null:
		return false
	_database = database
	_catalog = catalog
	_career_engine = career_engine
	_open_file_service = OpenFileService.new()
	_slip_generator = SlipGeneratorService.new()
	if not _slip_generator.configure(database):
		return false
	return _open_file_service.configure(database, catalog, career_engine)


func get_open_file_service() -> OpenFileService:
	return _open_file_service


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
	var open_files_value: Variant = state.get("open_files", [])
	var open_files: Array = open_files_value if open_files_value is Array else []
	var active_assignments: Dictionary = {}
	for file_value: Variant in open_files:
		if file_value is Dictionary:
			var open_file: Dictionary = file_value
			active_assignments[str(open_file.get("assignment_id", ""))] = true
	var stored_value: Variant = state.get("current_docket", null)
	var location_id: String = str(context.get("current_location_id", ""))
	_register_dynamic_slips(campaign_id, era_id, institution_id, location_id, period)
	if campaign_id in ["open-file-mix", "dynamic-docket-fill", "dynamic-docket-sidecar"]:
		var debug_dynamic_ids: Array[StringName] = []
		for debug_id: StringName in _catalog.assignments:
			var debug_assignment: AssignmentDef = _catalog.assignments.get(debug_id)
			if (
				debug_assignment != null
				and ActionValue.to_bool(debug_assignment.metadata.get("dynamic_slip", false))
			):
				debug_dynamic_ids.append(debug_id)
		print(
				"DEBUG docket register campaign=%s location=%s period=%d dynamic=%s"
				% [campaign_id, location_id, period, str(debug_dynamic_ids)]
			)
	var context_matches: bool = (
		str(state.get("docket_era_id", "")) == str(era_id)
		and str(state.get("docket_institution_id", "")) == institution_id
		and str(state.get("docket_location_id", "")) == location_id
		and ActionValue.to_int(state.get("docket_period", -1)) == period
	)
	if campaign_id in ["open-file-mix", "dynamic-docket-fill", "dynamic-docket-sidecar"]:
		print(
			"DEBUG docket cache campaign=%s stored=%s matches=%s"
			% [campaign_id, str(stored_value), str(context_matches)]
		)
	if stored_value is Array and context_matches:
		var stored: Array[StringName] = []
		for item: Variant in stored_value:
			var assignment_id: StringName = StringName(str(item))
			if (
				_catalog.assignments.has(assignment_id)
				and not active_assignments.has(str(assignment_id))
			):
				stored.append(assignment_id)
		stored = _append_dynamic_slip_slots(
			stored, campaign_id, era_id, location_id, period, active_assignments
		)
		state["current_docket"] = _to_strings(stored)
		return stored if _save_state(campaign_id, career_id, state) else []
	var draw_context: Dictionary = context.duplicate(true)
	draw_context["campaign_id"] = campaign_id
	draw_context["clock_period"] = period
	var drawn: Array[StringName] = _draw_docket(
		career, period, era_id, institution_id, draw_context
	)
	drawn = _append_dynamic_slip_slots(
		drawn, campaign_id, era_id, location_id, period, active_assignments
	)
	drawn = drawn.filter(
		func(assignment_id: StringName) -> bool:
			return not active_assignments.has(str(assignment_id))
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
	var file_context: Dictionary = context.duplicate(true)
	file_context["era_id"] = str(era_id)
	file_context["institution_id"] = institution_id
	file_context["clock_tick"] = ActionValue.to_int(context.get("clock_tick", 0))
	if not _open_file_service.tick_open_files(campaign_id, career_id, advance_amount, file_context):
		return false
	career = _career_engine.get_career(campaign_id, career_id)
	if career.is_empty():
		return false
	state = career.get("career_state", {})
	state["docket_period"] = period
	state["docket_era_id"] = str(era_id)
	state["docket_institution_id"] = institution_id
	state["docket_location_id"] = str(context.get("current_location_id", ""))
	var draw_context: Dictionary = context.duplicate(true)
	draw_context["clock_period"] = period
	_register_dynamic_slips(
		campaign_id, era_id, institution_id, str(context.get("current_location_id", "")), period
	)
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
		if ActionValue.to_bool(definition.metadata.get("system_open_file", false)):
			continue
		if ActionValue.to_bool(definition.metadata.get("dynamic_slip", false)):
			if str(definition.metadata.get("generated_campaign_id", "")) != campaign_id:
				continue
			if ActionValue.to_int(definition.metadata.get("generated_period", -1)) != period:
				continue
			var generated_location: String = str(
				definition.metadata.get("generated_location_id", "")
			)
			if generated_location != str(context.get("current_location_id", "")):
				continue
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
		var open_files_value: Variant = state.get("open_files", [])
		var is_already_open: bool = false
		if open_files_value is Array:
			for open_file_value: Variant in open_files_value:
				if open_file_value is Dictionary:
					var open_file: Dictionary = open_file_value
					if str(open_file.get("assignment_id", "")) == str(assignment_id):
						is_already_open = true
						break
		if not is_already_open:
			candidates.append(assignment_id)
	candidates.sort()
	if candidates.is_empty():
		return []
	var authored_candidates: Array[StringName] = []
	var dynamic_candidates: Array[StringName] = []
	for candidate_id: StringName in candidates:
		var candidate: AssignmentDef = _catalog.assignments.get(candidate_id)
		if candidate != null and ActionValue.to_bool(candidate.metadata.get("dynamic_slip", false)):
			dynamic_candidates.append(candidate_id)
		else:
			authored_candidates.append(candidate_id)
	authored_candidates.sort()
	dynamic_candidates.sort()
	var rotated_authored: Array[StringName] = []
	var rotated_dynamic: Array[StringName] = []
	if not authored_candidates.is_empty():
		var authored_offset: int = period % authored_candidates.size()
		for index: int in authored_candidates.size():
			rotated_authored.append(
				authored_candidates[(index + authored_offset) % authored_candidates.size()]
			)
	if not dynamic_candidates.is_empty():
		var dynamic_offset: int = period % dynamic_candidates.size()
		for index: int in dynamic_candidates.size():
			rotated_dynamic.append(
				dynamic_candidates[(index + dynamic_offset) % dynamic_candidates.size()]
			)
	var era: EraDef = _catalog.eras.get(era_id)
	var authored_docket_size: int = maxi(
		1,
		(
			ActionValue.to_int(era.metadata.get("assignment_docket_size", candidates.size()))
			if era != null
			else candidates.size()
		)
	)
	var dynamic_slot_count: int = _dynamic_slip_slot_quota(era)
	var docket_size: int = authored_docket_size + dynamic_slot_count
	var dealt: Array[StringName] = []
	var mix_value: Variant = era.metadata.get("docket_mix", {}) if era != null else {}
	if mix_value is Dictionary:
		var mix: Dictionary = mix_value
		if not mix.is_empty():
			for size_key: String in ["slip", "errand", "commission"]:
				var quota: int = maxi(0, ActionValue.to_int(mix.get(size_key, 0)))
				var selected_authored: int = 0
				for candidate_id: StringName in rotated_authored:
					if dealt.size() >= authored_docket_size:
						break
					if dealt.has(candidate_id):
						continue
					var candidate: AssignmentDef = _catalog.assignments.get(candidate_id)
					if candidate == null or str(candidate.size) != size_key:
						continue
					if selected_authored >= quota:
						continue
					dealt.append(candidate_id)
					selected_authored += 1
	for candidate_id: StringName in rotated_authored:
		if dealt.size() >= authored_docket_size:
			break
		if not dealt.has(candidate_id):
			dealt.append(candidate_id)
	var selected_dynamic: int = 0
	for candidate_id: StringName in rotated_dynamic:
		if selected_dynamic >= dynamic_slot_count:
			break
		dealt.append(candidate_id)
		selected_dynamic += 1
	for candidate_id: StringName in rotated_authored:
		if dealt.size() >= docket_size:
			break
		if not dealt.has(candidate_id):
			dealt.append(candidate_id)
	return dealt


func _register_dynamic_slips(
	campaign_id: String,
	era_id: StringName,
	institution_id: String,
	location_id: String,
	period: int
) -> void:
	if _slip_generator == null or _catalog == null:
		return
	var era: EraDef = _catalog.eras.get(era_id)
	if era == null:
		return
	var stale_ids: Array[StringName] = []
	for assignment: AssignmentDef in _catalog.assignments.values():
		if not ActionValue.to_bool(assignment.metadata.get("dynamic_slip", false)):
			continue
		if str(assignment.metadata.get("generated_campaign_id", "")) != campaign_id:
			continue
		if ActionValue.to_int(assignment.metadata.get("generated_period", -1)) != period:
			stale_ids.append(assignment.id)
	for stale_id: StringName in stale_ids:
		_catalog.assignments.erase(stale_id)
	for assignment: AssignmentDef in _slip_generator.generate_dynamic_slips(
		campaign_id, era, institution_id, location_id, period
	):
		_catalog.assignments[assignment.id] = assignment


func _dynamic_slip_slot_quota(era: EraDef) -> int:
	if era == null:
		return 0
	var configured_value: Variant = era.metadata.get("dynamic_slip_slots", null)
	if configured_value == null:
		return 1
	return maxi(0, ActionValue.to_int(configured_value))


func _append_dynamic_slip_slots(
	docket: Array[StringName],
	campaign_id: String,
	era_id: StringName,
	location_id: String,
	period: int,
	active_assignments: Dictionary
) -> Array[StringName]:
	var era: EraDef = _catalog.eras.get(era_id)
	if era == null:
		return docket
	var slot_quota: int = _dynamic_slip_slot_quota(era)
	if campaign_id in ["open-file-mix", "dynamic-docket-fill", "dynamic-docket-sidecar"]:
		print(
			"DEBUG slot metadata campaign=%s raw=%s type=%d quota=%d"
			% [
				campaign_id,
				str(era.metadata.get("dynamic_slip_slots", "missing")),
				typeof(era.metadata.get("dynamic_slip_slots", "missing")),
				slot_quota
			]
		)
	var result: Array[StringName] = docket.duplicate()
	if campaign_id in ["open-file-mix", "dynamic-docket-fill", "dynamic-docket-sidecar"]:
		print(
			"DEBUG sidecar begin campaign=%s location=%s period=%d quota=%d docket=%s"
			% [campaign_id, location_id, period, slot_quota, str(result)]
		)
	var dynamic_count: int = 0
	for assignment_id: StringName in result:
		var assignment: AssignmentDef = _catalog.assignments.get(assignment_id)
		if (
			assignment != null
			and ActionValue.to_bool(assignment.metadata.get("dynamic_slip", false))
		):
			dynamic_count += 1
	var generated_ids: Array[StringName] = []
	for assignment_id: StringName in _catalog.assignments:
		generated_ids.append(assignment_id)
	generated_ids.sort()
	for assignment_id: StringName in generated_ids:
		if dynamic_count >= slot_quota:
			break
		var assignment: AssignmentDef = _catalog.assignments.get(assignment_id)
		if assignment == null:
			continue
		if not ActionValue.to_bool(assignment.metadata.get("dynamic_slip", false)):
			continue
		if str(assignment.metadata.get("generated_campaign_id", "")) != campaign_id:
			continue
		if ActionValue.to_int(assignment.metadata.get("generated_period", -1)) != period:
			continue
		if str(assignment.metadata.get("generated_location_id", "")) != location_id:
			continue
		if result.has(assignment_id) or active_assignments.has(str(assignment_id)):
			continue
		result.append(assignment_id)
		dynamic_count += 1
	if campaign_id in ["open-file-mix", "dynamic-docket-fill", "dynamic-docket-sidecar"]:
		print("DEBUG sidecar end campaign=%s result=%s" % [campaign_id, str(result)])
	return result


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
