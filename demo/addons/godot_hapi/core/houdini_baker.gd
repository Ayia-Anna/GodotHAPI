@tool
class_name HoudiniBaker
extends RefCounted

## Stateless Baking service (P0.4) operating on any host node containing an [code]Outputs[/code]
## subtree (serving [HoudiniNode3D], future [code]HoudiniNodeSync[/code] / [code]HoudiniGeoSync[/code],
## and PDG WorkItems equally without adding state machines to scene nodes).
##
## Supports three baking targets:
## - [b]Scene Nodes[/b]: duplicate [code]Outputs[/code] into the scene tree as independent nodes
## - [b]PackedScene[/b]: pack into a standalone [code].tscn[/code] / [code].scn[/code] prefab
## - [b]Resources[/b]: persist embedded meshes, MultiMeshes, shapes, materials, textures, and curves

enum BakeTarget {
	SCENE_NODES = 0,
	PACKED_SCENE = 1,
	RESOURCES = 2,
}

enum ReplaceMode {
	REPLACE = 0,
	CREATE_NEW = 1,
}

enum AutoBakeMode {
	DISABLED = 0,
	ONCE = 1,
	ALWAYS = 2,
}


## Executes the configured auto-bake policy on [param host] after a cook completes.
static func run_auto_bake(host: Node) -> Dictionary:
	if host == null:
		return {"ok": false, "error": "Host node is null."}
	var auto_mode := int(host.get("auto_bake_mode")) if "auto_bake_mode" in host else AutoBakeMode.DISABLED
	if auto_mode == AutoBakeMode.DISABLED:
		return {"ok": false, "error": "Auto-bake is disabled."}

	var target := int(host.get("auto_bake_target")) if "auto_bake_target" in host else BakeTarget.SCENE_NODES
	var replace_mode := int(host.get("bake_replace_mode")) if "bake_replace_mode" in host else ReplaceMode.REPLACE
	var bake_folder := str(host.get("bake_folder")) if "bake_folder" in host else "res://baked_houdini"
	if bake_folder.is_empty():
		bake_folder = "res://baked_houdini"

	var result: Dictionary
	match target:
		BakeTarget.PACKED_SCENE:
			var scene_path := bake_folder.path_join(_safe_file_stem(host.name) + ".tscn")
			result = bake_to_packed_scene(host, scene_path, replace_mode, true)
		BakeTarget.RESOURCES:
			var res_dir := bake_folder.path_join(_safe_file_stem(host.name) + "_resources")
			result = bake_resources(host, res_dir, replace_mode)
		_:
			var res_dir := bake_folder.path_join(_safe_file_stem(host.name) + "_resources")
			result = bake_to_scene_nodes(host, null, replace_mode, res_dir, false)

	if auto_mode == AutoBakeMode.ONCE:
		host.set("auto_bake_mode", AutoBakeMode.DISABLED)
	return result


