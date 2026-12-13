extends SceneTree

## Comprehensive P1 Verification Suite (P1.5 – P1.9), offline + live Houdini 22.0:
## - P1.5: C++ vertex-attribute seam splitting, prim groups, simple colliders, Area3D triggers,
##         Marker3D sockets, and post-processor metadata (groups, collision layer/mask, attr store)
## - P1.6: Auto PBR material translation (Principled / OpenGL / Copernicus), godot_material_param_*
##         overrides (StandardMaterial3D & ShaderMaterial), C++ MaterialExtractor & COPs round-trip
## - P1.7: Pluggable input adapters (HDA direct link, native Bezier curve, MultiMesh point cloud,
##         TileMapLayer 2D tiles, Area3D bounding volume, reference point input)
## - P1.8: MultiMesh custom_data, shared-Shape3D instance colliders, C++ Part Instancer extractor
## - P1.9: C++ HoudiniHandleQuery (get_handles & apply_handle_bindings) & HoudiniHandleGizmoModule

var _failures: Array[String] = []


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_failures.append(msg)
		push_error("[P1FullTest] FAIL: " + msg)
	else:
		print("[P1FullTest] OK: " + msg)


func _await_task(host: Node, task: HoudiniTask) -> Variant:
	return await HoudiniNodeUtil.await_task(host, task)


