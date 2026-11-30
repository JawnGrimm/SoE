class_name DeskModalCoordinator
extends RefCounted

const ASSIGNMENT_DIALOGUE_SCENE: PackedScene = preload(
	"res://src/ui/desk/assignment_dialogue_modal.tscn"
)
const EPIC_DOSSIER_SCENE: PackedScene = preload("res://src/ui/desk/epic_dossier_panel.tscn")

var _desk: Node
var _resolver: ActionResolver
var _catalog: ContentCatalog
var _clock: SimClock
var _context: Dictionary = {}
var _database: CampaignDB
var _era: EraDef
var _stage: DeskStageController
var _status_label: Label
var _inventory_panel: InventoryPanel
var _challenge_archive: CardHand
var _challenge_buttons: VBoxContainer
var _challenge_column: VBoxContainer
var _challenge_hand: CardHand
var _challenge_slot: DocketCardSlot
var _epic_dossier_panel: EpicDossierPanel
var _assignment_dialogue_modal: AssignmentDialogueModal
var _challenge_dialogue_modal: AssignmentDialogueModal


func configure(desk: Node) -> void:
	_desk = desk
	var resolver_value: Variant = desk.get("_resolver")
	_resolver = resolver_value if resolver_value is ActionResolver else null
	var catalog_value: Variant = desk.get("_catalog")
	_catalog = catalog_value if catalog_value is ContentCatalog else null
	var clock_value: Variant = desk.get("_clock")
	_clock = clock_value if clock_value is SimClock else null
	var context_value: Variant = desk.get("_context")
	_context = context_value if context_value is Dictionary else {}
	var database_value: Variant = desk.get("_database")
	_database = database_value if database_value is CampaignDB else null
	var era_value: Variant = desk.get("_era")
	_era = era_value if era_value is EraDef else null
	var stage_value: Variant = desk.get("_stage")
	_stage = stage_value if stage_value is DeskStageController else null
	var status_value: Variant = desk.get("_status_label")
	_status_label = status_value if status_value is Label else null
	var inventory_value: Variant = desk.get("_inventory_panel")
	_inventory_panel = inventory_value if inventory_value is InventoryPanel else null
	var archive_value: Variant = desk.get("_challenge_archive")
	_challenge_archive = archive_value if archive_value is CardHand else null
	var buttons_value: Variant = desk.get("_challenge_buttons")
	_challenge_buttons = buttons_value if buttons_value is VBoxContainer else null
	var column_value: Variant = desk.get("_challenge_column")
	_challenge_column = column_value if column_value is VBoxContainer else null
	var hand_value: Variant = desk.get("_challenge_hand")
	_challenge_hand = hand_value if hand_value is CardHand else null
	var slot_value: Variant = desk.get("_challenge_slot")
	_challenge_slot = slot_value if slot_value is DocketCardSlot else null
	var dossier_value: Variant = desk.get("_epic_dossier_panel")
	_epic_dossier_panel = dossier_value if dossier_value is EpicDossierPanel else null
	var assignment_modal_value: Variant = desk.get("_assignment_dialogue_modal")
	_assignment_dialogue_modal = (
		assignment_modal_value if assignment_modal_value is AssignmentDialogueModal else null
	)
	var challenge_modal_value: Variant = desk.get("_challenge_dialogue_modal")
	_challenge_dialogue_modal = (
		challenge_modal_value if challenge_modal_value is AssignmentDialogueModal else null
	)


