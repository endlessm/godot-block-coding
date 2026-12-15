extends SceneTree

# Run: godot --path . --headless -s prototype/coexistence/test_coexistence.gd
# Verifies: generated script loads, user script inherits it, method
# resolution includes both, and _flowblocks_* delegation executes.

var failures := 0


func _check(label: String, ok: bool) -> void:
	if ok:
		print("PASS  ", label)
	else:
		failures += 1
		print("FAIL  ", label)


func _init() -> void:
	print("=== FlowBlocks Script Coexistence Prototype ===")

	var generated = load("res://prototype/coexistence/generated/player_blocks.gd")
	_check("generated/player_blocks.gd loads", generated != null)

	var user = load("res://prototype/coexistence/user/player.gd")
	_check("user/player.gd loads (extends generated)", user != null)

	if generated == null or user == null:
		print("ABORT: scripts did not load; failures=", failures)
		quit(1)
		return

	_check("user script base is the generated script",
			user.get_base_script() == generated)

	# Instances (not added to tree -- these checks only exercise
	# method resolution and non-tree logic).
	var gen_inst = generated.new()
	var usr_inst = user.new()

	_check("generated has _flowblocks_on_ready",
			gen_inst.has_method("_flowblocks_on_ready"))
	_check("generated has _flowblocks_on_physics_process",
			gen_inst.has_method("_flowblocks_on_physics_process"))
	_check("generated has take_damage/heal/get_health",
			gen_inst.has_method("take_damage")
			and gen_inst.has_method("heal")
			and gen_inst.has_method("get_health"))

	_check("user inherits generated API (get_health/heal)",
			usr_inst.has_method("get_health") and usr_inst.has_method("heal"))
	_check("user has its own API (special_ability/debug_print_status)",
			usr_inst.has_method("special_ability")
			and usr_inst.has_method("debug_print_status"))
	_check("user overrides _flowblocks_on_ready",
			usr_inst.has_method("_flowblocks_on_ready"))

	# Lifecycle delegation: _ready() in generated script must call
	# _flowblocks_on_ready(), which the user overrode (calling super).
	print("--- calling user._ready() (expect FlowBlocks + Custom lines) ---")
	usr_inst._ready()
	_check("user still initialised max_health via override",
			usr_inst.get("max_health") == usr_inst.get_health())

	# Generated-only instance: _ready -> _flowblocks_on_ready.
	print("--- calling generated._ready() (expect FlowBlocks lines only) ---")
	gen_inst._ready()

	# Generated API callable from user instance.
	usr_inst.heal(5)
	_check("heal() via inherited generated API updates health",
			usr_inst.get_health() == 105)

	# Generated (not user) take_damage: user's version awaits a
	# SceneTreeTimer, which is not available outside the tree.
	gen_inst.take_damage(10)
	_check("generated take_damage lowers health",
			gen_inst.get_health() == 90)

	gen_inst.free()
	usr_inst.free()

	print("=== Done. failures=", failures, " ===")
	quit(1 if failures > 0 else 0)
