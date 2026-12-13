# Scripting API, Extending & Troubleshooting

**English** | [简体中文](../zh/scripting-and-extending.md) | [Docs Home](README.md)

---

## 1. Async `HEGoTask` Pattern

All HAPI IPC executes on `HEGoTaskScheduler`'s single worker thread so the Godot Editor never freezes. Every async C++ method returns a `HEGoTask` awaited via `HEGoNodeUtil.await_task(host, task)`:

```gdscript
var asset := HEGoAssetNode.new()
asset.op_name = "Sop/box"
await HEGoNodeUtil.await_task(self, asset.instantiate())
await HEGoNodeUtil.await_task(self, asset.set_parms_batch({"sizex": 4.0, "sizey": 2.0}))
await HEGoNodeUtil.await_task(self, asset.cook())

# Zero-boxing P2.12 Packed*Array attribute read
var surf: HEGoSurfaceOutput = await HEGoNodeUtil.await_task(self, asset.get_surface_output(PackedStringArray(["N", "uv"])))
await HEGoNodeUtil.await_task(self, surf.load_attributes_packed(PackedStringArray(["P"]), HEGoSurfaceOutput.OWNER_POINT))
var positions: PackedVector3Array = surf.get_attribute_packed("P", HEGoSurfaceOutput.OWNER_POINT)
```

For multi-HDA custom scene nodes, use `HEGoAssetAgent` (the same coordinator powering `HEGoNode3D`).

---

## 2. Extending GodotHAPI via the 7 Pluggable Seams

Following [ARCHITECTURE.md](../../ARCHITECTURE.md), you can extend every subsystem cleanly without editing plugin core files:

| # | Seam | Registration API | Example Use Case |
| :---: | :--- | :--- | :--- |
| **1** | **Inputs** | `HEGoInputNodes.register_adapter(id, priority, matcher, syncer)` | Custom procedural spline / gameplay volume inputs |
| **2** | **Outputs** | `HEGoOutputPipeline.register_handler(id, priority, handler, is_available)` | Custom `AudioStreamPlayer3D`, `Light3D`, or `NavigationLink3D` spawners |
| **3** | **Materials** | `HEGoMaterialResolver.register_resolver(id, priority, resolver)` | Studio shader library or custom `.gdshader` mapper |
| **4** | **Collisions** | `HEGoCollisionBuilder.register_generator(id, priority, generator)` | Custom physics layers, `RigidBody3D` debris, or destructible chunks |
| **5** | **Post-Processing** | `HEGoOutputPostProcessor.register_hook(id, priority, hook)` | Custom tagging, shadow flags, or metadata hooks |
| **6** | **Parameter UI** | `HEGoParmUIBuilder.register_factory(parm_type, factory)` | Studio-specific parameter widgets |
| **7** | **Editor & Tabs** | `plugin.register_editor_module(module)` / `panel.register_tab(title, ctrl)` | Custom docks, 3D viewport brushes, or menu tools |

---

## 3. Troubleshooting

### Session Fails to Start / `libHAPIL` Not Found
- Verify `hego/houdini_installation_path` (Project Settings) or `HFS` points to your Houdini 22.0 root folder (the directory containing `bin/libHAPIL.dll` or `dsolib/libHAPIL.so`).
- Check **Project -> Tools -> HEGo -> Session Diagnostics** for the exact resolved path and active license status.

### Shared Memory Session Hangs or Fails to Reconnect
- Check if an orphaned `HARS` process is running in Task Manager / `ps` and terminate it.
- Ensure `hego/session/shared_memory_buffer_size_mb` fits within available RAM (default `500` MB).

### Windows Locks `.hda` While Editing in Houdini
- Enable **`load_from_memory = true`** on `HEGoNode3D` (or use **Expanded HDA** directories). GodotHAPI reads the `.hda` into memory so Houdini can save updates without sharing violations, then click **Reload HDA**.

### Hard Edges / UV Seams Look Smoothed
- Make sure normals (`N`) or `uv` are stored as **Vertex** attributes (not Point attributes) in Houdini — GodotHAPI's C++ `fetch_surfaces` automatically splits shared corners along vertex-attribute seams.

### `MultiMesh.get_instance_custom_data()` Returns Zero in `--headless` Tests
- Godot's headless Dummy renderer leaves per-instance getters as no-ops while retaining `multimesh.buffer`. GodotHAPI writes via bulk `multimesh.buffer`, so headless tests should inspect `multimesh.buffer` directly.

### Running Automated Headless Tests
```powershell
$env:HFS = "C:\Program Files\Side Effects Software\Houdini 22.0.466"
godot --headless --path demo --script res://tests/hego_p1_full_test.gd
godot --headless --path demo --script res://tests/hego_p2_p3_test.gd
godot --headless --path demo --script res://tests/hego_supercharged_test.gd
```

---

[← Attributes & Groups Reference](attributes-and-groups.md) | [Docs Home](README.md)
