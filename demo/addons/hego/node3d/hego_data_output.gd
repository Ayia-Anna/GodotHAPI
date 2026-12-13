@tool
class_name HEGoDataOutput
extends RefCounted

## Pluggable P3.15 Data Asset Output handler registered on [HEGoOutputPipeline] (priority 35).
##
## Extracts Houdini point/prim/detail attributes tagged with [code]hego_data_table[/code] into
## [HEGoDataTable] resources (using P2.12 zero-boxing [code]load_attributes_packed[/code])
## and optionally saves them to [code].tres[/code], [code].json[/code], or [code].csv[/code]
## when [code]hego_data_export_path[/code] is set.

const LOG_CATEGORY := "output"
const DATA_TABLE_ATTRIB := "hego_data_table"
const DATA_EXPORT_PATH_ATTRIB := "hego_data_export_path"
const DATA_META_KEY := &"hego_data_tables"


static func output_phase() -> String:
	return "data_output"


static func should_handle(summary: Dictionary) -> bool:
	if HEGoNodeUtil.output_has(summary, "has_points") and HEGoNodeUtil.output_has_attribute(summary, "point_attributes", DATA_TABLE_ATTRIB):
		return true
	if HEGoNodeUtil.output_has(summary, "has_mesh") and HEGoNodeUtil.output_has_attribute(summary, "prim_attributes", DATA_TABLE_ATTRIB):
		return true
	if summary.has("detail_attributes") and HEGoNodeUtil.output_has_attribute(summary, "detail_attributes", DATA_TABLE_ATTRIB):
		return true
	return false


static func handle(context: HEGoOutputContext) -> void:
	if context == null or context.asset == null or context.asset.get_id() < 0:
		return

	var tables: Dictionary = {}
	var point_output: HEGoPointOutput = await context.await_task(context.asset.get_point_output())
	if point_output != null and point_output.is_valid():
		if point_output.has_attribute(DATA_TABLE_ATTRIB, HEGoPointOutput.OWNER_POINT) \
				or point_output.has_attribute(DATA_TABLE_ATTRIB, HEGoPointOutput.OWNER_DETAIL):
			var pt_table := await extract_from_point_output(context.host, point_output)
			if pt_table != null:
				tables[pt_table.table_name] = pt_table

	var surface_output: HEGoSurfaceOutput = await context.await_task(context.asset.get_surface_output())
	if surface_output != null and surface_output.is_valid():
		if surface_output.has_attribute(DATA_TABLE_ATTRIB, HEGoSurfaceOutput.OWNER_PRIM) \
				or surface_output.has_attribute(DATA_TABLE_ATTRIB, HEGoSurfaceOutput.OWNER_DETAIL):
			var surf_table := await extract_from_surface_output(context.host, surface_output)
			if surf_table != null:
				tables[surf_table.table_name] = surf_table

	if not tables.is_empty() and is_instance_valid(context.host):
		context.host.set_meta(DATA_META_KEY, tables)


## Extracts all point attributes from [param point_output] into a [HEGoDataTable] using
## zero-boxing [method HEGoPointOutput.load_attributes_packed].
static func extract_from_point_output(host: Node, point_output: HEGoPointOutput, columns: PackedStringArray = PackedStringArray(), default_name: String = "PointsData") -> HEGoDataTable:
	if point_output == null or not point_output.is_valid():
		return null

	var names := columns if not columns.is_empty() else point_output.get_attribute_names(HEGoPointOutput.OWNER_POINT)
	var filtered := _filter_data_columns(names)
	if filtered.is_empty():
		return null

	await HEGoNodeUtil.await_task(host, point_output.load_attributes_packed(filtered, HEGoPointOutput.OWNER_POINT))

	var table_name := default_name
	var export_path := ""
	if point_output.has_attribute(DATA_TABLE_ATTRIB, HEGoPointOutput.OWNER_DETAIL):
		await HEGoNodeUtil.await_task(host, point_output.load_attributes_packed(PackedStringArray([DATA_TABLE_ATTRIB]), HEGoPointOutput.OWNER_DETAIL))
		var v = point_output.get_attribute_packed(DATA_TABLE_ATTRIB, HEGoPointOutput.OWNER_DETAIL)
		if v != null and HEGoDataTable._collection_size(v) > 0 and not str(v[0]).is_empty():
			table_name = str(v[0])
	elif point_output.has_attribute(DATA_TABLE_ATTRIB, HEGoPointOutput.OWNER_POINT):
		await HEGoNodeUtil.await_task(host, point_output.load_attributes_packed(PackedStringArray([DATA_TABLE_ATTRIB]), HEGoPointOutput.OWNER_POINT))
		var v = point_output.get_attribute_packed(DATA_TABLE_ATTRIB, HEGoPointOutput.OWNER_POINT)
		if v != null and HEGoDataTable._collection_size(v) > 0 and not str(v[0]).is_empty():
			table_name = str(v[0])

	if point_output.has_attribute(DATA_EXPORT_PATH_ATTRIB, HEGoPointOutput.OWNER_DETAIL):
		await HEGoNodeUtil.await_task(host, point_output.load_attributes_packed(PackedStringArray([DATA_EXPORT_PATH_ATTRIB]), HEGoPointOutput.OWNER_DETAIL))
		var ep = point_output.get_attribute_packed(DATA_EXPORT_PATH_ATTRIB, HEGoPointOutput.OWNER_DETAIL)
		if ep != null and HEGoDataTable._collection_size(ep) > 0:
			export_path = str(ep[0])

	var col_dict: Dictionary = {}
	for col in filtered:
		var packed = point_output.get_attribute_packed(col, HEGoPointOutput.OWNER_POINT)
		if packed != null:
			col_dict[col] = packed

	var table := HEGoDataTable.from_column_arrays(table_name, col_dict, {"source": "point_output"})
	if not export_path.is_empty():
		var err := table.save_auto(export_path)
		if err != OK:
			HEGoLog.get_singleton().error(LOG_CATEGORY, "Failed to save HEGoDataTable to %s (err=%d)" % [export_path, err])
	return table


