class_name SoeAppRoot
extends Control

@export var campaign_database_path: String = ""

var active_campaign_context: Dictionary = {}
var _catalog: ContentCatalog
var _database: CampaignDB
var _campaign_setup: CampaignSetup
var _save_manager: SaveManager
var _rng: SimRng
var _clock: SimClock
var _era: EraDef
var _pause_menu: PopupWindowPanel
var _dossier: Control
var _dossier_name_input: LineEdit
var _selected_save_id: String = ""
var _options_window: PopupWindowPanel

@onready var _state_chart: StateChart = %StateChart
@onready var _title_screen: Control = %TitleScreen
@onready var _begin_button: Button = %BeginButton
@onready var _title_layout: VBoxContainer = %TitleLayout
@onready var _char_gen: CharGenPresenter = %CharGenPresenter
@onready var _desk: StorehouseDeskPresenter = %StorehouseDesk
@onready var _title_state: AtomicState = %Title
@onready var _intro_state: AtomicState = %Intro
@onready var _character_creation_state: AtomicState = %CharacterCreation
@onready var _active_campaign_state: AtomicState = %ActiveCampaign


func _ready() -> void:
	_apply_font_fallbacks()
	AppSettings.set_from_config_and_window(get_window())
	_title_state.state_entered.connect(_show_title)
	_intro_state.state_entered.connect(_show_intro)
	_character_creation_state.state_entered.connect(_show_character_creation)
	_active_campaign_state.state_entered.connect(_show_active_campaign)
	_begin_button.text = "New Career"
	_begin_button.pressed.connect(_on_begin_pressed)
	_char_gen.campaign_created.connect(_on_campaign_created)
	_char_gen.cancel_requested.connect(_on_cancel_character_creation)
	_build_title_menu()
	if not _initialize_services():
		_begin_button.disabled = true
		push_error("The campaign services could not be initialized.")


func _exit_tree() -> void:
	if _save_manager != null:
		_save_manager.close_database()


func _input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and not event.is_echo():
		if _dossier != null and _dossier.visible:
			return
		if _pause_menu != null and _pause_menu.visible:
			_resume_game()
		elif _desk.visible:
			_open_pause_menu()
		get_viewport().set_input_as_handled()


func _initialize_services() -> bool:
	_catalog = ContentCatalog.new()
	if not _catalog.load_from_group_path("res://content/content_group.tres"):
		push_error("Unable to load the authored content group.")
		return false
	_era = _get_first_era()
	if _era == null:
		push_error("The content catalog does not contain an era.")
		return false
	_save_manager = SaveManager.new()
	_rng = SimRng.new()
	_clock = SimClock.new()
	if campaign_database_path == ":memory:":
		_database = _save_manager.prepare_new_campaign(":memory:")
		_campaign_setup = CampaignSetup.new()
		if _database == null or not _campaign_setup.configure(_database, _catalog):
			return false
	_refresh_title_save_controls()
	return true


func _get_first_era() -> EraDef:
	var eras: Array[EraDef] = []
	for era_id: StringName in _catalog.eras:
		eras.append(_catalog.eras[era_id])
	eras.sort_custom(
		func(left: EraDef, right: EraDef) -> bool: return left.order_index < right.order_index
	)
	return eras[0] if not eras.is_empty() else null


func _apply_font_fallbacks() -> void:
	var body_value: Resource = load("res://assets/fonts/AtkinsonHyperlegible-Regular.ttf")
	var cuneiform_value: Resource = load("res://assets/fonts/NotoSansCuneiform-Regular.ttf")
	if not body_value is FontFile or not cuneiform_value is FontFile:
		push_error("The readable body font or Cuneiform fallback font is unavailable.")
		return
	var body_font: FontFile = body_value
	body_font.fallbacks = [cuneiform_value]
	var app_theme: Theme = Theme.new()
	app_theme.default_font = body_font
	theme = app_theme


