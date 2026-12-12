@tool
class_name HEGoParmUIBuilder
extends RefCounted

## Builds parameter editor widgets for an [HEGoAssetNode] from HAPI parameter dictionaries.
##
## Extracted from [code]hda_tab.gd[/code] so parameter widget factories (Choice, Color, Ramp,
## File, FolderList, Separator, etc.) can grow independently without turning the bottom panel
## coordinator into a monolith.

## Represents a Parm Type from Houdini (mirrors HAPI_ParmType).
enum HEGoParmType {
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

const PARM_UI_SCENES := {
	HEGoParmType.INT: [
		preload("res://addons/hego/parm_controls/int_parm_ui.tscn"),
		preload("res://addons/hego/parm_controls/int2_parm_ui.tscn"),
		preload("res://addons/hego/parm_controls/int3_parm_ui.tscn"),
		preload("res://addons/hego/parm_controls/int4_parm_ui.tscn"),
	],
	HEGoParmType.TOGGLE: [preload("res://addons/hego/parm_controls/toggle_parm_ui.tscn")],
	HEGoParmType.BUTTON: [preload("res://addons/hego/parm_controls/button_parm_ui.tscn")],
	HEGoParmType.FLOAT: [
		preload("res://addons/hego/parm_controls/float_parm_ui.tscn"),
		preload("res://addons/hego/parm_controls/float2_parm_ui.tscn"),
		preload("res://addons/hego/parm_controls/float3_parm_ui.tscn"),
		preload("res://addons/hego/parm_controls/float4_parm_ui.tscn"),
	],
	HEGoParmType.STRING: [preload("res://addons/hego/parm_controls/string_parm_ui.tscn")],
	HEGoParmType.FOLDER: [preload("res://addons/hego/parm_controls/folder_parm_ui.tscn")],
	HEGoParmType.MULTIPARM: [
		preload("res://addons/hego/parm_controls/multiparm_parm_ui.tscn"),
		preload("res://addons/hego/parm_controls/multiparm_instance_parm_ui.tscn"),
	],
}

## Optional custom widget factories keyed by HAPI_ParmType, allowing future or user-defined
## parameter controls to override or extend the default scenes cleanly.
var _custom_factories: Dictionary = {}


func register_factory(parm_type: int, factory: Callable) -> void:
	_custom_factories[parm_type] = factory


## Builds the widget for one parameter of [param asset] under [param parent].
##
## [param callbacks] carries Callables for:
## - [code]on_value_changed(name, value, asset)[/code]
## - [code]on_multiparm_count_changed(value, parm_dict, asset)[/code]
## - [code]on_insert_multiparm(id, index, asset)[/code]
## - [code]on_remove_multiparm(id, index, asset)[/code]
func add_parm_ui(parm_dict: Dictionary, parent: Control, asset: HEGoAssetNode, callbacks: Dictionary) -> void:
	var parm_type: int = int(parm_dict.get("type", -1))

	if _custom_factories.has(parm_type):
		var custom_factory: Callable = _custom_factories[parm_type]
		if custom_factory.is_valid():
			custom_factory.call(parm_dict, parent, asset, callbacks, self)
			return

	if parm_type == HEGoParmType.FOLDER:
		_handle_folder_parm(parm_dict, parent, asset, callbacks)
		return
	elif parm_type == HEGoParmType.MULTIPARM:
		_handle_multiparm_parm(parm_dict, parent, asset, callbacks)
		return

	var parm_ui := create_parm_ui(parm_type, int(parm_dict.get("size", 1)))
	if parm_ui != null:
		_setup_common_parm(parm_ui, parm_dict, parent, asset, callbacks)


func create_parm_ui(parm_type: int, size: int) -> Control:
	if not PARM_UI_SCENES.has(parm_type):
		return null

	var scenes: Array = PARM_UI_SCENES[parm_type]
	var scene_index := 0
	if parm_type in [HEGoParmType.INT, HEGoParmType.FLOAT]:
		scene_index = clampi(size - 1, 0, scenes.size() - 1)

	return scenes[scene_index].instantiate()


func _setup_common_parm(parm_ui: Control, parm_dict: Dictionary, parent: Control, asset: HEGoAssetNode, callbacks: Dictionary) -> void:
	parent.add_child(parm_ui)
	parm_ui.setup(parm_dict)
	var help_text := str(parm_dict.get("help", ""))
	if not help_text.is_empty() and parm_ui.tooltip_text.is_empty():
		parm_ui.tooltip_text = help_text
	if parm_ui.has_signal("value_changed") and callbacks.has("on_value_changed"):
		var cb: Callable = callbacks["on_value_changed"]
		if cb.is_valid():
			parm_ui.value_changed.connect(cb.bind(asset))


func _handle_folder_parm(parm_dict: Dictionary, parent: Control, asset: HEGoAssetNode, callbacks: Dictionary) -> void:
	var parm_ui: Control = PARM_UI_SCENES[HEGoParmType.FOLDER][0].instantiate()
	parent.add_child(parm_ui)
	parm_ui.setup(parm_dict)
	if parm_ui.has_signal("value_changed") and callbacks.has("on_value_changed"):
		var cb: Callable = callbacks["on_value_changed"]
		if cb.is_valid():
			parm_ui.value_changed.connect(cb.bind(asset))
	for child in parm_dict.get("children", []):
		add_parm_ui(child, parm_ui.get_container(), asset, callbacks)


func _handle_multiparm_parm(parm_dict: Dictionary, parent: Control, asset: HEGoAssetNode, callbacks: Dictionary) -> void:
	var multiparm_ui: Control = PARM_UI_SCENES[HEGoParmType.MULTIPARM][0].instantiate()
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
		var multiparm_instance_ui: Control = PARM_UI_SCENES[HEGoParmType.MULTIPARM][1].instantiate()
		multiparm_instance_container.add_child(multiparm_instance_ui)
		multiparm_instance_ui.setup(i + instance_start_offset, id, label)
		instance_containers.append(multiparm_instance_ui.get_container())
		if insert_cb.is_valid():
			multiparm_instance_ui.insert_instance.connect(insert_cb.bind(asset))
		if remove_cb.is_valid():
			multiparm_instance_ui.remove_instance.connect(remove_cb.bind(asset))

	for instance in parm_dict.get("instances", []):
		for instance_parm_dict in instance:
			var instance_index: int = int(instance_parm_dict.get("instance_num", 0))
			if instance_index >= 0 and instance_index < instance_containers.size() and instance_containers[instance_index] != null:
				add_parm_ui(instance_parm_dict, instance_containers[instance_index], asset, callbacks)
