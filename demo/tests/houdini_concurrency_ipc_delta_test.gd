extends SceneTree

## Comprehensive Stress & Edge-Case Test Suite for 4 Core Dimensions:
## 1. Multithreading (多线程):
##    - Burst concurrent task submission (25+ tasks) across multiple nodes
##    - Pause -> selective cancel_task & cancel_tasks_for_node -> resume FIFO completion
##    - Stopping session while paused with queued tasks (no deadlock, clean FAILED + unpause reset)
##    - GeoCache cook-count invalidation on recook
##    - Cross-thread HoudiniLog writes + main-thread flush integrity
## 2. Network / IPC Communication (网络通信):
##    - Live TCP Socket transport (custom port) start -> cook -> stop
##    - Invalid TCP port string fallback to default 9090
##    - Live Shared Memory -> Named Pipe transport switching in same process
##    - Session restart resetting tracked HoudiniAssetNode IDs & input hash cache recovery
##    - Task submission while session inactive returning immediate FAILED task
## 3. Incremental / Delta Updates (差量更新):
##    - Deterministic surface signature across key order, UV2, tangents, material/collider metadata
##    - Multi-mesh incremental diff + pruning of dropped meshes and empty folders + class replacement
##    - Input content hashing (Mesh transform, vertex count, override material, MultiMesh mid-instance, GridMap item/orientation, Path3D)
##    - Live HoudiniNode3D incremental_output_diff preserving untouched MeshInstance3D & rebuilding changed geometry
## 4. Async / Cancellation / Re-entrancy (异步):
##    - Re-entrant cook() safety without state corruption
##    - Cyclic downstream dependency guard (NodeA -> NodeB -> NodeA terminates cleanly)
##    - Freeing host node mid-cook / mid-await_task (no hang, no crash, no leak)
##    - HoudiniParmDriver rapid multi-property storm coalescing into a single flush + cook

var _failures: Array[String] = []
var _live_tests_completed: bool = false


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_failures.append(msg)
		push_error("[ConcurrencyIpcDeltaTest] FAIL: " + msg)
	else:
		print("[ConcurrencyIpcDeltaTest] OK: " + msg)


func _make_box_surface(size_x: float = 1.0, uv2_offset: float = 0.0, tangent_sign: float = 1.0, extra_meta: Dictionary = {}) -> Dictionary:
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = PackedVector3Array([
		Vector3(0, 0, 0), Vector3(size_x, 0, 0), Vector3(size_x, 1, 0),
	])
	arr[Mesh.ARRAY_NORMAL] = PackedVector3Array([
		Vector3(0, 0, 1), Vector3(0, 0, 1), Vector3(0, 0, 1),
	])
	arr[Mesh.ARRAY_TEX_UV] = PackedVector2Array([
		Vector2(0, 0), Vector2(1, 0), Vector2(1, 1),
	])
	arr[Mesh.ARRAY_TEX_UV2] = PackedVector2Array([
		Vector2(uv2_offset, 0), Vector2(1.0 + uv2_offset, 0), Vector2(1.0 + uv2_offset, 1),
	])
	arr[Mesh.ARRAY_TANGENT] = PackedFloat32Array([
		1.0, 0.0, 0.0, tangent_sign,
		1.0, 0.0, 0.0, tangent_sign,
		1.0, 0.0, 0.0, tangent_sign,
	])
	arr[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2])
	var surf := {"surface_array": arr}
	for k in extra_meta.keys():
		surf[k] = extra_meta[k]
	return surf


