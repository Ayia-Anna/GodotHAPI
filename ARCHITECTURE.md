# GodotHAPI Architecture Guide

GodotHAPI is a third-party Houdini Engine integration for **Godot 4.8** and **Houdini 22.0** (derived from HEGo).

Its architecture synthesizes the strengths of SideFX's official plugins to fit Godot's scene model and C++ GDExtension stack:

> **C++ GDExtension Core (Unreal v3 philosophy):** decoupled async Cookable/Task scheduling, zero-redundancy batched HAPI IPC, cook-count-keyed `GeoCache`, and subdomain C++ classes.
>
> **Godot Scene, Pipeline & Editor Layer (Unity philosophy):** lightweight `Node` / `Resource` / `PackedScene` workflows, priority-ordered pluggable registries for inputs, outputs, materials, collisions, post-processors, parameter widgets, and modular editor extensions.

---

## 1. Layered Overview

```mermaid
flowchart TB
    subgraph Editor["Editor & UI Layer (GDScript - demo/addons/godot_hapi/editor & ui)"]
        Plugin["godot_hapi.gd (EditorPlugin Container)"]
        Mod["HoudiniEditorModule subclasses\n(Menu / Inspector / Gizmos / Brushes)"]
        Panel["godot_hapi_control.gd (Dynamic TabContainer)"]
        HDATab["hda_tab.gd Coordinator"]
        ParmUI["HoudiniParmUIBuilder"]
        Presets["HoudiniPresetController"]
        Queue["HoudiniTaskQueueView"]
    end

    subgraph Scene["Scene & Pipeline Layer (GDScript - demo/addons/godot_hapi/core & node3d)"]
        Node3D["HoudiniNode3D / Future Sync & PDG Nodes"]
        Agent["HoudiniAssetAgent (Multi-HDA & Input Chains)"]
        InReg["HoudiniInputNodes (Pluggable Adapter Registry)"]
        OutPipe["HoudiniOutputPipeline (Pluggable Handler Registry)"]
        Ctx["HoudiniOutputContext (Per-Cook State & Node Tracking)"]
        MatRes["HoudiniMaterialResolver"]
        ColBld["HoudiniCollisionBuilder"]
        PostProc["HoudiniOutputPostProcessor"]
    end

    subgraph Native["Native GDExtension Layer (C++17 - src/)"]
        API["HoudiniEngine Singleton"]
        Sched["HoudiniTaskScheduler (Worker Thread + Pause/Cancel)"]
        Sess["HoudiniSessionManager (Pipe/TCP/SHM + Adaptive Poll)"]
        Asset["HoudiniAssetNode / Input / Curve / Heightfield / Merge"]
        Geo["GeoCache + HoudiniPointOutput + HoudiniSurfaceOutput"]
        HAPI["HoudiniApi (Dynamic libHAPIL Loader + Batch Utils)"]
    end

    Plugin --> Mod
    Plugin --> Panel
    Panel --> HDATab
    HDATab --> ParmUI
    HDATab --> Presets
    HDATab --> Queue

    Node3D --> Agent
    Node3D --> OutPipe
    Agent --> InReg
    OutPipe --> Ctx
    Ctx --> MatRes
    Ctx --> ColBld
    Ctx --> PostProc

    Agent --> Asset
    InReg --> Asset
    OutPipe --> Geo
    Asset --> Sched
    Sched --> Sess
    Sess --> HAPI
    Geo --> HAPI
    API --> Sched
    API --> Sess
```

---

## 2. Directory Layout & Ownership

### C++ GDExtension (`src/`)

| Path | Responsibility |
| :--- | :--- |
| `src/register_types.*` | GDExtension class registration & clean singleton teardown (0 ObjectDB leaks). |
| `src/houdini_api.*` | Singleton entry point for session start/stop, library queries, and task scheduler controls. |
| `src/houdini_session_manager.*` | HAPI session lifecycle (Named Pipe / TCP / Shared Memory), tracked node registry, adaptive cook polling. |
| `src/houdini_task.*`, `src/houdini_task_scheduler.*` | Single worker thread executing all HAPI IPC with `PENDING`/`RUNNING`/`COMPLETED`/`FAILED`/`CANCELLED` states, global pause, and cancellation. |
| `src/hapi/` | Generated dynamic `libHAPIL` function table (`houdini_api.*`) + OS loader (`houdini_platform.*`). |
| `src/houdini_nodes/` | Thin Godot-exposed node handles (`HoudiniAssetNode`, `HoudiniInputNode`, `HoudiniCurveInputNode`, `HoudiniHeightfieldInputNode`, `HoudiniMergeNode`). |
| `src/util/houdini_util.*` | Shared HAPI error readers and **deduplicated batch string resolution** (`get_strings_batch`). |
| `src/util/geo/` | `GeoCache`, `HoudiniPointOutput`/`Selection`, `HoudiniSurfaceOutput`/`Selection`, mesh/curve/heightfield extraction, main-thread `MeshInputData` snapshot. |
| `src/util/attrib/` | Batched attribute fetch (`fetch_attribs.*`) and upload (`set_attribs.*`). |
| `src/util/parm/` | Bulk node-level parameter snapshot (`get_parms.*`), tuple-batched parameter writes (`set_parms.*`), binary presets (`presets.*`). |
| `src/util/node/` | HDA library loading (file / memory / Expanded directory), node instantiation, BGEO `Sop/file` loading, safe node deletion. |

