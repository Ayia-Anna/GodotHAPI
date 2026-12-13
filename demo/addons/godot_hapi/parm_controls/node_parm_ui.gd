@tool
class_name HoudiniNodeParmUI
extends HBoxContainer

## Operator Path control for HAPI_PARMTYPE_NODE parameters.
## Accepts typed Houdini operator paths or drag-and-drop of Godot SceneTree nodes.

signal value_changed(param_name: String, value: Variant)

var label: Label
var line_edit: LineEdit
var clear_button: Button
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
	line_edit.placeholder_text = "Operator path (or drop Node)"
	line_edit.text_submitted.connect(_on_submitted)
	line_edit.focus_exited.connect(_on_focus_exited)
	add_child(line_edit)

	clear_button = Button.new()
	clear_button.text = "X"
	clear_button.tooltip_text = "Clear operator path"
	clear_button.pressed.connect(_on_clear_pressed)
	add_child(clear_button)


func setup(_param: Dictionary) -> void:
	_initializing = true
	param = _param.duplicate(true)
	label.text = str(param.get("label", param.get("name", "Operator Path")))
	label.visible = not bool(param.get("label_none", false))
	visible = bool(param.get("visible", true))

	var help_text := str(param.get("help", ""))
	if not help_text.is_empty():
		tooltip_text = help_text

	var vals: Array = param.get("values", [""])
	line_edit.text = str(vals[0]) if not vals.is_empty() else ""

	var is_disabled := bool(param.get("disabled", false))
	line_edit.editable = not is_disabled
	clear_button.disabled = is_disabled
	_initializing = false


func _can_drop_data(_at_position: Vector2, data: Variant) -> bool:
	return data is Dictionary and data.get("type", "") == "nodes"


func _drop_data(_at_position: Vector2, data: Variant) -> void:
	if not (data is Dictionary) or not data.has("nodes"):
		return
	var nodes: Array = data["nodes"]
	if nodes.is_empty():
		return
	var path_str := str(nodes[0])
	line_edit.text = path_str
	_commit(path_str)


func _commit(val: String) -> void:
	if _initializing:
		return
	var vals: Array = param.get("values", [""])
	if not vals.is_empty() and str(vals[0]) == val:
		return
	param["values"] = [val]
	value_changed.emit(str(param.get("name", "")), val)


func _on_submitted(new_text: String) -> void:
	_commit(new_text)


func _on_focus_exited() -> void:
	_commit(line_edit.text)


func _on_clear_pressed() -> void:
	line_edit.text = ""
	_commit("")
