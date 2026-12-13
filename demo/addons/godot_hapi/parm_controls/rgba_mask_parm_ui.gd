@tool
class_name HoudiniRGBAMaskParmUI
extends HBoxContainer

## 4-channel bitmask toggle strip [R][G][B][A] for Houdini
## HAPI_PRM_SCRIPT_TYPE_RGBAMASK (31) parameters.

signal value_changed(param_name: String, value: Variant)

const CHANNEL_LABELS := ["R", "G", "B", "A"]
const CHANNEL_COLORS := [
	Color(0.95, 0.35, 0.35),
	Color(0.35, 0.90, 0.45),
	Color(0.35, 0.65, 1.0),
	Color(0.85, 0.85, 0.90),
]

var label: Label
var buttons_box: HBoxContainer
var channel_buttons: Array[Button] = []
var param: Dictionary = {}
var _initializing: bool = true


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL

	label = Label.new()
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.clip_text = true
	add_child(label)

	buttons_box = HBoxContainer.new()
	buttons_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(buttons_box)

	for i in range(4):
		var btn := Button.new()
		btn.text = CHANNEL_LABELS[i]
		btn.toggle_mode = true
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.add_theme_color_override("font_pressed_color", CHANNEL_COLORS[i])
		btn.toggled.connect(_on_channel_toggled.bind(i))
		buttons_box.add_child(btn)
		channel_buttons.append(btn)


func setup(_param: Dictionary) -> void:
	_initializing = true
	param = _param.duplicate(true)
	label.text = str(param.get("label", param.get("name", "Mask")))
	label.visible = not bool(param.get("label_none", false))
	visible = bool(param.get("visible", true))

	var help_text := str(param.get("help", ""))
	if not help_text.is_empty():
		tooltip_text = help_text

	var vals: Array = param.get("values", [15])
	var mask := int(vals[0]) if not vals.is_empty() else 15
	var is_disabled := bool(param.get("disabled", false))
	for i in range(4):
		channel_buttons[i].button_pressed = (mask & (1 << i)) != 0
		channel_buttons[i].disabled = is_disabled

	_initializing = false


func get_mask() -> int:
	var mask := 0
	for i in range(4):
		if channel_buttons[i].button_pressed:
			mask |= (1 << i)
	return mask


func _on_channel_toggled(_pressed: bool, _idx: int) -> void:
	if _initializing:
		return
	var mask := get_mask()
	param["values"] = [mask]
	value_changed.emit(str(param.get("name", "")), mask)
