@tool
class_name HoudiniMultiMeshOutput
extends RefCounted

## Instances an existing mesh resource once per output point through a [MultiMesh].
##
## P1.8 Enhancements:
## - Supports [code]godot_custom_data[/code] (Color / Vector4 / Vector3 / float) -> MultiMesh.use_custom_data
## - Supports [code]godot_multimesh_col_type[/code] (shared Shape3D per-instance colliders under one StaticBody3D)
## - Applies [HoudiniOutputPostProcessor] hooks to spawned [MultiMeshInstance3D] nodes

const LOG_CATEGORY := "output"

const INSTANCING_FILTER_ATTRIB := "houdini_use_multimesh"
const OUTPUT_NAME_ATTRIB := "godot_multimesh"
const MESH_RESOURCE_ATTRIB := "houdini_mesh_resource"
const CUSTOM_DATA_ATTRIB := "godot_custom_data"
const COLLISION_TYPE_ATTRIB := "godot_multimesh_col_type"

const DEFAULT_MULTIMESH_NAME := "MultiMesh"


static func point_attribs() -> Array:
	return HoudiniPointUtil.ORIENTATION_ATTRIBS + [
		HoudiniPointUtil.COLOR_ATTRIB,
		CUSTOM_DATA_ATTRIB,
		COLLISION_TYPE_ATTRIB,
		"godot_groups",
		"godot_collision_layer",
		"godot_collision_mask",
		"godot_attr_store",
	]


static func output_phase() -> String:
	return "multimesh_output"


static func should_handle(summary: Dictionary) -> bool:
	return HoudiniNodeUtil.output_has(summary, "has_points") \
		and HoudiniNodeUtil.output_has_attribute(summary, "point_attributes", INSTANCING_FILTER_ATTRIB)


static func handle(context: HoudiniOutputContext) -> void:
	HoudiniLog.get_singleton().debug(LOG_CATEGORY, "Handling Multimesh Output")

	var selection := await context.select_points(INSTANCING_FILTER_ATTRIB,
		PackedStringArray(point_attribs() + [OUTPUT_NAME_ATTRIB, MESH_RESOURCE_ATTRIB]))
	if selection == null:
		return

	var by_output := selection.split_by(OUTPUT_NAME_ATTRIB)
	for output_key in by_output:
		var output_name := DEFAULT_MULTIMESH_NAME if output_key == null else str(output_key)

		var by_mesh: Dictionary = by_output[output_key].split_by(MESH_RESOURCE_ATTRIB)
		for resource_path in by_mesh:
			if resource_path == null:
				continue
			var mesh_resource: Resource = load(resource_path)
			if not mesh_resource is Mesh:
				HoudiniLog.get_singleton().warning(LOG_CATEGORY, "Multimesh resource %s is not a Mesh, skipping." % resource_path)
				continue

			var mesh_file_name: String = str(resource_path).get_file().get_basename()
			var point_dict: Dictionary = by_mesh[resource_path].get_points(PackedStringArray(point_attribs()))
			setup_multimesh(context, mesh_resource, output_name + "_" + mesh_file_name, point_dict)


static func setup_multimesh(context: HoudiniOutputContext, mesh_resource: Mesh, multimesh_name: String, point_dict: Dictionary) -> MultiMeshInstance3D:
	if not point_dict.has("P") or not point_dict["P"] is Array:
		HoudiniLog.get_singleton().warning(LOG_CATEGORY, "Multimesh output %s has no P attribute, skipping." % multimesh_name)
		return null

	var positions: Array = point_dict["P"]
	var point_count := positions.size()
	if point_count == 0:
		return null

	var multimesh_instance := context.place(multimesh_name, DEFAULT_MULTIMESH_NAME, MultiMeshInstance3D.new) as MultiMeshInstance3D

	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = mesh_resource

	var center := Vector3.ZERO
	for position in positions:
		center += position
	center /= point_count
	multimesh_instance.transform.origin = center

	var use_colors := HoudiniPointUtil.has_any_color(point_dict)
	var custom_data_arr: Array = point_dict.get(CUSTOM_DATA_ATTRIB, [])
	var use_custom_data := not custom_data_arr.is_empty()

	var instance_xforms: Array[Transform3D] = []
	instance_xforms.resize(point_count)
	var colors := PackedColorArray()
	if use_colors:
		colors.resize(point_count)
	var custom_colors := PackedColorArray()
	if use_custom_data:
		custom_colors.resize(point_count)

	for i in range(point_count):
		instance_xforms[i] = HoudiniPointUtil.transform_from_point(point_dict, i, positions[i] - center)
		if use_colors:
			colors[i] = HoudiniPointUtil.read_color(point_dict, i)
		if use_custom_data:
			custom_colors[i] = _to_custom_color(custom_data_arr[i]) if i < custom_data_arr.size() else Color.BLACK

	populate_multimesh_buffer(multimesh, instance_xforms, colors, custom_colors)
	multimesh_instance.multimesh = multimesh

	# Optional shared-Shape3D instance colliders
	var col_type_arr: Array = point_dict.get(COLLISION_TYPE_ATTRIB, [])
	var col_type := int(col_type_arr[0]) if (not col_type_arr.is_empty() and col_type_arr[0] != null) else HoudiniCollisionBuilder.COLLISION_NONE
	if col_type != HoudiniCollisionBuilder.COLLISION_NONE:
		_build_multimesh_colliders(multimesh_instance, mesh_resource, instance_xforms, col_type, context)

	context.post_process(multimesh_instance, point_dict)
	return multimesh_instance


