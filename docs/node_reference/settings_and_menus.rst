Project Settings, Menus & Source Control
========================================

Project Settings (``godot_hapi/*``)
-----------------------------------

All GodotHAPI settings are stored in ``project.godot`` under **Project -> Project Settings ->
General -> Godot Hapi**:

.. list-table::
   :header-rows: 1
   :widths: 42 14 44

   * - Setting Key
     - Default
     - Description
   * - ``godot_hapi/houdini_installation_path``
     - Platform default
     - Root Houdini 22.0 directory (falls back to ``$HFS`` if empty)
   * - ``godot_hapi/session/shared_memory_buffer_size_mb``
     - ``500``
     - Shared Memory transfer buffer size in MB (``16``–``8192``)
   * - ``godot_hapi/session/shared_memory_ring_buffer``
     - ``true``
     - Use cyclic ring buffer (``true``) or fixed buffer (``false``)
   * - ``godot_hapi/shelf/folders``
     - ``["res://hdas"]``
     - Directories scanned recursively by the **Shelf Tools** tab
   * - ``godot_hapi/logging/store_level``
     - ``INFO``
     - Minimum log level retained in the in-memory ring buffer
   * - ``godot_hapi/logging/output_level``
     - ``WARNING``
     - Minimum log level echoed to Godot's Output panel
   * - ``godot_hapi/logging/enable_file_logging``
     - ``false``
     - Write session logs to disk
   * - ``godot_hapi/logging/log_path``
     - ``user://logs/godot_hapi.log``
     - Destination log file path
   * - ``godot_hapi/logging/max_log_files``
     - ``5``
     - Maximum rotated log files kept on disk

Editor Tools Menu (``Project -> Tools -> GodotHAPI``)
-----------------------------------------------------

``HoudiniEditorMenu`` registers quick-access actions in **Project -> Tools -> GodotHAPI**:

- **Save HIP...** / **Load HIP...** / **Open Scene in Houdini**
- **Launch Houdini Session Sync** / **Restart Session** / **Stop Session**
- **Recook All Houdini Nodes** / **Pause Cooking** (toggle) / **Cancel All Tasks**
- **Bake Selected (Scene Nodes)** / **Bake Selected (.tscn)**
- **Session Diagnostics** (shows active transport, server ownership, license tier, SHM settings,
  and resolved Houdini executable path)

Source Control & Team Workflow
------------------------------

- **Use Expanded HDAs for Git / Perforce**: Unpacked HDA directories produce clean text diffs and
  merge cleanly compared to binary ``.hda`` files.
- **Enable ``load_from_memory = true`` on Windows**: Prevents Godot from locking ``.hda`` files
  while artists save updates in Houdini.
- **Commit vs Ignore**: Commit ``addons/godot_hapi/`` (and your ``.hda`` / ``HoudiniHDAPreset``
  ``.tres`` / baked ``.tscn`` assets), and optionally ignore temporary debug ``.hip`` files or
  unbaked working caches.
- **Cross-OS Paths**: Leave ``godot_hapi/houdini_installation_path`` empty and use ``$HFS`` if
  teammates work across Windows and Linux.

Scope vs Official SideFX Unreal / Unity Plugins
-----------------------------------------------

GodotHAPI covers the core Houdini Engine workflow (Sessions, SessionSync, NodeSync, GeoSync,
all HAPI parameter types, Inputs, Meshes, Vertex-seam splitting, Colliders/Triggers, Instancing,
Packed Primitives, Curves, Sockets, PBR/Copernicus/Custom ``.gdshader`` materials, 3D Handles,
Baking, Data Tables, and Shelf Tools).

The following SideFX Unreal/Unity features are **planned** and not yet implemented:

- **PDG / TOPs Asset Link** (``P2.11``)
- **Editable Nodes Viewport Brush** (``P2.13``)
- **KineFX Skeleton & Animation** (``P3.14``)
