@tool
class_name HoudiniCustomShaderResolver
extends RefCounted

## Custom Godot [Shader] / [ShaderMaterial] Adapter (#2), plugged into [HoudiniMaterialResolver] (priority 75).
##
## Adapts any user-authored Godot [code].gdshader[/code] or [ShaderMaterial] to Houdini outputs:
## - [code]godot_shader[/code]: path to a user's [code].gdshader[/code] or [Shader] resource
## - [code]godot_shader_material[/code] (or [code]godot_material[/code] pointing to a [ShaderMaterial]):
##   duplicates the user's template [ShaderMaterial] without mutating the disk asset
## - [code]godot_shader_param_<uniform>[/code] & [code]godot_material_param_<uniform>[/code]:
##   direct uniform binding (scalars, vectors, colors, and [code]res://[/code] texture paths)
## - [code]godot_shader_tex_<uniform>[/code]: direct texture uniform binding (Resource path or [Texture2D]/[Image])
## - Automatic semantic texture & PBR parameter alias matching against the shader's declared uniforms

const SHADER_ATTRIB := "godot_shader"
const SHADER_MAT_ATTRIB := "godot_shader_material"
const SHADER_PARAM_PREFIX := "godot_shader_param_"
const SHADER_TEX_PREFIX := "godot_shader_tex_"
const MAT_PARAM_PREFIX := "godot_material_param_"

## Canonical Houdini semantic slot -> common user .gdshader uniform aliases.
const SEMANTIC_TEXTURE_ALIASES := {
	"albedo": ["albedo_tex", "albedo_texture", "base_color_tex", "base_color_texture", "basecolor_texture", "diffuse_tex", "diffuse_texture", "main_tex", "texture_albedo", "color_tex"],
	"normal": ["normal_tex", "normal_texture", "normal_map", "texture_normal", "baseNormal_texture", "bump_tex"],
	"roughness": ["roughness_tex", "roughness_texture", "rough_tex", "rough_texture", "texture_roughness"],
	"metallic": ["metallic_tex", "metallic_texture", "metal_tex", "metalness_tex", "texture_metallic"],
	"ao": ["ao_tex", "ao_texture", "occlusion_tex", "occlusion_texture", "texture_ambient_occlusion"],
	"emission": ["emission_tex", "emission_texture", "emissive_tex", "texture_emission"],
	"height": ["height_tex", "height_texture", "displacement_tex", "heightmap", "texture_height"],
	"orm": ["orm_tex", "orm_texture", "packed_orm", "arm_tex"],
}

const SEMANTIC_SCALAR_ALIASES := {
	"albedo_color": ["albedo_color", "base_color", "basecolor", "tint", "color", "modulate"],
	"roughness": ["roughness", "rough", "specular_roughness"],
	"metallic": ["metallic", "metalness"],
	"emission_color": ["emission_color", "emission", "emitcolor"],
	"emission_energy": ["emission_energy", "emission_strength", "emitint"],
	"normal_scale": ["normal_scale", "normal_strength", "baseNormal_scale"],
	"opacity": ["opacity", "alpha", "opac"],
}

static var _registered: bool = false


static func ensure_registered() -> void:
	if _registered:
		return
	_registered = true
	HoudiniMaterialResolver.register_resolver("houdini_custom_shader", 75, _resolve_custom_shader)


static func _resolve_custom_shader(material_key: Variant, surface_data: Dictionary, _context: HoudiniOutputContext) -> Material:
	var base_mat: ShaderMaterial = null

	# 1. Explicit godot_shader_material attribute
	var sm_path := _first_string(surface_data, SHADER_MAT_ATTRIB)
	if not sm_path.is_empty() and ResourceLoader.exists(sm_path):
		var loaded := load(sm_path)
		if loaded is ShaderMaterial:
			base_mat = loaded.duplicate() as ShaderMaterial

	# 2. Explicit godot_shader (.gdshader / Shader) attribute
	if base_mat == null:
		var sh_path := _first_string(surface_data, SHADER_ATTRIB)
		if not sh_path.is_empty() and ResourceLoader.exists(sh_path):
			var loaded := load(sh_path)
			if loaded is Shader:
				base_mat = ShaderMaterial.new()
				base_mat.shader = loaded

	# 3. material_key itself points to a .gdshader or ShaderMaterial
	if base_mat == null and material_key is String and not (material_key as String).is_empty():
		var mk := material_key as String
		if ResourceLoader.exists(mk):
			var loaded := load(mk)
			if loaded is Shader:
				base_mat = ShaderMaterial.new()
				base_mat.shader = loaded
			elif loaded is ShaderMaterial:
				base_mat = loaded.duplicate() as ShaderMaterial

	if base_mat == null:
		return null

	return apply_surface_bindings(base_mat, surface_data)


