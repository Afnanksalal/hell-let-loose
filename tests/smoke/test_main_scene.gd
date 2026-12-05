extends GdUnitTestSuite
## Checks that the entry scene loads and can be instantiated.


func test_main_scene_loads() -> void:
	var main_path: String = ProjectSettings.get_setting("application/run/main_scene")
	var scene: PackedScene = load(main_path)
	assert_object(scene).is_not_null()
	var instance: Node = auto_free(scene.instantiate())
	assert_object(instance).is_not_null()
