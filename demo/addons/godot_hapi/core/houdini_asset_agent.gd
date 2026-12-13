@tool
class_name HoudiniAssetAgent
extends RefCounted

## Holds the HDAs one Godot node owns, and does the fiddly parts of driving them.
##
## Using one is optional. Every method below is a short sequence of ordinary
## [HoudiniAssetNode] calls that a node can make itself, and the manual form of each is in the
## documentation; the agent exists because a few of those sequences are tedious to repeat
## and two are easy to get silently wrong. What it holds is the point of holding it: the
## assets by label, and the merge and input nodes behind each HDA input, all of which have
## to survive from one cook to the next for the Houdini node ids to stay valid.
##
## [codeblock]
## @tool
## extends MeshInstance3D
##
## var agent := HoudiniAssetAgent.new(self)
## @export var parm_stash: PackedByteArray
## @export var input_stash: Array
##
## func cook() -> void:
##     var fence := agent.asset("Sop/my_fence")
##     if not await agent.instantiate(fence, parm_stash):
##         return
##     await agent.sync_inputs(fence)
##     if await agent.task(fence.cook()) == null:
##         return
##
##     var meshes := await HoudiniMeshOutput.fetch_meshes(await agent.output_context(fence))
##     mesh = meshes.values()[0] if not meshes.is_empty() else null
##     parm_stash = await agent.save_parameters(fence)
## [/codeblock]
##
## Everything the HDA does is still an ordinary call on [HoudiniAssetNode], in the order the
## script writes it. The agent never stands between the two.

## Category this file logs under, shown in the session panel filter.
const LOG_CATEGORY := "cook"

## Operator table assumed when an operator name does not name one.
const DEFAULT_OPERATOR_TABLE := "Sop"

## Node id of an asset that does not exist in Houdini yet.
const UNINSTANTIATED_NODE_ID := -1

## The node these assets belong to.
var owner_node: Node

## Every asset this node has made, keyed by label, in creation order. The bottom panel reads
## this to know what to show and what to call each section.
var assets: Dictionary = {}

## Labels the bottom panel shows, in the order it shows them. Empty means every asset, in
## creation order. Set it with [method show_in_panel].
var panel_labels: Array = []

## Label of the asset the panel opens and scrolls to after a rebuild, or empty for none.
## Set it with [method highlight].
var highlighted_label: String = ""

# Live merge and input nodes per asset, so an input node is reused across cooks rather than
# rebuilt. Keyed by label, then by HDA input index.
var _input_nodes: Dictionary = {}


func _init(p_owner_node: Node) -> void:
	owner_node = p_owner_node


## Waits for [param task] and returns its result, or [code]null[/code] if it failed.
##
## [code]null[/code] is not a general failure signal: a task that legitimately did nothing
## also completes with null, which is what GodotHAPI returns for work it could skip. It does mean
## failure after [code]cook()[/code], which returns 0 when it succeeds and fails its task
## when Houdini rejects it.
func task(task: HoudiniTask) -> Variant:
	return await HoudiniNodeUtil.await_task(owner_node, task)


## The asset node for [param operator_name], created on first use and reused afterwards.
##
## Reusing it is what keeps the Houdini node id valid between cooks. [param label] names it
## for the bottom panel and defaults to the operator without its table.
func asset(operator_name: String, label := "") -> HoudiniAssetNode:
	var key := label if not label.is_empty() else _default_label(operator_name)
	var full_name := operator_name if operator_name.contains("/") \
		else DEFAULT_OPERATOR_TABLE + "/" + operator_name

	if assets.has(key):
		var existing: HoudiniAssetNode = assets[key]
		if existing.op_name != full_name:
			# The label now names a different HDA, so the Houdini node it holds is not the
			# one wanted. Forgetting the id makes the next instantiate create the right one.
			existing.reset_node_id()
			existing.op_name = full_name
		return existing

	var created := HoudiniAssetNode.new()
	created.op_name = full_name
	assets[key] = created
	return created


## The asset node backed by an HDA/OTL file (or Expanded HDA directory) on disk.
##
## Reused across cooks by label just like [method asset]. Changing the file path or
## sub-asset index resets the underlying Houdini node id so the next cook loads the new one.
func asset_from_file(file_path: String, sub_asset_index := 0, load_from_memory := false, label := "") -> HoudiniAssetNode:
	var key := label if not label.is_empty() else _default_file_label(file_path)

	if assets.has(key):
		var existing: HoudiniAssetNode = assets[key]
		if existing.hda_file_path != file_path or existing.sub_asset_index != sub_asset_index \
				or not existing.geo_file_path.is_empty():
			existing.reset_node_id()
			existing.op_name = ""
			existing.geo_file_path = ""
			existing.hda_file_path = file_path
			existing.sub_asset_index = sub_asset_index
		existing.load_from_memory = load_from_memory
		return existing

	var created := HoudiniAssetNode.new()
	created.hda_file_path = file_path
	created.sub_asset_index = sub_asset_index
	created.load_from_memory = load_from_memory
	assets[key] = created
	return created


