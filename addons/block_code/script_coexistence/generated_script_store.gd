extends RefCounted

const Identity = preload("res://addons/block_code/script_coexistence/generated_script_identity.gd")

const ERROR_OUTSIDE_MANAGED_ROOT := "OutsideManagedRoot"
const ERROR_INVALID_GENERATED_SOURCE := "InvalidGeneratedSource"
const ERROR_PATH_COLLISION := "PathCollision"
const ERROR_INVALID_EXISTING_HEADER := "InvalidExistingHeader"
const ERROR_USER_MODIFIED_CONFIRMATION_REQUIRED := "UserModifiedConfirmationRequired"
const ERROR_BACKUP_FAILED := "BackupFailed"
const ERROR_WRITE_FAILED := "WriteFailed"
const ERROR_FILE_READ_FAILED := "FileReadFailed"


static func prepare_directory(path: String) -> Error:
	if path.is_empty():
		return ERR_INVALID_PARAMETER
	var absolute_path := ProjectSettings.globalize_path(path)
	if DirAccess.dir_exists_absolute(absolute_path):
		return OK
	return DirAccess.make_dir_recursive_absolute(absolute_path)


static func read(path: String) -> Dictionary:
	var result := {
		"exists": false,
		"source": "",
		"is_generated": false,
		"valid_header": false,
		"supported": false,
		"version": 0,
		"source_id": "",
		"body": "",
		"body_hash": "",
		"stored_hash": "",
		"user_modified": false,
		"error": "",
	}
	if not FileAccess.file_exists(path):
		return result
	result.exists = true
	var file_result := _read_text(path)
	if not file_result.ok:
		result.error = file_result.error
		return result
	result.source = file_result.source
	var parsed := Identity.parse_header(result.source)
	result.is_generated = parsed.is_generated
	result.valid_header = parsed.valid
	result.supported = parsed.supported
	result.version = parsed.version
	result.source_id = parsed.source_id
	result.body = parsed.body
	result.body_hash = parsed.body_hash
	result.stored_hash = parsed.stored_body_hash
	result.user_modified = parsed.valid and not parsed.body_hash_matches
	return result


static func write_atomic(path: String, source: String) -> Error:
	if path.is_empty():
		return ERR_INVALID_PARAMETER
	var target_path := path.simplify_path()
	var target_absolute := ProjectSettings.globalize_path(target_path)
	var directory_error := prepare_directory(target_path.get_base_dir())
	if directory_error != OK:
		return directory_error
	var target_existed := FileAccess.file_exists(target_path)
	var old_source := ""
	if target_existed:
		var old_result := _read_text(target_path)
		if old_result.ok:
			old_source = old_result.source
	var temporary_path := target_path + ".tmp"
	var temporary_absolute := ProjectSettings.globalize_path(temporary_path)
	if FileAccess.file_exists(temporary_path):
		DirAccess.remove_absolute(temporary_absolute)
	var file := FileAccess.open(temporary_path, FileAccess.WRITE)
	if file == null:
		return ERR_FILE_CANT_WRITE
	file.store_string(source)
	file.flush()
	file.close()
	var rename_error := DirAccess.rename_absolute(temporary_absolute, target_absolute)
	if rename_error != OK and target_existed:
		# Some platforms do not replace an existing target with rename.
		var remove_error := DirAccess.remove_absolute(target_absolute)
		if remove_error == OK:
			rename_error = DirAccess.rename_absolute(temporary_absolute, target_absolute)
		if rename_error != OK:
			var restore_file := FileAccess.open(target_path, FileAccess.WRITE)
			if restore_file != null:
				restore_file.store_string(old_source)
				restore_file.close()
	if rename_error != OK:
		if FileAccess.file_exists(temporary_path):
			DirAccess.remove_absolute(temporary_absolute)
		return rename_error
	return OK


static func backup(path: String) -> Dictionary:
	var result := {
		"ok": false,
		"path": "",
		"error": "",
	}
	var existing := read(path)
	if not existing.exists:
		result.error = "File does not exist: %s" % path
		return result
	if not existing.is_generated or not existing.valid_header:
		result.error = "Can only back up a valid FlowBlocks generated file."
		return result
	var timestamp := Time.get_datetime_string_from_system()
	timestamp = timestamp.replace(":", "-").replace("T", "-")
	var backup_path := "%s.%s.bak" % [path, timestamp]
	var counter := 1
	while FileAccess.file_exists(backup_path):
		backup_path = "%s.%s_%d.bak" % [path, timestamp, counter]
		counter += 1
	var write_error := write_atomic(backup_path, existing.source)
	if write_error != OK:
		result.error = "Could not create backup: %s" % error_string(write_error)
		return result
	result.ok = true
	result.path = backup_path
	return result