## Extracts primitive (or point) attributes from [param surface_output] into a [HEGoDataTable].
static func extract_from_surface_output(host: Node, surface_output: HEGoSurfaceOutput, owner: int = HEGoSurfaceOutput.OWNER_PRIM, columns: PackedStringArray = PackedStringArray(), default_name: String = "SurfaceData") -> HEGoDataTable:
	if surface_output == null or not surface_output.is_valid():
		return null

	var names := columns if not columns.is_empty() else surface_output.get_attribute_names(owner)
	var filtered := _filter_data_columns(names)
	if filtered.is_empty():
		return null

	await HEGoNodeUtil.await_task(host, surface_output.load_attributes_packed(filtered, owner))

	var table_name := default_name
	var export_path := ""
	if surface_output.has_attribute(DATA_TABLE_ATTRIB, HEGoSurfaceOutput.OWNER_DETAIL):
		await HEGoNodeUtil.await_task(host, surface_output.load_attributes_packed(PackedStringArray([DATA_TABLE_ATTRIB]), HEGoSurfaceOutput.OWNER_DETAIL))
		var v = surface_output.get_attribute_packed(DATA_TABLE_ATTRIB, HEGoSurfaceOutput.OWNER_DETAIL)
		if v != null and HEGoDataTable._collection_size(v) > 0 and not str(v[0]).is_empty():
			table_name = str(v[0])
	elif surface_output.has_attribute(DATA_TABLE_ATTRIB, HEGoSurfaceOutput.OWNER_PRIM):
		await HEGoNodeUtil.await_task(host, surface_output.load_attributes_packed(PackedStringArray([DATA_TABLE_ATTRIB]), HEGoSurfaceOutput.OWNER_PRIM))
		var v = surface_output.get_attribute_packed(DATA_TABLE_ATTRIB, HEGoSurfaceOutput.OWNER_PRIM)
		if v != null and HEGoDataTable._collection_size(v) > 0 and not str(v[0]).is_empty():
			table_name = str(v[0])

	if surface_output.has_attribute(DATA_EXPORT_PATH_ATTRIB, HEGoSurfaceOutput.OWNER_DETAIL):
		await HEGoNodeUtil.await_task(host, surface_output.load_attributes_packed(PackedStringArray([DATA_EXPORT_PATH_ATTRIB]), HEGoSurfaceOutput.OWNER_DETAIL))
		var ep = surface_output.get_attribute_packed(DATA_EXPORT_PATH_ATTRIB, HEGoSurfaceOutput.OWNER_DETAIL)
		if ep != null and HEGoDataTable._collection_size(ep) > 0:
			export_path = str(ep[0])

	var col_dict: Dictionary = {}
	for col in filtered:
		var packed = surface_output.get_attribute_packed(col, owner)
		if packed != null:
			col_dict[col] = packed

	var table := HEGoDataTable.from_column_arrays(table_name, col_dict, {"source": "surface_output", "owner": owner})
	if not export_path.is_empty():
		var err := table.save_auto(export_path)
		if err != OK:
			HEGoLog.get_singleton().error(LOG_CATEGORY, "Failed to save HEGoDataTable to %s (err=%d)" % [export_path, err])
	return table


static func _filter_data_columns(names: PackedStringArray) -> PackedStringArray:
	var out := PackedStringArray()
	for n in names:
		if n.is_empty() or n.begins_with("__") or n == DATA_TABLE_ATTRIB or n == DATA_EXPORT_PATH_ATTRIB:
			continue
		out.append(n)
	return out
