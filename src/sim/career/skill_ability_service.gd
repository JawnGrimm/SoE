class_name SkillAbilityService
extends RefCounted

signal state_changed

var _database: CampaignDB
var _catalog: ContentCatalog
var _career_engine: CareerEngine
var _skills: TKSkills
var _campaign_id: String = ""
var _career_id: String = ""
var _cooldowns: Dictionary = {}
var _charges: Dictionary = {}
var _armed_ability_id: StringName = &""
var _loading: bool = false
var _saving_transaction: bool = false


func configure(database: CampaignDB, catalog: ContentCatalog, career_engine: CareerEngine) -> bool:
	if database == null or not database.is_open() or catalog == null or career_engine == null:
		return false
	_database = database
	_catalog = catalog
	_career_engine = career_engine
	return true


func _load_career(campaign_id: String, career_id: String) -> bool:
	if not _ready() or campaign_id.is_empty() or career_id.is_empty():
		return false
	var career: Dictionary = _career_engine.get_career(campaign_id, career_id)
	var definition: CareerDef = _catalog.careers.get(StringName(str(career.get("career_path", ""))))
	if career.is_empty() or definition == null:
		return false
	var tree_ids_value: Variant = definition.metadata.get("skill_tree_ids", [])
	var tree_ids: Array = tree_ids_value if tree_ids_value is Array else []
	var trees: Array[TKSkillTree] = _resolve_trees(tree_ids)
	if not tree_ids_value is Array or (not tree_ids.is_empty() and trees.is_empty()):
		return false
	if _skills == null:
		_skills = TKSkills.new()
		_skills.changed.connect(_on_skills_changed)
	_skills.trees = trees
	var state_value: Variant = career.get("career_state", {})
	var career_state: Dictionary = state_value if state_value is Dictionary else {}
	var skill_state_value: Variant = career_state.get("skill_ability", {})
	var skill_state: Dictionary = skill_state_value if skill_state_value is Dictionary else {}
	var tree_data_value: Variant = skill_state.get("tree_data", {})
	var tree_data: Dictionary = tree_data_value if tree_data_value is Dictionary else {}
	var needs_initialization: bool = not tree_data.has("ranks")
	if needs_initialization:
		var rank_value: int = ActionValue.to_int(career.get("rank_value", 0))
		var initial_points: int = ActionValue.to_int(
			definition.metadata.get("starting_skill_points", 0)
		)
		var points_per_rank: int = ActionValue.to_int(
			definition.metadata.get("skill_points_per_rank", 0)
		)
		tree_data = {
			"version": 1,
			"points": initial_points + rank_value * points_per_rank,
			"ranks": {},
		}
		skill_state["tree_data"] = tree_data
		career_state["skill_ability"] = skill_state
	_loading = true
	var loaded: bool = _skills.load_data(tree_data)
	_loading = false
	if not loaded:
		return false
	_campaign_id = campaign_id
	_career_id = career_id
	var cooldown_value: Variant = skill_state.get("cooldowns", {})
	_cooldowns = ActionValue.to_dictionary(cooldown_value).duplicate(true)
	var charges_value: Variant = skill_state.get("charges", {})
	_charges = ActionValue.to_dictionary(charges_value).duplicate(true)
	_armed_ability_id = StringName(str(skill_state.get("armed_ability", "")))
	if not _armed_ability_id.is_empty() and not _skills.has_ability(_armed_ability_id):
		_armed_ability_id = &""
	if needs_initialization and not _save_current():
		return false
	return true


func _resolve_trees(value: Variant) -> Array[TKSkillTree]:
	var trees: Array[TKSkillTree] = []
	if not value is Array:
		return trees
	for tree_id_value: Variant in value:
		var tree: TKSkillTree = _catalog.skill_trees.get(StringName(str(tree_id_value)))
		if tree == null:
			return []
		trees.append(tree)
	return trees


func _reload_current() -> bool:
	if _campaign_id.is_empty() or _career_id.is_empty():
		return true
	return _load_career(_campaign_id, _career_id)


func get_ability_ui_state(campaign_id: String, career_id: String) -> Dictionary:
	if not _load_career(campaign_id, career_id):
		return {}
	return {
		"armed_ability_id": str(_armed_ability_id),
		"cooldowns": _cooldowns.duplicate(true),
		"unlocked_abilities": _skills.get_abilities(),
	}


func _notify_state_changed() -> void:
	state_changed.emit()


func get_ability_definition(ability_id: StringName) -> AbilityDef:
	return _catalog.abilities.get(ability_id) if _catalog != null else null


func get_skills(campaign_id: String, career_id: String) -> TKSkills:
	return _skills if _load_career(campaign_id, career_id) else null


func learn_skill(campaign_id: String, career_id: String, skill_id: StringName) -> bool:
	if not _begin_mutation(campaign_id, career_id):
		return false
	var result: TKResult = _skills.learn(skill_id)
	return _finish_mutation(result.ok)


