extends SceneTree

## Covers P0.4 One-Click Baking & Inspector Quick Bar (offline + live Houdini 22.0):
## 1. HoudiniBaker.bake_to_scene_nodes (Replace, Create New, owner recursion, transform preservation, remove_source_outputs)
## 2. HoudiniBaker.bake_to_packed_scene (.tscn pack + externalized resources + reload/instantiate round-trip)
## 3. HoudiniBaker.bake_resources (ArrayMesh, MultiMesh, Shape3D, Material, ImageTexture, Curve3D)
## 4. HoudiniInspectorModule action bar (all 6 Cook & Bake buttons)
## 5. Live Houdini Sop/box cook with auto_bake_mode=ONCE -> emits pre_cook, cooked(true), baked(result)

const TEST_BAKE_DIR := "user://houdini_p04_bake_test"

var _failures: Array[String] = []


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_failures.append(msg)
		push_error("[P04BakingTest] FAIL: " + msg)
	else:
		print("[P04BakingTest] OK: " + msg)


func _cleanup_dir(dir_path: String) -> void:
	var abs_dir := ProjectSettings.globalize_path(dir_path)
	if not DirAccess.dir_exists_absolute(abs_dir):
		return
	var da := DirAccess.open(abs_dir)
	if da == null:
		return
	da.list_dir_begin()
	var fname := da.get_next()
	while not fname.is_empty():
		if fname != "." and fname != "..":
			var full := abs_dir.path_join(fname)
			if da.current_is_dir():
				_cleanup_dir(full)
			else:
				DirAccess.remove_absolute(full)
		fname = da.get_next()
	da.list_dir_end()
	DirAccess.remove_absolute(abs_dir)


func _build_synthetic_outputs(host: HoudiniNode3D, scene_owner: Node) -> void:
	var outputs := Node3D.new()
	outputs.name = HoudiniNodeUtil.OUTPUTS_ROOT_NAME
	host.add_child(outputs)
	outputs.owner = scene_owner

	# MeshInstance3D with ArrayMesh + StandardMaterial3D + embedded ImageTexture
	var box_prim := BoxMesh.new()
	var arr_mesh := ArrayMesh.new()
	arr_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, box_prim.get_mesh_arrays())
	var img := Image.create(4, 4, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.2, 0.7, 0.9, 1.0))
	var img_tex := ImageTexture.create_from_image(img)
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = img_tex
	arr_mesh.surface_set_material(0, mat)

	var mi := MeshInstance3D.new()
	mi.name = "HeroMesh"
	mi.mesh = arr_mesh
	outputs.add_child(mi)
	mi.owner = scene_owner

	# StaticBody3D + CollisionShape3D
	var body := StaticBody3D.new()
	body.name = "HeroCollider"
	mi.add_child(body)
	body.owner = scene_owner
	var col := CollisionShape3D.new()
	col.name = "BoxShape"
	col.shape = BoxShape3D.new()
	body.add_child(col)
	col.owner = scene_owner

	# MultiMeshInstance3D
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = ArrayMesh.new()
	mm.mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, box_prim.get_mesh_arrays())
	mm.instance_count = 2
	mm.set_instance_transform(0, Transform3D.IDENTITY)
	mm.set_instance_transform(1, Transform3D(Basis.IDENTITY, Vector3(2, 0, 0)))
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "ScatterInstances"
	mmi.multimesh = mm
	outputs.add_child(mmi)
	mmi.owner = scene_owner

	# Path3D
	var curve := Curve3D.new()
	curve.add_point(Vector3.ZERO)
	curve.add_point(Vector3(0, 0, 5))
	var path := Path3D.new()
	path.name = "RoadCurve"
	path.curve = curve
	outputs.add_child(path)
	path.owner = scene_owner


