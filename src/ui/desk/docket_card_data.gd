@tool
class_name DocketCardData
extends CardResource

@export var kind: StringName = &""
@export var definition_id: StringName = &""
@export var record_id: String = ""
@export var title: String = ""
@export var subtitle: String = ""
@export_multiline var body: String = ""
@export var footer: String = ""
@export var severity: int = 0
@export var progress: int = 0
@export var progress_total: int = 0
