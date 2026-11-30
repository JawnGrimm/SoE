class_name ContentValidator
extends RefCounted

var _evaluator: ConditionEvaluator = ConditionEvaluator.new()


func validate(catalog: ContentCatalog) -> PackedStringArray:
	var errors: PackedStringArray = []
	if catalog == null:
		errors.append("Catalog is null.")
		return errors

	var ids: Dictionary[StringName, bool] = {}
	var eras: Dictionary[StringName, bool] = {}
	var actors: Dictionary[StringName, bool] = {}
	var careers: Dictionary[StringName, bool] = {}
	var institutions: Dictionary[StringName, bool] = {}
	var orders: Dictionary[int, bool] = {}

	for resource: Resource in catalog.definitions:
		var id: StringName = _id(resource)
		if id == &"":
			errors.append("Definition id is empty.")
		elif ids.has(id):
			errors.append("Duplicate global id: %s" % id)
		else:
			ids[id] = true

		if _display_name(resource).strip_edges().is_empty():
			errors.append("Definition %s display_name is empty." % id)

		if resource is EraDef:
			var era: EraDef = resource as EraDef
			eras[era.id] = true
			if era.order_index < 0:
				errors.append("Era %s order_index must be >= 0." % era.id)
			elif orders.has(era.order_index):
				errors.append("Duplicate era order_index %d." % era.order_index)
			else:
				orders[era.order_index] = true
			_nonempty(era.resource_keys, "Era.resource_keys", errors)
			_nonempty(era.skill_keys, "Era.skill_keys", errors)
			_expr(era.transition_expr, "Era.transition_expr", errors)

		elif resource is ActorDef:
			var actor: ActorDef = resource as ActorDef
			actors[actor.id] = true
			_nonempty(actor.era_ids, "Actor.era_ids", errors)
			if actor.actor_kind.strip_edges().is_empty():
				errors.append("Actor %s actor_kind is required." % actor.id)
			if actor.lineage_id == &"" or actor.lineage_name.strip_edges().is_empty():
				errors.append("Actor %s requires authored lineage_id and lineage_name." % actor.id)
			if actor.role_keys.is_empty():
				errors.append("Actor %s requires at least one role_key." % actor.id)

		elif resource is CareerDef:
			var career: CareerDef = resource as CareerDef
			careers[career.id] = true
			_nonempty(career.available_era_ids, "Career.available_era_ids", errors)
			_nonempty(career.ranks, "Career.ranks", errors)
			_nonempty(career.primary_skill_keys, "Career.primary_skill_keys", errors)
			var rank_ids: Dictionary[StringName, bool] = {}
			for rank: Dictionary in career.ranks:
				var rank_id: StringName = StringName(str(rank.get("id", "")))
				var rank_name: String = str(rank.get("display_name", ""))
				if rank_id == &"" or rank_name.strip_edges().is_empty():
					errors.append("Career rank requires id and display_name.")
				var minimum_xp: Variant = rank.get("min_xp", null)
				if not minimum_xp is int:
					errors.append("Career rank min_xp must be an integer.")
				else:
					var minimum_xp_value: int = minimum_xp
					if minimum_xp_value < 0:
						errors.append("Career rank min_xp must be non-negative.")
				if rank_ids.has(rank_id):
					errors.append("Duplicate career rank id %s." % rank_id)
				rank_ids[rank_id] = true

		elif resource is InstitutionDef:
			var institution: InstitutionDef = resource as InstitutionDef
			institutions[institution.id] = true
			_nonempty(institution.era_ids, "Institution.era_ids", errors)

		elif resource is AssignmentDef:
			var assignment: AssignmentDef = resource as AssignmentDef
			_nonempty(assignment.era_ids, "Assignment.era_ids", errors)
			_nonempty(assignment.allowed_actions, "Assignment.allowed_actions", errors)
			_expr(assignment.precondition_expr, "Assignment.precondition_expr", errors)
			if assignment.base_exposure_risk < 0.0 or assignment.base_exposure_risk > 1.0:
				errors.append("Assignment.base_exposure_risk must be in [0, 1].")
			for action: StringName in assignment.allowed_actions:
				var has_symbol_key: bool = assignment.action_outcomes.has(action)
				var has_string_key: bool = assignment.action_outcomes.has(str(action))
				if not has_symbol_key and not has_string_key:
					errors.append(
						"Assignment %s has no action_outcomes for %s." % [assignment.id, action]
					)
			_validate_assignment_details(assignment, catalog, errors)

		elif resource is ChallengeDef:
			var challenge: ChallengeDef = resource as ChallengeDef
			_nonempty(challenge.era_ids, "Challenge.era_ids", errors)
			_nonempty(challenge.resolution_options, "Challenge.resolution_options", errors)
			if challenge.severity < 1 or challenge.severity > 5:
				errors.append("Challenge.severity must be 1..5.")
			if challenge.trigger_expr.strip_edges().is_empty():
				errors.append("Challenge.trigger_expr is required.")
			else:
				_expr(challenge.trigger_expr, "Challenge.trigger_expr", errors)
			if not challenge.dynamic_narrative_template.strip_edges().is_empty():
				var ledger_value: Variant = challenge.metadata.get("grudge_ledger", null)
				var ledger: Dictionary = ledger_value if ledger_value is Dictionary else {}
				if ledger.is_empty():
					errors.append(
						(
							"Challenge %s dynamic narrative requires grudge_ledger configuration."
							% challenge.id
						)
					)
				var history_periods: int = ActionValue.to_int(ledger.get("history_periods", 0))
				var max_grudges: int = ActionValue.to_int(ledger.get("max_unresolved_grudges", 0))
				var auditor_id: StringName = StringName(str(ledger.get("auditor_actor_id", "")))
				if history_periods < 1 or max_grudges < 1:
					errors.append(
						(
							"Challenge %s grudge history and query limits must be positive."
							% challenge.id
						)
					)
				if not catalog.actors.has(auditor_id):
					errors.append(
						(
							"Challenge %s references unknown Auditor ActorDef %s."
							% [challenge.id, auditor_id]
						)
					)
				else:
					var auditor: ActorDef = catalog.actors[auditor_id]
					var shared_era: bool = false
					for era_id: StringName in challenge.era_ids:
						if auditor.era_ids.has(era_id):
							shared_era = true
					if not shared_era:
						errors.append(
							(
								"Challenge %s Auditor is not authored for any challenge era."
								% challenge.id
							)
						)
				var weights_value: Variant = ledger.get("event_weights", null)
				var weights: Dictionary = weights_value if weights_value is Dictionary else {}
				if weights.is_empty():
					errors.append(
						(
							"Challenge %s grudge event_weights must be a non-empty Dictionary."
							% challenge.id
						)
					)
				else:
					for event_key: Variant in weights:
						var weight: Variant = weights[event_key]
						if (
							str(event_key).strip_edges().is_empty()
							or not weight is int
							or weight <= 0
						):
							(
								errors
								. append(
									(
										"Challenge %s grudge weights require non-empty keys and positive integers."
										% challenge.id
									)
								)
							)
				var relationship_terms_value: Variant = ledger.get("relationship_terms", null)
				var relationship_terms: Dictionary = (
					relationship_terms_value if relationship_terms_value is Dictionary else {}
				)
				if relationship_terms.is_empty():
					errors.append(
						"Challenge %s requires authored relationship_terms." % challenge.id
					)
				if str(ledger.get("institutional_relationship_label", "")).strip_edges().is_empty():
					errors.append(
						(
							"Challenge %s requires an institutional relationship fallback."
							% challenge.id
						)
					)
			var option_ids: Dictionary[StringName, bool] = {}
			for option: Dictionary in challenge.resolution_options:
				var option_id: StringName = StringName(str(option.get("id", "")))
				var option_label: String = str(option.get("label", ""))
				if option_id == &"" or option_label.strip_edges().is_empty():
					errors.append("Challenge resolution option requires id and label.")
				if option_ids.has(option_id):
					errors.append("Duplicate resolution option id %s." % option_id)
				option_ids[option_id] = true
				if not option.get("effects", null) is Dictionary:
					errors.append("Challenge option effects must be Dictionary.")
				var condition_value: Variant = option.get("condition_expr", null)
				if not condition_value is String:
					errors.append("Challenge option condition_expr must be a String.")
				else:
					var condition: String = condition_value
					if not condition.is_empty():
						_expr(condition, "Challenge option condition_expr", errors)

		elif resource is ItemDef:
			var item: ItemDef = resource as ItemDef
			if (
				item.item_kind
				not in [
					&"seal",
					&"stylus",
					&"clothing",
					&"footwear",
					&"currency",
					&"writ",
					&"contraband",
					&"supply",
					&"consumable"
				]
			):
				errors.append("Item %s has an unsupported item_kind." % item.id)
			if item.max_stack < 1:
				errors.append("Item %s max_stack must be >= 1." % item.id)
			if not item.equip_slot.is_empty():
				if (
					item.item_kind != item.equip_slot
					or item.equip_slot not in [&"seal", &"stylus", &"clothing", &"footwear"]
				):
					errors.append(
						"Item %s equip_slot must match a supported equipment kind." % item.id
					)
			elif item.item_kind in [&"clothing", &"footwear"]:
				errors.append("Item %s requires an equipment slot." % item.id)
			if item.metadata.has("bazaar_price"):
				var bazaar_price: Variant = item.metadata["bazaar_price"]
				if not bazaar_price is int or bazaar_price < 1:
					errors.append("Item %s bazaar_price must be a positive integer." % item.id)
			for modifier: Variant in item.passive_modifiers.values():
				if not (modifier is int or modifier is float):
					errors.append("Item %s passive modifiers must be numeric." % item.id)

		elif resource is AbilityDef:
			var ability: AbilityDef = resource as AbilityDef
			if ability.cooldown_periods < 0 or ability.charge_cost < 0 or ability.max_charges < 0:
				errors.append("Ability cooldown and charge values must be non-negative.")
			if ability.effect_kind.is_empty():
				errors.append("Ability %s effect_kind is required." % ability.id)
			if ability.charge_cost > 0 and ability.max_charges < ability.charge_cost:
				errors.append("Ability %s charge_cost exceeds max_charges." % ability.id)
			_expr(ability.precondition_expr, "Ability.precondition_expr", errors)
			for cost: Variant in ability.resource_cost.values():
				if not (cost is int or cost is float) or ActionValue.to_float(cost) < 0.0:
					errors.append("Ability resource costs must be non-negative numbers.")
			for bonus: Variant in ability.skill_bonus.values():
				if not (bonus is int or bonus is float):
					errors.append("Ability skill_bonus values must be numeric.")

		elif resource is TKSkillTree:
			var tree: TKSkillTree = resource as TKSkillTree
			for problem: String in tree.validate():
				errors.append("Skill tree %s: %s" % [tree.id, problem])
			for skill: TKSkill in tree.skills:
				if (
					skill != null
					and not skill.ability.is_empty()
					and not catalog.abilities.has(skill.ability)
				):
					errors.append(
						"Skill %s unlocks unknown ability %s." % [skill.id, skill.ability]
					)

		elif resource is EpicDef:
			var epic: EpicDef = resource as EpicDef
			_nonempty(epic.era_ids, "Epic.era_ids", errors)
			_nonempty(epic.stages, "Epic.stages", errors)
			if epic.start_condition_expr.strip_edges().is_empty():
				errors.append("Epic.start_condition_expr is required.")
			else:
				_expr(epic.start_condition_expr, "Epic.start_condition_expr", errors)
			var stage_ids: Dictionary[StringName, bool] = {}
			for stage_index: int in range(epic.stages.size()):
				var stage: Dictionary = epic.stages[stage_index]
				var stage_id: StringName = StringName(str(stage.get("id", "")))
				if stage_id == &"":
					errors.append("Epic stage id is required.")
				if stage_ids.has(stage_id):
					errors.append("Duplicate epic stage id %s." % stage_id)
				stage_ids[stage_id] = true
				var advance_value: Variant = stage.get("advance_expr", null)
				if not advance_value is String:
					errors.append("Epic stage advance_expr must be a String.")
				else:
					var advance: String = advance_value
					if advance.is_empty():
						if stage_index < epic.stages.size() - 1:
							errors.append("Non-terminal Epic stage advance_expr must not be empty.")
					else:
						_expr(advance, "Epic stage advance_expr", errors)
				if not stage.get("effects", null) is Dictionary:
					errors.append("Epic stage effects must be Dictionary.")

	for actor: ActorDef in catalog.actors.values():
		_refs(actor.era_ids, eras, "Actor.era_ids", errors)
		if actor.parent_actor_id != &"" and not actors.has(actor.parent_actor_id):
			errors.append(
				"Actor %s references unknown parent actor %s." % [actor.id, actor.parent_actor_id]
			)
	for career: CareerDef in catalog.careers.values():
		_refs(career.available_era_ids, eras, "Career.available_era_ids", errors)
		var tree_ids_value: Variant = career.metadata.get("skill_tree_ids", [])
		if not tree_ids_value is Array:
			errors.append("Career %s skill_tree_ids must be an Array." % career.id)
		else:
			for tree_id_value: Variant in tree_ids_value:
				if not catalog.skill_trees.has(StringName(str(tree_id_value))):
					errors.append(
						"Career %s references unknown skill tree %s." % [career.id, tree_id_value]
					)
	for institution: InstitutionDef in catalog.institutions.values():
		_refs(institution.era_ids, eras, "Institution.era_ids", errors)
	for assignment: AssignmentDef in catalog.assignments.values():
		if ActionValue.to_bool(assignment.metadata.get("dynamic_slip", false)):
			continue
		_refs(assignment.era_ids, eras, "Assignment.era_ids", errors)
		_refs(assignment.career_ids, careers, "Assignment.career_ids", errors)
		_refs(assignment.institution_ids, institutions, "Assignment.institution_ids", errors)
		_validate_assignment_metadata(assignment, catalog, errors)
	for challenge: ChallengeDef in catalog.challenges.values():
		_refs(challenge.era_ids, eras, "Challenge.era_ids", errors)
	for epic: EpicDef in catalog.epics.values():
		_refs(epic.era_ids, eras, "Epic.era_ids", errors)
	return errors


