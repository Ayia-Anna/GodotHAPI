# Assets, Cooking Lifecycle & Complete Parameter System

**English** | [简体中文](../zh/assets-and-parameters.md) | [Docs Home](README.md)

---

## 1. Loading HDAs & Geometry Files on `HEGoNode3D`

`HEGoNode3D` supports every modern Houdini asset loading workflow without requiring assets to be pre-installed in Houdini's OTL scan path:

| Mode | Property / UI | Best For |
| :--- | :--- | :--- |
| **Direct HDA / OTL File** | `hda_file_path` (`.hda`, `.hdalc`, `.hdanc`, `.otl`) or `HDAResource` drag-and-drop | Standard project-local HDAs |
| **Expanded HDA Directory** | `hda_file_path` pointing to an unpacked HDA folder | **Git / Perforce teams** — clean text diffs & merges |
| **Load From Memory** | `load_from_memory = true` | **Windows Houdini iteration** — Godot reads HDA bytes into RAM so Houdini can overwrite the `.hda` file without file-lock errors |
| **Multi-Sub-Asset HDA** | `sub_asset_index` | Selecting a specific operator inside a multi-definition `.hda` library |
| **Built-in / Installed Operator** | `asset_name` (e.g. `Sop/box`, `Object/my_tool`) | Using Houdini's built-in SOPs or scanned OTLs directly |
| **Direct `.bgeo` / `.bgeo.sc`** | `geo_file_path` | Loading cached Houdini geometry directly via `Sop/file` (and saving via `HEGoAssetNode.save_geo_to_file()`) |

---

## 2. Cookable Lifecycle Controls

Inspired by Unreal v3's decoupled `UHoudiniCookable` and Unity's `HEU_AssetEvents`, `HEGoNode3D` exposes full lifecycle control:

- **Hot Reload (`reload_asset(preserve_preset := true)`)**: Re-reads the HDA definition from disk while preserving your current parameter preset (`parm_stash`), then recooks.
- **Global Pause Cooking**: `HEGoAPI.get_singleton().set_cooking_paused(true)` (or via the HDA tab / `Project -> Tools -> HEGo`) lets you edit transforms and parameters freely without triggering cooks until unpaused.
- **Cancel & Interrupt**: `cancel_pending_tasks()` + `interrupt_cook()` aborts queued tasks and interrupts an in-flight Houdini cook.
- **Transform-Change Auto-Cook**: Enable `cook_on_transform_change` with configurable `transform_cook_debounce_sec` (default `0.15s`) to prevent cook spam while dragging gizmos.
- **Upstream -> Downstream Cascade**: Assign target nodes to `downstream_nodes: Array[NodePath]` (each target can opt out with `cook_on_upstream_cook = false`) to automatically chain multi-HDA procedural pipelines.
- **Lifecycle Signals**:
  - `signal pre_cook`
  - `signal cooked(success: bool)`
  - `signal reloaded`
  - `signal baked(result: Dictionary)`

---

## 3. Complete Native Godot Parameter UI (25+ Control Types)

GodotHAPI queries the full parameter schema in a single batched HAPI snapshot (`get_parms.cpp`) and renders native Godot 4 controls via `HEGoParmUIBuilder`:

