@tool
class_name HoudiniOutputPipeline
extends RefCounted

## Priority-ordered pluggable output handler registry & runner, symmetric to [HoudiniInputNodes].
##
## Every output handler script exposes three static methods:
## - [code]output_phase() -> String[/code]
## - [code]should_handle(summary: Dictionary) -> bool[/code]
## - [code]handle(context: HoudiniOutputContext) -> void[/code]
##
## Built-in handlers (Mesh, MultiMesh, Object, Terrain3D, Terrain3D Instancer, Curve) are
## registered automatically. Upcoming roadmap outputs (Sockets, COPs Textures, Part Instancers,
## Data Assets, KineFX Skeletons) plug in via [method register_handler] without touching
## [HoudiniNode3D] or future Sync / PDG runners.

const LOG_CATEGORY := "cook"

# [{ "id": String, "priority": int, "handler": Variant, "is_available": Callable }]
static var _handlers: Array[Dictionary] = []
static var _builtins_registered: bool = false


static func _ensure_builtins() -> void:
	if _builtins_registered:
		return
	_builtins_registered = true
	register_handler("mesh", 100, HoudiniMeshOutput)
	register_handler("multimesh", 90, HoudiniMultiMeshOutput)
	register_handler("part_instancer", 85, HoudiniPartInstancerOutput)
	register_handler("object", 80, HoudiniObjectOutput)
	register_handler("terrain3d", 70, HoudiniTerrain3DOutput, HoudiniTerrain3DUtil.is_available)
	register_handler("terrain3d_instancer", 60, HoudiniTerrain3DInstancer, HoudiniTerrain3DUtil.is_available)
	register_handler("curve", 50, HoudiniCurveOutput)
	register_handler("sockets", 45, HoudiniSocketOutput)
	register_handler("data_table", 35, HoudiniDataOutput)


## Registers (or replaces by [param id]) an output handler. Higher [param priority] runs first.
static func register_handler(id: String, priority: int, handler: Variant, is_available := Callable()) -> void:
	_ensure_builtins()
	unregister_handler(id)
	_handlers.append({
		"id": id,
		"priority": priority,
		"handler": handler,
		"is_available": is_available,
	})
	_handlers.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a["priority"]) > int(b["priority"])
	)


static func unregister_handler(id: String) -> void:
	for i in range(_handlers.size() - 1, -1, -1):
		if _handlers[i]["id"] == id:
			_handlers.remove_at(i)


## Returns currently available handler classes/objects in execution order.
static func get_handlers() -> Array:
	_ensure_builtins()
	var active := []
	for entry in _handlers:
		var avail: Callable = entry["is_available"]
		if avail.is_valid() and not bool(avail.call()):
			continue
		active.append(entry["handler"])
	return active


static func get_registered_handler_ids() -> PackedStringArray:
	_ensure_builtins()
	var ids := PackedStringArray()
	for entry in _handlers:
		var avail: Callable = entry["is_available"]
		if avail.is_valid() and not bool(avail.call()):
			continue
		ids.append(str(entry["id"]))
	return ids


## Executes [param handlers] against [param context], timing each phase if [param timings]
## is provided and skipping handlers whose [code]should_handle()[/code] returns false.
static func run(context: HoudiniOutputContext, handlers: Array = [], timings: HoudiniCookTimings = null) -> PackedStringArray:
	var active_handlers := handlers if not handlers.is_empty() else get_handlers()
	var skipped := PackedStringArray()
	for handler in active_handlers:
		var phase: String = handler.output_phase()
		if timings != null:
			timings.begin_phase()
		if handler.should_handle(context.summary):
			await handler.handle(context)
		else:
			skipped.append(phase.trim_suffix("_output").replace("_", " "))
		if timings != null:
			timings.end_phase(phase)
	return skipped