func _validate_assignment_metadata(
	assignment: AssignmentDef, catalog: ContentCatalog, errors: PackedStringArray
) -> void:
	var pay_profile_id: String = str(assignment.metadata.get("pay_profile", "")).strip_edges()
	if not pay_profile_id.is_empty():
		for era_id: StringName in assignment.era_ids:
			var era: EraDef = catalog.eras.get(era_id)
			if era == null:
				continue
			var profiles_value: Variant = era.metadata.get("pay_profiles", {})
			if not profiles_value is Dictionary:
				errors.append(
					(
						"Era %s pay_profiles must be a Dictionary to validate Assignment %s."
						% [era_id, assignment.id]
					)
				)
			else:
				var profiles: Dictionary = profiles_value
				if not profiles.has(pay_profile_id):
					errors.append(
						(
							"Assignment %s references unknown pay_profile %s for era %s."
							% [assignment.id, pay_profile_id, era_id]
						)
					)
	for actor_field: String in ["petitioner_id", "beneficiary_actor_id", "victim_actor_id"]:
		var actor_id: StringName = StringName(
			str(assignment.metadata.get(actor_field, "")).strip_edges()
		)
		if not actor_id.is_empty() and not catalog.actors.has(actor_id):
			errors.append(
				"Assignment %s references unknown %s %s." % [assignment.id, actor_field, actor_id]
			)


