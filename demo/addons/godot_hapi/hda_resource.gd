## An imported Houdini Digital Asset ([code].hda[/code], [code].otl[/code], etc.) resource.
##
## Importing an HDA records its path and loading options so it can be dragged directly onto
## a [HoudiniNode3D] in the Inspector and loaded into the active Houdini Engine session on demand.
@icon("res://addons/godot_hapi/assets/houdini.svg")
@tool
extends Resource
class_name HDAResource

## Project or filesystem path of the HDA/OTL file (or Expanded HDA directory).
@export var source_file: String = ""

## Which sub-asset definition inside the library to instantiate when the library defines more than one.
@export var sub_asset_index: int = 0

## When true, reads the HDA bytes into memory before loading into Houdini Engine so the file
## on disk is not locked on Windows while iterating in Houdini.
@export var load_from_memory: bool = false

## Optional cached list of operator names discovered in this library.
@export var cached_asset_names: PackedStringArray = PackedStringArray()


## Resolves [member source_file] to an absolute OS filesystem path.
func get_resolved_source_path() -> String:
	if source_file.is_empty():
		return ""
	if source_file.begins_with("res://") or source_file.begins_with("user://"):
		return ProjectSettings.globalize_path(source_file)
	return source_file
