# Milestone 2 Coding-Agent Prompt — Script Coexistence Design Resolution

You are working in `/home/psychofsih/Documents/GitHub/godot-flowblocks`.
Read this prompt fully before you start. Do not implement production code.

## Context

- Milestone 0 (technical audit) is complete: `TECHNICAL_AUDIT_REPORT.md`.
- Milestone 1 (script coexistence investigation) is complete:
  `prototype/coexistence/ARCHITECTURE_PROPOSAL.md`.
- The Milestone 1 prototype is in `prototype/coexistence/`. It is run with:

  ```bash
  godot --path . --headless -s prototype/coexistence/test_coexistence.gd
  ```

- Established findings from Milestone 1:
  1. Generated-script inheritance works. A handwritten script can extend the
     generated script.
  2. Lifecycle delegation works. Generated lifecycle methods call
     `_flowblocks_on_*` hooks. Handwritten scripts can override the hooks and
     call `super`.
  3. Signal connections in generated `_init()` have the same override problem.
  4. Generated code validation is required. A bad connection can stop the whole
     generated script from loading.
  5. GDScript has single inheritance. A node whose script already extends a
     custom base class cannot also extend the generated script.
- Current relevant production code (read it, do not change it):
  - `addons/block_code/code_generation/script_generator.gd`
  - `addons/block_code/block_code_node/block_code.gd`
  - `addons/block_code/code_generation/block_definition.gd`

## Goal

Resolve three architecture decisions with reproducible experiments:

1. **Script inheritance**: What happens when a node already extends a custom
   base class?
2. **Signal handling**: How do signals get connected without generated `_init()`?
3. **Code validation**: How is generated GDScript validated before runtime?

Each decision must be supported by evidence from Godot 4.4 headless runs.
Do not guess Godot behavior. If an API or behavior cannot be verified, say so
explicitly.

## Hard constraints

- **Do not modify production code.** Do not edit anything under
  `addons/block_code/`. This includes the block editor, AST, serialization,
  generator, block definitions, and runtime `BlockCode` node.
- **Do not modify the existing test suite** under `tests/`.
- **Do not modify `prototype/coexistence/`.** Preserve it unchanged as the
  regression prototype.
- **Do not modify `project.godot`**, scenes, or other project configuration.
- **Do not implement the decisions in production code.** Milestone 2 produces
  decisions, experiments, and a report only.
- Put all new experiment files under `prototype/milestone2/`.
- Put the decision report at `docs/MILESTONE_2_DECISIONS.md`.
- Keep changes focused. No unrelated cleanup or refactoring.
- Confirm the Godot version at the start and record it in the report.
- All experiments must run headless and exit with a nonzero status on failure.
  Print `PASS` or `FAIL` for each check.
- Clean up temporary scripts and files created during experiments.
- Run the existing GUT suite at the end to prove that nothing regressed:

  ```bash
  godot --path . --headless -s addons/gut/gut_cmdln.gd -gexit
  ```

- Run the Milestone 1 prototype at the end and confirm it still passes.

## Required experiments

### 1. Script inheritance with a custom base class

Question: A node's handwritten script already extends a custom base class.
What should FlowBlocks do so the developer does not have to restructure the
project?

Test at least these cases on Godot 4.4 headless:

- **Baseline**: user script extends the generated script. Confirm it still
  works as in Milestone 1.
- **Visual-on-top**: generated script extends the user's custom base script
  (for example `extends "res://path/to/my_base.gd"`) and is attached to the
  node. Test:
  - Script loading and inheritance. Confirm the generated instance is a
    subtype of the custom base.
  - Access to base properties, methods, exported variables, and signals.
  - Lifecycle behavior: `_init`, `_ready`, `_process`, `_physics_process`.
    Check whether base lifecycle methods run, and whether generated code must
    call `super`.
  - How the user adds custom logic in this mode. Can the base script define
    `_flowblocks_on_*` hooks? What happens if it does not?
  - Method and variable name conflicts between base and generated code.
  - Multiple inheritance levels, `class_name` resolution, `extends` with
    `res://` paths, and reload/regeneration behavior.
- **Controller or composition fallback**: the generated logic runs on a
  separate node and communicates with the user's node. Check viability
  against current block templates that assume `self` is the target node
  (for example `velocity = ...` and `move_and_slide()`). Document what would
  break.
- **Library-only mode**: the generated script is not attached. The user calls
  its functions manually. Test loading and method calls.
- **Detection**: determine how to detect a custom base class at generation
  time. Test `script.get_base_script()`, inheritance chains, and built-in
  versus custom base classes.
- If another GDScript mechanism looks viable, test it only if it is simple.
  Do not rely on unsupported or fragile tricks.

Decision required: one explicit recommendation for each node state:

- node has no script;
- node has a script extending a native Godot class;
- node has a script extending a custom base class.

Include the exact detection rule, the integration contract for later
implementation, the user-facing behavior when a case is unsupported, and the
rejected options with reasons. Answer the custom-base-class question directly.

