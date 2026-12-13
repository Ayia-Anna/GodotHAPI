@tool
class_name HoudiniParmUIBuilder
extends RefCounted

## Builds parameter editor widgets for an [HoudiniAssetNode] from HAPI parameter dictionaries.
##
## Supports the full Houdini HAPI parameter set:
## - Int / Float (1..4 tuples), Toggle, Button, String
## - Choice Menus (Int/String/Mini/Replace) & ButtonStrip / IconStrip
## - Color (RGB / RGBA)
## - File / Geo / Image / Directory pickers
## - Operator Path (Node)
## - Float Ramp & Color Ramp (with live previews & batched atomic updates)
## - FolderList (TabContainer), Radio FolderList (OptionButton), Collapsible/Simple Folders
## - Label, Separator, JoinNext horizontal rows
## - Disabled state, Tooltip, LabelNone, and right-click Reset to Default

## Represents a Parm Type from Houdini (mirrors HAPI_ParmType).
enum HoudiniParmType {
	INT = 0,
	MULTIPARM = 1,
	TOGGLE = 2,
	BUTTON = 3,
	FLOAT = 4,
	COLOR = 5,
	STRING = 6,
	PATH_FILE = 7,
	PATH_FILE_GEO = 8,
	PATH_FILE_IMAGE = 9,
	NODE = 10,
	FOLDERLIST = 11,
	FOLDERLIST_RADIO = 12,
	FOLDER = 13,
	LABEL = 14,
	SEPARATOR = 15,
	PATH_FILE_DIR = 16,
}

## Mirrors HAPI_PrmScriptType values needed for specialized widgets.
const SCRIPT_TYPE_ANGLE := 2
const SCRIPT_TYPE_DIR := 18
const SCRIPT_TYPE_HUECIRCLE := 21
const SCRIPT_TYPE_KEY_VALUE_DICT := 29
const SCRIPT_TYPE_RGBAMASK := 31
const SCRIPT_TYPE_FLOAT_MINMAX := 38
const SCRIPT_TYPE_INT_MINMAX := 39
const SCRIPT_TYPE_INT_STARTEND := 40
const SCRIPT_TYPE_BUTTONSTRIP := 41
const SCRIPT_TYPE_ICONSTRIP := 42
const SCRIPT_TYPE_GROUPCOLLAPSIBLE := 1001

## Mirrors HAPI_ChoiceListType values.
const CHOICE_LIST_TOGGLE := 4

## Mirrors HAPI_RampType.
const RAMP_TYPE_FLOAT := 0
const RAMP_TYPE_COLOR := 1

const PARM_UI_SCENES := {
	HoudiniParmType.INT: [
		preload("res://addons/godot_hapi/parm_controls/int_parm_ui.tscn"),
		preload("res://addons/godot_hapi/parm_controls/int2_parm_ui.tscn"),
		preload("res://addons/godot_hapi/parm_controls/int3_parm_ui.tscn"),
		preload("res://addons/godot_hapi/parm_controls/int4_parm_ui.tscn"),
	],
	HoudiniParmType.TOGGLE: [preload("res://addons/godot_hapi/parm_controls/toggle_parm_ui.tscn")],
	HoudiniParmType.BUTTON: [preload("res://addons/godot_hapi/parm_controls/button_parm_ui.tscn")],
	HoudiniParmType.FLOAT: [
		preload("res://addons/godot_hapi/parm_controls/float_parm_ui.tscn"),
		preload("res://addons/godot_hapi/parm_controls/float2_parm_ui.tscn"),
		preload("res://addons/godot_hapi/parm_controls/float3_parm_ui.tscn"),
		preload("res://addons/godot_hapi/parm_controls/float4_parm_ui.tscn"),
	],
	HoudiniParmType.STRING: [preload("res://addons/godot_hapi/parm_controls/string_parm_ui.tscn")],
	HoudiniParmType.FOLDER: [preload("res://addons/godot_hapi/parm_controls/folder_parm_ui.tscn")],
	HoudiniParmType.MULTIPARM: [
		preload("res://addons/godot_hapi/parm_controls/multiparm_parm_ui.tscn"),
		preload("res://addons/godot_hapi/parm_controls/multiparm_instance_parm_ui.tscn"),
	],
}

