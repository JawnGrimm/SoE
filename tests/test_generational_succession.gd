extends GdUnitTestSuite


func _load_catalog() -> ContentCatalog:
	var catalog: ContentCatalog = ContentCatalog.new()
	assert_bool(catalog.load_from_group_path("res://content/content_group.tres")).is_true()
	assert_int(ContentValidator.new().validate(catalog).size()).is_equal(0)
	return catalog


func _create_scribe_campaign(
	database: CampaignDB, catalog: ContentCatalog, campaign_id: String
) -> Dictionary:
	assert_bool(database.create_campaign(campaign_id, "succession-test", 811)).is_true()
	var world_engine: WorldEngine = WorldEngine.new()
	assert_bool(world_engine.configure(database, catalog)).is_true()
	var lineage_id: String = "lineage-" + campaign_id
	(
		assert_bool(
			world_engine.create_lineage(campaign_id, lineage_id, "The Scribe's House", "family")
		)
		. is_true()
	)
	var actor_id: String = "scribe_g1_" + campaign_id
	var career_id: String = "career_g1_" + campaign_id
	(
		assert_bool(
			world_engine.create_actor(
				campaign_id, actor_id, "Scribe I", "person", lineage_id, "", {"generation_index": 1}
			)
		)
		. is_true()
	)
	var career_engine: CareerEngine = CareerEngine.new()
	assert_bool(career_engine.configure(database, catalog)).is_true()
	assert_bool(career_engine.create_career(campaign_id, career_id, actor_id, &"civil")).is_true()
	assert_bool(database.set_active_career(campaign_id, actor_id, career_id)).is_true()
	var inventory_service: InventoryService = InventoryService.new()
	assert_bool(inventory_service.configure(database, catalog)).is_true()
	var starting_items: Variant = catalog.eras[&"uruk"].metadata.get("starting_items", [])
	(
		assert_bool(
			inventory_service.initialize_starter(
				campaign_id, career_id, catalog.careers[&"civil"], false, starting_items
			)
		)
		. is_true()
	)
	return {
		"actor_id": actor_id,
		"career_id": career_id,
		"lineage_id": lineage_id,
		"world_engine": world_engine,
		"career_engine": career_engine,
		"inventory_service": inventory_service,
	}


func _spawn_named_generation(
	database: CampaignDB,
	world_engine: WorldEngine,
	campaign_id: String,
	parent_actor_id: String,
	actor_id: String,
	display_name: String
) -> String:
	(
		assert_bool(
			world_engine.spawn_descendant_career(
				campaign_id,
				parent_actor_id,
				{"actor_id": actor_id, "display_name": display_name, "career_path": "civil"}
			)
		)
		. is_true()
	)
	var career_id: String = actor_id + "_career"
	assert_bool(database.set_active_career(campaign_id, actor_id, career_id)).is_true()
	return career_id


func _add_legacy_record(career_engine: CareerEngine, campaign_id: String, actor_id: String) -> void:
	(
		assert_bool(
			(
				career_engine
				. append_work_record(
					{
						"campaign_id": campaign_id,
						"actor_id": actor_id,
						"document_type": "test_tablet",
						"subject": "A record from the first generation",
						"outcome": "entered",
						"consequence": "The campaign archive preserves it.",
						"created_tick": 2,
						"created_period": 2,
						"record_id": "legacy-record-" + campaign_id,
						"era_id": "uruk",
						"payload": {"assignment_id": "grain_reckoning"},
						"consequences": {},
					}
				)
			)
		)
		. is_true()
	)


func _add_active_epic(database: CampaignDB, campaign_id: String, actor_id: String) -> void:
	(
		assert_bool(
			(
				database
				. execute(
					"""INSERT INTO epics(
				id, campaign_id, actor_id, title, outcome, created_tick, stages_json, state_json
			) VALUES (?, ?, ?, ?, ?, ?, ?, ?);""",
					[
						"legacy-epic-" + campaign_id,
						campaign_id,
						actor_id,
						"The Family Ledger",
						"active",
						2,
						"[]",
						JSON.stringify({"definition_id": "storehouse_reckoning"}),
					]
				)
			)
		)
		. is_true()
	)


