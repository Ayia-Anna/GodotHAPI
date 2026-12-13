@tool
class_name HoudiniDirParmUI
extends HBoxContainer

## 3D direction vector control with interactive 2D direction sphere preview
## and quick Normalize button for Houdini HAPI_PRM_SCRIPT_TYPE_DIR (18).

signal value_changed(param_name: String, value: Variant)

var label: Label
var sphere: _DirSphere
var x_spin: SpinBox
var y_spin: SpinBox
var z_spin: SpinBox
var norm_button: Button

var param: Dictionary = {}
var cook_on_release: bool = true
var _initializing: bool = true


class _DirSphere extends Control:
	signal dir_changed(direction: Vector3, committed: bool)

	var dir: Vector3 = Vector3.UP
	var disabled: bool = false
	var _dragging: bool = false

	func _init() -> void:
		custom_minimum_size = Vector2(30, 30)

	func _draw() -> void:
		var center := size * 0.5
		var r := minf(size.x, size.y) * 0.5 - 2.0
		draw_circle(center, r, Color(0.14, 0.16, 0.20))
		draw_arc(center, r, 0.0, TAU, 24, Color(0.42, 0.48, 0.56), 1.5, true)
		var n := dir.normalized() if dir.length_squared() > 0.0001 else Vector3.UP
		var tip := center + Vector2(n.x, -n.y) * (r - 2.0)
		var col := Color(0.45, 0.85, 0.65) if n.z >= 0.0 else Color(0.95, 0.55, 0.45)
		draw_line(center, tip, col, 2.0, true)
		draw_circle(tip, 3.0, col)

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
				dir_changed.emit(dir, true)
				accept_event()
		elif event is InputEventMouseMotion and _dragging:
			_update_from_pos(event.position, false)
			accept_event()

	func _update_from_pos(pos: Vector2, committed: bool) -> void:
		var center := size * 0.5
		var r := maxf(minf(size.x, size.y) * 0.5 - 2.0, 1.0)
		var local := (pos - center) / r
		var len_sq := local.length_squared()
		if len_sq > 1.0:
			local = local.normalized()
			len_sq = 1.0
		var z_sign := -1.0 if dir.z < 0.0 else 1.0
		var z := sqrt(maxf(0.0, 1.0 - len_sq)) * z_sign
		dir = Vector3(snappedf(local.x, 0.01), snappedf(-local.y, 0.01), snappedf(z, 0.01)).normalized()
		queue_redraw()
		dir_changed.emit(dir, committed)


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL

	label = Label.new()
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.clip_text = true
	add_child(label)

	sphere = _DirSphere.new()
	sphere.dir_changed.connect(_on_sphere_changed)
	add_child(sphere)

	x_spin = _make_spin()
	y_spin = _make_spin()
	z_spin = _make_spin()
	add_child(x_spin)
	add_child(y_spin)
	add_child(z_spin)

	norm_button = Button.new()
	norm_button.text = "N"
	norm_button.tooltip_text = "Normalize direction vector"
	norm_button.pressed.connect(normalize_current)
	add_child(norm_button)


func _make_spin() -> SpinBox:
	var sb := SpinBox.new()
	sb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sb.min_value = -1.0
	sb.max_value = 1.0
	sb.allow_lesser = true
	sb.allow_greater = true
	sb.step = 0.01
	sb.value_changed.connect(_on_spin_changed)
	return sb


func setup(_param: Dictionary) -> void:
	_initializing = true
	param = _param.duplicate(true)
	label.text = str(param.get("label", param.get("name", "Direction")))
	label.visible = not bool(param.get("label_none", false))
	visible = bool(param.get("visible", true))

	var help_text := str(param.get("help", ""))
	if not help_text.is_empty():
		tooltip_text = help_text

	var vals: Array = param.get("values", [0.0, 1.0, 0.0])
	var v := Vector3(
		float(vals[0]) if vals.size() > 0 else 0.0,
		float(vals[1]) if vals.size() > 1 else 1.0,
		float(vals[2]) if vals.size() > 2 else 0.0,
	)
	x_spin.value = v.x
	y_spin.value = v.y
	z_spin.value = v.z
	sphere.dir = v

	var is_disabled := bool(param.get("disabled", false))
	for sb in [x_spin, y_spin, z_spin]:
		sb.editable = not is_disabled
	sphere.disabled = is_disabled
	norm_button.disabled = is_disabled
	sphere.queue_redraw()
	_initializing = false


func normalize_current() -> void:
	var v := Vector3(x_spin.value, y_spin.value, z_spin.value)
	if v.length_squared() < 1e-8:
		v = Vector3.UP
	else:
		v = v.normalized()
	_initializing = true
	x_spin.value = v.x
	y_spin.value = v.y
	z_spin.value = v.z
	sphere.dir = v
	sphere.queue_redraw()
	_initializing = false
	_emit_vec(v)


func _on_sphere_changed(new_dir: Vector3, committed: bool) -> void:
	if _initializing:
		return
	_initializing = true
	x_spin.value = new_dir.x
	y_spin.value = new_dir.y
	z_spin.value = new_dir.z
	_initializing = false
	if committed or not cook_on_release:
		_emit_vec(new_dir)


func _on_spin_changed(_val: float) -> void:
	if _initializing:
		return
	var v := Vector3(x_spin.value, y_spin.value, z_spin.value)
	sphere.dir = v
	sphere.queue_redraw()
	_emit_vec(v)


func _emit_vec(v: Vector3) -> void:
	param["values"] = [v.x, v.y, v.z]
	value_changed.emit(str(param.get("name", "")), v)
