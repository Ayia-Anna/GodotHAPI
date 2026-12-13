@tool
class_name HoudiniResourceParmUI
extends VBoxContainer

## Godot Resource Reference parameter control triggered by parameter tags
## (godot_resource, godot_resource, houdini_resource_type, heu_asset_path, unreal_ref).
##
## Uses Godot's native EditorResourcePicker inside the editor (thumbnail preview,
## drag-and-drop, type filtering) with a graceful LineEdit fallback outside the editor.

signal value_changed(param_name: String, value: Variant)

var header_row: HBoxContainer
var label: Label
var picker_host: HBoxContainer
var resource_picker: Control
var line_edit: LineEdit
var clear_button: Button

var param: Dictionary = {}
var base_type: String = "Resource"
var _last_emitted: String = ""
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

	picker_host = HBoxContainer.new()
	picker_host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(picker_host)

	if Engine.is_editor_hint() and ClassDB.class_exists("EditorResourcePicker"):
		var picker: Object = ClassDB.instantiate("EditorResourcePicker")
		if picker is Control:
			resource_picker = picker
			resource_picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			resource_picker.connect("resource_changed", _on_resource_picked)
			picker_host.add_child(resource_picker)

	line_edit = LineEdit.new()
	line_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line_edit.placeholder_text = "res://..."
	line_edit.text_submitted.connect(_on_path_committed)
	line_edit.focus_exited.connect(_on_focus_exited)
	picker_host.add_child(line_edit)

	clear_button = Button.new()
	clear_button.text = "x"
	clear_button.tooltip_text = "Clear resource reference"
	clear_button.pressed.connect(_on_clear_pressed)
	picker_host.add_child(clear_button)


func setup(_param: Dictionary) -> void:
	_initializing = true
	param = _param.duplicate(true)
	label.text = str(param.get("label", param.get("name", "Resource")))
	label.visible = not bool(param.get("label_none", false))
	visible = bool(param.get("visible", true))

	var help_text := str(param.get("help", ""))
	if not help_text.is_empty():
		tooltip_text = help_text

	base_type = str(param.get("resource_type", "Resource"))
	if base_type.is_empty():
		base_type = "Resource"

	var vals: Array = param.get("values", [""])
	var path := str(vals[0]) if not vals.is_empty() else ""
	_last_emitted = path
	line_edit.text = path

	if resource_picker != null:
		resource_picker.set("base_type", base_type)
		var loaded: Resource = null
		if not path.is_empty() and ResourceLoader.exists(path):
			loaded = ResourceLoader.load(path)
		resource_picker.set("edited_resource", loaded)
		resource_picker.set("editable", not bool(param.get("disabled", false)))

	var is_disabled := bool(param.get("disabled", false))
	line_edit.editable = not is_disabled
	clear_button.disabled = is_disabled
	_initializing = false


func set_resource_path(path: String) -> void:
	line_edit.text = path
	if resource_picker != null:
		var loaded: Resource = ResourceLoader.load(path) if (not path.is_empty() and ResourceLoader.exists(path)) else null
		resource_picker.set("edited_resource", loaded)
	_commit_path(path)


func _on_resource_picked(res: Resource) -> void:
	if _initializing:
		return
	var path := res.resource_path if res != null else ""
	line_edit.text = path
	_commit_path(path)


func _on_path_committed(new_path: String) -> void:
	if _initializing:
		return
	if resource_picker != null:
		var loaded: Resource = ResourceLoader.load(new_path) if (not new_path.is_empty() and ResourceLoader.exists(new_path)) else null
		resource_picker.set("edited_resource", loaded)
	_commit_path(new_path)


func _on_focus_exited() -> void:
	if _initializing:
		return
	_on_path_committed(line_edit.text)


func _on_clear_pressed() -> void:
	if _initializing:
		return
	set_resource_path("")


func _commit_path(path: String) -> void:
	if path == _last_emitted:
		return
	_last_emitted = path
	param["values"] = [path]
	value_changed.emit(str(param.get("name", "")), path)
