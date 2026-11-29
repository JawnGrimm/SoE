class_name ItemDef
extends Resource

@export var id: StringName = &""
@export var display_name: String = ""
@export_multiline var description: String = ""
@export var item_kind: StringName = &""
@export_range(1, 9999, 1) var max_stack: int = 1
@export var metadata: Dictionary = {}
@export var passive_modifiers: Dictionary = {}
@export var equip_slot: StringName = &""
