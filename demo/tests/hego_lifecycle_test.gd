## Covers direct HDA/BGEO loading properties and Cookable lifecycle controls
## without requiring a running Houdini Engine session.
extends SceneTree

var failures := 0


func check(condition: bool, what: String) -> void:
	if condition:
		print("  ok   ", what)
	else:
		print("  FAIL ", what)
		failures += 1


func _initialize() -> void:
	var api := HEGoAPI.get_singleton()
	check(api != null, "HEGoAPI singleton exists")
	check(api.has_method("load_hda_library"), "HEGoAPI.load_hda_library is bound")
	check(api.has_method("set_cooking_paused"), "HEGoAPI.set_cooking_paused is bound")
	check(api.has_method("is_cooking_paused"), "HEGoAPI.is_cooking_paused is bound")
	check(api.has_method("cancel_pending_tasks"), "HEGoAPI.cancel_pending_tasks is bound")
	check(api.has_method("cancel_task"), "HEGoAPI.cancel_task is bound")
	check(api.has_method("cancel_tasks_for_node"), "HEGoAPI.cancel_tasks_for_node is bound")
	check(api.has_method("interrupt_cook"), "HEGoAPI.interrupt_cook is bound")

	# --- Pause toggle works without an active session ------------------------
	check(not api.is_cooking_paused(), "cooking starts unpaused")
	api.set_cooking_paused(true)
	check(api.is_cooking_paused(), "set_cooking_paused(true) pauses scheduler")
	api.set_cooking_paused(false)
	check(not api.is_cooking_paused(), "set_cooking_paused(false) resumes scheduler")
	check(api.cancel_pending_tasks() == 0, "cancel_pending_tasks returns 0 when queue is empty")

	# --- HEGoTask.CANCELLED constant & method --------------------------------
	check(HEGoTask.CANCELLED == 4, "HEGoTask.CANCELLED enum is bound")
	var dummy_task := HEGoTask.new()
	check(not dummy_task.is_cancelled(), "fresh HEGoTask is not cancelled")

	# --- HEGoAssetNode file / geo / reload / destroy bindings ----------------
	var asset := HEGoAssetNode.new()
	check(asset.has_method("load_and_instantiate_hda"), "HEGoAssetNode.load_and_instantiate_hda is bound")
	check(asset.has_method("load_geo_file"), "HEGoAssetNode.load_geo_file is bound")
	check(asset.has_method("save_geo_to_file"), "HEGoAssetNode.save_geo_to_file is bound")
	check(asset.has_method("reload_hda"), "HEGoAssetNode.reload_hda is bound")
	check(asset.has_method("destroy_node"), "HEGoAssetNode.destroy_node is bound")
	asset.hda_file_path = "res://hdas/hego_testpighead_tool.hda"
	asset.sub_asset_index = 2
	asset.load_from_memory = true
	check(asset.hda_file_path == "res://hdas/hego_testpighead_tool.hda", "hda_file_path round trips")
	check(asset.sub_asset_index == 2, "sub_asset_index round trips")
	check(asset.load_from_memory, "load_from_memory round trips")
	asset.geo_file_path = "user://sample.bgeo.sc"
	check(asset.geo_file_path == "user://sample.bgeo.sc", "geo_file_path round trips")

	# --- HDAResource fields & path resolution --------------------------------
	var res := HDAResource.new()
	res.source_file = "res://hdas/hego_testpighead_tool.hda"
	res.sub_asset_index = 1
	res.load_from_memory = true
	check(res.get_resolved_source_path().ends_with("hego_testpighead_tool.hda"), "HDAResource resolves res:// path")
	check(not res.get_resolved_source_path().begins_with("res://"), "resolved path is an OS filesystem path")

	# --- HEGoAssetAgent file & geo helpers -----------------------------------
	var host := Node3D.new()
	root.add_child(host)
	await process_frame
	var agent := HEGoAssetAgent.new(host)

	var f1 := agent.asset_from_file("res://hdas/a.hda", 0, true)
	var f2 := agent.asset_from_file("res://hdas/a.hda", 0, true)
	check(f1 == f2, "asset_from_file reuses existing node for same path")
	check(f1.load_from_memory, "asset_from_file preserves load_from_memory")
	var g1 := agent.asset_from_geo_file("user://mesh.bgeo.sc")
	check(g1.op_name == "Sop/file", "asset_from_geo_file targets Sop/file")
	check(agent.assets.has("mesh"), "asset_from_geo_file strips .bgeo.sc for label")

	# --- HEGoNode3D lifecycle signals, pause gating & hda_resource sync ------
	var node := HEGoNode3D.new()
	root.add_child(node)
	await process_frame

	node.hda_resource = res
	check(node.hda_file_path == res.source_file, "assigning hda_resource syncs hda_file_path")
	check(node.sub_asset_index == 1 and node.load_from_memory, "assigning hda_resource syncs sub_asset_index and load_from_memory")

	var pre_count := 0
	node.pre_cook.connect(func(): pre_count += 1)
	api.set_cooking_paused(true)
	await node.cook()
	check(pre_count == 0, "cook() is skipped cleanly while cooking is paused")
	api.set_cooking_paused(false)

	node.hego_set_geo_file("user://sample.bgeo.sc")
	check(node.geo_file_path == "user://sample.bgeo.sc" and node.hda_file_path == "", "hego_set_geo_file switches node to geo file mode")
	node.hego_set_hda_file("res://hdas/hego_testpighead_tool.hda", true)
	check(node.hda_file_path == "res://hdas/hego_testpighead_tool.hda" and node.geo_file_path == "", "hego_set_hda_file switches node to HDA file mode")

	node.cook_on_transform_change = true
	check(node.is_transform_notification_enabled(), "cook_on_transform_change enables transform notifications")
	node.cook_on_transform_change = false
	check(not node.is_transform_notification_enabled(), "disabling cook_on_transform_change disables transform notifications")

	# --- Bottom panel exposes new controls for HEGoNode3D --------------------
	var panel = preload("res://addons/hego/hego_control.tscn").instantiate()
	root.add_child(panel)
	await process_frame
	var tab = panel.get_node("TabContainer/HDA")
	await tab.set_selected_node(node)
	check(tab.load_hda_file_button.visible, "Load HDA button is visible for HEGoNode3D")
	check(tab.load_bgeo_button.visible, "Load BGEO button is visible for HEGoNode3D")
	check(tab.reload_hda_button.visible, "Reload HDA button is visible for HEGoNode3D")
	check(tab.pause_cooking_toggle != null and tab.cancel_tasks_button != null, "Pause and Cancel controls exist")

	panel.free()
	node.free()
	host.free()
	print("")
	print("failures: ", failures)
	quit(1 if failures > 0 else 0)