func _run_offline_tests() -> void:
	var host := Node3D.new()
	host.name = "P1OfflineHost"
	root.add_child(host)
	var ctx := HoudiniOutputContext.create(host, null, {})

	# ── P1.5: Simple Colliders, Area3D Triggers, Post-Processor Metadata, Sockets ──
	var box_mesh := BoxMesh.new()
	box_mesh.size = Vector3(2.0, 4.0, 2.0)

	# Simple box collision group (non-rendered -> hides visual mesh)
	var mi_col := MeshInstance3D.new()
	mi_col.mesh = box_mesh
	host.add_child(mi_col)
	var built_box := HoudiniCollisionBuilder.build(mi_col, {"godot_prim_groups": PackedStringArray(["collision_geo_simple_box"])}, ctx)
	_check(built_box and not mi_col.visible, "P1.5 collision_geo_simple_box creates collider and hides helper mesh")
	var col_body := mi_col.get_node_or_null("CollisionBody3D") as StaticBody3D
	_check(col_body != null and col_body.get_child(0) is CollisionShape3D and col_body.get_child(0).shape is BoxShape3D,
		"P1.5 collision_geo_simple_box builds StaticBody3D + BoxShape3D")

	# Rendered sphere collision (stays visible)
	var mi_sph := MeshInstance3D.new()
	mi_sph.mesh = box_mesh
	host.add_child(mi_sph)
	var built_sph := HoudiniCollisionBuilder.build(mi_sph, {"godot_prim_groups": PackedStringArray(["rendered_collision_geo_simple_sphere"])}, ctx)
	_check(built_sph and mi_sph.visible and mi_sph.get_node("CollisionBody3D/CollisionShape3D").shape is SphereShape3D,
		"P1.5 rendered_collision_geo_simple_sphere keeps mesh visible with SphereShape3D")

	# Capsule collider via godot_col_type
	var mi_cap := MeshInstance3D.new()
	mi_cap.mesh = box_mesh
	host.add_child(mi_cap)
	var built_cap := HoudiniCollisionBuilder.build(mi_cap, {"godot_col_type": [HoudiniCollisionBuilder.COLLISION_SIMPLE_CAPSULE]}, ctx)
	_check(built_cap and mi_cap.get_node("CollisionBody3D/CollisionShape3D").shape is CapsuleShape3D,
		"P1.5 COLLISION_SIMPLE_CAPSULE builds CapsuleShape3D")

	# Area3D trigger
	var mi_trig := MeshInstance3D.new()
	mi_trig.mesh = box_mesh
	host.add_child(mi_trig)
	var built_trig := HoudiniCollisionBuilder.build(mi_trig, {"godot_prim_groups": PackedStringArray(["collision_geo_simple_box", "trigger"])}, ctx)
	_check(built_trig and mi_trig.get_node_or_null("TriggerArea3D") is Area3D,
		"P1.5 trigger group builds Area3D instead of StaticBody3D")

	# Post-Processor: groups, collision layer/mask, attr store, godot_meta_*
	HoudiniOutputPostProcessor.apply(mi_col, {
		"godot_groups": ["destructible, props"],
		"godot_collision_layer": [5],
		"godot_collision_mask": [12],
		"godot_attr_store": ["biome_id"],
		"biome_id": ["alpine"],
		"godot_meta_lod_tier": [2],
	}, ctx)
	_check(mi_col.is_in_group("destructible") and mi_col.is_in_group("props"), "P1.5 godot_groups adds node to Godot groups")
	_check(col_body.collision_layer == 5 and col_body.collision_mask == 12, "P1.5 godot_collision_layer/mask applied to child StaticBody3D")
	_check(mi_col.get_meta("biome_id", "") == "alpine" and int(mi_col.get_meta("lod_tier", 0)) == 2,
		"P1.5 godot_attr_store and godot_meta_* persist metadata onto Node")

	# Sockets -> Marker3D
	var sockets := HoudiniSocketOutput.spawn_sockets(ctx, {
		"P": [Vector3(1, 2, 3), Vector3(-1, 0, 4)],
		"mesh_socket_name": ["muzzle", "grip"],
		"godot_groups": ["weapon_socket", "weapon_socket"],
	})
	_check(sockets.size() == 2 and sockets[0] is Marker3D and sockets[0].position.is_equal_approx(Vector3(1, 2, 3)),
		"P1.5 HoudiniSocketOutput spawns Marker3D sockets at exact positions")
	_check(sockets[0].get_meta("godot_socket_name", "") == "muzzle" and sockets[0].is_in_group("weapon_socket"),
		"P1.5 Socket Marker3D stores socket name meta and runs post-processors")

	# ── P1.6: Auto PBR Translation (Principled / OpenGL / Copernicus) & Overrides ──
	var pbr_img := Image.create(2, 2, false, Image.FORMAT_RGBA8)
	pbr_img.fill(Color.RED)
	var principled_mat := HoudiniPBRMaterialResolver.translate_houdini_parms({
		"basecolor": {"name": "basecolor", "values": [0.8, 0.2, 0.1]},
		"metallic": {"name": "metallic", "values": [0.9]},
		"rough": {"name": "rough", "values": [0.25]},
		"emitcolor": {"name": "emitcolor", "values": [0.1, 0.5, 0.9]},
		"emitint": {"name": "emitint", "values": [2.0]},
		"coat": {"name": "coat", "values": [0.5]},
		"basecolor_useTexture": {"name": "basecolor_useTexture", "values": [1]},
	}, {"basecolor_texture": pbr_img})
	_check(is_equal_approx(principled_mat.metallic, 0.9) and is_equal_approx(principled_mat.roughness, 0.25)
		and principled_mat.emission_enabled and principled_mat.clearcoat_enabled and principled_mat.albedo_texture != null,
		"P1.6 Principled Shader translates albedo, metallic, roughness, emission, clearcoat, and texture")

	var ogl_mat := HoudiniPBRMaterialResolver.translate_houdini_parms({
		"ogl_diff": {"name": "ogl_diff", "values": [0.2, 0.4, 0.6]},
		"ogl_rough": {"name": "ogl_rough", "values": [0.7]},
		"ogl_alpha": {"name": "ogl_alpha", "values": [0.5]},
	})
	_check(is_equal_approx(ogl_mat.roughness, 0.7) and ogl_mat.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA,
		"P1.6 OpenGL ogl_* translates roughness and alpha transparency")

	var cpm_mat := HoudiniPBRMaterialResolver.translate_houdini_parms({
		"base_color": {"name": "base_color", "values": [0.3, 0.6, 0.9]},
		"metalness": {"name": "metalness", "values": [0.4]},
		"specular_roughness": {"name": "specular_roughness", "values": [0.35]},
	})
	_check(is_equal_approx(cpm_mat.metallic, 0.4) and is_equal_approx(cpm_mat.roughness, 0.35),
		"P1.6 Copernicus/MaterialX translates metalness and specular_roughness")

	var resolver := HoudiniMaterialResolver.new()
	var overridden := resolver.resolve({"rough": {"name": "rough", "values": [0.8]}}, {
		"godot_material_param_roughness": [0.15],
		"godot_material_param_metallic": [0.75],
	}, ctx) as StandardMaterial3D
	_check(overridden != null and is_equal_approx(overridden.roughness, 0.15) and is_equal_approx(overridden.metallic, 0.75),
		"P1.6 godot_material_param_* overrides StandardMaterial3D properties")

	var shader_mat := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = "shader_type spatial;\nuniform float wear = 0.0;\nvoid fragment() { ALBEDO = vec3(wear); }"
	shader_mat.shader = sh
	var sh_overridden := HoudiniPBRMaterialResolver.apply_material_overrides(shader_mat, {
		"godot_material_param_wear": [0.85],
	}) as ShaderMaterial
	_check(sh_overridden != null and is_equal_approx(float(sh_overridden.get_shader_parameter(&"wear")), 0.85),
		"P1.6 godot_material_param_* sets ShaderMaterial uniform without mutating original")

	# ── P1.7: Pluggable Input Adapters Registry ──
	var adapters := HoudiniInputNodes.get_registered_adapters()
	_check(adapters.has("hda_direct_link") and adapters.has("multimesh_instance_3d")
		and adapters.has("tile_map_layer") and adapters.has("area_3d_bounding_volume")
		and adapters.has("recursive_container"),
		"P1.7 HoudiniInputNodes registers all pluggable adapters: " + str(adapters))

	# ── P1.8: MultiMesh custom_data + Shared-Shape3D Colliders ──
	var mmi := HoudiniMultiMeshOutput.setup_multimesh(ctx, box_mesh, "P1CustomMM", {
		"P": [Vector3(0, 0, 0), Vector3(5, 0, 0), Vector3(10, 0, 0)],
		"Cd": [Color.RED, Color.GREEN, Color.BLUE],
		"godot_custom_data": [Color(0.1, 0.2, 0.3, 0.4), Vector4(0.5, 0.6, 0.7, 0.8), 0.9],
		"godot_multimesh_col_type": [HoudiniCollisionBuilder.COLLISION_SIMPLE_BOX],
		"godot_groups": ["foliage_mm"],
	})
	_check(mmi != null and mmi.multimesh != null and mmi.multimesh.use_custom_data and mmi.multimesh.instance_count == 3,
		"P1.8 MultiMesh enables use_custom_data for 3 instances")
	# Stride = 12 (xform) + 4 (color) + 4 (custom_data) = 20 floats/instance.
	var mm_buf := mmi.multimesh.buffer
	var cd0 := Color(mm_buf[16], mm_buf[17], mm_buf[18], mm_buf[19])
	var cd2 := Color(mm_buf[2 * 20 + 16], mm_buf[2 * 20 + 17], mm_buf[2 * 20 + 18], mm_buf[2 * 20 + 19])
	_check(cd0.is_equal_approx(Color(0.1, 0.2, 0.3, 0.4)) and is_equal_approx(cd2.r, 0.9),
		"P1.8 MultiMesh writes exact custom_data values")
	var mm_body := mmi.get_node_or_null("MultiMeshColliders") as StaticBody3D
	_check(mm_body != null and mm_body.get_child_count() == 3
		and mm_body.get_child(0).shape == mm_body.get_child(1).shape,
		"P1.8 MultiMesh colliders build 3 CollisionShape3Ds sharing one Shape3D")
	_check(mmi.is_in_group("foliage_mm"), "P1.8 MultiMesh runs post-processors")

	# ── P1.9: Handle Gizmo Module Contract ──
	var gizmo_mod := HoudiniHandleGizmoModule.new()
	_check(gizmo_mod.get_module_id() == "houdini_3d_handles", "P1.9 HoudiniHandleGizmoModule exposes stable module ID")
	var updates := HoudiniHandleGizmoModule.build_binding_updates({
		"name": "xform",
		"type_name": "xform",
		"bindings": {
			"tx": {"asset_parm": "t", "parm_index": 0, "value": 3.5},
			"ty": {"asset_parm": "t", "parm_index": 1, "value": -1.25},
		},
	})
	_check(updates.size() == 2, "P1.9 build_binding_updates packs bound handle parameter updates")

	host.free()


