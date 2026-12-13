## GodotHAPI session control provides UI for starting/stopping GodotHAPI sessions, monitoring connection
## status, and displaying session logs.
##
## The log view reads [HoudiniLog]'s in-memory buffer on a timer and appends only what
## arrived since the last tick, so a chatty cook costs a handful of appends per
## second instead of one full-document rebuild per message.
@tool
extends Control

signal selected_houdini_node_changed(node: Node)

## How often the log view picks up new entries.
const LOG_POLL_INTERVAL := 0.25

## Lines kept in the view. Older ones are dropped; the full buffer is still in
## HoudiniLog and lands in the log file when file logging is on.
const MAX_VISIBLE_LINES := 500

## Colour per level, keyed by HoudiniLog.LEVEL_* value (TRACE 0 ... ERROR 4).
## Spelled numerically because a const cannot reference another class's constants.
const LEVEL_COLORS := {
	0: "808080", # TRACE
	1: "8fbcbb", # DEBUG
	2: "d8dee9", # INFO
	3: "ebcb8b", # WARNING
	4: "bf616a", # ERROR
}

const ALL_CATEGORIES := "All categories"

@onready var start_button: Button = %Session/%ButtonStartSession
@onready var stop_button: Button = %Session/%ButtonStopSession
@onready var connection_type: OptionButton = %Session/%ConnectionType
@onready var connection_data: TextEdit = %Session/%ConnectionData
@onready var session_sync_status: RichTextLabel = %Session/%SessionSyncStatusLabel
@onready var logs: RichTextLabel = %Session/%Logs
@onready var log_toolbar: HBoxContainer = %Session/%LogToolbar
@onready var tab_container: TabContainer = $TabContainer
@onready var library_control: Control = $TabContainer/Library

var _dynamic_tabs: Dictionary = {} # title: String -> Control
var _session_sync: HoudiniSessionSync = HoudiniSessionSync.new()

var _shm_size_spin: SpinBox
var _shm_ring_check: CheckBox
var _cook_houdini_time_check: CheckBox
var _sync_viewport_check: CheckBox
var _save_hip_button: Button
var _open_houdini_button: Button
var _launch_sync_button: Button
var _syncing_options: bool = false

var _log_cursor: int = 0
var _visible_lines: int = 0
var _level_filter: OptionButton
var _category_filter: OptionButton
var _known_categories: PackedStringArray


## Initialize the control and set up connections
func _ready():
	# Item IDs carry the API values independently of the display order.
	connection_type.clear()
	connection_type.add_item("Shared Memory", HoudiniEngine.SESSION_IN_PROCESS)
	connection_type.add_item("Named Pipe", HoudiniEngine.SESSION_NAMED_PIPE)
	connection_type.add_item("TCP Port", HoudiniEngine.SESSION_TCP_SOCKET)
	connection_type.select(connection_type.get_item_index(HoudiniEngine.SESSION_NAMED_PIPE))
	start_button.pressed.connect(_on_start_session_button_pressed)
	stop_button.pressed.connect(_on_stop_session_button_pressed)
	_build_session_sync_controls()
	_build_log_toolbar()
	# Defer log capture setup to ensure the HoudiniLog singleton is fully initialized
	call_deferred("_setup_log_capture")


func _notification(what):
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_EXIT_TREE:
		# Emergency cleanup when control is being destroyed
		if HoudiniEngine.get_singleton() and HoudiniEngine.get_singleton().is_session_active():
			HoudiniLog.get_singleton().info("session", "Control cleanup - stopping active session")
			HoudiniEngine.get_singleton().stop_session()


## Tells the HDA tab which node is selected, or null when none is.
func set_selected_node(node: Node):
	selected_houdini_node_changed.emit(node)


# ─────────────────────────────────────────────
# Dynamic tab extension API (PDG, NodeSync, Shelf Tools, etc.)
# ─────────────────────────────────────────────

