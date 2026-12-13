@tool
class_name HoudiniShelfToolsModule
extends HoudiniEditorModule

## Modular P3.15 Shelf Tools Dock (registered on [code]godot_hapi_control.gd[/code] via Seam #7).
##
## Displays categorized HDA tools discovered via [HoudiniShelfConfig] and applies them in one click
## as either a Generator (spawns a new [HoudiniNode3D]) or a Modifier (spawns a [HoudiniNode3D] wired
## to the currently selected scene nodes).

const TAB_TITLE := "Shelf Tools"

var _plugin: EditorPlugin
var _panel: Control
var _tab_root: VBoxContainer
var _search_edit: LineEdit
var _category_opt: OptionButton
var _wire_sel_check: CheckBox
var _tool_list: ItemList
var _status_label: Label
var _all_tools: Array[Dictionary] = []
var _visible_tools: Array[Dictionary] = []


func get_module_id() -> String:
	return "houdini_shelf_tools"


func attach(plugin: EditorPlugin, bottom_panel: Control) -> void:
	_plugin = plugin
	_panel = bottom_panel
	if _panel == null or not _panel.has_method("register_tab"):
		return

	_tab_root = VBoxContainer.new()
	_tab_root.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tab_root.size_flags_vertical = Control.SIZE_EXPAND_FILL

	var toolbar := HBoxContainer.new()
	_search_edit = LineEdit.new()
	_search_edit.placeholder_text = "Filter HDAs..."
	_search_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_search_edit.text_changed.connect(func(_t: String) -> void: _rebuild_list())

	_category_opt = OptionButton.new()
	_category_opt.item_selected.connect(func(_idx: int) -> void: _rebuild_list())

	_wire_sel_check = CheckBox.new()
	_wire_sel_check.text = "Wire Selection as Input 0"
	_wire_sel_check.button_pressed = true

	var apply_btn := Button.new()
	apply_btn.text = "Apply Tool"
	apply_btn.pressed.connect(_apply_selected_tool)

	var save_sel_btn := Button.new()
	save_sel_btn.text = "Save Selected"
	save_sel_btn.tooltip_text = "Save currently selected HoudiniNode3D + parameter preset as a Shelf Tool"
	save_sel_btn.pressed.connect(_save_selected_as_tool)

	var refresh_btn := Button.new()
	refresh_btn.text = "Refresh"
	refresh_btn.pressed.connect(refresh_catalog)

	toolbar.add_child(_search_edit)
	toolbar.add_child(_category_opt)
	toolbar.add_child(_wire_sel_check)
	toolbar.add_child(apply_btn)
	toolbar.add_child(save_sel_btn)
	toolbar.add_child(refresh_btn)
	_tab_root.add_child(toolbar)

	_tool_list = ItemList.new()
	_tool_list.max_columns = 0
	_tool_list.same_column_width = true
	_tool_list.fixed_column_width = 180
	_tool_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_tool_list.item_activated.connect(func(_idx: int) -> void: _apply_selected_tool())
	_tab_root.add_child(_tool_list)

	_status_label = Label.new()
	_status_label.text = "Shelf ready."
	_tab_root.add_child(_status_label)

	_panel.call("register_tab", TAB_TITLE, _tab_root)
	refresh_catalog()


func detach(_plugin_ref: EditorPlugin, bottom_panel: Control) -> void:
	if bottom_panel != null and bottom_panel.has_method("unregister_tab"):
		bottom_panel.call("unregister_tab", TAB_TITLE)
	_tab_root = null
	_tool_list = null
	_status_label = null
	_plugin = null
	_panel = null


func refresh_catalog() -> void:
	_all_tools = HoudiniShelfConfig.discover_tools()
	if _category_opt != null:
		var prev := _category_opt.get_item_text(_category_opt.selected) if _category_opt.selected >= 0 else "All"
		_category_opt.clear()
		var cats: Array[String] = ["All"]
		for t in _all_tools:
			var c := str(t.get("category", "Generator"))
			if not cats.has(c):
				cats.append(c)
		for i in range(cats.size()):
			_category_opt.add_item(cats[i])
			if cats[i] == prev:
				_category_opt.select(i)
		if _category_opt.selected < 0:
			_category_opt.select(0)
	_rebuild_list()