func unlearn_skill(campaign_id: String, career_id: String, skill_id: StringName) -> bool:
	if not _begin_mutation(campaign_id, career_id):
		return false
	var result: TKResult = _skills.unlearn(skill_id)
	return _finish_mutation(result.ok)


func reset_tree(campaign_id: String, career_id: String, tree_id: StringName) -> bool:
	if not _begin_mutation(campaign_id, career_id):
		return false
	var result: TKResult = _skills.reset_tree(tree_id)
	return _finish_mutation(result.ok)


func reset_all(campaign_id: String, career_id: String) -> bool:
	if not _begin_mutation(campaign_id, career_id):
		return false
	var result: TKResult = _skills.reset_all()
	return _finish_mutation(result.ok)


func arm_ability(
	campaign_id: String, career_id: String, ability_id: StringName, institution_id: String = ""
) -> bool:
	if not _database.begin_transaction():
		return false
	var success: bool = false
	while true:
		if not _load_career(campaign_id, career_id):
			break
		var ability: AbilityDef = _catalog.abilities.get(ability_id)
		if ability == null or not _skills.has_ability(ability_id):
			break
		if ActionValue.to_int(_cooldowns.get(str(ability_id), 0)) > 0:
			break
		if ability.charge_cost > 0:
			var charges: int = ActionValue.to_int(
				_charges.get(str(ability_id), ability.max_charges)
			)
			if ability.max_charges <= 0 or charges < ability.charge_cost:
				break
			_charges[str(ability_id)] = charges - ability.charge_cost
		if not ability.resource_cost.is_empty():
			if (
				institution_id.is_empty()
				or not _pay_resources(institution_id, ability.resource_cost)
			):
				break
		_armed_ability_id = ability_id
		if not _save_current():
			break
		if not _database.commit_transaction():
			break
		success = true
		break
	if not success:
		_database.rollback_transaction()
		_load_career(campaign_id, career_id)
	else:
		state_changed.emit()
	return success


func disarm_ability(campaign_id: String, career_id: String) -> bool:
	if not _database.begin_transaction():
		return false
	if not _load_career(campaign_id, career_id):
		_database.rollback_transaction()
		return false
	_armed_ability_id = &""
	if not _save_current() or not _database.commit_transaction():
		_database.rollback_transaction()
		_load_career(campaign_id, career_id)
		return false
	state_changed.emit()
	return true


func _get_armed_ability(campaign_id: String, career_id: String) -> AbilityDef:
	if not _load_career(campaign_id, career_id) or _armed_ability_id.is_empty():
		return null
	return _catalog.abilities.get(_armed_ability_id)


func get_context_modifiers(campaign_id: String, career_id: String) -> Dictionary:
	var result: Dictionary = {"skill_bonus": {}, "exposure_risk_delta": 0.0, "tags": []}
	if not _load_career(campaign_id, career_id):
		return result
	var bonuses: Dictionary = _skills.get_bonuses()
	var passive_skill_bonus: Dictionary = {}
	for stat: Variant in bonuses:
		var key: String = str(stat)
		if key.begins_with("skill_"):
			passive_skill_bonus[key.trim_prefix("skill_")] = ActionValue.to_float(bonuses[stat])
	result["skill_bonus"] = passive_skill_bonus
	result["exposure_risk_delta"] = -ActionValue.to_float(
		bonuses.get("exposure_risk_reduction", 0.0)
	)
	var ability: AbilityDef = _catalog.abilities.get(_armed_ability_id)
	if ability == null:
		return result
	var active_bonus: Dictionary = ability.skill_bonus.duplicate(true)
	var extra_bonus: Variant = ability.modifiers.get("skill_bonus", {})
	if extra_bonus is Dictionary:
		for skill_key: Variant in extra_bonus:
			active_bonus[str(skill_key)] = (
				ActionValue.to_float(active_bonus.get(str(skill_key), 0.0))
				+ ActionValue.to_float(extra_bonus[skill_key])
			)
	for skill_key: Variant in active_bonus:
		passive_skill_bonus[str(skill_key)] = (
			ActionValue.to_float(passive_skill_bonus.get(str(skill_key), 0.0))
			+ ActionValue.to_float(active_bonus[skill_key])
		)
	result["skill_bonus"] = passive_skill_bonus
	result["exposure_risk_delta"] = (
		ActionValue.to_float(result["exposure_risk_delta"])
		+ ability.exposure_risk_delta
		+ ActionValue.to_float(ability.modifiers.get("exposure_risk_delta", 0.0))
	)
	var tags: Array[StringName] = []
	if not ability.unlocks_action_tag.is_empty():
		tags.append(ability.unlocks_action_tag)
	var extra_tags: Variant = ability.modifiers.get("action_tags", [])
	if extra_tags is Array:
		for tag_value: Variant in extra_tags:
			tags.append(StringName(str(tag_value)))
	result["tags"] = tags
	result["effect_kind"] = str(ability.effect_kind)
	result["modifiers"] = ability.modifiers.duplicate(true)
	result["armed_ability_id"] = str(ability.id)
	return result


