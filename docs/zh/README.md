# GodotHAPI 中文文档

[English](../en/README.md) | **简体中文**

欢迎使用 **GodotHAPI** 完整使用手册 —— 面向 **Godot 4.8+** 与 **Houdini 22.0+** 的第三方非官方 Houdini Engine（HAPI）插件。

GodotHAPI 兼采 SideFX 官方 [Houdini Engine for Unity](https://www.sidefx.com/docs/houdini/unity/)（轻量场景树工作流、Expanded HDA、一键烘焙、NodeSync/GeoSync、Shelf Tools、Copernicus）与 [Houdini Engine for Unreal](https://www.sidefx.com/docs/houdini/unreal/)（高性能 C++ 零装箱传输、解耦 Cook 生命周期、属性驱动覆写、数据资产）两家之长，并结合 Godot 4 的原生优势扩展了多项**超越官方版本的工作流特性**（自定义 `.gdshader` 自动适配、`AnimationPlayer` 参数驱动、增量 SHA-256 表面 Diff、`GridMap` / `MeshLibrary` 双向管线与强类型 `Resource` 代码生成）。

---

## 文档目录

| 章节 | 指南 | 核心内容 |
| :---: | :--- | :--- |
| **1** | [快速开始、会话与坐标系](getting-started.md) | 安装配置、`HFS` 路径、Named Pipe / TCP / Shared Memory 会话、一键 SessionSync、保存/加载 `.hip`、Godot ↔ Houdini 坐标系天然对齐 |
| **2** | [资产加载、Cook 生命周期与参数系统](assets-and-parameters.md) | `.hda`/`.otl`、Expanded HDA 目录、内存加载（防 Windows 锁文件）、`.bgeo`、生命周期信号、25+ Godot 原生参数控件、A/B 快照、Seed 随机、`AnimationPlayer` 驱动 |
| **3** | [输入系统与可插拔输入适配器](inputs.md) | HDA 直连、Mesh/CSG、原生三次 Bezier `Path3D`、`MultiMesh`、`GridMap`、`NavigationRegion3D`、`TileMapLayer`、`Polygon2D`、`Path2D`、`Area3D`、`Terrain3D`、增量输入哈希 |
| **4** | [输出系统：网格、碰撞、实例化与数据资产](outputs-meshes-instancing.md) | C++ 零装箱传输、Vertex 接缝拆点、增量 Diff、自动 LOD / Lightmap UV2 / 遮挡剔除体、碰撞组与 `Area3D` Trigger、`MultiMesh` `custom_data`、Part Instancer、Socket、`HoudiniDataTable` 与强类型 `.gd` 生成 |
| **5** | [材质、自定义 Godot `.gdshader` 与 Copernicus (COPs)](materials-shaders-cops.md) | 自动 PBR（Principled / OpenGL / Copernicus MaterialX）、**适配你自己的 `.gdshader` / `ShaderMaterial`** 详解、COPs 双向纹理通道 |
| **6** | [同步、烘焙、3D 视口手柄与工具架](sync-baking-handles-shelf.md) | `HoudiniNodeSync`、`HoudiniGeoSync`、视口相机同步、Houdini 节点 Cook 剖析器、`HoudiniBaker`、`HoudiniVariantBaker` 批量变体与 `MeshLibrary` 打包、3D Gizmo 手柄（Ghost 预览/旋转/缩放/曲线）、带预设 Shelf Tools |
| **7** | [属性与分组速查手册](attributes-and-groups.md) | 全部 `godot_*` 属性、Primitive 碰撞/遮挡组与 Unity/Unreal 迁移对照一页查全 |
| **8** | [脚本 API、自定义扩展与常见问题排查](scripting-and-extending.md) | 异步 `HoudiniTask` 编程、`HoudiniAssetAgent`、零装箱 `get_attribute_packed()`、7 大可插拔扩展缝开发指南与排错手册 |

---

## 从 Unity / Unreal 迁移？核心概念对照表

| Houdini Engine for Unity | Houdini Engine for Unreal | GodotHAPI (Godot 4.8+) |
| :--- | :--- | :--- |
| `HEU_HoudiniAssetRoot` | `AHoudiniAssetActor` / `UHoudiniCookable` | `HoudiniNode3D` + `HoudiniAssetAgent` |
| `HEU_NodeSync` / `HEU_GeoSync` | `UHoudiniNodeSyncComponent` | `HoudiniNodeSync` / `HoudiniGeoSync`（`HoudiniSyncNode3D`） |
| Bake to Prefab / GameObject | Bake to Blueprint / Actors / StaticMesh | `HoudiniBaker`（场景节点 / `.tscn` `PackedScene` / 资源）+ `HoudiniVariantBaker`（`MeshLibrary`） |
| `HEU_InputInterface*` | `UHoudiniInput` | `HoudiniInputNodes` 可插拔输入注册表 |
| `Material` 自动生成 | `MaterialInstance` 覆写 | `HoudiniPBRMaterialResolver` + `HoudiniCustomShaderResolver`（原生 `.gdshader`） |
| `HEU_OutputAttributesStore` | `unreal_uproperty_*` | `HoudiniOutputPostProcessor`（`godot_meta_*`、`godot_groups`、`godot_script`、`godot_collision_layer/mask`） |
| `HEU_ShelfTools` | `HoudiniTools` 面板 | `HoudiniShelfToolsModule`（带参数预设的 JSON 工具架） |
| Unity `Terrain` | Unreal `Landscape` | `Terrain3D` 高度场与植被实例化桥接 |
| Unity `Tilemap` | — | `TileMapLayer`（2D 瓦片）+ `GridMap`（3D 体素格） |
| — | Unreal `DataTable` / `DataAsset` | `HoudiniDataTable`（`.tres` / JSON / CSV）+ 强类型 `.gd` `Resource` 代码生成 |

---

## 架构与工程参考

- [项目主页 README](../../README.md) — 特性概览、环境要求、源码编译与测试命令。
- [架构设计指南 ARCHITECTURE.md](../../ARCHITECTURE.md) — C++/GDScript 分层边界、7 大可插拔扩展缝与线程/内存不变量。