## Optional custom widget factories keyed by HAPI_ParmType, allowing future or user-defined
## parameter controls to override or extend the default controls cleanly.
var _custom_factories: Dictionary = {}


func register_factory(parm_type: int, factory: Callable) -> void:
	_custom_factories[parm_type] = factory


## Builds an ordered list of parameters under [param parent], honoring [code]join_next[/code]
## by grouping joined consecutive parameters into shared [HBoxContainer] rows.
## Optional [param add_fn] (signature [code](parm_dict, target_parent, asset)[/code]) allows
## subclasses like test stubs to intercept single-parameter widget creation.
func build_parm_list(parms: Array, parent: Control, asset: HoudiniAssetNode, callbacks: Dictionary, add_fn := Callable()) -> void:
	var active_join_row: HBoxContainer = null
	for entry in parms:
		if not (entry is Dictionary):
			continue
		if not bool(entry.get("visible", true)):
			continue
		var join_next := bool(entry.get("join_next", false))
		var target_parent: Control = parent
		if join_next:
			if active_join_row == null:
				active_join_row = HBoxContainer.new()
				active_join_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				parent.add_child(active_join_row)
			target_parent = active_join_row
		elif active_join_row != null:
			target_parent = active_join_row
			active_join_row = null
		if add_fn.is_valid():
			add_fn.call(entry, target_parent, asset)
		else:
			add_parm_ui(entry, target_parent, asset, callbacks)


## Builds the widget for one parameter of [param asset] under [param parent].
##
## [param callbacks] carries optional Callables for:
## - [code]on_value_changed(name, value, asset)[/code]
## - [code]on_ramp_changed(name, stops, asset)[/code]
## - [code]on_revert_parm(name, asset)[/code]
## - [code]on_multiparm_count_changed(value, parm_dict, asset)[/code]
## - [code]on_insert_multiparm(id, index, asset)[/code]
## - [code]on_remove_multiparm(id, index, asset)[/code]
func add_parm_ui(parm_dict: Dictionary, parent: Control, asset: HoudiniAssetNode, callbacks: Dictionary) -> void:
	var parm_type: int = int(parm_dict.get("type", -1))

	if _custom_factories.has(parm_type):
		var custom_factory: Callable = _custom_factories[parm_type]
		if custom_factory.is_valid():
			custom_factory.call(parm_dict, parent, asset, callbacks, self)
			return

	# Containers
	if parm_type == HoudiniParmType.FOLDERLIST or parm_type == HoudiniParmType.FOLDERLIST_RADIO:
		_handle_folder_list_parm(parm_dict, parent, asset, callbacks)
		return
	if parm_type == HoudiniParmType.FOLDER:
		_handle_folder_parm(parm_dict, parent, asset, callbacks)
		return
	if parm_type == HoudiniParmType.MULTIPARM:
		var ramp_type: int = int(parm_dict.get("ramp_type", -1))
		if ramp_type == RAMP_TYPE_FLOAT or ramp_type == RAMP_TYPE_COLOR:
			_handle_ramp_parm(parm_dict, parent, asset, callbacks)
			return
		_handle_multiparm_parm(parm_dict, parent, asset, callbacks)
		return

	# Non-value layout controls
	if parm_type == HoudiniParmType.LABEL:
		var lbl := HoudiniLabelParmUI.new()
		parent.add_child(lbl)
		lbl.setup(parm_dict)
		return
	if parm_type == HoudiniParmType.SEPARATOR:
		var sep := HoudiniSeparatorParmUI.new()
		parent.add_child(sep)
		sep.setup(parm_dict)
		return

	# Multiline code / text editors (e.g. VEXpression snippets) may also carry preset choice menus;
	# prioritize HoudiniCodeParmUI so they keep the multiline CodeEdit + optional Presets dropdown.
	var choices: Array = parm_dict.get("choices", [])
	var choice_list_type: int = int(parm_dict.get("choice_list_type", 0))
	var script_type: int = int(parm_dict.get("script_type", -1))
	var size: int = int(parm_dict.get("size", 1))
	if parm_type == HoudiniParmType.STRING and bool(parm_dict.get("is_multiline", false)):
		_setup_common_parm(HoudiniCodeParmUI.new(), parm_dict, parent, asset, callbacks)
		return

	# Choice lists & ButtonStrip / IconStrip / Toggle multi-select override default Int/String/Button widgets
	if not choices.is_empty() and choice_list_type != 0:
		var choice_ui: Control
		if script_type in [SCRIPT_TYPE_BUTTONSTRIP, SCRIPT_TYPE_ICONSTRIP]:
			choice_ui = HoudiniButtonStripParmUI.new()
		elif choice_list_type == CHOICE_LIST_TOGGLE and parm_type == HoudiniParmType.STRING:
			choice_ui = HoudiniToggleChoiceParmUI.new()
		else:
			choice_ui = HoudiniChoiceParmUI.new()
		_setup_common_parm(choice_ui, parm_dict, parent, asset, callbacks)
		return

	# Specialized HAPI_PrmScriptType and tag-driven controls
	var specialized_ui := _create_specialized_parm_ui(parm_dict, parm_type, script_type, size)
	if specialized_ui != null:
		_setup_common_parm(specialized_ui, parm_dict, parent, asset, callbacks)
		return

	# Native programmatic widgets for Color, File/Dir, Operator Path, and default scenes
	var parm_ui := create_parm_ui(parm_type, size)
	if parm_ui != null:
		_setup_common_parm(parm_ui, parm_dict, parent, asset, callbacks)


