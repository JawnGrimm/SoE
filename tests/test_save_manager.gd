extends GdUnitTestSuite


func test_create_list_load_continue_and_delete_multiple_campaign_saves() -> void:
	var manager: SaveManager = SaveManager.new()
	manager.delete_save("test-save-a")
	manager.delete_save("test-save-b")
	var baseline_count: int = manager.list_saves().size()
	assert_bool(_create_save(manager, "test-save-a", "9999999999100")).is_true()
	assert_bool(_create_save(manager, "test-save-b", "9999999999200")).is_true()

	var saves: Array[Dictionary] = manager.list_saves()
	assert_int(saves.size()).is_equal(baseline_count + 2)
	assert_str(str(saves[0].get("campaign_id", ""))).is_equal("test-save-b")
	assert_str(str(saves[0].get("scribe_name", ""))).is_equal("Scribe test-save-b")
	assert_str(str(saves[0].get("era_id", ""))).is_equal("uruk")
	assert_str(str(saves[0].get("career_path", ""))).is_equal("civil")
	assert_int(str(saves[0].get("rank_value", -1)).to_int()).is_equal(2)
	assert_int(str(saves[0].get("period_tick", -1)).to_int()).is_equal(7)
	assert_str(str(saves[0].get("status", ""))).is_equal("active")
	assert_str(str(saves[0].get("actor_id", ""))).is_equal("actor-test-save-b")
	assert_str(str(saves[0].get("career_id", ""))).is_equal("career-test-save-b")

	var loaded_database: CampaignDB = manager.load_campaign("test-save-a")
	assert_object(loaded_database).is_not_null()
	if loaded_database != null:
		assert_str(str(loaded_database.get_save_metadata().get("campaign_id", ""))).is_equal(
			"test-save-a"
		)

	var continued: Dictionary = manager.continue_campaign()
	assert_str(str(continued.get("campaign_id", ""))).is_equal("test-save-b")
	assert_object(continued.get("database")).is_not_null()

	assert_bool(manager.delete_save("test-save-a")).is_true()
	assert_bool(manager.delete_save("test-save-b")).is_true()
	assert_int(manager.list_saves().size()).is_equal(baseline_count)
	assert_bool(manager.close_database()).is_true()


func _create_save(manager: SaveManager, campaign_id: String, created_at: String) -> bool:
	var database: CampaignDB = manager.prepare_new_campaign()
	var succeeded: bool = database != null
	if succeeded:
		succeeded = database.create_campaign(campaign_id, created_at, 17)
	if succeeded:
		succeeded = database.execute(
			"INSERT INTO schema_meta(meta_key, meta_value) VALUES (?, ?);",
			["campaign_era:%s" % campaign_id, "uruk"]
		)
	if succeeded:
		succeeded = (
			database
			. execute(
				"""INSERT INTO actors(id, campaign_id, display_name, actor_kind)
				VALUES (?, ?, ?, 'person');""",
				["actor-%s" % campaign_id, campaign_id, "Scribe %s" % campaign_id]
			)
		)
	if succeeded:
		succeeded = (
			database
			. execute(
				"""INSERT INTO careers(
					id, campaign_id, actor_id, career_path, rank_value, career_xp,
					skills_json, obligations_json, career_state_json
				) VALUES (?, ?, ?, 'civil', 2, 45, '{}', '[]', '{"status":"active"}');""",
				["career-%s" % campaign_id, campaign_id, "actor-%s" % campaign_id]
			)
		)
	if succeeded:
		succeeded = database.set_active_career(
			campaign_id, "actor-%s" % campaign_id, "career-%s" % campaign_id
		)
	if succeeded:
		var clock: SimClock = SimClock.new()
		clock.tick = 7
		var rng: SimRng = SimRng.new()
		rng.seed_rng(17)
		succeeded = database.save_simulation_state(campaign_id, rng, clock)
	if succeeded:
		succeeded = manager.finalize_new_campaign(campaign_id)
	return succeeded


func test_memory_database_injection_remains_available() -> void:
	var manager: SaveManager = SaveManager.new()
	var database: CampaignDB = manager.prepare_new_campaign(":memory:")
	assert_object(database).is_not_null()
	if database != null:
		assert_bool(database.is_open()).is_true()
		assert_bool(database.create_campaign("memory-campaign", "1", 1)).is_true()
		assert_bool(manager.finalize_new_campaign("memory-campaign")).is_true()
		assert_str(manager.get_active_path()).is_equal(":memory:")
	assert_bool(manager.close_database()).is_true()
