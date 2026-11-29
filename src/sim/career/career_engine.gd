class_name CareerEngine
extends RefCounted

var _database: CampaignDB
var _catalog: ContentCatalog


func configure(database: CampaignDB, catalog: ContentCatalog) -> bool:
	if database == null or not database.is_open() or catalog == null:
		return false
	_database = database
	_catalog = catalog
	return true


func create_career(
	campaign_id: String, career_id: String, actor_id: String, career_path: StringName
) -> bool:
	if not _ready() or _catalog.careers.get(career_path) == null:
		return false
	var career: CareerDef = _catalog.careers[career_path]
	var initial_skills: Dictionary = {}
	for skill_key: StringName in career.primary_skill_keys:
		initial_skills[str(skill_key)] = 0
	var starting_points: int = maxi(
		0, ActionValue.to_int(career.metadata.get("starting_skill_points", 0))
	)
	var initial_career_state: Dictionary = {
		"skill_ability":
		{
			"tree_data": {"version": 1, "points": starting_points, "ranks": {}},
			"armed_ability": "",
			"cooldowns": {},
			"charges": {},
		},
	}
	return (
		_database
		. execute(
			"""INSERT INTO careers(
			id, campaign_id, actor_id, career_path, rank_value, career_xp,
			skills_json, obligations_json, career_state_json
		) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?);""",
			[
				career_id,
				campaign_id,
				actor_id,
				str(career_path),
				_rank_for_xp(career, 0),
				0,
				JSON.stringify(initial_skills),
				"[]",
				JSON.stringify(initial_career_state),
			]
		)
	)


func get_career(campaign_id: String, career_id: String) -> Dictionary:
	if not _ready():
		return {}
	var rows: Array[Dictionary] = (
		_database
		. query(
			"""SELECT id, actor_id, career_path, rank_value, career_xp,
			skills_json, obligations_json, career_state_json
		FROM careers WHERE campaign_id = ? AND id = ?;""",
			[campaign_id, career_id]
		)
	)
	if rows.is_empty():
		return {}
	return _decode_career(rows[0])


func add_xp(campaign_id: String, career_id: String, amount: int) -> bool:
	if amount < 0 or not _ready():
		return false
	var state: Dictionary = get_career(campaign_id, career_id)
	if state.is_empty():
		return false
	var definition: CareerDef = _catalog.careers.get(StringName(str(state["career_path"])))
	if definition == null:
		return false
	var next_xp: int = int(str(state["career_xp"])) + amount
	var old_rank: int = int(str(state["rank_value"]))
	var next_rank: int = _rank_for_xp(definition, next_xp)
	var career_state: Dictionary = state["career_state"]
	var skill_state_value: Variant = career_state.get("skill_ability", {})
	var skill_state: Dictionary = skill_state_value if skill_state_value is Dictionary else {}
	var tree_data_value: Variant = skill_state.get("tree_data", {})
	var tree_data: Dictionary = tree_data_value if tree_data_value is Dictionary else {}
	var point_award: int = maxi(
		0, ActionValue.to_int(definition.metadata.get("skill_points_per_rank", 0))
	)
	if next_rank > old_rank and point_award > 0:
		tree_data["points"] = (
			maxi(0, ActionValue.to_int(tree_data.get("points", 0)))
			+ (next_rank - old_rank) * point_award
		)
		skill_state["tree_data"] = tree_data
		career_state["skill_ability"] = skill_state
	return (
		_database
		. execute(
			"""UPDATE careers SET career_xp = ?, rank_value = ?, career_state_json = ?
		WHERE campaign_id = ? AND id = ?;""",
			[next_xp, next_rank, JSON.stringify(career_state), campaign_id, career_id]
		)
	)


