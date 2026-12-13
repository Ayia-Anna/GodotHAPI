@tool
class_name HoudiniButtonStripParmUI
extends HBoxContainer

## Horizontal button strip control for Houdini Button Strip / Icon Strip parameters.
## Supports both single-selection (Normal) and multi-selection bitmask (Toggle) modes.

signal value_changed(param_name: String, value: Variant)

const CHOICE_LIST_TOGGLE := 4
const SCRIPT_TYPE_ICONSTRIP := 42

var label: Label
var strip_box: HBoxContainer
var buttons: Array[Button] = []
var param: Dictionary = {}
var _is_bitmask: bool = false
var _initializing: bool = true


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL

	label = Label.new()
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.clip_text = true
	add_child(label)

	strip_box = HBoxContainer.new()
	strip_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(strip_box)


func setup(_param: Dictionary) -> void:
	_initializing = true
	param = _param.duplicate(true)
	label.text = str(param.get("label", param.get("name", "Strip")))
	label.visible = not bool(param.get("label_none", false))
	visible = bool(param.get("visible", true))

	var help_text := str(param.get("help", ""))
	if not help_text.is_empty():
		tooltip_text = help_text

	for child in strip_box.get_children():
		strip_box.remove_child(child)
		child.queue_free()
	buttons.clear()

	_is_bitmask = int(param.get("choice_list_type", 0)) == CHOICE_LIST_TOGGLE
	var choices: Array = param.get("choices", [])
	var vals: Array = param.get("values", [0])
	var current_val := int(vals[0]) if not vals.is_empty() else 0
	var is_disabled := bool(param.get("disabled", false))

	var is_icon_strip := int(param.get("script_type", -1)) == SCRIPT_TYPE_ICONSTRIP
	for i in range(choices.size()):
		var c: Dictionary = choices[i]
		var btn := Button.new()
		btn.text = str(c.get("label", c.get("value", str(i))))
		if is_icon_strip:
			var icon_tex := _resolve_choice_icon(c)
			if icon_tex != null:
				btn.icon = icon_tex
		btn.toggle_mode = true
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.disabled = is_disabled
		if _is_bitmask:
			btn.button_pressed = (current_val & (1 << i)) != 0
		else:
			btn.button_pressed = (current_val == i)
		btn.toggled.connect(_on_button_toggled.bind(i))
		strip_box.add_child(btn)
		buttons.append(btn)

	_initializing = false


func _on_button_toggled(pressed: bool, index: int) -> void:
	if _initializing:
		return

	var new_val := 0
	if _is_bitmask:
		for i in range(buttons.size()):
			if buttons[i].button_pressed:
				new_val |= (1 << i)
	else:
		if not pressed:
			# Keep one option active in single-select strip.
			_initializing = true
			buttons[index].button_pressed = true
			_initializing = false
			return
		_initializing = true
		for i in range(buttons.size()):
			buttons[i].button_pressed = (i == index)
		_initializing = false
		new_val = index

	param["values"] = [new_val]
	value_changed.emit(str(param.get("name", "")), new_val)


func _resolve_choice_icon(choice: Dictionary) -> Texture2D:
	var icon_key := str(choice.get("icon", ""))
	if icon_key.is_empty():
		var val_str := str(choice.get("value", ""))
		if val_str.begins_with("res://"):
			icon_key = val_str
	if icon_key.is_empty():
		return null
	if icon_key.begins_with("res://") and ResourceLoader.exists(icon_key):
		var res := ResourceLoader.load(icon_key)
		if res is Texture2D:
			return res
	if has_theme_icon(icon_key, &"EditorIcons"):
		return get_theme_icon(icon_key, &"EditorIcons")
	return null
