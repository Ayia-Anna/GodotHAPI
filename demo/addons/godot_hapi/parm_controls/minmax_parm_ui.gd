@tool
class_name HoudiniMinMaxParmUI
extends VBoxContainer

## Dual-thumb interactive range slider for Houdini FLOAT_MINMAX (38),
## INT_MINMAX (39), and INT_STARTEND (40) parameters.

signal value_changed(param_name: String, value: Variant)

const SCRIPT_TYPE_INT_MINMAX := 39
const SCRIPT_TYPE_INT_STARTEND := 40

var header_row: HBoxContainer
var label: Label
var min_spin: SpinBox
var max_spin: SpinBox
var range_slider: _DualRangeSlider

var param: Dictionary = {}
var is_int_range: bool = false
var cook_on_release: bool = true
var _initializing: bool = true


class _DualRangeSlider extends Control:
	signal range_changed(low: float, high: float, committed: bool)

	var range_min: float = 0.0
	var range_max: float = 10.0
	var low_val: float = 0.0
	var high_val: float = 10.0
	var is_integer: bool = false
	var disabled: bool = false

	# 0 = none, 1 = low thumb, 2 = high thumb, 3 = pan middle bar
	var _drag_mode: int = 0
	var _drag_start_x: float = 0.0
	var _drag_start_low: float = 0.0
	var _drag_start_high: float = 0.0

	const PAD_X := 8.0
	const THUMB_R := 6.0

	func _init() -> void:
		custom_minimum_size = Vector2(120, 22)
		size_flags_horizontal = Control.SIZE_EXPAND_FILL

	func _val_to_x(v: float) -> float:
		var span := maxf(range_max - range_min, 0.0001)
		var t := clampf((v - range_min) / span, 0.0, 1.0)
		return PAD_X + t * maxf(size.x - PAD_X * 2.0, 1.0)

	func _x_to_val(x: float) -> float:
		var usable := maxf(size.x - PAD_X * 2.0, 1.0)
		var t := clampf((x - PAD_X) / usable, 0.0, 1.0)
		var v := lerpf(range_min, range_max, t)
		return roundf(v) if is_integer else snappedf(v, 0.01)

	func _draw() -> void:
		var cy := size.y * 0.5
		var x0 := PAD_X
		var x1 := maxf(size.x - PAD_X, x0 + 1.0)
		draw_line(Vector2(x0, cy), Vector2(x1, cy), Color(0.24, 0.26, 0.30), 4.0)

		var lx := _val_to_x(low_val)
		var hx := _val_to_x(high_val)
		var fill_col := Color(0.35, 0.65, 0.95) if not disabled else Color(0.45, 0.45, 0.48)
		draw_line(Vector2(lx, cy), Vector2(hx, cy), fill_col, 5.0)

		var thumb_col := Color(0.92, 0.94, 0.98) if not disabled else Color(0.6, 0.6, 0.62)
		draw_circle(Vector2(lx, cy), THUMB_R, thumb_col)
		draw_circle(Vector2(hx, cy), THUMB_R, thumb_col)

	func _gui_input(event: InputEvent) -> void:
		if disabled:
			return
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				var mx: float = event.position.x
				var lx := _val_to_x(low_val)
				var hx := _val_to_x(high_val)
				var dl := absf(mx - lx)
				var dh := absf(mx - hx)
				if dl <= THUMB_R + 4.0 and dl <= dh:
					_drag_mode = 1
				elif dh <= THUMB_R + 4.0:
					_drag_mode = 2
				elif mx > lx and mx < hx:
					_drag_mode = 3
					_drag_start_x = mx
					_drag_start_low = low_val
					_drag_start_high = high_val
				else:
					# Snap nearest handle to click position.
					_drag_mode = 1 if dl < dh else 2
					_apply_drag(mx, false)
				accept_event()
			elif _drag_mode != 0:
				_drag_mode = 0
				range_changed.emit(low_val, high_val, true)
				accept_event()
		elif event is InputEventMouseMotion and _drag_mode != 0:
			_apply_drag(event.position.x, false)
			accept_event()

	func _apply_drag(mx: float, committed: bool) -> void:
		if _drag_mode == 1:
			low_val = minf(_x_to_val(mx), high_val)
		elif _drag_mode == 2:
			high_val = maxf(_x_to_val(mx), low_val)
		elif _drag_mode == 3:
			var usable := maxf(size.x - PAD_X * 2.0, 1.0)
			var delta := ((mx - _drag_start_x) / usable) * (range_max - range_min)
			if is_integer:
				delta = roundf(delta)
			var width := _drag_start_high - _drag_start_low
			var new_low := clampf(_drag_start_low + delta, range_min, range_max - width)
			low_val = roundf(new_low) if is_integer else snappedf(new_low, 0.01)
			high_val = low_val + width
		queue_redraw()
		range_changed.emit(low_val, high_val, committed)


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL

	header_row = HBoxContainer.new()
	header_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(header_row)

	label = Label.new()
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.clip_text = true
	header_row.add_child(label)

	min_spin = SpinBox.new()
	min_spin.custom_minimum_size = Vector2(74, 0)
	min_spin.value_changed.connect(_on_min_spin_changed)
	header_row.add_child(min_spin)

	var dash := Label.new()
	dash.text = ".."
	header_row.add_child(dash)

	max_spin = SpinBox.new()
	max_spin.custom_minimum_size = Vector2(74, 0)
	max_spin.value_changed.connect(_on_max_spin_changed)
	header_row.add_child(max_spin)

	range_slider = _DualRangeSlider.new()
	range_slider.range_changed.connect(_on_slider_range_changed)
	add_child(range_slider)


