@tool
extends Control

## Re-exported for backwards compatibility with scripts referencing the tab's enum.
const HoudiniParmType := HoudiniParmUIBuilder.HoudiniParmType
const PARM_UI_SCENES := HoudiniParmUIBuilder.PARM_UI_SCENES

var houdini_tool_node: Node
## The HDA the preset controls act on: the first one the node puts in the panel. A node
## showing several still has one set of preset buttons, and they belong to the first.
var houdini_asset_node: HoudiniAssetNode
var input_nodes: Array = []
var _rebuild_generation := 0
## Whether a cook started from this panel is still running. Recook is disabled meanwhile, so
## a second cook cannot be fired into a node that is already cooking.
var _cooking: bool = false
## Which asset sections the user has open, keyed by label. Kept here rather than on the node
## because it is the user's choice about this panel, not part of what the node cooks.
var _open_sections: Dictionary = {}
var new_preset_name_diag: ConfirmationDialog
var new_preset_name_line_edit: LineEdit

## Modular panel helpers (parameter widgets, preset persistence, task queue view).
var parm_builder := HoudiniParmUIBuilder.new()
var task_queue_view := HoudiniTaskQueueView.new()

@onready var settings_vbox: VBoxContainer = $HSplitContainer2/Settings/PanelContainer/VBoxContainer
@onready var auto_recook_toggle: CheckButton = $HSplitContainer2/Settings/PanelContainer/VBoxContainer/VBoxContainer/CheckButton
@onready var auto_start_session_toggle: CheckButton = $HSplitContainer2/Settings/PanelContainer/VBoxContainer/HBoxContainer2/CheckButton
@onready var asset_picker_button: Button = $HSplitContainer2/Settings/PanelContainer/VBoxContainer/AssetPickerButton
@onready var recook_button: Button = $HSplitContainer2/Settings/PanelContainer/VBoxContainer/ButtonRecook

var load_file_row: HBoxContainer
var load_hda_file_button: Button
var load_expanded_hda_button: Button
var load_bgeo_button: Button
var reload_hda_button: Button
var pause_cooking_toggle: CheckButton
var cook_on_release_toggle: CheckButton
var cancel_tasks_button: Button
var reset_all_parms_button: Button
@onready var load_preset_button: Button = $HSplitContainer2/Settings/PanelContainer/VBoxContainer/MarginContainer/PanelContainer/VBoxContainer/HBoxContainer3/LoadPresetButton
@onready var save_preset_button: Button = $HSplitContainer2/Settings/PanelContainer/VBoxContainer/MarginContainer/PanelContainer/VBoxContainer/HBoxContainer3/SavePresetButton
@onready var new_preset_button: Button = $HSplitContainer2/Settings/PanelContainer/VBoxContainer/MarginContainer/PanelContainer/VBoxContainer/HBoxContainer3/NewPresetButton
@onready var preset_dropdown: OptionButton = $HSplitContainer2/Settings/PanelContainer/VBoxContainer/MarginContainer/PanelContainer/VBoxContainer/HBoxContainer/PresetDropdownOptionButton
@onready var parm_vbox = $HSplitContainer2/HSplitContainer3/Parameters/PanelContainer/VBoxContainer/Control/ScrollContainer/VBoxContainer
@onready var input_vbox = $HSplitContainer2/HSplitContainer3/HSplitContainer4/Inputs/PanelContainer/VBoxContainer/ScrollContainer/VBoxContainer
@onready var queued_tasks_vbox = $HSplitContainer2/HSplitContainer3/HSplitContainer4/TaskQueue/PanelContainer/VBoxContainer/QueuedScroll/VBoxContainer
@onready var finished_tasks_vbox = $HSplitContainer2/HSplitContainer3/HSplitContainer4/TaskQueue/PanelContainer/VBoxContainer/FinishedScroll/VBoxContainer
@onready var root_control = $"../.."

## The section the selected node last asked to have highlighted. Watched so that a script
## calling highlight() partway through a cook moves the panel to that HDA on its own.
var _last_highlight: String = ""


