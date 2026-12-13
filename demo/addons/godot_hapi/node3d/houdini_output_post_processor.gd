@tool
class_name HoudiniOutputPostProcessor
extends RefCounted

## Uniform post-processing pipeline applied to generated Godot output nodes.
##
## Built-in P1.5 hooks (registered automatically):
## - [code]godot_groups[/code] (40): adds node to Godot scene groups ([method Node.add_to_group])
## - [code]houdini_collision_layers[/code] (30): applies [code]godot_collision_layer[/code] /
##   [code]godot_collision_mask[/code] bitmasks to CollisionObject3D nodes & children
## - [code]godot_script[/code] (20): attaches a GDScript resource path via [method Object.set_script]
## - [code]godot_attr_store[/code] (10): persists listed Houdini attributes and [code]godot_meta_*[/code]
##   values into [method Object.set_meta] (Godot equivalent of Unity's HEU_OutputAttributesStore)

# [{ "id": String, "priority": int, "hook": Callable(node, metadata, context) -> void }]
static var _hooks: Array[Dictionary] = []
static var _builtins_registered: bool = false


static func _ensure_builtins() -> void:
	if _builtins_registered:
		return
	_builtins_registered = true
	register_hook("godot_groups", 40, _apply_groups)
	register_hook("houdini_collision_layers", 30, _apply_collision_layers)
	register_hook("godot_script", 20, _apply_script)
	register_hook("godot_attr_store", 10, _apply_attr_store)


static func register_hook(id: String, priority: int, hook: Callable) -> void:
	_ensure_builtins()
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
	_ensure_builtins()
	var ids := PackedStringArray()
	for entry in _hooks:
		ids.append(str(entry["id"]))
	return ids


static func apply(node: Node, metadata: Dictionary, context: Variant = null) -> void:
	_ensure_builtins()
	if node == null or _hooks.is_empty():
		return
	for entry in _hooks:
		var fn: Callable = entry["hook"]
		if fn.is_valid():
			fn.call(node, metadata, context)


static func _first_val(metadata: Dictionary, key: String) -> Variant:
	if not metadata.has(key):
		return null
	var v: Variant = metadata[key]
	if v is Array:
		return v[0] if not v.is_empty() else null
	return v


static func _apply_groups(node: Node, metadata: Dictionary, _context: Variant) -> void:
	var raw: Variant = _first_val(metadata, "godot_groups")
	if raw == null:
		return
	var tokens: PackedStringArray = PackedStringArray()
	if raw is PackedStringArray:
		tokens = raw
	elif raw is Array:
		for item in raw:
			tokens.append(str(item).strip_edges())
	else:
		for tok in str(raw).replace(",", " ").split(" ", false):
			tokens.append(tok.strip_edges())
	for grp in tokens:
		if not grp.is_empty():
			node.add_to_group(grp, true)


static func _apply_collision_layers(node: Node, metadata: Dictionary, _context: Variant) -> void:
	var layer_val: Variant = _first_val(metadata, "godot_collision_layer")
	var mask_val: Variant = _first_val(metadata, "godot_collision_mask")
	if layer_val == null and mask_val == null:
		return
	_apply_collision_layers_recursive(node, layer_val, mask_val)


static func _apply_collision_layers_recursive(node: Node, layer_val: Variant, mask_val: Variant) -> void:
	if node is CollisionObject3D:
		if layer_val != null:
			node.collision_layer = int(layer_val)
		if mask_val != null:
			node.collision_mask = int(mask_val)
	for child in node.get_children():
		_apply_collision_layers_recursive(child, layer_val, mask_val)


static func _apply_script(node: Node, metadata: Dictionary, _context: Variant) -> void:
	var script_path := str(_first_val(metadata, "godot_script") if _first_val(metadata, "godot_script") != null else "").strip_edges()
	if script_path.is_empty():
		return
	if not ResourceLoader.exists(script_path):
		HoudiniLog.get_singleton().warning("output", "godot_script path does not exist: " + script_path)
		return
	var res := load(script_path)
	if res is Script:
		node.set_script(res)


static func _apply_attr_store(node: Node, metadata: Dictionary, _context: Variant) -> void:
	# 1. Explicit list of attribute names in godot_attr_store (comma/space separated or Dictionary)
	var store_spec: Variant = _first_val(metadata, "godot_attr_store")
	if store_spec is Dictionary:
		for k in store_spec.keys():
			node.set_meta(str(k), store_spec[k])
	elif store_spec != null:
		for attr_name in str(store_spec).replace(",", " ").split(" ", false):
			var cleaned := attr_name.strip_edges()
			if not cleaned.is_empty() and metadata.has(cleaned):
				node.set_meta(cleaned, _first_val(metadata, cleaned))

	# 2. Any godot_meta_* attributes automatically stored on the node (stripped prefix)
	for key in metadata.keys():
		var ks := str(key)
		if ks.begins_with("godot_meta_"):
			var meta_key := ks.trim_prefix("godot_meta_")
			if not meta_key.is_empty():
				node.set_meta(meta_key, _first_val(metadata, ks))
