@tool
class_name HoudiniLabelParmUI
extends Label

## Read-only descriptive label for HAPI_PARMTYPE_LABEL parameters.

var param: Dictionary = {}


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_theme_color_override("font_color", Color(0.82, 0.85, 0.90))


func setup(_param: Dictionary) -> void:
	param = _param.duplicate(true)
	text = str(param.get("label", param.get("name", "")))
	visible = bool(param.get("visible", true))
	var help_text := str(param.get("help", ""))
	if not help_text.is_empty():
		tooltip_text = help_text
