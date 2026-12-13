@tool
class_name HoudiniSyncNode3D
extends Node3D

## Unified lightweight base class for P2.10 Houdini Sync nodes ([HoudiniNodeSync], [HoudiniGeoSync]).
##
## Mirrors Unity's [code]HEU_BaseSync[/code] design while sharing GodotHAPI's
## [HoudiniOutputPipeline] and stateless [HoudiniBaker] without bloating [HoudiniNode3D].

signal pre_sync
signal synced(success: bool)
signal baked(result: Dictionary)

## Automatically re-sync when the remote Houdini node or disk file changes.
@export var live_sync: bool = false
## Polling interval in seconds when [member live_sync] is enabled.
@export_range(0.1, 10.0, 0.1) var live_sync_interval_sec: float = 0.5
## Preserve unchanged output nodes across syncs via content hashing (#3).
@export var incremental_output_diff: bool = true

@export_group("Baking")
## Destination folder for baked PackedScenes and externalized resources.
@export_dir var bake_folder: String = "res://baked_houdini"
## Whether baking replaces existing outputs or creates uniquely numbered copies.
@export_enum("Replace", "Create New") var bake_replace_mode: int = HoudiniBaker.ReplaceMode.REPLACE

var _sync_asset: HoudiniAssetNode = HoudiniAssetNode.new()
var _is_syncing: bool = false
var _is_polling: bool = false
var _live_poll_accum: float = 0.0
var _last_sync_signature: String = ""


func _process(delta: float) -> void:
	if not live_sync or _is_syncing or _is_polling:
		return
	var api := HoudiniEngine.get_singleton()
	if api == null or not api.is_session_active() or api.is_cooking_paused():
		return
	_live_poll_accum += delta
	if _live_poll_accum < live_sync_interval_sec:
		return
	_live_poll_accum = 0.0
	_poll_live_change()


## Override in subclasses to resolve/load the target Houdini node into [member _sync_asset].
## Return [code]true[/code] if [member _sync_asset] holds a valid Houdini node ID ready for output extraction.
func _prepare_sync_node() -> bool:
	return false


## Override in subclasses to return a change signature (e.g. cook count or file mtime) for Live Sync.
func _query_live_signature() -> String:
	return ""


## Synchronizes geometry/instancers/curves/sockets/data from the bound Houdini source into [code]Outputs/[/code].
func sync_now() -> bool:
	if _is_syncing:
		return false
	var api := HoudiniEngine.get_singleton()
	if api == null or not api.is_session_active():
		HoudiniLog.get_singleton().warning("sync", "Cannot sync '%s': Houdini session is not active." % name)
		synced.emit(false)
		return false

	_is_syncing = true
	pre_sync.emit()

	var ok := false
	if await _prepare_sync_node():
		if not is_inside_tree() or is_queued_for_deletion():
			_is_syncing = false
			return false
		if _sync_asset != null and _sync_asset.get_id() >= 0:
			if not incremental_output_diff:
				var outputs_node := get_node_or_null(HoudiniNodeUtil.OUTPUTS_ROOT_NAME)
				if outputs_node:
					outputs_node.free()
			var summary = await HoudiniNodeUtil.await_task(self, _sync_asset.get_output_summary())
			if not is_inside_tree() or is_queued_for_deletion():
				_is_syncing = false
				return false
			var summary_dict: Dictionary = summary if summary is Dictionary else {}
			var context := HoudiniOutputContext.create(self, _sync_asset, summary_dict)
			await HoudiniOutputPipeline.run(context)
			if not is_inside_tree() or is_queued_for_deletion():
				_is_syncing = false
				return false
			if incremental_output_diff:
				context.prune_untouched()
			ok = true

	_is_syncing = false
	if is_inside_tree() and not is_queued_for_deletion():
		synced.emit(ok)
	return ok


func _poll_live_change() -> void:
	if _is_syncing or _is_polling:
		return
	_is_polling = true
	var sig := await _query_live_signature()
	_is_polling = false
	if not is_inside_tree() or is_queued_for_deletion() or sig.is_empty():
		return
	if _last_sync_signature != sig:
		_last_sync_signature = sig
		await sync_now()


## Returns the underlying [HoudiniAssetNode] handle used for output extraction.
func get_sync_asset_node() -> HoudiniAssetNode:
	return _sync_asset


## Bakes synced [code]Outputs/[/code] to independent scene nodes via [HoudiniBaker].
func bake_to_scene(target_parent: Node = null, remove_source_outputs: bool = false) -> Dictionary:
	var res_dir := bake_folder.path_join(HoudiniBaker._safe_file_stem(name) + "_resources")
	var result := HoudiniBaker.bake_to_scene_nodes(self, target_parent, bake_replace_mode, res_dir, remove_source_outputs)
	if bool(result.get("ok", false)):
		baked.emit(result)
	return result


## Bakes synced [code]Outputs/[/code] into a standalone [PackedScene] ([code].tscn[/code]).
func bake_to_packed_scene(scene_path: String = "", externalize_resources: bool = true) -> Dictionary:
	var target_path := scene_path if not scene_path.is_empty() else bake_folder.path_join(HoudiniBaker._safe_file_stem(name) + ".tscn")
	var result := HoudiniBaker.bake_to_packed_scene(self, target_path, bake_replace_mode, externalize_resources)
	if bool(result.get("ok", false)):
		baked.emit(result)
	return result


## Saves only the cooked [Resource]s (meshes, materials, textures, shapes) to [member bake_folder].
func bake_resources(resource_dir: String = "") -> Dictionary:
	var target_dir := resource_dir if not resource_dir.is_empty() else bake_folder.path_join(HoudiniBaker._safe_file_stem(name) + "_resources")
	var result := HoudiniBaker.bake_resources(self, target_dir, bake_replace_mode)
	if bool(result.get("ok", false)):
		baked.emit(result)
	return result
