@tool
class_name HoudiniMeshOptimizer
extends RefCounted

## Incremental Surface Diff & Automatic Godot Render Optimization (#3).
##
## Features:
## - Deterministic surface-group content signature so unchanged MeshInstance3Ds survive recooks untouched
## - Automatic Godot 4 Mesh LOD generation via [ImporterMesh.generate_lods] ([code]godot_auto_lod[/code])
## - Automatic Lightmap UV2 unwrap via [ArrayMesh.lightmap_unwrap] ([code]godot_generate_uv2[/code])
## - Automatic [OccluderInstance3D] + [ArrayOccluder3D] generation ([code]godot_generate_occluder[/code]
##   or Houdini primitive group [code]occluder_geo*[/code])
## - Visibility range controls ([code]godot_visibility_range_begin[/code] / [code]godot_visibility_range_end[/code])

const SURFACE_HASH_META := &"godot_surface_hash"
const OCCLUDER_NODE_NAME := "HoudiniOccluder3D"


## Computes a fast deterministic signature over a { material_key: surface_dict } group.
## Uses FNV-1a style hashing over vertex/normal/UV/index sizes & byte digests + material/collision metadata.
static func compute_surfaces_signature(surfaces: Dictionary) -> String:
	var h := HashingContext.new()
	h.start(HashingContext.HASH_SHA256)

	var keys: Array = surfaces.keys()
	keys.sort_custom(func(a, b) -> bool: return str(a) < str(b))

	for mk in keys:
		h.update(("MK:" + str(mk) + "\n").to_utf8_buffer())
		var surf = surfaces[mk]
		if not (surf is Dictionary):
			continue
		var s_arr = surf.get("surface_array")
		if s_arr is Array and s_arr.size() == Mesh.ARRAY_MAX:
			var verts = s_arr[Mesh.ARRAY_VERTEX]
			if verts is PackedVector3Array:
				var vb := (verts as PackedVector3Array).to_byte_array()
				h.update(("V:" + str(vb.size()) + ":").to_utf8_buffer())
				h.update(vb)
			var norms = s_arr[Mesh.ARRAY_NORMAL]
			if norms is PackedVector3Array:
				var nb := (norms as PackedVector3Array).to_byte_array()
				h.update(("N:" + str(nb.size()) + ":").to_utf8_buffer())
				h.update(nb)
			var tangents = s_arr[Mesh.ARRAY_TANGENT]
			if tangents is PackedFloat32Array:
				var tb := (tangents as PackedFloat32Array).to_byte_array()
				h.update(("T:" + str(tb.size()) + ":").to_utf8_buffer())
				h.update(tb)
			var uvs = s_arr[Mesh.ARRAY_TEX_UV]
			if uvs is PackedVector2Array:
				var ub := (uvs as PackedVector2Array).to_byte_array()
				h.update(("UV:" + str(ub.size()) + ":").to_utf8_buffer())
				h.update(ub)
			var uv2s = s_arr[Mesh.ARRAY_TEX_UV2]
			if uv2s is PackedVector2Array:
				var u2b := (uv2s as PackedVector2Array).to_byte_array()
				h.update(("UV2:" + str(u2b.size()) + ":").to_utf8_buffer())
				h.update(u2b)
			var colors = s_arr[Mesh.ARRAY_COLOR]
			if colors is PackedColorArray:
				var cb := (colors as PackedColorArray).to_byte_array()
				h.update(("C:" + str(cb.size()) + ":").to_utf8_buffer())
				h.update(cb)
			var idx = s_arr[Mesh.ARRAY_INDEX]
			if idx is PackedInt32Array:
				var ib := (idx as PackedInt32Array).to_byte_array()
				h.update(("I:" + str(ib.size()) + ":").to_utf8_buffer())
				h.update(ib)
		var meta_keys: Array = surf.keys()
		meta_keys.sort_custom(func(a, b) -> bool: return str(a) < str(b))
		for meta_k in meta_keys:
			if str(meta_k) == "surface_array":
				continue
			h.update(("M:" + str(meta_k) + "=" + str(surf[meta_k]) + "\n").to_utf8_buffer())

	return h.finish().hex_encode()


## Generates hardware Mesh LODs on [param mesh] using Godot 4's native [ImporterMesh].
static func generate_auto_lods(mesh: ArrayMesh, normal_merge_angle: float = 60.0, normal_split_angle: float = 25.0) -> ArrayMesh:
	if mesh == null or mesh.get_surface_count() == 0:
		return mesh
	var importer := ImporterMesh.new()
	for s in range(mesh.get_surface_count()):
		var arrays := mesh.surface_get_arrays(s)
		var mat := mesh.surface_get_material(s)
		var sname := mesh.surface_get_name(s)
		importer.add_surface(mesh.surface_get_primitive_type(s), arrays, [], {}, mat, sname)
	importer.generate_lods(normal_merge_angle, normal_split_angle, [])
	var optimized := importer.get_mesh()
	return optimized if optimized != null and optimized.get_surface_count() > 0 else mesh