func test_three_generation_cascade_preserves_period_world_and_moves_heirlooms() -> void:
	var catalog: ContentCatalog = _load_catalog()
	var database: CampaignDB = CampaignDB.new()
	assert_bool(database.open_database()).is_true()
	var campaign_id: String = "succession-cascade"
	var setup: Dictionary = _create_scribe_campaign(database, catalog, campaign_id)
	var world_engine: WorldEngine = setup["world_engine"]
	var career_engine: CareerEngine = setup["career_engine"]
	var inventory_service: InventoryService = setup["inventory_service"]
	var gen1_actor: String = str(setup["actor_id"])
	var gen1_career: String = str(setup["career_id"])
	_add_legacy_record(career_engine, campaign_id, gen1_actor)
	_add_active_epic(database, campaign_id, gen1_actor)
	assert_bool(database._set_campaign_period(campaign_id, 9)).is_true()
	assert_bool(career_engine.set_status(campaign_id, gen1_career, "exiled")).is_true()

	var gen2_actor: String = "scribe_g2_" + campaign_id
	var gen2_career: String = _spawn_named_generation(
		database, world_engine, campaign_id, gen1_actor, gen2_actor, "Scribe II"
	)
	assert_int(database._get_campaign_period(campaign_id)).is_equal(9)
	(
		assert_int(
			inventory_service.item_count(campaign_id, gen1_career, &"official_storehouse_seal")
		)
		. is_equal(0)
	)
	(
		assert_int(
			inventory_service.item_count(campaign_id, gen2_career, &"official_storehouse_seal")
		)
		. is_equal(1)
	)
	(
		assert_int(inventory_service.item_count(campaign_id, gen2_career, &"reed_stylus_sharpened"))
		. is_equal(1)
	)
	var gen2_state: Dictionary = career_engine.get_career(campaign_id, gen2_career)
	assert_int(ActionValue.to_int(gen2_state.get("rank_value", -1))).is_equal(0)
	assert_int(ActionValue.to_int(gen2_state.get("career_xp", -1))).is_equal(0)
	var gen2_career_state: Dictionary = gen2_state.get("career_state", {})
	assert_int(ActionValue.to_int(gen2_career_state.get("docket_period", -1))).is_equal(9)
	assert_dict(gen2_career_state.get("docket_history", {})).is_empty()
	var skill_state: Dictionary = gen2_career_state.get("skill_ability", {})
	var tree_data: Dictionary = skill_state.get("tree_data", {})
	assert_dict(tree_data.get("ranks", {})).is_empty()
	(
		assert_int(
			ActionValue.to_int(
				(
					database
					. query(
						"SELECT COUNT(*) AS count FROM work_records WHERE campaign_id = ?;",
						[campaign_id]
					)[0]
					. get("count", 0)
				)
			)
		)
		. is_equal(1)
	)
	(
		assert_int(
			(
				ActionValue
				. to_int(
					(
						database
						. query(
							"SELECT COUNT(*) AS count FROM epics WHERE campaign_id = ? AND outcome = 'active';",
							[campaign_id]
						)[0]
						. get("count", 0)
					)
				)
			)
		)
		. is_equal(1)
	)

	var gen1_actor_rows: Array[Dictionary] = database.query(
		"SELECT actor_payload_json FROM actors WHERE campaign_id = ? AND id = ?;",
		[campaign_id, gen1_actor]
	)
	var gen1_payload: Dictionary = JSON.parse_string(
		str(gen1_actor_rows[0].get("actor_payload_json", "{}"))
	)
	var career_end_summary: Dictionary = gen1_payload.get("career_end_summary", {})
	assert_str(str(career_end_summary.get("status", ""))).is_equal("exiled")
	assert_int(ActionValue.to_int(career_end_summary.get("final_rank", -1))).is_equal(0)
	assert_int(ActionValue.to_int(career_end_summary.get("records", -1))).is_equal(1)
	assert_int(ActionValue.to_int(career_end_summary.get("forgeries", -1))).is_equal(0)
	assert_int(ActionValue.to_int(career_end_summary.get("periods_served", -1))).is_equal(9)
	assert_int(ActionValue.to_int(career_end_summary.get("active_epics", -1))).is_equal(1)

	assert_bool(database._set_campaign_period(campaign_id, 13)).is_true()
	assert_bool(career_engine.set_status(campaign_id, gen2_career, "retired")).is_true()
	var gen3_actor: String = "scribe_g3_" + campaign_id
	var gen3_career: String = _spawn_named_generation(
		database, world_engine, campaign_id, gen2_actor, gen3_actor, "Scribe III"
	)
	assert_int(database._get_campaign_period(campaign_id)).is_equal(13)
	assert_bool(database._set_campaign_period(campaign_id, 12)).is_false()
	(
		assert_int(
			inventory_service.item_count(campaign_id, gen2_career, &"official_storehouse_seal")
		)
		. is_equal(0)
	)
	(
		assert_int(
			inventory_service.item_count(campaign_id, gen3_career, &"official_storehouse_seal")
		)
		. is_equal(1)
	)
	var gen3_actor_rows: Array[Dictionary] = database.query(
		"SELECT actor_payload_json FROM actors WHERE campaign_id = ? AND id = ?;",
		[campaign_id, gen3_actor]
	)
	var gen3_payload: Dictionary = JSON.parse_string(
		str(gen3_actor_rows[0].get("actor_payload_json", "{}"))
	)
	assert_int(ActionValue.to_int(gen3_payload.get("generation_index", 0))).is_equal(3)
	var lineage_rows: Array[Dictionary] = database.query(
		"SELECT lineage_payload_json FROM lineages WHERE campaign_id = ? AND id = ?;",
		[campaign_id, str(setup["lineage_id"])]
	)
	var lineage_payload: Dictionary = JSON.parse_string(
		str(lineage_rows[0].get("lineage_payload_json", "{}"))
	)
	assert_int(ActionValue.to_int(lineage_payload.get("generation_index", 0))).is_equal(3)
	assert_str(str(lineage_payload.get("last_predecessor_actor_id", ""))).is_equal(gen2_actor)

	(
		assert_int(
			ActionValue.to_int(
				(
					database
					. query(
						"SELECT COUNT(*) AS count FROM careers WHERE campaign_id = ?;",
						[campaign_id]
					)[0]
					. get("count", 0)
				)
			)
		)
		. is_equal(3)
	)
	var failed_actor_id: String = "failed-heir-" + campaign_id
	var failed_spawn: bool = world_engine.spawn_descendant_career(
		campaign_id,
		gen3_actor,
		{"actor_id": failed_actor_id, "display_name": "Failed Heir", "career_path": "missing"}
	)
	assert_bool(failed_spawn).is_false()
	var failed_actor_rows: Array[Dictionary] = database.query(
		"SELECT id FROM actors WHERE campaign_id = ? AND id = ?;", [campaign_id, failed_actor_id]
	)
	assert_int(failed_actor_rows.size()).is_equal(0)
	var career_count_rows: Array[Dictionary] = database.query(
		"SELECT COUNT(*) AS count FROM careers WHERE campaign_id = ?;", [campaign_id]
	)
	assert_int(ActionValue.to_int(career_count_rows[0].get("count", 0))).is_equal(3)
	assert_int(database._get_campaign_period(campaign_id)).is_equal(13)
	assert_bool(database.close_database()).is_true()