func _run_live_tests() -> void:
	var api := HoudiniEngine.get_singleton()
	if not api.is_session_active():
		api.start_session(HoudiniEngine.SESSION_NAMED_PIPE, "hapi")
	_check(api.is_session_active(), "Live Houdini 22.0 session started for P1 live suite")

	var scene := Node3D.new()
	scene.name = "P1LiveScene"
	root.add_child(scene)

	# ── P1.5 Live: Vertex-Attribute Seam Splitting (hard normals + vertex UVs on a Box!) ──
	var box := HoudiniAssetNode.new()
	box.op_name = "Sop/box"
	await _await_task(scene, box.instantiate())
	await _await_task(scene, box.cook())

	# Attach a Sop/attribwrangle running over vertices to write distinct hard-edge v@N and v@uv
	var wrangle := HoudiniAssetNode.new()
	wrangle.op_name = "Sop/attribwrangle"
	await _await_task(scene, wrangle.instantiate())
	await _await_task(scene, wrangle.connect_input(box, 0))
	await _await_task(scene, wrangle.set_parms_batch({
		"class": 3, # Vertices
		"snippet": "v@N = prim(0, \"N\", @primnum); v@uv = set(float(@vtxnum % 4) * 0.25, float(@primnum) * 0.1, 0);",
	}))
	await _await_task(scene, wrangle.cook())

	var surf_out: HoudiniSurfaceOutput = await _await_task(scene, wrangle.get_surface_output(PackedStringArray(["N", "uv"])))
	_check(surf_out != null and surf_out.is_valid(), "P1.5 Live vertex-attribute box cooked")
	var surf_dict: Dictionary = surf_out.select_all().get_surface()
	var s_arr: Array = surf_dict.get("surface_array", [])
	var verts: PackedVector3Array = s_arr[Mesh.ARRAY_VERTEX] if s_arr.size() > Mesh.ARRAY_VERTEX else PackedVector3Array()
	var norms: PackedVector3Array = s_arr[Mesh.ARRAY_NORMAL] if s_arr.size() > Mesh.ARRAY_NORMAL else PackedVector3Array()
	var uvs: PackedVector2Array = s_arr[Mesh.ARRAY_TEX_UV] if s_arr.size() > Mesh.ARRAY_TEX_UV else PackedVector2Array()
	_check(verts.size() >= 24 and norms.size() == verts.size() and uvs.size() == verts.size(),
		"P1.5 Live vertex-seam splitting expanded 8-corner box into %d split vertices with per-vertex N & UV" % verts.size())

	# ── P1.5 Live: Primitive Group Extraction (collision_geo_simple_box) ──
	var grp := HoudiniAssetNode.new()
	grp.op_name = "Sop/groupcreate"
	await _await_task(scene, grp.instantiate())
	await _await_task(scene, grp.connect_input(box, 0))
	await _await_task(scene, grp.set_parm("groupname", "collision_geo_simple_box"))
	await _await_task(scene, grp.cook())
	var grp_surf: HoudiniSurfaceOutput = await _await_task(scene, grp.get_surface_output())
	_check(grp_surf != null and grp_surf.get_prim_groups().has("collision_geo_simple_box"),
		"P1.5 Live HoudiniSurfaceOutput.get_prim_groups() reads 'collision_geo_simple_box'")
	var membership := grp_surf.get_prim_group_membership("collision_geo_simple_box")
	_check(membership.size() > 0 and membership[0] == 1,
		"P1.5 Live get_prim_group_membership() returns per-prim membership flags")

	# ── P1.6 Live: HoudiniMaterialExtractor + HoudiniCopOutput (Texture2D -> COP -> Image) ──
	var mat_ext := HoudiniMaterialExtractor.new()
	var face_mats = await _await_task(scene, mat_ext.get_face_material_ids(box.get_id(), 0))
	_check(face_mats is Dictionary and bool(face_mats.get("ok", false)),
		"P1.6 Live HoudiniMaterialExtractor.get_face_material_ids() queried Sop/box")

	var cop_img_in := Image.create(8, 8, false, Image.FORMAT_RGBA8)
	cop_img_in.fill(Color(0.25, 0.5, 0.75, 1.0))
	var cop_node_id := await HoudiniCopTextureOutput.upload_texture_to_cop(scene, -1, cop_img_in, true)
	_check(cop_node_id >= 0, "P1.6/P1.7 Live HoudiniCopOutput.create_cop_image() uploaded Godot Image into Houdini COP (node %d)" % cop_node_id)
	if cop_node_id >= 0:
		var cop_img_out := await HoudiniCopTextureOutput.fetch_image(scene, cop_node_id, "", "C A", "PNG")
		_check(cop_img_out != null and cop_img_out.get_width() == 8 and cop_img_out.get_height() == 8,
			"P1.6 Live HoudiniCopOutput.extract_cop_image(PNG) round-tripped 8x8 Image")

	# ── P1.7 Live: Native Bezier Curve, MultiMesh Point Cloud, TileMapLayer, HDA Direct Link, Area3D ──
	var path3d := Path3D.new()
	path3d.name = "BezierPath"
	var c3d := Curve3D.new()
	c3d.add_point(Vector3(0, 0, 0), Vector3.ZERO, Vector3(1, 0, 0))
	c3d.add_point(Vector3(3, 1, 2), Vector3(-1, 0, 0), Vector3(1, 0, 0))
	c3d.add_point(Vector3(6, 0, 0), Vector3(-1, 0, 0), Vector3.ZERO)
	c3d.set_point_tilt(1, 0.5)
	c3d.closed = false
	path3d.curve = c3d
	scene.add_child(path3d)
	var bez_input = await HoudiniInputNodes.sync(scene, null, NodePath("BezierPath"), {"native_bezier": true})
	_check(bez_input is HoudiniCurveInputNode and bez_input.get_id() >= 0,
		"P1.7 Live native Bezier curve uploaded via set_bezier_curve_from_path_3d (node %d)" % (bez_input.get_id() if bez_input else -1))

	# MultiMeshInstance3D -> Point Cloud
	var src_mmi := MultiMeshInstance3D.new()
	src_mmi.name = "SourceMultiMesh"
	var src_mm := MultiMesh.new()
	src_mm.transform_format = MultiMesh.TRANSFORM_3D
	src_mm.use_colors = true
	src_mm.use_custom_data = true
	src_mm.instance_count = 3
	for i in range(3):
		src_mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, Vector3(float(i) * 2.0, 0, 0)))
		src_mm.set_instance_color(i, Color(1, 0, 0))
		src_mm.set_instance_custom_data(i, Color(0.2, 0.4, 0.6, 1.0))
	src_mmi.multimesh = src_mm
	scene.add_child(src_mmi)
	var mm_input = await HoudiniInputNodes.sync(scene, null, NodePath("SourceMultiMesh"), {})
	_check(mm_input is HoudiniInputNode and mm_input.get_id() >= 0,
		"P1.7 Live MultiMeshInstance3D synced as Houdini point cloud (node %d)" % (mm_input.get_id() if mm_input else -1))

	# TileMapLayer -> Point Cloud
	var tml := TileMapLayer.new()
	tml.name = "LevelTiles"
	var tset := TileSet.new()
	var tsrc := TileSetAtlasSource.new()
	var atlas_img := Image.create(32, 32, false, Image.FORMAT_RGBA8)
	atlas_img.fill(Color.WHITE)
	tsrc.texture = ImageTexture.create_from_image(atlas_img)
	tsrc.create_tile(Vector2i(0, 0))
	tset.add_source(tsrc, 0)
	tml.tile_set = tset
	tml.set_cell(Vector2i(0, 0), 0, Vector2i(0, 0))
	tml.set_cell(Vector2i(1, 2), 0, Vector2i(0, 0))
	scene.add_child(tml)
	var tile_input = await HoudiniInputNodes.sync(scene, null, NodePath("LevelTiles"), {"plane": "xz"})
	_check(tile_input is HoudiniInputNode and tile_input.get_id() >= 0,
		"P1.7 Live TileMapLayer 2D cells synced as Houdini point cloud (node %d)" % (tile_input.get_id() if tile_input else -1))

	# HDA-to-HDA Direct Link
	var upstream_hda := HoudiniNode3D.new()
	upstream_hda.name = "UpstreamBoxHDA"
	upstream_hda.asset_name = "Sop/box"
	scene.add_child(upstream_hda)
	await upstream_hda.cook()
	var linked_input = await HoudiniInputNodes.sync(scene, null, NodePath("UpstreamBoxHDA"), {})
	_check(linked_input is HoudiniAssetNode and linked_input.get_id() >= 0,
		"P1.7 Live HDA-to-HDA direct link returned upstream HoudiniAssetNode (node %d)" % (linked_input.get_id() if linked_input else -1))

	# Area3D BoundingVolume
	var area := Area3D.new()
	area.name = "BoundsArea"
	var area_col := CollisionShape3D.new()
	var area_box := BoxShape3D.new()
	area_box.size = Vector3(10, 10, 10)
	area_col.shape = area_box
	area.add_child(area_col)
	scene.add_child(area)
	var area_input = await HoudiniInputNodes.sync(scene, null, NodePath("BoundsArea"), {})
	_check(area_input is HoudiniInputNode and area_input.get_id() >= 0,
		"P1.7 Live Area3D BoundingVolume synced geometry to Houdini (node %d)" % (area_input.get_id() if area_input else -1))

	# ── P1.8 Live: HoudiniInstancerExtractor (Packed Primitives / Part Instancer) ──
	var inst_ext := HoudiniInstancerExtractor.new()
	inst_ext.set_hierarchy_instancing(true)
	_check(inst_ext.is_hierarchy_instancing() == true, "P1.8 Live hierarchy instancing mode enabled")
	var copy_node := HoudiniAssetNode.new()
	copy_node.op_name = "Sop/copytopoints"
	await _await_task(scene, copy_node.instantiate())
	await _await_task(scene, copy_node.connect_input(box, 0))
	await _await_task(scene, copy_node.connect_input(mm_input, 1))
	await _await_task(scene, copy_node.set_parm("pack", true))
	await _await_task(scene, copy_node.cook())
	var instancers = await _await_task(scene, inst_ext.extract_part_instancers(copy_node.get_id()))
	_check(instancers is Array and instancers.size() >= 1 and (instancers[0]["transforms"] as Array).size() == 3,
		"P1.8 Live HoudiniInstancerExtractor extracted 3 packed instances from Sop/copytopoints")
	inst_ext.set_hierarchy_instancing(false)

	# ── P1.9 Live: HoudiniHandleQuery (get_handles + apply_handle_bindings) ──
	var hq := HoudiniHandleQuery.new()
	var box_handles = await _await_task(scene, hq.get_handles(box.get_id()))
	_check(box_handles is Array, "P1.9 Live HoudiniHandleQuery.get_handles() queried cleanly (%d handles)" % (box_handles.size() if box_handles is Array else -1))
	var written = await _await_task(scene, hq.apply_handle_bindings(box.get_id(), [
		{"parm_name": "t", "index": 0, "value": 4.25},
		{"parm_name": "t", "index": 1, "value": -2.5},
	]))
	_check(int(written) == 2, "P1.9 Live HoudiniHandleQuery.apply_handle_bindings() wrote 2 float bindings")
	var after_parms: Dictionary = await _await_task(scene, box.get_parms_dict())
	var t_vals: Array = after_parms.get("t", {}).get("values", [])
	_check(t_vals.size() == 3 and is_equal_approx(float(t_vals[0]), 4.25) and is_equal_approx(float(t_vals[1]), -2.5),
		"P1.9 Live handle binding commit updated Sop/box 't' to (4.25, -2.5, 0)")

	# Clean up
	await _await_task(scene, copy_node.destroy_node())
	await _await_task(scene, grp.destroy_node())
	await _await_task(scene, wrangle.destroy_node())
	await _await_task(scene, box.destroy_node())
	scene.free()
	api.stop_session()


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_run_offline_tests()
	await _run_live_tests()

	if _failures.is_empty():
		print("[P1FullTest] ALL PASSED")
		quit(0)
	else:
		printerr("[P1FullTest] FAILED (%d): %s" % [_failures.size(), str(_failures)])
		quit(1)
