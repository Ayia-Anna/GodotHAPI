@tool
class_name HoudiniExtraInputAdapters
extends RefCounted

## Pluggable P1.7 Input Adapters registered on [HoudiniInputNodes]:
## - [code]hda_direct_link[/code] (110): HDA-to-HDA direct Houdini node ID link (zero geo round-trip)
## - [code]multimesh_instance_3d[/code] (85): MultiMeshInstance3D -> Houdini point cloud (P/orient/scale/Cd/custom_data)
## - [code]tile_map_layer[/code] (75): Godot 4 TileMapLayer 2D tiles -> Houdini point cloud (XZ or XY plane)
## - [code]area_3d_bounding_volume[/code] (65): Area3D bounding volume auto-collecting overlapping MeshInstance3Ds
## - [code]recursive_container[/code] (50): Node3D subtree recursive mesh collection when recursive_children=true

static var _registered: bool = false


static func ensure_registered() -> void:
	if _registered:
		return
	_registered = true
	HoudiniInputNodes.register_adapter("hda_direct_link", 110, func(n: Node) -> bool: return n is HoudiniNode3D, _sync_hda_direct_link)
	HoudiniInputNodes.register_adapter("multimesh_instance_3d", 85, func(n: Node) -> bool: return n is MultiMeshInstance3D, _sync_multimesh)
	HoudiniInputNodes.register_adapter("grid_map", 82, func(n: Node) -> bool: return n.is_class("GridMap"), _sync_grid_map)
	HoudiniInputNodes.register_adapter("navigation_region_3d", 78, func(n: Node) -> bool: return n is NavigationRegion3D, _sync_navigation_region)
	HoudiniInputNodes.register_adapter("tile_map_layer", 75, func(n: Node) -> bool: return n.is_class("TileMapLayer"), _sync_tile_map_layer)
	HoudiniInputNodes.register_adapter("polygon_2d", 72, func(n: Node) -> bool: return n is Polygon2D, _sync_polygon_2d)
	HoudiniInputNodes.register_adapter("path_2d", 70, func(n: Node) -> bool: return n is Path2D, _sync_path_2d)
	HoudiniInputNodes.register_adapter("area_3d_bounding_volume", 65, func(n: Node) -> bool: return n is Area3D, _sync_bounding_volume)
	HoudiniInputNodes.register_adapter("recursive_container", 50, _match_recursive_container, _sync_recursive_container)


## HDA-to-HDA direct connection: reuses upstream HoudiniNode3D's live Houdini asset node ID directly.
static func _sync_hda_direct_link(host: Node, existing_node: Variant, input: HoudiniNode3D, _path: Variant, _attrs: Array, _settings: Dictionary) -> Variant:
	var asset := input.houdini_get_asset_node()
	if asset == null or asset.get_id() < 0:
		await input.cook()
		asset = input.houdini_get_asset_node()
	if asset != null and asset.get_id() >= 0:
		return asset
	HoudiniLog.get_singleton().warning("input", "Upstream HoudiniNode3D '%s' has no active Houdini node yet." % input.name)
	return existing_node


## MultiMeshInstance3D -> Houdini point cloud with P, orient, scale, Cd, and godot_custom_data.
static func _sync_multimesh(host: Node, existing_node: Variant, input: MultiMeshInstance3D, _path: Variant, _attrs: Array, settings: Dictionary) -> Variant:
	var mm := input.multimesh
	if mm == null or mm.instance_count <= 0:
		return existing_node

	var count := mm.visible_instance_count if mm.visible_instance_count >= 0 else mm.instance_count
	var keep_world := bool(settings.get("keep_world_transform", true))
	var base_xf := input.global_transform if keep_world else Transform3D.IDENTITY

	var positions := PackedVector3Array()
	var orients: Array = []
	var scales := PackedVector3Array()
	var colors := PackedColorArray()
	var custom_data := PackedColorArray()
	positions.resize(count)
	orients.resize(count)
	scales.resize(count)
	if mm.use_colors:
		colors.resize(count)
	if mm.use_custom_data:
		custom_data.resize(count)

	for i in range(count):
		var xf := base_xf * mm.get_instance_transform(i)
		positions[i] = xf.origin
		scales[i] = xf.basis.get_scale()
		orients[i] = xf.basis.orthonormalized().get_rotation_quaternion()
		if mm.use_colors:
			colors[i] = mm.get_instance_color(i)
		if mm.use_custom_data:
			custom_data[i] = mm.get_instance_custom_data(i)

	var pattrs: Dictionary = {
		"orient": orients,
		"scale": scales,
	}
	if mm.use_colors:
		pattrs["Cd"] = colors
	if mm.use_custom_data:
		pattrs["godot_custom_data"] = custom_data

	var pt_node: HoudiniInputNode = existing_node if existing_node is HoudiniInputNode else HoudiniInputNode.new()
	await HoudiniNodeUtil.await_task(host, pt_node.instantiate())
	await HoudiniNodeUtil.await_task(host, pt_node.set_geo_from_points(positions, pattrs, true))
	return pt_node


