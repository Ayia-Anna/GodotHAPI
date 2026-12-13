@tool
class_name HoudiniGeoSync
extends HoudiniSyncNode3D

## Direct Disk Geometry Synchronizer (P2.10).
##
## Synchronizes a [code].bgeo[/code], [code].bgeo.sc[/code], or [code].geo[/code] file from disk
## into Godot through [HoudiniOutputPipeline], with optional live file-timestamp watching.

## Path to a Houdini geometry file ([code]res://...[/code] or absolute OS path).
@export_file("*.bgeo", "*.bgeo.sc", "*.geo") var geo_file_path: String = "":
	set(value):
		geo_file_path = value
		_last_sync_signature = ""

var _loaded_path: String = ""


func _resolve_os_path() -> String:
	var p := geo_file_path.strip_edges()
	if p.is_empty():
		return ""
	if p.begins_with("res://") or p.begins_with("user://"):
		return ProjectSettings.globalize_path(p)
	return p


func _prepare_sync_node() -> bool:
	var os_path := _resolve_os_path()
	if os_path.is_empty() or not FileAccess.file_exists(os_path):
		HoudiniLog.get_singleton().warning("sync", "HoudiniGeoSync '%s': geometry file not found: %s" % [name, geo_file_path])
		return false

	if _sync_asset.get_id() >= 0 and _loaded_path != os_path:
		await HoudiniNodeUtil.await_task(self, _sync_asset.destroy_node())
		_sync_asset.reset_node_id()

	await HoudiniNodeUtil.await_task(self, _sync_asset.load_geo_file(os_path))
	if _sync_asset.get_id() < 0:
		HoudiniLog.get_singleton().error("sync", "HoudiniGeoSync '%s': failed to load geo file: %s" % [name, os_path])
		return false

	_loaded_path = os_path
	_last_sync_signature = str(FileAccess.get_modified_time(os_path))
	await HoudiniNodeUtil.await_task(self, _sync_asset.cook())
	return true


func _query_live_signature() -> String:
	var os_path := _resolve_os_path()
	if os_path.is_empty() or not FileAccess.file_exists(os_path):
		return ""
	return str(FileAccess.get_modified_time(os_path))


func _exit_tree() -> void:
	var api := HoudiniEngine.get_singleton()
	if api != null and api.is_session_active() and _sync_asset != null and _sync_asset.get_id() >= 0:
		_sync_asset.destroy_node()
		_sync_asset.reset_node_id()
