@tool
class_name HoudiniMeshOutput
extends RefCounted

## Turns the surfaces of a cooked HDA into [MeshInstance3D]s under [code]Outputs/[/code].
##
## Per output mesh the HDA decides, through detail attributes, whether the mesh is kept
## in the scene, saved as an [ArrayMesh] resource, or both, and which collision shape
## (if any) is generated for it.

## Category this file logs under, shown in the session panel filter.
const LOG_CATEGORY := "output"

## Point attributes read for every surface. P always comes along.
const POINT_ATTRIBS := ["N", "Cd", "uv", "uv2", "tangents"]

## Primitive attributes the output is grouped by: one mesh per instance name, one
## surface per material within it.
const MESH_INSTANCE_ATTRIB := "godot_mesh_instance"
const MATERIAL_ATTRIB := "godot_material"

## Primitive attributes this handler reads off each surface.
const SURFACE_ATTRIBS := [
	"godot_lod", "godot_col_type", "godot_col_decomp_settings",
	"godot_col_trigger", "godot_col_invisible",
	"godot_storage_mode", "godot_resource_save_path",
	"godot_groups", "godot_collision_layer", "godot_collision_mask",
	"godot_script", "godot_attr_store",
	"godot_shader", "godot_shader_material",
	"godot_auto_lod", "godot_lod_merge_angle", "godot_lod_split_angle",
	"godot_generate_uv2", "godot_uv2_texel_size", "godot_generate_occluder",
	"godot_visibility_range_begin", "godot_visibility_range_end",
]

## Node name used when an HDA does not name its mesh output.
const DEFAULT_MESH_NODE_NAME := "godot_output_mesh_inst"

## godot_storage_mode: keep the mesh in the scene only.
const STORAGE_MODE_INSTANCE := 0
## godot_storage_mode: save the mesh as a resource, do not add it to the scene.
const STORAGE_MODE_RESOURCE := 1
## godot_storage_mode: save the mesh as a resource and add an instance of it to the scene.
const STORAGE_MODE_RESOURCE_AND_INSTANCE := 2

## godot_col_type values (re-exported from HoudiniCollisionBuilder for backwards compatibility).
const COLLISION_NONE := HoudiniCollisionBuilder.COLLISION_NONE
const COLLISION_MULTIPLE_CONVEX := HoudiniCollisionBuilder.COLLISION_MULTIPLE_CONVEX
const COLLISION_CONVEX := HoudiniCollisionBuilder.COLLISION_CONVEX
const COLLISION_TRIMESH := HoudiniCollisionBuilder.COLLISION_TRIMESH
const DECOMPOSITION_PROPERTIES := HoudiniCollisionBuilder.DECOMPOSITION_PROPERTIES


## Name of the cook phase this handler is timed under.
static func output_phase() -> String:
	return "mesh_output"


## Whether the cook produced surfaces worth building.
static func should_handle(summary: Dictionary) -> bool:
	return HoudiniNodeUtil.output_has(summary, "has_mesh")


