# 材质、自定义 Godot `.gdshader` 与 Copernicus (COPs)

[English](../en/materials-shaders-cops.md) | **简体中文** | [文档首页](README.md)

---

## 1. 可插拔材质解析链（`HoudiniMaterialResolver`）

每个网格表面按以下优先级依次解析 Godot `Material`：

1. **`houdini_custom_shader`（优先级 75 — `HoudiniCustomShaderResolver`）**：原生适配你在 Godot 里自己编写的 `.gdshader` 或 `.tres` `ShaderMaterial` 模板，自动内省 `uniform` 并绑定 Houdini 参数与贴图。
2. **`houdini_pbr_and_overrides`（优先级 50 — `HoudiniPBRMaterialResolver`）**：加载已有材质路径、自动翻译 Houdini 三大 PBR 材质家族，并安全应用 `godot_material_param_*` 单面覆写（绝不污染磁盘原 `.tres`）。
3. **内置路径加载器（兜底）**：加载 `s@godot_material` 指向的 `res://...` 材质资源。

---

## 2. 适配你自己的自定义 Godot `.gdshader` / `ShaderMaterial`

GodotHAPI 把开发者手写的 `.gdshader` 当作一等公民，不强行生成难以维护的自动着色器代码，而是让你用最自然的方式把 Houdini 数据喂给自己的 Shader。

### 第一步：在 Houdini 中指向你的自定义 Shader

在 Primitive Wrangle（或 Detail 属性）中任选一种方式指定：

```c
// 方式 1：直接指向你写的 .gdshader 文件
s@godot_shader = "res://shaders/triplanar_rock.gdshader";

// 方式 2：指向你预配置好的 ShaderMaterial .tres 模板（每个表面自动安全 duplicate，不改原文件）
s@godot_shader_material = "res://materials/triplanar_rock_mat.tres";

// 方式 3：直接写在 godot_material 上（同样会自动识别 .gdshader 与 ShaderMaterial）
s@godot_material = "res://shaders/triplanar_rock.gdshader";
```

### 第二步：用 Houdini 属性驱动自定义 `uniform`

所有以 `godot_shader_param_`、`godot_shader_tex_` 或 `godot_material_param_` 为前缀的属性，都会精确绑定到你 `.gdshader` 里声明的同名 `uniform`：

```c
// 标量 / 向量 / 颜色 uniform
f@godot_shader_param_moss_amount = 0.75;
v@godot_shader_param_tint_color = set(0.85, 0.92, 0.78);
i@godot_shader_param_use_triplanar = 1;

// 贴图（sampler2D）uniform：直接填写 Godot res:// 路径
s@godot_shader_tex_albedo_tex = "res://textures/rock_albedo.png";
s@godot_shader_tex_normal_map = "res://textures/rock_normal.png";
```

### 第三步：语义别名自动匹配（`bind_houdini_to_custom_shader`）

当把 Houdini 提取的材质参数或 COPs 贴图绑定到你的自定义 `ShaderMaterial` 时，`HoudiniCustomShaderResolver` 会调用 `shader.get_shader_uniform_list()` 自动内省声明的 `uniform`，优先精确匹配名称，并自动适配常见 Godot `.gdshader` 命名习惯：

| 语义槽位 | 自动匹配的 `.gdshader` `uniform` 别名 |
| :--- | :--- |
| **反照率贴图（Albedo）** | `albedo_tex`, `albedo_texture`, `base_color_tex`, `base_color_texture`, `basecolor_texture`, `diffuse_tex`, `diffuse_texture`, `main_tex`, `texture_albedo`, `color_tex` |
| **法线贴图（Normal）** | `normal_tex`, `normal_texture`, `normal_map`, `texture_normal`, `baseNormal_texture`, `bump_tex` |
| **粗糙度贴图（Roughness）** | `roughness_tex`, `roughness_texture`, `rough_tex`, `rough_texture`, `texture_roughness` |
| **金属度贴图（Metallic）** | `metallic_tex`, `metallic_texture`, `metal_tex`, `metalness_tex`, `texture_metallic` |
| **环境光遮蔽（AO）** | `ao_tex`, `ao_texture`, `occlusion_tex`, `occlusion_texture`, `texture_ambient_occlusion` |
| **自发光贴图（Emission）** | `emission_tex`, `emission_texture`, `emissive_tex`, `texture_emission` |
| **高度 / 置换（Height）** | `height_tex`, `height_texture`, `displacement_tex`, `heightmap`, `texture_height` |
| **通道打包（ORM / ARM）** | `orm_tex`, `orm_texture`, `packed_orm`, `arm_tex` |
| **标量与颜色参数** | `albedo_color`/`base_color`/`tint`、`roughness`/`rough`、`metallic`/`metalness`、`emission_color`、`emission_energy`、`normal_scale`、`opacity`/`alpha` |