## Unwraps Lightmap UV2 onto [param mesh] if requested. Returns OK on success.
static func generate_lightmap_uv2(mesh: ArrayMesh, texel_size: float = 0.2) -> Error:
	if mesh == null or mesh.get_surface_count() == 0:
		return ERR_INVALID_PARAMETER
	return mesh.lightmap_unwrap(Transform3D.IDENTITY, maxf(texel_size, 0.01))


## Builds an [ArrayOccluder3D] from [param mesh] and attaches an [OccluderInstance3D] under [param mesh_inst].
static func attach_occluder(mesh_inst: MeshInstance3D, context: HoudiniOutputContext = null, hide_visual_mesh: bool = false) -> OccluderInstance3D:
	if mesh_inst == null or mesh_inst.mesh == null:
		return null
	var mesh := mesh_inst.mesh
	var all_verts := PackedVector3Array()
	var all_indices := PackedInt32Array()

	for s in range(mesh.get_surface_count()):
		var arr := mesh.surface_get_arrays(s)
		if arr.size() <= Mesh.ARRAY_VERTEX:
			continue
		var verts = arr[Mesh.ARRAY_VERTEX]
		if not (verts is PackedVector3Array) or (verts as PackedVector3Array).is_empty():
			continue
		var base_offset := all_verts.size()
		all_verts.append_array(verts)
		var idx = arr[Mesh.ARRAY_INDEX] if arr.size() > Mesh.ARRAY_INDEX else null
		if idx is PackedInt32Array and not (idx as PackedInt32Array).is_empty():
			for v_idx in (idx as PackedInt32Array):
				all_indices.append(base_offset + v_idx)
		else:
			for v_i in range((verts as PackedVector3Array).size()):
				all_indices.append(base_offset + v_i)

	if all_verts.is_empty() or all_indices.size() < 3:
		return null

	var occluder := ArrayOccluder3D.new()
	occluder.set_arrays(all_verts, all_indices)

	var existing := mesh_inst.get_node_or_null(OCCLUDER_NODE_NAME) as OccluderInstance3D
	var occ_node := existing if existing != null else OccluderInstance3D.new()
	occ_node.name = OCCLUDER_NODE_NAME
	occ_node.occluder = occluder
	if existing == null:
		mesh_inst.add_child(occ_node)
		if context != null:
			context.own(occ_node)

	if hide_visual_mesh:
		mesh_inst.visible = false
	return occ_node


## Applies attribute-driven Auto LOD, Lightmap UV2, Occluder, and Visibility Range optimizations.
static func apply_optimizations(mesh_inst: MeshInstance3D, surface_meta: Dictionary, context: HoudiniOutputContext = null) -> void:
	if mesh_inst == null or surface_meta.is_empty():
		return

	# 1. Auto LODs
	if _first_int(surface_meta, "godot_auto_lod", 0) != 0 and mesh_inst.mesh is ArrayMesh:
		var merge_angle := _first_float(surface_meta, "godot_lod_merge_angle", 60.0)
		var split_angle := _first_float(surface_meta, "godot_lod_split_angle", 25.0)
		mesh_inst.mesh = generate_auto_lods(mesh_inst.mesh as ArrayMesh, merge_angle, split_angle)

	# 2. Lightmap UV2 unwrap
	if _first_int(surface_meta, "godot_generate_uv2", 0) != 0 and mesh_inst.mesh is ArrayMesh:
		var texel := _first_float(surface_meta, "godot_uv2_texel_size", 0.2)
		if generate_lightmap_uv2(mesh_inst.mesh as ArrayMesh, texel) == OK:
			mesh_inst.gi_mode = GeometryInstance3D.GI_MODE_STATIC

	# 3. OccluderInstance3D (attribute or occluder_geo* primitive group)
	var prim_groups: PackedStringArray = surface_meta.get("godot_prim_groups", PackedStringArray())
	var has_occ_group := false
	var rendered_occ_group := false
	for g in prim_groups:
		var gl := g.to_lower()
		if gl.begins_with("rendered_occluder_geo"):
			has_occ_group = true
			rendered_occ_group = true
		elif gl.begins_with("occluder_geo"):
			has_occ_group = true
	if _first_int(surface_meta, "godot_generate_occluder", 0) != 0 or has_occ_group:
		attach_occluder(mesh_inst, context, has_occ_group and not rendered_occ_group)

	# 4. Visibility Range
	if surface_meta.has("godot_visibility_range_begin"):
		mesh_inst.visibility_range_begin = _first_float(surface_meta, "godot_visibility_range_begin", 0.0)
	if surface_meta.has("godot_visibility_range_end"):
		mesh_inst.visibility_range_end = _first_float(surface_meta, "godot_visibility_range_end", 0.0)


static func _first_int(d: Dictionary, key: String, fallback: int) -> int:
	if not d.has(key):
		return fallback
	var v = d[key]
	if v is Array:
		return int(v[0]) if not (v as Array).is_empty() else fallback
	return int(v)


static func _first_float(d: Dictionary, key: String, fallback: float) -> float:
	if not d.has(key):
		return fallback
	var v = d[key]
	if v is Array:
		return float(v[0]) if not (v as Array).is_empty() else fallback
	return float(v)
