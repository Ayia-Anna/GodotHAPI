# Inputs & Pluggable Input Adapters

**English** | [简体中文](../zh/inputs.md) | [Docs Home](README.md)

---

## 1. How Inputs Work

GodotHAPI uses a **priority-ordered pluggable adapter registry** (`HoudiniInputNodes`) inspired by Unity's `HEU_InputInterface` combined with Unreal's per-input `settings` dictionary. Any Godot scene node wired into an HDA input slot (or `HoudiniNodeSync.push_inputs`) is automatically matched to the highest-priority adapter.

Multiple Godot nodes wired into the same input slot are automatically merged in Houdini via `HoudiniMergeNode`.

### Incremental Input Content Hashing

Before uploading any scene node to Houdini, `HoudiniInputNodes.compute_input_signature()` hashes the node's world transform, geometry/curve/cell state, and input `settings`. If the existing `HoudiniBaseNode` is still valid and the signature matches, **GodotHAPI skips the redundant HAPI upload completely** — dramatically accelerating Live Sync and multi-input recooks. Set `settings["incremental_hash"] = false` to force re-upload.

---

## 2. Built-in Input Adapters

| Priority | Adapter ID | Godot Node Type | Sent to Houdini As | Key `settings` Options |
| :---: | :--- | :--- | :--- | :--- |
| **110** | `hda_direct_link` | `HoudiniNode3D` | **Direct Houdini node ID link** (zero geometry round-trip!) | — |
| **100** | `path_3d` | `Path3D` | Native cubic **Bezier Curve** (`in`/`out`/`tilt`/`closed`) or 1m resampled polyline | `native_bezier` (default `true`) |
| **90** | `mesh_instance_3d` | `MeshInstance3D` | Triangulated mesh (`P`, `N`, `uv`, `uv2`, `Cd`, surface materials) or Reference point | `keep_world_transform`, `import_as_reference` |
| **85** | `multimesh_instance_3d` | `MultiMeshInstance3D` | Point cloud (`P`, `orient`, `scale`, `Cd`, `godot_custom_data`) | `keep_world_transform` |
| **82** | `grid_map` | `GridMap` | **3D Voxel point cloud** (`P`, `orient`, `cell_item`, `cell_orientation`, `cell_coord`, `item_name`) | `keep_world_transform` |
| **80** | `csg_shape_3d` | `CSGShape3D` / `CSGCombiner3D` | Baked boolean mesh (ideal for fast greyboxing!) | `keep_world_transform` |
| **78** | `navigation_region_3d` | `NavigationRegion3D` | Walkable `NavigationMesh` polygons as Houdini mesh | `keep_world_transform` |
| **75** | `tile_map_layer` | `TileMapLayer` | **2D Tile point cloud** (`P`, `tile_source_id`, `tile_alt_id`, `tile_atlas`, `tile_cell`) | `plane` (`"xz"`/`"xy"`), `tile_scale` (default `0.01`) |
| **72** | `polygon_2d` | `Polygon2D` | Closed 3D curve on XZ or XY plane | `plane`, `scale_2d` (default `0.01`) |
| **70** | `path_2d` | `Path2D` | Native cubic Bezier curve preserving `Curve2D` `in`/`out` handles | `plane`, `scale_2d` (default `0.01`) |
| **70** | `terrain_3d` | `Terrain3D` | Houdini HeightField layers (`height`, control/color masks) | Terrain region bounds |
| **65** | `area_3d_bounding_volume` | `Area3D` | Auto-collects all overlapping `MeshInstance3D`s inside the `Area3D`'s world AABB (falls back to volume box) | `import_as_reference` |
| **50** | `recursive_container` | `Node3D` container | Recursively merges all descendant `MeshInstance3D`s | `import_as_reference` |

---

## 3. Highlights for Godot-Native Workflows

### HDA-to-HDA Direct Linking
Wire one `HoudiniNode3D` directly into another `HoudiniNode3D`'s input slot. Instead of baking mesh data to Godot and re-uploading it, GodotHAPI connects the upstream Houdini `node_id` directly inside HAPI — zero serialization overhead, preserving every Houdini attribute, group, and volume.

### `GridMap` 3D Voxel Greyboxing -> Houdini
Block out dungeons, buildings, or cliffs rapidly with Godot's `GridMap` and feed the `GridMap` into an HDA. Houdini receives every occupied cell's world center `P`, orthogonal rotation quaternion `orient`, `cell_item` ID, `cell_coord`, and `item_name` (from the `MeshLibrary`). Pair this with [`HoudiniVariantBaker`](sync-baking-handles-shelf.md#3-variant-matrix-batch-baker--meshlibrary-export) for a full bidirectional `GridMap` <-> Houdini loop.

### `NavigationRegion3D`, `Polygon2D`, `Path2D` & `CSGCombiner3D`
- Use `NavigationRegion3D` to feed walkable navmesh bounds into Houdini for procedural prop avoidance, road networks, or cover placement.
- Use `CSGCombiner3D` boolean shapes as ultra-light live greybox inputs.
- Use `Polygon2D` and `Path2D` for 2D/2.5D level layouts mapped cleanly onto Houdini's XZ or XY plane.

### Reference Point Mode (`import_as_reference = true`)
When you only need transforms and asset paths (not heavy triangle meshes), enable `import_as_reference = true` on `MeshInstance3D`, `Area3D`, or container inputs. GodotHAPI uploads lightweight points carrying `P`, `orient`, `scale`, and `godot_reference_path`.

---

## 4. Registering Your Own Custom Input Adapter

Plug any custom Godot node type into the input pipeline without editing plugin files:

```gdscript
HoudiniInputNodes.register_adapter(
	"my_spline_barrier",
	95,
	func(n: Node) -> bool: return n is MyBarrierNode,
	func(host: Node, existing: Variant, input: Node, _path: Variant, _attrs: Array, _settings: Dictionary) -> Variant:
		var pt_node: HoudiniInputNode = existing if existing is HoudiniInputNode else HoudiniInputNode.new()
		await HoudiniNodeUtil.await_task(host, pt_node.instantiate())
		await HoudiniNodeUtil.await_task(host, pt_node.set_geo_from_points(input.get_posts(), {"pscale": input.get_radii()}, true))
		return pt_node
)
```

---

[← Assets & Parameters](assets-and-parameters.md) | [Docs Home](README.md) | [Next: Outputs, Meshes, Instancing & Data →](outputs-meshes-instancing.md)
