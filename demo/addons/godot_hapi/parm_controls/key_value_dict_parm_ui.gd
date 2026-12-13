@tool
class_name HoudiniKeyValueDictParmUI
extends VBoxContainer

## Interactive Key-Value Dictionary table editor for Houdini
## HAPI_PRM_SCRIPT_TYPE_KEY_VALUE_DICT (29) parameters (stored as JSON objects).

signal value_changed(param_name: String, value: Variant)

var header_row: HBoxContainer
var label: Label
var add_button: Button
var rows_vbox: VBoxContainer

var param: Dictionary = {}
var entries: Array[Dictionary] = []
var _is_disabled: bool = false
var _initializing: bool = true


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL

	header_row = HBoxContainer.new()
	header_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(header_row)

	label = Label.new()
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.clip_text = true
	header_row.add_child(label)

	add_button = Button.new()
	add_button.text = "+ Key"
	add_button.pressed.connect(_on_add_entry)
	header_row.add_child(add_button)

	rows_vbox = VBoxContainer.new()
	rows_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(rows_vbox)


func setup(_param: Dictionary) -> void:
	_initializing = true
	param = _param.duplicate(true)
	label.text = str(param.get("label", param.get("name", "Dictionary")))
	label.visible = not bool(param.get("label_none", false))
	visible = bool(param.get("visible", true))

	var help_text := str(param.get("help", ""))
	if not help_text.is_empty():
		tooltip_text = help_text

	_is_disabled = bool(param.get("disabled", false))
	add_button.disabled = _is_disabled

	entries.clear()
	var vals: Array = param.get("values", [""])
	var raw_json := str(vals[0]) if not vals.is_empty() else ""
	if not raw_json.strip_edges().is_empty():
		var parsed: Variant = JSON.parse_string(raw_json)
		if parsed is Dictionary:
			for k in parsed.keys():
				entries.append({
					"key": str(k),
					"value": str(parsed[k]),
				})

	_rebuild_rows()
	_initializing = false


func add_entry(key: String, value: String) -> void:
	entries.append({"key": key, "value": value})
	_rebuild_rows()
	_emit_dict()


func remove_entry(index: int) -> void:
	if index < 0 or index >= entries.size():
		return
	entries.remove_at(index)
	_rebuild_rows()
	_emit_dict()


func _rebuild_rows() -> void:
	for child in rows_vbox.get_children():
		rows_vbox.remove_child(child)
		child.queue_free()

	for i in range(entries.size()):
		var row := HBoxContainer.new()
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL

		var key_edit := LineEdit.new()
		key_edit.placeholder_text = "key"
		key_edit.text = str(entries[i]["key"])
		key_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		key_edit.editable = not _is_disabled
		key_edit.text_submitted.connect(_on_key_committed.bind(i))
		key_edit.focus_exited.connect(func() -> void: _on_key_committed(key_edit.text, i))
		row.add_child(key_edit)

		var sep := Label.new()
		sep.text = ":"
		row.add_child(sep)

		var val_edit := LineEdit.new()
		val_edit.placeholder_text = "value"
		val_edit.text = str(entries[i]["value"])
		val_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		val_edit.editable = not _is_disabled
		val_edit.text_submitted.connect(_on_value_committed.bind(i))
		val_edit.focus_exited.connect(func() -> void: _on_value_committed(val_edit.text, i))
		row.add_child(val_edit)

		var rm_btn := Button.new()
		rm_btn.text = "x"
		rm_btn.disabled = _is_disabled
		rm_btn.pressed.connect(remove_entry.bind(i))
		row.add_child(rm_btn)

		rows_vbox.add_child(row)


func _on_add_entry() -> void:
	if _initializing:
		return
	add_entry("key_%d" % entries.size(), "")


func _on_key_committed(new_key: String, idx: int) -> void:
	if _initializing or idx < 0 or idx >= entries.size():
		return
	if entries[idx]["key"] == new_key:
		return
	entries[idx]["key"] = new_key
	_emit_dict()


func _on_value_committed(new_val: String, idx: int) -> void:
	if _initializing or idx < 0 or idx >= entries.size():
		return
	if entries[idx]["value"] == new_val:
		return
	entries[idx]["value"] = new_val
	_emit_dict()


func _emit_dict() -> void:
	var out: Dictionary = {}
	for e in entries:
		var k := str(e["key"])
		if not k.is_empty():
			out[k] = str(e["value"])
	var json_str := JSON.stringify(out)
	param["values"] = [json_str]
	value_changed.emit(str(param.get("name", "")), json_str)