func _build_title_menu() -> void:
	var continue_button: Button = _make_button("Continue", _on_continue_pressed)
	_title_layout.add_child(continue_button)
	var load_button: Button = _make_button("Load Career", _on_load_career_pressed)
	_title_layout.add_child(load_button)
	var delete_button: Button = _make_button("Delete Save", _on_delete_save_pressed)
	_title_layout.add_child(delete_button)
	var options_button: Button = _make_button("Options", _on_options_pressed)
	_title_layout.add_child(options_button)
	var credits_button: Button = _make_button("Credits", _on_credits_pressed)
	_title_layout.add_child(credits_button)
	var quit_button: Button = _make_button("Quit", func() -> void: get_tree().quit())
	_title_layout.add_child(quit_button)
	var save_list: VBoxContainer = VBoxContainer.new()
	save_list.name = "SaveList"
	save_list.visible = false
	save_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	save_list.custom_minimum_size = Vector2(0, 120)
	_title_layout.add_child(save_list)


func _make_button(label: String, callback: Callable) -> Button:
	var button: Button = Button.new()
	button.text = label
	button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	button.pressed.connect(callback)
	return button


func _save_list_node() -> VBoxContainer:
	return _title_layout.get_node("SaveList") as VBoxContainer


func _show_title() -> void:
	_title_screen.show()
	_char_gen.hide()
	_desk.hide()
	if _pause_menu != null:
		_pause_menu.close()
	if _dossier != null:
		_dossier.hide()
	if _save_manager != null:
		if _save_manager.get_active_path() == ":memory:":
			_database = _save_manager.get_active_database()
		else:
			_save_manager.close_database()
			_database = null
	active_campaign_context.clear()
	get_tree().paused = false
	_refresh_title_save_controls()


func _show_intro() -> void:
	_title_screen.hide()
	_char_gen.hide()
	_desk.hide()
	var dialogue_path: String = str(_era.metadata.get("intro_dialogue_path", ""))
	if dialogue_path.is_empty():
		push_error("The selected EraDef does not declare an intro dialogue path.")
		return
	var dialogue_resource: DialogueResource = load(dialogue_path) as DialogueResource
	if dialogue_resource == null:
		push_error("The EraDef intro dialogue could not be loaded: %s" % dialogue_path)
		return
	var balloon_node: Node = DialogueManager.show_dialogue_balloon_scene(
		"res://src/ui/dialogue/soe_dialogue_balloon.tscn", dialogue_resource, "start", [self]
	)
	if not balloon_node is SoeDialogueBalloon:
		push_error("Dialogue Manager did not create the custom SoE balloon.")
		return
	var balloon: SoeDialogueBalloon = balloon_node
	balloon.apply_theme(theme)
	balloon.finished.connect(_on_intro_finished)


func _show_character_creation() -> void:
	_title_screen.hide()
	_desk.hide()
	_char_gen.show()


func _show_active_campaign() -> void:
	_title_screen.hide()
	_char_gen.hide()
	_desk.show()
	if not _desk.pause_requested.is_connected(_open_pause_menu):
		_desk.pause_requested.connect(_open_pause_menu)
	if not _desk.career_end_requested.is_connected(_show_career_dossier):
		_desk.career_end_requested.connect(_show_career_dossier)
	if not _desk.configure(active_campaign_context):
		push_error("The active campaign could not be loaded into the storehouse desk.")


func _on_begin_pressed() -> void:
	if _save_manager == null:
		return
	_database = _save_manager.prepare_new_campaign(campaign_database_path)
	if _database == null:
		push_error("Could not prepare a new campaign save.")
		return
	_campaign_setup = CampaignSetup.new()
	if not _campaign_setup.configure(_database, _catalog):
		push_error("Campaign setup could not bind to the new save.")
		return
	if not _char_gen.configure(_catalog, _era.id, _campaign_setup, _rng, _clock):
		push_error("Character creation could not read the EraDef metadata.")
		return
	_state_chart.send_event(&"begin_intro")


func _on_intro_finished() -> void:
	_state_chart.send_event(&"intro_complete")


