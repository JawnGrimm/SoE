class_name GrudgeLedgerRepository
extends RefCounted

var _database: CampaignDB


func release() -> void:
	_database = null


func _is_available() -> bool:
	return _database != null and _database.is_open()


func configure(database: CampaignDB) -> bool:
	if database == null or not database.is_open():
		return false
	_database = database
	return true


func get_recent_history(
	campaign_id: String, current_period: int, periods: int
) -> Array[Dictionary]:
	if not _is_available() or campaign_id.is_empty() or current_period < 0 or periods < 1:
		return []
	var first_period: int = maxi(0, current_period - periods + 1)
	return (
		_database
		. query(
			"""SELECT id AS work_record_id, actor_id, institution_id, petitioner_id,
		document_type, subject, outcome, consequence, created_tick, created_period,
		era_id, payload_json
		FROM work_records
		WHERE campaign_id = ? AND created_period >= ? AND created_period <= ?
		ORDER BY created_period DESC, created_tick DESC, id DESC;""",
			[campaign_id, first_period, current_period]
		)
	)


func register_grudge(entry: Dictionary) -> bool:
	var campaign_id: String = str(entry.get("campaign_id", ""))
	var grudge_id: String = str(entry.get("id", ""))
	var work_record_id: String = str(entry.get("work_record_id", ""))
	var event_kind: String = str(entry.get("event_kind", ""))
	var weight: int = ActionValue.to_int(entry.get("grudge_weight", -1))
	var created_period: int = ActionValue.to_int(entry.get("created_period", -1))
	if (
		not _is_available()
		or campaign_id.is_empty()
		or grudge_id.is_empty()
		or work_record_id.is_empty()
		or event_kind.is_empty()
		or weight <= 0
		or created_period < 0
	):
		return false
	if not (
		_database
		. execute(
			"""INSERT OR IGNORE INTO grudge_ledger(
			id, campaign_id, work_record_id, petitioner_id, beneficiary_actor_id,
			victim_actor_id, institution_id, event_kind, grudge_weight, status, created_period
		) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 'outstanding', ?);""",
			[
				grudge_id,
				campaign_id,
				work_record_id,
				str(entry.get("petitioner_id", "")),
				str(entry.get("beneficiary_actor_id", "")),
				str(entry.get("victim_actor_id", "")),
				str(entry.get("institution_id", "")),
				event_kind,
				weight,
				created_period,
			]
		)
	):
		return false
	var change_rows: Array[Dictionary] = _database.query("SELECT changes() AS inserted;")
	if change_rows.is_empty():
		return false
	if ActionValue.to_int(change_rows[0].get("inserted", 0)) == 1:
		return add_cumulative_audit_heat(campaign_id, weight)
	return true


func get_unresolved_grudges(
	campaign_id: String, limit: int = 20, minimum_period: int = 0
) -> Array[Dictionary]:
	if not _is_available() or campaign_id.is_empty() or limit < 1 or minimum_period < 0:
		return []
	return (
		_database
		. query(
			"""SELECT g.id AS grudge_id, g.work_record_id, g.petitioner_id,
		g.beneficiary_actor_id, g.victim_actor_id, g.institution_id,
		g.event_kind, g.grudge_weight, g.created_period,
		g.challenged_by_challenge_id, w.actor_id, w.document_type, w.subject,
		w.outcome, w.consequence, w.created_tick, w.payload_json
		FROM grudge_ledger g
		JOIN work_records w
		ON w.campaign_id = g.campaign_id AND w.id = g.work_record_id
		WHERE g.campaign_id = ? AND g.status = 'outstanding' AND g.created_period >= ?
		ORDER BY g.grudge_weight DESC, g.created_period DESC, g.id
		LIMIT ?;""",
			[campaign_id, minimum_period, limit]
		)
	)


func get_unresolved_grudge_count(campaign_id: String) -> int:
	if not _is_available() or campaign_id.is_empty():
		return 0
	var rows: Array[Dictionary] = (
		_database
		. query(
			"""SELECT COUNT(*) AS count FROM grudge_ledger
		WHERE campaign_id = ? AND status = 'outstanding';""",
			[campaign_id]
		)
	)
	return ActionValue.to_int(rows[0].get("count", 0)) if not rows.is_empty() else 0


func link_grudge_to_challenge(campaign_id: String, grudge_id: String, challenge_id: String) -> bool:
	if (
		not _is_available()
		or campaign_id.is_empty()
		or grudge_id.is_empty()
		or challenge_id.is_empty()
	):
		return false
	if not (
		_database
		. execute(
			"""UPDATE grudge_ledger SET challenged_by_challenge_id = ?
		WHERE campaign_id = ? AND id = ?;""",
			[challenge_id, campaign_id, grudge_id]
		)
	):
		return false
	var rows: Array[Dictionary] = (
		_database
		. query(
			"""SELECT challenged_by_challenge_id FROM grudge_ledger
		WHERE campaign_id = ? AND id = ?;""",
			[campaign_id, grudge_id]
		)
	)
	return (
		not rows.is_empty() and str(rows[0].get("challenged_by_challenge_id", "")) == challenge_id
	)


func mark_grudge_redressed(
	campaign_id: String, grudge_id: String, resolution_id: String, resolved_period: int
) -> bool:
	if (
		not _is_available()
		or campaign_id.is_empty()
		or grudge_id.is_empty()
		or resolution_id.is_empty()
		or resolved_period < 0
	):
		return false
	if not (
		_database
		. execute(
			"""UPDATE grudge_ledger SET status = 'redressed', resolution_id = ?,
		resolved_period = ? WHERE campaign_id = ? AND id = ? AND status = 'outstanding';""",
			[resolution_id, resolved_period, campaign_id, grudge_id]
		)
	):
		return false
	var rows: Array[Dictionary] = _database.query("SELECT changes() AS updated;")
	return not rows.is_empty() and ActionValue.to_int(rows[0].get("updated", 0)) == 1


func get_cumulative_audit_heat(campaign_id: String) -> int:
	if not _is_available() or campaign_id.is_empty():
		return 0
	var rows: Array[Dictionary] = _database.query(
		"SELECT meta_value FROM schema_meta WHERE meta_key = ?;",
		["campaign:%s:cumulative_audit_heat" % campaign_id]
	)
	return maxi(0, str(rows[0].get("meta_value", "0")).to_int()) if not rows.is_empty() else 0


func add_cumulative_audit_heat(campaign_id: String, amount: int) -> bool:
	if not _is_available() or campaign_id.is_empty() or amount < 0:
		return false
	var next_heat: int = get_cumulative_audit_heat(campaign_id) + amount
	return (
		_database
		. execute(
			"""INSERT INTO schema_meta(meta_key, meta_value) VALUES (?, ?)
		ON CONFLICT(meta_key) DO UPDATE SET meta_value = excluded.meta_value;""",
			["campaign:%s:cumulative_audit_heat" % campaign_id, str(next_heat)]
		)
	)


func get_actor(campaign_id: String, actor_id: String) -> Dictionary:
	if not _is_available() or campaign_id.is_empty() or actor_id.is_empty():
		return {}
	var rows: Array[Dictionary] = (
		_database
		. query(
			"""SELECT id, display_name, actor_kind, lineage_id, lineage_role,
		actor_payload_json FROM actors WHERE campaign_id = ? AND id = ?;""",
			[campaign_id, actor_id]
		)
	)
	return rows[0] if not rows.is_empty() else {}
