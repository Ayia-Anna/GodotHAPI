@tool
class_name HoudiniRampParmUI
extends VBoxContainer

## Native Godot editor for Houdini Float Ramps (ramp_type == 0) and Color Ramps (ramp_type == 1).
##
## Features direct interactive canvas editing:
## - Drag stop handles directly on the curve / color gradient bar
## - Double-click empty canvas to insert a new stop at that position
## - Right-click a stop handle to remove it
## - Full 7-basis Houdini interpolation support & single atomic set_ramp_parm updates

signal ramp_changed(param_name: String, stops: Array)

const RAMP_TYPE_FLOAT := 0
const RAMP_TYPE_COLOR := 1

const BASIS_NAMES := [
	"Constant",
	"Linear",
	"Catmull-Rom",
	"Monotone Cubic",
	"Bezier",
	"B-Spline",
	"Hermite",
]

var header_row: HBoxContainer
var label: Label
var add_button: Button
var color_preview: _ColorRampPreview
var float_preview: _FloatRampPreview
var stops_vbox: VBoxContainer

var param: Dictionary = {}
var stops: Array[Dictionary] = []
var is_color_ramp: bool = false
var cook_on_release: bool = true
var _initializing: bool = true


class _FloatRampPreview extends Control:
	signal stop_dragged(index: int, pos: float, value: float, committed: bool)
	signal stop_added(pos: float, value: float)
	signal stop_removed(index: int)

	var preview_stops: Array[Dictionary] = []
	var disabled: bool = false
	var _drag_index: int = -1
	var _min_v: float = 0.0
	var _max_v: float = 1.0

	const HIT_RADIUS := 9.0
	const PAD_Y := 5.0

	func _init() -> void:
		custom_minimum_size = Vector2(0, 68)
		size_flags_horizontal = Control.SIZE_EXPAND_FILL

	func _compute_value_bounds() -> void:
		_min_v = 0.0
		_max_v = 1.0
		for s in preview_stops:
			var v := float(s["value"])
			_min_v = minf(_min_v, v)
			_max_v = maxf(_max_v, v)

	func _stop_to_screen(pos: float, val: float) -> Vector2:
		var span := maxf(_max_v - _min_v, 0.0001)
		var px := clampf(pos, 0.0, 1.0) * size.x
		var norm_y := clampf((val - _min_v) / span, 0.0, 1.0)
		var py := (1.0 - norm_y) * maxf(size.y - PAD_Y * 2.0, 1.0) + PAD_Y
		return Vector2(px, py)

	func _screen_to_stop(pt: Vector2) -> Vector2:
		var usable_w := maxf(size.x, 1.0)
		var usable_h := maxf(size.y - PAD_Y * 2.0, 1.0)
		var pos := snappedf(clampf(pt.x / usable_w, 0.0, 1.0), 0.01)
		var norm_y := clampf(1.0 - (pt.y - PAD_Y) / usable_h, 0.0, 1.0)
		var val := snappedf(lerpf(_min_v, _max_v, norm_y), 0.01)
		return Vector2(pos, val)

	func _hit_stop(pt: Vector2) -> int:
		var best_idx := -1
		var best_dist := HIT_RADIUS
		for i in range(preview_stops.size()):
			var sp := _stop_to_screen(float(preview_stops[i]["pos"]), float(preview_stops[i]["value"]))
			var d := sp.distance_to(pt)
			if d <= best_dist:
				best_dist = d
				best_idx = i
		return best_idx

	func _draw() -> void:
		var rect := Rect2(Vector2.ZERO, size)
		draw_rect(rect, Color(0.11, 0.12, 0.15))
		draw_rect(rect, Color(0.28, 0.30, 0.36), false, 1.0)
		if preview_stops.is_empty():
			return

		_compute_value_bounds()
		var sorted := preview_stops.duplicate(true)
		sorted.sort_custom(func(a, b): return float(a["pos"]) < float(b["pos"]))

		var samples := 64
		var pts := PackedVector2Array()
		pts.resize(samples + 1)
		for i in range(samples + 1):
			var t := float(i) / float(samples)
			var y_val := _sample(sorted, t)
			pts[i] = _stop_to_screen(t, y_val)
		draw_polyline(pts, Color(0.45, 0.78, 1.0), 2.0, true)

		for i in range(preview_stops.size()):
			var sp := _stop_to_screen(float(preview_stops[i]["pos"]), float(preview_stops[i]["value"]))
			var col := Color(1.0, 0.95, 0.55) if i == _drag_index else Color(1.0, 0.80, 0.25)
			draw_circle(sp, 4.5 if i == _drag_index else 3.8, col)

	func _gui_input(event: InputEvent) -> void:
		if disabled:
			return
		if event is InputEventMouseButton:
			if event.button_index == MOUSE_BUTTON_LEFT:
				if event.pressed:
					_compute_value_bounds()
					var hit := _hit_stop(event.position)
					if event.double_click and hit < 0:
						var pv := _screen_to_stop(event.position)
						stop_added.emit(pv.x, pv.y)
						accept_event()
					elif hit >= 0:
						_drag_index = hit
						queue_redraw()
						accept_event()
				elif _drag_index >= 0:
					var idx := _drag_index
					_drag_index = -1
					var s := preview_stops[idx]
					queue_redraw()
					stop_dragged.emit(idx, float(s["pos"]), float(s["value"]), true)
					accept_event()
			elif event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
				_compute_value_bounds()
				var hit := _hit_stop(event.position)
				if hit >= 0:
					stop_removed.emit(hit)
					accept_event()
		elif event is InputEventMouseMotion and _drag_index >= 0:
			var pv := _screen_to_stop(event.position)
			preview_stops[_drag_index]["pos"] = pv.x
			preview_stops[_drag_index]["value"] = pv.y
			queue_redraw()
			stop_dragged.emit(_drag_index, pv.x, pv.y, false)
			accept_event()

	func _sample(sorted: Array, t: float) -> float:
		if t <= float(sorted[0]["pos"]):
			return float(sorted[0]["value"])
		var last := sorted.size() - 1
		if t >= float(sorted[last]["pos"]):
			return float(sorted[last]["value"])
		for i in range(last):
			var p0 := float(sorted[i]["pos"])
			var p1 := float(sorted[i + 1]["pos"])
			if t >= p0 and t <= p1:
				var v0 := float(sorted[i]["value"])
				var v1 := float(sorted[i + 1]["value"])
				if int(sorted[i].get("interp", 1)) == 0 or is_equal_approx(p0, p1):
					return v0
				var u := (t - p0) / (p1 - p0)
				if int(sorted[i].get("interp", 1)) >= 2:
					u = u * u * (3.0 - 2.0 * u)
				return lerpf(v0, v1, u)
		return float(sorted[last]["value"])


