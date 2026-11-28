extends GdUnitTestSuite


func test_expression_evaluates_boolean_with_named_context() -> void:
	var evaluator: ConditionEvaluator = ConditionEvaluator.new()
	var context: Dictionary = {
		"has_authority": true,
		"resource_amount": 12,
	}
	var result: Dictionary = evaluator.evaluate_boolean(
		"has_authority and resource_amount >= 10", context
	)
	assert_bool(bool(result["ok"])).is_true()
	assert_bool(bool(result["value"])).is_true()
	assert_str(str(result["error"])).is_empty()


func test_expression_returns_valid_false_result() -> void:
	var evaluator: ConditionEvaluator = ConditionEvaluator.new()
	var result: Dictionary = evaluator.evaluate_boolean(
		"resource_amount > 10", {"resource_amount": 3}
	)
	assert_bool(bool(result["ok"])).is_true()
	assert_bool(bool(result["value"])).is_false()


func test_expression_rejects_invalid_syntax() -> void:
	var evaluator: ConditionEvaluator = ConditionEvaluator.new()
	assert_bool(evaluator.validate_expression("resource_amount >")).is_false()
	var result: Dictionary = evaluator.evaluate_boolean(
		"resource_amount >", {"resource_amount": 3}
	)
	assert_bool(bool(result["ok"])).is_false()
	assert_bool(bool(result["value"])).is_false()
	assert_bool(not str(result["error"]).is_empty()).is_true()


func test_expression_rejects_non_boolean_result() -> void:
	var evaluator: ConditionEvaluator = ConditionEvaluator.new()
	var result: Dictionary = evaluator.evaluate_boolean("resource_amount + 1", {
		"resource_amount": 3,
	})
	assert_bool(bool(result["ok"])).is_false()
	assert_bool(bool(result["value"])).is_false()


func test_expression_requires_all_referenced_inputs() -> void:
	var evaluator: ConditionEvaluator = ConditionEvaluator.new()
	var result: Dictionary = evaluator.evaluate_boolean("has_authority", {})
	assert_bool(bool(result["ok"])).is_false()
