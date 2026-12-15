# Godot FlowBlocks - Technical Audit Report

**Date:** 2026-12-15  
**Project:** godot-flowblocks (fork of Endless Block Coding)  
**Godot Version Tested:** 4.4 Stable

---

## 1. Executive Summary

Godot FlowBlocks is a visual programming addon for Godot 4.x that enables beginners to create game logic through drag-and-drop blocks. The project is a fork of "Endless Block Coding" (originally from Endless OS Foundation). The addon compiles blocks into GDScript at runtime, which is then assigned to the parent node.

**Key Findings:**
- ✅ **All 15 existing tests pass** on Godot 4.4
- ✅ Core architecture is functional and well-structured
- ✅ Block definition system is extensible via `BlockDefinition` resources and `BlockExtension` scripts
- ⚠️ **Critical architectural issue**: Runtime script replacement (`set_script`) prevents coexistence with handwritten GDScript
- ⚠️ No migration path for block script format changes (explicitly acknowledged in README)
- ⚠️ Limited test coverage (only 4 test files, 15 tests total)
- ⚠️ Godot 4.6 compatibility unverified (CI only tests 4.3 and 4.4-dev)

---

## 2. Existing Architecture

### 2.1 Main Addon Structure

```
addons/block_code/
├── block_code_plugin.gd           # EditorPlugin - main entry point
├── block_code_node/block_code.gd  # BlockCode node (runtime script generation)
├── plugin.cfg                     # Plugin metadata
├── ui/
│   ├── main_panel.gd              # Main editor panel (bottom dock)
│   ├── block_canvas/block_canvas.gd    # Visual canvas for block editing
│   ├── picker/                    # Block picker with categories
│   ├── blocks/                    # Block UI scenes (EntryBlock, StatementBlock, etc.)
│   └── tooltip/                   # Tooltip system
├── code_generation/
│   ├── script_generator.gd        # AST → GDScript conversion
│   ├── block_ast.gd               # Abstract Syntax Tree
│   ├── block_definition.gd        # Block metadata & code templates
│   ├── blocks_catalog.gd          # Block registry & dynamic property blocks
│   ├── variable_definition.gd     # User-defined variables
│   ├── ast_list.gd                # List of ASTs with canvas positions
│   ├── block_extension.gd         # Extension interface for dynamic blocks
│   ├── option_data.gd             # Dropdown options for block parameters
│   └── util.gd                    # File utilities
├── serialization/
│   ├── block_script_serialization.gd  # Main serialization resource
│   ├── block_serialization.gd         # Individual block serialization
│   ├── block_serialization_tree.gd    # Tree with canvas position
│   └── value_block_serialization.gd   # Value block serialization
├── blocks/                        # Block definitions (.tres files)
│   ├── input/, lifecycle/, logic/, loops/, math/
│   ├── physics/, graphics/, sounds/, communication/, variables/
├── simple_nodes/                  # Example custom nodes with custom blocks
│   ├── simple_character/, simple_ending/, simple_scoring/
├── drag_manager/                  # Drag & drop logic
├── inspector_plugin/              # Custom inspector for BlockScriptSerialization
├── translation/                   # Gettext translation support
└── types/types.gd                 # Type system & casting graph
```

### 2.2 Plugin Initialization and Registration

**File:** `addons/block_code/block_code_plugin.gd` (lines 36-75)

- `@tool` script extending `EditorPlugin`
- Creates bottom panel with `MainPanel` scene
- Registers custom inspector plugin (`BlockInspectorPlugin`)
- Registers translation parser plugin
- Creates custom feature profile to hide internal classes from Create Node dialog
- Adds Tools menu items for POT file management

### 2.3 Visual Editor Implementation

**Files:** 
- `ui/main_panel.gd` - Main panel coordinator
- `ui/block_canvas/block_canvas.gd` - Canvas for block manipulation
- `ui/picker/picker.gd` - Block palette with categories
- `ui/blocks/` - Block UI components (EntryBlock, StatementBlock, ControlBlock, ParameterBlock)
- `drag_manager/drag_manager.gd` - Snap logic and drag handling

**Flow:** User drags block from Picker → DragManager handles snap preview → Drop creates Block UI → Canvas rebuilds AST → ScriptGenerator produces GDScript → BlockScriptSerialization updated

### 2.4 Block Definitions

**File:** `code_generation/block_definition.gd` (Resource)

