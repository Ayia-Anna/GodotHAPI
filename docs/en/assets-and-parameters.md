# Assets, Cooking Lifecycle & Complete Parameter System

**English** | [简体中文](../zh/assets-and-parameters.md) | [Docs Home](README.md)

---

## 1. Loading HDAs & Geometry Files on `HoudiniNode3D`

`HoudiniNode3D` supports every modern Houdini asset loading workflow without requiring assets to be pre-installed in Houdini's OTL scan path:

| Mode | Property / UI | Best For |
| :--- | :--- | :--- |
| **Direct HDA / OTL File** | `hda_file_path` (`.hda`, `.hdalc`, `.hdanc`, `.otl`) or `HDAResource` drag-and-drop | Standard project-local HDAs |
| **Expanded HDA Directory** | `hda_file_path` pointing to an unpacked HDA folder | **Git / Perforce teams** — clean text diffs & merges |
| **Load From Memory** | `load_from_memory = true` | **Windows Houdini iteration** — Godot reads HDA bytes into RAM so Houdini can overwrite the `.hda` file without file-lock errors |
| **Multi-Sub-Asset HDA** | `sub_asset_index` | Selecting a specific operator inside a multi-definition `.hda` library |
| **Built-in / Installed Operator** | `asset_name` (e.g. `Sop/box`, `Object/my_tool`) | Using Houdini's built-in SOPs or scanned OTLs directly |
| **Direct `.bgeo` / `.bgeo.sc`** | `geo_file_path` | Loading cached Houdini geometry directly via `Sop/file` (and saving via `HoudiniAssetNode.save_geo_to_file()`) |

![HoudiniNode3D Inspector quick bar and properties](../_static/images/inspector_bar.png)

---

## 2. Cookable Lifecycle Controls

Inspired by Unreal v3's decoupled `UHoudiniCookable` and Unity's `HEU_AssetEvents`, `HoudiniNode3D` exposes full lifecycle control:

- **Hot Reload (`reload_asset(preserve_preset := true)`)**: Re-reads the HDA definition from disk while preserving your current parameter preset (`parm_stash`), then recooks.
- **Global Pause Cooking**: `HoudiniEngine.get_singleton().set_cooking_paused(true)` (or via the HDA tab / `Project -> Tools -> GodotHAPI`) lets you edit transforms and parameters freely without triggering cooks until unpaused.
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

GodotHAPI queries the full parameter schema in a single batched HAPI snapshot (`get_parms.cpp`) and renders native Godot 4 controls via `HoudiniParmUIBuilder`:

![GodotHAPI HDA tab showing Settings, Parameters, Inputs, and Tasks](../_static/images/hda_tab.png)

| Houdini Parameter Type / Tag | Godot Widget | Highlights |
| :--- | :--- | :--- |
| Int / Float (1–4 tuples) | `SpinBox` / `HSlider` | Logarithmic `exp_edit`, `unit` suffixes, Cook-on-Release |
| Toggle / Button | `CheckBox` / `Button` | Direct bool & callback trigger |
| Choice Dropdown (`NORMAL`, `MINI`, `REPLACE`) | `OptionButton` | Int & String choice lists |
| **Toggle Multi-Select Choice** (`TOGGLE`, Group/Attr menus) | `HoudiniToggleChoiceParmUI` | Multi-select checkboxes & space-separated group tokens |
| ButtonStrip / **IconStrip** | `HoudiniButtonStripParmUI` | Single-choice & bitmask multi-select with icons |
| Color (`RGB` / `RGBA`) & **HueCircle** | `ColorPickerButton` / HSV Wheel | Full alpha & wheel support |
| **Float Ramp & Color Ramp** | Interactive Canvas `HoudiniRampParmUI` | Drag stops, double-click insert, right-click delete, 7 Houdini interpolation bases, atomic `set_ramp_parm()` |
| **MinMax / StartEnd Range** | `HoudiniMinMaxParmUI` | Dual-thumb range slider |
| **Angle / 3D Direction** | `HoudiniAngleParmUI` / `HoudiniDirParmUI` | Interactive dial & unit-sphere normalizer |
| **RGBA Channel Mask** | `HoudiniRGBAMaskParmUI` | 4-channel bitmask toggle strip |
| **Code Editor** (`editor=1`, `editorlang=vex/python/glsl/json`) | `HoudiniCodeParmUI` (`CodeEdit`) | Syntax highlighting + **Presets** menu (e.g. `Sop/attribwrangle` snippets) |
| **Key-Value Dictionary** | `HoudiniKeyValueDictParmUI` | Structured JSON key/value table editor |
| **Godot Resource Ref** (`godot_resource` tag) | `HoudiniResourceParmUI` | Native `EditorResourcePicker` |
| File / Geometry / Image / Directory | `LineEdit` + `FileDialog` | Direct `res://` & OS path selection |
| Operator Path (`NODE`) | `LineEdit` | SceneTree drag-and-drop binding |
| Folders (`Tabs`, `Radio`, `Collapsible`, `Simple`), `Label`, `Separator`, `JoinNext` | `TabContainer`, `OptionButton`, `FoldableContainer`, `HSeparator`, `HBoxContainer` | Accurate layout nesting, `disabled` states, tooltips, `label_none` |

- **Reset to Default**: Right-click any parameter -> **Reset to Default** (`revert_parm_to_default`), or click **Reset Parms** (`revert_all_parms_to_default`).
- **Cook on Release**: Enabled by default in the HDA tab so slider drags and text edits commit cleanly on release.
- **Presets**: Save/load reusable binary `.tres` (`HoudiniHDAPreset`) presets from the HDA tab.

---

## 4. Godot-Native Parameter Superpowers (`HoudiniParmBridge` & `HoudiniParmDriver`)

Beyond standard Houdini Engine controls, GodotHAPI adds three rapid-iteration tools directly in the HDA tab:

### A/B Parameter Snapshots
Click **Snap A** and **Snap B** to store two full HDA parameter states on the node, then click **A/B** to toggle back and forth and compare visual results immediately.
```gdscript
await HoudiniParmBridge.capture_snapshot(hda, asset, "A")
# ... tweak parameters ...
await HoudiniParmBridge.capture_snapshot(hda, asset, "B")
await HoudiniParmBridge.toggle_ab(hda, asset, true) # Swaps & recooks
```

### One-Click Seed Randomizer
Click **Randomize Seeds** (or call `HoudiniParmBridge.randomize_seeds(hda, asset)`) to automatically detect every numeric `*seed*` / `*rand*` parameter on the HDA, generate fresh values within each parameter's declared `[min, max]`, commit them in a single `set_parms_batch()` call, and recook.

### `AnimationPlayer` & Inspector Property Driving (`HoudiniParmDriver`)
Click **Promote Anim** (or call `HoudiniParmBridge.ensure_parm_driver(hda)`) to attach a `HoudiniParmDriver` child node. Promoted HDA parameters become **real Godot properties** (`parm_<name>`) exposed via `_get_property_list()`:
- Keyframe any Houdini parameter directly inside Godot's **`AnimationPlayer`** timeline.
- Drive procedural parameters from GDScript or Inspector sliders with automatic debounced batching (`debounce_sec`) and recook (`auto_cook_on_change`).

```gdscript
var driver := HoudiniParmBridge.ensure_parm_driver(hda)
driver.promote_parm("height", TYPE_FLOAT, 2.0)
driver.set(&"parm_height", 5.5) # Keyframeable in AnimationPlayer!
await driver.flush_now()
```

---

[← Getting Started](getting-started.md) | [Docs Home](README.md) | [Next: Inputs & Pluggable Adapters →](inputs.md)
