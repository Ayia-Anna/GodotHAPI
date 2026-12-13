@tool
class_name HEGoHandleGizmoModule
extends HEGoEditorModule

## Modular editor extension (P1.9) exposing Houdini 3D Handles (Transform / Bound)
## as interactive Godot 3D Viewport gizmos via [EditorNode3DGizmoPlugin].

const HANDLES_META_KEY := &"hego_handles_cache"

var _gizmo_plugin: _HEGoHandleGizmoPlugin
var _query: HEGoHandleQuery = HEGoHandleQuery.new()


class _HEGoHandleGizmoPlugin extends EditorNode3DGizmoPlugin:
	var query: HEGoHandleQuery

	func _init(p_query: HEGoHandleQuery) -> void:
		query = p_query
		create_material("xform_lines", Color(0.95, 0.72, 0.20, 0.95))
		create_material("bound_lines", Color(0.30, 0.80, 1.0, 0.90))
		create_handle_material("handles")

	func _get_gizmo_name() -> String:
		return "HEGoHoudiniHandles"

	func _has_gizmo(for_node_3d: Node3D) -> bool:
		return for_node_3d is HEGoNode3D

	func _redraw(gizmo: EditorNode3DGizmo) -> void:
		gizmo.clear()
		var node := gizmo.get_node_3d()
		if node == null or not node.has_meta(HANDLES_META_KEY):
			return

		var handles: Array = node.get_meta(HANDLES_META_KEY)
		var handle_pts := PackedVector3Array()
		var handle_ids := PackedInt32Array()
		var xform_lines := PackedVector3Array()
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
				_append_box_wireframe(bound_lines, bmin, bmax)
				# Encode handle_id = h_idx * 10 + sub_id (0=+X, 1=-X, 2=+Y, 3=-Y, 4=+Z, 5=-Z)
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
					handle_ids.append(h_idx * 10 + sub_id)
			else:
				var pos := Vector3(
					_bval(bindings, "tx", 0.0),
					_bval(bindings, "ty", 0.0),
					_bval(bindings, "tz", 0.0),
				)
				# 3 axis tips for translating along X/Y/Z
				var axes := [Vector3.RIGHT, Vector3.UP, Vector3.BACK]
				for sub_id in range(3):
					var tip: Vector3 = pos + axes[sub_id]
					xform_lines.append(pos)
					xform_lines.append(tip)
					handle_pts.append(tip)
					handle_ids.append(h_idx * 10 + sub_id)

		if not xform_lines.is_empty():
			gizmo.add_lines(xform_lines, get_material("xform_lines", gizmo))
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
			var axis_idx := clampi(sub_id, 0, 2)
			var pos := Vector3(_bval(bindings, "tx", 0.0), _bval(bindings, "ty", 0.0), _bval(bindings, "tz", 0.0))
			var axes: Array[Vector3] = [Vector3.RIGHT, Vector3.UP, Vector3.BACK]
			var axis: Vector3 = axes[axis_idx]
			var closest := Geometry3D.get_closest_points_between_segments(
				pos - axis * 1000.0, pos + axis * 1000.0,
				ray_origin, ray_origin + ray_dir * 1000.0
			)
			if closest.size() >= 1:
				var new_val: float = closest[0][axis_idx] - 1.0
				var tx_keys: PackedStringArray = PackedStringArray(["tx", "ty", "tz"])
				var key: String = tx_keys[axis_idx]
				if bindings.has(key):
					bindings[key]["value"] = new_val

		node.set_meta(HANDLES_META_KEY, handles)
		node.update_gizmos()

	func _commit_handle(gizmo: EditorNode3DGizmo, handle_id: int, _secondary: bool, _restore: Variant, cancel: bool) -> void:
		var node := gizmo.get_node_3d()
		if node == null or not (node is HEGoNode3D) or not node.has_meta(HANDLES_META_KEY):
			return
		var handles: Array = node.get_meta(HANDLES_META_KEY)
		var h_idx := handle_id / 10
		if h_idx < 0 or h_idx >= handles.size():
			return
		if cancel and _restore is Dictionary:
			handles[h_idx]["bindings"] = _restore
			node.set_meta(HANDLES_META_KEY, handles)
			node.update_gizmos()
			return

		var updates := HEGoHandleGizmoModule.build_binding_updates(handles[h_idx])
		if updates.is_empty():
			return
		var asset: HEGoAssetNode = node.hego_get_asset_node()
		if asset != null and asset.get_id() >= 0:
			await HEGoNodeUtil.await_task(node, query.apply_handle_bindings(asset.get_id(), updates))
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


func get_module_id() -> String:
	return "hego_3d_handles"


func attach(plugin: EditorPlugin, _bottom_panel: Control) -> void:
	if plugin == null:
		return
	_gizmo_plugin = _HEGoHandleGizmoPlugin.new(_query)
	plugin.add_node_3d_gizmo_plugin(_gizmo_plugin)


func detach(plugin: EditorPlugin, _bottom_panel: Control) -> void:
	if plugin != null and _gizmo_plugin != null:
		plugin.remove_node_3d_gizmo_plugin(_gizmo_plugin)
	_gizmo_plugin = null


func on_selection_changed(selected_node: Node) -> void:
	if selected_node is HEGoNode3D:
		refresh_handles_for_node(selected_node)


## Queries Houdini handles for [param node] and refreshes its 3D viewport gizmo.
func refresh_handles_for_node(node: HEGoNode3D) -> Array:
	if not is_instance_valid(node):
		return []
	var asset: HEGoAssetNode = node.hego_get_asset_node()
	if asset == null or asset.get_id() < 0:
		return []
	var handles = await HEGoNodeUtil.await_task(node, _query.get_handles(asset.get_id()))
	if handles is Array:
		node.set_meta(HANDLES_META_KEY, handles)
		node.update_gizmos()
		return handles
	return []


## Builds the flat update list expected by [method HEGoHandleQuery.apply_handle_bindings].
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