func _create_specialized_parm_ui(parm_dict: Dictionary, parm_type: int, script_type: int, size: int) -> Control:
	if script_type == SCRIPT_TYPE_KEY_VALUE_DICT:
		return HoudiniKeyValueDictParmUI.new()
	if script_type == SCRIPT_TYPE_RGBAMASK:
		return HoudiniRGBAMaskParmUI.new()
	if script_type == SCRIPT_TYPE_ANGLE and size == 1:
		return HoudiniAngleParmUI.new()
	if script_type == SCRIPT_TYPE_DIR and size == 3:
		return HoudiniDirParmUI.new()
	if script_type in [SCRIPT_TYPE_FLOAT_MINMAX, SCRIPT_TYPE_INT_MINMAX, SCRIPT_TYPE_INT_STARTEND] and size == 2:
		return HoudiniMinMaxParmUI.new()
	if script_type == SCRIPT_TYPE_HUECIRCLE:
		return HoudiniColorParmUI.new()

	if parm_type == HoudiniParmType.STRING:
		if bool(parm_dict.get("is_resource_ref", false)):
			return HoudiniResourceParmUI.new()
		if bool(parm_dict.get("is_multiline", false)):
			return HoudiniCodeParmUI.new()
		if size > 1:
			return HoudiniStringTupleParmUI.new()

	return null


func create_parm_ui(parm_type: int, size: int) -> Control:
	match parm_type:
		HoudiniParmType.COLOR:
			return HoudiniColorParmUI.new()
		HoudiniParmType.PATH_FILE, HoudiniParmType.PATH_FILE_GEO, HoudiniParmType.PATH_FILE_IMAGE, HoudiniParmType.PATH_FILE_DIR:
			return HoudiniFileParmUI.new()
		HoudiniParmType.NODE:
			return HoudiniNodeParmUI.new()
		HoudiniParmType.LABEL:
			return HoudiniLabelParmUI.new()
		HoudiniParmType.SEPARATOR:
			return HoudiniSeparatorParmUI.new()

	if not PARM_UI_SCENES.has(parm_type):
		return null

	var scenes: Array = PARM_UI_SCENES[parm_type]
	var scene_index := 0
	if parm_type in [HoudiniParmType.INT, HoudiniParmType.FLOAT]:
		scene_index = clampi(size - 1, 0, scenes.size() - 1)

	return scenes[scene_index].instantiate()


