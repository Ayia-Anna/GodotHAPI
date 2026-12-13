extends SceneTree

## Covers P0.3 Debug & Session Sync Tools (offline + live Houdini 22.0):
## 1. HoudiniSessionSync Shared Memory config, -hess= CLI arg formatting, Houdini executable discovery
## 2. HoudiniEditorMenu module contract, pause toggle, and scene-tree Recook All traversal
## 3. Live Houdini: Save HIP -> verify file on disk -> Load HIP round-trip
## 4. Live Houdini: SessionSyncInfo get/set, Timeline get_time/set_time
## 5. Live Houdini: Shared Memory session startup with custom buffer size & ring mode

var _failures: Array[String] = []


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_failures.append(msg)
		push_error("[P03SessionSyncTest] FAIL: " + msg)
	else:
		print("[P03SessionSyncTest] OK: " + msg)


func _await_task(host: Node, task: HoudiniTask) -> Variant:
	return await HoudiniNodeUtil.await_task(host, task)


func _run_offline_tests() -> void:
	var sync := HoudiniSessionSync.new()

	# 1. Shared Memory options + -hess= CLI args
	sync.configure_shared_memory(256, true)
	var st := sync.get_session_status()
	_check(int(st.get("shm_buffer_size_mb", 0)) == 256 and bool(st.get("shm_ring_buffer", false)) == true,
		"configure_shared_memory(256, true) updates session status")

	var shm_ring_args := sync.build_session_sync_args(HoudiniEngine.SESSION_IN_PROCESS, "houdini_shm")
	_check(shm_ring_args.size() >= 1 and shm_ring_args[0] == "-hess=shared:ring:256:houdini_shm",
		"build_session_sync_args formats Shared Memory ring args")

	sync.configure_shared_memory(1024, false)
	var shm_fixed_args := sync.build_session_sync_args(HoudiniEngine.SESSION_IN_PROCESS, "houdini_fixed")
	_check(shm_fixed_args.size() >= 1 and shm_fixed_args[0] == "-hess=shared:fixed:1024:houdini_fixed",
		"build_session_sync_args formats Shared Memory fixed args")

	var pipe_args := sync.build_session_sync_args(HoudiniEngine.SESSION_NAMED_PIPE, "hapi")
	_check(pipe_args.size() >= 1 and pipe_args[0] == "-hess=pipe:hapi",
		"build_session_sync_args formats Named Pipe args")

	var tcp_args := sync.build_session_sync_args(HoudiniEngine.SESSION_TCP_SOCKET, "9095")
	_check(tcp_args.size() >= 1 and tcp_args[0] == "-hess=port:9095",
		"build_session_sync_args formats TCP Socket args")

	# 2. Houdini executable discovery & temp HIP path
	var exe := sync.find_houdini_executable()
	_check(not exe.is_empty() and FileAccess.file_exists(exe),
		"find_houdini_executable locates installed Houdini GUI binary: " + exe)

	var temp_hip := sync.get_temp_hip_path("p03_offline")
	_check(temp_hip.ends_with(".hip") or temp_hip.ends_with(".hiplc") or temp_hip.ends_with(".hipnc"),
		"get_temp_hip_path builds valid HIP file path")

	# 3. HoudiniEditorMenu module contract & Pause toggle
	var menu_mod := HoudiniEditorMenu.new()
	_check(menu_mod.get_module_id() == "houdini_editor_menu", "HoudiniEditorMenu exposes stable module ID")
	var paused_1 := menu_mod.toggle_pause_cooking()
	_check(paused_1 == true and HoudiniEngine.get_singleton().is_cooking_paused() == true,
		"HoudiniEditorMenu.toggle_pause_cooking pauses cooking")
	var paused_2 := menu_mod.toggle_pause_cooking()
	_check(paused_2 == false and HoudiniEngine.get_singleton().is_cooking_paused() == false,
		"HoudiniEditorMenu.toggle_pause_cooking resumes cooking")

	# Restore default SHM settings for live tests
	sync.configure_shared_memory(256, true)


