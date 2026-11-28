extends GdUnitTestSuite

const APP_ROOT_SCENE: PackedScene = preload("res://src/ui/app_root.tscn")


func test_title_menu_has_career_save_options_and_quit_actions() -> void:
	var app_node: Node = APP_ROOT_SCENE.instantiate()
	assert_bool(app_node is SoeAppRoot).is_true()
	add_child(app_node)
	await get_tree().process_frame
	var app: SoeAppRoot = app_node as SoeAppRoot
	assert_object(app.get_node_or_null("%BeginButton")).is_not_null()
	assert_object(app.get_node_or_null("TitleScreen/TitleLayout/SaveList")).is_not_null()
	assert_bool(_find_button(app, "Continue") != null).is_true()
	assert_bool(_find_button(app, "Load Career") != null).is_true()
	assert_bool(_find_button(app, "Delete Save") != null).is_true()
	assert_bool(_find_button(app, "Options") != null).is_true()
	assert_bool(_find_button(app, "Quit") != null).is_true()
	assert_object(app.get_node("%StorehouseDesk/%PauseButton")).is_not_null()
	app.queue_free()
	await get_tree().process_frame


func test_pause_overlay_can_resume_and_save_return_to_title() -> void:
	var app: SoeAppRoot = APP_ROOT_SCENE.instantiate() as SoeAppRoot
	add_child(app)
	await get_tree().process_frame
	app._open_pause_menu()
	await get_tree().process_frame
	assert_object(app._pause_menu).is_not_null()
	var pause_menu: PopupWindowPanel = app._pause_menu
	var main_menu_button: Button = pause_menu.get_node("%MainMenuButton") as Button
	assert_str(main_menu_button.text).is_equal("Save & Return to Title")
	assert_object(pause_menu.get_node_or_null("%OptionsButton")).is_not_null()
	var confirmation: ConfirmationPopupWindowPanel = (
		pause_menu.get_node("%MainMenuConfirmation") as ConfirmationPopupWindowPanel
	)
	(
		assert_bool(confirmation.confirmed.is_connected(Callable(app, "_save_return_to_title")))
		. is_true()
	)
	app._resume_game()
	assert_bool(get_tree().paused).is_false()
	app._save_return_to_title()
	await get_tree().process_frame
	assert_bool(get_tree().paused).is_false()
	app.queue_free()
	await get_tree().process_frame


func test_terminal_dossier_hands_off_to_persisted_descendant() -> void:
	var app: SoeAppRoot = APP_ROOT_SCENE.instantiate() as SoeAppRoot
	app.campaign_database_path = ":memory:"
	add_child(app)
	await get_tree().process_frame
	var career: CareerDef = app._catalog.careers[&"civil"]
	var institution_id: StringName = StringName(
		str(career.metadata.get("starting_institution_id", ""))
	)
	var institution: InstitutionDef = app._catalog.institutions[institution_id]
	var options: Dictionary = {
		"campaign_id": "succession-test-campaign",
		"actor_id": "succession-predecessor",
		"actor_name": "Scribe Predecessor",
		"lineage_id": "succession-test-lineage",
		"lineage_name": "Household of the Predecessor",
		"career_id": "succession-predecessor-career",
		"career_def_id": str(career.id),
		"institution_id": "succession-test-institution",
		"institution_def_id": str(institution.id),
		"era_id": str(app._era.id),
		"origin_id": "city",
		"backstory_answers": {"household_trade": "grain", "first_lesson": "elder"},
		"rng_seed": 7193,
		"created_at": "succession_test",
	}
	assert_bool(app._campaign_setup.initialize_campaign(app._rng, app._clock, options)).is_true()
	app._intro_state.state_entered.disconnect(app._show_intro)
	app._state_chart.send_event(&"begin_intro")
	await get_tree().process_frame
	app._state_chart.send_event(&"intro_complete")
	await get_tree().process_frame
	app._on_campaign_created(options)
	await get_tree().process_frame

	var career_engine: CareerEngine = CareerEngine.new()
	assert_bool(career_engine.configure(app._database, app._catalog)).is_true()
	(
		assert_bool(
			career_engine.set_status(
				"succession-test-campaign", "succession-predecessor-career", "demoted"
			)
		)
		. is_true()
	)
	var world_engine: WorldEngine = WorldEngine.new()
	assert_bool(world_engine.configure(app._database, app._catalog)).is_true()
	(
		assert_bool(
			world_engine.spawn_descendant_career(
				"succession-test-campaign",
				"succession-predecessor",
				{"actor_id": "succession-descendant", "display_name": "Scribe Descendant"}
			)
		)
		. is_true()
	)
	app._desk._check_career_end()
	assert_bool(app._dossier == null).is_true()

	(
		assert_bool(
			career_engine.set_status(
				"succession-test-campaign", "succession-predecessor-career", "ended"
			)
		)
		. is_true()
	)
	app._desk._check_career_end()
	assert_bool(app._dossier != null and app._dossier.visible).is_true()
	var continue_button: Button = _find_button(app._dossier, "Continue as Descendant")
	assert_object(continue_button).is_not_null()
	if continue_button != null:
		continue_button.pressed.emit()
	var active_career: Dictionary = app._database.get_active_career("succession-test-campaign")
	assert_str(str(active_career.get("actor_id", ""))).is_equal("succession-descendant")
	assert_str(str(active_career.get("career_id", ""))).is_equal("succession-descendant_career")
	assert_str(str(app.active_campaign_context.get("actor_id", ""))).is_equal(
		"succession-descendant"
	)
	assert_bool(app._desk.visible).is_true()
	assert_bool(get_tree().paused).is_false()
	app.queue_free()
	await get_tree().process_frame


func _find_button(root: Node, label: String) -> Button:
	for node: Node in root.find_children("*", "Button", true, false):
		var button: Button = node as Button
		if button != null and button.text == label:
			return button
	return null