func _setup_common_parm(parm_ui: Control, parm_dict: Dictionary, parent: Control, asset: HoudiniAssetNode, callbacks: Dictionary) -> void:
	parm_ui.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if "cook_on_release" in parm_ui:
		parm_ui.set("cook_on_release", bool(callbacks.get("cook_on_release", true)))
	parent.add_child(parm_ui)
	parm_ui.setup(parm_dict)

	var help_text := str(parm_dict.get("help", ""))
	if not help_text.is_empty() and parm_ui.tooltip_text.is_empty():
		parm_ui.tooltip_text = help_text

	if bool(parm_dict.get("label_none", false)):
		_hide_leading_label(parm_ui)

	if bool(parm_dict.get("disabled", false)):
		_apply_disabled_recursive(parm_ui, true)

	if parm_ui.has_signal("value_changed") and callbacks.has("on_value_changed"):
		var cb: Callable = callbacks["on_value_changed"]
		if cb.is_valid():
			parm_ui.value_changed.connect(cb.bind(asset))

	if callbacks.has("on_revert_parm"):
		var revert_cb: Callable = callbacks["on_revert_parm"]
		var parm_name := str(parm_dict.get("name", ""))
		if revert_cb.is_valid() and not parm_name.is_empty():
			_attach_reset_context_menu(parm_ui, parm_name, asset, revert_cb)


func _handle_ramp_parm(parm_dict: Dictionary, parent: Control, asset: HoudiniAssetNode, callbacks: Dictionary) -> void:
	var ramp_ui := HoudiniRampParmUI.new()
	ramp_ui.cook_on_release = bool(callbacks.get("cook_on_release", true))
	parent.add_child(ramp_ui)
	ramp_ui.setup(parm_dict)
	if callbacks.has("on_ramp_changed"):
		var cb: Callable = callbacks["on_ramp_changed"]
		if cb.is_valid():
			ramp_ui.ramp_changed.connect(cb.bind(asset))
	if callbacks.has("on_revert_parm"):
		var revert_cb: Callable = callbacks["on_revert_parm"]
		var parm_name := str(parm_dict.get("name", ""))
		if revert_cb.is_valid() and not parm_name.is_empty():
			_attach_reset_context_menu(ramp_ui, parm_name, asset, revert_cb)


func _handle_folder_list_parm(parm_dict: Dictionary, parent: Control, asset: HoudiniAssetNode, callbacks: Dictionary) -> void:
	var folder_list_ui := HoudiniFolderListParmUI.new()
	parent.add_child(folder_list_ui)
	folder_list_ui.setup(parm_dict)
	if callbacks.has("on_value_changed"):
		var cb: Callable = callbacks["on_value_changed"]
		if cb.is_valid():
			folder_list_ui.value_changed.connect(cb.bind(asset))

	for child in parm_dict.get("children", []):
		if not (child is Dictionary) or not bool(child.get("visible", true)):
			continue
		var page := folder_list_ui.add_folder_page(str(child.get("label", child.get("name", "Tab"))))
		build_parm_list(child.get("children", []), page, asset, callbacks)

	folder_list_ui.select_initial_page()


func _handle_folder_parm(parm_dict: Dictionary, parent: Control, asset: HoudiniAssetNode, callbacks: Dictionary) -> void:
	var script_type: int = int(parm_dict.get("script_type", -1))
	if script_type == SCRIPT_TYPE_GROUPCOLLAPSIBLE:
		var wrapper := VBoxContainer.new()
		wrapper.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var toggle_btn := Button.new()
		toggle_btn.text = "v " + str(parm_dict.get("label", "Folder"))
		toggle_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		toggle_btn.toggle_mode = true
		toggle_btn.button_pressed = true
		var content := VBoxContainer.new()
		content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var title := str(parm_dict.get("label", "Folder"))
		toggle_btn.toggled.connect(func(open: bool) -> void:
			content.visible = open
			toggle_btn.text = ("v " if open else "> ") + title
		)
		wrapper.add_child(toggle_btn)
		wrapper.add_child(content)
		parent.add_child(wrapper)
		build_parm_list(parm_dict.get("children", []), content, asset, callbacks)
		return

	var parm_ui: Control = PARM_UI_SCENES[HoudiniParmType.FOLDER][0].instantiate()
	parent.add_child(parm_ui)
	parm_ui.setup(parm_dict)
	if parm_ui.has_signal("value_changed") and callbacks.has("on_value_changed"):
		var cb: Callable = callbacks["on_value_changed"]
		if cb.is_valid():
			parm_ui.value_changed.connect(cb.bind(asset))
	build_parm_list(parm_dict.get("children", []), parm_ui.get_container(), asset, callbacks)


