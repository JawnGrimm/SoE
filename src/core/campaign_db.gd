class_name CampaignDB
extends RefCounted

const SCHEMA_VERSION: int = 3

var _connection: SQLite
var _is_open: bool = false
var _transaction_active: bool = false
var _grudge_ledger_repository: GrudgeLedgerRepository


func open_database(database_path: String = ":memory:") -> bool:
	if _is_open:
		close_database()
	_connection = SQLite.new()
	_connection.path = database_path
	_connection.default_extension = ""
	_connection.foreign_keys = true
	_connection.verbosity_level = 0
	if not _connection.open_db():
		_connection = null
		return false
	_is_open = true
	if not execute("PRAGMA foreign_keys = ON;"):
		close_database()
		return false
	if not initialize_schema():
		close_database()
		return false
	return true


func close_database() -> bool:
	if _grudge_ledger_repository != null:
		_grudge_ledger_repository.release()
		_grudge_ledger_repository = null
	if not _is_open:
		return true
	var close_succeeded: bool = _connection.close_db()
	_transaction_active = false
	_connection = null
	_is_open = false
	return close_succeeded


func is_open() -> bool:
	return _is_open


func begin_transaction() -> bool:
	if not _is_open or _transaction_active or not execute("BEGIN TRANSACTION;"):
		return false
	_transaction_active = true
	return true


func commit_transaction() -> bool:
	if not _transaction_active or not execute("COMMIT;"):
		return false
	_transaction_active = false
	return true


func rollback_transaction() -> bool:
	if not _transaction_active:
		return false
	var rolled_back: bool = execute("ROLLBACK;")
	_transaction_active = false
	return rolled_back


func _is_transaction_active() -> bool:
	return _transaction_active


func _get_campaign_period(campaign_id: String) -> int:
	if not _is_open or campaign_id.is_empty():
		return 0
	var stored: String = _get_campaign_meta(campaign_id, "clock_period")
	var period: int = maxi(0, stored.to_int()) if not stored.is_empty() else 0
	var rows: Array[Dictionary] = query(
		"SELECT career_state_json FROM careers WHERE campaign_id = ?;", [campaign_id]
	)
	for row: Dictionary in rows:
		var parsed: Variant = JSON.parse_string(str(row.get("career_state_json", "{}")))
		var career_state: Dictionary = parsed if parsed is Dictionary else {}
		period = maxi(period, ActionValue.to_int(career_state.get("docket_period", 0)))
	if stored.is_empty() or stored.to_int() < period:
		_set_campaign_meta(campaign_id, "clock_period", str(period))
	return period


func _set_campaign_period(campaign_id: String, period: int) -> bool:
	if not _is_open or campaign_id.is_empty() or period < 0:
		return false
	if period < _get_campaign_period(campaign_id):
		return false
	return _set_campaign_meta(campaign_id, "clock_period", str(period))


