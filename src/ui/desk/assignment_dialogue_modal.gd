class_name AssignmentDialogueModal
extends Control
signal action_selected(action_id: String)
signal dismissed
const ACTION_MARKERS: Dictionary = {"stamp": "𒁹", "forge": "𒈫", "silence": "𒐈", "ally": "𒐉"}
const PETITIONER_FONT: FontFile = preload("res://assets/fonts/AtkinsonHyperlegible-Regular.ttf")
const CUNEIFORM_FONT: FontFile = preload("res://assets/fonts/NotoSansCuneiform-Regular.ttf")
var _action_buttons: Dictionary = {}
var _margin_buttons: Dictionary = {}
var _margin_group: ButtonGroup = ButtonGroup.new()

@onready var _dialog_title: Label = %DialogTitle
@onready var _petitioner_name: Label = %PetitionerName
@onready var _petitioner_speech: Label = %PetitionerSpeech
@onready var _document_type: Label = %DocumentType
@onready var _tablet_body: Label = %TabletBody
@onready var _action_options: VBoxContainer = %ActionOptions
@onready var _message_label: Label = %MessageLabel
@onready var _skill_check_summary: Label = %SkillCheckSummary
@onready var _ability_preview: Label = %AbilityPreview
@onready var _margin_heading: Label = %MarginHeading
@onready var _margin_options: VBoxContainer = %MarginOptions
@onready var _evidence_summary: Label = %EvidenceSummary
@onready var _close_button: Button = %CloseButton


func _ready() -> void:
	_close_button.pressed.connect(_on_close_pressed)
	_petitioner_name.add_theme_font_override("font", PETITIONER_FONT)
	_petitioner_speech.add_theme_font_override("font", PETITIONER_FONT)
	_dialog_title.add_theme_font_override("font", PETITIONER_FONT)
	_document_type.add_theme_font_override("font", PETITIONER_FONT)
	_message_label.add_theme_font_override("font", PETITIONER_FONT)
	_skill_check_summary.add_theme_font_override("font", PETITIONER_FONT)
	_ability_preview.add_theme_font_override("font", PETITIONER_FONT)


func configure(
	assignment: AssignmentDef, preview: Dictionary, open_file: Dictionary = {}
) -> bool:
	if assignment == null or not ActionValue.to_bool(preview.get("ok", false)):
		return false
	var petitioner_name: String = str(assignment.metadata.get("petitioner_name", "")).strip_edges()
	var petitioner_speech: String = (
		str(assignment.metadata.get("petitioner_speech", "")).strip_edges()
	)
	var tablet_text: String = str(assignment.metadata.get("tablet_text", "")).strip_edges()
	if petitioner_name.is_empty() or petitioner_speech.is_empty() or tablet_text.is_empty():
		return false
	_dialog_title.text = assignment.display_name
	_petitioner_name.text = petitioner_name
	_petitioner_speech.text = petitioner_speech
	var document_name: String = str(assignment.metadata.get("document_type", "record"))
	_document_type.text = document_name.replace("_", " ").capitalize()
	_tablet_body.text = tablet_text
	_tablet_body.add_theme_font_override("font", CUNEIFORM_FONT)
	var actions_value: Variant = preview.get("actions", [])
	var labels_value: Variant = assignment.metadata.get("action_labels", {})
	var action_labels: Dictionary = labels_value if labels_value is Dictionary else {}
	if actions_value is Array:
		for action_value: Variant in actions_value:
			if not action_value is Dictionary:
				continue
			var action: Dictionary = action_value
			var action_id: String = str(action.get("id", ""))
			if action_labels.has(action_id):
				action["label"] = str(action_labels[action_id])
	_render_preview_context(preview, actions_value)
	_render_margin_options(preview.get("margin_options", []))
	_render_open_file_evidence(open_file)
	_render_actions(actions_value)
	return not _action_buttons.is_empty()


