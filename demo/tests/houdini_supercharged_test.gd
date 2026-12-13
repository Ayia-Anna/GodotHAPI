extends SceneTree

## Comprehensive Supercharged Features (#1 - #8) Test Suite (offline + live Houdini 22.0):
## - #1: HoudiniParmBridge (A/B Snapshots, Seed Randomizer) & HoudiniParmDriver (AnimationPlayer dynamic props)
## - #2: HoudiniCustomShaderResolver (user .gdshader / ShaderMaterial uniform introspection, semantic
##       texture alias binding, godot_shader_param_* / godot_shader_tex_* binding without asset mutation)
## - #3: HoudiniMeshOptimizer (incremental surface diff preservation, Auto LOD, Lightmap UV2, Occluder3D)
## - #4: HoudiniViewportSync.profile_network() (cook counts & upstream deps) & HoudiniInputNodes hash skip
## - #5: HoudiniVariantBaker (Cartesian matrix expansion, batch cook/bake & Godot MeshLibrary export)
## - #6: Godot-native inputs (GridMap, NavigationRegion3D, Polygon2D, Path2D)
## - #7: 3D Handle Gizmo (compute_handle_transform with rot/scale, Ghost Preview, Curve coords <-> Path3D)
## - #8: HoudiniDataTable typed .gd Resource codegen & Preset-Packed Shelf Tools (save/restore parm_stash)

var _failures: Array[String] = []


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_failures.append(msg)
		push_error("[SuperTest] FAIL: " + msg)
	else:
		print("[SuperTest] OK: " + msg)


func _await_task(host: Node, task: HoudiniTask) -> Variant:
	return await HoudiniNodeUtil.await_task(host, task)