func initialize_schema() -> bool:
	if not _is_open or not begin_transaction():
		return false
	var statements: Array[String] = [
		"""CREATE TABLE IF NOT EXISTS schema_meta (
			meta_key TEXT PRIMARY KEY NOT NULL,
			meta_value TEXT NOT NULL
		);""",
		"""CREATE TABLE IF NOT EXISTS campaigns (
			id TEXT PRIMARY KEY NOT NULL,
			created_at TEXT NOT NULL,
			rng_seed INTEGER NOT NULL,
			rng_state INTEGER NOT NULL,
			clock_tick INTEGER NOT NULL CHECK(clock_tick >= 0),
			schema_version INTEGER NOT NULL
		);""",
		"""CREATE TABLE IF NOT EXISTS lineages (
			id TEXT PRIMARY KEY NOT NULL,
			campaign_id TEXT NOT NULL,
			name TEXT NOT NULL,
			lineage_type TEXT NOT NULL,
			parent_lineage_id TEXT,
			lineage_payload_json TEXT NOT NULL DEFAULT '{}',
			UNIQUE(id, campaign_id),
			FOREIGN KEY(campaign_id) REFERENCES campaigns(id) ON DELETE CASCADE,
			FOREIGN KEY(parent_lineage_id, campaign_id)
				REFERENCES lineages(id, campaign_id)
		);""",
		"""CREATE TABLE IF NOT EXISTS actors (
			id TEXT PRIMARY KEY NOT NULL,
			campaign_id TEXT NOT NULL,
			display_name TEXT NOT NULL,
			actor_kind TEXT NOT NULL,
			lineage_id TEXT,
			lineage_role TEXT NOT NULL DEFAULT '',
			actor_payload_json TEXT NOT NULL DEFAULT '{}',
			UNIQUE(id, campaign_id),
			FOREIGN KEY(campaign_id) REFERENCES campaigns(id) ON DELETE CASCADE,
			FOREIGN KEY(lineage_id, campaign_id)
				REFERENCES lineages(id, campaign_id)
		);""",
		"""CREATE TABLE IF NOT EXISTS institutions (
			id TEXT PRIMARY KEY NOT NULL,
			campaign_id TEXT NOT NULL,
			name TEXT NOT NULL,
			institution_type TEXT NOT NULL,
			ownership_state_json TEXT NOT NULL DEFAULT '{}',
			resource_state_json TEXT NOT NULL DEFAULT '{}',
			institution_payload_json TEXT NOT NULL DEFAULT '{}',
			UNIQUE(id, campaign_id),
			FOREIGN KEY(campaign_id) REFERENCES campaigns(id) ON DELETE CASCADE
		);""",
		"""CREATE TABLE IF NOT EXISTS institutional_ownerships (
			id TEXT PRIMARY KEY NOT NULL,
			campaign_id TEXT NOT NULL,
			institution_id TEXT NOT NULL,
			owner_actor_id TEXT,
			owner_lineage_id TEXT,
			ownership_share REAL NOT NULL DEFAULT 1.0,
			ownership_payload_json TEXT NOT NULL DEFAULT '{}',
			CHECK(owner_actor_id IS NOT NULL OR owner_lineage_id IS NOT NULL),
			UNIQUE(id, campaign_id),
			FOREIGN KEY(institution_id, campaign_id)
				REFERENCES institutions(id, campaign_id) ON DELETE CASCADE,
			FOREIGN KEY(owner_actor_id, campaign_id)
				REFERENCES actors(id, campaign_id),
			FOREIGN KEY(owner_lineage_id, campaign_id)
				REFERENCES lineages(id, campaign_id)
		);""",
		"""CREATE TABLE IF NOT EXISTS institutional_resources (
			id TEXT PRIMARY KEY NOT NULL,
			campaign_id TEXT NOT NULL,
			institution_id TEXT NOT NULL,
			resource_key TEXT NOT NULL,
			quantity REAL NOT NULL DEFAULT 0,
			resource_payload_json TEXT NOT NULL DEFAULT '{}',
			UNIQUE(id, campaign_id),
			UNIQUE(institution_id, resource_key, campaign_id),
			FOREIGN KEY(institution_id, campaign_id)
				REFERENCES institutions(id, campaign_id) ON DELETE CASCADE
		);""",
		"""CREATE TABLE IF NOT EXISTS careers (
			id TEXT PRIMARY KEY NOT NULL,
			campaign_id TEXT NOT NULL,
			actor_id TEXT NOT NULL,
			career_path TEXT NOT NULL,
			rank_value INTEGER NOT NULL DEFAULT 0,
			career_xp INTEGER NOT NULL DEFAULT 0,
			skills_json TEXT NOT NULL DEFAULT '{}',
			obligations_json TEXT NOT NULL DEFAULT '[]',
			career_state_json TEXT NOT NULL DEFAULT '{}',
			UNIQUE(id, campaign_id),
			FOREIGN KEY(campaign_id) REFERENCES campaigns(id) ON DELETE CASCADE,
			FOREIGN KEY(actor_id, campaign_id)
				REFERENCES actors(id, campaign_id) ON DELETE CASCADE
		);""",
		"""CREATE TABLE IF NOT EXISTS work_records (
			id TEXT PRIMARY KEY NOT NULL,
			campaign_id TEXT NOT NULL,
			actor_id TEXT NOT NULL,
			institution_id TEXT,
			document_type TEXT NOT NULL,
			subject TEXT NOT NULL,
			outcome TEXT NOT NULL,
			consequence TEXT NOT NULL,
			created_tick INTEGER NOT NULL CHECK(created_tick >= 0),
			source_work_record_id TEXT,
			era_id TEXT NOT NULL DEFAULT '',
			petitioner_id TEXT NOT NULL DEFAULT '',
			created_period INTEGER NOT NULL DEFAULT -1,
			is_forged INTEGER NOT NULL DEFAULT 0 CHECK(is_forged IN (0, 1)),
			forgery_payload_json TEXT NOT NULL DEFAULT '{}',
			payload_json TEXT NOT NULL DEFAULT '{}',
			UNIQUE(id, campaign_id),
			FOREIGN KEY(campaign_id) REFERENCES campaigns(id) ON DELETE CASCADE,
			FOREIGN KEY(actor_id, campaign_id)
				REFERENCES actors(id, campaign_id),
			FOREIGN KEY(institution_id, campaign_id)
				REFERENCES institutions(id, campaign_id),
			FOREIGN KEY(source_work_record_id, campaign_id)
				REFERENCES work_records(id, campaign_id)
		);""",
		"""CREATE TABLE IF NOT EXISTS grudge_ledger (
			id TEXT PRIMARY KEY NOT NULL,
			campaign_id TEXT NOT NULL,
			work_record_id TEXT NOT NULL,
			petitioner_id TEXT NOT NULL DEFAULT '',
			beneficiary_actor_id TEXT NOT NULL DEFAULT '',
			victim_actor_id TEXT NOT NULL DEFAULT '',
			institution_id TEXT NOT NULL DEFAULT '',
			event_kind TEXT NOT NULL,
			grudge_weight INTEGER NOT NULL CHECK(grudge_weight >= 0),
			status TEXT NOT NULL DEFAULT 'outstanding'
				CHECK(status IN ('outstanding', 'redressed')),
			created_period INTEGER NOT NULL,
			challenged_by_challenge_id TEXT NOT NULL DEFAULT '',
			resolution_id TEXT NOT NULL DEFAULT '',
			resolved_period INTEGER NOT NULL DEFAULT -1,
			UNIQUE(campaign_id, work_record_id),
			FOREIGN KEY(campaign_id) REFERENCES campaigns(id) ON DELETE CASCADE,
			FOREIGN KEY(work_record_id, campaign_id)
				REFERENCES work_records(id, campaign_id) ON DELETE CASCADE
		);""",
		"""CREATE INDEX IF NOT EXISTS idx_grudge_ledger_status_weight
			ON grudge_ledger(campaign_id, status, grudge_weight DESC);""",
		"""CREATE INDEX IF NOT EXISTS idx_grudge_ledger_petitioner
			ON grudge_ledger(campaign_id, petitioner_id, status);""",
		"""CREATE INDEX IF NOT EXISTS idx_grudge_ledger_institution
			ON grudge_ledger(campaign_id, institution_id, status);""",
		"""CREATE TABLE IF NOT EXISTS challenges (
			id TEXT PRIMARY KEY NOT NULL,
			campaign_id TEXT NOT NULL,
			actor_id TEXT NOT NULL,
			source_work_record_id TEXT,
			status TEXT NOT NULL,
			resolution TEXT NOT NULL DEFAULT '',
			created_tick INTEGER NOT NULL CHECK(created_tick >= 0),
			institution_id TEXT,
			conditions_json TEXT NOT NULL DEFAULT '[]',
			payload_json TEXT NOT NULL DEFAULT '{}',
			UNIQUE(id, campaign_id),
			FOREIGN KEY(campaign_id) REFERENCES campaigns(id) ON DELETE CASCADE,
			FOREIGN KEY(actor_id, campaign_id)
				REFERENCES actors(id, campaign_id),
			FOREIGN KEY(source_work_record_id, campaign_id)
				REFERENCES work_records(id, campaign_id),
			FOREIGN KEY(institution_id, campaign_id)
				REFERENCES institutions(id, campaign_id)
		);""",
		"""CREATE TABLE IF NOT EXISTS epics (
			id TEXT PRIMARY KEY NOT NULL,
			campaign_id TEXT NOT NULL,
			actor_id TEXT NOT NULL,
			source_challenge_id TEXT,
			title TEXT NOT NULL,
			outcome TEXT NOT NULL,
			created_tick INTEGER NOT NULL CHECK(created_tick >= 0),
			stages_json TEXT NOT NULL DEFAULT '[]',
			state_json TEXT NOT NULL DEFAULT '{}',
			UNIQUE(id, campaign_id),
			FOREIGN KEY(campaign_id) REFERENCES campaigns(id) ON DELETE CASCADE,
			FOREIGN KEY(actor_id, campaign_id)
				REFERENCES actors(id, campaign_id),
			FOREIGN KEY(source_challenge_id, campaign_id)
				REFERENCES challenges(id, campaign_id)
		);""",
		"""CREATE TABLE IF NOT EXISTS epic_stages (
			id TEXT PRIMARY KEY NOT NULL,
			campaign_id TEXT NOT NULL,
			epic_id TEXT NOT NULL,
			stage_key TEXT NOT NULL,
			stage_order INTEGER NOT NULL,
			stage_status TEXT NOT NULL,
			stage_payload_json TEXT NOT NULL DEFAULT '{}',
			UNIQUE(id, campaign_id),
			UNIQUE(epic_id, stage_key, campaign_id),
			FOREIGN KEY(epic_id, campaign_id)
				REFERENCES epics(id, campaign_id) ON DELETE CASCADE
		);""",
		"CREATE INDEX IF NOT EXISTS idx_lineages_parent ON lineages(parent_lineage_id, campaign_id);",
		"CREATE INDEX IF NOT EXISTS idx_actors_campaign ON actors(campaign_id);",
		"CREATE INDEX IF NOT EXISTS idx_actors_lineage ON actors(lineage_id, campaign_id);",
		"CREATE INDEX IF NOT EXISTS idx_institutions_campaign ON institutions(campaign_id);",
		"""CREATE INDEX IF NOT EXISTS idx_ownership_institution
			ON institutional_ownerships(institution_id, campaign_id);""",
		"""CREATE INDEX IF NOT EXISTS idx_resources_institution
			ON institutional_resources(institution_id, campaign_id);""",
		"CREATE INDEX IF NOT EXISTS idx_careers_actor ON careers(actor_id, campaign_id);",
		"""CREATE INDEX IF NOT EXISTS idx_work_records_actor_tick
			ON work_records(actor_id, campaign_id, created_tick);""",
		"""CREATE INDEX IF NOT EXISTS idx_work_records_institution_tick
			ON work_records(institution_id, campaign_id, created_tick);""",
		"""CREATE INDEX IF NOT EXISTS idx_challenges_source_work
			ON challenges(source_work_record_id, campaign_id);""",
		"""CREATE INDEX IF NOT EXISTS idx_challenges_institution
			ON challenges(institution_id, campaign_id);""",
		"""CREATE INDEX IF NOT EXISTS idx_epics_source_challenge
			ON epics(source_challenge_id, campaign_id);""",
		"""CREATE INDEX IF NOT EXISTS idx_epic_stages_order
			ON epic_stages(epic_id, stage_order, campaign_id);""",
	]
	for statement: String in statements:
		if not execute(statement):
			rollback_transaction()
			return false
	if not _migrate_schema_v2() or not _migrate_schema_v3():
		rollback_transaction()
		return false
	if not commit_transaction():
		rollback_transaction()
		return false
	return true


