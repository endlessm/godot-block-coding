# Development Guide

This guide covers local development for FlowBlocks: checks, tests, localization,
and installing a development copy of the plugin.

FlowBlocks is an independent fork of the Godot Block Coding Plugin. Preserve
the upstream MIT license and copyright notices when working on the repository.

## Requirements

- **Godot 4.4 Stable** on Linux is the primary development baseline.
- Godot 4.6 Stable on Windows is a secondary target. It is not verified yet.
- `git` and `python3` for repository scripts and translation tooling.

## Repository checks

The repository uses [pre-commit](https://pre-commit.com/) for formatting and
file checks. Install it and add the Git hook:

```shell
pip install pre-commit
pre-commit install
```

The configured hooks check trailing whitespace, end-of-file newlines, YAML
syntax, large files, and GDScript formatting with `gdformat`.

## Testing

FlowBlocks uses the bundled [Godot Unit Test](https://gut.readthedocs.io/)
(GUT) addon.

### Run from the editor

Open the project in Godot 4.4, select the **GUT** tab in the bottom panel, and
choose **Run All**.

### Run from the command line

```shell
godot --path . --headless -s addons/gut/gut_cmdln.gd -gexit
```

Options used above:

- `--path .` uses the project in the current directory.
- `--headless` runs without a display or sound.
- `-s` runs the GUT command-line script. Use the short form because of a GUT
  limitation with the long `--script` option.
- `-gexit` makes GUT exit after the run.

Run selected test scripts with `-gtest=path/to/test_a.gd,path/to/test_b.gd`,
or a single test with `-gunit_test_name=test_name`.

### Script coexistence prototypes

The architecture prototypes have standalone runners:

```shell
godot --path . --headless -s prototype/coexistence/test_coexistence.gd
godot --path . --headless -s prototype/milestone2/test_milestone2.gd
godot --path . --headless -s prototype/milestone2/test_signal_reentry.gd
```

## Using a development copy in another project

1. Back up your project. Early versions do not guarantee block script or scene
   data compatibility between updates.
2. If an older copy of FlowBlocks or BlockCode is installed in your project,
   disable it under **Project → Project Settings → Plugins**, then remove
   `res://addons/block_code/` from the project.
3. Download the current development branch archive from
   `https://github.com/llPsychoFish/godot-flowblocks/archive/refs/heads/dev.zip`
   or clone the repository.
4. Copy `addons/block_code/` from the download into your project's
   `res://addons/block_code/` folder.
5. Open **Project → Project Settings → Plugins** and enable **FlowBlocks**.

The plugin folder name `block_code` and the scene node name `BlockCode` remain
unchanged for compatibility with existing scenes and scripts.

## Localization

FlowBlocks uses Godot's [gettext][godot-gettext] support. The gettext PO files
are in `addons/block_code/locale/`. Translations in the Godot editor require
Godot 4.4 or newer.

The original upstream project managed translations on Transifex. FlowBlocks
keeps the existing locale files and workflow scripts. See the Godot
documentation for working with PO files.

[godot-gettext]: https://docs.godotengine.org/en/stable/tutorials/i18n/localization_using_gettext.html

### Keeping POT and PO files up to date

- When files are added or removed, update the list of translatable files. Use
  the **Add** dialog in the **POT Generation** editor tab, the
  **Project → Tools → Update BlockCode translated files** menu item, or:

  ```shell
  scripts/update-pot-files.sh
  ```

- When translatable strings change, regenerate the POT file. Use the
  **Generate POT** dialog in the **POT Generation** tab, the
  **Project → Tools → Regenerate BlockCode POT file** menu item, or:

  ```shell
  scripts/regenerate-pot.sh
  ```

- Merge the updated POT file into the PO files with the gettext `msgmerge`
  tool:

  ```shell
  scripts/merge-messages.sh
  ```

See the Godot documentation for [automatic POT generation][pot-generation].

[pot-generation]: https://docs.godotengine.org/en/stable/tutorials/i18n/localization_using_gettext.html#automatic-generation-using-the-editor

### Translation strings in code and scenes

Strings in scene files and block definition resources are usually extracted
and translated automatically. For strings in scripts:

- Objects or nodes that are not descendants of the BlockCode panel need their
  translation domain set with `set_block_translation_domain`. Set it in
  `_init()` so it is ready before descendants use localized strings.
- Use [`tr`][object-tr] and [`tr_n`][object-tr-n], or [`atr`][node-atr] and
  [`atr_n`][node-atr-n] for nodes, to mark strings as translatable. These
  respect the object's translation domain. Call `translate` directly only in
  static contexts where no object instance is available.

[object-tr]: https://docs.godotengine.org/en/stable/classes/class_object.html#class-object-method-tr
[object-tr-n]: https://docs.godotengine.org/en/stable/classes/class_object.html#class-object-method-tr-n
[node-atr]: https://docs.godotengine.org/en/stable/classes/class_node.html#class-node-method-atr
[node-atr-n]: https://docs.godotengine.org/en/stable/classes/class_node.html#class-node-method-atr-n
[domain-translate]: https://docs.godotengine.org/en/latest/classes/class_translationdomain.html#class-translationdomain-method-translate
[domain-translate-plural]: https://docs.godotengine.org/en/latest/classes/class_translationdomain.html#class-translationdomain-method-translate-plural