func _open_assignment_dialogue(assignment: AssignmentDef, open_file: Dictionary = {}) -> void:
	_close_assignment_dialogue()
	_desk.set("_selected_assignment_id", assignment.id)
	_desk.set("_selected_open_file_id", str(open_file.get("file_id", "")))
	var preview: Dictionary = _resolver.preview_assignment_actions(
		str(_context["campaign_id"]),
		str(_context["career_id"]),
		str(_context["actor_id"]),
		_era.id,
		str(_context["institution_id"]),
		assignment.id,
		str(_desk.get("_selected_open_file_id"))
	)
	if not ActionValue.to_bool(_desk.call("_as_bool", preview.get("ok", false))):
		_status_label.text = str(preview.get("message", "No actions are available."))
		_desk.set("_selected_assignment_id", &"")
		return
	var modal_node: Node = ASSIGNMENT_DIALOGUE_SCENE.instantiate()
	if not modal_node is AssignmentDialogueModal:
		if modal_node != null:
			modal_node.free()
		_status_label.text = "The petitioner record could not be opened."
		_desk.set("_selected_assignment_id", &"")
		return
	_assignment_dialogue_modal = modal_node
	_desk.set("_assignment_dialogue_modal", _assignment_dialogue_modal)
	_desk.add_child(_assignment_dialogue_modal)
	if not _assignment_dialogue_modal.configure(assignment, preview, open_file):
		_close_assignment_dialogue()
		_status_label.text = "This petition is missing its authored dialogue or tablet record."
		_desk.set("_selected_assignment_id", &"")
		return
	_assignment_dialogue_modal.action_selected.connect(_on_assignment_action_pressed)
	_assignment_dialogue_modal.dismissed.connect(
		_on_assignment_dialogue_dismissed.bind(_assignment_dialogue_modal)
	)


func _on_assignment_dialogue_dismissed(modal: AssignmentDialogueModal) -> void:
	if _assignment_dialogue_modal == modal:
		_assignment_dialogue_modal = null
		_desk.set("_assignment_dialogue_modal", null)
	_desk.set("_selected_assignment_id", &"")
	_desk.set("_selected_open_file_id", "")
	_stage.focus_overview()


func _close_assignment_dialogue() -> void:
	if is_instance_valid(_assignment_dialogue_modal):
		var modal: AssignmentDialogueModal = _assignment_dialogue_modal
		_assignment_dialogue_modal = null
		_desk.set("_assignment_dialogue_modal", null)
		modal.close_dialogue()


func _on_assignment_action_pressed(action_id: String) -> void:
	var selected_assignment_id: StringName = StringName(str(_desk.get("_selected_assignment_id")))
	var assignment: AssignmentDef = _catalog.assignments.get(selected_assignment_id)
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
		"open_file_id": _desk.get("_selected_open_file_id"),
	}
	var result: ResolutionResult = _resolver.resolve_assignment(command)
	if not result.accepted:
		if ActionValue.to_bool(assignment.metadata.get("dynamic_slip", false)):
			print(
				"PR34 dynamic resolve rejected: id=", assignment.id,
				" action=", action_id,
				" message=", result.message
			)
		if is_instance_valid(_assignment_dialogue_modal):
			_assignment_dialogue_modal.show_message(result.message)
		_status_label.text = result.message
		return
	_close_assignment_dialogue()
	_desk.set("_selected_assignment_id", &"")
	_desk.set("_selected_open_file_id", "")
	_status_label.text = "The record is entered. A receipt is issued to the petitioner."
	(
		_desk
		. call(
			"_refresh_all",
		)
	)
	if _inventory_panel.visible:
		_inventory_panel.refresh()
	_desk.call("_maybe_start_pending_nabu_milestone")
	_stage.focus_challenge()
	_desk.call("_check_career_end")


func _on_challenge_card_clicked(card: Card) -> void:
	if not card is DocketCard:
		return
	var clicked_card: DocketCard = card
	var clicked_data_value: Variant = clicked_card.card_data
	if not clicked_data_value is DocketCardData:
		return
	var clicked_data: DocketCardData = clicked_data_value
	var status_map_value: Variant = _desk.get("_challenge_status_by_id")
	var status_by_id: Dictionary = status_map_value if status_map_value is Dictionary else {}
	if str(status_by_id.get(clicked_data.record_id, "")) != "open":
		_desk.call("_refresh_challenges")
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
		_desk.call("_set_child_control_visible", _challenge_column, "ChallengeReviewHeading", true)
		var previous: Card = _challenge_slot.get_card()
		if previous != null:
			_desk.call("_move_card", previous, _challenge_hand, 0.0)
		_desk.call("_move_card", docket_card, _challenge_slot, 0.0)
	_stage.focus_challenge()


func _on_challenge_slot_card_added(card: Card, _index: int) -> void:
	var data_value: Variant = card.card_data
	if not data_value is DocketCardData:
		return
	var data: DocketCardData = data_value
	_desk.set("_selected_challenge_id", data.record_id)
	_challenge_slot.show()
	_desk.call("_set_child_control_visible", _challenge_column, "ChallengeReviewHeading", true)
	_render_challenge_options()
	_stage.focus_challenge()


