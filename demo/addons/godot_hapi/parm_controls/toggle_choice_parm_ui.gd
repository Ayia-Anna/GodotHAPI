@tool
class_name HoudiniToggleChoiceParmUI
extends HBoxContainer

## Multi-select string choice control for HAPI_CHOICELISTTYPE_TOGGLE
## (e.g. Houdini Group and Attribute selectors where checked items are
## combined into a space-separated token string).

signal value_changed(param_name: String, value: Variant)

var label: Label
var line_edit: LineEdit
var menu_button: MenuButton
var param: Dictionary = {}
var _choices: Array = []
var _last_emitted: String = ""
var _initializing: bool = true


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL

	label = Label.new()
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.clip_text = true
	add_child(label)

	line_edit = LineEdit.new()
	line_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line_edit.text_submitted.connect(_on_text_committed)
	line_edit.focus_exited.connect(_on_focus_exited)
	add_child(line_edit)

	menu_button = MenuButton.new()
	menu_button.text = "Select"
	menu_button.flat = false
	var popup := menu_button.get_popup()
	popup.hide_on_checkable_item_selection = false
	popup.id_pressed.connect(_on_popup_id_pressed)
	add_child(menu_button)


func setup(_param: Dictionary) -> void:
	_initializing = true
	param = _param.duplicate(true)
	label.text = str(param.get("label", param.get("name", "Groups")))
	label.visible = not bool(param.get("label_none", false))
	visible = bool(param.get("visible", true))

	var help_text := str(param.get("help", ""))
	if not help_text.is_empty():
		tooltip_text = help_text

	_choices = param.get("choices", [])
	var vals: Array = param.get("values", [""])
	var current_str := str(vals[0]) if not vals.is_empty() else ""
	_last_emitted = current_str
	line_edit.text = current_str

	var popup := menu_button.get_popup()
	popup.clear()
	for i in range(_choices.size()):
		var c: Dictionary = _choices[i]
		var item_label := str(c.get("label", c.get("value", str(i))))
		popup.add_check_item(item_label, i)
	_sync_popup_checks(current_str)

	var is_disabled := bool(param.get("disabled", false))
	line_edit.editable = not is_disabled
	menu_button.disabled = is_disabled
	_initializing = false


func toggle_choice_index(index: int) -> void:
	_on_popup_id_pressed(index)


func _parse_tokens(text: String) -> PackedStringArray:
	var raw := text.strip_edges().split(" ", false)
	var out := PackedStringArray()
	for tok in raw:
		var cleaned := tok.strip_edges()
		if not cleaned.is_empty() and not out.has(cleaned):
			out.append(cleaned)
	return out


func _sync_popup_checks(text: String) -> void:
	var active := _parse_tokens(text)
	var popup := menu_button.get_popup()
	for i in range(_choices.size()):
		var token := str(_choices[i].get("value", ""))
		popup.set_item_checked(i, active.has(token))


func _on_popup_id_pressed(id: int) -> void:
	if _initializing or id < 0 or id >= _choices.size():
		return
	var token := str(_choices[id].get("value", ""))
	if token.is_empty():
		return

	var tokens := _parse_tokens(line_edit.text)
	var next_tokens := PackedStringArray()
	var existed := false
	for tok in tokens:
		if tok == token:
			existed = true
		else:
			next_tokens.append(tok)
	if not existed:
		next_tokens.append(token)

	var combined := " ".join(next_tokens)
	line_edit.text = combined
	_sync_popup_checks(combined)
	_commit_value(combined)


func _on_text_committed(new_text: String) -> void:
	if _initializing:
		return
	_sync_popup_checks(new_text)
	_commit_value(new_text)


func _on_focus_exited() -> void:
	if _initializing:
		return
	_sync_popup_checks(line_edit.text)
	_commit_value(line_edit.text)


func _commit_value(new_text: String) -> void:
	if new_text == _last_emitted:
		return
	_last_emitted = new_text
	param["values"] = [new_text]
	value_changed.emit(str(param.get("name", "")), new_text)
