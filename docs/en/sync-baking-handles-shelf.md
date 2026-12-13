# Sync, Baking, 3D Handles & Shelf Tools

**English** | [简体中文](../zh/sync-baking-handles-shelf.md) | [Docs Home](README.md)

---

## 1. Unified Sync System (`HoudiniNodeSync`, `HoudiniGeoSync`, Viewport Sync & Profiler)

### `HoudiniNodeSync` — Sync Any Live Houdini Node (No HDA Required!)
Add a `HoudiniNodeSync` node to your scene and point `houdini_node_path` at **any** live Houdini SOP/OBJ (e.g. `/obj/geo1/OUT`):
- Pulls meshes, MultiMeshes, Part Instancers, curves, sockets, and `HoudiniDataTable`s through the full `HoudiniOutputPipeline`.
- Supports **Live Sync** (`live_sync = true`, polling `get_node_cook_count()` every `live_sync_interval_sec`) and **Incremental Output Diff** (`incremental_output_diff = true`).
- Supports **Bidirectional Push**: wire Godot nodes into `push_inputs: Array[NodePath]` + `push_target_node_path` to push Godot geometry/curves/GridMaps live into Houdini before pulling the result back.

### `HoudiniGeoSync` — Sync Disk `.bgeo` / `.bgeo.sc` Files
Add a `HoudiniGeoSync` node pointing at any `.bgeo`, `.bgeo.sc`, or `.geo` file. With `live_sync = true`, it watches the file's modification timestamp and automatically re-syncs whenever Houdini exports an updated cache.

### The **Sync** Dock Tab (`HoudiniSyncModule`)
Registered dynamically in the GodotHAPI bottom panel:
- **Viewport Camera Sync**: `Viewport: Godot -> Houdini`, `Viewport: Houdini -> Godot`, and **Live Viewport Sync** (1:1 right-handed Y-up sync via `HoudiniViewportSync`).
- **Houdini `/obj` Node Browser**: Browse live Houdini nodes and double-click any SOP to spawn a wired `HoudiniNodeSync`.
- **Network Cook Profiler (`Profile Cook`)**: Calls C++ `HoudiniViewportSync.profile_network()` to list Houdini nodes sorted by cook count with inline load bars and upstream input dependency IDs (`upstream_ids`), helping you spot bottleneck SOPs directly inside Godot.

![GodotHAPI Sync tab showing Viewport Camera Sync and Network Cook Profiler](../_static/images/sync_tab.png)

---

## 2. One-Click Baking (`HoudiniBaker`) & Inspector Quick Bar

Both `HoudiniNode3D` and `HoudiniSyncNode3D` share the stateless `HoudiniBaker` service and the native Inspector quick bar (`HoudiniInspectorModule`):

| Bake Target | Method / Button | Result |
| :--- | :--- | :--- |
| **Independent Scene Nodes** | **Bake Scene** / `HoudiniBaker.bake_to_scene_nodes()` | Duplicates `Outputs/` into standalone scene nodes with isolated duplicated embedded resources and proper scene ownership |
| **Standalone `PackedScene`** | **Bake .tscn** / `HoudiniBaker.bake_to_packed_scene()` | Externalizes meshes, materials, textures, and shapes to `bake_folder` and packs a reusable `.tscn` |
| **Resources Only** | **Bake Res** / `HoudiniBaker.bake_resources()` | Exports only `ArrayMesh`, `MultiMesh`, `Shape3D`, `Material`, `ImageTexture`, and `Curve3D` files |

- **Replace vs Create New**: Set `bake_replace_mode` to `REPLACE` (overwrites in place, preserving all existing scene references!) or `CREATE_NEW` (auto-numbered copies).
- **Auto-Bake**: Set `auto_bake_mode` (`DISABLED` / `ONCE` / `ALWAYS`) and `auto_bake_target` on `HoudiniNode3D`.

---

## 3. Variant Matrix Batch Baker & `MeshLibrary` Export (`HoudiniVariantBaker`)

Generate an entire asset library in one call — and pack every variant + collision shape straight into a Godot **`MeshLibrary`** for **`GridMap`**:

```gdscript
var result := await HoudiniVariantBaker.bake_variants(hda_node, {
	"seed": {"start": 1, "end": 5, "step": 1},
	"height": [2.0, 4.0],
}, {
	"output_dir": "res://baked_variants/rocks",
	"bake_scenes": true,
	"mesh_library_path": "res://baked_variants/rocks_library.tres",
	"auto_lod": true,
	"restore_original_parms": true,
})
# Result: 10 cooked & baked .tscn variants + 1 GridMap-ready MeshLibrary with collisions & Auto LODs!
```

---

## 4. 3D Viewport Interactive Handles (`HoudiniHandleGizmoModule`)

Houdini handles exposed on an HDA are queried by C++ `HoudiniHandleQuery` and rendered interactively in Godot's 3D viewport via `EditorNode3DGizmoPlugin`:

- **Transform Handles (`xform`)**:
  - **Translate** (`tx`/`ty`/`tz`): 3 axis drag arms
  - **Rotate** (`rx`/`ry`/`rz`): 3 orthogonal circular rotation rings
  - **Scale** (`sx`/`sy`/`sz`): 3 axis scale handles
- **Bound Handles (`bound`)**: 6-face interactive bounding box wireframe (`bminx..bmaxz`).
- **Zero-Lag Ghost Preview**: While dragging any handle, Godot renders a live cyan Ghost wireframe preview at full viewport FPS without stalling Houdini; parameter bindings are committed and recooked cleanly on release (or reverted on cancel).
- **Curve Handle <-> `Path3D` Bridge**: `HoudiniHandleGizmoModule.path3d_to_houdini_coords()` / `houdini_coords_to_path3d()` synchronize Houdini Curve SOP `coords` strings bidirectionally with Godot `Path3D` gizmos.

---

## 5. Preset-Packed Shelf Tools (`HoudiniShelfToolsModule` & `HoudiniShelfConfig`)

Open the **Shelf Tools** tab in the GodotHAPI bottom panel:
- Automatically discovers `.hda` / `.otl` / Expanded HDA directories in `res://hdas` (configurable via Project Setting `godot_hapi/shelf/folders`) and merges JSON manifests (`houdini_shelf.json` + `user://houdini_shelf.json`).
- Filter by search query or category (`Generator`, `Modifier`, `Environment`, `Terrain`, `Custom`).
- **One-Click Apply**: Double-click any tool (or click **Apply Tool**) to spawn a configured `HoudiniNode3D`. When **Wire Selection as Input 0** is checked, all currently selected scene nodes are wired into Input 0 automatically and cooked!
- **Save Selected as Preset Tool**: Configure an HDA with your favorite parameter values, select it, and click **Save Selected** — GodotHAPI packs the HDA path and Base64-encoded `parm_stash` preset into `user://houdini_shelf.json` so teammates can apply styled presets in one click.

![GodotHAPI Shelf Tools tab](../_static/images/shelf_tools_tab.png)

---

[← Materials, Shaders & COPs](materials-shaders-cops.md) | [Docs Home](README.md) | [Next: Attributes & Groups Reference →](attributes-and-groups.md)
