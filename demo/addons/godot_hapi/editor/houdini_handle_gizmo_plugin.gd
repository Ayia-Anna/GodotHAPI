@tool
class_name HoudiniHandleGizmoModule
extends HoudiniEditorModule

## Modular editor extension (P1.9) exposing Houdini 3D Handles (Transform / Bound)
## as interactive Godot 3D Viewport gizmos via [EditorNode3DGizmoPlugin].

const HANDLES_META_KEY := &"godot_handles_cache"
const GHOST_ACTIVE_META_KEY := &"godot_handle_ghost_active"
const SUB_ID_STRIDE := 10

var _gizmo_plugin: _HoudiniHandleGizmoPlugin
var _query: HoudiniHandleQuery = HoudiniHandleQuery.new()


class _HoudiniHandleGizmoPlugin extends EditorNode3DGizmoPlugin:
	var query: HoudiniHandleQuery

	func _init(p_query: HoudiniHandleQuery) -> void:
		query = p_query
		create_material("xform_lines", Color(0.95, 0.72, 0.20, 0.95))
		create_material("rot_lines", Color(0.35, 0.92, 0.55, 0.85))
		create_material("scale_lines", Color(0.95, 0.42, 0.85, 0.90))
		create_material("ghost_lines", Color(0.25, 0.95, 1.0, 0.85))
		create_material("bound_lines", Color(0.30, 0.80, 1.0, 0.90))
		create_handle_material("handles")

	func _get_gizmo_name() -> String:
		return "HoudiniHoudiniHandles"

	func _has_gizmo(for_node_3d: Node3D) -> bool:
		return for_node_3d is HoudiniNode3D

	func _redraw(gizmo: EditorNode3DGizmo) -> void:
		gizmo.clear()
		var node := gizmo.get_node_3d()
		if node == null or not node.has_meta(HANDLES_META_KEY):
			return

		var handles: Array = node.get_meta(HANDLES_META_KEY)
		var ghost_active := bool(node.get_meta(GHOST_ACTIVE_META_KEY, false))
		var handle_pts := PackedVector3Array()
		var handle_ids := PackedInt32Array()
		var xform_lines := PackedVector3Array()
		var rot_lines := PackedVector3Array()
		var scale_lines := PackedVector3Array()
		var ghost_lines := PackedVector3Array()
		var bound_lines := PackedVector3Array()

		for h_idx in range(handles.size()):
			var h: Dictionary = handles[h_idx]
			var htype := str(h.get("type_name", "xform")).to_lower()
			var bindings: Dictionary = h.get("bindings", {})

			if htype.contains("bound"):
				var bmin := Vector3(
					_bval(bindings, "bminx", -0.5),
					_bval(bindings, "bminy", -0.5),
					_bval(bindings, "bminz", -0.5),
				)
				var bmax := Vector3(
					_bval(bindings, "bmaxx", 0.5),
					_bval(bindings, "bmaxy", 0.5),
					_bval(bindings, "bmaxz", 0.5),
				)
				_append_box_wireframe(ghost_lines if ghost_active else bound_lines, bmin, bmax)
				var c := (bmin + bmax) * 0.5
				var face_pts := [
					Vector3(bmax.x, c.y, c.z),
					Vector3(bmin.x, c.y, c.z),
					Vector3(c.x, bmax.y, c.z),
					Vector3(c.x, bmin.y, c.z),
					Vector3(c.x, c.y, bmax.z),
					Vector3(c.x, c.y, bmin.z),
				]
				for sub_id in range(6):
					handle_pts.append(face_pts[sub_id])
					handle_ids.append(h_idx * SUB_ID_STRIDE + sub_id)
			else:
				var xf := HoudiniHandleGizmoModule.compute_handle_transform(bindings)
				var pos := xf.origin
				# Sub-IDs 0..2: Translate axes (tx/ty/tz)
				var axes: Array[Vector3] = [Vector3.RIGHT, Vector3.UP, Vector3.BACK]
				for sub_id in range(3):
					var tip: Vector3 = pos + axes[sub_id]
					xform_lines.append(pos)
					xform_lines.append(tip)
					handle_pts.append(tip)
					handle_ids.append(h_idx * SUB_ID_STRIDE + sub_id)

				# Sub-IDs 3..5: Rotate rings (rx/ry/rz) when bound
				if bindings.has("rx") or bindings.has("ry") or bindings.has("rz"):
					var rot_keys := PackedStringArray(["rx", "ry", "rz"])
					for r_idx in range(3):
						var r_key: String = rot_keys[r_idx]
						if not bindings.has(r_key):
							continue
						_append_circle_ring(rot_lines, pos, axes[r_idx], 0.75, 24)
						var ring_handle := pos + axes[(r_idx + 1) % 3] * 0.75
						handle_pts.append(ring_handle)
						handle_ids.append(h_idx * SUB_ID_STRIDE + 3 + r_idx)

				# Sub-IDs 6..8: Scale arms (sx/sy/sz) when bound
				if bindings.has("sx") or bindings.has("sy") or bindings.has("sz"):
					var scale_keys := PackedStringArray(["sx", "sy", "sz"])
					for s_idx in range(3):
						var s_key: String = scale_keys[s_idx]
						if not bindings.has(s_key):
							continue
						var sv := clampf(_bval(bindings, s_key, 1.0), 0.1, 10.0)
						var s_tip := pos + axes[s_idx] * (0.5 + sv * 0.5)
						scale_lines.append(pos)
						scale_lines.append(s_tip)
						handle_pts.append(s_tip)
						handle_ids.append(h_idx * SUB_ID_STRIDE + 6 + s_idx)

				# Zero-lag Ghost Preview box transformed by the live drag state (#7)
				if ghost_active:
					_append_transformed_box(ghost_lines, xf, Vector3(-0.4, -0.4, -0.4), Vector3(0.4, 0.4, 0.4))

		if not xform_lines.is_empty():
			gizmo.add_lines(xform_lines, get_material("xform_lines", gizmo))
		if not rot_lines.is_empty():
			gizmo.add_lines(rot_lines, get_material("rot_lines", gizmo))
		if not scale_lines.is_empty():
			gizmo.add_lines(scale_lines, get_material("scale_lines", gizmo))
		if not ghost_lines.is_empty():
			gizmo.add_lines(ghost_lines, get_material("ghost_lines", gizmo))
		if not bound_lines.is_empty():
			gizmo.add_lines(bound_lines, get_material("bound_lines", gizmo))
		if not handle_pts.is_empty():
			gizmo.add_handles(handle_pts, get_material("handles", gizmo), handle_ids)

	func _get_handle_name(gizmo: EditorNode3DGizmo, handle_id: int, _secondary: bool) -> String:
		var node := gizmo.get_node_3d()
		if node == null or not node.has_meta(HANDLES_META_KEY):
			return "Handle"
		var handles: Array = node.get_meta(HANDLES_META_KEY)
		var h_idx := handle_id / 10
		if h_idx < 0 or h_idx >= handles.size():
			return "Handle"
		return str(handles[h_idx].get("name", "Handle"))

	func _get_handle_value(gizmo: EditorNode3DGizmo, handle_id: int, _secondary: bool) -> Variant:
		var node := gizmo.get_node_3d()
		if node == null or not node.has_meta(HANDLES_META_KEY):
			return Vector3.ZERO
		var handles: Array = node.get_meta(HANDLES_META_KEY)
		var h_idx := handle_id / 10
		if h_idx < 0 or h_idx >= handles.size():
			return Vector3.ZERO
		return handles[h_idx].get("bindings", {}).duplicate(true)

	func _set_handle(gizmo: EditorNode3DGizmo, handle_id: int, _secondary: bool, camera: Camera3D, screen_pos: Vector2) -> void:
		var node := gizmo.get_node_3d()
		if node == null or not node.has_meta(HANDLES_META_KEY) or camera == null:
			return
		var handles: Array = node.get_meta(HANDLES_META_KEY)
		var h_idx := handle_id / 10
		var sub_id := handle_id % 10
		if h_idx < 0 or h_idx >= handles.size():
			return

		var h: Dictionary = handles[h_idx]
		var htype := str(h.get("type_name", "xform")).to_lower()
		var bindings: Dictionary = h.get("bindings", {})

		var ray_origin := node.global_transform.affine_inverse() * camera.project_ray_origin(screen_pos)
		var ray_dir := (node.global_transform.affine_inverse().basis * camera.project_ray_normal(screen_pos)).normalized()

		if htype.contains("bound"):
			var axis_idx := sub_id / 2
			var plane_normal := camera.global_transform.basis.z
			var plane := Plane(plane_normal, 0.0)
			var hit = plane.intersects_ray(ray_origin, ray_dir)
			if hit is Vector3:
				var bound_keys: PackedStringArray = PackedStringArray(["bmaxx", "bminx", "bmaxy", "bminy", "bmaxz", "bminz"])
				var key: String = bound_keys[sub_id]
				if bindings.has(key):
					bindings[key]["value"] = float((hit as Vector3)[axis_idx])
		else:
			var pos := Vector3(_bval(bindings, "tx", 0.0), _bval(bindings, "ty", 0.0), _bval(bindings, "tz", 0.0))
			var axes: Array[Vector3] = [Vector3.RIGHT, Vector3.UP, Vector3.BACK]
			if sub_id <= 2:
				var axis_idx := clampi(sub_id, 0, 2)
				var axis: Vector3 = axes[axis_idx]
				var closest := Geometry3D.get_closest_points_between_segments(
					pos - axis * 1000.0, pos + axis * 1000.0,
					ray_origin, ray_origin + ray_dir * 1000.0
				)
				if closest.size() >= 1:
					var new_val: float = closest[0][axis_idx] - 1.0
					var tx_keys := PackedStringArray(["tx", "ty", "tz"])
					var key: String = tx_keys[axis_idx]
					if bindings.has(key):
						bindings[key]["value"] = new_val
			elif sub_id <= 5:
				var r_idx := sub_id - 3
				var plane := Plane(axes[r_idx], pos.dot(axes[r_idx]))
				var hit = plane.intersects_ray(ray_origin, ray_dir)
				if hit is Vector3:
					var rel: Vector3 = (hit as Vector3) - pos
					var a1 := axes[(r_idx + 1) % 3]
					var a2 := axes[(r_idx + 2) % 3]
					var deg := rad_to_deg(atan2(rel.dot(a2), rel.dot(a1)))
					var r_keys := PackedStringArray(["rx", "ry", "rz"])
					var key: String = r_keys[r_idx]
					if bindings.has(key):
						bindings[key]["value"] = deg
			elif sub_id <= 8:
				var s_idx := sub_id - 6
				var axis: Vector3 = axes[s_idx]
				var closest := Geometry3D.get_closest_points_between_segments(
					pos - axis * 1000.0, pos + axis * 1000.0,
					ray_origin, ray_origin + ray_dir * 1000.0
				)
				if closest.size() >= 1:
					var dist: float = ((closest[0] - pos).dot(axis) - 0.5) * 2.0
					var s_keys := PackedStringArray(["sx", "sy", "sz"])
					var key: String = s_keys[s_idx]
					if bindings.has(key):
						bindings[key]["value"] = maxf(dist, 0.01)

		node.set_meta(GHOST_ACTIVE_META_KEY, true)
		node.set_meta(HANDLES_META_KEY, handles)
		node.update_gizmos()

	func _commit_handle(gizmo: EditorNode3DGizmo, handle_id: int, _secondary: bool, _restore: Variant, cancel: bool) -> void:
		var node := gizmo.get_node_3d()
		if node == null or not (node is HoudiniNode3D) or not node.has_meta(HANDLES_META_KEY):
			return
		node.set_meta(GHOST_ACTIVE_META_KEY, false)
		var handles: Array = node.get_meta(HANDLES_META_KEY)
		var h_idx := handle_id / 10
		if h_idx < 0 or h_idx >= handles.size():
			return
		if cancel and _restore is Dictionary:
			handles[h_idx]["bindings"] = _restore
			node.set_meta(HANDLES_META_KEY, handles)
			node.update_gizmos()
			return

		var updates := HoudiniHandleGizmoModule.build_binding_updates(handles[h_idx])
		if updates.is_empty():
			return
		var asset: HoudiniAssetNode = node.houdini_get_asset_node()
		if asset != null and asset.get_id() >= 0:
			await HoudiniNodeUtil.await_task(node, query.apply_handle_bindings(asset.get_id(), updates))
			await node.cook()

	static func _bval(bindings: Dictionary, key: String, fallback: float) -> float:
		if bindings.has(key) and bindings[key] is Dictionary:
			return float(bindings[key].get("value", fallback))
		return fallback

	static func _append_box_wireframe(lines: PackedVector3Array, mn: Vector3, mx: Vector3) -> void:
		var c := [
			Vector3(mn.x, mn.y, mn.z), Vector3(mx.x, mn.y, mn.z),
			Vector3(mx.x, mx.y, mn.z), Vector3(mn.x, mx.y, mn.z),
			Vector3(mn.x, mn.y, mx.z), Vector3(mx.x, mn.y, mx.z),
			Vector3(mx.x, mx.y, mx.z), Vector3(mn.x, mx.y, mx.z),
		]
		var edges := [
			[0, 1], [1, 2], [2, 3], [3, 0],
			[4, 5], [5, 6], [6, 7], [7, 4],
			[0, 4], [1, 5], [2, 6], [3, 7],
		]
		for e in edges:
			lines.append(c[e[0]])
			lines.append(c[e[1]])

	static func _append_transformed_box(lines: PackedVector3Array, xf: Transform3D, mn: Vector3, mx: Vector3) -> void:
		var c := [
			xf * Vector3(mn.x, mn.y, mn.z), xf * Vector3(mx.x, mn.y, mn.z),
			xf * Vector3(mx.x, mx.y, mn.z), xf * Vector3(mn.x, mx.y, mn.z),
			xf * Vector3(mn.x, mn.y, mx.z), xf * Vector3(mx.x, mn.y, mx.z),
			xf * Vector3(mx.x, mx.y, mx.z), xf * Vector3(mn.x, mx.y, mx.z),
		]
		var edges := [
			[0, 1], [1, 2], [2, 3], [3, 0],
			[4, 5], [5, 6], [6, 7], [7, 4],
			[0, 4], [1, 5], [2, 6], [3, 7],
		]
		for e in edges:
			lines.append(c[e[0]])
			lines.append(c[e[1]])

	static func _append_circle_ring(lines: PackedVector3Array, center: Vector3, normal: Vector3, radius: float, segs: int) -> void:
		var n := normal.normalized()
		var u := (Vector3.UP if absf(n.dot(Vector3.UP)) < 0.9 else Vector3.RIGHT).cross(n).normalized()
		var v := n.cross(u).normalized()
		for i in range(segs):
			var a0 := TAU * float(i) / float(segs)
			var a1 := TAU * float(i + 1) / float(segs)
			lines.append(center + (u * cos(a0) + v * sin(a0)) * radius)
			lines.append(center + (u * cos(a1) + v * sin(a1)) * radius)


