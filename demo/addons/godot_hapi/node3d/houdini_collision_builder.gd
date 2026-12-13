@tool
class_name HoudiniCollisionBuilder
extends RefCounted

## Builds physics collision bodies/shapes and Area3D triggers from cooked Houdini surface metadata.
##
## Built-in generators (priority order):
## - [code]houdini_collision_groups[/code] (30): Houdini groups [code]collision_geo*[/code],
##   [code]rendered_collision_geo*[/code], [code]collision_geo_simple_box|sphere|capsule[/code],
##   [code]collision_geo_convex[/code], and [code]trigger[/code] -> [Area3D]
## - [code]houdini_simple_primitive[/code] (20): [code]godot_col_type[/code] 4..8 simple shapes & triggers
## - [code]godot_col_type[/code] (10): [code]godot_col_type[/code] 1..3 multiple convex / convex / trimesh

## godot_col_type values.
const COLLISION_NONE := 0
const COLLISION_MULTIPLE_CONVEX := 1
const COLLISION_CONVEX := 2
const COLLISION_TRIMESH := 3
const COLLISION_SIMPLE_BOX := 4
const COLLISION_SIMPLE_SPHERE := 5
const COLLISION_SIMPLE_CAPSULE := 6
const COLLISION_TRIGGER_BOX := 7
const COLLISION_TRIGGER_CONVEX := 8

## Properties of [MeshConvexDecompositionSettings] an HDA may override through
## the godot_col_decomp_settings dictionary. Names match the Godot property names.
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
	register_generator("houdini_collision_groups", 30, _generate_from_houdini_groups)
	register_generator("houdini_simple_primitive", 20, _generate_simple_or_trigger)
	register_generator("godot_col_type", 10, _generate_by_col_type)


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


## Generates collision shapes or Area3D triggers for [param mesh_instance] using the
## highest-priority matching generator. Returns true if any collision node was created.
static func build(mesh_instance: MeshInstance3D, surface_data: Dictionary, context: Variant = null) -> bool:
	_ensure_builtins()
	if mesh_instance == null:
		return false

	for entry in _generators:
		var fn: Callable = entry["generator"]
		if fn.is_valid() and bool(fn.call(mesh_instance, surface_data, context)):
			return true
	return false


static func _generate_from_houdini_groups(mesh_instance: MeshInstance3D, surface_data: Dictionary, context: Variant) -> bool:
	var groups: PackedStringArray = _extract_prim_groups(surface_data)
	if groups.is_empty():
		return false

	var is_trigger := bool(int(_first_or_default(surface_data, "godot_col_trigger", 0)) != 0)
	var is_rendered := false
	var matched_kind := ""

	for g in groups:
		var gl := g.to_lower()
		if gl.contains("trigger"):
			is_trigger = true
		if gl.begins_with("rendered_collision_geo"):
			is_rendered = true
		if gl.contains("simple_box"):
			matched_kind = "box"
		elif gl.contains("simple_sphere"):
			matched_kind = "sphere"
		elif gl.contains("simple_capsule"):
			matched_kind = "capsule"
		elif gl.contains("convex"):
			matched_kind = "convex"
		elif gl.begins_with("collision_geo") or gl.begins_with("rendered_collision_geo"):
			if matched_kind.is_empty():
				matched_kind = "trimesh"

	if matched_kind.is_empty() and not is_trigger:
		return false
	if matched_kind.is_empty():
		matched_kind = "box"

	var created := _attach_shape_body(mesh_instance, matched_kind, is_trigger, context)
	if created and not is_rendered and (not groups.is_empty()):
		# Pure collision_geo (without rendered_ prefix) hides the helper visual mesh.
		var has_pure_collision := false
		for g in groups:
			var gl := g.to_lower()
			if gl.begins_with("collision_geo") or gl.contains("trigger"):
				has_pure_collision = true
				break
		if has_pure_collision or int(_first_or_default(surface_data, "godot_col_invisible", 0)) != 0:
			mesh_instance.visible = false
	return created


static func _generate_simple_or_trigger(mesh_instance: MeshInstance3D, surface_data: Dictionary, context: Variant) -> bool:
	var col_type: int = int(_first_or_default(surface_data, "godot_col_type", COLLISION_NONE))
	var is_trigger := bool(int(_first_or_default(surface_data, "godot_col_trigger", 0)) != 0)
	var kind := ""
	match col_type:
		COLLISION_SIMPLE_BOX:
			kind = "box"
		COLLISION_SIMPLE_SPHERE:
			kind = "sphere"
		COLLISION_SIMPLE_CAPSULE:
			kind = "capsule"
		COLLISION_TRIGGER_BOX:
			kind = "box"
			is_trigger = true
		COLLISION_TRIGGER_CONVEX:
			kind = "convex"
			is_trigger = true
		_:
			if is_trigger and col_type in [COLLISION_CONVEX, COLLISION_TRIMESH]:
				kind = "convex" if col_type == COLLISION_CONVEX else "trimesh"
			else:
				return false

	var ok := _attach_shape_body(mesh_instance, kind, is_trigger, context)
	if ok and int(_first_or_default(surface_data, "godot_col_invisible", 0)) != 0:
		mesh_instance.visible = false
	return ok