### GDScript Plugin (`demo/addons/godot_hapi/`)

| Path | Responsibility |
| :--- | :--- |
| `godot_hapi.gd` | Lightweight `EditorPlugin` container managing `HoudiniEditorModule` extensions, selection routing, 3D GUI input routing, and project settings. |
| `editor/` | Editor-only modular extensions subclassing `HoudiniEditorModule` (menus, Inspector plugins, 3D Handle gizmos, viewport brushes). |
| `core/` | Reusable orchestration (`HoudiniAssetAgent`) decoupled from any specific scene node type. |
| `HoudiniNode3D.gd` | Scene-facing HDA / BGEO node (lifecycle signals, direct file/resource loading, transform debounce, upstream→downstream cascade). |
| `node3d/` | Input adapter registry (`HoudiniInputNodes`), output handler registry (`HoudiniOutputPipeline`), shared services (`HoudiniMaterialResolver`, `HoudiniCollisionBuilder`, `HoudiniOutputPostProcessor`), `HoudiniOutputContext`, and concrete output handlers (`HoudiniMeshOutput`, `HoudiniMultiMeshOutput`, `HoudiniObjectOutput`, `HoudiniCurveOutput`, `HoudiniTerrain3D*`). |
| `ui/` | Bottom panel (`godot_hapi_control.gd` with dynamic tab API) and decomposed HDA tab components (`hda_tab.gd`, `HoudiniParmUIBuilder`, `HoudiniPresetController`, `HoudiniTaskQueueView`). |
| `parm_controls/` | Individual Godot Control widgets for HAPI parameter types. |

---

## 3. Pluggable Extension Seams

Every major subsystem exposes a **priority-ordered registration seam** (higher priority runs first) so new features plug in without editing existing core files:

| Seam | Class | Registration API | Intended Roadmap Extensions |
| :--- | :--- | :--- | :--- |
| **1. Inputs** | `HoudiniInputNodes` | `register_adapter(id, priority, matcher, syncer)` | HDA-to-HDA direct link, `TileMapLayer`, `MultiMeshInstance3D`, `Area3D` BoundingVolume, `Texture2D` → COPs (P1.7) |
| **2. Outputs** | `HoudiniOutputPipeline` | `register_handler(id, priority, handler, is_available)` | Sockets (`Marker3D`), COPs Textures, Part Instancers, Data Assets, KineFX Skeletons (P1.5–P3.15) |
| **3. Materials** | `HoudiniMaterialResolver` | `register_resolver(id, priority, resolver)` | Principled / OGL / Copernicus auto-PBR translation + `godot_material_param_*` overrides (P1.6) |
| **4. Collisions** | `HoudiniCollisionBuilder` | `register_generator(id, priority, generator)` | `collision_geo*` groups, simple box/sphere/capsule primitives, `Area3D` triggers, MultiMesh colliders (P1.5, P1.8) |
| **5. Post-Processing** | `HoudiniOutputPostProcessor` | `register_hook(id, priority, hook)` | `godot_groups`, `godot_collision_layer/mask`, `godot_script`, `godot_attr_store -> Node.set_meta()` (P1.5) |
| **6. Parameter UI** | `HoudiniParmUIBuilder` | `register_factory(parm_type, factory)` | Choice dropdowns, Color, Float/Color Ramp, File/Dir picker, ButtonStrip, OperatorPath, Tab/Radio FolderList, JoinNext, Revert (P0.2) |
| **7. Editor & Tabs** | `godot_hapi.gd` / `godot_hapi_control.gd` | `register_editor_module(module)` / `register_tab(title, control)` | Top `GodotHAPI` menu & Session Sync tools (P0.3), Inspector bar (P0.2/P0.4), 3D Handle Gizmo (P1.9), NodeSync/PDG/Shelf tabs (P2–P3), Editable Brush (P2.13) |

