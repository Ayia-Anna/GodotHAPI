# Outputs: Meshes, Collisions, Instancing, Curves, Terrain & Data Assets

**English** | [简体中文](../zh/outputs-meshes-instancing.md) | [Docs Home](README.md)

---

## 1. Pluggable Output Pipeline (`HEGoOutputPipeline`)

After a cook or sync finishes, `HEGoOutputPipeline` inspects `get_output_summary()` and runs only the output handlers whose required data actually exists (skipping irrelevant handlers in `< 0.01 ms`):

| Priority | Handler ID | Class | Produces |
| :---: | :--- | :--- | :--- |
| **100** | `mesh` | `HEGoMeshOutput` | `MeshInstance3D` (`ArrayMesh`), LODs, Materials, Colliders, Occluders |
| **90** | `multimesh` | `HEGoMultiMeshOutput` | `MultiMeshInstance3D` (bulk `buffer` upload, `Cd`, `custom_data`, shared-shape colliders) |
| **85** | `part_instancer` | `HEGoPartInstancerOutput` | `MultiMeshInstance3D` from Houdini Packed Primitives (`Sop/copytopoints` `pack=1`) |
| **80** | `object` | `HEGoObjectOutput` | Spawned `.tscn` scene instances & `Node3D`s |
| **70** | `terrain3d` | `HEGoTerrain3DOutput` | `Terrain3D` height/control/color maps |
| **60** | `terrain3d_instancer` | `HEGoTerrain3DInstancer` | `Terrain3D` foliage/prop instances |
| **50** | `curve` | `HEGoCurveOutput` | `Path3D` (`Curve3D`) |
| **45** | `sockets` | `HEGoSocketOutput` | `Marker3D` attachment sockets |
| **35** | `data_table` | `HEGoDataOutput` | `HEGoDataTable` (`.tres` / JSON / CSV) |

---

## 2. High-Performance Mesh Output

### Zero-Boxing C++ Transfer & Vertex-Seam Splitting
- **Zero-Boxing `Packed*Array` Fast Path**: `P`, `N`, `uv`, `uv2`, `Cd`, `tangentu`, and `tangentv` flow directly from HAPI into Godot's contiguous `Packed*Array` buffers (`ptrw()`) with zero per-vertex `Variant` boxing.
- **Exact Vertex-Seam Splitting**: Whenever Houdini writes `HAPI_ATTROWNER_VERTEX` attributes (hard-edge normals, UV/UV2 islands, per-corner vertex colors, tangents), C++ automatically splits shared corners along attribute seams while welding identical corners. Meshes without vertex attributes stay on the zero-overhead point fast path.
- **Multi-Surface & Multi-Mesh Splitting**: Split geometry into separate `MeshInstance3D` nodes with primitive attribute `hego_mesh_instance` (supports `/` hierarchy paths like `Buildings/Roof`) and into multiple surfaces per mesh with `hego_material`.

### Incremental Surface Diff (`incremental_output_diff = true`)
Enabled by default on `HEGoNode3D` and `HEGoSyncNode3D`:
- `HEGoMeshOptimizer.compute_surfaces_signature()` hashes each mesh's geometry buffers and metadata (SHA-256).
- On recook, **unchanged `MeshInstance3D` nodes are preserved in place** (keeping their exact `Node` identity, `ArrayMesh`, colliders, and external scene references) while `context.prune_untouched()` removes only stale nodes.

### Automatic Godot Render Optimization (`HEGoMeshOptimizer`)
Drive Godot 4's native render optimizations directly via Houdini attributes:
- **Auto LOD Generation** (`i@hego_auto_lod = 1`): Generates hardware Mesh LODs automatically via Godot's `ImporterMesh.generate_lods()` (tunable with `f@hego_lod_merge_angle` / `f@hego_lod_split_angle`), or provide explicit Houdini LODs via `f@hego_lod`.
- **Lightmap UV2 Unwrap** (`i@hego_generate_uv2 = 1`): Runs `ArrayMesh.lightmap_unwrap()` (`f@hego_uv2_texel_size`, default `0.2`) and sets `GI_MODE_STATIC`.
- **Occlusion Culling** (`i@hego_generate_occluder = 1` or primitive group `occluder_geo*` / `rendered_occluder_geo*`): Builds a native `ArrayOccluder3D` + `OccluderInstance3D`.
- **Visibility Ranges**: `f@hego_visibility_range_begin` and `f@hego_visibility_range_end`.

---

## 3. Collisions, Triggers, Sockets & Node Post-Processing

