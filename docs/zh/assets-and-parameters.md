# 资产加载、Cook 生命周期与完整参数系统

[English](../en/assets-and-parameters.md) | **简体中文** | [文档首页](README.md)

---

## 1. 在 `HoudiniNode3D` 上加载 HDA 与几何体文件

`HoudiniNode3D` 完整支持所有现代 Houdini 资产加载方式，无需把 HDA 预先拷入 Houdini 安装目录：

| 加载方式 | 属性 / 入口 | 最佳场景 |
| :--- | :--- | :--- |
| **直接加载 `.hda` / `.otl`** | `hda_file_path` 或拖入 `HDAResource` | 项目本地 HDA 资产 |
| **Expanded HDA 解包目录** | `hda_file_path` 指向解包目录 | **Git / Perforce 团队协作**，清晰文本 Diff |
| **Load From Memory（内存加载）** | `load_from_memory = true` | **Windows 边改边看**：不锁定磁盘 `.hda`，可在 Houdini 中随时覆盖保存 |
| **多子资产 HDA** | `sub_asset_index` | 选择同一个 `.hda` 库内的指定子算子 |
| **内置 / 已扫描算子名** | `asset_name`（如 `Sop/box`） | 直接调用 Houdini 原生 SOP 或全局 OTL |
| **直读 `.bgeo` / `.bgeo.sc`** | `geo_file_path` | 通过 `Sop/file` 直接加载磁盘几何体（并支持 `save_geo_to_file()` 导出） |

![HoudiniNode3D Inspector 快捷操作栏与导出属性](../_static/images/inspector_bar.png)

---

## 2. Cook 生命周期控制

借鉴 Unreal v3 `UHoudiniCookable` 的解耦控制与 Unity `HEU_AssetEvents` 的事件体系：

- **热重载（`reload_asset(preserve_preset := true)`）**：从磁盘重新加载更新后的 HDA 定义，自动保留当前参数快照（`parm_stash`）并重 Cook。
- **全局暂停 Cook**：`HoudiniEngine.get_singleton().set_cooking_paused(true)`（或通过面板/菜单开关），可在批量修改场景或参数时暂缓计算。
- **取消任务与中断 Cook**：`cancel_pending_tasks()` + `interrupt_cook()` 可清空队列并中断正在执行的重度计算。
- **Transform 变化防抖自动 Cook**：开启 `cook_on_transform_change` 与 `transform_cook_debounce_sec`（默认 `0.15s`），拖拽节点停手后自动重算而不卡顿。
- **上游 -> 下游级联重算**：通过 `downstream_nodes: Array[NodePath]` 串联多节点程序化管线（下游节点可通过 `cook_on_upstream_cook = false` 单独关闭联动）。
- **生命周期信号**：`pre_cook`、`cooked(success: bool)`、`reloaded`、`baked(result: Dictionary)`。

---

## 3. 完整 Godot 原生参数控件（25+ 种）

C++ 端通过单次批量快照读取全部参数元信息与 Tag（`get_parms.cpp`），由 `HoudiniParmUIBuilder` 渲染为原生 Godot 4 控件：

![GodotHAPI HDA 标签页：设置、参数面板、输入与任务队列](../_static/images/hda_tab.png)