func configure_challenge(
	challenge: ChallengeDef, encounter: Dictionary, preview: Dictionary
) -> bool:
	if (
		challenge == null
		or encounter.is_empty()
		or not ActionValue.to_bool(preview.get("ok", false))
	):
		return false
	var auditor_name: String = str(encounter.get("auditor_name", "")).strip_edges()
	var narrative: String = str(encounter.get("narrative", "")).strip_edges()
	var evidence: String = str(encounter.get("original_consequence", "")).strip_edges()
	if auditor_name.is_empty() or narrative.is_empty():
		return false
	_dialog_title.text = challenge.display_name
	_petitioner_name.text = auditor_name
	_petitioner_speech.text = narrative
	_document_type.text = str(
		challenge.metadata.get("dialogue_document_type", challenge.display_name)
	)
	_tablet_body.text = evidence
	_tablet_body.add_theme_font_override("font", CUNEIFORM_FONT)
	var options_value: Variant = preview.get("options", [])
	_render_preview_context(preview, options_value)
	_render_actions(options_value)
	return not _action_buttons.is_empty()


func get_action_button(action_id: String) -> Button:
	var value: Variant = _action_buttons.get(action_id)
	if value is Button:
		return value
	return null


func get_margin_option_button(margin_id: String) -> Button:
	var value: Variant = _margin_buttons.get(margin_id)
	if value is Button:
		return value
	return null


func get_selected_margin_id() -> String:
	for margin_id: Variant in _margin_buttons:
		var button: Button = _margin_buttons[margin_id] as Button
		if is_instance_valid(button) and button.button_pressed:
			return str(margin_id)
	return ""


func _render_margin_options(options_value: Variant) -> void:
	for child: Node in _margin_options.get_children():
		_margin_options.remove_child(child)
		child.queue_free()
	_margin_buttons.clear()
	_margin_group.allow_unpress = true
	var options: Array = options_value if options_value is Array else []
	_margin_heading.visible = not options.is_empty()
	_margin_options.visible = not options.is_empty()
	for option_value: Variant in options:
		if not option_value is Dictionary:
			continue
		var option: Dictionary = option_value
		var margin_id: String = str(option.get("id", ""))
		if margin_id.is_empty():
			continue
		var available: bool = ActionValue.to_bool(option.get("available", false))
		var button := Button.new()
		button.name = "Margin_%s" % margin_id
		button.toggle_mode = true
		button.button_group = _margin_group
		button.disabled = not available
		var description: String = str(option.get("description", "")).strip_edges()
		var label: String = str(option.get("label", margin_id.replace("_", " ").capitalize()))
		button.text = label if description.is_empty() else "%s — %s" % [label, description]
		if not available:
			var reason: String = str(option.get("reason", "This Margin is locked."))
			button.text += "\nLocked: " + reason
			button.tooltip_text = reason
		button.custom_minimum_size = Vector2(0.0, 42.0)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_margin_options.add_child(button)
		_margin_buttons[margin_id] = button


func _render_open_file_evidence(open_file: Dictionary) -> void:
	_evidence_summary.visible = not open_file.is_empty()
	if open_file.is_empty():
		_evidence_summary.text = ""
		return
	var evidence_lines: PackedStringArray = []
	var pieces_value: Variant = open_file.get("collected_pieces", [])
	if pieces_value is Array:
		for piece_value: Variant in pieces_value:
			evidence_lines.append("Piece · %s" % str(piece_value).replace("_", " ").capitalize())
	var flags_value: Variant = open_file.get("file_flags", {})
	if flags_value is Dictionary:
		for flag_key: Variant in flags_value:
			if ActionValue.to_bool(flags_value[flag_key]):
				evidence_lines.append("Finding · %s" % str(flag_key).replace("_", " ").capitalize())
	_evidence_summary.text = "COLLECTED FILE EVIDENCE\n" + "\n".join(evidence_lines)



func show_message(message: String) -> void:
	_message_label.text = message
	_message_label.show()


func close_dialogue() -> void:
	if not is_queued_for_deletion():
		queue_free()