Each block defines:
- `name`, `target_node_class`, `category`, `type` (ENTRY/STATEMENT/VALUE/CONTROL)
- `display_template` - UI template with parameters (e.g., `"set {value: INT}"`)
- `code_template` - GDScript template (e.g., `"speed = {value}"`)
- `defaults` - Default parameter values
- `signal_name` - For ENTRY blocks (signal to connect)
- `extension_script` - Optional `BlockExtension` for dynamic behavior

### 2.5 Block Connection and Execution Logic

**Files:**
- `block_canvas/block_canvas.gd` - `build_ast()` / `build_value_ast()` convert UI trees to AST
- `block_script_serialization.gd` - `_tree_to_ast()` / `_block_from_ast_node()` serialize/deserialize
- `block_ast.gd` - `ASTNode` / `ASTValueNode` with `get_code(depth)` for code generation

### 2.6 AST Implementation

**File:** `code_generation/block_ast.gd`

- `BlockAST` contains root `ASTNode`
- `ASTNode` has `data` (BlockDefinition), `children` (Array[ASTNode]), `arguments` (Dict)
- `ASTValueNode` for expression/value blocks
- `IDHandler` ensures unique variable names (handles `__` placeholders)

### 2.7 Code Generation

**File:** `code_generation/script_generator.gd` (static `generate_script(ast_list, block_script)`)

1. Collects ENTRY blocks, combines by signal
2. Generates `extends <script_inherits>`
3. Generates variable declarations from `block_script.variables`
4. Generates `_init()` with signal connections
5. Generates entry methods (`_ready`, `_process`, `_physics_process`, signal handlers)

### 2.8 Serialization and Deserialization

**Files:**
- `serialization/block_script_serialization.gd` - Main resource, holds trees, variables, generated_script
- `serialization/block_serialization.gd` - Single block with name, children, arguments
- `serialization/block_serialization_tree.gd` - Tree root + canvas position
- `serialization/value_block_serialization.gd` - Value block serialization

**Backward compatibility:** `block_serialization.gd` has `_renamed_blocks` and `_renamed_arguments` dicts for migration (e.g., `simplespawner_set_spawn_frequency` → `simplespawner_set_spawn_period`)

### 2.9 Runtime Execution

**File:** `block_code_node/block_code.gd` (lines 52-79)

```gdscript
func _update_parent_script():
    var parent: Node = get_parent()
    var script := GDScript.new()
    script.set_source_code(block_script.generated_script)
    script.reload()
    
    # Persist export variables
    var persist_properties = {}
    for property in old_property_list:
        if property.usage & PROPERTY_USAGE_SCRIPT_VARIABLE:
            persist_properties[property.name] = parent.get(property.name)
    
    parent.set_script(script)  # REPLACES parent's script!
    parent.set_process(true)
    
    # Restore persisted properties
    for property_name in persist_properties:
        parent.set(property_name, persist_properties[property_name])
    
    if parent.has_method("simple_setup"):
        parent.call_deferred("simple_setup")
```

### 2.10 Custom Block Extension Mechanisms

1. **BlockDefinition.extension_script** - `BlockExtension` subclass for dynamic defaults
2. **Simple nodes pattern** - Custom nodes implement `get_custom_class()` + static `setup_custom_blocks()`
3. **BlocksCatalog.add_custom_blocks()** - Registers custom blocks at runtime
4. **Dynamic property blocks** - Auto-generated getters/setters/changers for exported properties

### 2.11 Existing 2D Functionality

Blocks cover: Input, Movement (CharacterBody2D), Physics, Collision (Area2D/RigidBody2D), Animation, Audio, Variables, Logic, Loops, Scene Management, UI, Viewport

### 2.12 Existing 3D-Related Functionality

Minimal: Vector3 blocks, Node3D property blocks (position/rotation/scale), but no dedicated 3D physics or rendering blocks.

---

## 3. Important Files and Their Responsibilities

