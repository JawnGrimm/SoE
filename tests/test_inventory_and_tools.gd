extends GdUnitTestSuite


func _load_catalog() -> ContentCatalog:
	var catalog: ContentCatalog = ContentCatalog.new()
	assert_bool(catalog.load_from_group_path("res://content/content_group.tres")).is_true()
	assert_int(ContentValidator.new().validate(catalog).size()).is_equal(0)
	return catalog


func _create_inventory_campaign(
	database: CampaignDB, catalog: ContentCatalog, campaign_id: String
) -> InventoryService:
	assert_bool(database.create_campaign(campaign_id, "inventory-test", 73)).is_true()
	var actor_inserted: bool = database.execute(
		"INSERT INTO actors(id, campaign_id, display_name, actor_kind) VALUES (?, ?, ?, ?);",
		["actor-" + campaign_id, campaign_id, "Test Scribe", "person"]
	)
	assert_bool(actor_inserted).is_true()
	var career_engine: CareerEngine = CareerEngine.new()
	assert_bool(career_engine.configure(database, catalog)).is_true()
	var career_created: bool = career_engine.create_career(
		campaign_id, "career-" + campaign_id, "actor-" + campaign_id, &"civil"
	)
	assert_bool(career_created).is_true()
	var career_activated: bool = database.set_active_career(
		campaign_id, "actor-" + campaign_id, "career-" + campaign_id
	)
	assert_bool(career_activated).is_true()
	var era_saved: bool = database.execute(
		"INSERT INTO schema_meta(meta_key, meta_value) VALUES (?, ?);",
		["campaign_era:" + campaign_id, "uruk"]
	)
	assert_bool(era_saved).is_true()
	var service: InventoryService = InventoryService.new()
	assert_bool(service.configure(database, catalog)).is_true()
	var starter_items: Variant = catalog.eras[&"uruk"].metadata.get("starting_items", [])
	var starter_initialized: bool = service.initialize_starter(
		campaign_id, "career-" + campaign_id, catalog.careers[&"civil"], false, starter_items
	)
	assert_bool(starter_initialized).is_true()
	return service


func test_inventory_kit_classes_and_starter_tools_work_headlessly() -> void:
	var kit_script_paths: Array[String] = [
		"res://addons/inventory_kit/nodes/inventory.gd",
		"res://addons/inventory_kit/core/container.gd",
		"res://addons/inventory_kit/core/item_definition.gd",
	]
	for script_path: String in kit_script_paths:
		var kit_script: Script = load(script_path) as Script
		assert_object(kit_script).is_not_null()
		assert_bool(kit_script.can_instantiate()).is_true()
	var inventory_node: IKInventory = IKInventory.new()
	add_child(inventory_node)
	inventory_node.queue_free()
	await get_tree().process_frame
	var catalog: ContentCatalog = _load_catalog()
	assert_int(catalog.items.size()).is_equal(13)
	var database: CampaignDB = CampaignDB.new()
	assert_bool(database.open_database()).is_true()
	var service: InventoryService = _create_inventory_campaign(
		database, catalog, "inventory-kit-test"
	)
	var campaign_id: String = "inventory-kit-test"
	var career_id: String = "career-inventory-kit-test"
	assert_bool(service.has_item(campaign_id, career_id, &"silver_shekel")).is_true()
	assert_int(service.item_count(campaign_id, career_id, &"silver_shekel")).is_equal(3)
	assert_bool(service.is_equipped(campaign_id, career_id, &"official_storehouse_seal")).is_true()
	assert_bool(service.is_equipped(campaign_id, career_id, &"reed_stylus_sharpened")).is_true()
	var modifiers: Dictionary = service.get_passive_modifiers(campaign_id, career_id)
	assert_float(ActionValue.to_float(modifiers.get("exposure_risk_delta", 0.0))).is_equal(-0.12)
	assert_int(ActionValue.to_int(modifiers.get("skill_bonus_accounting", 0))).is_equal(1)
	assert_bool(database.close_database()).is_true()


