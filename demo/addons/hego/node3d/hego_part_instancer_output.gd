@tool
class_name HEGoPartInstancerOutput
extends RefCounted

## Turns Houdini Packed Primitives / Part Instancers (HAPI_PARTTYPE_INSTANCER) into
## Godot [MultiMeshInstance3D] nodes under [code]Outputs/[/code] (P1.8).

const LOG_CATEGORY := "output"
static var _extractor: HEGoInstancerExtractor = HEGoInstancerExtractor.new()


static func output_phase() -> String:
	return "part_instancer_output"


static func should_handle(summary: Dictionary) -> bool:
	return _extractor.is_hierarchy_instancing() or bool(summary.get("has_instancers", false))


static func handle(context: HEGoOutputContext) -> void:
	if context == null or context.asset == null or context.asset.get_id() < 0:
		return
	var entries = await context.await_task(
		_extractor.extract_part_instancers(context.asset.get_id(), PackedStringArray(HEGoMeshOutput.POINT_ATTRIBS))
	)
	if not (entries is Array) or entries.is_empty():
		return

	for entry_idx in range(entries.size()):
		var entry: Dictionary = entries[entry_idx]
		var instanced_surfaces: Array = entry.get("instanced_surfaces", [])
		var xforms: Array = entry.get("transforms", [])
		if instanced_surfaces.is_empty() or xforms.is_empty():
			continue

		var colors: PackedColorArray = entry.get("colors", PackedColorArray())
		var custom_data: PackedColorArray = entry.get("custom_data", PackedColorArray())
		var part_id := int(entry.get("part_id", entry_idx))

		for s_idx in range(instanced_surfaces.size()):
			var surf_out: HEGoSurfaceOutput = instanced_surfaces[s_idx]
			if surf_out == null or not surf_out.is_valid():
				continue
			var surf_dict: Dictionary = surf_out.select_all().get_surface()
			var array_mesh := HEGoMeshOutput.build_array_mesh({null: surf_dict}, context.materials, context)
			if array_mesh == null:
				continue

			var node_name := "PartInstancer_%d_%d" % [part_id, s_idx]
			var mmi := context.place(node_name, node_name, MultiMeshInstance3D.new) as MultiMeshInstance3D
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = array_mesh
			mm.use_colors = colors.size() == xforms.size()
			mm.use_custom_data = custom_data.size() == xforms.size()
			mm.instance_count = xforms.size()
			for i in range(xforms.size()):
				mm.set_instance_transform(i, xforms[i])
				if mm.use_colors:
					mm.set_instance_color(i, colors[i])
				if mm.use_custom_data:
					mm.set_instance_custom_data(i, custom_data[i])
			mmi.multimesh = mm
			context.post_process(mmi, {})
