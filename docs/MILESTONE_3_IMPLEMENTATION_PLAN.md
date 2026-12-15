# Milestone 3 — Production Implementation Plan

**Date:** 2026-12-15
**Repository:** `llPsychoFish/godot-flowblocks`
**Primary baseline:** Godot 4.4 Stable (Linux)
**Secondary target:** Godot 4.6 Stable (Windows)
**Status:** Planning and investigation only. No production code or existing tests changed.

## Evidence labels used in this document

- **[Verified]** — Observed in a headless Godot 4.4 run in Milestone 1, Milestone 2, or this planning investigation.
- **[Repository]** — Current behavior visible in the existing addon code.
- **[Proposed]** — Recommended design for implementation.
- **[Unverified]** — Must be tested during implementation on Godot 4.4 and 4.6.

---

## 1. Executive summary

FlowBlocks must integrate into existing Godot projects without taking ownership of
the developer's handwritten scripts. This plan keeps the block editor, AST,
serialization trees, generator architecture, and custom block systems. It adds
a coexistence layer around generation, validation, file ownership, and script
application.

The main recommendations are:

1. **Generated scripts are machine-owned files.** They have a stable header
   marker, source identity, and body hash. They live under a dedicated managed
   directory.
2. **Handwritten scripts are developer-owned files.** FlowBlocks never writes,
   renames, or rewrites a file without the generated header marker.
3. **Inheritance uses four explicit modes:** DIRECT, USER_EXTENDS_GENERATED,
   VISUAL_ON_TOP, and LEGACY.
4. **Lifecycle logic uses hooks.** Generated lifecycle wrappers call
   `_flowblocks_on_*` hooks. `super` calls are emitted only when the base script
   chain defines the method.
5. **Signal connections happen in `_ready()`.** Connections target
   `_flowblocks_on_<signal>` directly and use guarded string connections.
6. **Validation happens before save and apply.** The order is
   **Generate -> Validate -> Save -> Apply**. Failure preserves the previous
   working script and generated file.
7. **Collision protection is explicit.** Conflicts with user or native members
   produce errors; FlowBlocks must not silently shadow developer code.
8. **Legacy projects migrate lazily and safely.** Old version-0 scenes do not
   write files on load. Old runtime behavior remains available until the user
   edits and saves the script or an explicit migration action is added.
9. **The Milestone 1 and Milestone 2 prototypes stay untouched as permanent
   regression fixtures.**

The proposed sequence 3A–3F is appropriate, with two clarifications:

- 3D (validation) and 3E (collision protection) can proceed in parallel after
  3C result types exist.
- Migration primitives belong in 3A/3B, while 3F verifies the complete
  migration path.

### 1.1 Implementation clarifications (required before production work)

#### 1.1.1 Manually edited generated files require confirmation

A generated file whose body hash no longer matches the header has been edited
by a developer. A backup is not enough protection.

[Proposed]

- `GeneratedScriptStore.write_validated()` must **not** replace a user-modified
  generated file by default.
- It returns `{ok: false, error_code: "UserModifiedConfirmationRequired",
  needs_confirmation: true}` and leaves the file untouched.
- The editor/applier must ask for explicit confirmation before replacing the
  file.
- Only after confirmation does FlowBlocks create a timestamped `.bak` backup
  and write the new generated file atomically.
- Declining confirmation leaves the existing file unchanged.
- A normal unmodified generated file can be replaced after validation without
  a confirmation prompt.
- A non-generated file is always refused, never prompted as a generated file.

#### 1.1.2 Mode switching between visual-on-top and user-extends-generated

The mode is detected from the current script chain, not stored as a separate
flag. Changing modes is an explicit operation and must not silently reverse
inheritance.

[Proposed] Mode definitions:

- **VISUAL_ON_TOP**: node's attached script is generated; generated base is
the developer's handwritten script.
- **USER_EXTENDS_GENERATED**: node's attached script is the developer's
  handwritten script; its base chain contains the generated script.

Switching rules:

1. **Never change a developer-owned script silently.** If a switch needs an
   `extends` line change in a handwritten script, ask for confirmation and
   show the exact change. Offer an explicit assisted edit with a backup and
   undo, or require the user to make the edit manually.
2. **VISUAL_ON_TOP -> USER_EXTENDS_GENERATED**:
   - Keep the same generated file identity/path.
   - First regenerate generated source extending the handwritten script's
     original base (native or custom base), so no inheritance cycle exists.
   - Then change the handwritten script's `extends` to the generated script
     path after confirmation.
   - Attach the handwritten script to the node.
   - Validate the full chain and confirm there is exactly one generated script
     in the base chain.
3. **USER_EXTENDS_GENERATED -> VISUAL_ON_TOP**:
   - First change the handwritten script's `extends` back to its original base
     after confirmation, or require the user to do it.
   - Regenerate the generated script to extend the handwritten script path.
   - Attach the generated script to the node.
   - Validate that there is exactly one generated layer and no cycle.
4. **No implicit switching:** selecting blocks, regenerating, or opening a
   scene must not reverse inheritance or move script references. A switch is
   an explicit mode-change action.
5. **Reject ambiguous states:** if both the top script and a base script are
   generated, if there are two generated layers, or if a script path cannot
   be resolved, stop and report an error instead of changing modes.
6. Mode changes use the same transaction and validation rules as normal
   generation (see 1.1.3).

#### 1.1.3 Transactional save and apply

The order **Generate -> Validate -> Save -> Apply** is required. The complete
operation is a transaction across files, scene data, and editor undo state.

[Proposed] Before any mutation, snapshot:

- generated file existence, source, hash, and backup path if relevant;
- parent node's previous script resource;
- parent node's script property values
  (`PROPERTY_USAGE_SCRIPT_VARIABLE`);
- `BlockScriptSerialization` metadata, inline preview, trees, and version;
- editor filesystem refresh state.

Apply steps:

1. Prepare candidate source and run collision, semantic, and parse validation.
2. Preflight file ownership, path, directory, and write permission.
3. Save generated file atomically (and backup after user-edit confirmation).
4. Apply script attachment and restore property values.
5. Update serialized metadata and version.
6. Commit one editor undo action containing file, scene, and metadata changes.

Rollback on any failure:

- Restore previous parent script resource and previous property values.
- Restore previous `BlockScriptSerialization` fields (including metadata and
  version).
- Restore previous generated file content, or remove a newly created file.
- Remove temporary files and accidental backups from the failed attempt when
  safe.
- Refresh the editor filesystem back to the restored file.
- Leave the previous working script and file usable.
- Report the failure; do not leave a partially migrated scene.

Editor undo/redo must reverse the same transaction: restore file content,
metadata, script attachment, and property values. `GeneratedScriptStore`
provides `restore_previous()` for the file part of this rollback contract.

#### 1.1.4 Exported game compatibility is mandatory

Editor success does not prove exported-game success.

[Proposed mandatory gate]

- Generated scripts must be included in the exported PCK/binary. Normally a
  generated script is referenced by a scene attachment or by a user script's
  `extends` path. Verify both visual-on-top and user-extends-generated cases.
- Add a minimal export test project fixture with a handwritten base, generated
  script, a lifecycle hook, and a signal hook.
- Export it with the Godot 4.4 Linux export template and run the exported
  binary headless; assert that the generated script loads and hooks execute.
- Repeat on Godot 4.6 Windows before release when that environment is
  available.
- If an export preset needs an include filter for `res://generated/flowblocks/`,
  document and test it. A dynamically loaded file without a scene/script
  reference must not be silently missing from an export.
- This is required in Phase 3F and is a release gate, not an optional future
  task.

#### 1.1.5 Phase 3A implementation note

Phase 3A is implemented in the working tree without changing `BlockCode` or
runtime script application:

- `generated_script_identity.gd`: header, source ID, body hash, detection,
  chain inspection, deterministic path generation, managed-path check.
- `generated_script_store.gd`: ownership checks, user-edit confirmation gate,
  backup, atomic write, restore, and safe generated-file removal.
- `BlockScriptSerialization`: optional metadata fields and helpers with
  backward-compatible defaults.
- `CURRENT_DATA_VERSION` remains `0`. Bumping it now would mark saved scenes
  as version 1 before any generated file path exists. Bump it when the applier
  actually writes metadata in 3C/3F.

