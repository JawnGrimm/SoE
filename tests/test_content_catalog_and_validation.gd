extends GdUnitTestSuite


func _fixture_group() -> ResourceGroup:
	return load("res://tests/fixtures/fixture_group.tres") as ResourceGroup


func _fixture_resources() -> Array[Resource]:
	return _fixture_group().load_all()


func _catalog(resources: Array[Resource]) -> ContentCatalog:
	var catalog: ContentCatalog = ContentCatalog.new()
	catalog.load_from_resources(resources)
	return catalog


func test_resource_group_loads_all_six_fixture_schemas() -> void:
	var group: ResourceGroup = _fixture_group()
	var resources: Array[Resource] = group.load_all()
	assert_int(resources.size()).is_equal(6)
	var catalog: ContentCatalog = ContentCatalog.new()
	assert_bool(catalog.load_from_group(group)).is_true()
	assert_int(catalog.definitions.size()).is_equal(6)
	assert_bool(catalog.get_definition(&"assignment_fixture") is AssignmentDef).is_true()


func test_explicit_resource_array_load_and_cross_linked_content_validate() -> void:
	var catalog: ContentCatalog = _catalog(_fixture_resources())
	assert_int(ContentValidator.new().validate(catalog).size()).is_equal(0)


func test_duplicate_ids_are_rejected_by_catalog() -> void:
	var resources: Array[Resource] = _fixture_resources()
	resources.append(resources[0].duplicate(true))
	var catalog: ContentCatalog = ContentCatalog.new()
	assert_bool(catalog.load_from_resources(resources)).is_false()


func test_duplicate_era_order_index_fails_validation() -> void:
	var resources: Array[Resource] = _fixture_resources()
	var first_era: EraDef = null
	for resource: Resource in resources:
		if resource is EraDef:
			first_era = resource as EraDef
			break
	assert_object(first_era).is_not_null()
	if first_era == null:
		return
	var second_era: EraDef = first_era.duplicate(true) as EraDef
	second_era.id = &"era_fixture_two"
	resources.append(second_era)
	var catalog: ContentCatalog = _catalog(resources)
	assert_bool(ContentValidator.new().validate(catalog).is_empty()).is_false()


func test_dangling_cross_reference_fails_validation() -> void:
	var resources: Array[Resource] = _fixture_resources()
	var career: CareerDef = null
	for resource: Resource in resources:
		if resource is CareerDef:
			career = resource as CareerDef
	career.available_era_ids = [&"missing_era"]
	var catalog: ContentCatalog = _catalog(resources)
	assert_bool(ContentValidator.new().validate(catalog).is_empty()).is_false()


func test_missing_action_outcome_fails_validation() -> void:
	var resources: Array[Resource] = _fixture_resources()
	var assignment: AssignmentDef = null
	for resource: Resource in resources:
		if resource is AssignmentDef:
			assignment = resource as AssignmentDef
	assignment.action_outcomes.clear()
	var catalog: ContentCatalog = _catalog(resources)
	assert_bool(ContentValidator.new().validate(catalog).is_empty()).is_false()


func test_invalid_expression_fails_validation() -> void:
	var resources: Array[Resource] = _fixture_resources()
	var challenge: ChallengeDef = null
	for resource: Resource in resources:
		if resource is ChallengeDef:
			challenge = resource as ChallengeDef
	challenge.trigger_expr = "unresolved_records >"
	var catalog: ContentCatalog = _catalog(resources)
	assert_bool(ContentValidator.new().validate(catalog).is_empty()).is_false()


func test_empty_challenge_option_condition_is_unconditional() -> void:
	var resources: Array[Resource] = _fixture_resources()
	var challenge: ChallengeDef = null
	for resource: Resource in resources:
		if resource is ChallengeDef:
			challenge = resource as ChallengeDef
	challenge.resolution_options[0]["condition_expr"] = ""
	var catalog: ContentCatalog = _catalog(resources)
	assert_int(ContentValidator.new().validate(catalog).size()).is_equal(0)


func test_empty_terminal_epic_advance_expression_is_allowed() -> void:
	var resources: Array[Resource] = _fixture_resources()
	var epic: EpicDef = null
	for resource: Resource in resources:
		if resource is EpicDef:
			epic = resource as EpicDef
	epic.stages[0]["advance_expr"] = ""
	var catalog: ContentCatalog = _catalog(resources)
	assert_int(ContentValidator.new().validate(catalog).size()).is_equal(0)


func test_empty_non_terminal_epic_advance_expression_is_rejected() -> void:
	var resources: Array[Resource] = _fixture_resources()
	var epic: EpicDef = null
	for resource: Resource in resources:
		if resource is EpicDef:
			epic = resource as EpicDef
	epic.stages = [
		{"id": "stage_one", "advance_expr": "", "effects": {}},
		{"id": "stage_two", "advance_expr": "true", "effects": {}}
	]
	var catalog: ContentCatalog = _catalog(resources)
	var errors: PackedStringArray = ContentValidator.new().validate(catalog)
	var found_error: bool = false
	for error: String in errors:
		if error.contains("Non-terminal Epic stage advance_expr"):
			found_error = true
	assert_bool(found_error).is_true()


func test_assignment_metadata_actor_and_pay_profile_references_are_validated() -> void:
	var catalog: ContentCatalog = ContentCatalog.new()
	assert_bool(catalog.load_from_group_path("res://content/content_group.tres")).is_true()
	assert_int(ContentValidator.new().validate(catalog).size()).is_equal(0)
	var assignment: AssignmentDef = catalog.assignments[&"onboarding_grain_bay"]
	assignment.metadata["pay_profile"] = "missing_profile"
	assignment.metadata["petitioner_id"] = "missing_petitioner"
	assignment.metadata["beneficiary_actor_id"] = "missing_beneficiary"
	assignment.metadata["victim_actor_id"] = "missing_victim"
	var errors: PackedStringArray = ContentValidator.new().validate(catalog)
	var found_pay_profile_error: bool = false
	var found_actor_errors: int = 0
	for error: String in errors:
		if error.contains("pay_profile"):
			found_pay_profile_error = true
		if (
			error.contains("petitioner_id")
			or error.contains("beneficiary_actor_id")
			or error.contains("victim_actor_id")
		):
			found_actor_errors += 1
	assert_bool(found_pay_profile_error).is_true()
	assert_int(found_actor_errors).is_equal(3)


func test_catalog_ignores_non_definition_resources_and_loads_project_group() -> void:
	var resources: Array[Resource] = _fixture_resources()
	resources.append(Resource.new())
	var catalog: ContentCatalog = ContentCatalog.new()
	assert_bool(catalog.load_from_resources(resources)).is_true()
	assert_int(catalog.definitions.size()).is_equal(6)
	assert_bool(catalog.get_definition(&"assignment_fixture") is AssignmentDef).is_true()

	var project_catalog: ContentCatalog = ContentCatalog.new()
	assert_bool(project_catalog.load_from_group_path("res://content/content_group.tres")).is_true()
	assert_bool(project_catalog.definitions.size() > 0).is_true()
