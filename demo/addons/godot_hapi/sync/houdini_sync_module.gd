@tool
class_name HoudiniSyncModule
extends HoudiniEditorModule

## Modular P2.10 Sync Dock Tab (registered on [code]godot_hapi_control.gd[/code] via Seam #7).
##
## Provides:
## - Bidirectional Viewport Camera Sync (Godot 3D Editor Camera <-> Houdini SessionSync Viewport)
## - Live Houdini [code]/obj[/code] Scene Node Browser
## - One-click creation of [HoudiniNodeSync] and [HoudiniGeoSync] nodes in the edited scene

const TAB_TITLE := "Sync"

var _plugin: EditorPlugin
var _panel: Control
var _tab_root: VBoxContainer
var _vp_sync: HoudiniViewportSync = HoudiniViewportSync.new()
var _live_vp_check: CheckBox
var _vp_timer: Timer
var _status_label: Label
var _path_filter: LineEdit
var _node_tree: Tree
var _last_godot_xform: Transform3D = Transform3D.IDENTITY
var _pivot_distance: float = 10.0


func get_module_id() -> String:
	return "houdini_sync_tab"


func attach(plugin: EditorPlugin, bottom_panel: Control) -> void:
	_plugin = plugin
	_panel = bottom_panel
	if _panel == null or not _panel.has_method("register_tab"):
		return

	_tab_root = VBoxContainer.new()
	_tab_root.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tab_root.size_flags_vertical = Control.SIZE_EXPAND_FILL

	# Row 1: Viewport Camera Sync controls
	var vp_row := HBoxContainer.new()
	var push_vp_btn := Button.new()
	push_vp_btn.text = "Viewport: Godot -> Houdini"
	push_vp_btn.pressed.connect(_push_godot_viewport_to_houdini)

	var pull_vp_btn := Button.new()
	pull_vp_btn.text = "Viewport: Houdini -> Godot"
	pull_vp_btn.pressed.connect(_pull_houdini_viewport_to_godot)

	_live_vp_check = CheckBox.new()
	_live_vp_check.text = "Live Viewport Sync"
	_live_vp_check.toggled.connect(_on_live_vp_toggled)

	vp_row.add_child(push_vp_btn)
	vp_row.add_child(pull_vp_btn)
	vp_row.add_child(_live_vp_check)
	_tab_root.add_child(vp_row)

	# Row 2: Quick Sync Node Creation & Houdini Scene Browser controls
	var node_row := HBoxContainer.new()
	_path_filter = LineEdit.new()
	_path_filter.text = "/obj"
	_path_filter.placeholder_text = "Root Houdini path (e.g. /obj)"
	_path_filter.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var refresh_btn := Button.new()
	refresh_btn.text = "Refresh Nodes"
	refresh_btn.pressed.connect(_refresh_houdini_nodes)

	var profile_btn := Button.new()
	profile_btn.text = "Profile Cook"
	profile_btn.tooltip_text = "Profile Houdini node cook counts & upstream dependencies"
	profile_btn.pressed.connect(_profile_houdini_network)

	var create_node_sync_btn := Button.new()
	create_node_sync_btn.text = "+ NodeSync"
	create_node_sync_btn.pressed.connect(_create_node_sync_from_selection)

	var create_geo_sync_btn := Button.new()
	create_geo_sync_btn.text = "+ GeoSync"
	create_geo_sync_btn.pressed.connect(_create_geo_sync)

	node_row.add_child(_path_filter)
	node_row.add_child(refresh_btn)
	node_row.add_child(profile_btn)
	node_row.add_child(create_node_sync_btn)
	node_row.add_child(create_geo_sync_btn)
	_tab_root.add_child(node_row)

	# Row 3: Houdini Scene Node Tree & Profiler View
	_node_tree = Tree.new()
	_node_tree.columns = 5
	_node_tree.set_column_title(0, "Node")
	_node_tree.set_column_title(1, "Type")
	_node_tree.set_column_title(2, "Cooks")
	_node_tree.set_column_title(3, "Inputs")
	_node_tree.set_column_title(4, "Path")
	_node_tree.column_titles_visible = true
	_node_tree.hide_root = true
	_node_tree.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_node_tree.item_activated.connect(_create_node_sync_from_selection)
	_tab_root.add_child(_node_tree)

	_status_label = Label.new()
	_status_label.text = "Sync idle."
	_tab_root.add_child(_status_label)

	_vp_timer = Timer.new()
	_vp_timer.wait_time = 0.1
	_vp_timer.autostart = false
	_vp_timer.timeout.connect(_on_live_vp_tick)
	_tab_root.add_child(_vp_timer)

	_panel.call("register_tab", TAB_TITLE, _tab_root)


