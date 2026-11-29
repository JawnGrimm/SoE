class_name StorehouseDeskPresenter
extends Control

signal pause_requested
signal career_end_requested(dossier: Dictionary)

const DOCKET_CARD_SCENE: PackedScene = preload("res://src/ui/desk/docket_card.tscn")
const ASSIGNMENT_DIALOGUE_SCENE: PackedScene = preload(
	"res://src/ui/desk/assignment_dialogue_modal.tscn"
)
const OPEN_FILE_DIALOGUE_BALLOON_SCENE: String = "res://src/ui/dialogue/soe_dialogue_balloon.tscn"
const EPIC_DOSSIER_SCENE: PackedScene = preload("res://src/ui/desk/epic_dossier_panel.tscn")
const DESK_STAGE_PATH: NodePath = ^"Scroll/Margin/Page/StageContainer/SubViewport/DeskStage"
const ASSIGNMENT_HAND_PATH: NodePath = ^"Scroll/Margin/Page/Columns/AssignmentColumn/AssignmentHand"
const CHALLENGE_HAND_PATH: NodePath = ^"Scroll/Margin/Page/Columns/ChallengeColumn/ChallengeHand"
const CHALLENGE_SLOT_PATH: NodePath = ^"Scroll/Margin/Page/Columns/ChallengeColumn/ChallengeSlot"
const ACTIVE_EPIC_HAND_PATH: NodePath = ^"Scroll/Margin/Page/Columns/EpicColumn/ActiveEpicHand"
const STATUS_LABEL_PATH: NodePath = ^"Scroll/Margin/Page/StatusPanel/StatusLabel"
const CAREER_LABEL_PATH: NodePath = ^"Scroll/Margin/Page/Hud/CareerLabel"
const RESOURCE_LABEL_PATH: NodePath = ^"Scroll/Margin/Page/Hud/ResourceLabel"
const WORK_LOG_PATH: NodePath = ^"Scroll/Margin/Page/WorkLog"
const ADVANCE_PERIOD_PATH: NodePath = ^"Scroll/Margin/Page/Header/TurnGroup/AdvancePeriod"
const CHALLENGE_COLUMN_PATH: NodePath = ^"Scroll/Margin/Page/Columns/ChallengeColumn"
const EPIC_COLUMN_PATH: NodePath = ^"Scroll/Margin/Page/Columns/EpicColumn"
const MAP_VIEW_PATH: NodePath = ^"Scroll/Margin/Page/MapView"
const SKILLS_PANEL_PATH: NodePath = ^"Scroll/Margin/Page/SkillsPanel"
const INVENTORY_PANEL_PATH: NodePath = ^"Scroll/Margin/Page/InventoryPanel"
const BAZAAR_PANEL_PATH: NodePath = ^"Scroll/Margin/Page/BazaarPanel"

var _context: Dictionary = {}
var _known_descendant_actor_ids: Dictionary = {}
var _database: CampaignDB
var _catalog: ContentCatalog
var _rng: SimRng
var _clock: SimClock
var _era: EraDef
var _career: CareerDef
var _institution: InstitutionDef
var _resolver: ActionResolver
var _career_engine: CareerEngine
var _epic_dossier_panel: EpicDossierPanel
var _assignment_dialogue_modal: AssignmentDialogueModal
var _challenge_dialogue_modal: AssignmentDialogueModal
var _retire_button: Button
var _lineage_ledger_window: Window
var _open_file_dialogue_balloon: SoeDialogueBalloon
var _open_file_dialogue_state: OpenFileDialogueState
var _selected_open_file_id: String = ""
var _open_file_beat_buttons: Dictionary = {}
var _open_file_final_buttons: Dictionary = {}

var _assignment_cards: Dictionary = {}
var _challenge_cards: Dictionary = {}
var _epic_cards: Dictionary = {}
var _selected_assignment_id: StringName = &""
var _selected_challenge_id: String = ""

@onready var _stage: DeskStageController = get_node(DESK_STAGE_PATH) as DeskStageController
@onready var _assignment_hand: CardHand = get_node(ASSIGNMENT_HAND_PATH) as CardHand
@onready var _open_files_list: VBoxContainer = %OpenFilesList
@onready var _open_files_panel: PanelContainer = %OpenFilesPanel
@onready var _challenge_hand: CardHand = get_node(CHALLENGE_HAND_PATH) as CardHand
@onready var _challenge_column: VBoxContainer = get_node(CHALLENGE_COLUMN_PATH) as VBoxContainer
@onready var _epic_column: VBoxContainer = get_node(EPIC_COLUMN_PATH) as VBoxContainer
@onready var _challenge_slot: DocketCardSlot = get_node(CHALLENGE_SLOT_PATH) as DocketCardSlot
@onready var _challenge_empty_label: Label = (
	get_node(CHALLENGE_SLOT_PATH).get_node("ChallengeEmptyLabel") as Label
)
@onready var _challenge_archive: CardHand = (
	get_node(CHALLENGE_COLUMN_PATH).get_node("ChallengeArchive") as CardHand
)
@onready var _active_epic_hand: CardHand = get_node(ACTIVE_EPIC_HAND_PATH) as CardHand
@onready var _completed_epic_hand: CardHand = (
	get_node(EPIC_COLUMN_PATH).get_node("CompletedEpicHand") as CardHand
)
@onready var _challenge_buttons: VBoxContainer = (
	get_node(CHALLENGE_COLUMN_PATH).get_node("ChallengeOptions") as VBoxContainer
)
@onready var _status_label: Label = get_node(STATUS_LABEL_PATH) as Label
@onready var _career_label: Label = get_node(CAREER_LABEL_PATH) as Label
@onready var _resource_label: Label = get_node(RESOURCE_LABEL_PATH) as Label
@onready var _work_log: RichTextLabel = get_node(WORK_LOG_PATH) as RichTextLabel
@onready var _advance_period_button: Button = get_node(ADVANCE_PERIOD_PATH) as Button
@onready var _pause_button: Button = %PauseButton
@onready var _map_toggle_button: Button = %MapToggle
@onready var _map_view: TravelMapView = get_node(MAP_VIEW_PATH) as TravelMapView
@onready var _skills_panel: SkillsPanel = get_node(SKILLS_PANEL_PATH) as SkillsPanel
@onready var _skills_toggle_button: Button = %SkillsButton
@onready var _inventory_toggle_button: Button = %InventoryToggle
@onready var _inventory_panel: InventoryPanel = get_node(INVENTORY_PANEL_PATH) as InventoryPanel
@onready var _bazaar_toggle_button: Button = %BazaarToggle
@onready var _bazaar_panel: BazaarPanel = get_node(BAZAAR_PANEL_PATH) as BazaarPanel


func _exit_tree() -> void:
	_close_open_file_dialogue()
	_close_assignment_dialogue()
	_close_challenge_dialogue()


func _ready() -> void:
	_apply_open_files_theme()
	_advance_period_button.pressed.connect(_on_advance_period_pressed)
	_pause_button.pressed.connect(func() -> void: pause_requested.emit())
	_map_toggle_button.pressed.connect(_on_map_toggle_pressed)
	_skills_toggle_button.pressed.connect(_on_skills_toggle_pressed)
	_inventory_toggle_button.pressed.connect(_on_inventory_toggle_pressed)
	_bazaar_toggle_button.pressed.connect(_on_bazaar_toggle_pressed)
	_bazaar_panel.purchase_completed.connect(_on_bazaar_purchase_completed)
	_map_view.travel_requested.connect(_on_travel_requested)
	_challenge_slot.card_added.connect(_on_challenge_slot_card_added)
	_challenge_slot.card_removed.connect(_on_challenge_slot_card_removed)
	_challenge_slot.card_added.connect(
		func(_card: Card, _index: int) -> void: _challenge_empty_label.hide()
	)
	_challenge_slot.card_removed.connect(
		func(_card: Card, _index: int) -> void:
			if _challenge_slot.is_empty():
				_challenge_empty_label.show()
	)
	_assignment_hand.shape = GridShape.new(2, 3, 204.0, 145.0)
	_challenge_hand.shape = GridShape.new(2, 2, 204.0, 145.0)
	_challenge_archive.shape = GridShape.new(2, 3, 204.0, 145.0)
	_active_epic_hand.shape = GridShape.new(2, 2, 204.0, 145.0)
	_completed_epic_hand.shape = GridShape.new(2, 3, 204.0, 145.0)
	_assignment_hand.card_move_duration = 0.18
	_challenge_hand.card_move_duration = 0.18
	_challenge_archive.card_move_duration = 0.18
	_active_epic_hand.card_move_duration = 0.18
	_completed_epic_hand.card_move_duration = 0.18
	_challenge_archive.cards_focusable = false
	_active_epic_hand.cards_focusable = true
	_completed_epic_hand.cards_focusable = false
	_challenge_slot.allow_swap = true
	_challenge_slot.card_move_duration = 0.16

	var dossier_node: Node = EPIC_DOSSIER_SCENE.instantiate()
	if dossier_node is EpicDossierPanel:
		_epic_dossier_panel = dossier_node
		add_child(_epic_dossier_panel)
		_epic_dossier_panel.return_requested.connect(_on_epic_dossier_return)

	var header: Control = get_node_or_null("Scroll/Margin/Page/Header/DrawerGroup") as Control
	if header != null:
		var lineage_button: Button = Button.new()
		lineage_button.name = "DynastyLedgerButton"
		lineage_button.text = "Dynasty Ledger"
		lineage_button.pressed.connect(open_lineage_ledger)
		header.add_child(lineage_button)
		_retire_button = Button.new()
		_retire_button.name = "RetireSuccessionButton"
		_retire_button.text = "Retire & Pass the Stylus"
		_retire_button.pressed.connect(_on_retire_pressed)
		get_node("Scroll/Margin/Page/Header/TurnGroup").add_child(_retire_button)