## TileMapLayer (Godot 4 2D tilemap) -> Houdini point cloud carrying cell coords, source_id, atlas_coords, alt_tile.
static func _sync_tile_map_layer(host: Node, existing_node: Variant, input: Node, _path: Variant, _attrs: Array, settings: Dictionary) -> Variant:
	var cells: Array = input.call("get_used_cells")
	if cells.is_empty():
		return existing_node

	var scale_factor := float(settings.get("tile_scale", 0.01))
	var plane := str(settings.get("plane", "xz")).to_lower()
	var count := cells.size()

	var positions := PackedVector3Array()
	var source_ids := PackedInt32Array()
	var alt_tiles := PackedInt32Array()
	var atlas_uvs := PackedVector2Array()
	var cell_coords := PackedVector2Array()
	positions.resize(count)
	source_ids.resize(count)
	alt_tiles.resize(count)
	atlas_uvs.resize(count)
	cell_coords.resize(count)

	for i in range(count):
		var cell: Vector2i = cells[i]
		var local_2d: Vector2 = input.call("map_to_local", cell) * scale_factor
		if plane == "xy":
			positions[i] = Vector3(local_2d.x, -local_2d.y, 0.0)
		else:
			positions[i] = Vector3(local_2d.x, 0.0, local_2d.y)
		source_ids[i] = int(input.call("get_cell_source_id", cell))
		alt_tiles[i] = int(input.call("get_cell_alternative_tile", cell))
		var atlas: Vector2i = input.call("get_cell_atlas_coords", cell)
		atlas_uvs[i] = Vector2(atlas.x, atlas.y)
		cell_coords[i] = Vector2(cell.x, cell.y)

	var pattrs: Dictionary = {
		"tile_source_id": source_ids,
		"tile_alt_id": alt_tiles,
		"tile_atlas": atlas_uvs,
		"tile_cell": cell_coords,
	}

	var pt_node: HoudiniInputNode = existing_node if existing_node is HoudiniInputNode else HoudiniInputNode.new()
	await HoudiniNodeUtil.await_task(host, pt_node.instantiate())
	await HoudiniNodeUtil.await_task(host, pt_node.set_geo_from_points(positions, pattrs, true))
	return pt_node


## Area3D BoundingVolume -> collects overlapping MeshInstance3Ds within the Area3D's world AABB
## and sends them (or reference points if import_as_reference=true) to Houdini.
static func _sync_bounding_volume(host: Node, existing_node: Variant, area: Area3D, _path: Variant, attrs: Array, settings: Dictionary) -> Variant:
	var vol_aabb := compute_area_world_aabb(area)
	var search_root: Node = host.get_tree().edited_scene_root if (host.get_tree() != null and host.get_tree().edited_scene_root != null) else (host.get_parent() if host.get_parent() != null else host)
	var hits: Array[MeshInstance3D] = []
	_collect_overlapping_meshes(search_root, host, vol_aabb, hits)

	if hits.is_empty():
		# Fallback: send the bounding volume box itself so Houdini receives the volume bounds.
		var box := BoxMesh.new()
		box.size = Vector3(maxf(vol_aabb.size.x, 0.01), maxf(vol_aabb.size.y, 0.01), maxf(vol_aabb.size.z, 0.01))
		var box_node: HoudiniInputNode = existing_node if existing_node is HoudiniInputNode else HoudiniInputNode.new()
		await HoudiniNodeUtil.await_task(host, box_node.instantiate())
		await HoudiniNodeUtil.await_task(host, box_node.set_geo_from_mesh(box, attrs))
		await HoudiniNodeUtil.await_task(host, box_node.set_transform(Transform3D(Basis.IDENTITY, vol_aabb.get_center())))
		return box_node

	if bool(settings.get("import_as_reference", false)):
		return await _upload_reference_points(host, existing_node, hits)

	var merged := _merge_meshes_world(hits)
	var mesh_node: HoudiniInputNode = existing_node if existing_node is HoudiniInputNode else HoudiniInputNode.new()
	await HoudiniNodeUtil.await_task(host, mesh_node.instantiate())
	await HoudiniNodeUtil.await_task(host, mesh_node.set_geo_from_mesh(merged, attrs, true))
	return mesh_node