func set_career_state_value(
	campaign_id: String, career_id: String, key: String, value: Variant
) -> bool:
	var state: Dictionary = get_career(campaign_id, career_id)
	if state.is_empty() or key.is_empty():
		return false
	var career_state: Dictionary = state["career_state"]
	career_state[key] = value
	return _database.execute(
		"UPDATE careers SET career_state_json = ? WHERE campaign_id = ? AND id = ?;",
		[JSON.stringify(career_state), campaign_id, career_id]
	)


func acknowledge_nabu_milestone(
	campaign_id: String, career_id: String, milestone_id: String
) -> bool:
	if not _ready() or campaign_id.is_empty() or career_id.is_empty() or milestone_id.is_empty():
		return false
	var career: Dictionary = get_career(campaign_id, career_id)
	if career.is_empty():
		return false
	var career_state: Dictionary = (
		ActionValue.to_dictionary(career.get("career_state", {})).duplicate(true)
	)
	var pending_value: Variant = career_state.get("pending_nabu_milestones", [])
	var pending: Array = []
	if pending_value is Array:
		var stored_pending: Array = pending_value
		pending = stored_pending.duplicate()
	var active_milestone: String = str(career_state.get("pending_nabu_milestone", ""))
	if not pending.has(milestone_id) and active_milestone != milestone_id:
		return false
	pending.erase(milestone_id)
	career_state["pending_nabu_milestones"] = pending
	career_state["pending_nabu_milestone"] = str(pending[0]) if not pending.is_empty() else ""
	return _database.execute(
		"UPDATE careers SET career_state_json = ? WHERE campaign_id = ? AND id = ?;",
		[JSON.stringify(career_state), campaign_id, career_id]
	)


func apply_skill_deltas(campaign_id: String, career_id: String, deltas: Dictionary) -> bool:
	var state: Dictionary = get_career(campaign_id, career_id)
	if state.is_empty():
		return false
	var skills: Dictionary = state["skills"]
	for key: Variant in deltas:
		var delta: Variant = deltas[key]
		if not delta is int:
			return false
		var skill_key: String = str(key)
		skills[skill_key] = maxi(0, int(str(skills.get(skill_key, 0))) + int(str(delta)))
	return _database.execute(
		"UPDATE careers SET skills_json = ? WHERE campaign_id = ? AND id = ?;",
		[JSON.stringify(skills), campaign_id, career_id]
	)


func add_obligation(campaign_id: String, career_id: String, obligation: Variant) -> bool:
	var state: Dictionary = get_career(campaign_id, career_id)
	if state.is_empty():
		return false
	var obligations: Array = state["obligations"]
	obligations.append(obligation)
	return _database.execute(
		"UPDATE careers SET obligations_json = ? WHERE campaign_id = ? AND id = ?;",
		[JSON.stringify(obligations), campaign_id, career_id]
	)


func clear_obligation(campaign_id: String, career_id: String, obligation_id: String) -> bool:
	var state: Dictionary = get_career(campaign_id, career_id)
	if state.is_empty():
		return false
	var remaining: Array = []
	for obligation: Variant in state["obligations"]:
		if obligation is Dictionary:
			var obligation_data: Dictionary = obligation
			if str(obligation_data.get("id", "")) == obligation_id:
				continue
		remaining.append(obligation)
	return _database.execute(
		"UPDATE careers SET obligations_json = ? WHERE campaign_id = ? AND id = ?;",
		[JSON.stringify(remaining), campaign_id, career_id]
	)


func set_status(campaign_id: String, career_id: String, status: String) -> bool:
	var state: Dictionary = get_career(campaign_id, career_id)
	if state.is_empty():
		return false
	var career_state: Dictionary = state["career_state"]
	career_state["status"] = status
	return _database.execute(
		"UPDATE careers SET career_state_json = ? WHERE campaign_id = ? AND id = ?;",
		[JSON.stringify(career_state), campaign_id, career_id]
	)


