extends GdUnitTestSuite


func _create_app_root() -> SoeAppRoot:
	var packed_scene: PackedScene = load("res://src/ui/app_root.tscn")
	assert_object(packed_scene).is_not_null()
	var app: SoeAppRoot = packed_scene.instantiate() as SoeAppRoot
	assert_object(app).is_not_null()
	app.campaign_database_path = ":memory:"
	add_child(app)
	return app


func _find_dialogue_balloon() -> SoeDialogueBalloon:
	var balloon_node: Node = get_tree().root.find_child("SoeDialogueBalloon", true, false)
	return balloon_node as SoeDialogueBalloon


func _advance_intro_to_character_creation(app: SoeAppRoot) -> SoeDialogueBalloon:
	var begin_button: Button = app.get_node("TitleScreen/TitleLayout/BeginButton") as Button
	begin_button.pressed.emit()
	await get_tree().process_frame
	await get_tree().process_frame
	var balloon: SoeDialogueBalloon = _find_dialogue_balloon()
	assert_object(balloon).is_not_null()
	var intro_state: AtomicState = app.get_node("StateChart/AppFlow/Intro") as AtomicState
	var continue_button: Button = balloon.get_node("Panel/Margin/Content/Continue") as Button
	var advance_count: int = 0
	while is_instance_valid(balloon) and intro_state.active and advance_count < 16:
		if continue_button.visible:
			continue_button.pressed.emit()
			advance_count += 1
		await get_tree().process_frame
		await get_tree().process_frame
	return balloon


func test_uruk_intro_dialogue_compiles_and_contains_the_opening_beats() -> void:
	var loaded_resource: Resource = load("res://content/era_1_uruk/intro_uruk.dialogue")
	assert_bool(loaded_resource is DialogueResource).is_true()
	var dialogue: DialogueResource = loaded_resource
	assert_int(dialogue.lines.size()).is_greater(0)
	var first_line: DialogueLine = await dialogue.get_next_dialogue_line("start")
	assert_object(first_line).is_not_null()
	assert_bool(first_line.text.contains("Before writing became memory")).is_true()
	var cuneiform_line: DialogueLine = await dialogue.get_next_dialogue_line(first_line.next_id)
	assert_object(cuneiform_line).is_not_null()
	assert_bool(cuneiform_line.text.contains("𒁾")).is_true()


func test_begin_button_runs_intro_balloon_and_enters_character_creation_automatically() -> void:
	var app: SoeAppRoot = _create_app_root()
	await get_tree().process_frame
	await get_tree().process_frame
	var title_state: AtomicState = app.get_node("StateChart/AppFlow/Title") as AtomicState
	var intro_state: AtomicState = app.get_node("StateChart/AppFlow/Intro") as AtomicState
	var creation_state: AtomicState = (
		app.get_node("StateChart/AppFlow/CharacterCreation") as AtomicState
	)
	assert_bool(title_state.active).is_true()
	var begin_button: Button = app.get_node("TitleScreen/TitleLayout/BeginButton") as Button
	begin_button.pressed.emit()
	await get_tree().process_frame
	await get_tree().process_frame
	assert_bool(intro_state.active).is_true()
	var balloon: SoeDialogueBalloon = _find_dialogue_balloon()
	assert_object(balloon).is_not_null()
	var panel: PanelContainer = balloon.get_node("Panel") as PanelContainer
	assert_bool(panel.theme == app.theme).is_true()
	var dialogue_label: RichTextLabel = (
		balloon.get_node("Panel/Margin/Content/Dialogue") as RichTextLabel
	)
	var balloon_font: FontFile = panel.theme.default_font as FontFile
	assert_object(balloon_font).is_not_null()
	assert_int(balloon_font.fallbacks.size()).is_equal(1)
	assert_str(balloon_font.fallbacks[0].resource_path).is_equal(
		"res://assets/fonts/NotoSansCuneiform-Regular.ttf"
	)
	assert_bool(dialogue_label.text.contains("Before writing became memory")).is_true()
	var continue_button: Button = balloon.get_node("Panel/Margin/Content/Continue") as Button
	var advance_count: int = 0
	while is_instance_valid(balloon) and intro_state.active and advance_count < 16:
		if continue_button.visible:
			continue_button.pressed.emit()
			advance_count += 1
		await get_tree().process_frame
		await get_tree().process_frame
	assert_bool(creation_state.active).is_true()
	assert_bool(_find_dialogue_balloon() == null).is_true()
	app.queue_free()
	await get_tree().process_frame
	assert_int(int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))).is_equal(0)


