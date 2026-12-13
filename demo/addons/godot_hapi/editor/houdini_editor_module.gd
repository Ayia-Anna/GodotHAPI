@tool
class_name HoudiniEditorModule
extends RefCounted

## Base class for modular editor extensions managed by [code]godot_hapi.gd[/code].
##
## Allows editor-only features — top menu tools (P0.3), Inspector plugins (P0.2/P0.4),
## 3D Handle gizmos (P1.9), Editable Node viewport brushes (P2.13), PDG / NodeSync /
## Shelf Tools docks (P2/P3) — to plug into the EditorPlugin lifecycle cleanly without
## turning [code]godot_hapi.gd[/code] into a monolith.


## Stable unique identifier for this editor module.
func get_module_id() -> String:
	return get_class()


## Called when the EditorPlugin enters the tree (or immediately on late registration).
func attach(_plugin: EditorPlugin, _bottom_panel: Control) -> void:
	pass


## Called when the EditorPlugin exits the tree or the module is unregistered.
func detach(_plugin: EditorPlugin, _bottom_panel: Control) -> void:
	pass


## Called whenever the Godot editor selection changes (null if no GodotHAPI node is selected).
func on_selection_changed(_selected_node: Node) -> void:
	pass


## Return true if this module wants [method forward_3d_gui_input] events for [param object].
func handles_object(_object: Object) -> bool:
	return false


## Optional 3D viewport input hook (e.g. P2.13 Editable Node attribute painting).
## Return [constant EditorPlugin.AFTER_GUI_INPUT_PASS], [constant EditorPlugin.AFTER_GUI_INPUT_STOP],
## or [constant EditorPlugin.AFTER_GUI_INPUT_CUSTOM].
func forward_3d_gui_input(_viewport_camera: Camera3D, _event: InputEvent) -> int:
	return EditorPlugin.AFTER_GUI_INPUT_PASS
