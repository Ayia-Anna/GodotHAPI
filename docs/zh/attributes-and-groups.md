# 属性与分组速查手册

[English](../en/attributes-and-groups.md) | **简体中文** | [文档首页](README.md)

本页汇总 **GodotHAPI** 识别的全部 Houdini 专用属性与 Primitive 分组，方便 TA 在编写 VEX / HDA 时一页速查。

---

## 1. 网格拆分、存储模式与渲染优化

| 属性名 | 层级（Owner） | 类型 | 说明 |
| :--- | :---: | :---: | :--- |
| `godot_mesh_instance` | Prim | `string` | 将几何体拆分为独立 `MeshInstance3D`（支持 `/` 层级路径如 `Prop/Roof`） |
| `godot_storage_mode` | Prim / Detail | `int` | `0`=仅场景实例；`1`=仅保存 `.res`；`2`=保存 `.res` 并在场景实例化 |
| `godot_resource_save_path` | Prim / Detail | `string` | `godot_storage_mode > 0` 时的目标 `res://...` 路径 |
| `godot_lod` | Prim | `float` | 显式 Godot LOD 屏幕距离阈值（`0.0` 为基础面，`> 0.0` 为各级 LOD） |
| `godot_auto_lod` | Prim / Detail | `int` | `1` = 自动调用 Godot `ImporterMesh.generate_lods()` 生成硬件 LOD |
| `godot_lod_merge_angle` | Prim / Detail | `float` | 自动 LOD 法线合并角（度，默认 `60.0`） |
| `godot_lod_split_angle` | Prim / Detail | `float` | 自动 LOD 法线分裂角（度，默认 `25.0`） |
| `godot_generate_uv2` | Prim / Detail | `int` | `1` = 自动执行 `ArrayMesh.lightmap_unwrap()` 并设置 `GI_MODE_STATIC` |
| `godot_uv2_texel_size` | Prim / Detail | `float` | Lightmap UV2 纹素尺寸（默认 `0.2`） |
| `godot_generate_occluder` | Prim / Detail | `int` | `1` = 生成 `ArrayOccluder3D` + `OccluderInstance3D` 子节点 |
| `godot_visibility_range_begin` | Prim / Detail | `float` | 设置 `GeometryInstance3D.visibility_range_begin` |
| `godot_visibility_range_end` | Prim / Detail | `float` | 设置 `GeometryInstance3D.visibility_range_end` |

---

## 2. 材质与自定义 `.gdshader` 绑定

| 属性名 | 层级（Owner） | 类型 | 说明 |
| :--- | :---: | :---: | :--- |
| `godot_material` | Prim | `string` | Godot `Material`、`ShaderMaterial` 或 `.gdshader` 路径（同时按材质拆面） |
| `godot_shader` | Prim / Detail | `string` | 用户自定义 `.gdshader` 或 `Shader` 资源路径 |
| `godot_shader_material` | Prim / Detail | `string` | 用户自定义 `ShaderMaterial` `.tres` 模板路径（按面安全复制，不污染原资产） |
| `godot_shader_param_<name>` | Prim | `float`/`int`/`vec*`/`string` | 精确设置自定义 Shader 的 `uniform <name>` |
| `godot_shader_tex_<name>` | Prim | `string` | 加载 `res://` 贴图并绑定到 `uniform sampler2D <name>` |
| `godot_material_param_<name>` | Prim | `float`/`int`/`vec*`/`string` | 覆写 `StandardMaterial3D` 属性或 `ShaderMaterial` `uniform <name>` |

---

## 3. 碰撞体、Trigger 与遮挡体分组

