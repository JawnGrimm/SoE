class_name OpenFilesDrawerHelper
extends RefCounted

const OPEN_FILE_DIALOGUE_BALLOON_SCENE: String = "res://src/ui/dialogue/soe_dialogue_balloon.tscn"

var _desk: Variant


@warning_ignore("unsafe_method_access")
func configure(desk: Variant) -> void:
	_desk = desk


@warning_ignore("unsafe_method_access")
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
	_desk._open_files_panel.add_theme_stylebox_override("panel", panel_style)
	var heading: Label = (
		_desk._open_files_panel.get_node("OpenFilesMargin/OpenFilesContent/OpenFilesHeading") as Label
	)
	heading.add_theme_color_override("font_color", Color("#D8B98E"))


@warning_ignore("unsafe_method_access")
func _clear_open_file_rows() -> void:
	_desk._open_file_beat_buttons.clear()
	_desk._open_file_final_buttons.clear()
	if _desk._open_files_list == null:
		return
	for child: Node in _desk._open_files_list.get_children():
		_desk._open_files_list.remove_child(child)
		child.queue_free()


@warning_ignore("unsafe_method_access")
func _refresh_open_files() -> void:
	if _desk._resolver == null or _desk._open_files_list == null:
		return
	_clear_open_file_rows()
	var service: OpenFileService = _desk._resolver.get_open_file_service()
	var campaign_id: String = str(_desk._context.get("campaign_id", ""))
	var career_id: String = str(_desk._context.get("career_id", ""))
	var open_files: Array[Dictionary] = service.get_open_files(campaign_id, career_id)
	if open_files.is_empty():
		var empty_label := Label.new()
		empty_label.name = "NoOpenFiles"
		empty_label.text = "No active Errands or Commissions."
		empty_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_desk._open_files_list.add_child(empty_label)
		return
	for open_file: Dictionary in open_files:
		var assignment_id: StringName = StringName(str(open_file.get("assignment_id", "")))
		var assignment: AssignmentDef = _desk._catalog.assignments.get(assignment_id)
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
				var context: Dictionary = _desk._resolver._context_builder.build_context(
					campaign_id,
					career_id,
					_desk._era.id,
					str(_desk._context["actor_id"]),
					str(_desk._context["institution_id"])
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
					not can_work or is_instance_valid(_desk._open_file_dialogue_balloon)
				)
				work_button.tooltip_text = reason
				work_button.pressed.connect(
					_on_open_file_work_beat_pressed.bind(file_id, assignment_id, beat_id)
				)
				_desk._open_file_beat_buttons["%s::%s" % [file_id, beat_id]] = work_button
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
		_desk._open_file_final_buttons[file_id] = final_button
		_desk._open_files_list.add_child(file_panel)


# gdlint: disable=max-returns
@warning_ignore("unsafe_method_access")
func _on_open_file_work_beat_pressed(
	file_id: String, assignment_id: StringName, beat_id: String
) -> void:
	if is_instance_valid(_desk._open_file_dialogue_balloon):
		_desk._status_label.text = "Finish the current conversation before starting another beat."
		return
	var service: OpenFileService = _desk._resolver.get_open_file_service()
	var open_file: Dictionary = service.get_open_file(
		str(_desk._context["campaign_id"]), str(_desk._context["career_id"]), assignment_id, file_id
	)
	var assignment: AssignmentDef = _desk._catalog.assignments.get(assignment_id)
	if open_file.is_empty() or assignment == null:
		_desk._status_label.text = "That Open File is no longer active."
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
	var context: Dictionary = _desk._resolver._context_builder.build_context(
		str(_desk._context["campaign_id"]),
		str(_desk._context["career_id"]),
		_desk._era.id,
		str(_desk._context["actor_id"]),
		str(_desk._context["institution_id"])
	)
	if (
		str(context.get("current_location_id", "")) in ["outer_village", "marsh_reed_post"]
		and not is_instance_valid(_desk._open_file_dialogue_balloon)
	):
		_maybe_start_marshland_encounter()
		if is_instance_valid(_desk._open_file_dialogue_balloon):
			return
	var gate: Dictionary = service.can_complete_beat(
		str(_desk._context["campaign_id"]),
		str(_desk._context["career_id"]),
		assignment_id,
		beat_id,
		context,
		file_id
	)
	if not ActionValue.to_bool(gate.get("ok", false)):
		_desk._status_label.text = str(gate.get("reason", "This beat is locked."))
		_refresh_open_files()
		return
	if str(beat.get("beat_kind", "inspect")) == "dialogue":
		_start_open_file_dialogue(file_id, assignment, beat, open_file, context)
		return
	if not service.complete_beat(
		str(_desk._context["campaign_id"]),
		str(_desk._context["career_id"]),
		assignment_id,
		beat_id,
		context,
		file_id
	):
		_desk._status_label.text = "The inspection could not be recorded."
		return
	_desk._status_label.text = "Beat completed: %s." % str(beat.get("label", beat_id))
	_refresh_open_files()


