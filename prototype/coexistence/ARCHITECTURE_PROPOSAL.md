# Milestone 1 — Script Coexistence Architecture: Investigation Report

**Date:** 2026-12-15
**Status:** Prototype verified on Godot 4.4 Stable (headless). No production
addon code modified. Prototype in `prototype/coexistence/`, runnable with:
`godot --path . --headless -s prototype/coexistence/test_coexistence.gd`

## 1. Problem restated

Today `BlockCode._update_parent_script()`
(`addons/block_code/block_code_node/block_code.gd:69`) does
`parent.set_script(generated)` at runtime. Any handwritten script on the
parent is replaced and its functions/signals lost (only exported script
variables are salvaged). That makes the three target workflows impossible
to support cleanly:

- **A. Visual-only** — works today, but only via runtime replacement.
- **B. Code-only** — unaffected.
- **C. Hybrid** — impossible today.

## 2. Approaches compared

| Approach | Mechanism | Verdict |
|---|---|---|
| **A. Generated script inheritance (recommended)** | FlowBlocks writes `generated/<node>_blocks.gd`; the user's script `extends` it. | Works (prototyped). Aligns with Godot inheritance; generated file is the *only* file FlowBlocks overwrites, so handwritten code is structurally safe. |
| B. Separate controller node | `BlockCode` runs generated logic on a child node; communicates via parent methods/signals. | Viable fallback, but every block template currently assumes `self` **is** the target node (e.g. `velocity = …`, `move_and_slide()`, signal handlers on the node itself). Retargeting all templates to a controller is a much larger refactor. |
| C. Generated code as library only | Generated file exposes functions; user calls them manually. | Flexible, but weakest for beginners: the user must wire up every lifecycle entry point by hand. Can be layered onto A as the public API. |

## 3. The lifecycle problem and the delegation solution

Plain inheritance of the current generator output fails: generated
`func _ready(): <visual logic>` is overridden the moment the user writes
their own `_ready()` (same for `_process`, `_physics_process`, signal
handlers). Preserving both then depends on the user remembering
`super._ready()` — exactly the kind of invisible footgun this project
exists to remove.

**Solution prototyped:** lifecycle methods become one-line delegates to
named hooks; the visual logic lives in the hooks. Users override hooks
(and call `super._flowblocks_*()` to augment, not replace).

```gdscript
# generated/player_blocks.gd  (FlowBlocks-owned, regenerated)
extends CharacterBody2D

func _ready():
	_flowblocks_on_ready()

func _physics_process(delta):
	_flowblocks_on_physics_process(delta)

func _flowblocks_on_ready():
	print("FlowBlocks: Player ready!")   # <- visual logic

# user/player.gd  (user-owned, never overwritten)
extends "res://generated/player_blocks.gd"

func _flowblocks_on_ready():
	super._flowblocks_on_ready()          # visual logic still runs
	print("Custom: Player fully initialized!")
```

Verified behaviour (from `test_coexistence.gd`, all PASS):

- User script's base script **is** the generated script.
- `user._ready()` runs generated logic *and* the user's override.
- User code can call generated API (`heal()`, `get_health()`, overriding
  `take_damage()` while calling `super.take_damage()`).
- Generated-only usage (A) still works: attach the generated script
  directly, no handwritten file needed.

Hook naming: `_flowblocks_on_<event>` — predictable, greppable, and
unlikely to collide with user code. Signal handlers follow the same
pattern (`_on_body_entered` → delegates to `_flowblocks_on_body_entered`).

## 4. Findings from prototyping (apply to any approach)

1. **Class-mismatched signals fail at parse time.** The first prototype
   draft connected `body_entered` inside a `CharacterBody2D` script and
   Godot rejected the whole file. The current generator emits signal
   connections without validation — Milestone 2 must validate generated
   GDScript in the editor (`GDScript.reload()` error check) and the
   generator must only emit handlers for signals the target class has.
2. **Overriding `_init()` has the same trap.** Today the generator puts
   signal connections in `_init()`. If a user overrides `_init()` without
   `super()`, connections vanish. Recommend moving connections into the
   generated `_ready()` delegate flow (or a generated
   `_flowblocks_init()` called from `_ready`) during implementation.
3. **GDScript has single inheritance.** If a node's script already extends
   a custom base class, it cannot also extend the generated script.
   Mitigations to evaluate in implementation: (a) generate the script
   *extending the user's base* and have the user attach the generated
   script (visual-on-top mode), or (b) accept A as the documented hybrid
   path and direct advanced users to B/C. This is the main open design
   question; it does not block starting with A.
4. **Regeneration safety** is structural under A: FlowBlocks only writes
   the generated file. Recommended extra guard: store a hash of the last
   generated content, and if the user edited the generated file, warn /
   back up to `.bak` before overwriting.
5. **Editor integration needed** (implementation phase): write the file to
   `res://generated/` (path/name conventions TBD), offer "create user
   script extending this" flow, keep runtime `set_script()` only as a
   transitional fallback.

## 5. Recommendation

Adopt **A (generated script inheritance with lifecycle delegation hooks)
as the primary architecture**, C's public-function API layered on top,
B kept as a documented alternative for multi-base-class cases.

### Proposed follow-on phases (unchanged from audit roadmap)

1. **Script coexistence architecture** ← this investigation.
2. Standalone GDScript generation to files + editor validation.
3. Serialization versioning/migration.
4. Core testing + Godot 4.4/4.6 compatibility verification.
5. Beginner 2D block library expansion (only once 1–4 are dependable).
6. Editor experience (undo/redo, usability).
7. Advanced features / 3D.

### Explicitly not decided yet

- Generated-file location/naming convention and regeneration conflict UX.
- Visual-on-top mode (generated extends user base) vs. user-extends-generated
  as the single hybrid path.
- Whether runtime `set_script()` remains as a fallback after files exist.
