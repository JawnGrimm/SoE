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
	if key.begins_with("skill_") or key.begins_with("item_count_"):
		return 0
	if key in ["rank_value", "nabu_attitude", "cooked_books_count", "underworld_heat"]:
		return 0
	if key.ends_with("_id") or key == "career_path" or key == "mentor_milestone_kind":
		return ""
	return false


func complete_current_beat() -> bool:
	if _completion_attempted:
		return _completion_result
	if not _completion_callback.is_valid():
		return false
	var callback_result: Variant = _completion_callback.call()
	_completion_result = ActionValue.to_bool(callback_result)
	_completion_attempted = _completion_result
	return _completion_result


func resolve_marshland_choice(choice_id: String) -> bool:
	if _completion_attempted:
		return _completion_result
	if not _completion_callback.is_valid():
		return false
	var callback_result: Variant = _completion_callback.call(choice_id)
	_completion_result = ActionValue.to_bool(callback_result)
	_completion_attempted = _completion_result
	return _completion_result


func _is_readable_context_key(key: String) -> bool:
	return (
		key == "well_fed"
		or (
			key
			in [
				"career_path",
				"rank_value",
				"has_equipped_footwear",
				"has_equipped_clothing",
				"has_equipped_seal",
				"item_equipped_slot_footwear",
				"item_equipped_slot_clothing",
				"item_equipped_slot_seal",
				"equipped_footwear_id",
				"equipped_clothing_id",
				"equipped_seal_id",
				"gate_curfew_active",
				"broken_curfew",
				"nabu_attitude",
				"cooked_books_count",
				"underworld_heat",
				"heavy_cooked_books",
				"pending_nabu_milestone",
				"mentor_milestone_kind",
				"watch_backing",
				"marshland_authority",
				"current_location_id",
				"item_count_silver_shekel",
				"item_count_barley_rations",
			]
		)
		or key.begins_with("skill_")
		or key.begins_with("item_equipped_")
		or key.begins_with("piece_")
		or key.begins_with("file_flag_")
	)
