# 输出系统：网格、碰撞、实例化、曲线、地形与数据资产

[English](../en/outputs-meshes-instancing.md) | **简体中文** | [文档首页](README.md)

---

## 1. 可插拔输出管线（`HoudiniOutputPipeline`）

每次 Cook 或 Sync 完成后，`HoudiniOutputPipeline` 先读取 `get_output_summary()`，仅执行确实存在数据的输出处理器（无相关数据的处理器跳过耗时 `< 0.01 ms`）：

| 优先级 | 处理器 ID | 类名 | 生成的 Godot 内容 |
| :---: | :--- | :--- | :--- |
| **100** | `mesh` | `HoudiniMeshOutput` | `MeshInstance3D`（`ArrayMesh`）、LOD、材质、碰撞体、遮挡体 |
| **90** | `multimesh` | `HoudiniMultiMeshOutput` | `MultiMeshInstance3D`（单次 `buffer` 批量上传、`Cd`、`custom_data`、共享形状碰撞） |
| **85** | `part_instancer` | `HoudiniPartInstancerOutput` | Houdini Packed Primitives（`Sop/copytopoints` `pack=1`）直出 `MultiMeshInstance3D` |
| **80** | `object` | `HoudiniObjectOutput` | 实例化 `.tscn` 场景或 Godot 节点 |
| **70** | `terrain3d` | `HoudiniTerrain3DOutput` | `Terrain3D` 高度图 / 控制图 / 颜色图 |
| **60** | `terrain3d_instancer` | `HoudiniTerrain3DInstancer` | `Terrain3D` 植被/道具实例 |
| **50** | `curve` | `HoudiniCurveOutput` | `Path3D`（`Curve3D`） |
| **45** | `sockets` | `HoudiniSocketOutput` | `Marker3D` 挂载点 Socket |
| **35** | `data_table` | `HoudiniDataOutput` | `HoudiniDataTable` 数据资产（`.tres` / JSON / CSV） |

---

## 2. 高性能网格输出

### C++ 零装箱传输与 Vertex 接缝拆点
- **零装箱 `Packed*Array` 通道**：`P`、`N`、`uv`、`uv2`、`Cd`、`tangentu`、`tangentv` 直接从 HAPI 写入 Godot 连续内存的 `Packed*Array`（`ptrw()`），消除逐顶点 `Variant` 装箱与额外拷贝。
- **精确 Vertex 接缝拆点**：只要 Houdini 几何体存在 `HAPI_ATTROWNER_VERTEX` 级属性（硬边法线、UV/UV2 接缝、顶点色、切线），C++ 自动按属性差异拆分共享顶点，同时焊接属性相同的角点；无顶点属性时自动走零开销点快速路径。
- **多网格与多表面分组**：通过 Primitive 属性 `godot_mesh_instance` 拆分独立 `MeshInstance3D`（支持 `/` 层级路径如 `Buildings/Roof`），通过 `godot_material` 拆分多表面。

### 增量表面 Diff（`incremental_output_diff = true`）
在 `HoudiniNode3D` 与 `HoudiniSyncNode3D` 上默认开启：
- `HoudiniMeshOptimizer.compute_surfaces_signature()` 对每个网格的几何缓冲与元数据计算 SHA-256 哈希。
- 重 Cook 时，**未发生变化的 `MeshInstance3D` 会原地保留**（节点实例 ID、`ArrayMesh`、碰撞体与场景引用全部保持不变），仅重建变动部分并通过 `context.prune_untouched()` 清理失效节点。

### 自动 Godot 渲染优化（`HoudiniMeshOptimizer`）
在 Houdini 中通过属性直接驱动 Godot 4 原生渲染优化：
- **自动 LOD 生成**（`i@godot_auto_lod = 1`）：调用 Godot 原生 `ImporterMesh.generate_lods()` 自动生成多级硬件 LOD（支持 `f@godot_lod_merge_angle` / `f@godot_lod_split_angle`），无需在 Houdini 手动制作多套 LOD；也可通过 `f@godot_lod` 传入显式 LOD。
- **自动 Lightmap UV2 展开**（`i@godot_generate_uv2 = 1`）：执行 `ArrayMesh.lightmap_unwrap()`（`f@godot_uv2_texel_size`，默认 `0.2`）并自动设置 `GI_MODE_STATIC`。
- **自动遮挡剔除体**（`i@godot_generate_occluder = 1` 或 Primitive 分组 `occluder_geo*` / `rendered_occluder_geo*`）：生成原生 `ArrayOccluder3D` + `OccluderInstance3D`。
- **可见距离剔除**：`f@godot_visibility_range_begin` 与 `f@godot_visibility_range_end`。