static func _match_recursive_container(node: Node) -> bool:
	return node is Node3D and not (node is MeshInstance3D) and not (node is Path3D) and not (node is CSGShape3D) and not (node is HoudiniNode3D)


static func _sync_recursive_container(host: Node, existing_node: Variant, container: Node3D, _path: Variant, attrs: Array, settings: Dictionary) -> Variant:
	var meshes: Array[MeshInstance3D] = []
	_collect_descendant_meshes(container, meshes)
	if meshes.is_empty():
		return existing_node
	if bool(settings.get("import_as_reference", false)):
		return await _upload_reference_points(host, existing_node, meshes)
	var merged := _merge_meshes_world(meshes)
	var mesh_node: HoudiniInputNode = existing_node if existing_node is HoudiniInputNode else HoudiniInputNode.new()
	await HoudiniNodeUtil.await_task(host, mesh_node.instantiate())
	await HoudiniNodeUtil.await_task(host, mesh_node.set_geo_from_mesh(merged, attrs, true))
	return mesh_node


static func _upload_reference_points(host: Node, existing_node: Variant, nodes: Array[MeshInstance3D]) -> Variant:
	var count := nodes.size()
	var positions := PackedVector3Array()
	var orients: Array = []
	var scales := PackedVector3Array()
	var refs := PackedStringArray()
	positions.resize(count)
	orients.resize(count)
	scales.resize(count)
	refs.resize(count)
	for i in range(count):
		var xf := nodes[i].global_transform
		positions[i] = xf.origin
		orients[i] = xf.basis.orthonormalized().get_rotation_quaternion()
		scales[i] = xf.basis.get_scale()
		refs[i] = nodes[i].mesh.resource_path if (nodes[i].mesh != null and not nodes[i].mesh.resource_path.is_empty()) else str(nodes[i].name)
	var pt_node: HoudiniInputNode = existing_node if existing_node is HoudiniInputNode else HoudiniInputNode.new()
	await HoudiniNodeUtil.await_task(host, pt_node.instantiate())
	await HoudiniNodeUtil.await_task(host, pt_node.set_geo_from_points(positions, {
		"orient": orients,
		"scale": scales,
		"godot_reference_path": refs,
	}, true))
	return pt_node


static func compute_area_world_aabb(area: Area3D) -> AABB:
	var has_aabb := false
	var combined := AABB()
	for child in area.get_children():
		if child is CollisionShape3D and child.shape != null:
			var local_aabb := AABB(Vector3(-0.5, -0.5, -0.5), Vector3.ONE)
			if child.shape is BoxShape3D:
				var sz: Vector3 = child.shape.size
				local_aabb = AABB(-sz * 0.5, sz)
			elif child.shape is SphereShape3D:
				var r: float = child.shape.radius
				local_aabb = AABB(Vector3(-r, -r, -r), Vector3(r * 2.0, r * 2.0, r * 2.0))
			elif child.shape is CapsuleShape3D:
				var r: float = child.shape.radius
				var h: float = child.shape.height
				local_aabb = AABB(Vector3(-r, -h * 0.5, -r), Vector3(r * 2.0, h, r * 2.0))
			var world_aabb: AABB = child.global_transform * local_aabb
			combined = world_aabb if not has_aabb else combined.merge(world_aabb)
			has_aabb = true
	if not has_aabb:
		combined = AABB(area.global_position - Vector3.ONE, Vector3(2, 2, 2))
	return combined


