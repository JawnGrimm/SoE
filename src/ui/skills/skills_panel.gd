class_name SkillsPanel
extends PanelContainer

const NODE_SIZE := Vector2(278.0, 132.0)
const NODE_STEP := Vector2(300.0, 150.0)
const TREE_SIZE := Vector2(900.0, 620.0)

var _service: SkillAbilityService
var _resolver: ActionResolver
var _campaign_id: String = ""
var _career_id: String = ""
var _actor_id: String = ""
var _era_id: StringName = &""
var _institution_id: String = ""
var _skills: TKSkills

@onready var _close_button: Button = %CloseSkills
@onready var _tree_host: ScrollContainer = %TreeHost
@onready var _tree_canvas: Control = %TreeCanvas
@onready var _active_abilities: HBoxContainer = %ActiveAbilities
@onready var _status_label: Label = %SkillStatus
@onready var _sheet_text: RichTextLabel = %SheetText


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
	if not _service.state_changed.is_connected(_on_service_state_changed):
		_service.state_changed.connect(_on_service_state_changed)
	_status_label.text = (
		"Each node shows its current and next rank. " + "Follow the connectors to specialize."
	)
	_refresh_all()
	return true


func refresh_state() -> void:
	if _service == null:
		return
	_skills = _service.get_skills(_campaign_id, _career_id)
	_refresh_all()


func _refresh_all() -> void:
	_render_skill_tree()
	_refresh_active_abilities()
	_render_character_sheet()


func _on_service_state_changed() -> void:
	_skills = _service.get_skills(_campaign_id, _career_id)
	_refresh_all()


func _render_skill_tree() -> void:
	for child: Node in _tree_canvas.get_children():
		_tree_canvas.remove_child(child)
		child.queue_free()
	if _skills == null:
		return
	var trees: Array = _skills.trees
	var canvas_size: Vector2 = TREE_SIZE
	canvas_size.x = maxf(TREE_SIZE.x, float(trees.size()) * TREE_SIZE.x)
	_tree_canvas.custom_minimum_size = canvas_size
	var positions: Dictionary = {}
	for tree_index: int in trees.size():
		var tree: TKSkillTree = trees[tree_index]
		for node: TKSkill in tree.skills:
			positions[str(node.id)] = (
				Vector2(tree_index * TREE_SIZE.x, 0.0)
				+ Vector2(
					node.position.x * NODE_STEP.x + 12.0, node.position.y * NODE_STEP.y + 12.0
				)
			)
	for tree_index: int in trees.size():
		var tree: TKSkillTree = trees[tree_index]
		for node: TKSkill in tree.skills:
			var target_position: Vector2 = positions[str(node.id)]
			for prerequisite_value: Variant in node.requires:
				var prerequisite_id: String = str(prerequisite_value)
				if not positions.has(prerequisite_id):
					continue
				var source_position: Vector2 = positions[prerequisite_id]
				var connector := Line2D.new()
				connector.name = "Prerequisite_%s_%s" % [prerequisite_id, str(node.id)]
				connector.width = 3.0
				connector.default_color = Color(0.62, 0.52, 0.34, 0.9)
				connector.points = PackedVector2Array(
					[
						source_position + Vector2(NODE_SIZE.x * 0.5, NODE_SIZE.y),
						target_position + Vector2(NODE_SIZE.x * 0.5, 0.0),
					]
				)
				connector.z_index = -1
				_tree_canvas.add_child(connector)
	for tree_index: int in trees.size():
		var tree: TKSkillTree = trees[tree_index]
		for node: TKSkill in tree.skills:
			var rank: int = _skills.get_rank(node.id)
			var button := Button.new()
			button.name = "SkillNode_%s" % str(node.id)
			button.position = positions[str(node.id)]
			button.custom_minimum_size = NODE_SIZE
			button.size = NODE_SIZE
			button.text = _node_text(node, rank)
			button.alignment = HORIZONTAL_ALIGNMENT_LEFT
			button.add_theme_font_size_override("font_size", 12)
			var can_learn: bool = rank < node.max_rank and _skills.can_learn(node.id).ok
			button.disabled = not can_learn
			button.tooltip_text = node.description
			button.pressed.connect(_on_skill_node_pressed.bind(node.id))
			_tree_canvas.add_child(button)


func _node_text(node: TKSkill, rank: int) -> String:
	var now_text: String = _format_node_effects(node, rank) if rank > 0 else "Not learned"
	var next_text: String = (
		_format_node_effects(node, rank + 1) if rank < node.max_rank else "Maximum rank"
	)
	return (
		"%s\nRank %d/%d · Cost %d\nNow: %s\nNext: %s"
		% [node.title, rank, node.max_rank, node.cost, now_text, next_text]
	)