static func _generate_by_col_type(mesh_instance: MeshInstance3D, surface_data: Dictionary, context: Variant) -> bool:
	var collision_type: int = int(_first_or_default(surface_data, "godot_col_type", COLLISION_NONE))
	match collision_type:
		COLLISION_MULTIPLE_CONVEX:
			var decomp_settings := MeshConvexDecompositionSettings.new()
			var overrides: Variant = _first_or_default(surface_data, "godot_col_decomp_settings", null)
			if overrides is Dictionary:
				for property_name in DECOMPOSITION_PROPERTIES:
					if overrides.has(property_name):
						decomp_settings.set(property_name, overrides[property_name])
			mesh_instance.create_multiple_convex_collisions(decomp_settings)
			_own_collision_children(mesh_instance, context)
			return true
		COLLISION_CONVEX:
			mesh_instance.create_convex_collision()
			_own_collision_children(mesh_instance, context)
			return true
		COLLISION_TRIMESH:
			mesh_instance.create_trimesh_collision()
			_own_collision_children(mesh_instance, context)
			return true
	return false


static func _attach_shape_body(mesh_instance: MeshInstance3D, kind: String, is_trigger: bool, context: Variant) -> bool:
	if mesh_instance.mesh == null:
		return false

	var aabb: AABB = mesh_instance.mesh.get_aabb()
	var shape: Shape3D = null
	var shape_offset := aabb.get_center()

	match kind:
		"box":
			var box := BoxShape3D.new()
			box.size = Vector3(maxf(aabb.size.x, 0.001), maxf(aabb.size.y, 0.001), maxf(aabb.size.z, 0.001))
			shape = box
		"sphere":
			var sphere := SphereShape3D.new()
			sphere.radius = maxf(aabb.size.length() * 0.5, 0.001)
			shape = sphere
		"capsule":
			var cap := CapsuleShape3D.new()
			var radius := maxf(maxf(aabb.size.x, aabb.size.z) * 0.5, 0.001)
			cap.radius = radius
			cap.height = maxf(aabb.size.y, radius * 2.0)
			shape = cap
		"convex":
			shape = mesh_instance.mesh.create_convex_shape()
			shape_offset = Vector3.ZERO
		"trimesh":
			shape = mesh_instance.mesh.create_trimesh_shape()
			shape_offset = Vector3.ZERO

	if shape == null:
		return false

	var body: CollisionObject3D = Area3D.new() if is_trigger else StaticBody3D.new()
	body.name = "TriggerArea3D" if is_trigger else "CollisionBody3D"
	var col := CollisionShape3D.new()
	col.name = "CollisionShape3D"
	col.shape = shape
	col.position = shape_offset
	body.add_child(col)
	mesh_instance.add_child(body)
	if context != null and context.has_method("own"):
		context.own(body)
		context.own(col)
	return true


static func _own_collision_children(mesh_instance: MeshInstance3D, context: Variant) -> void:
	if context == null or not context.has_method("own"):
		return
	for child in mesh_instance.get_children():
		if child is CollisionObject3D:
			context.own(child)
			for sub in child.get_children():
				context.own(sub)


static func _extract_prim_groups(surface_data: Dictionary) -> PackedStringArray:
	var out := PackedStringArray()
	if not surface_data.has("godot_prim_groups"):
		return out
	var raw: Variant = surface_data["godot_prim_groups"]
	if raw is PackedStringArray:
		return raw
	if raw is Array:
		for item in raw:
			var s := str(item).strip_edges()
			if not s.is_empty():
				out.append(s)
	elif raw is String:
		for tok in raw.replace(",", " ").split(" ", false):
			out.append(tok.strip_edges())
	return out


static func _first_or_default(surface_data: Dictionary, attr_name: String, fallback: Variant) -> Variant:
	if not surface_data.has(attr_name):
		return fallback
	var raw: Variant = surface_data[attr_name]
	if raw is Array:
		if raw.is_empty() or raw[0] == null:
			return fallback
		return raw[0]
	return raw if raw != null else fallback
