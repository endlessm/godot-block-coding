extends SceneTree

# Milestone 2 experiments.
# Run: godot --path . --headless -s prototype/milestone2/test_milestone2.gd

const FIXTURES := "res://prototype/milestone2/fixtures/"

var failures := 0
var checks := 0


func _check(label: String, ok: bool, detail: String = "") -> void:
	checks += 1
	if ok:
		print("PASS  ", label)
	else:
		failures += 1
		print("FAIL  ", label, (" :: " + detail) if detail != "" else "")


func _make_script(code: String) -> GDScript:
	var script := GDScript.new()
	script.set_source_code(code)
	script.reload()
	return script


func _script_has_signal(script: Script, signal_name: String) -> bool:
	var current_script: Script = script
	while current_script != null:
		if current_script is GDScript and current_script.has_script_signal(signal_name):
			return true
		current_script = current_script.get_base_script()
	if script is GDScript:
		var native := String(script.get_instance_base_type())
		while native != "":
			if ClassDB.class_has_signal(native, signal_name):
				return true
			native = String(ClassDB.get_parent_class(native))
	return false


func _init() -> void:
	print("=== FlowBlocks Milestone 2 Experiments ===")
	_test_inheritance()
	_test_signals()
	_test_validation()

	print("=== Done. checks=", checks, " failures=", failures, " ===")
	quit(1 if failures > 0 else 0)


func _test_inheritance() -> void:
	print("\n--- 1. Script inheritance ---")
	var custom_base = load(FIXTURES + "custom_base.gd")
	var generated_extends_base = load(FIXTURES + "generated_extends_base.gd")
	var generated_simple = load(FIXTURES + "generated_simple.gd")
	var user_extends_generated = load(FIXTURES + "user_extends_generated.gd")
	var user_with_base = load(FIXTURES + "user_with_base.gd")
	var generated_extends_user = load(FIXTURES + "generated_extends_user.gd")

	# Baseline: user script extends generated script.
	_check("baseline fixture scripts load",
		custom_base != null and generated_simple != null
		and user_extends_generated != null)
	_check("baseline user script base is generated script",
		user_extends_generated.get_base_script() == generated_simple)
	var baseline = user_extends_generated.new()
	baseline._ready()
	_check("baseline _ready runs generated hook then user hook",
		baseline.get("log") == ["generated_ready", "user_ready"],
		str(baseline.get("log")))
	_check("baseline user can call generated API",
		baseline.heal(5) == 105)
	baseline.free()

	# Visual-on-top: generated extends user script, which extends custom base.
	_check("visual-on-top fixture scripts load",
		generated_extends_base != null and user_with_base != null
		and generated_extends_user != null)
	_check("visual-on-top generated base is user script",
		generated_extends_user.get_base_script() == user_with_base)
	_check("visual-on-top user script base is custom base",
		user_with_base.get_base_script() == custom_base)
	var visual = generated_extends_user.new()
	_check("visual-on-top instantiates custom base _init",
		visual.get("base_init_runs") == 1)
	visual._ready()
	_check("visual-on-top _ready runs full chain",
		visual.get("log") == ["base_init", "base_ready", "base_hook", "user_hook", "visual_ready"],
		str(visual.get("log")))
	_check("visual-on-top base and user methods remain callable",
		visual.base_method() == "base_method"
		and visual.user_extra() == "user_extra"
		and visual.visual_method() == "visual_method")
	_check("visual-on-top base exported variable is present",
		visual.get("base_export") == 3)
	_check("visual-on-top visual and base state both update",
		visual.get("visual_var") == 12 and visual.get("base_hook_runs") == 1)
	visual.free()

	# Visual-on-top without super hook: base hook is shadowed.
	var shadow = generated_extends_base.new()
	shadow._ready()
	_check("visual-on-top without super hook skips base hook",
		shadow.get("base_hook_runs") == 0 and shadow.get("base_ready_runs") == 1
		and shadow.get("log") == ["base_init", "base_ready", "visual_ready"],
		str(shadow.get("log")))
	shadow.free()

	# super calls only compile when the base chain defines the method.
	var no_hook_base = _make_script(
		"extends Node\nvar log: Array = []\nfunc _ready():\n\tlog.append(\"base\")\n"
	)
	_check("base script without hook compiles", no_hook_base.can_instantiate())
	var super_hook = _make_script(
		"extends \"res://prototype/milestone2/fixtures/generated_extends_base.gd\"\n"
		+ "func _flowblocks_on_ready():\n\tsuper._flowblocks_on_ready()\n"
	)
	_check("super hook call compiles when base defines hook", super_hook.can_instantiate())
	var super_hook_missing = _make_script(
		"extends Node\nfunc _flowblocks_on_ready():\n\tsuper._flowblocks_on_ready()\n"
	)
	_check("super hook call fails parse when base has no hook",
		not super_hook_missing.can_instantiate())
	var super_lifecycle_missing = _make_script(
		"extends Node\nfunc _ready():\n\tsuper._ready()\n"
	)
	_check("super _ready fails parse when base chain has no _ready",
		not super_lifecycle_missing.can_instantiate())
	var super_lifecycle = _make_script(
		"extends \"res://prototype/milestone2/fixtures/custom_base.gd\"\n"
		+ "func _ready():\n\tsuper._ready()\n"
	)
	_check("super _ready compiles when base defines _ready",
		super_lifecycle.can_instantiate())

	# Detection: base script chain.
	_check("custom base script has no script base but native class",
		custom_base.get_base_script() == null
		and custom_base.get_instance_base_type() == "CharacterBody2D")
	_check("generated script base identifies user script",
		generated_extends_user.get_base_script() == user_with_base
		and user_with_base.get_base_script() == custom_base)
	_check("node with no script is detectable",
		Node.new().get_script() == null)

	# Controller fallback: current templates assume self is the target node.
	var controller_bad = _make_script(
		"extends Node\nfunc run():\n\tvelocity = Vector2.ZERO\n\tmove_and_slide()\n"
	)
	_check("controller referencing velocity/move_and_slide fails parse without target base",
		not controller_bad.can_instantiate())
	var controller_ok = _make_script(
		"extends Node\nfunc run(target):\n\treturn target.base_method()\n"
	)
	_check("controller calling a method on target compiles", controller_ok.can_instantiate())
	if controller_ok.can_instantiate():
		var controller = controller_ok.new()
		var target = custom_base.new()
		_check("controller can call target method at runtime",
			controller.run(target) == "base_method")
		target.free()
		controller.free()

	# Library-only mode: generated script is not attached to a node.
	var library = generated_simple.new()
	_check("library-only generated script API works without attachment",
		library.heal(5) == 105)
	library.free()


