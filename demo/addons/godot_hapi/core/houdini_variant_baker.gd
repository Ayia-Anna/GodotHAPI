@tool
class_name HoudiniVariantBaker
extends RefCounted

## Stateless Parameter-Matrix Batch Variant Baker & Godot [MeshLibrary] Exporter (#5).
##
## Iterates Cartesian parameter combinations on any [HoudiniNode3D], cooks each variant,
## optionally runs [HoudiniMeshOptimizer] (Auto LOD / UV2), bakes individual [PackedScene]s
## via [HoudiniBaker], and optionally packs every baked variant into a single Godot
## [MeshLibrary] ([code].tres[/code]) ready to drop straight into a [GridMap].

const LOG_CATEGORY := "cook"


## Expands a parameter matrix specification into a list of concrete parameter dictionaries.
## Each key maps to either an [Array] of explicit values (e.g. [code][1, 2, 3][/code])
## or a range Dictionary [code]{"start": 1, "end": 5, "step": 1}[/code].
static func expand_matrix(parm_specs: Dictionary) -> Array[Dictionary]:
	var keys: Array = parm_specs.keys()
	keys.sort_custom(func(a, b) -> bool: return str(a) < str(b))
	if keys.is_empty():
		return []

	var value_lists: Array[Array] = []
	for k in keys:
		var spec = parm_specs[k]
		var vals: Array = []
		if spec is Array:
			vals = (spec as Array).duplicate()
		elif spec is Dictionary:
			var start_v := float(spec.get("start", 0.0))
			var end_v := float(spec.get("end", start_v))
			var step_v := float(spec.get("step", 1.0))
			var as_int := bool(spec.get("is_int", (spec.get("start") is int) and (spec.get("step", 1) is int)))
			if step_v <= 0.0:
				step_v = 1.0
			var cur := start_v
			var guard := 0
			while cur <= end_v + 1e-6 and guard < 10000:
				vals.append(int(round(cur)) if as_int else cur)
				cur += step_v
				guard += 1
		else:
			vals = [spec]
		if vals.is_empty():
			return []
		value_lists.append(vals)

	var combos: Array[Dictionary] = [{}]
	for idx in range(keys.size()):
		var pname := str(keys[idx])
		var vals := value_lists[idx]
		var next_combos: Array[Dictionary] = []
		for prev in combos:
			for v in vals:
				var c := prev.duplicate()
				c[pname] = v
				next_combos.append(c)
		combos = next_combos
	return combos


## Builds a Godot [MeshLibrary] from [param items]:
## [code][{ "name": String, "mesh": Mesh, "shapes": Array }][/code].
## Optionally saves to [param save_path] ([code].tres[/code]).
static func build_mesh_library(items: Array[Dictionary], save_path: String = "") -> MeshLibrary:
	var lib := MeshLibrary.new()
	for i in range(items.size()):
		var entry: Dictionary = items[i]
		var mesh: Mesh = entry.get("mesh")
		if mesh == null:
			continue
		var item_id := lib.get_last_unused_item_id()
		lib.create_item(item_id)
		lib.set_item_name(item_id, str(entry.get("name", "Variant_%d" % i)))
		lib.set_item_mesh(item_id, mesh)
		var shapes: Array = entry.get("shapes", [])
		if not shapes.is_empty():
			lib.set_item_shapes(item_id, shapes)

	if not save_path.is_empty():
		var dir_path := save_path.get_base_dir()
		if not dir_path.is_empty():
			DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir_path))
		ResourceSaver.save(lib, save_path)
	return lib


