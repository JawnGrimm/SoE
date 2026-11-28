class_name EpicDef
extends Resource

@export var id: StringName = &""
@export var display_name: String = ""
@export var era_ids: Array[StringName] = []
@export_multiline var start_condition_expr: String = ""
@export var stages: Array[Dictionary] = []
@export var metadata: Dictionary = {}