---

## 2. Confirmed architectural decisions

| Decision | Confirmed design | Evidence / status |
|---|---|---|
| Script coexistence | Visual-on-top when a node has a handwritten script. Do not force project restructuring. | Milestone 2: [Verified] full chain `custom_base -> user script -> generated script` works when `super` calls are valid. |
| No-script nodes | Attach generated script directly. | Milestone 1/2: [Verified] generated-only usage works. |
| Already generated nodes | Do not wrap a generated script again. | Milestone 2: [Verified] base-script detection works. Design rule: [Proposed]. |
| Lifecycle delegation | Generated wrappers call `_flowblocks_on_*` hooks; users override hooks. | Milestone 1/2: [Verified]. API documentation requirement: [Proposed]. |
| Signal connections | Connect in `_ready()`, not `_init()`. Connect directly to `_flowblocks_on_<signal>`. | Milestone 2: [Verified] `_init` override lost connections; `_ready` before hook survived hook override; `_on_*` wrapper was bypassed. |
| Validation | In-memory `GDScript.reload()` plus semantic checks before write/apply. | Milestone 2: [Verified] parse checks catch syntax/type/extends errors; semantic checks are required for missing signals, arity, and `super`. |
| Validation failure | Preserve the previous working script and generated file. | Approved requirement: [Proposed] contract. |
| Controller architecture | Not the default approach. Keep as possible future alternative. | Milestone 2: [Verified] current templates using `velocity` and `move_and_slide()` fail to parse on a separate Node. |
| Raw lifecycle overrides | Document as a limitation. Users must override hooks. | Milestone 2: [Verified] raw `_ready()` without `super` loses generated setup. |
| Ownership | Generated files are machine-owned; handwritten files are developer-owned. | Requirement and design rule: [Proposed]. |

### Current repository behavior baseline

- [Repository] `BlockCode._ready()` calls `_update_parent_script()` at runtime.
- [Repository] `BlockCode._update_parent_script()` builds an in-memory
  `GDScript`, calls `reload()` without checking the result, snapshots
  `PROPERTY_USAGE_SCRIPT_VARIABLE` values, calls `parent.set_script(script)`,
  calls `parent.set_process(true)`, restores properties, and calls deferred
  `simple_setup()` when present.
- [Repository] `BlockCode._enter_tree()` creates a default
  `BlockScriptSerialization` in the editor and fills `script_inherits` from
  `_get_custom_or_native_class(get_parent())`.
- [Repository] `BlockCode._get_configuration_warnings()` warns that an existing
  parent script will be overridden.
- [Repository] `MainPanel.save_script()` regenerates `generated_script` into
  the `BlockScriptSerialization` resource with undo/redo. It does not write a
  `.gd` file or attach a script in the editor.
- [Repository] `ScriptGenerator.generate_script()` combines entry ASTs by their
  root code, emits `extends <script_inherits>`, emits variables, connects
  signals in `_init()`, and emits entry methods directly as `_ready`,
  `_process`, `_physics_process`, `_on_<signal>`, or custom methods such as
  `define_method`.
- [Repository] Generated output is stored inline in the scene resource under
  `BlockScriptSerialization.generated_script`. Example scenes contain embedded
  sub-resources.
- [Repository] Existing tests cover AST text, script generation, categories,
  one compatibility scene, and block canvas property lookup. The GUT suite has
  4 scripts and 15 tests.
- [Repository] The addon uses `Constants.CURRENT_DATA_VERSION = 0` and
  `MainPanel._try_migration()` only prints a warning when the version differs.

---

## 3. Proposed runtime architecture

### 3.1 Current flow

```text
Block UI edit
  -> BlockCanvas rebuilds AST
  -> ScriptGenerator.generate_script()
  -> MainPanel.save_script() stores generated_script in BlockScriptSerialization
  -> runtime BlockCode._ready()
  -> BlockCode._update_parent_script()
  -> GDScript.new().set_source_code().reload()
  -> parent.set_script(script)          # replaces handwritten script at runtime
```

### 3.2 Target flow

```text
Editor edit/save
  -> AST generation (existing BlockCanvas + AST)
  -> ScriptCoexistenceApplier.generate_for_block_code()
       -> ScriptInheritancePlanner.plan_for_node()
       -> ScriptGenerator.generate_coexistence_script()
       -> MemberCollisionChecker.find_collisions()
       -> GeneratedScriptValidator.validate_result() + validate_source()
  -> if ok:
       -> GeneratedScriptStore.write_validated()  (Generate -> Validate -> Save)
       -> update BlockScriptSerialization metadata via undo/redo
       -> attach generated script to parent via undo/redo (Apply)
  -> if failure:
       -> show errors, keep previous working script and file

Runtime
  -> scene has generated script attached (DIRECT / VISUAL_ON_TOP)
     or user script extends generated script (USER_EXTENDS_GENERATED)
  -> BlockCode._ready() verifies attachment and metadata
  -> no script replacement when attachment is already correct
  -> legacy version-0 scenes use the old runtime fallback until migrated
```

### 3.3 Inheritance modes

| Target node state | Mode | Generated `extends` target | Parent node script after apply |
|---|---|---|---|
| No script | DIRECT | Native class or custom class target | Generated script |
| Handwritten script, no generated in base chain | VISUAL_ON_TOP | Existing handwritten script path (`res://...gd`) | Generated script; handwritten script becomes base |
| User script already extends generated script | USER_EXTENDS_GENERATED | Existing generated base below user script; do not wrap | User script stays attached |
| Node script is already generated | DIRECT / reuse | Existing base below generated; do not wrap again | Generated script stays attached |
| Old `version = 0` script with no generated path | LEGACY | Not changed on load | Old runtime behavior until edit/save migration |

Detection uses the node's current script and the full `get_base_script()`
chain. [Verified] `get_base_script()` identifies user and generated scripts,
and `get_instance_base_type()` identifies the native class.

### 3.4 Script resource loading and caching

[Verified in this planning investigation, Godot 4.4 headless]

- Writing a script file to the same path and loading it with
  `ResourceLoader.CACHE_MODE_REUSE` returned the old script content.
- Loading after the rewrite with `CACHE_MODE_IGNORE` or `CACHE_MODE_REPLACE`
  returned the new content in the probe.
- The resource object identity remained the same in that probe. Do not rely on
  object identity alone to detect content changes.

[Proposed]

- Always validate the candidate source in memory before writing.
- After atomic write, refresh the editor filesystem and load the script with a
  fresh cache mode (`CACHE_MODE_REPLACE` or `CACHE_MODE_IGNORE`, verified on
  4.4 and 4.6).
- Verify attachment by checking the script's resource path, generated marker,
  and source hash, not only `node.get_script()` object identity.
- [Unverified] Exact editor filesystem refresh behavior after `write_atomic()`
  and whether `EditorInterface.get_resource_filesystem().update_file(path)` is
  sufficient without re-import. Test during 3C/3F.

### 3.5 Property preservation and node setup

[Repository] Current code snapshots `PROPERTY_USAGE_SCRIPT_VARIABLE` values
before `set_script()` and restores them afterward. [Proposed] Keep this
snapshot/restore behavior in the applier for DIRECT and VISUAL_ON_TOP script
switches.

[Unverified] Whether Godot retains all exported script property values when a
node's script changes to a generated script extending the previous script.
Tests must cover custom base exported variables, scene-assigned values, and
inspection after apply/undo.

[Repository] Current code calls `parent.set_process(true)` and deferred
`simple_setup()`. [Proposed] For new scripts, do not force process flags unless
a test proves it is required. Use base `super._ready()` chain for
`SimpleCharacter`/`SimpleSpawner` setup. Keep old behavior in the legacy path.
[Unverified] Exact behavior of examples Pong and spawner must be checked in 3F.

---

## 4. Proposed generated-file ownership and storage model (Part A)

### 4.1 Ownership rule

- A file with the FlowBlocks generated header is **machine-owned**.
- A file without the header is **developer-owned**.
- FlowBlocks may overwrite a machine-owned file after validation and backup
  rules.
- FlowBlocks must never silently overwrite, rename, or delete a
  developer-owned file.

### 4.2 Header and identity

Proposed generated header:

```gdscript
# @flowblocks-generated v1
# @flowblocks-source: res://levels/level_1.tscn::Player/Hitbox
# @flowblocks-body-sha256: <sha256 of generated body>
```

- The marker identifies FlowBlocks output.
- `@flowblocks-source` identifies the scene and node path.
- The body hash detects manual edits to generated files.
- `String.sha256_text()` is available in Godot 4.4. [Verified]
- The body starts after the header. Hash calculation excludes the header
  itself, so the hash line does not create a recursive hash.

Detection:

1. Check `source_code` starts with the marker and a supported version.
2. Parse the header.
3. Compute the body hash and compare it with the header hash.
4. Walk the script base chain with `get_base_script()` to find an existing
   generated script.

[Proposed] To prevent repeated wrapping:

- If the target node script itself is generated -> DIRECT / reuse. Do not
  create another generated script above it.
- If a script's base chain contains generated -> USER_EXTENDS_GENERATED. Do not
  create another generated layer.
- Only a handwritten script with no generated script anywhere in its base
  chain gets VISUAL_ON_TOP.
- A generated-looking script without a valid marker is ambiguous. Stop and
  report an error instead of wrapping or overwriting it.

### 4.3 Storage location and naming

Proposed managed root:

```text
res://generated/flowblocks/
```

Proposed path:

```text
res://generated/flowblocks/<scene_dir>/<scene_base>/<node_path_slug>_blocks.gd
```

Example:

```text
Scene: res://levels/level_1.tscn
Node:  Player/Hitbox
File:  res://generated/flowblocks/levels/level_1/Player__Hitbox_blocks.gd
```

Rules:

- Use the node path relative to the edited scene root.
- Replace `/` with `__`; replace characters outside `[A-Za-z0-9_-]` with `_`.
- Add a short hash suffix if two sanitized node paths collide.
- The scene path plus relative node path gives each enabled node a unique
  identity in the project.
- If the scene is unsaved (`scene_file_path == ""`), refuse file generation
  with a clear message. Keep validation/preview possible, but do not create an
  unstable file path.
- If a node is renamed, compute the new path. Delete the old generated file
  only when it still has the generated marker and its hash matches the stored
  hash. Otherwise leave it and warn.
- Keep generated files inside the project so they can be committed to version
  control and loaded by exported builds. [Unverified] Whether a `.gitignore`
  entry or project setting is needed is a project policy question, not a
  blocker.

### 4.4 Metadata on `BlockScriptSerialization`

Add optional fields with defaults so old resources load unchanged:

```gdscript
@export var generated_script_path: String = ""
@export var generated_script_body_hash: String = ""
@export var generated_base_script_path: String = ""
```

Keep `generated_script` as a compatibility preview/snapshot. When
`generated_script_path` is non-empty, the generated file is the applied
artifact and the inline field is a preview or recovery snapshot.

Keep `Constants.CURRENT_DATA_VERSION` at `0` during Phase 3A. Bump it to `1`
only when the applier actually writes generated-file metadata and migration is
active in 3C/3F. Bumping it earlier would mark scenes as version `1` while
their generated path is still empty. Old resources with empty path and version
`0` are legacy.

### 4.5 Missing, renamed, and corrupted files

| Case | Editor behavior | Runtime behavior |
|---|---|---|
| File missing | Regenerate from block data after validation; if valid write; if invalid report and keep current script | Log clear error; keep current working script; use validated inline snapshot only as last-resort recovery |
| File renamed/moved | Expected path is missing; try regenerate. Never guess a random file belongs to this node unless marker/source ID match | Same as missing; do not overwrite or attach an unrelated script |
| Header missing at expected path | Treat as handwritten collision; refuse overwrite | Do not apply; report error |
| Body hash mismatch | User edited generated file; create timestamped `.bak`, warn, then regenerate after validation | Log warning; prefer current attached script; recover only after validation |
| Invalid GDScript | Never write or apply; keep previous valid file and script | Do not load/apply; log error |
| Stale inline snapshot | Do not trust over current block data in editor | Last-resort only after validation |
| Old version `0` scene | Do not write on load; lazy migrate on edit/save | Use legacy runtime path |

### 4.6 Overwrite protection and atomic write

`GeneratedScriptStore` rules:

1. If target exists and has no generated marker -> return collision error.
2. If target exists with marker and stored body hash matches -> safe
   regeneration.
3. If target exists with marker and body hash does not match -> **do not
   overwrite by default**. Return `UserModifiedConfirmationRequired` with
   `needs_confirmation = true`. The file stays intact. Only after the caller
   gets explicit user confirmation does the store create a timestamped backup
   and write the new validated content.
4. Always write to a temporary file in the same directory and rename over the
   target. On any failure, keep the old file intact. [Verified on Linux 4.4;
   Windows 4.6 behavior needs tests.]
5. `restore_previous()` restores old content or removes a newly created file
   for transactional rollback.

---

## 5. Detailed lifecycle contract (Part C, lifecycle)

### 5.1 Lifecycle table

| Godot event | Generated wrapper? | Execution order | Notes |
|---|---|---|---|
| `_init()` | **No** | No generated `_init`. Base/user `_init` runs normally. | [Verified] Generated `_init` was the old signal connection trap. Do not emit it. Variables initialize by declaration. |
| `_enter_tree()` | No, unless a future block explicitly adds an entry | Base chain runs normally. | No current block uses `_enter_tree`. Do not invent a generated wrapper now. |
| `_ready()` | Yes when a ready block **or any signal hook** exists | 1. `super._ready()` if base chain defines `_ready`<br>2. `_flowblocks_connect_signals()`<br>3. `_flowblocks_on_ready()` if a ready hook exists | [Verified] Connections before hook survive hook override. Ready wrapper is needed for signal-only scripts too. |
| `_process(delta)` | Yes only when a process block exists | 1. `super._process(delta)` if base chain defines `_process`<br>2. `_flowblocks_on_process(delta)` | Do not force `set_process(true)` for new scripts unless tests prove a need. |
| `_physics_process(delta)` | Yes only when a physics process block exists | 1. `super._physics_process(delta)` if base chain defines it<br>2. `_flowblocks_on_physics_process(delta)` | Same rule as `_process`. |
| `_notification(what)` | No | Base/user notification runs normally because generated script does not define `_notification`. | No current block needs `NOTIFICATION_*` handling. |
| Signal callback | Connection only; no `_on_*` wrapper | Signal emits -> `_flowblocks_on_<signal>(args)`; if base defines same hook, it calls `super._flowblocks_on_<signal>(args)` then visual body | [Verified] Connection target must not be `_on_*`. |

### 5.2 Exact order diagram

```text
Node enters tree
  -> base _init (if any; no generated _init)
  -> base _enter_tree (if any; no generated _enter_tree)
  -> generated _ready()
       -> super._ready()               [conditional on base method list]
            -> base custom _ready / simple_setup / user code
       -> _flowblocks_connect_signals() [if any signal entry exists]
            -> has_signal(...) and not is_connected(...)
            -> connect("signal", _flowblocks_on_signal)
       -> _flowblocks_on_ready()        [if ready entry exists]
            -> super._flowblocks_on_ready() [conditional]
            -> visual ready statements in AST order

Every frame (if process entry exists)
  -> generated _process(delta)
       -> super._process(delta)         [conditional]
       -> _flowblocks_on_process(delta)
            -> super hook [conditional]
            -> visual process statements in AST order

Signal emitted
  -> generated connection
       -> generated override of _flowblocks_on_signal(args)
            -> super._flowblocks_on_signal(args) [conditional]
            -> visual signal statements in AST order
```

### 5.3 When to emit `super`

Base script method inspection:

- Walk the base script chain with `get_base_script()`.
- For each script, call `get_script_method_list()`.
- Build a set of method names defined by the base chain.
- Emit `super.<method>(args)` only if that method is in the set.

[Verified] `ClassDB.class_has_method("Node2D", "_ready")` is false in Godot
4.4 because native virtual lifecycle methods are not listed there. Do not use
ClassDB to decide virtual-method `super` calls. Use the script method list.

[Verified] Calling `super._ready()` or `super._flowblocks_on_ready()` when the
base chain does not define the method fails at parse time. Therefore
conditional emission is required, not optional.

