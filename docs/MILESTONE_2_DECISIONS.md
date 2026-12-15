# Milestone 2 — Script Coexistence Design Resolution

**Date:** 2026-12-15
**Godot version:** 4.4.stable.official.4c311cbee
**Scope:** Resolve three architecture decisions with headless experiments.
**Status:** Complete. No production code modified.

## Commands and results

| Command | Result |
|---|---|
| `godot --path . --headless -s prototype/milestone2/test_milestone2.gd` | **67 checks, 0 failures, exit 0** |
| `godot --path . --headless -s prototype/milestone2/test_signal_reentry.gd` | **4 checks, 0 failures, exit 0** |
| `godot --path . --headless -s prototype/coexistence/test_coexistence.gd` | **Milestone 1 prototype unchanged, 0 failures, exit 0** |
| `godot --path . --headless -s addons/gut/gut_cmdln.gd -gexit` | **4 scripts, 15 tests, 771 asserts, all passed, exit 0** |

Godot prints ObjectDB/resource leak warnings at exit in the new runner and in the
existing GUT run. All runs exit 0. The warnings are not test failures.

The intentionally malformed scripts print Godot parse errors. Each such script
is loaded only in memory or in a cleaned-up temporary `user://` file.

## Decision 1 — Script inheritance with a custom base class

### Question

What happens when a node's script already extends a custom base class?

### Evidence

- **Baseline user-extends-generated still works.**
  `user_extends_generated.gd` extends `generated_simple.gd`.
  `_ready()` runs `["generated_ready", "user_ready"]`.
  The user script inherits generated API (`heal(5)` returns 105).
- **Visual-on-top works through a full three-level chain.**
  `generated_extends_user.gd` extends `user_with_base.gd`, which extends
  `custom_base.gd` (a `CharacterBody2D` script).
  - Generated script base is the user script. User script base is the
    custom base.
  - Instance creation runs the custom base `_init` (`base_init_runs == 1`).
  - `_ready()` log is exactly
    `["base_init", "base_ready", "base_hook", "user_hook", "visual_ready"]`.
  - Base method, user method, and generated method are all callable.
  - Exported base variable is present (`base_export == 3`).
  - Base and generated state both update (`base_hook_runs == 1`,
    `visual_var == 12`).
- **`super` calls are only valid when the base chain defines the method.**
  - `super._flowblocks_on_ready()` compiles when the base defines the hook.
  - It fails to parse when the base has no hook.
  - `super._ready()` fails to parse when the base chain has no `_ready`.
  - It compiles when the base defines `_ready`.
  - Therefore the generator must inspect the base script chain before it
    emits any `super` call.
- **Without `super`, base hooks are shadowed.**
  `generated_extends_base.gd` does not call `super._flowblocks_on_ready()`;
  after `_ready()`, `base_hook_runs == 0`. Base `_ready` still runs because
  that fixture calls `super._ready()`.
- **Detection works with script APIs.**
  - `custom_base.get_base_script() == null` and
    `get_instance_base_type() == "CharacterBody2D"`.
  - `generated_extends_user.get_base_script() == user_with_base`.
  - `user_with_base.get_base_script() == custom_base`.
  - A node with no script has `get_script() == null`.
- **Controller fallback is not a drop-in default.**
  A separate `Node` controller using the current template style
  (`velocity = ...`, `move_and_slide()`) fails to parse because those
  members belong to the target node type. A controller can call a target
  method at runtime, but the current block templates need retargeting first.
- **Library-only mode works.** A generated script can be instantiated and
  its functions called without attaching it to a node.

### Decision

Use **visual-on-top** for any existing handwritten script, including a script
that already extends a custom base class.

Detection and action for the target node:

| Node state | Action |
|---|---|
| No script | Attach generated script directly (`extends <native class>` or custom class class name). |
| Script is FlowBlocks-generated (marker) with no handwritten script | Attach generated directly, as visual-only mode. |
| Handwritten script extends a FlowBlocks-generated script | Keep user-extends-generated. Do not wrap again. |
| Handwritten script, with or without a custom base class | Generate a script that extends the node's current script. Attach the generated script to the node. Keep the user script file and custom base untouched. |

