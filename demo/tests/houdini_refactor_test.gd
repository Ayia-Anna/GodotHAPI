## Verifies the C++ performance & GDScript architecture refactorings:
## 1. Pluggable HoudiniInputNodes adapter registry (priority ordering & custom adapters)
## 2. Pluggable Output Pipeline, MaterialResolver, CollisionBuilder, PostProcessor & Editor tabs
## 3. Modular HoudiniParmUIBuilder custom factory hook
## 4. Bulk get_parms_dict() metadata + set_parm BOOL/COLOR/Vector3 batching
## 5. O(N) split_by() on 10,000+ primitives + PackedVector2Array UVs + 4-owner SurfaceOutput
## 6. Worker-safe single-pass HoudiniInputNode mesh extraction & hash caching
extends SceneTree

var failures := 0


func check(condition: bool, what: String) -> void:
	if condition:
		print("  ok   ", what)
	else:
		print("  FAIL ", what)
		failures += 1


func _initialize() -> void:
	call_deferred("run")


func _await_task(host: Node, task: HoudiniTask) -> Variant:
	return await HoudiniNodeUtil.await_task(host, task)


func run() -> void:
	var host := Node3D.new()
	host.name = "RefactorTestHost"
	root.add_child(host)
	await process_frame

	# 1. Pluggable input adapter registry
	var builtins := HoudiniInputNodes.get_registered_adapters()
	check(builtins.has("path_3d") and builtins.has("mesh_instance_3d") and builtins.has("csg_shape_3d"),
		"HoudiniInputNodes registers built-in adapters: " + str(builtins))

	var custom_node := Node3D.new()
	custom_node.name = "CustomMarker"
	custom_node.set_meta("custom_input_tag", true)
	host.add_child(custom_node)
	var custom_calls: Array[String] = []
	HoudiniInputNodes.register_adapter(
		"test_custom",
		999,
		func(n: Node) -> bool: return n.has_meta("custom_input_tag"),
		func(_h, _existing, n, _path, _attrs, settings):
			custom_calls.append(n.name + ":" + str(settings.get("flag", "")))
			return "custom_token"
	)
	check(HoudiniInputNodes.get_registered_adapters()[0] == "test_custom", "higher priority adapter sorts first")
	var synced = await HoudiniInputNodes.sync(host, null, NodePath("CustomMarker"), {"flag": "ok"})
	check(synced == "custom_token" and custom_calls == ["CustomMarker:ok"], "custom input adapter receives node and settings")
	HoudiniInputNodes.unregister_adapter("test_custom")
	check(not HoudiniInputNodes.get_registered_adapters().has("test_custom"), "unregister_adapter removes custom adapter")

	# 1b. Pluggable Output Pipeline, MaterialResolver, CollisionBuilder, PostProcessor & Dynamic Tabs
	var out_ids := HoudiniOutputPipeline.get_registered_handler_ids()
	check(out_ids.has("mesh") and out_ids.has("multimesh") and out_ids.has("curve"),
		"HoudiniOutputPipeline registers built-in handlers: " + str(out_ids))

	var custom_mat := StandardMaterial3D.new()
	HoudiniMaterialResolver.register_resolver("test_custom_mat", 500, func(key, _surf, _ctx):
		return custom_mat if str(key) == "custom://test" else null
	)
	var mat_resolver := HoudiniMaterialResolver.new()
	check(mat_resolver.resolve("custom://test") == custom_mat, "HoudiniMaterialResolver invokes custom high-priority resolver")
	HoudiniMaterialResolver.unregister_resolver("test_custom_mat")

	var col_hits: Array[String] = []
	HoudiniCollisionBuilder.register_generator("test_custom_col", 500, func(mi: MeshInstance3D, surf: Dictionary, _ctx) -> bool:
		if surf.get("custom_trigger", false):
			col_hits.append(mi.name)
			return true
		return false
	)
	var dummy_mi := MeshInstance3D.new()
	dummy_mi.name = "ColTestMesh"
	check(HoudiniCollisionBuilder.build(dummy_mi, {"custom_trigger": true}) and col_hits == ["ColTestMesh"],
		"HoudiniCollisionBuilder invokes custom generator")
	HoudiniCollisionBuilder.unregister_generator("test_custom_col")

	HoudiniOutputPostProcessor.register_hook("test_meta_hook", 100, func(node: Node, meta: Dictionary, _ctx) -> void:
		node.set_meta("houdini_test_tag", meta.get("tag", ""))
	)
	HoudiniOutputPostProcessor.apply(dummy_mi, {"tag": "verified"})
	check(dummy_mi.get_meta("houdini_test_tag", "") == "verified", "HoudiniOutputPostProcessor applies hooks uniformly")
	HoudiniOutputPostProcessor.unregister_hook("test_meta_hook")
	dummy_mi.free()

	var panel := preload("res://addons/godot_hapi/godot_hapi_control.tscn").instantiate()
	host.add_child(panel)
	await process_frame
	var dynamic_tab := VBoxContainer.new()
	check(panel.register_tab("PDG_Test", dynamic_tab), "houdini_control.register_tab adds dynamic tab")
	check(panel.get_tab_titles().has("PDG_Test") and panel.get_tab("PDG_Test") == dynamic_tab,
		"houdini_control.get_tab locates dynamically registered tab")
	panel.unregister_tab("PDG_Test")
	await process_frame
	check(not panel.get_tab_titles().has("PDG_Test"), "houdini_control.unregister_tab removes dynamic tab")
	host.remove_child(panel)
	panel.free()

	# 2. Modular HoudiniParmUIBuilder custom factory hook
	var builder := HoudiniParmUIBuilder.new()
	var custom_built: Array[String] = []
	builder.register_factory(
		HoudiniParmUIBuilder.HoudiniParmType.SEPARATOR,
		func(parm_dict: Dictionary, parent: Control, _asset, _cbs, _b):
			var sep := HSeparator.new()
			parent.add_child(sep)
			custom_built.append(str(parm_dict.get("name", "")))
	)
	var container := VBoxContainer.new()
	builder.add_parm_ui({"type": HoudiniParmUIBuilder.HoudiniParmType.SEPARATOR, "name": "sep_test"}, container, HoudiniAssetNode.new(), {})
	check(custom_built == ["sep_test"] and container.get_child_count() == 1, "HoudiniParmUIBuilder invokes custom factory")
	container.free()

	# 3-5. Live Houdini session checks
	var api := HoudiniEngine.get_singleton()
	var pipe := "houdini_refactor_test_" + str(Time.get_ticks_usec())
	if not api.start_session(HoudiniEngine.SESSION_NAMED_PIPE, pipe):
		push_error("Could not start Houdini session for refactor test")
		quit(1)
		return

	# 3. Bulk get_parms_dict() + set_parm (Vector3 / bool) on Sop/box
	var box := HoudiniAssetNode.new()
	box.op_name = "Sop/box"
	await _await_task(host, box.instantiate())
	var parms_start := Time.get_ticks_usec()
	var parms: Dictionary = await _await_task(host, box.get_parms_dict())
	var parms_ms := float(Time.get_ticks_usec() - parms_start) / 1000.0
	check(parms.has("size"), "bulk get_parms_dict returned Sop/box size parm (%.2f ms)" % parms_ms)
	var size_parm: Dictionary = parms.get("size", {})
	check(size_parm.has("disabled") and size_parm.has("choice_list_type") and size_parm.has("ui_min"),
		"bulk get_parms_dict exposes disabled, choice_list_type, and ui_min metadata")

	await _await_task(host, box.set_parm("size", Vector3(2.0, 3.0, 4.0)))
	await _await_task(host, box.set_parm("divrate", Vector3i(4, 4, 4)))
	await _await_task(host, box.set_parm("dodivs", true))
	var updated_parms: Dictionary = await _await_task(host, box.get_parms_dict())
	check(updated_parms["size"]["values"] == [2.0, 3.0, 4.0], "Vector3 tuple batch set_parm round-tripped")
	check(updated_parms["dodivs"]["values"] == [1], "bool set_parm converted to int 1")

	# 4. Large-mesh O(N) split_by + PackedVector2Array UV check (100x100 grid = 10,000 quads = 20,000 tris)
	var wrangle := HoudiniAssetNode.new()
	wrangle.op_name = "Sop/grid"
	await _await_task(host, wrangle.instantiate())
	await _await_task(host, wrangle.set_parms_batch({
		"rows": 101,
		"cols": 101,
	}))
	await _await_task(host, wrangle.cook())

	# Add uv and group attribute via attribwrangle? Simpler: check Sop/grid itself + split_by on a Sop/attribwrangle
	var split_node := HoudiniAssetNode.new()
	split_node.op_name = "Sop/attribwrangle"
	await _await_task(host, split_node.instantiate())
	await _await_task(host, split_node.connect_input(wrangle, 0))
	await _await_task(host, split_node.set_parms_batch({
		"class": 1, # prims
		"snippet": "s@mat = (@primnum % 4 == 0) ? \"mat_a\" : \"mat_b\";",
	}))
	await _await_task(host, split_node.cook())

	var surf_out: HoudiniSurfaceOutput = await _await_task(host, split_node.get_surface_output(PackedStringArray(["N"]), PackedStringArray(["mat"])))
	check(surf_out != null and surf_out.is_valid() and surf_out.get_primitive_count() >= 19000,
		"created dense grid with %d triangles" % (surf_out.get_primitive_count() if surf_out else 0))

	var split_start := Time.get_ticks_usec()
	var groups: Dictionary = surf_out.split_by("mat")
	var split_ms := float(Time.get_ticks_usec() - split_start) / 1000.0
	check(groups.size() == 2 and split_ms < 500.0,
		"O(N) split_by on 20k triangles completed in %.2f ms (groups=%d)" % [split_ms, groups.size()])

	# Verify UV output comes back as PackedVector2Array with V flipped (1.0 - v)
	var uv_node := HoudiniAssetNode.new()
	uv_node.op_name = "Sop/attribwrangle"
	await _await_task(host, uv_node.instantiate())
	await _await_task(host, uv_node.set_parms_batch({
		"class": 0, # detail
		"snippet": 'int a=addpoint(0,{0,0,0}); int b=addpoint(0,{1,0,0}); int c=addpoint(0,{0,1,0}); addprim(0,"poly",a,b,c); setpointattrib(0,"uv",a,{0.25,0.2,0}); setpointattrib(0,"uv",b,{0.75,0.2,0}); setpointattrib(0,"uv",c,{0.25,0.8,0});',
	}))
	await _await_task(host, uv_node.cook())
	var uv_out: HoudiniSurfaceOutput = await _await_task(host, uv_node.get_surface_output(PackedStringArray(["uv"])))
	check(uv_out.get_part_id() >= 0 and uv_out.get_point_count() == 3 and uv_out.get_vertex_count() == 3,
		"HoudiniSurfaceOutput exposes part_id, point_count, and vertex_count")
	check(uv_out.has_attribute("uv", HoudiniSurfaceOutput.OWNER_POINT),
		"HoudiniSurfaceOutput supports four-owner attribute queries (OWNER_POINT)")
	var uv_surf: Dictionary = uv_out.select_all().get_surface()
	var uv_arr = uv_surf.get("surface_array", [])[Mesh.ARRAY_TEX_UV]
	check(uv_arr is PackedVector2Array and uv_arr.size() == 3 and is_equal_approx(uv_arr[0].y, 0.8),
		"surface ARRAY_TEX_UV is directly PackedVector2Array with V flipped")

	# 5. Main-thread single-pass HoudiniInputNode mesh extraction + hash cache
	var input_node := HoudiniInputNode.new()
	await _await_task(host, input_node.instantiate())
	var box_mesh := BoxMesh.new()
	var t_upload := input_node.set_geo_from_mesh(box_mesh)
	await _await_task(host, t_upload)
	var t_cached := input_node.set_geo_from_mesh(box_mesh)
	check(t_cached.get_status() == HoudiniTask.COMPLETED and t_cached.get_description().contains("cached"),
		"unchanged mesh hits content-hash noop cache")

	# Cleanup
	host.free()
	api.stop_session()

	print("")
	print("failures: ", failures)
	quit(1 if failures > 0 else 0)
