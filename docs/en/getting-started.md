# Getting Started, Sessions & Coordinate Systems

**English** | [简体中文](../zh/getting-started.md) | [Docs Home](README.md)

---

## 1. Requirements & Installation

- **Houdini 22.0+** (verified on Houdini `22.0.466` / HAPI `9.0`; Indie requires `22.0.510+` for Houdini Engine).
- **Godot 4.8+** (verified on `4.8.1-rc`; GDExtension `compatibility_minimum` is `4.4`).
- **Platforms**: Windows `x86_64` and Linux `x86_64`.

### Installing into Your Godot Project

1. Copy `demo/addons/godot_hapi` into `<your-project>/addons/godot_hapi`.
2. Open **Project -> Project Settings -> Plugins** and enable **GodotHAPI**.
3. Configure your Houdini path using either:
   - **Project Settings**: `godot_hapi/houdini_installation_path` (e.g. `C:/Program Files/Side Effects Software/Houdini 22.0.466` or `/opt/hfs22.0`), or
   - **Environment Variable**: `HFS`.
4. Open the **GodotHAPI** bottom dock panel to start or attach a Houdini Engine session.

> **Tip**: `libHAPIL` is loaded dynamically only when a session starts, so your Godot project opens normally even on machines without Houdini installed.

---

## 2. Houdini Engine Sessions

GodotHAPI supports all three HAPI Thrift session transports from the **Session** tab of the GodotHAPI bottom panel or via `HoudiniEngine.get_singleton().start_session(session_type, connection_data)`:

| Session Mode | Constant | Best For | Connection Data Example |
| :--- | :--- | :--- | :--- |
| **Named Pipe** *(Default)* | `HoudiniEngine.SESSION_NAMED_PIPE` | Daily local HDA iteration (fast, zero firewall prompts) | `hapi` |
| **Shared Memory** | `HoudiniEngine.SESSION_IN_PROCESS` | High-poly meshes, dense point clouds, 32-bit COPs textures | `hapi` |
| **TCP Socket** | `HoudiniEngine.SESSION_TCP_SOCKET` | Remote/LAN Houdini Engine servers or custom ports | `9090` |

### Shared Memory Configuration

Shared Memory transfers geometry buffers through RAM instead of serializing over pipes/sockets. Configure it in **Project Settings** or the **Session** tab:

- `godot_hapi/session/shared_memory_buffer_size_mb` (default: `500` MB)
- `godot_hapi/session/shared_memory_ring_buffer` (`true` = Ring Buffer for streaming, `false` = Fixed Buffer)

GodotHAPI automatically synchronizes `HAPI_ThriftServerOptions` and `HAPI_SessionInfo` buffer size/type so `HARS` never fails handshake or leaks orphaned server processes.

---

## 3. SessionSync & Debugging in Houdini

Available from **Project -> Tools -> GodotHAPI** (`HoudiniEditorMenu`) and the **Session** tab:

- **Launch Houdini Session Sync**: Launches Houdini GUI with `-hess=pipe:hapi` (or `port:` / `shared:`), polls until ready, attaches Godot automatically, and enables live SessionSync (`HAPI_SetSessionSync`).
- **Save HIP File** (`HoudiniSessionSync.save_hip_file`): Snapshots the exact live Houdini Engine session (including all uploaded Godot inputs and HDA parameters) into a `.hip` / `.hiplc` / `.hipnc` file for inspection.
- **Load HIP File** (`HoudiniSessionSync.load_hip_file`): Loads a Houdini scene directly into the active session.
- **Open Scene in Houdini**: Saves a temp `.hip` and launches Houdini GUI immediately to inspect why an HDA cooked unexpectedly.
- **Sync Options**: Toggle `cookUsingHoudiniTime` and `syncViewport` live, or drive Houdini's timeline programmatically via `HoudiniSessionSync.get_time()` / `set_time(seconds)`.
- **Session Diagnostics**: Displays active transport, server ownership (Godot-owned vs external SessionSync), license tier, Shared Memory buffer settings, and resolved Houdini executable path.

---

## 4. Coordinate Systems: Why Godot Fits Houdini Naturally

Unlike Unity (Left-Handed Y-Up, requiring X-axis mirroring & triangle winding flips) and Unreal (Left-Handed Z-Up in centimeters, requiring 100× scaling & Y/Z swaps), **Godot 4 and Houdini share the exact same world space**:

| Property | Houdini | Godot 4 | Conversion Required |
| :--- | :---: | :---: | :--- |
| **Handedness** | Right-Handed | Right-Handed | **None** |
| **Up Axis** | `+Y` | `+Y` | **None** |
| **Scale Units** | Meters (`1 unit = 1m`) | Meters (`1 unit = 1m`) | **None (`1:1`)** |
| **UV Origin** | Bottom-Left `(0, 0)` | Top-Left `(0, 0)` | **V-axis flipped automatically (`1.0 - v`)** in C++ |
| **Bitangent (`tangentv`)** | Houdini handedness | Godot MikkTSpace | **Inverted automatically** in C++ |

Because positions, rotations, quaternions (`orient`), transforms, and cameras (`HAPI_Viewport`) match 1:1 with zero handedness inversion, assets authored in Houdini appear identically in Godot with zero sign bugs.

---

[← Docs Home](README.md) | [Next: Assets, Cooking & Parameters →](assets-and-parameters.md)
