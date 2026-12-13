Supported HDA Parameter Types
=============================

GodotHAPI queries the full parameter schema in a single batched HAPI snapshot and renders native
Godot 4 controls in the **HDA** bottom panel tab via ``HoudiniParmUIBuilder``.

Supported Parameter Controls
----------------------------

.. list-table::
   :header-rows: 1
   :widths: 30 28 42

   * - Houdini Parameter / Tag
     - Godot Widget
     - Highlights
   * - **Int / Float** (1–4 tuples)
     - ``SpinBox`` / ``HSlider``
     - Logarithmic ``exp_edit``, ``unit`` suffixes, min/max clamping, **Cook on Release**
   * - **Toggle / Button**
     - ``CheckBox`` / ``Button``
     - Boolean toggles and HDA callback button triggers
   * - **Choice Dropdown** (``NORMAL``, ``MINI``, ``REPLACE``)
     - ``OptionButton``
     - Int and String choice lists
   * - **Toggle Multi-Select Choice** (``TOGGLE``, Group/Attr menus)
     - ``HoudiniToggleChoiceParmUI``
     - Multi-select checkboxes and space-separated group tokens
   * - **ButtonStrip / IconStrip**
     - ``HoudiniButtonStripParmUI``
     - Single-choice and bitmask multi-select strips
   * - **Color** (RGB / RGBA) & **HueCircle**
     - ``ColorPickerButton`` / HSV Wheel
     - Full alpha and HSV color wheel support
   * - **Float Ramp & Color Ramp**
     - Interactive Canvas (``HoudiniRampParmUI``)
     - Drag stops, double-click insert, right-click delete, 7 Houdini interpolation bases,
       atomic ``set_ramp_parm()``
   * - **MinMax / StartEnd Range**
     - ``HoudiniMinMaxParmUI``
     - Dual-thumb range slider
   * - **Angle / 3D Direction**
     - ``HoudiniAngleParmUI`` / ``HoudiniDirParmUI``
     - Interactive angle dial and unit-sphere direction normalizer
   * - **RGBA Channel Mask**
     - ``HoudiniRGBAMaskParmUI``
     - 4-channel bitmask toggle strip
   * - **Code Editor** (``editor=1``, ``editorlang=vex/python/glsl/json``)
     - ``HoudiniCodeParmUI`` (``CodeEdit``)
     - Syntax highlighting + **Presets** snippet menu
   * - **Key-Value Dictionary**
     - ``HoudiniKeyValueDictParmUI``
     - Structured JSON key/value table editor
   * - **Godot Resource Ref** (``godot_resource`` tag)
     - ``HoudiniResourceParmUI``
     - Native ``EditorResourcePicker``
   * - **File / Geometry / Image / Directory**
     - ``LineEdit`` + ``FileDialog``
     - Direct ``res://`` and OS filesystem path selection
   * - **Operator Path** (``NODE``)
     - ``LineEdit``
     - SceneTree drag-and-drop node binding
   * - **Folders** (``Tabs``, ``Radio``, ``Collapsible``, ``Simple``)
     - ``TabContainer``, ``OptionButton``, ``FoldableContainer``
     - Accurate layout nesting, ``disabled`` states, tooltips, ``label_none``, ``join_next``
   * - **Label / Separator / Multiparm List**
     - ``Label``, ``HSeparator``, Dynamic list
     - Instance count + insert/remove per-instance controls

Parameter Workflows
-------------------

- **Reset to Default**: Right-click any parameter -> **Reset to Default**, or click **Reset Parms**
  to revert all parameters to Houdini defaults.
- **Cook on Release**: Enabled by default so slider drags and text edits commit cleanly on release.
- **Presets**: Save and load reusable binary ``.tres`` (``HoudiniHDAPreset``) presets from the
  **Preset** section of the **HDA** tab.
- **A/B Snapshots**: Click **Snap A** and **Snap B** to store two full parameter states on the node,
  then click **A/B** to toggle back and forth.
- **Randomize Seeds**: Click **Randomize Seeds** to detect all ``*seed*`` / ``*rand*`` parameters,
  generate fresh values within their declared ranges, and recook in one batch.
- **AnimationPlayer Driving (Promote Anim)**: Click **Promote Anim** to attach a
  ``HoudiniParmDriver`` child node that exposes promoted parameters as real keyframeable Godot
  properties (``parm_<name>``).
