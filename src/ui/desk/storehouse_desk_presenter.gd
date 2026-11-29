class_name StorehouseDeskPresenter
extends Control

signal pause_requested
signal career_end_requested(dossier: Dictionary)

const DOCKET_CARD_SCENE: PackedScene = preload("res://src/ui/desk/docket_card.tscn")
const EPIC_DOSSIER_SCENE: PackedScene = preload("res://src/ui/desk/epic_dossier_panel.tscn")
const DESK_STAGE_PATH: NodePath = ^"Scroll/Margin/Page/StageContainer/SubViewport/DeskStage"
const ASSIGNMENT_HAND_PATH: NodePath = ^"Scroll/Margin/Page/Columns/AssignmentColumn/AssignmentHand"
const ASSIGNMENT_SLOT_PATH: NodePath = ^"Scroll/Margin/Page/Columns/AssignmentColumn/AssignmentSlot"
const CHALLENGE_HAND_PATH: NodePath = ^"Scroll/Margin/Page/Columns/ChallengeColumn/ChallengeHand"
const CHALLENGE_SLOT_PATH: NodePath = ^"Scroll/Margin/Page/Columns/ChallengeColumn/ChallengeSlot"
const ACTIVE_EPIC_HAND_PATH: NodePath = ^"Scroll/Margin/Page/Columns/EpicColumn/ActiveEpicHand"
const STATUS_LABEL_PATH: NodePath = ^"Scroll/Margin/Page/StatusPanel/StatusLabel"
const CAREER_LABEL_PATH: NodePath = ^"Scroll/Margin/Page/Hud/CareerLabel"
const RESOURCE_LABEL_PATH: NodePath = ^"Scroll/Margin/Page/Hud/ResourceLabel"
const WORK_LOG_PATH: NodePath = ^"Scroll/Margin/Page/WorkLog"
const ADVANCE_PERIOD_PATH: NodePath = ^"Scroll/Margin/Page/Header/AdvancePeriod"
const ASSIGNMENT_COLUMN_PATH: NodePath = ^"Scroll/Margin/Page/Columns/AssignmentColumn"
const CHALLENGE_COLUMN_PATH: NodePath = ^"Scroll/Margin/Page/Columns/ChallengeColumn"
const EPIC_COLUMN_PATH: NodePath = ^"Scroll/Margin/Page/Columns/EpicColumn"
const MAP_VIEW_PATH: NodePath = ^"Scroll/Margin/Page/MapView"
const SKILLS_PANEL_PATH: NodePath = ^"Scroll/Margin/Page/SkillsPanel"
const INVENTORY_PANEL_PATH: NodePath = ^"Scroll/Margin/Page/InventoryPanel"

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

var _assignment_cards: Dictionary = {}
var _challenge_cards: Dictionary = {}
var _epic_cards: Dictionary = {}
var _selected_assignment_id: StringName = &""
var _selected_challenge_id: String = ""