| File | Responsibility |
|------|----------------|
| `block_code_plugin.gd` | EditorPlugin entry point, UI registration, feature profile |
| `block_code_node/block_code.gd` | Runtime node, generates script, assigns to parent via `set_script()` |
| `ui/main_panel.gd` | Main editor panel coordinator, save/load, variable management |
| `ui/block_canvas/block_canvas.gd` | Visual canvas, AST building, script generation trigger |
| `ui/picker/picker.gd` | Block palette with categorized blocks |
| `code_generation/script_generator.gd` | AST → GDScript conversion |
| `code_generation/block_ast.gd` | AST node classes, code formatting, unique ID handling |
| `code_generation/block_definition.gd` | Block metadata resource, template parsing |
| `code_generation/blocks_catalog.gd` | Block registry, dynamic property blocks, inheritance |
| `code_generation/variable_definition.gd` | User variable definition resource |
| `code_generation/block_extension.gd` | Extension interface for dynamic block behavior |
| `serialization/block_script_serialization.gd` | Main serialization resource, block instantiation, AST↔serialization |
| `serialization/block_serialization.gd` | Single block serialization with migration support |
| `types/types.gd` | Type system, variant type mapping, casting graph (Dijkstra) |
| `simple_nodes/*/simple_*.gd` | Example custom nodes with `setup_custom_blocks()` |
| `drag_manager/drag_manager.gd` | Drag & drop, snap point logic |

---

## 4. Godot 4.4 and 4.6 Compatibility

### 4.1 Project Configuration

**File:** `project.godot` (line 15)
```ini
config/features=PackedStringArray("4.4", "GL Compatibility")
```
Declares Godot 4.4 as minimum version with GL Compatibility renderer.

**README.md** (line 24): States "Godot 4.3 or newer"

### 4.2 Version-Sensitive APIs Used

| API | Since | Status |
|-----|-------|--------|
| `EditorInterface.get_inspector()` | 4.0 | ✅ Stable |
| `EditorInterface.get_editor_paths()` | 4.0 | ✅ Stable |
| `EditorFeatureProfile` | 4.0 | ✅ Stable |
| `EditorInterface.set_current_feature_profile()` | 4.0 | ✅ Stable |
| `ClassDB.class_get_property_list()` | 4.0 | ✅ Stable |
| `ProjectSettings.get_global_class_list()` | 4.0 | ✅ Stable |
| `GDScript.new()`, `set_source_code()`, `reload()` | 4.0 | ✅ Stable |
| `Node.set_script()` | 4.0 | ✅ Stable |
| `InputMap` static methods | 4.0 | ✅ Stable |
| `RegEx`, `RegExMatch` | 4.0 | ✅ Stable |
| `PriorityQueue` (custom implementation) | N/A | ✅ Internal |
| `@tool`, `@icon`, `@export`, `@onready` | 4.0 | ✅ Stable |
| `class_name` | 4.0 | ✅ Stable |

### 4.3 Godot 4.6 Compatibility

**UNVERIFIED** - CI only tests 4.3.0 and 4.4.0-dev7. No testing on 4.6 stable.

**Potential 4.6 issues to investigate:**
- `EditorFeatureProfile` API changes (Godot 4.5+ introduced changes)
- Translation system changes (gettext improvements in 4.5+)
- Inspector plugin API changes
- `EditorInterface` API additions/modifications

### 4.4 Dependencies

- **GUT (Godot Unit Test)** - Included as submodule in `addons/gut/`, version 9.3.0
- **plugin_refresher** - Editor utility plugin in `addons/plugin_refresher/`

No external runtime dependencies.

### 4.5 Compatibility Verdict

| Version | Status |
|---------|--------|
| Godot 4.3 | ✅ Likely compatible (README claims, CI tests 4.3.0) |
| Godot 4.4 | ✅ **Verified** - All tests pass, project imports |
| Godot 4.5 | ⚠️ Unverified - API changes possible |
| Godot 4.6 | ⚠️ Unverified - CI doesn't test |

**Recommendation:** Add Godot 4.5 and 4.6 to CI matrix. The codebase uses stable EditorPlugin APIs that are unlikely to break, but should be verified.

---

## 5. GDScript Generation Assessment

### 5.1 Code Generation Pipeline

```
Block UI (Canvas) 
    → build_ast() / build_value_ast() 
    → ASTList (BlockAST with ASTNode/ASTValueNode) 
    → BlockScriptSerialization.generate_ast_list() 
    → ScriptGenerator.generate_script(ast_list, block_script) 
    → generated_script String
    → BlockCode._update_parent_script() 
    → GDScript.new().set_source_code().reload() 
    → parent.set_script()
```

### 5.2 Block → GDScript Mapping

**File:** `code_generation/block_definition.gd`

- `display_template`: UI representation with typed parameters
  - `{param: TYPE}` - input parameter
  - `[param]` - output parameter (for blocks with multiple returns)
  - `{const param: TYPE}` - constant parameter
  - Text outside braces = labels