## Registers a dynamic tab inside the GodotHAPI bottom panel without modifying [code]godot_hapi_control.tscn[/code].
## Replaces any existing dynamic tab with the same [param title].
func register_tab(title: String, control: Control) -> bool:
	if title.is_empty() or control == null or tab_container == null:
		return false
	unregister_tab(title)
	control.name = title
	tab_container.add_child(control)
	_dynamic_tabs[title] = control
	return true


## Unregisters and frees a dynamically registered tab by [param title].
func unregister_tab(title: String) -> void:
	if not _dynamic_tabs.has(title):
		return
	var existing: Control = _dynamic_tabs[title]
	_dynamic_tabs.erase(title)
	if is_instance_valid(existing):
		if existing.get_parent() != null:
			existing.get_parent().remove_child(existing)
		existing.queue_free()


## Returns a tab Control by [param title] (checks both built-in and dynamic tabs).
func get_tab(title: String) -> Control:
	if _dynamic_tabs.has(title) and is_instance_valid(_dynamic_tabs[title]):
		return _dynamic_tabs[title]
	if tab_container != null:
		return tab_container.get_node_or_null(title) as Control
	return null


## Returns all tab titles currently present in the bottom panel.
func get_tab_titles() -> PackedStringArray:
	var titles := PackedStringArray()
	if tab_container == null:
		return titles
	for i in range(tab_container.get_tab_count()):
		titles.append(tab_container.get_tab_title(i))
	return titles


# ─────────────────────────────────────────────
# Session
# ─────────────────────────────────────────────

## Handle start session button press - stops current session and starts new one
func _on_start_session_button_pressed():
	var connection_type_id = connection_type.selected
	var session_type = connection_type.get_selected_id()
	var connection_data_text = connection_data.text
	var log := HoudiniLog.get_singleton()

	log.info("session", "Starting session (type: %s, data: %s)" % [connection_type.get_item_text(connection_type_id), connection_data_text])

	await get_tree().process_frame
	var stop_success = HoudiniEngine.get_singleton().stop_session()
	log.debug("session", "Stopped previous session: " + ("success" if stop_success else "nothing to stop"))

	await get_tree().process_frame

	if _shm_size_spin != null and _shm_ring_check != null:
		_session_sync.configure_shared_memory(int(_shm_size_spin.value), _shm_ring_check.button_pressed)

	if HoudiniEngine.get_singleton().start_session(session_type, connection_data_text):
		log.info("session", "Session started successfully.")
		_set_session_status_connected()
	else:
		log.error("session", "Session failed to start.")
		_set_session_status_disconnected()


## Handle stop session button press
func _on_stop_session_button_pressed():
	var log := HoudiniLog.get_singleton()
	if HoudiniEngine.get_singleton().stop_session():
		log.info("session", "Session stopped.")
	else:
		log.error("session", "Failed to stop session.")
	_set_session_status_disconnected()


## Update session status based on actual HoudiniEngine session state.
##
## Only called on session start/stop and when the panel opens: it asks Houdini
## whether the session is alive, which is a round trip and must not be done per
## log line.
func _update_session_status():
	if HoudiniEngine.get_singleton().is_session_active():
		_set_session_status_connected()
	else:
		_set_session_status_disconnected()


## Set session status indicator to connected (green)
func _set_session_status_connected():
	var st := _session_sync.get_session_status()
	var mode_tag := "Owned" if bool(st.get("owns_server", false)) else "SessionSync"
	var lic := str(st.get("license", ""))
	session_sync_status.text = "Connected (%s%s)" % [mode_tag, (" | " + lic) if not lic.is_empty() and lic != "None" else ""]
	session_sync_status.add_theme_color_override("default_color", Color.GREEN)
	_set_session_tools_enabled(true)
	_refresh_session_sync_info()
	# Refresh library control when session becomes active
	if library_control and library_control.has_method("refresh_all"):
		library_control.refresh_all()


## Set session status indicator to disconnected (red)
func _set_session_status_disconnected():
	session_sync_status.text = "Session is not connected"
	session_sync_status.add_theme_color_override("default_color", Color.RED)
	_set_session_tools_enabled(false)
	# Clear library control when session becomes inactive
	if library_control and library_control.has_method("refresh_all"):
		library_control.refresh_all()


