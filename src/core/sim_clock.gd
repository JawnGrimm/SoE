class_name SimClock
extends RefCounted

var tick: int = 0


func advance(amount: int = 1) -> int:
	if amount < 0:
		return tick
	tick += amount
	return tick


func save_state() -> Dictionary:
	return {"tick": tick}


func load_state(snapshot: Dictionary) -> bool:
	if not snapshot.has("tick") or not snapshot["tick"] is int:
		return false
	var restored_tick: int = int(str(snapshot["tick"]))
	if restored_tick < 0:
		return false
	tick = restored_tick
	return true