func _migrate_schema_v2() -> bool:
	# V1 player saves receive exact work provenance columns without rewriting old
	# history. Legacy rows retain created_period=-1 and are excluded from time windows.
	var work_record_columns: Dictionary = {}
	for column: Dictionary in query("PRAGMA table_info(work_records);"):
		work_record_columns[str(column.get("name", ""))] = true
	if (
		not work_record_columns.has("petitioner_id")
		and not execute(
			"ALTER TABLE work_records ADD COLUMN petitioner_id TEXT NOT NULL DEFAULT '';"
		)
	):
		return false
	if (
		not work_record_columns.has("created_period")
		and not execute(
			"ALTER TABLE work_records ADD COLUMN created_period INTEGER NOT NULL DEFAULT -1;"
		)
	):
		return false
	if not execute(
		"""INSERT INTO schema_meta(meta_key, meta_value)
		VALUES ('schema_version', ?)
		ON CONFLICT(meta_key) DO UPDATE SET meta_value = excluded.meta_value;""",
		[str(SCHEMA_VERSION)]
	):
		return false
	return execute(
		"UPDATE campaigns SET schema_version = ? WHERE schema_version < ?;",
		[SCHEMA_VERSION, SCHEMA_VERSION]
	)


func _migrate_schema_v3() -> bool:
	var grudge_columns: Dictionary = {}
	for column: Dictionary in query("PRAGMA table_info(grudge_ledger);"):
		grudge_columns[str(column.get("name", ""))] = true
	if (
		not grudge_columns.has("beneficiary_actor_id")
		and not execute(
			"ALTER TABLE grudge_ledger ADD COLUMN beneficiary_actor_id TEXT NOT NULL DEFAULT '';"
		)
	):
		return false
	if (
		not grudge_columns.has("victim_actor_id")
		and not execute(
			"ALTER TABLE grudge_ledger ADD COLUMN victim_actor_id TEXT NOT NULL DEFAULT '';"
		)
	):
		return false
	return true