func _on_challenge_slot_card_removed(card: Card, _index: int) -> void:
	var data_value: Variant = card.card_data
	if data_value is DocketCardData:
		var data: DocketCardData = data_value
		if data.record_id == str(_desk.get("_selected_challenge_id")):
			_desk.set("_selected_challenge_id", "")
			_challenge_slot.hide()
			_desk.call(
				"_set_child_control_visible", _challenge_column, "ChallengeReviewHeading", false
			)
			_close_challenge_dialogue()
			_desk.call("_clear_buttons", _challenge_buttons)


func _render_challenge_options() -> void:
	_desk.call("_clear_buttons", _challenge_buttons)
	_close_challenge_dialogue()
	var preview: Dictionary = _resolver.preview_challenge_options(
		str(_context["campaign_id"]),
		str(_desk.get("_selected_challenge_id")),
		str(_context["career_id"]),
		str(_context["actor_id"]),
		_era.id
	)
	if not ActionValue.to_bool(_desk.call("_as_bool", preview.get("ok", false))):
		_status_label.text = str(preview.get("message", "No resolutions are available."))
		return
	var encounter: Dictionary = _resolver.get_challenge_encounter(
		str(_context["campaign_id"]), str(_desk.get("_selected_challenge_id"))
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
		_desk.set("_challenge_dialogue_modal", _challenge_dialogue_modal)
		_desk.add_child(_challenge_dialogue_modal)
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
		option_button.disabled = not ActionValue.to_bool(
			_desk.call("_as_bool", option.get("available", false))
		)
		option_button.pressed.connect(_on_challenge_option_pressed.bind(option_id))
		_challenge_buttons.add_child(option_button)


func _on_challenge_dialogue_dismissed(modal: AssignmentDialogueModal) -> void:
	if _challenge_dialogue_modal == modal:
		_challenge_dialogue_modal = null
		_desk.set("_challenge_dialogue_modal", null)
	_stage.focus_challenge()


func _close_challenge_dialogue() -> void:
	if is_instance_valid(_challenge_dialogue_modal):
		var modal: AssignmentDialogueModal = _challenge_dialogue_modal
		_challenge_dialogue_modal = null
		_desk.set("_challenge_dialogue_modal", null)
		modal.close_dialogue()


func _on_challenge_option_pressed(option_id: String) -> void:
	var command: ActionCommand = ActionCommand.new()
	var selected_challenge_id: String = str(_desk.get("_selected_challenge_id"))
	command.command_id = "desk-challenge-%s-%d" % [selected_challenge_id, _clock.tick]
	command.actor_id = str(_context["actor_id"])
	command.action_type = &"resolve_challenge"
	command.issued_tick = _clock.tick
	command.payload = {
		"campaign_id": str(_context["campaign_id"]),
		"career_id": str(_context["career_id"]),
		"challenge_id": str(_desk.get("_selected_challenge_id")),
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
		_desk.call("_move_card", challenge_card, _challenge_archive, 0.0)
	_desk.set("_selected_challenge_id", "")
	_desk.call("_clear_buttons", _challenge_buttons)
	_status_label.text = "The dispute is resolved. Its longer consequences are now recorded."
	(
		_desk
		. call(
			"_refresh_all",
		)
	)
	(
		_desk
		. call(
			"_maybe_start_pending_nabu_milestone",
		)
	)
	_stage.focus_epic()
	(
		_desk
		. call(
			"_check_career_end",
		)
	)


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
		ActionValue.to_float(_desk.call("_as_float", grain_rows[0].get("quantity", 0.0)))
		if not grain_rows.is_empty()
		else 0.0
	)
	var count_rows: Array[Dictionary] = _database.query(
		"SELECT COUNT(*) AS count FROM work_records WHERE campaign_id = ?;", [campaign_id]
	)
	var record_count: int = (
		ActionValue.to_int(_desk.call("_as_int", count_rows[0].get("count", 0)))
		if not count_rows.is_empty()
		else 0
	)
	pressures.append(
		(
			"Current period: %d"
			% _resolver.get_assignment_period(campaign_id, str(_context["career_id"]))
		)
	)
	pressures.append(
		"Current grain reserves: %s" % str(_desk.call("_format_quantity", grain_quantity))
	)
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