### Collision Primitives & `Area3D` Triggers (`HEGoCollisionBuilder`)
Use either `i@hego_col_type` or standard Houdini primitive groups:

| Houdini Primitive Group | Resulting Godot Node & Shape | Visual Mesh Visible? |
| :--- | :--- | :---: |
| `collision_geo` / `collision_geo_trimesh` | `StaticBody3D` + `ConcavePolygonShape3D` | Hidden |
| `rendered_collision_geo` | `StaticBody3D` + `ConcavePolygonShape3D` | Visible |
| `collision_geo_convex` / `rendered_collision_geo_convex` | `StaticBody3D` + `ConvexPolygonShape3D` | Hidden / Visible |
| `collision_geo_simple_box` / `rendered_collision_geo_simple_box` | `StaticBody3D` + `BoxShape3D` | Hidden / Visible |
| `collision_geo_simple_sphere` / `rendered_collision_geo_simple_sphere` | `StaticBody3D` + `SphereShape3D` | Hidden / Visible |
| `collision_geo_simple_capsule` / `rendered_collision_geo_simple_capsule` | `StaticBody3D` + `CapsuleShape3D` | Hidden / Visible |
| `trigger` / `collision_geo_trigger*` (or `i@hego_col_trigger = 1`) | **`Area3D`** + Box/Convex collider | Hidden (unless `rendered_*`) |

### `Marker3D` Sockets (`HEGoSocketOutput`)
Add points with `s@mesh_socket_name` (or `s@hego_mesh_socket` / `i@hego_is_socket = 1`) plus optional `orient` / `N` / `up` / `scale` to spawn oriented `Marker3D` nodes under `Outputs/` with `hego_socket_name` metadata.

### Node Post-Processing (`HEGoOutputPostProcessor`)
Automatically applied to spawned meshes, MultiMeshes, and sockets:
- `s@hego_groups`: Comma/semicolon/space-separated Godot node groups (`Node.add_to_group()`).
- `i@hego_collision_layer` / `i@hego_collision_mask`: Applied to generated `StaticBody3D` / `Area3D` physics bodies.
- `s@hego_script`: Attaches a custom `.gd` script (`Node.set_script()`).
- `s@hego_attr_store` + any `hego_meta_*` attribute: Persisted directly onto `Node.set_meta()` for runtime gameplay queries.

---

## 4. Instancing: `MultiMesh` & Packed Primitives

- **`MultiMeshInstance3D` (`HEGoMultiMeshOutput`)**: Uses a single bulk `MultiMesh.buffer` upload (10× faster for 10k+ instances). Supports `P`, `orient` / `N` + `up`, `scale` / `pscale`, `Cd` (`use_colors`), **`hego_custom_data`** (`Color`/`Vector4`/`float` -> `INSTANCE_CUSTOM` in shaders!), and **`i@hego_multimesh_col_type`** (generates per-instance `CollisionShape3D`s under a single `StaticBody3D` sharing one `Shape3D` resource).
- **Packed Primitives / Part Instancers (`HEGoPartInstancerOutput`)**: Enable `HEGoInstancerExtractor.set_hierarchy_instancing(true)` to extract `Sop/copytopoints` (`pack = 1`) packed geometry directly into `MultiMeshInstance3D` without flattening polygons.

---

## 5. Data Asset Output & Typed `.gd` Resource Codegen (`HEGoDataTable`)

Tag point, primitive, or detail attributes with `s@hego_data_table = "LootTable"` (and optionally `s@hego_data_export_path = "res://data/loot.tres"` / `.json` / `.csv`). `HEGoDataOutput` extracts every column via C++ zero-boxing `load_attributes_packed()`, stores the `HEGoDataTable` in `host.get_meta(&"hego_data_tables")`, and writes `.tres`, `.json`, or `.csv` automatically.

### Generate a Strongly-Typed Godot 4 `Resource` Class
Unlike Unreal's C++ `USTRUCT` boilerplate, `HEGoDataTable` can generate a ready-to-use typed GDScript `Resource` directly from your Houdini schema:
```gdscript
var table: HEGoDataTable = hda.get_meta(&"hego_data_tables")["LootTable"]
table.generate_typed_resource_script("LootRowResource", "res://data/loot_row_resource.gd")
# Generates @tool class_name LootRowResource extends Resource with typed @export fields & from_table()!
```

---

[← Inputs & Adapters](inputs.md) | [Docs Home](README.md) | [Next: Materials, Custom Shaders & COPs →](materials-shaders-cops.md)
