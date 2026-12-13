@tool
class_name HoudiniSeparatorParmUI
extends HSeparator

## Horizontal divider for HAPI_PARMTYPE_SEPARATOR parameters.

var param: Dictionary = {}


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	custom_minimum_size = Vector2(0, 8)


func setup(_param: Dictionary) -> void:
	param = _param.duplicate(true)
	visible = bool(param.get("visible", true))