func configure(context: Dictionary) -> bool:
	var database_value: Variant = context.get("database")
	var catalog_value: Variant = context.get("catalog")
	var rng_value: Variant = context.get("rng")
	var clock_value: Variant = context.get("clock")
	var era_value: Variant = context.get("era_def")
	var career_value: Variant = context.get("career_def")
	var institution_value: Variant = context.get("institution_def")
	if (
		not database_value is CampaignDB
		or not catalog_value is ContentCatalog
		or not rng_value is SimRng
		or not clock_value is SimClock
		or not era_value is EraDef
		or not career_value is CareerDef
		or not institution_value is InstitutionDef
	):
		return false
	if (
		str(context.get("campaign_id", "")).is_empty()
		or str(context.get("actor_id", "")).is_empty()
		or str(context.get("career_id", "")).is_empty()
		or str(context.get("institution_id", "")).is_empty()
	):
		return false
	_reset_desk_for_context()
	_database = database_value
	_catalog = catalog_value
	_rng = rng_value
	_clock = clock_value
	_era = era_value
	_career = career_value
	_institution = institution_value
	_context = context.duplicate(false)
	_prime_descendant_actor_ids()
	_resolver = ActionResolver.new()
	_career_engine = CareerEngine.new()
	if (
		not _resolver.configure(_database, _catalog, _rng, _clock)
		or not _career_engine.configure(_database, _catalog)
	):
		return false
	if (
		not _skills_panel.configure(
			_resolver.get_skill_ability_service(),
			_resolver,
			str(_context["campaign_id"]),
			str(_context["career_id"]),
			str(_context["actor_id"]),
			StringName(str(_era.id)),
			str(_context["institution_id"])
		)
		or not _inventory_panel.configure(
			_resolver.get_inventory_service(),
			str(_context["campaign_id"]),
			str(_context["career_id"])
		)
		or not _bazaar_panel.configure(
			_resolver.get_inventory_service(),
			str(_context["campaign_id"]),
			str(_context["career_id"])
		)
	):
		return false
	_inventory_panel.configure_action_resolver(
		_resolver,
		_clock,
		str(_context["actor_id"]),
		StringName(str(_era.id)),
		str(_context["institution_id"])
	)
	if not _inventory_panel.consumable_action_completed.is_connected(
		_on_consumable_action_completed
	):
		_inventory_panel.consumable_action_completed.connect(_on_consumable_action_completed)
	var skill_service: SkillAbilityService = _resolver.get_skill_ability_service()
	if not skill_service.state_changed.is_connected(_refresh_all):
		skill_service.state_changed.connect(_refresh_all)
	var campaign_id: String = str(_context["campaign_id"])
	var actor_id: String = str(_context["actor_id"])
	var current_location_id: String = _database._get_current_location(campaign_id, actor_id)
	var travel_context: Dictionary = _build_travel_context()
	if not _map_view.configure(
		_era, current_location_id, _route_overrides_with_inventory(campaign_id), travel_context
	):
		return false
	_close_assignment_dialogue()
	_close_challenge_dialogue()
	_assignment_cards.clear()
	_challenge_cards.clear()
	_epic_cards.clear()
	_selected_assignment_id = &""
	_selected_challenge_id = ""
	_refresh_all()
	_status_label.text = "The desk is ready. Select or drag a work card onto the review surface."
	_stage.focus_overview()
	_maybe_start_nabu_onboarding()
	return true


func _reset_desk_for_context() -> void:
	_close_open_file_dialogue()
	_close_assignment_dialogue()
	_clear_open_file_rows()
	_close_challenge_dialogue()
	if is_instance_valid(_epic_dossier_panel):
		_epic_dossier_panel.hide()
	if is_instance_valid(_lineage_ledger_window):
		_lineage_ledger_window.queue_free()
		_lineage_ledger_window = null
	for container: Node in [
		_assignment_hand,
		_challenge_hand,
		_challenge_slot,
		_challenge_archive,
		_active_epic_hand,
		_completed_epic_hand,
	]:
		_clear_card_nodes(container)
	_clear_buttons(_challenge_buttons)
	_assignment_cards.clear()
	_challenge_cards.clear()
	_epic_cards.clear()
	_selected_assignment_id = &""
	_selected_challenge_id = ""
	_map_view.hide()
	_challenge_slot.hide()
	_set_child_control_visible(_challenge_column, "ChallengeReviewHeading", false)
	_challenge_archive.hide()
	_set_child_control_visible(_challenge_column, "ChallengeArchiveHeading", false)
	_completed_epic_hand.hide()
	_set_child_control_visible(_epic_column, "CompletedEpicHeading", false)
	_active_epic_hand.hide()
	_set_child_control_visible(_epic_column, "ActiveEpicHeading", false)
	_skills_panel.hide()
	_inventory_panel.hide()
	_bazaar_panel.hide()
	_map_toggle_button.text = "Show Map"
	_skills_toggle_button.text = "Show Skills"
	_inventory_toggle_button.text = "Show Satchel"
	_bazaar_toggle_button.text = "Show Bazaar"


func _set_child_control_visible(container: Node, child_name: String, is_visible: bool) -> void:
	var control: Control = container.get_node_or_null(child_name) as Control
	if control != null:
		control.visible = is_visible


func _clear_card_nodes(container: Node) -> void:
	if container == null:
		return
	for child: Node in container.get_children():
		if not child is Card:
			continue
		container.remove_child(child)
		child.queue_free()


func open_lineage_ledger() -> void:
	if _database == null or not _database.is_open():
		return
	if is_instance_valid(_lineage_ledger_window):
		_lineage_ledger_window.position = Vector2i(24, 24)
		_lineage_ledger_window.popup()
		return
	var campaign_id: String = str(_context.get("campaign_id", ""))
	var actor_id: String = str(_context.get("actor_id", ""))
	var lineage_rows: Array[Dictionary] = _database.query(
		"SELECT lineage_id FROM actors WHERE campaign_id = ? AND id = ?;", [campaign_id, actor_id]
	)
	if lineage_rows.is_empty():
		return
	var lineage_id: String = str(lineage_rows[0].get("lineage_id", ""))
	if lineage_id.is_empty():
		return
	_lineage_ledger_window = Window.new()
	_lineage_ledger_window.name = "DynastyLineageLedger"
	_lineage_ledger_window.title = "Dynasty / Lineage Ledger"
	_lineage_ledger_window.size = Vector2i(680, 480)
	_lineage_ledger_window.close_requested.connect(
		func() -> void:
			_lineage_ledger_window.queue_free()
			_lineage_ledger_window = null
	)
	var layout: VBoxContainer = VBoxContainer.new()
	_lineage_ledger_window.add_child(layout)
	var ledger_text: RichTextLabel = RichTextLabel.new()
	ledger_text.name = "LineageEntries"
	ledger_text.fit_content = false
	ledger_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	ledger_text.scroll_active = true
	layout.add_child(ledger_text)
	var close_button: Button = Button.new()
	close_button.text = "Close"
	close_button.pressed.connect(
		func() -> void:
			_lineage_ledger_window.queue_free()
			_lineage_ledger_window = null
	)
	layout.add_child(close_button)
	var rows: Array[Dictionary] = (
		_database
		. query(
			"""SELECT a.id, a.display_name, a.actor_payload_json, ca.id AS career_id,
		ca.career_path, ca.rank_value, ca.career_state_json,
		(SELECT COUNT(*) FROM work_records wr WHERE wr.campaign_id = a.campaign_id
		AND wr.actor_id = a.id) AS record_count,
		(SELECT COUNT(*) FROM work_records wr WHERE wr.campaign_id = a.campaign_id
		AND wr.actor_id = a.id AND wr.is_forged = 1) AS forgery_count
		FROM actors a LEFT JOIN careers ca
		ON ca.campaign_id = a.campaign_id AND ca.actor_id = a.id
		WHERE a.campaign_id = ? AND a.lineage_id = ?
		ORDER BY a.rowid, ca.rowid;""",
			[campaign_id, lineage_id]
		)
	)
	var lines: PackedStringArray = ["DYNASTY RECORD", ""]
	for row: Dictionary in rows:
		var actor_payload_value: Variant = JSON.parse_string(
			str(row.get("actor_payload_json", "{}"))
		)
		var actor_payload: Dictionary = (
			actor_payload_value if actor_payload_value is Dictionary else {}
		)
		var career_state_value: Variant = JSON.parse_string(str(row.get("career_state_json", "{}")))
		var career_state: Dictionary = (
			career_state_value if career_state_value is Dictionary else {}
		)
		var generation: int = maxi(1, ActionValue.to_int(actor_payload.get("generation_index", 1)))
		(
			lines
			. append(
				(
					"Gen %s · %s · %s · Rank %s · %s records / %s forgeries"
					% [
						_generation_roman(generation),
						str(row.get("display_name", "Unnamed Scribe")),
						str(row.get("career_path", "No career")),
						str(row.get("rank_value", 0)),
						str(row.get("record_count", 0)),
						str(row.get("forgery_count", 0)),
					]
				)
			)
		)
		lines.append("Career status: %s" % str(career_state.get("status", "unknown")).capitalize())
		lines.append("")
	ledger_text.text = "\n".join(lines)
	add_child(_lineage_ledger_window)
	_lineage_ledger_window.position = Vector2i(24, 24)
	_lineage_ledger_window.popup()


func _generation_roman(generation: int) -> String:
	var numerals: Array[String] = ["I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX", "X"]
	if generation >= 1 and generation <= numerals.size():
		return numerals[generation - 1]
	return str(generation)


func _on_retire_pressed() -> void:
	if _resolver == null:
		return
	var campaign_id: String = str(_context.get("campaign_id", ""))
	var career_id: String = str(_context.get("career_id", ""))
	var actor_id: String = str(_context.get("actor_id", ""))
	if not _resolver.retire_succession(campaign_id, career_id, actor_id):
		_status_label.text = "Retirement is not yet eligible or could not be recorded."
		return
	_status_label.text = "The stylus is laid down. Your successor may now continue the family record."
	_refresh_all()
	_check_career_end()


func get_assignment_card(assignment_id: StringName) -> DocketCard:
	var value: Variant = _assignment_cards.get(assignment_id)
	if value is DocketCard:
		return value
	return null


func get_challenge_card(challenge_id: String) -> DocketCard:
	var value: Variant = _challenge_cards.get(challenge_id)
	if value is DocketCard:
		return value
	return null


func get_epic_card(epic_id: String) -> DocketCard:
	var value: Variant = _epic_cards.get(epic_id)
	if value is DocketCard:
		return value
	return null


func get_assignment_action_button(action_id: String) -> Button:
	if not is_instance_valid(_assignment_dialogue_modal):
		return null
	return _assignment_dialogue_modal.get_action_button(action_id)


func get_open_file_beat_button(file_id: String, beat_id: String) -> Button:
	var value: Variant = _open_file_beat_buttons.get("%s::%s" % [file_id, beat_id])
	if value is Button:
		return value
	return null


func get_open_file_final_ruling_button(file_id: String) -> Button:
	var value: Variant = _open_file_final_buttons.get(file_id)
	if value is Button:
		return value
	return null


func get_bazaar_purchase_button(item_id: StringName) -> Button:
	return _bazaar_panel.get_purchase_button(item_id)


func get_challenge_option_button(option_id: String) -> Button:
	if is_instance_valid(_challenge_dialogue_modal):
		return _challenge_dialogue_modal.get_action_button(option_id)
	return _find_button(_challenge_buttons, "ChallengeOption_%s" % option_id)


func _build_travel_context() -> Dictionary:
	return _resolver._context_builder.build_context(
		str(_context["campaign_id"]),
		str(_context["career_id"]),
		_era.id,
		str(_context["actor_id"]),
		str(_context["institution_id"])
	)


func _route_overrides_with_inventory(campaign_id: String) -> Dictionary:
	var overrides: Dictionary = _database._get_route_overrides(campaign_id)
	for route_unlock: Dictionary in _resolver.get_inventory_service().get_route_unlocks(
		campaign_id, str(_context["career_id"])
	):
		var route_from: String = str(route_unlock.get("from_id", ""))
		var route_to: String = str(route_unlock.get("to_id", ""))
		if not route_from.is_empty() and not route_to.is_empty():
			overrides[route_from + "|" + route_to] = false
			if ActionValue.to_bool(route_unlock.get("bidirectional", false)):
				overrides[route_to + "|" + route_from] = false
	var travel_context: Dictionary = _build_travel_context()
	var can_bypass_curfew: bool = (
		ActionValue.to_bool(travel_context.get("has_item_counterfeit_bronze_seal", false))
		or ActionValue.to_bool(travel_context.get("item_equipped_counterfeit_bronze_seal", false))
		or ActionValue.to_bool(travel_context.get("has_item_forged_gate_pass", false))
		or ActionValue.to_int(travel_context.get("skill_negotiation", 0)) >= 3
		or ActionValue.to_int(travel_context.get("skill_logistics", 0)) >= 3
		or ActionValue.to_bool(travel_context.get("watch_backing", false))
		or ActionValue.to_int(travel_context.get("item_count_silver_shekel", 0)) >= 2
	)
	if ActionValue.to_bool(travel_context.get("gate_curfew_active", false)) and can_bypass_curfew:
		overrides["city_garrison|outer_village"] = false
		overrides["outer_village|city_garrison"] = false
		overrides["outer_village|marsh_reed_post"] = false
		overrides["marsh_reed_post|outer_village"] = false
	return overrides


