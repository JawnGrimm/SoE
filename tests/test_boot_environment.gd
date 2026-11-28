extends GdUnitTestSuite


func test_seeded_rng_reproduces_sequence() -> void:
	var first_rng: RandomNumberGenerator = RandomNumberGenerator.new()
	var second_rng: RandomNumberGenerator = RandomNumberGenerator.new()
	first_rng.seed = 0x5EED
	second_rng.seed = 0x5EED

	for _sample: int in range(16):
		assert_that(first_rng.randi()).is_equal(second_rng.randi())


func test_engine_version_is_4_7_2() -> void:
	var version_info: Dictionary = Engine.get_version_info()
	assert_that(version_info["major"]).is_equal(4)
	assert_that(version_info["minor"]).is_equal(7)
	assert_that(version_info["patch"]).is_equal(2)
	assert_that(version_info["status"]).is_equal("stable")


func test_temporary_node_is_freed_cleanly() -> void:
	var temporary_node: Node = Node.new()
	add_child(temporary_node)
	assert_bool(temporary_node.is_inside_tree()).is_true()
	temporary_node.free()
	assert_bool(is_instance_valid(temporary_node)).is_false()
