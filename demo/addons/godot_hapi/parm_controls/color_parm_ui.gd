@tool
class_name HoudiniColorParmUI
extends HBoxContainer

## Native Godot ColorPickerButton control for HAPI_PARMTYPE_COLOR (RGB / RGBA).

signal value_changed(param_name: String, value: Variant)

const SCRIPT_TYPE_HUECIRCLE := 21

var label: Label
var picker: ColorPickerButton
var param: Dictionary = {}
var is_hue_circle: bool = false
var _initializing: bool = true


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL

	label = Label.new()
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.clip_text = true
	add_child(label)

	picker = ColorPickerButton.new()
	picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	picker.custom_minimum_size = Vector2(90, 24)
	picker.color_changed.connect(_on_color_changed)
	add_child(picker)


func setup(_param: Dictionary) -> void:
	_initializing = true
	param = _param.duplicate(true)
	label.text = str(param.get("label", param.get("name", "Color")))
	label.visible = not bool(param.get("label_none", false))
	visible = bool(param.get("visible", true))

	var help_text := str(param.get("help", ""))
	if not help_text.is_empty():
		tooltip_text = help_text

	var size: int = int(param.get("size", 3))
	picker.edit_alpha = size >= 4
	is_hue_circle = int(param.get("script_type", -1)) == SCRIPT_TYPE_HUECIRCLE
	var color_picker := picker.get_picker()
	if color_picker != null:
		color_picker.picker_shape = ColorPicker.SHAPE_HSV_WHEEL if is_hue_circle else ColorPicker.SHAPE_HSV_RECTANGLE

	var vals: Array = param.get("values", [])
	var r := float(vals[0]) if vals.size() > 0 else 0.0
	var g := float(vals[1]) if vals.size() > 1 else 0.0
	var b := float(vals[2]) if vals.size() > 2 else 0.0
	var a := float(vals[3]) if vals.size() > 3 else 1.0
	picker.color = Color(r, g, b, a)
	picker.disabled = bool(param.get("disabled", false))
	_initializing = false


func _on_color_changed(new_color: Color) -> void:
	if _initializing:
		return
	param["values"] = [new_color.r, new_color.g, new_color.b, new_color.a]
	value_changed.emit(str(param.get("name", "")), new_color)