## Fetches the cook's surfaces and groups them the way the HDA asked for.
##
## Returns [code]{ mesh_instance_key: { material_key: surface } }[/code], keyed by the
## godot_mesh_instance and godot_material attributes, with a [code]null[/code] key wherever
## the geometry does not name one. Empty when the fetch failed or produced nothing.
##
## Nothing here touches the scene, so a node that wants to place the result itself can use
## this and [method build_array_mesh] instead of [method handle].
static func fetch_surface_groups(context: HoudiniOutputContext) -> Dictionary:
	var preload_attrs := PackedStringArray(SURFACE_ATTRIBS + [MESH_INSTANCE_ATTRIB, MATERIAL_ATTRIB])
	var output: HoudiniSurfaceOutput = await context.await_task(
		context.asset.get_surface_output(PackedStringArray(POINT_ATTRIBS), preload_attrs))
	if output == null or not output.is_valid():
		return {}

	# Also load dynamic prefixed primitive attributes (godot_meta_*, godot_material_param_*, godot_shader_param_*, godot_shader_tex_*).
	var dynamic_attrs := PackedStringArray()
	for pref in ["godot_meta_", "godot_material_param_", "godot_shader_param_", "godot_shader_tex_"]:
		for attr_name in output.get_attribute_names_with_prefix(pref):
			dynamic_attrs.append(attr_name)
	if not dynamic_attrs.is_empty():
		await context.await_task(output.load_attributes(dynamic_attrs))

	var read_surface_attrs := PackedStringArray(SURFACE_ATTRIBS)
	for dyn in dynamic_attrs:
		read_surface_attrs.append(dyn)

	var prim_groups := output.get_prim_groups()
	var group_memberships: Dictionary = {}
	for g in prim_groups:
		group_memberships[g] = output.get_prim_group_membership(g)

	var groups := {}
	var by_instance := output.split_by(MESH_INSTANCE_ATTRIB)
	for mesh_instance_key in by_instance:
		# One surface per material, each assembled only now that we know we want it.
		var by_material: Dictionary = by_instance[mesh_instance_key].split_by(MATERIAL_ATTRIB)
		var surfaces := {}
		for material_key in by_material:
			var sel: HoudiniSurfaceSelection = by_material[material_key]
			var surf: Dictionary = sel.get_surface(read_surface_attrs)
			if not prim_groups.is_empty():
				var matched_groups := PackedStringArray()
				var prim_indices: PackedInt32Array = sel.get_indices()
				if not prim_indices.is_empty():
					var first_prim := prim_indices[0]
					for g in prim_groups:
						var mem: PackedInt32Array = group_memberships[g]
						if first_prim >= 0 and first_prim < mem.size() and mem[first_prim] != 0:
							matched_groups.append(g)
				if not matched_groups.is_empty():
					surf["godot_prim_groups"] = matched_groups
			surfaces[material_key] = surf
		if not surfaces.is_empty():
			groups[mesh_instance_key] = surfaces
	return groups


## One [ArrayMesh] per mesh instance the HDA asked for, without touching the scene.
##
## Returns [code]{ mesh_instance_key: ArrayMesh }[/code]. This is the half of
## [method handle] a custom node usually wants: it builds the meshes and leaves where they
## go, and whether they are saved as resources, to the caller.
static func fetch_meshes(context: HoudiniOutputContext) -> Dictionary:
	var groups := await fetch_surface_groups(context)
	var meshes := {}
	for mesh_instance_key in groups:
		var mesh := build_array_mesh(groups[mesh_instance_key], context.materials, context)
		if mesh != null:
			meshes[mesh_instance_key] = mesh
	return meshes