@onready var _stage: DeskStageController = get_node(DESK_STAGE_PATH) as DeskStageController
@onready var _assignment_hand: CardHand = get_node(ASSIGNMENT_HAND_PATH) as CardHand
@onready var _assignment_slot: DocketCardSlot = get_node(ASSIGNMENT_SLOT_PATH) as DocketCardSlot
@onready var _assignment_empty_label: Label = (
	get_node(ASSIGNMENT_SLOT_PATH).get_node("AssignmentEmptyLabel") as Label
)
@onready var _challenge_hand: CardHand = get_node(CHALLENGE_HAND_PATH) as CardHand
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
@onready var _action_buttons: VBoxContainer = (
	get_node(ASSIGNMENT_COLUMN_PATH).get_node("AssignmentActions") as VBoxContainer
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


func _ready() -> void:
	_advance_period_button.pressed.connect(_on_advance_period_pressed)
	_pause_button.pressed.connect(func() -> void: pause_requested.emit())
	_map_toggle_button.pressed.connect(_on_map_toggle_pressed)
	_skills_toggle_button.pressed.connect(_on_skills_toggle_pressed)
	_inventory_toggle_button.pressed.connect(_on_inventory_toggle_pressed)
	_map_view.travel_requested.connect(_on_travel_requested)
	_assignment_slot.card_added.connect(_on_assignment_slot_card_added)
	_assignment_slot.card_removed.connect(_on_assignment_slot_card_removed)
	_assignment_slot.card_added.connect(
		func(_card: Card, _index: int) -> void: _assignment_empty_label.hide()
	)
	_assignment_slot.card_removed.connect(
		func(_card: Card, _index: int) -> void:
			if _assignment_slot.is_empty():
				_assignment_empty_label.show()
	)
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
	_assignment_hand.shape = LineShape.new()
	_challenge_hand.shape = LineShape.new()
	_challenge_archive.shape = LineShape.new()
	_active_epic_hand.shape = LineShape.new()
	_completed_epic_hand.shape = LineShape.new()
	_assignment_hand.card_move_duration = 0.18
	_challenge_hand.card_move_duration = 0.18
	_challenge_archive.card_move_duration = 0.18
	_active_epic_hand.card_move_duration = 0.18
	_completed_epic_hand.card_move_duration = 0.18
	_challenge_archive.cards_focusable = false
	_active_epic_hand.cards_focusable = false
	_completed_epic_hand.cards_focusable = false
	_assignment_slot.allow_swap = true
	_assignment_slot.card_move_duration = 0.16
	_challenge_slot.allow_swap = true
	_challenge_slot.card_move_duration = 0.16

	var dossier_node: Node = EPIC_DOSSIER_SCENE.instantiate()
	if dossier_node is EpicDossierPanel:
		_epic_dossier_panel = dossier_node
		add_child(_epic_dossier_panel)
		_epic_dossier_panel.return_requested.connect(_on_epic_dossier_return)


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
	):
		return false
	var skill_service: SkillAbilityService = _resolver.get_skill_ability_service()
	if not skill_service.state_changed.is_connected(_refresh_all):
		skill_service.state_changed.connect(_refresh_all)
	var campaign_id: String = str(_context["campaign_id"])
	var actor_id: String = str(_context["actor_id"])
	var current_location_id: String = _database._get_current_location(campaign_id, actor_id)
	if not _map_view.configure(
		_era, current_location_id, _route_overrides_with_inventory(campaign_id)
	):
		return false
	_assignment_cards.clear()
	_challenge_cards.clear()
	_epic_cards.clear()
	_selected_assignment_id = &""
	_selected_challenge_id = ""
	_refresh_all()
	_status_label.text = "The desk is ready. Select or drag a work card onto the review surface."
	_stage.focus_overview()
	return true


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
	return _find_button(_action_buttons, "AssignmentAction_%s" % action_id)


func get_challenge_option_button(option_id: String) -> Button:
	return _find_button(_challenge_buttons, "ChallengeOption_%s" % option_id)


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
	return overrides


func _on_map_toggle_pressed() -> void:
	_map_view.visible = not _map_view.visible
	_map_toggle_button.text = "Hide Map" if _map_view.visible else "Map / Travel"


func _on_skills_toggle_pressed() -> void:
	_skills_panel.visible = not _skills_panel.visible
	_skills_toggle_button.text = "Hide Skills" if _skills_panel.visible else "Skills & Abilities"
	if _map_view.visible:
		var campaign_id: String = str(_context["campaign_id"])
		var actor_id: String = str(_context["actor_id"])
		var current_location_id: String = _database._get_current_location(campaign_id, actor_id)
		_map_view.configure(_era, current_location_id, _route_overrides_with_inventory(campaign_id))


func _on_inventory_toggle_pressed() -> void:
	_inventory_panel.visible = not _inventory_panel.visible
	_inventory_toggle_button.text = (
		"Hide Satchel / Tool Drawer" if _inventory_panel.visible else "Satchel / Tool Drawer"
	)
	if _inventory_panel.visible:
		_inventory_panel.refresh()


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
	}
	var result: ResolutionResult = _resolver.resolve_travel(command)
	if not result.accepted:
		_status_label.text = result.message
		return
	var current_location_id: String = _database._get_current_location(campaign_id, actor_id)
	_map_view.set_current_location(current_location_id, _database._get_route_overrides(campaign_id))
	_refresh_all()
	_status_label.text = (
		"Travel completed. Current location: %s." % current_location_id.replace("_", " ")
	)
	_check_career_end()


