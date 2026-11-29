class_name CharGenPresenter
extends Control

signal campaign_created(options: Dictionary)
signal cancel_requested

var _catalog: ContentCatalog
var _era_id: StringName
var _setup: CampaignSetup
var _rng: SimRng
var _clock: SimClock
var _origins: Array[Dictionary] = []
var _questions: Array[Dictionary] = []
var _choice_markers: Array = []
var _answer_selects: Dictionary = {}

@onready var actor_name_input: LineEdit = %ActorName
@onready var origin_option: OptionButton = %OriginOption
@onready var backstory_questions: VBoxContainer = %BackstoryQuestions
@onready var career_option: OptionButton = %CareerOption
@onready var preview_label: RichTextLabel = %Preview
@onready var status_label: Label = %Status
@onready var confirm_button: Button = %Confirm
@onready var cancel_button: Button = %Cancel


func _ready() -> void:
	origin_option.item_selected.connect(_on_selection_changed)
	career_option.item_selected.connect(_on_selection_changed)
	confirm_button.pressed.connect(_on_confirm_pressed)
	cancel_button.pressed.connect(func() -> void: cancel_requested.emit())


func configure(
	catalog: ContentCatalog, era_id: StringName, setup: CampaignSetup, rng: SimRng, clock: SimClock
) -> bool:
	if catalog == null or setup == null or rng == null or clock == null:
		return false
	var era: EraDef = catalog.eras.get(era_id)
	if era == null:
		return false
	var origins_value: Variant = era.metadata.get("origins", [])
	var questions_value: Variant = era.metadata.get("backstory_questions", [])
	var markers_value: Variant = era.metadata.get("choice_markers", [])
	if not origins_value is Array or not questions_value is Array or not markers_value is Array:
		return false
	_catalog = catalog
	_era_id = era_id
	_setup = setup
	_rng = rng
	_clock = clock
	_origins.clear()
	_questions.clear()
	_choice_markers = markers_value
	for origin: Variant in origins_value:
		if origin is Dictionary:
			_origins.append(origin)
	for question: Variant in questions_value:
		if question is Dictionary:
			_questions.append(question)
	if _origins.is_empty() or _questions.is_empty() or _choice_markers.is_empty():
		return false
	return _populate_choices()


func _populate_choices() -> bool:
	origin_option.clear()
	for index: int in range(_origins.size()):
		var origin: Dictionary = _origins[index]
		origin_option.add_item(
			"%s %s" % [_choice_marker(index), str(origin.get("display_name", origin.get("id", "")))]
		)
		origin_option.set_item_metadata(origin_option.item_count - 1, str(origin.get("id", "")))
	origin_option.select(0)

	for child: Node in backstory_questions.get_children():
		backstory_questions.remove_child(child)
		child.queue_free()
	_answer_selects.clear()
	for question_index: int in range(_questions.size()):
		var question: Dictionary = _questions[question_index]
		var question_id: String = str(question.get("id", ""))
		var options_value: Variant = question.get("options", [])
		if question_id.is_empty() or not options_value is Array:
			return false
		var question_label: Label = Label.new()
		question_label.text = str(question.get("prompt", ""))
		backstory_questions.add_child(question_label)
		var option_select: OptionButton = OptionButton.new()
		var answer_options: Array = options_value
		for option_index: int in range(answer_options.size()):
			var answer_value: Variant = answer_options[option_index]
			if not answer_value is Dictionary:
				continue
			var answer: Dictionary = answer_value
			option_select.add_item(
				(
					"%s %s"
					% [_choice_marker(option_index), str(answer.get("label", answer.get("id", "")))]
				)
			)
			option_select.set_item_metadata(option_select.item_count - 1, str(answer.get("id", "")))
		if option_select.item_count == 0:
			return false
		option_select.select(0)
		option_select.item_selected.connect(_on_selection_changed)
		backstory_questions.add_child(option_select)
		_answer_selects[question_id] = option_select

	career_option.clear()
	var career_ids: Array[StringName] = []
	for career_id: StringName in _catalog.careers:
		var career: CareerDef = _catalog.careers[career_id]
		if career.available_era_ids.has(_era_id):
			career_ids.append(career_id)
	career_ids.sort()
	for index: int in range(career_ids.size()):
		var career: CareerDef = _catalog.careers[career_ids[index]]
		career_option.add_item("%s %s" % [_choice_marker(index), career.display_name])
		career_option.set_item_metadata(career_option.item_count - 1, str(career.id))
	if career_option.item_count == 0:
		return false
	career_option.select(0)
	_update_preview()
	return true


