class_name ConditionEvaluator
extends RefCounted


func validate_expression(source: String, input_names: Array[String] = []) -> bool:
	if source.strip_edges().is_empty():
		return false
	var expression: Expression = Expression.new()
	var parse_error: int = expression.parse(source, input_names)
	return parse_error == OK


func evaluate_boolean(source: String, context: Dictionary) -> Dictionary:
	if source.strip_edges().is_empty():
		return _failure("Expression must not be empty.")

	var input_names: Array[String] = []
	for key: Variant in context.keys():
		input_names.append(str(key))
	input_names.sort()

	var arguments: Array = []
	for input_name: String in input_names:
		arguments.append(context[input_name])

	var expression: Expression = Expression.new()
	var parse_error: int = expression.parse(source, input_names)
	if parse_error != OK:
		return _failure("Expression parse failed: %s" % error_string(parse_error))

	var result: Variant = expression.execute(arguments, null, false)
	if expression.has_execute_failed():
		return _failure("Expression execution failed.")

	if typeof(result) != TYPE_BOOL:
		return _failure("Condition expression must evaluate to bool.")

	return {
		"ok": true,
		"value": result as bool,
		"error": "",
	}


func _failure(message: String) -> Dictionary:
	return {
		"ok": false,
		"value": false,
		"error": message,
	}
