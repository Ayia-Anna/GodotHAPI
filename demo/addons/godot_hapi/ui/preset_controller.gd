@tool
class_name HoudiniPresetController
extends RefCounted

## Manages loading, saving, creating, and listing [HoudiniHDAPreset] resources for the bottom panel.
##
## Extracted from [code]hda_tab.gd[/code] to isolate preset persistence from parameter UI and
## selection orchestration.

const PRESET_DIR := "res://godot_hapi/presets/"


static func get_preset_res_path(tool_node: Node) -> String:
	if not is_instance_valid(tool_node) or not tool_node.has_method("houdini_get_asset_name"):
		return ""
	var asset_name: String = str(tool_node.houdini_get_asset_name())
	if asset_name.begins_with("Sop/"):
		asset_name = asset_name.split("/")[1]
	return PRESET_DIR + asset_name + ".tres"


static func update_dropdown(dropdown: OptionButton, tool_node: Node) -> void:
	if dropdown == null:
		return

	if is_instance_valid(tool_node) and tool_node.has_method("houdini_get_asset_name"):
		var res_path := get_preset_res_path(tool_node)
		dropdown.clear()
		dropdown.add_item("Select Preset")
		dropdown.set_item_disabled(0, true)

		if not res_path.is_empty() and ResourceLoader.exists(res_path):
			var presets_res := ResourceLoader.load(res_path)
			if presets_res is HoudiniHDAPreset and presets_res.presets is Dictionary:
				for preset_name in presets_res.presets.keys():
					dropdown.add_item(str(preset_name))
			else:
				HoudiniLog.get_singleton().warning("ui", "No valid HoudiniHDAPreset at " + res_path)
	else:
		dropdown.clear()
		dropdown.add_item("No Asset Selected")
		dropdown.set_item_disabled(0, true)


static func select_in_dropdown(dropdown: OptionButton, preset_name: String) -> void:
	if dropdown == null:
		return
	for i in range(dropdown.get_item_count()):
		if dropdown.get_item_text(i) == preset_name:
			dropdown.select(i)
			break


static func create_preset(host: Node, asset_node: HoudiniAssetNode, tool_node: Node, preset_name: String) -> bool:
	if asset_node == null or not is_instance_valid(tool_node) or not tool_node.has_method("houdini_get_asset_name"):
		push_error("[GodotHAPI]: Invalid houdini_asset_node or houdini_tool_node. Cannot create preset.")
		return false

	var preset = await HoudiniNodeUtil.await_task(host, asset_node.get_preset())
	if not preset:
		push_error("[GodotHAPI]: Failed to retrieve parms from Houdini - Perhaps the node is not instantiated correctly?")
		return false

	var res_path := get_preset_res_path(tool_node)
	var dir := DirAccess.open("res://")
	var asset_dir := res_path.get_base_dir()
	if not asset_dir.is_empty() and not DirAccess.dir_exists_absolute(asset_dir) and dir != null:
		dir.make_dir_recursive(asset_dir)

	var presets_res: HoudiniHDAPreset
	if ResourceLoader.exists(res_path):
		var loaded := ResourceLoader.load(res_path)
		if loaded is HoudiniHDAPreset:
			presets_res = loaded
			if preset_name in presets_res.presets.keys():
				push_error("[GodotHAPI]: Preset with this name already exists, aborting. Select the preset and save instead, or give a different name!")
				return false
		else:
			push_error("[GodotHAPI]: Failed to save preset. A file exists at the path, but it's not of type HoudiniHDAPreset")
			return false
	else:
		presets_res = HoudiniHDAPreset.new()
		presets_res.presets = {}

	presets_res.presets[preset_name] = preset
	var error := ResourceSaver.save(presets_res, res_path)
	if error != OK:
		push_error("[GodotHAPI]: Failed to save preset. Error code: %d" % error)
		return false

	HoudiniLog.get_singleton().info("ui", "Preset '%s' created successfully" % preset_name)
	return true


static func load_selected_preset(host: Node, asset_node: HoudiniAssetNode, tool_node: Node, dropdown: OptionButton) -> String:
	if asset_node == null or not is_instance_valid(tool_node) or not tool_node.has_method("houdini_get_asset_name"):
		push_error("[GodotHAPI]: Invalid houdini_asset_node or houdini_tool_node. Cannot load preset.")
		return ""

	var selected_index := dropdown.get_selected()
	if selected_index <= 0:
		push_error("[GodotHAPI]: No valid preset selected")
		return ""

	var preset_name := dropdown.get_item_text(selected_index)
	var res_path := get_preset_res_path(tool_node)
	if not ResourceLoader.exists(res_path):
		push_error("[GodotHAPI]: No preset resource found at " + res_path)
		return ""

	var presets_res := ResourceLoader.load(res_path)
	if not (presets_res is HoudiniHDAPreset and presets_res.presets is Dictionary):
		push_error("[GodotHAPI]: Failed to load preset. Resource at %s is not a valid HoudiniHDAPreset" % res_path)
		return ""

	if not preset_name in presets_res.presets:
		push_error("[GodotHAPI]: Selected preset '%s' not found in resource" % preset_name)
		return ""

	await HoudiniNodeUtil.await_task(host, asset_node.set_preset(presets_res.presets[preset_name]))
	HoudiniLog.get_singleton().info("ui", "Loaded preset: " + preset_name)
	return preset_name


static func save_selected_preset(host: Node, asset_node: HoudiniAssetNode, tool_node: Node, dropdown: OptionButton) -> String:
	if asset_node == null or not is_instance_valid(tool_node) or not tool_node.has_method("houdini_get_asset_name"):
		push_error("[GodotHAPI]: Invalid houdini_asset_node or houdini_tool_node. Cannot save preset.")
		return ""

	var selected_index := dropdown.get_selected()
	if selected_index <= 0:
		push_error("[GodotHAPI]: No valid preset selected")
		return ""

	var preset_name := dropdown.get_item_text(selected_index)
	var res_path := get_preset_res_path(tool_node)
	var preset = await HoudiniNodeUtil.await_task(host, asset_node.get_preset())
	if not preset:
		push_error("[GodotHAPI]: Failed to retrieve parms from Houdini - Perhaps the node is not instantiated correctly?")
		return ""

	if not ResourceLoader.exists(res_path):
		push_error("[GodotHAPI]: No preset resource found at " + res_path)
		return ""

	var presets_res := ResourceLoader.load(res_path)
	if not (presets_res is HoudiniHDAPreset and presets_res.presets is Dictionary):
		push_error("[GodotHAPI]: Failed to save preset. Resource at %s is not a valid HoudiniHDAPreset" % res_path)
		return ""

	if not preset_name in presets_res.presets:
		push_error("[GodotHAPI]: Selected preset '%s' not found in resource" % preset_name)
		return ""

	presets_res.presets[preset_name] = preset
	var error := ResourceSaver.save(presets_res, res_path)
	if error != OK:
		push_error("[GodotHAPI]: Failed to save preset '%s'. Error code: %d" % [preset_name, error])
		return ""

	HoudiniLog.get_singleton().info("ui", "Preset '%s' saved successfully" % preset_name)
	return preset_name