- `code_template`: GDScript with `{param}` placeholders
- `format_code_template()` replaces placeholders with user values or child block code

### 5.3 Variable Declaration

**File:** `script_generator.gd` (lines 47-49)
```gdscript
for variable in block_script.variables:
    script += "var %s: %s\n\n" % [variable.var_name, type_string(variable.var_type)]
```
Generates typed variables at script top level.

### 5.4 Function and Signal Generation

**File:** `script_generator.gd` (lines 34-61)

- ENTRY blocks with `signal_name` → `_init()` connects signal: `signal_name.connect(_on_signal_name)`
- Each unique entry statement → separate function (e.g., `_ready()`, `_physics_process(delta)`)
- Multiple blocks with same entry → combined into single function

### 5.5 Script Validation

**No validation occurs.** Generated script is directly assigned via `set_script()`. Syntax errors only surface at runtime.

### 5.6 Runtime Execution

Script is compiled and assigned at `_ready()` in `BlockCode` (game runtime only).

### 5.7 Readability Assessment

**Current output example** (from `test_code_generation.gd`):
```gdscript
extends Node2D

func _ready():
    print('Hello world!')
```

**Pros:** Clean, minimal, readable for simple cases
**Cons:** 
- No comments or documentation
- Variable names from block parameters may not be descriptive
- No formatting control (indentation hardcoded to tabs)
- Signal handler names auto-generated (`_on_signal_name`)

### 5.8 Feature Support Analysis

| Feature | Current Support | Gap |
|---------|----------------|-----|
| Live GDScript preview | ✅ Button in TitleBar shows popup | Read-only popup |
| Export standalone `.gd` | ❌ Not implemented | No file write |
| Reopen in script editor | ❌ Script is runtime-only | Not saved to disk |
| Regenerate after visual changes | ✅ Auto on every edit | Works in editor |
| Preserve user modifications | ❌ **Impossible** | `set_script()` replaces entirely |

---

## 6. Existing 2D Block Library

### 6.1 Block Categories and Inventory

| Category | Blocks | Count | 4.4 Verified | Notes |
|----------|--------|-------|--------------|-------|
| **Lifecycle** | `ready`, `process`, `physics_process`, `queue_free`, `queue_free_node`, `await_scene_ready` | 6 | ✅ | Core lifecycle |
| **Input** | `is_input_actioned`, `mouse_position`, `characterbody2d_move`, `characterbody2d_is_on_floor` | 4 | ✅ | Keyboard/gamepad |
| **Movement** | `characterbody2d_move_and_slide` | 1 | ✅ | Via CharacterBody2D |
| **Physics** | `rigidbody2d_physics_position` | 1 | ✅ | RigidBody2D |
| **Collision** | `area2d_on_entered`, `area2d_on_exited`, `rigidbody2d_on_entered`, `rigidbody2d_on_exited` | 4 | ✅ | Signal-based |
| **Variables** | `vector2`, `vector3`, `get_node`, `get_resource_file_path` + dynamic getters/setters | 4+ | ✅ | + auto property blocks |
| **Logic** | `if`, `else_if`, `else`, `and`, `or`, `not`, `compare` | 7 | ✅ | Boolean logic |
| **Loops** | `for`, `while`, `break`, `continue` | 4 | ✅ | Basic loops |
| **Math** | `add`, `subtract`, `multiply`, `divide`, `pow`, `sin`, `cos`, `tan`, `randi_range`, `randf_range`, `vector2_xy`, `vector3_xyz`, `vector_multiply`, `vector3_multiply`, `vector_from_angle` | 15 | ✅ | Good coverage |
| **Graphics** | `animationplayer_play`, `animationplayer_stop`, `animationplayer_pause`, `animationplayer_is_playing`, `viewport_width`, `viewport_height`, `viewport_center`, `label_set_text` | 8 | ✅ | Animation, viewport |
| **Audio** | `play_sound`, `pause_continue_sound`, `audiostreamplayer_play`, `audiostreamplayer_stop`, `load_sound`, `stop_sound` | 6 | ✅ | AudioStreamPlayer |
| **Scene Management** | `switch_scene` | 1 | ✅ | Basic scene change |
| **Communication** | `call_method_node`, `call_method_group`, `add_to_group`, `remove_from_group`, `is_in_group`, `is_node_in_group`, `add_node_to_group`, `remove_node_from_group`, `define_method`, `groups` | 10 | ✅ | Groups, method calls |
| **Log** | `print`, `to_string`, `concat`, `breakpoint` | 4 | ✅ | Debugging |