## Fetches the cook's surfaces and builds the mesh output.
static func handle(context: HoudiniOutputContext) -> void:
	var output_start_usec := Time.get_ticks_usec()
	var mesh_instance_count := 0
	var surface_count := 0
	var resource_save_count := 0
	var collision_generation_count := 0

	var fetch_start_usec := Time.get_ticks_usec()
	var groups := await fetch_surface_groups(context)
	var fetch_surfaces_msec := HoudiniCookTimings.elapsed_msec(fetch_start_usec)
	if groups.is_empty():
		# Either the fetch failed, in which case it has already reported why, or the cook
		# produced no surfaces worth building.
		return

	var processing_start_usec := Time.get_ticks_usec()
	for mesh_instance_key in groups:
		var surfaces: Dictionary = groups[mesh_instance_key]
		var first_surface: Dictionary = surfaces[surfaces.keys()[0]]
		var storage_mode := int(_first_or_default(first_surface, "godot_storage_mode", STORAGE_MODE_INSTANCE))
		var resource_save_path: Variant = _first_or_default(first_surface, "godot_resource_save_path", null)

		# Incremental surface diff (#3): reuse existing unchanged MeshInstance3D in place.
		var surf_sig := HoudiniMeshOptimizer.compute_surfaces_signature(surfaces)
		if storage_mode == STORAGE_MODE_INSTANCE:
			var existing_mi := _find_existing_mesh_instance(context, mesh_instance_key)
			if existing_mi != null and existing_mi.mesh != null and str(existing_mi.get_meta(HoudiniMeshOptimizer.SURFACE_HASH_META, "")) == surf_sig:
				context.created_nodes.append(existing_mi)
				mesh_instance_count += 1
				surface_count += existing_mi.mesh.get_surface_count()
				continue

		var array_mesh := build_array_mesh(surfaces, context.materials, context)
		if array_mesh == null:
			continue
		mesh_instance_count += 1
		surface_count += array_mesh.get_surface_count()

		if resource_save_path == null and storage_mode > STORAGE_MODE_INSTANCE:
			HoudiniLog.get_singleton().error(LOG_CATEGORY, "Save mode set to resource, but no resource save path specified.")
			HoudiniLog.get_singleton().warning(LOG_CATEGORY, "Spawning as mesh instance instead.")
			storage_mode = STORAGE_MODE_INSTANCE

		if storage_mode > STORAGE_MODE_INSTANCE:
			resource_save_count += 1
			var save_result := save_mesh_resource(array_mesh, str(resource_save_path))
			if save_result["ok"]:
				HoudiniLog.get_singleton().debug(LOG_CATEGORY, "Successfully saved mesh to " + str(resource_save_path))
			else:
				HoudiniLog.get_singleton().warning(LOG_CATEGORY, "%s (error %d)" % [save_result["message"], save_result["error"]])
				if save_result["fallback_to_instance"]:
					HoudiniLog.get_singleton().warning(LOG_CATEGORY, "Spawning as mesh instance instead.")
					storage_mode = STORAGE_MODE_INSTANCE

		if storage_mode == STORAGE_MODE_RESOURCE:
			continue

		var mesh_instance := _spawn_mesh_instance(context, mesh_instance_key, array_mesh, storage_mode, resource_save_path)
		mesh_instance.set_meta(HoudiniMeshOptimizer.SURFACE_HASH_META, surf_sig)
		# Clear stale generated colliders/occluders when rebuilding an existing reused MeshInstance3D.
		for old_child in mesh_instance.get_children():
			if old_child.name in ["CollisionBody3D", "TriggerArea3D", HoudiniMeshOptimizer.OCCLUDER_NODE_NAME]:
				mesh_instance.remove_child(old_child)
				old_child.free()
		HoudiniMeshOptimizer.apply_optimizations(mesh_instance, first_surface, context)
		if HoudiniCollisionBuilder.build(mesh_instance, first_surface, context):
			collision_generation_count += 1
		context.post_process(mesh_instance, first_surface)

	var gds_processing_msec := HoudiniCookTimings.elapsed_msec(processing_start_usec)
	HoudiniLog.get_singleton().debug(
		LOG_CATEGORY,
		# fetch_and_group covers the HAPI round trip and assembling the surface arrays, both
		# of which fetch_surface_groups does; the rest is mesh building, saving and collision.
		"Mesh output breakdown: fetch_and_group=%.3f ms, gdscript_processing=%.3f ms, total=%.3f ms, mesh_instances=%d, surfaces=%d, saves=%d, collision_generations=%d"
		% [
			fetch_surfaces_msec,
			gds_processing_msec,
			HoudiniCookTimings.elapsed_msec(output_start_usec),
			mesh_instance_count,
			surface_count,
			resource_save_count,
			collision_generation_count,
		]
	)


