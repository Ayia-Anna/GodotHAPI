@tool
class_name HoudiniInputNodes
extends RefCounted

## Turns Godot scene nodes wired into a [HoudiniNode3D] into GodotHAPI input nodes via a
## priority-ordered pluggable adapter registry (inspired by Unity's HEU_InputInterface).
##
## Built-in adapters handle [Path3D], [MeshInstance3D], [CSGShape3D], and [Terrain3D].
## Additional input types (e.g. HDA-to-HDA direct links, TileMapLayer, MultiMeshInstance3D,
## BoundingVolume, Texture2D) can register adapters with [method register_adapter] without
## modifying this file.

## Category this file logs under, shown in the session panel filter.
const LOG_CATEGORY := "input"

## Attributes attached to every input.
const NODE_PATH_ATTRIB := "_godot_node_path"
const RESOURCE_PATH_ATTRIB := "_godot_resource_path"
const SURFACE_MATERIAL_ATTRIB_PREFIX := "_godot_surface_override_material_"

## Value used for a surface that has no override material.
const NO_MATERIAL := "empty"

## Spacing, in metres, a Path3D input is resampled at before it is sent to Houdini.
const CURVE_SAMPLE_LENGTH := 1.0

# Registered adapters sorted descending by priority:
# [{ "id": String, "priority": int, "matcher": Callable(node) -> bool,
#    "syncer": Callable(host, existing_node, input, input_node_path, attrs, settings) -> Variant }]
static var _adapters: Array[Dictionary] = []
static var _builtins_registered: bool = false
# Incremental input hashing cache (#4): existing_node_instance_id -> last synced content hash
static var _sync_hash_cache: Dictionary = {}


static func clear_input_hash_cache() -> void:
	_sync_hash_cache.clear()


static func invalidate_input_hash(input_node: Object) -> void:
	if input_node != null:
		_sync_hash_cache.erase(input_node.get_instance_id())


