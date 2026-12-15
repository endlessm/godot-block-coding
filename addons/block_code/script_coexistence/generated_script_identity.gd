extends RefCounted

const MARKER_PREFIX := "# @flowblocks-generated v"
const SOURCE_PREFIX := "# @flowblocks-source: "
const HASH_PREFIX := "# @flowblocks-body-sha256: "
const FORMAT_VERSION := 1
const GENERATED_ROOT := "res://generated/flowblocks/"


static func is_generated_source(source: String) -> bool:
	var normalized := _normalize_newlines(source)
	var first_line := normalized
	var newline_index := normalized.find("\n")
	if newline_index != -1:
		first_line = normalized.substr(0, newline_index)
	if not first_line.begins_with(MARKER_PREFIX):
		return false
	var version_text := first_line.substr(MARKER_PREFIX.length()).strip_edges()
	return version_text.is_valid_int() and int(version_text) > 0


static func is_generated_script(script) -> bool:
	if script == null:
		return false
	if not script is GDScript:
		return false
	if not script.has_method("get_source_code"):
		return false
	return is_generated_source(script.get_source_code())


static func chain_contains_generated(script) -> bool:
	return find_generated_scripts_in_chain(script).size() > 0


static func find_generated_scripts_in_chain(script) -> Array:
	var generated_scripts: Array = []
	var current = script
	while current != null:
		if is_generated_script(current):
			generated_scripts.append(current)
		if current.has_method("get_base_script"):
			current = current.get_base_script()
		else:
			current = null
	return generated_scripts


static func top_generated_script(script):
	var current = script
	while current != null:
		if is_generated_script(current):
			return current
		if current.has_method("get_base_script"):
			current = current.get_base_script()
		else:
			current = null
	return null


static func make_source(body: String, source_id: String) -> String:
	var normalized_body := _normalize_newlines(body)
	var safe_source_id := str(source_id).replace("\r", " ").replace("\n", " ")
	var body_hash := compute_body_hash(normalized_body)
	return (
		"%s%d\n%s%s\n%s%s\n%s"
		% [
			MARKER_PREFIX,
			FORMAT_VERSION,
			SOURCE_PREFIX,
			safe_source_id,
			HASH_PREFIX,
			body_hash,
			normalized_body,
		]
	)


static func parse_header(source: String) -> Dictionary:
	var result := {
		"is_generated": false,
		"valid": false,
		"supported": false,
		"version": 0,
		"source_id": "",
		"stored_body_hash": "",
		"body_hash": "",
		"body": "",
		"body_hash_matches": false,
		"error": "",
	}
	var normalized := _normalize_newlines(source)
	var lines: Array[String] = []
	var offset := 0
	for _i in range(3):
		var newline_index := normalized.find("\n", offset)
		if newline_index == -1:
			lines.append(normalized.substr(offset))
			offset = normalized.length()
		else:
			lines.append(normalized.substr(offset, newline_index - offset))
			offset = newline_index + 1
	if lines.is_empty() or not lines[0].begins_with(MARKER_PREFIX):
		result.error = "Not a FlowBlocks generated source."
		return result
	result.is_generated = true
	var version_text := lines[0].substr(MARKER_PREFIX.length()).strip_edges()
	if not version_text.is_valid_int():
		result.error = "Invalid FlowBlocks generated format version."
		return result
	result.version = int(version_text)
	result.supported = result.version == FORMAT_VERSION
	if not result.supported:
		result.error = "Unsupported FlowBlocks generated format version: %d." % result.version
		return result
	if lines.size() < 3:
		result.error = "Incomplete FlowBlocks generated header."
		return result
	if not lines[1].begins_with(SOURCE_PREFIX):
		result.error = "Missing FlowBlocks source metadata."
		return result
	if not lines[2].begins_with(HASH_PREFIX):
		result.error = "Missing FlowBlocks body hash metadata."
		return result
	result.source_id = lines[1].substr(SOURCE_PREFIX.length())
	result.stored_body_hash = lines[2].substr(HASH_PREFIX.length())
	if result.source_id.is_empty():
		result.error = "Empty FlowBlocks source metadata."
		return result
	if result.stored_body_hash.is_empty():
		result.error = "Empty FlowBlocks body hash metadata."
		return result
	result.body = normalized.substr(offset)
	result.body_hash = compute_body_hash(result.body)
	result.body_hash_matches = result.body_hash == result.stored_body_hash
	result.valid = true
	return result