func _await_task(task: HoudiniTask) -> Variant:
	return await HoudiniNodeUtil.await_task(self, task)


func _elapsed_msec(start_usec: int) -> float:
	return float(Time.get_ticks_usec() - start_usec) / 1000.0


func _print_bottom_panel_timing(trigger: String, session_start_msec: float, recook_msec: float, ui_rebuild_msec: float, total_msec: float) -> void:
	var lines := PackedStringArray([
		"[HoudiniBottomPanel]: Timing summary (%s)" % trigger,
		"[HoudiniBottomPanel]:   Session start: %.3f ms" % session_start_msec,
		"[HoudiniBottomPanel]:   Recook call: %.3f ms" % recook_msec,
		"[HoudiniBottomPanel]:   UI rebuild: %.3f ms" % ui_rebuild_msec,
		"[HoudiniBottomPanel]:   Total bottom-panel flow: %.3f ms" % total_msec,
	])
	print("\n".join(lines))


func _ready() -> void:
	new_preset_name_diag = preload("res://addons/godot_hapi/ui/new_preset_name_diag.tscn").instantiate()
	new_preset_name_line_edit = new_preset_name_diag.get_node("%LineEdit")
	add_child(new_preset_name_diag)
	recook_button.button_down.connect(_on_recook_button_pressed)
	asset_picker_button.pressed.connect(_on_asset_picker_button_pressed)
	root_control.selected_houdini_node_changed.connect(set_selected_node)
	new_preset_button.pressed.connect(_on_new_preset_button_pressed)
	new_preset_name_diag.confirmed.connect(_on_preset_dialog_confirmed)
	load_preset_button.pressed.connect(_on_load_preset_button_pressed)
	save_preset_button.pressed.connect(_on_save_preset_button_pressed)
	_build_lifecycle_controls()
	_set_buttons_disabled(true)

	var task_queue_timer := Timer.new()
	task_queue_timer.wait_time = 0.25
	task_queue_timer.autostart = true
	task_queue_timer.timeout.connect(_update_task_queue)
	task_queue_timer.timeout.connect(_poll_highlight)
	add_child(task_queue_timer)


## Drops every parameter and input widget on screen.
##
## Detached before being freed: queue_free() defers the removal, so the old widgets would
## otherwise stay in the tree for a frame, still able to take input and still wired to the
## node that is no longer selected.
func _clear_widgets() -> void:
	for child in parm_vbox.get_children():
		parm_vbox.remove_child(child)
		child.queue_free()
	for child in input_vbox.get_children():
		input_vbox.remove_child(child)
		child.queue_free()
	input_nodes = []


func _set_buttons_disabled(disabled: bool) -> void:
	recook_button.disabled = disabled
	asset_picker_button.disabled = disabled
	load_preset_button.disabled = disabled
	save_preset_button.disabled = disabled
	new_preset_button.disabled = disabled
	if load_hda_file_button:
		load_hda_file_button.disabled = disabled
	if load_expanded_hda_button:
		load_expanded_hda_button.disabled = disabled
	if load_bgeo_button:
		load_bgeo_button.disabled = disabled
	if reload_hda_button:
		reload_hda_button.disabled = disabled
	if reset_all_parms_button:
		reset_all_parms_button.disabled = disabled


