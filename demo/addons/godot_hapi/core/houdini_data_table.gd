@tool
class_name HoudiniDataTable
extends Resource

## Structured Houdini Data Asset (P3.15, Godot equivalent of UE DataTable / DataAsset).
##
## Holds typed rows extracted from Houdini point, primitive, or detail attributes and exports
## cleanly to [code].tres[/code], JSON, or CSV.

@export var table_name: String = ""
@export var columns: PackedStringArray = PackedStringArray()
@export var rows: Array[Dictionary] = []
@export var metadata: Dictionary = {}


## Builds a [HoudiniDataTable] from a dictionary mapping [code]column_name -> Array/Packed*Array[/code].
static func from_column_arrays(p_name: String, column_data: Dictionary, p_meta: Dictionary = {}) -> HoudiniDataTable:
	var table := HoudiniDataTable.new()
	table.table_name = p_name
	table.metadata = p_meta.duplicate(true)

	var col_names := PackedStringArray()
	var row_count := 0
	for k in column_data.keys():
		var col_name := str(k)
		col_names.append(col_name)
		var arr = column_data[k]
		if arr != null:
			var sz := _collection_size(arr)
			if sz > row_count:
				row_count = sz
	col_names.sort()
	table.columns = col_names

	var out_rows: Array[Dictionary] = []
	out_rows.resize(row_count)
	for r in range(row_count):
		var row: Dictionary = {}
		for col_name in col_names:
			var arr = column_data.get(col_name)
			var sz := _collection_size(arr)
			if sz == 1:
				row[col_name] = arr[0]
			elif r < sz:
				row[col_name] = arr[r]
			else:
				row[col_name] = null
		out_rows[r] = row
	table.rows = out_rows
	return table


func get_row_count() -> int:
	return rows.size()


func find_row(column: String, value: Variant) -> Dictionary:
	for row in rows:
		if row.has(column) and row[column] == value:
			return row
	return {}


func get_column_values(column: String) -> Array:
	var out: Array = []
	out.resize(rows.size())
	for i in range(rows.size()):
		out[i] = rows[i].get(column)
	return out


func to_json_string(pretty: bool = true) -> String:
	var json_rows: Array = []
	for row in rows:
		var clean_row: Dictionary = {}
		for k in row.keys():
			clean_row[k] = _to_json_value(row[k])
		json_rows.append(clean_row)
	var payload := {
		"table_name": table_name,
		"columns": Array(columns),
		"metadata": _to_json_value(metadata),
		"rows": json_rows,
	}
	return JSON.stringify(payload, "  " if pretty else "")


func to_csv_string() -> String:
	var lines := PackedStringArray()
	var header := PackedStringArray()
	for col in columns:
		header.append(_csv_escape(col))
	lines.append(",".join(header))

	for row in rows:
		var fields := PackedStringArray()
		for col in columns:
			fields.append(_csv_escape(_format_csv_cell(row.get(col))))
		lines.append(",".join(fields))
	return "\n".join(lines) + "\n"


func save_tres(path: String) -> Error:
	_ensure_parent_dir(path)
	return ResourceSaver.save(self, path)


func save_json(path: String, pretty: bool = true) -> Error:
	_ensure_parent_dir(path)
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(to_json_string(pretty))
	f.close()
	return OK


func save_csv(path: String) -> Error:
	_ensure_parent_dir(path)
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(to_csv_string())
	f.close()
	return OK


## Saves according to file extension ([code].tres[/code], [code].json[/code], [code].csv[/code]).
func save_auto(path: String) -> Error:
	var ext := path.get_extension().to_lower()
	match ext:
		"json":
			return save_json(path)
		"csv":
			return save_csv(path)
		_:
			return save_tres(path)