func _build_session_sync_controls() -> void:
	var host := stop_button.get_parent()
	if host == null:
		return

	var tools_box := VBoxContainer.new()
	tools_box.name = "SessionSyncTools"

	var debug_row := HBoxContainer.new()
	_save_hip_button = _make_toolbar_button("Save HIP...", _on_save_hip_pressed)
	_save_hip_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_open_houdini_button = _make_toolbar_button("Open in Houdini", _on_open_in_houdini_pressed)
	_open_houdini_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_launch_sync_button = _make_toolbar_button("Launch Session Sync", _on_launch_session_sync_pressed)
	_launch_sync_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	debug_row.add_child(_save_hip_button)
	debug_row.add_child(_open_houdini_button)
	debug_row.add_child(_launch_sync_button)
	tools_box.add_child(debug_row)

	var shm_row := HBoxContainer.new()
	var shm_label := Label.new()
	shm_label.text = "SHM (MB):"
	_shm_size_spin = SpinBox.new()
	_shm_size_spin.min_value = 16
	_shm_size_spin.max_value = 8192
	_shm_size_spin.step = 16
	_shm_size_spin.value = int(ProjectSettings.get_setting("godot_hapi/session/shared_memory_buffer_size_mb", 500))
	_shm_size_spin.tooltip_text = "Shared Memory transfer buffer size in MB"
	_shm_size_spin.value_changed.connect(func(_v: float) -> void: _apply_shm_options())

	_shm_ring_check = CheckBox.new()
	_shm_ring_check.text = "Ring Buffer"
	_shm_ring_check.button_pressed = bool(ProjectSettings.get_setting("godot_hapi/session/shared_memory_ring_buffer", true))
	_shm_ring_check.tooltip_text = "Use cyclic ring buffer (unlimited payload size) instead of fixed-length buffer"
	_shm_ring_check.toggled.connect(func(_on: bool) -> void: _apply_shm_options())

	shm_row.add_child(shm_label)
	shm_row.add_child(_shm_size_spin)
	shm_row.add_child(_shm_ring_check)
	tools_box.add_child(shm_row)

	var sync_row := HBoxContainer.new()
	_cook_houdini_time_check = CheckBox.new()
	_cook_houdini_time_check.text = "Use Houdini Time"
	_cook_houdini_time_check.toggled.connect(func(_on: bool) -> void: _push_session_sync_info())

	_sync_viewport_check = CheckBox.new()
	_sync_viewport_check.text = "Sync Viewport"
	_sync_viewport_check.toggled.connect(func(_on: bool) -> void: _push_session_sync_info())

	sync_row.add_child(_cook_houdini_time_check)
	sync_row.add_child(_sync_viewport_check)
	tools_box.add_child(sync_row)

	host.add_child(tools_box)
	_apply_shm_options()
	_set_session_tools_enabled(false)


func _set_session_tools_enabled(active: bool) -> void:
	if _save_hip_button:
		_save_hip_button.disabled = not active
	if _open_houdini_button:
		_open_houdini_button.disabled = not active
	if _cook_houdini_time_check:
		_cook_houdini_time_check.disabled = not active
	if _sync_viewport_check:
		_sync_viewport_check.disabled = not active


func _apply_shm_options() -> void:
	if _shm_size_spin == null or _shm_ring_check == null:
		return
	_session_sync.configure_shared_memory(int(_shm_size_spin.value), _shm_ring_check.button_pressed)


func _refresh_session_sync_info() -> void:
	if not HoudiniEngine.get_singleton().is_session_active():
		return
	var info = await HoudiniNodeUtil.await_task(self, _session_sync.get_session_sync_info())
	if info is Dictionary and bool(info.get("ok", false)):
		_syncing_options = true
		if _cook_houdini_time_check:
			_cook_houdini_time_check.button_pressed = bool(info.get("cook_using_houdini_time", false))
		if _sync_viewport_check:
			_sync_viewport_check.button_pressed = bool(info.get("sync_viewport", false))
		_syncing_options = false


