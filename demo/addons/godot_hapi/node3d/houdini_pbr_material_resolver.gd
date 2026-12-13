@tool
class_name HoudiniPBRMaterialResolver
extends RefCounted

## Automatic Houdini -> Godot PBR material translator and attribute-driven parameter override
## plugin (P1.6), plugging cleanly into [HoudiniMaterialResolver].
##
## Supports three Houdini shader parameter families (matching Unity's HEU_Defines):
## 1. Principled Shader (basecolor, metallic, rough, baseNormal_texture, emitcolor, opac, ...)
## 2. OpenGL Material (ogl_diff, ogl_metallic, ogl_rough, ogl_normalmap, ogl_emit, ogl_alpha, ...)
## 3. Houdini 22.0 Copernicus / MaterialX (base_color, metalness, specular_roughness, normal, ...)
##
## Also applies [code]godot_material_param_*[/code] surface overrides to both [StandardMaterial3D]
## properties and [ShaderMaterial] shader uniforms (UE v3 pattern).

const PARAM_OVERRIDE_PREFIX := "godot_material_param_"

static var _registered: bool = false


static func ensure_registered() -> void:
	if _registered:
		return
	_registered = true
	HoudiniMaterialResolver.register_resolver("houdini_pbr_and_overrides", 50, _resolve_with_overrides)


## Translates a Houdini material parameter dictionary (as returned by HoudiniMaterialExtractor)
## and optional { parm_name: Image } texture map into a Godot [StandardMaterial3D].
static func translate_houdini_parms(parms: Dictionary, extracted_textures: Dictionary = {}) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	var flat: Dictionary = _flatten_parms(parms)

	# 1. Albedo / Base Color (Principled -> MaterialX/CPM -> OpenGL)
	var base_col: Variant = _first_color(flat, ["basecolor", "base_color", "ogl_diff", "diff_color"])
	if base_col is Color:
		mat.albedo_color = base_col

	var albedo_tex := _resolve_texture(flat, extracted_textures,
		["basecolor_texture", "base_color_texture", "ogl_tex1", "map_basecolor"],
		["basecolor_useTexture", "ogl_use_tex1"])
	if albedo_tex != null:
		mat.albedo_texture = albedo_tex

	# 2. Metallic
	var metallic_val: Variant = _first_float(flat, ["metallic", "metalness", "ogl_metallic"])
	if metallic_val != null:
		mat.metallic = clampf(float(metallic_val), 0.0, 1.0)

	var metallic_tex := _resolve_texture(flat, extracted_textures,
		["metallic_texture", "metalness_texture", "ogl_metallicmap"],
		["metallic_useTexture", "ogl_use_metallicmap"])
	if metallic_tex != null:
		mat.metallic_texture = metallic_tex
		mat.metallic = 1.0

	# 3. Roughness
	var rough_val: Variant = _first_float(flat, ["rough", "specular_roughness", "ogl_rough"])
	if rough_val != null:
		mat.roughness = clampf(float(rough_val), 0.0, 1.0)

	var rough_tex := _resolve_texture(flat, extracted_textures,
		["rough_texture", "specular_roughness_texture", "ogl_roughmap"],
		["rough_useTexture", "ogl_use_roughmap"])
	if rough_tex != null:
		mat.roughness_texture = rough_tex

	# 4. Normal Map
	var normal_tex := _resolve_texture(flat, extracted_textures,
		["baseNormal_texture", "normal_texture", "ogl_normalmap"],
		["baseNormal_enabled", "ogl_use_normalmap"])
	if normal_tex != null:
		mat.normal_enabled = true
		mat.normal_texture = normal_tex
		var nscale: Variant = _first_float(flat, ["baseNormal_scale", "ogl_normalmap_scale"])
		if nscale != null:
			mat.normal_scale = float(nscale)

	# 5. Emission
	var emit_col: Variant = _first_color(flat, ["emitcolor", "emission_color", "ogl_emit"])
	var emit_int: Variant = _first_float(flat, ["emitint", "emission", "ogl_emitint"])
	var emit_tex := _resolve_texture(flat, extracted_textures,
		["emitcolor_texture", "emission_color_texture", "ogl_emitmap"],
		["emitcolor_useTexture", "ogl_use_emitmap"])
	if (emit_col is Color and (emit_col.r > 0.001 or emit_col.g > 0.001 or emit_col.b > 0.001)) or emit_tex != null:
		mat.emission_enabled = true
		if emit_col is Color:
			mat.emission = emit_col
		if emit_int != null:
			mat.emission_energy_multiplier = float(emit_int)
		if emit_tex != null:
			mat.emission_texture = emit_tex

	# 6. Ambient Occlusion
	var ao_tex := _resolve_texture(flat, extracted_textures,
		["occlusion_texture", "ogl_occlusionmap"],
		["occlusion_useTexture", "ogl_use_occlusionmap"])
	if ao_tex != null:
		mat.ao_enabled = true
		mat.ao_texture = ao_tex

	# 7. Opacity / Alpha Transparency
	var alpha_val: Variant = _first_float(flat, ["opac", "opacity", "ogl_alpha"])
	if alpha_val != null and float(alpha_val) < 0.999:
		mat.albedo_color.a = clampf(float(alpha_val), 0.0, 1.0)
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA

	# 8. Clearcoat
	var coat_val: Variant = _first_float(flat, ["coat", "ogl_coat_intensity"])
	if coat_val != null and float(coat_val) > 0.001:
		mat.clearcoat_enabled = true
		mat.clearcoat = clampf(float(coat_val), 0.0, 1.0)
		var coat_rough: Variant = _first_float(flat, ["coatrough", "coat_roughness", "ogl_coat_rough"])
		if coat_rough != null:
			mat.clearcoat_roughness = clampf(float(coat_rough), 0.0, 1.0)

	return mat