class _ColorRampPreview extends Control:
	signal stop_dragged(index: int, pos: float, committed: bool)
	signal stop_added(pos: float, color: Color)
	signal stop_removed(index: int)

	var preview_stops: Array[Dictionary] = []
	var texture: GradientTexture1D
	var disabled: bool = false
	var _drag_index: int = -1

	const BAR_H := 24.0
	const HIT_X := 8.0

	func _init() -> void:
		custom_minimum_size = Vector2(0, 36)
		size_flags_horizontal = Control.SIZE_EXPAND_FILL

	func rebuild_texture() -> void:
		var grad := Gradient.new()
		var sorted := preview_stops.duplicate(true)
		sorted.sort_custom(func(a, b): return float(a["pos"]) < float(b["pos"]))
		var offsets := PackedFloat32Array()
		var colors := PackedColorArray()
		for s in sorted:
			offsets.append(clampf(float(s["pos"]), 0.0, 1.0))
			colors.append(s["value"] if s["value"] is Color else Color.WHITE)
		if offsets.is_empty():
			offsets = PackedFloat32Array([0.0, 1.0])
			colors = PackedColorArray([Color.BLACK, Color.WHITE])
		grad.offsets = offsets
		grad.colors = colors
		texture = GradientTexture1D.new()
		texture.gradient = grad
		texture.width = 128
		queue_redraw()

	func _hit_stop(mx: float) -> int:
		var best_idx := -1
		var best_dist := HIT_X
		for i in range(preview_stops.size()):
			var sx := clampf(float(preview_stops[i]["pos"]), 0.0, 1.0) * size.x
			var d := absf(mx - sx)
			if d <= best_dist:
				best_dist = d
				best_idx = i
		return best_idx

	func _draw() -> void:
		var bar_rect := Rect2(Vector2.ZERO, Vector2(size.x, BAR_H))
		if texture != null:
			draw_texture_rect(texture, bar_rect, false)
		draw_rect(bar_rect, Color(0.30, 0.32, 0.38), false, 1.0)

		for i in range(preview_stops.size()):
			var sx := clampf(float(preview_stops[i]["pos"]), 0.0, 1.0) * size.x
			var col: Color = preview_stops[i]["value"] if preview_stops[i]["value"] is Color else Color.WHITE
			var tri := PackedVector2Array([
				Vector2(sx, BAR_H),
				Vector2(sx - 5.0, BAR_H + 9.0),
				Vector2(sx + 5.0, BAR_H + 9.0),
			])
			draw_colored_polygon(tri, col)
			var outline := Color(1.0, 0.90, 0.35) if i == _drag_index else Color(0.85, 0.88, 0.92)
			draw_polyline(PackedVector2Array([tri[0], tri[1], tri[2], tri[0]]), outline, 1.3)

	func _gui_input(event: InputEvent) -> void:
		if disabled:
			return
		if event is InputEventMouseButton:
			if event.button_index == MOUSE_BUTTON_LEFT:
				if event.pressed:
					var hit := _hit_stop(event.position.x)
					if event.double_click and hit < 0:
						var pos := snappedf(clampf(event.position.x / maxf(size.x, 1.0), 0.0, 1.0), 0.01)
						var sampled := texture.gradient.sample(pos) if (texture != null and texture.gradient != null) else Color.GRAY
						stop_added.emit(pos, sampled)
						accept_event()
					elif hit >= 0:
						_drag_index = hit
						queue_redraw()
						accept_event()
				elif _drag_index >= 0:
					var idx := _drag_index
					_drag_index = -1
					var pos := float(preview_stops[idx]["pos"])
					queue_redraw()
					stop_dragged.emit(idx, pos, true)
					accept_event()
			elif event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
				var hit := _hit_stop(event.position.x)
				if hit >= 0:
					stop_removed.emit(hit)
					accept_event()
		elif event is InputEventMouseMotion and _drag_index >= 0:
			var pos := snappedf(clampf(event.position.x / maxf(size.x, 1.0), 0.0, 1.0), 0.01)
			preview_stops[_drag_index]["pos"] = pos
			rebuild_texture()
			stop_dragged.emit(_drag_index, pos, false)
			accept_event()


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL

	header_row = HBoxContainer.new()
	header_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(header_row)

	label = Label.new()
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header_row.add_child(label)

	add_button = Button.new()
	add_button.text = "+ Stop"
	add_button.pressed.connect(_on_add_stop_pressed)
	header_row.add_child(add_button)

	color_preview = _ColorRampPreview.new()
	color_preview.visible = false
	color_preview.stop_dragged.connect(_on_color_canvas_dragged)
	color_preview.stop_added.connect(_on_color_canvas_added)
	color_preview.stop_removed.connect(_on_remove_stop_pressed)
	add_child(color_preview)

	float_preview = _FloatRampPreview.new()
	float_preview.visible = false
	float_preview.stop_dragged.connect(_on_float_canvas_dragged)
	float_preview.stop_added.connect(_on_float_canvas_added)
	float_preview.stop_removed.connect(_on_remove_stop_pressed)
	add_child(float_preview)

	stops_vbox = VBoxContainer.new()
	stops_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(stops_vbox)


