class_name SoeDialogueBalloon
extends CanvasLayer

signal finished

var _dialogue_resource: DialogueResource
var _game_states: Array = []
var _next_id: String = ""

@onready var speaker_label: Label = %Speaker
@onready var dialogue_label: RichTextLabel = %Dialogue
@onready var response_list: VBoxContainer = %Responses
@onready var continue_button: Button = %Continue


func _ready() -> void:
	continue_button.pressed.connect(_on_continue_pressed)


func apply_theme(shared_theme: Theme) -> void:
	var panel: PanelContainer = get_node("Panel") as PanelContainer
	panel.theme = shared_theme


func start(
	with_dialogue_resource: DialogueResource = null, cue: String = "", extra_game_states: Array = []
) -> void:
	if is_instance_valid(with_dialogue_resource):
		_dialogue_resource = with_dialogue_resource
	if not is_instance_valid(_dialogue_resource):
		push_error("SoeDialogueBalloon requires a DialogueResource.")
		queue_free()
		return
	_game_states = [self] + extra_game_states
	_advance(cue)


func _advance(next_id: String) -> void:
	var line: DialogueLine = await _dialogue_resource.get_next_dialogue_line(next_id, _game_states)
	if line == null:
		finished.emit()
		queue_free()
		return
	speaker_label.text = line.character
	speaker_label.visible = not line.character.is_empty()
	dialogue_label.text = line.text
	_next_id = line.next_id
	for child: Node in response_list.get_children():
		response_list.remove_child(child)
		child.queue_free()
	continue_button.visible = line.responses.is_empty()
	for response: DialogueResponse in line.responses:
		var response_button: Button = Button.new()
		response_button.text = response.text
		response_button.pressed.connect(_advance.bind(response.next_id))
		response_list.add_child(response_button)


func _on_continue_pressed() -> void:
	_advance(_next_id)