This handles the single-inheritance limit without changing the developer's
custom base class or project structure. The generated script is placed on
top of the existing script chain.

FlowBlocks still needs a reliable marker to tell generated scripts from
handwritten scripts. Use a generated-file header comment or file metadata.
The marker convention is not finalized yet.

### Integration contract for later implementation

1. For visual-on-top, the generated script uses:
   `extends "res://path/to/existing_user_script.gd"`.
2. The generated wrapper for each lifecycle method calls `super.<method>()`
   **only if** the base script chain defines `<method>`.
3. The generated `_flowblocks_on_<event>()` hook calls
   `super._flowblocks_on_<event>()` **only if** the base script chain defines
   that hook.
4. Base lifecycle code runs before the generated visual hook. Base hook code
   runs before generated visual hook logic.
5. The generator must avoid declaring methods or variables that collide with
   base members. Collision detection is an implementation risk below.
6. Do not re-wrap a node whose script already extends a generated script.

### Rejected or limited options

- **Force the developer to edit the script to `extends generated`** — rejected
  for existing scripts because it does not work with a custom base class.
- **Controller/composition as the default** — rejected for now because current
  block templates assume `self` is the target node. It stays a fallback that
  needs template retargeting.
- **Library-only mode** — viable for advanced use, but requires manual wiring.
- **Visual-on-top ordering** — base code runs before generated logic. Users
  who need to run custom code after visual logic cannot call into a derived
  generated script from their base script. They need the user-extends-generated
  pattern or explicit methods/signals.

## Decision 2 — Signal connections without generated `_init()`

### Question

Where should generated signal connections happen, and how do we avoid the
lifecycle override trap?

### Evidence

- **`_init()` override without `super` loses connections.**
  A generated script connects `ping` in `_init()`. Emitting `ping` normally
  fires the handler. A user script that overrides `_init()` without `super`
  suppresses the base `_init()` (`base_init_runs == 0`). The signal is not
  connected and the handler does not run.
- **Connections in generated `_ready()` before the hook call survive hook
  overrides.**
  The generated `_ready()` checks `is_connected`, connects directly to
  `_flowblocks_on_ping`, then calls `_flowblocks_on_ready()`.
  The user overrides `_flowblocks_on_ready()` without `super`.
  After `_ready()`, the signal is still connected.
  Emitting `ping(5)` gives hits
  `["user_ready", "visual_ping:5", "user_ping:5"]`.
  The user's own `_on_ping` is never called.
- **Connecting to an `_on_*` wrapper is unsafe.**
  A generated script connects `ping` to `_on_ping`. A user script overrides
  `_on_ping`. Emitting `ping(8)` gives only `["user_wrapper:8"]`; the
  generated wrapper logic is bypassed.
- **Duplicate guard works.**
  Calling `_ready()` twice on the hook-override instance with an
  `is_connected` guard delivers each emit once, not twice.
- **Tree re-entry keeps one connection.**
  `test_signal_reentry.gd` adds the node, emits, removes and re-adds it, and
  emits again. One connection remains, delivery is once per emit, and
  `request_ready()` plus the guard does not duplicate delivery.
- **Raw lifecycle overrides remain a footgun.**
  A user script that overrides `_ready()` without `super` loses the
  connection (`hits == ["user_ready_raw"]`). No generated lifecycle method can
  prevent this. The documented user contract must be: override
  `_flowblocks_on_*` hooks, not raw lifecycle methods without `super`.
- **Missing signal parse behavior:**
  - Direct access (`body_entered.connect(...)`) on `CharacterBody2D` fails to
    parse because the identifier is not declared.
  - String connection (`connect("body_entered", ...)`) compiles. Failure moves
    to runtime.
  - A `has_signal` guard compiles and skips the missing signal at runtime.
  - `is_connected()` on a missing signal logs an error, so `has_signal()`
    must be checked first.
