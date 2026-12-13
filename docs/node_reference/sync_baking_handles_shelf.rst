Sync, Baking, 3D Handles & Shelf Tools
======================================

Unified Sync System (NodeSync, GeoSync & Profiler)
--------------------------------------------------

- **HoudiniNodeSync**: Point ``houdini_node_path`` at any live Houdini node (e.g. ``/obj/geo1/OUT``)
  without wrapping an HDA. Supports **Live Sync** cook-count polling and bidirectional
  ``push_inputs``.
- **HoudiniGeoSync**: Watches ``.bgeo`` / ``.bgeo.sc`` / ``.geo`` files on disk and re-syncs
  automatically when modified.
- **Sync Dock Tab** (``HoudiniSyncModule``): Provides 1:1 right-handed Y-up **Viewport Camera
  Sync** (Godot <-> Houdini + Live Viewport Sync), a live ``/obj`` node browser, and **Profile
  Cook** (``HoudiniViewportSync.profile_network()``) showing cook counts and upstream IDs.

.. image:: /_static/images/sync_tab.png
   :alt: GodotHAPI Sync tab showing Viewport Camera Sync and Network Cook Profiler
   :align: center

One-Click Baking & Variant MeshLibrary Export
---------------------------------------------

Both ``HoudiniNode3D`` and ``HoudiniSyncNode3D`` share ``HoudiniBaker`` and the Inspector quick bar:

- **Bake Scene** (``HoudiniBaker.bake_to_scene_nodes()``) — duplicates ``Outputs/`` into
  standalone scene nodes with isolated resources and proper scene ownership.
- **Bake .tscn** (``HoudiniBaker.bake_to_packed_scene()``) — externalizes meshes, materials,
  textures, and shapes into ``bake_folder`` and saves a reusable ``PackedScene``.
- **Bake Res** (``HoudiniBaker.bake_resources()``) — exports ``ArrayMesh``, ``MultiMesh``,
  ``Shape3D``, ``Material``, ``ImageTexture``, and ``Curve3D`` resources only.
- **Replace vs Create New** (``bake_replace_mode``) & **Auto-Bake** (``auto_bake_mode``:
  Disabled / Once / Always).
- **Variant Matrix Baker** (``HoudiniVariantBaker.bake_variants()``) — expands Cartesian
  parameter matrices, cooks & bakes every variant to ``.tscn``, and packs them into a
  ``GridMap``-ready ``MeshLibrary``.

3D Viewport Interactive Handles
-------------------------------

``HoudiniHandleQuery`` (C++) + ``HoudiniHandleGizmoModule`` (``EditorNode3DGizmoPlugin``) render
HDA **Transform** (``xform``: Translate, Rotate rings, Scale arms) and **Bound** (``bound``:
6-face wireframe box) handles directly in Godot's 3D viewport with zero-lag cyan **Ghost Preview**
during drag and clean parameter commit on release.

Shelf Tools Dock
----------------

The **Shelf Tools** tab (``HoudiniShelfToolsModule``) discovers ``.hda`` / ``.otl`` / Expanded HDA
directories in ``res://hdas`` (configurable via ``godot_hapi/shelf/folders``) and merges JSON
manifests (``houdini_shelf.json`` + ``user://houdini_shelf.json``).

- Filter by search text or category (``Generator``, ``Modifier``, ``Environment``, ``Terrain``).
- Enable **Wire Selection as Input 0** to automatically wire selected Godot nodes into Input 0.
- Click **Save Selected** to save a configured HDA + Base64 ``parm_stash`` preset as a reusable
  team shelf tool.

.. image:: /_static/images/shelf_tools_tab.png
   :alt: GodotHAPI Shelf Tools tab with discovered HDA tools and Wire Selection as Input 0
   :align: center