func get_armed_effects(campaign_id: String, career_id: String) -> Dictionary:
	var ability: AbilityDef = _get_armed_ability(campaign_id, career_id)
	return ability.effects.duplicate(true) if ability != null else {}


func consume_armed_ability(campaign_id: String, career_id: String) -> bool:
	if not _load_career(campaign_id, career_id):
		return false
	if _armed_ability_id.is_empty():
		return true
	var ability: AbilityDef = _catalog.abilities.get(_armed_ability_id)
	if ability == null:
		return false
	_cooldowns[str(ability.id)] = ability.cooldown_periods
	_armed_ability_id = &""
	if not _save_current():
		return false
	state_changed.emit()
	return true


func advance_cooldowns(campaign_id: String, career_id: String, periods: int) -> bool:
	if periods < 1 or not _load_career(campaign_id, career_id):
		return false
	for ability_id: Variant in _cooldowns.keys():
		var remaining: int = maxi(0, ActionValue.to_int(_cooldowns[ability_id]) - periods)
		_cooldowns[str(ability_id)] = remaining
		if remaining == 0:
			var ability: AbilityDef = _catalog.abilities.get(StringName(str(ability_id)))
			if ability != null and ability.max_charges > 0:
				_charges[str(ability_id)] = ability.max_charges
	if not _save_current():
		return false
	state_changed.emit()
	return true


func _get_cooldowns(campaign_id: String, career_id: String) -> Dictionary:
	if not _load_career(campaign_id, career_id):
		return {}
	return _cooldowns.duplicate(true)


func _get_armed_id(campaign_id: String, career_id: String) -> StringName:
	if not _load_career(campaign_id, career_id):
		return &""
	return _armed_ability_id


func _begin_mutation(campaign_id: String, career_id: String) -> bool:
	if not _database.begin_transaction():
		return false
	if not _load_career(campaign_id, career_id):
		_database.rollback_transaction()
		return false
	_saving_transaction = true
	return true


func _finish_mutation(success: bool) -> bool:
	if success:
		success = _save_current()
	if success:
		success = _database.commit_transaction()
	if not success:
		_database.rollback_transaction()
		_saving_transaction = false
		_load_career(_campaign_id, _career_id)
		return false
	_saving_transaction = false
	state_changed.emit()
	return true


func _on_skills_changed() -> void:
	if _loading or _saving_transaction or _campaign_id.is_empty() or _career_id.is_empty():
		return
	var owns_transaction: bool = _database.begin_transaction()
	if not owns_transaction:
		return
	if _save_current() and _database.commit_transaction():
		state_changed.emit()
		return
	_database.rollback_transaction()
	_load_career(_campaign_id, _career_id)


func _save_current() -> bool:
	if _campaign_id.is_empty() or _career_id.is_empty():
		return false
	var skill_state: Dictionary = {
		"tree_data": _skills.to_data(),
		"armed_ability": str(_armed_ability_id),
		"cooldowns": _cooldowns.duplicate(true),
		"charges": _charges.duplicate(true),
	}
	return _career_engine.set_career_state_value(
		_campaign_id, _career_id, "skill_ability", skill_state
	)


func _pay_resources(institution_id: String, costs: Dictionary) -> bool:
	for key: Variant in costs:
		var amount: Variant = costs[key]
		if not (amount is int or amount is float) or ActionValue.to_float(amount) < 0.0:
			return false
		var rows: Array[Dictionary] = (
			_database
			. query(
				"""SELECT quantity FROM institutional_resources
			WHERE campaign_id = ? AND institution_id = ? AND resource_key = ?;""",
				[_campaign_id, institution_id, str(key)]
			)
		)
		if (
			rows.is_empty()
			or (ActionValue.to_float(rows[0].get("quantity", 0.0)) < ActionValue.to_float(amount))
		):
			return false
	for key: Variant in costs:
		if not (
			_database
			. execute(
				"""UPDATE institutional_resources SET quantity = quantity - ?
			WHERE campaign_id = ? AND institution_id = ? AND resource_key = ?;""",
				[ActionValue.to_float(costs[key]), _campaign_id, institution_id, str(key)]
			)
		):
			return false
	return true


func dispose() -> void:
	if not is_instance_valid(_skills):
		_skills = null
		return
	if _skills.changed.is_connected(_on_skills_changed):
		_skills.changed.disconnect(_on_skills_changed)
	_skills.free()
	_skills = null


func _notification(what: int) -> void:
	if what != NOTIFICATION_PREDELETE or not is_instance_valid(_skills):
		return
	if _skills.changed.is_connected(_on_skills_changed):
		_skills.changed.disconnect(_on_skills_changed)
	_skills.free()
	_skills = null


func _ready() -> bool:
	return _database != null and _database.is_open() and _catalog != null and _career_engine != null