### 5.4 Multiple entry blocks for the same event

[Repository] Current `ScriptGenerator.generate_script()` combines entry ASTs
whose root function statement is equal: statements are appended to the
existing root's children. [Proposed] Preserve this behavior.

- Multiple `ready` blocks -> one `_flowblocks_on_ready()` hook, with body
  statements in combined AST order.
- Multiple `process` blocks -> one `_flowblocks_on_process(delta)` hook.
- Multiple blocks for the same signal -> one `_flowblocks_on_<signal>()` hook
  and one connection entry.
- Multiple `define_method` blocks with different method names -> separate
  generated methods.
- Multiple lifecycle wrappers for one event -> never generate duplicates.
- Generated hooks are deterministic; sort signal names for connection output.

### 5.5 Hook and helper naming and collision avoidance

Reserved generated names:

```text
_flowblocks_connect_signals
_flowblocks_on_ready
_flowblocks_on_process
_flowblocks_on_physics_process
_flowblocks_on_<signal_name>
```

Rules:

- These names are part of the public/user extension contract.
- Generated lifecycle wrappers (`_ready`, `_process`, `_physics_process`) are
  allowed to override matching base methods because they call `super`.
- Generated hooks (`_flowblocks_on_*`) are allowed to override matching base
  hooks only when the generated hook calls `super`.
- Any other base or native member using the `_flowblocks_` prefix is a
  collision error. See section 8.
- Do not rename the public hook names silently for backward compatibility.
- Document that overriding raw `_ready()`, `_process()`,
  `_physics_process()`, or `_init()` without `super` bypasses generated
  behavior.

### 5.6 Signal reconnection and tree re-entry

[Verified in Milestone 2]

- `_ready()` connections persist when a node is removed and re-added to the
  tree; one connection remains.
- Calling `_ready()` again or calling `request_ready()` does not duplicate
  delivery when guarded with `is_connected`.
- `has_signal(name)` must be checked before `is_connected(name, callable)`
  because `is_connected` on a missing signal logs an engine error.

[Proposed] Generated connection code:

```gdscript
func _flowblocks_connect_signals() -> void:
	if has_signal("body_entered") and not is_connected(
			"body_entered", _flowblocks_on_body_entered):
		connect("body_entered", _flowblocks_on_body_entered)
```

No automatic disconnect helper is planned in this milestone. Test long-lived
signals and node removal behavior in 3F. [Unverified] Whether a generated
script attached to a re-entered node should explicitly disconnect on
`_exit_tree()` for external emitters; current Godot behavior removes receiver
connections on free, and tree re-entry test kept one connection.

---

## 6. Signal handling design

### 6.1 Generated source shape

```gdscript
extends "res://path/to/user_script.gd"

func _ready() -> void:
	super._ready()                 # only if base chain defines _ready
	_flowblocks_connect_signals()
	_flowblocks_on_ready()         # only if a ready entry exists

func _flowblocks_connect_signals() -> void:
	if has_signal("body_entered") and not is_connected(
			"body_entered", _flowblocks_on_body_entered):
		connect("body_entered", _flowblocks_on_body_entered)

func _flowblocks_on_body_entered(body: Node2D) -> void:
	super._flowblocks_on_body_entered(body)  # only if base defines this hook
	print("Body entered!")
```

### 6.2 Signal rules

1. **No `_init()` connections.**
2. **Connect in `_ready()` before calling `_flowblocks_on_ready()`.** This
   keeps connections alive when a user overrides the ready hook without
   `super`.
3. **Connect directly to `_flowblocks_on_<signal_name>`.** Do not emit
   `_on_*` wrappers; a user override of `_on_ping` bypassed generated logic in
   Milestone 2 tests.
4. **Use string connection with guards.** Direct property access to a missing
   signal fails at parse time; guarded string connection compiles and skips
   missing signals at runtime.
5. **Validate signals at generation time.**
   - Native chain: `ClassDB.class_has_signal()` and `get_parent_class()`.
   - Script chain: walk `get_base_script()` with `has_script_signal()` and
     `get_script_signal_list()`.
   - [Verified] `ClassDB.class_get_signal("Area2D", "body_entered")["args"]`
     gives signal argument metadata; custom script signals expose `args` via
     `get_script_signal_list()`.
6. **Validate handler argument count at generation time.**
   - [Verified] `GDScript.reload()` does not catch wrong handler arity.
   - Wrong arity compiles but fails at emit time and the handler does not run.
   - Compare generated hook argument count with signal argument metadata.
7. **Multiple entry blocks for one signal** combine into one hook and one
   connection, preserving AST order.
8. **Signal hook override behavior:**
   - User override with `super._flowblocks_on_<signal>()` runs both base and
     user logic.
   - User override without `super` replaces generated visual logic
     intentionally.
   - User-defined `_on_<signal>()` is ignored by the generated connection.
9. **Invalid signal handling:** do not emit a connection; return a semantic
   validation error. Runtime guard remains as defense if the target script
   changes after generation.

### 6.3 Signal lifecycle timing

```text
_init:        no generated connections
_enter_tree:  no generated connections
_ready:       base _ready (if any) -> connect signals -> visual ready hook
```

[Verified] The old `_init()` approach lost connections when a user `_init()`
override omitted `super()`. [Verified] Moving connections to `_ready()` before
the hook keeps them when the hook is overridden. [Verified limitation] Raw
`_ready()` override without `super()` still loses generated setup.

---

## 7. Validation pipeline (Part D)

### 7.1 Pipeline order

```text
1. AST generation
   BlockCanvas.build_ast / BlockScriptSerialization.generate_ast_list
        |
        v
2. Source generation
   ScriptGenerator.generate_coexistence_script(context)
        |
        v
3. Collision check (see section 8)
   MemberCollisionChecker.find_collisions()
        |
        v
4. Semantic validation
   signal exists, signal arity, super validity, extends target, no re-wrap
        |
        v
5. In-memory parse/compile validation
   GDScript.new().set_source_code().reload() + can_instantiate()
        |
        v
6. Save generated file (atomic write, ownership checks)
        |
        v
7. Apply script to target node (editor undo/redo or runtime attachment)
```

**Order rule:** Generate -> Collision -> Semantic validate -> Parse validate ->
Save -> Apply. Any failure before Save leaves the old generated file and old
script unchanged.

### 7.2 Validation result representation

Proposed dictionary result:

```gdscript
{
	"ok": false,
	"errors": [
		{
			"category": "semantic_signal",  # parse | semantic | collision | extends | file | apply
			"code": "missing_signal",
			"message": "CharacterBody2D has no signal 'body_entered'.",
			"severity": "error",             # error | warning
			"symbol": "body_entered",
			"phase": "semantic",
		},
	],
	"error_code": 0,
	"error_text": "",
	"source": "",
	"warnings": [],
}
```

Error categories:

| Category | Examples | Can block apply? |
|---|---|---|
| `parse` | Syntax error, unknown identifier, invalid static type, missing extends file, cyclic extends | Yes |
| `semantic_signal` | Missing signal on target chain | Yes |
| `semantic_arity` | Signal handler argument count mismatch | Yes |
| `semantic_super` | `super` method not defined on base chain | Yes |
| `semantic_extends` | Unsaved scene, missing user script path, generated wrapping generated | Yes |
| `collision` | Variable/method/property/constant/signal conflict | Yes |
| `file` | Non-generated file collision, write failure | Yes |
| `apply` | Script attach failure, property restore failure | Yes; rollback |
| `warning` | User-edited generated file backed up; legacy scene pending migration | No (unless parse/apply also fails) |

### 7.3 Parser errors and Godot API limits

[Verified in Milestone 2 and planning]

- In-memory validation catches syntax errors, unknown identifiers, unknown
  methods, missing `extends` targets, cyclic extends, invalid static types,
  and direct missing-signal member access.
- `GDScript.reload()` returns only an `Error` code. Godot 4.4 does not expose
  `ScriptLanguage.validate` or `GDScript.get_parse_errors`.
- Exact parser line numbers and detailed parser messages are not available
  through public API in 4.4. Do not promise them in the editor UI.
- [Proposed] Show `error_string(error_code)` plus the semantic and collision
  messages. Detailed parser output remains in Godot's console/stderr.
