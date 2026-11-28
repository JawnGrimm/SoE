class_name ConditionEvaluator
extends RefCounted


func validate_expression(source: String, input_names: Array[String] = []) -> bool:
	return validate_expression_detailed(source, input_names).is_empty()


func validate_expression_detailed(source: String, input_names: Array[String] = []) -> String:
	if source.strip_edges().is_empty():
		return "Expression must not be empty."
	var expression: Expression = Expression.new()
	var parse_error: Error = expression.parse(source, PackedStringArray(input_names))
	if parse_error != OK:
		var detail: String = expression.get_error_text()
		return detail if not detail.is_empty() else error_string(parse_error)
	return ""


func evaluate_boolean(source: String, context: Dictionary) -> Dictionary:
	if source.strip_edges().is_empty():
		return _failure("Expression must not be empty.")
	var input_names: Array[String] = []
	var original_keys: Dictionary[String, Variant] = {}
	for key: Variant in context.keys():
		var input_name: String = str(key)
		if original_keys.has(input_name):
			return _failure(
				"Context contains duplicate keys after string conversion: %s" % input_name
			)
		input_names.append(input_name)
		original_keys[input_name] = key
	input_names.sort()
	var arguments: Array = []
	for input_name: String in input_names:
		arguments.append(context[original_keys[input_name]])
	var expression: Expression = Expression.new()
	var parse_error: Error = expression.parse(source, PackedStringArray(input_names))
	if parse_error != OK:
		return _failure(validate_expression_detailed(source, input_names))
	var result: Variant = expression.execute(arguments, null, false)
	if expression.has_execute_failed():
		return _failure("Expression execution failed: %s" % expression.get_error_text())
	if not result is bool:
		return _failure("Condition expression must evaluate to bool.")
	var boolean_result: bool = result
	return {"ok": true, "value": boolean_result, "error": ""}


func _failure(message: String) -> Dictionary:
	return {"ok": false, "value": false, "error": message}
