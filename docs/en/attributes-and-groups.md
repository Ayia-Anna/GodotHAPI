# Complete Attributes & Groups Reference

**English** | [简体中文](../zh/attributes-and-groups.md) | [Docs Home](README.md)

The single-page reference for every special Houdini attribute and primitive group recognized by **GodotHAPI**.

---

## 1. Mesh Splitting, Storage & Render Optimization

| Attribute | Owner | Type | Description |
| :--- | :---: | :---: | :--- |
| `godot_mesh_instance` | Prim | `string` | Splits geometry into separate `MeshInstance3D` nodes (supports `/` paths, e.g. `Prop/Roof`) |
| `godot_storage_mode` | Prim / Detail | `int` | `0` = Scene instance only; `1` = Save `.res` only; `2` = Save `.res` & instance in scene |
| `godot_resource_save_path` | Prim / Detail | `string` | Destination `res://...` path when `godot_storage_mode > 0` |
| `godot_lod` | Prim | `float` | Explicit Godot LOD screen-space distance (`0.0` = base mesh; `> 0.0` = LOD threshold) |
| `godot_auto_lod` | Prim / Detail | `int` | `1` = Auto-generate hardware LODs via Godot `ImporterMesh.generate_lods()` |
| `godot_lod_merge_angle` | Prim / Detail | `float` | Auto LOD normal merge angle in degrees (default `60.0`) |
| `godot_lod_split_angle` | Prim / Detail | `float` | Auto LOD normal split angle in degrees (default `25.0`) |
| `godot_generate_uv2` | Prim / Detail | `int` | `1` = Run `ArrayMesh.lightmap_unwrap()` and set `GI_MODE_STATIC` |
| `godot_uv2_texel_size` | Prim / Detail | `float` | Lightmap UV2 texel size (default `0.2`) |
| `godot_generate_occluder` | Prim / Detail | `int` | `1` = Build `ArrayOccluder3D` + `OccluderInstance3D` child |
| `godot_visibility_range_begin` | Prim / Detail | `float` | Sets `GeometryInstance3D.visibility_range_begin` |
| `godot_visibility_range_end` | Prim / Detail | `float` | Sets `GeometryInstance3D.visibility_range_end` |

---

## 2. Materials & Custom `.gdshader` Binding

| Attribute | Owner | Type | Description |
| :--- | :---: | :---: | :--- |
| `godot_material` | Prim | `string` | Path to a Godot `Material`, `ShaderMaterial`, or `.gdshader` (also splits mesh surfaces) |
| `godot_shader` | Prim / Detail | `string` | Path to a user-authored `.gdshader` or `Shader` resource |
| `godot_shader_material` | Prim / Detail | `string` | Path to a user-authored `ShaderMaterial` `.tres` template (duplicated safely per surface) |
| `godot_shader_param_<name>` | Prim | `float`/`int`/`vec*`/`string` | Sets custom `uniform <name>` on the surface's `ShaderMaterial` |
| `godot_shader_tex_<name>` | Prim | `string` | Loads a Godot `Texture2D` from `res://` and assigns it to `uniform sampler2D <name>` |
| `godot_material_param_<name>` | Prim | `float`/`int`/`vec*`/`string` | Overrides property `<name>` on `StandardMaterial3D` OR `uniform <name>` on `ShaderMaterial` |

---

## 3. Collisions, Triggers & Occluder Primitive Groups

| Attribute / Group | Owner | Type | Description |
| :--- | :---: | :---: | :--- |
| `godot_col_type` | Prim / Detail | `int` | `0`=None, `1`=Multiple Convex, `2`=Convex, `3`=Trimesh, `4`=Simple Box, `5`=Simple Sphere, `6`=Simple Capsule, `7`=Trigger Box (`Area3D`), `8`=Trigger Convex (`Area3D`) |
| `godot_col_trigger` | Prim / Detail | `int` | `1` = Generate `Area3D` instead of `StaticBody3D` |
| `godot_col_invisible` | Prim / Detail | `int` | `1` = Hide the visual `MeshInstance3D` after generating its collider |
| `godot_col_decomp_settings` | Prim / Detail | `dict` | Convex decomposition settings dictionary |
| `collision_geo*` | Prim Group | Group | Non-rendered collider (`_simple_box`, `_simple_sphere`, `_simple_capsule`, `_convex`, `_trimesh`) |
| `rendered_collision_geo*` | Prim Group | Group | Rendered collider keeping the visual mesh visible |
| `trigger` / `collision_geo_trigger*` | Prim Group | Group | Generates an `Area3D` trigger volume |
| `occluder_geo*` / `rendered_occluder_geo*` | Prim Group | Group | Generates an `OccluderInstance3D` (`occluder_geo*` hides visual mesh) |

