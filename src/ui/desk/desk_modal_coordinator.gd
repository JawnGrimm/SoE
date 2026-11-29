class_name DeskModalCoordinator
extends RefCounted

const ASSIGNMENT_DIALOGUE_SCENE: PackedScene = preload(
	"res://src/ui/desk/assignment_dialogue_modal.tscn"
)
const EPIC_DOSSIER_SCENE: PackedScene = preload("res://src/ui/desk/epic_dossier_panel.tscn")

var _desk: Variant


@warning_ignore("unsafe_method_access")
func configure(desk: Variant) -> void:
	_desk = desk


@warning_ignore("unsafe_method_access")
func _open_assignment_dialogue(assignment: AssignmentDef, open_file: Dictionary = {}) -> void:
	_close_assignment_dialogue()
	_desk._selected_assignment_id = assignment.id
	_desk._selected_open_file_id = str(open_file.get("file_id", ""))
	var preview: Dictionary = _desk._resolver.preview_assignment_actions(
		str(_desk._context["campaign_id"]),
		str(_desk._context["career_id"]),
		str(_desk._context["actor_id"]),
		_desk._era.id,
		str(_desk._context["institution_id"]),
		assignment.id,
		_desk._selected_open_file_id
	)
	if not _desk._as_bool(preview.get("ok", false)):
		_desk._status_label.text = str(preview.get("message", "No actions are available."))
		_desk._selected_assignment_id = &""
		return
	var modal_node: Node = ASSIGNMENT_DIALOGUE_SCENE.instantiate()
	if not modal_node is AssignmentDialogueModal:
		if modal_node != null:
			modal_node.free()
		_desk._status_label.text = "The petitioner record could not be opened."
		_desk._selected_assignment_id = &""
		return
	_desk._assignment_dialogue_modal = modal_node
	_desk.add_child(_desk._assignment_dialogue_modal)
	if not _desk._assignment_dialogue_modal.configure(assignment, preview, open_file):
		_close_assignment_dialogue()
		_desk._status_label.text = "This petition is missing its authored dialogue or tablet record."
		_desk._selected_assignment_id = &""
		return
	_desk._assignment_dialogue_modal.action_selected.connect(_on_assignment_action_pressed)
	_desk._assignment_dialogue_modal.dismissed.connect(
		_on_assignment_dialogue_dismissed.bind(_desk._assignment_dialogue_modal)
	)


@warning_ignore("unsafe_method_access")
func _on_assignment_dialogue_dismissed(modal: AssignmentDialogueModal) -> void:
	if _desk._assignment_dialogue_modal == modal:
		_desk._assignment_dialogue_modal = null
	_desk._selected_assignment_id = &""
	_desk._selected_open_file_id = ""
	_desk._stage.focus_overview()


@warning_ignore("unsafe_method_access")
func _close_assignment_dialogue() -> void:
	if is_instance_valid(_desk._assignment_dialogue_modal):
		var modal: AssignmentDialogueModal = _desk._assignment_dialogue_modal
		_desk._assignment_dialogue_modal = null
		modal.close_dialogue()


@warning_ignore("unsafe_method_access")
func _on_assignment_action_pressed(action_id: String) -> void:
	var assignment: AssignmentDef = _desk._catalog.assignments.get(_desk._selected_assignment_id)
	if assignment == null:
		return
	var command: ActionCommand = ActionCommand.new()
	command.command_id = "desk-work-%s-%d" % [str(_desk._context["campaign_id"]), _desk._clock.tick]
	command.actor_id = str(_desk._context["actor_id"])
	command.action_type = &"resolve_assignment"
	command.issued_tick = _desk._clock.tick
	command.payload = {
		"campaign_id": str(_desk._context["campaign_id"]),
		"career_id": str(_desk._context["career_id"]),
		"assignment_id": str(assignment.id),
		"era_id": str(_desk._era.id),
		"institution_id": str(_desk._context["institution_id"]),
		"action_type": action_id,
		"is_forged": action_id == "forge",
		"has_authority": false,
		"document_type": str(assignment.metadata.get("document_type", "record")),
		"subject": assignment.display_name,
		"margin_id": _desk._assignment_dialogue_modal.get_selected_margin_id(),
		"open_file_id": _desk._selected_open_file_id,
	}
	var result: ResolutionResult = _desk._resolver.resolve_assignment(command)
	if not result.accepted:
		if is_instance_valid(_desk._assignment_dialogue_modal):
			_desk._assignment_dialogue_modal.show_message(result.message)
		_desk._status_label.text = result.message
		return
	_close_assignment_dialogue()
	_desk._selected_assignment_id = &""
	_desk._selected_open_file_id = ""
	_desk._status_label.text = "The record is entered. A receipt is issued to the petitioner."
	_desk._refresh_all()
	if _desk._inventory_panel.visible:
		_desk._inventory_panel.refresh()
	_desk._maybe_start_pending_nabu_milestone()
	_desk._stage.focus_challenge()
	_desk._check_career_end()


