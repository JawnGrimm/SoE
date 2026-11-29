class_name AssignmentDef
extends Resource

@export var id: StringName = &""
@export var display_name: String = ""
@export var era_ids: Array[StringName] = []
@export var career_ids: Array[StringName] = []
@export var institution_ids: Array[StringName] = []
@export var required_skills: Dictionary = {}
@export var allowed_actions: Array[StringName] = []
@export var forgery_allowed: bool = false
@export var base_exposure_risk: float = 0.0
@export_multiline var precondition_expr: String = ""
@export var action_outcomes: Dictionary = {}
@export var size: StringName = &"slip"
@export var deadline_periods: int = 0
@export var beats: Array[Dictionary] = []
@export var margin_options: Array[Dictionary] = []
@export var metadata: Dictionary = {}