func create_campaign(campaign_id: String, created_at: String, rng_seed: int) -> bool:
	if campaign_id.is_empty():
		return false
	return execute(
		"""INSERT INTO campaigns(
			id, created_at, rng_seed, rng_state, clock_tick, schema_version
		) VALUES (?, ?, ?, ?, 0, ?);""",
		[campaign_id, created_at, rng_seed, rng_seed, SCHEMA_VERSION]
	)


func save_simulation_state(campaign_id: String, rng: SimRng, clock: SimClock) -> bool:
	var rng_snapshot: Dictionary = rng.save_state()
	if not execute(
		"""UPDATE campaigns
		SET rng_seed = ?, rng_state = ?, clock_tick = ?
		WHERE id = ?;""",
		[
			int(str(rng_snapshot["seed"])),
			int(str(rng_snapshot["state"])),
			clock.tick,
			campaign_id,
		]
	):
		return false
	var change_rows: Array[Dictionary] = query("SELECT changes() AS updated;")
	return not change_rows.is_empty() and int(str(change_rows[0]["updated"])) == 1


func load_simulation_state(campaign_id: String) -> Dictionary:
	var rows: Array[Dictionary] = query(
		"""SELECT rng_seed, rng_state, clock_tick, schema_version
		FROM campaigns WHERE id = ?;""",
		[campaign_id]
	)
	if rows.is_empty():
		return {}
	return rows[0]