## Computes a fast content + transform signature for [param input] so unchanged inputs
## skip redundant HAPI uploads during recooks and Live Sync (#4).
static func compute_input_signature(input: Node, settings: Dictionary = {}) -> String:
	if input == null:
		return ""
	var parts := PackedStringArray([
		input.get_class(),
		str(input.get_instance_id()),
		str(settings),
	])
	if input is Node3D:
		parts.append(str((input as Node3D).global_transform))
	elif input is Node2D:
		parts.append(str((input as Node2D).global_transform))

	if input is MeshInstance3D and (input as MeshInstance3D).mesh != null:
		var mi := input as MeshInstance3D
		var m := mi.mesh
		parts.append(str(m.get_instance_id()) + ":" + m.resource_path + ":" + str(m.get_surface_count()) + ":" + str(m.get_aabb()))
		if m is ArrayMesh:
			var am := m as ArrayMesh
			for s in range(am.get_surface_count()):
				parts.append("s%d:%d" % [s, am.surface_get_array_len(s)])
		for s in range(mi.get_surface_override_material_count()):
			var mat := mi.get_surface_override_material(s)
			parts.append("om%d:%s:%d" % [s, mat.resource_path if mat != null else "", mat.get_instance_id() if mat != null else 0])
	elif input is Path3D and (input as Path3D).curve != null:
		var c := (input as Path3D).curve
		parts.append(str(c.point_count) + ":" + str(c.closed) + ":" + str(c.get_baked_length()))
		for i in range(c.point_count):
			parts.append(str(c.get_point_position(i)) + "|" + str(c.get_point_in(i)) + "|" + str(c.get_point_out(i)) + "|" + str(c.get_point_tilt(i)))
	elif input is MultiMeshInstance3D and (input as MultiMeshInstance3D).multimesh != null:
		var mm := (input as MultiMeshInstance3D).multimesh
		parts.append(str(mm.instance_count) + ":" + str(mm.visible_instance_count) + ":" + str(mm.buffer.size()))
		if not mm.buffer.is_empty():
			var mh := HashingContext.new()
			mh.start(HashingContext.HASH_SHA256)
			mh.update(mm.buffer.to_byte_array())
			parts.append(mh.finish().hex_encode())
		elif mm.instance_count > 0:
			var mh := HashingContext.new()
			mh.start(HashingContext.HASH_SHA256)
			for i in range(mm.instance_count):
				mh.update(str(mm.get_instance_transform(i)).to_utf8_buffer())
				if mm.use_colors:
					mh.update(str(mm.get_instance_color(i)).to_utf8_buffer())
				if mm.use_custom_data:
					mh.update(str(mm.get_instance_custom_data(i)).to_utf8_buffer())
			parts.append(mh.finish().hex_encode())
	elif input.is_class("TileMapLayer"):
		var cells: Array = input.call("get_used_cells")
		var cell_sig := PackedStringArray()
		for cell in cells:
			cell_sig.append("%s:%s:%s" % [str(cell), str(input.call("get_cell_source_id", cell)), str(input.call("get_cell_atlas_coords", cell))])
		cell_sig.sort()
		parts.append("tile:" + str(cells.size()) + ":" + ",".join(cell_sig))
	elif input.is_class("GridMap"):
		var cells: Array = input.call("get_used_cells")
		var cell_sig := PackedStringArray()
		for cell in cells:
			cell_sig.append("%s:%d:%d" % [str(cell), int(input.call("get_cell_item", cell)), int(input.call("get_cell_item_orientation", cell))])
		cell_sig.sort()
		parts.append("grid:" + str(cells.size()) + ":" + ",".join(cell_sig))
	elif input is NavigationRegion3D and (input as NavigationRegion3D).navigation_mesh != null:
		var nm := (input as NavigationRegion3D).navigation_mesh
		parts.append("nav:" + str(nm.get_vertices().size()) + ":" + str(nm.get_polygon_count()))
	elif input is Polygon2D:
		parts.append("poly2d:" + str((input as Polygon2D).polygon.size()) + ":" + str(hash((input as Polygon2D).polygon)))
	elif input is Path2D and (input as Path2D).curve != null:
		var c2 := (input as Path2D).curve
		parts.append("path2d:" + str(c2.point_count) + ":" + str(c2.get_baked_length()))
	elif input is CSGShape3D:
		var csg_meshes: Array = (input as CSGShape3D).get_meshes()
		parts.append("csg:" + str(csg_meshes.size()) + ":" + (str((csg_meshes[1] as Mesh).get_aabb()) if csg_meshes.size() >= 2 and csg_meshes[1] is Mesh else ""))
	elif input is HoudiniNode3D:
		var a := (input as HoudiniNode3D).houdini_get_asset_node()
		parts.append("hda:" + str(a.get_id() if a != null else -1))

	return "|".join(parts).sha256_text()


## Ensures built-in adapters are registered once before lookup or inspection.
static func _ensure_builtins() -> void:
	if _builtins_registered:
		return
	_builtins_registered = true
	register_adapter("path_3d", 100, func(n: Node) -> bool: return n is Path3D, _sync_path_3d)
	register_adapter("mesh_instance_3d", 90, func(n: Node) -> bool: return n is MeshInstance3D, _sync_mesh_instance_3d)
	register_adapter("csg_shape_3d", 80, func(n: Node) -> bool: return n is CSGShape3D, _sync_csg_shape_3d)
	register_adapter(
		"terrain_3d",
		70,
		func(n: Node) -> bool: return HoudiniTerrain3DUtil.is_available() and n.is_class("Terrain3D"),
		_sync_terrain_3d
	)
	HoudiniExtraInputAdapters.ensure_registered()