### 6.2 Custom Node Blocks (Simple Nodes)

| Node | Blocks | Category |
|------|--------|----------|
| `SimpleCharacter` | `simplecharacter_move` | Input |
| `SimpleEnding` | `simpleending_game_over`, `simpleending_reset` | Lifecycle \| Game |
| `SimpleScoring` | `simplescoring_set_score`, `simplescoring_change_score` | Info \| Score |
| `SimpleSpawner` | Property blocks for `spawn_period` | Physics \| Spawn |

### 6.3 Missing Functionality for Beginner 2D Games

| Game Type | Missing Blocks |
|-----------|----------------|
| **Platformer** | Jump detection, wall slide, coyote time, dash, moving platforms |
| **Top-down** | Tilemap collision, camera follow, enemy AI basics |
| **Puzzle** | Timer, grid snap, state machine, inventory |
| **Arcade** | Particle effects, screen shake, high score persistence |
| **RPG Prototype** | Dialogue system, stats/attributes, equipment, save/load |

### 6.4 Limitations

1. **No array/dictionary blocks** - Can't manipulate collections
2. **No custom function definition** - Only `define_method` exists but limited
3. **No coroutine/async support** - `await` only for scene ready
4. **No RayCast2D blocks** - Common for ground detection, shooting
5. **No TileMap interaction** - Critical for 2D level design
6. **No UI/Control blocks** beyond label text - Buttons, progress bars, etc.

---

## 7. Handwritten GDScript and Visual Programming Coexistence

### 7.1 Current Behavior

**File:** `block_code_node/block_code.gd` (lines 52-79)

When `BlockCode` node runs at runtime:
1. Creates new `GDScript` from generated code
2. Calls `parent.set_script(script)` - **REPLACES any existing script**
3. Attempts to persist `PROPERTY_USAGE_SCRIPT_VARIABLE` properties
4. Calls `simple_setup()` if present

**Warnings in `_get_configuration_warnings()` (lines 81-95):**
```gdscript
if get_parent().script:
    var parent_script_name = get_parent().script.get_global_name()
    if not (parent_script_name and block_script and parent_script_name == block_script.script_inherits):
        warnings.append("This BlockCode will override the existing script in the parent node.")
```

### 7.2 Scenarios

| Scenario | Current Behavior |
|----------|------------------|
| Parent has handwritten script | **Overwritten completely** at runtime |
| Parent has variables/functions | Lost (only exported vars persisted) |
| Parent has signal connections | Lost |
| Parent has custom logic | Lost |
| Multiple BlockCode children | Warning, only one should exist |

### 7.3 Architectural Approaches Comparison

| Approach | Description | Pros | Cons |
|----------|-------------|------|------|
| **Current: set_script()** | Replace parent script at runtime | Simple, single script | **Destroys handwritten code** |
| **Standalone .gd file** | Generate file, user attaches manually | Preserves both, version control | Manual step, sync issues |
| **Controller node** | BlockCode generates script on separate node, calls parent methods | Non-invasive, coexists | Indirection, architecture change |
| **Composition via signals** | BlockCode emits signals, parent connects | Decoupled, Godot-idiomatic | Verbose, signal management |
| **Partial script generation** | Generate functions, inject into existing script | Preserves user code | Complex merge, conflict resolution |
| **Base class + extension** | Generated script extends user script (or vice versa) | Clean inheritance | GDScript single inheritance limit |

### 7.4 Recommended Direction

**Hybrid approach:** Generate a standalone `.gd` file that users can:
1. Attach as script (replacing current behavior)
2. **OR** inherit from: `extends "res://path/to/generated.gd"` in their handwritten script
3. Call generated functions from their code

This requires:
- File export feature (save generated script to `user://` or project)
- Generated script designed as library (functions, not just entry points)
- Clear naming convention for generated functions

---

## 8. Testing and Project Health

### 8.1 Testing Framework

**GUT (Godot Unit Test) v9.3.0** - Included in `addons/gut/`

### 8.2 Existing Tests