func _on_map_toggle_pressed() -> void:
	_map_view.visible = not _map_view.visible
	_map_toggle_button.text = "Hide Map" if _map_view.visible else "Show Map"


func _on_skills_toggle_pressed() -> void:
	_skills_panel.visible = not _skills_panel.visible
	_skills_toggle_button.text = "Hide Skills" if _skills_panel.visible else "Show Skills"
	if _map_view.visible:
		var campaign_id: String = str(_context["campaign_id"])
		var actor_id: String = str(_context["actor_id"])
		var current_location_id: String = _database._get_current_location(campaign_id, actor_id)
		_map_view.configure(_era, current_location_id, _route_overrides_with_inventory(campaign_id))


func _on_inventory_toggle_pressed() -> void:
	_inventory_panel.visible = not _inventory_panel.visible
	_inventory_toggle_button.text = ("Hide Satchel" if _inventory_panel.visible else "Show Satchel")
	if _inventory_panel.visible:
		_inventory_panel.refresh()


func _on_bazaar_toggle_pressed() -> void:
	_bazaar_panel.visible = not _bazaar_panel.visible
	_bazaar_toggle_button.text = ("Hide Bazaar" if _bazaar_panel.visible else "Show Bazaar")
	if _bazaar_panel.visible:
		_bazaar_panel.refresh()


func _on_consumable_action_completed(accepted: bool, message: String) -> void:
	_status_label.text = message
	if accepted:
		_refresh_hud()


func _on_bazaar_purchase_completed(item_id: StringName) -> void:
	if _inventory_panel.visible:
		_inventory_panel.refresh()
	var item: ItemDef = _resolver.get_inventory_service().get_item_definition(item_id)
	var item_name: String = item.display_name if item != null else str(item_id)
	_status_label.text = "%s purchased from the quartermaster." % item_name


func _on_travel_requested(destination_location_id: String) -> void:
	var campaign_id: String = str(_context["campaign_id"])
	var actor_id: String = str(_context["actor_id"])
	var command: ActionCommand = ActionCommand.new()
	command.command_id = "desk-travel-%s-%d" % [campaign_id, _clock.tick]
	command.actor_id = actor_id
	command.action_type = &"travel"
	command.issued_tick = _clock.tick
	command.payload = {
		"campaign_id": campaign_id,
		"career_id": str(_context["career_id"]),
		"era_id": str(_era.id),
		"institution_id": str(_context["institution_id"]),
		"destination_location_id": destination_location_id,
		"bribe_gate_watch": _map_view.requires_gate_bribe(),
	}
	var result: ResolutionResult = _resolver.resolve_travel(command)
	if not result.accepted:
		_status_label.text = result.message
		return
	var current_location_id: String = _database._get_current_location(campaign_id, actor_id)
	_map_view.set_current_location(
		current_location_id, _route_overrides_with_inventory(campaign_id), _build_travel_context()
	)
	_refresh_all()
	if destination_location_id in ["outer_village", "marsh_reed_post"]:
		_maybe_start_marshland_encounter()
	_maybe_start_pending_nabu_milestone()
	_status_label.text = (
		"Travel completed. Current location: %s." % current_location_id.replace("_", " ")
	)
	_check_career_end()


func _refresh_all() -> void:
	if (
		_map_view != null
		and is_instance_valid(_map_view)
		and _resolver != null
		and not _context.is_empty()
	):
		var campaign_id: String = str(_context["campaign_id"])
		var actor_id: String = str(_context["actor_id"])
		_map_view.set_current_location(
			_database._get_current_location(campaign_id, actor_id),
			_route_overrides_with_inventory(campaign_id),
			_build_travel_context()
		)
	_refresh_assignments()
	_refresh_open_files()
	_refresh_challenges()
	_refresh_epics()
	_refresh_hud()
	_refresh_work_log()
	if _skills_panel != null:
		_skills_panel.refresh_state()
	if _bazaar_panel != null and _bazaar_panel.visible:
		_bazaar_panel.refresh()


func _refresh_assignments() -> void:
	var assignment_ids: Array[StringName] = _resolver.get_assignment_docket(
		str(_context["campaign_id"]),
		str(_context["career_id"]),
		_era.id,
		str(_context["actor_id"]),
		str(_context["institution_id"])
	)
	var active_ids: Dictionary = {}
	for assignment_id: StringName in assignment_ids:
		active_ids[str(assignment_id)] = true
	for existing_id: Variant in _assignment_cards.keys():
		if active_ids.has(str(existing_id)):
			continue
		var stale_card_value: Variant = _assignment_cards[existing_id]
		if stale_card_value is DocketCard:
			var stale_card: DocketCard = stale_card_value
			if is_instance_valid(stale_card):
				stale_card.queue_free()
		_assignment_cards.erase(existing_id)
	for assignment_id: StringName in assignment_ids:
		var definition: AssignmentDef = _catalog.assignments.get(assignment_id)
		if definition == null:
			continue
		var data: DocketCardData = DocketCardData.new()
		data.kind = &"assignment"
		data.definition_id = assignment_id
		data.title = definition.display_name
		data.assignment_size = definition.size
		data.deadline_periods = definition.deadline_periods
		data.subtitle = (
			"%s · %s"
			% [
				(
					str(definition.metadata.get("document_type", "record"))
					. replace("_", " ")
					. capitalize()
				),
				PayProfileHelper.compensation_label(_era, definition),
			]
		)
		data.body = str(definition.metadata.get("theme", "Institutional work"))
		data.footer = (
			"Period %d · %s"
			% [
				_resolver.get_assignment_period(
					str(_context["campaign_id"]), str(_context["career_id"])
				),
				_institution.display_name,
			]
		)
		if definition.size != &"slip" and definition.deadline_periods > 0:
			data.footer += " · Deadline: %d periods" % definition.deadline_periods
		var card: DocketCard = get_assignment_card(assignment_id)
		if card == null:
			card = _create_card(data, "Assignment_%s" % str(assignment_id))
			card.card_clicked.connect(_on_assignment_card_clicked)
			_move_card(card, _assignment_hand, 0.16)
			_assignment_cards[assignment_id] = card
		else:
			card.apply_data(data)
	if assignment_ids.is_empty():
		_status_label.text = "No assignments are available this period. Close the period to draw again."


func _refresh_challenges() -> void:
	var rows: Array[Dictionary] = (
		_database
		. query(
			"""SELECT id, status, created_tick, payload_json, resolution
		FROM challenges WHERE campaign_id = ? AND actor_id = ?
		ORDER BY created_tick, id;""",
			[str(_context["campaign_id"]), str(_context["actor_id"])]
		)
	)
	var seen_ids: Dictionary = {}
	for row: Dictionary in rows:
		var challenge_id: String = str(row.get("id", ""))
		var payload_value: Variant = JSON.parse_string(str(row.get("payload_json", "{}")))
		if not payload_value is Dictionary:
			continue
		var payload: Dictionary = payload_value
		var definition_id: StringName = StringName(str(payload.get("definition_id", "")))
		var definition: ChallengeDef = _catalog.challenges.get(definition_id)
		if definition == null:
			continue
		seen_ids[challenge_id] = true
		var status: String = str(row.get("status", "open"))
		var data: DocketCardData = DocketCardData.new()
		data.kind = &"challenge"
		data.definition_id = definition_id
		data.record_id = challenge_id
		data.title = definition.display_name
		data.subtitle = (
			"Severity %d · %s" % [definition.severity, "Open" if status == "open" else "Resolved"]
		)
		data.body = str(definition.metadata.get("theme", "A matter requiring judgment"))
		data.footer = (
			"Opened · Tick %s" % str(row.get("created_tick", 0))
			if status == "open"
			else "Resolution: %s" % str(row.get("resolution", "completed"))
		)
		var card: DocketCard = get_challenge_card(challenge_id)
		if card == null:
			card = _create_card(data, "Challenge_%s" % challenge_id)
			card.card_clicked.connect(_on_challenge_card_clicked)
			_challenge_cards[challenge_id] = card
		else:
			card.apply_data(data)
		if status == "open":
			card.undraggable = false
			if card.get_parent() != _challenge_hand and card.get_parent() != _challenge_slot:
				_move_card(card, _challenge_hand, 0.18)
		else:
			card.undraggable = true
			if _selected_challenge_id == challenge_id:
				_selected_challenge_id = ""
				_clear_buttons(_challenge_buttons)
			if card.get_parent() != _challenge_archive:
				_move_card(card, _challenge_archive, 0.18)
	for existing_id: Variant in _challenge_cards.keys():
		if seen_ids.has(str(existing_id)):
			continue
		var stale_value: Variant = _challenge_cards[existing_id]
		if _selected_challenge_id == str(existing_id):
			_selected_challenge_id = ""
			_clear_buttons(_challenge_buttons)
		if stale_value is DocketCard:
			var stale_card: DocketCard = stale_value
			if is_instance_valid(stale_card):
				stale_card.queue_free()
		_challenge_cards.erase(existing_id)

	var open_hand_count: int = 0
	var resolved_count: int = 0
	for card_value: Variant in _challenge_cards.values():
		if not card_value is DocketCard:
			continue
		var card_data_value: Variant = card_value.card_data
		if not card_data_value is DocketCardData:
			continue
		var card_data: DocketCardData = card_data_value
		var status_rows: Array[Dictionary] = _database.query(
			"SELECT status FROM challenges WHERE campaign_id = ? AND id = ?;",
			[str(_context["campaign_id"]), card_data.record_id]
		)
		if not status_rows.is_empty() and str(status_rows[0].get("status", "")) == "open":
			var challenge_card: DocketCard = card_value
			if challenge_card.get_parent() == _challenge_hand:
				open_hand_count += 1
		else:
			resolved_count += 1
	_challenge_hand.visible = open_hand_count > 0
	_challenge_archive.visible = resolved_count > 0
	_set_child_control_visible(_challenge_column, "ChallengeArchiveHeading", resolved_count > 0)