## Duplicates [param host]'s [code]Outputs[/code] subtree into independent scene nodes under
## [param target_parent] (defaulting to [param host]'s parent), setting scene ownership so the
## baked hierarchy persists when the scene is saved.
static func bake_to_scene_nodes(
	host: Node,
	target_parent: Node = null,
	replace_mode: int = ReplaceMode.REPLACE,
	save_resources_dir: String = "",
	remove_source_outputs: bool = false,
) -> Dictionary:
	if host == null:
		return {"ok": false, "error": "Host node is null."}

	var outputs_root := host.get_node_or_null(HoudiniNodeUtil.OUTPUTS_ROOT_NAME)
	if outputs_root == null or outputs_root.get_child_count() == 0:
		return {"ok": false, "error": "Host '%s' has no cooked Outputs to bake." % host.name}

	var parent := target_parent if target_parent != null else host.get_parent()
	if parent == null:
		return {"ok": false, "error": "Target parent is null; add host to a scene tree or pass target_parent."}

	var base_name := "%s_Baked" % host.name
	var baked_name := base_name
	if replace_mode == ReplaceMode.REPLACE:
		var existing := parent.get_node_or_null(base_name)
		if existing != null:
			parent.remove_child(existing)
			existing.free()
	else:
		baked_name = _unique_sibling_name(parent, base_name)

	var baked_root := Node3D.new()
	baked_root.name = baked_name
	if host is Node3D:
		baked_root.transform = host.transform

	var saved_resources := PackedStringArray()
	var dup_flags := Node.DUPLICATE_GROUPS | Node.DUPLICATE_SIGNALS | Node.DUPLICATE_SCRIPTS
	for child in outputs_root.get_children():
		var copy := child.duplicate(dup_flags)
		if copy == null:
			continue
		# Always detach embedded resources from the live Outputs subtree so baking never
		# mutates resource_path on the source HDA node.
		_duplicate_embedded_resources(copy)
		baked_root.add_child(copy)

	if not save_resources_dir.is_empty():
		var res_result := _save_subtree_resources(baked_root, save_resources_dir, replace_mode)
		saved_resources = res_result.get("saved_paths", PackedStringArray())

	parent.add_child(baked_root)
	if host is Node3D and parent != host.get_parent() and host.is_inside_tree() and baked_root.is_inside_tree():
		baked_root.global_transform = host.global_transform

	var owner_root := _resolve_scene_owner(host, parent)
	if owner_root != null:
		_set_owner_recursive(baked_root, owner_root)

	if remove_source_outputs:
		host.remove_child(outputs_root)
		outputs_root.free()

	var baked_nodes: Array[Node] = []
	_collect_nodes(baked_root, baked_nodes)

	var result := {
		"ok": true,
		"target": BakeTarget.SCENE_NODES,
		"baked_root": baked_root,
		"baked_nodes": baked_nodes,
		"saved_resources": saved_resources,
		"error": "",
	}
	_emit_baked(host, result)
	HoudiniLog.get_singleton().info("cook", "Baked '%s' to scene node '%s' (%d node(s), %d resource(s))." % [
		host.name, baked_root.name, baked_nodes.size(), saved_resources.size(),
	])
	return result


## Packs [param host]'s [code]Outputs[/code] subtree into a standalone [PackedScene] saved at
## [param scene_path] ([code].tscn[/code] or [code].scn[/code]).
static func bake_to_packed_scene(
	host: Node,
	scene_path: String,
	replace_mode: int = ReplaceMode.REPLACE,
	externalize_resources: bool = true,
) -> Dictionary:
	if host == null:
		return {"ok": false, "error": "Host node is null."}
	if scene_path.is_empty():
		return {"ok": false, "error": "Destination PackedScene path is empty."}

	var outputs_root := host.get_node_or_null(HoudiniNodeUtil.OUTPUTS_ROOT_NAME)
	if outputs_root == null or outputs_root.get_child_count() == 0:
		return {"ok": false, "error": "Host '%s' has no cooked Outputs to bake." % host.name}

	var target_path := scene_path
	if not (target_path.ends_with(".tscn") or target_path.ends_with(".scn")):
		target_path += ".tscn"
	if replace_mode == ReplaceMode.CREATE_NEW:
		target_path = _unique_file_path(target_path)

	var dir_err := _ensure_dir_exists(target_path.get_base_dir())
	if dir_err != OK:
		return {"ok": false, "error": "Failed to create bake directory for '%s' (err %d)." % [target_path, dir_err]}

	var packed_root := Node3D.new()
	packed_root.name = _safe_file_stem(target_path.get_file().get_basename())

	var dup_flags := Node.DUPLICATE_GROUPS | Node.DUPLICATE_SIGNALS | Node.DUPLICATE_SCRIPTS
	for child in outputs_root.get_children():
		var copy := child.duplicate(dup_flags)
		if copy == null:
			continue
		_duplicate_embedded_resources(copy)
		packed_root.add_child(copy)

	var saved_resources := PackedStringArray()
	if externalize_resources:
		var res_dir := target_path.get_base_dir().path_join(packed_root.name + "_resources")
		var res_result := _save_subtree_resources(packed_root, res_dir, replace_mode)
		saved_resources = res_result.get("saved_paths", PackedStringArray())

	# Every descendant must be owned by packed_root so PackedScene.pack() includes it.
	for child in packed_root.get_children():
		_set_owner_recursive(child, packed_root)

	var packed := PackedScene.new()
	var pack_err := packed.pack(packed_root)
	packed_root.free()
	if pack_err != OK:
		return {"ok": false, "error": "PackedScene.pack() failed with error %d." % pack_err}

	var save_flags := ResourceSaver.FLAG_REPLACE_SUBRESOURCE_PATHS if replace_mode == ReplaceMode.REPLACE else 0
	var save_err := ResourceSaver.save(packed, target_path, save_flags)
	if save_err != OK:
		return {"ok": false, "error": "ResourceSaver.save() failed for '%s' (err %d)." % [target_path, save_err]}

	var result := {
		"ok": true,
		"target": BakeTarget.PACKED_SCENE,
		"scene_path": target_path,
		"saved_resources": saved_resources,
		"error": "",
	}
	_emit_baked(host, result)
	HoudiniLog.get_singleton().info("cook", "Baked '%s' to PackedScene '%s' (%d external resource(s))." % [
		host.name, target_path, saved_resources.size(),
	])
	return result


