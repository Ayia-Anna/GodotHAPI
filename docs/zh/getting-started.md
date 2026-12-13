# 快速开始、会话管理与坐标系

[English](../en/getting-started.md) | **简体中文** | [文档首页](README.md)

---

## 1. 环境要求与安装

- **Houdini 22.0+**（已在 Houdini `22.0.466` / HAPI `9.0` 实测验证；Houdini Indie 需 `22.0.510+` 支持 Houdini Engine）。
- **Godot 4.8+**（已在 `4.8.1-rc` 验证；GDExtension 最低兼容版本为 `4.4`）。
- **支持平台**：Windows `x86_64` 与 Linux `x86_64`。

### 安装到你的 Godot 项目

1. 将仓库中的 `demo/addons/godot_hapi` 复制到 `<你的项目>/addons/godot_hapi`。
2. 打开 **项目 -> 项目设置 -> 插件（Plugins）**，启用 **GodotHAPI**。
3. 通过以下任意一种方式指定 Houdini 安装目录：
   - **项目设置**：`godot_hapi/houdini_installation_path`（例如 `C:/Program Files/Side Effects Software/Houdini 22.0.466` 或 `/opt/hfs22.0`）；或
   - **环境变量**：`HFS`。
4. 打开编辑器底部的 **GodotHAPI** 面板即可启动或挂载 Houdini Engine 会话。

![GodotHAPI 在 Godot 4.8+ 编辑器中的运行界面](../_static/images/editor_overview.png)

> **提示**：`libHAPIL` 仅在启动会话时动态加载，因此未安装 Houdini 的团队成员仍可正常打开并运行 Godot 工程。

---

## 2. Houdini Engine 会话模式

可在底部面板 **Session** 标签页或代码中通过 `HoudiniEngine.get_singleton().start_session(session_type, connection_data)` 切换三种传输模式：

![GodotHAPI Session 标签页与 Cook 耗时统计日志](../_static/images/session_tab.png)

| 会话模式 | 常量 | 适用场景 | 连接参数示例 |
| :--- | :--- | :--- | :--- |
| **Named Pipe（命名管道，默认）** | `HoudiniEngine.SESSION_NAMED_PIPE` | 日常本地 HDA 迭代（快速、无防火墙弹窗） | `hapi` |
| **Shared Memory（共享内存）** | `HoudiniEngine.SESSION_IN_PROCESS` | 百万面高精度网格、密集点云、32-bit COPs 浮点贴图 | `hapi` |
| **TCP Socket** | `HoudiniEngine.SESSION_TCP_SOCKET` | 远程/局域网 Houdini Engine 服务器或自定义端口 | `9090` |

### 共享内存（Shared Memory）调优

开启 Shared Memory 后，几何体缓冲区直接通过内存传递而不走管道序列化。可在 **项目设置** 或 **Session** 标签页调整：

- `godot_hapi/session/shared_memory_buffer_size_mb`（默认 `500` MB）
- `godot_hapi/session/shared_memory_ring_buffer`（`true` 为环形流式缓冲，`false` 为固定缓冲）

GodotHAPI 会自动保持 `HAPI_ThriftServerOptions` 与 `HAPI_SessionInfo` 的缓冲区大小和类型完全一致，避免握手失败或残留孤儿 `HARS` 进程。

---

## 3. SessionSync 与 Houdini 现场调试

在 **项目 -> 工具 -> GodotHAPI**（`HoudiniEditorMenu`）及底部 **Session** 标签页提供完整调试闭环：

- **Launch Houdini Session Sync**：一键以 `-hess=pipe:hapi`（或 `port:` / `shared:`）参数拉起 Houdini GUI，自动轮询挂载并开启实时 SessionSync（`HAPI_SetSessionSync`）。
- **Save HIP File**（`HoudiniSessionSync.save_hip_file`）：把当前内存中的 Houdini Engine 会话（含全部上传的 Godot 输入与 HDA 参数状态）直接导出为 `.hip` / `.hiplc` / `.hipnc` 排查问题。
- **Load HIP File**（`HoudiniSessionSync.load_hip_file`）：将已有 `.hip` 场景直接载入当前会话。
- **Open Scene in Houdini**：自动保存临时 `.hip` 并立即用本地 Houdini 打开检查节点网络。
- **实时同步开关**：支持动态切换 `cookUsingHoudiniTime` 与 `syncViewport`，亦可通过 `HoudiniSessionSync.get_time()` / `set_time(seconds)` 驱动 Houdini 时间轴。
- **Session Diagnostics**：一键查看当前会话状态、服务端归属（Godot 自启 / 外部 SessionSync）、许可证类型、共享内存配置与解析到的 Houdini 可执行文件路径。