func _run_offline_tests() -> void:
	var host := Node3D.new()
	host.name = "SuperOfflineHost"
	root.add_child(host)
	var ctx := HoudiniOutputContext.create(host, null, {})

	# ── #1 Offline: HoudiniParmDriver dynamic property exposure for AnimationPlayer ──
	var driver := HoudiniParmBridge.ensure_parm_driver(host)
	driver.promote_parm("height", TYPE_FLOAT, 2.5)
	driver.promote_parm("seed", TYPE_INT, 42)
	_check(is_equal_approx(float(driver.get(&"parm_height")), 2.5) and int(driver.get(&"parm_seed")) == 42,
		"#1 HoudiniParmDriver exposes promoted HDA parms as real Godot properties (parm_height, parm_seed)")
	driver.set(&"parm_height", 7.25)
	_check(is_equal_approx(float(driver.get(&"parm_height")), 7.25),
		"#1 HoudiniParmDriver updates dynamic property via Object.set() (AnimationPlayer compatible)")

	var found_seeds := HoudiniParmBridge.find_seed_parms({
		"scatter_seed": {"name": "scatter_seed", "label": "Scatter Seed", "type": HoudiniParmUIBuilder.HoudiniParmType.INT},
		"height": {"name": "height", "label": "Height", "type": HoudiniParmUIBuilder.HoudiniParmType.FLOAT},
	})
	_check(found_seeds.size() == 1 and str(found_seeds[0]["name"]) == "scatter_seed",
		"#1 HoudiniParmBridge.find_seed_parms() discovers seed parameters accurately")

	# ── #2 Offline: Custom User .gdshader Auto-Binding ──
	var custom_shader := Shader.new()
	custom_shader.code = """
shader_type spatial;
uniform sampler2D albedo_tex : source_color;
uniform sampler2D normal_map : hint_normal;
uniform float roughness : hint_range(0.0, 1.0) = 0.5;
uniform vec4 base_color : source_color = vec4(1.0);
uniform float moss_amount = 0.0;
void fragment() {
	ALBEDO = texture(albedo_tex, UV).rgb * base_color.rgb;
	ROUGHNESS = roughness;
}
"""
	var template_mat := ShaderMaterial.new()
	template_mat.shader = custom_shader
	var img_albedo := Image.create(4, 4, false, Image.FORMAT_RGBA8)
	img_albedo.fill(Color(0.8, 0.2, 0.1, 1.0))
	var img_normal := Image.create(4, 4, false, Image.FORMAT_RGBA8)
	img_normal.fill(Color(0.5, 0.5, 1.0, 1.0))

	var bound_mat := HoudiniCustomShaderResolver.bind_houdini_to_custom_shader(
		template_mat,
		{"rough": [0.22], "basecolor": [0.1, 0.9, 0.3, 1.0]},
		{"basecolor_texture": img_albedo, "baseNormal_texture": img_normal},
		true
	)
	_check(bound_mat != null and bound_mat != template_mat
		and bound_mat.get_shader_parameter(&"albedo_tex") is ImageTexture
		and bound_mat.get_shader_parameter(&"normal_map") is ImageTexture
		and is_equal_approx(float(bound_mat.get_shader_parameter(&"roughness")), 0.22),
		"#2 Custom user .gdshader auto-binds Houdini PBR textures & scalars to aliased uniforms")

	var surf_bound := HoudiniCustomShaderResolver.apply_surface_bindings(bound_mat, {
		"godot_shader_param_moss_amount": [0.75],
	}, true)
	_check(is_equal_approx(float(surf_bound.get_shader_parameter(&"moss_amount")), 0.75)
		and template_mat.get_shader_parameter(&"moss_amount") == null,
		"#2 godot_shader_param_* binds custom uniform without mutating original ShaderMaterial")

	# ── #3 Offline: Incremental Surface Hash + Auto LOD + UV2 + OccluderInstance3D ──
	var box_mesh := BoxMesh.new()
	var st := SurfaceTool.new()
	st.create_from(box_mesh, 0)
	var arr_mesh := st.commit()
	var mi := MeshInstance3D.new()
	mi.mesh = arr_mesh
	host.add_child(mi)
	HoudiniMeshOptimizer.apply_optimizations(mi, {
		"godot_auto_lod": [1],
		"godot_generate_uv2": [1],
		"godot_generate_occluder": [1],
		"godot_visibility_range_begin": [1.5],
		"godot_visibility_range_end": [80.0],
	}, ctx)
	var occ := mi.get_node_or_null(HoudiniMeshOptimizer.OCCLUDER_NODE_NAME) as OccluderInstance3D
	_check(occ != null and occ.occluder is ArrayOccluder3D, "#3 HoudiniMeshOptimizer builds ArrayOccluder3D + OccluderInstance3D")
	_check(mi.gi_mode == GeometryInstance3D.GI_MODE_STATIC and is_equal_approx(mi.visibility_range_end, 80.0),
		"#3 HoudiniMeshOptimizer applies UV2 GI_MODE_STATIC and visibility_range")

	var sig_a := HoudiniMeshOptimizer.compute_surfaces_signature({null: {"surface_array": arr_mesh.surface_get_arrays(0)}})
	var sig_b := HoudiniMeshOptimizer.compute_surfaces_signature({null: {"surface_array": arr_mesh.surface_get_arrays(0)}})
	_check(not sig_a.is_empty() and sig_a == sig_b, "#3 HoudiniMeshOptimizer produces deterministic surface SHA-256 signature")

	# ── #5 Offline: Variant Matrix Expansion & MeshLibrary Builder ──
	var combos := HoudiniVariantBaker.expand_matrix({
		"seed": {"start": 1, "end": 3, "step": 1},
		"height": [2.0, 4.0],
	})
	_check(combos.size() == 6 and int(combos[0]["seed"]) == 1 and is_equal_approx(float(combos[5]["height"]), 4.0),
		"#5 HoudiniVariantBaker.expand_matrix() expands 3x2 Cartesian product into 6 combos")
	var mlib := HoudiniVariantBaker.build_mesh_library([
		{"name": "Rock_A", "mesh": box_mesh, "shapes": [BoxShape3D.new(), Transform3D.IDENTITY]},
		{"name": "Rock_B", "mesh": SphereMesh.new(), "shapes": []},
	])
	_check(mlib != null and mlib.get_item_list().size() == 2 and mlib.get_item_name(0) == "Rock_A",
		"#5 HoudiniVariantBaker.build_mesh_library() packs meshes & collision shapes into GridMap MeshLibrary")

	# ── #6 Offline: Registered Godot-Native Adapters ──
	var adapters := HoudiniInputNodes.get_registered_adapters()
	_check(adapters.has("grid_map") and adapters.has("navigation_region_3d")
		and adapters.has("polygon_2d") and adapters.has("path_2d"),
		"#6 HoudiniInputNodes registers grid_map, navigation_region_3d, polygon_2d, path_2d adapters")

	# ── #7 Offline: Rotate/Scale Handle Transform & Curve Handle Coords <-> Path3D ──
	var h_xf := HoudiniHandleGizmoModule.compute_handle_transform({
		"tx": {"value": 2.0}, "ty": {"value": 3.0}, "tz": {"value": -1.0},
		"ry": {"value": 90.0},
		"sx": {"value": 2.0}, "sy": {"value": 2.0}, "sz": {"value": 2.0},
	})
	_check(h_xf.origin.is_equal_approx(Vector3(2.0, 3.0, -1.0)) and is_equal_approx(h_xf.basis.get_scale().x, 2.0),
		"#7 compute_handle_transform() composes translate + rotate + scale cleanly")
	var p3d := HoudiniHandleGizmoModule.houdini_coords_to_path3d("0,0,0 1,2,3 4,0,-2")
	var coords_rt := HoudiniHandleGizmoModule.path3d_to_houdini_coords(p3d)
	var p3d_rt := HoudiniHandleGizmoModule.houdini_coords_to_path3d(coords_rt)
	_check(p3d.curve.point_count == 3 and p3d_rt.curve.point_count == 3
		and p3d_rt.curve.get_point_position(1).is_equal_approx(Vector3(1, 2, 3))
		and p3d_rt.curve.get_point_position(2).is_equal_approx(Vector3(4, 0, -2)),
		"#7 Curve handle coords <-> Path3D bidirectional round-trip matches exactly")
	p3d_rt.free()
	p3d.free()

	# ── #8 Offline: Typed Resource .gd Codegen & Preset-Packed Shelf Tools ──
	var tbl := HoudiniDataTable.from_column_arrays("EnemyStats", {
		"id": PackedInt32Array([1, 2]),
		"hp": PackedFloat32Array([100.0, 250.5]),
		"title": PackedStringArray(["Goblin", "Orc"]),
		"spawn_pos": PackedVector3Array([Vector3(1, 0, 2), Vector3(5, 0, -3)]),
	})
	var gen_code := tbl.generate_typed_resource_script("EnemyStatRow")
	_check(gen_code.contains("class_name EnemyStatRow")
		and gen_code.contains("@export var id: int = 0")
		and gen_code.contains("@export var hp: float = 0.0")
		and gen_code.contains("@export var title: String = \"\"")
		and gen_code.contains("@export var spawn_pos: Vector3 = Vector3.ZERO")
		and gen_code.contains("static func from_table("),
		"#8 HoudiniDataTable.generate_typed_resource_script() emits valid typed Godot 4 Resource class")

	var preset_node := HoudiniNode3D.new()
	preset_node.name = "MyStyledRock"
	preset_node.asset_name = "Sop/box"
	preset_node.parm_stash = PackedByteArray([1, 2, 3, 4, 5])
	host.add_child(preset_node)
	var tmp_manifest := OS.get_cache_dir().path_join("houdini_super_shelf.json")
	var saved_tool := HoudiniShelfConfig.save_node_as_shelf_tool(preset_node, "StyledRockPreset", "Custom", tmp_manifest)
	var applied_node := HoudiniShelfToolsModule.apply_tool(saved_tool, host, [], false)
	_check(applied_node != null and applied_node.parm_stash == PackedByteArray([1, 2, 3, 4, 5]) and applied_node.asset_name == "Sop/box",
		"#8 Preset-packed Shelf Tool saves & restores HoudiniNode3D parm_stash cleanly")
	DirAccess.remove_absolute(tmp_manifest)

	host.free()


