@tool
class_name HoudiniParmDriver
extends Node

## Dynamic Godot Property & AnimationPlayer Bridge for HDA Parameters (#1).
##
## Attach as a child of a [HoudiniNode3D] (or call [method HoudiniParmBridge.ensure_parm_driver]).
## Promoted HDA parameters appear as real Godot properties ([code]parm_<name>[/code]) in the
## Inspector and can be keyframed directly in Godot's [AnimationPlayer] or driven by scripts.

signal parms_flushed(parms: Dictionary)

## Delay before committing changed property values to Houdini (0 = next process frame).
@export_range(0.0, 1.0, 0.01) var debounce_sec: float = 0.05
## Automatically recook the parent [HoudiniNode3D] after pushing promoted parameter changes.
@export var auto_cook_on_change: bool = true
## Promoted parameter schema: { parm_name: { "type": Variant.Type, "value": Variant, "hint": int, "hint_string": String } }
@export var promoted_parms: Dictionary = {}

const PARM_PROP_PREFIX := "parm_"

var _dirty_parms: Dictionary = {}
var _flush_accum: float = 0.0
var _flushing: bool = false


func promote_parm(parm_name: String, value_type: int, default_value: Variant, hint: int = PROPERTY_HINT_NONE, hint_string: String = "") -> void:
	if parm_name.is_empty():
		return
	promoted_parms[parm_name] = {
		"type": value_type,
		"value": default_value,
		"hint": hint,
		"hint_string": hint_string,
	}
	notify_property_list_changed()


func unpromote_parm(parm_name: String) -> void:
	if promoted_parms.erase(parm_name):
		_dirty_parms.erase(parm_name)
		notify_property_list_changed()


func promote_from_parms_dict(parms_dict: Dictionary, max_count: int = 32) -> int:
	var added := 0
	for key in parms_dict.keys():
		if added >= max_count:
			break
		var entry = parms_dict[key]
		if not (entry is Dictionary):
			continue
		var pname := str(entry.get("name", key))
		var ptype := int(entry.get("type", -1))
		var vals: Array = entry.get("values", [])
		if pname.is_empty() or vals.is_empty():
			continue
		match ptype:
			HoudiniParmUIBuilder.HoudiniParmType.INT:
				if vals.size() == 1:
					promote_parm(pname, TYPE_INT, int(vals[0]))
					added += 1
			HoudiniParmUIBuilder.HoudiniParmType.FLOAT:
				if vals.size() == 1:
					promote_parm(pname, TYPE_FLOAT, float(vals[0]))
					added += 1
				elif vals.size() == 2:
					promote_parm(pname, TYPE_VECTOR2, Vector2(float(vals[0]), float(vals[1])))
					added += 1
				elif vals.size() == 3:
					promote_parm(pname, TYPE_VECTOR3, Vector3(float(vals[0]), float(vals[1]), float(vals[2])))
					added += 1
			HoudiniParmUIBuilder.HoudiniParmType.TOGGLE:
				promote_parm(pname, TYPE_BOOL, bool(vals[0]))
				added += 1
			HoudiniParmUIBuilder.HoudiniParmType.COLOR:
				var a := float(vals[3]) if vals.size() >= 4 else 1.0
				if vals.size() >= 3:
					promote_parm(pname, TYPE_COLOR, Color(float(vals[0]), float(vals[1]), float(vals[2]), a))
					added += 1
			HoudiniParmUIBuilder.HoudiniParmType.STRING:
				if vals.size() == 1:
					promote_parm(pname, TYPE_STRING, str(vals[0]))
					added += 1
	return added


func get_promoted_parm_names() -> PackedStringArray:
	var names := PackedStringArray()
	for k in promoted_parms.keys():
		names.append(str(k))
	return names


func _get_property_list() -> Array[Dictionary]:
	var props: Array[Dictionary] = []
	for pname in promoted_parms.keys():
		var info = promoted_parms[pname]
		if not (info is Dictionary):
			continue
		props.append({
			"name": PARM_PROP_PREFIX + str(pname),
			"type": int(info.get("type", TYPE_FLOAT)),
			"hint": int(info.get("hint", PROPERTY_HINT_NONE)),
			"hint_string": str(info.get("hint_string", "")),
			"usage": PROPERTY_USAGE_EDITOR | PROPERTY_USAGE_SCRIPT_VARIABLE,
		})
	return props


func _get(property: StringName) -> Variant:
	var s := str(property)
	if s.begins_with(PARM_PROP_PREFIX):
		var pname := s.substr(PARM_PROP_PREFIX.length())
		if promoted_parms.has(pname):
			return promoted_parms[pname].get("value")
	return null


func _set(property: StringName, value: Variant) -> bool:
	var s := str(property)
	if s.begins_with(PARM_PROP_PREFIX):
		var pname := s.substr(PARM_PROP_PREFIX.length())
		if promoted_parms.has(pname):
			var prev = promoted_parms[pname].get("value")
			if prev != value:
				promoted_parms[pname]["value"] = value
				_dirty_parms[pname] = value
				_flush_accum = 0.0
			return true
	return false


func _process(delta: float) -> void:
	if _dirty_parms.is_empty() or _flushing:
		return
	_flush_accum += delta
	if _flush_accum >= debounce_sec:
		flush_now()


## Immediately writes all pending promoted parameter edits to the parent [HoudiniNode3D].
func flush_now() -> bool:
	if _dirty_parms.is_empty() or _flushing:
		return false
	var parent := get_parent()
	if not (parent is HoudiniNode3D):
		return false
	var hda := parent as HoudiniNode3D
	var asset := hda.houdini_get_asset_node()
	if asset == null or asset.get_id() < 0:
		return false

	_flushing = true
	var batch := _dirty_parms.duplicate(true)
	_dirty_parms.clear()

	await HoudiniNodeUtil.await_task(hda, asset.set_parms_batch(batch))
	if not is_instance_valid(self) or is_queued_for_deletion() or not is_inside_tree():
		_flushing = false
		return false
	parms_flushed.emit(batch)
	if auto_cook_on_change and is_instance_valid(hda) and hda.is_inside_tree() and not hda.is_queued_for_deletion():
		await hda.cook()

	_flushing = false
	return true
