@tool
extends EditorPlugin

var bottom_panel
var import_plugin
var editor_selection: EditorSelection
var _editor_modules: Array[HoudiniEditorModule] = []
var _is_attached: bool = false

const ImportPlugin = preload("hda_import_plugin.gd")

## Log level settings, and the dropdown Godot shows for them.
const LOG_LEVEL_NAMES := "TRACE,DEBUG,INFO,WARNING,ERROR"
const SETTING_STORE_LEVEL := "godot_hapi/logging/store_level"
const SETTING_OUTPUT_LEVEL := "godot_hapi/logging/output_level"
const SETTING_ENABLE_FILE_LOGGING := "godot_hapi/logging/enable_file_logging"
const SETTING_LOG_PATH := "godot_hapi/logging/log_path"
const SETTING_MAX_LOG_FILES := "godot_hapi/logging/max_log_files"
const SETTING_SHM_BUFFER_MB := "godot_hapi/session/shared_memory_buffer_size_mb"
const SETTING_SHM_RING_BUFFER := "godot_hapi/session/shared_memory_ring_buffer"


func _enter_tree():
	# Initialization of the plugin goes here.
	bottom_panel = preload("res://addons/godot_hapi/godot_hapi_control.tscn").instantiate()
	add_control_to_bottom_panel(bottom_panel, "GodotHAPI")
	
	editor_selection = get_editor_interface().get_selection()
	editor_selection.selection_changed.connect(_on_selection_changed)
	
	import_plugin = ImportPlugin.new()
	add_import_plugin(import_plugin)
	
	# Add GodotHAPI project settings
	_add_project_settings()
	_add_logging_property_info()
	_apply_session_settings()

	_is_attached = true
	register_editor_module(HoudiniEditorMenu.new())
	register_editor_module(HoudiniInspectorModule.new())
	register_editor_module(HoudiniHandleGizmoModule.new())
	register_editor_module(HoudiniSyncModule.new())
	register_editor_module(HoudiniShelfToolsModule.new())


## Registers a modular editor extension (menu, Inspector plugin, 3D Gizmo, brush tool, dock tab).
func register_editor_module(module: HoudiniEditorModule) -> void:
	if module == null:
		return
	unregister_editor_module(module.get_module_id())
	_editor_modules.append(module)
	if _is_attached:
		module.attach(self, bottom_panel)


## Detaches and removes a registered editor module by ID.
func unregister_editor_module(module_id: String) -> void:
	for i in range(_editor_modules.size() - 1, -1, -1):
		if _editor_modules[i].get_module_id() == module_id:
			var module := _editor_modules[i]
			_editor_modules.remove_at(i)
			if _is_attached:
				module.detach(self, bottom_panel)


func get_editor_module_ids() -> PackedStringArray:
	var ids := PackedStringArray()
	for module in _editor_modules:
		ids.append(module.get_module_id())
	return ids


func _handles(object: Object) -> bool:
	for module in _editor_modules:
		if module.handles_object(object):
			return true
	return false


func _forward_3d_gui_input(viewport_camera: Camera3D, event: InputEvent) -> int:
	for module in _editor_modules:
		var result := module.forward_3d_gui_input(viewport_camera, event)
		if result != EditorPlugin.AFTER_GUI_INPUT_PASS:
			return result
	return EditorPlugin.AFTER_GUI_INPUT_PASS


## Prints whatever the scheduler thread logged since the last frame.
##
## Log entries are recorded from whichever thread produced them, but only the main
## thread may call into Godot, so the actual printing happens here.
func _process(_delta):
	var log := HoudiniLog.get_singleton()
	if log:
		log.flush()


func _exit_tree():
	# Clean-up of the plugin goes here.
	HoudiniLog.get_singleton().info("session", "Plugin exiting, cleaning up Houdini session...")

	_is_attached = false
	for i in range(_editor_modules.size() - 1, -1, -1):
		_editor_modules[i].detach(self, bottom_panel)
	_editor_modules.clear()

	# Stop any active Houdini session
	_cleanup_houdini_session()
	
	if editor_selection and editor_selection.selection_changed.is_connected(_on_selection_changed):
		editor_selection.selection_changed.disconnect(_on_selection_changed)
	
	remove_import_plugin(import_plugin)
	import_plugin = null
	
	# Remove bottom panel
	if bottom_panel:
		remove_control_from_bottom_panel(bottom_panel)
		bottom_panel.queue_free()
		bottom_panel = null
	
	HoudiniLog.get_singleton().info("session", "Plugin cleanup completed")


func _cleanup_houdini_session():
	if HoudiniEngine.get_singleton() and HoudiniEngine.get_singleton().is_session_active():
		var log := HoudiniLog.get_singleton()
		log.info("session", "Stopping active Houdini session...")
		if HoudiniEngine.get_singleton().stop_session():
			log.info("session", "Houdini session stopped successfully")
		else:
			log.warning("session", "Failed to stop Houdini session")