## Applies all [code]godot_shader_param_*[/code], [code]godot_shader_tex_*[/code], and
## [code]godot_material_param_*[/code] bindings from [param surface_data] onto [param shader_mat].
static func apply_surface_bindings(shader_mat: ShaderMaterial, surface_data: Dictionary, duplicate_first: bool = false) -> ShaderMaterial:
	if shader_mat == null:
		return null
	var mat := (shader_mat.duplicate() as ShaderMaterial) if duplicate_first else shader_mat
	var uniform_types := inspect_shader_uniforms(mat.shader)

	for raw_key in surface_data.keys():
		var k := str(raw_key)
		var uniform_name := ""
		var force_texture := false
		if k.begins_with(SHADER_PARAM_PREFIX):
			uniform_name = k.substr(SHADER_PARAM_PREFIX.length())
		elif k.begins_with(SHADER_TEX_PREFIX):
			uniform_name = k.substr(SHADER_TEX_PREFIX.length())
			force_texture = true
		elif k.begins_with(MAT_PARAM_PREFIX):
			uniform_name = k.substr(MAT_PARAM_PREFIX.length())
		else:
			continue

		if uniform_name.is_empty():
			continue
		var val := _extract_first_value(surface_data[raw_key])
		if val == null:
			continue

		var expected_type := int(uniform_types.get(uniform_name, -1))
		if force_texture or expected_type == TYPE_OBJECT:
			var tex := _coerce_texture(val)
			if tex != null:
				mat.set_shader_parameter(StringName(uniform_name), tex)
		else:
			mat.set_shader_parameter(StringName(uniform_name), _coerce_uniform_value(val, expected_type))

	return mat


## Binds a semantic texture map (e.g. [code]{"albedo": tex, "normal": tex, "roughness": tex}[/code]
## or Houdini parm names like [code]"basecolor_texture"[/code]) and optional Houdini scalar/color
## parameters automatically onto matching uniforms declared in the user's custom [Shader].
static func bind_houdini_to_custom_shader(shader_mat: ShaderMaterial, houdini_parms: Dictionary = {}, textures: Dictionary = {}, duplicate_first: bool = true) -> ShaderMaterial:
	if shader_mat == null or shader_mat.shader == null:
		return shader_mat
	var mat := (shader_mat.duplicate() as ShaderMaterial) if duplicate_first else shader_mat
	var uniforms := inspect_shader_uniforms(mat.shader)
	if uniforms.is_empty():
		return mat

	# Normalize textures by canonical slot + exact key.
	var slot_textures: Dictionary = {}
	for k in textures.keys():
		var tex := _coerce_texture(textures[k])
		if tex == null:
			continue
		var kl := str(k).to_lower()
		# Exact uniform match first
		if uniforms.has(str(k)):
			mat.set_shader_parameter(StringName(str(k)), tex)
		if kl.contains("albedo") or kl.contains("basecolor") or kl.contains("base_color") or kl.contains("diff") or kl == "ogl_tex1":
			slot_textures["albedo"] = tex
		elif kl.contains("normal") or kl.contains("bump"):
			slot_textures["normal"] = tex
		elif kl.contains("rough"):
			slot_textures["roughness"] = tex
		elif kl.contains("metal"):
			slot_textures["metallic"] = tex
		elif kl.contains("occl") or kl == "ao" or kl.contains("ao_"):
			slot_textures["ao"] = tex
		elif kl.contains("emit") or kl.contains("emiss"):
			slot_textures["emission"] = tex
		elif kl.contains("height") or kl.contains("disp"):
			slot_textures["height"] = tex
		elif kl.contains("orm") or kl.contains("arm"):
			slot_textures["orm"] = tex

	# Match canonical slots to declared shader uniform aliases.
	for slot in slot_textures.keys():
		var aliases: Array = SEMANTIC_TEXTURE_ALIASES.get(slot, [])
		for alias in aliases:
			if uniforms.has(alias):
				mat.set_shader_parameter(StringName(alias), slot_textures[slot])

	# Direct + semantic scalar/color forwarding from houdini_parms.
	var flat := HoudiniPBRMaterialResolver._flatten_parms(houdini_parms)
	for uname in uniforms.keys():
		var expected_type := int(uniforms[uname])
		if expected_type == TYPE_OBJECT:
			continue
		if flat.has(uname):
			var raw = _extract_first_value(flat[uname])
			if raw != null:
				mat.set_shader_parameter(StringName(uname), _coerce_uniform_value(raw, expected_type))

	for canonical in SEMANTIC_SCALAR_ALIASES.keys():
		var aliases: Array = SEMANTIC_SCALAR_ALIASES[canonical]
		var found_val: Variant = null
		for alias in aliases:
			if flat.has(alias):
				found_val = _extract_first_value(flat[alias])
				break
		if found_val == null:
			continue
		for alias in aliases:
			if uniforms.has(alias):
				mat.set_shader_parameter(StringName(alias), _coerce_uniform_value(found_val, int(uniforms[alias])))

	return mat


