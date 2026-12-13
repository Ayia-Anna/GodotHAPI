@tool
class_name HEGoDataTable
extends Resource

## Structured Houdini Data Asset (P3.15, Godot equivalent of UE DataTable / DataAsset).
##
## Holds typed rows extracted from Houdini point, primitive, or detail attributes and exports
## cleanly to [code].tres[/code], JSON, or CSV.

@export var table_name: String = ""
@export var columns: PackedStringArray = PackedStringArray()
@export var rows: Array[Dictionary] = []
@export var metadata: Dictionary = {}


## Builds a [HEGoDataTable] from a dictionary mapping [code]column_name -> Array/Packed*Array[/code].
static func from_column_arrays(p_name: String, column_data: Dictionary, p_meta: Dictionary = {}) -> HEGoDataTable:
	var table := HEGoDataTable.new()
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