@warning_ignore("unsafe_method_access")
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
		_desk._status_label.text = "The authored dialogue beat could not be loaded: %s" % dialogue_path
		return
	context = _desk._resolver.get_open_file_service().add_context_fields(context, open_file)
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
		_desk._status_label.text = "Dialogue Manager could not create the SoE balloon."
		return
	_desk._open_file_dialogue_state = state
	_desk._open_file_dialogue_balloon = balloon_node
	_desk._open_file_dialogue_balloon.finished.connect(
		_on_open_file_dialogue_finished.bind(_desk._open_file_dialogue_balloon)
	)
	_desk._status_label.text = "Working beat: %s." % str(beat.get("label", ""))


@warning_ignore("unsafe_method_access")
func _complete_open_file_dialogue_beat(
	file_id: String, assignment_id: StringName, beat_id: String
) -> bool:
	if not _desk.is_inside_tree() or _desk._resolver == null:
		return false
	var context: Dictionary = _desk._resolver._context_builder.build_context(
		str(_desk._context["campaign_id"]),
		str(_desk._context["career_id"]),
		_desk._era.id,
		str(_desk._context["actor_id"]),
		str(_desk._context["institution_id"])
	)
	return _desk._resolver.get_open_file_service().complete_beat(
		str(_desk._context["campaign_id"]),
		str(_desk._context["career_id"]),
		assignment_id,
		beat_id,
		context,
		file_id
	)


@warning_ignore("unsafe_method_access")
func _show_narrative_dialogue(
	dialogue_path: String, context: Dictionary, callback: Callable, status_message: String
) -> bool:
	if is_instance_valid(_desk._open_file_dialogue_balloon):
		return false
	var dialogue_resource: DialogueResource = load(dialogue_path) as DialogueResource
	if dialogue_resource == null:
		_desk._status_label.text = "The authored conversation could not be loaded: %s" % dialogue_path
		return false
	var state := OpenFileDialogueState.new()
	state.configure(context, callback)
	var balloon_node: Node = DialogueManager.show_dialogue_balloon_scene(
		OPEN_FILE_DIALOGUE_BALLOON_SCENE, dialogue_resource, "start", [state]
	)
	if not balloon_node is SoeDialogueBalloon:
		if balloon_node != null:
			balloon_node.queue_free()
		_desk._status_label.text = "Dialogue Manager could not create the SoE balloon."
		return false
	var typed_balloon: SoeDialogueBalloon = balloon_node as SoeDialogueBalloon
	_desk._open_file_dialogue_state = state
	_desk._open_file_dialogue_balloon = typed_balloon
	typed_balloon.finished.connect(_on_open_file_dialogue_finished.bind(typed_balloon))
	_desk._status_label.text = status_message
	return true


@warning_ignore("unsafe_method_access")
func _maybe_start_nabu_onboarding() -> void:
	if (
		_desk._resolver == null
		or _desk._era == null
		or is_instance_valid(_desk._open_file_dialogue_balloon)
	):
		return
	var assignment_id: StringName = StringName(
		str(_desk._era.metadata.get("onboarding_assignment_id", ""))
	)
	if assignment_id.is_empty():
		return
	var career: Dictionary = _desk._career_engine.get_career(
		str(_desk._context["campaign_id"]), str(_desk._context["career_id"])
	)
	var career_state: Dictionary = ActionValue.to_dictionary(career.get("career_state", {}))
	if (
		ActionValue.to_bool(career_state.get("nabu_onboarding_seen", false))
		or ActionValue.to_bool(career_state.get("nabu_onboarding_completed", false))
	):
		return
	var service: OpenFileService = _desk._resolver.get_open_file_service()
	var open_file: Dictionary = service.get_open_file(
		str(_desk._context["campaign_id"]), str(_desk._context["career_id"]), assignment_id
	)
	if open_file.is_empty():
		return
	_on_open_file_work_beat_pressed(str(open_file.get("file_id", "")), assignment_id, "arrival")


@warning_ignore("unsafe_method_access")
func _maybe_start_pending_nabu_milestone() -> void:
	if (
		_desk._resolver == null
		or _desk._era == null
		or is_instance_valid(_desk._open_file_dialogue_balloon)
	):
		return
	var campaign_id: String = str(_desk._context["campaign_id"])
	var career_id: String = str(_desk._context["career_id"])
	var career: Dictionary = _desk._career_engine.get_career(campaign_id, career_id)
	var career_state: Dictionary = ActionValue.to_dictionary(career.get("career_state", {}))
	var milestone_id: String = str(career_state.get("pending_nabu_milestone", ""))
	if milestone_id.is_empty():
		var queued_value: Variant = career_state.get("pending_nabu_milestones", [])
		var queued: Array = queued_value if queued_value is Array else []
		if queued.is_empty():
			return
		milestone_id = str(queued[0])
	var dialogue_path: String = str(
		_desk._era.metadata.get("mentor_milestone_dialogue_path", "")
	)
	if dialogue_path.is_empty():
		return
	var context: Dictionary = _desk._build_travel_context()
	context["mentor_milestone_kind"] = milestone_id
	_show_narrative_dialogue(
		dialogue_path,
		context,
		Callable(self, "_acknowledge_nabu_milestone").bind(milestone_id),
		"Nabu has come to speak with you about a career milestone."
	)