---

## 3. 碰撞体、Trigger、Socket 与节点后处理

### 碰撞原语与 `Area3D` Trigger（`HoudiniCollisionBuilder`）
支持通过 `i@godot_col_type` 或标准 Houdini Primitive 分组驱动：

| Houdini Primitive 分组 | 生成的 Godot 节点与形状 | 可视网格是否显示 |
| :--- | :--- | :---: |
| `collision_geo` / `collision_geo_trimesh` | `StaticBody3D` + `ConcavePolygonShape3D` | 隐藏 |
| `rendered_collision_geo` | `StaticBody3D` + `ConcavePolygonShape3D` | 显示 |
| `collision_geo_convex` / `rendered_collision_geo_convex` | `StaticBody3D` + `ConvexPolygonShape3D` | 隐藏 / 显示 |
| `collision_geo_simple_box` / `rendered_collision_geo_simple_box` | `StaticBody3D` + `BoxShape3D` | 隐藏 / 显示 |
| `collision_geo_simple_sphere` / `rendered_collision_geo_simple_sphere` | `StaticBody3D` + `SphereShape3D` | 隐藏 / 显示 |
| `collision_geo_simple_capsule` / `rendered_collision_geo_simple_capsule` | `StaticBody3D` + `CapsuleShape3D` | 隐藏 / 显示 |
| `trigger` / `collision_geo_trigger*`（或 `i@godot_col_trigger = 1`） | **`Area3D`** + Box/Convex 碰撞体 | 隐藏（`rendered_*` 除外） |

### `Marker3D` Socket 挂载点（`HoudiniSocketOutput`）
在点上设置 `s@mesh_socket_name`（或 `s@godot_mesh_socket` / `i@godot_is_socket = 1`）及可选的 `orient`/`N`/`up`/`scale`，自动在 `Outputs/` 下生成带朝向和 `godot_socket_name` 元数据的 `Marker3D`。

### 节点后处理（`HoudiniOutputPostProcessor`）
自动作用于生成的网格、MultiMesh 与 Socket：
- `s@godot_groups`：将节点加入一个或多个 Godot 分组（`Node.add_to_group()`）。
- `i@godot_collision_layer` / `i@godot_collision_mask`：设置物理碰撞层与掩码。
- `s@godot_script`：为节点挂载自定义 `.gd` 脚本（`Node.set_script()`）。
- `s@godot_attr_store` 及任意 `godot_meta_*` 属性：持久化写入 `Node.set_meta()`，方便运行时逻辑直接读取。

---

## 4. 实例化：`MultiMesh` 与 Packed Primitives

- **`MultiMeshInstance3D`（`HoudiniMultiMeshOutput`）**：采用单次 `MultiMesh.buffer` 批量上传。支持 `P`、`orient`/`N`+`up`、`scale`/`pscale`、`Cd`（`use_colors`）、**`godot_custom_data`**（写入 Shader `INSTANCE_CUSTOM`）以及 **`i@godot_multimesh_col_type`**（在单个 `StaticBody3D` 下为全部实例生成共享同一 `Shape3D` 资源的碰撞体）。
- **Packed Primitives / Part Instancer（`HoudiniPartInstancerOutput`）**：开启 `HoudiniInstancerExtractor.set_hierarchy_instancing(true)` 后，`Sop/copytopoints`（`pack = 1`）打包的几何体直接以 `MultiMeshInstance3D` 输出而不拍平多边形。

---

## 5. 数据资产输出与强类型 `.gd` 资源代码生成（`HoudiniDataTable`）

在 Point / Prim / Detail 上设置 `s@godot_data_table = "LootTable"`（可选 `s@godot_data_export_path = "res://data/loot.tres"` / `.json` / `.csv`），`HoudiniDataOutput` 会通过零装箱 `load_attributes_packed()` 抽取全表，存入 `host.get_meta(&"godot_data_tables")` 并自动写盘。

### 一键生成强类型 Godot 4 `Resource` 脚本
无需像 Unreal 那样手写 C++ `USTRUCT`，直接由 Houdini 数据表生成带完整类型提示的 GDScript `Resource`：
```gdscript
var table: HoudiniDataTable = hda.get_meta(&"godot_data_tables")["LootTable"]
table.generate_typed_resource_script("LootRowResource", "res://data/loot_row_resource.gd")
# 自动生成 @tool class_name LootRowResource extends Resource，包含强类型 @export 字段与 from_table()！
```

---

[← 输入系统与适配器](inputs.md) | [文档首页](README.md) | [下一章：材质、自定义 Shader 与 COPs →](materials-shaders-cops.md)
