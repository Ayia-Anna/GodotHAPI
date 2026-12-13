@icon('res://addons/godot_hapi/assets/houdini.svg')
@tool
extends Node3D
class_name HoudiniNode3D

## Brings a Houdini Digital Asset (HDA) or Houdini geometry file ([code].bgeo[/code] /
## [code].bgeo.sc[/code]) into a Godot scene.
##
## Pick an HDA with [b]Select HDA[/b], drop an imported [HDAResource], or point directly
## at an HDA file, Expanded HDA folder, or [code].bgeo.sc[/code] file. Cooking instantiates
## the node in the running Houdini session, feeds it the nodes wired up as inputs, cooks it,
## and turns the result into Godot nodes under a child called [code]Outputs[/code].
##
## This node handles the great majority of cases. When you want one that does something it
## does not - its own attributes, its own output nodes, several HDAs chained together -
## write your own and use [HoudiniAssetAgent], which is what this node uses.

## Emitted just before a cook begins (not emitted when cooking is paused or re-entrant).
signal pre_cook
## Emitted when a cook finishes, with [code]true[/code] on success and [code]false[/code] on failure.
signal cooked(success: bool)
## Emitted after [method reload_asset] reloads the HDA definition or geometry file from disk.
signal reloaded
## Emitted after [HoudiniBaker] bakes this node's outputs (Scene Nodes, PackedScene, or Resources).
signal baked(result: Dictionary)

## Opens the HDA picker. The chosen operator is written to [member asset_name].
@export_tool_button('Select HDA', "FileDialog") var select_hda_btn = _show_select_hda_dialog
## The asset definition name in Houdini, e.g. Sop/my_tool
@export var asset_name: String = ""
## Optional imported HDA resource dragged from the FileSystem dock.
@export var hda_resource: HDAResource:
	set(value):
		hda_resource = value
		if value != null and not value.source_file.is_empty():
			hda_file_path = value.source_file
			sub_asset_index = value.sub_asset_index
			load_from_memory = value.load_from_memory
			geo_file_path = ""
## Optional path to a [code].hda[/code]/[code].otl[/code] file or Expanded HDA directory.
@export_file("*.hda", "*.hdalc", "*.hdanc", "*.otl", "*.otllc", "*.otlnc") var hda_file_path: String = ""
## Which sub-asset inside a multi-asset HDA library to instantiate.
@export var sub_asset_index: int = 0
## When true, loads HDA bytes via memory so Windows does not lock the file on disk.
@export var load_from_memory: bool = false
## Optional path to a [code].bgeo[/code], [code].bgeo.sc[/code], or [code].geo[/code] file.
## When set, this node loads the geometry file directly through [code]Sop/file[/code].
@export_file("*.bgeo", "*.bgeo.sc", "*.geo") var geo_file_path: String = ""
## The HDA's parameters as a blob, so they survive a session restart and a scene reload.
@export var parm_stash: PackedByteArray
## References to the Godot nodes wired into the HDA's inputs, one entry per input.
@export var input_stash: Array

@export_group("Cook Lifecycle")
## Automatically recook when this node's transform changes in the scene.
@export var cook_on_transform_change: bool = false:
	set(value):
		cook_on_transform_change = value
		set_notify_transform(value)
		if value and is_inside_tree():
			_last_cooked_transform = global_transform
## Delay before triggering an automatic transform-change cook, preventing cook spam while dragging.
@export_range(0.0, 2.0, 0.05) var transform_cook_debounce_sec: float = 0.15
## Allow an upstream [HoudiniNode3D] listed via [member downstream_nodes] to trigger a recook here.
@export var cook_on_upstream_cook: bool = true
## Downstream [HoudiniNode3D] nodes to recook automatically after this node finishes a successful cook.
@export var downstream_nodes: Array[NodePath] = []
## Preserve unchanged output nodes (MeshInstance3Ds) across recooks via surface content hashing (#3).
@export var incremental_output_diff: bool = true

@export_group("Baking")
## Destination folder for baked PackedScenes and externalized resources.
@export_dir var bake_folder: String = "res://baked_houdini"
## Whether baking replaces existing baked outputs in place or creates uniquely numbered copies.
@export_enum("Replace", "Create New") var bake_replace_mode: int = HoudiniBaker.ReplaceMode.REPLACE
## Optional automatic bake trigger executed after a successful cook.
@export_enum("Disabled", "Once After Next Cook", "Always After Cook") var auto_bake_mode: int = HoudiniBaker.AutoBakeMode.DISABLED
## Target used when [member auto_bake_mode] triggers automatically.
@export_enum("Scene Nodes", "PackedScene", "Resources Only") var auto_bake_target: int = HoudiniBaker.BakeTarget.SCENE_NODES

