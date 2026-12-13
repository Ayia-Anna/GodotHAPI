extends SceneTree

## Tests P0.2 Enhanced parameter controls and C++ metadata/reset-all APIs:
## - Offline: ToggleChoice, MinMax/StartEnd, CodeEdit (VEX/Python), ResourcePicker,
##   KeyValueDict, RGBAMask, Angle, Dir, StringTuple, HueCircle, IconStrip,
##   Logarithmic sliders, Unit suffixes, Cook-on-Release, and Ramp canvas interactions.
## - Live Houdini: Sop/attribwrangle tag extraction (editor/editorlang/is_multiline -> CodeEdit)
##   and Sop/box revert_all_parms_to_default().

var _failures: Array[String] = []


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_failures.append(msg)
		push_error("[P02EnhancedTest] FAIL: " + msg)
	else:
		print("[P02EnhancedTest] OK: " + msg)


func _find_parm(parms: Dictionary, target_name: String) -> Dictionary:
	if parms.has(target_name) and parms[target_name] is Dictionary:
		return parms[target_name]
	for k in parms.keys():
		var entry = parms[k]
		if entry is Dictionary:
			var found := _find_parm_in_node(entry, target_name)
			if not found.is_empty():
				return found
	return {}


func _find_parm_in_node(node: Dictionary, target_name: String) -> Dictionary:
	if str(node.get("name", "")) == target_name:
		return node
	for child in node.get("children", []):
		if child is Dictionary:
			var found := _find_parm_in_node(child, target_name)
			if not found.is_empty():
				return found
	return {}