- [Unverified] Godot 4.6 parser API behavior. Do not rely on any undocumented
  parse-error API.

### 7.4 Blocking behavior and editor communication

[Proposed]

- Validation **blocks save and apply**. It does not prevent the user from
  editing blocks or viewing a failed preview.
- `MainPanel.save_script()` calls the applier before creating undo/apply
  changes. If `ok` is false, show an `AcceptDialog`/error list and leave the
  previous working script and generated file unchanged.
- Warnings do not block when no error exists; show them in the same panel or
  as editor warnings.
- Validation failure does not create a partial undo entry and does not mark
  the scene changed.
- A user-modified generated file produces a confirmation dialog. No backup or
  write happens unless the user confirms.
- If file write succeeds but attachment fails, restore the previous generated
  file, previous node script, property values, and serialized metadata.
- Runtime does not run GDScript parser validation on `.gd` resources in the
  normal path; exported builds use compiled script resources. [Unverified]
  Exported build behavior and fallback validation must be checked in 3F.

### 7.5 Verified parse matrix from Milestone 2

| Input | `reload()` result | `can_instantiate()` |
|---|---|---|
| Valid script with `extends "res://..."` | OK | true |
| Syntax error | Parse error (43) | false |
| Unknown identifier | Parse error | false |
| Unknown method on base | Parse error | false |
| Missing `extends` path | Parse error | false |
| Cyclic `extends` | Parse error | false |
| Invalid static type | Parse error | false |
| Direct missing signal property | Parse error | false |
| String connect to missing signal | OK | true (runtime fails) |
| Wrong signal handler arity | OK | true (emit fails) |

---

## 8. Collision protection strategy (Part E)

### 8.1 What is compared

Base members from the base script chain and native class:

- `get_script_method_list()`
- `get_script_property_list()` (variables and exported properties)
- `get_script_signal_list()`
- `get_script_constant_map()`
- Native members via `ClassDB.class_get_method_list()`,
  `class_get_property_list()`, and `class_get_signal_list()`.

Generated members from `ScriptGenerationResult`:

- Variables from `block_script.variables`.
- Lifecycle wrappers (`_ready`, `_process`, `_physics_process`).
- Signal hooks and lifecycle hooks (`_flowblocks_on_*`).
- Helper names (`_flowblocks_connect_signals`).
- Custom entry methods such as `define_method`.

### 8.2 Collision matrix

| Generated item | Matches base/native item | Action | Reason |
|---|---|---|---|
| Lifecycle wrapper (`_ready`, etc.) | Base script defines same lifecycle method | **Allow** | Wrapper calls `super`; this is the intended chain. |
| Lifecycle wrapper | Base has no such method | Allow with no `super` | [Verified] `super` would fail parse. |
| Hook `_flowblocks_on_<event>` | Base script defines same hook | **Allow** | Generated hook calls `super`. |
| Hook `_flowblocks_on_<event>` | Base variable/property/constant/signal with same name | Error | Name collision. |
| Helper `_flowblocks_connect_signals` | Any base/native member | Error | Internal generated name must not be shadowed. |
| Generated variable | Base variable, exported property, method, signal, constant | Error | Silent shadowing would break user code. |
| Generated variable | Native property/method/signal | Error | Example: `position`, `velocity`, `visible`. |
| Generated method (`define_method`) | Base/native method/property/constant/signal | Error | Public API collision; do not auto-rename. |
| Any base member beginning `_flowblocks_` | Not an allowed lifecycle wrapper/hook | Error | Reserved generated namespace. |
| User override of generated hook in user-extends-generated | User script is above generated, not base of generated | Intentionally allowed | User owns derived script. |

### 8.3 Policy decisions

- **Never silently rename public generated APIs or block variable names.**
  Return a clear error and let the user rename the block variable or method.
- Error message names the symbol, kind, source (base script path or native
  class), and the block/variable that introduced it.
- Collision check runs before parse validation and before any write/apply.
- In VISUAL_ON_TOP, check the entire base script chain below generated.
- In USER_EXTENDS_GENERATED, check only the base chain below the generated
  script; user overrides above generated are intentional.
- Native collisions are errors by default because generated variables that
  shadow engine properties are unsafe. [Unverified UX] If existing examples
  use conflicting variable names, decide whether a migration warning or hard
  error is needed; do not weaken the default silently.
- [Unverified] Exact behavior of GDScript when two scripts in a chain define
  the same variable/property; the collision checker must prevent relying on it.

---

## 9. Migration strategy (Part F)

### 9.1 What legacy projects look like

[Repository]

- `BlockScriptSerialization.version = 0`.
- `generated_script` is stored inline in `.tscn` sub-resources.
- `BlockScriptSerialization.script_inherits` stores a class name such as
  `SimpleCharacter`, `Area2D`, or `RigidBody2D`.
- Parent node may have no script or may have a handwritten script. Old
  runtime `parent.set_script()` replaced it only during game execution, not in
  the saved scene, unless the user separately saved runtime state.
- Old projects may have already lost handwritten script behavior at runtime.
  **Lost handwritten code cannot be recovered automatically.** Migration only
  prevents future loss and keeps whatever script file still exists.

### 9.2 Version and metadata

- Version `0`: legacy inline only, old runtime path.
- Version `1`: generated metadata fields populated, generated file exists,
  new architecture active.
- Adding optional fields with defaults preserves loading of old resources.

### 9.3 Migration rules

1. **No writes on scene load.** Old scenes load and pack without file or
   script side effects. `tests/data/simple_spawner_compat.tscn` must remain
   safe.
2. **Runtime legacy fallback.** Version-0 scenes use
   `BlockCode._legacy_update_parent_script()` until migrated. This preserves
   current behavior for projects that do not re-edit.
3. **Lazy migration on first editor edit/save.** `MainPanel.save_script()`
   detects version `0` and runs the migration planner/applier.
4. **Generate from current blocks, not from the old inline snapshot.**
   The block AST is the source of truth. The old inline snapshot may be stale
   or include old `_init()` connections.
5. **Plan the inheritance mode from the parent node's current script.**
   - No script -> DIRECT.
   - Existing handwritten script/custom base -> VISUAL_ON_TOP; preserve it.
   - Existing user script that already extends generated -> keep structure.
   - Existing generated script with valid marker -> reuse/direct; do not wrap.
6. **Validate before writing or attaching.** Collision, semantic, and parse
   checks must pass.
7. **Failure leaves old behavior intact.** Keep version `0`, write no file,
   attach no script, show errors, keep legacy fallback available.
8. **Success switches metadata to version `1`** with process in section 7:
   Save generated file -> update metadata/version -> attach script undoably.
9. **Retain inline `generated_script`** as preview and last-resort recovery
   snapshot. It is not the applied artifact once version `1` has a file path.
10. **Mark scene unsaved** after metadata/attachment changes and update the
    editor filesystem.

### 9.4 Ambiguous or unsafe migration states

Refuse migration and report an error (keep legacy behavior) when:

- The scene has no saved file path; cannot derive stable generated path.
- The target parent is not a valid node or has multiple BlockCode children.
- The parent script is a generated-looking script without a valid marker.
- The parent script is missing/unloadable even though scene data references it.
- The parent script's native base does not match the block catalog target in a
  way that cannot be resolved safely.
- The generated file path is occupied by a handwritten file.
- The old blocks produce invalid code, missing signals, wrong handler arity,
  invalid `super` calls, or member collisions.
- The node relationship or edited scene editability check fails.
- Any file write or script attach fails midway; roll back file and script.

Do not guess a handwritten script as generated. Do not overwrite a file just
because its name ends with `_blocks.gd`. Only the header marker establishes
machine ownership.

### 9.5 Downgrade and version control

- After a migrated scene is saved, older plugin versions do not understand
  generated-file metadata and may still run the old runtime replacement path.
  Document taking a Git snapshot before upgrading.
- Commit generated files with the project if the scene references them, or
  follow the project's generated-file policy. Ensure the policy is documented;
  missing generated files must have safe recovery.

---

## 10. Exact production files and functions expected to change

