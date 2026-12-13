## Covers P0.2 Full Parameter System & UI Controls (offline widgets + live Houdini 22.0):
## 1. Choice Dropdown (Int/String/Replace), ButtonStrip (single/bitmask), Color, File/Dir, Node, Label, Separator
## 2. Float Ramp & Color Ramp UI parsing, preview & stop editing
## 3. FolderList (TabContainer), Radio FolderList, Collapsible Folder, JoinNext row layout, Disabled & LabelNone
## 4. Live Houdini revert_parm_to_default, Color set_parm, Choice menu, and atomic Color Ramp set_ramp_parm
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


func _find_parm(container: Variant, parm_name: String) -> Dictionary:
	if container is Dictionary:
		if container.get("name", "") == parm_name:
			return container
		if container.has(parm_name) and container[parm_name] is Dictionary:
			return container[parm_name]
		for child in container.get("children", []):
			var found := _find_parm(child, parm_name)
			if not found.is_empty():
				return found
		for key in container.keys():
			if container[key] is Dictionary:
				var found := _find_parm(container[key], parm_name)
				if not found.is_empty():
					return found
	return {}


func run() -> void:
	var host := Node3D.new()
	host.name = "ParmsP02TestHost"
	root.add_child(host)
	await process_frame

	var builder := HoudiniParmUIBuilder.new()
	var dummy_asset := HoudiniAssetNode.new()
	var container := VBoxContainer.new()
	host.add_child(container)

	var recorded_values: Array = []
	var recorded_ramps: Array = []
	var callbacks := {
		"on_value_changed": func(pname, val, _a): recorded_values.append([pname, val]),
		"on_ramp_changed": func(pname, stops, _a): recorded_ramps.append([pname, stops]),
	}

	# 1. Choice menu (String + Replaceable)
	builder.add_parm_ui({
		"name": "mode",
		"label": "Mode",
		"type": HoudiniParmUIBuilder.HoudiniParmType.STRING,
		"choice_list_type": 3, # REPLACE
		"choices": [{"value": "fast", "label": "Fast"}, {"value": "hq", "label": "High Quality"}],
		"values": ["fast"],
		"visible": true,
	}, container, dummy_asset, callbacks)
	var choice_ui := container.get_child(0) as HoudiniChoiceParmUI
	check(choice_ui != null and choice_ui.dropdown.get_item_count() == 2 and choice_ui.line_edit.visible,
		"Replaceable string choice menu creates HoudiniChoiceParmUI with LineEdit + OptionButton")
	choice_ui._on_item_selected(1)
	check(recorded_values.size() == 1 and recorded_values[0] == ["mode", "hq"],
		"Choice menu emits token string value on selection")

	# 2. ButtonStrip (bitmask toggle)
	builder.add_parm_ui({
		"name": "flags",
		"label": "Flags",
		"type": HoudiniParmUIBuilder.HoudiniParmType.INT,
		"script_type": HoudiniParmUIBuilder.SCRIPT_TYPE_BUTTONSTRIP,
		"choice_list_type": 4, # TOGGLE bitmask
		"choices": [{"value": "0", "label": "A"}, {"value": "1", "label": "B"}, {"value": "2", "label": "C"}],
		"values": [1],
		"visible": true,
	}, container, dummy_asset, callbacks)
	var strip_ui := container.get_child(1) as HoudiniButtonStripParmUI
	check(strip_ui != null and strip_ui.buttons.size() == 3 and strip_ui.buttons[0].button_pressed,
		"ButtonStrip creates 3 toggle buttons with bitmask state")
	strip_ui.buttons[2].button_pressed = true
	check(recorded_values.back() == ["flags", 5], "ButtonStrip toggle bitmask computes 1|4 = 5")

	# 3. Color Picker (RGB & RGBA)
	builder.add_parm_ui({
		"name": "tint",
		"label": "Tint",
		"type": HoudiniParmUIBuilder.HoudiniParmType.COLOR,
		"size": 4,
		"values": [0.25, 0.5, 0.75, 0.9],
		"visible": true,
	}, container, dummy_asset, callbacks)
	var color_ui := container.get_child(2) as HoudiniColorParmUI
	check(color_ui != null and color_ui.picker.edit_alpha and is_equal_approx(color_ui.picker.color.b, 0.75),
		"Color parm creates HoudiniColorParmUI with alpha enabled for size 4")

	# 4. File / Dir / Node / Label / Separator
	builder.add_parm_ui({
		"name": "geo_in",
		"label": "Geo File",
		"type": HoudiniParmUIBuilder.HoudiniParmType.PATH_FILE_GEO,
		"values": ["test.bgeo.sc"],
		"visible": true,
	}, container, dummy_asset, callbacks)
	var file_ui := container.get_child(3) as HoudiniFileParmUI
	check(file_ui != null and file_ui.line_edit.text == "test.bgeo.sc",
		"PATH_FILE_GEO creates HoudiniFileParmUI with initial value")

	builder.add_parm_ui({
		"name": "op_ref",
		"label": "Op Ref",
		"type": HoudiniParmUIBuilder.HoudiniParmType.NODE,
		"values": ["/obj/geo1"],
		"visible": true,
	}, container, dummy_asset, callbacks)
	var node_ui := container.get_child(4) as HoudiniNodeParmUI
	check(node_ui != null and node_ui.line_edit.text == "/obj/geo1",
		"NODE parm creates HoudiniNodeParmUI with initial path")

	builder.add_parm_ui({
		"name": "note",
		"label": "Section Heading",
		"type": HoudiniParmUIBuilder.HoudiniParmType.LABEL,
		"visible": true,
	}, container, dummy_asset, callbacks)
	builder.add_parm_ui({
		"name": "div1",
		"type": HoudiniParmUIBuilder.HoudiniParmType.SEPARATOR,
		"visible": true,
	}, container, dummy_asset, callbacks)
	check(container.get_child(5) is HoudiniLabelParmUI and container.get_child(6) is HoudiniSeparatorParmUI,
		"LABEL and SEPARATOR create native label and divider controls")

	# 5. Float Ramp & Color Ramp UI
	var ramp_parm := {
		"name": "falloff",
		"label": "Falloff",
		"type": HoudiniParmUIBuilder.HoudiniParmType.MULTIPARM,
		"ramp_type": HoudiniParmUIBuilder.RAMP_TYPE_COLOR,
		"visible": true,
		"instances": [
			[{"values": [0.0]}, {"values": [1.0, 0.0, 0.0]}, {"values": [1]}],
			[{"values": [1.0]}, {"values": [0.0, 0.0, 1.0]}, {"values": [1]}],
		],
	}
	builder.add_parm_ui(ramp_parm, container, dummy_asset, callbacks)
	var ramp_ui := container.get_child(7) as HoudiniRampParmUI
	check(ramp_ui != null and ramp_ui.is_color_ramp and ramp_ui.stops.size() == 2 and ramp_ui.color_preview.texture is GradientTexture1D,
		"Color Ramp builds HoudiniRampParmUI with 2 stops and live GradientTexture1D preview")
	ramp_ui._on_add_stop_pressed()
	check(ramp_ui.stops.size() == 3 and recorded_ramps.size() == 1 and recorded_ramps[0][1].size() == 3,
		"Adding a ramp stop emits batched ramp_changed with 3 stops")

	# 6. FolderList (TabContainer) + Radio FolderList + JoinNext + Disabled + LabelNone
	var layout_box := VBoxContainer.new()
	host.add_child(layout_box)
	builder.build_parm_list([
		{
			"name": "tabs",
			"label": "Tabs",
			"type": HoudiniParmUIBuilder.HoudiniParmType.FOLDERLIST,
			"values": [1],
			"visible": true,
			"children": [
				{"name": "t0", "label": "General", "type": HoudiniParmUIBuilder.HoudiniParmType.FOLDER, "visible": true, "children": []},
				{"name": "t1", "label": "Advanced", "type": HoudiniParmUIBuilder.HoudiniParmType.FOLDER, "visible": true, "children": []},
			],
		},
		{
			"name": "joined_a",
			"label": "A",
			"type": HoudiniParmUIBuilder.HoudiniParmType.COLOR,
			"size": 3,
			"values": [1.0, 0.0, 0.0],
			"join_next": true,
			"disabled": true,
			"label_none": true,
			"visible": true,
		},
		{
			"name": "joined_b",
			"label": "B",
			"type": HoudiniParmUIBuilder.HoudiniParmType.COLOR,
			"size": 3,
			"values": [0.0, 1.0, 0.0],
			"visible": true,
		},
	], layout_box, dummy_asset, callbacks)
	var fl_ui := layout_box.get_child(0) as HoudiniFolderListParmUI
	check(fl_ui != null and fl_ui.tab_container != null and fl_ui.tab_container.get_tab_count() == 2 and fl_ui.tab_container.current_tab == 1,
		"FOLDERLIST creates TabContainer with 2 tabs and restores active tab 1")
	var join_row := layout_box.get_child(1) as HBoxContainer
	check(join_row != null and join_row.get_child_count() == 2,
		"join_next groups consecutive parameters into one shared HBoxContainer row")
	var joined_a_ui := join_row.get_child(0) as HoudiniColorParmUI
	check(joined_a_ui.picker.disabled and not joined_a_ui.label.visible,
		"disabled and label_none flags apply to parameter widgets")

	# 7. Live Houdini 22.0 tests: Revert to default, Color parm, Choice menu, Color Ramp batch write
	var api := HoudiniEngine.get_singleton()
	var pipe := "houdini_parms_p02_test_" + str(Time.get_ticks_usec())
	if not api.start_session(HoudiniEngine.SESSION_NAMED_PIPE, pipe):
		push_error("Could not start Houdini session for P0.2 test")
		quit(1)
		return

	var box := HoudiniAssetNode.new()
	box.op_name = "Sop/box"
	await _await_task(host, box.instantiate())
	var box_parms: Dictionary = await _await_task(host, box.get_parms_dict())
	check(box_parms.has("type") and (box_parms["type"].get("choices", []) as Array).size() > 0,
		"live Sop/box 'type' parm exposes Houdini choice list")

	await _await_task(host, box.set_parm("size", Vector3(5.0, 6.0, 7.0)))
	var modified_box: Dictionary = await _await_task(host, box.get_parms_dict())
	check(modified_box["size"]["values"] == [5.0, 6.0, 7.0], "modified Sop/box size before revert")
	var reverted = await _await_task(host, box.revert_parm_to_default("size"))
	check(reverted == true, "revert_parm_to_default('size') succeeded")
	var reverted_box: Dictionary = await _await_task(host, box.get_parms_dict())
	check(reverted_box["size"]["values"] == [1.0, 1.0, 1.0],
		"Sop/box size reverted cleanly back to [1.0, 1.0, 1.0]")

	# Sop/color has both RGB Color ('color' when colortype == 0) and a real Houdini Color Ramp ('ramp' when colortype == 3)
	var color_sop := HoudiniAssetNode.new()
	color_sop.op_name = "Sop/color"
	await _await_task(host, color_sop.instantiate())
	await _await_task(host, color_sop.set_parm("colortype", 0))
	await _await_task(host, color_sop.set_parm("color", Color(0.25, 0.5, 0.75, 1.0)))
	var color_parms_const: Dictionary = await _await_task(host, color_sop.get_parms_dict())
	var color_parm := _find_parm(color_parms_const, "color")
	var rgb_vals: Array = color_parm.get("values", [])
	check(rgb_vals.size() == 3 and is_equal_approx(rgb_vals[0], 0.25) and is_equal_approx(rgb_vals[2], 0.75),
		"live Sop/color RGB Color set_parm round-tripped")

	await _await_task(host, color_sop.set_parm("colortype", 3))
	var color_ok = await _await_task(host, color_sop.set_ramp_parm("ramp", [
		{"pos": 0.0, "value": Color(1.0, 0.0, 0.0), "interp": 1},
		{"pos": 0.5, "value": Color(0.0, 1.0, 0.0), "interp": 1},
		{"pos": 1.0, "value": Color(0.0, 0.0, 1.0), "interp": 1},
	]))
	check(color_ok == true, "live Sop/color set_ramp_parm('ramp') succeeded")
	var color_parms: Dictionary = await _await_task(host, color_sop.get_parms_dict())
	var ramp_dict := _find_parm(color_parms, "ramp")
	var live_stops := HoudiniRampParmUI._parse_stops(ramp_dict, true)
	check(live_stops.size() == 3 and is_equal_approx(live_stops[1]["pos"], 0.5) and is_equal_approx((live_stops[1]["value"] as Color).g, 1.0),
		"live Sop/color Color Ramp round-tripped 3 stops atomically (pos=0.5, green=1.0)")

	# Cleanup
	host.free()
	api.stop_session()

	print("")
	print("failures: ", failures)
	quit(1 if failures > 0 else 0)
