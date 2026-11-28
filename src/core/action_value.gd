class_name ActionValue
extends RefCounted


static func to_int(value: Variant) -> int:
	return int(str(value))


static func to_float(value: Variant) -> float:
	return float(str(value))


static func to_bool(value: Variant) -> bool:
	var normalized: String = str(value).to_lower()
	return normalized == "true" or normalized == "1"


static func to_dictionary(value: Variant) -> Dictionary:
	return value if value is Dictionary else {}


static func effects_for_action(outcome: Dictionary, is_forged: bool) -> Dictionary:
	var selected: Variant = outcome.get("official", outcome)
	var effects: Dictionary = {}
	if selected is Dictionary:
		var selected_dictionary: Dictionary = selected
		effects = selected_dictionary.duplicate(true)
	if is_forged:
		var hidden: Variant = outcome.get("hidden", {})
		if hidden is Dictionary:
			var hidden_effects: Dictionary = hidden
			for key: Variant in hidden_effects:
				effects[key] = hidden_effects[key]
			effects["is_forged"] = true
	return effects
