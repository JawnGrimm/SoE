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