## Category this file logs under, shown in the session panel filter.
const LOG_CATEGORY := "cook"

## The tedious parts of driving an HDA. Everything it does is an ordinary call on
## [HoudiniAssetNode]; see [HoudiniAssetAgent].
var agent := HoudiniAssetAgent.new(self)

var _is_cooking: bool = false
var _last_cooked_transform: Transform3D = Transform3D.IDENTITY
var _transform_debounce_gen: int = 0

# Tracks active downstream propagation chain across nodes to break cyclic graphs (A -> B -> A).
static var _downstream_chain_visited: Dictionary = {}


func _is_host_alive() -> bool:
	return is_inside_tree() and not is_queued_for_deletion()


func _ready() -> void:
	if cook_on_transform_change:
		set_notify_transform(true)
		_last_cooked_transform = global_transform


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSFORM_CHANGED:
		_on_transform_changed()


func _on_transform_changed() -> void:
	if not cook_on_transform_change or _is_cooking or not is_inside_tree():
		return
	var api := HoudiniEngine.get_singleton()
	if api == null or not api.is_session_active() or api.is_cooking_paused():
		return
	if global_transform == _last_cooked_transform:
		return

	_transform_debounce_gen += 1
	var gen := _transform_debounce_gen
	if transform_cook_debounce_sec <= 0.0:
		call_deferred("cook")
		return
	var tree := get_tree()
	if tree == null:
		return
	await tree.create_timer(transform_cook_debounce_sec).timeout
	if gen != _transform_debounce_gen or not is_inside_tree() or _is_cooking:
		return
	if global_transform != _last_cooked_transform:
		await cook()


## Resolves the active [HoudiniAssetNode] from [member geo_file_path], [member hda_resource],
## [member hda_file_path], or [member asset_name]. Returns null if none is configured.
func _resolve_active_asset() -> HoudiniAssetNode:
	if not geo_file_path.is_empty():
		return agent.asset_from_geo_file(geo_file_path)
	if hda_resource != null and not hda_resource.source_file.is_empty():
		return agent.asset_from_file(hda_resource.source_file, hda_resource.sub_asset_index, hda_resource.load_from_memory)
	if not hda_file_path.is_empty():
		return agent.asset_from_file(hda_file_path, sub_asset_index, load_from_memory)
	if not asset_name.is_empty():
		return agent.asset(asset_name)
	return null


# ─────────────────────────────────────────────
# Cooking & Lifecycle
# ─────────────────────────────────────────────

## Instantiates the HDA (or geometry file) if needed, pushes inputs and parameters, cooks it
## and rebuilds the [code]Outputs[/code] subtree from the result.
func cook() -> void:
	if _is_cooking:
		return

	var api := HoudiniEngine.get_singleton()
	if api != null and api.is_cooking_paused():
		HoudiniLog.get_singleton().info(LOG_CATEGORY, "Cooking is paused; skipping cook for " + name)
		return

	var asset := _resolve_active_asset()
	if asset == null:
		return

	_is_cooking = true
	pre_cook.emit()

	var timings := HoudiniCookTimings.new()
	var is_geo_file := not asset.geo_file_path.is_empty()

	timings.begin_phase()
	if not await agent.instantiate(asset, PackedByteArray() if is_geo_file else parm_stash):
		HoudiniLog.get_singleton().info(LOG_CATEGORY, timings.format_summary())
		_is_cooking = false
		if _is_host_alive():
			cooked.emit(false)
		return
	if not _is_host_alive():
		_is_cooking = false
		return
	timings.end_phase("instantiation")

	# Sync resolved operator name back from file-based HDAs so presets and inspector stay accurate.
	if not is_geo_file and not asset.op_name.is_empty() and asset_name != asset.op_name:
		asset_name = asset.op_name
		if hda_resource != null:
			hda_resource.cached_asset_names = asset.get_available_asset_names()

	if not is_geo_file:
		timings.begin_phase()
		await agent.sync_inputs(asset)
		if not _is_host_alive():
			_is_cooking = false
			return
		timings.end_phase("input_setup")

		timings.begin_phase()
		parm_stash = await agent.save_parameters(asset)
		if not _is_host_alive():
			_is_cooking = false
			return
		timings.end_phase("parm_stash")

	timings.begin_phase()
	var cook_result = await agent.task(asset.cook())
	timings.end_phase("cook")
	if not _is_host_alive():
		_is_cooking = false
		return
	# A cook Houdini rejects fails its task, so null covers both a cook that could not run
	# and one that ran and came back with fatal errors.
	if cook_result == null:
		HoudiniLog.get_singleton().error(LOG_CATEGORY, "Cook failed, leaving the previous output in place")
		HoudiniLog.get_singleton().info(LOG_CATEGORY, timings.format_summary())
		_is_cooking = false
		cooked.emit(false)
		return

	# When incremental_output_diff is disabled, clear Outputs/ up front; otherwise
	# unchanged MeshInstance3Ds are preserved in place and only stale nodes are pruned after the run.
	if not incremental_output_diff:
		var outputs_node := get_node_or_null(HoudiniNodeUtil.OUTPUTS_ROOT_NAME)
		if outputs_node:
			outputs_node.free()

	# One look at what the cook produced, so a handler with nothing to do is skipped rather
	# than asking Houdini for attributes that are not there. An unreadable summary means they
	# all run, which costs time rather than output.
	timings.begin_phase()
	var context := await agent.output_context(asset)
	if not _is_host_alive():
		_is_cooking = false
		return
	timings.end_phase("output_summary")

	var skipped := await HoudiniOutputPipeline.run(context, output_handlers(), timings)
	if not _is_host_alive():
		_is_cooking = false
		return
	if incremental_output_diff:
		context.prune_untouched()

	if not skipped.is_empty():
		HoudiniLog.get_singleton().debug(LOG_CATEGORY, "Nothing to do for: " + ", ".join(skipped))
	HoudiniLog.get_singleton().info(LOG_CATEGORY, timings.format_summary())

	_last_cooked_transform = global_transform

	_is_cooking = false
	cooked.emit(true)
	if auto_bake_mode != HoudiniBaker.AutoBakeMode.DISABLED:
		HoudiniBaker.run_auto_bake(self)
	await _cook_downstream_nodes()