func get_module_id() -> String:
	return "houdini_3d_handles"


func attach(plugin: EditorPlugin, _bottom_panel: Control) -> void:
	if plugin == null:
		return
	_gizmo_plugin = _HoudiniHandleGizmoPlugin.new(_query)
	plugin.add_node_3d_gizmo_plugin(_gizmo_plugin)


func detach(plugin: EditorPlugin, _bottom_panel: Control) -> void:
	if plugin != null and _gizmo_plugin != null:
		plugin.remove_node_3d_gizmo_plugin(_gizmo_plugin)
	_gizmo_plugin = null


func on_selection_changed(selected_node: Node) -> void:
	if selected_node is HoudiniNode3D:
		refresh_handles_for_node(selected_node)


## Queries Houdini handles for [param node] and refreshes its 3D viewport gizmo.
func refresh_handles_for_node(node: HoudiniNode3D) -> Array:
	if not is_instance_valid(node):
		return []
	var asset: HoudiniAssetNode = node.houdini_get_asset_node()
	if asset == null or asset.get_id() < 0:
		return []
	var handles = await HoudiniNodeUtil.await_task(node, _query.get_handles(asset.get_id()))
	if handles is Array:
		node.set_meta(HANDLES_META_KEY, handles)
		node.update_gizmos()
		return handles
	return []


