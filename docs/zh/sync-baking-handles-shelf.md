# 同步、烘焙、3D 视口手柄与工具架

[English](../en/sync-baking-handles-shelf.md) | **简体中文** | [文档首页](README.md)

---

## 1. 统一 Sync 体系（`HoudiniNodeSync`、`HoudiniGeoSync`、视口同步与性能剖析）

### `HoudiniNodeSync` —— 免打 HDA 直连任意 Houdini 节点
在场景中添加 `HoudiniNodeSync`，将 `houdini_node_path` 指向活跃 Houdini 会话中的任意 SOP/OBJ（如 `/obj/geo1/OUT`）：
- 自动走完整 `HoudiniOutputPipeline` 拉取网格、MultiMesh、Part Instancer、曲线、Socket 与 `HoudiniDataTable`。
- 支持 **Live Sync**（`live_sync = true`，按 `live_sync_interval_sec` 轮询 `get_node_cook_count()`）与 **增量输出 Diff**（`incremental_output_diff = true`）。
- 支持 **双向推送**：配置 `push_inputs: Array[NodePath]` 与 `push_target_node_path`，在拉取输出前先把 Godot 场景中的网格/曲线/GridMap 实时推入 Houdini 目标节点。

### `HoudiniGeoSync` —— 直连磁盘 `.bgeo` / `.bgeo.sc` 缓存
添加 `HoudiniGeoSync` 指向 `.bgeo` / `.bgeo.sc` / `.geo` 文件；开启 `live_sync = true` 后自动监听文件修改时间戳，Houdini 侧一重新导出即自动刷新。

### 底部 **Sync** 面板（`HoudiniSyncModule`）
动态注册到 GodotHAPI 底部面板，提供：
- **视口相机双向同步**：`Viewport: Godot -> Houdini`、`Viewport: Houdini -> Godot` 以及 **Live Viewport Sync**（右手 Y-Up 1:1 零误差同步）。
- **Houdini `/obj` 节点浏览器**：刷新活跃会话中的节点树，双击任意 SOP 一键在当前场景创建对应的 `HoudiniNodeSync`。
- **网络 Cook 性能剖析器（`Profile Cook`）**：调用 C++ `HoudiniViewportSync.profile_network()`，按 Cook 次数降序展示火焰负载条与上游输入依赖 ID（`upstream_ids`），在 Godot 内直接定位拖慢计算的瓶颈节点。

![GodotHAPI Sync 标签页：视口相机同步与网络 Cook 性能剖析](../_static/images/sync_tab.png)

---

## 2. 一键烘焙（`HoudiniBaker`）与 Inspector 快捷栏

`HoudiniNode3D` 与 `HoudiniSyncNode3D` 共用无状态 `HoudiniBaker` 服务与 Inspector 顶部快捷操作栏（`HoudiniInspectorModule`）：

| 烘焙目标 | 按钮 / 方法 | 生成结果 |
| :--- | :--- | :--- |
| **独立场景节点** | **Bake Scene** / `HoudiniBaker.bake_to_scene_nodes()` | 将 `Outputs/` 完整复制为脱离 HDA 管理的独立场景节点，隔离复制内嵌资源并正确设置 `owner` |
| **独立 `PackedScene`** | **Bake .tscn** / `HoudiniBaker.bake_to_packed_scene()` | 将网格、材质、贴图、碰撞形状外置落盘到 `bake_folder` 并打包为可复用 `.tscn` |
| **仅导出资源** | **Bake Res** / `HoudiniBaker.bake_resources()` | 批量导出 `ArrayMesh`、`MultiMesh`、`Shape3D`、`Material`、`ImageTexture` 与 `Curve3D` |

- **原地覆盖 vs 新建编号**：`bake_replace_mode` 支持 `REPLACE`（原地覆盖不丢场景引用）与 `CREATE_NEW`（自动递增编号）。
- **Cook 后自动烘焙**：在 `HoudiniNode3D` 上可配置 `auto_bake_mode`（`DISABLED` / `ONCE` / `ALWAYS`）与 `auto_bake_target`。

---

## 3. 参数矩阵批量变体烘焙与 `MeshLibrary` 导出（`HoudiniVariantBaker`）

一次调用即可批量生成整套资产变体，并直接打包为 Godot **`GridMap`** 可用的 **`MeshLibrary`**：

```gdscript
var result := await HoudiniVariantBaker.bake_variants(hda_node, {
	"seed": {"start": 1, "end": 5, "step": 1},
	"height": [2.0, 4.0],
}, {
	"output_dir": "res://baked_variants/rocks",
	"bake_scenes": true,
	"mesh_library_path": "res://baked_variants/rocks_library.tres",
	"auto_lod": true,
	"restore_original_parms": true,
})
# 结果：10 个烘焙好的 .tscn 变体 + 1 个自带碰撞体和自动 LOD 的 GridMap MeshLibrary！
```

---

## 4. 3D 视口交互手柄（`HoudiniHandleGizmoModule`）

C++ `HoudiniHandleQuery` 查询 HDA 暴露的 Houdini Handle，由 `EditorNode3DGizmoPlugin` 在 Godot 3D 视口直接绘制并交互：

- **Transform 手柄（`xform`）**：
  - **平移（`tx`/`ty`/`tz`）**：三轴拖拽柄
  - **旋转（`rx`/`ry`/`rz`）**：三正交圆形旋转环
  - **缩放（`sx`/`sy`/`sz`）**：三轴缩放柄
- **包围盒手柄（`bound`）**：六面可拖拽线框（`bminx..bmaxz`）。
- **零延迟 Ghost 实时预览**：拖拽过程中 Godot 仅以青色线框高速预览变换（满帧不卡顿），松手提交时才一次性写回 Houdini 并重 Cook，取消则自动回滚。
- **曲线柄 ↔ `Path3D` 双向桥接**：`path3d_to_houdini_coords()` / `houdini_coords_to_path3d()` 支持 Godot `Path3D` 与 Houdini Curve SOP `coords` 参数双向同步。

---

## 5. 带参数预设的工具架（`HoudiniShelfToolsModule` & `HoudiniShelfConfig`）

打开底部面板 **Shelf Tools** 标签页：
- 自动扫描 `res://hdas`（可在项目设置 `godot_hapi/shelf/folders` 中追加目录）内的 `.hda` / `.otl` / Expanded HDA 目录，并合并 `houdini_shelf.json` 与 `user://houdini_shelf.json`。
- 支持按关键词搜索与分类筛选（`Generator` / `Modifier` / `Environment` / `Terrain` / `Custom`）。
- **一键套用**：双击工具或点击 **Apply Tool** 即可创建配置好的 `HoudiniNode3D`；勾选 **Wire Selection as Input 0** 时自动把当前场景选中的节点连入 Input 0 并触发 Cook。
- **保存带预设的工具**：调好某个 `HoudiniNode3D` 的参数后选中它并点击 **Save Selected**，插件会将 HDA 路径与 Base64 编码的 `parm_stash` 预设写入 `user://houdini_shelf.json`，后续一键复用或分享给团队。

![GodotHAPI Shelf Tools 工具架面板](../_static/images/shelf_tools_tab.png)

---

[← 材质、自定义 Shader 与 COPs](materials-shaders-cops.md) | [文档首页](README.md) | [下一章：属性与分组速查手册 →](attributes-and-groups.md)
