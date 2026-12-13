HoudiniNode3D
=============

Overview
--------

``HoudiniNode3D`` is the primary node for bringing a Houdini Digital Asset (HDA) or ``.bgeo``
geometry file into Godot. Its properties and methods are listed in
:ref:`the class reference<class_HoudiniNode3D>`, and its internal architecture is documented in
:doc:`/api/node3d_modules`.

.. image:: /_static/images/inspector_bar.png
   :alt: HoudiniNode3D Inspector quick-action bar and exported properties
   :align: center

Asset Loading Modes
-------------------

``HoudiniNode3D`` supports six asset loading workflows without requiring assets to be pre-installed
in Houdini's OTL scan path:

.. list-table::
   :widths: 26 32 42
   :header-rows: 1

   * - Mode
     - Property / UI
     - Best For
   * - **Direct HDA / OTL File**
     - ``hda_file_path`` (``.hda``, ``.hdalc``, ``.hdanc``, ``.otl``) or ``hda_resource`` drag-and-drop
     - Standard project-local HDAs
   * - **Expanded HDA Directory**
     - ``hda_file_path`` pointing to an unpacked HDA folder (or **Expanded...** button)
     - **Git / Perforce teams** — clean text diffs and merges
   * - **Load From Memory**
     - ``load_from_memory = true``
     - **Windows Houdini iteration** — reads HDA bytes into RAM so Houdini can overwrite the
       ``.hda`` file without file-lock errors
   * - **Multi-Sub-Asset HDA**
     - ``sub_asset_index``
     - Selecting a specific operator inside a multi-definition ``.hda`` library
   * - **Installed / Built-in Operator**
     - ``asset_name`` (e.g. ``Sop/box``, ``Sop/HEGo_RockGenerator``) or **Select HDA**
     - Using Houdini's built-in SOPs or scanned OTLs (inspectable in the **Library** tab)
   * - **Direct BGEO / GEO File**
     - ``geo_file_path`` (``.bgeo``, ``.bgeo.sc``, ``.geo``) or **Load BGEO...**
     - Loading cached Houdini geometry directly via ``Sop/file``

.. image:: /_static/images/hda_tab.png
   :alt: GodotHAPI HDA bottom panel tab showing settings, parameters, inputs, and tasks
   :align: center

.. image:: /_static/images/library_tab.png
   :alt: GodotHAPI Library tab listing available Houdini OTLs and assets
   :align: center

Cookable Lifecycle & Inspector Quick Bar
----------------------------------------

``HoudiniInspectorModule`` adds a compact action bar at the top of the Inspector for both
``HoudiniNode3D`` and ``HoudiniSyncNode3D``:

- **Recook** / **Reload HDA** (reloads definition from disk while preserving ``parm_stash``) / **Reset Parms**
- **Bake Scene** / **Bake .tscn** / **Bake Res** (see :doc:`sync_baking_handles_shelf`)

``HoudiniNode3D`` also exposes decoupled cook lifecycle controls under the **Cook Lifecycle** group:

- ``cook_on_transform_change`` + ``transform_cook_debounce_sec`` (default ``0.15s``) — debounced recook when moving the node.
- ``downstream_nodes`` + ``cook_on_upstream_cook`` — automatic upstream-to-downstream cascading cooks.
- ``incremental_output_diff`` — SHA-256 surface diffing that preserves unchanged ``MeshInstance3D`` nodes across recooks.
- Global **Pause Cooking** and **Cancel Tasks** / ``interrupt_cook()`` in the **HDA** tab and **Project -> Tools -> GodotHAPI** menu.
- Lifecycle signals: ``pre_cook``, ``cooked(success: bool)``, ``reloaded``, and ``baked(result: Dictionary)``.

What a Cook Does
----------------

Every recook runs the same sequence, and the timing of each step is printed to the
session log when it finishes:

1. **Instantiate.** The HDA is created in the running session if it is not there yet,
   and the node's transform is sent across. On the first instantiation the parameters
   stashed in ``parm_stash`` are restored, which is how a cooked scene survives a session
   restart.
2. **Inputs.** Each Godot node wired to an input is converted and connected via
   :doc:`Inputs <inputs/index>`.
3. **Cook.** Houdini evaluates the network.
4. **Outputs.** The ``Outputs`` child is updated (preserving unchanged meshes when
   ``incremental_output_diff`` is enabled) via :doc:`Outputs <outputs/index>`.

.. warning::

   ``Outputs`` is managed by GodotHAPI and rebuilt on cook. Anything you parent under it
   by hand may disappear. Put your own nodes beside ``HoudiniNode3D``, or use **Bake Scene** /
   **Bake .tscn** to detach permanent copies.

Cooking From Code
-----------------

``cook()`` is a coroutine, so a script can drive it:

.. code-block:: gdscript

    @tool
    extends Node3D

    @onready var houdini_node: HoudiniNode3D = $MyHDA

    func regenerate(seed_value: int) -> void:
        var asset_node := houdini_node.houdini_get_asset_node()
        await houdini_node.agent.task(asset_node.set_parm("seed", seed_value))
        await houdini_node.cook()
        # Outputs now exist under houdini_node/Outputs

For reading results directly without generating scene nodes, see :doc:`/api/geo_output`.
For building custom multi-HDA nodes, see :doc:`/api/custom_nodes/index`.

Subsections
-----------

.. toctree::
   :maxdepth: 2

   inputs/index
   outputs/index
   parameters/index
   materials_and_cops
   sync_baking_handles_shelf
   settings_and_menus
