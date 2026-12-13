@tool
class_name HoudiniOutputContext
extends RefCounted

## Everything one output handler is given to work with.
##
## A handler needs three things from the cook - the node the output belongs under, the HDA
## that produced it, and what that cook produced - and the scene plumbing every one of them
## would otherwise repeat. This carries all of it, so a handler's only argument names
## exactly what it may use, and any node can call one by building a context for it.

## The node this cook belongs to.
##
## Output normally goes under [method outputs_root] rather than directly here. A handler
## that must parent somewhere else needs the host itself, which is why it is exposed:
## [HoudiniTerrain3DOutput] deliberately builds outside the subtree a cook rebuilds, so the
## terrain it spawns survives recooking.
var host: Node

## The Houdini node whose cook this is.
var asset: HoudiniAssetNode

## What the cook produced, as [method HoudiniAssetNode.get_output_summary] reported it.
##
## This is the same dictionary the handler's [code]should_handle()[/code] was asked about,
## so [method handle] can read what it was selected for rather than working it out again.
var summary: Dictionary

## Per-cook material resolver shared across all output handlers (cached per cook).
var materials: HoudiniMaterialResolver = HoudiniMaterialResolver.new()

## Every Godot node placed or reused during this cook, in creation order.
## Used by post-processors and by the Baking system (P0.4).
var created_nodes: Array[Node] = []


## Builds a context for [param host_node]'s cook of [param asset_node].
static func create(host_node: Node, asset_node: HoudiniAssetNode, cook_summary: Dictionary) -> HoudiniOutputContext:
	var context := HoudiniOutputContext.new()
	context.host = host_node
	context.asset = asset_node
	context.summary = cook_summary
	context.materials = HoudiniMaterialResolver.new()
	context.created_nodes = []
	return context


## Applies all registered [HoudiniOutputPostProcessor] hooks to [param node].
func post_process(node: Node, metadata: Dictionary = {}) -> void:
	HoudiniOutputPostProcessor.apply(node, metadata, self)


## Waits for [param task] and returns its result, or [code]null[/code] if it failed.
func await_task(task: HoudiniTask) -> Variant:
	return await HoudiniNodeUtil.await_task(host, task)


## The node this cook's output is built under, created if it does not exist yet.
func outputs_root() -> Node3D:
	return HoudiniNodeUtil.ensure_outputs_root(host)


## Creates the intermediate nodes of [param path_parts] under [param root] and returns the
## node the leaf should be added to. The leaf itself is left to the caller.
func ensure_parent(root: Node, path_parts: PackedStringArray) -> Node:
	return HoudiniNodeUtil.ensure_parent_path(host, root, path_parts)


## Makes [param node] part of the saved scene while running in the editor. A spawned node
## whose owner is left unset silently disappears when the scene is saved, so every node a
## cook creates goes through here.
func own(node: Node) -> void:
	HoudiniNodeUtil.set_editor_owner(host, node)


## Creates the node that [param node_path] names under this cook's output root, and returns
## it ready to use, named, parented and owned.
##
## [param node_path] may contain slashes; everything before the last part becomes plain
## [Node3D]s. [param default_name] is used when the path names nothing. [param factory] is
## only called when a node actually has to be created.
##
## An existing node at that location is reused when it is already the right class and
## replaced when it is not, so a handler that runs twice does not orphan what it built the
## first time. Pass [param unique] to suffix the name instead of reusing, which is what
## spawning one node per point needs.
##
## [param configure] runs on a newly created node after it is named and before it enters
## the tree. Anything that has to be set before the node's [code]_ready()[/code] sees it
## belongs there rather than on the returned node: a spawned scene reading a property the
## HDA meant to override would otherwise read the default.
func place(node_path: String, default_name: String, factory: Callable, unique := false, configure := Callable()) -> Node:
	var path_parts := node_path.split("/", false)
	var parent := ensure_parent(outputs_root(), path_parts)
	var base_name := path_parts[path_parts.size() - 1] if path_parts.size() > 0 else default_name

	if unique:
		var spawned: Node = factory.call()
		spawned.name = HoudiniNodeUtil.unique_child_name(parent, base_name)
		if configure.is_valid():
			configure.call(spawned)
		parent.add_child(spawned)
		own(spawned)
		created_nodes.append(spawned)
		return spawned

	var created: Node = factory.call()
	var existing := parent.get_node_or_null(base_name)
	if existing != null:
		if existing.get_class() == created.get_class():
			created.free()
			created_nodes.append(existing)
			return existing
		# Detached before being freed, so the name is free again this frame. queue_free()
		# alone defers the removal and Godot would rename the replacement to avoid a clash.
		parent.remove_child(existing)
		existing.queue_free()

	created.name = base_name
	if configure.is_valid():
		configure.call(created)
	parent.add_child(created)
	own(created)
	created_nodes.append(created)
	return created


## Prunes any stale nodes under [code]Outputs/[/code] that were NOT touched during this cook,
## preserving unchanged nodes in place for incremental output diffing (#3).
func prune_untouched() -> int:
	var root_out := host.get_node_or_null(HoudiniNodeUtil.OUTPUTS_ROOT_NAME)
	if root_out == null:
		return 0
	var keep: Dictionary = {root_out: true}
	for n in created_nodes:
		var cur: Node = n
		while cur != null and cur != host:
			keep[cur] = true
			cur = cur.get_parent()
	return _prune_recursive(root_out, keep)


func _prune_recursive(node: Node, keep: Dictionary) -> int:
	var removed := 0
	var children := node.get_children()
	for child in children:
		if not keep.has(child):
			node.remove_child(child)
			child.free()
			removed += 1
		else:
			# Preserve children owned by kept leaf outputs (e.g. CollisionBody3D, Occluder3D).
			if not created_nodes.has(child):
				removed += _prune_recursive(child, keep)
	return removed


## Fetches this cook's points, loads [param attribs], and returns the ones whose
## [param filter_attrib] is 1.
##
## Returns [code]null[/code] when the fetch failed, the output is unusable, or nothing
## matched, so a handler can bail on one check rather than the four this replaces.
## [param filter_attrib] is loaded whether or not [param attribs] names it.
func select_points(filter_attrib: String, attribs: PackedStringArray) -> HoudiniPointSelection:
	var output: HoudiniPointOutput = await await_task(asset.get_point_output())
	if output == null or not output.is_valid():
		return null

	var wanted := attribs.duplicate()
	if not wanted.has(filter_attrib):
		wanted.append(filter_attrib)
	await await_task(output.load_attributes(wanted))

	var selection := output.filter_by(filter_attrib, 1)
	if selection == null or selection.size() == 0:
		return null
	return selection
