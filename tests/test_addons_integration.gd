extends GdUnitTestSuite


func test_sqlite_extension_is_registered() -> void:
	assert_bool(ClassDB.class_exists("SQLite")).is_true()


func test_resource_groups_addon_is_loadable() -> void:
	var resource_group_script: Script = (
		load("res://addons/godot_resource_groups/resource_group.gd") as Script
	)
	assert_bool(resource_group_script != null).is_true()
	assert_bool(resource_group_script.can_instantiate()).is_true()
	var resource_group: ResourceGroup = ResourceGroup.new()
	assert_object(resource_group).is_not_null()