## Reloads the HDA definition (or [code].bgeo[/code] file) from disk, preserving parameter
## values where possible, then recooks.
func reload_asset(preserve_preset := true) -> void:
	if _is_cooking:
		return

	var api := HoudiniEngine.get_singleton()
	if api != null and api.is_cooking_paused():
		HoudiniLog.get_singleton().info(LOG_CATEGORY, "Cooking is paused; skipping reload for " + name)
		return

	var asset := _resolve_active_asset()
	if asset == null:
		return

	var ok := await agent.reload_asset(asset, preserve_preset)
	if not ok:
		return

	if asset.geo_file_path.is_empty():
		if not asset.op_name.is_empty():
			asset_name = asset.op_name
		parm_stash = await agent.save_parameters(asset)

	reloaded.emit()
	await cook()


func _cook_downstream_nodes() -> void:
	if downstream_nodes.is_empty() or not _is_host_alive():
		return
	var self_id := get_instance_id()
	var owns_root := _downstream_chain_visited.is_empty()
	_downstream_chain_visited[self_id] = true
	for path in downstream_nodes:
		if not _is_host_alive():
			break
		if path.is_empty():
			continue
		var target := get_node_or_null(path)
		if target == null or target == self:
			continue
		var target_id := target.get_instance_id()
		if _downstream_chain_visited.has(target_id):
			HoudiniLog.get_singleton().warning(LOG_CATEGORY, "Cyclic downstream dependency detected (%s -> %s); skipping to break loop." % [name, target.name])
			continue
		if target.has_method("cook"):
			if "cook_on_upstream_cook" in target and not target.cook_on_upstream_cook:
				continue
			if "_is_cooking" in target and target._is_cooking:
				continue
			await target.cook()
	if owns_root:
		_downstream_chain_visited.clear()
	else:
		_downstream_chain_visited.erase(self_id)


## The output handlers a cook runs, in the order it runs them.
##
## Defaults to the globally registered [HoudiniOutputPipeline] handlers. Override this in a
## subclass to customize, reorder, or restrict which outputs a specific node builds.
func output_handlers() -> Array:
	return HoudiniOutputPipeline.get_handlers()


# ─────────────────────────────────────────────
# Bottom panel interface
#
# The GodotHAPI bottom panel talks to whatever node is selected through these methods, so any
# script implementing them can be driven by it.
# ─────────────────────────────────────────────

## Tells the plugin this node can be edited from the GodotHAPI bottom panel.
func houdini_use_bottom_panel() -> bool:
	return true


## The asset node the bottom panel reads parameters from, or null before the first cook.
func houdini_get_asset_node() -> HoudiniAssetNode:
	var existing: Array = agent.assets.values()
	return existing[0] if not existing.is_empty() else null


