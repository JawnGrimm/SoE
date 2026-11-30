class_name OpenFileService
extends RefCounted

var _database: CampaignDB
var _catalog: ContentCatalog
var _career_engine: CareerEngine
var _grudge_ledger: GrudgeLedgerRepository
var _evaluator: ConditionEvaluator = ConditionEvaluator.new()


func configure(database: CampaignDB, catalog: ContentCatalog, career_engine: CareerEngine) -> bool:
	if database == null or not database.is_open() or catalog == null or career_engine == null:
		return false
	_database = database
	_catalog = catalog
	_career_engine = career_engine
	_grudge_ledger = database.get_grudge_ledger_repository()
	return _grudge_ledger != null


func get_open_files(campaign_id: String, career_id: String) -> Array[Dictionary]:
	var files: Array[Dictionary] = []
	var career: Dictionary = _career_engine.get_career(campaign_id, career_id)
	if career.is_empty():
		return files
	var state: Dictionary = ActionValue.to_dictionary(career.get("career_state", {}))
	var value: Variant = state.get("open_files", [])
	if not value is Array:
		return files
	for file_value: Variant in value:
		if file_value is Dictionary:
			var open_file: Dictionary = file_value
			files.append(open_file.duplicate(true))
	return files


func get_open_file(
	campaign_id: String, career_id: String, assignment_id: StringName, file_id: String = ""
) -> Dictionary:
	for file: Dictionary in get_open_files(campaign_id, career_id):
		if str(file.get("assignment_id", "")) != str(assignment_id):
			continue
		if not file_id.is_empty() and str(file.get("file_id", "")) != file_id:
			continue
		return file
	return {}


# gdlint: disable=max-returns
func accept_open_file(
	campaign_id: String, career_id: String, assignment_id: StringName
) -> Dictionary:
	return _accept_open_file(campaign_id, career_id, assignment_id, false)


func accept_system_open_file(
	campaign_id: String, career_id: String, assignment_id: StringName
) -> Dictionary:
	var assignment: AssignmentDef = _catalog.assignments.get(assignment_id)
	if (
		assignment == null
		or not ActionValue.to_bool(assignment.metadata.get("system_open_file", false))
	):
		return {}
	return _accept_open_file(campaign_id, career_id, assignment_id, true)


func _accept_open_file(
	campaign_id: String, career_id: String, assignment_id: StringName, system_file: bool
) -> Dictionary:
	if not _ready() or campaign_id.is_empty() or career_id.is_empty():
		return {}
	var assignment: AssignmentDef = _catalog.assignments.get(assignment_id)
	if assignment == null or assignment.size not in [&"errand", &"commission"]:
		return {}
	if assignment.deadline_periods < 1 or assignment.beats.is_empty():
		return {}
	var career: Dictionary = _career_engine.get_career(campaign_id, career_id)
	if career.is_empty():
		return {}
	var state: Dictionary = ActionValue.to_dictionary(career.get("career_state", {}))
	var docket_value: Variant = state.get("current_docket", [])
	if not docket_value is Array:
		return {}
	var stored_docket: Array = docket_value
	var docket: Array = stored_docket.duplicate()
	if system_file:
		if not ActionValue.to_bool(assignment.metadata.get("system_open_file", false)):
			return {}
	elif not docket.has(str(assignment_id)):
		return {}
	if not get_open_file(campaign_id, career_id, assignment_id).is_empty():
		return {}
	var period: int = _database._get_campaign_period(campaign_id)
	var file_id: String = "%s::%s::%s::%d" % [campaign_id, career_id, assignment_id, period]
	var open_file: Dictionary = {
		"file_id": file_id,
		"assignment_id": str(assignment_id),
		"size": str(assignment.size),
		"opened_period": period,
		"remaining_periods": assignment.deadline_periods,
		"completed_beats": [],
		"collected_pieces": [],
		"file_flags": {},
	}
	var files: Array[Dictionary] = get_open_files(campaign_id, career_id)
	files.append(open_file)
	state["open_files"] = files
	if not system_file:
		docket.erase(str(assignment_id))
	state["current_docket"] = docket
	if not _save_state(campaign_id, career_id, state):
		return {}
	return open_file.duplicate(true)


