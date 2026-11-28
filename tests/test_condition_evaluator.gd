extends GdUnitTestSuite


func test_expression_evaluates_boolean_with_named_context() -> void:
	var evaluator: ConditionEvaluator = ConditionEvaluator.new()
	var result: Dictionary = evaluator.evaluate_boolean(
		"has_authority and resource_amount >= 10", {"has_authority": true, "resource_amount": 12}
	)
	assert_that(result["ok"]).is_equal(true)
	assert_that(result["value"]).is_equal(true)


func test_expression_returns_valid_false_result() -> void:
	var evaluator: ConditionEvaluator = ConditionEvaluator.new()
	var result: Dictionary = evaluator.evaluate_boolean(
		"resource_amount > 10", {"resource_amount": 3}
	)
	assert_that(result["ok"]).is_equal(true)
	assert_that(result["value"]).is_equal(false)


func test_expression_detailed_validation_returns_empty_for_valid_parse() -> void:
	var evaluator: ConditionEvaluator = ConditionEvaluator.new()
	assert_str(evaluator.validate_expression_detailed("amount > 2", ["amount"])).is_empty()


func test_expression_detailed_validation_returns_parser_error() -> void:
	var evaluator: ConditionEvaluator = ConditionEvaluator.new()
	var detail: String = evaluator.validate_expression_detailed("amount >")
	assert_bool(not detail.is_empty()).is_true()


func test_expression_rejects_invalid_syntax_and_non_boolean_result() -> void:
	var evaluator: ConditionEvaluator = ConditionEvaluator.new()
	assert_bool(evaluator.validate_expression("amount >")).is_false()
	var result: Dictionary = evaluator.evaluate_boolean("amount + 1", {"amount": 3})
	assert_that(result["ok"]).is_equal(false)
	assert_bool(not str(result["error"]).is_empty()).is_true()


func test_expression_rejects_missing_inputs() -> void:
	var evaluator: ConditionEvaluator = ConditionEvaluator.new()
	var result: Dictionary = evaluator.evaluate_boolean("has_authority", {})
	assert_that(result["ok"]).is_equal(false)



func test_expression_resolves_stringname_context_keys() -> void:
	var evaluator: ConditionEvaluator = ConditionEvaluator.new()
	var result: Dictionary = evaluator.evaluate_boolean(
		"has_authority", {&"has_authority": true}
	)
	assert_that(result["ok"]).is_equal(true)
	assert_that(result["value"]).is_equal(true)


func test_expression_rejects_context_keys_with_duplicate_string_forms() -> void:
	var evaluator: ConditionEvaluator = ConditionEvaluator.new()
	var context: Dictionary = {1: true, &"1": false}
	var result: Dictionary = evaluator.evaluate_boolean("true", context)
	assert_that(result["ok"]).is_equal(false)
	assert_bool(str(result["error"]).contains("duplicate keys")).is_true()
