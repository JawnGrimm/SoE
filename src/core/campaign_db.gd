class_name CampaignDB
extends RefCounted

const SCHEMA_VERSION: int = 1

var _connection: SQLite
var _is_open: bool = false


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
	if not _is_open:
		return true
	var close_succeeded: bool = _connection.close_db()
	_connection = null
	_is_open = false
	return close_succeeded


func is_open() -> bool:
	return _is_open


func initialize_schema() -> bool:
	if not _is_open:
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
		"""CREATE TABLE IF NOT EXISTS actors (
			id TEXT PRIMARY KEY NOT NULL,
			campaign_id TEXT NOT NULL,
			display_name TEXT NOT NULL,
			actor_kind TEXT NOT NULL,
			UNIQUE(id, campaign_id),
			FOREIGN KEY(campaign_id) REFERENCES campaigns(id) ON DELETE CASCADE
		);""",
		"""CREATE TABLE IF NOT EXISTS institutions (
			id TEXT PRIMARY KEY NOT NULL,
			campaign_id TEXT NOT NULL,
			name TEXT NOT NULL,
			institution_type TEXT NOT NULL,
			UNIQUE(id, campaign_id),
			FOREIGN KEY(campaign_id) REFERENCES campaigns(id) ON DELETE CASCADE
		);""",
		"""CREATE TABLE IF NOT EXISTS careers (
			id TEXT PRIMARY KEY NOT NULL,
			campaign_id TEXT NOT NULL,
			actor_id TEXT NOT NULL,
			career_path TEXT NOT NULL,
			rank_value INTEGER NOT NULL DEFAULT 0,
			career_xp INTEGER NOT NULL DEFAULT 0,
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
			UNIQUE(id, campaign_id),
			FOREIGN KEY(campaign_id) REFERENCES campaigns(id) ON DELETE CASCADE,
			FOREIGN KEY(actor_id, campaign_id)
				REFERENCES actors(id, campaign_id),
			FOREIGN KEY(institution_id, campaign_id)
				REFERENCES institutions(id, campaign_id),
			FOREIGN KEY(source_work_record_id, campaign_id)
				REFERENCES work_records(id, campaign_id)
		);""",
		"""CREATE TABLE IF NOT EXISTS challenges (
			id TEXT PRIMARY KEY NOT NULL,
			campaign_id TEXT NOT NULL,
			actor_id TEXT NOT NULL,
			source_work_record_id TEXT,
			status TEXT NOT NULL,
			resolution TEXT NOT NULL DEFAULT '',
			created_tick INTEGER NOT NULL CHECK(created_tick >= 0),
			UNIQUE(id, campaign_id),
			FOREIGN KEY(campaign_id) REFERENCES campaigns(id) ON DELETE CASCADE,
			FOREIGN KEY(actor_id, campaign_id)
				REFERENCES actors(id, campaign_id),
			FOREIGN KEY(source_work_record_id, campaign_id)
				REFERENCES work_records(id, campaign_id)
		);""",
		"""CREATE TABLE IF NOT EXISTS epics (
			id TEXT PRIMARY KEY NOT NULL,
			campaign_id TEXT NOT NULL,
			actor_id TEXT NOT NULL,
			source_challenge_id TEXT,
			title TEXT NOT NULL,
			outcome TEXT NOT NULL,
			created_tick INTEGER NOT NULL CHECK(created_tick >= 0),
			UNIQUE(id, campaign_id),
			FOREIGN KEY(campaign_id) REFERENCES campaigns(id) ON DELETE CASCADE,
			FOREIGN KEY(actor_id, campaign_id)
				REFERENCES actors(id, campaign_id),
			FOREIGN KEY(source_challenge_id, campaign_id)
				REFERENCES challenges(id, campaign_id)
		);""",
		"CREATE INDEX IF NOT EXISTS idx_actors_campaign ON actors(campaign_id);",
		"CREATE INDEX IF NOT EXISTS idx_institutions_campaign ON institutions(campaign_id);",
		"CREATE INDEX IF NOT EXISTS idx_careers_actor ON careers(actor_id, campaign_id);",
		"""CREATE INDEX IF NOT EXISTS idx_work_records_actor_tick
			ON work_records(actor_id, campaign_id, created_tick);""",
		"""CREATE INDEX IF NOT EXISTS idx_work_records_institution_tick
			ON work_records(institution_id, campaign_id, created_tick);""",
		"""CREATE INDEX IF NOT EXISTS idx_challenges_source_work
			ON challenges(source_work_record_id, campaign_id);""",
		"""CREATE INDEX IF NOT EXISTS idx_epics_source_challenge
			ON epics(source_challenge_id, campaign_id);""",
		"INSERT OR IGNORE INTO schema_meta(meta_key, meta_value) VALUES ('schema_version', '1');",
	]
	for statement: String in statements:
		if not execute(statement):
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
	return execute(
		"""UPDATE campaigns
		SET rng_seed = ?, rng_state = ?, clock_tick = ?
		WHERE id = ?;""",
		[
			int(str(rng_snapshot["seed"])),
			int(str(rng_snapshot["state"])),
			clock.tick,
			campaign_id,
		]
	)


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


func foreign_keys_enabled() -> bool:
	var rows: Array[Dictionary] = query("PRAGMA foreign_keys;")
	return not rows.is_empty() and int(str(rows[0].get("foreign_keys", 0))) == 1