@warning_ignore("unsafe_method_access")
func _on_challenge_card_clicked(card: Card) -> void:
	if not card is DocketCard:
		return
	var clicked_card: DocketCard = card
	var clicked_data_value: Variant = clicked_card.card_data
	if not clicked_data_value is DocketCardData:
		return
	var clicked_data: DocketCardData = clicked_data_value
	var status_rows: Array[Dictionary] = _desk._database.query(
		"SELECT status FROM challenges WHERE campaign_id = ? AND id = ?;",
		[str(_desk._context["campaign_id"]), clicked_data.record_id]
	)
	if status_rows.is_empty() or str(status_rows[0].get("status", "")) != "open":
		_desk._refresh_challenges()
		return
	var docket_card: DocketCard = card
	var data_value: Variant = docket_card.card_data
	if not data_value is DocketCardData:
		return
	var data: DocketCardData = data_value
	if data.record_id.is_empty():
		return
	if _desk._challenge_slot.get_card() != docket_card:
		_desk._challenge_slot.show()
		_desk._set_child_control_visible(_desk._challenge_column, "ChallengeReviewHeading", true)
		var previous: Card = _desk._challenge_slot.get_card()
		if previous != null:
			_desk._move_card(previous, _desk._challenge_hand, 0.0)
		_desk._move_card(docket_card, _desk._challenge_slot, 0.0)
	_desk._stage.focus_challenge()


@warning_ignore("unsafe_method_access")
func _on_challenge_slot_card_added(card: Card, _index: int) -> void:
	var data_value: Variant = card.card_data
	if not data_value is DocketCardData:
		return
	var data: DocketCardData = data_value
	_desk._selected_challenge_id = data.record_id
	_desk._challenge_slot.show()
	_desk._set_child_control_visible(_desk._challenge_column, "ChallengeReviewHeading", true)
	_render_challenge_options()
	_desk._stage.focus_challenge()


@warning_ignore("unsafe_method_access")
func _on_challenge_slot_card_removed(card: Card, _index: int) -> void:
	var data_value: Variant = card.card_data
	if data_value is DocketCardData:
		var data: DocketCardData = data_value
		if data.record_id == _desk._selected_challenge_id:
			_desk._selected_challenge_id = ""
			_desk._challenge_slot.hide()
			_desk._set_child_control_visible(_desk._challenge_column, "ChallengeReviewHeading", false)
			_close_challenge_dialogue()
			_desk._clear_buttons(_desk._challenge_buttons)


