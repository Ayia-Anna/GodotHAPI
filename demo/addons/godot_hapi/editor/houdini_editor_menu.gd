@tool
class_name HoudiniEditorMenu
extends HoudiniEditorModule

## Modular editor extension (P0.3) adding a top-level "Project -> Tools -> GodotHAPI" submenu
## with Debug & Session Sync tools:
## - Save / Load Houdini .hip scene
## - Open current Houdini Engine scene in Houdini GUI
## - Launch Houdini Session Sync (-hess=...) and attach automatically
## - Restart / Stop Session
## - Recook All HoudiniNode3D nodes in the active scene
## - Pause Cooking / Cancel Tasks & Interrupt Cook
## - Session Info & Diagnostics dialog

const MENU_TITLE := "GodotHAPI"

enum MenuId {
	SAVE_HIP = 1,
	LOAD_HIP = 2,
	OPEN_IN_HOUDINI = 3,
	LAUNCH_SESSION_SYNC = 10,
	RESTART_SESSION = 11,
	STOP_SESSION = 12,
	RECOOK_ALL = 20,
	PAUSE_COOKING = 21,
	CANCEL_TASKS = 22,
	BAKE_SELECTED_SCENE = 25,
	BAKE_SELECTED_PACKED = 26,
	SESSION_INFO = 30,
}

var _plugin: EditorPlugin
var _bottom_panel: Control
var _popup: PopupMenu
var _selected_node: Node
var _session_sync: HoudiniSessionSync = HoudiniSessionSync.new()
var _hess_pid: int = -1


func get_module_id() -> String:
	return "houdini_editor_menu"


func get_session_sync() -> HoudiniSessionSync:
	return _session_sync


func attach(plugin: EditorPlugin, bottom_panel: Control) -> void:
	_plugin = plugin
	_bottom_panel = bottom_panel
	_popup = PopupMenu.new()
	_popup.name = "HoudiniToolsMenu"
	_build_menu_items(_popup)
	_popup.about_to_popup.connect(_sync_menu_state)
	_popup.id_pressed.connect(_on_menu_item_pressed)
	_plugin.add_tool_submenu_item(MENU_TITLE, _popup)


func detach(plugin: EditorPlugin, _bottom_panel: Control) -> void:
	if plugin != null:
		plugin.remove_tool_menu_item(MENU_TITLE)
	if is_instance_valid(_popup):
		_popup.queue_free()
	_popup = null
	_plugin = null
	_bottom_panel = null


func _build_menu_items(menu: PopupMenu) -> void:
	menu.add_item("Save Houdini Scene (.hip)...", MenuId.SAVE_HIP)
	menu.add_item("Load Houdini Scene (.hip)...", MenuId.LOAD_HIP)
	menu.add_item("Open Scene in Houdini", MenuId.OPEN_IN_HOUDINI)
	menu.add_separator()
	menu.add_item("Launch Houdini Session Sync", MenuId.LAUNCH_SESSION_SYNC)
	menu.add_item("Restart Session", MenuId.RESTART_SESSION)
	menu.add_item("Stop Session", MenuId.STOP_SESSION)
	menu.add_separator()
	menu.add_item("Recook All GodotHAPI Nodes", MenuId.RECOOK_ALL)
	menu.add_check_item("Pause Cooking", MenuId.PAUSE_COOKING)
	menu.add_item("Cancel Tasks & Interrupt Cook", MenuId.CANCEL_TASKS)
	menu.add_separator()
	menu.add_item("Bake Selected to Scene Nodes", MenuId.BAKE_SELECTED_SCENE)
	menu.add_item("Bake Selected to PackedScene (.tscn)", MenuId.BAKE_SELECTED_PACKED)
	menu.add_separator()
	menu.add_item("Session Diagnostics...", MenuId.SESSION_INFO)


func on_selection_changed(selected_node: Node) -> void:
	_selected_node = selected_node