func restore_simulation_state(campaign_id: String, rng: SimRng, clock: SimClock) -> bool:
	var snapshot: Dictionary = load_simulation_state(campaign_id)
	if snapshot.is_empty():
		return false
	var rng_snapshot: Dictionary = {
		"seed": int(str(snapshot["rng_seed"])),
		"state": int(str(snapshot["rng_state"])),
	}
	var clock_snapshot: Dictionary = {"tick": int(str(snapshot["clock_tick"]))}
	return rng.load_state(rng_snapshot) and clock.load_state(clock_snapshot)


func get_grudge_ledger_repository() -> GrudgeLedgerRepository:
	if not is_open():
		return null
	if _grudge_ledger_repository == null:
		var repository: GrudgeLedgerRepository = GrudgeLedgerRepository.new()
		if not repository.configure(self):
			return null
		_grudge_ledger_repository = repository
	return _grudge_ledger_repository


func persist_minor_actor(campaign_id: String, actor: Dictionary) -> bool:
	if not _is_open or campaign_id.is_empty():
		return false
	var actor_id: String = str(actor.get("id", "")).strip_edges()
	var display_name: String = str(actor.get("display_name", "")).strip_edges()
	var metadata: Dictionary = ActionValue.to_dictionary(actor.get("metadata", {}))
	if (
		actor_id.is_empty()
		or display_name.is_empty()
		or not ActionValue.to_bool(metadata.get("generated_minor", false))
	):
		return false
	var existing: Array[Dictionary] = query(
		"SELECT campaign_id FROM actors WHERE id = ?;", [actor_id]
	)
	if not existing.is_empty():
		return str(existing[0].get("campaign_id", "")) == campaign_id
	var payload: Dictionary = {
		"generated_minor": true,
		"minor_npc": metadata,
		"role_keys": actor.get("role_keys", []),
		"lineage_role": str(actor.get("lineage_role", "")),
	}
	var insert_ok: bool = execute(
		"""INSERT OR IGNORE INTO actors(
			id, campaign_id, display_name, actor_kind, lineage_id, lineage_role,
			actor_payload_json
		) VALUES (?, ?, ?, 'minor_citizen', NULL, ?, ?);""",
		[
			actor_id,
			campaign_id,
			display_name,
			str(actor.get("lineage_role", "")),
			JSON.stringify(payload)
		]
	)
	if not insert_ok:
		return false
	var persisted: Array[Dictionary] = query(
		"SELECT campaign_id FROM actors WHERE id = ?;", [actor_id]
	)
	return not persisted.is_empty() and str(persisted[0].get("campaign_id", "")) == campaign_id


