@tool
class_name HoudiniInspectorModule
extends HoudiniEditorModule

## Modular editor extension (P0.4) registering an EditorInspectorPlugin for [HoudiniNode3D]
## that displays a compact Cook & One-Click Bake action bar at the top of the Inspector.

var _inspector_plugin: EditorInspectorPlugin


class _HoudiniNodeInspectorPlugin extends EditorInspectorPlugin:
	func _can_handle(object: Object) -> bool:
		return object is HoudiniNode3D or object is HoudiniSyncNode3D

	func _parse_begin(object: Object) -> void:
		if object is HoudiniNode3D or object is HoudiniSyncNode3D:
			add_custom_control(HoudiniInspectorModule.build_action_bar(object))


func get_module_id() -> String:
	return "houdini_inspector_bar"


func attach(plugin: EditorPlugin, _bottom_panel: Control) -> void:
	if plugin == null:
		return
	_inspector_plugin = _HoudiniNodeInspectorPlugin.new()
	plugin.add_inspector_plugin(_inspector_plugin)


func detach(plugin: EditorPlugin, _bottom_panel: Control) -> void:
	if plugin != null and _inspector_plugin != null:
		plugin.remove_inspector_plugin(_inspector_plugin)
	_inspector_plugin = null


## Builds the Inspector quick-action bar for [param node] ([HoudiniNode3D] or [HoudiniSyncNode3D]).
## Public and stateless so both EditorInspectorPlugin and headless tests can use it directly.
static func build_action_bar(node: Node) -> Control:
	var panel := PanelContainer.new()
	panel.name = "HoudiniInspectorQuickBar"

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 6)
	margin.add_theme_constant_override("margin_right", 6)
	margin.add_theme_constant_override("margin_top", 6)
	margin.add_theme_constant_override("margin_bottom", 6)
	panel.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 4)
	margin.add_child(vbox)

	var is_sync_node := node is HoudiniSyncNode3D
	var title := Label.new()
	title.text = "Houdini Sync Actions" if is_sync_node else "Houdini Engine Actions"
	vbox.add_child(title)

	var status_label := Label.new()
	status_label.text = ""
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status_label.visible = false

	# Row 1: Cook / Sync Lifecycle
	var cook_row := HBoxContainer.new()
	if is_sync_node:
		var sync_btn := Button.new()
		sync_btn.text = "Sync Now"
		sync_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sync_btn.pressed.connect(func() -> void:
			if not is_instance_valid(node):
				return
			_set_status(status_label, "Syncing...")
			var ok: bool = await (node as HoudiniSyncNode3D).sync_now()
			_set_status(status_label, "Sync succeeded." if ok else "Sync failed.")
		)
		cook_row.add_child(sync_btn)
	else:
		var recook_btn := Button.new()
		recook_btn.text = "Recook"
		recook_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		recook_btn.pressed.connect(func() -> void:
			if not is_instance_valid(node):
				return
			_set_status(status_label, "Cooking...")
			await (node as HoudiniNode3D).cook()
			_set_status(status_label, "Cook finished.")
		)

		var reload_btn := Button.new()
		reload_btn.text = "Reload HDA"
		reload_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		reload_btn.pressed.connect(func() -> void:
			if not is_instance_valid(node):
				return
			_set_status(status_label, "Reloading HDA...")
			await (node as HoudiniNode3D).reload_asset(true)
			_set_status(status_label, "HDA reloaded.")
		)

		var reset_btn := Button.new()
		reset_btn.text = "Reset Parms"
		reset_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		reset_btn.pressed.connect(func() -> void:
			if not is_instance_valid(node):
				return
			var asset: HoudiniAssetNode = (node as HoudiniNode3D).houdini_get_asset_node()
			if asset != null and asset.get_id() >= 0:
				await HoudiniNodeUtil.await_task(node, asset.revert_all_parms_to_default())
			await (node as HoudiniNode3D).cook()
			_set_status(status_label, "Parameters reset to defaults.")
		)

		cook_row.add_child(recook_btn)
		cook_row.add_child(reload_btn)
		cook_row.add_child(reset_btn)
	vbox.add_child(cook_row)

	# Row 2: One-Click Baking
	var bake_row := HBoxContainer.new()
	var bake_scene_btn := Button.new()
	bake_scene_btn.text = "Bake Scene"
	bake_scene_btn.tooltip_text = "Duplicate Outputs into independent scene nodes"
	bake_scene_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bake_scene_btn.pressed.connect(func() -> void:
		if not is_instance_valid(node):
			return
		var res_dir: String = node.bake_folder.path_join(HoudiniBaker._safe_file_stem(node.name) + "_resources")
		var res := HoudiniBaker.bake_to_scene_nodes(node, null, int(node.bake_replace_mode), res_dir, false)
		if bool(res.get("ok", false)):
			_set_status(status_label, "Baked scene node: %s" % res["baked_root"].name)
		else:
			_set_status(status_label, "Bake failed: %s" % str(res.get("error", "")))
	)

	var bake_packed_btn := Button.new()
	bake_packed_btn.text = "Bake .tscn"
	bake_packed_btn.tooltip_text = "Pack Outputs into a standalone PackedScene (.tscn)"
	bake_packed_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bake_packed_btn.pressed.connect(func() -> void:
		if not is_instance_valid(node):
			return
		var scene_path: String = node.bake_folder.path_join(HoudiniBaker._safe_file_stem(node.name) + ".tscn")
		var res := HoudiniBaker.bake_to_packed_scene(node, scene_path, int(node.bake_replace_mode), true)
		if bool(res.get("ok", false)):
			_set_status(status_label, "Baked PackedScene: %s" % str(res.get("scene_path", "")))
		else:
			_set_status(status_label, "Bake failed: %s" % str(res.get("error", "")))
	)

	var bake_res_btn := Button.new()
	bake_res_btn.text = "Bake Res"
	bake_res_btn.tooltip_text = "Save meshes, MultiMeshes, materials, and shapes to Bake Folder"
	bake_res_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bake_res_btn.pressed.connect(func() -> void:
		if not is_instance_valid(node):
			return
		var res_dir: String = node.bake_folder.path_join(HoudiniBaker._safe_file_stem(node.name) + "_resources")
		var res := HoudiniBaker.bake_resources(node, res_dir, int(node.bake_replace_mode))
		if bool(res.get("ok", false)):
			_set_status(status_label, "Saved %d resource(s) to %s" % [int(res.get("count", 0)), res_dir])
		else:
			_set_status(status_label, "Bake failed: %s" % str(res.get("error", "")))
	)

	bake_row.add_child(bake_scene_btn)
	bake_row.add_child(bake_packed_btn)
	bake_row.add_child(bake_res_btn)
	vbox.add_child(bake_row)
	vbox.add_child(status_label)

	return panel


static func _set_status(label: Label, text: String) -> void:
	if not is_instance_valid(label):
		return
	label.text = text
	label.visible = not text.is_empty()