func _sync_menu_state() -> void:
	if _popup == null:
		return
	var api := HoudiniEngine.get_singleton()
	var active := api != null and api.is_session_active()
	var paused := api != null and api.is_cooking_paused()
	var has_houdini_sel := is_instance_valid(_selected_node) and _selected_node is HoudiniNode3D

	_set_item_disabled(MenuId.SAVE_HIP, not active)
	_set_item_disabled(MenuId.LOAD_HIP, not active)
	_set_item_disabled(MenuId.OPEN_IN_HOUDINI, not active)
	_set_item_disabled(MenuId.STOP_SESSION, not active)
	_set_item_disabled(MenuId.BAKE_SELECTED_SCENE, not has_houdini_sel)
	_set_item_disabled(MenuId.BAKE_SELECTED_PACKED, not has_houdini_sel)

	var pause_idx := _popup.get_item_index(MenuId.PAUSE_COOKING)
	if pause_idx >= 0:
		_popup.set_item_checked(pause_idx, paused)


func _set_item_disabled(id: int, disabled: bool) -> void:
	var idx := _popup.get_item_index(id)
	if idx >= 0:
		_popup.set_item_disabled(idx, disabled)


func _on_menu_item_pressed(id: int) -> void:
	match id:
		MenuId.SAVE_HIP:
			_prompt_save_hip()
		MenuId.LOAD_HIP:
			_prompt_load_hip()
		MenuId.OPEN_IN_HOUDINI:
			open_scene_in_houdini()
		MenuId.LAUNCH_SESSION_SYNC:
			launch_session_sync()
		MenuId.RESTART_SESSION:
			restart_session()
		MenuId.STOP_SESSION:
			stop_session()
		MenuId.RECOOK_ALL:
			recook_all_in_edited_scene()
		MenuId.PAUSE_COOKING:
			toggle_pause_cooking()
		MenuId.CANCEL_TASKS:
			cancel_tasks()
		MenuId.BAKE_SELECTED_SCENE:
			if is_instance_valid(_selected_node) and (_selected_node is HoudiniNode3D or _selected_node is HoudiniSyncNode3D):
				var res_dir: String = _selected_node.bake_folder.path_join(HoudiniBaker._safe_file_stem(_selected_node.name) + "_resources")
				HoudiniBaker.bake_to_scene_nodes(_selected_node, null, _selected_node.bake_replace_mode, res_dir, false)
		MenuId.BAKE_SELECTED_PACKED:
			if is_instance_valid(_selected_node) and (_selected_node is HoudiniNode3D or _selected_node is HoudiniSyncNode3D):
				var scene_path: String = _selected_node.bake_folder.path_join(HoudiniBaker._safe_file_stem(_selected_node.name) + ".tscn")
				HoudiniBaker.bake_to_packed_scene(_selected_node, scene_path, _selected_node.bake_replace_mode, true)
		MenuId.SESSION_INFO:
			show_session_diagnostics()


# ─────────────────────────────────────────────
# Public Debug & Session Sync Actions
# ─────────────────────────────────────────────

func save_hip_to_path(host: Node, file_path: String, lock_nodes: bool = false) -> bool:
	var task := _session_sync.save_hip_file(file_path, lock_nodes)
	var ok = await HoudiniNodeUtil.await_task(host, task)
	return bool(ok)


func load_hip_from_path(host: Node, file_path: String, cook_on_load: bool = true) -> bool:
	var task := _session_sync.load_hip_file(file_path, cook_on_load)
	var ok = await HoudiniNodeUtil.await_task(host, task)
	return bool(ok)


func open_scene_in_houdini() -> void:
	var host := _dialog_host()
	if host == null:
		return
	var exe := _session_sync.find_houdini_executable()
	if exe.is_empty():
		HoudiniLog.get_singleton().error("session", "Could not locate Houdini executable. Check 'godot_hapi/houdini_installation_path' in Project Settings.")
		return

	var hip_path := _session_sync.get_temp_hip_path("houdini_open")
	var saved := await save_hip_to_path(host, hip_path, false)
	if not saved:
		return

	var pid := OS.create_process(exe, PackedStringArray([hip_path]))
	if pid <= 0:
		HoudiniLog.get_singleton().error("session", "Failed to launch Houdini process: " + exe)
	else:
		HoudiniLog.get_singleton().info("session", "Opened scene in Houdini (PID %d): %s" % [pid, hip_path])