## The asset node backed by a geometry file ([code].bgeo[/code], [code].bgeo.sc[/code],
## [code].geo[/code]). Uses Houdini's [code]Sop/file[/code] operator under the hood so all
## regular output handlers (meshes, points, curves, heightfields) work identically.
func asset_from_geo_file(geo_file_path: String, label := "") -> HoudiniAssetNode:
	var key := label if not label.is_empty() else _default_file_label(geo_file_path)

	if assets.has(key):
		var existing: HoudiniAssetNode = assets[key]
		if existing.geo_file_path != geo_file_path or not existing.hda_file_path.is_empty():
			existing.reset_node_id()
			existing.hda_file_path = ""
			existing.geo_file_path = geo_file_path
			existing.op_name = "Sop/file"
		return existing

	var created := HoudiniAssetNode.new()
	created.geo_file_path = geo_file_path
	created.op_name = "Sop/file"
	assets[key] = created
	return created


## Reloads [param asset]'s HDA definition (or geometry file) from disk, replacing its Houdini
## node and optionally restoring its parameter preset. Returns true when re-instantiation succeeded.
func reload_asset(asset: HoudiniAssetNode, preserve_preset := true) -> bool:
	if asset == null:
		return false
	var result = await task(asset.reload_hda(preserve_preset))
	if result == null or asset.get_id() == UNINSTANTIATED_NODE_ID:
		HoudiniLog.get_singleton().error(LOG_CATEGORY, "Could not reload asset " + asset.op_name)
		return false
	if owner_node is Node3D:
		await task(asset.set_transform(owner_node.global_transform, true))
	return true


## Destroys every tracked Houdini node in the active session and clears local references.
func destroy_all() -> void:
	var api := HoudiniEngine.get_singleton()
	var active := api != null and api.is_session_active()
	for existing in assets.values():
		if existing is HoudiniAssetNode:
			if active and existing.get_id() >= 0:
				await task(existing.destroy_node())
			else:
				existing.reset_node_id()
	for chains_dict in _input_nodes.values():
		if chains_dict is Dictionary:
			for chain in chains_dict.values():
				if chain is Dictionary and chain.has("inputs") and chain["inputs"] is Array:
					for inp in chain["inputs"]:
						if inp is Object:
							HoudiniInputNodes.invalidate_input_hash(inp)
	assets.clear()
	_input_nodes.clear()


## Makes [param asset] exist in Houdini. False when it could not be created.
##
## Pushes the owner's transform when it is spatial, and restores
## [param stashed_parameters] only when this call is what created the Houdini node. That
## condition is the subtle part: restoring on every cook would undo whatever the user has
## since changed in the panel.
##
## Returns false on a license failure, which Houdini reports by completing successfully with
## an id of -1 rather than by failing. An unknown operator name is not caught here, because
## Houdini hands back a valid id for one; the cook is what rejects it.
func instantiate(asset: HoudiniAssetNode, stashed_parameters := PackedByteArray()) -> bool:
	var existed := asset.get_id() != UNINSTANTIATED_NODE_ID

	await task(asset.instantiate())
	if owner_node is Node3D:
		await task(asset.set_transform(owner_node.global_transform))

	if asset.get_id() == UNINSTANTIATED_NODE_ID:
		HoudiniLog.get_singleton().error(LOG_CATEGORY, "Could not instantiate " + asset.op_name)
		return false

	if not existed and stashed_parameters.size() > 0:
		await task(asset.set_preset(stashed_parameters))
	return true


## The asset's current parameters, as a blob to store on the node so they survive a session
## restart and a scene reload. Empty when they could not be read.
func save_parameters(asset: HoudiniAssetNode) -> PackedByteArray:
	var preset = await task(asset.get_preset())
	return preset if preset is PackedByteArray else PackedByteArray()


## Feeds [param asset] the Godot nodes stored in the owner's input stash.
##
## Every HDA input goes through a merge node, because one Houdini input can combine several
## Godot nodes, and the input nodes are kept between cooks so unchanged geometry is not
## re-sent. [param skip_indices] leaves inputs alone that something else fills, which is how
## an input fed by another HDA survives.
func sync_inputs(asset: HoudiniAssetNode, skip_indices := []) -> void:
	var names = await task(asset.get_input_names())
	if not names is PackedStringArray:
		return

	var rows := _input_rows()
	var label := _label_of(asset)
	if not _input_nodes.has(label):
		_input_nodes[label] = {}
	var chains: Dictionary = _input_nodes[label]

	for index in range(names.size()):
		if skip_indices.has(index):
			continue

		var paths := []
		var settings := {}
		if index < rows.size() and rows[index] is Dictionary:
			paths = rows[index].get("inputs", [])
			settings = rows[index].get("settings", {})

		if chains.has(index):
			await _update_chain(asset, chains, index, paths, settings)
		elif not paths.is_empty():
			await _create_chain(asset, chains, index, paths, settings)


