@tool
class_name HoudiniFolderListParmUI
extends VBoxContainer

## Container control for HAPI_PARMTYPE_FOLDERLIST (TabContainer) and
## HAPI_PARMTYPE_FOLDERLIST_RADIO (OptionButton + active page).

signal value_changed(param_name: String, value: Variant)

const PARM_TYPE_FOLDERLIST_RADIO := 12

var param: Dictionary = {}
var is_radio: bool = false
var tab_container: TabContainer
var radio_selector: OptionButton
var radio_pages: Array[VBoxContainer] = []
var _initializing: bool = true


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL


func setup(_param: Dictionary) -> void:
	_initializing = true
	param = _param.duplicate(true)
	visible = bool(param.get("visible", true))
	is_radio = int(param.get("type", 11)) == PARM_TYPE_FOLDERLIST_RADIO

	for child in get_children():
		remove_child(child)
		child.queue_free()
	radio_pages.clear()
	tab_container = null
	radio_selector = null

	if is_radio:
		var header := HBoxContainer.new()
		header.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var lbl := Label.new()
		lbl.text = str(param.get("label", param.get("name", "Mode")))
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lbl.visible = not bool(param.get("label_none", false))
		header.add_child(lbl)

		radio_selector = OptionButton.new()
		radio_selector.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		radio_selector.disabled = bool(param.get("disabled", false))
		radio_selector.item_selected.connect(_on_radio_selected)
		header.add_child(radio_selector)
		add_child(header)
	else:
		tab_container = TabContainer.new()
		tab_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tab_container.tab_changed.connect(_on_tab_changed)
		add_child(tab_container)
	# Stay in _initializing until select_initial_page() runs after all pages are added,
	# so TabContainer's automatic tab_changed(0) on first child does not overwrite param["values"].


## Adds a folder page and returns the [VBoxContainer] child parameters should be placed into.
func add_folder_page(folder_label: String) -> VBoxContainer:
	var page := VBoxContainer.new()
	page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var clean_label := folder_label if not folder_label.is_empty() else "Tab"

	if is_radio:
		radio_selector.add_item(clean_label, radio_pages.size())
		page.visible = radio_pages.is_empty()
		add_child(page)
		radio_pages.append(page)
	else:
		page.name = clean_label
		tab_container.add_child(page)
		tab_container.set_tab_title(tab_container.get_tab_count() - 1, clean_label)
	return page


## Selects the active tab / radio page after all pages have been populated.
func select_initial_page() -> void:
	_initializing = true
	var vals: Array = param.get("values", [0])
	var active := int(vals[0]) if not vals.is_empty() else 0
	if is_radio and radio_selector != null and not radio_pages.is_empty():
		var idx := clampi(active, 0, radio_pages.size() - 1)
		radio_selector.select(idx)
		for i in range(radio_pages.size()):
			radio_pages[i].visible = (i == idx)
	elif tab_container != null and tab_container.get_tab_count() > 0:
		tab_container.current_tab = clampi(active, 0, tab_container.get_tab_count() - 1)
	_initializing = false


func _on_tab_changed(tab_idx: int) -> void:
	if _initializing:
		return
	param["values"] = [tab_idx]
	value_changed.emit(str(param.get("name", "")), tab_idx)


func _on_radio_selected(index: int) -> void:
	for i in range(radio_pages.size()):
		radio_pages[i].visible = (i == index)
	if _initializing:
		return
	param["values"] = [index]
	value_changed.emit(str(param.get("name", "")), index)