@warning_ignore("unsafe_method_access")
func _acknowledge_nabu_milestone(milestone_id: String) -> bool:
	return _desk._career_engine.acknowledge_nabu_milestone(
		str(_desk._context["campaign_id"]), str(_desk._context["career_id"]), milestone_id
	)

@warning_ignore("unsafe_method_access")
func _maybe_start_marshland_encounter() -> void:
	if (
		_desk._resolver == null
		or _desk._era == null
		or is_instance_valid(_desk._open_file_dialogue_balloon)
	):
		return
	var campaign_id: String = str(_desk._context["campaign_id"])
	var career_id: String = str(_desk._context["career_id"])
	var actor_id: String = str(_desk._context["actor_id"])
	var location_id: String = _desk._database._get_current_location(campaign_id, actor_id)
	if location_id not in ["outer_village", "marsh_reed_post"]:
		return
	var period: int = _desk._database._get_campaign_period(campaign_id)
	var career: Dictionary = _desk._career_engine.get_career(campaign_id, career_id)
	var career_state: Dictionary = ActionValue.to_dictionary(career.get("career_state", {}))
	if ActionValue.to_int(career_state.get("last_marshland_encounter_period", -1)) == period:
		return
	var dialogue_path: String = str(
		_desk._era.metadata.get("marshland_encounter_dialogue_path", "")
	)
	if dialogue_path.is_empty():
		return
	var context: Dictionary = _desk._build_travel_context()
	_show_narrative_dialogue(
		dialogue_path,
		context,
		Callable(self, "_resolve_marshland_encounter"),
		"Iddin-Sin and his brothers have noticed your arrival."
	)


# gdlint: disable=max-returns

@warning_ignore("unsafe_method_access")
func _resolve_marshland_encounter(choice_id: String) -> bool:
	var accepted: bool = _desk._resolver.resolve_marshland_encounter(
		str(_desk._context["campaign_id"]),
		str(_desk._context["career_id"]),
		str(_desk._context["actor_id"]),
		_desk._era.id,
		str(_desk._context["institution_id"]),
		choice_id
	)
	if not accepted:
		return false
	if choice_id == "retreat":
		var campaign_id: String = str(_desk._context["campaign_id"])
		var current_location_id: String = _desk._database._get_current_location(
			campaign_id, str(_desk._context["actor_id"])
		)
		_desk._map_view.set_current_location(
			current_location_id,
			_desk._route_overrides_with_inventory(campaign_id),
			_desk._build_travel_context(),
			_desk._build_travel_preview_callable()
		)
	_desk._refresh_all()
	return true

@warning_ignore("unsafe_method_access")
func _on_open_file_dialogue_finished(balloon: SoeDialogueBalloon) -> void:
	if _desk._open_file_dialogue_balloon != balloon:
		return
	_desk._open_file_dialogue_balloon = null
	_desk._open_file_dialogue_state = null
	_desk._refresh_all()
	_desk._status_label.text = "The dialogue beat is recorded in the file."
	_maybe_start_pending_nabu_milestone()


@warning_ignore("unsafe_method_access")
func _close_open_file_dialogue() -> void:
	var balloon: SoeDialogueBalloon = _desk._open_file_dialogue_balloon
	_desk._open_file_dialogue_balloon = null
	_desk._open_file_dialogue_state = null
	if is_instance_valid(balloon) and not balloon.is_queued_for_deletion():
		balloon.queue_free()


@warning_ignore("unsafe_method_access")
func _open_open_file_final_ruling(file_id: String, assignment_id: StringName) -> void:
	var service: OpenFileService = _desk._resolver.get_open_file_service()
	var open_file: Dictionary = service.get_open_file(
		str(_desk._context["campaign_id"]), str(_desk._context["career_id"]), assignment_id, file_id
	)
	if (
		open_file.is_empty()
		or not service.is_ready_to_resolve(
			str(_desk._context["campaign_id"]), str(_desk._context["career_id"]), assignment_id, file_id
		)
	):
		_desk._status_label.text = "The file still has required beats to complete."
		_refresh_open_files()
		return
	var assignment: AssignmentDef = _desk._catalog.assignments.get(assignment_id)
	if assignment == null:
		return
	_selected_open_file_id = file_id
	_desk._selected_assignment_id = assignment_id
	_desk._open_assignment_dialogue(assignment, open_file)