func detach(_plugin_ref: EditorPlugin, bottom_panel: Control) -> void:
	if bottom_panel != null and bottom_panel.has_method("unregister_tab"):
		bottom_panel.call("unregister_tab", TAB_TITLE)
	_tab_root = null
	_vp_timer = null
	_node_tree = null
	_status_label = null
	_plugin = null
	_panel = null


func _get_editor_camera() -> Camera3D:
	if _plugin == null:
		return null
	var ei := _plugin.get_editor_interface()
	if ei == null:
		return null
	var vp := ei.get_editor_viewport_3d(0)
	return vp.get_camera_3d() if vp != null else null


## Computes Houdini [code](pivot, rotation, offset)[/code] from a Godot [Camera3D] transform.
static func camera_transform_to_houdini_viewport(cam_xform: Transform3D, offset: float = 10.0) -> Dictionary:
	var rot := cam_xform.basis.orthonormalized().get_rotation_quaternion()
	var forward := -cam_xform.basis.z.normalized()
	var pivot := cam_xform.origin + forward * offset
	return {
		"position": pivot,
		"rotation": rot,
		"offset": offset,
	}


## Computes a Godot [Transform3D] for a [Camera3D] from Houdini [code]HAPI_Viewport[/code] values.
static func houdini_viewport_to_camera_transform(vp_dict: Dictionary) -> Transform3D:
	var pivot: Vector3 = vp_dict.get("position", Vector3.ZERO)
	var rot: Quaternion = vp_dict.get("rotation", Quaternion.IDENTITY)
	if rot.length_squared() < 1e-6:
		rot = Quaternion.IDENTITY
	else:
		rot = rot.normalized()
	var offset: float = float(vp_dict.get("offset", 10.0))
	var basis := Basis(rot)
	var cam_pos := pivot + basis.z * offset
	return Transform3D(basis, cam_pos)


func _push_godot_viewport_to_houdini() -> void:
	var api := HoudiniEngine.get_singleton()
	if api == null or not api.is_session_active():
		_set_status("Session is not active.")
		return
	var cam := _get_editor_camera()
	if cam == null:
		_set_status("No active 3D editor camera found.")
		return
	var vp := camera_transform_to_houdini_viewport(cam.global_transform, _pivot_distance)
	_last_godot_xform = cam.global_transform
	await HoudiniNodeUtil.await_task(_tab_root, _vp_sync.set_houdini_viewport(vp["position"], vp["rotation"], vp["offset"]))
	_set_status("Pushed Godot viewport camera to Houdini.")


func _pull_houdini_viewport_to_godot() -> void:
	var api := HoudiniEngine.get_singleton()
	if api == null or not api.is_session_active():
		_set_status("Session is not active.")
		return
	var cam := _get_editor_camera()
	if cam == null:
		_set_status("No active 3D editor camera found.")
		return
	var vp = await HoudiniNodeUtil.await_task(_tab_root, _vp_sync.get_houdini_viewport())
	if vp is Dictionary and vp.has("position"):
		var xf := houdini_viewport_to_camera_transform(vp)
		cam.global_transform = xf
		_last_godot_xform = xf
		_pivot_distance = maxf(float(vp.get("offset", _pivot_distance)), 0.1)
		_set_status("Pulled Houdini viewport camera to Godot.")
	else:
		_set_status("Failed to read Houdini viewport.")


func _on_live_vp_toggled(enabled: bool) -> void:
	if _vp_timer == null:
		return
	if enabled:
		_vp_timer.start()
		_set_status("Live Viewport Sync enabled.")
	else:
		_vp_timer.stop()
		_set_status("Live Viewport Sync disabled.")


func _on_live_vp_tick() -> void:
	var api := HoudiniEngine.get_singleton()
	if api == null or not api.is_session_active():
		return
	var cam := _get_editor_camera()
	if cam == null:
		return
	if not cam.global_transform.is_equal_approx(_last_godot_xform):
		_last_godot_xform = cam.global_transform
		var vp := camera_transform_to_houdini_viewport(cam.global_transform, _pivot_distance)
		_vp_sync.set_houdini_viewport(vp["position"], vp["rotation"], vp["offset"])