func _push_session_sync_info() -> void:
	if _syncing_options or not HoudiniEngine.get_singleton().is_session_active():
		return
	await HoudiniNodeUtil.await_task(
		self,
		_session_sync.set_session_sync_info(
			_cook_houdini_time_check.button_pressed,
			_sync_viewport_check.button_pressed,
		)
	)


func _on_save_hip_pressed() -> void:
	var ext := _session_sync.get_recommended_hip_extension()
	var dlg := FileDialog.new()
	dlg.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	dlg.access = FileDialog.ACCESS_FILESYSTEM
	dlg.title = "Save Houdini Debug Scene"
	dlg.current_file = "houdini_scene" + ext
	dlg.add_filter("*.hip, *.hiplc, *.hipnc ; Houdini Scene Files")
	dlg.file_selected.connect(func(path: String) -> void:
		await HoudiniNodeUtil.await_task(self, _session_sync.save_hip_file(path, false))
		dlg.queue_free()
	)
	dlg.canceled.connect(dlg.queue_free)
	add_child(dlg)
	dlg.popup_centered_ratio(0.6)


func _on_open_in_houdini_pressed() -> void:
	var exe := _session_sync.find_houdini_executable()
	if exe.is_empty():
		HoudiniLog.get_singleton().error("session", "Could not locate Houdini executable.")
		return
	var hip_path := _session_sync.get_temp_hip_path("houdini_open")
	var ok = await HoudiniNodeUtil.await_task(self, _session_sync.save_hip_file(hip_path, false))
	if bool(ok):
		OS.create_process(exe, PackedStringArray([hip_path]))


func _on_launch_session_sync_pressed() -> void:
	var exe := _session_sync.find_houdini_executable()
	if exe.is_empty():
		HoudiniLog.get_singleton().error("session", "Could not locate Houdini executable for Session Sync.")
		return
	var stype := connection_type.get_selected_id()
	var cdata := connection_data.text.strip_edges()
	_apply_shm_options()
	if HoudiniEngine.get_singleton().is_session_active():
		HoudiniEngine.get_singleton().stop_session()
		_set_session_status_disconnected()
	var args := _session_sync.build_session_sync_args(stype, cdata)
	var pid := OS.create_process(exe, args)
	if pid <= 0:
		HoudiniLog.get_singleton().error("session", "Failed to launch Houdini Session Sync: " + exe)
		return
	HoudiniLog.get_singleton().info("session", "Launched Houdini Session Sync (PID %d): %s" % [pid, " ".join(args)])
	for _i in range(25):
		await get_tree().create_timer(0.6).timeout
		if HoudiniEngine.get_singleton().start_session(stype, cdata):
			await HoudiniNodeUtil.await_task(self, _session_sync.set_session_sync_enabled(true))
			_set_session_status_connected()
			return
	HoudiniLog.get_singleton().warning("session", "Session Sync launched; click Start Session once Houdini finishes loading.")


# ─────────────────────────────────────────────
# Log view
# ─────────────────────────────────────────────

## Builds the filter and action controls above the log view.
func _build_log_toolbar() -> void:
	_level_filter = OptionButton.new()
	_level_filter.tooltip_text = "Lowest level shown in this view"
	for level in [HoudiniLog.LEVEL_TRACE, HoudiniLog.LEVEL_DEBUG, HoudiniLog.LEVEL_INFO, HoudiniLog.LEVEL_WARNING, HoudiniLog.LEVEL_ERROR]:
		_level_filter.add_item(HoudiniLog.level_name(level), level)
	_level_filter.select(_level_filter.get_item_index(HoudiniLog.LEVEL_DEBUG))
	_level_filter.item_selected.connect(func(_index): _rebuild_log_view())
	log_toolbar.add_child(_level_filter)

	_category_filter = OptionButton.new()
	_category_filter.tooltip_text = "Subsystem shown in this view"
	_category_filter.add_item(ALL_CATEGORIES)
	_category_filter.item_selected.connect(func(_index): _rebuild_log_view())
	log_toolbar.add_child(_category_filter)

	log_toolbar.add_child(_make_toolbar_button("Clear", _on_clear_log_pressed))
	log_toolbar.add_child(_make_toolbar_button("Save log...", _on_save_log_pressed))