func _build_lifecycle_controls() -> void:
	var pause_row := HBoxContainer.new()
	var pause_label := Label.new()
	pause_label.text = "Pause Cooking"
	pause_cooking_toggle = CheckButton.new()
	pause_cooking_toggle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var api := HoudiniEngine.get_singleton()
	if api:
		pause_cooking_toggle.button_pressed = api.is_cooking_paused()
	pause_cooking_toggle.toggled.connect(_on_pause_cooking_toggled)
	pause_row.add_child(pause_label)
	pause_row.add_child(pause_cooking_toggle)
	var insert_idx := auto_start_session_toggle.get_parent().get_index() + 1
	settings_vbox.add_child(pause_row)
	settings_vbox.move_child(pause_row, insert_idx)

	var release_row := HBoxContainer.new()
	var release_label := Label.new()
	release_label.text = "Cook on Release"
	cook_on_release_toggle = CheckButton.new()
	cook_on_release_toggle.button_pressed = true
	cook_on_release_toggle.tooltip_text = "Wait until slider drag or text edit finishes before cooking"
	cook_on_release_toggle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cook_on_release_toggle.toggled.connect(func(_on: bool) -> void: update_ui())
	release_row.add_child(release_label)
	release_row.add_child(cook_on_release_toggle)
	settings_vbox.add_child(release_row)
	settings_vbox.move_child(release_row, insert_idx + 1)

	load_file_row = HBoxContainer.new()
	load_hda_file_button = Button.new()
	load_hda_file_button.text = "Load HDA..."
	load_hda_file_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	load_hda_file_button.pressed.connect(_on_load_hda_file_pressed)

	load_expanded_hda_button = Button.new()
	load_expanded_hda_button.text = "Expanded..."
	load_expanded_hda_button.tooltip_text = "Load an Expanded HDA directory"
	load_expanded_hda_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	load_expanded_hda_button.pressed.connect(_on_load_expanded_hda_pressed)

	load_bgeo_button = Button.new()
	load_bgeo_button.text = "Load BGEO..."
	load_bgeo_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	load_bgeo_button.pressed.connect(_on_load_bgeo_file_pressed)

	load_file_row.add_child(load_hda_file_button)
	load_file_row.add_child(load_expanded_hda_button)
	load_file_row.add_child(load_bgeo_button)
	settings_vbox.add_child(load_file_row)
	settings_vbox.move_child(load_file_row, asset_picker_button.get_index() + 1)

	var action_row := HBoxContainer.new()
	reload_hda_button = Button.new()
	reload_hda_button.text = "Reload HDA"
	reload_hda_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	reload_hda_button.pressed.connect(_on_reload_hda_button_pressed)

	cancel_tasks_button = Button.new()
	cancel_tasks_button.text = "Cancel Tasks"
	cancel_tasks_button.tooltip_text = "Cancel pending tasks and interrupt active Houdini cook"
	cancel_tasks_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cancel_tasks_button.pressed.connect(_on_cancel_tasks_button_pressed)

	reset_all_parms_button = Button.new()
	reset_all_parms_button.text = "Reset Parms"
	reset_all_parms_button.tooltip_text = "Revert all parameters to Houdini defaults"
	reset_all_parms_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	reset_all_parms_button.pressed.connect(_on_reset_all_parms_pressed)

	action_row.add_child(reload_hda_button)
	action_row.add_child(reset_all_parms_button)
	action_row.add_child(cancel_tasks_button)
	settings_vbox.add_child(action_row)
	settings_vbox.move_child(action_row, recook_button.get_index() + 1)

	var superpowers_row := HoudiniParmBridge.build_quick_toolbar(
		func() -> Node: return houdini_tool_node,
		func() -> HoudiniAssetNode: return houdini_asset_node,
		func() -> void: update_ui()
	)
	settings_vbox.add_child(superpowers_row)
	settings_vbox.move_child(superpowers_row, action_row.get_index() + 1)


func _on_pause_cooking_toggled(paused: bool) -> void:
	var api := HoudiniEngine.get_singleton()
	if api:
		api.set_cooking_paused(paused)


func _on_cancel_tasks_button_pressed() -> void:
	var api := HoudiniEngine.get_singleton()
	if api == null:
		return
	var cancelled := api.cancel_pending_tasks()
	api.interrupt_cook()
	HoudiniLog.get_singleton().info("session", "Cancel requested (%d queued task(s) cancelled)." % cancelled)


func _open_file_dialog(file_mode: FileDialog.FileMode, title: String, filter: String, on_selected: Callable) -> void:
	var dialog := FileDialog.new()
	dialog.file_mode = file_mode
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.title = title
	if not filter.is_empty():
		dialog.add_filter(filter)
	if file_mode == FileDialog.FILE_MODE_OPEN_DIR:
		dialog.dir_selected.connect(on_selected)
	else:
		dialog.file_selected.connect(on_selected)
	dialog.close_requested.connect(dialog.queue_free)
	add_child(dialog)
	dialog.popup_centered_ratio(0.6)