func _handle_multiparm_parm(parm_dict: Dictionary, parent: Control, asset: HoudiniAssetNode, callbacks: Dictionary) -> void:
	var multiparm_ui: Control = PARM_UI_SCENES[HoudiniParmType.MULTIPARM][0].instantiate()
	parent.add_child(multiparm_ui)
	multiparm_ui.setup(parm_dict)
	if callbacks.has("on_multiparm_count_changed"):
		var count_cb: Callable = callbacks["on_multiparm_count_changed"]
		if count_cb.is_valid():
			multiparm_ui.instance_count_changed.connect(count_cb.bind(asset))

	var multiparm_instance_container: Control = multiparm_ui.get_instance_container()
	var instance_containers := []
	var instance_start_offset: int = int(parm_dict.get("instance_start_offset", 0))
	if instance_start_offset == 1:
		instance_containers.append(null)

	var insert_cb: Callable = callbacks.get("on_insert_multiparm", Callable())
	var remove_cb: Callable = callbacks.get("on_remove_multiparm", Callable())
	var label := str(parm_dict.get("label", ""))
	var id: int = int(parm_dict.get("id", -1))

	for i in range(int(parm_dict.get("instance_count", 0))):
		var multiparm_instance_ui: Control = PARM_UI_SCENES[HoudiniParmType.MULTIPARM][1].instantiate()
		multiparm_instance_container.add_child(multiparm_instance_ui)
		multiparm_instance_ui.setup(i + instance_start_offset, id, label)
		instance_containers.append(multiparm_instance_ui.get_container())
		if insert_cb.is_valid():
			multiparm_instance_ui.insert_instance.connect(insert_cb.bind(asset))
		if remove_cb.is_valid():
			multiparm_instance_ui.remove_instance.connect(remove_cb.bind(asset))

	for instance in parm_dict.get("instances", []):
		if not (instance is Array) or instance.is_empty():
			continue
		var instance_index: int = int(instance[0].get("instance_num", 0))
		if instance_index >= 0 and instance_index < instance_containers.size() and instance_containers[instance_index] != null:
			build_parm_list(instance, instance_containers[instance_index], asset, callbacks)


static func _apply_disabled_recursive(node: Node, is_disabled: bool) -> void:
	if node is BaseButton:
		node.disabled = is_disabled
	elif node is LineEdit:
		node.editable = not is_disabled
	elif node is TextEdit:
		node.editable = not is_disabled
	elif node is SpinBox:
		node.editable = not is_disabled
	elif node is Slider:
		node.editable = not is_disabled
	for child in node.get_children():
		_apply_disabled_recursive(child, is_disabled)


static func _hide_leading_label(parm_ui: Control) -> void:
	var direct_lbl := parm_ui.get_node_or_null("Label") as Label
	if direct_lbl != null:
		direct_lbl.visible = false
		return
	var hbox_lbl := parm_ui.get_node_or_null("HBoxContainer/Label") as Label
	if hbox_lbl != null:
		hbox_lbl.visible = false


static func _attach_reset_context_menu(parm_ui: Control, parm_name: String, asset: HoudiniAssetNode, revert_cb: Callable) -> void:
	parm_ui.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			var menu := PopupMenu.new()
			menu.add_item("Reset '%s' to Default" % parm_name, 0)
			menu.id_pressed.connect(func(_id: int) -> void:
				revert_cb.call(parm_name, asset)
				menu.queue_free()
			)
			menu.popup_hide.connect(menu.queue_free)
			parm_ui.add_child(menu)
			menu.position = Vector2i(parm_ui.get_screen_position() + event.position)
			menu.popup()
			parm_ui.accept_event()
	)