static func _build_multimesh_colliders(
	mmi: MultiMeshInstance3D,
	mesh: Mesh,
	xforms: Array[Transform3D],
	col_type: int,
	context: HoudiniOutputContext,
) -> void:
	var shared_shape: Shape3D = null
	var shape_offset := Vector3.ZERO
	var aabb := mesh.get_aabb()
	match col_type:
		HoudiniCollisionBuilder.COLLISION_SIMPLE_BOX:
			var box := BoxShape3D.new()
			box.size = Vector3(maxf(aabb.size.x, 0.001), maxf(aabb.size.y, 0.001), maxf(aabb.size.z, 0.001))
			shared_shape = box
			shape_offset = aabb.get_center()
		HoudiniCollisionBuilder.COLLISION_SIMPLE_SPHERE:
			var sphere := SphereShape3D.new()
			sphere.radius = maxf(aabb.size.length() * 0.5, 0.001)
			shared_shape = sphere
			shape_offset = aabb.get_center()
		HoudiniCollisionBuilder.COLLISION_SIMPLE_CAPSULE:
			var cap := CapsuleShape3D.new()
			var r := maxf(maxf(aabb.size.x, aabb.size.z) * 0.5, 0.001)
			cap.radius = r
			cap.height = maxf(aabb.size.y, r * 2.0)
			shared_shape = cap
			shape_offset = aabb.get_center()
		HoudiniCollisionBuilder.COLLISION_TRIMESH:
			shared_shape = mesh.create_trimesh_shape()
		_:
			shared_shape = mesh.create_convex_shape()

	if shared_shape == null:
		return

	var body := StaticBody3D.new()
	body.name = "MultiMeshColliders"
	mmi.add_child(body)
	context.own(body)
	for i in range(xforms.size()):
		var col := CollisionShape3D.new()
		col.name = "InstanceCol_%d" % i
		col.shape = shared_shape
		col.transform = xforms[i] * Transform3D(Basis.IDENTITY, shape_offset)
		body.add_child(col)
		context.own(col)


## Packs transforms + optional per-instance colors & custom_data into a single bulk
## [member MultiMesh.buffer] upload (shared by [HoudiniMultiMeshOutput] and [HoudiniPartInstancerOutput]).
static func populate_multimesh_buffer(multimesh: MultiMesh, xforms: Array, colors: PackedColorArray = PackedColorArray(), custom_data: PackedColorArray = PackedColorArray()) -> void:
	var count := xforms.size()
	var use_colors := colors.size() == count and count > 0
	var use_custom := custom_data.size() == count and count > 0
	multimesh.use_colors = use_colors
	multimesh.use_custom_data = use_custom
	multimesh.instance_count = count
	if count <= 0:
		return

	var stride := 12 + (4 if use_colors else 0) + (4 if use_custom else 0)
	var buf := PackedFloat32Array()
	buf.resize(count * stride)
	for i in range(count):
		var xf: Transform3D = xforms[i]
		var o := i * stride
		buf[o + 0] = xf.basis.x.x
		buf[o + 1] = xf.basis.y.x
		buf[o + 2] = xf.basis.z.x
		buf[o + 3] = xf.origin.x
		buf[o + 4] = xf.basis.x.y
		buf[o + 5] = xf.basis.y.y
		buf[o + 6] = xf.basis.z.y
		buf[o + 7] = xf.origin.y
		buf[o + 8] = xf.basis.x.z
		buf[o + 9] = xf.basis.y.z
		buf[o + 10] = xf.basis.z.z
		buf[o + 11] = xf.origin.z
		var cursor := o + 12
		if use_colors:
			var col := colors[i]
			buf[cursor + 0] = col.r
			buf[cursor + 1] = col.g
			buf[cursor + 2] = col.b
			buf[cursor + 3] = col.a
			cursor += 4
		if use_custom:
			var cd := custom_data[i]
			buf[cursor + 0] = cd.r
			buf[cursor + 1] = cd.g
			buf[cursor + 2] = cd.b
			buf[cursor + 3] = cd.a
	multimesh.buffer = buf


static func _to_custom_color(val: Variant) -> Color:
	if val is Color:
		return val
	if val is Vector4:
		return Color(val.x, val.y, val.z, val.w)
	if val is Vector3:
		return Color(val.x, val.y, val.z, 1.0)
	if val is Vector2:
		return Color(val.x, val.y, 0.0, 1.0)
	if val is float or val is int:
		return Color(float(val), 0.0, 0.0, 1.0)
	return Color.BLACK