static func write_validated(
	path: String,
	source: String,
	overwrite_user_modified: bool = false,
	managed_root: String = Identity.GENERATED_ROOT,
) -> Dictionary:
	var result := {
		"ok": false,
		"error_code": "",
		"error": "",
		"action": "",
		"needs_confirmation": false,
		"backup_path": "",
		"previous_existed": false,
		"previous_source": "",
		"path": "",
	}
	if path.is_empty():
		result.error_code = ERROR_OUTSIDE_MANAGED_ROOT
		result.error = "Generated script path is empty."
		return result
	var normalized_path := path.simplify_path()
	result.path = normalized_path
	if not Identity.is_managed_path(normalized_path, managed_root):
		result.error_code = ERROR_OUTSIDE_MANAGED_ROOT
		result.error = "Path is outside the managed generated-script directory."
		return result
	var parsed := Identity.parse_header(source)
	if not parsed.is_generated or not parsed.valid:
		result.error_code = ERROR_INVALID_GENERATED_SOURCE
		result.error = (
			"Source is not a valid FlowBlocks generated script: %s"
			% (parsed.error if not parsed.error.is_empty() else "missing header")
		)
		return result
	var existing := read(normalized_path)
	if existing.exists:
		result.previous_existed = true
		result.previous_source = existing.source
		if not existing.is_generated:
			result.error_code = ERROR_PATH_COLLISION
			result.error = "Refusing to overwrite a handwritten or non-generated file: %s" % normalized_path
			return result
		if not existing.supported or not existing.valid_header:
			result.error_code = ERROR_INVALID_EXISTING_HEADER
			result.error = "Existing generated file has an invalid or unsupported header: %s" % normalized_path
			return result
		if existing.source == source:
			result.ok = true
			result.action = "unchanged"
			return result
		if existing.user_modified:
			if not overwrite_user_modified:
				result.error_code = ERROR_USER_MODIFIED_CONFIRMATION_REQUIRED
				result.needs_confirmation = true
				result.error = (
					"The generated file contains manual edits and requires confirmation before replacement: %s"
					% normalized_path
				)
				return result
			var backup_result := backup(normalized_path)
			if not backup_result.ok:
				result.error_code = ERROR_BACKUP_FAILED
				result.error = backup_result.error
				return result
			result.backup_path = backup_result.path
			var user_modified_write_error := write_atomic(normalized_path, source)
			if user_modified_write_error != OK:
				result.error_code = ERROR_WRITE_FAILED
				result.error = "Could not write generated file: %s" % error_string(user_modified_write_error)
				return result
			result.ok = true
			result.action = "replaced_user_modified"
			return result
		var update_error := write_atomic(normalized_path, source)
		if update_error != OK:
			result.error_code = ERROR_WRITE_FAILED
			result.error = "Could not write generated file: %s" % error_string(update_error)
			return result
		result.ok = true
		result.action = "updated"
		return result
	var create_error := write_atomic(normalized_path, source)
	if create_error != OK:
		result.error_code = ERROR_WRITE_FAILED
		result.error = "Could not write generated file: %s" % error_string(create_error)
		return result
	result.ok = true
	result.action = "created"
	return result


static func restore_previous(path: String, previous_existed: bool, previous_source: String) -> Error:
	if previous_existed:
		return write_atomic(path, previous_source)
	if not FileAccess.file_exists(path):
		return OK
	return DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


static func remove_generated(path: String, expected_hash: String) -> Error:
	if not FileAccess.file_exists(path):
		return OK
	var existing := read(path)
	if not existing.exists or not existing.is_generated or not existing.valid_header:
		return ERR_FILE_UNRECOGNIZED
	if existing.body_hash != expected_hash:
		return ERR_INVALID_PARAMETER
	return DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


static func _read_text(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {
			"ok": false,
			"source": "",
			"error": "Could not open file: %s" % path,
		}
	var source := file.get_as_text()
	file.close()
	return {
		"ok": true,
		"source": source,
		"error": "",
	}
