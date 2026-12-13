Materials, Custom Shaders & Copernicus (COPs)
=============================================

GodotHAPI resolves materials through a priority-ordered ``HoudiniMaterialResolver`` stack:

1. **Custom Shader Resolver** (``houdini_custom_shader``, Priority 75) — adapts user-authored
   ``.gdshader`` files and ``ShaderMaterial`` ``.tres`` templates.
2. **Automatic PBR Resolver** (``houdini_pbr_and_overrides``, Priority 50) — translates Houdini
   Principled, OpenGL (``ogl_*``), and Copernicus/MaterialX shaders into ``StandardMaterial3D``
   and applies ``godot_material_param_*`` overrides.
3. **Resource Path Fallback** — loads existing ``res://`` materials via ``s@godot_material``.

Custom Godot ``.gdshader`` & ``ShaderMaterial`` Binding
-------------------------------------------------------

Point Houdini surfaces directly to your own ``.gdshader`` or ``ShaderMaterial`` template:

.. code-block:: c

   // Primitive wrangle
   s@godot_shader = "res://shaders/triplanar_rock.gdshader";
   // or s@godot_shader_material = "res://materials/triplanar_rock_mat.tres";

   f@godot_shader_param_moss_amount = 0.75;
   v@godot_shader_param_tint_color = set(0.85, 0.92, 0.78);
   s@godot_shader_tex_albedo_tex = "res://textures/rock_albedo.png";

``HoudiniCustomShaderResolver`` duplicates templates safely (never mutating disk ``.tres`` files)
and introspects ``shader.get_shader_uniform_list()`` to match both exact uniform names and
common semantic PBR aliases (``albedo_tex``, ``normal_map``, ``roughness_tex``, ``metallic_tex``,
``ao_tex``, ``emission_tex``, ``heightmap``, ``orm_tex``).

Automatic Houdini PBR Material Translation
------------------------------------------

When no custom ``.gdshader`` is specified, ``HoudiniMaterialExtractor`` (C++) and
``HoudiniPBRMaterialResolver`` automatically translate:

- **Principled Shader** (``basecolor``, ``metallic``, ``rough``, ``baseNormal_texture``,
  ``emitcolor``, ``occlusion_texture``, ``opac``, ``coat``)
- **OpenGL Material** (``ogl_diff``, ``ogl_tex1``, ``ogl_metallic``, ``ogl_rough``, ``ogl_normalmap``)
- **Houdini 22.0 Copernicus / MaterialX** (``base_color``, ``metalness``, ``specular_roughness``,
  ``normal_texture``, ``emission_color``, ``opacity``)

Per-surface ``godot_material_param_<name>`` overrides also apply to ``StandardMaterial3D``
properties (for example ``f@godot_material_param_roughness = 0.25``).

Bidirectional Copernicus (COPs) Textures
----------------------------------------

``HoudiniCopOutput`` (C++) and ``HoudiniCopTextureOutput`` transfer 2D textures between Houdini COPs
and Godot in ``PNG``, ``BMP``, ``TGA``, and 32-bit float ``RAW_FLOAT32`` (``Image.FORMAT_RGBAF``):

.. code-block:: gdscript

   # Fetch 32-bit float COP output into Godot ImageTexture
   var tex := await HoudiniCopTextureOutput.fetch_texture(
       self, cop_node_id, "C", HoudiniCopOutput.FORMAT_RAW_FLOAT32
   )

   # Upload Godot Image / Texture2D into Houdini COPs
   var cop_id := await HoudiniCopTextureOutput.upload_texture_to_cop(
       self, my_godot_texture, "godot_mask_input"
   )
