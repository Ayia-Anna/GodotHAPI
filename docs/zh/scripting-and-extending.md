# 脚本 API、自定义扩展与常见问题排查

[English](../en/scripting-and-extending.md) | **简体中文** | [文档首页](README.md)

---

## 1. 异步 `HoudiniTask` 编程范式

全部 HAPI IPC 均在 `HoudiniTaskScheduler` 单工作线程上串行执行，避免卡死 Godot 编辑器主线程。所有异步 C++ 接口均返回 `HoudiniTask`，用 `HoudiniNodeUtil.await_task(host, task)` 等待结果：

```gdscript
var asset := HoudiniAssetNode.new()
asset.op_name = "Sop/box"
await HoudiniNodeUtil.await_task(self, asset.instantiate())
await HoudiniNodeUtil.await_task(self, asset.set_parms_batch({"sizex": 4.0, "sizey": 2.0}))
await HoudiniNodeUtil.await_task(self, asset.cook())

# P2.12 零装箱 Packed*Array 属性读取
var surf: HoudiniSurfaceOutput = await HoudiniNodeUtil.await_task(self, asset.get_surface_output(PackedStringArray(["N", "uv"])))
await HoudiniNodeUtil.await_task(self, surf.load_attributes_packed(PackedStringArray(["P"]), HoudiniSurfaceOutput.OWNER_POINT))
var positions: PackedVector3Array = surf.get_attribute_packed("P", HoudiniSurfaceOutput.OWNER_POINT)
```

若需要在一个自定义场景节点内编排多个串联 HDA，请直接使用 `HoudiniAssetAgent`（与 `HoudiniNode3D` 同源）。

---

## 2. 通过 7 大可插拔扩展缝定制插件

遵循 [ARCHITECTURE.md](../../ARCHITECTURE.md)，无需改动插件核心代码即可扩展所有子系统：

| # | 扩展缝 | 注册接口 | 典型定制场景 |
| :---: | :--- | :--- | :--- |
| **1** | **输入适配器** | `HoudiniInputNodes.register_adapter(id, priority, matcher, syncer)` | 自定义样条、关卡体积或游戏逻辑节点输入 |
| **2** | **输出处理器** | `HoudiniOutputPipeline.register_handler(id, priority, handler, is_available)` | 自定义生成 `AudioStreamPlayer3D`、`Light3D`、`NavigationLink3D` |
| **3** | **材质解析器** | `HoudiniMaterialResolver.register_resolver(id, priority, resolver)` | 团队专属 Shader 库或风格化 `.gdshader` 映射器 |
| **4** | **碰撞生成器** | `HoudiniCollisionBuilder.register_generator(id, priority, generator)` | 自定义物理层、`RigidBody3D` 破碎块等 |
| **5** | **节点后处理** | `HoudiniOutputPostProcessor.register_hook(id, priority, hook)` | 自动打标签、设置阴影/光照掩码与运行时 Meta |
| **6** | **参数控件** | `HoudiniParmUIBuilder.register_factory(parm_type, factory)` | 定制专属参数 UI 控件 |
| **7** | **编辑器模块 / 面板** | `plugin.register_editor_module(module)` / `panel.register_tab(title, ctrl)` | 自定义 Dock 标签页、3D 视口笔刷或菜单命令 |

---

## 3. 常见问题排查

### 会话无法启动 / 找不到 `libHAPIL`
- 检查项目设置 `godot_hapi/houdini_installation_path` 或环境变量 `HFS` 是否指向 Houdini 22.0 根目录（包含 `bin/libHAPIL.dll` 或 `dsolib/libHAPIL.so`）。
- 打开 **项目 -> 工具 -> GodotHAPI -> Session Diagnostics** 查看最终解析的路径与许可证状态。

### Shared Memory 会话卡死或重连失败
- 检查任务管理器 / `ps` 是否残留孤儿 `HARS` 进程并结束之。
- 确认 `godot_hapi/session/shared_memory_buffer_size_mb` 不超过当前可用内存（默认 `500` MB）。

### Windows 下在 Houdini 中保存 `.hda` 报文件被占用
- 在 `HoudiniNode3D` 上勾选 **`load_from_memory = true`**，或改用 **Expanded HDA** 解包目录。内存加载不会锁定磁盘 `.hda` 文件，Houdini 保存后在 Godot 点击 **Reload HDA** 即可热更新。

### 硬边法线或 UV 接缝被糊平
- 请确保在 Houdini 中把硬边法线（`N`）或 UV 存放在 **Vertex** 级（而非 Point 级），C++ 端 `fetch_surfaces` 会自动按 Vertex 属性接缝拆点并保留锐利硬边。

### 无头测试（`--headless`）中 `MultiMesh.get_instance_custom_data()` 返回全 0
- Godot 的无头 Dummy 渲染后端未实现单实例 Getter，但完整保存 `multimesh.buffer`。GodotHAPI 已统一采用 `multimesh.buffer` 批量上传，无头测试可直接读取 `multimesh.buffer` 校验。

### 运行自动化无头回归测试
```powershell
$env:HFS = "C:\Program Files\Side Effects Software\Houdini 22.0.466"
godot --headless --path demo --script res://tests/houdini_p1_full_test.gd
godot --headless --path demo --script res://tests/houdini_p2_p3_test.gd
godot --headless --path demo --script res://tests/houdini_supercharged_test.gd
```

---

[← 属性与分组速查手册](attributes-and-groups.md) | [文档首页](README.md)