func can_complete_beat(
	campaign_id: String,
	career_id: String,
	assignment_id: StringName,
	beat_id: String,
	context: Dictionary = {},
	file_id: String = ""
) -> Dictionary:
	var result: Dictionary = {"ok": false, "reason": "Open file not found.", "beat": {}}
	if not _ready():
		result["reason"] = "Open File Service is not configured."
		return result
	var assignment: AssignmentDef = _catalog.assignments.get(assignment_id)
	if assignment == null:
		return result
	var open_file: Dictionary = get_open_file(campaign_id, career_id, assignment_id, file_id)
	if open_file.is_empty():
		return result
	for beat: Dictionary in assignment.beats:
		if str(beat.get("id", "")) != beat_id:
			continue
		var completed_value: Variant = open_file.get("completed_beats", [])
		var completed: Array = completed_value if completed_value is Array else []
		if completed.has(beat_id):
			result["ok"] = true
			result["reason"] = ""
			result["beat"] = beat.duplicate(true)
			return result
		var required_location: String = str(beat.get("location_id", ""))
		var current_location: String = str(context.get("current_location_id", ""))
		if not required_location.is_empty() and required_location != current_location:
			result["reason"] = (
				"Travel to %s to work this beat." % required_location.replace("_", " ")
			)
			return result
		var expression: String = str(beat.get("requires_expr", ""))
		if not expression.is_empty():
			var condition: Dictionary = _evaluator.evaluate_boolean(
				expression, _file_context(context, open_file)
			)
			if (
				not ActionValue.to_bool(condition.get("ok", false))
				or not ActionValue.to_bool(condition.get("value", false))
			):
				result["reason"] = "A prerequisite for this beat is not yet satisfied."
				return result
		result["ok"] = true
		result["reason"] = ""
		result["beat"] = beat.duplicate(true)
		return result
	result["reason"] = "The requested beat is not part of this assignment."
	return result


# gdlint: enable=max-returns


func complete_beat(
	campaign_id: String,
	career_id: String,
	assignment_id: StringName,
	beat_id: String,
	context: Dictionary = {},
	file_id: String = ""
) -> bool:
	var availability: Dictionary = can_complete_beat(
		campaign_id, career_id, assignment_id, beat_id, context, file_id
	)
	if not ActionValue.to_bool(availability.get("ok", false)):
		return false
	var beat: Dictionary = ActionValue.to_dictionary(availability.get("beat", {}))
	var career: Dictionary = _career_engine.get_career(campaign_id, career_id)
	if career.is_empty():
		return false
	var state: Dictionary = ActionValue.to_dictionary(career.get("career_state", {}))
	var files: Array[Dictionary] = get_open_files(campaign_id, career_id)
	var updated: bool = false
	for file: Dictionary in files:
		if str(file.get("assignment_id", "")) != str(assignment_id):
			continue
		if not file_id.is_empty() and str(file.get("file_id", "")) != file_id:
			continue
		var completed_value: Variant = file.get("completed_beats", [])
		var completed: Array = completed_value if completed_value is Array else []
		if completed.has(beat_id):
			return true
		completed.append(beat_id)
		file["completed_beats"] = completed
		var pieces_value: Variant = file.get("collected_pieces", [])
		var pieces: Array = pieces_value if pieces_value is Array else []
		var grants_pieces_value: Variant = beat.get("grants_pieces", [])
		if grants_pieces_value is Array:
			for piece_value: Variant in grants_pieces_value:
				var piece_id: String = str(piece_value).strip_edges()
				if not piece_id.is_empty() and not pieces.has(piece_id):
					pieces.append(piece_id)
		file["collected_pieces"] = pieces
		var flags: Dictionary = ActionValue.to_dictionary(file.get("file_flags", {})).duplicate(
			true
		)
		var grants_flags: Dictionary = ActionValue.to_dictionary(beat.get("grants_flags", {}))
		for flag_key: Variant in grants_flags:
			flags[str(flag_key)] = grants_flags[flag_key]
		flags["beat_complete_%s" % beat_id] = true
		file["file_flags"] = flags
		var career_flags: Dictionary = ActionValue.to_dictionary(
			beat.get("grants_career_flags", {})
		)
		for career_flag: Variant in career_flags:
			state[str(career_flag)] = career_flags[career_flag]
		updated = true
		break
	if not updated:
		return false
	state["open_files"] = files
	return _save_state(campaign_id, career_id, state)