## Batch-cooks and bakes all parameter combinations in [param parm_specs] on [param host].
##
## Supported [param options]:
## - [code]output_dir[/code] (String): destination folder (defaults to [member HoudiniNode3D.bake_folder])
## - [code]bake_scenes[/code] (bool, default true): save each variant as [code].tscn[/code]
## - [code]mesh_library_path[/code] (String, default ""): if non-empty, packs all variants into a [MeshLibrary]
## - [code]auto_lod[/code] (bool, default false): run [method HoudiniMeshOptimizer.generate_auto_lods] per variant
## - [code]restore_original_parms[/code] (bool, default true): restore original preset after batch finishes
static func bake_variants(host: HoudiniNode3D, parm_specs: Dictionary, options: Dictionary = {}) -> Dictionary:
	if host == null:
		return {"ok": false, "error": "Host HoudiniNode3D is null"}

	var combos := expand_matrix(parm_specs)
	if combos.is_empty():
		return {"ok": false, "error": "Parameter matrix produced 0 combinations"}

	var out_dir := str(options.get("output_dir", host.bake_folder))
	var bake_scenes := bool(options.get("bake_scenes", true))
	var mesh_lib_path := str(options.get("mesh_library_path", ""))
	var auto_lod := bool(options.get("auto_lod", false))
	var restore_orig := bool(options.get("restore_original_parms", true))

	# Ensure the asset node is instantiated first.
	var asset := host.houdini_get_asset_node()
	if asset == null or asset.get_id() < 0:
		await host.cook()
		asset = host.houdini_get_asset_node()
	if asset == null or asset.get_id() < 0:
		return {"ok": false, "error": "Failed to instantiate HDA before variant baking"}

	var orig_preset := PackedByteArray()
	if restore_orig:
		var p = await HoudiniNodeUtil.await_task(host, asset.get_preset())
		if p is PackedByteArray:
			orig_preset = p

	var baked_variants: Array[Dictionary] = []
	var lib_items: Array[Dictionary] = []
	var stem := HoudiniBaker._safe_file_stem(host.name)

	for idx in range(combos.size()):
		var combo := combos[idx]
		await HoudiniNodeUtil.await_task(host, asset.set_parms_batch(combo))
		await host.cook()

		var suffix := _combo_suffix(combo, idx)
		var variant_name := "%s_%s" % [stem, suffix]
		var scene_path := ""
		if bake_scenes:
			scene_path = out_dir.path_join(variant_name + ".tscn")
			var bres := HoudiniBaker.bake_to_packed_scene(host, scene_path, HoudiniBaker.ReplaceMode.REPLACE, true)
			if not bool(bres.get("ok", false)):
				HoudiniLog.get_singleton().warning(LOG_CATEGORY, "Variant %s bake failed: %s" % [variant_name, str(bres.get("error", ""))])

		# Extract primary Mesh & CollisionShapes for MeshLibrary packing.
		var extracted := _extract_primary_mesh_and_shapes(host, auto_lod)
		if extracted.get("mesh") != null:
			lib_items.append({
				"name": variant_name,
				"mesh": extracted["mesh"],
				"shapes": extracted["shapes"],
			})

		baked_variants.append({
			"index": idx,
			"name": variant_name,
			"parms": combo,
			"scene_path": scene_path,
		})

	var mesh_lib: MeshLibrary = null
	if not mesh_lib_path.is_empty() and not lib_items.is_empty():
		mesh_lib = build_mesh_library(lib_items, mesh_lib_path)

	if restore_orig and not orig_preset.is_empty():
		await HoudiniNodeUtil.await_task(host, asset.set_preset(orig_preset))
		host.parm_stash = orig_preset

	return {
		"ok": true,
		"variant_count": baked_variants.size(),
		"variants": baked_variants,
		"mesh_library": mesh_lib,
		"mesh_library_path": mesh_lib_path,
	}


static func _combo_suffix(combo: Dictionary, idx: int) -> String:
	var parts := PackedStringArray()
	for k in combo.keys():
		parts.append("%s_%s" % [HoudiniBaker._safe_file_stem(str(k)), HoudiniBaker._safe_file_stem(str(combo[k]))])
	return "_".join(parts) if not parts.is_empty() else "v%03d" % idx


static func _extract_primary_mesh_and_shapes(host: Node, auto_lod: bool) -> Dictionary:
	var out_root := host.get_node_or_null(HoudiniNodeUtil.OUTPUTS_ROOT_NAME)
	if out_root == null:
		return {}
	var mi := _find_first_mesh_instance(out_root)
	if mi == null or mi.mesh == null:
		return {}
	var mesh_copy := mi.mesh.duplicate(true) as Mesh
	if auto_lod and mesh_copy is ArrayMesh:
		mesh_copy = HoudiniMeshOptimizer.generate_auto_lods(mesh_copy as ArrayMesh)
	var shapes: Array = []
	for child in mi.get_children():
		if child is StaticBody3D or child is CollisionObject3D:
			for col in child.get_children():
				if col is CollisionShape3D and (col as CollisionShape3D).shape != null:
					shapes.append((col as CollisionShape3D).shape.duplicate(true))
					shapes.append((col as CollisionShape3D).transform)
	return {"mesh": mesh_copy, "shapes": shapes}


static func _find_first_mesh_instance(node: Node) -> MeshInstance3D:
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		return node as MeshInstance3D
	for child in node.get_children():
		var found := _find_first_mesh_instance(child)
		if found != null:
			return found
	return null
