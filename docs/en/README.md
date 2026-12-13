# GodotHAPI Documentation

**English** | [简体中文](../zh/README.md)

Welcome to the **GodotHAPI** manual — an unofficial third-party Houdini Engine (HAPI) plugin for **Godot 4.8+** and **Houdini 22.0+**.

GodotHAPI synthesizes the best patterns of SideFX's [Houdini Engine for Unity](https://www.sidefx.com/docs/houdini/unity/) (scene-tree ergonomics, Expanded HDAs, Baking, Sync, Shelf Tools, Copernicus) and [Houdini Engine for Unreal](https://www.sidefx.com/docs/houdini/unreal/) (high-throughput C++ zero-boxing transfers, decoupled cook lifecycles, attribute-driven overrides, Data Assets), and extends them with **Godot-native workflows** that neither official plugin offers out of the box (direct `.gdshader` auto-binding, `AnimationPlayer` parameter driving, incremental SHA-256 surface diffing, `GridMap` / `MeshLibrary` bidirectional pipelines, and strongly-typed `Resource` code generation).

---

## Documentation Index

| Section | Guide | What You Will Learn |
| :---: | :--- | :--- |
| **1** | [Getting Started, Sessions & Coordinates](getting-started.md) | Installation, `HFS` setup, Named Pipe / TCP / Shared Memory, SessionSync, Save/Load `.hip`, and Godot ↔ Houdini coordinate alignment |
| **2** | [Assets, Cooking & Parameters](assets-and-parameters.md) | `.hda`/`.otl`, Expanded HDAs, Load From Memory, `.bgeo`, cook lifecycle, 25+ native Godot controls, A/B Snapshots, Seed Randomizer, `AnimationPlayer` driving |
| **3** | [Inputs & Pluggable Input Adapters](inputs.md) | HDA-to-HDA links, Mesh/CSG, native Bezier `Path3D`, `MultiMesh`, `GridMap`, `NavigationRegion3D`, `TileMapLayer`, `Polygon2D`, `Path2D`, `Area3D`, `Terrain3D`, incremental hashing |
| **4** | [Outputs: Meshes, Collisions, Instancing & Data](outputs-meshes-instancing.md) | Zero-boxing transfers, vertex-seam splitting, incremental diff, Auto LOD / UV2 / Occluders, collision groups & `Area3D` triggers, `MultiMesh` `custom_data`, Part Instancers, Sockets, `HoudiniDataTable` & typed `.gd` codegen |
| **5** | [Materials, Custom `.gdshader` & Copernicus (COPs)](materials-shaders-cops.md) | Automatic PBR (Principled / OpenGL / Copernicus MaterialX), adapting your own Godot `.gdshader` & `ShaderMaterial`, and bidirectional COPs textures |
| **6** | [Sync, Baking, 3D Handles & Shelf Tools](sync-baking-handles-shelf.md) | `HoudiniNodeSync`, `HoudiniGeoSync`, Viewport Camera Sync, Network Cook Profiler, `HoudiniBaker`, `HoudiniVariantBaker` + `MeshLibrary`, 3D Gizmo Handles (Ghost Preview / Rotate / Scale / Curve), Preset Shelf Tools |
| **7** | [Attributes & Groups Reference](attributes-and-groups.md) | Complete cheat sheet of all `godot_*` attributes, primitive groups, and Unity/Unreal attribute equivalents |
| **8** | [Scripting API, Extending & Troubleshooting](scripting-and-extending.md) | Async `HoudiniTask` programming, `HoudiniAssetAgent`, zero-boxing `get_attribute_packed()`, extending the 7 pluggable seams, and common fixes |

---

## Coming from Unity or Unreal? Concept Mapping

| Houdini Engine for Unity | Houdini Engine for Unreal | GodotHAPI (Godot 4.8+) |
| :--- | :--- | :--- |
| `HEU_HoudiniAssetRoot` | `AHoudiniAssetActor` / `UHoudiniCookable` | `HoudiniNode3D` + `HoudiniAssetAgent` |
| `HEU_NodeSync` / `HEU_GeoSync` | `UHoudiniNodeSyncComponent` | `HoudiniNodeSync` / `HoudiniGeoSync` (`HoudiniSyncNode3D`) |
| Bake to Prefab / GameObject | Bake to Blueprint / Actors / StaticMesh | `HoudiniBaker` (Scene Nodes / `.tscn` `PackedScene` / Resources) + `HoudiniVariantBaker` (`MeshLibrary`) |
| `HEU_InputInterface*` | `UHoudiniInput` | `HoudiniInputNodes` pluggable adapter registry |
| `Material` auto-generation | `MaterialInstance` overrides | `HoudiniPBRMaterialResolver` + `HoudiniCustomShaderResolver` (native `.gdshader`) |
| `HEU_OutputAttributesStore` | `unreal_uproperty_*` | `HoudiniOutputPostProcessor` (`godot_meta_*`, `godot_groups`, `godot_script`, `godot_collision_layer/mask`) |
| `HEU_ShelfTools` | `HoudiniTools` Panel | `HoudiniShelfToolsModule` (Preset-packed JSON Shelf Dock) |
| Unity `Terrain` | Unreal `Landscape` | `Terrain3D` heightfield & instancer bridge |
| Unity `Tilemap` | — | `TileMapLayer` (2D) + `GridMap` (3D Voxel) |
| — | Unreal `DataTable` / `DataAsset` | `HoudiniDataTable` (`.tres` / JSON / CSV) + Typed `.gd` `Resource` codegen |

---

## Architecture & Source Reference

- [Project README](../../README.md) — Overview, requirements, building from source, and test commands.
- [Architecture Guide](../../ARCHITECTURE.md) — Layered C++/GDScript boundaries, the 7 pluggable extension seams, and threading/memory invariants.