func is_ready_to_resolve(
	campaign_id: String, career_id: String, assignment_id: StringName, file_id: String = ""
) -> bool:
	var assignment: AssignmentDef = _catalog.assignments.get(assignment_id)
	if assignment == null:
		return false
	var open_file: Dictionary = get_open_file(campaign_id, career_id, assignment_id, file_id)
	if open_file.is_empty():
		return false
	var completed_value: Variant = open_file.get("completed_beats", [])
	var completed: Array = completed_value if completed_value is Array else []
	for beat: Dictionary in assignment.beats:
		if not completed.has(str(beat.get("id", ""))):
			return false
	return true


func close_open_file(
	campaign_id: String, career_id: String, assignment_id: StringName, file_id: String = ""
) -> bool:
	if not _ready():
		return false
	var career: Dictionary = _career_engine.get_career(campaign_id, career_id)
	if career.is_empty():
		return false
	var state: Dictionary = ActionValue.to_dictionary(career.get("career_state", {}))
	var files: Array[Dictionary] = get_open_files(campaign_id, career_id)
	var next_files: Array[Dictionary] = []
	var removed: bool = false
	for file: Dictionary in files:
		var matches: bool = str(file.get("assignment_id", "")) == str(assignment_id)
		if not file_id.is_empty():
			matches = matches and str(file.get("file_id", "")) == file_id
		if matches and not removed:
			removed = true
			continue
		next_files.append(file)
	if not removed:
		return false
	state["open_files"] = next_files
	return _save_state(campaign_id, career_id, state)


func tick_open_files(
	campaign_id: String, career_id: String, advance_amount: int, context: Dictionary = {}
) -> bool:
	if not _ready() or advance_amount < 1:
		return false
	var own_transaction: bool = not _database._is_transaction_active()
	var success: bool = not own_transaction or _database.begin_transaction()
	if success:
		var career: Dictionary = _career_engine.get_career(campaign_id, career_id)
		success = not career.is_empty()
		if success:
			var state: Dictionary = ActionValue.to_dictionary(career.get("career_state", {}))
			var files: Array[Dictionary] = get_open_files(campaign_id, career_id)
			var next_files: Array[Dictionary] = []
			var period: int = _database._get_campaign_period(campaign_id)
			var actor_id: String = str(career.get("actor_id", ""))
			var created_tick: int = ActionValue.to_int(context.get("clock_tick", 0))
			for file: Dictionary in files:
				var remaining: int = (
					ActionValue.to_int(file.get("remaining_periods", 0)) - advance_amount
				)
				file["remaining_periods"] = remaining
				if remaining > 0:
					next_files.append(file)
					continue
				if not _record_expired_file(
					file, campaign_id, actor_id, period, created_tick, context
				):
					success = false
					break
				var assignment_id: StringName = StringName(str(file.get("assignment_id", "")))
				var assignment: AssignmentDef = _catalog.assignments.get(assignment_id)
				if assignment != null:
					var expiry_flags_value: Variant = assignment.metadata.get(
						"on_expire_career_flags", {}
					)
					if expiry_flags_value is Dictionary:
						var expiry_flags: Dictionary = expiry_flags_value
						for flag_key: Variant in expiry_flags:
							state[str(flag_key)] = expiry_flags[flag_key]
			if success:
				state["open_files"] = next_files
				success = _save_state(campaign_id, career_id, state)
	if own_transaction:
		if success:
			success = _database.commit_transaction()
		if not success and _database._is_transaction_active():
			_database.rollback_transaction()
	return success