func _on_campaign_created(options: Dictionary) -> void:
	if not _save_manager.finalize_new_campaign(str(options.get("campaign_id", ""))):
		push_error("The new career was created but its save could not be finalized.")
		return
	_database = _save_manager.get_active_database()
	_campaign_setup = CampaignSetup.new()
	if _database == null or not _campaign_setup.configure(_database, _catalog):
		push_error("Campaign services could not reconnect to the finalized save.")
		return
	active_campaign_context = options.duplicate(true)
	active_campaign_context["database"] = _database
	active_campaign_context["catalog"] = _catalog
	active_campaign_context["campaign_setup"] = _campaign_setup
	active_campaign_context["rng"] = _rng
	active_campaign_context["clock"] = _clock
	active_campaign_context["era_def"] = _era
	var career_id: StringName = StringName(str(options.get("career_def_id", "")))
	var institution_id: StringName = StringName(str(options.get("institution_def_id", "")))
	var career: CareerDef = _catalog.careers.get(career_id)
	var institution: InstitutionDef = _catalog.institutions.get(institution_id)
	active_campaign_context["career_def"] = career
	active_campaign_context["institution_def"] = institution
	active_campaign_context["career_name"] = career.display_name if career != null else ""
	_state_chart.send_event(&"campaign_created")


func _on_cancel_character_creation() -> void:
	_state_chart.send_event(&"return_to_title")


func _on_continue_pressed() -> void:
	var continued: Dictionary = _save_manager.continue_campaign()
	if continued.is_empty():
		return
	var database_value: Variant = continued.get("database")
	if not database_value is CampaignDB:
		return
	_database = database_value
	_open_database_campaign(_database, continued)


func _on_load_career_pressed() -> void:
	var save_list: VBoxContainer = _save_list_node()
	for child: Node in save_list.get_children():
		child.queue_free()
	save_list.show()
	var saves: Array[Dictionary] = _save_manager.list_saves()
	if saves.is_empty():
		var empty_label: Label = Label.new()
		empty_label.text = "No career saves found."
		save_list.add_child(empty_label)
		return
	for save: Dictionary in saves:
		var campaign_id: String = str(save.get("campaign_id", ""))
		var row: HBoxContainer = HBoxContainer.new()
		var load_button: Button = Button.new()
		load_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		load_button.text = (
			"%s · %s · %s · Rank %s · Tick %s · %s"
			% [
				str(save.get("scribe_name", "Scribe")),
				str(save.get("era_id", "")),
				str(save.get("career_path", "")),
				str(save.get("rank_value", 0)),
				str(save.get("period_tick", 0)),
				str(save.get("status", "active")),
			]
		)
		load_button.pressed.connect(_load_campaign.bind(campaign_id))
		row.add_child(load_button)
		var delete_button: Button = Button.new()
		delete_button.text = "Delete"
		delete_button.pressed.connect(_confirm_delete_save.bind(campaign_id))
		row.add_child(delete_button)
		save_list.add_child(row)


func _on_delete_save_pressed() -> void:
	if _selected_save_id.is_empty():
		_on_load_career_pressed()
		return
	_confirm_delete_save(_selected_save_id)


func _confirm_delete_save(campaign_id: String) -> void:
	var confirmation_scene: PackedScene = load(
		"res://addons/maaacks_menus_template/base/nodes/windows/confirmation_popup_window_panel.tscn"
	)
	var dialog: ConfirmationPopupWindowPanel = (
		confirmation_scene.instantiate() as ConfirmationPopupWindowPanel
	)
	dialog.title = "Delete Career Save"
	dialog.text = "Permanently delete this campaign save?"
	dialog.confirm_button_text = "Delete"
	dialog.close_button_text = "Cancel"
	dialog.confirmed.connect(_delete_save_confirmed.bind(campaign_id, dialog))
	dialog.hidden.connect(dialog.queue_free)
	add_child(dialog)
	dialog.open()


func _delete_save_confirmed(campaign_id: String, dialog: ConfirmationPopupWindowPanel) -> void:
	_save_manager.delete_save(campaign_id)
	dialog.queue_free()
	_on_load_career_pressed()