| Houdini 参数类型 / Tag | Godot 控件 | 特性亮点 |
| :--- | :--- | :--- |
| Int / Float（1–4 分量） | `SpinBox` / `HSlider` | 对数滑杆（`exp_edit`）、单位后缀（`unit`）、松手 Cook |
| Toggle / Button | `CheckBox` / `Button` | 布尔开关与按钮回调 |
| 下拉菜单（`NORMAL` / `MINI` / `REPLACE`） | `OptionButton` | Int 与 String 选项列表 |
| **多选 Toggle 菜单**（`TOGGLE`、Group/Attrib 选择器） | `HoudiniToggleChoiceParmUI` | 多选复选框与空格分隔分组串 |
| ButtonStrip / **IconStrip** | `HoudiniButtonStripParmUI` | 单选与位掩码多选，支持图标 |
| Color（RGB / RGBA）与 **HueCircle** | `ColorPickerButton` / HSV 色轮 | 完整透明通道与色轮选择 |
| **Float Ramp 与 Color Ramp** | 交互画布 `HoudiniRampParmUI` | 拖拽控制点、双击新增、右键删除、7 种 Houdini 插值模式、原子批量提交 `set_ramp_parm()` |
| **MinMax / StartEnd 双头范围条** | `HoudiniMinMaxParmUI` | 双滑块区间编辑 |
| **角度盘 / 3D 方向球** | `HoudiniAngleParmUI` / `HoudiniDirParmUI` | 可视化角度调节与一键单位向量归一化 |
| **RGBA 通道掩码** | `HoudiniRGBAMaskParmUI` | 4 通道位掩码快捷开关 |
| **代码编辑器**（`editor=1`，`editorlang=vex/python/glsl/json`） | `HoudiniCodeParmUI`（`CodeEdit`） | 语法高亮 + **Presets 预设菜单**（完美兼容 `Sop/attribwrangle`） |
| **Key-Value 字典表** | `HoudiniKeyValueDictParmUI` | 结构化 JSON 键值表格编辑 |
| **Godot 资源选择器**（`godot_resource` Tag） | `HoudiniResourceParmUI` | 原生 `EditorResourcePicker` |
| File / Geometry / Image / Dir | `LineEdit` + `FileDialog` | 支持 `res://` 与系统路径 |
| Operator Path（`NODE`） | `LineEdit` | 支持场景树拖拽绑定 |
| 文件夹（`Tabs`/`Radio`/`Collapsible`/`Simple`）、`Label`、`Separator`、`JoinNext` | `TabContainer`、`OptionButton`、`FoldableContainer`、`HSeparator`、`HBoxContainer` | 精确嵌套排版、`disabled` 禁用态、Tooltip 与无标签排版 |

- **单参数/全参数重置默认**：右键任意参数 -> **Reset to Default**（`revert_parm_to_default`），或点击 **Reset Parms**（`revert_all_parms_to_default`）。
- **Cook on Release**：默认开启，拖拽滑杆或输入文本结束后再统一触发 Cook。
- **二进制预设**：支持将参数保存/加载为 `.tres`（`HoudiniHDAPreset`）。

---

## 4. 超越官方的参数效率工具（`HoudiniParmBridge` & `HoudiniParmDriver`）

HDA 底部面板内置了三项面向美术与 TA 的高频提效能力：

### A/B 参数快照对比
点击 **Snap A** 和 **Snap B** 记录两组完整参数状态，随时点击 **A/B** 一键切换对比效果：
```gdscript
await HoudiniParmBridge.capture_snapshot(hda, asset, "A")
# ... 调整参数 ...
await HoudiniParmBridge.capture_snapshot(hda, asset, "B")
await HoudiniParmBridge.toggle_ab(hda, asset, true) # 切换并重 Cook
```

### 一键随机所有 Seed（Randomize Seeds）
点击 **Randomize Seeds**（或调用 `HoudiniParmBridge.randomize_seeds(hda, asset)`），自动扫描 HDA 内所有名称或标签包含 `seed` / `rand` 的数值参数，在各自的 `[min, max]` 区间内生成新随机值，并通过单次 `set_parms_batch()` 批量提交重算。

### `AnimationPlayer` 与 Inspector 原生属性驱动（`HoudiniParmDriver`）
点击 **Promote Anim**（或调用 `HoudiniParmBridge.ensure_parm_driver(hda)`）挂载 `HoudiniParmDriver` 子节点。提升后的 HDA 参数会通过 `_get_property_list()` 暴露为真正的 Godot 属性（`parm_<name>`）：
- 可直接在 Godot **`AnimationPlayer`** 时间轴中对任意 Houdini 参数打关键帧；
- 支持脚本或 Inspector 驱动，内置防抖合并（`debounce_sec`）与自动重 Cook（`auto_cook_on_change`）。

```gdscript
var driver := HoudiniParmBridge.ensure_parm_driver(hda)
driver.promote_parm("height", TYPE_FLOAT, 2.0)
driver.set(&"parm_height", 5.5) # 可直接由 AnimationPlayer 驱动！
await driver.flush_now()
```

---

[← 快速开始与会话](getting-started.md) | [文档首页](README.md) | [下一章：输入系统与适配器 →](inputs.md)