## Applies any [code]godot_material_param_*[/code] keys in [param surface_data] onto a duplicate
## of [param base_material] (never mutating shared disk resources).
static func apply_material_overrides(base_material: Material, surface_data: Dictionary) -> Material:
	if base_material == null or surface_data.is_empty():
		return base_material

	var overrides: Dictionary = {}
	for k in surface_data.keys():
		var ks := str(k)
		if ks.begins_with(PARAM_OVERRIDE_PREFIX):
			var param_name := ks.trim_prefix(PARAM_OVERRIDE_PREFIX)
			var raw: Variant = surface_data[k]
			var val: Variant = raw[0] if (raw is Array and not raw.is_empty()) else raw
			if not param_name.is_empty() and val != null:
				overrides[param_name] = val

	if overrides.is_empty():
		return base_material

	var mat := base_material.duplicate(false) as Material
	if mat is ShaderMaterial:
		for pname in overrides.keys():
			mat.set_shader_parameter(StringName(pname), overrides[pname])
	elif mat is StandardMaterial3D:
		for pname in overrides.keys():
			var val: Variant = overrides[pname]
			if pname == "albedo_color" or pname == "emission":
				val = _to_color(val)
			if pname in mat:
				mat.set(pname, val)
	return mat


static func _resolve_with_overrides(material_key: Variant, surface_data: Dictionary, _context: Variant) -> Material:
	var base_mat: Material = null
	if material_key is Dictionary:
		base_mat = translate_houdini_parms(material_key)
	elif material_key is String or material_key is StringName:
		var path := str(material_key)
		if not path.is_empty() and ResourceLoader.exists(path):
			var res := load(path)
			if res is Material:
				base_mat = res

	if base_mat == null and _has_override_keys(surface_data):
		base_mat = StandardMaterial3D.new()

	if base_mat == null:
		return null
	return apply_material_overrides(base_mat, surface_data)


static func _has_override_keys(surface_data: Dictionary) -> bool:
	for k in surface_data.keys():
		if str(k).begins_with(PARAM_OVERRIDE_PREFIX):
			return true
	return false


static func _flatten_parms(parms: Dictionary) -> Dictionary:
	var flat: Dictionary = {}
	for k in parms.keys():
		var entry = parms[k]
		if entry is Dictionary:
			if entry.has("values"):
				flat[str(entry.get("name", k))] = entry["values"]
			for child in entry.get("children", []):
				if child is Dictionary:
					var sub := _flatten_parms({str(child.get("name", "")): child})
					for sk in sub.keys():
						flat[sk] = sub[sk]
		else:
			flat[str(k)] = entry
	return flat


static func _first_float(flat: Dictionary, keys: Array) -> Variant:
	for k in keys:
		if flat.has(k):
			var v = flat[k]
			if v is Array and not v.is_empty():
				return float(v[0])
			if v is float or v is int:
				return float(v)
	return null


static func _first_color(flat: Dictionary, keys: Array) -> Variant:
	for k in keys:
		if flat.has(k):
			var c := _to_color(flat[k])
			if c != null:
				return c
	return null


static func _to_color(v: Variant) -> Variant:
	if v is Color:
		return v
	if v is Vector3:
		return Color(v.x, v.y, v.z, 1.0)
	if v is Vector4:
		return Color(v.x, v.y, v.z, v.w)
	if v is Array and v.size() >= 3:
		var a := float(v[3]) if v.size() >= 4 else 1.0
		return Color(float(v[0]), float(v[1]), float(v[2]), a)
	return null


static func _resolve_texture(flat: Dictionary, extracted_textures: Dictionary, tex_keys: Array, use_keys: Array) -> Texture2D:
	# Respect explicit useTexture toggle if set to 0.
	for uk in use_keys:
		if flat.has(uk):
			var uv = flat[uk]
			var flag := int(uv[0]) if (uv is Array and not uv.is_empty()) else int(uv)
			if flag == 0:
				return null

	for tk in tex_keys:
		if extracted_textures.has(tk):
			var tex_val = extracted_textures[tk]
			if tex_val is Texture2D:
				return tex_val
			if tex_val is Image and not tex_val.is_empty():
				return ImageTexture.create_from_image(tex_val)
		if flat.has(tk):
			var raw = flat[tk]
			var path := str(raw[0]) if (raw is Array and not raw.is_empty()) else str(raw)
			if not path.is_empty() and ResourceLoader.exists(path):
				var loaded := load(path)
				if loaded is Texture2D:
					return loaded
	return null