| File | Existing function / field | Planned change | Package |
|---|---|---|---|
| `addons/block_code/block_code_node/block_code.gd` | `_enter_tree()`, `_ready()`, `_update_parent_script()`, `_get_configuration_warnings()`, `_get_custom_or_native_class()` | Add coexistence plan; use applier; keep `_legacy_update_parent_script()` for version 0; update warnings; keep default block script setup compatible. | 3B, 3C |
| `addons/block_code/code_generation/script_generator.gd` | `generate_script()` | Add `generate_coexistence_script()` and helper functions. Keep legacy `generate_script()` temporarily for old tests/fallback. New output uses hooks and `_ready()` connections. | 3C |
| `addons/block_code/serialization/block_script_serialization.gd` | exported fields `script_inherits`, `generated_script`, `version`; constructor; `load_object_script()` | Add optional metadata fields and helper methods; do not change tree serialization or `script_inherits` block-catalog meaning. | 3A |
| `addons/block_code/ui/main_panel.gd` | `save_script()`, `_try_migration()`, `switch_block_code_node()` | Call applier; only commit after validation; implement migration trigger; show validation errors; keep undo/redo for metadata/trees. | 3B, 3C, 3D |
| `addons/block_code/ui/block_canvas/block_canvas.gd` | `generate_script_from_current_window()` | Add result-based generation for preview; use coexistence generator; keep ABI compatibility for simple preview callers. | 3C |
| `addons/block_code/ui/constants.gd` | `CURRENT_DATA_VERSION = 0` | Keep at `0` in 3A; bump to `1` when the applier writes metadata and migration is active in 3C/3F. | 3C/3F |
| `addons/block_code/examples/demo_ingame/demo_ingame.gd` | `save_script()` direct `_update_parent_script()` | Route through applier/editor flow or documented example helper. | 3C |
| `docs/USAGE.md`, `docs/TECH_OVERVIEW.md`, `README.md` | Hook and workflow docs | Document visual-on-top, hooks, generated file ownership, raw override limitation, legacy migration. | 3C |
| `.github/workflows/checks.yaml` | GUT test step | Add prototype regression runner steps after implementation. | 3F |
| `tests/test_code_generation.gd` | Expected output strings | Update in 3F for new coexistence output. | 3F |
| `tests/test_compatibility.gd` | Legacy compatibility test | Extend in 3F for migration metadata/no-write-on-load. | 3F |

Existing files that must **not** be rewritten: `block_ast.gd`,
`block_definition.gd`, block editor UI components, drag manager, picker,
block serialization files, value serialization, block definition `.tres`
files, and custom node block systems.

---

## 11. New files and classes likely to be required

| New file | Class / extends | Main functions | Package |
|---|---|---|---|
| `addons/block_code/script_coexistence/generated_script_identity.gd` | `extends RefCounted` (no global `class_name` unless consistent with plugin style) | `is_generated_source`, `is_generated_script`, `chain_contains_generated`, `find_generated_scripts_in_chain`, `top_generated_script`, `parse_header`, `make_source`, `compute_body_hash`, `is_body_modified`, `generated_path_for`, `sanitize_node_path`, `is_managed_path` | 3A (implemented) |
| `addons/block_code/script_coexistence/generated_script_store.gd` | `extends RefCounted` | `prepare_directory`, `read`, `write_atomic`, `write_validated`, `backup`, `restore_previous`, `remove_generated` | 3A (implemented) |
| `addons/block_code/script_coexistence/script_inheritance_planner.gd` | `extends RefCounted` with `enum Mode` | `plan_for_node`, `detect_mode`, `resolve_extends_target`, `get_target_class_name`, `collect_base_method_names`, `validate_node_relationship` | 3B |
| `addons/block_code/script_coexistence/script_coexistence_migration.gd` | `extends RefCounted` | `is_legacy`, `plan_migration`, `migrate_on_save`, `detect_unsafe_state` | 3A/3B, verified 3F |
| `addons/block_code/script_coexistence/generated_script_validator.gd` | `extends RefCounted` | `validate_source`, `validate_extends_target`, `validate_signal`, `validate_result`, `combine_errors` | 3D |
| `addons/block_code/script_coexistence/member_collision_checker.gd` | `extends RefCounted` | `collect_base_members`, `collect_generated_members`, `find_collisions`, `format_errors` | 3E |
| `addons/block_code/script_coexistence/script_coexistence_applier.gd` | `extends RefCounted` | `generate_for_block_code`, `commit_editor`, `apply_runtime`, `_snapshot_script_properties`, `_restore_script_properties`, `_attach_generated_script`, `_script_matches_mode` | 3C |
| `addons/block_code/code_generation/script_generation_context.gd` | `extends RefCounted` | Data object: `extends_target`, `base_method_names`, `signal_signatures`, `source_id` | 3C |
| `addons/block_code/code_generation/script_generation_result.gd` | `extends RefCounted` | Data object: `source`, `extends_target`, `declared_variables`, `declared_methods`, `lifecycle_wrappers`, `signal_hooks`, `errors` | 3C |
| `tests/test_generated_script_identity.gd` | GUT | identity/storage tests | 3F |
| `tests/test_script_inheritance_planner.gd` | GUT | inheritance/detection tests | 3F |
| `tests/test_script_generator_coexistence.gd` | GUT | generation golden tests | 3F |
| `tests/test_signal_connections.gd` | GUT + fixtures | signal rules | 3F |
| `tests/test_generated_script_validation.gd` | GUT | validation matrix | 3F |
| `tests/test_member_collision_checker.gd` | GUT | collision matrix | 3F |
| `tests/test_generated_script_store.gd` | GUT | atomic write/backup/collision | 3F |
| `tests/test_script_coexistence_applier.gd` | GUT | generate/validate/save/apply | 3F |
| `tests/test_script_coexistence_migration.gd` | GUT | legacy migration | 3F |

---

## 12. Test implementation plan (Part G)

### 12.1 GUT versus standalone headless fixtures

**Use GUT for:**

- Static module tests: identity, path sanitization, header/hash parsing,
  inheritance planner, collision checker, validation API, store policy,
  migration planning.
- Generator golden-string tests for coexistence output.
- Applier transaction tests using temporary generated roots and property
  preservation.
- Legacy resource loading/compatibility tests.

**Use standalone headless fixtures (or GUT tests that load fixture scripts) for:**

- Real Godot inheritance chains with `extends "res://..."` across 3–4 levels.
- Lifecycle execution order and `super` chains.
- Actual node `.tscn` property preservation and editor-independent runtime
  behavior.
- Tree add/remove/re-add signal connection behavior.
- Loading generated files with cache modes and actual resource paths.
- Prototype regression runners (Milestone 1 and Milestone 2 scripts).

Existing prototype runners stay standalone because they are already valid
`SceneTree` scripts and are our evidence fixtures. Do not rewrite them into
GUT-only tests. They can be invoked in CI as separate commands.

### 12.2 Required test matrix

| Requirement | Test type | Planned coverage |
|---|---|---|
| Visual-only workflow | GUT + fixture | Node with no script -> DIRECT generated script -> ready/process hooks. |
| Code-only workflow | Existing behavior | No BlockCode node; scripts unaffected. Add regression assertion. |
| Hybrid workflow | GUT + fixture | Handwritten script + visual blocks; user script and custom base preserved. |
| Custom base inheritance | Standalone fixture | Native -> custom base -> user script -> generated; methods/properties/exported vars work. |
| Lifecycle execution order | Standalone fixture | `_init`, `_enter_tree`, `_ready`, `_process`, `_physics_process` order with conditional `super`. |
| Multiple entry blocks | GUT | Multiple ready/process/signal blocks combine into one hook in AST order. |
| Signal connections | GUT + fixture | `_ready` connection, direct hook target, hook override with/without `super`, user `_on_*` ignored. |
| Signal handler argument validation | GUT | Missing signal and wrong arity rejected at generation; parser alone does not catch arity. |
| Tree removal and re-entry | Standalone fixture | One connection and one delivery after remove/re-add and `request_ready()`. |
| Generated script identity | GUT | Header/hash/source ID, marker detection, chain detection, no repeated wrapping. |
| Repeated generation | GUT + fixture | Same blocks produce deterministic source; no duplicate hooks/connections; hash stable. |
| Invalid generated code | GUT | Syntax/type/extends/cycle errors block save/apply; old file and script stay intact. |
| Previous working script preserved | GUT + applier fixture | Validation failure leaves script resource, properties, and generated file unchanged. |
| Member-name collisions | GUT | Variables, methods, signals, constants, properties, native members, hooks/helpers. |
| Migration from previous implementation | GUT + legacy scene | Version 0 loads with no writes; lazy migration preserves handwritten script; unsafe states refuse safely. |
| Missing/corrupted generated file | GUT | Regeneration, backup, non-generated collision, runtime failure leaves working script. |
| Prototype regressions | Standalone + CI | Milestone 1 and Milestone 2 runners unchanged and passing. |