## Builds the flat update list expected by [method HoudiniHandleQuery.apply_handle_bindings].
static func build_binding_updates(handle_dict: Dictionary) -> Array:
	var updates: Array = []
	var bindings: Dictionary = handle_dict.get("bindings", {})
	for k in bindings.keys():
		var b = bindings[k]
		if b is Dictionary and not str(b.get("asset_parm", "")).is_empty():
			updates.append({
				"parm_name": str(b["asset_parm"]),
				"index": int(b.get("parm_index", 0)),
				"value": float(b.get("value", 0.0)),
			})
	return updates


## Composes a Godot [Transform3D] from Houdini handle bindings (tx/ty/tz, rx/ry/rz deg, sx/sy/sz) (#7).
static func compute_handle_transform(bindings: Dictionary) -> Transform3D:
	var pos := Vector3(
		_HoudiniHandleGizmoPlugin._bval(bindings, "tx", 0.0),
		_HoudiniHandleGizmoPlugin._bval(bindings, "ty", 0.0),
		_HoudiniHandleGizmoPlugin._bval(bindings, "tz", 0.0),
	)
	var rot_deg := Vector3(
		_HoudiniHandleGizmoPlugin._bval(bindings, "rx", 0.0),
		_HoudiniHandleGizmoPlugin._bval(bindings, "ry", 0.0),
		_HoudiniHandleGizmoPlugin._bval(bindings, "rz", 0.0),
	)
	var scl := Vector3(
		_HoudiniHandleGizmoPlugin._bval(bindings, "sx", 1.0),
		_HoudiniHandleGizmoPlugin._bval(bindings, "sy", 1.0),
		_HoudiniHandleGizmoPlugin._bval(bindings, "sz", 1.0),
	)
	var basis := Basis.from_euler(Vector3(deg_to_rad(rot_deg.x), deg_to_rad(rot_deg.y), deg_to_rad(rot_deg.z))).scaled(scl)
	return Transform3D(basis, pos)


## Formats a Godot [Path3D]'s curve points into a Houdini Curve SOP [code]coords[/code] string (#7).
static func path3d_to_houdini_coords(path: Path3D) -> String:
	if path == null or path.curve == null:
		return ""
	var parts := PackedStringArray()
	for i in range(path.curve.point_count):
		var p := path.curve.get_point_position(i)
		parts.append("%s,%s,%s" % [p.x, p.y, p.z])
	return " ".join(parts)


## Populates a Godot [Path3D] from a Houdini Curve SOP [code]coords[/code] string (#7).
static func houdini_coords_to_path3d(coords: String, target_path: Path3D = null) -> Path3D:
	var path := target_path if target_path != null else Path3D.new()
	var curve := Curve3D.new()
	for token in coords.strip_edges().split(" ", false):
		var xyz := token.split(",", false)
		if xyz.size() >= 3:
			curve.add_point(Vector3(float(xyz[0]), float(xyz[1]), float(xyz[2])))
	path.curve = curve
	return path