func _refresh_epics() -> void:
	var active_epic_count: int = 0
	var completed_epic_count: int = 0
	var rows: Array[Dictionary] = (
		_database
		. query(
			"""SELECT id, title, outcome, created_tick, state_json
			FROM epics WHERE campaign_id = ?
			AND (actor_id = ? OR outcome = 'active')
			ORDER BY created_tick, id;""",
			[str(_context["campaign_id"]), str(_context["actor_id"])]
		)
	)
	for row: Dictionary in rows:
		var epic_id: String = str(row.get("id", ""))
		var state_value: Variant = JSON.parse_string(str(row.get("state_json", "{}")))
		if not state_value is Dictionary:
			continue
		var state: Dictionary = state_value
		var definition_id: StringName = StringName(str(state.get("definition_id", "")))
		var definition: EpicDef = _catalog.epics.get(definition_id)
		if definition == null:
			continue
		var stage_rows: Array[Dictionary] = (
			_database
			. query(
				"""SELECT stage_key, stage_order, stage_status, stage_payload_json
			FROM epic_stages WHERE campaign_id = ? AND epic_id = ? ORDER BY stage_order;""",
				[str(_context["campaign_id"]), epic_id]
			)
		)
		var completed_stage_count: int = 0
		var active_stage: Dictionary = {}
		for stage_row: Dictionary in stage_rows:
			if str(stage_row.get("stage_status", "")) == "completed":
				completed_stage_count += 1
			elif str(stage_row.get("stage_status", "")) == "active":
				var stage_value: Variant = JSON.parse_string(
					str(stage_row.get("stage_payload_json", "{}"))
				)
				if stage_value is Dictionary:
					active_stage = stage_value
		var outcome: String = str(row.get("outcome", "active"))
		if outcome == "active":
			active_epic_count += 1
		else:
			completed_epic_count += 1
		var data: DocketCardData = DocketCardData.new()
		data.kind = &"epic"
		data.definition_id = definition_id
		data.record_id = epic_id
		data.title = str(row.get("title", definition.display_name))
		data.subtitle = "Ongoing consequence" if outcome == "active" else "Completed"
		data.body = (
			str(active_stage.get("consequence", "The next stage awaits."))
			if outcome == "active"
			else str(definition.metadata.get("completion", "The matter is closed."))
		)
		data.progress = completed_stage_count
		data.progress_total = stage_rows.size()
		data.footer = (
			(
				"Stage %d of %d"
				% [mini(completed_stage_count + 1, stage_rows.size()), stage_rows.size()]
			)
			if outcome == "active"
			else "All stages completed"
		)
		var card: DocketCard = get_epic_card(epic_id)
		if card == null:
			card = _create_card(data, "Epic_%s" % epic_id)
			card.undraggable = true
			card.card_clicked.connect(_on_epic_card_clicked)
			_epic_cards[epic_id] = card
		else:
			card.apply_data(data)
		var target_hand: CardHand = (
			_active_epic_hand if outcome == "active" else _completed_epic_hand
		)
		if card.get_parent() != target_hand:
			_move_card(card, target_hand, 0.0)

	_active_epic_hand.visible = active_epic_count > 0
	_set_child_control_visible(_epic_column, "ActiveEpicHeading", active_epic_count > 0)
	_completed_epic_hand.visible = completed_epic_count > 0
	_set_child_control_visible(_epic_column, "CompletedEpicHeading", completed_epic_count > 0)


func _create_card(data: DocketCardData, card_name: String) -> DocketCard:
	var card_node: Node = DOCKET_CARD_SCENE.instantiate()
	if not card_node is DocketCard:
		return null
	var card: DocketCard = card_node
	card.name = card_name
	card.card_data = data
	return card


func _on_assignment_card_clicked(card: Card) -> void:
	if not card is DocketCard:
		return
	var docket_card: DocketCard = card
	var data_value: Variant = docket_card.card_data
	if not data_value is DocketCardData:
		return
	var data: DocketCardData = data_value
	var assignment: AssignmentDef = _catalog.assignments.get(data.definition_id)
	if assignment == null:
		return
	_selected_assignment_id = assignment.id
	_stage.focus_assignment()
	if assignment.size == &"slip":
		_open_assignment_dialogue(assignment)
		return
	var opened: Dictionary = _resolver.get_open_file_service().accept_open_file(
		str(_context["campaign_id"]), str(_context["career_id"]), assignment.id
	)
	if opened.is_empty():
		_status_label.text = "This Errand or Commission could not be accepted into Open Files."
		_selected_assignment_id = &""
		return
	_selected_assignment_id = &""
	_status_label.text = "%s accepted into OPEN FILES." % assignment.display_name
	_refresh_all()
	_stage.focus_overview()


func _open_assignment_dialogue(assignment: AssignmentDef, open_file: Dictionary = {}) -> void:
	_close_assignment_dialogue()
	_selected_assignment_id = assignment.id
	_selected_open_file_id = str(open_file.get("file_id", ""))
	var preview: Dictionary = _resolver.preview_assignment_actions(
		str(_context["campaign_id"]),
		str(_context["career_id"]),
		str(_context["actor_id"]),
		_era.id,
		str(_context["institution_id"]),
		assignment.id,
		_selected_open_file_id
	)
	if not _as_bool(preview.get("ok", false)):
		_status_label.text = str(preview.get("message", "No actions are available."))
		_selected_assignment_id = &""
		return
	var modal_node: Node = ASSIGNMENT_DIALOGUE_SCENE.instantiate()
	if not modal_node is AssignmentDialogueModal:
		if modal_node != null:
			modal_node.free()
		_status_label.text = "The petitioner record could not be opened."
		_selected_assignment_id = &""
		return
	_assignment_dialogue_modal = modal_node
	add_child(_assignment_dialogue_modal)
	if not _assignment_dialogue_modal.configure(assignment, preview, open_file):
		_close_assignment_dialogue()
		_status_label.text = "This petition is missing its authored dialogue or tablet record."
		_selected_assignment_id = &""
		return
	_assignment_dialogue_modal.action_selected.connect(_on_assignment_action_pressed)
	_assignment_dialogue_modal.dismissed.connect(
		_on_assignment_dialogue_dismissed.bind(_assignment_dialogue_modal)
	)


func _on_assignment_dialogue_dismissed(modal: AssignmentDialogueModal) -> void:
	if _assignment_dialogue_modal == modal:
		_assignment_dialogue_modal = null
	_selected_assignment_id = &""
	_selected_open_file_id = ""
	_stage.focus_overview()


func _close_assignment_dialogue() -> void:
	if is_instance_valid(_assignment_dialogue_modal):
		var modal: AssignmentDialogueModal = _assignment_dialogue_modal
		_assignment_dialogue_modal = null
		modal.close_dialogue()


func _on_assignment_action_pressed(action_id: String) -> void:
	var assignment: AssignmentDef = _catalog.assignments.get(_selected_assignment_id)
	if assignment == null:
		return
	var command: ActionCommand = ActionCommand.new()
	command.command_id = "desk-work-%s-%d" % [str(_context["campaign_id"]), _clock.tick]
	command.actor_id = str(_context["actor_id"])
	command.action_type = &"resolve_assignment"
	command.issued_tick = _clock.tick
	command.payload = {
		"campaign_id": str(_context["campaign_id"]),
		"career_id": str(_context["career_id"]),
		"assignment_id": str(assignment.id),
		"era_id": str(_era.id),
		"institution_id": str(_context["institution_id"]),
		"action_type": action_id,
		"is_forged": action_id == "forge",
		"has_authority": false,
		"document_type": str(assignment.metadata.get("document_type", "record")),
		"subject": assignment.display_name,
		"margin_id": _assignment_dialogue_modal.get_selected_margin_id(),
		"open_file_id": _selected_open_file_id,
	}
	var result: ResolutionResult = _resolver.resolve_assignment(command)
	if not result.accepted:
		if is_instance_valid(_assignment_dialogue_modal):
			_assignment_dialogue_modal.show_message(result.message)
		_status_label.text = result.message
		return
	_close_assignment_dialogue()
	_selected_assignment_id = &""
	_selected_open_file_id = ""
	_status_label.text = "The record is entered. A receipt is issued to the petitioner."
	_refresh_all()
	if _inventory_panel.visible:
		_inventory_panel.refresh()
	_maybe_start_pending_nabu_milestone()
	_stage.focus_challenge()
	_check_career_end()


func _on_challenge_card_clicked(card: Card) -> void:
	if not card is DocketCard:
		return
	var clicked_card: DocketCard = card
	var clicked_data_value: Variant = clicked_card.card_data
	if not clicked_data_value is DocketCardData:
		return
	var clicked_data: DocketCardData = clicked_data_value
	var status_rows: Array[Dictionary] = _database.query(
		"SELECT status FROM challenges WHERE campaign_id = ? AND id = ?;",
		[str(_context["campaign_id"]), clicked_data.record_id]
	)
	if status_rows.is_empty() or str(status_rows[0].get("status", "")) != "open":
		_refresh_challenges()
		return
	var docket_card: DocketCard = card
	var data_value: Variant = docket_card.card_data
	if not data_value is DocketCardData:
		return
	var data: DocketCardData = data_value
	if data.record_id.is_empty():
		return
	if _challenge_slot.get_card() != docket_card:
		_challenge_slot.show()
		_set_child_control_visible(_challenge_column, "ChallengeReviewHeading", true)
		var previous: Card = _challenge_slot.get_card()
		if previous != null:
			_move_card(previous, _challenge_hand, 0.0)
		_move_card(docket_card, _challenge_slot, 0.0)
	_stage.focus_challenge()


func _on_challenge_slot_card_added(card: Card, _index: int) -> void:
	var data_value: Variant = card.card_data
	if not data_value is DocketCardData:
		return
	var data: DocketCardData = data_value
	_selected_challenge_id = data.record_id
	_challenge_slot.show()
	_set_child_control_visible(_challenge_column, "ChallengeReviewHeading", true)
	_render_challenge_options()
	_stage.focus_challenge()


func _on_challenge_slot_card_removed(card: Card, _index: int) -> void:
	var data_value: Variant = card.card_data
	if data_value is DocketCardData:
		var data: DocketCardData = data_value
		if data.record_id == _selected_challenge_id:
			_selected_challenge_id = ""
			_challenge_slot.hide()
			_set_child_control_visible(_challenge_column, "ChallengeReviewHeading", false)
			_close_challenge_dialogue()
			_clear_buttons(_challenge_buttons)


func _render_challenge_options() -> void:
	_clear_buttons(_challenge_buttons)
	_close_challenge_dialogue()
	var preview: Dictionary = _resolver.preview_challenge_options(
		str(_context["campaign_id"]),
		_selected_challenge_id,
		str(_context["career_id"]),
		str(_context["actor_id"]),
		_era.id
	)
	if not _as_bool(preview.get("ok", false)):
		_status_label.text = str(preview.get("message", "No resolutions are available."))
		return
	var encounter: Dictionary = _resolver.get_challenge_encounter(
		str(_context["campaign_id"]), _selected_challenge_id
	)
	if not encounter.is_empty():
		var definition_id: StringName = StringName(
			str(encounter.get("challenge_definition_id", ""))
		)
		var definition: ChallengeDef = _catalog.challenges.get(definition_id)
		if definition == null:
			_status_label.text = "The authored challenge definition could not be loaded."
			return
		var modal_node: Node = ASSIGNMENT_DIALOGUE_SCENE.instantiate()
		if not modal_node is AssignmentDialogueModal:
			if modal_node != null:
				modal_node.free()
			_status_label.text = "The audit dialogue could not be opened."
			return
		_challenge_dialogue_modal = modal_node
		add_child(_challenge_dialogue_modal)
		if not _challenge_dialogue_modal.configure_challenge(definition, encounter, preview):
			_close_challenge_dialogue()
			_status_label.text = "The personalized audit encounter is incomplete."
			return
		_challenge_dialogue_modal.action_selected.connect(_on_challenge_option_pressed)
		_challenge_dialogue_modal.dismissed.connect(
			_on_challenge_dialogue_dismissed.bind(_challenge_dialogue_modal)
		)
		return
	var options_value: Variant = preview.get("options", [])
	if not options_value is Array:
		return
	for option_value: Variant in options_value:
		if not option_value is Dictionary:
			continue
		var option: Dictionary = option_value
		var option_id: String = str(option.get("id", ""))
		var option_button: Button = Button.new()
		option_button.name = "ChallengeOption_%s" % option_id
		option_button.text = str(option.get("label", option_id))
		option_button.tooltip_text = str(option.get("consequence", option.get("reason", "")))
		option_button.disabled = not _as_bool(option.get("available", false))
		option_button.pressed.connect(_on_challenge_option_pressed.bind(option_id))
		_challenge_buttons.add_child(option_button)