### 12.3 Existing tests policy

- Do not change existing tests during this planning milestone.
- In implementation, `tests/test_code_generation.gd` expected strings change
  only where the new coexistence output intentionally replaces `_init` and
  `_on_*` output.
- Keep `tests/test_category_factory.gd`, `tests/test_block_canvas.gd`, and
  `tests/test_compatibility.gd` passing.
- Add CI steps for prototype runners and keep the GUT suite command unchanged.
- Tests must clean up temporary generated files and `.uid` files so the
  workspace stays clean.

---

## 13. Godot 4.4 and 4.6 compatibility considerations

### 13.1 Verified on Godot 4.4

- `GDScript.new()` + `set_source_code()` + `reload()` validation behavior and
  `can_instantiate()`.
- `GDScript.get_base_script()`, `get_instance_base_type()`,
  `get_script_method_list()`, `get_script_property_list()`,
  `get_script_signal_list()`, `get_script_constant_map()`.
- `ClassDB.class_has_signal()`, `class_get_signal()` (including `args`),
  `get_parent_class()`, `is_parent_class()`, `class_get_method_list()`,
  `class_get_property_list()`.
- `String.sha256_text()`.
- `ResourceLoader.load` cache behavior: `CACHE_MODE_REUSE` returned stale
  content after file overwrite in the probe; `CACHE_MODE_IGNORE` and
  `CACHE_MODE_REPLACE` returned new content.
- Node script inheritance, `super` parse requirements, and lifecycle
  delegation behavior from Milestone 1/2.
- `has_signal`, `is_connected`, `connect`, signal re-emission behavior.

### 13.2 Exported game compatibility gate

[Proposed mandatory acceptance test]

- Build a minimal export fixture with a handwritten base script, generated
  script, lifecycle hook, and signal hook.
- Export a Linux x86_64 build with Godot 4.4 export templates and run the
  exported binary headless. Assert that the generated script loads and hooks
  run.
- Test both DIRECT/VISUAL_ON_TOP scene attachment and USER_EXTENDS_GENERATED
  script-reference inclusion.
- Verify the generated directory is included when files are referenced by
  scenes/scripts, or document an export include filter for
  `res://generated/flowblocks/`.
- Repeat on Godot 4.6 Windows before release.
- Do not mark exported-game compatibility complete until this test is run.

### 13.3 Godot 4.6 considerations

[Unverified]

- Editor plugin APIs used by existing plugin (`EditorInterface`,
  `EditorFeatureProfile`, inspector plugins).
- `GDScript.reload()` parse behavior and any new parse-error APIs.
- Resource cache modes and editor filesystem refresh.
- Script metadata and `get_script_*` list shapes.
- File/script import timing after generated file writes.
- Windows path handling and line endings (generated source uses `\n` or
  platform-safe file writing; verify hashes ignore newline differences or
  normalize consistently).

Plan: keep the implementation on stable 4.4 APIs, run the new suite on 4.4
and 4.6, and do not claim 4.6 verification until Windows runs are complete.
Existing CI currently tests 4.3.0 and 4.4.0-dev7; add or update matrix
coverage for 4.4 stable and 4.6 only after maintaining existing support policy.

---

## 14. Risks and unresolved questions

### High-priority implementation risks

1. **Script attachment and property retention in the editor.** Switching a
   node's script to the generated script must preserve scene property values
   and undo/redo cleanly. [Unverified]
2. **Resource cache and editor refresh.** Must use a fresh cache mode or
   reload after write and confirm the attached script uses new source.
   [Verified stale-cache risk]
3. **Generated file paths and scene renames/saves.** Node/scene rename can
   orphan files; deterministic path plus safe cleanup is required.
4. **Collision UX on existing projects.** Native member collisions may affect
   existing projects; error versus warning policy needs real-project testing.
5. **Visual-on-top ordering.** Base code runs before generated hook logic;
   users needing after-logic need the user-extends-generated pattern.
6. **Migration ambiguity.** Old scenes with handwritten scripts and old block
   data must never be silently overwritten. Unsafe states must keep legacy
   behavior.
7. **Missing/corrupted file recovery.** Generated files are derived artifacts;
   inline snapshots are not trusted until validated.
8. **Editor error display.** No structured parser line numbers exist in 4.4;
   semantic errors must carry useful details.
9. **Exported builds.** Verify generated scripts export/load normally and
   runtime does not need source parsing. [Unverified]
10. **Example scenes.** Pong, spawner, and demo_ingame flows must remain
    functional, including `simple_setup()` and exported properties.

### Lower-priority / future questions

- Whether to add an explicit "Migrate all Block Code in scene" editor action.
- Whether generated files should be ignored by version control by default or
  committed. Ownership model allows either; document project policy.
- Whether a future controller/composition mode is needed for multi-base-class
  cases.
- Whether generated signal handlers should explicitly disconnect on exit for
  long-lived external signal sources.
- Whether to parse Godot stderr in a subprocess to provide parser line numbers
  in the editor. Not in scope for this milestone.
- Whether to allow automatic variable renaming for new projects. Not planned,
  because silent renaming breaks backward compatibility.

---

## 15. Phased implementation sequence

The proposed 3A–3F sequence is appropriate. Recommended adjustments:

- Add storage and migration metadata primitives in 3A.
- Add inheritance planning and legacy detection in 3B.
- Build generator/applier in 3C.
- Run 3D and 3E in parallel after 3C result/context types exist.
- Complete integration, migration verification, CI, and example checks in 3F.

| Phase | Scope | Inputs | Exit criteria |
|---|---|---|---|
| **3A** (implemented in working tree) | Generated script identity, header, path, atomic store, user-edit confirmation gate, rollback restore, metadata fields; version bump deferred | Existing serialization + new identity/store modules | Identity/storage/metadata tests pass; no production caller switched yet |
| **3B** | Inheritance planner, mode detection, BlockCode plan/warnings, legacy detection | 3A + existing `BlockCode` | All modes detect correctly; no files written on load; existing tests pass |
| **3C** | Generator hooks/wrappers, conditional `super`, signal connections in `_ready`, applier editor/runtime paths, hook docs | 3A, 3B | New generation output and runtime/editor apply tests pass; legacy fallback works |
| **3D** | In-memory parse validation, semantic checks, error representation, editor error display | 3B, 3C | Invalid code/signals/arity/super block save and preserve previous script |
| **3E** | Collision checker and generation block on collisions | 3B, 3C | Collision matrix tests pass; no silent shadowing |
| **3F** | GUT regression suite, prototype CI runners, migration verification, example checks, test updates, mandatory exported-game test | 3A–3E | All tests, prototypes, examples, migration cases, and exported-game test pass on 4.4; 4.6 status reported |

---

## 16. Acceptance criteria for every phase

### Phase 3A — Generated script identity and file ownership

- [ ] Generated header includes marker, format version, source ID, and body
      hash.
- [ ] Identity parser detects generated vs handwritten sources.
- [ ] Base-chain walk detects existing generated scripts and prevents repeated
      wrapping.
- [ ] Path generation is deterministic, collision-safe, and rejects unsaved
      scenes.
- [ ] Store refuses to overwrite files without the generated marker.
- [ ] User-edited generated files are backed up before replacement.
- [ ] Atomic write failure leaves the old file intact.
- [ ] Missing/corrupted file policy is tested.
- [x] `BlockScriptSerialization` loads old resources with empty metadata and
      version 0.
- [x] User-modified generated files require confirmation; backup occurs only
      after confirmation.
- [x] `restore_previous()` supports transactional rollback of generated files.
- [x] No production caller switches to the new store before 3B/3C.
- [x] `BlockCode`, `MainPanel`, and runtime script application remain unchanged.

### Phase 3B — Inheritance integration