func _rebuild_list() -> void:
	if _tool_list == null:
		return
	_tool_list.clear()
	_visible_tools.clear()

	var q := _search_edit.text.strip_edges().to_lower() if _search_edit != null else ""
	var cat := _category_opt.get_item_text(_category_opt.selected) if (_category_opt != null and _category_opt.selected >= 0) else "All"

	for t in _all_tools:
		if cat != "All" and str(t.get("category", "")) != cat:
			continue
		var tname := str(t.get("name", ""))
		if not q.is_empty() and not tname.to_lower().contains(q) and not str(t.get("hda_path", "")).to_lower().contains(q):
			continue
		_visible_tools.append(t)
		var label := "[%s] %s" % [str(t.get("category", "Gen")), tname]
		var idx := _tool_list.add_item(label)
		_tool_list.set_item_tooltip(idx, str(t.get("tooltip", tname)))

	if _status_label != null:
		_status_label.text = "%d tool(s) shown (%d total)." % [_visible_tools.size(), _all_tools.size()]


func _save_selected_as_tool() -> void:
	if _plugin == null:
		return
	var selected: Array = _plugin.get_editor_interface().get_selection().get_selected_nodes()
	for n in selected:
		if n is HoudiniNode3D:
			var saved := HoudiniShelfConfig.save_node_as_shelf_tool(n as HoudiniNode3D)
			if not saved.is_empty():
				refresh_catalog()
				if _status_label != null:
					_status_label.text = "Saved '%s' (+ preset) to Shelf Tools." % str(saved.get("name", ""))
				return
	if _status_label != null:
		_status_label.text = "Select a HoudiniNode3D first to save it as a Shelf Tool."


func _apply_selected_tool() -> void:
	if _plugin == null or _tool_list == null:
		return
	var sel := _tool_list.get_selected_items()
	if sel.is_empty():
		return
	var idx := sel[0]
	if idx < 0 or idx >= _visible_tools.size():
		return
	var tool_entry: Dictionary = _visible_tools[idx]
	var ei := _plugin.get_editor_interface()
	var scene_root := ei.get_edited_scene_root()
	if scene_root == null:
		if _status_label != null:
			_status_label.text = "Open a 3D scene first to apply a shelf tool."
		return
	var selected_nodes: Array = ei.get_selection().get_selected_nodes()
	var wire := _wire_sel_check == null or _wire_sel_check.button_pressed
	var spawned := apply_tool(tool_entry, scene_root, selected_nodes, wire)
	if spawned != null:
		if _status_label != null:
			_status_label.text = "Applied '%s' -> %s" % [str(tool_entry.get("name", "")), spawned.name]
		var api := HoudiniEngine.get_singleton()
		if api != null and api.is_session_active():
			spawned.cook()


## Pure scene-tree helper (also testable headless): spawns a configured [HoudiniNode3D] for
## [param tool_entry] under [param scene_root] and optionally wires [param selected_nodes] as Input 0.
static func apply_tool(tool_entry: Dictionary, scene_root: Node, selected_nodes: Array = [], wire_selection: bool = true) -> HoudiniNode3D:
	if scene_root == null:
		return null
	var node := HoudiniNode3D.new()
	var tname := str(tool_entry.get("name", "HDA")).validate_node_name()
	node.name = "Houdini_" + (tname if not tname.is_empty() else "Tool")

	var hda_path := str(tool_entry.get("hda_path", ""))
	var asset_name := str(tool_entry.get("asset_name", ""))
	if not hda_path.is_empty():
		node.hda_file_path = hda_path
	elif not asset_name.is_empty():
		node.asset_name = asset_name

	# Restore preset-packed parameters if saved in this shelf tool (#8).
	var preset_b64 := str(tool_entry.get("preset_b64", ""))
	if not preset_b64.is_empty():
		node.parm_stash = Marshalls.base64_to_raw(preset_b64)

	scene_root.add_child(node)
	if scene_root.owner != null:
		node.owner = scene_root.owner
	elif Engine.is_editor_hint():
		node.owner = scene_root

	var should_wire := wire_selection and (str(tool_entry.get("mode", "")) == HoudiniShelfConfig.MODE_MODIFIER or not selected_nodes.is_empty())
	if should_wire:
		var input_paths: Array = []
		for sel_node in selected_nodes:
			if sel_node is Node and sel_node != node and sel_node != scene_root and is_instance_valid(sel_node) and sel_node.is_inside_tree():
				input_paths.append(str(node.get_path_to(sel_node)))
		if not input_paths.is_empty():
			node.input_stash = [{
				"inputs": input_paths,
				"settings": {"keep_world_transform": true},
			}]

	return node