func _on_challenge_dialogue_dismissed(modal: AssignmentDialogueModal) -> void:
	if _challenge_dialogue_modal == modal:
		_challenge_dialogue_modal = null
	_stage.focus_challenge()


func _close_challenge_dialogue() -> void:
	if is_instance_valid(_challenge_dialogue_modal):
		var modal: AssignmentDialogueModal = _challenge_dialogue_modal
		_challenge_dialogue_modal = null
		modal.close_dialogue()


func _on_challenge_option_pressed(option_id: String) -> void:
	var command: ActionCommand = ActionCommand.new()
	command.command_id = "desk-challenge-%s-%d" % [_selected_challenge_id, _clock.tick]
	command.actor_id = str(_context["actor_id"])
	command.action_type = &"resolve_challenge"
	command.issued_tick = _clock.tick
	command.payload = {
		"campaign_id": str(_context["campaign_id"]),
		"career_id": str(_context["career_id"]),
		"challenge_id": _selected_challenge_id,
		"option_id": option_id,
		"era_id": str(_era.id),
	}
	var result: ResolutionResult = _resolver.resolve_challenge(command)
	if not result.accepted:
		_status_label.text = result.message
		if is_instance_valid(_challenge_dialogue_modal):
			_challenge_dialogue_modal.show_message(result.message)
		return
	_close_challenge_dialogue()
	var challenge_card: Card = _challenge_slot.get_card()
	if challenge_card != null:
		_move_card(challenge_card, _challenge_archive, 0.0)
	_selected_challenge_id = ""
	_clear_buttons(_challenge_buttons)
	_status_label.text = "The dispute is resolved. Its longer consequences are now recorded."
	_refresh_all()
	_maybe_start_pending_nabu_milestone()
	_stage.focus_epic()
	_check_career_end()


func _on_epic_card_clicked(card: Card) -> void:
	if not card is DocketCard:
		return
	var data_value: Variant = card.card_data
	if not data_value is DocketCardData:
		return
	var data: DocketCardData = data_value
	if data.record_id.is_empty():
		return
	_open_epic_dossier(data.record_id)


func _open_epic_dossier(epic_id: String) -> void:
	var campaign_id: String = str(_context["campaign_id"])
	var epic_rows: Array[Dictionary] = _database.query(
		"SELECT title, state_json FROM epics WHERE campaign_id = ? AND id = ?;",
		[campaign_id, epic_id]
	)
	if epic_rows.is_empty() or _epic_dossier_panel == null:
		return
	var state_value: Variant = JSON.parse_string(str(epic_rows[0].get("state_json", "{}")))
	var state: Dictionary = state_value if state_value is Dictionary else {}
	var definition_id: StringName = StringName(str(state.get("definition_id", "")))
	var definition: EpicDef = _catalog.epics.get(definition_id)
	if definition == null:
		return
	var stage_rows: Array[Dictionary] = (
		_database
		. query(
			"""SELECT stage_key, stage_order, stage_status, stage_payload_json
		FROM epic_stages WHERE campaign_id = ? AND epic_id = ? ORDER BY stage_order;""",
			[campaign_id, epic_id]
		)
	)
	var active_stage: Dictionary = {}
	var history: Array[String] = []
	for stage_row: Dictionary in stage_rows:
		var stage_value: Variant = JSON.parse_string(str(stage_row.get("stage_payload_json", "{}")))
		if not stage_value is Dictionary:
			continue
		var stage_data: Dictionary = stage_value
		var stage_status: String = str(stage_row.get("stage_status", ""))
		var stage_name: String = str(stage_data.get("title", stage_row.get("stage_key", "Stage")))
		if stage_status == "active":
			active_stage = stage_data
		elif stage_status == "completed":
			(
				history
				. append(
					(
						"Period %s · %s\n%s — %s"
						% [
							str(
								stage_data.get(
									"completed_period", stage_data.get("completed_tick", "unknown")
								)
							),
							stage_name,
							str(stage_data.get("recorded_outcome", "completed")),
							str(stage_data.get("recorded_consequence", "")),
						]
					)
				)
			)
	if active_stage.is_empty() and not stage_rows.is_empty():
		var last_value: Variant = JSON.parse_string(
			str(stage_rows[stage_rows.size() - 1].get("stage_payload_json", "{}"))
		)
		if last_value is Dictionary:
			active_stage = last_value
	var pressures: Array[String] = []
	var authored_pressures: Variant = active_stage.get("pressure_conditions", [])
	if authored_pressures is Array:
		for pressure: Variant in authored_pressures:
			pressures.append(str(pressure))
	var grain_rows: Array[Dictionary] = (
		_database
		. query(
			"""SELECT quantity FROM institutional_resources
		WHERE campaign_id = ? AND institution_id = ? AND resource_key = 'grain';""",
			[campaign_id, str(_context["institution_id"])]
		)
	)
	var grain_quantity: float = (
		_as_float(grain_rows[0].get("quantity", 0.0)) if not grain_rows.is_empty() else 0.0
	)
	var count_rows: Array[Dictionary] = _database.query(
		"SELECT COUNT(*) AS count FROM work_records WHERE campaign_id = ?;", [campaign_id]
	)
	var record_count: int = (
		_as_int(count_rows[0].get("count", 0)) if not count_rows.is_empty() else 0
	)
	pressures.append(
		(
			"Current period: %d"
			% _resolver.get_assignment_period(campaign_id, str(_context["career_id"]))
		)
	)
	pressures.append("Current grain reserves: %s" % _format_quantity(grain_quantity))
	pressures.append("Accumulated work records: %d" % record_count)
	if history.is_empty():
		history.append(
			"No stage has yet been completed. The institution's history is still being written."
		)
	(
		_epic_dossier_panel
		. configure(
			{
				"title": str(epic_rows[0].get("title", definition.display_name)),
				"background":
				str(
					definition.metadata.get(
						"historical_background", definition.metadata.get("theme", "")
					)
				),
				"stage_title": str(active_stage.get("title", "No active stage")),
				"stage_narrative":
				str(active_stage.get("narrative", active_stage.get("consequence", ""))),
				"pressures": pressures,
				"history": history,
			}
		)
	)
	_stage.focus_epic()
	_epic_dossier_panel.show()


func _on_epic_dossier_return() -> void:
	if _epic_dossier_panel != null:
		_epic_dossier_panel.hide()
	_stage.focus_overview()


func _on_advance_period_pressed() -> void:
	var command: ActionCommand = ActionCommand.new()
	command.command_id = "desk-period-%s-%d" % [str(_context["campaign_id"]), _clock.tick]
	command.actor_id = str(_context["actor_id"])
	command.action_type = &"advance_period"
	command.issued_tick = _clock.tick
	command.payload = {
		"campaign_id": str(_context["campaign_id"]),
		"career_id": str(_context["career_id"]),
		"era_id": str(_era.id),
		"institution_id": str(_context["institution_id"]),
		"amount": 1,
	}
	var result: ResolutionResult = _resolver.advance_period(command)
	if not result.accepted:
		_status_label.text = result.message
		return
	_selected_assignment_id = &""
	_status_label.text = "The period closes. A fresh assignment docket has been dealt."
	_refresh_all()
	_stage.focus_overview()
	_check_career_end()