func _load_campaign(campaign_id: String) -> void:
	var database: CampaignDB = _save_manager.load_campaign(campaign_id)
	if database == null:
		return
	_database = database
	_open_database_campaign(database, database.get_save_metadata())


func _open_database_campaign(database: CampaignDB, metadata: Dictionary) -> void:
	if database == null:
		return
	var campaign_id: String = str(metadata.get("campaign_id", ""))
	var active: Dictionary = database.get_active_career(campaign_id)
	var actor_id: String = str(active.get("actor_id", metadata.get("actor_id", "")))
	var career_id: String = str(active.get("career_id", metadata.get("career_id", "")))
	var career_rows: Array[Dictionary] = database.query(
		"SELECT career_path FROM careers WHERE campaign_id = ? AND id = ?;",
		[campaign_id, career_id]
	)
	if career_rows.is_empty():
		return
	var career_def_id: StringName = StringName(str(career_rows[0].get("career_path", "")))
	var career: CareerDef = _catalog.careers.get(career_def_id)
	var era: EraDef = _catalog.eras.get(StringName(str(metadata.get("era_id", ""))))
	var institution_rows: Array[Dictionary] = (
		database
		. query(
			"""SELECT id, institution_payload_json FROM institutions
			WHERE campaign_id = ? ORDER BY rowid LIMIT 1;""",
			[campaign_id]
		)
	)
	if career == null or era == null or institution_rows.is_empty():
		return
	var institution_row: Dictionary = institution_rows[0]
	var institution_payload_value: Variant = JSON.parse_string(
		str(institution_row.get("institution_payload_json", "{}"))
	)
	var institution_payload: Dictionary = (
		institution_payload_value if institution_payload_value is Dictionary else {}
	)
	var institution_def_id: StringName = StringName(
		str(institution_payload.get("institution_def_id", ""))
	)
	var institution: InstitutionDef = _catalog.institutions.get(institution_def_id)
	if institution == null:
		return
	_rng = SimRng.new()
	_clock = SimClock.new()
	if not database.restore_simulation_state(campaign_id, _rng, _clock):
		return
	_campaign_setup = CampaignSetup.new()
	if not _campaign_setup.configure(database, _catalog):
		return
	if not _campaign_setup.ensure_era_actors(campaign_id, era.id):
		push_error("The authored actors and lineage for this campaign could not be upgraded.")
	else:
		active_campaign_context = {
			"campaign_id": campaign_id,
			"actor_id": actor_id,
			"career_id": career_id,
			"career_def_id": str(career_def_id),
			"career_path": str(career_def_id),
			"institution_id": str(institution_row.get("id", "")),
			"institution_def_id": str(institution_def_id),
			"database": database,
			"catalog": _catalog,
			"campaign_setup": _campaign_setup,
			"rng": _rng,
			"clock": _clock,
			"era_def": era,
			"career_def": career,
			"institution_def": institution,
			"career_name": career.display_name,
		}
		_state_chart.send_event(&"load_campaign")


