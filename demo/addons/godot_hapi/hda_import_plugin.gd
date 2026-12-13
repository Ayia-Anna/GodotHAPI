@tool
extends EditorImportPlugin

enum Presets { DEFAULT }

func _get_importer_name():
	return "godot_hapi.hda"

func _get_visible_name():
	return "Houdini Digital Asset (HDA)"

func _get_recognized_extensions():
	return ["hda", "hdalc", "hdanc", "otl", "otllc", "otlnc"]

func _get_save_extension():
	return "tres"

func _get_resource_type():
	return "HDAResource"

func _get_preset_count():
	return 1

func _get_preset_name(_preset_index):
	return "Default"

func _get_import_options(_path, _preset_index):
	return [
		{
			"name": "sub_asset_index",
			"default_value": 0,
			"property_hint": PROPERTY_HINT_RANGE,
			"hint_string": "0,64,1",
		},
		{
			"name": "load_from_memory",
			"default_value": false,
		},
	]

func _get_priority():
	return 1.0

func _get_import_order():
	return 0

func _get_option_visibility(_path, _option_name, _options):
	return true

func _import(source_file: String, save_path: String, options: Dictionary, _platform_variants: Array, _gen_files: Array) -> int:
	var resource := HDAResource.new()
	resource.source_file = source_file
	resource.sub_asset_index = int(options.get("sub_asset_index", 0))
	resource.load_from_memory = bool(options.get("load_from_memory", false))

	var save_file_path := "%s.%s" % [save_path, _get_save_extension()]
	var err := ResourceSaver.save(resource, save_file_path)
	if err != OK:
		push_error("[GodotHAPI]: Failed to import HDA '%s' (error %d)" % [source_file, err])
		return err

	return OK
