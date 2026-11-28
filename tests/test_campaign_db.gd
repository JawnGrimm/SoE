extends GdUnitTestSuite


func test_memory_database_enforces_relations_and_queries_consequences() -> void:
	var database: CampaignDB = CampaignDB.new()
	assert_bool(database.open_database()).is_true()
	assert_bool(database.foreign_keys_enabled()).is_true()
	assert_bool(database.create_campaign("campaign-a", "test-date", 91)).is_true()

	var actor_sql: String = """INSERT INTO actors(
		id, campaign_id, display_name, actor_kind
	) VALUES (?, ?, ?, ?);"""
	var actor_bindings: Array = ["actor-a", "campaign-a", "Test Actor", "person"]
	var actor_inserted: bool = _execute_bound(database, actor_sql, actor_bindings)
	assert_bool(actor_inserted).is_true()

	var institution_sql: String = """INSERT INTO institutions(
		id, campaign_id, name, institution_type
	) VALUES (?, ?, ?, ?);"""
	var institution_bindings: Array = [
		"institution-a", "campaign-a", "Test Institution", "organization"
	]
	var institution_inserted: bool = _execute_bound(database, institution_sql, institution_bindings)
	assert_bool(institution_inserted).is_true()

	var work_record_sql: String = """INSERT INTO work_records(
		id, campaign_id, actor_id, institution_id, document_type,
		subject, outcome, consequence, created_tick
	) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?);"""
	var work_record_bindings: Array = [
		"work-a",
		"campaign-a",
		"actor-a",
		"institution-a",
		"record",
		"subject",
		"accepted",
		"relationship consequence",
		4,
	]
	var work_record_inserted: bool = _execute_bound(database, work_record_sql, work_record_bindings)
	assert_bool(work_record_inserted).is_true()

	var challenge_sql: String = """INSERT INTO challenges(
		id, campaign_id, actor_id, source_work_record_id,
		status, resolution, created_tick
	) VALUES (?, ?, ?, ?, ?, ?, ?);"""
	var challenge_bindings: Array = [
		"challenge-a", "campaign-a", "actor-a", "work-a", "completed", "resolved", 5
	]
	var challenge_inserted: bool = _execute_bound(database, challenge_sql, challenge_bindings)
	assert_bool(challenge_inserted).is_true()

	var consequence_sql: String = """SELECT a.display_name, i.name, w.consequence, c.resolution
	FROM work_records w
	JOIN actors a ON a.id = w.actor_id AND a.campaign_id = w.campaign_id
	JOIN institutions i ON i.id = w.institution_id AND i.campaign_id = w.campaign_id
	JOIN challenges c ON c.source_work_record_id = w.id AND c.campaign_id = w.campaign_id
	WHERE w.id = ?;"""
	var consequence_rows: Array[Dictionary] = database.query(consequence_sql, ["work-a"])
	assert_int(consequence_rows.size()).is_equal(1)
	assert_str(str(consequence_rows[0]["consequence"])).is_equal("relationship consequence")
	assert_str(str(consequence_rows[0]["resolution"])).is_equal("resolved")
	assert_bool(database.close_database()).is_true()


func test_foreign_key_rejects_orphan_records() -> void:
	var database: CampaignDB = CampaignDB.new()
	assert_bool(database.open_database()).is_true()
	assert_bool(database.create_campaign("campaign-b", "test-date", 7)).is_true()
	var orphan_sql: String = """INSERT INTO work_records(
		id, campaign_id, actor_id, document_type, subject,
		outcome, consequence, created_tick
	) VALUES (?, ?, ?, ?, ?, ?, ?, ?);"""
	var orphan_bindings: Array = [
		"orphan-work",
		"campaign-b",
		"missing-actor",
		"record",
		"subject",
		"outcome",
		"consequence",
		1,
	]
	var orphan_inserted: bool = _execute_bound(database, orphan_sql, orphan_bindings)
	assert_bool(orphan_inserted).is_false()
	assert_bool(database.close_database()).is_true()