func _open_pause_menu() -> void:
	if _pause_menu == null:
		var pause_scene: PackedScene = load(
			"res://addons/maaacks_menus_template/examples/scenes/windows/pause_menu.tscn"
		)
		_pause_menu = pause_scene.instantiate() as PopupWindowPanel
		if _pause_menu == null:
			return
		_pause_menu.process_mode = Node.PROCESS_MODE_ALWAYS
		var restart_button: Button = (
			_pause_menu.get_node_or_null(
				"ContentContainer/BoxContainer/MenuButtonsMargin/MenuButtons/RestartButton"
			)
			as Button
		)
		if restart_button != null:
			restart_button.hide()
		var main_menu_button: Button = _pause_menu.get_node("%MainMenuButton") as Button
		if main_menu_button != null:
			main_menu_button.text = "Save & Return to Title"
		var confirmation: ConfirmationPopupWindowPanel = (
			_pause_menu.get_node("%MainMenuConfirmation") as ConfirmationPopupWindowPanel
		)
		confirmation.text = "Save and return to the title screen?"
		var internal_confirm_callable: Callable = Callable(
			_pause_menu, "_on_main_menu_confirmation_confirmed"
		)
		if confirmation.confirmed.is_connected(internal_confirm_callable):
			confirmation.confirmed.disconnect(internal_confirm_callable)
		confirmation.confirmed.connect(_save_return_to_title)
		var exit_button: Button = (
			_pause_menu.get_node_or_null(
				"ContentContainer/BoxContainer/MenuButtonsMargin/MenuButtons/ExitButton"
			)
			as Button
		)
		if exit_button != null:
			exit_button.text = "Quit"
		add_child(_pause_menu)
		if confirmation.confirmed.is_connected(internal_confirm_callable):
			confirmation.confirmed.disconnect(internal_confirm_callable)
	_pause_menu.open()


func _resume_game() -> void:
	if _pause_menu != null:
		_pause_menu.close()
	get_tree().paused = false


func _save_return_to_title() -> void:
	if _database != null and _database.is_open():
		_database.save_simulation_state(
			str(active_campaign_context.get("campaign_id", "")), _rng, _clock
		)
	_save_manager.close_database()
	_state_chart.send_event(&"return_to_title")


func _on_options_pressed() -> void:
	var options_scene: PackedScene = load(
		"res://addons/maaacks_menus_template/examples/scenes/windows/main_menu_options_window.tscn"
	)
	_options_window = options_scene.instantiate() as PopupWindowPanel
	if _options_window != null:
		add_child(_options_window)
		_options_window.open()


func _on_credits_pressed() -> void:
	var credits_scene: PackedScene = load(
		"res://addons/maaacks_menus_template/examples/scenes/credits/scrollable_credits.tscn"
	)
	var credits: Control = credits_scene.instantiate() as Control
	if credits != null:
		add_child(credits)
		credits.show()


func _show_career_dossier(dossier: Dictionary) -> void:
	if _dossier != null:
		_dossier.queue_free()
	_dossier = Control.new()
	_dossier.name = "CareerEndDossier"
	_dossier.process_mode = Node.PROCESS_MODE_ALWAYS
	_dossier.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_dossier)
	var backdrop: ColorRect = ColorRect.new()
	backdrop.color = Color(0.04, 0.04, 0.05, 0.94)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_dossier.add_child(backdrop)
	var panel: PanelContainer = PanelContainer.new()
	panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	panel.custom_minimum_size = Vector2(760, 560)
	panel.position = Vector2(-380, -280)
	_dossier.add_child(panel)
	get_tree().paused = true
	var layout: VBoxContainer = VBoxContainer.new()
	layout.add_theme_constant_override("separation", 12)
	panel.add_child(layout)
	var title: Label = Label.new()
	title.text = "CAREER END · SUCCESSION DOSSIER"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	layout.add_child(title)
	var status: Label = Label.new()
	status.text = "Status: %s" % str(dossier.get("status", "ended")).capitalize()
	layout.add_child(status)
	var identity: Label = Label.new()
	identity.text = (
		"%s · Generation %s · %s · Final Rank %s"
		% [
			str(dossier.get("scribe_name", "Scribe")),
			_generation_roman(ActionValue.to_int(dossier.get("generation_index", 1))),
			str(dossier.get("career_path", "Career")),
			str(dossier.get("final_rank", 0)),
		]
	)
	layout.add_child(identity)
	var legacy: RichTextLabel = RichTextLabel.new()
	legacy.fit_content = false
	legacy.size_flags_vertical = Control.SIZE_EXPAND_FILL
	legacy.text = str(dossier.get("legacy", "No work records were preserved."))
	layout.add_child(legacy)
	var transition_note: Label = Label.new()
	transition_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	transition_note.text = (
		"New career: Rank 0, 0 Career XP, and a fresh skill tree. "
		+ "Campaign world, institutions, work records, epics, campaign period, "
		+ "lineage, and carried heirlooms persist."
	)
	layout.add_child(transition_note)
	var successor_id: String = str(dossier.get("successor_actor_id", ""))
	var successor_career_id: String = str(dossier.get("successor_career_id", ""))
	var parent_actor_id: String = str(dossier.get("parent_actor_id", ""))
	var name_label: Label = Label.new()
	name_label.text = "Name the incoming scribe (or accept the suggested name):"
	layout.add_child(name_label)
	_dossier_name_input = LineEdit.new()
	_dossier_name_input.name = "DescendantNameInput"
	var suggested_name: String = str(dossier.get("successor_name", ""))
	if suggested_name.is_empty():
		suggested_name = "Heir of %s" % str(dossier.get("scribe_name", "the previous scribe"))
	_dossier_name_input.text = suggested_name
	_dossier_name_input.placeholder_text = "Incoming scribe's name"
	layout.add_child(_dossier_name_input)
	if str(dossier.get("status", "")).to_lower() in ["ended", "exiled", "executed", "retired"]:
		var continue_button: Button = _make_button(
			"Continue as Descendant",
			_continue_as_descendant.bind(successor_id, successor_career_id, parent_actor_id)
		)
		layout.add_child(continue_button)
	layout.add_child(_make_button("Return to Title", _save_return_to_title))