func _id(resource: Resource) -> StringName:
	var result: StringName = &""
	if resource is EraDef:
		result = (resource as EraDef).id
	elif resource is ActorDef:
		result = (resource as ActorDef).id
	elif resource is CareerDef:
		result = (resource as CareerDef).id
	elif resource is InstitutionDef:
		result = (resource as InstitutionDef).id
	elif resource is AssignmentDef:
		result = (resource as AssignmentDef).id
	elif resource is ChallengeDef:
		result = (resource as ChallengeDef).id
	elif resource is EpicDef:
		result = (resource as EpicDef).id
	elif resource is AbilityDef:
		result = (resource as AbilityDef).id
	elif resource is ItemDef:
		result = (resource as ItemDef).id
	elif resource is TKSkillTree:
		result = (resource as TKSkillTree).id
	return result


func _display_name(resource: Resource) -> String:
	var result: String = ""
	if resource is EraDef:
		result = (resource as EraDef).display_name
	elif resource is ActorDef:
		result = (resource as ActorDef).display_name
	elif resource is CareerDef:
		result = (resource as CareerDef).display_name
	elif resource is InstitutionDef:
		result = (resource as InstitutionDef).display_name
	elif resource is AssignmentDef:
		result = (resource as AssignmentDef).display_name
	elif resource is ChallengeDef:
		result = (resource as ChallengeDef).display_name
	elif resource is EpicDef:
		result = (resource as EpicDef).display_name
	elif resource is AbilityDef:
		result = (resource as AbilityDef).display_name
	elif resource is ItemDef:
		result = (resource as ItemDef).display_name
	elif resource is TKSkillTree:
		result = (resource as TKSkillTree).get_title()
	return result