---

## 4. Instancing, Object Spawning, Sockets & Data Assets

| Attribute | Owner | Type | Description |
| :--- | :---: | :---: | :--- |
| `P`, `N`, `up`, `orient`, `scale`, `pscale`, `Cd` | Point | Standard | Position, orientation, scale, and vertex/instance color |
| `godot_mesh_path` / `godot_multimesh` | Point | `string` | `res://` `Mesh` path for `HoudiniMultiMeshOutput` |
| `godot_custom_data` | Point | `vec4`/`vec3`/`float` | Writes to `MultiMesh` `INSTANCE_CUSTOM` (`use_custom_data = true`) |
| `godot_multimesh_col_type` | Point / Detail | `int` | Generates per-instance `CollisionShape3D`s sharing a single `Shape3D` under one `StaticBody3D` |
| `godot_node_path` / `godot_spawn` | Point | `string`/`int` | Spawns `.tscn` scenes or Godot nodes via `HoudiniObjectOutput` |
| `mesh_socket_name` / `godot_mesh_socket` / `godot_is_socket` | Point | `string`/`int` | Spawns oriented `Marker3D` sockets via `HoudiniSocketOutput` |
| `godot_data_table` | Point / Prim / Detail | `string` | Table name triggering `HoudiniDataOutput` -> `HoudiniDataTable` |
| `godot_data_export_path` | Detail | `string` | Auto-export destination (`.tres`, `.json`, or `.csv`) |

---

## 5. Node Post-Processing & Metadata (`HoudiniOutputPostProcessor`)

| Attribute | Owner | Type | Description |
| :--- | :---: | :---: | :--- |
| `godot_groups` | Prim / Point / Detail | `string` | Adds node to Godot groups (comma/semicolon/space separated) |
| `godot_collision_layer` | Prim / Detail | `int` | Bitmask assigned to child `StaticBody3D` / `Area3D` `collision_layer` |
| `godot_collision_mask` | Prim / Detail | `int` | Bitmask assigned to child `StaticBody3D` / `Area3D` `collision_mask` |
| `godot_script` | Prim / Point / Detail | `string` | `res://` path to a GDScript attached via `set_script()` |
| `godot_attr_store` | Prim / Point / Detail | `string`/`dict` | Persists metadata dictionary or attribute list onto `Node.set_meta()` |
| `godot_meta_<key>` | Prim / Point | Any | Automatically stored on the Godot node as `node.set_meta("<key>", value)` |

---

## 6. Attributes Sent *From* Godot *To* Houdini (Inputs)

| Attribute | Input Type | Description |
| :--- | :--- | :--- |
| `_godot_node_path` | All Inputs | Source Godot scene node path |
| `godot_reference_path` | Reference Point mode | Source mesh `resource_path` or node name when `import_as_reference = true` |
| `cell_item`, `cell_orientation`, `cell_coord`, `item_name` | `GridMap` | 3D voxel cell metadata & `MeshLibrary` item name |
| `tile_source_id`, `tile_alt_id`, `tile_atlas`, `tile_cell` | `TileMapLayer` | 2D tile metadata |
| `tilt` | `Path3D` (Native Bezier) | `Curve3D` per-point tilt angle |

---

[← Sync, Baking, Handles & Shelf](sync-baking-handles-shelf.md) | [Docs Home](README.md) | [Next: Scripting API & Extending →](scripting-and-extending.md)