## The HDA this node cooks.
func houdini_get_asset_name() -> String:
	return asset_name


## Stores a parameter preset so it survives session restarts and scene reloads.
func houdini_set_parm_stash(preset: PackedByteArray) -> void:
	parm_stash = preset


## The stored input references.
func houdini_get_input_stash() -> Array:
	return input_stash


## Stores the input references the bottom panel collected.
##
## Each HDA input can combine several Godot nodes, so [param input_array] holds one entry per
## HDA input, each with its own list of node paths and its settings.
func houdini_set_input_stash(input_array: Array) -> void:
	var result := []
	for input in input_array:
		var ref_array := []
		for ref in input["inputs"]:
			if ref != "":
				ref_array.append(ref)
		result.append({
			"inputs": ref_array,
			"settings": input["settings"],
		})
	input_stash = result


## Lets the panel's asset picker change which HDA this node cooks.
##
## Implementing this is what tells the panel the picker applies at all; a node with an HDA
## written into its script leaves it out and gets no picker button.
func houdini_set_asset_name(new_asset_name: String) -> void:
	_on_asset_selected(new_asset_name)


## Lets the panel load an HDA/OTL file or Expanded HDA directory directly onto this node.
func houdini_set_hda_file(path: String, p_load_from_memory := false) -> void:
	_clear_hda_data()
	hda_resource = null
	hda_file_path = path
	geo_file_path = ""
	asset_name = ""
	sub_asset_index = 0
	load_from_memory = p_load_from_memory
	notify_property_list_changed()
	HoudiniLog.get_singleton().info(LOG_CATEGORY, "Selected HDA file: " + path)


## Lets the panel load a [code].bgeo[/code] / [code].bgeo.sc[/code] file directly onto this node.
func houdini_set_geo_file(path: String) -> void:
	_clear_hda_data()
	hda_resource = null
	hda_file_path = ""
	geo_file_path = path
	asset_name = ""
	notify_property_list_changed()
	HoudiniLog.get_singleton().info(LOG_CATEGORY, "Selected geometry file: " + path)


## Lets the panel trigger a hot-reload of the HDA definition or geometry file from disk.
func houdini_reload_asset() -> void:
	await reload_asset(true)


# ─────────────────────────────────────────────
# HDA selection
# ─────────────────────────────────────────────

func _show_select_hda_dialog() -> void:
	if not Engine.is_editor_hint():
		return

	# Looked up by name rather than referenced directly. EditorInterface exists only in an
	# editor build, so naming it here would fail this script's parse in an exported game and
	# take every method above down with it, leaving cooked scenes with a node that has lost
	# its script. The Terrain3D paths go through Object.call() for the same reason.
	var editor_interface := Engine.get_singleton("EditorInterface")
	if editor_interface == null:
		return

	var viewport := editor_interface.call("get_editor_viewport_3d") as Node
	if viewport == null:
		HoudiniLog.get_singleton().error(LOG_CATEGORY, "No 3D editor viewport to show the HDA picker in")
		return

	var picker_scene := preload("res://addons/godot_hapi/ui/asset_picker_dialog.tscn")
	var picker := picker_scene.instantiate()

	# Parented to the viewport so the dialog lives as long as it is open.
	viewport.add_child(picker)
	picker.asset_selected.connect(_on_asset_selected)
	picker._populate_tree()
	picker.popup_centered()


func _on_asset_selected(selected_asset: String) -> void:
	_clear_hda_data()
	hda_resource = null
	hda_file_path = ""
	geo_file_path = ""
	asset_name = selected_asset
	notify_property_list_changed()
	HoudiniLog.get_singleton().info(LOG_CATEGORY, "Selected asset: " + selected_asset)


## Forgets everything tied to the previous HDA: the Houdini node, its parameters, its inputs
## and its output nodes.
func _clear_hda_data() -> void:
	var api := HoudiniEngine.get_singleton()
	var active := api != null and api.is_session_active()
	for existing in agent.assets.values():
		if existing is HoudiniAssetNode:
			if active and existing.get_id() >= 0:
				# Fire-and-forget cleanup on the scheduler; the node id is reset immediately.
				existing.destroy_node()
			existing.reset_node_id()
	agent.assets.clear()

	parm_stash = PackedByteArray()
	input_stash.clear()

	var outputs_node := get_node_or_null(HoudiniNodeUtil.OUTPUTS_ROOT_NAME)
	if outputs_node:
		outputs_node.queue_free()

	HoudiniLog.get_singleton().debug(LOG_CATEGORY, "Cleared old HDA data and reset node ID")