func _on_load_hda_file_pressed() -> void:
	_open_file_dialog(
		FileDialog.FILE_MODE_OPEN_FILE,
		"Load Houdini Digital Asset (HDA / OTL)",
		"*.hda, *.hdalc, *.hdanc, *.otl, *.otllc, *.otlnc ; Houdini Digital Assets",
		_on_hda_file_selected
	)


func _on_load_expanded_hda_pressed() -> void:
	_open_file_dialog(
		FileDialog.FILE_MODE_OPEN_DIR,
		"Load Expanded HDA Directory",
		"",
		_on_hda_file_selected
	)


func _on_load_bgeo_file_pressed() -> void:
	_open_file_dialog(
		FileDialog.FILE_MODE_OPEN_FILE,
		"Load Houdini Geometry File (BGEO)",
		"*.bgeo, *.bgeo.sc, *.geo ; Houdini Geometry Files",
		_on_bgeo_file_selected
	)


func _on_hda_file_selected(path: String) -> void:
	if not is_instance_valid(houdini_tool_node) or not houdini_tool_node.has_method("houdini_set_hda_file"):
		return
	houdini_tool_node.houdini_set_hda_file(path)
	if auto_recook_toggle.button_pressed:
		await _on_recook_button_pressed()


func _on_bgeo_file_selected(path: String) -> void:
	if not is_instance_valid(houdini_tool_node) or not houdini_tool_node.has_method("houdini_set_geo_file"):
		return
	houdini_tool_node.houdini_set_geo_file(path)
	if auto_recook_toggle.button_pressed:
		await _on_recook_button_pressed()


func _on_reload_hda_button_pressed() -> void:
	if not is_instance_valid(houdini_tool_node) or _cooking or not houdini_tool_node.has_method("houdini_reload_asset"):
		return
	if auto_start_session_toggle.button_pressed:
		if not HoudiniEngine.get_singleton().is_session_active():
			HoudiniEngine.get_singleton().start_session(HoudiniEngine.SESSION_NAMED_PIPE, "hapi")
	_cooking = true
	_set_buttons_disabled(true)
	await houdini_tool_node.houdini_reload_asset()
	_cooking = false
	_set_buttons_disabled(false)
	await update_ui()


func _on_new_preset_button_pressed() -> void:
	new_preset_name_diag.dialog_text = "Please enter a name for the preset:"
	new_preset_name_line_edit.text = ""
	new_preset_name_line_edit.placeholder_text = "Preset Name"
	new_preset_name_diag.popup_centered()
	new_preset_name_line_edit.grab_focus()


func _on_preset_dialog_confirmed() -> void:
	var preset_name := new_preset_name_line_edit.text.strip_edges()
	if not preset_name.is_empty():
		create_preset_file(preset_name)


## The HDAs to show, in the order the node asked for, as
## [code]{ "label", "asset", "highlight" }[/code] entries.
func _panel_assets() -> Array:
	if not is_instance_valid(houdini_tool_node):
		return []

	if houdini_tool_node.has_method("houdini_get_panel_assets"):
		var entries = houdini_tool_node.houdini_get_panel_assets()
		if entries is Array:
			var usable := []
			for entry in entries:
				if entry is Dictionary and _is_instantiated(entry.get("asset")):
					usable.append(entry)
			return usable

	if houdini_tool_node.has_method("houdini_get_asset_node"):
		var asset = houdini_tool_node.houdini_get_asset_node()
		if _is_instantiated(asset):
			return [{"label": "", "asset": asset, "highlight": false}]

	return []


func _is_instantiated(asset) -> bool:
	return asset is HoudiniAssetNode and asset.get_id() >= 0


func _requested_highlight() -> String:
	if not is_instance_valid(houdini_tool_node) or not houdini_tool_node.has_method("houdini_get_panel_assets"):
		return ""

	var entries = houdini_tool_node.houdini_get_panel_assets()
	if not entries is Array:
		return ""
	for entry in entries:
		if entry is Dictionary and entry.get("highlight", false):
			return str(entry.get("label", ""))
	return ""


