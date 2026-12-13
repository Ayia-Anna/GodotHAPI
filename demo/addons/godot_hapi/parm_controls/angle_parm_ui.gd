@tool
class_name HoudiniAngleParmUI
extends HBoxContainer

## Interactive angle dial + degree SpinBox for Houdini
## HAPI_PRM_SCRIPT_TYPE_ANGLE (2) parameters.

signal value_changed(param_name: String, value: Variant)

var label: Label
var dial: _AngleDial
var spin_box: SpinBox

var param: Dictionary = {}
var cook_on_release: bool = true
var _initializing: bool = true


class _AngleDial extends Control:
	signal angle_changed(degrees: float, committed: bool)

	var angle_deg: float = 0.0
	var disabled: bool = false
	var _dragging: bool = false

	func _init() -> void:
		custom_minimum_size = Vector2(28, 28)

	func _draw() -> void:
		var center := size * 0.5
		var radius := minf(size.x, size.y) * 0.5 - 2.0
		var ring_col := Color(0.45, 0.50, 0.58) if not disabled else Color(0.32, 0.34, 0.38)
		draw_circle(center, radius, Color(0.14, 0.15, 0.18))
		draw_arc(center, radius, 0.0, TAU, 24, ring_col, 1.5, true)
		var rad := deg_to_rad(angle_deg)
		var tip := center + Vector2(cos(rad), -sin(rad)) * (radius - 2.0)
		var needle_col := Color(0.45, 0.78, 1.0) if not disabled else Color(0.55, 0.55, 0.58)
		draw_line(center, tip, needle_col, 2.0, true)
		draw_circle(tip, 2.5, Color(1.0, 0.85, 0.35))

	func _gui_input(event: InputEvent) -> void:
		if disabled:
			return
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				_dragging = true
				_update_from_pos(event.position, false)
				accept_event()
			elif _dragging:
				_dragging = false
				angle_changed.emit(angle_deg, true)
				accept_event()
		elif event is InputEventMouseMotion and _dragging:
			_update_from_pos(event.position, false)
			accept_event()

	func _update_from_pos(pos: Vector2, committed: bool) -> void:
		var delta := pos - size * 0.5
		if delta.length_squared() < 1.0:
			return
		var deg := rad_to_deg(atan2(-delta.y, delta.x))
		if deg < 0.0:
			deg += 360.0
		angle_deg = snappedf(deg, 0.5)
		queue_redraw()
		angle_changed.emit(angle_deg, committed)


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL

	label = Label.new()
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.clip_text = true
	add_child(label)

	dial = _AngleDial.new()
	dial.angle_changed.connect(_on_dial_changed)
	add_child(dial)

	spin_box = SpinBox.new()
	spin_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spin_box.step = 0.1
	spin_box.suffix = "°"
	spin_box.value_changed.connect(_on_spin_changed)
	add_child(spin_box)


func setup(_param: Dictionary) -> void:
	_initializing = true
	param = _param.duplicate(true)
	label.text = str(param.get("label", param.get("name", "Angle")))
	label.visible = not bool(param.get("label_none", false))
	visible = bool(param.get("visible", true))

	var help_text := str(param.get("help", ""))
	if not help_text.is_empty():
		tooltip_text = help_text

	spin_box.min_value = float(param.get("min", -360.0))
	spin_box.max_value = float(param.get("max", 360.0))
	spin_box.allow_lesser = not bool(param.get("has_min", false))
	spin_box.allow_greater = not bool(param.get("has_max", false))

	var unit := str(param.get("unit", ""))
	spin_box.suffix = (" " + unit) if not unit.is_empty() else "°"

	var vals: Array = param.get("values", [0.0])
	var deg := float(vals[0]) if not vals.is_empty() else 0.0
	spin_box.value = deg
	dial.angle_deg = deg
	var is_disabled := bool(param.get("disabled", false))
	spin_box.editable = not is_disabled
	dial.disabled = is_disabled
	dial.queue_redraw()
	_initializing = false


func _on_dial_changed(deg: float, committed: bool) -> void:
	if _initializing:
		return
	var clamped := deg
	if not spin_box.allow_lesser:
		clamped = maxf(clamped, spin_box.min_value)
	if not spin_box.allow_greater:
		clamped = minf(clamped, spin_box.max_value)
	_initializing = true
	spin_box.value = clamped
	_initializing = false
	if committed or not cook_on_release:
		param["values"] = [clamped]
		value_changed.emit(str(param.get("name", "")), clamped)


func _on_spin_changed(val: float) -> void:
	if _initializing:
		return
	dial.angle_deg = val
	dial.queue_redraw()
	param["values"] = [val]
	value_changed.emit(str(param.get("name", "")), val)