## Returns [code]{ uniform_name: Variant.Type }[/code] declared in [param shader].
static func inspect_shader_uniforms(shader: Shader) -> Dictionary:
	var result: Dictionary = {}
	if shader == null:
		return result
	var list: Array = shader.get_shader_uniform_list(false)
	for entry in list:
		if entry is Dictionary and entry.has("name"):
			result[str(entry["name"])] = int(entry.get("type", TYPE_NIL))
	return result


static func _first_string(d: Dictionary, key: String) -> String:
	if not d.has(key):
		return ""
	var v := _extract_first_value(d[key])
	return str(v).strip_edges() if v != null else ""


static func _extract_first_value(v: Variant) -> Variant:
	if v is Array:
		return (v as Array)[0] if not (v as Array).is_empty() else null
	if v is PackedStringArray:
		return (v as PackedStringArray)[0] if not (v as PackedStringArray).is_empty() else null
	if v is PackedFloat32Array:
		return (v as PackedFloat32Array)[0] if not (v as PackedFloat32Array).is_empty() else null
	if v is PackedInt32Array:
		return (v as PackedInt32Array)[0] if not (v as PackedInt32Array).is_empty() else null
	if v is PackedVector3Array:
		return (v as PackedVector3Array)[0] if not (v as PackedVector3Array).is_empty() else null
	if v is PackedColorArray:
		return (v as PackedColorArray)[0] if not (v as PackedColorArray).is_empty() else null
	return v


static func _coerce_texture(val: Variant) -> Texture2D:
	if val is Texture2D:
		return val
	if val is Image and not (val as Image).is_empty():
		return ImageTexture.create_from_image(val)
	if val is String and not (val as String).is_empty() and ResourceLoader.exists(val as String):
		var res := load(val as String)
		if res is Texture2D:
			return res
	return null


static func _coerce_uniform_value(val: Variant, expected_type: int) -> Variant:
	match expected_type:
		TYPE_COLOR:
			var c := HoudiniPBRMaterialResolver._to_color(val)
			return c if c != null else val
		TYPE_FLOAT:
			return float(val) if (val is int or val is float) else val
		TYPE_INT:
			return int(val) if (val is int or val is float) else val
		TYPE_BOOL:
			return bool(val)
		TYPE_VECTOR3:
			if val is Color:
				return Vector3(val.r, val.g, val.b)
			if val is Array and (val as Array).size() >= 3:
				return Vector3(float(val[0]), float(val[1]), float(val[2]))
		TYPE_VECTOR2:
			if val is Array and (val as Array).size() >= 2:
				return Vector2(float(val[0]), float(val[1]))
	return val