---

## 4. Hard Anti-Bloat Rules (Do Not Violate)

To prevent god-classes from creeping back as roadmap features land:

1. **Freeze `HoudiniAssetNode` as a thin facade.**
   - Do **not** add Material extraction, COPs texture extraction, 3D Handles, PDG/TOPs, Session Sync, or KineFX methods directly onto `HoudiniAssetNode` or `HoudiniEngine`.
   - Instead, create dedicated C++ `RefCounted` subdomain classes under `src/util/` or `src/houdini_subsystems/` (e.g., `HoudiniMaterialExtractor`, `HoudiniCopOutput`, `HoudiniHandleQuery`, `HoudiniPDGSession`, `HoudiniSessionSync`) that share `HoudiniEngine::get_singleton()->get_session_manager()`, `GeoCache`, and `HoudiniTaskScheduler`.
2. **Never put Baking or Sync state machines inside `HoudiniNode3D.gd`.**
   - Implement Baking as a stateless service (`demo/addons/godot_hapi/core/houdini_baker.gd`) operating on any host node containing an `Outputs` subtree (serving `HoudiniNode3D`, `HoudiniNodeSync`, `HoudiniGeoSync`, and PDG WorkItems equally).
   - Implement `HoudiniNodeSync` / `HoudiniGeoSync` under `demo/addons/godot_hapi/sync/` sharing `HoudiniAssetAgent` and `HoudiniOutputPipeline` rather than subclassing a bloated `HoudiniNode3D`.
3. **Never add new parameter widgets or preset logic directly into `hda_tab.gd`.**
   - Parameter controls go in `parm_controls/` and register with `HoudiniParmUIBuilder`.
   - New bottom-panel tabs register dynamically via `houdini_control.register_tab()` without editing `godot_hapi_control.tscn`.
4. **Never add new collision, material, or node-metadata logic directly into `houdini_mesh_output.gd`.**
   - Route through `HoudiniMaterialResolver`, `HoudiniCollisionBuilder`, and `HoudiniOutputPostProcessor` on `HoudiniOutputContext`.

---

## 5. Roadmap Module Placement Blueprint (P0 – P3)