static func _collect_overlapping_meshes(node: Node, exclude_host: Node, vol_aabb: AABB, out: Array[MeshInstance3D]) -> void:
	if node == null or node == exclude_host:
		return
	if node is MeshInstance3D and node.mesh != null:
		var world_aabb: AABB = node.global_transform * node.mesh.get_aabb()
		if vol_aabb.intersects(world_aabb):
			out.append(node)
	for child in node.get_children():
		_collect_overlapping_meshes(child, exclude_host, vol_aabb, out)


static func _collect_descendant_meshes(node: Node, out: Array[MeshInstance3D]) -> void:
	if node is MeshInstance3D and node.mesh != null:
		out.append(node)
	for child in node.get_children():
		_collect_descendant_meshes(child, out)


static func _merge_meshes_world(meshes: Array[MeshInstance3D]) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for mi in meshes:
		if mi.mesh == null:
			continue
		for s in range(mi.mesh.get_surface_count()):
			st.append_from(mi.mesh, s, mi.global_transform)
	return st.commit()


# ─────────────────────────────────────────────
# Godot-Native Ecosystem Input Adapters (#6)
# ─────────────────────────────────────────────

## GridMap 3D voxel cells -> Houdini point cloud with P, orient, cell_item, cell_orientation,
## cell_coord, and item_name from its MeshLibrary.
static func _sync_grid_map(host: Node, existing_node: Variant, grid_map: Node, _path: Variant, _attrs: Array, settings: Dictionary) -> Variant:
	var cells: Array = grid_map.call("get_used_cells")
	if cells.is_empty():
		return existing_node

	var keep_world := bool(settings.get("keep_world_transform", true))
	var base_xf: Transform3D = (grid_map as Node3D).global_transform if (keep_world and grid_map is Node3D) else Transform3D.IDENTITY
	var mesh_lib: MeshLibrary = grid_map.get("mesh_library") as MeshLibrary

	var count := cells.size()
	var positions := PackedVector3Array()
	var orients: Array = []
	var items := PackedInt32Array()
	var ori_indices := PackedInt32Array()
	var coords := PackedVector3Array()
	var item_names := PackedStringArray()
	positions.resize(count)
	orients.resize(count)
	items.resize(count)
	ori_indices.resize(count)
	coords.resize(count)
	item_names.resize(count)

	for i in range(count):
		var cell: Vector3i = cells[i]
		var local_pos: Vector3 = grid_map.call("map_to_local", cell)
		positions[i] = base_xf * local_pos
		var item_id := int(grid_map.call("get_cell_item", cell))
		var ori_idx := int(grid_map.call("get_cell_item_orientation", cell))
		var cell_basis: Basis = grid_map.call("get_basis_with_orthogonal_index", ori_idx)
		orients[i] = (base_xf.basis * cell_basis).orthonormalized().get_rotation_quaternion()
		items[i] = item_id
		ori_indices[i] = ori_idx
		coords[i] = Vector3(cell.x, cell.y, cell.z)
		item_names[i] = mesh_lib.get_item_name(item_id) if (mesh_lib != null and item_id >= 0) else ""

	var pattrs: Dictionary = {
		"orient": orients,
		"cell_item": items,
		"cell_orientation": ori_indices,
		"cell_coord": coords,
		"item_name": item_names,
	}
	var pt_node: HoudiniInputNode = existing_node if existing_node is HoudiniInputNode else HoudiniInputNode.new()
	await HoudiniNodeUtil.await_task(host, pt_node.instantiate())
	await HoudiniNodeUtil.await_task(host, pt_node.set_geo_from_points(positions, pattrs, true))
	return pt_node


## NavigationRegion3D -> converts its NavigationMesh walkable polygons into a Houdini mesh input.
static func build_mesh_from_navigation_mesh(nav_mesh: NavigationMesh) -> ArrayMesh:
	if nav_mesh == null:
		return null
	var verts := nav_mesh.get_vertices()
	var poly_count := nav_mesh.get_polygon_count()
	if verts.is_empty() or poly_count <= 0:
		return null

	var tri_indices := PackedInt32Array()
	for p in range(poly_count):
		var poly := nav_mesh.get_polygon(p)
		if poly.size() < 3:
			continue
		for k in range(1, poly.size() - 1):
			tri_indices.append(poly[0])
			tri_indices.append(poly[k])
			tri_indices.append(poly[k + 1])

	if tri_indices.is_empty():
		return null

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_INDEX] = tri_indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


