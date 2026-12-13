# GodotHAPI

**An unofficial third-party Houdini Engine (HAPI) implementation for Godot 4.8+ and Houdini 22.0+.**

GodotHAPI is a C++17 GDExtension and modular GDScript plugin that brings full procedural Houdini Digital Asset (HDA) and geometry workflows into Godot 4. It pairs a high-performance batched C++ HAPI backend with a Godot-native, pluggable scene and editor architecture.

> **中文简介**：GodotHAPI 是一个**第三方非官方实现的 Houdini Engine for Godot 插件**（C++17 GDExtension + 模块化 GDScript），面向 **Godot 4.8+** 与 **Houdini 22.0+** 构建，融合了 Houdini Engine for Unreal v3 的底层性能与解耦内核、Houdini Engine for Unity 的轻量场景工作流，以及 HEGo 的 GDExtension 基线实现。

> **Disclaimer & Trademarks**
>
> GodotHAPI is an independent, unofficial community project and is **not** affiliated with, endorsed by, or sponsored by **Side Effects Software Inc.** or the **Godot Foundation**.
>
> - *SideFX*, *Houdini*, and *Houdini Engine* are registered trademarks of Side Effects Software Inc.
> - *Godot* is a trademark of the Godot Foundation.

---

## Documentation / 完整文档

> **[English Documentation](docs/en/README.md)** | **[简体中文文档](docs/zh/README.md)** | **[Architecture Guide](ARCHITECTURE.md)**

| Topic / 主题 | English | 简体中文 |
| :--- | :--- | :--- |
| Getting Started, Sessions & Coordinate Systems | [Getting Started](docs/en/getting-started.md) | [快速开始、会话与坐标系](docs/zh/getting-started.md) |
| Assets, Cooking Lifecycle & Complete Parameters | [Assets & Parameters](docs/en/assets-and-parameters.md) | [资产加载、Cook 与参数系统](docs/zh/assets-and-parameters.md) |
| Inputs & Pluggable Input Adapters (`GridMap`, `NavMesh`, 2D/3D) | [Inputs](docs/en/inputs.md) | [输入系统与可插拔适配器](docs/zh/inputs.md) |
| Outputs: Meshes, Collisions, Instancing, Sockets & Data Assets | [Outputs & Data](docs/en/outputs-meshes-instancing.md) | [输出系统：网格、碰撞、实例化与数据资产](docs/zh/outputs-meshes-instancing.md) |
| Materials, Custom Godot `.gdshader` & Copernicus (COPs) | [Materials, Shaders & COPs](docs/en/materials-shaders-cops.md) | [材质、自定义 `.gdshader` 与 COPs](docs/zh/materials-shaders-cops.md) |
| Sync, Baking, Variant `MeshLibrary`, 3D Handles & Shelf Tools | [Sync, Baking & Shelf](docs/en/sync-baking-handles-shelf.md) | [同步、烘焙、3D 视口手柄与工具架](docs/zh/sync-baking-handles-shelf.md) |
| Complete Attributes & Groups Reference | [Attributes & Groups](docs/en/attributes-and-groups.md) | [属性与分组速查手册](docs/zh/attributes-and-groups.md) |
| Scripting API, Extending & Troubleshooting | [Scripting & Extending](docs/en/scripting-and-extending.md) | [脚本 API、自定义扩展与排错](docs/zh/scripting-and-extending.md) |

---

## Reference Baselines / 参考基线

GodotHAPI's architecture and feature set are built upon and informed by three parallel reference baselines:

- **[GodotHAPI](https://github.com/peterprickarz/hego)** *(MIT License, `Copyright (c) 2025 Peter`)* — Initial C++ GDExtension & GDScript plugin baseline for Godot 4 (original MIT license and copyright notices preserved in [LICENSE](LICENSE)).
- **[Houdini Engine for Unreal v3](https://github.com/sideeffects/HoudiniEngineForUnreal/tree/Houdini22.0-Unreal5.00)** *(SideFX, H22.0 / UE5)* — Reference for decoupled Cookable lifecycle controls, deduplicated batched HAPI IPC, high-throughput C++ geometry/attribute pipelines, and subdomain separation.
- **[Houdini Engine for Unity](https://github.com/sideeffects/HoudiniEngineForUnity/tree/Houdini22.0)** *(SideFX, H22.0)* — Reference for scene-tree workflows, Expanded HDA & Load-from-Memory support, pluggable input/material/collision pipelines, Baking, Sync, and PDG integration.

---

## Key Features

### Direct HDA & BGEO Loading + Cookable Lifecycle
- **Multiple Loading Modes**: Load `.hda`, `.hdalc`, `.hdanc`, `.otl`, `.otllc`, `.otlnc` files, **Expanded HDA directories** (Git-friendly), **Load From Memory** (non-locking on Windows while iterating in Houdini), and multi-sub-asset libraries via `HDAResource` drag-and-drop or direct paths.
- **Direct Geometry Files**: Load and save `.bgeo`, `.bgeo.sc`, and `.geo` files directly on `HoudiniNode3D` via `Sop/file`.
- **Lifecycle Controls**: Hot-reload HDA definitions while preserving parameter presets (`reload_asset`), global **Pause Cooking**, pending task cancellation & active cook interruption (`interrupt_cook`), transform-change debounced cooking, upstream → downstream cascading cooks, and `pre_cook` / `cooked(success)` / `reloaded` signals.

### Complete Parameter System & Native Godot UI
- **Full HAPI Parameter Coverage**: Int/Float (1–4 tuples with logarithmic `exp_edit` & unit suffixes), Toggle, Button, String (1 & multi-component tuples), Choice Dropdowns (Int/String/Mini/Replace & **Toggle multi-select Group/Attribute menus**), ButtonStrip/IconStrip (single & bitmask), Color (RGB/RGBA & **HueCircle** HSV wheel), **MinMax/StartEnd dual-thumb range sliders**, **Angle dial**, **3D Direction sphere + Normalize**, **RGBA Channel Mask**, **Key-Value Dictionary** JSON table, **Multiline `CodeEdit`** (VEX/Python/HScript/GLSL/JSON syntax highlighting + preset menu), **Godot `EditorResourcePicker`** (tag-driven resource refs), File/Geometry/Image/Directory pickers, Operator Path (with SceneTree drag-and-drop), **Interactive Float/Color Ramps** (canvas drag, double-click insert, right-click delete, 7 Houdini interpolation bases), Tabbed `FolderList`, Radio `FolderList`, Collapsible Folders, Label, Separator, and `join_next` horizontal layout.
- **Atomic & Ergonomic Operations**: Single-task batched Ramp updates (`set_ramp_parm`), **Cook on Release** slider/text debouncing, `disabled` / `label_none` / Tooltip support, right-click **Reset to Default** (`revert_parm_to_default`), one-click **Reset Parms** (`revert_all_parms_to_default`), and binary `.tres` preset save/load.

### Debug & Session Sync Tools
- **HIP Debugging**: Save (`SaveHIPFile`) and load (`LoadHIPFile`) Houdini `.hip`/`.hiplc`/`.hipnc` debug scenes directly from Godot, plus one-click **Open Scene in Houdini**.
- **Session Sync & Shared Memory**: One-click **Launch Houdini Session Sync** (`-hess=pipe:` / `-hess=port:` / `-hess=shared:`) with automatic attach, configurable **Shared Memory** buffer size & Ring/Fixed mode (`HAPI_ThriftServerOptions` + `HAPI_SessionInfo`), `cookUsingHoudiniTime` / `syncViewport` toggles, and timeline `get_time` / `set_time` APIs via dedicated `HoudiniSessionSync` subdomain.
- **Editor Tools Menu**: Modular `HoudiniEditorMenu` (`Project -> Tools -> GodotHAPI`) providing Save/Load HIP, Open in Houdini, Launch/Restart/Stop Session Sync, Recook All, Pause Cooking, Cancel Tasks, Bake Selected, and Session Diagnostics.

### One-Click Baking & Inspector Quick Bar
- **Stateless `HoudiniBaker` Service**: Bake any cooked `Outputs` subtree to **Independent Scene Nodes** (preserving transforms & scene ownership), standalone **`PackedScene` (`.tscn`/`.scn`)** with externalized resources, or **Resources Only** (`ArrayMesh`, `MultiMesh`, `Shape3D`, `Material`, `ImageTexture`, `Curve3D`).
- **Replace / Create New & Auto-Bake**: Supports in-place replacement (preserving references), uniquely suffixed creation, optional source `Outputs` removal, **Auto-Bake After Cook** (`Disabled` / `Once` / `Always`), and the `HoudiniNode3D.baked(result)` lifecycle signal.
- **Native Inspector Bar**: `HoudiniInspectorModule` (`EditorInspectorPlugin`) adds a compact **Recook / Reload HDA / Reset Parms / Bake Scene / Bake .tscn / Bake Res** bar directly at the top of the `HoudiniNode3D` Inspector.

### Mesh Output Quality, Colliders, Sockets & Metadata
- **Vertex-Seam Splitting**: C++ `fetch_surfaces` detects `HAPI_ATTROWNER_VERTEX` attributes (`N`, `Cd`, `uv`, `uv2`, `tangentu`/`tangentv`) and performs deduplicated per-vertex seam splitting for sharp normals and UV islands while preserving the zero-overhead point fast path.
- **Primitive Groups, Simple Colliders & Triggers**: `HoudiniSurfaceOutput.get_prim_groups()` / `get_prim_group_membership()` drive built-in `HoudiniCollisionBuilder` rules for Houdini groups (`collision_geo*`, `rendered_collision_geo*`, `collision_geo_simple_box|sphere|capsule`, `collision_geo_convex`, `trigger` -> `Area3D`).
- **Sockets & Node Post-Processing**: `HoudiniSocketOutput` spawns `Marker3D` sockets from `mesh_socket_name` / `godot_mesh_socket` / `godot_is_socket` points; `HoudiniOutputPostProcessor` applies `godot_groups`, `godot_collision_layer` / `godot_collision_mask`, `godot_script`, and `godot_attr_store` / `godot_meta_*` -> `Node.set_meta()`.

### Auto PBR Materials & COPs Textures
- **Automatic Material Translation**: `HoudiniMaterialExtractor` (C++) + `HoudiniPBRMaterialResolver` auto-translate Houdini Principled Shader, OpenGL (`ogl_*`), and Houdini 22.0 Copernicus / MaterialX shaders into Godot `StandardMaterial3D` with embedded textures and per-surface `godot_material_param_*` overrides (for both `StandardMaterial3D` and `ShaderMaterial`).
- **Bidirectional COPs Textures**: `HoudiniCopOutput` (C++) + `HoudiniCopTextureOutput` support extracting COP images (`PNG`, `BMP`, `TGA`, and 32-bit float `RAW_FLOAT32` RGBA) into Godot `Image`/`ImageTexture` and uploading Godot `Image`/`Texture2D` into Houdini COPs (`CreateCOPImage`).

### Pluggable Inputs, Instancing & 3D Viewport Handles
- **Extended Input Adapters**: Priority-ordered `HoudiniInputNodes` adapters cover **HDA-to-HDA direct node links** (zero geometry round-trip), **native cubic Bezier curves** (`set_bezier_curve_from_path_3d`), **`MultiMeshInstance3D`** point clouds, **`TileMapLayer`** 2D tile grids, **`Area3D` BoundingVolume** auto-collection, recursive container subtrees, and reference-point inputs (`import_as_reference`).
- **Instancing Enhancements**: Bulk `MultiMesh.buffer` uploads with `godot_custom_data` (`INSTANCE_CUSTOM`), shared-`Shape3D` per-instance colliders (`godot_multimesh_col_type`), and C++ `HoudiniInstancerExtractor` + `HoudiniPartInstancerOutput` for Houdini Packed Primitives / Part Instancers (`HAPI_PACKEDPRIM_INSTANCING_MODE_HIERARCHY`).
- **3D Viewport Interactive Handles**: C++ `HoudiniHandleQuery` + `HoudiniHandleGizmoModule` (`EditorNode3DGizmoPlugin`) render and drag HDA Transform (`xform`) and Bound (`bound`) handles directly in Godot's 3D viewport, committing updated parameter bindings back to Houdini.

### Unified Sync, Data Asset Output & Shelf Tools
- **NodeSync, GeoSync & Viewport Sync (P2.10)**: `HoudiniViewportSync` (C++) + lightweight `HoudiniSyncNode3D` base with `HoudiniNodeSync` (direct `/obj/...` Houdini node sync without wrapping an HDA, optional bidirectional Godot input push, Live Sync cook-count polling), `HoudiniGeoSync` (direct `.bgeo`/`.bgeo.sc` sync with file-timestamp watching), and the dynamic **"Sync"** dock tab (`HoudiniSyncModule`: Godot ↔ Houdini viewport camera sync & live `/obj` node browser). Both `HoudiniInspectorModule` and `HoudiniEditorMenu` seamlessly cook/sync and bake `HoudiniSyncNode3D` alongside `HoudiniNode3D`.
- **Zero-Boxing C++ Transfer (P2.12)**: `fetch_packed_by_name()` + `GeoCache::attribute_packed()` + `HoudiniSurfaceOutput`/`HoudiniPointOutput.load_attributes_packed()` & `get_attribute_packed()` write directly into Godot's contiguous `PackedVector3Array` / `PackedVector2Array` / `PackedColorArray` / `PackedFloat32Array` / `PackedInt32Array` / `PackedStringArray` buffers (`ptrw()`) and feed `fetch_surfaces.cpp` end-to-end with zero per-vertex `Variant` boxing.
- **Data Asset Output & Shelf Tools (P3.15)**: `HoudiniDataTable` (`Resource`, `.tres` / JSON / CSV export) + pluggable `HoudiniDataOutput` pipeline handler (`godot_data_table` / `godot_data_export_path`) and the dynamic **"Shelf Tools"** dock (`HoudiniShelfToolsModule` + `HoudiniShelfConfig`) with recursive HDA / Expanded HDA discovery, JSON manifests, category/search filtering, and one-click Generator / Modifier application with automatic selected-node Input 0 wiring.

### Godot-Native Superpowers (Beyond Official Unity / UE Plugins)
- **Parameter Snapshots, Seed Randomizer & `AnimationPlayer` Driver**: `HoudiniParmBridge` adds A/B parameter snapshot capture & toggle, one-click **Randomize Seeds** across all `*seed*` parameters, and `HoudiniParmDriver` exposing promoted HDA parameters as real Godot properties (`parm_<name>`) keyframeable in `AnimationPlayer`.
- **Custom Godot `.gdshader` Auto-Binding**: `HoudiniCustomShaderResolver` adapts any user-authored `.gdshader` or `ShaderMaterial` via `godot_shader` / `godot_shader_material` / `godot_shader_param_*` / `godot_shader_tex_*` with automatic uniform introspection and semantic PBR texture/scalar alias matching without mutating disk assets.
- **Incremental Surface Diff & Render Optimization**: `HoudiniMeshOptimizer` hashes surface arrays so unchanged `MeshInstance3D` nodes survive recooks untouched (`incremental_output_diff`), and supports attribute-driven **Auto LOD** (`ImporterMesh.generate_lods`), **Lightmap UV2** (`lightmap_unwrap`), **`OccluderInstance3D`** (`ArrayOccluder3D` / `occluder_geo*`), and visibility ranges.
- **Network Cook Profiler & Incremental Input Hashing**: `HoudiniViewportSync.profile_network()` surfaces Houdini SOP cook counts and upstream dependency IDs inside the Sync tab; `HoudiniInputNodes` hashes scene inputs to skip redundant uploads when unchanged.
- **Variant Matrix Batch Baker & `MeshLibrary` Export**: `HoudiniVariantBaker` expands Cartesian parameter matrices, cooks & bakes every variant to `.tscn`, and packs all variants + collision shapes straight into a Godot `MeshLibrary` for `GridMap`.
- **Extended Godot Ecosystem Inputs**: `HoudiniExtraInputAdapters` also bridges **`GridMap`** (3D voxel cells -> point cloud), **`NavigationRegion3D`** (`NavigationMesh` polygons -> mesh), **`Polygon2D`**, and **`Path2D`** (native Bezier curves).
- **Enhanced 3D Handles, Typed Resource Codegen & Preset Shelf Tools**: `HoudiniHandleGizmoModule` adds zero-lag **Ghost Preview** during drag, **Rotate (`rx/ry/rz`)** rings, **Scale (`sx/sy/sz`)** arms, and `Path3D` <-> curve `coords` sync; `HoudiniDataTable.generate_typed_resource_script()` emits strongly-typed Godot 4 `Resource` `.gd` classes; `HoudiniShelfConfig.save_node_as_shelf_tool()` packs HDA + parameter presets into shareable JSON shelf manifests.

### High-Performance C++ HAPI Core & Pluggable Architecture
- **Batched HAPI IPC**: Deduplicated batch string resolution (`get_strings_batch`), bulk node-level parameter snapshots, tuple-batched parameter writes, cached multi-part geometry & curve reads, $O(N)$ selection splitting, main-thread single-pass mesh extraction, adaptive cook polling, and **0 ObjectDB leaks** on exit.
- **Pluggable Extension Seams**: Priority-ordered registries for Inputs (`HoudiniInputNodes`), Outputs (`HoudiniOutputPipeline`), Materials (`HoudiniMaterialResolver`), Collisions (`HoudiniCollisionBuilder`), Node Post-Processing (`HoudiniOutputPostProcessor`), Parameter Widgets (`HoudiniParmUIBuilder`), and Editor Modules / Dynamic Panel Tabs (`HoudiniEditorModule`). See **[ARCHITECTURE.md](ARCHITECTURE.md)** for full design boundaries.
- **Rich Output Support**: `ArrayMesh` (with LODs, materials, collisions, and in-place resource overwrite), `MultiMeshInstance3D`, spawned scene objects, `Path3D` curves, and **[Terrain3D](https://tokisan.com/terrain3d/)** heightfield & instancer bridging.

---

## Roadmap

| Priority | Module | Status |
| :---: | :--- | :---: |
| **P0.1** | Direct HDA / Expanded / Memory / BGEO Loading & Cookable Lifecycle | Done |
| **P0.2** | Full Parameter System & Native Godot UI Controls | Done |
| **P0.3** | Debug & Session Sync Tools (`Save HIP`, `Open in Houdini`, Shared Memory, Editor Menu) | Done |
| **P0.4** | One-Click Baking (Scene Nodes / `PackedScene` / Resources) & Inspector Bar | Done |
| **P1.5** | Vertex Attribute Splitting (Hard Edges / UV Seams), Simple Colliders, `Area3D` Triggers, Sockets & Metadata | Done |
| **P1.6** | Automatic PBR Materials (Principled / OGL / Copernicus) & COPs Texture Output | Done |
| **P1.7** | Pluggable Input Adapters (HDA-to-HDA, Native Bezier, `TileMapLayer`, `MultiMesh`, BoundingVolume) | Done |
| **P1.8** | Instancing Enhancements (`MultiMesh` `custom_data`, Packed Primitives / Part Instancer) | Done |
| **P1.9** | 3D Viewport Interactive Handles (`EditorNode3DGizmoPlugin`) | Done |
| **P2.10** | Unified Sync (`HoudiniNodeSync`, `HoudiniGeoSync`, Viewport Camera Sync & Scene Browser) | Done |
| **P2.12** | C++ Zero-Boxing `Packed*Array` Attribute & Surface Transfer | Done |
| **P3.15** | Data Asset Output (`HoudiniDataTable` `.tres`/JSON/CSV) & Shelf Tools Dock | Done |
| **P2.11 / P2.13** | PDG / TOPs Pipeline & Editable Nodes Viewport Brush | Planned |
| **P3.14** | KineFX Skeleton & Animation | Planned |

---

## Requirements

- **Houdini 22.0** (verified on **Houdini 22.0.466 / HAPI 9.0**; compatible with 22.0.429+).
  - No license is required to build.
  - Runtime requires an active FX, Core, Indie, or commercial Houdini Engine license (*Houdini Indie requires 22.0.510+*).
- **Godot 4.8+** (verified on Godot `4.8.1-rc`; GDExtension `compatibility_minimum` is `4.4`).
- **Platforms**: Windows x86_64 and Linux x86_64 (*macOS is not supported*).

---

## Quick Start

1. Clone this repository with submodules:
   ```bash
   git clone --recurse-submodules https://github.com/Ayia-Anna/GodotHAPI.git
   ```
2. Copy `demo/addons/godot_hapi` into `<your-project>/addons/godot_hapi` (or open `demo/project.godot` directly to explore the demo).
3. Enable the plugin in **Project Settings -> Plugins**.
4. Set `godot_hapi/houdini_installation_path` in **Project Settings** (or the `HFS` environment variable) to your Houdini 22.0 installation directory.

---

## Building from Source

Only HAPI headers are needed at compile time; `libHAPIL` is loaded dynamically when a Houdini session starts.

### Prerequisites
- **Python 3.8+** with SCons: `python -m pip install 'scons>=4.5,<5'`
- **C++17 compiler**: Visual Studio 2022 (Windows) or GCC 14 (Linux)

### Windows (MSVC)

From a **VS2022 x64 Developer Command Prompt** (or via `vcvarsall.bat x64`):

```cmd
set "HFS=C:\Program Files\Side Effects Software\Houdini 22.0.466"
scons platform=windows target=template_debug -j8
scons platform=windows target=template_release -j8
```

Built DLLs are written to `demo/addons/godot_hapi/bin/`.

### Linux

```bash
python3 -m venv .venv
source .venv/bin/activate
python -m pip install 'scons>=4.5,<5'
export HFS=/opt/hfs22.0
scripts/build.sh linux
```

For header-only builds without a local Houdini installation, run `python scripts/fetch_hapi_headers.py` and set `HFS=$PWD/build/deps/houdini`. See [BUILDING.md](BUILDING.md) for containerised glibc-compatible Linux builds.

---

## Running Tests

Automated headless offline and live Houdini integration tests live in `demo/tests/`:

```powershell
$env:HFS = "C:\Program Files\Side Effects Software\Houdini 22.0.466"
godot --headless --path demo --script res://tests/houdini_lifecycle_test.gd
godot --headless --path demo --script res://tests/houdini_hda_bgeo_live_test.gd
godot --headless --path demo --script res://tests/houdini_parms_p02_test.gd
godot --headless --path demo --script res://tests/houdini_parms_p02_enhanced_test.gd
godot --headless --path demo --script res://tests/houdini_session_sync_p03_test.gd
godot --headless --path demo --script res://tests/houdini_baking_p04_test.gd
godot --headless --path demo --script res://tests/houdini_p1_full_test.gd
godot --headless --path demo --script res://tests/houdini_p2_p3_test.gd
godot --headless --path demo --script res://tests/houdini_supercharged_test.gd
godot --headless --path demo --script res://tests/houdini_concurrency_ipc_delta_test.gd
godot --headless --path demo --script res://tests/houdini_refactor_test.gd
```

Named-pipe session ownership tests can be run via Houdini's Python:
```bash
hython scripts/test_named_pipe_sessions.py --godot /path/to/godot
```

---

## Third-Party Components & License

- **GodotHAPI**: Licensed under the **MIT License** — see [LICENSE](LICENSE).
- **`godot-cpp`**: MIT License ([godot-cpp/LICENSE.md](godot-cpp/LICENSE.md)).
- **`demo/addons/terrain_3d`**: MIT License ([demo/addons/terrain_3d/LICENSE.txt](demo/addons/terrain_3d/LICENSE.txt)).
- **Demo Textures**: CC0 assets from [ambientCG](https://ambientcg.com/) and [FreeStylized](https://freestylized.com/).