func _run_live_tests() -> void:
	var api := HoudiniEngine.get_singleton()
	var started := api.start_session(HoudiniEngine.SESSION_NAMED_PIPE, "hapi")
	_check(started, "Live Houdini 22.0 session started for Supercharged #1-#8 suite")
	if not started:
		return

	var scene := Node3D.new()
	scene.name = "SuperLiveScene"
	root.add_child(scene)

	# ── #1 + #3 Live: A/B Snapshots, HoudiniParmDriver flush, and Incremental Diff Preservation ──
	var hda := HoudiniNode3D.new()
	hda.name = "LiveBoxHDA"
	hda.asset_name = "Sop/box"
	hda.incremental_output_diff = true
	scene.add_child(hda)
	await hda.cook()

	var asset := hda.houdini_get_asset_node()
	var out_root := hda.get_node_or_null(HoudiniNodeUtil.OUTPUTS_ROOT_NAME)
	var first_mi := out_root.get_child(0) as MeshInstance3D if (out_root != null and out_root.get_child_count() > 0) else null
	var first_mi_id := first_mi.get_instance_id() if first_mi != null else 0

	# Recook with identical parms -> incremental diff must preserve exact MeshInstance3D instance!
	await hda.cook()
	var second_mi := hda.get_node(HoudiniNodeUtil.OUTPUTS_ROOT_NAME).get_child(0) as MeshInstance3D
	_check(first_mi_id != 0 and second_mi.get_instance_id() == first_mi_id,
		"#3 Live incremental_output_diff preserved unchanged MeshInstance3D across recook")

	# Capture Snapshot A (size=1), change size to 3 -> Capture Snapshot B -> Toggle back to A
	var snap_a_ok := await HoudiniParmBridge.capture_snapshot(hda, asset, "A")
	var driver := HoudiniParmBridge.ensure_parm_driver(hda)
	driver.promote_parm("sizex", TYPE_FLOAT, 1.0)
	driver.set(&"parm_sizex", 3.5)
	await driver.flush_now()
	var snap_b_ok := await HoudiniParmBridge.capture_snapshot(hda, asset, "B")
	var toggled_to := await HoudiniParmBridge.toggle_ab(hda, asset, true)
	var parms_after = await _await_task(scene, asset.get_parms_dict())
	var restored_sizex := float(parms_after["size"]["values"][0]) if (parms_after is Dictionary and parms_after.has("size")) else -1.0
	_check(snap_a_ok and snap_b_ok and toggled_to == "A" and is_equal_approx(restored_sizex, 1.0),
		"#1 Live A/B Snapshots + HoudiniParmDriver flush + toggle_ab restored sizex=1.0")

	# ── #4 Live: Network Cook Profiler & Incremental Input Hashing ──
	var vp_sync := HoudiniViewportSync.new()
	var prof = await _await_task(scene, vp_sync.profile_network("/obj", true))
	_check(prof is Array and not (prof as Array).is_empty() and (prof[0] as Dictionary).has("cook_count"),
		"#4 Live HoudiniViewportSync.profile_network() profiled %d Houdini node(s) with cook counts" % (prof.size() if prof is Array else 0))

	HoudiniInputNodes.clear_input_hash_cache()
	var test_mi := MeshInstance3D.new()
	test_mi.name = "HashMesh"
	test_mi.mesh = BoxMesh.new()
	scene.add_child(test_mi)
	var in1 = await HoudiniInputNodes.sync(scene, null, NodePath("HashMesh"), {})
	var in2 = await HoudiniInputNodes.sync(scene, in1, NodePath("HashMesh"), {})
	_check(in1 is HoudiniInputNode and in2 == in1 and in1.get_id() >= 0,
		"#4 Live incremental input hashing hit cache and reused existing HoudiniInputNode")

	# ── #5 Live: Batch Variant Baker -> .tscn + MeshLibrary ──
	var var_dir := "user://houdini_super_variants"
	var mlib_path := var_dir.path_join("box_variants.tres")
	var batch_res := await HoudiniVariantBaker.bake_variants(hda, {
		"sizex": [1.0, 2.0],
		"sizey": [1.0, 3.0],
	}, {
		"output_dir": var_dir,
		"bake_scenes": true,
		"mesh_library_path": mlib_path,
		"auto_lod": false,
		"restore_original_parms": true,
	})
	_check(bool(batch_res.get("ok", false)) and int(batch_res.get("variant_count", 0)) == 4
		and batch_res.get("mesh_library") is MeshLibrary
		and (batch_res["mesh_library"] as MeshLibrary).get_item_list().size() == 4,
		"#5 Live HoudiniVariantBaker batch-cooked 4 variants and packed GridMap MeshLibrary")
	# Cleanup variant temp files
	for v in batch_res.get("variants", []):
		var sp := ProjectSettings.globalize_path(str(v.get("scene_path", "")))
		if FileAccess.file_exists(sp):
			DirAccess.remove_absolute(sp)
	if FileAccess.file_exists(ProjectSettings.globalize_path(mlib_path)):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(mlib_path))

	# ── #6 Live: GridMap, NavigationRegion3D, Polygon2D, Path2D Input Adapters ──
	var gm := GridMap.new()
	gm.name = "VoxelGrid"
	gm.mesh_library = batch_res.get("mesh_library") as MeshLibrary
	gm.set_cell_item(Vector3i(0, 0, 0), 0, 0)
	gm.set_cell_item(Vector3i(1, 0, 2), 1, 10)
	scene.add_child(gm)
	var gm_in = await HoudiniInputNodes.sync(scene, null, NodePath("VoxelGrid"), {})
	_check(gm_in is HoudiniInputNode and gm_in.get_id() >= 0,
		"#6 Live GridMap voxel cells synced as Houdini point cloud (node %d)" % (gm_in.get_id() if gm_in else -1))

	var nav_reg := NavigationRegion3D.new()
	nav_reg.name = "WalkableNav"
	var nav_mesh := NavigationMesh.new()
	nav_mesh.set_vertices(PackedVector3Array([Vector3(0, 0, 0), Vector3(4, 0, 0), Vector3(4, 0, 4), Vector3(0, 0, 4)]))
	nav_mesh.add_polygon(PackedInt32Array([0, 1, 2, 3]))
	nav_reg.navigation_mesh = nav_mesh
	scene.add_child(nav_reg)
	var nav_in = await HoudiniInputNodes.sync(scene, null, NodePath("WalkableNav"), {})
	_check(nav_in is HoudiniInputNode and nav_in.get_id() >= 0,
		"#6 Live NavigationRegion3D NavigationMesh synced as Houdini mesh (node %d)" % (nav_in.get_id() if nav_in else -1))

	var poly2d := Polygon2D.new()
	poly2d.name = "Footprint2D"
	poly2d.polygon = PackedVector2Array([Vector2(0, 0), Vector2(100, 0), Vector2(100, 100), Vector2(0, 100)])
	scene.add_child(poly2d)
	var poly_in = await HoudiniInputNodes.sync(scene, null, NodePath("Footprint2D"), {"plane": "xz"})
	_check(poly_in is HoudiniCurveInputNode and poly_in.get_id() >= 0,
		"#6 Live Polygon2D closed footprint synced as Houdini Bezier curve (node %d)" % (poly_in.get_id() if poly_in else -1))

	var path2d := Path2D.new()
	path2d.name = "Road2D"
	var c2 := Curve2D.new()
	c2.add_point(Vector2(0, 0), Vector2.ZERO, Vector2(50, 0))
	c2.add_point(Vector2(200, 100), Vector2(-50, 0), Vector2.ZERO)
	path2d.curve = c2
	scene.add_child(path2d)
	var p2_in = await HoudiniInputNodes.sync(scene, null, NodePath("Road2D"), {"plane": "xz"})
	_check(p2_in is HoudiniCurveInputNode and p2_in.get_id() >= 0,
		"#6 Live Path2D Bezier spline synced as Houdini Bezier curve (node %d)" % (p2_in.get_id() if p2_in else -1))

	scene.free()
	api.stop_session()


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_run_offline_tests()
	await _run_live_tests()
	if _failures.is_empty():
		print("[SuperTest] ALL PASSED")
		quit(0)
	else:
		print("[SuperTest] FAILED (%d): %s" % [_failures.size(), str(_failures)])
		quit(1)
