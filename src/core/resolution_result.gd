class_name ResolutionResult
extends RefCounted

var accepted: bool = false
var result_code: StringName = &""
var message: String = ""
var resolved_tick: int = 0
var affected_record_ids: Array[String] = []
