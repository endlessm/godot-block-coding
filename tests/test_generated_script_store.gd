extends GutTest

const Identity = preload("res://addons/block_code/script_coexistence/generated_script_identity.gd")
const Store = preload("res://addons/block_code/script_coexistence/generated_script_store.gd")
const TEST_ROOT := "user://m3a_store_tests/"
const OUTSIDE_PATH := "user://m3a_outside_test.gd"

var _temp_root := TEST_ROOT


func before_each() -> void:
	_remove_tree(_temp_root)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(OUTSIDE_PATH))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_temp_root))


func after_each() -> void:
	_remove_tree(_temp_root)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(OUTSIDE_PATH))


func _remove_tree(path: String) -> void:
	if not DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(path)):
		return
	var dir := DirAccess.open(path)
	if dir == null:
		return
	dir.list_dir_begin()
	var entry := dir.get_next()
	while entry != "":
		if entry == "." or entry == "..":
			entry = dir.get_next()
			continue
		var child := path + "/" + entry
		if dir.current_is_dir():
			_remove_tree(child)
		else:
			DirAccess.remove_absolute(ProjectSettings.globalize_path(child))
		entry = dir.get_next()
	dir.list_dir_end()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func _write_text(path: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path.get_base_dir()))
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()


func _read_text(path: String) -> String:
	var file := FileAccess.open(path, FileAccess.READ)
	var text := file.get_as_text()
	file.close()
	return text


func _generated_source(body: String = "extends Node\n\nfunc _ready():\n\tpass\n", source_id: String = "res://scene.tscn::Player") -> String:
	return Identity.make_source(body, source_id)


func _test_path(name: String = "scene/Player_blocks.gd") -> String:
	return _temp_root + name


func _has_backup_file(path: String) -> bool:
	var dir_path := path.get_base_dir()
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return false
	for entry in dir.get_files():
		if entry.begins_with(path.get_file() + ".") and entry.ends_with(".bak"):
			return true
	return false


func test_write_validated_creates_file() -> void:
	var path := _test_path()
	var source := _generated_source()
	var result: Dictionary = Store.write_validated(path, source, false, _temp_root)
	assert_true(result["ok"], result["error"])
	assert_eq(result["action"], "created")
	assert_true(not result["previous_existed"])
	assert_true(FileAccess.file_exists(path))
	assert_true(not FileAccess.file_exists(path + ".tmp"))
	var info: Dictionary = Store.read(path)
	assert_true(info["exists"])
	assert_true(info["is_generated"])
	assert_true(info["valid_header"])
	assert_true(info["supported"])
	assert_true(not info["user_modified"])
	assert_eq(info["source"], source)
	assert_eq(info["body_hash"], Identity.compute_body_hash(info["body"]))


func test_read_missing_file() -> void:
	var info: Dictionary = Store.read(_test_path("missing.gd"))
	assert_true(not info["exists"])
	assert_true(not info["is_generated"])
	assert_eq(info["error"], "")


func test_repeated_write_is_unchanged() -> void:
	var path := _test_path()
	var source := _generated_source()
	Store.write_validated(path, source, false, _temp_root)
	var result: Dictionary = Store.write_validated(path, source, false, _temp_root)
	assert_true(result["ok"])
	assert_eq(result["action"], "unchanged")
	assert_eq(_read_text(path), source)


func test_write_validated_updates_unmodified_file() -> void:
	var path := _test_path()
	var old_source := _generated_source()
	var new_source := _generated_source("extends Node\n\nfunc _ready():\n\tprint('new')\n")
	Store.write_validated(path, old_source, false, _temp_root)
	var result: Dictionary = Store.write_validated(path, new_source, false, _temp_root)
	assert_true(result["ok"], result["error"])
	assert_eq(result["action"], "updated")
	assert_true(result["previous_existed"])
	assert_eq(result["previous_source"], old_source)
	assert_eq(_read_text(path), new_source)
	assert_true(not _has_backup_file(path))


func test_handwritten_file_is_never_overwritten() -> void:
	var path := _test_path()
	var handwritten := "extends Node\n\nfunc user_code() -> void:\n\tpass\n"
	_write_text(path, handwritten)
	var result: Dictionary = Store.write_validated(path, _generated_source(), false, _temp_root)
	assert_true(not result["ok"])
	assert_eq(result["error_code"], Store.ERROR_PATH_COLLISION)
	assert_eq(_read_text(path), handwritten)
	assert_true(not _has_backup_file(path))


func test_user_modified_file_requires_confirmation() -> void:
	var path := _test_path()
	var original := _generated_source()
	Store.write_validated(path, original, false, _temp_root)
	var edited := original.replace("pass", "print('manual edit')")
	_write_text(path, edited)
	var replacement := _generated_source("extends Node\n\nfunc _ready():\n\tprint('regenerated')\n")
	var blocked: Dictionary = Store.write_validated(path, replacement, false, _temp_root)
	assert_true(not blocked["ok"])
	assert_eq(blocked["error_code"], Store.ERROR_USER_MODIFIED_CONFIRMATION_REQUIRED)
	assert_true(blocked["needs_confirmation"])
	assert_eq(_read_text(path), edited)
	assert_true(not _has_backup_file(path))

	var confirmed: Dictionary = Store.write_validated(path, replacement, true, _temp_root)
	assert_true(confirmed["ok"], confirmed["error"])
	assert_eq(confirmed["action"], "replaced_user_modified")
	assert_true(confirmed["backup_path"] != "")
	assert_true(FileAccess.file_exists(confirmed["backup_path"]))
	assert_eq(_read_text(confirmed["backup_path"]), edited)
	assert_eq(_read_text(path), replacement)