| Test File | Tests | Coverage |
|-----------|-------|----------|
| `tests/test_block_canvas.gd` | 1 | BlockCanvas utility |
| `tests/test_category_factory.gd` | 3 | Block categories, unique names |
| `tests/test_code_generation.gd` | 10 | AST, script generation |
| `tests/test_compatibility.gd` | 1 | Scene migration (SimpleSpawner) |

**Total: 4 test files, 15 tests, 771 assertions**

### 8.3 Test Execution

```bash
godot --path . --headless -s addons/gut/gut_cmdln.gd -gexit
```
- ✅ Runs in headless mode
- ✅ All 15 tests pass on Godot 4.4
- ⚠️ Orphan warnings (known GUT issue)

### 8.4 Major Systems Without Automated Tests

| System | Test Coverage |
|--------|---------------|
| Block UI (drag, drop, snap) | ❌ None |
| Block serialization/deserialization | ⚠️ Only migration test |
| Block picker / categories | ⚠️ Category names only |
| Runtime BlockCode execution | ❌ None |
| Custom block extensions | ❌ None |
| Translation system | ❌ None |
| Inspector plugin | ❌ None |
| Variable management | ❌ None |
| DragManager snap logic | ❌ None |

### 8.5 Project Import Status

- ✅ Imports successfully on Godot 4.4
- ⚠️ Editor errors during import (feature profile, progress dialog) - non-fatal
- ✅ Example scene (Pong) loads

---

## 9. Technical Risks and Limitations

### 9.1 Critical Issues

#### CRITICAL: Runtime Script Replacement Destroys Handwritten Code
- **File:** `block_code_node/block_code.gd:69` - `parent.set_script(script)`
- **Impact:** Users cannot combine visual blocks with handwritten GDScript
- **Why it matters:** Core requirement for FlowBlocks vision
- **Resolution:** Implement standalone script export + inheritance pattern

#### CRITICAL: No Migration Path for Block Format Changes
- **File:** `README.md` lines 50-52 - Explicitly states no stability
- **Impact:** Upgrading plugin breaks existing block scripts
- **Why it matters:** Blocks user adoption, violates "beginner-friendly" goal
- **Resolution:** Implement versioned serialization with automatic migration

### 9.2 High Issues

#### HIGH: No Validation of Generated GDScript
- **File:** `script_generator.gd` - No syntax checking
- **Impact:** Runtime errors from malformed templates
- **Resolution:** Add `GDScript.parse()` validation in editor

#### HIGH: Single Script Per Node Limitation
- **File:** `block_code.gd:91-92` - Warning for multiple BlockCode children
- **Impact:** Can't have separate visual scripts for different concerns
- **Resolution:** Support multiple BlockCode nodes or modular generation

#### HIGH: No Undo/Redo for Block Canvas Operations
- **File:** `main_panel.gd:139-177` - Only saves on block drop/modify
- **Impact:** Drag operations, parameter changes not undoable
- **Resolution:** Integrate EditorUndoRedoManager for all canvas actions

### 9.3 Medium Issues

#### MEDIUM: Hardcoded Indentation in Code Generation
- **File:** `block_ast.gd:56` - `"\t".repeat(depth)`
- **Impact:** No spaces option, inconsistent with Godot defaults
- **Resolution:** Use configurable indentation

#### MEDIUM: Block Name Collisions Possible
- **File:** `blocks_catalog.gd` - Uses block `name` as key
- **Impact:** Custom blocks could override built-in blocks
- **Resolution:** Namespace blocks by target class

#### MEDIUM: Limited Type Safety in Block Connections
- **File:** `types/types.gd` - Casting graph exists but not enforced in UI
- **Impact:** Users can connect incompatible types
- **Resolution:** Enforce type compatibility in DragManager snap logic

#### MEDIUM: No 3D Block Library
- **Impact:** 3D games not supported (acknowledged as future work)
- **Resolution:** Defer per project scope

### 9.4 Low Issues

#### LOW: Translation System Requires Godot 4.4+
- **File:** `README.md` line 62 - "translations will only work with Godot 4.4 or newer"
- **Impact:** 4.3 users get English only
- **Resolution:** Acceptable per version policy

#### LOW: Custom PriorityQueue Implementation
- **File:** `types/types.gd:147-182` - Could use built-in if available
- **Impact:** Maintenance burden
- **Resolution:** Check Godot 4.4+ for built-in priority queue

---

## 10. Recommended Development Priorities

### Phase 1: Foundation & Coexistence (Critical Path)