func setup(_param: Dictionary) -> void:
	_initializing = true
	param = _param.duplicate(true)
	is_color_ramp = int(param.get("ramp_type", RAMP_TYPE_FLOAT)) == RAMP_TYPE_COLOR
	label.text = str(param.get("label", param.get("name", "Ramp")))
	visible = bool(param.get("visible", true))
	var help_text := str(param.get("help", ""))
	if not help_text.is_empty():
		tooltip_text = help_text

	var is_disabled := bool(param.get("disabled", false))
	add_button.disabled = is_disabled
	color_preview.disabled = is_disabled
	float_preview.disabled = is_disabled

	color_preview.visible = is_color_ramp
	float_preview.visible = not is_color_ramp

	stops = _parse_stops(param, is_color_ramp)
	_rebuild_stop_rows(is_disabled)
	_update_preview()
	_initializing = false


static func _parse_stops(parm_dict: Dictionary, color_mode: bool) -> Array[Dictionary]:
	var parsed: Array[Dictionary] = []
	var instances: Array = parm_dict.get("instances", [])
	for instance in instances:
		if not (instance is Array) or instance.is_empty():
			continue
		var pos := 0.0
		var val: Variant = Color.WHITE if color_mode else 0.0
		var interp := 1
		if instance.size() >= 1 and instance[0] is Dictionary:
			var p_vals: Array = instance[0].get("values", [0.0])
			if not p_vals.is_empty():
				pos = float(p_vals[0])
		if instance.size() >= 2 and instance[1] is Dictionary:
			var v_vals: Array = instance[1].get("values", [])
			if color_mode:
				var r := float(v_vals[0]) if v_vals.size() > 0 else 1.0
				var g := float(v_vals[1]) if v_vals.size() > 1 else 1.0
				var b := float(v_vals[2]) if v_vals.size() > 2 else 1.0
				val = Color(r, g, b, 1.0)
			elif not v_vals.is_empty():
				val = float(v_vals[0])
		if instance.size() >= 3 and instance[2] is Dictionary:
			var i_vals: Array = instance[2].get("values", [1])
			if not i_vals.is_empty():
				interp = int(i_vals[0])
		parsed.append({
			"pos": pos,
			"value": val,
			"interp": interp,
		})
	return parsed