func _check_career_end() -> void:
	var campaign_id: String = str(_context.get("campaign_id", ""))
	var actor_id: String = str(_context.get("actor_id", ""))
	var career_id: String = str(_context.get("career_id", ""))
	var career: Dictionary = _career_engine.get_career(campaign_id, career_id)
	if career.is_empty():
		return
	var state_value: Variant = career.get("career_state", {})
	var career_state: Dictionary = state_value if state_value is Dictionary else {}
	var status: String = str(career_state.get("status", "active")).to_lower()
	var terminal: bool = status in ["ended", "exiled", "executed", "retired"]
	var successor_actor_id: String = ""
	var successor_career_id: String = ""
	var successor_name: String = ""
	var descendant_spawned_this_action: bool = false
	var actor_rows: Array[Dictionary] = _database.query(
		"SELECT id, display_name, actor_payload_json FROM actors WHERE campaign_id = ?;",
		[campaign_id]
	)
	for actor_row: Dictionary in actor_rows:
		var payload_value: Variant = JSON.parse_string(
			str(actor_row.get("actor_payload_json", "{}"))
		)
		if not payload_value is Dictionary:
			continue
		var payload: Dictionary = payload_value
		if str(payload.get("parent_actor_id", "")) != actor_id:
			continue
		var successor_id: String = str(actor_row.get("id", ""))
		if not _known_descendant_actor_ids.has(successor_id):
			descendant_spawned_this_action = true
		_known_descendant_actor_ids[successor_id] = true
		var career_rows: Array[Dictionary] = (
			_database
			. query(
				"SELECT id FROM careers WHERE campaign_id = ? AND actor_id = ? ORDER BY rowid DESC LIMIT 1;",
				[campaign_id, successor_id]
			)
		)
		if not career_rows.is_empty():
			successor_actor_id = successor_id
			successor_career_id = str(career_rows[0].get("id", ""))
			successor_name = str(actor_row.get("display_name", ""))
			break
	if status == "demoted":
		return
	if not terminal and not descendant_spawned_this_action:
		return
	var record_rows: Array[Dictionary] = (
		_database
		. query(
			"""SELECT document_type, subject, outcome, consequence, created_tick
			FROM work_records WHERE campaign_id = ? AND actor_id = ?
			ORDER BY created_tick DESC, id DESC LIMIT 12;""",
			[campaign_id, actor_id]
		)
	)
	var legacy_lines: PackedStringArray = ["Work Record legacy", ""]
	for record: Dictionary in record_rows:
		(
			legacy_lines
			. append(
				(
					"Period %s · %s: %s — %s. %s"
					% [
						str(record.get("created_tick", 0)),
						str(record.get("document_type", "record")),
						str(record.get("subject", "")),
						str(record.get("outcome", "")),
						str(record.get("consequence", "")),
					]
				)
			)
		)
	if record_rows.is_empty():
		legacy_lines.append("No work records were preserved.")
	var actor_detail_rows: Array[Dictionary] = _database.query(
		"SELECT display_name, actor_payload_json FROM actors WHERE campaign_id = ? AND id = ?;",
		[campaign_id, actor_id]
	)
	var scribe_name: String = "Scribe"
	var generation_index: int = 1
	var career_start_period: int = 0
	if not actor_detail_rows.is_empty():
		scribe_name = str(actor_detail_rows[0].get("display_name", scribe_name))
		var actor_payload_value: Variant = JSON.parse_string(
			str(actor_detail_rows[0].get("actor_payload_json", "{}"))
		)
		if actor_payload_value is Dictionary:
			var actor_payload: Dictionary = actor_payload_value
			generation_index = maxi(1, ActionValue.to_int(actor_payload.get("generation_index", 1)))
			career_start_period = ActionValue.to_int(actor_payload.get("career_start_period", 0))
	var record_tally_rows: Array[Dictionary] = (
		_database
		. query(
			"""SELECT COUNT(*) AS record_count, COALESCE(SUM(is_forged), 0) AS forgery_count
		FROM work_records WHERE campaign_id = ? AND actor_id = ?;""",
			[campaign_id, actor_id]
		)
	)
	var record_tally: Dictionary = record_tally_rows[0] if not record_tally_rows.is_empty() else {}
	var epic_tally_rows: Array[Dictionary] = (
		_database
		. query(
			"""SELECT outcome, COUNT(*) AS count FROM epics
		WHERE campaign_id = ? AND actor_id = ? GROUP BY outcome;""",
			[campaign_id, actor_id]
		)
	)
	var active_epic_count: int = 0
	var completed_epic_count: int = 0
	for epic_row: Dictionary in epic_tally_rows:
		if str(epic_row.get("outcome", "")) == "active":
			active_epic_count = ActionValue.to_int(epic_row.get("count", 0))
		elif str(epic_row.get("outcome", "")) in ["completed", "resolved"]:
			completed_epic_count = ActionValue.to_int(epic_row.get("count", 0))
	var heirlooms: Array[String] = []
	var inventory: Dictionary = _resolver.get_inventory_service().get_inventory(
		campaign_id, career_id
	)
	for container_key: String in ["bag", "equipped"]:
		var slots_value: Variant = inventory.get(container_key, [])
		if not slots_value is Array:
			continue
		for stack_value: Variant in slots_value:
			if not stack_value is Dictionary:
				continue
			var stack: Dictionary = stack_value
			var item_id: StringName = StringName(str(stack.get("id", "")))
			var item: ItemDef = _catalog.items.get(item_id)
			if item != null and ActionValue.to_bool(item.metadata.get("heirloom", false)):
				if not heirlooms.has(item.display_name):
					heirlooms.append(item.display_name)
	var periods_served: int = maxi(
		0, _database._get_campaign_period(campaign_id) - career_start_period
	)
	legacy_lines.append("")
	legacy_lines.append(
		"Scribe: %s · Generation %s" % [scribe_name, _generation_roman(generation_index)]
	)
	legacy_lines.append(
		(
			"Career: %s · Final rank %s"
			% [str(career.get("career_path", "")), str(career.get("rank_value", 0))]
		)
	)
	legacy_lines.append(
		"Career ended: %s · Periods served: %s" % [status.capitalize(), periods_served]
	)
	legacy_lines.append(
		(
			"Records: %s · Forgeries: %s"
			% [str(record_tally.get("record_count", 0)), str(record_tally.get("forgery_count", 0))]
		)
	)
	legacy_lines.append(
		"Epics: %s active · %s completed" % [active_epic_count, completed_epic_count]
	)
	legacy_lines.append(
		"Heirlooms: %s" % (", ".join(heirlooms) if not heirlooms.is_empty() else "None carried")
	)
	(
		career_end_requested
		. emit(
			{
				"status": status,
				"legacy": "\n".join(legacy_lines),
				"scribe_name": scribe_name,
				"generation_index": generation_index,
				"career_path": str(career.get("career_path", "")),
				"final_rank": ActionValue.to_int(career.get("rank_value", 0)),
				"periods_served": periods_served,
				"record_count": ActionValue.to_int(record_tally.get("record_count", 0)),
				"forgery_count": ActionValue.to_int(record_tally.get("forgery_count", 0)),
				"active_epic_count": active_epic_count,
				"completed_epic_count": completed_epic_count,
				"heirlooms": heirlooms,
				"parent_actor_id": actor_id,
				"successor_actor_id": successor_actor_id,
				"successor_career_id": successor_career_id,
				"successor_name": successor_name,
			}
		)
	)


func _prime_descendant_actor_ids() -> void:
	_known_descendant_actor_ids.clear()
	var campaign_id: String = str(_context.get("campaign_id", ""))
	var actor_id: String = str(_context.get("actor_id", ""))
	var actor_rows: Array[Dictionary] = _database.query(
		"SELECT id, actor_payload_json FROM actors WHERE campaign_id = ?;", [campaign_id]
	)
	for actor_row: Dictionary in actor_rows:
		var payload_value: Variant = JSON.parse_string(
			str(actor_row.get("actor_payload_json", "{}"))
		)
		if not payload_value is Dictionary:
			continue
		var payload: Dictionary = payload_value
		if str(payload.get("parent_actor_id", "")) == actor_id:
			_known_descendant_actor_ids[str(actor_row.get("id", ""))] = true


func _refresh_hud() -> void:
	var career: Dictionary = _career_engine.get_career(
		str(_context["campaign_id"]), str(_context["career_id"])
	)
	var actor_rows: Array[Dictionary] = _database.query(
		"SELECT display_name, actor_payload_json FROM actors WHERE campaign_id = ? AND id = ?;",
		[str(_context["campaign_id"]), str(_context["actor_id"])]
	)
	var scribe_name: String = "Scribe"
	var generation_index: int = 1
	if not actor_rows.is_empty():
		scribe_name = str(actor_rows[0].get("display_name", scribe_name))
		var actor_payload_value: Variant = JSON.parse_string(
			str(actor_rows[0].get("actor_payload_json", "{}"))
		)
		var actor_payload: Dictionary = (
			actor_payload_value if actor_payload_value is Dictionary else {}
		)
		generation_index = maxi(1, ActionValue.to_int(actor_payload.get("generation_index", 1)))
	var rank_index: int = _as_int(career.get("rank_value", 0))
	var rank_name: String = "Unranked"
	if rank_index >= 0 and rank_index < _career.ranks.size():
		rank_name = str(_career.ranks[rank_index].get("display_name", rank_name))
	var campaign_id: String = str(_context["campaign_id"])
	var campaign_period: int = _database._get_campaign_period(campaign_id)
	var calendar_label: String = CalendarFormatter.format_period(campaign_period, _era.metadata)
	var active_buffs: Dictionary = _resolver.get_inventory_service()._get_active_period_buffs(
		campaign_id, str(_context["career_id"])
	)
	var buff_names: PackedStringArray = []
	for buff_value: Variant in active_buffs.values():
		if buff_value is Dictionary:
			var buff_data: Dictionary = buff_value if buff_value is Dictionary else {}
			buff_names.append(str(buff_data.get("display_name", "")))
	var buff_status: String = " · %s" % ", ".join(buff_names) if not buff_names.is_empty() else ""
	_career_label.text = (
		"%s · Gen %s · %s · %s · %s XP · %s · Audit Heat %s%s"
		% [
			scribe_name,
			_generation_roman(generation_index),
			_career.display_name,
			rank_name,
			str(career.get("career_xp", 0)),
			calendar_label,
			str(
				_database.get_grudge_ledger_repository().get_cumulative_audit_heat(
					str(_context["campaign_id"])
				)
			),
			buff_status,
		]
	)
	var resource_rows: Array[Dictionary] = (
		_database
		. query(
			"""SELECT resource_key, quantity FROM institutional_resources
		WHERE campaign_id = ? AND institution_id = ? ORDER BY resource_key;""",
			[str(_context["campaign_id"]), str(_context["institution_id"])]
		)
	)
	var resources: PackedStringArray = []
	for row: Dictionary in resource_rows:
		(
			resources
			. append(
				(
					"%s %s"
					% [
						str(row.get("resource_key", "")).replace("_", " "),
						_format_quantity(_as_float(row.get("quantity", 0.0))),
					]
				)
			)
		)
	_resource_label.text = "%s: %s" % [_institution.display_name, " · ".join(resources)]
	if _retire_button != null:
		var minimum_periods: int = ActionValue.to_int(
			_career.metadata.get("retirement_min_periods", -1)
		)
		var retirement_enabled: bool = ActionValue.to_bool(
			_career.metadata.get("retirement_enabled", false)
		)
		var status_value: Variant = career.get("career_state", {})
		var career_state: Dictionary = status_value if status_value is Dictionary else {}
		_retire_button.disabled = (
			not retirement_enabled
			or minimum_periods < 0
			or (_database._get_campaign_period(str(_context["campaign_id"])) < minimum_periods)
			or str(career_state.get("status", "active")) != "active"
		)


func _refresh_work_log() -> void:
	var rows: Array[Dictionary] = (
		_database
		. query(
			"""SELECT document_type, subject, outcome, consequence, created_tick, created_period, is_forged
		FROM work_records WHERE campaign_id = ?
		ORDER BY created_tick DESC, id DESC LIMIT 8;""",
			[str(_context["campaign_id"])]
		)
	)
	var lines: PackedStringArray = []
	var entry_index: int = 0
	for row: Dictionary in rows:
		entry_index += 1
		var created_period: int = _as_int(row.get("created_period", -1), -1)
		var period_label: String = CalendarFormatter.format_period(created_period, _era.metadata)
		var forged_marker: String = " · altered" if _as_int(row.get("is_forged", 0)) == 1 else ""
		var work_record_line: String = (
			"[b]%s · Entry #%d · %s[/b] — %s%s\n%s"
			% [
				period_label,
				entry_index,
				str(row.get("subject", row.get("document_type", "Record"))),
				str(row.get("outcome", "resolved")),
				forged_marker,
				str(row.get("consequence", "")),
			]
		)
		lines.append(work_record_line)
	_work_log.text = "\n\n".join(lines) if not lines.is_empty() else "No work has been entered yet."


func _move_card(card: Card, target: CardContainer, duration: float) -> void:
	var config: Card.MoveConfig = Card.MoveConfig.new()
	config.duration = duration
	card.move_to(target, config)


func _find_button(container: VBoxContainer, button_name: String) -> Button:
	if container == null:
		return null
	for child: Node in container.get_children():
		if child is Button and child.name == button_name:
			return child
	return null


func _clear_buttons(container: VBoxContainer) -> void:
	if container == null:
		return
	for child: Node in container.get_children():
		container.remove_child(child)
		child.queue_free()


func _format_quantity(quantity: float) -> String:
	if is_equal_approx(quantity, roundf(quantity)):
		return str(roundi(quantity))
	return "%.1f" % quantity


func _as_int(value: Variant, default_value: int = 0) -> int:
	if value is int or value is float or value is bool:
		return str(value).to_int()
	if value is String or value is StringName:
		return str(value).to_int()
	return default_value


func _as_float(value: Variant, default_value: float = 0.0) -> float:
	if value is float or value is int or value is bool:
		return str(value).to_float()
	if value is String or value is StringName:
		return str(value).to_float()
	return default_value


func _as_bool(value: Variant) -> bool:
	var normalized: String = str(value).to_lower()
	return normalized == "true" or normalized == "1"


