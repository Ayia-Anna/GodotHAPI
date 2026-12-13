@tool
extends Control

signal value_changed(param_name: String, value: Variant)

@onready var label = $HBoxContainer/Label
@onready var line_edit = $HBoxContainer/LineEdit

var param: Dictionary = {}
var initializing = true
var cook_on_release: bool = true
var _last_emitted: String = ""

func _ready():
	if not label or not line_edit:
		push_error("StringParmUI: One or more nodes are null. Check scene structure: Label=%s, LineEdit=%s" % [label, line_edit])
		return
	line_edit.text_changed.connect(_on_text_changed)
	line_edit.text_submitted.connect(_on_text_committed)
	line_edit.focus_exited.connect(_on_focus_exited)

func setup(_param: Dictionary):
	initializing = true
	if not label:
		push_error("StringParmUI: Label node is null. Cannot set label text.")
		return
	if not line_edit:
		push_error("StringParmUI: LineEdit node is null. Cannot set value.")
		return
	
	param = _param.duplicate()
	label.text = param.get("label", "Unnamed")
	var initial_text: String = str(param.get("values", [""])[0]) if not param.get("values", []).is_empty() else ""
	_last_emitted = initial_text
	line_edit.text = initial_text
	
	if param.get("has_max", false):
		line_edit.max_length = int(param.get("max", 0))
	if param.get("has_min", false):
		line_edit.placeholder_text = "Min length: " + str(param.get("min", 0))
	
	visible = param.get("visible", true)
	
	if param.get("help", ""):
		tooltip_text = param["help"]
	
	if Engine.is_editor_hint():
		queue_redraw()
	initializing = false

func _on_text_changed(new_text: String):
	if initializing:
		return
	if not line_edit:
		push_error("StringParmUI: LineEdit node is null. Cannot update value.")
		return
	
	if param.get("has_min", false) and new_text.length() < param.get("min", 0):
		line_edit.add_theme_color_override("font_color", Color.RED)
	else:
		line_edit.remove_theme_color_override("font_color")
	
	if not cook_on_release:
		_commit_text(new_text)


func _on_text_committed(new_text: String) -> void:
	if initializing:
		return
	_commit_text(new_text)


func _on_focus_exited() -> void:
	if initializing or not line_edit:
		return
	_commit_text(line_edit.text)


func _commit_text(new_text: String) -> void:
	if new_text == _last_emitted:
		return
	_last_emitted = new_text
	param["values"] = [new_text]
	value_changed.emit(param.get("name", ""), new_text)
	
	