func _render_preview_context(preview: Dictionary, actions_value: Variant) -> void:
	var lines: PackedStringArray = []
	var preview_checks: Variant = preview.get("skill_checks", [])
	if preview_checks is Array:
		for check_value: Variant in preview_checks:
			if check_value is Dictionary:
				var check: Dictionary = check_value
				lines.append(str(check.get("text", "")))
	if lines.is_empty() and actions_value is Array:
		var by_action: PackedStringArray = []
		for action_value: Variant in actions_value:
			if not action_value is Dictionary:
				continue
			var action: Dictionary = action_value
			var action_checks: Variant = action.get("skill_checks", [])
			if not action_checks is Array:
				continue
			var check_array: Array = action_checks
			if check_array.is_empty():
				continue
			var checks: PackedStringArray = []
			for check_value: Variant in check_array:
				if check_value is Dictionary:
					var check: Dictionary = check_value
					checks.append(str(check.get("text", "")))
			var label: String = str(action.get("label", action.get("id", "Choice")))
			by_action.append("%s: %s" % [label, " · ".join(checks)])
		lines.append_array(by_action)
	if lines.is_empty():
		_skill_check_summary.text = "SKILL CHECKS: No additional skill gate for these choices."
	else:
		_skill_check_summary.text = "SKILL CHECKS: " + "   ".join(lines)
	var ability_value: Variant = preview.get("ability_preview", {})
	if ability_value is Dictionary:
		var ability: Dictionary = ability_value
		if ability.is_empty():
			_ability_preview.text = "ARMED ABILITY: None armed."
			return
		_ability_preview.text = (
			"ARMED ABILITY: %s — %s"
			% [
				str(ability.get("name", "Active Ability")),
				str(ability.get("summary", "Effect applies to this resolution.")),
			]
		)
	else:
		_ability_preview.text = (
			"ARMED ABILITY: None armed. An unlocked ability can be armed from "
			+ "Skills & Abilities."
		)


func _render_actions(actions_value: Variant) -> void:
	for child: Node in _action_options.get_children():
		_action_options.remove_child(child)
		child.queue_free()
	_action_buttons.clear()
	if not actions_value is Array:
		return
	for action_value: Variant in actions_value:
		if not action_value is Dictionary:
			continue
		var action: Dictionary = action_value
		var action_id: String = str(action.get("id", ""))
		if action_id.is_empty():
			continue
		var button := Button.new()
		button.name = "AssignmentAction_%s" % action_id
		button.custom_minimum_size = Vector2(0.0, 68.0)
		button.disabled = not ActionValue.to_bool(action.get("available", false))
		var tooltip_parts: PackedStringArray = []
		var reason_text: String = str(action.get("reason", ""))
		var consequence_text: String = str(action.get("consequence", ""))
		if not reason_text.is_empty():
			tooltip_parts.append(reason_text)
		if not consequence_text.is_empty():
			tooltip_parts.append(consequence_text)
		var payout_summary: String = str(action.get("payout_summary", ""))
		if not payout_summary.is_empty():
			tooltip_parts.append("Expected payout: " + payout_summary)
		var action_checks_value: Variant = action.get("skill_checks", [])
		if action_checks_value is Array:
			for check_value: Variant in action_checks_value:
				if check_value is Dictionary:
					var check: Dictionary = check_value
					tooltip_parts.append(str(check.get("text", "")))
		button.tooltip_text = "\n".join(tooltip_parts)
		var row := HBoxContainer.new()
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		if ACTION_MARKERS.has(action_id):
			var marker := Label.new()
			marker.text = str(ACTION_MARKERS[action_id])
			marker.custom_minimum_size = Vector2(38.0, 0.0)
			marker.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			marker.add_theme_font_override("font", CUNEIFORM_FONT)
			marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
			row.add_child(marker)
		var description := Label.new()
		description.name = "ActionDescription"
		description.text = str(action.get("label", action_id))
		var xp_delta: int = ActionValue.to_int(action.get("xp_delta", 0))
		if xp_delta > 0:
			description.text += "  ·  +%d XP" % xp_delta
		if not payout_summary.is_empty():
			description.text += "  ·  " + payout_summary
		var checks_value: Variant = action.get("skill_checks", [])
		if checks_value is Array:
			var check_labels: PackedStringArray = []
			for check_value: Variant in checks_value:
				if check_value is Dictionary:
					var check: Dictionary = check_value
					check_labels.append(str(check.get("text", "")))
			if not check_labels.is_empty():
				description.text += "  ·  " + " ".join(check_labels)
		description.custom_minimum_size = Vector2(0.0, 52.0)
		description.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		description.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		description.add_theme_font_override("font", PETITIONER_FONT)
		description.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(description)
		button.add_child(row)
		row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_action_options.add_child(button)
		button.pressed.connect(_on_action_button_pressed.bind(action_id))
		_action_buttons[action_id] = button


func _on_action_button_pressed(action_id: String) -> void:
	action_selected.emit(action_id)


func _on_close_pressed() -> void:
	dismissed.emit()
	close_dialogue()
