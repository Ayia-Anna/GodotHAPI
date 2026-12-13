@tool
class_name HoudiniStringTupleParmUI
extends HBoxContainer

## Multi-component String parameter control (size > 1), emitting a PackedStringArray.

signal value_changed(param_name: String, value: Variant)

var label: Label
var fields_box: HBoxContainer
var line_edits: Array[LineEdit] = []
var param: Dictionary = {}
var _last_emitted: PackedStringArray = PackedStringArray()
var _initializing: bool = true


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL

	label = Label.new()
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.clip_text = true
	add_child(label)

	fields_box = HBoxContainer.new()
	fields_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(fields_box)


func setup(_param: Dictionary) -> void:
	_initializing = true
	param = _param.duplicate(true)
	label.text = str(param.get("label", param.get("name", "Strings")))
	label.visible = not bool(param.get("label_none", false))
	visible = bool(param.get("visible", true))

	var help_text := str(param.get("help", ""))
	if not help_text.is_empty():
		tooltip_text = help_text

	for child in fields_box.get_children():
		fields_box.remove_child(child)
		child.queue_free()
	line_edits.clear()

	var vals: Array = param.get("values", [])
	var count := maxi(int(param.get("size", vals.size())), 1)
	var is_disabled := bool(param.get("disabled", false))
	_last_emitted.resize(count)

	for i in range(count):
		var le := LineEdit.new()
		le.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var s := str(vals[i]) if i < vals.size() else ""
		le.text = s
		le.editable = not is_disabled
		le.text_submitted.connect(_on_field_committed)
		le.focus_exited.connect(_commit_all)
		fields_box.add_child(le)
		line_edits.append(le)
		_last_emitted[i] = s

	_initializing = false


func _on_field_committed(_text: String) -> void:
	_commit_all()


func _commit_all() -> void:
	if _initializing:
		return
	var arr := PackedStringArray()
	arr.resize(line_edits.size())
	var changed := arr.size() != _last_emitted.size()
	for i in range(line_edits.size()):
		arr[i] = line_edits[i].text
		if not changed and arr[i] != _last_emitted[i]:
			changed = true
	if not changed:
		return
	_last_emitted = arr.duplicate()
	param["values"] = Array(arr)
	value_changed.emit(str(param.get("name", "")), arr)