static func compute_body_hash(body: String) -> String:
	return _normalize_newlines(body).sha256_text()


static func is_body_modified(source: String) -> bool:
	if not is_generated_source(source):
		return false
	var parsed := parse_header(source)
	if not parsed.is_generated:
		return false
	if not parsed.valid:
		return true
	return not parsed.body_hash_matches


static func generated_path_for(scene_path: String, node_path) -> Dictionary:
	var result := {
		"ok": false,
		"path": "",
		"source_id": "",
		"error": "",
	}
	var scene := str(scene_path).strip_edges()
	if scene.is_empty():
		result.error = "Scene path is required."
		return result
	scene = scene.simplify_path()
	if not scene.begins_with("res://") or scene == "res://":
		result.error = "Scene path must be a saved res:// path."
		return result
	var relative_scene := scene.trim_prefix("res://")
	var scene_file_name := relative_scene.get_file()
	var scene_base_name := scene_file_name.get_basename()
	if scene_base_name.is_empty():
		result.error = "Scene path has no file name."
		return result
	var raw_node_path := str(node_path).strip_edges()
	if raw_node_path.is_empty() or raw_node_path == ".":
		raw_node_path = "."
	else:
		if raw_node_path.begins_with("/"):
			result.error = "Node path must be relative to the scene root."
			return result
		for segment in raw_node_path.split("/", true):
			if segment == ".." or segment.is_empty():
				result.error = "Node path must not contain empty or parent segments."
				return result
	var node_slug := sanitize_node_path(raw_node_path)
	var raw_with_separators := raw_node_path.replace("/", "__")
	if raw_node_path != "." and (node_slug != raw_with_separators or raw_node_path.contains("__")):
		var suffix := raw_node_path.sha256_text().substr(0, 8)
		node_slug = "%s_%s" % [node_slug, suffix]
	var path_parts: Array[String] = [GENERATED_ROOT.trim_suffix("/")]
	var scene_dir := relative_scene.get_base_dir()
	if not scene_dir.is_empty() and scene_dir != ".":
		path_parts.append(scene_dir)
	path_parts.append(scene_base_name)
	path_parts.append(node_slug + "_blocks.gd")
	result.ok = true
	result.path = "/".join(path_parts)
	result.source_id = "%s::%s" % [scene, raw_node_path]
	return result


static func sanitize_node_path(node_path) -> String:
	var raw := str(node_path).strip_edges()
	if raw.is_empty() or raw == ".":
		return "root"
	raw = raw.trim_prefix("./")
	var sanitized_segments: Array[String] = []
	for segment in raw.split("/", true):
		var sanitized := ""
		for index in range(segment.length()):
			var character := segment.substr(index, 1)
			if (
				(character >= "a" and character <= "z")
				or (character >= "A" and character <= "Z")
				or (character >= "0" and character <= "9")
				or character == "_"
				or character == "-"
			):
				sanitized += character
			else:
				sanitized += "_"
		sanitized_segments.append(sanitized)
	var result := "__".join(sanitized_segments)
	if result.is_empty():
		return "root"
	return result


static func is_managed_path(path: String, managed_root: String = GENERATED_ROOT) -> bool:
	var normalized_path := str(path).simplify_path()
	var normalized_root := str(managed_root).simplify_path().trim_suffix("/")
	if not normalized_root.ends_with("/"):
		normalized_root += "/"
	if normalized_path == normalized_root:
		return false
	return normalized_path.begins_with(normalized_root)


static func _normalize_newlines(text: String) -> String:
	return text.replace("\r\n", "\n").replace("\r", "\n")