func _record_expired_file(
	file: Dictionary,
	campaign_id: String,
	actor_id: String,
	period: int,
	created_tick: int,
	context: Dictionary
) -> bool:
	var assignment_id: StringName = StringName(str(file.get("assignment_id", "")))
	var assignment: AssignmentDef = _catalog.assignments.get(assignment_id)
	var subject: String = assignment.display_name if assignment != null else str(assignment_id)
	var record_id: String = "neglect-%s" % str(file.get("file_id", assignment_id)).replace(":", "-")
	var petitioner_id: String = (
		str(assignment.metadata.get("petitioner_id", "")) if assignment != null else ""
	)
	var tags: Array[String] = ["open_file_expired", "negligence"]
	var consequence: String = (
		"The file expired without a ruling. The office records the missed obligation; "
		+ "the petitioner has reason to remember who left it unanswered."
	)
	var record: Dictionary = {
		"campaign_id": campaign_id,
		"actor_id": actor_id,
		"institution_id": str(context.get("institution_id", "")),
		"document_type": "negligence_notice",
		"subject": subject,
		"outcome": "expired",
		"consequence": consequence,
		"created_tick": created_tick,
		"source_work_record_id": "",
		"is_forged": false,
		"action_type": "neglect",
		"payload":
		{
			"assignment_id": str(assignment_id),
			"open_file_id": str(file.get("file_id", "")),
			"opened_period": ActionValue.to_int(file.get("opened_period", period)),
			"deadline_periods": assignment.deadline_periods if assignment != null else 0,
			"record_tags": tags,
		},
		"consequences": {"record_tags": tags, "grudge_weight": 1},
		"record_id": record_id,
		"era_id": str(context.get("era_id", "")),
		"petitioner_id": petitioner_id,
		"created_period": period,
	}
	if not _career_engine.append_work_record(record):
		return false
	return (
		_grudge_ledger
		. register_grudge(
			{
				"id": "grudge-%s" % record_id,
				"campaign_id": campaign_id,
				"work_record_id": record_id,
				"petitioner_id": petitioner_id,
				"institution_id": str(context.get("institution_id", "")),
				"event_kind": "open_file_negligence",
				"grudge_weight": 1,
				"created_period": period,
			}
		)
	)


func add_context_fields(context: Dictionary, open_file: Dictionary) -> Dictionary:
	return _file_context(context, open_file)


func _file_context(context: Dictionary, open_file: Dictionary) -> Dictionary:
	var result: Dictionary = context.duplicate(true)
	result["open_file_id"] = str(open_file.get("file_id", ""))
	result["open_file_assignment_id"] = str(open_file.get("assignment_id", ""))
	result["open_file_remaining_periods"] = ActionValue.to_int(
		open_file.get("remaining_periods", 0)
	)
	result["open_file_opened_period"] = ActionValue.to_int(open_file.get("opened_period", 0))
	var pieces_value: Variant = open_file.get("collected_pieces", [])
	if pieces_value is Array:
		for piece_value: Variant in pieces_value:
			result["piece_%s" % str(piece_value)] = true
	var flags: Dictionary = ActionValue.to_dictionary(open_file.get("file_flags", {}))
	for flag_key: Variant in flags:
		result["file_flag_%s" % str(flag_key)] = flags[flag_key]
	var completed_value: Variant = open_file.get("completed_beats", [])
	if completed_value is Array:
		for beat_value: Variant in completed_value:
			result["beat_complete_%s" % str(beat_value)] = true
	return result


func _save_state(campaign_id: String, career_id: String, state: Dictionary) -> bool:
	if not _database.execute(
		"UPDATE careers SET career_state_json = ? WHERE campaign_id = ? AND id = ?;",
		[JSON.stringify(state), campaign_id, career_id]
	):
		return false
	var rows: Array[Dictionary] = _database.query("SELECT changes() AS updated;")
	return not rows.is_empty() and ActionValue.to_int(rows[0].get("updated", 0)) == 1


func _ready() -> bool:
	return (
		_database != null
		and _database.is_open()
		and _catalog != null
		and _career_engine != null
		and _grudge_ledger != null
	)