## Points HDA input [param index] at [param sources], which may be a [Node], a [NodePath], a
## path string, or an array of any of those.
##
## Writes to the same stash the panel's Inputs pane writes to, so an exported property and
## the panel agree rather than fighting.
func set_input(index: int, sources: Variant) -> void:
	var list: Array = sources if sources is Array else [sources]
	var paths := []
	for source in list:
		if source == null:
			continue
		paths.append(str(_scene_relative_path(source)) if source is Node else str(source))

	var rows := _input_rows()
	while rows.size() <= index:
		rows.append({"inputs": [], "settings": {}})
	rows[index] = {"inputs": paths, "settings": rows[index].get("settings", {})}

	if owner_node.has_method("houdini_set_input_stash"):
		owner_node.houdini_set_input_stash(rows)


## Shows only [param labels] in the bottom panel, in that order.
##
## The default is every asset this node has made, in creation order. A tool with several
## stages usually wants to say which of them a user should see, and put the one they are
## working on first. Pass an empty array to go back to showing all of them.
func show_in_panel(labels: Array) -> void:
	panel_labels = labels.duplicate()


## Makes the panel open [param label]'s section and scroll to it on the next rebuild.
##
## A recook rebuilds the panel, so a tool that moves the user on to its next stage can point
## them at it rather than leaving them to find it. Pass an empty string to highlight nothing.
func highlight(label: String) -> void:
	highlighted_label = label


## The assets the bottom panel should show, in order, as the panel wants them.
##
## Return this straight from a node's [code]houdini_get_panel_assets()[/code]. Entries are
## [code]{ "label", "asset", "highlight" }[/code]; a label in [member panel_labels] that names
## no asset is skipped.
func panel_assets() -> Array:
	var labels := panel_labels if not panel_labels.is_empty() else assets.keys()
	var entries := []
	for label in labels:
		if not assets.has(label):
			continue
		entries.append({
			"label": label,
			"asset": assets[label],
			"highlight": label == highlighted_label,
		})
	return entries


## Fetches what [param asset]'s cook produced and wraps it for the output handlers.
##
## Needed by anything in the output library: [method HoudiniMeshOutput.fetch_meshes],
## [method HoudiniMultiMeshOutput.setup_multimesh], and a handler's own
## [code]handle(context)[/code].
func output_context(asset: HoudiniAssetNode) -> HoudiniOutputContext:
	var summary = await task(asset.get_output_summary())
	return HoudiniOutputContext.create(owner_node, asset, summary if summary is Dictionary else {})


# ─────────────────────────────────────────────
# Internals
# ─────────────────────────────────────────────

func _default_label(operator_name: String) -> String:
	var parts := operator_name.split("/", false)
	return parts[parts.size() - 1] if not parts.is_empty() else "asset"


func _default_file_label(file_path: String) -> String:
	var clean := file_path.trim_suffix("/").trim_suffix("\\")
	var base := clean.get_file()
	if base.ends_with(".bgeo.sc"):
		base = base.substr(0, base.length() - 8)
	else:
		base = base.get_basename()
	return base if not base.is_empty() else "asset"


func _label_of(asset: HoudiniAssetNode) -> String:
	for label in assets:
		if assets[label] == asset:
			return label
	return ""


## The owner's input rows, through the same methods the bottom panel uses.
func _input_rows() -> Array:
	if owner_node.has_method("houdini_get_input_stash"):
		var rows = owner_node.houdini_get_input_stash()
		if rows is Array:
			return rows
	return []


## A path relative to the edited scene, matching what the panel's input rows store. Using
## get_path_to() instead would give a path that resolves in the editor and not at runtime.
func _scene_relative_path(node: Node) -> NodePath:
	var tree := owner_node.get_tree()
	if tree != null and tree.edited_scene_root != null:
		return tree.edited_scene_root.get_path_to(node)
	return owner_node.get_path_to(node)


func _create_chain(asset: HoudiniAssetNode, chains: Dictionary, index: int, paths: Array, settings: Dictionary) -> void:
	var merge_node := HoudiniMergeNode.new()
	await task(merge_node.instantiate())

	var input_array := []
	for path in paths:
		input_array.append(await HoudiniInputNodes.sync(owner_node, null, path, settings))

	await task(merge_node.connect_inputs(input_array))
	await task(asset.connect_input(merge_node, index))
	chains[index] = {"merge": merge_node, "inputs": input_array}


func _update_chain(asset: HoudiniAssetNode, chains: Dictionary, index: int, paths: Array, settings: Dictionary) -> void:
	var chain: Dictionary = chains[index]
	var merge_node: HoudiniMergeNode = chain["merge"]
	await task(merge_node.instantiate())

	# Resizing first drops the input nodes whose source is gone and pads with nulls, and
	# sync() creates a node wherever it finds one.
	var input_array: Array = chain["inputs"]
	input_array.resize(paths.size())
	for i in range(paths.size()):
		input_array[i] = await HoudiniInputNodes.sync(owner_node, input_array[i], paths[i], settings)

	await task(merge_node.connect_inputs(input_array))
	await task(asset.connect_input(merge_node, index))