func _run_offline_tests() -> void:
	var builder := HoudiniParmUIBuilder.new()
	var host := VBoxContainer.new()
	root.add_child(host)

	var emitted: Array = []
	var ramp_emitted: Array = []
	var callbacks := {
		"on_value_changed": func(p_name: String, val: Variant, _asset: HoudiniAssetNode) -> void:
			emitted.append({"name": p_name, "value": val}),
		"on_ramp_changed": func(p_name: String, stops: Array, _asset: HoudiniAssetNode) -> void:
			ramp_emitted.append({"name": p_name, "stops": stops}),
		"cook_on_release": true,
	}

	# 1. HAPI_CHOICELISTTYPE_TOGGLE (multi-select Group / Attribute string dropdown)
	builder.add_parm_ui({
		"name": "group",
		"label": "Group",
		"type": HoudiniParmUIBuilder.HoudiniParmType.STRING,
		"size": 1,
		"visible": true,
		"choice_list_type": HoudiniParmUIBuilder.CHOICE_LIST_TOGGLE,
		"values": ["grpA"],
		"choices": [
			{"value": "grpA", "label": "Group A"},
			{"value": "grpB", "label": "Group B"},
			{"value": "grpC", "label": "Group C"},
		],
	}, host, null, callbacks)
	var toggle_ui = host.get_child(host.get_child_count() - 1)
	_check(toggle_ui is HoudiniToggleChoiceParmUI, "String TOGGLE choice builds HoudiniToggleChoiceParmUI")
	toggle_ui.toggle_choice_index(1)
	_check(not emitted.is_empty() and emitted[-1]["value"] == "grpA grpB", "ToggleChoice adds second checked token")
	toggle_ui.toggle_choice_index(0)
	_check(emitted[-1]["value"] == "grpB", "ToggleChoice removes unchecked token")

	# 2. FLOAT_MINMAX & INT_STARTEND
	builder.add_parm_ui({
		"name": "scale_range",
		"label": "Scale Range",
		"type": HoudiniParmUIBuilder.HoudiniParmType.FLOAT,
		"script_type": HoudiniParmUIBuilder.SCRIPT_TYPE_FLOAT_MINMAX,
		"size": 2,
		"visible": true,
		"min": 0.0,
		"max": 10.0,
		"has_ui_min": true,
		"has_ui_max": true,
		"ui_min": 0.0,
		"ui_max": 5.0,
		"unit": "m",
		"values": [0.5, 2.0],
	}, host, null, callbacks)
	var fmm_ui = host.get_child(host.get_child_count() - 1)
	_check(fmm_ui is HoudiniMinMaxParmUI, "FLOAT_MINMAX builds HoudiniMinMaxParmUI")
	_check(fmm_ui.min_spin.suffix == " m", "FLOAT_MINMAX applies unit suffix")
	fmm_ui.set_range(1.25, 3.5)
	_check(emitted[-1]["value"] == Vector2(1.25, 3.5), "FLOAT_MINMAX emits Vector2")

	builder.add_parm_ui({
		"name": "frame_range",
		"label": "Frame Range",
		"type": HoudiniParmUIBuilder.HoudiniParmType.INT,
		"script_type": HoudiniParmUIBuilder.SCRIPT_TYPE_INT_STARTEND,
		"size": 2,
		"visible": true,
		"min": 1,
		"max": 240,
		"values": [1, 100],
	}, host, null, callbacks)
	var imm_ui = host.get_child(host.get_child_count() - 1)
	_check(imm_ui is HoudiniMinMaxParmUI and imm_ui.is_int_range, "INT_STARTEND builds integer HoudiniMinMaxParmUI")
	imm_ui.set_range(10, 50)
	_check(emitted[-1]["value"] == Vector2i(10, 50), "INT_STARTEND emits Vector2i")

	# 3. Multiline CodeEdit (editor=1 / editorlang=vex)
	builder.add_parm_ui({
		"name": "snippet",
		"label": "VEXpression",
		"type": HoudiniParmUIBuilder.HoudiniParmType.STRING,
		"size": 1,
		"visible": true,
		"is_multiline": true,
		"editor_lang": "vex",
		"editor_lines": 8,
		"values": ["@P.y += 1.0;"],
	}, host, null, callbacks)
	var code_ui = host.get_child(host.get_child_count() - 1)
	_check(code_ui is HoudiniCodeParmUI, "Multiline editor string builds HoudiniCodeParmUI")
	_check(code_ui.code_edit.syntax_highlighter is CodeHighlighter, "CodeEdit configures VEX CodeHighlighter")
	code_ui.code_edit.text = "@Cd = set(1, 0, 0);"
	code_ui.apply_button.pressed.emit()
	_check(emitted[-1]["value"] == "@Cd = set(1, 0, 0);", "CodeEdit emits updated snippet on Apply")

	# 4. Godot Resource Picker (is_resource_ref=true)
	builder.add_parm_ui({
		"name": "mat_ref",
		"label": "Material",
		"type": HoudiniParmUIBuilder.HoudiniParmType.STRING,
		"size": 1,
		"visible": true,
		"is_resource_ref": true,
		"resource_type": "Material",
		"values": [""],
	}, host, null, callbacks)
	var res_ui = host.get_child(host.get_child_count() - 1)
	_check(res_ui is HoudiniResourceParmUI and res_ui.base_type == "Material", "Resource ref tag builds HoudiniResourceParmUI")
	res_ui.set_resource_path("res://example.tres")
	_check(emitted[-1]["value"] == "res://example.tres", "ResourceParmUI emits resource path")
	res_ui.clear_button.pressed.emit()
	_check(emitted[-1]["value"] == "", "ResourceParmUI clear resets to empty string")

	# 5. KEY_VALUE_DICT (29)
	builder.add_parm_ui({
		"name": "metadata",
		"label": "Metadata",
		"type": HoudiniParmUIBuilder.HoudiniParmType.STRING,
		"script_type": HoudiniParmUIBuilder.SCRIPT_TYPE_KEY_VALUE_DICT,
		"size": 1,
		"visible": true,
		"values": ['{"author":"houdini"}'],
	}, host, null, callbacks)
	var dict_ui = host.get_child(host.get_child_count() - 1)
	_check(dict_ui is HoudiniKeyValueDictParmUI and dict_ui.entries.size() == 1, "KEY_VALUE_DICT builds HoudiniKeyValueDictParmUI")
	dict_ui.add_entry("lod", "0")
	var parsed_dict = JSON.parse_string(str(emitted[-1]["value"]))
	_check(parsed_dict is Dictionary and parsed_dict.get("lod") == "0" and parsed_dict.get("author") == "houdini",
		"KeyValueDict emits valid JSON with added entry")

	# 6. RGBAMASK (31)
	builder.add_parm_ui({
		"name": "chan_mask",
		"label": "Channels",
		"type": HoudiniParmUIBuilder.HoudiniParmType.INT,
		"script_type": HoudiniParmUIBuilder.SCRIPT_TYPE_RGBAMASK,
		"size": 1,
		"visible": true,
		"values": [10],
	}, host, null, callbacks)
	var mask_ui = host.get_child(host.get_child_count() - 1)
	_check(mask_ui is HoudiniRGBAMaskParmUI and mask_ui.get_mask() == 10, "RGBAMASK builds HoudiniRGBAMaskParmUI with bitmask 10 (G+A)")
	mask_ui.channel_buttons[0].button_pressed = true
	_check(emitted[-1]["value"] == 11, "RGBAMASK emits updated bitmask 11 (R+G+A)")

	# 7. ANGLE (2)
	builder.add_parm_ui({
		"name": "yaw",
		"label": "Yaw",
		"type": HoudiniParmUIBuilder.HoudiniParmType.FLOAT,
		"script_type": HoudiniParmUIBuilder.SCRIPT_TYPE_ANGLE,
		"size": 1,
		"visible": true,
		"values": [45.0],
	}, host, null, callbacks)
	var angle_ui = host.get_child(host.get_child_count() - 1)
	_check(angle_ui is HoudiniAngleParmUI and angle_ui.spin_box.suffix == "°", "ANGLE builds HoudiniAngleParmUI with degree suffix")
	angle_ui.spin_box.value = 90.0
	_check(is_equal_approx(float(emitted[-1]["value"]), 90.0), "AngleParmUI emits degree value")

	# 8. DIR (18)
	builder.add_parm_ui({
		"name": "up_dir",
		"label": "Direction",
		"type": HoudiniParmUIBuilder.HoudiniParmType.FLOAT,
		"script_type": HoudiniParmUIBuilder.SCRIPT_TYPE_DIR,
		"size": 3,
		"visible": true,
		"values": [3.0, 4.0, 0.0],
	}, host, null, callbacks)
	var dir_ui = host.get_child(host.get_child_count() - 1)
	_check(dir_ui is HoudiniDirParmUI, "DIR builds HoudiniDirParmUI")
	dir_ui.normalize_current()
	var nvec: Vector3 = emitted[-1]["value"]
	_check(nvec.is_equal_approx(Vector3(0.6, 0.8, 0.0)), "DirParmUI Normalize produces unit Vector3")

	# 9. String Tuple (size > 1)
	builder.add_parm_ui({
		"name": "tags_tuple",
		"label": "Tags",
		"type": HoudiniParmUIBuilder.HoudiniParmType.STRING,
		"size": 3,
		"visible": true,
		"values": ["a", "b", "c"],
	}, host, null, callbacks)
	var stuple_ui = host.get_child(host.get_child_count() - 1)
	_check(stuple_ui is HoudiniStringTupleParmUI and stuple_ui.line_edits.size() == 3, "String size=3 builds HoudiniStringTupleParmUI")
	stuple_ui.line_edits[1].text = "beta"
	stuple_ui.line_edits[1].text_submitted.emit("beta")
	_check(emitted[-1]["value"] == PackedStringArray(["a", "beta", "c"]), "StringTuple emits PackedStringArray")

	# 10. HUECIRCLE (21)
	builder.add_parm_ui({
		"name": "hue_col",
		"label": "Hue",
		"type": HoudiniParmUIBuilder.HoudiniParmType.COLOR,
		"script_type": HoudiniParmUIBuilder.SCRIPT_TYPE_HUECIRCLE,
		"size": 3,
		"visible": true,
		"values": [1.0, 0.2, 0.3],
	}, host, null, callbacks)
	var hue_ui = host.get_child(host.get_child_count() - 1)
	_check(hue_ui is HoudiniColorParmUI and hue_ui.is_hue_circle, "HUECIRCLE builds HoudiniColorParmUI in wheel mode")
	_check(hue_ui.picker.get_picker().picker_shape == ColorPicker.SHAPE_HSV_WHEEL, "HUECIRCLE configures SHAPE_HSV_WHEEL")

	# 11. Logarithmic Float slider + Unit suffix + Cook on Release
	builder.add_parm_ui({
		"name": "density",
		"label": "Density",
		"type": HoudiniParmUIBuilder.HoudiniParmType.FLOAT,
		"size": 1,
		"visible": true,
		"min": 0.01,
		"max": 100.0,
		"has_min": true,
		"has_max": true,
		"is_logarithmic": true,
		"unit": "m",
		"values": [1.0],
	}, host, null, callbacks)
	var log_ui = host.get_child(host.get_child_count() - 1)
	_check(log_ui.slider.exp_edit == true, "Logarithmic float enables slider.exp_edit")
	_check(log_ui.spin_box.suffix == " m", "FloatParmUI applies unit suffix")
	var before_drag := emitted.size()
	log_ui.slider.drag_started.emit()
	log_ui.slider.value = 10.0
	_check(emitted.size() == before_drag, "Cook-on-Release suppresses emits while dragging slider")
	log_ui.slider.drag_ended.emit(true)
	_check(emitted.size() == before_drag + 1 and is_equal_approx(float(emitted[-1]["value"]), 10.0),
		"Cook-on-Release emits once on slider drag_ended")

	# 12. StringParmUI Cook on Release
	builder.add_parm_ui({
		"name": "note",
		"label": "Note",
		"type": HoudiniParmUIBuilder.HoudiniParmType.STRING,
		"size": 1,
		"visible": true,
		"values": ["init"],
	}, host, null, callbacks)
	var str_ui = host.get_child(host.get_child_count() - 1)
	var before_type := emitted.size()
	str_ui.line_edit.text = "typing"
	str_ui.line_edit.text_changed.emit("typing")
	_check(emitted.size() == before_type, "StringParmUI suppresses per-keystroke emit under Cook-on-Release")
	str_ui.line_edit.text_submitted.emit("typing")
	_check(emitted.size() == before_type + 1 and emitted[-1]["value"] == "typing",
		"StringParmUI emits on text_submitted")

	# 13. Ramp interactive canvas add / drag-release / remove
	builder.add_parm_ui({
		"name": "falloff",
		"label": "Falloff",
		"type": HoudiniParmUIBuilder.HoudiniParmType.MULTIPARM,
		"ramp_type": HoudiniParmUIBuilder.RAMP_TYPE_FLOAT,
		"visible": true,
		"instances": [
			[{"values": [0.0]}, {"values": [0.0]}, {"values": [1]}],
			[{"values": [1.0]}, {"values": [1.0]}, {"values": [1]}],
		],
	}, host, null, callbacks)
	var ramp_ui = host.get_child(host.get_child_count() - 1)
	_check(ramp_ui is HoudiniRampParmUI, "Float Ramp builds HoudiniRampParmUI")
	var before_ramp := ramp_emitted.size()
	ramp_ui.float_preview.stop_added.emit(0.5, 0.8)
	_check(ramp_ui.stops.size() == 3 and ramp_emitted.size() == before_ramp + 1, "Ramp canvas double-click inserts stop and emits")
	ramp_ui.float_preview.stop_dragged.emit(2, 0.6, 0.9, false)
	_check(ramp_emitted.size() == before_ramp + 1, "Ramp canvas drag suppresses emit until release")
	ramp_ui.float_preview.stop_dragged.emit(2, 0.6, 0.9, true)
	_check(ramp_emitted.size() == before_ramp + 2, "Ramp canvas release emits atomic ramp_changed")
	ramp_ui.float_preview.stop_removed.emit(2)
	_check(ramp_ui.stops.size() == 2, "Ramp canvas right-click removes stop")

	host.free()


