class_name ActionContextBuilder
extends RefCounted

var _database: CampaignDB
var _catalog: ContentCatalog
var _career_engine: CareerEngine
var _clock: SimClock


func configure(
	database: CampaignDB, catalog: ContentCatalog, career_engine: CareerEngine, clock: SimClock
) -> bool:
	if database == null or catalog == null or career_engine == null or clock == null:
		return false
	_database = database
	_catalog = catalog
	_career_engine = career_engine
	_clock = clock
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