func test_invalid_generated_source_is_rejected() -> void:
	var path := _test_path()
	var result: Dictionary = Store.write_validated(path, "extends Node\n", false, _temp_root)
	assert_true(not result["ok"])
	assert_eq(result["error_code"], Store.ERROR_INVALID_GENERATED_SOURCE)
	assert_true(not FileAccess.file_exists(path))

	var unsupported := "# @flowblocks-generated v99\n# @flowblocks-source: x\n# @flowblocks-body-sha256: y\n"
	var unsupported_result: Dictionary = Store.write_validated(path, unsupported, false, _temp_root)
	assert_true(not unsupported_result["ok"])
	assert_eq(unsupported_result["error_code"], Store.ERROR_INVALID_GENERATED_SOURCE)
	assert_true(not FileAccess.file_exists(path))


func test_existing_invalid_or_unsupported_header_is_not_overwritten() -> void:
	var path := _test_path()
	var unsupported := "# @flowblocks-generated v99\n# @flowblocks-source: x\n# @flowblocks-body-sha256: y\n"
	_write_text(path, unsupported)
	var result: Dictionary = Store.write_validated(path, _generated_source(), false, _temp_root)
	assert_true(not result["ok"])
	assert_eq(result["error_code"], Store.ERROR_INVALID_EXISTING_HEADER)
	assert_eq(_read_text(path), unsupported)


func test_path_outside_managed_root_is_rejected() -> void:
	var result: Dictionary = Store.write_validated(
		OUTSIDE_PATH, _generated_source(), false, _temp_root
	)
	assert_true(not result["ok"])
	assert_eq(result["error_code"], Store.ERROR_OUTSIDE_MANAGED_ROOT)
	assert_true(not FileAccess.file_exists(OUTSIDE_PATH))

	var traversal := _temp_root + "../m3a_outside_test.gd"
	var traversal_result: Dictionary = Store.write_validated(
		traversal, _generated_source(), false, _temp_root
	)
	assert_true(not traversal_result["ok"])
	assert_eq(traversal_result["error_code"], Store.ERROR_OUTSIDE_MANAGED_ROOT)
	assert_true(not FileAccess.file_exists(OUTSIDE_PATH))


func test_restore_previous_for_rollback() -> void:
	var path := _test_path()
	var old_source := _generated_source()
	var new_source := _generated_source("extends Node\n\nfunc _ready():\n\tprint('v2')\n")
	Store.write_validated(path, old_source, false, _temp_root)
	Store.write_validated(path, new_source, false, _temp_root)
	var restore_update_error: Error = Store.restore_previous(path, true, old_source)
	assert_eq(restore_update_error, OK)
	assert_eq(_read_text(path), old_source)
	var restore_create_error: Error = Store.restore_previous(path, false, "")
	assert_eq(restore_create_error, OK)
	assert_true(not FileAccess.file_exists(path))


func test_remove_generated_only_with_matching_hash() -> void:
	var path := _test_path()
	var source := _generated_source()
	Store.write_validated(path, source, false, _temp_root)
	var body_hash: String = Identity.parse_header(source)["body_hash"]
	var mismatch_error: Error = Store.remove_generated(path, "wrong-hash")
	assert_true(mismatch_error != OK)
	assert_true(FileAccess.file_exists(path))
	var remove_error: Error = Store.remove_generated(path, body_hash)
	assert_eq(remove_error, OK)
	assert_true(not FileAccess.file_exists(path))

	var handwritten_path := _test_path("scene/Handwritten.gd")
	_write_text(handwritten_path, "extends Node\n")
	var handwritten_error: Error = Store.remove_generated(handwritten_path, body_hash)
	assert_true(handwritten_error != OK)
	assert_true(FileAccess.file_exists(handwritten_path))
	assert_eq(Store.remove_generated(_test_path("missing.gd"), body_hash), OK)


func test_backup_paths_are_unique() -> void:
	var path := _test_path()
	var source := _generated_source()
	Store.write_validated(path, source, false, _temp_root)
	var first: Dictionary = Store.backup(path)
	var second: Dictionary = Store.backup(path)
	assert_true(first["ok"], first["error"])
	assert_true(second["ok"], second["error"])
	assert_true(first["path"] != second["path"])
	assert_true(FileAccess.file_exists(first["path"]))
	assert_true(FileAccess.file_exists(second["path"]))
	assert_eq(_read_text(first["path"]), source)
	assert_eq(_read_text(second["path"]), source)


func test_write_atomic_replaces_and_cleans_temp() -> void:
	var path := _test_path("atomic.gd")
	assert_eq(Store.write_atomic(path, "first"), OK)
	assert_eq(_read_text(path), "first")
	assert_eq(Store.write_atomic(path, "second"), OK)
	assert_eq(_read_text(path), "second")
	assert_true(not FileAccess.file_exists(path + ".tmp"))