## Registers (or replaces by [param id]) an input adapter. Higher [param priority] matches first.
static func register_adapter(id: String, priority: int, matcher: Callable, syncer: Callable) -> void:
	_ensure_builtins()
	unregister_adapter(id)
	_adapters.append({
		"id": id,
		"priority": priority,
		"matcher": matcher,
		"syncer": syncer,
	})
	_adapters.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a["priority"]) > int(b["priority"])
	)


## Removes an adapter by [param id] if registered.
static func unregister_adapter(id: String) -> void:
	for i in range(_adapters.size() - 1, -1, -1):
		if _adapters[i]["id"] == id:
			_adapters.remove_at(i)


## Returns registered adapter IDs in priority order (highest first).
static func get_registered_adapters() -> PackedStringArray:
	_ensure_builtins()
	var ids := PackedStringArray()
	for adapter in _adapters:
		ids.append(str(adapter["id"]))
	return ids


## Creates or updates the input node for the Godot node at [param input_node_path].
##
## Pass the previous input node as [param existing_node] to reuse it when the source
## node still has the same type; pass null to always create a fresh one. Returns the
## input node to store, which is [param existing_node] itself when it was reused.
##
## [param settings] is the per-input settings dictionary from the input stash, forwarded
## directly to the matching adapter.
static func sync(host: Node, existing_node: Variant, input_node_path: Variant, settings: Dictionary) -> Variant:
	_ensure_builtins()

	var input := _resolve_input_node(host, input_node_path)
	if input == null:
		HoudiniLog.get_singleton().warning(LOG_CATEGORY, "Input node %s could not be found, skipping it." % str(input_node_path))
		return existing_node

	var attrs := [{
		"name": NODE_PATH_ATTRIB,
		"type": "prim",
		"value": str(input_node_path),
	}]

	var use_hash := bool(settings.get("incremental_hash", true)) and not (input is HoudiniNode3D) and not (input is Area3D)
	var input_sig := compute_input_signature(input, settings) if use_hash else ""
	if use_hash and existing_node is HoudiniBaseNode and (existing_node as HoudiniBaseNode).get_id() >= 0:
		var cache_key: int = (existing_node as HoudiniBaseNode).get_instance_id()
		if _sync_hash_cache.get(cache_key, "") == input_sig:
			HoudiniLog.get_singleton().debug(LOG_CATEGORY, "Input '%s' unchanged (hash hit), skipping upload." % input.name)
			return existing_node

	for adapter in _adapters:
		var matcher: Callable = adapter["matcher"]
		if matcher.is_valid() and matcher.call(input):
			var syncer: Callable = adapter["syncer"]
			if syncer.is_valid():
				var result = await syncer.call(host, existing_node, input, input_node_path, attrs, settings)
				if use_hash and result is HoudiniBaseNode and (result as HoudiniBaseNode).get_id() >= 0:
					_sync_hash_cache[result.get_instance_id()] = input_sig
				return result

	HoudiniLog.get_singleton().warning(LOG_CATEGORY, "No input adapter matched %s (%s)." % [str(input_node_path), input.get_class()])
	return existing_node


# ─────────────────────────────────────────────
# Built-in adapters
# ─────────────────────────────────────────────

static func _sync_path_3d(host: Node, existing_node: Variant, input: Path3D, _path: Variant, _attrs: Array, settings: Dictionary) -> Variant:
	var curve_node: HoudiniCurveInputNode = existing_node if existing_node is HoudiniCurveInputNode else HoudiniCurveInputNode.new()
	if bool(settings.get("native_bezier", false)):
		await HoudiniNodeUtil.await_task(host, curve_node.set_bezier_curve_from_path_3d(input))
		return curve_node
	var sample_length := float(settings.get("curve_sample_length", CURVE_SAMPLE_LENGTH))
	await HoudiniNodeUtil.await_task(host, curve_node.instantiate())
	await HoudiniNodeUtil.await_task(host, curve_node.set_curve_from_path_3d(input, sample_length))
	return curve_node