## Saves all embedded resources (ArrayMesh, MultiMesh, Shape3D, Material, ImageTexture, Curve3D)
## under [param host]'s [code]Outputs[/code] subtree to [param output_dir].
static func bake_resources(
	host: Node,
	output_dir: String,
	replace_mode: int = ReplaceMode.REPLACE,
) -> Dictionary:
	if host == null:
		return {"ok": false, "error": "Host node is null."}
	if output_dir.is_empty():
		return {"ok": false, "error": "Output directory is empty."}

	var outputs_root := host.get_node_or_null(HoudiniNodeUtil.OUTPUTS_ROOT_NAME)
	if outputs_root == null or outputs_root.get_child_count() == 0:
		return {"ok": false, "error": "Host '%s' has no cooked Outputs to bake." % host.name}

	var res := _save_subtree_resources(outputs_root, output_dir, replace_mode)
	res["target"] = BakeTarget.RESOURCES
	if bool(res.get("ok", false)):
		_emit_baked(host, res)
		HoudiniLog.get_singleton().info("cook", "Baked %d resource(s) from '%s' to '%s'." % [
			int(res.get("count", 0)), host.name, output_dir,
		])
	return res


# ─────────────────────────────────────────────
# Internal Helpers
# ─────────────────────────────────────────────

static func _save_subtree_resources(root_node: Node, output_dir: String, replace_mode: int) -> Dictionary:
	var dir_err := _ensure_dir_exists(output_dir)
	if dir_err != OK:
		return {
			"ok": false,
			"saved_paths": PackedStringArray(),
			"count": 0,
			"error": "Failed to create resource directory '%s' (err %d)." % [output_dir, dir_err],
		}

	var saved_paths := PackedStringArray()
	var seen: Dictionary = {} # instance_id -> saved path
	var nodes: Array[Node] = []
	_collect_nodes(root_node, nodes)

	for node in nodes:
		var stem := _safe_file_stem(node.name)
		if node is MeshInstance3D:
			if node.mesh != null:
				_save_materials_on_mesh(node.mesh, stem, output_dir, replace_mode, seen, saved_paths)
				for s_idx in range(node.get_surface_override_material_count()):
					var ov_mat: Material = node.get_surface_override_material(s_idx)
					if ov_mat != null:
						var saved_mat := _save_single_resource(ov_mat, output_dir, "%s_mat_%d" % [stem, s_idx], "tres", replace_mode, seen, saved_paths)
						if saved_mat != null:
							node.set_surface_override_material(s_idx, saved_mat)
				var saved_mesh := _save_single_resource(node.mesh, output_dir, stem + "_mesh", "res", replace_mode, seen, saved_paths)
				if saved_mesh != null:
					node.mesh = saved_mesh

		elif node is MultiMeshInstance3D:
			if node.multimesh != null:
				if node.multimesh.mesh != null:
					_save_materials_on_mesh(node.multimesh.mesh, stem + "_mm", output_dir, replace_mode, seen, saved_paths)
					var saved_mm_mesh := _save_single_resource(node.multimesh.mesh, output_dir, stem + "_mm_mesh", "res", replace_mode, seen, saved_paths)
					if saved_mm_mesh != null:
						node.multimesh.mesh = saved_mm_mesh
				var saved_mm := _save_single_resource(node.multimesh, output_dir, stem + "_multimesh", "res", replace_mode, seen, saved_paths)
				if saved_mm != null:
					node.multimesh = saved_mm

		elif node is CollisionShape3D:
			if node.shape != null:
				var saved_shape := _save_single_resource(node.shape, output_dir, stem + "_shape", "res", replace_mode, seen, saved_paths)
				if saved_shape != null:
					node.shape = saved_shape

		elif node is Path3D:
			if node.curve != null:
				var saved_curve := _save_single_resource(node.curve, output_dir, stem + "_curve", "tres", replace_mode, seen, saved_paths)
				if saved_curve != null:
					node.curve = saved_curve

	return {
		"ok": true,
		"saved_paths": saved_paths,
		"count": saved_paths.size(),
		"error": "",
	}