func _exit_tree() -> void:
	_rebuild_generation += 1


func _is_rebuild_current(generation: int, selected_node) -> bool:
	return generation == _rebuild_generation and is_inside_tree() and not is_queued_for_deletion() \
		and is_instance_valid(selected_node) and not selected_node.is_queued_for_deletion() \
		and selected_node.is_inside_tree() and selected_node == houdini_tool_node


func update_ui() -> void:
	_rebuild_generation += 1
	var generation := _rebuild_generation
	var selected_node := houdini_tool_node
	_clear_widgets()

	if not is_instance_valid(houdini_tool_node):
		preset_dropdown.clear()
		preset_dropdown.add_item("No GodotHAPI node selected")
		preset_dropdown.set_item_disabled(0, true)
		_set_buttons_disabled(true)
		return

	_set_buttons_disabled(_cooking)
	asset_picker_button.visible = _can_pick_asset()
	if load_file_row:
		var can_hda_file := houdini_tool_node.has_method("houdini_set_hda_file")
		var can_geo_file := houdini_tool_node.has_method("houdini_set_geo_file")
		load_hda_file_button.visible = can_hda_file
		load_expanded_hda_button.visible = can_hda_file
		load_bgeo_button.visible = can_geo_file
		load_file_row.visible = can_hda_file or can_geo_file
	if reload_hda_button:
		reload_hda_button.visible = houdini_tool_node.has_method("houdini_reload_asset")
	if pause_cooking_toggle and HoudiniEngine.get_singleton():
		pause_cooking_toggle.set_pressed_no_signal(HoudiniEngine.get_singleton().is_cooking_paused())

	var entries := _panel_assets()
	houdini_asset_node = entries[0]["asset"] if not entries.is_empty() else null

	if entries.is_empty():
		var hint_label := Label.new()
		hint_label.text = "HDA not instantiated. Recook to see parameters!"
		parm_vbox.add_child(hint_label)
		update_preset_dropdown()
		return

	var use_sections := entries.size() > 1
	var highlighted_section: Control = null
	_last_highlight = ""

	for entry in entries:
		var asset: HoudiniAssetNode = entry["asset"]
		var asset_label := str(entry.get("label", ""))
		var container: Control = parm_vbox

		if use_sections:
			var section := HoudiniAssetSection.new()
			parm_vbox.add_child(section)
			section.setup(asset_label, asset.op_name, _open_sections.get(asset_label, true))
			section.open_changed.connect(_on_section_open_changed)
			container = section.get_container()
			if entry.get("highlight", false):
				section.open()
				section.mark_highlighted()
				highlighted_section = section
				_last_highlight = asset_label

		var parm_dict = await _await_task(asset.get_parms_dict())
		if not _is_rebuild_current(generation, selected_node):
			return
		if parm_dict and parm_dict.keys().size() != 0:
			var ordered_parms := []
			for key in parm_dict.keys():
				ordered_parms.append(parm_dict[key])
			parm_builder.build_parm_list(ordered_parms, container, asset, _parm_callbacks(), add_parm_ui)

	await _build_input_rows(entries[0]["asset"], selected_node, generation)
	if not _is_rebuild_current(generation, selected_node):
		return

	if highlighted_section != null:
		await get_tree().process_frame
		if not _is_rebuild_current(generation, selected_node):
			return
		if is_instance_valid(highlighted_section):
			(parm_vbox.get_parent() as ScrollContainer).ensure_control_visible(highlighted_section)

	update_preset_dropdown()


func _build_input_rows(asset: HoudiniAssetNode, selected_node: Node, generation: int) -> void:
	var input_names = await _await_task(asset.get_input_names())
	if not _is_rebuild_current(generation, selected_node) or not input_names is PackedStringArray:
		return

	input_nodes = []
	for i in range(input_names.size()):
		var input_node = preload("res://addons/godot_hapi/ui/input_ui.tscn").instantiate()
		input_vbox.add_child(input_node)
		var inputs := PackedStringArray()
		if selected_node.has_method("houdini_get_input_stash"):
			var input_stash = selected_node.houdini_get_input_stash()
			if input_stash.size() > i:
				inputs = input_stash[i]["inputs"]
		input_node.setup(input_names[i], inputs)
		input_node.inputs_changed.connect(_on_input_changed)
		input_nodes.append(input_node)