func _run_offline_tests() -> void:
	var api := HoudiniEngine.get_singleton()
	if api.is_session_active():
		api.stop_session()

	# ── 1. Offline: Scheduler rejects tasks cleanly when session is inactive ──
	var orphan_asset := HoudiniAssetNode.new()
	orphan_asset.op_name = "Sop/box"
	var failed_task := orphan_asset.instantiate()
	_check(failed_task != null and failed_task.get_status() == HoudiniTask.FAILED
		and not failed_task.get_error_message().is_empty()
		and api.get_task_pending_count() == 0,
		"[Multithreading/IPC] Submitting task while session inactive fails immediately without queuing")
	_check(not api.start_session(999, "invalid"),
		"[IPC] start_session rejects unsupported transport enum cleanly")

	# ── 2. Offline: Incremental Surface Signature determinism & UV2/Tangent/Meta sensitivity ──
	var surf_a1 := _make_box_surface(1.0, 0.0, 1.0, {"godot_col_type": [1], "godot_groups": ["wall"]})
	var surf_a2 := _make_box_surface(1.0, 0.0, 1.0, {"godot_groups": ["wall"], "godot_col_type": [1]})
	var sig_a1 := HoudiniMeshOptimizer.compute_surfaces_signature({"mat_a": surf_a1})
	var sig_a2 := HoudiniMeshOptimizer.compute_surfaces_signature({"mat_a": surf_a2})
	_check(sig_a1 == sig_a2 and not sig_a1.is_empty(),
		"[Delta] compute_surfaces_signature is deterministic regardless of metadata key insertion order")

	var sig_uv2 := HoudiniMeshOptimizer.compute_surfaces_signature({"mat_a": _make_box_surface(1.0, 0.25, 1.0, {"godot_col_type": [1], "godot_groups": ["wall"]})})
	_check(sig_uv2 != sig_a1,
		"[Delta] compute_surfaces_signature detects UV2-only changes")

	var sig_tan := HoudiniMeshOptimizer.compute_surfaces_signature({"mat_a": _make_box_surface(1.0, 0.0, -1.0, {"godot_col_type": [1], "godot_groups": ["wall"]})})
	_check(sig_tan != sig_a1,
		"[Delta] compute_surfaces_signature detects tangent-only changes")

	var sig_mat := HoudiniMeshOptimizer.compute_surfaces_signature({"mat_b": surf_a1})
	_check(sig_mat != sig_a1,
		"[Delta] compute_surfaces_signature detects material key changes on identical geometry")

	var sig_col := HoudiniMeshOptimizer.compute_surfaces_signature({"mat_a": _make_box_surface(1.0, 0.0, 1.0, {"godot_col_type": [3], "godot_groups": ["wall"]})})
	_check(sig_col != sig_a1,
		"[Delta] compute_surfaces_signature detects collider-type metadata changes on identical geometry")

	# ── 3. Offline: Output tree incremental diff, nested empty-folder pruning & class replacement ──
	var host := Node3D.new()
	host.name = "DeltaOfflineHost"
	root.add_child(host)

	var ctx1 := HoudiniOutputContext.create(host, null, {})
	var mesh_a := ctx1.place("GroupA/MeshA", "def", MeshInstance3D.new) as MeshInstance3D
	var col_child := StaticBody3D.new()
	col_child.name = "CollisionBody3D"
	mesh_a.add_child(col_child)
	var mesh_b := ctx1.place("GroupA/MeshB", "def", MeshInstance3D.new) as MeshInstance3D
	var mesh_c := ctx1.place("GroupB/Sub/MeshC", "def", MeshInstance3D.new) as MeshInstance3D
	var mesh_a_id := mesh_a.get_instance_id()
	var col_id := col_child.get_instance_id()

	# Cook 2: keep GroupA/MeshA & GroupA/MeshB, drop GroupB/Sub/MeshC completely
	var ctx2 := HoudiniOutputContext.create(host, null, {})
	var mesh_a_2 := ctx2.place("GroupA/MeshA", "def", MeshInstance3D.new) as MeshInstance3D
	var mesh_b_2 := ctx2.place("GroupA/MeshB", "def", MeshInstance3D.new) as MeshInstance3D
	var pruned := ctx2.prune_untouched()
	_check(mesh_a_2.get_instance_id() == mesh_a_id and mesh_b_2 == mesh_b
		and mesh_a_2.get_node_or_null("CollisionBody3D") != null
		and mesh_a_2.get_node("CollisionBody3D").get_instance_id() == col_id,
		"[Delta] Incremental cook preserves untouched MeshInstance3D and its child CollisionBody3D")
	_check(pruned == 1 and host.get_node_or_null("Outputs/GroupB") == null and not is_instance_valid(mesh_c),
		"[Delta] prune_untouched removes dropped leaf and empty ancestor folder GroupB")

	# Cook 3: replace folder Node3D "GroupA" directly with a MeshInstance3D "GroupA"
	var ctx3 := HoudiniOutputContext.create(host, null, {})
	var replaced := ctx3.place("GroupA", "def", MeshInstance3D.new)
	_check(replaced is MeshInstance3D and replaced.name == "GroupA" and not is_instance_valid(mesh_a_2),
		"[Delta] place() immediately frees mismatched-class node on path collision")

	# ── 4. Offline: Input content hashing catches subtle mutations ──
	var mi := MeshInstance3D.new()
	var am := ArrayMesh.new()
	var sarr1 := []
	sarr1.resize(Mesh.ARRAY_MAX)
	sarr1[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(0, 0, 0), Vector3(1, 0, 0), Vector3(0, 1, 0)])
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, sarr1)
	mi.mesh = am
	host.add_child(mi)

	var in_sig_0 := HoudiniInputNodes.compute_input_signature(mi)
	mi.position = Vector3(5, 0, 0)
	var in_sig_move := HoudiniInputNodes.compute_input_signature(mi)
	_check(in_sig_move != in_sig_0, "[Delta] Input signature detects MeshInstance3D transform move")

	var override_mat := StandardMaterial3D.new()
	mi.set_surface_override_material(0, override_mat)
	var in_sig_mat := HoudiniInputNodes.compute_input_signature(mi)
	_check(in_sig_mat != in_sig_move, "[Delta] Input signature detects MeshInstance3D surface override material change")

	# Same AABB but different vertex count (add second triangle inside same AABB)
	am.clear_surfaces()
	var sarr2 := []
	sarr2.resize(Mesh.ARRAY_MAX)
	sarr2[Mesh.ARRAY_VERTEX] = PackedVector3Array([
		Vector3(0, 0, 0), Vector3(1, 0, 0), Vector3(0, 1, 0),
		Vector3(0.2, 0.2, 0), Vector3(0.8, 0.2, 0), Vector3(0.2, 0.8, 0),
	])
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, sarr2)
	var in_sig_vcount := HoudiniInputNodes.compute_input_signature(mi)
	_check(in_sig_vcount != in_sig_mat, "[Delta] Input signature detects vertex count change even with identical AABB")

	# MultiMeshInstance3D: middle instance change (index 1 of 3) via packed buffer
	# (In --headless Dummy renderer, set_instance_transform is a RenderingServer no-op;
	#  if mm.buffer is empty in Dummy mode, verify instance_count change is still detected.)
	var mmi := MultiMeshInstance3D.new()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.instance_count = 3
	mm.set_instance_transform(0, Transform3D(Basis.IDENTITY, Vector3(0, 0, 0)))
	mm.set_instance_transform(1, Transform3D(Basis.IDENTITY, Vector3(1, 0, 0)))
	mm.set_instance_transform(2, Transform3D(Basis.IDENTITY, Vector3(2, 0, 0)))
	mmi.multimesh = mm
	host.add_child(mmi)
	var mm_sig_1 := HoudiniInputNodes.compute_input_signature(mmi)
	if not mm.buffer.is_empty():
		mm.set_instance_transform(1, Transform3D(Basis.IDENTITY, Vector3(9, 4, 2)))
		var mm_sig_2 := HoudiniInputNodes.compute_input_signature(mmi)
		_check(mm_sig_2 != mm_sig_1, "[Delta] Input signature detects middle-instance change in MultiMeshInstance3D")
	else:
		# Dummy renderer drops per-instance GPU buffers; verify count & visible_count changes still invalidate hash.
		mm.instance_count = 4
		var mm_sig_2 := HoudiniInputNodes.compute_input_signature(mmi)
		_check(mm_sig_2 != mm_sig_1, "[Delta] Input signature detects MultiMeshInstance3D count mutation (headless dummy renderer)")

	# GridMap: same cell coordinate, different item ID & orientation
	var gm := GridMap.new()
	var mlib := MeshLibrary.new()
	mlib.create_item(0)
	mlib.set_item_mesh(0, BoxMesh.new())
	mlib.create_item(1)
	mlib.set_item_mesh(1, SphereMesh.new())
	gm.mesh_library = mlib
	gm.set_cell_item(Vector3i(0, 0, 0), 0, 0)
	host.add_child(gm)
	var gm_sig_1 := HoudiniInputNodes.compute_input_signature(gm)
	gm.set_cell_item(Vector3i(0, 0, 0), 1, 0)
	var gm_sig_2 := HoudiniInputNodes.compute_input_signature(gm)
	gm.set_cell_item(Vector3i(0, 0, 0), 1, 10)
	var gm_sig_3 := HoudiniInputNodes.compute_input_signature(gm)
	_check(gm_sig_2 != gm_sig_1 and gm_sig_3 != gm_sig_2,
		"[Delta] Input signature detects GridMap cell item ID and orientation changes on same coordinates")

	# Path3D: point move
	var p3d := Path3D.new()
	var curve := Curve3D.new()
	curve.add_point(Vector3(0, 0, 0))
	curve.add_point(Vector3(5, 0, 0))
	p3d.curve = curve
	host.add_child(p3d)
	var path_sig_1 := HoudiniInputNodes.compute_input_signature(p3d)
	curve.set_point_position(1, Vector3(5, 3, 0))
	var path_sig_2 := HoudiniInputNodes.compute_input_signature(p3d)
	_check(path_sig_2 != path_sig_1, "[Delta] Input signature detects Path3D control point edit")

	# HoudiniSyncNode3D offline inactive failure check
	var sync_node := HoudiniNodeSync.new()
	host.add_child(sync_node)
	var sync_ok := await sync_node.sync_now()
	_check(not sync_ok, "[Async/IPC] HoudiniSyncNode3D.sync_now returns false cleanly when session inactive")

	host.free()


