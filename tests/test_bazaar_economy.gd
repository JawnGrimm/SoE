extends GdUnitTestSuite


func _load_catalog() -> ContentCatalog:
	var catalog := ContentCatalog.new()
	assert_bool(catalog.load_from_group_path("res://content/content_group.tres")).is_true()
	assert_int(ContentValidator.new().validate(catalog).size()).is_equal(0)
	return catalog


func _create_inventory_campaign(
	database: CampaignDB, catalog: ContentCatalog, campaign_id: String
) -> InventoryService:
	assert_bool(database.create_campaign(campaign_id, "bazaar-test", 91)).is_true()
	var actor_inserted: bool = database.execute(
		"INSERT INTO actors(id, campaign_id, display_name, actor_kind) VALUES (?, ?, ?, ?);",
		["actor-" + campaign_id, campaign_id, "Test Scribe", "person"]
	)
	assert_bool(actor_inserted).is_true()
	var career_engine := CareerEngine.new()
	assert_bool(career_engine.configure(database, catalog)).is_true()
	(
		assert_bool(
			career_engine.create_career(
				campaign_id, "career-" + campaign_id, "actor-" + campaign_id, &"civil"
			)
		)
		. is_true()
	)
	(
		assert_bool(
			database.set_active_career(campaign_id, "actor-" + campaign_id, "career-" + campaign_id)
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
	var service := InventoryService.new()
	assert_bool(service.configure(database, catalog)).is_true()
	var starting_items: Variant = catalog.eras[&"uruk"].metadata.get("starting_items", [])
	(
		assert_bool(
			service.initialize_starter(
				campaign_id,
				"career-" + campaign_id,
				catalog.careers[&"civil"],
				false,
				starting_items
			)
		)
		. is_true()
	)
	return service


func _find_bag_slot(
	service: InventoryService, campaign_id: String, career_id: String, item_id: StringName
) -> int:
	var inventory: Dictionary = service.get_inventory(campaign_id, career_id)
	var bag: Array = inventory.get("bag", [])
	for slot_index: int in bag.size():
		var stack_value: Variant = bag[slot_index]
		if not stack_value is Dictionary:
			continue
		var stack: Dictionary = stack_value
		if str(stack.get("id", "")) == str(item_id):
			return slot_index
	return -1


func _create_desk_context(catalog: ContentCatalog, database: CampaignDB) -> Dictionary:
	var career: CareerDef = catalog.careers[&"civil"]
	var institution: InstitutionDef = catalog.institutions[StringName(
		str(career.metadata.get("starting_institution_id", ""))
	)]
	var rng := SimRng.new()
	rng.seed_rng(1901)
	var clock := SimClock.new()
	var setup := CampaignSetup.new()
	assert_bool(setup.configure(database, catalog)).is_true()
	var options: Dictionary = {
		"campaign_id": "bazaar-desk-integration",
		"actor_id": "scribe-bazaar-desk",
		"actor_name": "Uruk Scribe",
		"lineage_id": "lineage-bazaar-desk",
		"lineage_name": "Household of the Record",
		"career_id": "career-bazaar-desk",
		"career_def_id": str(career.id),
		"institution_id": "institution-bazaar-desk",
		"institution_def_id": str(institution.id),
		"era_id": "uruk",
		"origin_id": "city",
		"backstory_answers": {"household_trade": "grain", "first_lesson": "elder"},
		"rng_seed": 1901,
		"created_at": "bazaar_test",
	}
	assert_bool(setup.initialize_campaign(rng, clock, options)).is_true()
	var context: Dictionary = options.duplicate(true)
	context["database"] = database
	context["catalog"] = catalog
	context["campaign_setup"] = setup
	context["rng"] = rng
	context["clock"] = clock
	context["era_def"] = catalog.eras[&"uruk"]
	context["career_def"] = career
	context["institution_def"] = institution
	return context


func test_bazaar_purchase_deducts_silver_and_persists_satchel_in_sqlite() -> void:
	var catalog := _load_catalog()
	assert_int(catalog.items.size()).is_equal(12)
	var database := CampaignDB.new()
	assert_bool(database.open_database(":memory:")).is_true()
	var campaign_id := "bazaar-purchase-test"
	var career_id := "career-" + campaign_id
	var service := _create_inventory_campaign(database, catalog, campaign_id)
	assert_int(service.get_bazaar_items().size()).is_equal(6)
	assert_int(service.item_count(campaign_id, career_id, &"silver_shekel")).is_equal(3)
	assert_bool(service.purchase_item(campaign_id, career_id, &"clay_tablet_blank", 2)).is_true()
	assert_int(service.item_count(campaign_id, career_id, &"silver_shekel")).is_equal(1)
	assert_int(service.item_count(campaign_id, career_id, &"clay_tablet_blank")).is_equal(2)
	var rows: Array[Dictionary] = database.query(
		"SELECT career_state_json FROM careers WHERE campaign_id = ? AND id = ?;",
		[campaign_id, career_id]
	)
	assert_bool(rows.is_empty()).is_false()
	if not rows.is_empty():
		var state_value: Variant = JSON.parse_string(str(rows[0].get("career_state_json", "{}")))
		assert_bool(state_value is Dictionary).is_true()
		if state_value is Dictionary:
			var state: Dictionary = state_value
			var inventory: Dictionary = state.get("inventory", {})
			var bag: Array = inventory.get("bag", [])
			var clay_saved: int = 0
			for stack_value: Variant in bag:
				if not stack_value is Dictionary:
					continue
				var stack: Dictionary = stack_value
				if str(stack.get("id", "")) == "clay_tablet_blank":
					clay_saved = ActionValue.to_int(stack.get("amount", 0))
			assert_int(clay_saved).is_equal(2)
	var expensive_purchase: bool = service.purchase_item(
		campaign_id, career_id, &"lapis_lazuli_seal"
	)
	assert_bool(expensive_purchase).is_false()
	assert_int(service.item_count(campaign_id, career_id, &"silver_shekel")).is_equal(1)
	assert_int(service.item_count(campaign_id, career_id, &"clay_tablet_blank")).is_equal(2)
	assert_bool(database.close_database()).is_true()


func test_purchased_gear_equips_and_passive_modifiers_persist_in_sqlite() -> void:
	var catalog := _load_catalog()
	var database := CampaignDB.new()
	assert_bool(database.open_database(":memory:")).is_true()
	var campaign_id := "bazaar-equipment-test"
	var career_id := "career-" + campaign_id
	var service := _create_inventory_campaign(database, catalog, campaign_id)
	assert_bool(service.add_item(campaign_id, career_id, &"silver_shekel", 20)).is_true()
	assert_bool(service.unequip(campaign_id, career_id, &"seal")).is_true()
	assert_bool(service.unequip(campaign_id, career_id, &"stylus")).is_true()
	for item_id: StringName in [
		&"ox_bone_stylus",
		&"bleached_temple_linen_tunic",
		&"reinforced_reed_sandals",
		&"lapis_lazuli_seal",
	]:
		assert_bool(service.purchase_item(campaign_id, career_id, item_id)).is_true()
	for item_id: StringName in [
		&"lapis_lazuli_seal",
		&"ox_bone_stylus",
		&"bleached_temple_linen_tunic",
		&"reinforced_reed_sandals",
	]:
		var debug_inventory: Dictionary = service.get_inventory(campaign_id, career_id)
		print(
			"BAZAAR EQUIP TRACE ",
			str(item_id),
			" count=",
			service.item_count(campaign_id, career_id, item_id),
			" bag=",
			JSON.stringify(debug_inventory.get("bag", []))
		)
		var bag_slot: int = _find_bag_slot(service, campaign_id, career_id, item_id)
		assert_bool(bag_slot >= 0).is_true()
		if bag_slot >= 0:
			var equip_result: bool = service.equip(campaign_id, career_id, bag_slot)
			print(
				"BAZAAR EQUIP RESULT ",
				str(item_id),
				" slot=",
				bag_slot,
				" result=",
				equip_result,
				" is_equipped=",
				service.is_equipped(campaign_id, career_id, item_id),
				" equipment=",
				JSON.stringify(service.get_inventory(campaign_id, career_id).get("equipped", []))
			)
			assert_bool(equip_result).is_true()
		assert_bool(service.is_equipped(campaign_id, career_id, item_id)).is_true()
	var modifiers: Dictionary = service.get_passive_modifiers(campaign_id, career_id)
	print("BAZAAR PASSIVES ", JSON.stringify(modifiers))
	assert_float(ActionValue.to_float(modifiers.get("exposure_risk_delta", 0.0))).is_equal(-0.23)
	assert_int(ActionValue.to_int(modifiers.get("skill_bonus_accounting", 0))).is_equal(2)
	assert_int(ActionValue.to_int(modifiers.get("skill_bonus_administration", 0))).is_equal(1)
	assert_int(ActionValue.to_int(modifiers.get("travel_cost_delta", 0))).is_equal(-1)
	var rows: Array[Dictionary] = database.query(
		"SELECT career_state_json FROM careers WHERE campaign_id = ? AND id = ?;",
		[campaign_id, career_id]
	)
	assert_bool(rows.is_empty()).is_false()
	if not rows.is_empty():
		var state_value: Variant = JSON.parse_string(str(rows[0].get("career_state_json", "{}")))
		assert_bool(state_value is Dictionary).is_true()
		if state_value is Dictionary:
			var state: Dictionary = state_value
			var inventory: Dictionary = state.get("inventory", {})
			var equipped: Array = inventory.get("equipped", [])
			assert_int(equipped.size()).is_equal(4)
			for slot_index: int in [
				InventoryService.EQUIPMENT_SLOTS.find(&"seal"),
				InventoryService.EQUIPMENT_SLOTS.find(&"stylus"),
				InventoryService.EQUIPMENT_SLOTS.find(&"clothing"),
				InventoryService.EQUIPMENT_SLOTS.find(&"footwear"),
			]:
				assert_bool(equipped[slot_index] is Dictionary).is_true()
	assert_bool(database.close_database()).is_true()


func test_reinforced_sandals_reduce_multi_hop_travel_cost() -> void:
	var catalog := _load_catalog()
	var database := CampaignDB.new()
	assert_bool(database.open_database(":memory:")).is_true()
	var campaign_id := "bazaar-travel-test"
	var career_id := "career-" + campaign_id
	var actor_id := "actor-" + campaign_id
	var service := _create_inventory_campaign(database, catalog, campaign_id)
	assert_bool(service.purchase_item(campaign_id, career_id, &"reinforced_reed_sandals")).is_true()
	var sandals_slot: int = _find_bag_slot(
		service, campaign_id, career_id, &"reinforced_reed_sandals"
	)
	assert_bool(sandals_slot >= 0).is_true()
	if sandals_slot >= 0:
		assert_bool(service.equip(campaign_id, career_id, sandals_slot)).is_true()
	assert_bool(database._set_current_location(campaign_id, actor_id, "city_garrison")).is_true()
	var resolver := ActionResolver.new()
	var rng := SimRng.new()
	var clock := SimClock.new()
	assert_bool(resolver.configure(database, catalog, rng, clock)).is_true()
	var command := ActionCommand.new()
	command.command_id = "bazaar-travel-sandals"
	command.actor_id = actor_id
	command.action_type = &"travel"
	command.issued_tick = clock.tick
	command.payload = {
		"campaign_id": campaign_id,
		"career_id": career_id,
		"era_id": "uruk",
		"institution_id": "institution-" + campaign_id,
		"destination_location_id": "outer_village",
	}
	var result: ResolutionResult = resolver.resolve_travel(command)
	assert_bool(result.accepted).is_true()
	assert_int(clock.tick).is_equal(2)
	assert_bool(database.close_database()).is_true()


func test_quartermaster_exchange_offers_clay_or_a_bribe_for_silver() -> void:
	var catalog := _load_catalog()
	var assignment: AssignmentDef = catalog.assignments.get(&"quartermaster_exchange")
	assert_object(assignment).is_not_null()
	if assignment == null:
		return
	assert_bool(assignment.career_ids.is_empty()).is_true()
	assert_bool(assignment.institution_ids.is_empty()).is_true()
	assert_bool(assignment.allowed_actions.has(&"stamp")).is_true()
	assert_bool(assignment.allowed_actions.has(&"ally")).is_true()
	assert_str(assignment.precondition_expr).is_equal("item_count_silver_shekel >= 2")
	var labels: Dictionary = assignment.metadata.get("action_labels", {})
	assert_bool(str(labels.get("stamp", "")).contains("official clay")).is_true()
	assert_bool(str(labels.get("ally", "")).contains("bribe")).is_true()
	var stamp: Dictionary = assignment.action_outcomes.get("stamp", {})
	var stamp_official: Dictionary = stamp.get("official", {})
	var stamp_payment: Dictionary = stamp_official.get("consume_item", {})
	var stamp_reward: Dictionary = stamp_official.get("grant_item", {})
	assert_str(str(stamp_payment.get("id", ""))).is_equal("silver_shekel")
	assert_int(ActionValue.to_int(stamp_payment.get("amount", 0))).is_equal(1)
	assert_str(str(stamp_reward.get("id", ""))).is_equal("clay_tablet_blank")
	assert_int(ActionValue.to_int(stamp_reward.get("amount", 0))).is_equal(2)
	var ally: Dictionary = assignment.action_outcomes.get("ally", {})
	var ally_official: Dictionary = ally.get("official", {})
	var ally_payment: Dictionary = ally_official.get("consume_item", {})
	var ally_reward: Dictionary = ally_official.get("grant_item", {})
	assert_int(ActionValue.to_int(ally_payment.get("amount", 0))).is_equal(2)
	assert_str(str(ally_reward.get("id", ""))).is_equal("counterfeit_bronze_seal")


func test_storehouse_desk_bazaar_toggle_purchase_and_teardown_has_no_orphans() -> void:
	var catalog := _load_catalog()
	var database := CampaignDB.new()
	assert_bool(database.open_database(":memory:")).is_true()
	var context: Dictionary = _create_desk_context(catalog, database)
	var scene := load("res://src/ui/desk/storehouse_desk.tscn") as PackedScene
	assert_object(scene).is_not_null()
	var desk := scene.instantiate() as StorehouseDeskPresenter
	add_child(desk)
	await get_tree().process_frame
	assert_bool(desk.configure(context)).is_true()
	var bazaar_panel: BazaarPanel = desk.get_node("Scroll/Margin/Page/BazaarPanel") as BazaarPanel
	assert_bool(bazaar_panel.visible).is_false()
	var toggle: Button = desk.get_node("Scroll/Margin/Page/Header/BazaarToggle") as Button
	toggle.pressed.emit()
	assert_bool(bazaar_panel.visible).is_true()
	var purchase_button: Button = desk.get_bazaar_purchase_button(&"clay_tablet_blank")
	assert_object(purchase_button).is_not_null()
	assert_bool(purchase_button.disabled).is_false()
	purchase_button.pressed.emit()
	var inventory: InventoryService = desk._resolver.get_inventory_service()
	(
		assert_int(
			inventory.item_count("bazaar-desk-integration", "career-bazaar-desk", &"silver_shekel")
		)
		. is_equal(2)
	)
	(
		assert_int(
			inventory.item_count(
				"bazaar-desk-integration", "career-bazaar-desk", &"clay_tablet_blank"
			)
		)
		. is_equal(1)
	)
	desk.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	assert_bool(database.close_database()).is_true()
	assert_int(Node.get_orphan_node_ids().size()).is_equal(0)
