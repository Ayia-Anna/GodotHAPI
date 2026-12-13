@tool
class_name HEGoShelfConfig
extends RefCounted

## Stateless HDA discovery & manifest persistence helper for P3.15 Shelf Tools.

const SETTING_SHELF_FOLDERS := "hego/shelf/folders"
const DEFAULT_SHELF_FOLDERS := ["res://hdas"]
const MANIFEST_FILENAME := "hego_shelf.json"
const HDA_EXTENSIONS := ["hda", "hdalc", "hdanc", "otl", "otllc", "otlnc"]

const MODE_GENERATOR := "generator"
const MODE_MODIFIER := "modifier"


## Scans configured folders (and any [code]hego_shelf.json[/code] manifests) to build the tool catalog.
static func discover_tools(folders: PackedStringArray = PackedStringArray()) -> Array[Dictionary]:
	var scan_dirs := folders
	if scan_dirs.is_empty():
		scan_dirs = get_configured_folders()

	var tools: Array[Dictionary] = []
	var seen_paths: Dictionary = {}

	for folder in scan_dirs:
		if folder.is_empty():
			continue
		var manifest_path := folder.path_join(MANIFEST_FILENAME)
		if FileAccess.file_exists(manifest_path):
			for entry in load_manifest(manifest_path):
				var p := str(entry.get("hda_path", ""))
				if not p.is_empty() and not seen_paths.has(p):
					seen_paths[p] = true
					tools.append(entry)

		_scan_dir_recursive(folder, tools, seen_paths, 0)

	tools.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return str(a.get("name", "")).naturalnocasecmp_to(str(b.get("name", ""))) < 0
	)
	return tools


static func get_configured_folders() -> PackedStringArray:
	if ProjectSettings.has_setting(SETTING_SHELF_FOLDERS):
		var val = ProjectSettings.get_setting(SETTING_SHELF_FOLDERS)
		if val is PackedStringArray and not (val as PackedStringArray).is_empty():
			return val
		if val is Array and not (val as Array).is_empty():
			return PackedStringArray(val)
	return PackedStringArray(DEFAULT_SHELF_FOLDERS)


static func load_manifest(path: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not FileAccess.file_exists(path):
		return out
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	var raw_list: Array = []
	if parsed is Dictionary and parsed.get("tools") is Array:
		raw_list = parsed["tools"]
	elif parsed is Array:
		raw_list = parsed
	for item in raw_list:
		if item is Dictionary:
			out.append(_normalize_entry(item))
	return out


static func save_manifest(path: String, tools: Array[Dictionary]) -> Error:
	var dir_path := path.get_base_dir()
	if not dir_path.is_empty():
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir_path))
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(JSON.stringify({"version": 1, "tools": tools}, "  "))
	f.close()
	return OK


static func infer_category(tool_name: String, hda_path: String) -> String:
	var low := (tool_name + " " + hda_path).to_lower()
	if low.contains("terrain") or low.contains("heightfield") or low.contains("t3d"):
		return "Terrain"
	if low.contains("scatter") or low.contains("biome") or low.contains("grass") or low.contains("tree") or low.contains("rock"):
		return "Environment"
	if low.contains("curve") or low.contains("fence") or low.contains("road") or low.contains("modifier"):
		return "Modifier"
	return "Generator"


static func _scan_dir_recursive(dir_path: String, out: Array[Dictionary], seen: Dictionary, depth: int) -> void:
	if depth > 4:
		return
	var d := DirAccess.open(dir_path)
	if d == null:
		return
	d.list_dir_begin()
	var fname := d.get_next()
	while not fname.is_empty():
		if not fname.begins_with("."):
			var full := dir_path.path_join(fname)
			if d.current_is_dir():
				if _is_expanded_hda_dir(full):
					if not seen.has(full):
						seen[full] = true
						out.append(_build_entry_from_path(full))
				else:
					_scan_dir_recursive(full, out, seen, depth + 1)
			else:
				var ext := fname.get_extension().to_lower()
				if HDA_EXTENSIONS.has(ext) and not seen.has(full):
					seen[full] = true
					out.append(_build_entry_from_path(full))
		fname = d.get_next()
	d.list_dir_end()


static func _is_expanded_hda_dir(dir_path: String) -> bool:
	return FileAccess.file_exists(dir_path.path_join("INDEX__SECTION")) \
		or FileAccess.file_exists(dir_path.path_join("Sections.List"))


static func _build_entry_from_path(hda_path: String) -> Dictionary:
	var stem := hda_path.get_file().get_basename()
	var display_name := stem.replace("_", " ").strip_edges()
	var cat := infer_category(display_name, hda_path)
	var mode := MODE_MODIFIER if cat == "Modifier" else MODE_GENERATOR
	return {
		"name": display_name,
		"category": cat,
		"mode": mode,
		"hda_path": hda_path,
		"asset_name": "",
		"tooltip": "Apply %s (%s)" % [display_name, hda_path],
	}


static func _normalize_entry(raw: Dictionary) -> Dictionary:
	var hda_path := str(raw.get("hda_path", ""))
	var tname := str(raw.get("name", hda_path.get_file().get_basename()))
	var cat := str(raw.get("category", infer_category(tname, hda_path)))
	var mode := str(raw.get("mode", MODE_GENERATOR)).to_lower()
	return {
		"name": tname,
		"category": cat,
		"mode": mode,
		"hda_path": hda_path,
		"asset_name": str(raw.get("asset_name", "")),
		"tooltip": str(raw.get("tooltip", tname)),
	}