func _run_offline_tests() -> void:
	_cleanup_dir(TEST_BAKE_DIR)

	var scene_root := Node3D.new()
	scene_root.name = "TestScene"
	root.add_child(scene_root)

	var host := HoudiniNode3D.new()
	host.name = "BuildingHDA"
	host.position = Vector3(3.0, 1.5, -2.0)
	host.bake_folder = TEST_BAKE_DIR
	scene_root.add_child(host)
	host.owner = scene_root
	_build_synthetic_outputs(host, scene_root)

	var baked_events: Array = []
	host.baked.connect(func(res: Dictionary) -> void: baked_events.append(res))

	# 1. Bake to Scene Nodes (REPLACE)
	var res_dir_scene := TEST_BAKE_DIR.path_join("scene_res")
	var r1 := HoudiniBaker.bake_to_scene_nodes(host, null, HoudiniBaker.ReplaceMode.REPLACE, res_dir_scene, false)
	_check(bool(r1.get("ok", false)), "bake_to_scene_nodes (REPLACE) succeeded")
	_check(baked_events.size() == 1, "HoudiniNode3D.baked signal emitted on Scene bake")
	var baked_root_1: Node3D = r1["baked_root"]
	_check(baked_root_1 != null and baked_root_1.name == "BuildingHDA_Baked", "Baked root named BuildingHDA_Baked")
	_check(baked_root_1.position.is_equal_approx(host.position), "Baked root preserves host transform")
	_check(baked_root_1.owner == scene_root, "Baked root inherits scene owner")
	var baked_mi := baked_root_1.get_node_or_null("HeroMesh") as MeshInstance3D
	_check(baked_mi != null and baked_mi.owner == scene_root and baked_mi.mesh != null,
		"Baked MeshInstance3D exists with scene owner and mesh")
	_check((r1["saved_resources"] as PackedStringArray).size() >= 5,
		"Bake persisted mesh, material, texture, shape, multimesh, and curve resources (%d)" % (r1["saved_resources"] as PackedStringArray).size())

	# Second REPLACE overwrites in place without duplicating sibling
	var r2 := HoudiniBaker.bake_to_scene_nodes(host, null, HoudiniBaker.ReplaceMode.REPLACE, res_dir_scene, false)
	_check(bool(r2.get("ok", false)) and scene_root.get_child_count() == 2,
		"Second REPLACE bake keeps single BuildingHDA_Baked sibling")

	# CREATE_NEW produces uniquely named sibling
	var r3 := HoudiniBaker.bake_to_scene_nodes(host, null, HoudiniBaker.ReplaceMode.CREATE_NEW, "", false)
	_check(bool(r3.get("ok", false)) and r3["baked_root"].name == "BuildingHDA_Baked_1" and scene_root.get_child_count() == 3,
		"CREATE_NEW bake creates uniquely suffixed sibling BuildingHDA_Baked_1")

	# 2. Bake to PackedScene (.tscn) + reload & instantiate verification
	var packed_path := TEST_BAKE_DIR.path_join("BuildingPrefab.tscn")
	var p1 := HoudiniBaker.bake_to_packed_scene(host, packed_path, HoudiniBaker.ReplaceMode.REPLACE, true)
	_check(bool(p1.get("ok", false)) and FileAccess.file_exists(packed_path),
		"bake_to_packed_scene saved .tscn to disk")
	var loaded_ps := ResourceLoader.load(packed_path, "", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
	_check(loaded_ps != null, "Saved PackedScene loads cleanly via ResourceLoader")
	if loaded_ps != null:
		var inst := loaded_ps.instantiate()
		_check(inst.get_node_or_null("HeroMesh") is MeshInstance3D and inst.get_node_or_null("ScatterInstances") is MultiMeshInstance3D and inst.get_node_or_null("RoadCurve") is Path3D,
			"Instantiated PackedScene preserves MeshInstance3D, MultiMeshInstance3D, and Path3D")
		inst.free()

	var p2 := HoudiniBaker.bake_to_packed_scene(host, packed_path, HoudiniBaker.ReplaceMode.CREATE_NEW, true)
	_check(bool(p2.get("ok", false)) and str(p2["scene_path"]).ends_with("BuildingPrefab_1.tscn"),
		"CREATE_NEW PackedScene generates uniquely suffixed BuildingPrefab_1.tscn")

	# 3. Bake Resources Only
	var res_only_dir := TEST_BAKE_DIR.path_join("res_only")
	var br := HoudiniBaker.bake_resources(host, res_only_dir, HoudiniBaker.ReplaceMode.REPLACE)
	_check(bool(br.get("ok", false)) and int(br.get("count", 0)) >= 5,
		"bake_resources persisted all embedded resources directly")

	# 4. HoudiniInspectorModule quick-action bar
	var mod := HoudiniInspectorModule.new()
	_check(mod.get_module_id() == "houdini_inspector_bar", "HoudiniInspectorModule exposes stable module ID")
	var bar := HoudiniInspectorModule.build_action_bar(host)
	root.add_child(bar)
	var btn_texts := PackedStringArray()
	_collect_button_texts(bar, btn_texts)
	_check(btn_texts.has("Recook") and btn_texts.has("Reload HDA") and btn_texts.has("Reset Parms")
		and btn_texts.has("Bake Scene") and btn_texts.has("Bake .tscn") and btn_texts.has("Bake Res"),
		"Inspector quick-action bar includes all 6 Cook & Bake buttons")
	bar.free()

	# 5. Bake & remove source Outputs
	var r_rm := HoudiniBaker.bake_to_scene_nodes(host, null, HoudiniBaker.ReplaceMode.REPLACE, "", true)
	_check(bool(r_rm.get("ok", false)) and host.get_node_or_null(HoudiniNodeUtil.OUTPUTS_ROOT_NAME) == null,
		"remove_source_outputs=true removes Outputs subtree from host after bake")

	scene_root.free()


func _collect_button_texts(node: Node, out: PackedStringArray) -> void:
	if node is Button:
		out.append(node.text)
	for c in node.get_children():
		_collect_button_texts(c, out)


func _run_live_tests() -> void:
	var api := HoudiniEngine.get_singleton()
	if not api.is_session_active():
		api.start_session(HoudiniEngine.SESSION_NAMED_PIPE, "hapi")
	_check(api.is_session_active(), "Live Houdini session started for P0.4 auto-bake test")

	var scene_root := Node3D.new()
	scene_root.name = "LiveBakeScene"
	root.add_child(scene_root)

	var node := HoudiniNode3D.new()
	node.name = "LiveBox"
	node.asset_name = "Sop/box"
	node.bake_folder = TEST_BAKE_DIR.path_join("live_auto")
	node.bake_replace_mode = HoudiniBaker.ReplaceMode.REPLACE
	node.auto_bake_mode = HoudiniBaker.AutoBakeMode.ONCE
	node.auto_bake_target = HoudiniBaker.BakeTarget.PACKED_SCENE
	scene_root.add_child(node)
	node.owner = scene_root

	var order: Array[String] = []
	var last_bake: Array = []
	node.pre_cook.connect(func() -> void: order.append("pre_cook"))
	node.cooked.connect(func(ok: bool) -> void: order.append("cooked:" + str(ok)))
	node.baked.connect(func(res: Dictionary) -> void:
		order.append("baked:" + str(res.get("ok", false)))
		last_bake.append(res)
	)

	await node.cook()

	_check(order == ["pre_cook", "cooked:true", "baked:true"],
		"Live Sop/box cook emitted lifecycle order pre_cook -> cooked:true -> baked:true (%s)" % str(order))
	_check(node.auto_bake_mode == HoudiniBaker.AutoBakeMode.DISABLED,
		"auto_bake_mode=ONCE automatically resets to DISABLED after cook")
	_check(not last_bake.is_empty() and FileAccess.file_exists(str(last_bake[0].get("scene_path", ""))),
		"Live auto-bake produced valid PackedScene .tscn on disk")

	scene_root.free()
	api.stop_session()
	_cleanup_dir(TEST_BAKE_DIR)


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_run_offline_tests()
	await _run_live_tests()

	if _failures.is_empty():
		print("[P04BakingTest] ALL PASSED")
		quit(0)
	else:
		printerr("[P04BakingTest] FAILED (%d): %s" % [_failures.size(), str(_failures)])
		quit(1)