func _on_section_open_changed(asset_label: String, is_open: bool) -> void:
	_open_sections[asset_label] = is_open


func _poll_highlight() -> void:
	if not is_instance_valid(houdini_tool_node) or _cooking:
		return

	var wanted := _requested_highlight()
	if wanted == _last_highlight:
		return
	_last_highlight = wanted
	await update_ui()


func _parm_callbacks() -> Dictionary:
	return {
		"on_value_changed": _on_value_changed,
		"on_ramp_changed": _on_ramp_changed,
		"on_revert_parm": _on_revert_parm,
		"on_multiparm_count_changed": _on_multiparm_instance_count_changed,
		"on_insert_multiparm": _on_insert_multiparm_instance,
		"on_remove_multiparm": _on_remove_multiparm_instance,
		"cook_on_release": cook_on_release_toggle.button_pressed if cook_on_release_toggle else true,
	}


func add_parm_ui(parm_dict: Dictionary, parent: Control, asset: HoudiniAssetNode) -> void:
	parm_builder.add_parm_ui(parm_dict, parent, asset, _parm_callbacks())


func _on_ramp_changed(parm_name: String, stops: Array, asset: HoudiniAssetNode) -> void:
	await _await_task(asset.set_ramp_parm(parm_name, stops))
	if auto_recook_toggle.button_pressed:
		await recook()


func _on_revert_parm(parm_name: String, asset: HoudiniAssetNode) -> void:
	await _await_task(asset.revert_parm_to_default(parm_name))
	if auto_recook_toggle.button_pressed:
		await recook()
	await update_ui()


func _on_reset_all_parms_pressed() -> void:
	if not is_instance_valid(houdini_tool_node) or _cooking:
		return
	var entries := _panel_assets()
	for entry in entries:
		var asset: HoudiniAssetNode = entry["asset"]
		if asset and asset.get_id() >= 0:
			await _await_task(asset.revert_all_parms_to_default())
	if auto_recook_toggle.button_pressed:
		await recook()
	await update_ui()


func _on_multiparm_instance_count_changed(value: int, parm_dict: Dictionary, asset: HoudiniAssetNode) -> void:
	await _await_task(asset.set_parm(parm_dict["name"], value))
	await update_ui()


func _on_insert_multiparm_instance(id: int, index: int, asset: HoudiniAssetNode) -> void:
	await _await_task(asset.insert_multiparm_instance(id, index))
	await update_ui()


func _on_remove_multiparm_instance(id: int, index: int, asset: HoudiniAssetNode) -> void:
	await _await_task(asset.remove_multiparm_instance(id, index))
	await update_ui()


func set_selected_node(node) -> void:
	if is_instance_valid(houdini_tool_node) and houdini_tool_node.tree_exiting.is_connected(_on_selected_node_exiting):
		houdini_tool_node.tree_exiting.disconnect(_on_selected_node_exiting)
	houdini_tool_node = node
	if is_instance_valid(houdini_tool_node):
		houdini_tool_node.tree_exiting.connect(_on_selected_node_exiting, CONNECT_ONE_SHOT)
	houdini_asset_node = null
	await update_ui()


func _on_selected_node_exiting() -> void:
	set_selected_node(null)


func _on_value_changed(name, value, asset: HoudiniAssetNode) -> void:
	await _await_task(asset.set_parm(name, value))
	if auto_recook_toggle.button_pressed:
		await recook()


func _on_input_changed() -> void:
	var stashed := []
	if houdini_tool_node and houdini_tool_node.has_method("houdini_get_input_stash"):
		stashed = houdini_tool_node.houdini_get_input_stash()

	var inputs := []
	for i in range(input_nodes.size()):
		var settings := {}
		if i < stashed.size() and stashed[i] is Dictionary:
			settings = stashed[i].get("settings", {})
		inputs.append({
			"inputs": input_nodes[i].get_inputs(),
			"settings": settings,
		})
	if houdini_tool_node.has_method("houdini_set_input_stash"):
		houdini_tool_node.houdini_set_input_stash(inputs)
	if auto_recook_toggle.button_pressed:
		await recook()


