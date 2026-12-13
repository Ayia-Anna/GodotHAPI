extends SceneTree

## Comprehensive P2.10, P2.12 & P3.15 Verification Suite (offline + live Houdini 22.0):
## - P2.12: C++ zero-boxing Packed*Array attribute transfer (PackedVector3Array / PackedFloat32Array /
##          PackedInt32Array / PackedStringArray) & zero-boxing surface extraction
## - P2.10: HoudiniViewportSync (viewport camera round-trip, node path resolve, scene browser, cook count),
##          HoudiniNodeSync (direct /obj/... sync + bake), HoudiniGeoSync (.bgeo.sc sync), unified Inspector bar
## - P3.15: HoudiniDataTable (.tres / JSON / CSV), HoudiniDataOutput pipeline handler, HoudiniShelfConfig &
##          HoudiniShelfToolsModule (HDA discovery, manifest round-trip, one-click apply + input wiring)

var _failures: Array[String] = []


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_failures.append(msg)
		push_error("[P2P3Test] FAIL: " + msg)
	else:
		print("[P2P3Test] OK: " + msg)


func _await_task(host: Node, task: HoudiniTask) -> Variant:
	return await HoudiniNodeUtil.await_task(host, task)


func _run_offline_tests() -> void:
	var host := Node3D.new()
	host.name = "P2P3OfflineHost"
	root.add_child(host)

	# ── P2.10 Offline: Viewport Camera Transform Math & Unified Inspector Bar ──
	var cam_xf := Transform3D(Basis.from_euler(Vector3(-0.35, 0.8, 0.0)), Vector3(12.0, 7.5, -4.0))
	var vp_dict := HoudiniSyncModule.camera_transform_to_houdini_viewport(cam_xf, 15.0)
	var restored_xf := HoudiniSyncModule.houdini_viewport_to_camera_transform(vp_dict)
	_check(restored_xf.origin.is_equal_approx(cam_xf.origin) and restored_xf.basis.is_equal_approx(cam_xf.basis),
		"P2.10 Viewport camera Transform3D <-> HAPI_Viewport round-trip matches exactly")

	var sync_node := HoudiniNodeSync.new()
	sync_node.name = "OfflineNodeSync"
	host.add_child(sync_node)
	var sync_bar := HoudiniInspectorModule.build_action_bar(sync_node)
	_check(sync_bar != null and sync_bar.name == "HoudiniInspectorQuickBar",
		"P2.10 Unified HoudiniInspectorModule builds quick bar for HoudiniSyncNode3D")
	sync_bar.free()

	var sync_mod := HoudiniSyncModule.new()
	_check(sync_mod.get_module_id() == "houdini_sync_tab", "P2.10 HoudiniSyncModule exposes stable module ID")

	# ── P3.15 Offline: HoudiniDataTable (.tres / JSON / CSV) ──
	var tbl := HoudiniDataTable.from_column_arrays("Items", {
		"id": PackedInt32Array([101, 102, 103]),
		"name": PackedStringArray(["Sword", "Shield, Heavy", "Potion"]),
		"weight": PackedFloat32Array([3.5, 8.25, 0.5]),
		"pos": PackedVector3Array([Vector3(1, 2, 3), Vector3(4, 5, 6), Vector3(7, 8, 9)]),
	}, {"version": 1})
	_check(tbl.get_row_count() == 3 and tbl.columns.size() == 4, "P3.15 HoudiniDataTable builds 3 rows x 4 columns from Packed*Arrays")
	var found := tbl.find_row("id", 102)
	_check(str(found.get("name", "")) == "Shield, Heavy", "P3.15 HoudiniDataTable.find_row() locates matching row")
	var csv := tbl.to_csv_string()
	_check(csv.contains("\"Shield, Heavy\"") and csv.contains("101"), "P3.15 HoudiniDataTable.to_csv_string() escapes commas properly")
	var json_str := tbl.to_json_string(true)
	var parsed = JSON.parse_string(json_str)
	_check(parsed is Dictionary and (parsed["rows"] as Array).size() == 3, "P3.15 HoudiniDataTable.to_json_string() produces valid JSON")

	var tmp_dir := OS.get_cache_dir().path_join("houdini_p2p3_test")
	DirAccess.make_dir_recursive_absolute(tmp_dir)
	var json_path := tmp_dir.path_join("items.json")
	var csv_path := tmp_dir.path_join("items.csv")
	var tres_path := "user://houdini_p2p3_items.tres"
	_check(tbl.save_json(json_path) == OK and FileAccess.file_exists(json_path), "P3.15 HoudiniDataTable.save_json() writes JSON file")
	_check(tbl.save_csv(csv_path) == OK and FileAccess.file_exists(csv_path), "P3.15 HoudiniDataTable.save_csv() writes CSV file")
	_check(tbl.save_tres(tres_path) == OK, "P3.15 HoudiniDataTable.save_tres() saves Godot Resource")
	var reloaded := ResourceLoader.load(tres_path) as HoudiniDataTable
	_check(reloaded != null and reloaded.get_row_count() == 3 and reloaded.table_name == "Items",
		"P3.15 HoudiniDataTable reloads cleanly from .tres")
	DirAccess.remove_absolute(json_path)
	DirAccess.remove_absolute(csv_path)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(tres_path))

	# ── P3.15 Offline: HoudiniShelfConfig & HoudiniShelfToolsModule ──
	var discovered := HoudiniShelfConfig.discover_tools(PackedStringArray(["res://hdas"]))
	_check(discovered.size() >= 1, "P3.15 HoudiniShelfConfig discovers %d demo HDA(s) in res://hdas" % discovered.size())
	var manifest_path := tmp_dir.path_join("houdini_shelf.json")
	_check(HoudiniShelfConfig.save_manifest(manifest_path, discovered) == OK, "P3.15 HoudiniShelfConfig.save_manifest() writes manifest")
	var loaded_manifest := HoudiniShelfConfig.load_manifest(manifest_path)
	_check(loaded_manifest.size() == discovered.size(), "P3.15 HoudiniShelfConfig.load_manifest() round-trips %d tools" % loaded_manifest.size())
	DirAccess.remove_absolute(manifest_path)

	var sel_mesh := MeshInstance3D.new()
	sel_mesh.name = "SelectedMesh"
	host.add_child(sel_mesh)
	var spawned_hda := HoudiniShelfToolsModule.apply_tool(discovered[0], host, [sel_mesh], true)
	_check(spawned_hda != null and spawned_hda.hda_file_path == str(discovered[0]["hda_path"])
		and spawned_hda.input_stash.size() == 1 and (spawned_hda.input_stash[0]["inputs"] as Array).size() == 1,
		"P3.15 HoudiniShelfToolsModule.apply_tool() spawns HoudiniNode3D and wires selected node as Input 0")

	# Output pipeline registration check
	var handlers := HoudiniOutputPipeline.get_registered_handler_ids()
	_check(handlers.has("data_table") and handlers.has("sockets") and handlers.has("part_instancer"),
		"P3.15 HoudiniOutputPipeline registers data_table alongside P1 handlers")

	host.free()


