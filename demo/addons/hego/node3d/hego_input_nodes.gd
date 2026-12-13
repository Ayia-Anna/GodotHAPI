@tool
class_name HEGoInputNodes
extends RefCounted

## Turns Godot scene nodes wired into a [HEGoNode3D] into HEGo input nodes via a
## priority-ordered pluggable adapter registry (inspired by Unity's HEU_InputInterface).
##
## Built-in adapters handle [Path3D], [MeshInstance3D], [CSGShape3D], and [Terrain3D].
## Additional input types (e.g. HDA-to-HDA direct links, TileMapLayer, MultiMeshInstance3D,
## BoundingVolume, Texture2D) can register adapters with [method register_adapter] without
## modifying this file.

## Category this file logs under, shown in the session panel filter.
const LOG_CATEGORY := "input"

## Attributes attached to every input.
const NODE_PATH_ATTRIB := "_hego_node_path"
const RESOURCE_PATH_ATTRIB := "_hego_resource_path"
const SURFACE_MATERIAL_ATTRIB_PREFIX := "_hego_surface_override_material_"

## Value used for a surface that has no override material.
const NO_MATERIAL := "empty"

## Spacing, in metres, a Path3D input is resampled at before it is sent to Houdini.
const CURVE_SAMPLE_LENGTH := 1.0

# Registered adapters sorted descending by priority:
# [{ "id": String, "priority": int, "matcher": Callable(node) -> bool,
#    "syncer": Callable(host, existing_node, input, input_node_path, attrs, settings) -> Variant }]
static var _adapters: Array[Dictionary] = []
static var _builtins_registered: bool = false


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
		func(n: Node) -> bool: return HEGoTerrain3DUtil.is_available() and n.is_class("Terrain3D"),
		_sync_terrain_3d
	)
	HEGoExtraInputAdapters.ensure_registered()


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
		HEGoLog.get_singleton().warning(LOG_CATEGORY, "Input node %s could not be found, skipping it." % str(input_node_path))
		return existing_node

	var attrs := [{
		"name": NODE_PATH_ATTRIB,
		"type": "prim",
		"value": str(input_node_path),
	}]

	for adapter in _adapters:
		var matcher: Callable = adapter["matcher"]
		if matcher.is_valid() and matcher.call(input):
			var syncer: Callable = adapter["syncer"]
			if syncer.is_valid():
				return await syncer.call(host, existing_node, input, input_node_path, attrs, settings)

	HEGoLog.get_singleton().warning(LOG_CATEGORY, "No input adapter matched %s (%s)." % [str(input_node_path), input.get_class()])
	return existing_node


# ─────────────────────────────────────────────
# Built-in adapters
# ─────────────────────────────────────────────

static func _sync_path_3d(host: Node, existing_node: Variant, input: Path3D, _path: Variant, _attrs: Array, settings: Dictionary) -> Variant:
	var curve_node: HEGoCurveInputNode = existing_node if existing_node is HEGoCurveInputNode else HEGoCurveInputNode.new()
	if bool(settings.get("native_bezier", false)):
		await HEGoNodeUtil.await_task(host, curve_node.set_bezier_curve_from_path_3d(input))
		return curve_node
	var sample_length := float(settings.get("curve_sample_length", CURVE_SAMPLE_LENGTH))
	await HEGoNodeUtil.await_task(host, curve_node.instantiate())
	await HEGoNodeUtil.await_task(host, curve_node.set_curve_from_path_3d(input, sample_length))
	return curve_node


static func _sync_mesh_instance_3d(host: Node, existing_node: Variant, input: MeshInstance3D, input_node_path: Variant, attrs: Array, settings: Dictionary) -> Variant:
	if bool(settings.get("import_as_reference", false)):
		return await HEGoExtraInputAdapters._upload_reference_points(host, existing_node, [input])
	if input.mesh == null:
		HEGoLog.get_singleton().warning(LOG_CATEGORY, "Input %s has no mesh, skipping it." % str(input_node_path))
		return existing_node
	attrs.append({
		"name": RESOURCE_PATH_ATTRIB,
		"type": "prim",
		"value": input.mesh.resource_path,
	})
	attrs.append_array(_material_attribs(input))
	var mesh_node: HEGoInputNode = existing_node if existing_node is HEGoInputNode else HEGoInputNode.new()
	await HEGoNodeUtil.await_task(host, mesh_node.instantiate())
	await HEGoNodeUtil.await_task(host, mesh_node.set_geo_from_mesh(input.mesh, attrs))
	if bool(settings.get("keep_world_transform", true)):
		await HEGoNodeUtil.await_task(host, mesh_node.set_transform(input.global_transform))
	return mesh_node


static func _sync_csg_shape_3d(host: Node, existing_node: Variant, input: CSGShape3D, _path: Variant, attrs: Array, settings: Dictionary) -> Variant:
	var csg_node: HEGoInputNode = existing_node if existing_node is HEGoInputNode else HEGoInputNode.new()
	await HEGoNodeUtil.await_task(host, csg_node.instantiate())
	await HEGoNodeUtil.await_task(host, csg_node.set_geo_from_mesh(input.bake_static_mesh(), attrs))
	if bool(settings.get("keep_world_transform", true)):
		await HEGoNodeUtil.await_task(host, csg_node.set_transform(input.global_transform))
	return csg_node


static func _sync_terrain_3d(host: Node, existing_node: Variant, input: Node, input_node_path: Variant, _attrs: Array, _settings: Dictionary) -> Variant:
	var terrain_node: HEGoHeightfieldInputNode = existing_node if existing_node is HEGoHeightfieldInputNode else HEGoHeightfieldInputNode.new()
	await HEGoNodeUtil.await_task(host, terrain_node.instantiate())
	var layers := HEGoTerrain3DInput.read_layers(input, str(input_node_path))
	if not layers.is_empty():
		await HEGoNodeUtil.await_task(host, terrain_node.set_layers(layers, HEGoTerrain3DInput.get_vertex_spacing(input), 1.0, true))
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