func test_save_reload_mid_succession_and_after_descendant_activation() -> void:
	var catalog: ContentCatalog = _load_catalog()
	var campaign_id: String = "succession-roundtrip"
	var manager: SaveManager = SaveManager.new()
	manager.delete_save(campaign_id)
	var database: CampaignDB = manager.prepare_new_campaign()
	assert_object(database).is_not_null()
	var setup: Dictionary = _create_scribe_campaign(database, catalog, campaign_id)
	var world_engine: WorldEngine = setup["world_engine"]
	var gen1_actor: String = str(setup["actor_id"])
	var gen1_career: String = str(setup["career_id"])
	assert_bool(database._set_campaign_period(campaign_id, 60)).is_true()
	var rng: SimRng = SimRng.new()
	rng.seed_rng(811)
	var clock: SimClock = SimClock.new()
	clock.tick = 60
	var resolver: ActionResolver = ActionResolver.new()
	assert_bool(resolver.configure(database, catalog, rng, clock)).is_true()
	assert_bool(resolver.retire_succession(campaign_id, gen1_career, gen1_actor)).is_true()
	var ended_actor_rows: Array[Dictionary] = database.query(
		"SELECT actor_payload_json FROM actors WHERE campaign_id = ? AND id = ?;",
		[campaign_id, gen1_actor]
	)
	var ended_actor_payload: Dictionary = JSON.parse_string(
		str(ended_actor_rows[0].get("actor_payload_json", "{}"))
	)
	var ended_summary: Dictionary = ended_actor_payload.get("career_end_summary", {})
	assert_str(str(ended_summary.get("status", ""))).is_equal("retired")
	assert_int(ActionValue.to_int(ended_summary.get("periods_served", -1))).is_equal(60)
	var ended_lineage_rows: Array[Dictionary] = database.query(
		"SELECT lineage_payload_json FROM lineages WHERE campaign_id = ? AND id = ?;",
		[campaign_id, str(setup["lineage_id"])]
	)
	var ended_lineage_payload: Dictionary = JSON.parse_string(
		str(ended_lineage_rows[0].get("lineage_payload_json", "{}"))
	)
	assert_int(ActionValue.to_int(ended_lineage_payload.get("generation_index", 0))).is_equal(1)
	assert_bool(database.save_simulation_state(campaign_id, rng, clock)).is_true()
	assert_bool(manager.finalize_new_campaign(campaign_id)).is_true()
	assert_bool(manager.close_database()).is_true()

	database = manager.load_campaign(campaign_id)
	assert_object(database).is_not_null()
	var active: Dictionary = database.get_active_career(campaign_id)
	assert_str(str(active.get("actor_id", ""))).is_equal(gen1_actor)
	assert_str(str(active.get("career_id", ""))).is_equal(gen1_career)
	assert_int(database._get_campaign_period(campaign_id)).is_equal(60)
	world_engine = WorldEngine.new()
	assert_bool(world_engine.configure(database, catalog)).is_true()
	var gen2_actor: String = "scribe_g2_" + campaign_id
	var gen2_career: String = _spawn_named_generation(
		database, world_engine, campaign_id, gen1_actor, gen2_actor, "Scribe II"
	)
	assert_bool(database.save_simulation_state(campaign_id, rng, clock)).is_true()
	assert_bool(manager.close_database()).is_true()

	database = manager.load_campaign(campaign_id)
	assert_object(database).is_not_null()
	active = database.get_active_career(campaign_id)
	assert_str(str(active.get("actor_id", ""))).is_equal(gen2_actor)
	assert_str(str(active.get("career_id", ""))).is_equal(gen2_career)
	assert_int(database._get_campaign_period(campaign_id)).is_equal(60)
	var reloaded_inventory: InventoryService = InventoryService.new()
	assert_bool(reloaded_inventory.configure(database, catalog)).is_true()
	(
		assert_int(
			reloaded_inventory.item_count(campaign_id, gen2_career, &"official_storehouse_seal")
		)
		. is_equal(1)
	)
	var restored_rng: SimRng = SimRng.new()
	var restored_clock: SimClock = SimClock.new()
	(
		assert_bool(database.restore_simulation_state(campaign_id, restored_rng, restored_clock))
		. is_true()
	)
	assert_int(restored_clock.tick).is_equal(60)
	assert_bool(manager.close_database()).is_true()
	assert_bool(manager.delete_save(campaign_id)).is_true()


