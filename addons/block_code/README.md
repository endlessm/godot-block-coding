<p align="center">
  <img src="icon.svg" alt="FlowBlocks logo" width="128">
</p>

<h1 align="center">FlowBlocks</h1>

<p align="center">
  <strong>Visual programming for Godot.</strong><br>
  Build game logic with connected blocks, keep using GDScript, and combine both
  workflows as coexistence development lands.
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Godot-4.4%20baseline-blue" alt="Godot 4.4 baseline">
  <img src="https://img.shields.io/badge/Status-active%20development-orange" alt="Active development">
  <img src="https://img.shields.io/badge/License-MIT-green" alt="MIT License">
</p>

## What is FlowBlocks?

FlowBlocks is a visual programming addon for Godot. It adds a block editor to
the Godot editor and converts block scripts into GDScript. You can build logic
with connected blocks, inspect the generated GDScript, and still use ordinary
GDScript and the rest of Godot normally.

FlowBlocks is designed to make game logic more approachable. It is **not** a
replacement for GDScript. Blocks cover common 2D game tasks, and handwritten
GDScript remains the right choice for advanced logic and larger systems.

FlowBlocks is an independently maintained fork of the original Godot Block
Coding Plugin. See [Project origin and attribution](#project-origin-and-attribution)
and [License](#license).

## Three workflows

| Workflow | Status | What it means |
|---|---|---|
| **Visual-only** | Implemented | Build behavior with blocks. FlowBlocks generates GDScript and applies it to the target node at runtime. |
| **Code-only** | Implemented | Write ordinary handwritten GDScript and ignore the block editor. Nodes without a `BlockCode` script are not changed. |
| **Hybrid** | In development | Combine visual blocks with handwritten GDScript on the same node. Safe coexistence, generated files, and transactional save/apply are planned in Milestone 3. |

### Visual-only

Add a block script to a node, drag blocks from the picker, and run the scene.
Block scripts are saved in the scene. FlowBlocks generates GDScript and applies
it to the parent node when the scene runs. This workflow is demonstrated by
the included Pong and spawner examples.

### Code-only

FlowBlocks does not require you to use blocks. You can continue writing normal
GDScript by hand. The plugin only acts on nodes that have a `BlockCode` script
attached.

### Hybrid (in development)

The long-term goal is to let handwritten GDScript and visual blocks work
together safely: generated files under `res://generated/flowblocks/`, visual
logic on top of handwritten scripts, confirmation before replacing manually
edited generated files, and rollback on failure.

**Current limitation:** hybrid coexistence is not complete yet. Today, adding
a block script to a parent node that already has a script replaces that script
on the parent at runtime. Do not depend on handwritten and visual logic sharing
one node until Milestone 3 is finished. See
[`docs/MILESTONE_3_IMPLEMENTATION_PLAN.md`](https://github.com/llPsychoFish/godot-flowblocks/blob/dev/docs/MILESTONE_3_IMPLEMENTATION_PLAN.md).

## Features

All features below are present in the current code unless marked otherwise.

### Visual block editor

- **FlowBlocks** bottom panel in the Godot editor.
- Categorized block picker with drag-and-drop snapping and canvas pan/zoom.
- Multiple block scripts in one scene, switched by selecting nodes.
- In-editor preview window for the generated GDScript.
- Included examples: Pong, a scene spawner, and an in-game demo.

### Conditions, loops, and logic

- `if`, `else if`, and `else` blocks.
- `for` and `while` loops, plus `break` and `continue`.
- Boolean logic (`and`, `or`, `not`) and comparison blocks.
- `await` scene ready support.

### Variables, values, and math

- Scene variables with typed getter and setter blocks.
- `Vector2` and `Vector3` values and vector math.
- Arithmetic, trigonometry, `pow`, and random range blocks.
- Dynamic Inspector property getter, setter, and changer blocks for supported
  node types.

### 2D movement, physics, and input

- `CharacterBody2D` movement, `move_and_slide()`, and floor checks.
- `RigidBody2D` physics position blocks.
- Input action checks and mouse position.
- **SimpleCharacter** node with top-down, platformer, and spaceship movement
  using keyboard and gamepad input.

### Nodes, groups, methods, and signals

- Ready, process, and physics process lifecycle entries.
- Define and call methods on nodes and groups.
- Add, remove, and check node groups.
- Signal entry blocks for `Area2D` and `RigidBody2D` collision events.
- Node removal and queue-free blocks.

### Graphics, UI, audio, and spawning

- `AnimationPlayer` play, stop, pause, and playing-state blocks.
- Viewport width, height, and center value blocks.
- `Label` text block.
- `AudioStreamPlayer` load, play, stop, pause/continue, volume, and pitch blocks.
- **SimpleScoring** and **SimpleEnding** helper nodes.
- **SimpleSpawner** node for spawning scenes with period, limit, and limit
  behavior controls.
- `CPUParticles2D` finished signal block.

### GDScript generation and extensibility

- Block scripts generate GDScript and are saved inside the scene.
- Generated code can be viewed in the editor before running the scene.
- Blocks are defined as editable `BlockDefinition` resources under
  `addons/block_code/blocks/`.
- Custom nodes can register their own blocks programmatically with
  `get_custom_class()` and `setup_custom_blocks()`. See
  [`docs/TECH_OVERVIEW.md`](https://github.com/llPsychoFish/godot-flowblocks/blob/dev/docs/TECH_OVERVIEW.md).
- Block extension scripts can provide context-sensitive defaults.
- Localization uses Godot gettext PO files in `addons/block_code/locale/`.
  Editor translations require Godot 4.4 or newer.

### Current limitations

- Hybrid visual plus handwritten coexistence is not implemented yet.
- Generated scripts are currently applied in memory at runtime. External
  generated `.gd` files are planned in Milestone 3.
- The block language and scene data format are experimental. Back up projects
  before upgrading the plugin.
- Some custom-node blocks are defined in GDScript rather than `.tres` resources.

## Installation

FlowBlocks requires **Godot 4.4 Stable** as its baseline. See
[Compatibility](#compatibility).

### Try the demo project

1. Clone this repository:

   ```shell
   git clone https://github.com/llPsychoFish/godot-flowblocks.git
   cd godot-flowblocks
   ```

2. Open `project.godot` in Godot 4.4 Stable.
3. If the editor reports missing scripts or resources on first open, reload
   the project once. This is a known Godot import behavior.
4. Run the project. The included Pong scene opens as the main scene. Other
   examples are under `addons/block_code/examples/`.

### Install in your own Godot project

1. Copy the `addons/block_code/` folder from this repository into your
   project's `res://addons/` folder. Keep the folder name `block_code` for
   compatibility.
2. Open **Project → Project Settings → Plugins**.
3. Enable **FlowBlocks**.

The plugin itself has no extra runtime dependencies. The `addons/gut/` and
`addons/plugin_refresher/` folders are development tools for this repository
and are not required in your project.

FlowBlocks is not currently distributed through the Godot Asset Library.
Install it from this repository.

## Quick start

1. Open a scene and select the node you want to give behavior to.
2. Open the **FlowBlocks** panel in the bottom editor dock.
3. Click **Add Block Code**. This adds a `BlockCode` child node to the selected
   node. The node name stays `BlockCode` for compatibility with existing
   scenes and scripts.
4. Drag blocks from the picker onto the canvas and snap them together.
5. Select another node to edit its block script, or use the generated script
   preview to inspect the result.
6. Save the scene and run it. The `BlockCode` node applies the generated
   script to its parent when the scene starts.

For detailed usage instructions, see
[`docs/USAGE.md`](https://github.com/llPsychoFish/godot-flowblocks/blob/dev/docs/USAGE.md).

> **Warning:** do not attach a `BlockCode` script to a node with an existing
> handwritten script yet. FlowBlocks currently replaces the parent script at
> runtime. Hybrid coexistence is in development.

## Compatibility

| Environment | Status |
|---|---|
| **Godot 4.4 Stable on Linux** | Primary development baseline. Tested with the repository GUT suite and script coexistence prototypes. |
| **Godot 4.6 Stable on Windows** | Secondary target. Not yet verified. |
| Other Godot 4.x versions | Not verified. The project configuration targets Godot 4.4. |

The editor translation support requires Godot 4.4 or newer. Issues on other
versions are welcome, but support is not claimed until they are tested.

## Development status and roadmap

FlowBlocks is in active early development. The format and APIs may change.

- **Done:** technical audit, architecture decisions, and script coexistence
  prototypes. See
  [`docs/MILESTONE_2_DECISIONS.md`](https://github.com/llPsychoFish/godot-flowblocks/blob/dev/docs/MILESTONE_2_DECISIONS.md)
  and
  [`TECHNICAL_AUDIT_REPORT.md`](https://github.com/llPsychoFish/godot-flowblocks/blob/dev/TECHNICAL_AUDIT_REPORT.md).
- **In progress:** Milestone 3, script coexistence. Phase 3A covers generated
  script identity and file ownership. Later phases cover inheritance
  integration, lifecycle and signal handling, validation, transactional
  save/apply, and exported-game checks.
- **Planned:** safe hybrid workflows, external generated script files, and
  release verification on Godot 4.6 Windows.

The full technical plan is in
[`docs/MILESTONE_3_IMPLEMENTATION_PLAN.md`](https://github.com/llPsychoFish/godot-flowblocks/blob/dev/docs/MILESTONE_3_IMPLEMENTATION_PLAN.md).
Design background is in
[`docs/PEDAGOGY.md`](https://github.com/llPsychoFish/godot-flowblocks/blob/dev/docs/PEDAGOGY.md)
and
[`docs/TECH_OVERVIEW.md`](https://github.com/llPsychoFish/godot-flowblocks/blob/dev/docs/TECH_OVERVIEW.md).

## Project origin and attribution

FlowBlocks is an independent fork and continued development of the **Godot
Block Coding Plugin**, originally created by
[Endless OS Foundation](https://endlessos.org). The original project is at
[github.com/endlessm/godot-block-coding](https://github.com/endlessm/godot-block-coding).

Upstream copyright and license notices remain in place. FlowBlocks is not
affiliated with, sponsored by, or endorsed by Endless OS Foundation. FlowBlocks
is also not an official Godot addon and is not affiliated with the Godot Engine
project.

## Contributing and feedback

This project is small and evolving. Focused bug reports, documentation fixes,
and improvements are welcome.

- Report bugs and suggest features in the
  [FlowBlocks issue tracker](https://github.com/llPsychoFish/godot-flowblocks/issues).
- Include your Godot version, operating system, steps to reproduce, and any
  relevant logs.
- Follow the
  [`CODE_OF_CONDUCT.md`](https://github.com/llPsychoFish/godot-flowblocks/blob/dev/CODE_OF_CONDUCT.md).
- For larger changes, open an issue first so the approach can be discussed.

Please use the FlowBlocks issue tracker for this fork. Do not send fork issues
to the upstream project's tracker or discussion board.

## License

FlowBlocks is released under the **MIT License**. The original copyright notice
for the Godot Block Coding Plugin is preserved:

> Copyright (c) 2024 Endless OS Foundation

See [`LICENSE`](https://github.com/llPsychoFish/godot-flowblocks/blob/dev/LICENSE)
for the full text. The addon copy at
[`addons/block_code/LICENSE`](https://github.com/llPsychoFish/godot-flowblocks/blob/dev/addons/block_code/LICENSE)
is unchanged. Bundled development addons such as GUT and Plugin Refresher keep
their own licenses.

## Development

Development setup, pre-commit checks, GUT test commands, localization
workflow, and development installation steps are documented in
[`docs/DEVELOPMENT.md`](https://github.com/llPsychoFish/godot-flowblocks/blob/dev/docs/DEVELOPMENT.md).

Quick test command:

```shell
godot --path . --headless -s addons/gut/gut_cmdln.gd -gexit
```
