@tool
class_name HoudiniSocketOutput
extends RefCounted

## Turns Houdini socket points ([code]mesh_socket_name[/code] / [code]godot_mesh_socket[/code])
## into Godot [Marker3D] nodes under [code]Outputs/[/code] (P1.5).

const LOG_CATEGORY := "output"
const SOCKET_NAME_ATTRIB := "mesh_socket_name"
const ALT_SOCKET_NAME_ATTRIB := "godot_mesh_socket"
const SOCKET_FILTER_ATTRIB := "godot_is_socket"
const DEFAULT_SOCKET_PREFIX := "Socket"


static func output_phase() -> String:
	return "socket_output"


static func should_handle(summary: Dictionary) -> bool:
	if not HoudiniNodeUtil.output_has(summary, "has_points"):
		return false
	return HoudiniNodeUtil.output_has_attribute(summary, "point_attributes", SOCKET_NAME_ATTRIB) \
		or HoudiniNodeUtil.output_has_attribute(summary, "point_attributes", ALT_SOCKET_NAME_ATTRIB) \
		or HoudiniNodeUtil.output_has_attribute(summary, "point_attributes", SOCKET_FILTER_ATTRIB)


static func handle(context: HoudiniOutputContext) -> void:
	var output: HoudiniPointOutput = await context.await_task(context.asset.get_point_output())
	if output == null or not output.is_valid():
		return

	var wanted := PackedStringArray(HoudiniPointUtil.ORIENTATION_ATTRIBS)
	for extra in [SOCKET_NAME_ATTRIB, ALT_SOCKET_NAME_ATTRIB, SOCKET_FILTER_ATTRIB, "godot_groups", "godot_attr_store"]:
		if output.has_attribute(extra):
			wanted.append(extra)
	for meta_attr in output.get_attribute_names_with_prefix("godot_meta_"):
		wanted.append(meta_attr)

	await context.await_task(output.load_attributes(wanted))
	var selection: HoudiniPointSelection = output.select_all()
	if output.has_attribute(SOCKET_FILTER_ATTRIB):
		selection = output.filter_by(SOCKET_FILTER_ATTRIB, 1)
	if selection == null or selection.size() == 0:
		return

	var point_dict: Dictionary = selection.get_points(wanted)
	spawn_sockets(context, point_dict)


static func spawn_sockets(context: HoudiniOutputContext, point_dict: Dictionary) -> Array[Marker3D]:
	var spawned: Array[Marker3D] = []
	if not point_dict.has("P") or not (point_dict["P"] is Array):
		return spawned

	var positions: Array = point_dict["P"]
	var names_a: Array = point_dict.get(SOCKET_NAME_ATTRIB, [])
	var names_b: Array = point_dict.get(ALT_SOCKET_NAME_ATTRIB, [])

	for i in range(positions.size()):
		var sock_name := ""
		if i < names_a.size() and names_a[i] != null:
			sock_name = str(names_a[i]).strip_edges()
		if sock_name.is_empty() and i < names_b.size() and names_b[i] != null:
			sock_name = str(names_b[i]).strip_edges()
		if sock_name.is_empty() and not point_dict.has(SOCKET_FILTER_ATTRIB):
			continue
		if sock_name.is_empty():
			sock_name = "%s_%d" % [DEFAULT_SOCKET_PREFIX, i]

		var xform := HoudiniPointUtil.transform_from_point(point_dict, i, positions[i])
		var marker := context.place(sock_name, DEFAULT_SOCKET_PREFIX, Marker3D.new, true) as Marker3D
		marker.transform = xform
		marker.set_meta("godot_socket_name", sock_name)

		var row_meta: Dictionary = {}
		for k in point_dict.keys():
			var arr = point_dict[k]
			if arr is Array and i < arr.size():
				row_meta[k] = arr[i]
		context.post_process(marker, row_meta)
		spawned.append(marker)

	return spawned
