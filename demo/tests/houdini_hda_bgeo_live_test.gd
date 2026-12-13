## Live integration test against Houdini 22.0 verifying:
## 1. Direct HDA file loading (from disk & from memory)
## 2. HoudiniNode3D direct HDA cooking, lifecycle signals & hot reload
## 3. Direct .bgeo.sc export + loading via HoudiniNode3D.geo_file_path
## 4. Scheduler pause & pending task cancellation
## 5. Upstream -> downstream HoudiniNode3D cascading cooks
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


func _find_first_mesh_instance(node: Node) -> MeshInstance3D:
	if node is MeshInstance3D:
		return node
	for child in node.get_children():
		var found := _find_first_mesh_instance(child)
		if found != null:
			return found
	return null


func run() -> void:
	var api := HoudiniEngine.get_singleton()
	var pipe := "houdini_hda_bgeo_test_" + str(Time.get_ticks_usec())
	if not api.start_session(HoudiniEngine.SESSION_NAMED_PIPE, pipe):
		push_error("Could not start Houdini session for live HDA/BGEO test")
		quit(1)
		return

	var hda_path := ProjectSettings.globalize_path("res://hdas/hego_testpighead_tool.hda")
	check(FileAccess.file_exists(hda_path), "test HDA exists on disk: " + hda_path)

	# 1. Direct HDA library load from file & from memory
	var lib_file: Dictionary = api.load_hda_library(hda_path, false, true)
	check(lib_file.get("ok", false), "load_hda_library (file) succeeded: " + str(lib_file.get("error", "")))
	check((lib_file.get("assets", PackedStringArray()) as PackedStringArray).size() > 0, "load_hda_library returned asset names")

	var lib_mem: Dictionary = api.load_hda_library(hda_path, true, true)
	check(lib_mem.get("ok", false), "load_hda_library (memory) succeeded: " + str(lib_mem.get("error", "")))
	check((lib_mem.get("assets", PackedStringArray()) as PackedStringArray).size() > 0, "memory load returned asset names")

	# 2. Direct HDA cook + signals + hot reload on HoudiniNode3D
	var hda_node := HoudiniNode3D.new()
	hda_node.name = "LiveHDANode"
	root.add_child(hda_node)
	await process_frame

	var events: Array[String] = []
	hda_node.pre_cook.connect(func(): events.append("pre_cook"))
	hda_node.cooked.connect(func(ok: bool): events.append("cooked:" + str(ok)))
	hda_node.reloaded.connect(func(): events.append("reloaded"))

	hda_node.houdini_set_hda_file("res://hdas/hego_testpighead_tool.hda", true)
	await hda_node.cook()
	check(events == ["pre_cook", "cooked:true"], "direct HDA cook emitted pre_cook and cooked(true), got %s" % [events])
	check(not hda_node.asset_name.is_empty(), "direct HDA cook resolved asset_name: " + hda_node.asset_name)
	var mesh_inst := _find_first_mesh_instance(hda_node)
	check(mesh_inst != null and mesh_inst.mesh != null and mesh_inst.mesh.get_surface_count() > 0, "direct HDA cook produced mesh geometry")

	events.clear()
	await hda_node.reload_asset(true)
	check(events == ["reloaded", "pre_cook", "cooked:true"], "reload_asset emitted reloaded -> pre_cook -> cooked(true), got %s" % [events])
	var reloaded_mesh := _find_first_mesh_instance(hda_node)
	check(reloaded_mesh != null and reloaded_mesh.mesh != null and reloaded_mesh.mesh.get_surface_count() > 0, "reloaded HDA still produces valid mesh")

	# 3. Export a temporary .bgeo.sc and load it directly via HoudiniNode3D.geo_file_path
	var bgeo_path := ProjectSettings.globalize_path("user://houdini_live_test_box.bgeo.sc")
	var box := HoudiniAssetNode.new()
	box.op_name = "Sop/box"
	await HoudiniNodeUtil.await_task(hda_node, box.instantiate())
	await HoudiniNodeUtil.await_task(hda_node, box.cook())
	var saved = await HoudiniNodeUtil.await_task(hda_node, box.save_geo_to_file(bgeo_path))
	check(saved == true and FileAccess.file_exists(bgeo_path), "saved temporary .bgeo.sc file")

	var bgeo_node := HoudiniNode3D.new()
	bgeo_node.name = "LiveBGEONode"
	root.add_child(bgeo_node)
	await process_frame
	bgeo_node.houdini_set_geo_file(bgeo_path)
	await bgeo_node.cook()
	var bgeo_mesh := _find_first_mesh_instance(bgeo_node)
	check(bgeo_mesh != null and bgeo_mesh.mesh != null and bgeo_mesh.mesh.get_surface_count() > 0, "direct .bgeo.sc load produced valid mesh")

	# 4. Upstream -> downstream cascading cook
	var downstream_results: Array[bool] = []
	bgeo_node.cooked.connect(func(ok: bool):
		downstream_results.append(ok)
	)
	hda_node.downstream_nodes = [hda_node.get_path_to(bgeo_node)]
	await hda_node.cook()
	check(downstream_results == [true], "upstream cook automatically triggered downstream HoudiniNode3D cook, got %s" % [downstream_results])

	# 5. Scheduler pause & pending task cancellation
	api.set_cooking_paused(true)
	var t1 := box.cook()
	var t2 := box.cook()
	check(api.get_task_pending_count() == 2, "paused scheduler holds submitted tasks in queue")
	var cancelled_count := api.cancel_pending_tasks()
	check(cancelled_count == 2, "cancel_pending_tasks cancelled both queued tasks")
	check(t1.is_cancelled() and t2.is_cancelled(), "cancelled tasks report CANCELLED status")
	api.set_cooking_paused(false)

	# Cleanup
	await HoudiniNodeUtil.await_task(hda_node, box.destroy_node())
	check(box.get_id() == -1, "destroy_node resets node_id to -1")
	if FileAccess.file_exists(bgeo_path):
		DirAccess.remove_absolute(bgeo_path)

	hda_node.free()
	bgeo_node.free()
	api.stop_session()

	print("")
	print("failures: ", failures)
	quit(1 if failures > 0 else 0)