static func _sync_navigation_region(host: Node, existing_node: Variant, nav_region: NavigationRegion3D, _path: Variant, attrs: Array, settings: Dictionary) -> Variant:
	var nav_mesh := build_mesh_from_navigation_mesh(nav_region.navigation_mesh)
	if nav_mesh == null:
		return existing_node
	var keep_world := bool(settings.get("keep_world_transform", true))
	var mesh_node: HoudiniInputNode = existing_node if existing_node is HoudiniInputNode else HoudiniInputNode.new()
	await HoudiniNodeUtil.await_task(host, mesh_node.instantiate())
	await HoudiniNodeUtil.await_task(host, mesh_node.set_geo_from_mesh(nav_mesh, attrs, true))
	if keep_world:
		await HoudiniNodeUtil.await_task(host, mesh_node.set_transform(nav_region.global_transform))
	return mesh_node


## Polygon2D -> closed 3D curve on XZ (default) or XY plane.
static func _sync_polygon_2d(host: Node, existing_node: Variant, poly_node: Polygon2D, _path: Variant, _attrs: Array, settings: Dictionary) -> Variant:
	var pts := poly_node.polygon
	if pts.size() < 2:
		return existing_node

	var scale_2d := float(settings.get("scale_2d", 0.01))
	var plane := str(settings.get("plane", "xz")).to_lower()
	var xf2d := poly_node.global_transform

	var tmp_path := Path3D.new()
	var curve := Curve3D.new()
	for pt in pts:
		var w2 := xf2d * pt * scale_2d
		var p3 := Vector3(w2.x, -w2.y, 0.0) if plane == "xy" else Vector3(w2.x, 0.0, w2.y)
		curve.add_point(p3)
	curve.closed = true
	tmp_path.curve = curve

	var curve_node: HoudiniCurveInputNode = existing_node if existing_node is HoudiniCurveInputNode else HoudiniCurveInputNode.new()
	await HoudiniNodeUtil.await_task(host, curve_node.instantiate())
	await HoudiniNodeUtil.await_task(host, curve_node.set_bezier_curve_from_path_3d(tmp_path))
	tmp_path.free()
	return curve_node


## Path2D -> native cubic Bezier Houdini curve preserving Curve2D in/out tangents.
static func _sync_path_2d(host: Node, existing_node: Variant, path_2d: Path2D, _path: Variant, _attrs: Array, settings: Dictionary) -> Variant:
	var c2 := path_2d.curve
	if c2 == null or c2.point_count < 2:
		return existing_node

	var scale_2d := float(settings.get("scale_2d", 0.01))
	var plane := str(settings.get("plane", "xz")).to_lower()
	var xf2d := path_2d.global_transform

	var tmp_path := Path3D.new()
	var curve := Curve3D.new()
	for i in range(c2.point_count):
		var p2 := xf2d * c2.get_point_position(i) * scale_2d
		var in2 := xf2d.basis_xform(c2.get_point_in(i)) * scale_2d
		var out2 := xf2d.basis_xform(c2.get_point_out(i)) * scale_2d
		var p3 := Vector3(p2.x, -p2.y, 0.0) if plane == "xy" else Vector3(p2.x, 0.0, p2.y)
		var in3 := Vector3(in2.x, -in2.y, 0.0) if plane == "xy" else Vector3(in2.x, 0.0, in2.y)
		var out3 := Vector3(out2.x, -out2.y, 0.0) if plane == "xy" else Vector3(out2.x, 0.0, out2.y)
		curve.add_point(p3, in3, out3)
	tmp_path.curve = curve

	var curve_node: HoudiniCurveInputNode = existing_node if existing_node is HoudiniCurveInputNode else HoudiniCurveInputNode.new()
	await HoudiniNodeUtil.await_task(host, curve_node.instantiate())
	await HoudiniNodeUtil.await_task(host, curve_node.set_bezier_curve_from_path_3d(tmp_path))
	tmp_path.free()
	return curve_node