func launch_session_sync(session_type: int = -1, connection_data: String = "") -> void:
	var host := _dialog_host()
	if host == null:
		return
	var exe := _session_sync.find_houdini_executable()
	if exe.is_empty():
		HoudiniLog.get_singleton().error("session", "Could not locate Houdini executable for Session Sync.")
		return

	var resolved := _resolve_connection_params(session_type, connection_data)
	var stype: int = resolved["session_type"]
	var cdata: String = resolved["connection_data"]

	var api := HoudiniEngine.get_singleton()
	if api != null and api.is_session_active():
		api.stop_session()

	var args := _session_sync.build_session_sync_args(stype, cdata)
	_hess_pid = OS.create_process(exe, args)
	if _hess_pid <= 0:
		HoudiniLog.get_singleton().error("session", "Failed to launch Houdini Session Sync: " + exe)
		return

	HoudiniLog.get_singleton().info("session", "Launched Houdini Session Sync (PID %d): %s %s" % [_hess_pid, exe, " ".join(args)])

	# Poll briefly so Houdini has time to open its Session Sync listener before attaching.
	var tree := host.get_tree()
	if tree == null or api == null:
		return
	var attached := false
	for _attempt in range(25):
		await tree.create_timer(0.6).timeout
		if api.start_session(stype, cdata):
			attached = true
			break

	if attached:
		await HoudiniNodeUtil.await_task(host, _session_sync.set_session_sync_enabled(true))
		if _bottom_panel != null and _bottom_panel.has_method("_update_session_status"):
			_bottom_panel._update_session_status()
		HoudiniLog.get_singleton().info("session", "Attached to Houdini Session Sync.")
	else:
		HoudiniLog.get_singleton().warning("session", "Houdini Session Sync launched, but connection timed out. Click 'Start Session' once Houdini finishes loading.")


func restart_session() -> void:
	var api := HoudiniEngine.get_singleton()
	if api == null:
		return
	var resolved := _resolve_connection_params(-1, "")
	api.stop_session()
	api.start_session(resolved["session_type"], resolved["connection_data"])
	if _bottom_panel != null and _bottom_panel.has_method("_update_session_status"):
		_bottom_panel._update_session_status()


func stop_session() -> void:
	var api := HoudiniEngine.get_singleton()
	if api == null:
		return
	api.stop_session()
	if _bottom_panel != null and _bottom_panel.has_method("_update_session_status"):
		_bottom_panel._update_session_status()


func recook_all_in_edited_scene() -> int:
	if _plugin == null:
		return 0
	var root := _plugin.get_editor_interface().get_edited_scene_root()
	return await recook_all_in_tree(root)


func recook_all_in_tree(root: Node) -> int:
	if root == null:
		return 0
	var targets: Array[Node] = []
	_collect_houdini_nodes(root, targets)
	var cooked := 0
	for n in targets:
		if is_instance_valid(n):
			if n.has_method("cook"):
				await n.cook()
				cooked += 1
			elif n.has_method("sync_now"):
				await n.sync_now()
				cooked += 1
	HoudiniLog.get_singleton().info("session", "Recooked %d GodotHAPI node(s)." % cooked)
	return cooked


func toggle_pause_cooking() -> bool:
	var api := HoudiniEngine.get_singleton()
	if api == null:
		return false
	var next_paused := not api.is_cooking_paused()
	api.set_cooking_paused(next_paused)
	HoudiniLog.get_singleton().info("session", "Houdini cooking %s." % ("PAUSED" if next_paused else "RESUMED"))
	return next_paused


func cancel_tasks() -> int:
	var api := HoudiniEngine.get_singleton()
	if api == null:
		return 0
	var count := api.cancel_pending_tasks()
	api.interrupt_cook()
	HoudiniLog.get_singleton().info("session", "Cancelled %d pending task(s) and requested cook interrupt." % count)
	return count


