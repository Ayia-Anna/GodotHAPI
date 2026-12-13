# Materials, Custom Godot `.gdshader` & Copernicus (COPs)

**English** | [简体中文](../zh/materials-shaders-cops.md) | [Docs Home](README.md)

---

## 1. Pluggable Material Resolution Order (`HoudiniMaterialResolver`)

Every mesh surface resolves its Godot `Material` through a priority-ordered resolver stack:

1. **`houdini_custom_shader` (Priority 75 — `HoudiniCustomShaderResolver`)**: Adapts your own Godot `.gdshader` or `.tres` `ShaderMaterial` with automatic uniform introspection and parameter/texture binding.
2. **`houdini_pbr_and_overrides` (Priority 50 — `HoudiniPBRMaterialResolver`)**: Loads existing Godot `StandardMaterial3D` / `ShaderMaterial` paths, translates Houdini PBR shaders automatically, and applies `godot_material_param_*` per-surface overrides without mutating source `.tres` files.
3. **Built-in Path Loader (Fallback)**: Loads `res://...` material resources referenced by `s@godot_material`.

---

## 2. Adapting Your Own Custom Godot `.gdshader` / `ShaderMaterial`

GodotHAPI treats user-authored `.gdshader` shaders as first-class citizens — no fragile auto-generated shader graphs required.

### Step A: Point Houdini Surfaces to Your Custom Shader

In a Houdini Primitive Wrangle (or Detail attribute), set any of:

```c
// Option 1: Point directly to your .gdshader file
s@godot_shader = "res://shaders/triplanar_rock.gdshader";

// Option 2: Point to a pre-configured ShaderMaterial .tres template (duplicated safely per surface!)
s@godot_shader_material = "res://materials/triplanar_rock_mat.tres";

// Option 3: Assign directly via godot_material (also auto-detects .gdshader and ShaderMaterial)
s@godot_material = "res://shaders/triplanar_rock.gdshader";
```

### Step B: Drive Any Custom Uniform from Houdini Attributes

Any primitive attribute prefixed with `godot_shader_param_`, `godot_shader_tex_`, or `godot_material_param_` automatically maps to the exact `uniform` name declared in your `.gdshader`:

```c
// Scalar / Vector / Color uniforms
f@godot_shader_param_moss_amount = 0.75;
v@godot_shader_param_tint_color = set(0.85, 0.92, 0.78);
i@godot_shader_param_use_triplanar = 1;

// Texture (sampler2D) uniforms via Godot res:// path
s@godot_shader_tex_albedo_tex = "res://textures/rock_albedo.png";
s@godot_shader_tex_normal_map = "res://textures/rock_normal.png";
```

### Step C: Automatic Semantic Alias Matching (`bind_houdini_to_custom_shader`)

When binding extracted Houdini materials or COPs textures to your custom `ShaderMaterial`, `HoudiniCustomShaderResolver` introspects `shader.get_shader_uniform_list()` and automatically matches both **exact uniform names** and common Godot `.gdshader` aliases:

| Semantic Slot | Matched `.gdshader` Uniform Aliases |
| :--- | :--- |
| **Albedo Texture** | `albedo_tex`, `albedo_texture`, `base_color_tex`, `base_color_texture`, `basecolor_texture`, `diffuse_tex`, `diffuse_texture`, `main_tex`, `texture_albedo`, `color_tex` |
| **Normal Texture** | `normal_tex`, `normal_texture`, `normal_map`, `texture_normal`, `baseNormal_texture`, `bump_tex` |
| **Roughness Texture** | `roughness_tex`, `roughness_texture`, `rough_tex`, `rough_texture`, `texture_roughness` |
| **Metallic Texture** | `metallic_tex`, `metallic_texture`, `metal_tex`, `metalness_tex`, `texture_metallic` |
| **AO Texture** | `ao_tex`, `ao_texture`, `occlusion_tex`, `occlusion_texture`, `texture_ambient_occlusion` |
| **Emission Texture** | `emission_tex`, `emission_texture`, `emissive_tex`, `texture_emission` |
| **Height / Displacement** | `height_tex`, `height_texture`, `displacement_tex`, `heightmap`, `texture_height` |
| **Packed ORM / ARM** | `orm_tex`, `orm_texture`, `packed_orm`, `arm_tex` |
| **Scalars & Colors** | `albedo_color`/`base_color`/`tint`, `roughness`/`rough`, `metallic`/`metalness`, `emission_color`, `emission_energy`, `normal_scale`, `opacity`/`alpha` |

```gdscript
# Programmatic binding of Houdini material parms + COPs Images onto your own ShaderMaterial
var bound := HoudiniCustomShaderResolver.bind_houdini_to_custom_shader(
	my_shader_material,
	houdini_mat_info["parms"],
	{"albedo": cop_albedo_img, "normal": cop_normal_img},
	true # duplicates safely; never mutates disk template
)
```

> **Tip**: Pair your custom `.gdshader` with `godot_custom_data` on `MultiMeshInstance3D` (`INSTANCE_CUSTOM` in your vertex/fragment shader) and vertex `Cd` (`COLOR`) for per-instance weathering, tinting, and wind variation at zero draw-call cost.

---

## 3. Automatic Houdini PBR Material Translation (`HoudiniPBRMaterialResolver`)

When no custom `.gdshader` is specified, `HoudiniMaterialExtractor` (C++) + `HoudiniPBRMaterialResolver` automatically translate three Houdini shader parameter families into Godot `StandardMaterial3D`:

1. **Principled Shader**: `basecolor`, `metallic`, `rough`, `baseNormal_texture`, `baseNormal_scale`, `emitcolor`, `emitint`, `occlusion_texture`, `opac`, `coat`, `coatrough`.
2. **OpenGL Material (`ogl_*`)**: `ogl_diff`, `ogl_tex1`, `ogl_metallic`, `ogl_rough`, `ogl_normalmap`, `ogl_emit`, `ogl_occlusionmap`, `ogl_alpha`, `ogl_coat_intensity`.
3. **Houdini 22.0 Copernicus / MaterialX**: `base_color`, `metalness`, `specular_roughness`, `normal_texture`, `emission_color`, `opacity`.

Per-surface `godot_material_param_*` overrides also work on `StandardMaterial3D` properties (e.g. `f@godot_material_param_roughness = 0.25`, `v@godot_material_param_albedo_color = {0.2, 0.8, 0.4}`).

---

## 4. Bidirectional Copernicus (COPs) Textures (`HoudiniCopOutput` & `HoudiniCopTextureOutput`)

GodotHAPI wraps HAPI 9.0 COP APIs for lossless 2D texture transfer in both directions:

### Extracting Textures from Houdini COPs -> Godot
Supports `PNG`, `BMP`, `TGA`, and **32-bit float `RAW_FLOAT32` (`Image.FORMAT_RGBAF`)** for HDR heightmaps, masks, and flow maps:

```gdscript
var tex := await HoudiniCopTextureOutput.fetch_texture(
	self, cop_node_id, "C", HoudiniCopOutput.FORMAT_RAW_FLOAT32
)
my_shader_material.set_shader_parameter(&"heightmap", tex)
```

### Uploading Godot `Image` / `Texture2D` -> Houdini COPs
```gdscript
var cop_id := await HoudiniCopTextureOutput.upload_texture_to_cop(
	self, my_godot_texture, "godot_mask_input"
)
```

---

[← Outputs & Data](outputs-meshes-instancing.md) | [Docs Home](README.md) | [Next: Sync, Baking, 3D Handles & Shelf Tools →](sync-baking-handles-shelf.md)