func test_save_manager_round_trips_gen_three_active_and_heirlooms() -> void:
	var catalog: ContentCatalog = _load_catalog()
	var campaign_id: String = "succession-gen-three-save"
	var manager: SaveManager = SaveManager.new()
	manager.delete_save(campaign_id)
	var database: CampaignDB = manager.prepare_new_campaign()
	assert_object(database).is_not_null()
	if database == null:
		return
	var setup: Dictionary = _create_scribe_campaign(database, catalog, campaign_id)
	var world_engine: WorldEngine = setup["world_engine"]
	var career_engine: CareerEngine = setup["career_engine"]
	var inventory: InventoryService = setup["inventory_service"]
	var gen_one_actor: String = str(setup["actor_id"])
	var gen_one_career: String = str(setup["career_id"])
	assert_bool(database._set_campaign_period(campaign_id, 9)).is_true()
	var rng: SimRng = SimRng.new()
	rng.seed_rng(811)
	var clock: SimClock = SimClock.new()
	clock.tick = 9
	assert_bool(career_engine.set_status(campaign_id, gen_one_career, "retired")).is_true()
	var gen_two_actor: String = "scribe_g2_" + campaign_id
	var gen_two_career: String = _spawn_named_generation(
		database, world_engine, campaign_id, gen_one_actor, gen_two_actor, "Scribe II"
	)
	(
		assert_int(inventory.item_count(campaign_id, gen_two_career, &"official_storehouse_seal"))
		. is_equal(1)
	)
	assert_bool(career_engine.set_status(campaign_id, gen_two_career, "retired")).is_true()
	assert_bool(database._set_campaign_period(campaign_id, 13)).is_true()
	clock.tick = 13
	var gen_three_actor: String = "scribe_g3_" + campaign_id
	var gen_three_career: String = _spawn_named_generation(
		database, world_engine, campaign_id, gen_two_actor, gen_three_actor, "Scribe III"
	)
	assert_int(database._get_campaign_period(campaign_id)).is_equal(13)
	(
		assert_int(inventory.item_count(campaign_id, gen_one_career, &"official_storehouse_seal"))
		. is_equal(0)
	)
	(
		assert_int(inventory.item_count(campaign_id, gen_two_career, &"official_storehouse_seal"))
		. is_equal(0)
	)
	(
		assert_int(inventory.item_count(campaign_id, gen_three_career, &"official_storehouse_seal"))
		. is_equal(1)
	)
	assert_bool(database.save_simulation_state(campaign_id, rng, clock)).is_true()
	assert_bool(manager.finalize_new_campaign(campaign_id)).is_true()
	assert_bool(manager.close_database()).is_true()

	database = manager.load_campaign(campaign_id)
	assert_object(database).is_not_null()
	if database != null:
		var active: Dictionary = database.get_active_career(campaign_id)
		assert_str(str(active.get("actor_id", ""))).is_equal(gen_three_actor)
		assert_str(str(active.get("career_id", ""))).is_equal(gen_three_career)
		assert_int(database._get_campaign_period(campaign_id)).is_equal(13)
		var actor_rows: Array[Dictionary] = database.query(
			"SELECT actor_payload_json FROM actors WHERE campaign_id = ? AND id = ?;",
			[campaign_id, gen_three_actor]
		)
		assert_int(actor_rows.size()).is_equal(1)
		var actor_payload: Dictionary = JSON.parse_string(
			str(actor_rows[0].get("actor_payload_json", "{}"))
		)
		assert_int(ActionValue.to_int(actor_payload.get("generation_index", 0))).is_equal(3)
		var lineage_rows: Array[Dictionary] = database.query(
			"SELECT lineage_payload_json FROM lineages WHERE campaign_id = ? AND id = ?;",
			[campaign_id, str(setup["lineage_id"])]
		)
		assert_int(lineage_rows.size()).is_equal(1)
		var lineage_payload: Dictionary = JSON.parse_string(
			str(lineage_rows[0].get("lineage_payload_json", "{}"))
		)
		assert_int(ActionValue.to_int(lineage_payload.get("generation_index", 0))).is_equal(3)
		assert_str(str(lineage_payload.get("last_predecessor_actor_id", ""))).is_equal(
			gen_two_actor
		)
		var restored_inventory: InventoryService = InventoryService.new()
		assert_bool(restored_inventory.configure(database, catalog)).is_true()
		(
			assert_int(
				restored_inventory.item_count(
					campaign_id, gen_three_career, &"official_storehouse_seal"
				)
			)
			. is_equal(1)
		)
		(
			assert_int(
				restored_inventory.item_count(
					campaign_id, gen_two_career, &"official_storehouse_seal"
				)
			)
			. is_equal(0)
		)
		var restored_rng: SimRng = SimRng.new()
		var restored_clock: SimClock = SimClock.new()
		(
			assert_bool(
				database.restore_simulation_state(campaign_id, restored_rng, restored_clock)
			)
			. is_true()
		)
		assert_int(restored_clock.tick).is_equal(13)
	assert_bool(manager.close_database()).is_true()
	assert_bool(manager.delete_save(campaign_id)).is_true()
	await get_tree().process_frame
	assert_int(Node.get_orphan_node_ids().size()).is_equal(0)