func _test_signals() -> void:
	print("\n--- 2. Signal connections ---")
	var signal_generated_init = load(FIXTURES + "signal_generated_init.gd")
	var signal_user_init_no_super = load(FIXTURES + "signal_user_init_no_super.gd")
	var signal_generated_ready = load(FIXTURES + "signal_generated_ready.gd")
	var signal_user_hook_override = load(FIXTURES + "signal_user_hook_override.gd")
	var signal_user_ready_override = load(FIXTURES + "signal_user_ready_override.gd")
	var signal_wrapper_generated = load(FIXTURES + "signal_wrapper_generated.gd")
	var signal_wrapper_user_override = load(FIXTURES + "signal_wrapper_user_override.gd")

	# _init baseline works, then override without super loses the connection.
	var gen_init = signal_generated_init.new()
	gen_init.ping.emit(1)
	_check("signal connected in _init fires normally",
		gen_init.get("hits") == ["generated_on_ping:1"], str(gen_init.get("hits")))
	gen_init.free()

	var init_override = signal_user_init_no_super.new()
	var init_connected: bool = init_override.ping.is_connected(Callable(init_override, "_on_ping"))
	init_override.ping.emit(2)
	_check("_init override without super suppresses base _init connection",
		not init_connected and init_override.get("hits") == [],
		str(init_override.get("hits")))
	init_override.free()

	# Connections in generated _ready before hook call survive hook overrides.
	var ready_override = signal_user_hook_override.new()
	ready_override._ready()
	_check("generated _ready connects signal before hook call",
		ready_override.ping.is_connected(Callable(ready_override, "_flowblocks_on_ping")))
	ready_override.ping.emit(5)
	_check("signal targets _flowblocks_on_ping and user override calls super",
		ready_override.get("hits") == ["user_ready", "visual_ping:5", "user_ping:5"],
		str(ready_override.get("hits")))
	_check("user-defined _on_ping is not used as the connection target",
		not ready_override.get("hits").has("user_on_ping"))

	# Guard prevents duplicate connection if _ready runs again.
	ready_override._ready()
	ready_override.ping.emit(6)
	_check("is_connected guard prevents duplicate delivery on repeated _ready",
		ready_override.get("hits") == [
			"user_ready", "visual_ping:5", "user_ping:5",
			"user_ready", "visual_ping:6", "user_ping:6"
		],
		str(ready_override.get("hits")))
	ready_override.free()

	# Raw _ready override without super still loses connections.
	var ready_raw = signal_user_ready_override.new()
	ready_raw._ready()
	ready_raw.ping.emit(7)
	_check("raw _ready override without super loses connection",
		not ready_raw.ping.is_connected(Callable(ready_raw, "_flowblocks_on_ping"))
		and ready_raw.get("hits") == ["user_ready_raw"],
		str(ready_raw.get("hits")))
	ready_raw.free()

	# Connecting to _on_* wrapper lets a user override bypass visual logic.
	var wrapper = signal_wrapper_user_override.new()
	wrapper._ready()
	wrapper.ping.emit(8)
	_check("connection to _on_* wrapper is bypassed by user override",
		wrapper.get("hits") == ["user_wrapper:8"], str(wrapper.get("hits")))
	wrapper.free()

	# Invalid signal: direct access fails parse; string connect compiles.
	var direct_missing = _make_script(
		"extends CharacterBody2D\nfunc _init():\n\tbody_entered.connect(_on_body)\n"
		+ "func _on_body(_b):\n\tpass\n"
	)
	_check("direct missing signal fails parse",
		not direct_missing.can_instantiate())
	var string_missing = _make_script(
		"extends CharacterBody2D\nfunc _ready():\n\tconnect(\"body_entered\", _on_body)\n"
		+ "func _on_body(_b):\n\tpass\n"
	)
	_check("string missing signal compiles (failure moves to runtime)",
		string_missing.can_instantiate())
	var guarded_missing = _make_script(
		"extends CharacterBody2D\nfunc _ready():\n\tif has_signal(\"body_entered\"):\n"
		+ "\t\tconnect(\"body_entered\", _on_body)\nfunc _on_body(_b):\n\tpass\n"
	)
	_check("guarded string missing signal compiles", guarded_missing.can_instantiate())
	if guarded_missing.can_instantiate():
		var guarded = guarded_missing.new()
		guarded._ready()
		_check("guard skips missing signal at runtime",
			not guarded.has_signal("body_entered")
			and not guarded.is_connected("body_entered", Callable(guarded, "_on_body")))
		guarded.free()

	# Generation-time signal validation APIs.
	_check("ClassDB rejects invalid signal on CharacterBody2D",
		not ClassDB.class_has_signal("CharacterBody2D", "body_entered"))
	_check("ClassDB accepts valid Area2D signal",
		ClassDB.class_has_signal("Area2D", "body_entered"))
	_check("ClassDB sees inherited signal on Node2D",
		ClassDB.class_has_signal("Node2D", "visibility_changed"))
	var inherited_parent := String(ClassDB.get_parent_class("Area2D"))
	_check("ClassDB get_parent_class walks native chain",
		inherited_parent == "CollisionObject2D",
		inherited_parent)
	var custom_base = load(FIXTURES + "custom_base.gd")
	_check("script signal list finds custom signal",
		custom_base.has_script_signal("ping")
		and _script_has_signal(custom_base, "ping"))
	_check("script signal check does not claim missing signal",
		not _script_has_signal(custom_base, "body_entered"))
	_check("script signal check includes native base signals",
		_script_has_signal(custom_base, "visibility_changed"))

	# Wrong handler arity compiles but fails at emit time.
	var wrong_arity = _make_script(
		"extends Node2D\nsignal ping(value: int)\nvar called := false\n"
		+ "func _init():\n\tping.connect(_on_ping)\n"
		+ "func _on_ping():\n\tcalled = true\n"
	)
	_check("wrong handler arity compiles", wrong_arity.can_instantiate())
	if wrong_arity.can_instantiate():
		var arity_inst = wrong_arity.new()
		arity_inst.ping.emit(1)
		_check("wrong handler arity is rejected at emit time",
			arity_inst.get("called") == false)
		arity_inst.free()


