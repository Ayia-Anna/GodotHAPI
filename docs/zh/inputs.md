# 输入系统与可插拔输入适配器

[English](../en/inputs.md) | **简体中文** | [文档首页](README.md)

---

## 1. 输入架构与增量内容哈希

GodotHAPI 采用**按优先级排序的可插拔输入适配器注册表**（`HoudiniInputNodes`），融合了 Unity `HEU_InputInterface` 的扩展性与 Unreal 的单输入精细 `settings` 字典。同一输入槽位接入多个 Godot 节点时，会自动在 Houdini 中通过 `HoudiniMergeNode` 合并。

### 增量输入内容哈希（跳过无意义重复上传）

每次同步输入前，`HoudiniInputNodes.compute_input_signature()` 会对节点的世界变换、网格/曲线/瓦片/体素格内容和 `settings` 计算 SHA-256 签名。若对应 `HoudiniBaseNode` 仍有效且签名未变，**直接跳过 HAPI 上传**，大幅提升 Live Sync 与多输入重 Cook 速度（如需强制重传，可设置 `settings["incremental_hash"] = false`）。

---

## 2. 内置输入适配器一览

| 优先级 | 适配器 ID | Godot 节点类型 | 上传到 Houdini 的形态 | 常用 `settings` 选项 |
| :---: | :--- | :--- | :--- | :--- |
| **110** | `hda_direct_link` | `HoudiniNode3D` | **HDA 直连上游节点 ID**（零几何往返开销） | — |
| **100** | `path_3d` | `Path3D` | **原生三次 Bezier 曲线**（保留 `in`/`out`/`tilt`/`closed`）或 1m 重采样折线 | `native_bezier`（默认 `true`） |
| **90** | `mesh_instance_3d` | `MeshInstance3D` | 三角化网格（`P`/`N`/`uv`/`uv2`/`Cd`/材质）或参考点 | `keep_world_transform`、`import_as_reference` |
| **85** | `multimesh_instance_3d` | `MultiMeshInstance3D` | 点云（`P`/`orient`/`scale`/`Cd`/`godot_custom_data`） | `keep_world_transform` |
| **82** | `grid_map` | `GridMap` | **3D 体素格点云**（`P`/`orient`/`cell_item`/`cell_orientation`/`cell_coord`/`item_name`） | `keep_world_transform` |
| **80** | `csg_shape_3d` | `CSGShape3D` / `CSGCombiner3D` | 实时布尔灰盒网格（极适合关卡白盒搭建） | `keep_world_transform` |
| **78** | `navigation_region_3d` | `NavigationRegion3D` | `NavigationMesh` 可行走多边形网格 | `keep_world_transform` |
| **75** | `tile_map_layer` | `TileMapLayer` | **2D 瓦片点云**（`P`/`tile_source_id`/`tile_alt_id`/`tile_atlas`/`tile_cell`） | `plane`（`"xz"`/`"xy"`）、`tile_scale`（默认 `0.01`） |
| **72** | `polygon_2d` | `Polygon2D` | 映射到 XZ 或 XY 平面的闭合 3D 曲线 | `plane`、`scale_2d`（默认 `0.01`） |
| **70** | `path_2d` | `Path2D` | 保留 `Curve2D` `in`/`out` 控制柄的原生三次 Bezier 曲线 | `plane`、`scale_2d`（默认 `0.01`） |
| **70** | `terrain_3d` | `Terrain3D` | Houdini HeightField 高度层与控制/颜色遮罩 | Terrain 区域范围 |
| **65** | `area_3d_bounding_volume` | `Area3D` | 自动采集世界 AABB 内相交的全部 `MeshInstance3D`（无相交时回退为包围盒网格） | `import_as_reference` |
| **50** | `recursive_container` | `Node3D` 容器 | 递归合并子树中所有 `MeshInstance3D` | `import_as_reference` |

---

## 3. Godot 原生生态工作流亮点

### HDA-to-HDA 零开销直连
把一个 `HoudiniNode3D` 直接拖进另一个 `HoudiniNode3D` 的输入槽位，插件会在 HAPI 内部直接连接上游 `node_id`，无需回传网格再重新上传，完整保留上游所有属性、分组与体积。

### `GridMap` 3D 体素灰盒 -> Houdini 精修
直接用 Godot 的 `GridMap` 快速刷出地牢、建筑或地形块，作为输入送进 Houdini。Houdini 会拿到每个已填充格子的世界中心 `P`、正交旋转四元数 `orient`、`cell_item` ID、`cell_coord` 坐标与 `MeshLibrary` 中的 `item_name`。配合 [`HoudiniVariantBaker`](sync-baking-handles-shelf.md#3-参数矩阵批量变体烘焙与-meshlibrary-导出) 即可打通 `GridMap` ↔ Houdini 双向闭环。

### `NavigationRegion3D`、`Polygon2D`、`Path2D` 与 `CSGCombiner3D`
- `NavigationRegion3D`：把烘焙好的可行走导航网格送入 Houdini，做道路生成、掩体摆放或避障撒点。
- `CSGCombiner3D`：比 UE BSP 更轻量的非破坏布尔灰盒，直接送入 Houdini 进行建筑细化。
- `Polygon2D` / `Path2D`：2D/2.5D 关卡轮廓和道路样条直接映射至 Houdini XZ 或 XY 平面。

### 参考点模式（`import_as_reference = true`）
若 Houdini 只需要 Godot 场景中物体的位置、朝向与资源路径而不需要重型三角面，开启 `import_as_reference = true` 即可只上传轻量点云（含 `P`、`orient`、`scale` 与 `godot_reference_path`）。

---

## 4. 注册自定义输入适配器

无需修改插件源码，一行注册即可接入项目自定义节点：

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

[← 资产加载与参数](assets-and-parameters.md) | [文档首页](README.md) | [下一章：输出系统：网格、碰撞、实例化与数据资产 →](outputs-meshes-instancing.md)
