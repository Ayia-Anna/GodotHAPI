@tool
class_name HoudiniChoiceParmUI
extends HBoxContainer

## Dropdown menu control for Houdini Int and String choice lists (Normal, Mini, Replace).

signal value_changed(param_name: String, value: Variant)

const CHOICE_LIST_REPLACE := 3
const PARM_TYPE_STRING := 6

var label: Label
var line_edit: LineEdit
var dropdown: OptionButton
var param: Dictionary = {}
var _choices: Array = []
var _is_string_menu: bool = false
var _is_replaceable: bool = false
var _use_token_as_int: bool = false
var _initializing: bool = true


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL

	label = Label.new()
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.clip_text = true
	add_child(label)

	line_edit = LineEdit.new()
	line_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line_edit.visible = false
	line_edit.text_submitted.connect(_on_line_submitted)
	add_child(line_edit)

	dropdown = OptionButton.new()
	dropdown.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dropdown.item_selected.connect(_on_item_selected)
	add_child(dropdown)


func setup(_param: Dictionary) -> void:
	_initializing = true
	param = _param.duplicate(true)
	label.text = str(param.get("label", param.get("name", "Choice")))
	label.visible = not bool(param.get("label_none", false))
	visible = bool(param.get("visible", true))

	var help_text := str(param.get("help", ""))
	if not help_text.is_empty():
		tooltip_text = help_text

	var ptype: int = int(param.get("type", 0))
	_is_string_menu = ptype >= PARM_TYPE_STRING
	_is_replaceable = int(param.get("choice_list_type", 0)) == CHOICE_LIST_REPLACE
	_use_token_as_int = bool(param.get("use_menu_item_token_as_value", false))
	_choices = param.get("choices", [])

	line_edit.visible = _is_replaceable and _is_string_menu
	dropdown.clear()
	for i in range(_choices.size()):
		var c: Dictionary = _choices[i]
		var item_label := str(c.get("label", c.get("value", str(i))))
		dropdown.add_item(item_label, i)

	var vals: Array = param.get("values", [])
	var current_val: Variant = vals[0] if not vals.is_empty() else ("" if _is_string_menu else 0)

	if _is_string_menu:
		var current_str := str(current_val)
		line_edit.text = current_str
		var matched := -1
		for i in range(_choices.size()):
			if str(_choices[i].get("value", "")) == current_str:
				matched = i
				break
		if matched >= 0:
			dropdown.select(matched)
	else:
		var current_int := int(current_val)
		var matched := -1
		if _use_token_as_int:
			for i in range(_choices.size()):
				if str(_choices[i].get("value", "")).is_valid_int() and int(_choices[i]["value"]) == current_int:
					matched = i
					break
		if matched < 0 and current_int >= 0 and current_int < dropdown.get_item_count():
			matched = current_int
		if matched >= 0:
			dropdown.select(matched)

	var is_disabled := bool(param.get("disabled", false))
	dropdown.disabled = is_disabled
	line_edit.editable = not is_disabled
	_initializing = false


func _on_item_selected(index: int) -> void:
	if _initializing or index < 0 or index >= _choices.size():
		return
	var choice: Dictionary = _choices[index]
	var parm_name := str(param.get("name", ""))
	if _is_string_menu:
		var token := str(choice.get("value", ""))
		line_edit.text = token
		param["values"] = [token]
		value_changed.emit(parm_name, token)
	else:
		var out_int := index
		if _use_token_as_int and str(choice.get("value", "")).is_valid_int():
			out_int = int(choice["value"])
		param["values"] = [out_int]
		value_changed.emit(parm_name, out_int)


func _on_line_submitted(new_text: String) -> void:
	if _initializing:
		return
	param["values"] = [new_text]
	value_changed.emit(str(param.get("name", "")), new_text)