| Priority | Module | C++ Subdomain (`src/`) | GDScript Placement (`demo/addons/godot_hapi/`) | Extension Seam Used |
| :---: | :--- | :--- | :--- | :--- |
| **P0.1** | HDA / BGEO Direct Load & Lifecycle *(Done)* | `util/node/create_nodes.*`, `houdini_task_scheduler.*` | `hda_resource.gd`, `hda_import_plugin.gd`, `HoudiniNode3D.gd` | Core |
| **P0.2** | Full Parameter System & UI *(Done)* | `util/parm/get_parms.*`, `set_parms.*` (`revert_parm_to_default`, `set_ramp_parm`) | `parm_controls/*` + `ui/parm_ui_builder.gd` | `HoudiniParmUIBuilder.register_factory` |
| **P0.3** | Debug & Session Sync Tools *(Done)* | `util/session/session_sync.*` (`HoudiniSessionSync`, `SaveHIPFile`, SHM options) | `editor/houdini_editor_menu.gd`, Session tab controls | `HoudiniEditorModule` |
| **P0.4** | One-Click Baking & Signals *(Done)* | *(None needed)* | `core/houdini_baker.gd` + `editor/houdini_inspector_plugin.gd` | `HoudiniOutputContext.created_nodes` + `HoudiniEditorModule` |
| **P1.5** | Vertex Attrs, Colliders, Sockets, Meta *(Done)* | `util/geo/fetch_surfaces.*`, `geo_output.*` (vertex split + prim groups) | `node3d/houdini_socket_output.gd`, `houdini_collision_builder.gd`, `houdini_output_post_processor.gd` | `HoudiniOutputPipeline`, `HoudiniCollisionBuilder`, `HoudiniOutputPostProcessor` |
| **P1.6** | Auto PBR Materials & COPs Textures *(Done)* | `util/material/material_extractor.*`, `util/cop/cop_output.*` | `node3d/houdini_pbr_material_resolver.gd`, `node3d/houdini_cop_output.gd` | `HoudiniMaterialResolver`, `HoudiniOutputPipeline` |
| **P1.7** | Pluggable Inputs (`TileMapLayer`, HDA, Bezier, etc.) *(Done)* | `util/geo/input.*` (Bezier curves, point clouds), `util/cop/cop_output.*` | `node3d/inputs/houdini_extra_input_adapters.gd` | `HoudiniInputNodes.register_adapter` |
| **P1.8** | Instancing (`CustomData` / Part Instancer) *(Done)* | `util/geo/fetch_instancers.*` (`HoudiniInstancerExtractor`) | `node3d/houdini_multimesh_output.gd`, `node3d/houdini_part_instancer_output.gd` | `HoudiniOutputPipeline`, `HoudiniCollisionBuilder` |
| **P1.9** | 3D Viewport Handles *(Done)* | `util/handle/handle_query.*` (`HoudiniHandleQuery`) | `editor/houdini_handle_gizmo_plugin.gd` | `HoudiniEditorModule` |
| **P2.10** | NodeSync / GeoSync / Viewport Sync *(Done)* | `util/session/viewport_sync.*` (`HoudiniViewportSync`) | `sync/houdini_sync_node3d.gd`, `houdini_node_sync.gd`, `houdini_geo_sync.gd`, `houdini_sync_module.gd` | `HoudiniOutputPipeline`, `HoudiniBaker`, `houdini_control.register_tab` |
| **P2.11** | PDG / TOPs Pipeline | `util/pdg/pdg_session.*` | `pdg/houdini_pdg_link.gd`, `editor/houdini_pdg_tab.gd` | `HoudiniEditorModule`, `houdini_control.register_tab`, `HoudiniBaker` |
| **P2.12** | C++ Zero-Boxing `Packed*Array` Transfer *(Done)* | `util/attrib/fetch_attribs.*`, `util/geo/geo_cache.*`, `fetch_surfaces.cpp`, `geo_output.*` | `load_attributes_packed` / `get_attribute_packed` | Core C++ Fast Path |
| **P2.13** | Editable Nodes Viewport Brush | `util/attrib/set_attribs.*` | `editor/houdini_brush_tool.gd` | `HoudiniEditorModule.forward_3d_gui_input` |
| **P3.14** | KineFX Skeleton & Animation | `util/kinefx/kinefx_translator.*` | `node3d/houdini_skeleton_output.gd` | `HoudiniOutputPipeline` |
| **P3.15** | Data Assets & Shelf Tools *(Done)* | *(Uses P2.12 `get_attribute_packed`)* | `core/godot_data_table.gd`, `node3d/houdini_data_output.gd`, `core/houdini_shelf_config.gd`, `editor/houdini_shelf_tools_module.gd` | `HoudiniOutputPipeline`, `HoudiniEditorModule`, `houdini_control.register_tab` |

---

## 6. Performance, Threading & Lifetime Invariants

All new code must preserve these invariants:

1. **Main-thread vs Worker-thread boundary:**
   - **Never** call Godot `SceneTree`, `RenderingServer`, `Mesh::surface_get_arrays()`, `ProjectSettings`, or `FileAccess` on the `HoudiniTaskScheduler` worker thread. Extract plain C++ snapshots (like `MeshInputData` or `PackedByteArray`) on the main thread before submitting a task.
   - **Never** call blocking HAPI cook/geometry APIs on the main thread; submit them through `HoudiniTaskScheduler`.
2. **Batched HAPI IPC:**
   - Always resolve arrays of `HAPI_StringHandle` via `GodotHAPI::Util::Hapi::get_strings_batch()` (deduplicated single round-trip).
   - Always read geometry parts and attribute names from `GeoCache` rather than re-querying `GetPartInfo` / `GetAttributeNames`.
   - Always batch tuple/bulk HAPI calls (`GetParameters`, `GetParm*Values`, `GetCurveCounts/Orders/Knots`, `SetParm*Values`).
3. **Zero Copy-On-Write traps:**
   - Never mutate a `Packed*Array` stored inside a `godot::Dictionary` in a loop (causes $O(N^2)$ CoW reallocations). Build in C++ `std::vector` or pre-resized `Packed*Array::ptrw()`.
   - Use `GeoCache::cached_attribute_readonly()` for internal C++ read-only consumers; keep `.duplicate()` on GDScript-facing `get_attribute()`.
4. **Zero ObjectDB leaks:**
   - All tests in `demo/tests/` must exit with **0 leaked ObjectDB instances**. Singletons (`HoudiniEngine`, `HoudiniLog`) are torn down cleanly in `uninitialize_godot_hapi_module()`.