func _test_validation() -> void:
	print("\n--- 3. Generated code validation ---")
	# Valid in-memory script.
	var valid := GDScript.new()
	valid.set_source_code("extends Node\nvar x: int = 1\nfunc get_x() -> int:\n\treturn x\n")
	var valid_err := valid.reload()
	_check("valid in-memory script reloads OK",
		valid_err == OK and valid.can_instantiate())
	if valid.can_instantiate():
		var vi = valid.new()
		_check("valid in-memory script runs", vi.get_x() == 1)
		vi.free()

	# Valid in-memory script resolving res:// extends.
	var in_memory_extends := _make_script(
		"extends \"res://prototype/milestone2/fixtures/custom_base.gd\"\n"
		+ "func _ready():\n\t_flowblocks_on_ready()\n"
		+ "func _flowblocks_on_ready():\n\tlog.append(\"in_memory_ready\")\n"
	)
	_check("in-memory script resolves res:// extends",
		in_memory_extends.can_instantiate())
	if in_memory_extends.can_instantiate():
		var im = in_memory_extends.new()
		_check("in-memory script instantiates with custom base",
			im.get("base_init_runs") == 1 and im.base_method() == "base_method")
		im.free()

	# Malformed scripts caught by reload.
	var cases := {
		"syntax error": "extends Node\nfunc _ready():\n\tprint(\"unterminated\n",
		"unknown identifier": "extends Node\nfunc _ready():\n\tunknown_identifier = 3\n",
		"unknown method": "extends Node\nfunc _ready():\n\tno_such_method()\n",
		"missing extends target": "extends \"res://prototype/milestone2/fixtures/does_not_exist.gd\"\n",
		"cyclic extends": "extends \"res://prototype/milestone2/fixtures/cycle_a.gd\"\n",
		"invalid static type": "extends Node\nvar value: int = \"string\"\n",
		"direct missing signal": "extends CharacterBody2D\nfunc _init():\n\tbody_entered.connect(_on_body)\nfunc _on_body(_b):\n\tpass\n",
	}
	for label in cases:
		var script := GDScript.new()
		script.set_source_code(cases[label])
		var err := script.reload()
		_check("reload catches %s" % label,
			err != OK and not script.can_instantiate(),
			"err=%s can_instantiate=%s" % [error_string(err), script.can_instantiate()])

	# Cases reload does not catch.
	var string_missing := _make_script(
		"extends CharacterBody2D\nfunc _ready():\n\tconnect(\"body_entered\", _on_body)\n"
		+ "func _on_body(_b):\n\tpass\n"
	)
	_check("reload does not catch string missing signal",
		string_missing.can_instantiate())
	var wrong_arity := _make_script(
		"extends Node2D\nsignal ping(value: int)\nfunc _init():\n\tping.connect(_on_ping)\n"
		+ "func _on_ping():\n\tpass\n"
	)
	_check("reload does not catch wrong handler arity",
		wrong_arity.can_instantiate())

	# Error detail availability.
	var parse_err := GDScript.new()
	parse_err.set_source_code("extends Node\nfunc _ready(:\n")
	var parse_code := parse_err.reload()
	_check("failed reload returns Error code, not structured errors",
		parse_code != OK and parse_code is int)
	_check("ScriptLanguage has no validate method in Godot 4.4",
		not ClassDB.class_has_method("ScriptLanguage", "validate"))
	_check("GDScript has no get_parse_errors method in Godot 4.4",
		not ClassDB.class_has_method("GDScript", "get_parse_errors"))

	# Temporary-file validation path.
	var temp_path := "user://milestone2_validation_tmp.gd"
	var temp_script := "extends Node\nvar x: int = 42\nfunc get_x() -> int:\n\treturn x\n"
	var fa := FileAccess.open(temp_path, FileAccess.WRITE)
	fa.store_string(temp_script)
	fa.close()
	var loaded = ResourceLoader.load(temp_path, "", ResourceLoader.CACHE_MODE_IGNORE)
	_check("temporary file script loads",
		loaded != null and loaded is GDScript and loaded.can_instantiate())
	if loaded != null and loaded is GDScript and loaded.can_instantiate():
		var ti = loaded.new()
		_check("temporary file script runs", ti.get_x() == 42)
		ti.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(temp_path))
	_check("temporary file cleanup succeeds",
		not FileAccess.file_exists(temp_path))

	# Invalid temporary file.
	var bad_fa := FileAccess.open(temp_path, FileAccess.WRITE)
	bad_fa.store_string("extends Node\nfunc _ready(:\n")
	bad_fa.close()
	var bad_loaded = ResourceLoader.load(temp_path, "", ResourceLoader.CACHE_MODE_IGNORE)
	_check("invalid temporary file is not loadable",
		bad_loaded == null or not bad_loaded.can_instantiate())
	DirAccess.remove_absolute(ProjectSettings.globalize_path(temp_path))
	_check("invalid temporary file cleanup succeeds",
		not FileAccess.file_exists(temp_path))