func _rebuild_stop_rows(is_disabled: bool) -> void:
	for child in stops_vbox.get_children():
		stops_vbox.remove_child(child)
		child.queue_free()

	for i in range(stops.size()):
		var stop := stops[i]
		var row := HBoxContainer.new()
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL

		var pos_spin := SpinBox.new()
		pos_spin.min_value = 0.0
		pos_spin.max_value = 1.0
		pos_spin.step = 0.01
		pos_spin.value = float(stop["pos"])
		pos_spin.prefix = "Pos:"
		pos_spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pos_spin.editable = not is_disabled
		pos_spin.value_changed.connect(_on_stop_pos_changed.bind(i))
		row.add_child(pos_spin)

		if is_color_ramp:
			var cp := ColorPickerButton.new()
			cp.edit_alpha = false
			cp.custom_minimum_size = Vector2(56, 22)
			cp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			cp.color = stop["value"] if stop["value"] is Color else Color.WHITE
			cp.disabled = is_disabled
			cp.color_changed.connect(_on_stop_value_changed.bind(i))
			row.add_child(cp)
		else:
			var val_spin := SpinBox.new()
			val_spin.min_value = -1000.0
			val_spin.max_value = 1000.0
			val_spin.allow_lesser = true
			val_spin.allow_greater = true
			val_spin.step = 0.01
			val_spin.value = float(stop["value"])
			val_spin.prefix = "Val:"
			val_spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			val_spin.editable = not is_disabled
			val_spin.value_changed.connect(_on_stop_value_changed.bind(i))
			row.add_child(val_spin)

		var basis := OptionButton.new()
		for b_idx in range(BASIS_NAMES.size()):
			basis.add_item(BASIS_NAMES[b_idx], b_idx)
		basis.select(clampi(int(stop.get("interp", 1)), 0, BASIS_NAMES.size() - 1))
		basis.disabled = is_disabled
		basis.item_selected.connect(_on_stop_interp_changed.bind(i))
		row.add_child(basis)

		var remove_btn := Button.new()
		remove_btn.text = "-"
		remove_btn.tooltip_text = "Remove stop"
		remove_btn.disabled = is_disabled or stops.size() <= 1
		remove_btn.pressed.connect(_on_remove_stop_pressed.bind(i))
		row.add_child(remove_btn)

		stops_vbox.add_child(row)