- [ ] DIRECT, USER_EXTENDS_GENERATED, VISUAL_ON_TOP, and LEGACY modes detect
      correctly for all node script states.
- [ ] Visual-on-top uses the existing handwritten script path as `extends`.
- [ ] Custom base chain methods/properties remain available.
- [ ] Existing generated scripts are never wrapped again.
- [ ] Base method collection uses `get_script_method_list()`, not ClassDB
      virtual checks.
- [ ] `BlockCode._get_configuration_warnings()` reports unsaved/missing/
      ambiguous states.
- [ ] Legacy detection does not write files on load.
- [ ] Existing GUT tests and prototypes pass.

### Phase 3C — Lifecycle and signal handling

- [ ] Generated output has no `_init()` signal connection.
- [ ] `_ready()` wrapper emits base `super._ready()` when defined, then
      `_flowblocks_connect_signals()`, then `_flowblocks_on_ready()` when
      present.
- [ ] `_process` and `_physics_process` wrappers appear only when needed and
      call conditional `super`.
- [ ] Generated hooks call conditional `super._flowblocks_on_*`.
- [ ] Signal connections target `_flowblocks_on_<signal>` directly and use
      `has_signal` + `is_connected` guards.
- [ ] Multiple entries for one event combine into one hook.
- [ ] Tree re-entry does not duplicate connections or delivery.
- [ ] Editor save uses Generate -> Validate -> Save -> Apply.
- [ ] Runtime skips script replacement when attachment is already correct.
- [ ] Exported/script properties are preserved across apply.
- [ ] Legacy version-0 runtime fallback still works.
- [ ] Hook API and raw override limitation are documented.

### Phase 3D — Validation

- [ ] In-memory `GDScript.reload()` checks run before save/apply.
- [ ] Parse errors, missing extends, cycles, static type errors, and direct
      missing signal access are rejected.
- [ ] Semantic checks reject missing signals, wrong handler arity, invalid
      `super`, and invalid extends targets.
- [ ] Validation result includes categories and messages; parser limitations
      are documented and not overstated.
- [ ] Validation failure shows errors in editor and changes no file/script.
- [ ] Write or apply failure rolls back previous file/script.
- [ ] Validation failure leaves previous working script usable.

### Phase 3E — Collision protection

- [ ] Base and native variables/properties/methods/signals/constants are
      collected.
- [ ] Generated variables, methods, helpers, and hooks are collected.
- [ ] Intentional lifecycle wrapper and hook overrides are allowed with
      `super`.
- [ ] Other collisions produce clear errors and block write/apply.
- [ ] Public generated names are never silently renamed.
- [ ] `_flowblocks_` namespace collisions are blocked.
- [ ] User-extends-generated derived overrides are not misreported as base
      collisions.

### Phase 3F — Regression tests and migration verification

- [ ] All new GUT test files pass on Godot 4.4.
- [ ] All existing GUT tests pass after intentional expected-output updates.
- [ ] Milestone 1 and Milestone 2 prototype runners pass unchanged in CI.
- [ ] Visual-only, code-only, hybrid, custom-base, lifecycle, multiple-entry,
      signal, arity, tree re-entry, identity, repeat generation, invalid code,
      preservation, collision, and migration tests exist.
- [ ] Legacy scene load writes nothing and keeps old behavior.
- [ ] Lazy migration preserves handwritten scripts and custom bases.
- [ ] Unsafe/ambiguous migration states remain safe and report errors.
- [ ] Pong, spawner, and demo_ingame examples pass verification.
- [ ] Mandatory exported-game compatibility test passes on Godot 4.4 Linux and
      is reported for Godot 4.6 Windows.
- [ ] Godot 4.6 Windows checks are run or explicitly reported as unverified.
- [ ] No tests leave temporary generated files in the workspace.

---

## Appendix A — Repository files inspected for this plan

- `TECHNICAL_AUDIT_REPORT.md`
- `docs/MILESTONE_2_DECISIONS.md`
- `docs/MILESTONE_2_PROMPT.md`
- `prototype/coexistence/ARCHITECTURE_PROPOSAL.md`
- `prototype/coexistence/test_coexistence.gd`
- `prototype/coexistence/generated/player_blocks.gd`
- `prototype/coexistence/user/player.gd`
- `prototype/milestone2/test_milestone2.gd`
- `prototype/milestone2/test_signal_reentry.gd`
- `prototype/milestone2/fixtures/*.gd`
- `addons/block_code/block_code_node/block_code.gd`
- `addons/block_code/block_code_plugin.gd`
- `addons/block_code/code_generation/script_generator.gd`
- `addons/block_code/code_generation/block_ast.gd`
- `addons/block_code/code_generation/block_definition.gd`
- `addons/block_code/code_generation/blocks_catalog.gd`
- `addons/block_code/code_generation/variable_definition.gd`
- `addons/block_code/code_generation/util.gd`
- `addons/block_code/serialization/block_script_serialization.gd`
- `addons/block_code/serialization/block_serialization.gd`
- `addons/block_code/serialization/default_block_script.tres`
- `addons/block_code/ui/main_panel.gd`
- `addons/block_code/ui/main_panel.tscn`
- `addons/block_code/ui/block_canvas/block_canvas.gd`
- `addons/block_code/ui/block_editor_context.gd`
- `addons/block_code/ui/constants.gd`
- `addons/block_code/ui/title_bar/title_bar.gd`
- `addons/block_code/ui/script_window/script_window.gd`
- `addons/block_code/inspector_plugin/block_script_inspector.gd`
- `addons/block_code/blocks/lifecycle/*.tres`
- `addons/block_code/blocks/communication/area2d_on_*.tres`
- `addons/block_code/blocks/communication/rigidbody2d_on_*.tres`
- `addons/block_code/blocks/spawn/cpuparticles2d_finished.tres`
- `addons/block_code/blocks/communication/define_method.tres`
- `addons/block_code/simple_nodes/simple_character/simple_character.gd`
- `addons/block_code/simple_nodes/simple_scoring/simple_scoring.gd`
- `addons/block_code/simple_spawner/simple_spawner.gd`
- `addons/block_code/examples/demo_ingame/demo_ingame.gd`
- `addons/block_code/examples/pong_game/pong_game.tscn`
- `addons/block_code/examples/spawner/spawner.tscn`
- `tests/test_code_generation.gd`
- `tests/test_category_factory.gd`
- `tests/test_block_canvas.gd`
- `tests/test_compatibility.gd`
- `tests/data/simple_spawner_compat.tscn`
- `project.godot`
- `.github/workflows/checks.yaml`
- `.gutconfig.json`

## Appendix B — Godot behavior verified for this plan

Headless probes on Godot 4.4.stable.official.4c311cbee:

1. Signal metadata:
   - `ClassDB.class_get_signal("Area2D", "body_entered")` returns one argument
     named `body`, type `Node2D`.
   - `ClassDB.class_get_signal("CPUParticles2D", "finished")` returns empty
     `args`.
   - `GDScript.get_script_signal_list()` returns custom signal metadata with
     `args`.
2. Script metadata:
   - `get_script_method_list()` includes script-defined `_ready` when present.
   - `get_script_property_list()` includes script variables and exported
     variables.
   - `get_script_constant_map()` returns constants.
   - `ClassDB.class_has_method("Node2D", "_ready")` is false for the native
     virtual method.
3. Hashing: `String.sha256_text()` returns a hex SHA-256 string.
4. Resource cache:
   - `ResourceLoader.load(..., CACHE_MODE_REUSE)` returned the old script
     content after overwriting the file.
   - `CACHE_MODE_IGNORE` and `CACHE_MODE_REPLACE` returned the new content in
     the probe.
5. Milestone 2 verified lifecycle, inheritance, signal, validation, and
   collision-relevant behavior (see `docs/MILESTONE_2_DECISIONS.md`).

## Appendix C — Planning status confirmation

This document is a plan. During Phase 3A implementation, new files were added
under `addons/block_code/script_coexistence/`, metadata fields were added to
`addons/block_code/serialization/block_script_serialization.gd`, and new Phase
3A test files were added under `tests/`. No existing tests were modified,
`BlockCode` and runtime script application were not changed, `project.godot`
was not changed, and prototypes were not modified. No changes were committed
or pushed.