## Builds one [ArrayMesh] from a { material path: surface data } dictionary,
## adding a surface per material and wiring up LODs and materials.
## Returns null if empty or any surface is invalid; partial meshes are never published.
static func build_array_mesh(surfaces: Dictionary, material_resolver: HoudiniMaterialResolver = null, context: HoudiniOutputContext = null) -> ArrayMesh:
	if surfaces.is_empty():
		return null
	var resolver := material_resolver if material_resolver != null else HoudiniMaterialResolver.new()
	var array_mesh := ArrayMesh.new()
	var surface_id := 0
	for material_key in surfaces:
		if not surfaces[material_key] is Dictionary:
			return _invalid_surface(material_key, "expected a surface dictionary")
		var surface: Dictionary = surfaces[material_key]
		if not surface.get("surface_array") is Array or surface["surface_array"].size() != Mesh.ARRAY_MAX:
			return _invalid_surface(material_key, "invalid surface array")
		var surface_array: Array = surface["surface_array"].duplicate()
		var vertices = surface_array[Mesh.ARRAY_VERTEX]
		if not vertices is PackedVector3Array or vertices.is_empty():
			return _invalid_surface(material_key, "no 3D vertices")
		var indices = surface_array[Mesh.ARRAY_INDEX]
		if indices != null:
			if not indices is PackedInt32Array or indices.size() % 3 != 0:
				return _invalid_surface(material_key, "invalid triangle indices")
			for index in indices:
				if index < 0 or index >= vertices.size():
					return _invalid_surface(material_key, "index outside the vertex array")
		if (indices == null or indices.is_empty()) and vertices.size() % 3 != 0:
			return _invalid_surface(material_key, "incomplete unindexed triangles")

		# An HDA that sets no LOD attribute simply has no such key here.
		if not surface.get("godot_lod", []) is Array:
			return _invalid_surface(material_key, "invalid LOD attribute")
		var houdini_lod_array: Array = surface.get("godot_lod", [])

		if not houdini_lod_array.is_empty():
			# godot_lod holds one screen-space distance per LOD, and the index array
			# holds the triangles of all LODs back to back. Group the triangles by
			# distance; distance 0.0 is the base surface, the rest become Godot LODs.
			if indices == null or indices.is_empty():
				return _invalid_surface(material_key, "LODs require triangle indices")
			var lod_dict := _group_indices_by_lod_distance(houdini_lod_array, surface_array[Mesh.ARRAY_INDEX])
			if not lod_dict.has(0.0):
				return _invalid_surface(material_key, "LOD counts/distances are invalid or base LOD 0.0 is missing")
			surface_array[Mesh.ARRAY_INDEX] = lod_dict[0.0]
			lod_dict.erase(0.0)
			array_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, surface_array, [], lod_dict)
		else:
			array_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, surface_array)

		if array_mesh.get_surface_count() != surface_id + 1:
			return _invalid_surface(material_key, "Godot rejected the surface arrays")

		if material_key != null or surface.has("godot_shader") or surface.has("godot_shader_material"):
			var material := resolver.resolve(material_key, surface, context)
			if material != null:
				array_mesh.surface_set_material(surface_id, material)
		surface_id += 1
	return array_mesh


static func _invalid_surface(material_key: Variant, reason: String) -> ArrayMesh:
	HoudiniLog.get_singleton().warning(LOG_CATEGORY, "Mesh rejected: surface %s: %s." % [str(material_key), reason])
	return null


## Adds the mesh to the scene at the path the HDA asked for and returns the instance.
static func _spawn_mesh_instance(context: HoudiniOutputContext, mesh_instance_key: Variant, array_mesh: ArrayMesh, storage_mode: int, resource_save_path: Variant) -> MeshInstance3D:
	var node_path := DEFAULT_MESH_NODE_NAME
	if mesh_instance_key != null:
		node_path = str(mesh_instance_key)

	var mesh_instance := context.place(node_path, DEFAULT_MESH_NODE_NAME, MeshInstance3D.new) as MeshInstance3D

	if storage_mode == STORAGE_MODE_INSTANCE:
		mesh_instance.mesh = array_mesh
	else:
		# Instance the resource that was just written, so the scene references the
		# saved file rather than an identical in-memory copy of it.
		var saved_mesh := load_mesh_resource_fresh(str(resource_save_path))
		mesh_instance.mesh = saved_mesh if saved_mesh != null else array_mesh
	return mesh_instance