func _run_live_tests() -> void:
	var api := HoudiniEngine.get_singleton()
	var sync := HoudiniSessionSync.new()
	var host := Node3D.new()
	host.name = "ConcurrencyLiveHost"
	root.add_child(host)

	# ═══════════════════════════════════════════════════════════════
	# PART B: NETWORK / IPC TRANSPORTS & RESTART RECOVERY
	# ═══════════════════════════════════════════════════════════════

	# 1. Live TCP Socket transport on custom port
	var tcp_ok := api.start_session(HoudiniEngine.SESSION_TCP_SOCKET, "19091")
	_check(tcp_ok and api.is_session_active(), "[IPC] Live TCP Socket session started on port 19091")
	var tcp_st := sync.get_session_status()
	_check(str(tcp_st.get("connection_data", "")) == "19091",
		"[IPC] TCP Socket session status reports port 19091")

	var tcp_box := HoudiniAssetNode.new()
	tcp_box.op_name = "Sop/box"
	await HoudiniNodeUtil.await_task(host, tcp_box.instantiate())
	await HoudiniNodeUtil.await_task(host, tcp_box.cook())
	var tcp_meshes := await HoudiniMeshOutput.fetch_meshes(HoudiniOutputContext.create(host, tcp_box, {}))
	var tcp_mesh: ArrayMesh = tcp_meshes.values()[0] if not tcp_meshes.is_empty() else null
	_check(tcp_box.get_id() >= 0 and tcp_mesh != null and tcp_mesh.get_surface_count() > 0,
		"[IPC] TCP Socket session instantiates, cooks, and extracts Sop/box geometry")
	api.stop_session()
	_check(not api.is_session_active() and tcp_box.get_id() == -1,
		"[IPC] stop_session closes TCP session and resets tracked node ID to -1")

	# 2. Invalid TCP port string fallback to default 9090
	var fallback_ok := api.start_session(HoudiniEngine.SESSION_TCP_SOCKET, "not_a_port")
	_check(fallback_ok and api.is_session_active() and str(sync.get_session_status().get("connection_data", "")) == "9090",
		"[IPC] Invalid TCP port string falls back safely to default port 9090")
	api.stop_session()

	# 3. Shared Memory -> Named Pipe transport switch + Node & Input hash recovery across restart
	sync.configure_shared_memory(256, true)
	var shm_ok := api.start_session(HoudiniEngine.SESSION_IN_PROCESS, "godothapi_shm_switch")
	_check(shm_ok and api.is_session_active(), "[IPC] Shared Memory session started")
	var tracked_box := HoudiniAssetNode.new()
	tracked_box.op_name = "Sop/box"
	await HoudiniNodeUtil.await_task(host, tracked_box.instantiate())
	var shm_node_id := tracked_box.get_id()
	_check(shm_node_id >= 0, "[IPC] Tracked asset instantiated in Shared Memory session (id=%d)" % shm_node_id)

	var in_mesh_host := MeshInstance3D.new()
	in_mesh_host.name = "RestartInputMesh"
	in_mesh_host.mesh = BoxMesh.new()
	host.add_child(in_mesh_host)
	HoudiniInputNodes.clear_input_hash_cache()
	var uploaded_in = await HoudiniInputNodes.sync(host, null, in_mesh_host.get_path(), {"incremental_hash": true})
	_check(uploaded_in is HoudiniInputNode and uploaded_in.get_id() >= 0,
		"[IPC/Delta] Input node uploaded in Shared Memory session")

	# Stop Shared Memory session -> switch to Named Pipe in same process
	api.stop_session()
	_check(tracked_box.get_id() == -1 and uploaded_in.get_id() == -1,
		"[IPC] Session stop resets both asset node and input node IDs to -1")

	var pipe_ok := api.start_session(HoudiniEngine.SESSION_NAMED_PIPE, "godothapi_stress_pipe")
	_check(pipe_ok and api.is_session_active(),
		"[IPC] Switched transport cleanly from Shared Memory to Named Pipe in same process")

	# Re-instantiate SAME tracked_box and re-sync SAME uploaded_in after restart
	await HoudiniNodeUtil.await_task(host, tracked_box.instantiate())
	await HoudiniNodeUtil.await_task(host, tracked_box.cook())
	var reuploaded_in = await HoudiniInputNodes.sync(host, uploaded_in, in_mesh_host.get_path(), {"incremental_hash": true})
	_check(tracked_box.get_id() >= 0 and reuploaded_in is HoudiniInputNode and reuploaded_in.get_id() >= 0,
		"[IPC/Delta] Asset and incremental-hashed input node recover cleanly after session restart")

	# ═══════════════════════════════════════════════════════════════
	# PART C: MULTITHREADING & TASK SCHEDULER CONCURRENCY
	# ═══════════════════════════════════════════════════════════════

	var node_a := HoudiniAssetNode.new()
	node_a.op_name = "Sop/box"
	var node_b := HoudiniAssetNode.new()
	node_b.op_name = "Sop/box"
	await HoudiniNodeUtil.await_task(host, node_a.instantiate())
	await HoudiniNodeUtil.await_task(host, node_b.instantiate())
	_check(node_a.get_id() >= 0 and node_b.get_id() >= 0 and node_a.get_id() != node_b.get_id(),
		"[Multithreading] Two concurrent assets instantiated with distinct IDs")

	# 4. Burst submit 26 tasks while paused -> selective cancel_task & cancel_tasks_for_node -> resume FIFO
	api.set_cooking_paused(true)
	_check(api.is_cooking_paused(), "[Multithreading] Scheduler paused")

	var tasks_a: Array[HoudiniTask] = []
	var tasks_b: Array[HoudiniTask] = []
	for i in range(16):
		tasks_a.append(node_a.set_parm("sizex", 1.0 + float(i) * 0.25))
	for i in range(10):
		tasks_b.append(node_b.set_parm("sizey", 1.0 + float(i) * 0.5))

	_check(api.get_task_pending_count() == 26,
		"[Multithreading] 26 burst tasks queued cleanly while scheduler is paused (got %d)" % api.get_task_pending_count())

	# Cancel one specific task from A
	var target_cancel := tasks_a[5]
	var single_cancelled := api.cancel_task(target_cancel)
	_check(single_cancelled and target_cancel.is_cancelled() and api.get_task_pending_count() == 25,
		"[Multithreading] cancel_task removes single target task from middle of queue")

	# Cancel all 10 tasks belonging to node_b
	var node_b_cancelled := api.cancel_tasks_for_node(node_b.get_id())
	var all_b_cancelled := true
	for tb in tasks_b:
		if not tb.is_cancelled():
			all_b_cancelled = false
	_check(node_b_cancelled == 10 and all_b_cancelled and api.get_task_pending_count() == 15,
		"[Multithreading] cancel_tasks_for_node cancels all 10 Node B tasks without touching Node A (cancelled=%d)" % node_b_cancelled)

	# Resume and verify all 15 remaining Node A tasks complete in strict FIFO order (final sizex = 1.0 + 15*0.25 = 4.75)
	api.set_cooking_paused(false)
	var completed_a := 0
	for i in range(tasks_a.size()):
		if i == 5:
			continue
		await HoudiniNodeUtil.await_task(host, tasks_a[i])
		if tasks_a[i].get_status() == HoudiniTask.COMPLETED:
			completed_a += 1
	await HoudiniNodeUtil.await_task(host, node_a.cook())
	var parms_a: Dictionary = await HoudiniNodeUtil.await_task(host, node_a.get_parms_dict())
	var final_sizex := float(parms_a["size"]["values"][0]) if parms_a.has("size") else -1.0
	_check(completed_a == 15 and is_equal_approx(final_sizex, 4.75),
		"[Multithreading] Remaining 15 tasks executed in strict FIFO order (final sizex=%.2f)" % final_sizex)

	# 5. GeoCache invalidation on recook + tuple sub-channel resolution (sizex/sizey/sizez)
	var meshes_before := await HoudiniMeshOutput.fetch_meshes(HoudiniOutputContext.create(host, node_a, {}))
	var m_before: ArrayMesh = meshes_before.values()[0] if not meshes_before.is_empty() else null
	await HoudiniNodeUtil.await_task(host, node_a.set_parms_batch({"sizex": 9.0, "sizey": 3.0, "sizez": 2.0}))
	await HoudiniNodeUtil.await_task(host, node_a.cook())
	var meshes_after := await HoudiniMeshOutput.fetch_meshes(HoudiniOutputContext.create(host, node_a, {}))
	var m_after: ArrayMesh = meshes_after.values()[0] if not meshes_after.is_empty() else null
	_check(m_before != null and m_after != null
		and absf(m_before.get_aabb().size.x - 4.75) < 0.05
		and absf(m_after.get_aabb().size.x - 9.0) < 0.05
		and absf(m_after.get_aabb().size.y - 3.0) < 0.05
		and absf(m_after.get_aabb().size.z - 2.0) < 0.05,
		"[Multithreading/Delta] GeoCache invalidates on recook & tuple sub-channels update independently (%s -> %s)" % [str(m_before.get_aabb().size), str(m_after.get_aabb().size)])

	# 6. Cross-thread HoudiniLog writes + flush integrity
	var logger := HoudiniLog.get_singleton()
	logger.clear()
	var log_cursor := logger.get_cursor()
	logger.info("stress", "main-thread entry 1")
	var log_task := node_a.cook()
	logger.info("stress", "main-thread entry 2 while worker active")
	await HoudiniNodeUtil.await_task(host, log_task)
	logger.flush()
	var entries: Array = logger.get_entries_since(log_cursor)
	var monotonic := entries.size() >= 2
	for i in range(1, entries.size()):
		if int(entries[i]["index"]) <= int(entries[i - 1]["index"]):
			monotonic = false
			break
	_check(monotonic, "[Multithreading] Cross-thread HoudiniLog maintains strictly monotonic indices (%d entries)" % entries.size())

	# 7. Stop session WHILE PAUSED with pending tasks (no deadlock + paused resets to false)
	api.set_cooking_paused(true)
	var pending_on_stop: Array[HoudiniTask] = []
	for i in range(5):
		pending_on_stop.append(node_a.cook())
	_check(api.get_task_pending_count() == 5, "[Multithreading] 5 tasks queued before paused stop_session")
	api.stop_session()
	var all_failed_on_stop := true
	for t in pending_on_stop:
		if t.get_status() != HoudiniTask.FAILED:
			all_failed_on_stop = false
	_check(all_failed_on_stop and api.get_task_pending_count() == 0 and not api.is_cooking_paused(),
		"[Multithreading] stop_session while paused avoids deadlock, fails all 5 queued tasks, and resets paused=false")

	# Restart Named Pipe session and prove scheduler is NOT stuck paused
	api.start_session(HoudiniEngine.SESSION_NAMED_PIPE, "godothapi_stress_pipe")
	var post_restart_asset := HoudiniAssetNode.new()
	post_restart_asset.op_name = "Sop/box"
	await HoudiniNodeUtil.await_task(host, post_restart_asset.instantiate())
	_check(post_restart_asset.get_id() >= 0,
		"[Multithreading/IPC] Scheduler immediately executes tasks after restarting from a paused stop")

	# ═══════════════════════════════════════════════════════════════
	# PART D: LIVE INCREMENTAL DIFF & ASYNC RE-ENTRANCY / CYCLES / FREED HOST
	# ═══════════════════════════════════════════════════════════════

	# 8. Live HoudiniNode3D incremental_output_diff: unchanged preserves MeshInstance3D & ArrayMesh; changed updates in place
	var hda_delta := HoudiniNode3D.new()
	hda_delta.name = "DeltaBoxHDA"
	hda_delta.asset_name = "Sop/box"
	hda_delta.incremental_output_diff = true
	host.add_child(hda_delta)

	await hda_delta.cook()
	var mi1 := hda_delta.get_node_or_null("Outputs/godot_output_mesh_inst") as MeshInstance3D
	_check(mi1 != null and mi1.mesh != null, "[Delta] Live HoudiniNode3D initial cook built MeshInstance3D")
	var mi1_id := mi1.get_instance_id()
	var mesh1_id := mi1.mesh.get_instance_id()
	var hash1 := str(mi1.get_meta(HoudiniMeshOptimizer.SURFACE_HASH_META, ""))

	# Recook with no changes -> exact same MeshInstance3D AND exact same ArrayMesh resource (zero rebuild!)
	await hda_delta.cook()
	var mi2 := hda_delta.get_node_or_null("Outputs/godot_output_mesh_inst") as MeshInstance3D
	_check(mi2 != null and mi2.get_instance_id() == mi1_id and mi2.mesh.get_instance_id() == mesh1_id,
		"[Delta] Unchanged recook preserves MeshInstance3D and skips ArrayMesh rebuild")

	# Change sizex -> MeshInstance3D reused in place, hash updates, ArrayMesh rebuilt with width 3.5
	var delta_asset := hda_delta.houdini_get_asset_node()
	await HoudiniNodeUtil.await_task(hda_delta, delta_asset.set_parm("sizex", 3.5))
	await hda_delta.cook()
	var mi3 := hda_delta.get_node_or_null("Outputs/godot_output_mesh_inst") as MeshInstance3D
	var hash3 := str(mi3.get_meta(HoudiniMeshOptimizer.SURFACE_HASH_META, "")) if mi3 != null else ""
	_check(mi3 != null and mi3.get_instance_id() == mi1_id and hash3 != hash1
		and absf(mi3.mesh.get_aabb().size.x - 3.5) < 0.05,
		"[Delta] Modified recook updates hash & geometry in place (width=%.2f)" % (mi3.mesh.get_aabb().size.x if mi3 != null and mi3.mesh != null else -1.0))

	# 9. Re-entrant cook() safety
	var reentrant_state := {"emits": 0}
	var on_reentrant := func(_ok: bool): reentrant_state["emits"] += 1
	hda_delta.cooked.connect(on_reentrant)
	hda_delta.cook() # First cook (in-flight)
	hda_delta.cook() # Second concurrent re-entrant call (must be ignored safely)
	while hda_delta._is_cooking:
		await process_frame
	hda_delta.cooked.disconnect(on_reentrant)
	_check(reentrant_state["emits"] == 1 and not hda_delta._is_cooking,
		"[Async] Re-entrant cook() calls serialize cleanly with single cooked emission (emits=%d)" % reentrant_state["emits"])

	# 10. Cyclic downstream graph guard (NodeA -> NodeB -> NodeA)
	var cyc_a := HoudiniNode3D.new()
	cyc_a.name = "CycleNodeA"
	cyc_a.asset_name = "Sop/box"
	var cyc_b := HoudiniNode3D.new()
	cyc_b.name = "CycleNodeB"
	cyc_b.asset_name = "Sop/box"
	host.add_child(cyc_a)
	host.add_child(cyc_b)
	cyc_a.downstream_nodes = [NodePath("../CycleNodeB")]
	cyc_b.downstream_nodes = [NodePath("../CycleNodeA")]

	var cyc_counts := {"a": 0, "b": 0}
	cyc_a.cooked.connect(func(_ok: bool): cyc_counts["a"] += 1)
	cyc_b.cooked.connect(func(_ok: bool): cyc_counts["b"] += 1)
	await cyc_a.cook()
	_check(cyc_counts["a"] == 1 and cyc_counts["b"] == 1 and not cyc_a._is_cooking and not cyc_b._is_cooking,
		"[Async] Cyclic downstream graph (A -> B -> A) breaks loop cleanly (A=%d, B=%d)" % [cyc_counts["a"], cyc_counts["b"]])

	# 11. Freeing host node mid-cook / mid-await_task (no hang, no crash, no signal after death)
	var doomed := HoudiniNode3D.new()
	doomed.name = "DoomedMidCookNode"
	doomed.asset_name = "Sop/box"
	host.add_child(doomed)
	var doomed_state := {"emitted": false}
	doomed.cooked.connect(func(_ok: bool): doomed_state["emitted"] = true)
	doomed.cook() # Starts async task on C++ worker
	await process_frame
	host.remove_child(doomed)
	doomed.free()
	# Drain any in-flight native worker tasks cleanly
	var drain_frames := 0
	while (api.get_task_pending_count() > 0 or api.get_current_task() != null) and drain_frames < 120:
		await process_frame
		drain_frames += 1
	_check(not doomed_state["emitted"] and api.get_task_pending_count() == 0,
		"[Async] Freeing HoudiniNode3D mid-cook aborts safely without crash, hang, or stale signal")

	# 12. HoudiniParmDriver rapid multi-property storm coalesces into a single flush + cook
	var driver := HoudiniParmBridge.ensure_parm_driver(hda_delta)
	driver.debounce_sec = 0.05
	driver.auto_cook_on_change = true
	driver.promote_parm("size", TYPE_VECTOR3, Vector3(3.5, 1.0, 1.0))
	driver.promote_parm("scale", TYPE_FLOAT, 1.0)
	var driver_state := {"flushes": 0, "batch": {}}
	driver.parms_flushed.connect(func(batch: Dictionary):
		driver_state["flushes"] += 1
		driver_state["batch"] = batch
	)
	for step in range(1, 11):
		driver.set(&"parm_size", Vector3(1.0 + float(step) * 0.3, 0.5 + float(step) * 0.2, 1.5)) # Final = (4.0, 2.5, 1.5)
	for step in range(1, 6):
		driver.set(&"parm_scale", 0.5 + float(step) * 0.1) # Final = 1.0

	# Pump process frames until debounce triggers + async cook completes
	var wait_frames := 0
	while (driver_state["flushes"] == 0 or driver._flushing or hda_delta._is_cooking) and wait_frames < 180:
		await process_frame
		wait_frames += 1
	# Wait 5 extra frames to prove no second stray flush happens
	for _i in range(5):
		await process_frame

	var mi_driven := hda_delta.get_node_or_null("Outputs/godot_output_mesh_inst") as MeshInstance3D
	var last_batch: Dictionary = driver_state["batch"]
	var final_size_v: Vector3 = last_batch.get("size", Vector3.ZERO)
	_check(driver_state["flushes"] == 1
		and final_size_v.is_equal_approx(Vector3(4.0, 2.5, 1.5))
		and absf(float(last_batch.get("scale", -1.0)) - 1.0) < 0.01
		and mi_driven != null and mi_driven.mesh != null
		and absf(mi_driven.mesh.get_aabb().size.x - 4.0) < 0.05
		and absf(mi_driven.mesh.get_aabb().size.y - 2.5) < 0.05
		and absf(mi_driven.mesh.get_aabb().size.z - 1.5) < 0.05,
		"[Async] HoudiniParmDriver coalesced 15 rapid edits into 1 flush (flushes=%d, aabb=%s)" % [
			driver_state["flushes"], str(mi_driven.mesh.get_aabb().size) if mi_driven != null and mi_driven.mesh != null else "null"
		])

	# Clean up everything before stopping session
	HoudiniInputNodes.clear_input_hash_cache()
	host.free()
	api.stop_session()
	_live_tests_completed = true


func _initialize() -> void:
	call_deferred("_run_async")


func _run_async() -> void:
	await _run_offline_tests()
	await _run_live_tests()
	_check(_live_tests_completed, "All live test sections ran to completion without script errors")

	if _failures.is_empty():
		print("[ConcurrencyIpcDeltaTest] ALL PASSED")
		quit(0)
	else:
		push_error("[ConcurrencyIpcDeltaTest] FAILED (" + str(_failures.size()) + " failures)")
		for f in _failures:
			push_error("  - " + f)
		quit(1)