func _apply_open_files_theme() -> void:
	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color("#1E1610")
	panel_style.border_color = Color("#D8B98E")
	panel_style.set_border_width_all(2)
	panel_style.set_corner_radius_all(8)
	panel_style.content_margin_left = 10.0
	panel_style.content_margin_top = 8.0
	panel_style.content_margin_right = 10.0
	panel_style.content_margin_bottom = 8.0
	_open_files_panel.add_theme_stylebox_override("panel", panel_style)
	var heading: Label = (
		_open_files_panel.get_node("OpenFilesMargin/OpenFilesContent/OpenFilesHeading") as Label
	)
	heading.add_theme_color_override("font_color", Color("#D8B98E"))


func _clear_open_file_rows() -> void:
	_open_file_beat_buttons.clear()
	_open_file_final_buttons.clear()
	if _open_files_list == null:
		return
	for child: Node in _open_files_list.get_children():
		_open_files_list.remove_child(child)
		child.queue_free()


func _refresh_open_files() -> void:
	if _resolver == null or _open_files_list == null:
		return
	_clear_open_file_rows()
	var service: OpenFileService = _resolver.get_open_file_service()
	var campaign_id: String = str(_context.get("campaign_id", ""))
	var career_id: String = str(_context.get("career_id", ""))
	var open_files: Array[Dictionary] = service.get_open_files(campaign_id, career_id)
	if open_files.is_empty():
		var empty_label := Label.new()
		empty_label.name = "NoOpenFiles"
		empty_label.text = "No active Errands or Commissions."
		empty_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_open_files_list.add_child(empty_label)
		return
	for open_file: Dictionary in open_files:
		var assignment_id: StringName = StringName(str(open_file.get("assignment_id", "")))
		var assignment: AssignmentDef = _catalog.assignments.get(assignment_id)
		if assignment == null:
			continue
		var file_id: String = str(open_file.get("file_id", ""))
		var file_panel := PanelContainer.new()
		file_panel.name = "OpenFile_%s" % str(assignment_id)
		var file_style := StyleBoxFlat.new()
		file_style.bg_color = Color("#D8B98E")
		file_style.border_color = Color("#5B3B25")
		file_style.set_border_width_all(1)
		file_style.set_corner_radius_all(6)
		file_style.content_margin_left = 8.0
		file_style.content_margin_top = 6.0
		file_style.content_margin_right = 8.0
		file_style.content_margin_bottom = 6.0
		file_panel.add_theme_stylebox_override("panel", file_style)
		var file_content := VBoxContainer.new()
		file_content.add_theme_constant_override("separation", 5)
		file_panel.add_child(file_content)
		var file_heading := Label.new()
		file_heading.text = (
			"%s · %s · Periods left: %d"
			% [
				assignment.display_name,
				str(assignment.size).capitalize(),
				ActionValue.to_int(open_file.get("remaining_periods", 0)),
			]
		)
		file_heading.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		file_heading.add_theme_color_override("font_color", Color("#1E1610"))
		file_content.add_child(file_heading)
		var completed_value: Variant = open_file.get("completed_beats", [])
		var completed_beats: Array = completed_value if completed_value is Array else []
		for beat_value: Variant in assignment.beats:
			if not beat_value is Dictionary:
				continue
			var beat: Dictionary = beat_value
			var beat_id: String = str(beat.get("id", ""))
			var beat_label: String = str(beat.get("label", beat_id))
			var beat_row := HBoxContainer.new()
			beat_row.add_theme_constant_override("separation", 6)
			var status_label := Label.new()
			status_label.custom_minimum_size = Vector2(125.0, 0.0)
			status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			status_label.add_theme_color_override("font_color", Color("#1E1610"))
			status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			var work_button := Button.new()
			work_button.text = "Work Beat"
			work_button.custom_minimum_size = Vector2(108.0, 0.0)
			work_button.size_flags_horizontal = Control.SIZE_SHRINK_END
			var completed: bool = completed_beats.has(beat_id)
			if completed:
				status_label.text = "Completed · " + beat_label
				work_button.text = "Completed"
				work_button.disabled = true
			else:
				var context: Dictionary = _resolver._context_builder.build_context(
					campaign_id,
					career_id,
					_era.id,
					str(_context["actor_id"]),
					str(_context["institution_id"])
				)
				var gate: Dictionary = service.can_complete_beat(
					campaign_id, career_id, assignment_id, beat_id, context, file_id
				)
				var can_work: bool = ActionValue.to_bool(gate.get("ok", false))
				var reason: String = str(gate.get("reason", ""))
				if can_work:
					status_label.text = "Ready · " + beat_label
				elif reason.begins_with("Travel to "):
					status_label.text = reason
				else:
					status_label.text = "Locked · " + beat_label
				work_button.disabled = (
					not can_work or is_instance_valid(_open_file_dialogue_balloon)
				)
				work_button.tooltip_text = reason
				work_button.pressed.connect(
					_on_open_file_work_beat_pressed.bind(file_id, assignment_id, beat_id)
				)
				_open_file_beat_buttons["%s::%s" % [file_id, beat_id]] = work_button
			beat_row.add_child(status_label)
			beat_row.add_child(work_button)
			file_content.add_child(beat_row)
		var final_button := Button.new()
		final_button.name = "FileFinalRuling"
		final_button.text = "File Final Ruling"
		final_button.disabled = not service.is_ready_to_resolve(
			campaign_id, career_id, assignment_id, file_id
		)
		final_button.pressed.connect(_open_open_file_final_ruling.bind(file_id, assignment_id))
		file_content.add_child(final_button)
		_open_file_final_buttons[file_id] = final_button
		_open_files_list.add_child(file_panel)


# gdlint: disable=max-returns
func _on_open_file_work_beat_pressed(
	file_id: String, assignment_id: StringName, beat_id: String
) -> void:
	if is_instance_valid(_open_file_dialogue_balloon):
		_status_label.text = "Finish the current conversation before starting another beat."
		return
	var service: OpenFileService = _resolver.get_open_file_service()
	var open_file: Dictionary = service.get_open_file(
		str(_context["campaign_id"]), str(_context["career_id"]), assignment_id, file_id
	)
	var assignment: AssignmentDef = _catalog.assignments.get(assignment_id)
	if open_file.is_empty() or assignment == null:
		_status_label.text = "That Open File is no longer active."
		_refresh_open_files()
		return
	var beat: Dictionary = {}
	for beat_value: Variant in assignment.beats:
		if not beat_value is Dictionary:
			continue
		var beat_data: Dictionary = beat_value
		if str(beat_data.get("id", "")) == beat_id:
			beat = beat_data
			break
	if beat.is_empty():
		return
	var context: Dictionary = _resolver._context_builder.build_context(
		str(_context["campaign_id"]),
		str(_context["career_id"]),
		_era.id,
		str(_context["actor_id"]),
		str(_context["institution_id"])
	)
	if (
		str(context.get("current_location_id", "")) in ["outer_village", "marsh_reed_post"]
		and not is_instance_valid(_open_file_dialogue_balloon)
	):
		_maybe_start_marshland_encounter()
		if is_instance_valid(_open_file_dialogue_balloon):
			return
	var gate: Dictionary = service.can_complete_beat(
		str(_context["campaign_id"]),
		str(_context["career_id"]),
		assignment_id,
		beat_id,
		context,
		file_id
	)
	if not ActionValue.to_bool(gate.get("ok", false)):
		_status_label.text = str(gate.get("reason", "This beat is locked."))
		_refresh_open_files()
		return
	if str(beat.get("beat_kind", "inspect")) == "dialogue":
		_start_open_file_dialogue(file_id, assignment, beat, open_file, context)
		return
	if not service.complete_beat(
		str(_context["campaign_id"]),
		str(_context["career_id"]),
		assignment_id,
		beat_id,
		context,
		file_id
	):
		_status_label.text = "The inspection could not be recorded."
		return
	_status_label.text = "Beat completed: %s." % str(beat.get("label", beat_id))
	_refresh_open_files()


func _start_open_file_dialogue(
	file_id: String,
	assignment: AssignmentDef,
	beat: Dictionary,
	open_file: Dictionary,
	context: Dictionary
) -> void:
	var dialogue_path: String = str(beat.get("dialogue_path", ""))
	var dialogue_resource: DialogueResource = load(dialogue_path) as DialogueResource
	if dialogue_resource == null:
		_status_label.text = "The authored dialogue beat could not be loaded: %s" % dialogue_path
		return
	context = _resolver.get_open_file_service().add_context_fields(context, open_file)
	var state := OpenFileDialogueState.new()
	state.configure(
		context,
		Callable(self, "_complete_open_file_dialogue_beat").bind(
			file_id, assignment.id, str(beat.get("id", ""))
		)
	)
	var balloon_node: Node = DialogueManager.show_dialogue_balloon_scene(
		OPEN_FILE_DIALOGUE_BALLOON_SCENE, dialogue_resource, str(beat.get("cue", "start")), [state]
	)
	if not balloon_node is SoeDialogueBalloon:
		if balloon_node != null:
			balloon_node.queue_free()
		_status_label.text = "Dialogue Manager could not create the SoE balloon."
		return
	_open_file_dialogue_state = state
	_open_file_dialogue_balloon = balloon_node
	_open_file_dialogue_balloon.finished.connect(
		_on_open_file_dialogue_finished.bind(_open_file_dialogue_balloon)
	)
	_status_label.text = "Working beat: %s." % str(beat.get("label", ""))


func _complete_open_file_dialogue_beat(
	file_id: String, assignment_id: StringName, beat_id: String
) -> bool:
	if not is_inside_tree() or _resolver == null:
		return false
	var context: Dictionary = _resolver._context_builder.build_context(
		str(_context["campaign_id"]),
		str(_context["career_id"]),
		_era.id,
		str(_context["actor_id"]),
		str(_context["institution_id"])
	)
	return _resolver.get_open_file_service().complete_beat(
		str(_context["campaign_id"]),
		str(_context["career_id"]),
		assignment_id,
		beat_id,
		context,
		file_id
	)


func _show_narrative_dialogue(
	dialogue_path: String, context: Dictionary, callback: Callable, status_message: String
) -> bool:
	if is_instance_valid(_open_file_dialogue_balloon):
		return false
	var dialogue_resource: DialogueResource = load(dialogue_path) as DialogueResource
	if dialogue_resource == null:
		_status_label.text = "The authored conversation could not be loaded: %s" % dialogue_path
		return false
	var state := OpenFileDialogueState.new()
	state.configure(context, callback)
	var balloon_node: Node = DialogueManager.show_dialogue_balloon_scene(
		OPEN_FILE_DIALOGUE_BALLOON_SCENE, dialogue_resource, "start", [state]
	)
	if not balloon_node is SoeDialogueBalloon:
		if balloon_node != null:
			balloon_node.queue_free()
		_status_label.text = "Dialogue Manager could not create the SoE balloon."
		return false
	var typed_balloon: SoeDialogueBalloon = balloon_node as SoeDialogueBalloon
	_open_file_dialogue_state = state
	_open_file_dialogue_balloon = typed_balloon
	typed_balloon.finished.connect(_on_open_file_dialogue_finished.bind(typed_balloon))
	_status_label.text = status_message
	return true