func test_character_creation_persists_a_campaign_and_keeps_live_context() -> void:
	var app: SoeAppRoot = _create_app_root()
	await get_tree().process_frame
	await get_tree().process_frame
	await _advance_intro_to_character_creation(app)
	var presenter: CharGenPresenter = app.get_node("CharGenPresenter") as CharGenPresenter
	var actor_name: LineEdit = presenter.get_node("Panel/Margin/Layout/ActorName") as LineEdit
	actor_name.text = "Ninsun"
	var confirm_button: Button = presenter.get_node("Panel/Margin/Layout/Actions/Confirm") as Button
	confirm_button.pressed.emit()
	var campaign_id: String = str(app.active_campaign_context.get("campaign_id", ""))
	assert_bool(not campaign_id.is_empty()).is_true()
	var database: CampaignDB = app.active_campaign_context["database"]
	var campaign_rows: Array[Dictionary] = database.query(
		"SELECT id FROM campaigns WHERE id = ?;", [campaign_id]
	)
	var actor_rows: Array[Dictionary] = database.query(
		"SELECT id FROM actors WHERE campaign_id = ?;", [campaign_id]
	)
	var career_rows: Array[Dictionary] = database.query(
		"SELECT id FROM careers WHERE campaign_id = ?;", [campaign_id]
	)
	var institution_rows: Array[Dictionary] = database.query(
		"SELECT id FROM institutions WHERE campaign_id = ?;", [campaign_id]
	)
	assert_int(campaign_rows.size()).is_equal(1)
	assert_int(actor_rows.size()).is_equal(51)
	assert_int(career_rows.size()).is_equal(1)
	assert_int(institution_rows.size()).is_equal(1)
	var authored_npc_rows: Array[Dictionary] = database.query(
		"SELECT id FROM actors WHERE campaign_id = ? AND id LIKE ?;",
		[campaign_id, campaign_id + "::%"]
	)
	assert_int(authored_npc_rows.size()).is_equal(50)
	assert_bool(app.active_campaign_context.has("rng")).is_true()
	assert_bool(app.active_campaign_context.has("clock")).is_true()
	assert_bool(app.active_campaign_context.has("catalog")).is_true()
	assert_bool(app.active_campaign_context.has("campaign_setup")).is_true()
	var active_state: AtomicState = app.get_node("StateChart/AppFlow/ActiveCampaign") as AtomicState
	assert_bool(active_state.active).is_true()
	app.queue_free()
	await get_tree().process_frame


func test_body_font_uses_cuneiform_as_its_fallback() -> void:
	var app: SoeAppRoot = _create_app_root()
	await get_tree().process_frame
	var body_font: FontFile = app.theme.default_font as FontFile
	assert_object(body_font).is_not_null()
	assert_int(body_font.fallbacks.size()).is_equal(1)
	assert_str(body_font.fallbacks[0].resource_path).is_equal(
		"res://assets/fonts/NotoSansCuneiform-Regular.ttf"
	)
	var cuneiform_font: FontFile = (
		load("res://assets/fonts/NotoSansCuneiform-Regular.ttf") as FontFile
	)
	assert_object(cuneiform_font).is_not_null()
	assert_bool(cuneiform_font.multichannel_signed_distance_field).is_true()
	app.queue_free()
	await get_tree().process_frame