```gdscript
# 在脚本中把 Houdini 材质参数与 COPs Image 绑定到你的自定义 ShaderMaterial
var bound := HoudiniCustomShaderResolver.bind_houdini_to_custom_shader(
	my_shader_material,
	houdini_mat_info["parms"],
	{"albedo": cop_albedo_img, "normal": cop_normal_img},
	true # 自动复制，绝不修改磁盘上的原始模板
)
```

> **实战建议**：将自定义 `.gdshader` 与 `MultiMeshInstance3D` 的 `godot_custom_data`（着色器内读取 `INSTANCE_CUSTOM`）以及顶点色 `Cd`（着色器内读取 `COLOR`）搭配使用，即可零 Draw Call 增量实现每实例风摆、风化、苔藓混合与色相微调。

---

## 3. Houdini PBR 材质自动翻译（`HoudiniPBRMaterialResolver`）

未指定自定义 `.gdshader` 时，`HoudiniMaterialExtractor`（C++）+ `HoudiniPBRMaterialResolver` 自动将 Houdini 三大材质体系翻译为 Godot `StandardMaterial3D`：

1. **Principled Shader**：`basecolor`、`metallic`、`rough`、`baseNormal_texture`、`baseNormal_scale`、`emitcolor`、`emitint`、`occlusion_texture`、`opac`、`coat`、`coatrough`。
2. **OpenGL 材质（`ogl_*`）**：`ogl_diff`、`ogl_tex1`、`ogl_metallic`、`ogl_rough`、`ogl_normalmap`、`ogl_emit`、`ogl_occlusionmap`、`ogl_alpha`、`ogl_coat_intensity`。
3. **Houdini 22.0 Copernicus / MaterialX**：`base_color`、`metalness`、`specular_roughness`、`normal_texture`、`emission_color`、`opacity`。

同时支持 `godot_material_param_*` 对 `StandardMaterial3D` 属性做单面动态覆写（如 `f@godot_material_param_roughness = 0.25`）。

---

## 4. Copernicus (COPs) 双向纹理通道（`HoudiniCopOutput` & `HoudiniCopTextureOutput`）

基于 HAPI 9.0 COP 接口实现 Houdini COPs 与 Godot `Image` / `ImageTexture` 的无损双向传输：

### 从 Houdini COPs 拉取纹理到 Godot
支持 `PNG`、`BMP`、`TGA` 以及 **32-bit 浮点 `RAW_FLOAT32`（`Image.FORMAT_RGBAF`）**（适合 HDR 高度图、遮罩与 FlowMap）：

```gdscript
var tex := await HoudiniCopTextureOutput.fetch_texture(
	self, cop_node_id, "C", HoudiniCopOutput.FORMAT_RAW_FLOAT32
)
my_shader_material.set_shader_parameter(&"heightmap", tex)
```

### 从 Godot 上传 `Image` / `Texture2D` 到 Houdini COPs
```gdscript
var cop_id := await HoudiniCopTextureOutput.upload_texture_to_cop(
	self, my_godot_texture, "godot_mask_input"
)
```

---

[← 输出系统与数据资产](outputs-meshes-instancing.md) | [文档首页](README.md) | [下一章：同步、烘焙、3D 手柄与工具架 →](sync-baking-handles-shelf.md)