| Houdini Parameter Type / Tag | Godot Widget | Highlights |
| :--- | :--- | :--- |
| Int / Float (1–4 tuples) | `SpinBox` / `HSlider` | Logarithmic `exp_edit`, `unit` suffixes, Cook-on-Release |
| Toggle / Button | `CheckBox` / `Button` | Direct bool & callback trigger |
| Choice Dropdown (`NORMAL`, `MINI`, `REPLACE`) | `OptionButton` | Int & String choice lists |
| **Toggle Multi-Select Choice** (`TOGGLE`, Group/Attr menus) | `HEGoToggleChoiceParmUI` | Multi-select checkboxes & space-separated group tokens |
| ButtonStrip / **IconStrip** | `HEGoButtonStripParmUI` | Single-choice & bitmask multi-select with icons |
| Color (`RGB` / `RGBA`) & **HueCircle** | `ColorPickerButton` / HSV Wheel | Full alpha & wheel support |
| **Float Ramp & Color Ramp** | Interactive Canvas `HEGoRampParmUI` | Drag stops, double-click insert, right-click delete, 7 Houdini interpolation bases, atomic `set_ramp_parm()` |
| **MinMax / StartEnd Range** | `HEGoMinMaxParmUI` | Dual-thumb range slider |
| **Angle / 3D Direction** | `HEGoAngleParmUI` / `HEGoDirParmUI` | Interactive dial & unit-sphere normalizer |
| **RGBA Channel Mask** | `HEGoRGBAMaskParmUI` | 4-channel bitmask toggle strip |
| **Code Editor** (`editor=1`, `editorlang=vex/python/glsl/json`) | `HEGoCodeParmUI` (`CodeEdit`) | Syntax highlighting + **Presets** menu (e.g. `Sop/attribwrangle` snippets) |
| **Key-Value Dictionary** | `HEGoKeyValueDictParmUI` | Structured JSON key/value table editor |
| **Godot Resource Ref** (`hego_resource` tag) | `HEGoResourceParmUI` | Native `EditorResourcePicker` |
| File / Geometry / Image / Directory | `LineEdit` + `FileDialog` | Direct `res://` & OS path selection |
| Operator Path (`NODE`) | `LineEdit` | SceneTree drag-and-drop binding |
| Folders (`Tabs`, `Radio`, `Collapsible`, `Simple`), `Label`, `Separator`, `JoinNext` | `TabContainer`, `OptionButton`, `FoldableContainer`, `HSeparator`, `HBoxContainer` | Accurate layout nesting, `disabled` states, tooltips, `label_none` |

- **Reset to Default**: Right-click any parameter -> **Reset to Default** (`revert_parm_to_default`), or click **Reset Parms** (`revert_all_parms_to_default`).
- **Cook on Release**: Enabled by default in the HDA tab so slider drags and text edits commit cleanly on release.
- **Presets**: Save/load reusable binary `.tres` (`HEGoHDAPreset`) presets from the HDA tab.

---

## 4. Godot-Native Parameter Superpowers (`HEGoParmBridge` & `HEGoParmDriver`)

Beyond standard Houdini Engine controls, GodotHAPI adds three rapid-iteration tools directly in the HDA tab:

### A/B Parameter Snapshots
Click **Snap A** and **Snap B** to store two full HDA parameter states on the node, then click **A/B** to toggle back and forth and compare visual results immediately.
```gdscript
await HEGoParmBridge.capture_snapshot(hda, asset, "A")
# ... tweak parameters ...
await HEGoParmBridge.capture_snapshot(hda, asset, "B")
await HEGoParmBridge.toggle_ab(hda, asset, true) # Swaps & recooks
```

### One-Click Seed Randomizer
Click **Randomize Seeds** (or call `HEGoParmBridge.randomize_seeds(hda, asset)`) to automatically detect every numeric `*seed*` / `*rand*` parameter on the HDA, generate fresh values within each parameter's declared `[min, max]`, commit them in a single `set_parms_batch()` call, and recook.

### `AnimationPlayer` & Inspector Property Driving (`HEGoParmDriver`)
Click **Promote Anim** (or call `HEGoParmBridge.ensure_parm_driver(hda)`) to attach a `HEGoParmDriver` child node. Promoted HDA parameters become **real Godot properties** (`parm_<name>`) exposed via `_get_property_list()`:
- Keyframe any Houdini parameter directly inside Godot's **`AnimationPlayer`** timeline.
- Drive procedural parameters from GDScript or Inspector sliders with automatic debounced batching (`debounce_sec`) and recook (`auto_cook_on_change`).

```gdscript
var driver := HEGoParmBridge.ensure_parm_driver(hda)
driver.promote_parm("height", TYPE_FLOAT, 2.0)
driver.set(&"parm_height", 5.5) # Keyframeable in AnimationPlayer!
await driver.flush_now()
```

---

[← Getting Started](getting-started.md) | [Docs Home](README.md) | [Next: Inputs & Pluggable Adapters →](inputs.md)
