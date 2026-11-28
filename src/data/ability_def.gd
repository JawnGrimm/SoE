class_name AbilityDef
extends Resource

@export var id: StringName = &""
@export var display_name: String = ""
@export_range(0, 1000) var cooldown_periods: int = 0
@export var resource_cost: Dictionary = {}
@export_range(0, 1000) var charge_cost: int = 0
@export_range(0, 1000) var max_charges: int = 0
@export var effect_kind: StringName = &""
@export var modifiers: Dictionary = {}
@export var exposure_risk_delta: float = 0.0
@export var skill_bonus: Dictionary = {}
@export var unlocks_action_tag: StringName = &""
@export var precondition_expr: String = ""
@export var effects: Dictionary = {}
