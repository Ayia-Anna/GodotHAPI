# GodotHAPI

**Unofficial third-party Houdini Engine integration for Godot 4.8+.**

GodotHAPI is a C++ GDExtension and GDScript plugin that brings Houdini Engine (HAPI) workflows into Godot 4, enabling procedural content generation with Houdini Digital Assets (HDAs) and a scriptable API.

> **中文简介**：GodotHAPI 是一个**第三方非官方实现的 Houdini Engine for Godot 插件**（基于 MIT 协议的 [HEGo](https://github.com/peterprickarz/hego) 独立衍生维护，重点面向 Godot 4.8+ 与 Houdini 22.0+ 进行适配与扩展）。

> **Disclaimer & Trademarks**
>
> GodotHAPI is an independent, unofficial community project. It is **not** affiliated with, endorsed by, or sponsored by **Side Effects Software Inc.** or the **Godot Foundation**.
>
> - *SideFX*, *Houdini*, and *Houdini Engine* are registered trademarks of Side Effects Software Inc.
> - *Godot* is a trademark of the Godot Foundation.

---

## Attribution & Origin

GodotHAPI is derived from **[HEGo](https://github.com/peterprickarz/hego)** (`Copyright (c) 2025 Peter`), originally released under the MIT License. All original copyright and license notices are preserved in [LICENSE](LICENSE).

Third-party components and demo assets included or referenced:
- `godot-cpp`: MIT License ([godot-cpp/LICENSE.md](godot-cpp/LICENSE.md))
- `demo/addons/terrain_3d`: MIT License ([demo/addons/terrain_3d/LICENSE.txt](demo/addons/terrain_3d/LICENSE.txt))
- Demo textures: CC0 textures from [ambientCG](https://ambientcg.com/) and [FreeStylized](https://freestylized.com/)

---

## Features

- **Scriptable API**: Built with GDScript integration in mind (`HEGoAPI`, `HEGoAssetNode`, `HEGoAssetAgent`, `HEGoNode3D`)
- **Multiple Node Types**: Geometry input, curve input, heightfield input, merge node, and HDA asset nodes
- **Session Management**: Shared memory, named pipe, and TCP socket sessions (compatible with Houdini Session Sync)
- **Bidirectional Data Flow**: Convert between Godot meshes/curves/heightfields and Houdini geometry
- **Parameter Management**: Automatic type conversion between Godot `Variant` and HAPI parameter types, with preset save/load
- **Mesh & Instance Generation**: Generate Godot `ArrayMesh` (with LODs and collisions), `MultiMeshInstance3D`, spawned scene nodes, and `Path3D` curves
- **[Terrain3D](https://tokisan.com/terrain3d/) Bridge**: Generate Terrain3D terrains, Terrain3D instancing, and Terrain3D heightfield inputs

---

## Requirements

- **Houdini 22.0** (verified on **Houdini 22.0.466 / HAPI 9.0**; compatible with 22.0.429+).
  - No license is needed to build.
  - Runtime requires an active FX, Core, Indie, or commercial Houdini Engine license (*Houdini Indie requires Houdini 22.0.510 or later*).
- **Godot 4.8+** (verified on Godot `4.8.1-rc`; GDExtension `compatibility_minimum` remains `4.4`).

---

## Quick Install

1. Clone this repository (or copy `demo/addons/hego` into your Godot project's `addons/` folder):
   ```bash
   git clone --recurse-submodules https://github.com/Ayia-Anna/GodotHAPI.git
   ```
2. Copy `demo/addons/hego` to `<your-project>/addons/hego`.
3. Enable the plugin in **Project Settings -> Plugins**.
4. Configure `hego/houdini_installation_path` in **Project Settings** (or set the `HFS` environment variable) to your Houdini 22.0 installation directory.

---

## Developer Setup & Building

### Prerequisites

- **Python 3.8+** with SCons: `python -m pip install scons`
- **C++17 compiler**: Visual Studio 2022 on Windows, or GCC on Linux
- **Git** for cloning and submodules

Only HAPI headers are required to compile; Houdini itself is loaded dynamically at runtime when a session starts. Linux x86_64 and Windows x86_64 are supported (macOS is not supported). See [BUILDING.md](BUILDING.md) for Linux build details.

### Windows Build

```powershell
git clone --recurse-submodules https://github.com/Ayia-Anna/GodotHAPI.git
cd GodotHAPI
$env:HFS = "C:\Program Files\Side Effects Software\Houdini 22.0.466"
```

From a **VS2022 x64 Developer Command Prompt** (or via `vcvarsall.bat x64`):

```cmd
scons platform=windows target=template_debug
scons platform=windows target=template_release
```

Built libraries are written to `demo/addons/hego/bin/`.

### Linux Build

```bash
python3 -m venv .venv
source .venv/bin/activate
python -m pip install 'scons>=4.5,<5'
export HFS=/opt/hfs22.0
scripts/build.sh linux
```

For header-only builds without a local Houdini installation, run `python scripts/fetch_hapi_headers.py` and point `HFS` to `build/deps/houdini`.

---

## License

This project is licensed under the **MIT License** — see [LICENSE](LICENSE) for details.
