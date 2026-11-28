class_name SkillsPanel
extends PanelContainer

var _service: SkillAbilityService
var _resolver: ActionResolver
var _campaign_id: String = ""
var _career_id: String = ""
var _actor_id: String = ""
var _era_id: StringName = &""
var _institution_id: String = ""
var _skills: TKSkills
var _tree_view: TKTreeView

@onready var _close_button: Button = %CloseSkills
@onready var _tree_host: Control = %TreeHost
@onready var _active_abilities: HBoxContainer = %ActiveAbilities
@onready var _status_label: Label = %SkillStatus


func _ready() -> void:
	_close_button.pressed.connect(hide)


func configure(
	service: SkillAbilityService,
	resolver: ActionResolver,
	campaign_id: String,
	career_id: String,
	actor_id: String,
	era_id: StringName,
	institution_id: String
) -> bool:
	if service == null or resolver == null:
		return false
	_service = service
	_resolver = resolver
	_campaign_id = campaign_id
	_career_id = career_id
	_actor_id = actor_id
	_era_id = era_id
	_institution_id = institution_id
	_skills = _service.get_skills(campaign_id, career_id)
	if _skills == null:
		return false
	if _skills.get_parent() == null:
		add_child(_skills)
	if _tree_view == null:
		_tree_view = TKTreeView.new()
		_tree_view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_tree_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
		_tree_view.theme = theme
		_tree_view.close_requested.connect(hide)
		_tree_host.add_child(_tree_view)
	_tree_view.skills = _skills
	if not _service.state_changed.is_connected(_refresh_active_abilities):
		_service.state_changed.connect(_refresh_active_abilities)
	_status_label.text = "Learn skills to unlock active abilities."
	_status_label.text += " Arm one for your next Assignment or Challenge."
	_refresh_active_abilities()
	return true


func refresh_state() -> void:
	if _service == null:
		return
	_skills = _service.get_skills(_campaign_id, _career_id)
	if _tree_view != null:
		_tree_view.skills = _skills
	_refresh_active_abilities()


func _refresh_active_abilities() -> void:
	for child: Node in _active_abilities.get_children():
		_active_abilities.remove_child(child)
		child.free()
	if _skills == null or _service == null:
		return
	var ui_state: Dictionary = _service.get_ability_ui_state(_campaign_id, _career_id)
	var armed_id: StringName = StringName(str(ui_state.get("armed_ability_id", "")))
	var cooldowns: Dictionary = ActionValue.to_dictionary(ui_state.get("cooldowns", {}))
	var abilities_value: Variant = ui_state.get("unlocked_abilities", [])
	var abilities: Array = abilities_value if abilities_value is Array else []
	for ability_id_value: Variant in abilities:
		var ability_id: StringName = StringName(str(ability_id_value))
		var ability: AbilityDef = _service.get_ability_definition(ability_id)
		if ability == null:
			continue
		var cooldown: int = ActionValue.to_int(cooldowns.get(str(ability_id), 0))
		var button := Button.new()
		button.name = "Ability_%s" % str(ability_id)
		button.text = (
			"Armed · %s" % ability.display_name
			if armed_id == ability_id
			else (
				"%s · cooldown %d" % [ability.display_name, cooldown]
				if cooldown > 0
				else "Arm · %s" % ability.display_name
			)
		)
		button.disabled = cooldown > 0 and armed_id != ability_id
		button.tooltip_text = ability.display_name
		button.pressed.connect(_on_ability_pressed.bind(ability_id))
		_active_abilities.add_child(button)


func _exit_tree() -> void:
	if _service != null and _service.state_changed.is_connected(_refresh_active_abilities):
		_service.state_changed.disconnect(_refresh_active_abilities)
	for child: Node in _active_abilities.get_children():
		child.free()
	if is_instance_valid(_tree_view):
		_tree_view.free()
		_tree_view = null
	_skills = null


func _on_ability_pressed(ability_id: StringName) -> void:
	var ui_state: Dictionary = _service.get_ability_ui_state(_campaign_id, _career_id)
	var armed_id: StringName = StringName(str(ui_state.get("armed_ability_id", "")))
	var succeeded: bool = (
		_resolver.disarm_ability(_campaign_id, _career_id)
		if armed_id == ability_id
		else _resolver.arm_ability(
			_campaign_id, _career_id, _actor_id, _era_id, _institution_id, ability_id
		)
	)
	_status_label.text = (
		"Ability armed for the next Assignment or Challenge."
		if succeeded and armed_id != ability_id
		else (
			"Ability disarmed."
			if succeeded
			else "Ability is locked, on cooldown, or its conditions/resources are not met."
		)
	)
	_refresh_active_abilities()
