class_name EpicDossierPanel
extends Control

signal return_requested

@onready var _title: Label = %EpicTitle
@onready var _background: Label = %HistoricalBackground
@onready var _stage_title: Label = %StageTitle
@onready var _stage_narrative: Label = %StageNarrative
@onready var _pressures: Label = %CrisisPressures
@onready var _history: RichTextLabel = %HistoricalRecord
@onready var _return_button: Button = %ReturnButton


func _ready() -> void:
	_return_button.pressed.connect(func() -> void: return_requested.emit())


func configure(dossier: Dictionary) -> void:
	_title.text = str(dossier.get("title", "Epic Dossier"))
	_background.text = str(dossier.get("background", ""))
	_stage_title.text = str(dossier.get("stage_title", "No active stage"))
	_stage_narrative.text = str(dossier.get("stage_narrative", ""))
	var pressures_value: Variant = dossier.get("pressures", [])
	var pressures: Array = pressures_value if pressures_value is Array else []
	_pressures.text = "\n".join(PackedStringArray(pressures))
	var history_value: Variant = dossier.get("history", [])
	var history: Array = history_value if history_value is Array else []
	_history.text = "\n\n".join(PackedStringArray(history))
