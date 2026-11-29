class_name OpenFileDialogueState
extends RefCounted

var _read_only_context: Dictionary = {}
var _completion_callback: Callable
var _completion_attempted: bool = false
var _completion_result: bool = false


func configure(context: Dictionary, completion_callback: Callable) -> void:
	_read_only_context.clear()
	for key: Variant in context:
		var context_key: String = str(key)
		if _is_readable_context_key(context_key):
			_read_only_context[context_key] = context[key]
	_completion_callback = completion_callback
	_completion_attempted = false
	_completion_result = false


func read_context(key: String) -> Variant:
	if not _is_readable_context_key(key):
		return null
	if _read_only_context.has(key):
		return _read_only_context[key]
	return 0 if key.begins_with("skill_") else false


func complete_current_beat() -> bool:
	if _completion_attempted:
		return _completion_result
	_completion_attempted = true
	if not _completion_callback.is_valid():
		return false
	var callback_result: Variant = _completion_callback.call()
	_completion_result = ActionValue.to_bool(callback_result)
	return _completion_result


func _is_readable_context_key(key: String) -> bool:
	return (
		key == "well_fed"
		or key.begins_with("skill_")
		or key.begins_with("item_equipped_")
		or key.begins_with("piece_")
		or key.begins_with("file_flag_")
	)
