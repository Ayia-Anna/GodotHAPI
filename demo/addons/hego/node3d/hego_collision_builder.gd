@tool
class_name HEGoCollisionBuilder
extends RefCounted

## Builds physics collision bodies/shapes from cooked Houdini surface metadata.
##
## Extracted from [HEGoMeshOutput] so simple collision primitives, [Area3D] triggers,
## [code]collision_geo*[/code] groups, and MultiMesh instance colliders (P1.5 / P1.8)
## can plug in via [method register_generator] without bloating mesh assembly.

## hego_col_type values.
const COLLISION_NONE := 0
const COLLISION_MULTIPLE_CONVEX := 1
const COLLISION_CONVEX := 2
const COLLISION_TRIMESH := 3

## Properties of [MeshConvexDecompositionSettings] an HDA may override through
## the hego_col_decomp_settings dictionary. Names match the Godot property names.
const DECOMPOSITION_PROPERTIES := [
	"convex_hull_approximation",
	"convex_hull_downsampling",
	"max_concavity",
	"max_convex_hulls",
	"max_num_vertices_per_convex_hull",
	"min_volume_per_convex_hull",
	"mode",
	"normalize_mesh",
	"plane_downsampling",
	"project_hull_vertices",
	"resolution",
	"resolution_axes_clipping_bias",
	"symmetry_planes_clipping_bias",
]

# Registered custom generators sorted descending by priority:
# [{ "id": String, "priority": int, "generator": Callable(mesh_instance, surface_data, context) -> bool }]
static var _generators: Array[Dictionary] = []
static var _builtins_registered: bool = false


static func _ensure_builtins() -> void:
	if _builtins_registered:
		return
	_builtins_registered = true
	register_generator("hego_col_type", 10, _generate_by_col_type)


static func register_generator(id: String, priority: int, generator: Callable) -> void:
	_ensure_builtins()
	unregister_generator(id)
	_generators.append({
		"id": id,
		"priority": priority,
		"generator": generator,
	})
	_generators.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a["priority"]) > int(b["priority"])
	)


static func unregister_generator(id: String) -> void:
	for i in range(_generators.size() - 1, -1, -1):
		if _generators[i]["id"] == id:
			_generators.remove_at(i)


static func get_registered_generators() -> PackedStringArray:
	_ensure_builtins()
	var ids := PackedStringArray()
	for entry in _generators:
		ids.append(str(entry["id"]))
	return ids


## Generates collision shapes for [param mesh_instance] using the highest-priority
## matching generator. Returns true if any collision node was created.
static func build(mesh_instance: MeshInstance3D, surface_data: Dictionary, context: Variant = null) -> bool:
	_ensure_builtins()
	if mesh_instance == null:
		return false

	for entry in _generators:
		var fn: Callable = entry["generator"]
		if fn.is_valid() and bool(fn.call(mesh_instance, surface_data, context)):
			return true
	return false


static func _generate_by_col_type(mesh_instance: MeshInstance3D, surface_data: Dictionary, _context: Variant) -> bool:
	var collision_type: int = int(_first_or_default(surface_data, "hego_col_type", COLLISION_NONE))
	match collision_type:
		COLLISION_MULTIPLE_CONVEX:
			var decomp_settings := MeshConvexDecompositionSettings.new()
			var overrides: Variant = _first_or_default(surface_data, "hego_col_decomp_settings", null)
			if overrides is Dictionary:
				for property_name in DECOMPOSITION_PROPERTIES:
					if overrides.has(property_name):
						decomp_settings.set(property_name, overrides[property_name])
			mesh_instance.create_multiple_convex_collisions(decomp_settings)
			return true
		COLLISION_CONVEX:
			mesh_instance.create_convex_collision()
			return true
		COLLISION_TRIMESH:
			mesh_instance.create_trimesh_collision()
			return true
	return false


static func _first_or_default(surface_data: Dictionary, attr_name: String, fallback: Variant) -> Variant:
	if not surface_data.has(attr_name) or not surface_data[attr_name] is Array:
		return fallback
	var values: Array = surface_data[attr_name]
	if values.is_empty() or values[0] == null:
		return fallback
	return values[0]