func _run_live_tests() -> void:
	var api := HoudiniEngine.get_singleton()
	var sync := HoudiniSessionSync.new()
	var host := Node.new()
	root.add_child(host)

	# 1. Named Pipe session: Save HIP -> verify file -> Load HIP
	if not api.is_session_active():
		api.start_session(HoudiniEngine.SESSION_NAMED_PIPE, "hapi")
	_check(api.is_session_active(), "Live Named Pipe session started")

	var st := sync.get_session_status()
	_check(bool(st.get("active", false)) and str(st.get("connection_data", "")) == "hapi",
		"get_session_status reports active Named Pipe session")
	_check(not str(st.get("license", "")).is_empty() and str(st.get("license", "")) != "Inactive",
		"get_session_status reports active Houdini license: " + str(st.get("license", "")))

	var box := HoudiniAssetNode.new()
	box.op_name = "Sop/box"
	await _await_task(host, box.instantiate())
	_check(box.get_id() >= 0, "Instantiated Sop/box before Save HIP")

	var hip_path := sync.get_temp_hip_path("houdini_p03_live")
	var save_ok = await _await_task(host, sync.save_hip_file(hip_path, false))
	_check(bool(save_ok), "save_hip_file task succeeded")
	_check(FileAccess.file_exists(hip_path), "Saved HIP file exists on disk")
	if FileAccess.file_exists(hip_path):
		var f := FileAccess.open(hip_path, FileAccess.READ)
		_check(f != null and f.get_length() > 0, "Saved HIP file is non-empty (%d bytes)" % (f.get_length() if f else 0))
		if f:
			f.close()

	var load_ok = await _await_task(host, sync.load_hip_file(hip_path, true))
	_check(bool(load_ok), "load_hip_file round-trip succeeded")

	# 2. SessionSyncInfo get/set + Timeline time get/set
	var set_sync_ok = await _await_task(host, sync.set_session_sync_info(true, false))
	_check(bool(set_sync_ok), "set_session_sync_info(true, false) succeeded")
	var sync_info = await _await_task(host, sync.get_session_sync_info())
	_check(sync_info is Dictionary and bool(sync_info.get("ok", false)) and bool(sync_info.get("cook_using_houdini_time", false)) == true,
		"get_session_sync_info round-tripped cook_using_houdini_time=true")

	var set_time_ok = await _await_task(host, sync.set_time(2.5))
	_check(bool(set_time_ok), "set_time(2.5) succeeded")
	var cur_time = await _await_task(host, sync.get_time())
	_check(is_equal_approx(float(cur_time), 2.5), "get_time() round-tripped 2.5s")

	# Cleanup temp HIP file & stop Named Pipe session
	if FileAccess.file_exists(hip_path):
		DirAccess.remove_absolute(hip_path)
	api.stop_session()

	# 3. Live Shared Memory session with custom buffer size & ring mode
	sync.configure_shared_memory(256, true)
	var shm_started := api.start_session(HoudiniEngine.SESSION_IN_PROCESS, "houdini_p03_shm")
	_check(shm_started and api.is_session_active(), "Live Shared Memory session started with 256 MB ring buffer")
	var shm_st := sync.get_session_status()
	_check(int(shm_st.get("shm_buffer_size_mb", 0)) == 256 and bool(shm_st.get("shm_ring_buffer", false)) == true,
		"Shared Memory session status reports 256 MB ring buffer")

	api.stop_session()
	host.free()


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_run_offline_tests()
	await _run_live_tests()

	if _failures.is_empty():
		print("[P03SessionSyncTest] ALL PASSED")
		quit(0)
	else:
		printerr("[P03SessionSyncTest] FAILED (%d): %s" % [_failures.size(), str(_failures)])
		quit(1)