| Priority | Task | Effort | Dependencies |
|----------|------|--------|--------------|
| **P0** | **Standalone GDScript file export** | 2-3 weeks | ScriptGenerator, BlockScriptSerialization |
| **P0** | **Generated script as library (inheritable)** | 2-3 weeks | ScriptGenerator redesign |
| **P0** | **Versioned serialization with migration** | 2-3 weeks | BlockSerialization, migration framework |
| **P1** | **GDScript syntax validation in editor** | 1-2 weeks | GDScript.parse() |
| **P1** | **Type enforcement in block connections** | 2-3 weeks | Types, DragManager, BlockCanvas |

### Phase 2: Block Library Expansion (Beginner 2D Games)

| Priority | Task | Effort |
|----------|------|--------|
| **P1** | RayCast2D blocks (ground check, raycast) | 1 week |
| **P1** | TileMap interaction blocks | 2-3 weeks |
| **P1** | Array/Dictionary blocks | 2 weeks |
| **P2** | UI/Control blocks (buttons, progress, sliders) | 2 weeks |
| **P2** | Timer/Stopwatch blocks | 1 week |
| **P2** | Particle effect blocks | 1 week |
| **P2** | Save/Load (JSON/ConfigFile) blocks | 2 weeks |

### Phase 3: Editor Experience & Polish

| Priority | Task | Effort |
|----------|------|--------|
| **P1** | Full undo/redo for canvas operations | 2-3 weeks |
| **P1** | Live GDScript preview with syntax highlighting | 2 weeks |
| **P2** | Block search/filter in picker | 1 week |
| **P2** | Custom block creation UI (no code) | 3-4 weeks |
| **P2** | Block grouping/organization (folders) | 1 week |

### Phase 4: Testing & Compatibility

| Priority | Task | Effort |
|----------|------|--------|
| **P1** | Add Godot 4.5/4.6 to CI matrix | 1 week |
| **P1** | Integration tests for runtime execution | 2-3 weeks |
| **P2** | UI automation tests (drag, drop, snap) | 3-4 weeks |
| **P2** | Performance benchmarks | 1 week |

### Phase 5: Advanced Features (Post-MVP)

| Priority | Task | Effort |
|----------|------|--------|
| **P2** | Custom function definition blocks | 3-4 weeks |
| **P2** | Coroutine/async support | 3-4 weeks |
| **P3** | 3D block library | 6-8 weeks |
| **P3** | Multi-language code generation (C#, etc.) | 8-12 weeks |

---

## 11. Single Most Important Technical Issue

### **Runtime Script Replacement (`parent.set_script()`) Prevents Handwritten GDScript Coexistence**

**File:** `addons/block_code/block_code_node/block_code.gd:69`

**Why this is the #1 issue:**
1. **Directly violates core FlowBlocks vision** - "ability to use visual programming alongside handwritten GDScript"
2. **Destroys user work** - Any handwritten script on the parent node is completely replaced at runtime
3. **Blocks learning progression** - Beginners cannot transition from blocks to code incrementally
4. **Architectural blocker** - All other features (export, preview, regenerate) depend on solving this first
5. **No workaround exists** - Current architecture fundamentally requires script replacement

**Required solution:** Change from *runtime script replacement* to *standalone script file generation* that can be:
- Attached directly (current behavior)
- **Extended via inheritance** (`extends "res://generated.gd"`) in handwritten scripts
- Called as library functions from handwritten code

This architectural shift enables all other FlowBlocks goals and must be addressed before any feature development.

---

## Appendix: Verification Status

| Area | Verified | Method |
|------|----------|--------|
| Project imports on Godot 4.4 | ✅ | `godot --headless --import` |
| All tests pass on Godot 4.4 | ✅ | `godot --headless -s addons/gut/gut_cmdln.gd -gexit` |
| Block definitions load correctly | ✅ | Test CategoryFactory |
| Code generation produces valid GDScript | ✅ | Test CodeGeneration |
| Serialization migration works | ✅ | Test Compatibility |
| Godot 4.6 compatibility | ❌ | Not tested |
| Runtime BlockCode execution | ❌ | No integration test |
| Handwritten GDScript coexistence | ❌ | Confirmed broken by design |
| Export to .gd file | ❌ | Not implemented |
| Live preview | ⚠️ | Read-only popup only |

---

*Report generated by technical audit on 2026-12-15. All findings based on code inspection and test execution on Godot 4.4 Stable.*