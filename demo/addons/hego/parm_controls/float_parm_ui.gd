@tool
extends Control

signal value_changed(param_name: String, value: Variant)

@onready var label = $HBoxContainer/Label
@onready var slider = $HBoxContainer/HSlider
@onready var spin_box = $HBoxContainer/SpinBox

var param: Dictionary = {}
var initializing = true
var cook_on_release: bool = true
var _dragging_slider: bool = false

func _ready():
	if not label or not slider or not spin_box:
		push_error("FloatParmUI: One or more nodes are null. Check scene structure: Label=%s, HSlider=%s, SpinBox=%s" % [label, slider, spin_box])
		return
	slider.value_changed.connect(_on_slider_value_changed)
	slider.drag_started.connect(_on_slider_drag_started)
	slider.drag_ended.connect(_on_slider_drag_ended)
	spin_box.value_changed.connect(_on_spin_box_value_changed)
	
	

func setup(_param: Dictionary):
	initializing = true
	if not label:
		push_error("FloatParmUI: Label node is null. Cannot set label text.")
		return
	if not slider or not spin_box:
		push_error("FloatParmUI: Slider or SpinBox node is null. Cannot set values.")
		return
	slider.step = 0.01
	spin_box.step = 0.01
	param = _param.duplicate()
	label.text = param.get("label", "Unnamed")
	
	# Prefer UI slider bounds when provided, while keeping hard limits on SpinBox
	var slider_min: float = float(param.get("ui_min", param.get("min", 0.0))) if bool(param.get("has_ui_min", false)) else float(param.get("min", 0.0))
	var slider_max: float = float(param.get("ui_max", param.get("max", 10.0))) if bool(param.get("has_ui_max", false)) else float(param.get("max", 10.0))
	if slider_max <= slider_min:
		slider_max = slider_min + 10.0
	slider.min_value = slider_min
	slider.max_value = slider_max
	spin_box.min_value = float(param.get("min", slider_min))
	spin_box.max_value = float(param.get("max", slider_max))
	
	# Enforce limits only if has_min/has_max is true
	slider.allow_lesser = not param.get("has_min", false)
	slider.allow_greater = not param.get("has_max", false)
	spin_box.allow_lesser = not param.get("has_min", false)
	spin_box.allow_greater = not param.get("has_max", false)

	# Logarithmic slider (Godot Range.exp_edit requires min_value > 0)
	var is_log := bool(param.get("is_logarithmic", false))
	if is_log and slider.max_value > 0.0:
		if slider.min_value <= 0.0:
			slider.min_value = 0.001
		slider.exp_edit = true
	else:
		slider.exp_edit = false

	var unit := str(param.get("unit", ""))
	spin_box.suffix = (" " + unit) if not unit.is_empty() else ""
	
	
	visible = param.get("visible", true)
	
	if param.get("help", ""):
		tooltip_text = param["help"]
		
	slider.value = param.get("values", [0.0])[0]
	spin_box.value = param.get("values", [0.0])[0]

	

	
	if Engine.is_editor_hint():
		queue_redraw()
	initializing = false

func _on_slider_drag_started() -> void:
	_dragging_slider = true


func _on_slider_drag_ended(changed: bool) -> void:
	_dragging_slider = false
	if initializing or not changed or not cook_on_release:
		return
	var val: float = slider.value
	param["values"] = [val]
	value_changed.emit(param.get("name", ""), val)


func _on_slider_value_changed(value: float):
	if not spin_box:
		push_error("FloatParmUI: SpinBox node is null. Cannot update value.")
		return
	if initializing:
		return
	if _dragging_slider and cook_on_release:
		initializing = true
		spin_box.value = value
		initializing = false
		param["values"] = [value]
		return
	spin_box.value = value
	param["values"] = [value]

func _on_spin_box_value_changed(value: float):
	if not slider:
		push_error("FloatParmUI: Slider node is null. Cannot update value.")
		return
	if initializing:
		return
	slider.value = value
	param["values"] = [value]
	value_changed.emit(param.get("name", ""), value)
