class_name SimRng
extends RefCounted

var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func seed_rng(value: int) -> void:
	_rng.seed = value


func next_uint32() -> int:
	return _rng.randi()


func next_int(minimum: int, maximum: int) -> int:
	return _rng.randi_range(minimum, maximum)


func randf() -> float:
	return _rng.randf()


func save_state() -> Dictionary:
	return {
		"seed": _rng.seed,
		"state": _rng.state,
	}


func load_state(snapshot: Dictionary) -> bool:
	if not snapshot.has("seed") or not snapshot.has("state"):
		return false
	if not snapshot["seed"] is int or not snapshot["state"] is int:
		return false
	_rng.seed = int(str(snapshot["seed"]))
	_rng.state = int(str(snapshot["state"]))
	return true
