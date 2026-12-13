@tool
class_name HoudiniFileParmUI
extends HBoxContainer

## File / Geometry / Image / Directory path picker for HAPI_PARMTYPE_PATH_FILE* parameters.

signal value_changed(param_name: String, value: Variant)

const PARM_TYPE_FILE_GEO := 8
const PARM_TYPE_FILE_IMAGE := 9
const PARM_TYPE_FILE_DIR := 16
const HAPI_PERMISSIONS_WRITE_ONLY := 3

var label: Label
var line_edit: LineEdit
var browse_button: Button
var param: Dictionary = {}
var _initializing: bool = true


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL

	label = Label.new()
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.clip_text = true
	add_child(label)

	line_edit = LineEdit.new()
	line_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line_edit.size_flags_stretch_ratio = 1.6
	line_edit.text_submitted.connect(_on_text_submitted)
	line_edit.focus_exited.connect(_on_focus_exited)
	add_child(line_edit)

	browse_button = Button.new()
	browse_button.text = "..."
	browse_button.tooltip_text = "Browse filesystem"
	browse_button.pressed.connect(_on_browse_pressed)
	add_child(browse_button)


func setup(_param: Dictionary) -> void:
	_initializing = true
	param = _param.duplicate(true)
	label.text = str(param.get("label", param.get("name", "File")))
	label.visible = not bool(param.get("label_none", false))
	visible = bool(param.get("visible", true))

	var help_text := str(param.get("help", ""))
	if not help_text.is_empty():
		tooltip_text = help_text

	var vals: Array = param.get("values", [""])
	line_edit.text = str(vals[0]) if not vals.is_empty() else ""

	var is_disabled := bool(param.get("disabled", false))
	line_edit.editable = not is_disabled
	browse_button.disabled = is_disabled
	_initializing = false


func _commit_path(path: String) -> void:
	if _initializing:
		return
	var vals: Array = param.get("values", [""])
	if not vals.is_empty() and str(vals[0]) == path:
		return
	param["values"] = [path]
	value_changed.emit(str(param.get("name", "")), path)


func _on_text_submitted(new_text: String) -> void:
	_commit_path(new_text)


func _on_focus_exited() -> void:
	_commit_path(line_edit.text)


func _on_browse_pressed() -> void:
	var ptype: int = int(param.get("type", 7))
	var perms: int = int(param.get("permissions", 0))
	var dialog := FileDialog.new()
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.title = "Select " + label.text

	if ptype == PARM_TYPE_FILE_DIR:
		dialog.file_mode = FileDialog.FILE_MODE_OPEN_DIR
		dialog.dir_selected.connect(_on_dialog_selected)
	elif perms == HAPI_PERMISSIONS_WRITE_ONLY:
		dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
		dialog.file_selected.connect(_on_dialog_selected)
	else:
		dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
		dialog.file_selected.connect(_on_dialog_selected)

	var filter := _build_filter(ptype, str(param.get("type_info", "")))
	if not filter.is_empty() and ptype != PARM_TYPE_FILE_DIR:
		dialog.add_filter(filter)

	if not line_edit.text.is_empty():
		dialog.current_path = line_edit.text

	dialog.close_requested.connect(dialog.queue_free)
	add_child(dialog)
	dialog.popup_centered_ratio(0.6)


func _on_dialog_selected(path: String) -> void:
	line_edit.text = path
	_commit_path(path)


static func _build_filter(ptype: int, type_info: String) -> String:
	var trimmed := type_info.strip_edges()
	if not trimmed.is_empty():
		var parts := trimmed.split(" ", false)
		return ", ".join(parts) + " ; Files"
	if ptype == PARM_TYPE_FILE_GEO:
		return "*.bgeo, *.bgeo.sc, *.geo, *.obj, *.fbx, *.gltf, *.glb, *.usd, *.usda, *.usdc ; Geometry Files"
	if ptype == PARM_TYPE_FILE_IMAGE:
		return "*.png, *.jpg, *.jpeg, *.exr, *.hdr, *.tga, *.webp ; Image Files"
	return ""