func execute(sql: String, bindings: Array = []) -> bool:
	if not _is_open:
		return false
	if bindings.is_empty():
		return _connection.query(sql)
	return _connection.query_with_bindings(sql, bindings)


func query(sql: String, bindings: Array = []) -> Array[Dictionary]:
	if not execute(sql, bindings):
		return []
	var rows: Array[Dictionary] = []
	for row: Variant in _connection.query_result:
		if row is Dictionary:
			rows.append(row)
	return rows


func get_save_metadata() -> Dictionary:
	if not _is_open:
		return {}
	var campaign_rows: Array[Dictionary] = query(
		"SELECT id, created_at, clock_tick FROM campaigns ORDER BY rowid DESC LIMIT 1;"
	)
	if campaign_rows.is_empty():
		return {}
	var campaign: Dictionary = campaign_rows[0]
	var campaign_id: String = str(campaign.get("id", ""))
	var active: Dictionary = get_active_career(campaign_id)
	var rows: Array[Dictionary] = query(
		"""SELECT a.display_name AS scribe_name, ca.career_path, ca.rank_value,
			ca.career_state_json, ca.actor_id, ca.id AS career_id
		FROM careers ca JOIN actors a
		ON a.campaign_id = ca.campaign_id AND a.id = ca.actor_id
		WHERE ca.campaign_id = ? AND ca.actor_id = ? AND ca.id = ?;""",
		[campaign_id, str(active.get("actor_id", "")), str(active.get("career_id", ""))]
	)
	if rows.is_empty():
		return {}
	var row: Dictionary = rows[0]
	var era_rows: Array[Dictionary] = query(
		"SELECT meta_value FROM schema_meta WHERE meta_key = ?;", ["campaign_era:%s" % campaign_id]
	)
	var state_value: Variant = JSON.parse_string(str(row.get("career_state_json", "{}")))
	var career_state: Dictionary = state_value if state_value is Dictionary else {}
	return {
		"campaign_id": campaign_id,
		"created_at": str(campaign.get("created_at", "")),
		"scribe_name": str(row.get("scribe_name", "")),
		"era_id": str(era_rows[0].get("meta_value", "")) if not era_rows.is_empty() else "",
		"career_path": str(row.get("career_path", "")),
		"rank_value": int(str(row.get("rank_value", 0))),
		"period_tick": int(str(campaign.get("clock_tick", 0))),
		"status": str(career_state.get("status", "active")),
		"actor_id": str(row.get("actor_id", "")),
		"career_id": str(row.get("career_id", "")),
		"current_location_id": _get_current_location(campaign_id, str(row.get("actor_id", ""))),
	}