func _on_recook_button_pressed() -> void:
	var total_start_usec := Time.get_ticks_usec()
	var session_start_msec := 0.0

	if auto_start_session_toggle.button_pressed:
		var phase_start_usec := Time.get_ticks_usec()
		if not HoudiniEngine.get_singleton().is_session_active():
			HoudiniEngine.get_singleton().start_session(HoudiniEngine.SESSION_NAMED_PIPE, "hapi")
		session_start_msec = _elapsed_msec(phase_start_usec)

	var recook_start_usec := Time.get_ticks_usec()
	await recook()
	var recook_msec := _elapsed_msec(recook_start_usec)

	var preset_index := preset_dropdown.get_selected_id()
	var ui_start_usec := Time.get_ticks_usec()
	await update_ui()
	preset_dropdown.select(preset_index)
	var ui_rebuild_msec := _elapsed_msec(ui_start_usec)

	_print_bottom_panel_timing("recook_button", session_start_msec, recook_msec, ui_rebuild_msec, _elapsed_msec(total_start_usec))


func recook() -> void:
	if not is_instance_valid(houdini_tool_node) or _cooking:
		return

	_cooking = true
	_set_buttons_disabled(true)
	if houdini_tool_node.has_method("cook"):
		await houdini_tool_node.cook()
	_cooking = false
	_set_buttons_disabled(false)

	if houdini_tool_node.has_method("houdini_set_parm_stash"):
		if not houdini_asset_node:
			var entries := _panel_assets()
			houdini_asset_node = entries[0]["asset"] if not entries.is_empty() else null
		if houdini_asset_node:
			var preset = await _await_task(houdini_asset_node.get_preset())
			if preset != null:
				houdini_tool_node.houdini_set_parm_stash(preset)


func create_preset_file(preset_name: String) -> void:
	if await HoudiniPresetController.create_preset(self, houdini_asset_node, houdini_tool_node, preset_name):
		await update_ui()
		HoudiniPresetController.select_in_dropdown(preset_dropdown, preset_name)


func get_preset_res_path() -> String:
	return HoudiniPresetController.get_preset_res_path(houdini_tool_node)


func update_preset_dropdown() -> void:
	HoudiniPresetController.update_dropdown(preset_dropdown, houdini_tool_node)


func _on_load_preset_button_pressed() -> void:
	var preset_name := await HoudiniPresetController.load_selected_preset(self, houdini_asset_node, houdini_tool_node, preset_dropdown)
	if not preset_name.is_empty():
		await update_ui()
		HoudiniPresetController.select_in_dropdown(preset_dropdown, preset_name)


func _on_save_preset_button_pressed() -> void:
	var preset_name := await HoudiniPresetController.save_selected_preset(self, houdini_asset_node, houdini_tool_node, preset_dropdown)
	if not preset_name.is_empty():
		await update_ui()
		HoudiniPresetController.select_in_dropdown(preset_dropdown, preset_name)


func _on_asset_picker_button_pressed() -> void:
	if not _can_pick_asset():
		push_error("[GodotHAPI]: This node's HDA is fixed and cannot be chosen from the panel.")
		return

	var picker_scene := preload("res://addons/godot_hapi/ui/asset_picker_dialog.tscn")
	var picker := picker_scene.instantiate()
	add_child(picker)
	picker.asset_selected.connect(_on_asset_picked)
	picker.popup_centered()


func _can_pick_asset() -> bool:
	return houdini_tool_node != null and houdini_tool_node.has_method("houdini_set_asset_name")


func _on_asset_picked(asset_name: String) -> void:
	if not _can_pick_asset():
		return

	houdini_tool_node.houdini_set_asset_name(asset_name)
	if auto_recook_toggle.button_pressed:
		await recook()


func _update_task_queue() -> void:
	task_queue_view.refresh(queued_tasks_vbox, finished_tasks_vbox)