func _maybe_start_nabu_onboarding() -> void:
	if _resolver == null or _era == null or is_instance_valid(_open_file_dialogue_balloon):
		return
	var assignment_id: StringName = StringName(
		str(_era.metadata.get("onboarding_assignment_id", ""))
	)
	if assignment_id.is_empty():
		return
	var career: Dictionary = _career_engine.get_career(
		str(_context["campaign_id"]), str(_context["career_id"])
	)
	var career_state: Dictionary = ActionValue.to_dictionary(career.get("career_state", {}))
	if (
		ActionValue.to_bool(career_state.get("nabu_onboarding_seen", false))
		or ActionValue.to_bool(career_state.get("nabu_onboarding_completed", false))
	):
		return
	var service: OpenFileService = _resolver.get_open_file_service()
	var open_file: Dictionary = service.get_open_file(
		str(_context["campaign_id"]), str(_context["career_id"]), assignment_id
	)
	if open_file.is_empty():
		return
	_on_open_file_work_beat_pressed(str(open_file.get("file_id", "")), assignment_id, "arrival")


func _maybe_start_pending_nabu_milestone() -> void:
	if _resolver == null or _era == null or is_instance_valid(_open_file_dialogue_balloon):
		return
	var campaign_id: String = str(_context["campaign_id"])
	var career_id: String = str(_context["career_id"])
	var career: Dictionary = _career_engine.get_career(campaign_id, career_id)
	var career_state: Dictionary = ActionValue.to_dictionary(career.get("career_state", {}))
	var milestone_id: String = str(career_state.get("pending_nabu_milestone", ""))
	if milestone_id.is_empty():
		var queued_value: Variant = career_state.get("pending_nabu_milestones", [])
		var queued: Array = queued_value if queued_value is Array else []
		if queued.is_empty():
			return
		milestone_id = str(queued[0])
		if not _career_engine.set_career_state_value(
			campaign_id, career_id, "pending_nabu_milestone", milestone_id
		):
			return
	var dialogue_path: String = str(_era.metadata.get("mentor_milestone_dialogue_path", ""))
	if dialogue_path.is_empty():
		return
	var context: Dictionary = _build_travel_context()
	context["mentor_milestone_kind"] = milestone_id
	_show_narrative_dialogue(
		dialogue_path,
		context,
		Callable(self, "_acknowledge_nabu_milestone").bind(milestone_id),
		"Nabu has come to speak with you about a career milestone."
	)


func _acknowledge_nabu_milestone(milestone_id: String) -> bool:
	var campaign_id: String = str(_context["campaign_id"])
	var career_id: String = str(_context["career_id"])
	var career: Dictionary = _career_engine.get_career(campaign_id, career_id)
	if career.is_empty():
		return false
	var career_state: Dictionary = (
		ActionValue.to_dictionary(career.get("career_state", {})).duplicate(true)
	)
	var queued_value: Variant = career_state.get("pending_nabu_milestones", [])
	var queued: Array = []
	if queued_value is Array:
		var stored_queue: Array = queued_value
		queued = stored_queue.duplicate()
	queued.erase(milestone_id)
	career_state["pending_nabu_milestones"] = queued
	career_state["pending_nabu_milestone"] = str(queued[0]) if not queued.is_empty() else ""
	return _database.execute(
		"UPDATE careers SET career_state_json = ? WHERE campaign_id = ? AND id = ?;",
		[JSON.stringify(career_state), campaign_id, career_id]
	)


func _maybe_start_marshland_encounter() -> void:
	if _resolver == null or _era == null or is_instance_valid(_open_file_dialogue_balloon):
		return
	var campaign_id: String = str(_context["campaign_id"])
	var career_id: String = str(_context["career_id"])
	var actor_id: String = str(_context["actor_id"])
	var location_id: String = _database._get_current_location(campaign_id, actor_id)
	if location_id not in ["outer_village", "marsh_reed_post"]:
		return
	var period: int = _database._get_campaign_period(campaign_id)
	var career: Dictionary = _career_engine.get_career(campaign_id, career_id)
	var career_state: Dictionary = ActionValue.to_dictionary(career.get("career_state", {}))
	if ActionValue.to_int(career_state.get("last_marshland_encounter_period", -1)) == period:
		return
	var dialogue_path: String = str(_era.metadata.get("marshland_encounter_dialogue_path", ""))
	if dialogue_path.is_empty():
		return
	var context: Dictionary = _build_travel_context()
	context["marshland_authority"] = (
		ActionValue.to_bool(context.get("has_equipped_footwear", false))
		or ActionValue.to_int(context.get("rank_value", 0)) >= 1
		or ActionValue.to_int(context.get("skill_negotiation", 0)) >= 3
		or ActionValue.to_int(context.get("skill_logistics", 0)) >= 3
		or ActionValue.to_bool(context.get("watch_backing", false))
	)
	_show_narrative_dialogue(
		dialogue_path,
		context,
		Callable(self, "_resolve_marshland_encounter"),
		"Iddin-Sin and his brothers have noticed your arrival."
	)


# gdlint: disable=max-returns
func _resolve_marshland_encounter(choice_id: String) -> bool:
	var campaign_id: String = str(_context["campaign_id"])
	var career_id: String = str(_context["career_id"])
	var actor_id: String = str(_context["actor_id"])
	var institution_id: String = str(_context["institution_id"])
	var era_id: StringName = _era.id
	var period: int = _database._get_campaign_period(campaign_id)
	var context: Dictionary = _build_travel_context()
	var authority: bool = (
		ActionValue.to_bool(context.get("has_equipped_footwear", false))
		or ActionValue.to_int(context.get("rank_value", 0)) >= 1
		or ActionValue.to_int(context.get("skill_negotiation", 0)) >= 3
		or ActionValue.to_int(context.get("skill_logistics", 0)) >= 3
		or ActionValue.to_bool(context.get("watch_backing", false))
	)
	if choice_id == "authority" and not authority:
		return false
	if (
		choice_id == "pay_toll"
		and (authority or ActionValue.to_int(context.get("item_count_silver_shekel", 0)) < 1)
	):
		return false
	if (
		choice_id == "surrender_ration"
		and (authority or ActionValue.to_int(context.get("item_count_barley_rations", 0)) < 1)
	):
		return false
	if choice_id not in ["authority", "pay_toll", "surrender_ration", "retreat"]:
		return false
	if not _database.begin_transaction():
		return false
	var outcome: String = "held the crossing by authority"
	var action_type: String = "authority"
	var consequence: String = (
		"Iddin-Sin and his brothers accepted the scribe's standing " + "and cleared the crossing."
	)
	var record_tags: Array[String] = ["marshland_authority_shown"]
	var beneficiary_id: String = ""
	var victim_id: String = ""
	var retreat: bool = false
	var inventory: InventoryService = _resolver.get_inventory_service()
	if choice_id == "pay_toll":
		if not inventory.consume_item(campaign_id, career_id, &"silver_shekel", 1, true):
			_database.rollback_transaction()
			return false
		outcome = "paid a marshland toll"
		action_type = "pay_toll"
		consequence = "The barefoot junior clerk surrendered a silver shekel to cross the marsh path."
		record_tags = ["marshland_toll_paid", "underworld_heat"]
		beneficiary_id = "iddin_sin"
		victim_id = actor_id
	elif choice_id == "surrender_ration":
		if not inventory.consume_item(campaign_id, career_id, &"barley_rations", 1, true):
			_database.rollback_transaction()
			return false
		outcome = "surrendered a ration"
		action_type = "surrender_ration"
		consequence = "The scribe surrendered a ration rather than risk a fight on the muddy path."
		record_tags = ["marshland_toll_paid", "rations_lost", "underworld_heat"]
		beneficiary_id = "iddin_sin"
		victim_id = actor_id
	elif choice_id == "retreat":
		outcome = "retreated to the city gate"
		action_type = "retreat"
		consequence = (
			"The scribe left the marsh crossing without paying or trying to "
			+ "intimidate the brothers."
		)
		record_tags = ["marshland_retreat"]
		victim_id = actor_id
		retreat = true
	var career: Dictionary = _career_engine.get_career(campaign_id, career_id)
	if career.is_empty():
		_database.rollback_transaction()
		return false
	var career_state: Dictionary = (
		ActionValue.to_dictionary(career.get("career_state", {})).duplicate(true)
	)
	career_state["last_marshland_encounter_period"] = period
	career_state["marshland_encounter_resolved"] = true
	career_state["marshland_humiliated"] = (
		not authority and choice_id in ["pay_toll", "surrender_ration", "retreat"]
	)
	if not _database.execute(
		"UPDATE careers SET career_state_json = ? WHERE campaign_id = ? AND id = ?;",
		[JSON.stringify(career_state), campaign_id, career_id]
	):
		_database.rollback_transaction()
		return false
	if retreat and not _database._set_current_location(campaign_id, actor_id, "city_garrison"):
		_database.rollback_transaction()
		return false
	var record_id: String = "marshland-encounter-%s-%d" % [campaign_id, period]
	var record: Dictionary = {
		"campaign_id": campaign_id,
		"actor_id": actor_id,
		"institution_id": institution_id,
		"document_type": "marshland_encounter",
		"subject": "Iddin-Sin's marshland toll",
		"outcome": outcome,
		"consequence": consequence,
		"created_tick": _clock.tick,
		"source_work_record_id": "",
		"is_forged": false,
		"action_type": action_type,
		"payload":
		{
			"record_tags": record_tags,
			"beneficiary_actor_id": beneficiary_id,
			"victim_actor_id": victim_id,
			"location_id": "outer_village",
		},
		"consequences": {"record_tags": record_tags},
		"record_id": record_id,
		"era_id": str(era_id),
		"petitioner_id": "iddin_sin",
		"created_period": period,
	}
	if not _career_engine.append_work_record(record):
		_database.rollback_transaction()
		return false
	if not _database.commit_transaction():
		_database.rollback_transaction()
		return false
	if retreat:
		_map_view.set_current_location(
			"city_garrison", _route_overrides_with_inventory(campaign_id), _build_travel_context()
		)
	_refresh_all()
	return true


func _on_open_file_dialogue_finished(balloon: SoeDialogueBalloon) -> void:
	if _open_file_dialogue_balloon != balloon:
		return
	_open_file_dialogue_balloon = null
	_open_file_dialogue_state = null
	_refresh_all()
	_status_label.text = "The dialogue beat is recorded in the file."
	_maybe_start_pending_nabu_milestone()


func _close_open_file_dialogue() -> void:
	var balloon: SoeDialogueBalloon = _open_file_dialogue_balloon
	_open_file_dialogue_balloon = null
	_open_file_dialogue_state = null
	if is_instance_valid(balloon) and not balloon.is_queued_for_deletion():
		balloon.queue_free()


func _open_open_file_final_ruling(file_id: String, assignment_id: StringName) -> void:
	var service: OpenFileService = _resolver.get_open_file_service()
	var open_file: Dictionary = service.get_open_file(
		str(_context["campaign_id"]), str(_context["career_id"]), assignment_id, file_id
	)
	if (
		open_file.is_empty()
		or not service.is_ready_to_resolve(
			str(_context["campaign_id"]), str(_context["career_id"]), assignment_id, file_id
		)
	):
		_status_label.text = "The file still has required beats to complete."
		_refresh_open_files()
		return
	var assignment: AssignmentDef = _catalog.assignments.get(assignment_id)
	if assignment == null:
		return
	_selected_open_file_id = file_id
	_selected_assignment_id = assignment_id
	_open_assignment_dialogue(assignment, open_file)
