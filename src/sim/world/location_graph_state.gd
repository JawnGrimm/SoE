class_name LocationGraphState
extends RefCounted


static func apply_overrides(runtime: LocationGraphRuntime, overrides: Dictionary) -> void:
	for route_key: Variant in overrides.keys():
		var parts: PackedStringArray = str(route_key).split("|", false, 1)
		if parts.size() != 2:
			continue
		var override_text: String = str(overrides[route_key])
		var should_lock: bool = override_text.to_lower() == "true" or override_text == "1"
		if should_lock:
			runtime.lock_edge(parts[0], parts[1])
		else:
			runtime.unlock_edge(parts[0], parts[1])