func _choice_marker(index: int) -> String:
	if _choice_markers.is_empty():
		return ""
	return str(_choice_markers[posmod(index, _choice_markers.size())])


func _selected_origin_id() -> String:
	var selected_index: int = origin_option.get_selected()
	if selected_index < 0:
		return ""
	return str(origin_option.get_item_metadata(selected_index))


func _selected_origin() -> Dictionary:
	var selected_id: String = _selected_origin_id()
	for origin: Dictionary in _origins:
		if str(origin.get("id", "")) == selected_id:
			return origin
	return {}


func _selected_career() -> CareerDef:
	var selected_index: int = career_option.get_selected()
	if selected_index < 0:
		return null
	var career_id: StringName = StringName(str(career_option.get_item_metadata(selected_index)))
	return _catalog.careers.get(career_id)


func _selected_answers() -> Dictionary:
	var answers: Dictionary = {}
	for question_id: Variant in _answer_selects:
		var select_value: Variant = _answer_selects[question_id]
		if not select_value is OptionButton:
			continue
		var option_select: OptionButton = select_value
		var selected_index: int = option_select.get_selected()
		if selected_index >= 0:
			answers[str(question_id)] = str(option_select.get_item_metadata(selected_index))
	return answers


func _update_preview() -> void:
	if _catalog == null or _setup == null:
		return
	var origin_id: String = _selected_origin_id()
	var answers: Dictionary = _selected_answers()
	var career: CareerDef = _selected_career()
	var origin: Dictionary = _selected_origin()
	var modifiers: Dictionary = _setup.preview_modifiers(_era_id, origin_id, answers)
	if career == null or modifiers.is_empty():
		preview_label.text = "Choose an origin, answer each question, and select a career."
		return
	var institution_id: StringName = StringName(
		str(career.metadata.get("starting_institution_id", ""))
	)
	var institution: InstitutionDef = _catalog.institutions.get(institution_id)
	var lines: PackedStringArray = []
	lines.append("ORIGIN")
	lines.append(str(origin.get("description", "")))
	lines.append("")
	lines.append("CAREER")
	lines.append(career.display_name)
	lines.append(
		"Focus skills (career skill values begin at zero): %s" % _format_skill_keys(career)
	)
	if institution != null:
		lines.append("Starting institution: %s" % institution.display_name)
	var starter_kit: Array[Dictionary] = _setup.preview_starting_items(
		_era_id, career, origin_id, answers
	)
	var kit_lines: PackedStringArray = []
	for entry: Dictionary in starter_kit:
		var item: ItemDef = _catalog.items.get(StringName(str(entry.get("id", ""))))
		if item == null:
			continue
		var amount: int = ActionValue.to_int(entry.get("amount", 1))
		var state: String = (
			"Equipped" if ActionValue.to_bool(entry.get("equip", false)) else "Satchel"
		)
		kit_lines.append("%s ×%d · %s" % [item.display_name, amount, state])
	lines.append("")
	lines.append("STARTING KIT")
	lines.append_array(
		kit_lines if not kit_lines.is_empty() else PackedStringArray(["No kit authored."])
	)
	lines.append("")
	lines.append("ORIGIN + BACKSTORY EFFECTS")
	var skill_changes: String = _format_numeric_dictionary(modifiers.get("skill_deltas", {}))
	lines.append("Skill changes: %s" % skill_changes)
	var attribute_changes: String = _format_numeric_dictionary(
		modifiers.get("actor_attribute_deltas", {})
	)
	lines.append("Attribute changes: %s" % attribute_changes)
	var resource_changes: String = _format_numeric_dictionary(modifiers.get("resource_deltas", {}))
	lines.append("Institution resource changes: %s" % resource_changes)
	lines.append("Obligations:")
	lines.append_array(_format_obligations(modifiers.get("obligation_add", null)))
	preview_label.text = "\n".join(lines)