@warning_ignore("unsafe_method_access")
func _render_challenge_options() -> void:
	_desk._clear_buttons(_desk._challenge_buttons)
	_close_challenge_dialogue()
	var preview: Dictionary = _desk._resolver.preview_challenge_options(
		str(_desk._context["campaign_id"]),
		_desk._selected_challenge_id,
		str(_desk._context["career_id"]),
		str(_desk._context["actor_id"]),
		_desk._era.id
	)
	if not _desk._as_bool(preview.get("ok", false)):
		_desk._status_label.text = str(preview.get("message", "No resolutions are available."))
		return
	var encounter: Dictionary = _desk._resolver.get_challenge_encounter(
		str(_desk._context["campaign_id"]), _desk._selected_challenge_id
	)
	if not encounter.is_empty():
		var definition_id: StringName = StringName(
			str(encounter.get("challenge_definition_id", ""))
		)
		var definition: ChallengeDef = _desk._catalog.challenges.get(definition_id)
		if definition == null:
			_desk._status_label.text = "The authored challenge definition could not be loaded."
			return
		var modal_node: Node = ASSIGNMENT_DIALOGUE_SCENE.instantiate()
		if not modal_node is AssignmentDialogueModal:
			if modal_node != null:
				modal_node.free()
			_desk._status_label.text = "The audit dialogue could not be opened."
			return
		_desk._challenge_dialogue_modal = modal_node
		_desk.add_child(_desk._challenge_dialogue_modal)
		if not _desk._challenge_dialogue_modal.configure_challenge(definition, encounter, preview):
			_close_challenge_dialogue()
			_desk._status_label.text = "The personalized audit encounter is incomplete."
			return
		_desk._challenge_dialogue_modal.action_selected.connect(_on_challenge_option_pressed)
		_desk._challenge_dialogue_modal.dismissed.connect(
			_on_challenge_dialogue_dismissed.bind(_desk._challenge_dialogue_modal)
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
		option_button.disabled = not _desk._as_bool(option.get("available", false))
		option_button.pressed.connect(_on_challenge_option_pressed.bind(option_id))
		_desk._challenge_buttons.add_child(option_button)


@warning_ignore("unsafe_method_access")
func _on_challenge_dialogue_dismissed(modal: AssignmentDialogueModal) -> void:
	if _desk._challenge_dialogue_modal == modal:
		_desk._challenge_dialogue_modal = null
	_desk._stage.focus_challenge()


@warning_ignore("unsafe_method_access")
func _close_challenge_dialogue() -> void:
	if is_instance_valid(_desk._challenge_dialogue_modal):
		var modal: AssignmentDialogueModal = _desk._challenge_dialogue_modal
		_desk._challenge_dialogue_modal = null
		modal.close_dialogue()


@warning_ignore("unsafe_method_access")
func _on_challenge_option_pressed(option_id: String) -> void:
	var command: ActionCommand = ActionCommand.new()
	command.command_id = "desk-challenge-%s-%d" % [_desk._selected_challenge_id, _desk._clock.tick]
	command.actor_id = str(_desk._context["actor_id"])
	command.action_type = &"resolve_challenge"
	command.issued_tick = _desk._clock.tick
	command.payload = {
		"campaign_id": str(_desk._context["campaign_id"]),
		"career_id": str(_desk._context["career_id"]),
		"challenge_id": _desk._selected_challenge_id,
		"option_id": option_id,
		"era_id": str(_desk._era.id),
	}
	var result: ResolutionResult = _desk._resolver.resolve_challenge(command)
	if not result.accepted:
		_desk._status_label.text = result.message
		if is_instance_valid(_desk._challenge_dialogue_modal):
			_desk._challenge_dialogue_modal.show_message(result.message)
		return
	_close_challenge_dialogue()
	var challenge_card: Card = _desk._challenge_slot.get_card()
	if challenge_card != null:
		_desk._move_card(challenge_card, _desk._challenge_archive, 0.0)
	_desk._selected_challenge_id = ""
	_desk._clear_buttons(_desk._challenge_buttons)
	_desk._status_label.text = "The dispute is resolved. Its longer consequences are now recorded."
	_desk._refresh_all()
	_desk._maybe_start_pending_nabu_milestone()
	_desk._stage.focus_epic()
	_desk._check_career_end()


@warning_ignore("unsafe_method_access")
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


@warning_ignore("unsafe_method_access")
func _open_epic_dossier(epic_id: String) -> void:
	var campaign_id: String = str(_desk._context["campaign_id"])
	var epic_rows: Array[Dictionary] = _desk._database.query(
		"SELECT title, state_json FROM epics WHERE campaign_id = ? AND id = ?;",
		[campaign_id, epic_id]
	)
	if epic_rows.is_empty() or _desk._epic_dossier_panel == null:
		return
	var state_value: Variant = JSON.parse_string(str(epic_rows[0].get("state_json", "{}")))
	var state: Dictionary = state_value if state_value is Dictionary else {}
	var definition_id: StringName = StringName(str(state.get("definition_id", "")))
	var definition: EpicDef = _desk._catalog.epics.get(definition_id)
	if definition == null:
		return
	var stage_rows: Array[Dictionary] = (
		_desk._database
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
		_desk._database
		. query(
			"""SELECT quantity FROM institutional_resources
		WHERE campaign_id = ? AND institution_id = ? AND resource_key = 'grain';""",
			[campaign_id, str(_desk._context["institution_id"])]
		)
	)
	var grain_quantity: float = (
		_desk._as_float(grain_rows[0].get("quantity", 0.0)) if not grain_rows.is_empty() else 0.0
	)
	var count_rows: Array[Dictionary] = _desk._database.query(
		"SELECT COUNT(*) AS count FROM work_records WHERE campaign_id = ?;", [campaign_id]
	)
	var record_count: int = (
		_desk._as_int(count_rows[0].get("count", 0)) if not count_rows.is_empty() else 0
	)
	pressures.append(
		(
			"Current period: %d"
			% _desk._resolver.get_assignment_period(campaign_id, str(_desk._context["career_id"]))
		)
	)
	pressures.append("Current grain reserves: %s" % _desk._format_quantity(grain_quantity))
	pressures.append("Accumulated work records: %d" % record_count)
	if history.is_empty():
		history.append(
			"No stage has yet been completed. The institution's history is still being written."
		)
	(
		_desk._epic_dossier_panel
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
	_desk._stage.focus_epic()
	_desk._epic_dossier_panel.show()


@warning_ignore("unsafe_method_access")
func _on_epic_dossier_return() -> void:
	if _desk._epic_dossier_panel != null:
		_desk._epic_dossier_panel.hide()
	_desk._stage.focus_overview()