func _format_node_effects(node: TKSkill, rank: int) -> String:
	var effects: PackedStringArray = []
	for effect_key: Variant in node.effects:
		var effect_name: String = str(effect_key)
		var amount: float = ActionValue.to_float(node.effects[effect_key]) * float(rank)
		if amount == 0.0:
			continue
		if effect_name.begins_with("skill_"):
			(
				effects
				. append(
					(
						"%s%d %s"
						% [
							"+" if amount > 0.0 else "−",
							roundi(absf(amount)),
							effect_name.trim_prefix("skill_").replace("_", " ").capitalize(),
						]
					)
				)
			)
		elif effect_name == "exposure_risk_reduction":
			effects.append("−%d%% Exposure Risk" % roundi(absf(amount) * 100.0))
		elif effect_name == "travel_cost_delta":
			effects.append(
				"%s%d Travel Cost" % ["+" if amount > 0.0 else "−", roundi(absf(amount))]
			)
		else:
			effects.append(
				(
					"%s%s %s"
					% [
						"+" if amount > 0.0 else "−",
						_format_number(absf(amount)),
						effect_name.replace("_", " ")
					]
				)
			)
	if not node.ability.is_empty():
		var ability: AbilityDef = _service.get_ability_definition(node.ability)
		var ability_name: String = ability.display_name if ability != null else str(node.ability)
		if rank >= node.ability_rank:
			effects.append("Unlocks: %s" % ability_name)
	return " · ".join(effects) if not effects.is_empty() else "No numerical effect"


func _refresh_active_abilities() -> void:
	for child: Node in _active_abilities.get_children():
		_active_abilities.remove_child(child)
		child.queue_free()
	if _skills == null or _service == null:
		return
	var ui_state: Dictionary = _service.get_ability_ui_state(_campaign_id, _career_id)
	var armed_id: StringName = StringName(str(ui_state.get("armed_ability_id", "")))
	var cooldowns: Dictionary = ActionValue.to_dictionary(ui_state.get("cooldowns", {}))
	var abilities_value: Variant = ui_state.get("unlocked_abilities", [])
	var abilities: Array = abilities_value if abilities_value is Array else []
	if abilities.is_empty():
		var empty_label := Label.new()
		empty_label.text = "No active abilities unlocked yet."
		_active_abilities.add_child(empty_label)
		return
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
		button.tooltip_text = _ability_effect_summary(ability)
		button.pressed.connect(_on_ability_pressed.bind(ability_id))
		_active_abilities.add_child(button)


func _ability_effect_summary(ability: AbilityDef) -> String:
	var parts: PackedStringArray = []
	for key: Variant in ability.skill_bonus:
		var amount: int = ActionValue.to_int(ability.skill_bonus[key])
		if amount != 0:
			(
				parts
				. append(
					(
						"%s%d %s"
						% [
							"+" if amount > 0 else "−",
							abs(amount),
							str(key).replace("_", " ").capitalize(),
						]
					)
				)
			)
	if ability.exposure_risk_delta != 0.0:
		(
			parts
			. append(
				(
					"%s%d%% Exposure Risk"
					% [
						"−" if ability.exposure_risk_delta < 0.0 else "+",
						roundi(absf(ability.exposure_risk_delta) * 100.0),
					]
				)
			)
		)
	if not ability.unlocks_action_tag.is_empty():
		parts.append("Enables %s action" % str(ability.unlocks_action_tag).replace("_", " "))
	return " · ".join(parts) if not parts.is_empty() else str(ability.effect_kind)