func _generation_roman(generation: int) -> String:
	var numerals: Array[String] = ["I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX", "X"]
	if generation >= 1 and generation <= numerals.size():
		return numerals[generation - 1]
	return str(generation)


# gdlint: disable=max-returns
func _continue_as_descendant(actor_id: String, career_id: String, parent_actor_id: String) -> void:
	var campaign_id: String = str(active_campaign_context.get("campaign_id", ""))
	var requested_name: String = (
		_dossier_name_input.text.strip_edges() if is_instance_valid(_dossier_name_input) else ""
	)
	if actor_id.is_empty() or career_id.is_empty():
		var resolver: ActionResolver = ActionResolver.new()
		if not resolver.configure(_database, _catalog, _rng, _clock):
			return
		var successor: Dictionary = resolver.spawn_successor(
			campaign_id,
			parent_actor_id,
			requested_name,
			str(active_campaign_context.get("career_path", ""))
		)
		if successor.is_empty():
			return
		actor_id = str(successor.get("actor_id", ""))
		career_id = str(successor.get("career_id", ""))
	else:
		if not requested_name.is_empty():
			if not _database.execute(
				"UPDATE actors SET display_name = ? WHERE campaign_id = ? AND id = ?;",
				[requested_name, campaign_id, actor_id]
			):
				return
	if not _database.set_active_career(campaign_id, actor_id, career_id):
		return
	active_campaign_context["actor_id"] = actor_id
	active_campaign_context["career_id"] = career_id
	var career_rows: Array[Dictionary] = _database.query(
		"SELECT career_path FROM careers WHERE campaign_id = ? AND id = ?;",
		[campaign_id, career_id]
	)
	if career_rows.is_empty():
		return
	var career_path: StringName = StringName(str(career_rows[0].get("career_path", "")))
	var career: CareerDef = _catalog.careers.get(career_path)
	if career == null:
		return
	active_campaign_context["career_def"] = career
	active_campaign_context["career_path"] = str(career_path)
	active_campaign_context["career_name"] = career.display_name
	if _dossier != null:
		_dossier.hide()
	get_tree().paused = false
	_desk.show()
	if not _desk.configure(active_campaign_context):
		return
	if _dossier != null:
		_dossier.queue_free()
		_dossier = null
	_dossier_name_input = null


# gdlint: enable=max-returns
func _refresh_title_save_controls() -> void:
	var continue_button: Button = null
	for child: Node in _title_layout.get_children():
		var title_button: Button = child as Button
		if title_button != null and title_button.text == "Continue":
			continue_button = title_button
			break
	if continue_button != null:
		continue_button.disabled = _save_manager == null or _save_manager.list_saves().is_empty()