## Generates the collision shape the HDA asked for. Delegated to [HoudiniCollisionBuilder].
static func _generate_collision(mesh_instance: MeshInstance3D, surface_data: Dictionary) -> bool:
	return HoudiniCollisionBuilder.build(mesh_instance, surface_data)


## Reads a detail attribute that arrives as a single element array,
## returning [param fallback] when it is missing or null.
static func _first_or_default(surface_data: Dictionary, attr_name: String, fallback: Variant) -> Variant:
	if not surface_data.has(attr_name) or not surface_data[attr_name] is Array:
		return fallback
	var values: Array = surface_data[attr_name]
	if values.is_empty() or values[0] == null:
		return fallback
	return values[0]


## Groups triangle indices by their LOD distance.
##
## Returns { distance: PackedInt32Array }, the shape [method ArrayMesh.add_surface_from_arrays]
## expects for its lods argument. Returns an empty dictionary if the arrays do not line up.
static func _group_indices_by_lod_distance(lod_distances: Array, indices: Array) -> Dictionary:
	var result: Dictionary = {}
	if indices.size() != 3 * lod_distances.size():
		return result

	for i in range(lod_distances.size()):
		var value = lod_distances[i]
		if not (value is float or value is int) or not is_finite(float(value)) or float(value) < 0.0:
			return {}
		var distance: float = value
		var triangle: PackedInt32Array = [indices[3 * i], indices[3 * i + 1], indices[3 * i + 2]]
		if result.has(distance):
			result[distance].append_array(triangle)
		else:
			result[distance] = triangle
	return result


## Writes [param mesh] to [param save_path], overwriting an existing [ArrayMesh] in place
## so that scenes already referencing it pick up the new geometry.
##
## Returns { ok, error, fallback_to_instance, message }; [code]message[/code] and
## [code]error[/code] only carry meaning when [code]ok[/code] is false.
static func save_mesh_resource(mesh: ArrayMesh, save_path: String) -> Dictionary:
	if mesh == null or mesh.get_surface_count() == 0:
		return {
			"ok": false,
			"error": ERR_INVALID_DATA,
			"fallback_to_instance": false,
			"message": "Cannot save an empty or invalid mesh.",
		}
	if save_path.is_empty():
		return {
			"ok": false,
			"error": ERR_INVALID_PARAMETER,
			"fallback_to_instance": true,
			"message": "Empty resource save path.",
		}

	# Ensure save directory exists before writing.
	var save_dir := save_path.get_base_dir()
	if not save_dir.is_empty() and not DirAccess.dir_exists_absolute(save_dir):
		var mkdir_result := DirAccess.make_dir_recursive_absolute(save_dir)
		if mkdir_result != OK:
			return {
				"ok": false,
				"error": mkdir_result,
				"fallback_to_instance": true,
				"message": "Could not create resource directory: %s" % save_dir,
			}

	if ResourceLoader.exists(save_path):
		var existing_resource := ResourceLoader.load(save_path, "", ResourceLoader.CACHE_MODE_REPLACE)
		if existing_resource == null:
			return {
				"ok": false,
				"error": ERR_FILE_CANT_OPEN,
				"fallback_to_instance": true,
				"message": "Existing resource could not be loaded: %s" % save_path,
			}

		if not existing_resource is ArrayMesh:
			return {
				"ok": false,
				"error": ERR_FILE_CANT_WRITE,
				"fallback_to_instance": true,
				"message": "Existing resource at %s is %s, expected ArrayMesh. Save aborted." % [save_path, existing_resource.get_class()],
			}

		copy_array_mesh_contents(existing_resource, mesh)
		var overwrite_result := ResourceSaver.save(existing_resource, save_path)
		return {
			"ok": overwrite_result == OK,
			"error": overwrite_result,
			"fallback_to_instance": overwrite_result != OK,
			"message": "Failed to overwrite existing ArrayMesh at %s." % save_path,
		}

	var create_result := ResourceSaver.save(mesh, save_path)
	return {
		"ok": create_result == OK,
		"error": create_result,
		"fallback_to_instance": create_result != OK,
		"message": "Failed to create mesh resource at %s." % save_path,
	}


