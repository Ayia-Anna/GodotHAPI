@tool
class_name HEGoOutputPostProcessor
extends RefCounted

## Uniform post-processing pipeline applied to generated Godot output nodes.
##
## Gives every output handler (Mesh, MultiMesh, Object, Curve, Terrain, Sync, PDG) one
## shared extension point for attribute-driven node mutations such as:
## - [code]hego_groups[/code] -> [method Node.add_to_group]
## - [code]hego_collision_layer[/code] / [code]hego_collision_mask[/code]
## - [code]hego_script[/code] -> attaching GDScripts
## - [code]hego_attr_store[/code] -> persisting Houdini attributes into [method Object.set_meta]
##
## Hooks run in descending priority order and never require modifying individual output handlers.

# [{ "id": String, "priority": int, "hook": Callable(node, metadata, context) -> void }]
static var _hooks: Array[Dictionary] = []


static func register_hook(id: String, priority: int, hook: Callable) -> void:
	unregister_hook(id)
	_hooks.append({
		"id": id,
		"priority": priority,
		"hook": hook,
	})
	_hooks.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a["priority"]) > int(b["priority"])
	)


static func unregister_hook(id: String) -> void:
	for i in range(_hooks.size() - 1, -1, -1):
		if _hooks[i]["id"] == id:
			_hooks.remove_at(i)


static func get_registered_hooks() -> PackedStringArray:
	var ids := PackedStringArray()
	for entry in _hooks:
		ids.append(str(entry["id"]))
	return ids


static func apply(node: Node, metadata: Dictionary, context: Variant = null) -> void:
	if node == null or _hooks.is_empty():
		return
	for entry in _hooks:
		var fn: Callable = entry["hook"]
		if fn.is_valid():
			fn.call(node, metadata, context)