func _refresh_all() -> void:
	_refresh_assignments()
	_refresh_challenges()
	_refresh_epics()
	_refresh_hud()
	_refresh_work_log()
	if _skills_panel != null:
		_skills_panel.refresh_state()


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
		data.subtitle = (
			str(definition.metadata.get("document_type", "record")).replace("_", " ").capitalize()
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
			"Opened at period %s" % str(row.get("created_tick", 0))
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
				_move_card(card, _challenge_hand, 0.0)
		else:
			card.undraggable = true
			if card.get_parent() != _challenge_archive:
				_move_card(card, _challenge_archive, 0.0)


func _refresh_epics() -> void:
	var rows: Array[Dictionary] = (
		_database
		. query(
			"""SELECT id, title, outcome, created_tick, state_json
		FROM epics WHERE campaign_id = ? AND actor_id = ?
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
		var completed_count: int = 0
		var active_stage: Dictionary = {}
		for stage_row: Dictionary in stage_rows:
			if str(stage_row.get("stage_status", "")) == "completed":
				completed_count += 1
			elif str(stage_row.get("stage_status", "")) == "active":
				var stage_value: Variant = JSON.parse_string(
					str(stage_row.get("stage_payload_json", "{}"))
				)
				if stage_value is Dictionary:
					active_stage = stage_value
		var outcome: String = str(row.get("outcome", "active"))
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
		data.progress = completed_count
		data.progress_total = stage_rows.size()
		data.footer = (
			"Stage %d of %d" % [mini(completed_count + 1, stage_rows.size()), stage_rows.size()]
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
	if _assignment_slot.get_card() != docket_card:
		var previous: Card = _assignment_slot.get_card()
		if previous != null:
			_move_card(previous, _assignment_hand, 0.0)
		_move_card(docket_card, _assignment_slot, 0.0)
	_stage.focus_assignment()


func _on_assignment_slot_card_added(card: Card, _index: int) -> void:
	if not card is DocketCard:
		return
	var docket_card: DocketCard = card
	var data_value: Variant = docket_card.card_data
	if not data_value is DocketCardData:
		return
	var data: DocketCardData = data_value
	_selected_assignment_id = data.definition_id
	_render_assignment_actions()
	_stage.focus_assignment()


func _on_assignment_slot_card_removed(card: Card, _index: int) -> void:
	var data_value: Variant = card.card_data
	if data_value is DocketCardData:
		var data: DocketCardData = data_value
		if data.definition_id == _selected_assignment_id:
			_selected_assignment_id = &""
			_clear_buttons(_action_buttons)


func _render_assignment_actions() -> void:
	_clear_buttons(_action_buttons)
	var preview: Dictionary = _resolver.preview_assignment_actions(
		str(_context["campaign_id"]),
		str(_context["career_id"]),
		str(_context["actor_id"]),
		_era.id,
		str(_context["institution_id"]),
		_selected_assignment_id
	)
	if not _as_bool(preview.get("ok", false)):
		_status_label.text = str(preview.get("message", "No actions are available."))
		return
	var actions_value: Variant = preview.get("actions", [])
	if not actions_value is Array:
		return
	for action_value: Variant in actions_value:
		if not action_value is Dictionary:
			continue
		var action: Dictionary = action_value
		var action_id: String = str(action.get("id", ""))
		var action_button: Button = Button.new()
		action_button.name = "AssignmentAction_%s" % action_id
		action_button.text = (
			"%s (+%s XP)" % [str(action.get("label", action_id)), str(action.get("xp_delta", 0))]
		)
		action_button.tooltip_text = str(action.get("consequence", action.get("reason", "")))
		if _as_bool(action.get("is_forged", false)):
			var exposure_risk: float = _as_float(action.get("exposure_risk", 0.0))
			action_button.tooltip_text += " Exposure risk: %d%%." % roundi(exposure_risk * 100.0)
		action_button.disabled = not _as_bool(action.get("available", false))
		action_button.pressed.connect(_on_assignment_action_pressed.bind(action_id))
		_action_buttons.add_child(action_button)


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
	}
	var result: ResolutionResult = _resolver.resolve_assignment(command)
	if not result.accepted:
		_status_label.text = result.message
		return
	var resolved_assignment_id: StringName = _selected_assignment_id
	var assignment_card: Card = _assignment_slot.get_card()
	if assignment_card != null:
		assignment_card.queue_free()
	_assignment_cards.erase(resolved_assignment_id)
	_selected_assignment_id = &""
	_clear_buttons(_action_buttons)
	_status_label.text = "The record is entered. Any resulting dispute is now on the docket."
	_refresh_all()
	_stage.focus_challenge()
	_check_career_end()


func _on_challenge_card_clicked(card: Card) -> void:
	if not card is DocketCard:
		return
	var docket_card: DocketCard = card
	var data_value: Variant = docket_card.card_data
	if not data_value is DocketCardData:
		return
	var data: DocketCardData = data_value
	if data.record_id.is_empty():
		return
	if _challenge_slot.get_card() != docket_card:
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
	_render_challenge_options()
	_stage.focus_challenge()


func _on_challenge_slot_card_removed(card: Card, _index: int) -> void:
	var data_value: Variant = card.card_data
	if data_value is DocketCardData:
		var data: DocketCardData = data_value
		if data.record_id == _selected_challenge_id:
			_selected_challenge_id = ""
			_clear_buttons(_challenge_buttons)


func _render_challenge_options() -> void:
	_clear_buttons(_challenge_buttons)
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
		return
	var challenge_card: Card = _challenge_slot.get_card()
	if challenge_card != null:
		_move_card(challenge_card, _challenge_archive, 0.0)
	_selected_challenge_id = ""
	_clear_buttons(_challenge_buttons)
	_status_label.text = "The dispute is resolved. Its longer consequences are now recorded."
	_refresh_all()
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
	_clear_buttons(_action_buttons)
	var reviewed_card: Card = _assignment_slot.get_card()
	if reviewed_card != null:
		reviewed_card.queue_free()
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
	var descendant_spawned_this_action: bool = false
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
	(
		career_end_requested
		. emit(
			{
				"status": status,
				"legacy": "\n".join(legacy_lines),
				"successor_actor_id": successor_actor_id,
				"successor_career_id": successor_career_id,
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
	var rank_index: int = _as_int(career.get("rank_value", 0))
	var rank_name: String = "Unranked"
	if rank_index >= 0 and rank_index < _career.ranks.size():
		rank_name = str(_career.ranks[rank_index].get("display_name", rank_name))
	_career_label.text = (
		"%s · %s · %s XP · Period %s"
		% [
			_career.display_name,
			rank_name,
			str(career.get("career_xp", 0)),
			str(
				_resolver.get_assignment_period(
					str(_context["campaign_id"]), str(_context["career_id"])
				)
			),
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


func _refresh_work_log() -> void:
	var rows: Array[Dictionary] = (
		_database
		. query(
			"""SELECT document_type, subject, outcome, consequence, created_tick, is_forged
		FROM work_records WHERE campaign_id = ?
		ORDER BY created_tick DESC, id DESC LIMIT 8;""",
			[str(_context["campaign_id"])]
		)
	)
	var lines: PackedStringArray = []
	for row: Dictionary in rows:
		var forged_marker: String = " · altered" if _as_int(row.get("is_forged", 0)) == 1 else ""
		(
			lines
			. append(
				(
					"[b]Period %s · %s[/b] — %s%s\n%s"
					% [
						str(row.get("created_tick", 0)),
						str(row.get("subject", row.get("document_type", "Record"))),
						str(row.get("outcome", "resolved")),
						forged_marker,
						str(row.get("consequence", "")),
					]
				)
			)
		)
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