static func _save_materials_on_mesh(
	mesh: Mesh,
	stem: String,
	output_dir: String,
	replace_mode: int,
	seen: Dictionary,
	saved_paths: PackedStringArray,
) -> void:
	for i in range(mesh.get_surface_count()):
		var mat := mesh.surface_get_material(i)
		if mat == null:
			continue
		if mat is StandardMaterial3D:
			for tex_prop in [&"albedo_texture", &"normal_texture", &"roughness_texture", &"metallic_texture", &"ao_texture", &"emission_texture"]:
				var tex: Variant = mat.get(tex_prop)
				if tex is ImageTexture and (tex.resource_path.is_empty() or tex.resource_path.contains("::")):
					var saved_tex := _save_single_resource(tex, output_dir, "%s_%s_%d" % [stem, str(tex_prop), i], "res", replace_mode, seen, saved_paths)
					if saved_tex != null:
						mat.set(tex_prop, saved_tex)
		var saved_mat := _save_single_resource(mat, output_dir, "%s_surface_mat_%d" % [stem, i], "tres", replace_mode, seen, saved_paths)
		if saved_mat != null:
			mesh.surface_set_material(i, saved_mat)


static func _save_single_resource(
	res: Resource,
	output_dir: String,
	stem: String,
	ext: String,
	replace_mode: int,
	seen: Dictionary,
	saved_paths: PackedStringArray,
) -> Resource:
	if res == null:
		return null
	# Keep external user-authored assets on disk untouched (only persist embedded or previously baked resources).
	if not res.resource_path.is_empty() and not res.resource_path.contains("::") and not res.resource_path.begins_with(output_dir):
		return res

	var res_id := res.get_instance_id()
	if seen.has(res_id):
		return res

	var target := res
	var path := output_dir.path_join("%s.%s" % [stem, ext])
	if replace_mode == ReplaceMode.CREATE_NEW:
		target = res.duplicate(false)
		path = _unique_file_path(path)

	var save_flags := ResourceSaver.FLAG_REPLACE_SUBRESOURCE_PATHS if replace_mode == ReplaceMode.REPLACE else 0
	var err := ResourceSaver.save(target, path, save_flags)
	if err != OK:
		HoudiniLog.get_singleton().warning("cook", "Failed to save baked resource '%s' (err %d)." % [path, err])
		return res

	if replace_mode == ReplaceMode.REPLACE:
		target.take_over_path(path)
	else:
		target.resource_path = path

	seen[res_id] = path
	seen[target.get_instance_id()] = path
	saved_paths.append(path)
	return target