---

## 4. 坐标系对比：为什么 Godot 与 Houdini 天生契合

相比 Unity（左手 Y-Up，需镜像 X 轴并翻转三角形绕序）和 Unreal（左手 Z-Up 厘米制，需 100 倍缩放并交换 Y/Z 轴），**Godot 4 与 Houdini 拥有完全一致的世界空间定义**：

| 维度 | Houdini | Godot 4 | 是否需要转换 |
| :--- | :---: | :---: | :--- |
| **左右手系** | 右手系（Right-Handed） | 右手系（Right-Handed） | **无需转换** |
| **向上轴** | `+Y` | `+Y` | **无需转换** |
| **长度单位** | 米（`1 unit = 1m`） | 米（`1 unit = 1m`） | **1:1 无需缩放** |
| **UV 原点** | 左下角 `(0, 0)` | 左上角 `(0, 0)` | **C++ 底层自动翻转 V 轴（`1.0 - v`）** |
| **副切线 (`tangentv`)** | Houdini 切空间 | Godot MikkTSpace | **C++ 底层自动取反** |

位置、旋转、四元数（`orient`）、矩阵变换以及视口相机（`HAPI_Viewport`）均实现 1:1 零损耗映射，彻底告别镜像翻转和符号错乱问题。

---

## 5. 项目设置（`godot_hapi/*`）、工具菜单与版本控制

### 项目设置速查表
在 **项目 -> 项目设置 -> 常规 -> Godot Hapi** 中配置：

| 设置键 | 默认值 | 说明 |
| :--- | :--- | :--- |
| `godot_hapi/houdini_installation_path` | 平台默认路径 | Houdini 22.0 安装根目录（留空时回退到 `$HFS`） |
| `godot_hapi/session/shared_memory_buffer_size_mb` | `500` | 共享内存传输缓冲区大小（MB，`16`–`8192`） |
| `godot_hapi/session/shared_memory_ring_buffer` | `true` | 使用环形缓冲（`true`）或固定长度缓冲（`false`） |
| `godot_hapi/shelf/folders` | `["res://hdas"]` | **Shelf Tools** 递归扫描的 HDA 目录列表 |
| `godot_hapi/logging/store_level` | `INFO` | 内存日志环形缓冲区保留的最低日志级别 |
| `godot_hapi/logging/output_level` | `WARNING` | 同步输出到 Godot Output 面板的最低级别 |
| `godot_hapi/logging/enable_file_logging` | `false` | 是否将日志写入磁盘文件 |
| `godot_hapi/logging/log_path` | `user://logs/godot_hapi.log` | 日志输出路径 |
| `godot_hapi/logging/max_log_files` | `5` | 磁盘保留的最大轮转日志文件数 |

### 编辑器菜单（`项目 -> 工具 -> GodotHAPI`）
- **Save HIP...** / **Load HIP...** / **Open Scene in Houdini**
- **Launch Houdini Session Sync** / **Restart Session** / **Stop Session**
- **Recook All Houdini Nodes** / **Pause Cooking** / **Cancel All Tasks**
- **Bake Selected (Scene Nodes)** / **Bake Selected (.tscn)**
- **Session Diagnostics**（会话诊断信息）

### 团队协作与版本控制建议
- **Git / Perforce 团队优先使用 Expanded HDA 目录**，便于进行文本 Diff 与合并。
- **Windows 迭代建议开启 `load_from_memory = true`**，防止 Godot 占用文件锁导致 Houdini 无法覆盖保存 `.hda`。
- **跨平台团队**可将 `godot_hapi/houdini_installation_path` 留空，统一由各成员机器的 `$HFS` 环境变量提供路径。

---

[← 文档首页](README.md) | [下一章：资产加载、Cook 与参数系统 →](assets-and-parameters.md)