func _render_character_sheet() -> void:
	if _resolver == null:
		return
	var profile: Dictionary = _resolver.build_character_sheet(
		_campaign_id, _career_id, _era_id, _actor_id, _institution_id
	)
	if profile.is_empty():
		_sheet_text.text = "PC SCRIBE SHEET\nCharacter context is unavailable."
		return
	var lines: PackedStringArray = ["PC SCRIBE SHEET", ""]
	lines.append("ORIGIN")
	lines.append(str(profile.get("origin_name", "Unknown")))
	var origin_description: String = str(profile.get("origin_description", ""))
	if not origin_description.is_empty():
		lines.append(origin_description)
	lines.append("")
	lines.append("APPRENTICESHIP")
	var backgrounds_value: Variant = profile.get("backgrounds", [])
	var backgrounds: Array = backgrounds_value if backgrounds_value is Array else []
	lines.append(
		(
			" · ".join(PackedStringArray(backgrounds))
			if not backgrounds.is_empty()
			else "No background selected"
		)
	)
	var traits_value: Variant = profile.get("traits", [])
	var traits: Array = traits_value if traits_value is Array else []
	if not traits.is_empty():
		lines.append("Traits / attributes: " + " · ".join(PackedStringArray(traits)))
	lines.append("")
	lines.append("CORE SKILLS")
	var skill_rows_value: Variant = profile.get("skills", [])
	if skill_rows_value is Array:
		for skill_value: Variant in skill_rows_value:
			if not skill_value is Dictionary:
				continue
			var skill: Dictionary = skill_value
			var source_parts: PackedStringArray = []
			var sources_value: Variant = skill.get("sources", [])
			if sources_value is Array:
				for source_value: Variant in sources_value:
					if not source_value is Dictionary:
						continue
					var source: Dictionary = source_value
					(
						source_parts
						. append(
							(
								"%s %s"
								% [
									str(source.get("label", "Source")),
									_format_signed_number(
										ActionValue.to_float(source.get("amount", 0.0))
									),
								]
							)
						)
					)
			var attribution: String = (
				" (" + " · ".join(source_parts) + ")" if not source_parts.is_empty() else ""
			)
			(
				lines
				. append(
					(
						"%s: %d%s"
						% [
							str(skill.get("label", "Skill")),
							ActionValue.to_int(skill.get("value", 0)),
							attribution,
						]
					)
				)
			)
	lines.append("")
	lines.append("EXPOSURE RISK MODIFIER")
	(
		lines
		. append(
			(
				"%s (%s)"
				% [
					_format_signed_percent(
						ActionValue.to_float(profile.get("exposure_risk_delta", 0.0))
					),
					_format_source_list(profile.get("exposure_sources", [])),
				]
			)
		)
	)
	lines.append("TRAVEL COST MODIFIER")
	(
		lines
		. append(
			(
				"%s (%s)"
				% [
					_format_signed_number(
						ActionValue.to_float(profile.get("travel_cost_delta", 0.0))
					),
					_format_source_list(profile.get("travel_sources", [])),
				]
			)
		)
	)
	var ability_value: Variant = profile.get("armed_ability", {})
	var ability: Dictionary = ability_value if ability_value is Dictionary else {}
	lines.append("")
	lines.append("ARMED ABILITY")
	if not ability.is_empty():
		lines.append(
			(
				"%s — %s"
				% [str(ability.get("name", "Ability")), _ability_summary_from_profile(ability)]
			)
		)
	else:
		lines.append("None. Arm an unlocked ability for the next resolution.")
	lines.append("")
	lines.append("GEAR")
	var gear_value: Variant = profile.get("gear", [])
	if gear_value is Array:
		for gear_entry: Variant in gear_value:
			if not gear_entry is Dictionary:
				continue
			var gear: Dictionary = gear_entry
			(
				lines
				. append(
					(
						"%s · %s ×%d"
						% [
							str(gear.get("status", "Satchel")),
							str(gear.get("name", "Item")),
							ActionValue.to_int(gear.get("amount", 1)),
						]
					)
				)
			)
	if not ActionValue.to_bool(profile.get("well_fed", false)):
		lines.append("Well Fed: inactive")
	else:
		lines.append("Well Fed: active")
	_sheet_text.text = "\n".join(lines)


func _format_source_list(value: Variant) -> String:
	if not value is Array:
		return "No active sources"
	var source_array: Array = value
	if source_array.is_empty():
		return "No active sources"
	var parts: PackedStringArray = []
	for source_value: Variant in source_array:
		if not source_value is Dictionary:
			continue
		var source: Dictionary = source_value
		(
			parts
			. append(
				(
					"%s %s"
					% [
						str(source.get("label", "Source")),
						_format_signed_number(ActionValue.to_float(source.get("amount", 0.0))),
					]
				)
			)
		)
	return " · ".join(parts) if not parts.is_empty() else "No active sources"


func _ability_summary_from_profile(ability: Dictionary) -> String:
	var parts: PackedStringArray = []
	var bonus: Dictionary = ActionValue.to_dictionary(ability.get("skill_bonus", {}))
	for key: Variant in bonus:
		var amount: int = ActionValue.to_int(bonus[key])
		if amount != 0:
			(
				parts
				. append(
					(
						"%s%d %s"
						% [
							"+" if amount > 0 else "−",
							abs(amount),
							str(key).replace("_", " ").capitalize(),
						]
					)
				)
			)
	var exposure: float = ActionValue.to_float(ability.get("exposure_risk_delta", 0.0))
	if exposure != 0.0:
		parts.append(_format_signed_percent(exposure) + " Exposure Risk")
	return " · ".join(parts) if not parts.is_empty() else str(ability.get("effect_kind", "Active"))


func _format_signed_percent(value: float) -> String:
	return (
		"%s%d%%" % ["+" if value > 0.0 else "−" if value < 0.0 else "", roundi(absf(value) * 100.0)]
	)


func _format_signed_number(value: float) -> String:
	var prefix: String = "+" if value > 0.0 else "−" if value < 0.0 else ""
	return prefix + _format_number(absf(value))


func _format_number(value: float) -> String:
	if is_equal_approx(value, roundf(value)):
		return str(roundi(value))
	return String.num(value, 2).trim_suffix("0").trim_suffix(".")


func _on_skill_node_pressed(skill_id: StringName) -> void:
	if _service.learn_skill(_campaign_id, _career_id, skill_id):
		_status_label.text = "Skill learned. Its passive effects and ability unlocks are now active."
	else:
		_status_label.text = "The node is still gated by its prerequisites or available skill points."
	_refresh_all()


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
	_refresh_all()


func _exit_tree() -> void:
	if _service != null and _service.state_changed.is_connected(_on_service_state_changed):
		_service.state_changed.disconnect(_on_service_state_changed)
	_skills = null