- **Generation-time signal validation works:**
  - `ClassDB.class_has_signal("CharacterBody2D", "body_entered")` is false.
  - `ClassDB.class_has_signal("Area2D", "body_entered")` is true.
  - `ClassDB.class_has_signal("Node2D", "visibility_changed")` is true
    (inherited signal).
  - `ClassDB.get_parent_class("Area2D")` returns `"CollisionObject2D"`.
  - `GDScript.has_script_signal("ping")` finds signals declared in a script.
    Walking `get_base_script()` plus the native base chain finds both custom
    and native inherited signals.
- **Handler arity is not caught by reload.**
  A handler with zero arguments connected to a one-argument signal compiles.
  At emit time Godot logs an error and the handler does not run. Generation
  must validate arity before emitting the connection.
- **Changes during play:** connections do not need `_init()`.
  Moving connection setup to generated `_ready()` avoids the `_init()` trap.

### Decision

Put connection setup in the generated `_ready()` lifecycle wrapper, **before**
calling `_flowblocks_on_ready()`. Do not put connections in `_init()`.

Use a separate generated function such as `_flowblocks_connect_signals()`:

```gdscript
func _ready() -> void:
	# Include only if the base chain defines _ready:
	super._ready()
	_flowblocks_connect_signals()
	_flowblocks_on_ready()

func _flowblocks_connect_signals() -> void:
	if has_signal("body_entered") and not is_connected(
			"body_entered", _flowblocks_on_body_entered):
		connect("body_entered", _flowblocks_on_body_entered)

func _flowblocks_on_body_entered(body: Node2D) -> void:
	# Visual logic goes here.
	pass
```

Rules:

1. Connect to `_flowblocks_on_<signal_name>` directly. Do not generate
   `_on_<signal_name>` wrappers.
2. Use the guarded string connection form:
   `if has_signal(name) and not is_connected(name, callable): connect(...)`.
   Direct property access can break parse if the declared base lacks the
   signal.
3. Validate every signal at generation time against the declared target class
   chain:
   - native classes: `ClassDB.class_has_signal()` and `get_parent_class()`;
   - scripts: walk `get_base_script()` with `has_script_signal()`, then walk
     the native chain from `get_instance_base_type()`.
   If the signal does not exist, do not emit the connection and report a
   validation error.
4. Validate handler argument count against the signal arguments at generation
   time. `reload()` alone will not catch a mismatch.
5. Guard with `has_signal()` before `is_connected()`.
6. Document that users must override `_flowblocks_on_*` hooks. Overriding raw
   `_ready()` without `super` still loses generated lifecycle and connection
   setup.

### Limitations

- Signal argument metadata API was not separately exercised; implementation
  must confirm the exact source of signal argument counts for native and
  script signals.
- A user script can still override the generated connection function name
  itself. The `_flowblocks_*` naming convention reduces this risk; it cannot
  remove it.
- This decision does not add automatic disconnection on tree exit. Godot
  removes connections when the receiver is freed; long-lived external signals
  may need an explicit disconnect policy later.

## Decision 3 — Validation of generated GDScript before runtime

### Question

How do we validate generated GDScript before it reaches runtime and before
FlowBlocks writes or replaces anything?

### Evidence

- **In-memory validation works.**
  `GDScript.new()` + `set_source_code()` + `reload()` returns `OK` for valid
  code and `can_instantiate() == true`. The script runs.
  In-memory scripts resolve `extends "res://..."` targets and instantiate with
  the custom base.
- **Malformed code is caught by `reload()`.**
  Each of these returns a nonzero error and `can_instantiate() == false`:
  - syntax error (unterminated string);
  - unknown identifier;
  - unknown method on base;
  - missing `extends` target;
  - cyclic `extends`;
  - invalid static type assignment;
  - direct access to a missing signal member.
- **Some bad generated code still compiles.**
  - String `connect("body_entered", ...)` on `CharacterBody2D` returns `OK`
    and `can_instantiate() == true`. Failure happens at runtime.
  - Wrong signal handler arity returns `OK` and `can_instantiate() == true`.
    Failure happens at emit time.
  - Therefore parse validation must be combined with generation-time semantic
    checks (signal existence and handler arity).