func test_inventory_stacks_equips_context_and_invalid_consume_are_atomic() -> void:
	var catalog: ContentCatalog = _load_catalog()
	var database: CampaignDB = CampaignDB.new()
	assert_bool(database.open_database()).is_true()
	var service: InventoryService = _create_inventory_campaign(
		database, catalog, "inventory-ops-test"
	)
	var career_id: String = "career-inventory-ops-test"
	assert_bool(service.add_item("inventory-ops-test", career_id, &"silver_shekel", 2)).is_true()
	assert_int(service.item_count("inventory-ops-test", career_id, &"silver_shekel")).is_equal(5)
	assert_bool(database.begin_transaction()).is_true()
	var invalid_consume: bool = service.consume_item(
		"inventory-ops-test", career_id, &"silver_shekel", 99, true
	)
	assert_bool(invalid_consume).is_false()
	assert_bool(database.rollback_transaction()).is_true()
	assert_int(service.item_count("inventory-ops-test", career_id, &"silver_shekel")).is_equal(5)
	var silver_consumed: bool = service.consume_item(
		"inventory-ops-test", career_id, &"silver_shekel", 1
	)
	assert_bool(silver_consumed).is_true()
	assert_int(service.item_count("inventory-ops-test", career_id, &"silver_shekel")).is_equal(4)
	var tablet_added: bool = service.add_item(
		"inventory-ops-test", career_id, &"buried_discrepancy_tablet", 1
	)
	assert_bool(tablet_added).is_true()
	var contraband_flags: Dictionary = service.get_context_flags("inventory-ops-test", career_id)
	assert_int(ActionValue.to_int(contraband_flags.get("contraband_heat", 0))).is_equal(4)
	var carried_modifiers: Dictionary = service.get_passive_modifiers(
		"inventory-ops-test", career_id
	)
	var carried_risk: float = ActionValue.to_float(
		carried_modifiers.get("exposure_risk_delta", 0.0)
	)
	assert_bool(carried_risk > 0.12 and carried_risk < 0.14).is_true()
	assert_bool(service.add_item("inventory-ops-test", career_id, &"forged_gate_pass", 1)).is_true()
	assert_bool(service.has_item("inventory-ops-test", career_id, &"forged_gate_pass")).is_true()
	var flags: Dictionary = service.get_context_flags("inventory-ops-test", career_id)
	assert_bool(ActionValue.to_bool(flags.get("has_item_forged_gate_pass", false))).is_true()
	assert_int(ActionValue.to_int(flags.get("item_count_forged_gate_pass", 0))).is_equal(1)
	assert_bool(database.close_database()).is_true()


func test_inventory_state_survives_save_manager_close_and_reload() -> void:
	var catalog: ContentCatalog = _load_catalog()
	var campaign_id: String = "inventory-save-roundtrip"
	var manager: SaveManager = SaveManager.new()
	manager.delete_save(campaign_id)
	var database: CampaignDB = manager.prepare_new_campaign()
	assert_object(database).is_not_null()
	var service: InventoryService = _create_inventory_campaign(database, catalog, campaign_id)
	var silver_granted: bool = service.add_item(
		campaign_id, "career-" + campaign_id, &"silver_shekel", 7
	)
	assert_bool(silver_granted).is_true()
	var rng: SimRng = SimRng.new()
	rng.seed_rng(73)
	var clock: SimClock = SimClock.new()
	assert_bool(database.save_simulation_state(campaign_id, rng, clock)).is_true()
	assert_bool(manager.finalize_new_campaign(campaign_id)).is_true()
	assert_bool(manager.close_database()).is_true()
	var loaded: CampaignDB = manager.load_campaign(campaign_id)
	assert_object(loaded).is_not_null()
	var loaded_service: InventoryService = InventoryService.new()
	assert_bool(loaded_service.configure(loaded, catalog)).is_true()
	var saved_silver_count: int = loaded_service.item_count(
		campaign_id, "career-" + campaign_id, &"silver_shekel"
	)
	assert_int(saved_silver_count).is_equal(10)
	assert_bool(manager.close_database()).is_true()
	assert_bool(manager.delete_save(campaign_id)).is_true()


