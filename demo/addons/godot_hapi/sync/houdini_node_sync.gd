@tool
class_name HoudiniNodeSync
extends HoudiniSyncNode3D

## Direct Houdini Node Synchronizer (P2.10).
##
## Connects directly to ANY node in an active Houdini session (e.g. [code]/obj/geo1/OUT[/code]
## or [code]/obj/geo1[/code]) without wrapping it in an HDA, pulling its geometry through
## [HoudiniOutputPipeline] and optionally pushing Godot scene nodes into a Houdini input slot.

## Absolute Houdini node path to sync from (e.g. [code]/obj/geo1/OUT[/code] or [code]/obj/geo1[/code]).
@export var houdini_node_path: String = "/obj/geo1":
	set(value):
		houdini_node_path = value
		_resolved_node_id = -1
		_last_sync_signature = ""

## When true, cooks the target Houdini node before reading outputs.
@export var cook_before_fetch: bool = true

@export_group("Optional Push Inputs")
## Optional Houdini target SOP path to push Godot [member push_inputs] into before syncing.
@export var push_target_node_path: String = ""
## Target input index on [member push_target_node_path].
@export var push_input_index: int = 0
## Godot scene nodes to upload and connect into [member push_target_node_path].
@export var push_inputs: Array[NodePath] = []

var _vp_sync: HoudiniViewportSync = HoudiniViewportSync.new()
var _resolved_node_id: int = -1
var _push_input_nodes: Array = []


func _prepare_sync_node() -> bool:
	if houdini_node_path.strip_edges().is_empty():
		HoudiniLog.get_singleton().warning("sync", "HoudiniNodeSync '%s' has empty houdini_node_path." % name)
		return false

	# Optional bidirectional push: upload Godot inputs into target Houdini SOP first.
	if not push_target_node_path.strip_edges().is_empty() and not push_inputs.is_empty():
		await _push_godot_inputs()

	var resolved = await HoudiniNodeUtil.await_task(self, _vp_sync.resolve_node_path(houdini_node_path.strip_edges()))
	var nid := int(resolved) if resolved != null else -1
	if nid < 0:
		HoudiniLog.get_singleton().warning("sync", "Could not resolve Houdini node path: %s" % houdini_node_path)
		_resolved_node_id = -1
		_sync_asset.reset_node_id()
		return false

	_resolved_node_id = nid
	_sync_asset.attach_node_id(nid)

	if cook_before_fetch:
		await HoudiniNodeUtil.await_task(self, _sync_asset.cook())

	var count_val = await HoudiniNodeUtil.await_task(self, _vp_sync.get_node_cook_count(nid))
	_last_sync_signature = str(nid) + ":" + str(count_val)
	return true


func _query_live_signature() -> String:
	var nid := _resolved_node_id
	if nid < 0:
		var resolved = await HoudiniNodeUtil.await_task(self, _vp_sync.resolve_node_path(houdini_node_path.strip_edges()))
		nid = int(resolved) if resolved != null else -1
		if nid < 0:
			return ""
		_resolved_node_id = nid
	var count_val = await HoudiniNodeUtil.await_task(self, _vp_sync.get_node_cook_count(nid))
	if count_val == null or int(count_val) < 0:
		return ""
	return str(nid) + ":" + str(count_val)


func _push_godot_inputs() -> void:
	var target_id_var = await HoudiniNodeUtil.await_task(self, _vp_sync.resolve_node_path(push_target_node_path.strip_edges()))
	var target_id := int(target_id_var) if target_id_var != null else -1
	if target_id < 0:
		HoudiniLog.get_singleton().warning("sync", "Push target Houdini node not found: %s" % push_target_node_path)
		return

	var target_handle := HoudiniAssetNode.new()
	target_handle.attach_node_id(target_id)

	var synced_nodes: Array = []
	for i in range(push_inputs.size()):
		var prev = _push_input_nodes[i] if i < _push_input_nodes.size() else null
		var node_handle = await HoudiniInputNodes.sync(self, prev, push_inputs[i], {})
		if node_handle != null and node_handle is HoudiniBaseNode and node_handle.get_id() >= 0:
			synced_nodes.append(node_handle)
	_push_input_nodes = synced_nodes

	if synced_nodes.size() == 1:
		await HoudiniNodeUtil.await_task(self, target_handle.connect_input(synced_nodes[0], push_input_index, 0, true))
	elif synced_nodes.size() > 1:
		var merge := HoudiniMergeNode.new()
		await HoudiniNodeUtil.await_task(self, merge.instantiate())
		await HoudiniNodeUtil.await_task(self, merge.connect_inputs(synced_nodes))
		await HoudiniNodeUtil.await_task(self, target_handle.connect_input(merge, push_input_index, 0, true))


## Returns the currently resolved Houdini node ID, or -1 if unresolved.
func get_resolved_node_id() -> int:
	return _resolved_node_id