| 属性 / 分组 | 层级（Owner） | 类型 | 说明 |
| :--- | :---: | :---: | :--- |
| `godot_col_type` | Prim / Detail | `int` | `0`=无、`1`=多凸包、`2`=单凸包、`3`=Trimesh、`4`=Box、`5`=Sphere、`6`=Capsule、`7`=Trigger Box（`Area3D`）、`8`=Trigger Convex（`Area3D`） |
| `godot_col_trigger` | Prim / Detail | `int` | `1` = 生成 `Area3D` 触发器而非 `StaticBody3D` |
| `godot_col_invisible` | Prim / Detail | `int` | `1` = 生成碰撞后隐藏原可视化网格 |
| `godot_col_decomp_settings` | Prim / Detail | `dict` | 凸包分解参数字典 |
| `collision_geo*` | Prim Group | 分组 | 隐藏可视网格的碰撞体（支持 `_simple_box`/`_simple_sphere`/`_simple_capsule`/`_convex`/`_trimesh`） |
| `rendered_collision_geo*` | Prim Group | 分组 | 保留可视网格显示的碰撞体 |
| `trigger` / `collision_geo_trigger*` | Prim Group | 分组 | 生成 `Area3D` 触发区 |
| `occluder_geo*` / `rendered_occluder_geo*` | Prim Group | 分组 | 生成 `OccluderInstance3D`（`occluder_geo*` 自动隐藏可视化网格） |

---

## 4. 实例化、对象生成、Socket 与数据资产

| 属性名 | 层级（Owner） | 类型 | 说明 |
| :--- | :---: | :---: | :--- |
| `P`, `N`, `up`, `orient`, `scale`, `pscale`, `Cd` | Point | 标准属性 | 位置、朝向、缩放与颜色 |
| `godot_mesh_path` / `godot_multimesh` | Point | `string` | `HoudiniMultiMeshOutput` 引用的 `res://` `Mesh` 路径 |
| `godot_custom_data` | Point | `vec4`/`vec3`/`float` | 写入 `MultiMesh` `INSTANCE_CUSTOM`（自动开启 `use_custom_data`） |
| `godot_multimesh_col_type` | Point / Detail | `int` | 在单个 `StaticBody3D` 下为所有实例生成共享 `Shape3D` 的碰撞体 |
| `godot_node_path` / `godot_spawn` | Point | `string`/`int` | 通过 `HoudiniObjectOutput` 实例化 `.tscn` 场景或节点 |
| `mesh_socket_name` / `godot_mesh_socket` / `godot_is_socket` | Point | `string`/`int` | 通过 `HoudiniSocketOutput` 生成带朝向的 `Marker3D` Socket |
| `godot_data_table` | Point / Prim / Detail | `string` | 触发 `HoudiniDataOutput` 生成对应名称的 `HoudiniDataTable` |
| `godot_data_export_path` | Detail | `string` | 自动落盘路径（支持 `.tres` / `.json` / `.csv`） |

---

## 5. 节点后处理与元数据持久化（`HoudiniOutputPostProcessor`）

| 属性名 | 层级（Owner） | 类型 | 说明 |
| :--- | :---: | :---: | :--- |
| `godot_groups` | Prim / Point / Detail | `string` | 添加 Godot 节点分组（逗号/分号/空格分隔） |
| `godot_collision_layer` | Prim / Detail | `int` | 物理碰撞层位掩码 |
| `godot_collision_mask` | Prim / Detail | `int` | 物理碰撞检测掩码 |
| `godot_script` | Prim / Point / Detail | `string` | 为节点挂载指定 `res://` GDScript 脚本 |
| `godot_attr_store` | Prim / Point / Detail | `string`/`dict` | 将字典或指定属性列表持久化到 `Node.set_meta()` |
| `godot_meta_<key>` | Prim / Point | 任意类型 | 自动写入 `node.set_meta("<key>", value)` |

---

## 6. 从 Godot 发送至 Houdini 的输入属性

| 属性名 | 输入来源 | 说明 |
| :--- | :--- | :--- |
| `_godot_node_path` | 全部输入 | 源 Godot 节点路径 |
| `godot_reference_path` | 参考点模式 | 开启 `import_as_reference = true` 时携带的网格 `resource_path` 或节点名 |
| `cell_item`, `cell_orientation`, `cell_coord`, `item_name` | `GridMap` | 3D 体素格元数据与 `MeshLibrary` 条目名 |
| `tile_source_id`, `tile_alt_id`, `tile_atlas`, `tile_cell` | `TileMapLayer` | 2D 瓦片元数据 |
| `tilt` | `Path3D`（原生 Bezier） | `Curve3D` 逐点倾斜角 |

---

[← 同步、烘焙、手柄与工具架](sync-baking-handles-shelf.md) | [文档首页](README.md) | [下一章：脚本 API、扩展与排错 →](scripting-and-extending.md)
