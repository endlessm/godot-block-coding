extends GutTest

const BlockScriptSerializationScript = preload("res://addons/block_code/serialization/block_script_serialization.gd")


func test_metadata_defaults_are_empty() -> void:
	var block_script = BlockScriptSerializationScript.new()
	assert_eq(block_script.generated_script_path, "")
	assert_eq(block_script.generated_script_body_hash, "")
	assert_eq(block_script.generated_base_script_path, "")
	assert_true(not block_script.has_external_generated_script())


func test_metadata_set_and_clear() -> void:
	var block_script = BlockScriptSerializationScript.new()
	block_script.set_generated_metadata(
		"res://generated/flowblocks/scene/Player_blocks.gd",
		"abc123",
		"res://player.gd"
	)
	assert_eq(block_script.generated_script_path, "res://generated/flowblocks/scene/Player_blocks.gd")
	assert_eq(block_script.generated_script_body_hash, "abc123")
	assert_eq(block_script.generated_base_script_path, "res://player.gd")
	assert_true(block_script.has_external_generated_script())
	block_script.clear_generated_metadata()
	assert_eq(block_script.generated_script_path, "")
	assert_eq(block_script.generated_script_body_hash, "")
	assert_eq(block_script.generated_base_script_path, "")
	assert_true(not block_script.has_external_generated_script())


func test_existing_constructor_arguments_remain_compatible() -> void:
	var block_script = BlockScriptSerializationScript.new("SimpleCharacter")
	assert_eq(block_script.script_inherits, "SimpleCharacter")
	assert_eq(block_script.version, 0)
	assert_eq(block_script.generated_script_path, "")
	assert_true(not block_script.has_external_generated_script())


func test_legacy_scene_loads_with_empty_metadata() -> void:
	var scene: PackedScene = load("res://tests/data/simple_spawner_compat.tscn")
	assert_not_null(scene)
	var root: Node = scene.instantiate()
	autoqfree(root)
	var block_code := root.get_node("SimpleSpawner/BlockCode")
	assert_not_null(block_code)
	var block_script = block_code.block_script
	assert_eq(block_script.version, 0)
	assert_eq(block_script.generated_script_path, "")
	assert_true(not block_script.has_external_generated_script())
	assert_true(block_script.generated_script.contains("extends SimpleSpawner"))