## Generates a strongly-typed Godot 4 [Resource] GDScript class matching this table's columns (#8),
## giving full GDScript autocompletion and Inspector editing without manual boilerplate.
func generate_typed_resource_script(p_class_name: String, save_path: String = "") -> String:
	var safe_class := p_class_name.strip_edges().replace(" ", "_")
	if safe_class.is_empty():
		safe_class = "HoudiniRowResource"

	var lines := PackedStringArray([
		"@tool",
		"class_name %s" % safe_class,
		"extends Resource",
		"",
		"## Auto-generated typed Resource from HoudiniDataTable '%s'." % table_name,
		"",
	])

	var col_types: Dictionary = {}
	for col in columns:
		var ident := _safe_gd_ident(col)
		var inferred := _infer_column_type(col)
		col_types[col] = {"ident": ident, "type": inferred["type"], "default": inferred["default"]}
		lines.append("@export var %s: %s = %s" % [ident, inferred["type"], inferred["default"]])

	lines.append("")
	lines.append("static func from_dict(row: Dictionary) -> %s:" % safe_class)
	lines.append("\tvar inst := %s.new()" % safe_class)
	for col in columns:
		var info: Dictionary = col_types[col]
		lines.append("\tif row.has(\"%s\") and row[\"%s\"] != null:" % [col, col])
		lines.append("\t\tinst.%s = row[\"%s\"]" % [info["ident"], col])
	lines.append("\treturn inst")
	lines.append("")
	lines.append("static func from_table(table: HoudiniDataTable) -> Array[%s]:" % safe_class)
	lines.append("\tvar out: Array[%s] = []" % safe_class)
	lines.append("\tif table == null:")
	lines.append("\t\treturn out")
	lines.append("\tfor r in table.rows:")
	lines.append("\t\tout.append(from_dict(r))")
	lines.append("\treturn out")

	var source := "\n".join(lines) + "\n"
	if not save_path.is_empty():
		_ensure_parent_dir(save_path)
		var f := FileAccess.open(save_path, FileAccess.WRITE)
		if f != null:
			f.store_string(source)
			f.close()
	return source


func _infer_column_type(col: String) -> Dictionary:
	for row in rows:
		var v = row.get(col)
		if v == null:
			continue
		if v is bool:
			return {"type": "bool", "default": "false"}
		if v is int:
			return {"type": "int", "default": "0"}
		if v is float:
			return {"type": "float", "default": "0.0"}
		if v is Vector2:
			return {"type": "Vector2", "default": "Vector2.ZERO"}
		if v is Vector3:
			return {"type": "Vector3", "default": "Vector3.ZERO"}
		if v is Vector4:
			return {"type": "Vector4", "default": "Vector4.ZERO"}
		if v is Color:
			return {"type": "Color", "default": "Color.WHITE"}
		if v is String:
			return {"type": "String", "default": "\"\""}
	return {"type": "Variant", "default": "null"}


static func _safe_gd_ident(raw: String) -> String:
	var s := raw.strip_edges()
	var out := ""
	for i in range(s.length()):
		var ch := s[i]
		if (ch >= "a" and ch <= "z") or (ch >= "A" and ch <= "Z") or (ch >= "0" and ch <= "9") or ch == "_":
			out += ch
		else:
			out += "_"
	if out.is_empty() or (out[0] >= "0" and out[0] <= "9"):
		out = "col_" + out
	return out


static func _ensure_parent_dir(path: String) -> void:
	var dir_path := path.get_base_dir()
	if not dir_path.is_empty():
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir_path))


static func _collection_size(arr: Variant) -> int:
	if arr == null:
		return 0
	if arr is Array:
		return (arr as Array).size()
	if arr is PackedInt32Array:
		return (arr as PackedInt32Array).size()
	if arr is PackedFloat32Array:
		return (arr as PackedFloat32Array).size()
	if arr is PackedVector2Array:
		return (arr as PackedVector2Array).size()
	if arr is PackedVector3Array:
		return (arr as PackedVector3Array).size()
	if arr is PackedColorArray:
		return (arr as PackedColorArray).size()
	if arr is PackedStringArray:
		return (arr as PackedStringArray).size()
	return 0


static func _to_json_value(v: Variant) -> Variant:
	if v is Vector2:
		return [v.x, v.y]
	if v is Vector3:
		return [v.x, v.y, v.z]
	if v is Vector4:
		return [v.x, v.y, v.z, v.w]
	if v is Color:
		return [v.r, v.g, v.b, v.a]
	if v is Vector2i:
		return [v.x, v.y]
	if v is Vector3i:
		return [v.x, v.y, v.z]
	if v is Dictionary:
		var out: Dictionary = {}
		for k in (v as Dictionary).keys():
			out[str(k)] = _to_json_value((v as Dictionary)[k])
		return out
	if v is Array:
		var out: Array = []
		for item in (v as Array):
			out.append(_to_json_value(item))
		return out
	return v


static func _format_csv_cell(v: Variant) -> String:
	if v == null:
		return ""
	if v is Vector2:
		return "%s;%s" % [v.x, v.y]
	if v is Vector3:
		return "%s;%s;%s" % [v.x, v.y, v.z]
	if v is Color:
		return "%s;%s;%s;%s" % [v.r, v.g, v.b, v.a]
	return str(v)


static func _csv_escape(s: String) -> String:
	if s.contains(",") or s.contains("\"") or s.contains("\n") or s.contains("\r"):
		return "\"" + s.replace("\"", "\"\"") + "\""
	return s
