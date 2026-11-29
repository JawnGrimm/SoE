class_name ChallengeDef
extends Resource

@export var id: StringName = &""
@export var display_name: String = ""
@export var era_ids: Array[StringName] = []
@export_multiline var trigger_expr: String = ""
@export_multiline var dynamic_narrative_template: String = ""
@export_range(1, 5) var severity: int = 1
@export var resolution_options: Array[Dictionary] = []
@export var metadata: Dictionary = {}