## Replaces the surfaces of [param target_mesh] with those of [param source_mesh].
##
## Used instead of saving a new resource so the existing [ArrayMesh] object keeps its
## identity, and everything already pointing at it sees the update.
static func copy_array_mesh_contents(target_mesh: ArrayMesh, source_mesh: ArrayMesh) -> void:
	target_mesh.clear_surfaces()
	for surface_index in range(source_mesh.get_surface_count()):
		var primitive_type := source_mesh.surface_get_primitive_type(surface_index)
		var arrays := source_mesh.surface_get_arrays(surface_index)
		var blend_shape_arrays := []
		if source_mesh.has_method("surface_get_blend_shape_arrays"):
			blend_shape_arrays = source_mesh.surface_get_blend_shape_arrays(surface_index)
		var lods := _surface_lods(source_mesh, surface_index)
		target_mesh.add_surface_from_arrays(primitive_type, arrays, blend_shape_arrays, lods)
		var surface_material := source_mesh.surface_get_material(surface_index)
		if surface_material != null:
			target_mesh.surface_set_material(surface_index, surface_material)


# ArrayMesh exposes no public LOD getter in Godot 4.4. The rendering server
# returns edge lengths and packed index buffers; use the same index width as
# the base surface, including the 65536-vertex boundary.
static func _surface_lods(mesh: ArrayMesh, surface_index: int) -> Dictionary:
	var surface := RenderingServer.mesh_get_surface(mesh.get_rid(), surface_index)
	var packed_lods: Array = surface.get("lods", [])
	if not packed_lods.is_empty() and not packed_lods[0] is Dictionary:
		# Godot 4.4's mesh_get_surface accidentally returns recursive arrays for
		# LODs. Its resource serialization still carries the correct buffers.
		var stored_surface: Dictionary = mesh.get("_surfaces")[surface_index]
		var stored_lods: Array = stored_surface.get("lods", [])
		packed_lods = []
		for i in range(0, stored_lods.size(), 2):
			packed_lods.append({"edge_length": stored_lods[i], "index_data": stored_lods[i + 1]})
	var stride := 2 if int(surface.get("vertex_count", 0)) <= 65536 else 4
	var lods := {}
	for lod: Dictionary in packed_lods:
		var bytes: PackedByteArray = lod["index_data"]
		var indices := PackedInt32Array()
		indices.resize(bytes.size() / stride)
		for i in range(indices.size()):
			indices[i] = bytes.decode_u16(i * stride) if stride == 2 else bytes.decode_u32(i * stride)
		lods[float(lod["edge_length"])] = indices
	return lods


## Loads a saved mesh bypassing the resource cache, so the instance in the scene
## reflects what was just written to disk.
static func load_mesh_resource_fresh(save_path: String) -> Mesh:
	if save_path.is_empty() or not ResourceLoader.exists(save_path):
		return null
	return ResourceLoader.load(save_path, "Mesh", ResourceLoader.CACHE_MODE_REPLACE) as Mesh


static func _find_existing_mesh_instance(context: HoudiniOutputContext, mesh_instance_key: Variant) -> MeshInstance3D:
	if context == null or context.host == null:
		return null
	var root_out := context.host.get_node_or_null(HoudiniNodeUtil.OUTPUTS_ROOT_NAME)
	if root_out == null:
		return null
	var node_path := DEFAULT_MESH_NODE_NAME if mesh_instance_key == null else str(mesh_instance_key)
	var parts := node_path.split("/", false)
	if parts.is_empty():
		parts = PackedStringArray([DEFAULT_MESH_NODE_NAME])
	var cur: Node = root_out
	for p in parts:
		cur = cur.get_node_or_null(NodePath(p))
		if cur == null:
			return null
	return cur as MeshInstance3D
