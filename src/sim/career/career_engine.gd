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
	campaign_id: String,
	career_id: String,
	actor_id: String,
	career_path: StringName
) -> bool:
	if not _ready() or _catalog.careers.get(career_path) == null:
		return false
	var career: CareerDef = _catalog.careers[career_path]
	var initial_skills: Dictionary = {}
	for skill_key: StringName in career.primary_skill_keys:
		initial_skills[str(skill_key)] = 0
	return _database.execute(
		"""INSERT INTO careers(
			id, campaign_id, actor_id, career_path, rank_value, career_xp,
			skills_json, obligations_json, career_state_json
		) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?);""",
		[
			career_id, campaign_id, actor_id, str(career_path), _rank_for_xp(career, 0),
			0, JSON.stringify(initial_skills), "[]", "{}",
		]
	)


func get_career(campaign_id: String, career_id: String) -> Dictionary:
	if not _ready():
		return {}
	var rows: Array[Dictionary] = _database.query(
		"""SELECT id, actor_id, career_path, rank_value, career_xp,
			skills_json, obligations_json, career_state_json
		FROM careers WHERE campaign_id = ? AND id = ?;""",
		[campaign_id, career_id]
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
	var next_xp: int = int(state["career_xp"]) + amount
	return _database.execute(
		"UPDATE careers SET career_xp = ?, rank_value = ? WHERE campaign_id = ? AND id = ?;",
		[next_xp, _rank_for_xp(definition, next_xp), campaign_id, career_id]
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
		skills[skill_key] = maxi(0, int(skills.get(skill_key, 0)) + int(delta))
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
		if obligation is Dictionary and str(obligation.get("id", "")) == obligation_id:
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


func append_work_record(
	campaign_id: String,
	actor_id: String,
	institution_id: String,
	document_type: String,
	subject: String,
	outcome: String,
	consequence: String,
	created_tick: int,
	source_work_record_id: String,
	is_forged: bool,
	action_type: StringName,
	payload: Dictionary,
	consequences: Dictionary,
	record_id: String,
	era_id: String
) -> bool:
	if not _ready() or record_id.is_empty() or created_tick < 0:
		return false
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
		}
	return _database.execute(
		"""INSERT INTO work_records(
			id, campaign_id, actor_id, institution_id, document_type, subject,
			outcome, consequence, created_tick, source_work_record_id, era_id,
			is_forged, forgery_payload_json, payload_json
		) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);""",
		[
			record_id, campaign_id, actor_id,
			institution_id if not institution_id.is_empty() else null,
			document_type, subject, outcome, consequence, created_tick,
			source_work_record_id if not source_work_record_id.is_empty() else null,
			era_id, 1 if is_forged else 0, JSON.stringify(forgery_payload),
			JSON.stringify(record_payload),
		]
	)


func _rank_for_xp(definition: CareerDef, career_xp: int) -> int:
	var selected_rank: int = 0
	var selected_minimum: int = -1
	for rank_index: int in range(definition.ranks.size()):
		var rank: Dictionary = definition.ranks[rank_index]
		var minimum_value: Variant = rank.get("min_xp", null)
		if not minimum_value is int:
			continue
		var minimum_xp: int = int(minimum_value)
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
		"rank_value": int(row["rank_value"]),
		"career_xp": int(row["career_xp"]),
		"skills": skills_value if skills_value is Dictionary else {},
		"obligations": obligations_value if obligations_value is Array else [],
		"career_state": state_value if state_value is Dictionary else {},
	}


func _ready() -> bool:
	return _database != null and _database.is_open() and _catalog != null