- **Godot 4.4 does not expose structured parse errors through public API.**
  - Failed `reload()` returns only an `Error` integer (43, "Parse error").
  - `ClassDB.class_has_method("ScriptLanguage", "validate") == false`.
  - `ClassDB.class_has_method("GDScript", "get_parse_errors") == false`.
  - Detailed messages and line numbers appear in engine output/stderr only.
    They are not returned as an errors array.
- **Temporary-file validation works but has cache/cleanup concerns.**
  A valid script written to `user://milestone2_validation_tmp.gd` loads
  through `ResourceLoader.load(..., CACHE_MODE_IGNORE)`, runs, and cleans up.
  An invalid temp file returns null or cannot instantiate and also cleans up.
- **In-memory validation is enough for the generated-code contract.**
  It avoids writing files before validation and does not need a temporary
  resource path.

### Decision

Validate generated source **in memory** with `GDScript.reload()` before any
file write or parent-script replacement. Combine it with generation-time
semantic validation.

Recommended contract:

```gdscript
static func validate_generated_script(source: String) -> Dictionary:
	var script := GDScript.new()
	script.set_source_code(source)
	var err := script.reload()
	var ok := err == OK and script.can_instantiate()
	return {
		"ok": ok,
		"error_code": err,
		"error_text": error_string(err),
		"script": script if ok else null,
	}
```

Required behavior:

1. Run validation after generation and before writing the generated file or
   calling `set_script()` on the parent.
2. If `ok` is false, do not write the file and do not replace the parent
   script. Return the failure to the caller so the editor can show an error.
3. Generation-time checks must also reject:
   - signals that do not exist on the target class chain;
   - handler argument count mismatches;
   - any `super` call whose base chain does not define the method.
4. `error_text` is only a generic engine error name (for example
   "Parse error"), not a source line or detailed message. If the editor later
   needs line-level messages, a separate validation subprocess or stderr
   capture is required. That is not part of this milestone.
5. Use the in-memory path for editor validation. Temporary files are not
   required.

### Limits and unverified behavior

- **Detailed error extraction:** not available through `GDScript` or
  `ScriptLanguage` in Godot 4.4. Only the `Error` code and generic error text
  are programmatically available.
- **Editor UI:** validation ran in headless mode (`Engine.is_editor_hint()`
  false). Editor-specific display is not tested.
- **Exported release builds:** GDScript parser availability and reload
  behavior in exported builds are not tested. Mark as unverified.
- **Other Godot versions:** only 4.4 stable was tested. The audit already
  notes that 4.5/4.6 compatibility is unverified.

## Remaining risks and unresolved items

1. **Generated-file marker:** implementation needs a reliable marker to
   distinguish FlowBlocks-generated scripts from handwritten scripts. Without
   it, visual-on-top detection can re-wrap a generated script.
2. **Name collisions in visual-on-top:** generated methods or variables can
   shadow base members. Generation should detect or avoid collisions, not
   tested here.
3. **Visual-on-top ordering:** base custom code runs before generated visual
   logic. Wrapping generated logic to run custom code after it is not
   possible from the base script alone.
4. **Raw lifecycle overrides:** users who override `_ready()`, `_process()`,
   `_physics_process()`, or `_init()` without `super` still break generated
   execution. The hook convention is required and must be documented.
5. **Signal argument metadata:** the exact API for reading signal argument
   counts for native and script signals must be confirmed during
   implementation.
6. **Structured validation errors:** not available in Godot 4.4 public API.
7. **Release export validation:** unverified.

## Files added

- `prototype/milestone2/test_milestone2.gd` — 67 checks for all three areas.
- `prototype/milestone2/test_signal_reentry.gd` — 4 tree re-entry checks.
- `prototype/milestone2/fixtures/*.gd` — inheritance and signal fixtures.
- `docs/MILESTONE_2_DECISIONS.md` — this report.

## Prototype preservation and production status

- `prototype/coexistence/` is unchanged and its runner passes.
- No files under `addons/` were changed.
- No existing tests under `tests/` were changed.
- `project.godot` is unchanged.
- No production implementation was started.
- `git status` shows only the new Milestone 2 experiment files and the
  Milestone 2 docs (`docs/MILESTONE_2_PROMPT.md` from before this run plus
  this report).