func set_active_career(campaign_id: String, actor_id: String, career_id: String) -> bool:
	if campaign_id.is_empty() or actor_id.is_empty() or career_id.is_empty():
		return false
	var valid_rows: Array[Dictionary] = query(
		"""SELECT ca.id FROM careers ca
		WHERE ca.campaign_id = ? AND ca.actor_id = ? AND ca.id = ?;""",
		[campaign_id, actor_id, career_id]
	)
	if valid_rows.is_empty():
		return false
	return (
		_set_campaign_meta(campaign_id, "active_actor_id", actor_id)
		and _set_campaign_meta(campaign_id, "active_career_id", career_id)
	)


func get_active_career(campaign_id: String) -> Dictionary:
	var actor_id: String = _get_campaign_meta(campaign_id, "active_actor_id")
	var career_id: String = _get_campaign_meta(campaign_id, "active_career_id")
	if actor_id.is_empty() or career_id.is_empty():
		var rows: Array[Dictionary] = query(
			"""SELECT actor_id, id FROM careers
			WHERE campaign_id = ? ORDER BY rowid ASC LIMIT 1;""",
			[campaign_id]
		)
		if rows.is_empty():
			return {}
		actor_id = str(rows[0].get("actor_id", ""))
		career_id = str(rows[0].get("id", ""))
	return {"actor_id": actor_id, "career_id": career_id}


func _set_campaign_meta(campaign_id: String, key: String, value: String) -> bool:
	var meta_key: String = "campaign:%s:%s" % [campaign_id, key]
	return execute(
		"""INSERT INTO schema_meta(meta_key, meta_value) VALUES (?, ?)
		ON CONFLICT(meta_key) DO UPDATE SET meta_value = excluded.meta_value;""",
		[meta_key, value]
	)


func _get_campaign_meta(campaign_id: String, key: String) -> String:
	var rows: Array[Dictionary] = query(
		"SELECT meta_value FROM schema_meta WHERE meta_key = ?;",
		["campaign:%s:%s" % [campaign_id, key]]
	)
	return str(rows[0].get("meta_value", "")) if not rows.is_empty() else ""


func _set_current_location(campaign_id: String, actor_id: String, location_id: String) -> bool:
	if campaign_id.is_empty() or actor_id.is_empty() or location_id.is_empty():
		return false
	return _set_campaign_meta(campaign_id, "current_location:%s" % actor_id, location_id)


func _get_current_location(campaign_id: String, actor_id: String) -> String:
	if campaign_id.is_empty() or actor_id.is_empty():
		return ""
	return _get_campaign_meta(campaign_id, "current_location:%s" % actor_id)


func _set_route_overrides(campaign_id: String, overrides: Dictionary) -> bool:
	if campaign_id.is_empty():
		return false
	return _set_campaign_meta(campaign_id, "route_overrides", JSON.stringify(overrides))


func _get_route_overrides(campaign_id: String) -> Dictionary:
	var raw: String = _get_campaign_meta(campaign_id, "route_overrides")
	if raw.is_empty():
		return {}
	var parsed: Variant = JSON.parse_string(raw)
	return parsed if parsed is Dictionary else {}


func foreign_keys_enabled() -> bool:
	var rows: Array[Dictionary] = query("PRAGMA foreign_keys;")
	return not rows.is_empty() and int(str(rows[0].get("foreign_keys", 0))) == 1