func append_work_record(record: Dictionary) -> bool:
	var campaign_id: String = str(record.get("campaign_id", ""))
	var actor_id: String = str(record.get("actor_id", ""))
	var institution_id: String = str(record.get("institution_id", ""))
	var document_type: String = str(record.get("document_type", "record"))
	var subject: String = str(record.get("subject", ""))
	var outcome: String = str(record.get("outcome", "resolved"))
	var consequence: String = str(record.get("consequence", ""))
	var created_tick: int = int(str(record.get("created_tick", -1)))
	var source_work_record_id: String = str(record.get("source_work_record_id", ""))
	var is_forged: bool = str(record.get("is_forged", false)).to_lower() == "true"
	var action_type: StringName = StringName(str(record.get("action_type", "")))
	var payload_value: Variant = record.get("payload", {})
	var consequences_value: Variant = record.get("consequences", {})
	var record_id: String = str(record.get("record_id", ""))
	var era_id: String = str(record.get("era_id", ""))
	var petitioner_id: String = str(record.get("petitioner_id", ""))
	var created_period: int = int(str(record.get("created_period", -1)))
	if not _ready() or record_id.is_empty() or created_tick < 0 or created_period < -1:
		return false
	if not payload_value is Dictionary or not consequences_value is Dictionary:
		return false
	var payload: Dictionary = payload_value
	var consequences: Dictionary = consequences_value
	var record_payload: Dictionary = payload.duplicate(true)
	record_payload["action_type"] = str(action_type)
	record_payload["consequences"] = consequences.duplicate(true)
	record_payload["is_forged"] = is_forged
	record_payload["record_tags"] = consequences.get("record_tags", [])
	record_payload["hidden_truth"] = consequences.get("hidden_truth", {})
	var forgery_payload: Dictionary = {}
	if is_forged:
		forgery_payload = {
			"action_type": str(action_type),
			"details": payload.get("forgery", {}),
			"exposed": str(payload.get("exposed", false)).to_lower() == "true",
		}
	return (
		_database
		. execute(
			"""INSERT INTO work_records(
			id, campaign_id, actor_id, institution_id, document_type, subject,
			outcome, consequence, created_tick, source_work_record_id, era_id,
			petitioner_id, created_period, is_forged, forgery_payload_json, payload_json
		) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);""",
			[
				record_id,
				campaign_id,
				actor_id,
				institution_id if not institution_id.is_empty() else null,
				document_type,
				subject,
				outcome,
				consequence,
				created_tick,
				source_work_record_id if not source_work_record_id.is_empty() else null,
				era_id,
				petitioner_id,
				created_period,
				1 if is_forged else 0,
				JSON.stringify(forgery_payload),
				JSON.stringify(record_payload),
			]
		)
	)


func _rank_for_xp(definition: CareerDef, career_xp: int) -> int:
	var selected_rank: int = 0
	var selected_minimum: int = -1
	for rank_index: int in range(definition.ranks.size()):
		var rank: Dictionary = definition.ranks[rank_index]
		var minimum_value: Variant = rank.get("min_xp", null)
		if not minimum_value is int:
			continue
		var minimum_xp: int = int(str(minimum_value))
		if minimum_xp <= career_xp and minimum_xp >= selected_minimum:
			selected_minimum = minimum_xp
			selected_rank = rank_index
	return selected_rank


func _decode_career(row: Dictionary) -> Dictionary:
	var skills_value: Variant = JSON.parse_string(str(row["skills_json"]))
	var obligations_value: Variant = JSON.parse_string(str(row["obligations_json"]))
	var state_value: Variant = JSON.parse_string(str(row["career_state_json"]))
	return {
		"id": str(row["id"]),
		"actor_id": str(row["actor_id"]),
		"career_path": str(row["career_path"]),
		"rank_value": int(str(row["rank_value"])),
		"career_xp": int(str(row["career_xp"])),
		"skills": skills_value if skills_value is Dictionary else {},
		"obligations": obligations_value if obligations_value is Array else [],
		"career_state": state_value if state_value is Dictionary else {},
	}


func _ready() -> bool:
	return _database != null and _database.is_open() and _catalog != null