func test_retirement_is_authored_and_desk_reentry_refreshes_generation() -> void:
	var catalog: ContentCatalog = _load_catalog()
	var database: CampaignDB = CampaignDB.new()
	assert_bool(database.open_database()).is_true()
	var campaign_id: String = "succession-ui-reentry"
	var setup: Dictionary = _create_scribe_campaign(database, catalog, campaign_id)
	var gen1_actor: String = str(setup["actor_id"])
	var gen1_career: String = str(setup["career_id"])
	var world_engine: WorldEngine = setup["world_engine"]
	var career_engine: CareerEngine = setup["career_engine"]
	_add_active_epic(database, campaign_id, gen1_actor)
	var institution_id: String = "institution-" + campaign_id
	(
		assert_bool(
			world_engine.create_institution(campaign_id, institution_id, &"storehouse", &"uruk")
		)
		. is_true()
	)
	(
		assert_bool(
			database.execute(
				"INSERT INTO schema_meta(meta_key, meta_value) VALUES (?, ?);",
				["campaign_era:" + campaign_id, "uruk"]
			)
		)
		. is_true()
	)
	assert_bool(database._set_campaign_period(campaign_id, 60)).is_true()
	var rng: SimRng = SimRng.new()
	var clock: SimClock = SimClock.new()
	var desk_scene: PackedScene = load("res://src/ui/desk/storehouse_desk.tscn") as PackedScene
	assert_object(desk_scene).is_not_null()
	var desk: StorehouseDeskPresenter = desk_scene.instantiate() as StorehouseDeskPresenter
	add_child(desk)
	var context: Dictionary = {
		"campaign_id": campaign_id,
		"actor_id": gen1_actor,
		"career_id": gen1_career,
		"institution_id": institution_id,
		"database": database,
		"catalog": catalog,
		"rng": rng,
		"clock": clock,
		"era_def": catalog.eras[&"uruk"],
		"career_def": catalog.careers[&"civil"],
		"institution_def": catalog.institutions[&"storehouse"],
	}
	assert_bool(desk.configure(context)).is_true()
	var retire_button: Button = desk.find_child("RetireSuccessionButton", true, false) as Button
	assert_object(retire_button).is_not_null()
	assert_bool(retire_button.disabled).is_false()
	retire_button.pressed.emit()
	var retired_career: Dictionary = career_engine.get_career(campaign_id, gen1_career)
	var retired_state_value: Variant = retired_career.get("career_state", {})
	var retired_state: Dictionary = retired_state_value if retired_state_value is Dictionary else {}
	assert_str(str(retired_state.get("status", ""))).is_equal("retired")
	var retired_actor_rows: Array[Dictionary] = database.query(
		"SELECT actor_payload_json FROM actors WHERE campaign_id = ? AND id = ?;",
		[campaign_id, gen1_actor]
	)
	var retired_actor_payload: Dictionary = JSON.parse_string(
		str(retired_actor_rows[0].get("actor_payload_json", "{}"))
	)
	var retired_summary_value: Variant = retired_actor_payload.get("career_end_summary", {})
	var retired_summary: Dictionary = (
		retired_summary_value if retired_summary_value is Dictionary else {}
	)
	assert_str(str(retired_summary.get("status", ""))).is_equal("retired")
	(desk.get_node("DrawerOverlay/DrawerSurface/DrawerColumn/DrawerContent/SkillsPanel") as Control).show()
	(desk.get_node("DrawerOverlay/DrawerSurface/DrawerColumn/DrawerContent/InventoryPanel") as Control).show()
	(desk.get_node("DrawerOverlay/DrawerSurface/DrawerColumn/DrawerContent/BazaarPanel") as Control).show()
	var gen2_actor: String = "scribe_g2_" + campaign_id
	var gen2_career: String = _spawn_named_generation(
		database, world_engine, campaign_id, gen1_actor, gen2_actor, "Scribe II"
	)
	context["actor_id"] = gen2_actor
	context["career_id"] = gen2_career
	assert_bool(desk.configure(context)).is_true()
	assert_bool((desk.get_node("DrawerOverlay/DrawerSurface/DrawerColumn/DrawerContent/SkillsPanel") as Control).visible).is_false()
	assert_bool((desk.get_node("DrawerOverlay/DrawerSurface/DrawerColumn/DrawerContent/InventoryPanel") as Control).visible).is_false()
	assert_bool((desk.get_node("DrawerOverlay/DrawerSurface/DrawerColumn/DrawerContent/BazaarPanel") as Control).visible).is_false()
	(
		assert_bool(
			(desk.get_node("Margin/Page/Hud/CareerLabel") as Label).text.contains("Gen II")
		)
		. is_true()
	)
	desk.open_lineage_ledger()
	assert_bool(desk._drawer_overlay.visible).is_true()
	assert_bool(desk._dynasty_panel.visible).is_true()
	var ledger_text: RichTextLabel = desk._dynasty_entries
	assert_bool(ledger_text.text.contains("Gen I")).is_true()
	assert_bool(ledger_text.text.contains("Gen II")).is_true()
	desk._drawer_close_button.pressed.emit()
	desk.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	assert_int(Node.get_orphan_node_ids().size()).is_equal(0)
	assert_bool(database.close_database()).is_true()