static func _sync_mesh_instance_3d(host: Node, existing_node: Variant, input: MeshInstance3D, input_node_path: Variant, attrs: Array, settings: Dictionary) -> Variant:
	if bool(settings.get("import_as_reference", false)):
		return await HoudiniExtraInputAdapters._upload_reference_points(host, existing_node, [input])
	if input.mesh == null:
		HoudiniLog.get_singleton().warning(LOG_CATEGORY, "Input %s has no mesh, skipping it." % str(input_node_path))
		return existing_node
	attrs.append({
		"name": RESOURCE_PATH_ATTRIB,
		"type": "prim",
		"value": input.mesh.resource_path,
	})
	attrs.append_array(_material_attribs(input))
	var mesh_node: HoudiniInputNode = existing_node if existing_node is HoudiniInputNode else HoudiniInputNode.new()
	await HoudiniNodeUtil.await_task(host, mesh_node.instantiate())
	await HoudiniNodeUtil.await_task(host, mesh_node.set_geo_from_mesh(input.mesh, attrs))
	if bool(settings.get("keep_world_transform", true)):
		await HoudiniNodeUtil.await_task(host, mesh_node.set_transform(input.global_transform))
	return mesh_node


static func _sync_csg_shape_3d(host: Node, existing_node: Variant, input: CSGShape3D, _path: Variant, attrs: Array, settings: Dictionary) -> Variant:
	var csg_node: HoudiniInputNode = existing_node if existing_node is HoudiniInputNode else HoudiniInputNode.new()
	await HoudiniNodeUtil.await_task(host, csg_node.instantiate())
	await HoudiniNodeUtil.await_task(host, csg_node.set_geo_from_mesh(input.bake_static_mesh(), attrs))
	if bool(settings.get("keep_world_transform", true)):
		await HoudiniNodeUtil.await_task(host, csg_node.set_transform(input.global_transform))
	return csg_node


static func _sync_terrain_3d(host: Node, existing_node: Variant, input: Node, input_node_path: Variant, _attrs: Array, _settings: Dictionary) -> Variant:
	var terrain_node: HoudiniHeightfieldInputNode = existing_node if existing_node is HoudiniHeightfieldInputNode else HoudiniHeightfieldInputNode.new()
	await HoudiniNodeUtil.await_task(host, terrain_node.instantiate())
	var layers := HoudiniTerrain3DInput.read_layers(input, str(input_node_path))
	if not layers.is_empty():
		await HoudiniNodeUtil.await_task(host, terrain_node.set_layers(layers, HoudiniTerrain3DInput.get_vertex_spacing(input), 1.0, true))
	return terrain_node


## Resolves an input path against the edited scene in the editor and against the
## running scene at runtime, so cooking works in both.
static func _resolve_input_node(host: Node, input_node_path: Variant) -> Node:
	if input_node_path == null or str(input_node_path).is_empty():
		return null

	var tree := host.get_tree()
	if tree != null:
		if tree.edited_scene_root != null:
			var edited_node := tree.edited_scene_root.get_node_or_null(input_node_path)
			if edited_node != null:
				return edited_node
		if tree.current_scene != null:
			var runtime_node := tree.current_scene.get_node_or_null(input_node_path)
			if runtime_node != null:
				return runtime_node

	return host.get_node_or_null(input_node_path)


## One attribute per surface override material, so an HDA can rebuild the material
## assignment on the way back out. Surfaces without an override send "empty".
static func _material_attribs(mesh_instance: MeshInstance3D) -> Array:
	var attrs := []
	for i in range(mesh_instance.get_surface_override_material_count()):
		var material := mesh_instance.get_surface_override_material(i)
		attrs.append({
			"name": SURFACE_MATERIAL_ATTRIB_PREFIX + str(i),
			"type": "prim",
			"value": material.resource_path if material != null else NO_MATERIAL,
		})
	return attrs