func _update_preview() -> void:
	if is_color_ramp:
		color_preview.preview_stops = stops
		color_preview.rebuild_texture()
	else:
		float_preview.preview_stops = stops
		float_preview.queue_redraw()


func _sync_row_values(index: int) -> void:
	if index < 0 or index >= stops_vbox.get_child_count():
		return
	var row := stops_vbox.get_child(index)
	_initializing = true
	if row.get_child_count() >= 1 and row.get_child(0) is SpinBox:
		row.get_child(0).value = float(stops[index]["pos"])
	if not is_color_ramp and row.get_child_count() >= 2 and row.get_child(1) is SpinBox:
		row.get_child(1).value = float(stops[index]["value"])
	_initializing = false


func _emit_stops() -> void:
	_update_preview()
	if _initializing:
		return
	var payload: Array = []
	for s in stops:
		payload.append(s.duplicate())
	ramp_changed.emit(str(param.get("name", "")), payload)


func _on_float_canvas_dragged(index: int, pos: float, value: float, committed: bool) -> void:
	if index < 0 or index >= stops.size():
		return
	stops[index]["pos"] = pos
	stops[index]["value"] = value
	_sync_row_values(index)
	if committed or not cook_on_release:
		_emit_stops()


func _on_float_canvas_added(pos: float, value: float) -> void:
	stops.append({
		"pos": pos,
		"value": value,
		"interp": 1,
	})
	_rebuild_stop_rows(bool(param.get("disabled", false)))
	_emit_stops()


func _on_color_canvas_dragged(index: int, pos: float, committed: bool) -> void:
	if index < 0 or index >= stops.size():
		return
	stops[index]["pos"] = pos
	_sync_row_values(index)
	if committed or not cook_on_release:
		_emit_stops()


func _on_color_canvas_added(pos: float, color: Color) -> void:
	stops.append({
		"pos": pos,
		"value": color,
		"interp": 1,
	})
	_rebuild_stop_rows(bool(param.get("disabled", false)))
	_emit_stops()


func _on_stop_pos_changed(val: float, index: int) -> void:
	if _initializing or index < 0 or index >= stops.size():
		return
	stops[index]["pos"] = val
	_emit_stops()


func _on_stop_value_changed(val: Variant, index: int) -> void:
	if _initializing or index < 0 or index >= stops.size():
		return
	stops[index]["value"] = val
	_emit_stops()


func _on_stop_interp_changed(basis_index: int, index: int) -> void:
	if _initializing or index < 0 or index >= stops.size():
		return
	stops[index]["interp"] = basis_index
	_emit_stops()


func _on_add_stop_pressed() -> void:
	var new_pos := 0.5
	if not stops.is_empty():
		new_pos = clampf(float(stops[stops.size() - 1]["pos"]) * 0.5 + 0.5, 0.0, 1.0)
	stops.append({
		"pos": new_pos,
		"value": Color(0.5, 0.5, 0.5, 1.0) if is_color_ramp else 0.5,
		"interp": 1,
	})
	_rebuild_stop_rows(bool(param.get("disabled", false)))
	_emit_stops()


func _on_remove_stop_pressed(index: int) -> void:
	if stops.size() <= 1 or index < 0 or index >= stops.size():
		return
	stops.remove_at(index)
	_rebuild_stop_rows(bool(param.get("disabled", false)))
	_emit_stops()
