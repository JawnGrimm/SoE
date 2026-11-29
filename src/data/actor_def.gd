class_name ActorDef
extends Resource

@export var id: StringName = &""
@export var display_name: String = ""
@export var era_ids: Array[StringName] = []
@export var actor_kind: String = "person"
@export var lineage_id: StringName = &""
@export var lineage_name: String = ""
@export var lineage_type: String = "household"
@export var parent_lineage_id: StringName = &""
@export var parent_actor_id: StringName = &""
@export var lineage_role: String = ""
@export var role_keys: Array[StringName] = []
@export var metadata: Dictionary = {}