### 2. Signal connections without generated `_init()`

Question: Where should generated signal connections happen, and how do we
avoid the lifecycle override trap?

Test on Godot 4.4 headless:

- **Current `_init()` behavior**: Does a handwritten `_init()` override without
  `super()` suppress the generated `_init()`? Test `_init` order between base
  and child. Confirm when connections are lost.
- **Connection timing**: Compare connecting in generated `_ready()`,
  `_enter_tree()`, and deferred calls. Check order relative to user overrides,
  node re-entry, duplicate connections, and nodes not yet in the tree.
- **Invalid signals at parse time**: Test a signal that does not exist on the
  declared base class, for example `body_entered` on `CharacterBody2D`.
  Compare direct property access (`body_entered.connect(...)`) with string
  connection (`connect("body_entered", ...)`) and with a `has_signal` guard.
  Determine which forms prevent a parse error and which fail only at runtime.
- **Generated signal validation**: Test `ClassDB` APIs for checking signals on
  built-in classes and inheritance chains. Document limits for custom scripts
  and `class_name`.
- **Handler dispatch and overrides**: Test a user overriding `_on_body_entered`
  and `_flowblocks_on_body_entered`, with and without `super`. Confirm that
  connections do not bypass the generated hook by accident. Test that the
  visual logic runs exactly once.
- **Duplicate protection**: Test `is_connected` or another guard when ready
  runs again or the node re-enters the tree.
- **Handler signatures**: Test what happens when the handler argument count
  does not match the signal.

Decision required: the exact connection location and lifecycle point, the
code shape, the wrapper/hook naming convention, the duplicate-connection
guard, how invalid signals are handled, and what is guaranteed at parse time
versus runtime.

### 3. Validation of generated GDScript before runtime

Question: How do we validate generated GDScript before it reaches runtime and
before FlowBlocks overwrites or writes anything?

Test on Godot 4.4 headless:

- **In-memory validation**: Test `GDScript.new()`, `set_source_code()`, and
  `reload()`. Record return values and side effects. Test whether `extends`
  with a `res://` script path, `class_name`, and `preload` resolve.
- **Error details**: Determine whether parse errors are available
  programmatically. Test `ScriptLanguage.validate` or any other API available
  in Godot 4.4. Record whether you can get error messages and line numbers, or
  only a boolean or `Error` code.
- **Malformed inputs**: Test at least:
  - syntax error;
  - unknown identifier;
  - unknown method on the base class;
  - unknown signal with direct property access;
  - unknown signal with string `connect`;
  - wrong signal handler signature;
  - missing `extends` target file;
  - cyclic `extends`;
  - invalid static typing.
  Record which errors are caught by `reload()`, which appear only on
  instantiation or adding to the tree, and which crash or print errors.
- **In-memory versus file-based validation**: Compare an in-memory `GDScript`
  with a temporary script file loaded through `ResourceLoader`. Check path
  resolution, resource cache side effects, and cleanup.
- **Failure behavior**: Decide what the validation result must contain and
  what must happen on failure. On failure, FlowBlocks must not write the
  generated file and must not replace the parent script. Validation errors
  must be available for the editor to show.
- **Version and environment limits**: Record behavior in the editor and in
  headless runs. If exported release builds cannot be tested, state that
  explicitly as unverified.

Decision required: the exact validation mechanism with a verified code
snippet, the result contract (for example `ok` plus an errors array), the
failure behavior, the limits of the mechanism, and where it plugs into the
generation flow later. Do not modify that flow now.

## Deliverables

1. Runnable experiments under `prototype/milestone2/` with a single headless
   runner or clearly documented commands. Each check prints `PASS` or `FAIL`,
   and the runner exits nonzero on any failure.
2. `docs/MILESTONE_2_DECISIONS.md` containing, for each of the three areas:
   - the question and the options tested;
   - the commands used and observed results;
   - the decision with evidence;
   - the integration contract for later implementation;
   - edge cases, limitations, and unresolved risks.
3. A section in the report that confirms:
   - the Godot version and test command outputs;
   - the Milestone 1 prototype is unchanged and passes;
   - the existing GUT test suite passes;
   - `git status` shows only the new experiment files and the new report.
4. Do not modify or add production implementation code.

## Acceptance criteria

- All three decisions are explicit and supported by Godot 4.4 headless runs.
- The custom-base-class path gives a clear recommendation that does not
  require developers to restructure their project.
- Signal handling does not rely on generated `_init()`, and invalid signals
  cannot break the generated script at parse time without a controlled
  failure.
- Validation catches malformed generated scripts before runtime and defines
  a safe failure path.
- No production files, existing tests, `project.godot`, or
  `prototype/coexistence/` are changed.
- Existing tests and the Milestone 1 prototype pass.
- The report states clearly what was verified and what was not.

## Final response

Report the three decisions, the commands you ran, any failures, and the files
you added. Do not include a production implementation.
