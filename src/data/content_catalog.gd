class_name ContentCatalog
extends RefCounted

var eras: Dictionary[StringName, EraDef] = {}
var actors: Dictionary[StringName, ActorDef] = {}
var careers: Dictionary[StringName, CareerDef] = {}
var institutions: Dictionary[StringName, InstitutionDef] = {}
var assignments: Dictionary[StringName, AssignmentDef] = {}
var challenges: Dictionary[StringName, ChallengeDef] = {}
var epics: Dictionary[StringName, EpicDef] = {}
var abilities: Dictionary[StringName, AbilityDef] = {}
var items: Dictionary[StringName, ItemDef] = {}
var skill_trees: Dictionary[StringName, TKSkillTree] = {}
var definitions: Array[Resource] = []


func load_from_group(group: ResourceGroup) -> bool:
	if group == null:
		return false
	return load_from_resources(group.load_all())


func load_from_group_path(group_path: String) -> bool:
	var loaded: Resource = load(group_path)
	if not loaded is ResourceGroup:
		return false
	return load_from_group(loaded as ResourceGroup)


func load_from_resources(resources: Array[Resource]) -> bool:
	_clear()
	for resource: Resource in resources:
		if resource == null or not _is_supported_definition(resource):
			continue
		if not _add_definition(resource):
			_clear()
			return false
		definitions.append(resource)
	return true


func _is_supported_definition(resource: Resource) -> bool:
	return (
		resource is EraDef
		or resource is ActorDef
		or resource is CareerDef
		or resource is InstitutionDef
		or resource is AssignmentDef
		or resource is ChallengeDef
		or resource is EpicDef
		or resource is AbilityDef
		or resource is ItemDef
		or resource is TKSkillTree
	)


func get_definition(id: StringName) -> Resource:
	for index: Dictionary in [
		eras,
		actors,
		careers,
		institutions,
		assignments,
		challenges,
		epics,
		abilities,
		items,
		skill_trees
	]:
		if index.has(id):
			var candidate: Variant = index[id]
			if candidate is Resource:
				return candidate
	return null


func _add_definition(definition: Resource) -> bool:
	var id: StringName = &""
	if definition is EraDef:
		id = (definition as EraDef).id
	elif definition is ActorDef:
		id = (definition as ActorDef).id
	elif definition is CareerDef:
		id = (definition as CareerDef).id
	elif definition is InstitutionDef:
		id = (definition as InstitutionDef).id
	elif definition is AssignmentDef:
		id = (definition as AssignmentDef).id
	elif definition is ChallengeDef:
		id = (definition as ChallengeDef).id
	elif definition is EpicDef:
		id = (definition as EpicDef).id
	elif definition is AbilityDef:
		id = (definition as AbilityDef).id
	elif definition is ItemDef:
		id = (definition as ItemDef).id
	elif definition is TKSkillTree:
		id = (definition as TKSkillTree).id
	else:
		return false
	if id == &"" or get_definition(id) != null:
		return false
	if definition is EraDef:
		eras[id] = definition as EraDef
	elif definition is ActorDef:
		actors[id] = definition as ActorDef
	elif definition is CareerDef:
		careers[id] = definition as CareerDef
	elif definition is InstitutionDef:
		institutions[id] = definition as InstitutionDef
	elif definition is AssignmentDef:
		assignments[id] = definition as AssignmentDef
	elif definition is ChallengeDef:
		challenges[id] = definition as ChallengeDef
	elif definition is EpicDef:
		epics[id] = definition as EpicDef
	elif definition is AbilityDef:
		abilities[id] = definition as AbilityDef
	elif definition is ItemDef:
		items[id] = definition as ItemDef
	elif definition is TKSkillTree:
		skill_trees[id] = definition as TKSkillTree
	return true


func _clear() -> void:
	eras.clear()
	actors.clear()
	careers.clear()
	institutions.clear()
	assignments.clear()
	challenges.clear()
	epics.clear()
	abilities.clear()
	items.clear()
	skill_trees.clear()
	definitions.clear()