func test_rng_and_clock_round_trip_are_deterministic() -> void:
	var database: CampaignDB = CampaignDB.new()
	assert_bool(database.open_database()).is_true()
	assert_bool(database.create_campaign("campaign-c", "test-date", 0x5EED)).is_true()
	var rng: SimRng = SimRng.new()
	rng.seed_rng(0x5EED)
	var clock: SimClock = SimClock.new()
	for _step: int in range(5):
		rng.next_uint32()
		clock.advance()
	var state_saved: bool = database.save_simulation_state("campaign-c", rng, clock)
	assert_bool(state_saved).is_true()
	var expected_next_random: int = rng.next_uint32()
	var expected_tick: int = clock.advance()
	var restored_rng: SimRng = SimRng.new()
	var restored_clock: SimClock = SimClock.new()
	var state_restored: bool = database.restore_simulation_state(
		"campaign-c", restored_rng, restored_clock
	)
	assert_bool(state_restored).is_true()
	assert_int(restored_rng.next_uint32()).is_equal(expected_next_random)
	assert_int(restored_clock.advance()).is_equal(expected_tick)
	assert_bool(database.close_database()).is_true()


func test_high_bit_rng_seed_and_state_round_trip_through_sqlite() -> void:
	var database: CampaignDB = CampaignDB.new()
	assert_bool(database.open_database()).is_true()
	assert_bool(database.create_campaign("campaign-high-bit", "test-date", 0)).is_true()
	var high_bit_seed: int = -81985529216486896
	var rng: SimRng = SimRng.new()
	rng.seed_rng(high_bit_seed)
	var rng_snapshot: Dictionary = rng.save_state()
	var clock: SimClock = SimClock.new()
	assert_bool(database.save_simulation_state("campaign-high-bit", rng, clock)).is_true()
	var persisted_rows: Array[Dictionary] = database.query(
		"SELECT rng_seed, rng_state FROM campaigns WHERE id = ?;", ["campaign-high-bit"]
	)
	assert_int(persisted_rows.size()).is_equal(1)
	assert_int(int(str(persisted_rows[0]["rng_seed"]))).is_equal(high_bit_seed)
	assert_int(int(str(persisted_rows[0]["rng_state"]))).is_equal(int(str(rng_snapshot["state"])))
	var restored_rng: SimRng = SimRng.new()
	var restored_clock: SimClock = SimClock.new()
	var state_restored: bool = database.restore_simulation_state(
		"campaign-high-bit", restored_rng, restored_clock
	)
	assert_bool(state_restored).is_true()
	var restored_snapshot: Dictionary = restored_rng.save_state()
	assert_int(int(str(restored_snapshot["seed"]))).is_equal(high_bit_seed)
	assert_int(int(str(restored_snapshot["state"]))).is_equal(int(str(rng_snapshot["state"])))
	assert_bool(database.close_database()).is_true()


func test_transaction_rollback_discards_campaign_insert() -> void:
	var database: CampaignDB = CampaignDB.new()
	assert_bool(database.open_database()).is_true()
	assert_bool(database.begin_transaction()).is_true()
	assert_bool(database.create_campaign("campaign-rolled-back", "test-date", 17)).is_true()
	assert_bool(database.rollback_transaction()).is_true()
	var campaign_rows: Array[Dictionary] = database.query(
		"SELECT id FROM campaigns WHERE id = ?;", ["campaign-rolled-back"]
	)
	assert_int(campaign_rows.size()).is_equal(0)
	assert_bool(database.close_database()).is_true()


func test_save_simulation_state_returns_false_for_missing_campaign() -> void:
	var database: CampaignDB = CampaignDB.new()
	assert_bool(database.open_database()).is_true()
	var rng: SimRng = SimRng.new()
	rng.seed_rng(101)
	var clock: SimClock = SimClock.new()
	assert_bool(database.save_simulation_state("missing-campaign", rng, clock)).is_false()
	assert_bool(database.close_database()).is_true()


func test_file_database_reopens_with_campaign_data() -> void:
	var database_path: String = "user://campaign_db_integration.sqlite"
	var absolute_path: String = ProjectSettings.globalize_path(database_path)
	if FileAccess.file_exists(absolute_path):
		assert_int(DirAccess.remove_absolute(absolute_path)).is_equal(OK)
	var database: CampaignDB = CampaignDB.new()
	assert_bool(database.open_database(database_path)).is_true()
	assert_bool(database.create_campaign("file-campaign", "test-date", 23)).is_true()
	assert_bool(database.close_database()).is_true()
	assert_bool(database.open_database(database_path)).is_true()
	var campaign_sql: String = "SELECT id FROM campaigns WHERE id = ?;"
	var campaign_rows: Array[Dictionary] = database.query(campaign_sql, ["file-campaign"])
	assert_int(campaign_rows.size()).is_equal(1)
	assert_bool(database.close_database()).is_true()
	assert_int(DirAccess.remove_absolute(absolute_path)).is_equal(OK)


func _execute_bound(database: CampaignDB, sql: String, bindings: Array) -> bool:
	return database.execute(sql, bindings)