func show_session_diagnostics() -> void:
	var host := _dialog_host()
	if host == null:
		return
	var st := _session_sync.get_session_status()
	var type_name := _session_type_label(int(st.get("session_type", -1)))
	var lines := PackedStringArray([
		"Session Active: %s" % ("Yes" if bool(st.get("active", false)) else "No"),
		"Session Type: %s" % type_name,
		"Connection Data: %s" % str(st.get("connection_data", "")),
		"Server Ownership: %s" % ("Owned by Godot" if bool(st.get("owns_server", false)) else "External / Session Sync"),
		"License: %s" % str(st.get("license", "Inactive")),
		"Shared Memory Buffer: %d MB (%s)" % [
			int(st.get("shm_buffer_size_mb", 500)),
			"Ring Buffer" if bool(st.get("shm_ring_buffer", true)) else "Fixed Buffer",
		],
		"Houdini Path: %s" % str(st.get("houdini_path", "")),
		"Houdini Executable: %s" % _session_sync.find_houdini_executable(),
	])
	var dlg := AcceptDialog.new()
	dlg.title = "GodotHAPI Session Diagnostics"
	dlg.dialog_text = "\n".join(lines)
	dlg.confirmed.connect(dlg.queue_free)
	dlg.canceled.connect(dlg.queue_free)
	host.add_child(dlg)
	dlg.popup_centered()


# ─────────────────────────────────────────────
# Internal Helpers
# ─────────────────────────────────────────────

func _prompt_save_hip() -> void:
	var host := _dialog_host()
	if host == null:
		return
	var ext := _session_sync.get_recommended_hip_extension()
	var dlg := FileDialog.new()
	dlg.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	dlg.access = FileDialog.ACCESS_FILESYSTEM
	dlg.title = "Save Houdini Debug Scene"
	dlg.current_file = "houdini_scene" + ext
	dlg.add_filter("*.hip, *.hiplc, *.hipnc ; Houdini Scene Files")
	dlg.file_selected.connect(func(path: String) -> void:
		await save_hip_to_path(host, path, false)
		dlg.queue_free()
	)
	dlg.canceled.connect(dlg.queue_free)
	host.add_child(dlg)
	dlg.popup_centered_ratio(0.6)


func _prompt_load_hip() -> void:
	var host := _dialog_host()
	if host == null:
		return
	var dlg := FileDialog.new()
	dlg.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	dlg.access = FileDialog.ACCESS_FILESYSTEM
	dlg.title = "Load Houdini Scene into Active Session"
	dlg.add_filter("*.hip, *.hiplc, *.hipnc ; Houdini Scene Files")
	dlg.file_selected.connect(func(path: String) -> void:
		await load_hip_from_path(host, path, true)
		dlg.queue_free()
	)
	dlg.canceled.connect(dlg.queue_free)
	host.add_child(dlg)
	dlg.popup_centered_ratio(0.6)


func _dialog_host() -> Node:
	if is_instance_valid(_bottom_panel):
		return _bottom_panel
	if is_instance_valid(_plugin):
		return _plugin.get_editor_interface().get_base_control()
	return null


func _resolve_connection_params(session_type: int, connection_data: String) -> Dictionary:
	var stype := session_type
	var cdata := connection_data
	if stype < 0 and is_instance_valid(_bottom_panel) and "connection_type" in _bottom_panel:
		var opt: OptionButton = _bottom_panel.connection_type
		if opt != null and opt.selected >= 0:
			stype = opt.get_selected_id()
	if cdata.is_empty() and is_instance_valid(_bottom_panel) and "connection_data" in _bottom_panel:
		var te: TextEdit = _bottom_panel.connection_data
		if te != null:
			cdata = te.text.strip_edges()
	if stype < 0:
		stype = HoudiniEngine.SESSION_NAMED_PIPE
	if cdata.is_empty():
		cdata = "9090" if stype == HoudiniEngine.SESSION_TCP_SOCKET else "hapi"
	return {"session_type": stype, "connection_data": cdata}


func _collect_houdini_nodes(node: Node, out: Array[Node]) -> void:
	if node == null:
		return
	if node is HoudiniNode3D or node is HoudiniSyncNode3D:
		out.append(node)
	for child in node.get_children():
		_collect_houdini_nodes(child, out)


static func _session_type_label(session_type: int) -> String:
	match session_type:
		HoudiniEngine.SESSION_IN_PROCESS:
			return "Shared Memory"
		HoudiniEngine.SESSION_NAMED_PIPE:
			return "Named Pipe"
		HoudiniEngine.SESSION_TCP_SOCKET:
			return "TCP Socket"
	return "Unknown (%d)" % session_type
