@tool
class_name HoudiniMaterialResolver
extends RefCounted

## Resolves Houdini material keys (Godot resource paths, Houdini material node IDs, or
## attribute-driven overrides) into Godot [Material] resources with per-cook caching.
##
## Built-in resolution loads Godot resource paths (e.g. [code]res://...[/code]). Future
## translators (P1.6 Principled / OpenGL / Copernicus automatic PBR generation and
## [code]godot_material_param_*[/code] overrides) plug in via [method register_resolver]
## without modifying [HoudiniMeshOutput] or other output handlers.

# Registered resolvers sorted descending by priority:
# [{ "id": String, "priority": int, "resolver": Callable(material_key, surface_data, context) -> Material }]
static var _resolvers: Array[Dictionary] = []
static var _builtins_registered: bool = false

## Per-cook material cache keyed by canonical cache key, avoiding redundant loads/builds.
var _cache: Dictionary = {}


static func _ensure_builtins() -> void:
	if _builtins_registered:
		return
	_builtins_registered = true
	register_resolver("godot_resource_path", 10, _resolve_godot_resource_path)
	HoudiniCustomShaderResolver.ensure_registered()
	HoudiniPBRMaterialResolver.ensure_registered()


## Registers (or replaces by [param id]) a material resolver. Higher [param priority] runs first.
static func register_resolver(id: String, priority: int, resolver: Callable) -> void:
	_ensure_builtins()
	unregister_resolver(id)
	_resolvers.append({
		"id": id,
		"priority": priority,
		"resolver": resolver,
	})
	_resolvers.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a["priority"]) > int(b["priority"])
	)


static func unregister_resolver(id: String) -> void:
	for i in range(_resolvers.size() - 1, -1, -1):
		if _resolvers[i]["id"] == id:
			_resolvers.remove_at(i)


static func get_registered_resolvers() -> PackedStringArray:
	_ensure_builtins()
	var ids := PackedStringArray()
	for entry in _resolvers:
		ids.append(str(entry["id"]))
	return ids


## Resolves [param material_key] to a Godot [Material], returning null if none matched.
## Results for simple keys without custom overrides are cached for the duration of this cook.
func resolve(material_key: Variant, surface_data: Dictionary = {}, context: Variant = null) -> Material:
	_ensure_builtins()
	if material_key == null:
		return null

	var cache_key := _make_cache_key(material_key, surface_data)
	if not cache_key.is_empty() and _cache.has(cache_key):
		return _cache[cache_key]

	var resolved: Material = null
	for entry in _resolvers:
		var fn: Callable = entry["resolver"]
		if fn.is_valid():
			var candidate = fn.call(material_key, surface_data, context)
			if candidate is Material:
				resolved = candidate
				break

	if not cache_key.is_empty():
		_cache[cache_key] = resolved
	return resolved


func clear_cache() -> void:
	_cache.clear()


func _make_cache_key(material_key: Variant, surface_data: Dictionary) -> String:
	# Skip caching when surface-level parameter overrides are present (P1.6).
	for k in surface_data.keys():
		if str(k).begins_with("godot_material_param_"):
			return ""
	return str(material_key)


static func _resolve_godot_resource_path(material_key: Variant, _surface_data: Dictionary, _context: Variant) -> Material:
	var path := str(material_key)
	if path.is_empty():
		return null
	if not ResourceLoader.exists(path):
		return null
	var res := load(path)
	return res if res is Material else null