func test_forged_gate_pass_unlocks_city_gate_travel() -> void:
	var catalog: ContentCatalog = _load_catalog()
	var database: CampaignDB = CampaignDB.new()
	assert_bool(database.open_database()).is_true()
	var service: InventoryService = _create_inventory_campaign(
		database, catalog, "inventory-gate-test"
	)
	var campaign_id: String = "inventory-gate-test"
	var career_id: String = "career-inventory-gate-test"
	var actor_id: String = "actor-inventory-gate-test"
	assert_bool(database._set_current_location(campaign_id, actor_id, "city_garrison")).is_true()
	var resolver: ActionResolver = ActionResolver.new()
	var rng: SimRng = SimRng.new()
	var clock: SimClock = SimClock.new()
	assert_bool(resolver.configure(database, catalog, rng, clock)).is_true()
	var command: ActionCommand = ActionCommand.new()
	command.command_id = "inventory-gate-travel-without-pass"
	command.actor_id = actor_id
	command.action_type = &"travel"
	command.issued_tick = clock.tick
	command.payload = {
		"campaign_id": campaign_id,
		"career_id": career_id,
		"era_id": "uruk",
		"institution_id": "institution-inventory-gate-test",
		"destination_location_id": "outer_village",
	}
	var indirect: ResolutionResult = resolver.resolve_travel(command)
	assert_bool(indirect.accepted).is_false()
	assert_int(clock.tick).is_equal(0)
	assert_str(database._get_current_location(campaign_id, actor_id)).is_equal("city_garrison")
	assert_bool(database._set_current_location(campaign_id, actor_id, "city_garrison")).is_true()
	clock.tick = 0
	assert_bool(service.add_item(campaign_id, career_id, &"forged_gate_pass", 1)).is_true()
	command.command_id = "inventory-gate-travel-with-pass"
	command.issued_tick = clock.tick
	var direct: ResolutionResult = resolver.resolve_travel(command)
	assert_bool(direct.accepted).is_true()
	assert_int(clock.tick).is_equal(1)
	assert_str(database._get_current_location(campaign_id, actor_id)).is_equal("outer_village")
	assert_bool(database.close_database()).is_true()


func test_counterfeit_seal_reduces_forgery_exposure_modifier() -> void:
	var catalog: ContentCatalog = _load_catalog()
	var database: CampaignDB = CampaignDB.new()
	assert_bool(database.open_database()).is_true()
	var service: InventoryService = _create_inventory_campaign(
		database, catalog, "inventory-counterfeit-test"
	)
	var campaign_id: String = "inventory-counterfeit-test"
	var career_id: String = "career-inventory-counterfeit-test"
	assert_bool(service.unequip(campaign_id, career_id, &"seal")).is_true()
	assert_bool(service.add_item(campaign_id, career_id, &"counterfeit_bronze_seal", 1)).is_true()
	var inventory: Dictionary = service.get_inventory(campaign_id, career_id)
	var bag: Array = inventory["bag"]
	var counterfeit_slot: int = -1
	for index: int in bag.size():
		var stack_data: Dictionary = bag[index] if bag[index] is Dictionary else {}
		if str(stack_data.get("id", "")) == "counterfeit_bronze_seal":
			counterfeit_slot = index
	assert_bool(counterfeit_slot >= 0).is_true()
	assert_bool(service.equip(campaign_id, career_id, counterfeit_slot)).is_true()
	var modifiers: Dictionary = service.get_passive_modifiers(campaign_id, career_id)
	assert_float(ActionValue.to_float(modifiers.get("forgery_risk_delta", 0.0))).is_equal(-0.18)
	assert_bool(database.close_database()).is_true()


func test_inventory_panel_teardown_leaves_no_orphan_nodes() -> void:
	var catalog: ContentCatalog = _load_catalog()
	var database: CampaignDB = CampaignDB.new()
	assert_bool(database.open_database()).is_true()
	var service: InventoryService = _create_inventory_campaign(
		database, catalog, "inventory-ui-test"
	)
	var panel_scene: PackedScene = (
		load("res://src/ui/inventory/inventory_panel.tscn") as PackedScene
	)
	assert_object(panel_scene).is_not_null()
	var panel: InventoryPanel = panel_scene.instantiate() as InventoryPanel
	add_child(panel)
	assert_bool(panel.configure(service, "inventory-ui-test", "career-inventory-ui-test")).is_true()
	panel.queue_free()
	await get_tree().process_frame
	assert_int(Node.get_orphan_node_ids().size()).is_equal(0)
	assert_bool(database.close_database()).is_true()