func _run_live_tests() -> void:
	var api := HoudiniEngine.get_singleton()
	var started := api.start_session(HoudiniEngine.SESSION_NAMED_PIPE, "hapi")
	_check(started, "Live Houdini 22.0 session started for P2/P3 suite")
	if not started:
		return

	var scene := Node3D.new()
	scene.name = "P2P3LiveScene"
	root.add_child(scene)

	# ── P2.12 Live: Zero-Boxing Packed*Array Attribute Transfer & Surface Build ──
	var grid := HoudiniAssetNode.new()
	grid.op_name = "Sop/grid"
	await _await_task(scene, grid.instantiate())
	await _await_task(scene, grid.set_parm("rows", 20))
	await _await_task(scene, grid.set_parm("cols", 20))
	await _await_task(scene, grid.cook())

	var wrangle := HoudiniAssetNode.new()
	wrangle.op_name = "Sop/attribwrangle"
	await _await_task(scene, wrangle.instantiate())
	await _await_task(scene, wrangle.connect_input(grid, 0))
	await _await_task(scene, wrangle.set_parm("class", 1)) # Primitive
	var vex := "i@rarity = @primnum % 4;\n" \
		+ "f@drop_rate = 0.25 * float(@primnum % 4 + 1);\n" \
		+ "s@item_name = sprintf(\"Item_%d\", @primnum);\n" \
		+ "s@godot_data_table = \"LootTable\";\n" \
		+ "v@Cd = set(0.2, 0.5, 0.8);\n"
	await _await_task(scene, wrangle.set_parm("snippet", vex))
	await _await_task(scene, wrangle.cook())

	var surf_out: HoudiniSurfaceOutput = await _await_task(scene, wrangle.get_surface_output(PackedStringArray(["N", "uv", "Cd"])))
	_check(surf_out != null and surf_out.is_valid(), "P2.12 Live grid + wrangle surface output valid")
	await _await_task(scene, surf_out.load_attributes_packed(PackedStringArray(["rarity", "drop_rate", "item_name"]), HoudiniSurfaceOutput.OWNER_PRIM))
	await _await_task(scene, surf_out.load_attributes_packed(PackedStringArray(["P"]), HoudiniSurfaceOutput.OWNER_POINT))

	var p_packed = surf_out.get_attribute_packed("P", HoudiniSurfaceOutput.OWNER_POINT)
	var rarity_packed = surf_out.get_attribute_packed("rarity", HoudiniSurfaceOutput.OWNER_PRIM)
	var rate_packed = surf_out.get_attribute_packed("drop_rate", HoudiniSurfaceOutput.OWNER_PRIM)
	var name_packed = surf_out.get_attribute_packed("item_name", HoudiniSurfaceOutput.OWNER_PRIM)
	var expected_prims := surf_out.get_primitive_count()
	_check(p_packed is PackedVector3Array and (p_packed as PackedVector3Array).size() == 400,
		"P2.12 Live get_attribute_packed('P') returns zero-boxing PackedVector3Array (400 pts)")
	_check(rarity_packed is PackedInt32Array and (rarity_packed as PackedInt32Array).size() == expected_prims and expected_prims == 722,
		"P2.12 Live get_attribute_packed('rarity') returns PackedInt32Array (%d triangulated prims)" % expected_prims)
	_check(rate_packed is PackedFloat32Array and (rate_packed as PackedFloat32Array).size() == expected_prims,
		"P2.12 Live get_attribute_packed('drop_rate') returns PackedFloat32Array (%d prims)" % expected_prims)
	_check(name_packed is PackedStringArray and (name_packed as PackedStringArray)[0] == "Item_0",
		"P2.12 Live get_attribute_packed('item_name') returns deduplicated PackedStringArray")

	var surf_dict := surf_out.select_all().get_surface()
	var surf_arr: Array = surf_dict.get("surface_array", [])
	_check(surf_arr.size() == Mesh.ARRAY_MAX and (surf_arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() == 400,
		"P2.12 Live zero-boxing surface build produces exact 400-vertex surface_array")

	# ── P3.15 Live: HoudiniDataOutput Extraction from Live Houdini Node ──
	var live_table := await HoudiniDataOutput.extract_from_surface_output(
		scene, surf_out, HoudiniSurfaceOutput.OWNER_PRIM, PackedStringArray(["rarity", "drop_rate", "item_name"]), "Fallback"
	)
	_check(live_table != null and live_table.table_name == "LootTable" and live_table.get_row_count() == expected_prims
		and str(live_table.rows[0].get("item_name", "")) == "Item_0",
		"P3.15 Live HoudiniDataOutput extracted 'LootTable' (%d rows) from Houdini attributes" % expected_prims)

	# ── P2.10 Live: HoudiniViewportSync (Viewport Camera + Node Path + Scene Browser) ──
	var vp_sync := HoudiniViewportSync.new()
	var set_ok = await _await_task(scene, vp_sync.set_houdini_viewport(Vector3(1.5, 2.5, -3.5), Quaternion.IDENTITY, 12.0))
	_check(bool(set_ok), "P2.10 Live HoudiniViewportSync.set_houdini_viewport() succeeded")
	var vp_read = await _await_task(scene, vp_sync.get_houdini_viewport())
	_check(vp_read is Dictionary and (vp_read["position"] as Vector3).is_equal_approx(Vector3(1.5, 2.5, -3.5))
		and is_equal_approx(float(vp_read["offset"]), 12.0),
		"P2.10 Live HoudiniViewportSync.get_houdini_viewport() round-tripped pivot & offset")

	var wrangle_path: String = str(await _await_task(scene, vp_sync.get_node_path(wrangle.get_id())))
	var resolved_id := int(await _await_task(scene, vp_sync.resolve_node_path(wrangle_path)))
	_check(not wrangle_path.is_empty() and resolved_id == wrangle.get_id(),
		"P2.10 Live get_node_path/resolve_node_path round-tripped '%s' -> %d" % [wrangle_path, resolved_id])

	var listed = await _await_task(scene, vp_sync.list_scene_nodes("/obj", true))
	_check(listed is Array and (listed as Array).size() >= 1,
		"P2.10 Live list_scene_nodes('/obj') returned %d node(s)" % (listed.size() if listed is Array else 0))

	var cook_cnt := int(await _await_task(scene, vp_sync.get_node_cook_count(wrangle.get_id())))
	_check(cook_cnt >= 1, "P2.10 Live get_node_cook_count() returned %d" % cook_cnt)

	# ── P2.10 Live: HoudiniNodeSync (Direct Houdini Node Sync + Data Output + Bake) ──
	var node_sync := HoudiniNodeSync.new()
	node_sync.name = "DirectWrangleSync"
	node_sync.houdini_node_path = wrangle_path
	node_sync.bake_folder = "user://houdini_p2p3_bake_test"
	scene.add_child(node_sync)
	var synced_ok := await node_sync.sync_now()
	var sync_outputs := node_sync.get_node_or_null(HoudiniNodeUtil.OUTPUTS_ROOT_NAME)
	_check(synced_ok and sync_outputs != null and sync_outputs.get_child_count() >= 1,
		"P2.10 Live HoudiniNodeSync synced '%s' directly into Outputs/ without HDA wrapper" % wrangle_path)
	var meta_tables = node_sync.get_meta(HoudiniDataOutput.DATA_META_KEY, {})
	_check(meta_tables is Dictionary and (meta_tables as Dictionary).has("LootTable"),
		"P3.15 Live HoudiniDataOutput ran automatically inside HoudiniNodeSync pipeline and stored 'LootTable'")
	var bake_res := node_sync.bake_to_scene(scene, false)
	_check(bool(bake_res.get("ok", false)) and bake_res.get("baked_root") != null,
		"P2.10 Live HoudiniNodeSync baked cleanly via shared HoudiniBaker")
	for saved_p in bake_res.get("saved_paths", []):
		var os_saved := ProjectSettings.globalize_path(str(saved_p))
		if FileAccess.file_exists(os_saved):
			DirAccess.remove_absolute(os_saved)

	# ── P2.10 Live: HoudiniGeoSync (.bgeo.sc disk sync) ──
	var bgeo_path := OS.get_cache_dir().path_join("houdini_p210_geosync_test.bgeo.sc")
	await _await_task(scene, wrangle.save_geo_to_file(bgeo_path))
	var geo_sync := HoudiniGeoSync.new()
	geo_sync.name = "DiskGeoSync"
	geo_sync.geo_file_path = bgeo_path
	scene.add_child(geo_sync)
	var geo_ok := await geo_sync.sync_now()
	var geo_outputs := geo_sync.get_node_or_null(HoudiniNodeUtil.OUTPUTS_ROOT_NAME)
	_check(geo_ok and geo_outputs != null and geo_outputs.get_child_count() >= 1,
		"P2.10 Live HoudiniGeoSync loaded & synced .bgeo.sc directly into Outputs/")
	DirAccess.remove_absolute(bgeo_path)

	# Cleanup
	scene.free()
	api.stop_session()


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_run_offline_tests()
	await _run_live_tests()
	if _failures.is_empty():
		print("[P2P3Test] ALL PASSED")
		quit(0)
	else:
		print("[P2P3Test] FAILED (%d): %s" % [_failures.size(), str(_failures)])
		quit(1)