## Tells the panel what is selected, including when that is nothing.
##
## It used to be told only about nodes that opted in, so selecting anything else, or nothing,
## left it driving the node from before: that node's parameter widgets stayed on screen, and
## Recook still cooked it.
func _on_selection_changed():
	if not bottom_panel:
		return

	var selected_nodes = editor_selection.get_selected_nodes()
	var selected_node: Node = selected_nodes[0] if selected_nodes.size() > 0 else null
	if selected_node != null and not selected_node.has_method("houdini_use_bottom_panel"):
		selected_node = null
	if selected_node != null and not selected_node.houdini_use_bottom_panel():
		selected_node = null

	bottom_panel.set_selected_node(selected_node)
	for module in _editor_modules:
		module.on_selection_changed(selected_node)


func _add_project_settings():
	# Add Houdini installation path setting if it doesn't exist
	var setting_name = "godot_hapi/houdini_installation_path"
	if not ProjectSettings.has_setting(setting_name):
		ProjectSettings.set_setting(setting_name, _default_houdini_path())

		# Set up property info for better UI in project settings
		var property_info = {
			"name": setting_name,
			"type": TYPE_STRING,
			"hint": PROPERTY_HINT_GLOBAL_DIR,
			"hint_string": ""
		}
		ProjectSettings.add_property_info(property_info)

		# Save the project settings
		ProjectSettings.save()

	# The setting is stored in project.godot, so a project set up on another OS
	# carries that machine's path. Point it out instead of letting the session fail
	# with a path that cannot exist here.
	var configured_path = str(ProjectSettings.get_setting(setting_name, ""))
	if not configured_path.is_empty() and not DirAccess.dir_exists_absolute(configured_path):
		push_warning(
			"[GodotHAPI]: Houdini installation path '%s' does not exist. Set 'godot_hapi/houdini_installation_path' in Project Settings (%s expects something like '%s')."
			% [configured_path, OS.get_name(), _default_houdini_path()]
		)

	var settings_changed := false
	if not ProjectSettings.has_setting(SETTING_SHM_BUFFER_MB):
		ProjectSettings.set_setting(SETTING_SHM_BUFFER_MB, 500)
		ProjectSettings.add_property_info({
			"name": SETTING_SHM_BUFFER_MB,
			"type": TYPE_INT,
			"hint": PROPERTY_HINT_RANGE,
			"hint_string": "16,8192,16",
		})
		settings_changed = true
	if not ProjectSettings.has_setting(SETTING_SHM_RING_BUFFER):
		ProjectSettings.set_setting(SETTING_SHM_RING_BUFFER, true)
		ProjectSettings.add_property_info({
			"name": SETTING_SHM_RING_BUFFER,
			"type": TYPE_BOOL,
		})
		settings_changed = true
	if settings_changed:
		ProjectSettings.save()


func _apply_session_settings() -> void:
	var buf_mb := int(ProjectSettings.get_setting(SETTING_SHM_BUFFER_MB, 500))
	var ring := bool(ProjectSettings.get_setting(SETTING_SHM_RING_BUFFER, true))
	var sync := HoudiniSessionSync.new()
	sync.configure_shared_memory(buf_mb, ring)


## Gives the godot_hapi/logging/* settings proper editors in the Project Settings dialog.
## The settings themselves are registered by the extension, which reads them before
## the plugin is loaded.
func _add_logging_property_info():
	ProjectSettings.add_property_info({
		"name": SETTING_STORE_LEVEL,
		"type": TYPE_INT,
		"hint": PROPERTY_HINT_ENUM,
		"hint_string": LOG_LEVEL_NAMES,
	})
	ProjectSettings.add_property_info({
		"name": SETTING_OUTPUT_LEVEL,
		"type": TYPE_INT,
		"hint": PROPERTY_HINT_ENUM,
		"hint_string": LOG_LEVEL_NAMES,
	})
	ProjectSettings.add_property_info({
		"name": SETTING_LOG_PATH,
		"type": TYPE_STRING,
		"hint": PROPERTY_HINT_SAVE_FILE,
		"hint_string": "*.log",
	})
	ProjectSettings.add_property_info({
		"name": SETTING_MAX_LOG_FILES,
		"type": TYPE_INT,
		"hint": PROPERTY_HINT_RANGE,
		"hint_string": "0,100,1",
	})
	ProjectSettings.save()


## Stock install location of the Houdini version GodotHAPI is built against.
## Kept in sync with SConstruct's default_hfs and HoudiniPlatform::get_default_houdini_path().
func _default_houdini_path() -> String:
	match OS.get_name():
		"Linux":
			# The symlink SideFX maintains, so a new production build needs no change here.
			return "/opt/hfs22.0"
		"macOS":
			return "/Applications/Houdini/Houdini22.0.466/Frameworks/Houdini.framework/Versions/Current/Resources"
	return "C:/Program Files/Side Effects Software/Houdini 22.0.466"