func _nonempty(values: Array, label: String, errors: PackedStringArray) -> void:
	if values.is_empty():
		errors.append("%s must not be empty." % label)


func _refs(
	values: Array[StringName],
	known: Dictionary[StringName, bool],
	label: String,
	errors: PackedStringArray
) -> void:
	for value: StringName in values:
		if not known.has(value):
			errors.append("%s contains dangling reference %s." % [label, value])


func _expr(source: String, label: String, errors: PackedStringArray) -> void:
	if source.is_empty():
		return
	var detail: String = _evaluator.validate_expression_detailed(source)
	if not detail.is_empty():
		errors.append("%s invalid: %s" % [label, detail])


func _validate_assignment_details(
	assignment: AssignmentDef, catalog: ContentCatalog, errors: PackedStringArray
) -> void:
	if assignment.size not in [&"slip", &"errand", &"commission"]:
		errors.append("Assignment %s size must be slip, errand, or commission." % assignment.id)
	if assignment.deadline_periods < 0:
		errors.append("Assignment %s deadline_periods must be >= 0." % assignment.id)
	if assignment.size != &"slip":
		if assignment.deadline_periods < 1:
			errors.append("Assignment %s non-Slip deadline_periods must be > 0." % assignment.id)
		if assignment.beats.is_empty():
			errors.append(
				"Assignment %s non-Slip definitions require at least one beat." % assignment.id
			)

	var beat_ids: Dictionary[String, bool] = {}
	for beat_index: int in range(assignment.beats.size()):
		var beat: Dictionary = assignment.beats[beat_index]
		var prefix: String = "Assignment %s beat %d" % [assignment.id, beat_index]
		var beat_id: String = str(beat.get("id", "")).strip_edges()
		var label: String = str(beat.get("label", "")).strip_edges()
		var beat_kind: String = str(beat.get("beat_kind", "")).strip_edges()
		if beat_id.is_empty() or label.is_empty():
			errors.append("%s requires non-empty id and label." % prefix)
		elif beat_ids.has(beat_id):
			errors.append("%s duplicates beat id %s." % [prefix, beat_id])
		beat_ids[beat_id] = true
		if beat_kind not in ["dialogue", "travel", "inspect", "check"]:
			errors.append("%s beat_kind must be dialogue, travel, inspect, or check." % prefix)
		var location_id: String = str(beat.get("location_id", "")).strip_edges()
		if (
			not location_id.is_empty()
			and not _assignment_has_location(assignment, catalog, location_id)
		):
			errors.append("%s references unknown location_id %s." % [prefix, location_id])
		var dialogue_path: String = str(beat.get("dialogue_path", "")).strip_edges()
		if (
			not dialogue_path.is_empty()
			and not (ResourceLoader.exists(dialogue_path) or FileAccess.file_exists(dialogue_path))
		):
			errors.append("%s dialogue_path does not exist: %s." % [prefix, dialogue_path])
		var requires_value: Variant = beat.get("requires_expr", "")
		if not requires_value is String:
			errors.append("%s requires_expr must be a String." % prefix)
		elif not str(requires_value).is_empty():
			_expr(str(requires_value), "%s requires_expr" % prefix, errors)
		var pieces_value: Variant = beat.get("grants_pieces", [])
		if not pieces_value is Array:
			errors.append("%s grants_pieces must be an Array." % prefix)
		else:
			for piece_value: Variant in pieces_value:
				if not piece_value is String or str(piece_value).strip_edges().is_empty():
					errors.append("%s grants_pieces entries must be non-empty Strings." % prefix)
		if not beat.get("grants_flags", {}) is Dictionary:
			errors.append("%s grants_flags must be a Dictionary." % prefix)

	var margin_ids: Dictionary[String, bool] = {}
	for margin_index: int in range(assignment.margin_options.size()):
		var margin: Dictionary = assignment.margin_options[margin_index]
		var prefix: String = "Assignment %s margin %d" % [assignment.id, margin_index]
		var margin_id: String = str(margin.get("id", "")).strip_edges()
		var label: String = str(margin.get("label", "")).strip_edges()
		if margin_id.is_empty() or label.is_empty():
			errors.append("%s requires non-empty id and label." % prefix)
		elif margin_ids.has(margin_id):
			errors.append("%s duplicates margin id %s." % [prefix, margin_id])
		margin_ids[margin_id] = true
		var requires_value: Variant = margin.get("requires_expr", "")
		if not requires_value is String:
			errors.append("%s requires_expr must be a String." % prefix)
		elif not str(requires_value).is_empty():
			_expr(str(requires_value), "%s requires_expr" % prefix, errors)
		var effects_value: Variant = margin.get("effects", {})
		if not effects_value is Dictionary:
			errors.append("%s effects must be a Dictionary." % prefix)
			continue
		var effects: Dictionary = effects_value
		var tags_value: Variant = effects.get("record_tags", margin.get("record_tags", []))
		if not tags_value is Array:
			errors.append("%s record_tags must be an Array." % prefix)
		for delta_key: String in ["skill_deltas", "resource_deltas", "actor_attribute_deltas"]:
			var deltas_value: Variant = effects.get(delta_key, {})
			if not deltas_value is Dictionary:
				errors.append("%s %s must be a Dictionary." % [prefix, delta_key])
				continue
			var delta_dictionary: Dictionary = deltas_value
			for delta: Variant in delta_dictionary.values():
				if delta_key == "skill_deltas":
					if not delta is int:
						errors.append("%s skill_deltas values must be integers." % prefix)
				elif not (delta is int or delta is float):
					errors.append("%s %s values must be numeric." % [prefix, delta_key])
		var risk_value: Variant = effects.get(
			"exposure_risk_delta", margin.get("exposure_risk_delta", 0.0)
		)
		if not (risk_value is int or risk_value is float):
			errors.append("%s exposure_risk_delta must be numeric." % prefix)


func _assignment_has_location(
	assignment: AssignmentDef, catalog: ContentCatalog, location_id: String
) -> bool:
	for era_id: StringName in assignment.era_ids:
		var era: EraDef = catalog.eras.get(era_id)
		if era == null:
			continue
		var graph_path: String = str(era.metadata.get("location_graph_path", ""))
		if graph_path.is_empty() or not ResourceLoader.exists(graph_path):
			continue
		var graph: Resource = load(graph_path)
		if graph == null:
			continue
		var nodes_value: Variant = graph.get("nodes")
		if not nodes_value is Array:
			continue
		var graph_nodes: Array = nodes_value
		for node_value: Variant in graph_nodes:
			if node_value is Resource:
				var node_resource: Resource = node_value
				if str(node_resource.get("id")) == location_id:
					return true
	return false
