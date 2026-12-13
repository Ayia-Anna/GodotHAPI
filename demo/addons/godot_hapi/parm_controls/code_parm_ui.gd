@tool
class_name HoudiniCodeParmUI
extends VBoxContainer

## Native Godot CodeEdit parameter widget for multiline String parameters and
## Houdini VEX / Python / HScript / GLSL / JSON code snippets (tags: editor=1 / editorlang).

signal value_changed(param_name: String, value: Variant)

var header_row: HBoxContainer
var label: Label
var lang_badge: Label
var preset_menu: MenuButton
var apply_button: Button
var code_edit: CodeEdit

var param: Dictionary = {}
var _choices: Array = []
var _last_emitted: String = ""
var _initializing: bool = true


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL

	header_row = HBoxContainer.new()
	header_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(header_row)

	label = Label.new()
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.clip_text = true
	header_row.add_child(label)

	lang_badge = Label.new()
	lang_badge.modulate = Color(0.65, 0.78, 0.95)
	lang_badge.visible = false
	header_row.add_child(lang_badge)

	preset_menu = MenuButton.new()
	preset_menu.text = "Presets"
	preset_menu.flat = false
	preset_menu.visible = false
	preset_menu.get_popup().id_pressed.connect(_on_preset_selected)
	header_row.add_child(preset_menu)

	apply_button = Button.new()
	apply_button.text = "Apply"
	apply_button.tooltip_text = "Apply snippet (Ctrl+Enter)"
	apply_button.pressed.connect(_commit_current)
	header_row.add_child(apply_button)

	code_edit = CodeEdit.new()
	code_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	code_edit.custom_minimum_size = Vector2(0, 120)
	code_edit.gutters_draw_line_numbers = true
	code_edit.highlight_current_line = true
	code_edit.auto_brace_completion_enabled = true
	code_edit.focus_exited.connect(_commit_current)
	code_edit.gui_input.connect(_on_code_gui_input)
	add_child(code_edit)


func setup(_param: Dictionary) -> void:
	_initializing = true
	param = _param.duplicate(true)
	label.text = str(param.get("label", param.get("name", "Snippet")))
	label.visible = not bool(param.get("label_none", false))
	visible = bool(param.get("visible", true))

	var help_text := str(param.get("help", ""))
	if not help_text.is_empty():
		tooltip_text = help_text

	var vals: Array = param.get("values", [""])
	var text := str(vals[0]) if not vals.is_empty() else ""
	_last_emitted = text
	code_edit.text = text

	var lines_hint: int = int(param.get("editor_lines", 0))
	if lines_hint > 0:
		code_edit.custom_minimum_size = Vector2(0, clampi(lines_hint * 20, 72, 360))
	else:
		code_edit.custom_minimum_size = Vector2(0, 120)

	var lang := str(param.get("editor_lang", "")).to_lower()
	if not lang.is_empty():
		lang_badge.text = "[%s]" % lang.to_upper()
		lang_badge.visible = true
		code_edit.syntax_highlighter = _build_highlighter(lang)
	else:
		lang_badge.visible = false
		code_edit.syntax_highlighter = null

	_choices = param.get("choices", [])
	var popup := preset_menu.get_popup()
	popup.clear()
	if not _choices.is_empty():
		for i in range(_choices.size()):
			var c: Dictionary = _choices[i]
			popup.add_item(str(c.get("label", c.get("value", str(i)))), i)
		preset_menu.visible = true
	else:
		preset_menu.visible = false

	var is_disabled := bool(param.get("disabled", false))
	code_edit.editable = not is_disabled
	apply_button.disabled = is_disabled
	preset_menu.disabled = is_disabled
	_initializing = false


func _on_preset_selected(index: int) -> void:
	if _initializing or index < 0 or index >= _choices.size():
		return
	var snippet := str(_choices[index].get("value", ""))
	code_edit.text = snippet
	_commit_current()


func _on_code_gui_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.ctrl_pressed and event.keycode in [KEY_ENTER, KEY_KP_ENTER]:
			_commit_current()
			accept_event()


func _commit_current() -> void:
	if _initializing:
		return
	var current := code_edit.text
	if current == _last_emitted:
		return
	_last_emitted = current
	param["values"] = [current]
	value_changed.emit(str(param.get("name", "")), current)


static func _build_highlighter(lang: String) -> CodeHighlighter:
	var hl := CodeHighlighter.new()
	hl.number_color = Color(0.65, 0.90, 0.72)
	hl.symbol_color = Color(0.75, 0.80, 0.88)
	hl.function_color = Color(0.55, 0.80, 1.0)
	hl.member_variable_color = Color(0.82, 0.88, 0.95)
	hl.add_color_region("\"", "\"", Color(0.95, 0.78, 0.55))
	hl.add_color_region("'", "'", Color(0.95, 0.78, 0.55))

	var kw_color := Color(0.95, 0.55, 0.65)
	var type_color := Color(0.55, 0.90, 0.85)
	var comment_color := Color(0.50, 0.56, 0.62)

	if lang == "python" or lang == "py":
		hl.add_color_region("#", "", comment_color, true)
		for kw in ["def", "class", "return", "if", "elif", "else", "for", "while", "in", "import", "from", "as", "try", "except", "with", "pass", "break", "continue", "True", "False", "None", "and", "or", "not", "lambda"]:
			hl.add_keyword_color(kw, kw_color)
	elif lang == "vex" or lang == "glsl" or lang == "opencl":
		hl.add_color_region("//", "", comment_color, true)
		hl.add_color_region("/*", "*/", comment_color)
		for kw in ["if", "else", "for", "while", "foreach", "return", "break", "continue", "struct", "function", "export", "const"]:
			hl.add_keyword_color(kw, kw_color)
		for tp in ["int", "float", "vector", "vector2", "vector4", "matrix", "matrix3", "string", "dict", "void", "bsdf"]:
			hl.add_keyword_color(tp, type_color)
	elif lang == "json":
		for kw in ["true", "false", "null"]:
			hl.add_keyword_color(kw, kw_color)
	else:
		hl.add_color_region("#", "", comment_color, true)
		hl.add_color_region("//", "", comment_color, true)

	return hl