func _await_task(host: Node, task: HoudiniTask) -> Variant:
	return await HoudiniNodeUtil.await_task(host, task)


func _run_live_tests() -> void:
	var api := HoudiniEngine.get_singleton()
	if not api.is_session_active():
		api.start_session(HoudiniEngine.SESSION_NAMED_PIPE, "hapi")
	if not api.is_session_active():
		_check(false, "Live Houdini session could not start")
		return

	var live_host := VBoxContainer.new()
	root.add_child(live_host)

	# 1. Sop/attribwrangle: verify C++ tag extraction (editor=1, editorlang=vex -> is_multiline + CodeEdit)
	var wrangle := HoudiniAssetNode.new()
	wrangle.op_name = "Sop/attribwrangle"
	await _await_task(live_host, wrangle.instantiate())
	_check(wrangle.get_id() >= 0, "Live Sop/attribwrangle instantiated")

	var w_parms: Dictionary = await _await_task(live_host, wrangle.get_parms_dict())
	var snippet_parm := _find_parm(w_parms, "snippet")
	_check(not snippet_parm.is_empty(), "Sop/attribwrangle exposes 'snippet' parameter")
	_check(bool(snippet_parm.get("is_multiline", false)), "C++ get_parms_dict extracts editor tag -> is_multiline=true on 'snippet'")
	_check(str(snippet_parm.get("editor_lang", "")) == "vex", "C++ get_parms_dict extracts editorlang='vex' on 'snippet'")

	var builder := HoudiniParmUIBuilder.new()
	builder.add_parm_ui(snippet_parm, live_host, wrangle, {})
	_check(live_host.get_child_count() == 1 and live_host.get_child(0) is HoudiniCodeParmUI,
		"Live Sop/attribwrangle 'snippet' automatically builds HoudiniCodeParmUI")

	await _await_task(live_host, wrangle.destroy_node())

	# 2. Sop/box: verify revert_all_parms_to_default()
	var box := HoudiniAssetNode.new()
	box.op_name = "Sop/box"
	await _await_task(live_host, box.instantiate())
	_check(box.get_id() >= 0, "Live Sop/box instantiated")

	await _await_task(live_host, box.set_parms_batch({
		"size": Vector3(5.0, 6.0, 7.0),
		"t": Vector3(1.0, 2.0, 3.0),
	}))

	var rev_ok: Variant = await _await_task(live_host, box.revert_all_parms_to_default())
	_check(bool(rev_ok), "revert_all_parms_to_default() succeeds on live Sop/box")

	var box_parms: Dictionary = await _await_task(live_host, box.get_parms_dict())
	var size_parm := _find_parm(box_parms, "size")
	var t_parm := _find_parm(box_parms, "t")
	var s_vals: Array = size_parm.get("values", [])
	var t_vals: Array = t_parm.get("values", [])
	_check(s_vals.size() == 3 and is_equal_approx(float(s_vals[0]), 1.0) and is_equal_approx(float(s_vals[1]), 1.0) and is_equal_approx(float(s_vals[2]), 1.0),
		"Sop/box 'size' reverted to (1, 1, 1)")
	_check(t_vals.size() == 3 and is_equal_approx(float(t_vals[0]), 0.0) and is_equal_approx(float(t_vals[1]), 0.0) and is_equal_approx(float(t_vals[2]), 0.0),
		"Sop/box 't' reverted to (0, 0, 0)")

	await _await_task(live_host, box.destroy_node())
	live_host.free()
	api.stop_session()


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_run_offline_tests()
	await _run_live_tests()

	if _failures.is_empty():
		print("[P02EnhancedTest] ALL PASSED")
		quit(0)
	else:
		printerr("[P02EnhancedTest] FAILED (%d): %s" % [_failures.size(), str(_failures)])
		quit(1)