func test_app_root_dossier_continues_as_named_heir_into_fresh_desk() -> void:
	var catalog: ContentCatalog = _load_catalog()
	var database: CampaignDB = CampaignDB.new()
	assert_bool(database.open_database()).is_true()
	var campaign_id: String = "succession-app-root"
	var setup: Dictionary = _create_scribe_campaign(database, catalog, campaign_id)
	var gen1_actor: String = str(setup["actor_id"])
	var gen1_career: String = str(setup["career_id"])
	var world_engine: WorldEngine = setup["world_engine"]
	var career_engine: CareerEngine = setup["career_engine"]
	_add_active_epic(database, campaign_id, gen1_actor)
	var institution_id: String = "institution-" + campaign_id
	(
		assert_bool(
			world_engine.create_institution(campaign_id, institution_id, &"storehouse", &"uruk")
		)
		. is_true()
	)
	(
		assert_bool(
			database.execute(
				"INSERT INTO schema_meta(meta_key, meta_value) VALUES (?, ?);",
				["campaign_era:" + campaign_id, "uruk"]
			)
		)
		. is_true()
	)
	assert_bool(database._set_campaign_period(campaign_id, 60)).is_true()
	assert_bool(career_engine.set_status(campaign_id, gen1_career, "retired")).is_true()

	var app_scene: PackedScene = load("res://src/ui/app_root.tscn") as PackedScene
	assert_object(app_scene).is_not_null()
	var app: SoeAppRoot = app_scene.instantiate() as SoeAppRoot
	add_child(app)
	app._database = database
	app._catalog = catalog
	app._rng = SimRng.new()
	app._clock = SimClock.new()
	app.active_campaign_context = {
		"campaign_id": campaign_id,
		"actor_id": gen1_actor,
		"career_id": gen1_career,
		"career_path": "civil",
		"institution_id": institution_id,
		"database": database,
		"catalog": catalog,
		"rng": app._rng,
		"clock": app._clock,
		"era_def": catalog.eras[&"uruk"],
		"career_def": catalog.careers[&"civil"],
		"institution_def": catalog.institutions[&"storehouse"],
	}
	assert_bool(app._desk.configure(app.active_campaign_context)).is_true()
	(
		app
		. _show_career_dossier(
			{
				"status": "retired",
				"parent_actor_id": gen1_actor,
				"scribe_name": "Scribe I",
				"generation_index": 1,
				"career_path": "civil",
				"final_rank": 0,
				"legacy": "Gen I legacy and campaign archive remain.",
				"successor_actor_id": "",
				"successor_career_id": "",
			}
		)
	)
	var name_input: LineEdit = (
		app._dossier.find_child("DescendantNameInput", true, false) as LineEdit
	)
	assert_object(name_input).is_not_null()
	name_input.text = "Scribe II"
	var continue_button: Button = null
	for button_node: Node in app._dossier.find_children("*", "Button", true, false):
		var button: Button = button_node as Button
		if button != null and button.text == "Continue as Descendant":
			continue_button = button
			break
	assert_object(continue_button).is_not_null()
	continue_button.pressed.emit()
	await get_tree().process_frame
	var active: Dictionary = database.get_active_career(campaign_id)
	var gen2_actor: String = str(active.get("actor_id", ""))
	var gen2_career: String = str(active.get("career_id", ""))
	assert_bool(gen2_actor != gen1_actor).is_true()
	(
		assert_str(
			str(
				(
					database
					. query(
						"SELECT display_name FROM actors WHERE campaign_id = ? AND id = ?;",
						[campaign_id, gen2_actor]
					)[0]
					. get("display_name", "")
				)
			)
		)
		. is_equal("Scribe II")
	)
	assert_int(database._get_campaign_period(campaign_id)).is_equal(60)
	(
		assert_bool(
			(app._desk.get_node("Margin/Page/Hud/CareerLabel") as Label).text.contains(
				"Gen II"
			)
		)
		. is_true()
	)
	assert_object(app._desk.get_epic_card("legacy-epic-" + campaign_id)).is_not_null()
	app.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	assert_int(Node.get_orphan_node_ids().size()).is_equal(0)
	assert_bool(database.close_database()).is_true()