func _format_skill_keys(career: CareerDef) -> String:
	var names: PackedStringArray = []
	for key: StringName in career.primary_skill_keys:
		names.append(str(key).replace("_", " ").capitalize())
	return ", ".join(names)


func _format_numeric_dictionary(value: Variant) -> String:
	if not value is Dictionary:
		return "None"
	var values: Dictionary = value
	var entries: PackedStringArray = []
	for key: Variant in values:
		var amount: Variant = values[key]
		if amount is int or amount is float:
			var prefix: String = "+" if float(str(amount)) >= 0.0 else ""
			entries.append("%s %s%s" % [str(key).replace("_", " "), prefix, str(amount)])
	return ", ".join(entries) if not entries.is_empty() else "None"


func _format_obligations(value: Variant) -> PackedStringArray:
	var entries: PackedStringArray = []
	if value is Dictionary:
		var obligation_dictionary: Dictionary = value
		entries.append(_format_obligation(obligation_dictionary))
	elif value is Array:
		for obligation: Variant in value:
			if obligation is Dictionary:
				var obligation_dictionary: Dictionary = obligation
				entries.append(_format_obligation(obligation_dictionary))
	return entries if not entries.is_empty() else PackedStringArray(["None"])


func _format_obligation(obligation: Dictionary) -> String:
	var description: String = str(
		obligation.get("description", obligation.get("kind", "Obligation"))
	)
	var beneficiary: String = str(obligation.get("beneficiary", ""))
	if beneficiary.is_empty():
		return "- %s" % description
	return "- %s (%s)" % [description, beneficiary]


func _on_selection_changed(_index: int) -> void:
	_update_preview()


func _on_confirm_pressed() -> void:
	status_label.text = ""
	var actor_name: String = actor_name_input.text.strip_edges()
	if actor_name.is_empty():
		status_label.text = "Enter the name you will use in the records."
		return
	var career: CareerDef = _selected_career()
	if career == null:
		status_label.text = "Choose a career path."
		return
	var institution_def_id: StringName = StringName(
		str(career.metadata.get("starting_institution_id", ""))
	)
	var institution: InstitutionDef = _catalog.institutions.get(institution_def_id)
	if institution == null or not institution.era_ids.has(_era_id):
		status_label.text = "This career has no valid starting institution."
		return
	var suffix: String = str(Time.get_ticks_usec())
	var seed: int = int(Time.get_ticks_usec() % 2147483647)
	var options: Dictionary = {
		"campaign_id": "campaign-%s" % suffix,
		"actor_id": "actor-%s" % suffix,
		"actor_name": actor_name,
		"lineage_id": "lineage-%s" % suffix,
		"lineage_name": "Household of %s" % actor_name,
		"career_id": "career-%s" % suffix,
		"career_def_id": str(career.id),
		"institution_id": "institution-%s" % suffix,
		"institution_def_id": str(institution.id),
		"era_id": str(_era_id),
		"origin_id": _selected_origin_id(),
		"backstory_answers": _selected_answers(),
		"rng_seed": seed,
		"created_at": str(Time.get_unix_time_from_system())
	}
	if not _setup.initialize_campaign(_rng, _clock, options):
		status_label.text = "Campaign setup failed. Check the selected answers and try again."
		return
	campaign_created.emit(options.duplicate(true))