func setup(_param: Dictionary) -> void:
	_initializing = true
	param = _param.duplicate(true)
	label.text = str(param.get("label", param.get("name", "Range")))
	label.visible = not bool(param.get("label_none", false))
	visible = bool(param.get("visible", true))

	var help_text := str(param.get("help", ""))
	if not help_text.is_empty():
		tooltip_text = help_text

	var ptype: int = int(param.get("type", 4))
	var stype: int = int(param.get("script_type", 38))
	is_int_range = ptype == 0 or stype in [SCRIPT_TYPE_INT_MINMAX, SCRIPT_TYPE_INT_STARTEND]

	var min_lim: float = float(param.get("ui_min", param.get("min", 0.0))) if bool(param.get("has_ui_min", false)) else float(param.get("min", 0.0))
	var max_lim: float = float(param.get("ui_max", param.get("max", 10.0))) if bool(param.get("has_ui_max", false)) else float(param.get("max", 10.0))
	if max_lim <= min_lim:
		max_lim = min_lim + (100.0 if is_int_range else 10.0)

	var vals: Array = param.get("values", [min_lim, max_lim])
	var low := float(vals[0]) if vals.size() > 0 else min_lim
	var high := float(vals[1]) if vals.size() > 1 else max_lim
	if high < low:
		high = low

	var step_val := 1.0 if is_int_range else 0.01
	var unit := str(param.get("unit", ""))
	var suffix := (" " + unit) if not unit.is_empty() else ""

	for sb in [min_spin, max_spin]:
		sb.step = step_val
		sb.min_value = float(param.get("min", min_lim))
		sb.max_value = float(param.get("max", max_lim))
		sb.allow_lesser = not bool(param.get("has_min", false))
		sb.allow_greater = not bool(param.get("has_max", false))
		sb.suffix = suffix
		sb.editable = not bool(param.get("disabled", false))

	min_spin.value = low
	max_spin.value = high

	range_slider.is_integer = is_int_range
	range_slider.range_min = minf(min_lim, low)
	range_slider.range_max = maxf(max_lim, high)
	range_slider.low_val = low
	range_slider.high_val = high
	range_slider.disabled = bool(param.get("disabled", false))
	range_slider.queue_redraw()
	_initializing = false


func set_range(low: float, high: float) -> void:
	if high < low:
		high = low
	_initializing = true
	min_spin.value = low
	max_spin.value = high
	range_slider.low_val = low
	range_slider.high_val = high
	range_slider.queue_redraw()
	_initializing = false
	_emit_current()


func _on_min_spin_changed(val: float) -> void:
	if _initializing:
		return
	if val > max_spin.value:
		_initializing = true
		max_spin.value = val
		_initializing = false
	range_slider.low_val = val
	range_slider.high_val = max_spin.value
	range_slider.range_min = minf(range_slider.range_min, val)
	range_slider.range_max = maxf(range_slider.range_max, max_spin.value)
	range_slider.queue_redraw()
	_emit_current()


func _on_max_spin_changed(val: float) -> void:
	if _initializing:
		return
	if val < min_spin.value:
		_initializing = true
		min_spin.value = val
		_initializing = false
	range_slider.low_val = min_spin.value
	range_slider.high_val = val
	range_slider.range_min = minf(range_slider.range_min, min_spin.value)
	range_slider.range_max = maxf(range_slider.range_max, val)
	range_slider.queue_redraw()
	_emit_current()


func _on_slider_range_changed(low: float, high: float, committed: bool) -> void:
	if _initializing:
		return
	_initializing = true
	min_spin.value = low
	max_spin.value = high
	_initializing = false
	if committed or not cook_on_release:
		_emit_current()


func _emit_current() -> void:
	var low := min_spin.value
	var high := max_spin.value
	if is_int_range:
		var vec_i := Vector2i(int(roundf(low)), int(roundf(high)))
		param["values"] = [vec_i.x, vec_i.y]
		value_changed.emit(str(param.get("name", "")), vec_i)
	else:
		var vec_f := Vector2(low, high)
		param["values"] = [vec_f.x, vec_f.y]
		value_changed.emit(str(param.get("name", "")), vec_f)