func _refresh_houdini_nodes() -> void:
	if _node_tree == null:
		return
	var api := HoudiniEngine.get_singleton()
	if api == null or not api.is_session_active():
		_set_status("Start a Houdini session first to browse nodes.")
		return
	var root_path := _path_filter.text.strip_edges()
	if root_path.is_empty():
		root_path = "/obj"
	var entries = await HoudiniNodeUtil.await_task(_tab_root, _vp_sync.list_scene_nodes(root_path, true))
	_node_tree.clear()
	var tree_root := _node_tree.create_item()
	if entries is Array:
		for e in entries:
			if not (e is Dictionary):
				continue
			var item := _node_tree.create_item(tree_root)
			item.set_text(0, str(e.get("name", "")))
			item.set_text(1, str(e.get("type", "")))
			item.set_text(2, "-")
			item.set_text(3, "-")
			item.set_text(4, str(e.get("path", "")))
			item.set_metadata(0, str(e.get("path", "")))
		_set_status("Found %d Houdini node(s) under %s." % [entries.size(), root_path])
	else:
		_set_status("No nodes found under %s." % root_path)


func _profile_houdini_network() -> void:
	if _node_tree == null:
		return
	var api := HoudiniEngine.get_singleton()
	if api == null or not api.is_session_active():
		_set_status("Start a Houdini session first to profile nodes.")
		return
	var root_path := _path_filter.text.strip_edges()
	if root_path.is_empty():
		root_path = "/obj"
	var entries = await HoudiniNodeUtil.await_task(_tab_root, _vp_sync.profile_network(root_path, true))
	_node_tree.clear()
	var tree_root := _node_tree.create_item()
	if entries is Array:
		var sorted: Array = (entries as Array).duplicate()
		sorted.sort_custom(func(a, b) -> bool:
			return int(a.get("cook_count", 0)) > int(b.get("cook_count", 0))
		)
		var max_cooks := 1
		for e in sorted:
			max_cooks = maxi(max_cooks, int(e.get("cook_count", 0)))
		for e in sorted:
			var cc := int(e.get("cook_count", 0))
			var ups: PackedInt32Array = e.get("upstream_ids", PackedInt32Array())
			var bar_len := clampi(int(round(float(cc) / float(max_cooks) * 10.0)), 0, 10)
			var bar := "#".repeat(bar_len)
			var item := _node_tree.create_item(tree_root)
			item.set_text(0, str(e.get("name", "")))
			item.set_text(1, str(e.get("type", "")))
			item.set_text(2, "%d %s" % [cc, bar])
			item.set_text(3, str(ups))
			item.set_text(4, str(e.get("path", "")))
			item.set_metadata(0, str(e.get("path", "")))
		_set_status("Profiled %d node(s) under %s (max cooks: %d)." % [sorted.size(), root_path, max_cooks])
	else:
		_set_status("No profile data under %s." % root_path)


func _create_node_sync_from_selection() -> void:
	if _plugin == null:
		return
	var root := _plugin.get_editor_interface().get_edited_scene_root()
	if root == null:
		_set_status("Open a 3D scene first.")
		return
	var target_path := "/obj/geo1"
	if _node_tree != null and _node_tree.get_selected() != null:
		var meta = _node_tree.get_selected().get_metadata(0)
		if meta is String and not meta.is_empty():
			target_path = meta
	var node := HoudiniNodeSync.new()
	node.name = "HoudiniNodeSync_" + target_path.get_file().validate_node_name()
	node.houdini_node_path = target_path
	root.add_child(node)
	node.owner = root
	_set_status("Created %s -> %s" % [node.name, target_path])


func _create_geo_sync() -> void:
	if _plugin == null:
		return
	var root := _plugin.get_editor_interface().get_edited_scene_root()
	if root == null:
		_set_status("Open a 3D scene first.")
		return
	var node := HoudiniGeoSync.new()
	node.name = "HoudiniGeoSync"
	root.add_child(node)
	node.owner = root
	_set_status("Created HoudiniGeoSync in scene.")


func _set_status(msg: String) -> void:
	if _status_label != null:
		_status_label.text = msg