static func _duplicate_embedded_resources(node: Node) -> void:
	if node is MeshInstance3D and node.mesh != null and (node.mesh.resource_path.is_empty() or node.mesh.resource_path.contains("::")):
		var dup_mesh: Mesh = node.mesh.duplicate(false)
		for i in range(dup_mesh.get_surface_count()):
			var mat := dup_mesh.surface_get_material(i)
			if mat != null and (mat.resource_path.is_empty() or mat.resource_path.contains("::")):
				var dup_mat: Material = mat.duplicate(false)
				if dup_mat is StandardMaterial3D:
					for tex_prop in [&"albedo_texture", &"normal_texture", &"roughness_texture", &"metallic_texture", &"ao_texture", &"emission_texture"]:
						var tex: Variant = dup_mat.get(tex_prop)
						if tex is ImageTexture and (tex.resource_path.is_empty() or tex.resource_path.contains("::")):
							dup_mat.set(tex_prop, tex.duplicate(false))
				dup_mesh.surface_set_material(i, dup_mat)
		node.mesh = dup_mesh
	elif node is MultiMeshInstance3D and node.multimesh != null and (node.multimesh.resource_path.is_empty() or node.multimesh.resource_path.contains("::")):
		var dup_mm: MultiMesh = node.multimesh.duplicate(false)
		if dup_mm.mesh != null and (dup_mm.mesh.resource_path.is_empty() or dup_mm.mesh.resource_path.contains("::")):
			dup_mm.mesh = dup_mm.mesh.duplicate(false)
		node.multimesh = dup_mm
	elif node is CollisionShape3D and node.shape != null and (node.shape.resource_path.is_empty() or node.shape.resource_path.contains("::")):
		node.shape = node.shape.duplicate(false)
	elif node is Path3D and node.curve != null and (node.curve.resource_path.is_empty() or node.curve.resource_path.contains("::")):
		node.curve = node.curve.duplicate(false)
	for child in node.get_children():
		_duplicate_embedded_resources(child)


static func _resolve_scene_owner(host: Node, target_parent: Node) -> Node:
	if host.owner != null:
		return host.owner
	if target_parent.owner != null:
		return target_parent.owner
	if Engine.is_editor_hint() and host.get_tree() != null:
		return host.get_tree().edited_scene_root
	return null


static func _set_owner_recursive(node: Node, owner_root: Node) -> void:
	if node != owner_root:
		node.owner = owner_root
	for child in node.get_children():
		_set_owner_recursive(child, owner_root)


static func _collect_nodes(node: Node, out: Array[Node]) -> void:
	out.append(node)
	for child in node.get_children():
		_collect_nodes(child, out)


static func _unique_sibling_name(parent: Node, base_name: String) -> String:
	if parent.get_node_or_null(base_name) == null:
		return base_name
	var idx := 1
	while parent.get_node_or_null("%s_%d" % [base_name, idx]) != null:
		idx += 1
	return "%s_%d" % [base_name, idx]


static func _unique_file_path(path: String) -> String:
	if not FileAccess.file_exists(path):
		return path
	var dir := path.get_base_dir()
	var ext := path.get_extension()
	var stem := path.get_file().get_basename()
	var idx := 1
	while true:
		var candidate := dir.path_join("%s_%d.%s" % [stem, idx, ext])
		if not FileAccess.file_exists(candidate):
			return candidate
		idx += 1
	return path


static func _ensure_dir_exists(dir_path: String) -> Error:
	if dir_path.is_empty():
		return ERR_INVALID_PARAMETER
	var abs_dir := ProjectSettings.globalize_path(dir_path) if (dir_path.begins_with("res://") or dir_path.begins_with("user://")) else dir_path
	return DirAccess.make_dir_recursive_absolute(abs_dir)


static func _safe_file_stem(raw: String) -> String:
	var cleaned := raw.strip_edges()
	if cleaned.is_empty():
		return "houdini_baked"
	var out := ""
	for i in range(cleaned.length()):
		var ch := cleaned[i]
		if (ch >= "a" and ch <= "z") or (ch >= "A" and ch <= "Z") or (ch >= "0" and ch <= "9") or ch in ["_", "-"]:
			out += ch
		else:
			out += "_"
	return out if not out.is_empty() else "houdini_baked"


static func _emit_baked(host: Node, result: Dictionary) -> void:
	if host != null and host.has_signal("baked"):
		host.emit_signal("baked", result)
