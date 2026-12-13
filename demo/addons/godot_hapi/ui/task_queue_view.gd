@tool
class_name HoudiniTaskQueueView
extends RefCounted

## Renders the queued, active, and completed [HoudiniTask] lists inside the bottom panel.
##
## Extracted from [code]hda_tab.gd[/code] with dirty-checking so the panel only rebuilds
## task labels when scheduler state actually changes.

var _last_pending_count: int = -1
var _last_current_status: int = -1
var _last_history_size: int = -1


func refresh(queued_tasks_vbox: Control, finished_tasks_vbox: Control) -> void:
	if queued_tasks_vbox == null or finished_tasks_vbox == null:
		return

	var api := HoudiniEngine.get_singleton()
	if api == null:
		return

	var pending_count: int = api.get_task_pending_count()
	var current_task: HoudiniTask = api.get_current_task()
	var current_status: int = current_task.get_status() if current_task != null else -1
	var history: Array = api.get_completed_task_history()
	var history_size: int = history.size()

	if pending_count == _last_pending_count and current_status == _last_current_status and history_size == _last_history_size:
		return

	_last_pending_count = pending_count
	_last_current_status = current_status
	_last_history_size = history_size

	for child in queued_tasks_vbox.get_children():
		child.queue_free()
	for child in finished_tasks_vbox.get_children():
		child.queue_free()

	var pending: Array = api.get_pending_tasks()
	for i in range(pending.size() - 1, -1, -1):
		queued_tasks_vbox.add_child(create_task_label(pending[i], false))

	if current_task != null:
		queued_tasks_vbox.add_child(create_task_label(current_task, true))

	for i in range(history_size - 1, -1, -1):
		finished_tasks_vbox.add_child(create_task_label(history[i], false))


static func create_task_label(task: HoudiniTask, is_running: bool) -> Label:
	var label := Label.new()
	var text := task.get_description()
	var node_id := task.get_node_id()
	if node_id >= 0:
		text += "  (node: %d)" % node_id

	var status := task.get_status()
	if status == HoudiniTask.CANCELLED:
		text += " (cancelled)"
		label.add_theme_color_override("font_color", Color(0.75, 0.75, 0.75))
	elif status == HoudiniTask.FAILED:
		var err := task.get_error_message()
		if not err.is_empty():
			text += " - " + err
		label.add_theme_color_override("font_color", Color(1.0, 0.3, 0.3))
	elif status == HoudiniTask.COMPLETED:
		label.add_theme_color_override("font_color", Color(0.4, 0.8, 0.4))
	elif is_running:
		label.add_theme_color_override("font_color", Color(1.0, 0.8, 0.2))

	label.text = text
	return label