func _make_toolbar_button(text: String, handler: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.pressed.connect(handler)
	return button


## Start polling the log buffer and sync the session status once.
func _setup_log_capture():
	var timer := Timer.new()
	timer.wait_time = LOG_POLL_INTERVAL
	timer.timeout.connect(_poll_log)
	add_child(timer)
	timer.start()

	_rebuild_log_view()
	_update_session_status()


## Appends whatever has been logged since the last tick.
func _poll_log() -> void:
	var log := HoudiniLog.get_singleton()
	if log == null:
		return

	# Entries logged from the scheduler thread are only printed to the Godot output
	# on the main thread, so give the logger a chance to do that here as well.
	log.flush()

	var entries: Array = log.get_entries_since(_log_cursor, _selected_level())
	_log_cursor = log.get_cursor()
	if entries.is_empty():
		return

	for entry in entries:
		_append_entry(entry)
	_trim_log_view()
	_refresh_category_filter()


## Re-reads the whole buffer, for when a filter changes.
func _rebuild_log_view() -> void:
	var log := HoudiniLog.get_singleton()
	if log == null:
		return

	logs.clear()
	_visible_lines = 0
	for entry in log.get_entries_since(0, _selected_level()):
		_append_entry(entry)
	_log_cursor = log.get_cursor()
	_trim_log_view()
	_refresh_category_filter()


func _append_entry(entry: Dictionary) -> void:
	var category := str(entry["category"])
	var selected_category := _selected_category()
	if selected_category != ALL_CATEGORIES and category != selected_category:
		return

	var color: String = LEVEL_COLORS.get(int(entry["level"]), "d8dee9")
	logs.append_text(
		"[color=#707070]%s[/color] [color=#%s]%-7s[/color] [color=#707070]%s[/color]  %s\n"
		% [entry["time"], color, entry["level_name"], category, str(entry["message"]).replace("[", "[lb]")]
	)
	_visible_lines += 1


## Drops the oldest lines once the view grows past its cap.
func _trim_log_view() -> void:
	while _visible_lines > MAX_VISIBLE_LINES:
		logs.remove_paragraph(0)
		_visible_lines -= 1


func _selected_level() -> int:
	if _level_filter == null:
		return HoudiniLog.LEVEL_DEBUG
	return _level_filter.get_item_id(_level_filter.selected)


func _selected_category() -> String:
	if _category_filter == null or _category_filter.selected < 0:
		return ALL_CATEGORIES
	return _category_filter.get_item_text(_category_filter.selected)


## Adds newly seen categories to the filter, keeping the current selection.
func _refresh_category_filter() -> void:
	var categories := HoudiniLog.get_singleton().get_categories()
	if categories == _known_categories:
		return
	_known_categories = categories

	var selected := _selected_category()
	_category_filter.clear()
	_category_filter.add_item(ALL_CATEGORIES)
	for category in categories:
		_category_filter.add_item(category)

	for i in range(_category_filter.item_count):
		if _category_filter.get_item_text(i) == selected:
			_category_filter.select(i)
			return
	_category_filter.select(0)


func _on_clear_log_pressed() -> void:
	HoudiniLog.get_singleton().clear()
	logs.clear()
	_visible_lines = 0
	_log_cursor = HoudiniLog.get_singleton().get_cursor()


func _on_save_log_pressed() -> void:
	var dialog := FileDialog.new()
	dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.current_file = "houdini_session.log"
	dialog.add_filter("*.log ; Log files")
	dialog.add_filter("*.txt ; Text files")
	dialog.file_selected.connect(_on_save_log_path_selected)
	dialog.close_requested.connect(dialog.queue_free)
	add_child(dialog)
	dialog.popup_centered_ratio(0.6)


func _on_save_log_path_selected(path: String) -> void:
	var log := HoudiniLog.get_singleton()
	if log.save_to_file(path):
		log.info("session", "Saved session log to " + path)
	else:
		log.error("session", "Could not write session log to " + path)
