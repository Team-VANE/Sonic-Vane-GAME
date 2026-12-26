@tool
extends Window

const Runner = preload("res://addons/ls5_export_manager/export_runner.gd")
const AssignmentDialog = preload("res://addons/ls5_export_manager/assignment_dialog.gd")
const BACKUPS: String = "res://LS5Engine3_CodexFiles/ExportCoverage"
const TABS: Array[String] = ["Presets", "Changes", "Warnings", "Errors", "Levels"]

## Summary of the last scan.
var _status: Label
## Next action or scan progress.
var _hint: Label
## Scan result categories.
var _tabs: TabBar
## Search field for the selected category.
var _filter: LineEdit
## Preset inventory and review rows.
var _list: Tree
## Selected row details and full paths.
var _details: TextEdit
## Scan mode selector.
var _mode: OptionButton
## Refreshes the change preview.
var _scan: Button
## Opens the write confirmation.
var _apply: Button
## Final confirmation before saving the preview.
var _confirm: ConfirmationDialog
## Opens the pack selector for the current row.
var _assign: Button
## Discards staged assignments without editing presets.
var _reset: Button
## Resource and destination picker.
var _assignment: AssignmentDialog
var _staged: Dictionary = {}
var _worker: Thread
var _preview: String
var _report: Dictionary = {}
var _files: Dictionary = {}
var _scale: float
var _saved: bool = false
var _summary: String = ""


func _ready() -> void:
	title = "Export Manager"
	visible = false
	transient = true
	exclusive = true
	_scale = EditorInterface.get_editor_scale()
	min_size = Vector2i(Vector2(650, 455) * _scale)
	close_requested.connect(hide)
	window_input.connect(_input_window)
	set_process(false)
	var margin: MarginContainer = MarginContainer.new()
	add_child(margin)
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for edge: String in ["top", "bottom", "left", "right"]:
		margin.add_theme_constant_override("margin_" + edge, roundi(18 * _scale))
	var body: VBoxContainer = VBoxContainer.new()
	margin.add_child(body)
	body.add_theme_constant_override("separation", roundi(10 * _scale))
	var header: HBoxContainer = HBoxContainer.new()
	body.add_child(header)
	_status = Label.new()
	header.add_child(_status)
	_status.add_theme_font_size_override("font_size", roundi(21 * _scale))
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_mode = OptionButton.new()
	header.add_child(_mode)
	_mode.add_item("Quick scan")
	_mode.add_item("Full scan")
	_mode.tooltip_text = "Quick checks export lists and startup files. Full also follows Godot dependencies and finds loose assets."
	_mode.item_selected.connect(func(_index: int) -> void: _start())
	_scan = _button(header, "Scan again", "Reload", _start)
	_hint = Label.new()
	body.add_child(_hint)
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_tabs = TabBar.new()
	body.add_child(_tabs)
	for label: String in TABS:
		_tabs.add_tab(label)
	_tabs.tab_changed.connect(_switch_tab)
	_filter = LineEdit.new()
	_filter.placeholder_text = "Search by preset, file or folder"
	_filter.clear_button_enabled = true
	_filter.text_changed.connect(func(_query: String) -> void: _refresh())
	var search: HBoxContainer = HBoxContainer.new()
	body.add_child(search)
	_filter.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	search.add_child(_filter)
	_reset = _button(search, "Clear staged", "Undo", _clear_assignments)
	_reset.hide()
	_assign = _button(search, "Assign to Pack…", "Add", _assign_selected)
	_assign.tooltip_text = "Assign a warning, a level with its linked files, or another project resource."
	_assignment = AssignmentDialog.new()
	add_child(_assignment)
	_assignment.staged.connect(_stage)
	_list = Tree.new()
	body.add_child(_list)
	_list.hide_root = true
	_list.select_mode = Tree.SELECT_ROW
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list.set_column_titles_visible(true)
	_list.item_selected.connect(_show_details)
	_list.item_activated.connect(_assign_selected)
	_details = TextEdit.new()
	body.add_child(_details)
	_details.editable = false
	_details.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_details.custom_minimum_size.y = 105 * _scale
	var actions: HBoxContainer = HBoxContainer.new()
	body.add_child(actions)
	_button(actions, "Backups", "Folder", _backups).tooltip_text = "Open the folder containing saved export lists and startup manifests."
	_button(actions, "Instructions", "Help", _guide)
	actions.add_spacer(false)
	_button(actions, "Close", "", hide)
	_apply = _button(actions, "Apply changes…", "Save", _review)
	_confirm = ConfirmationDialog.new()
	_confirm.title = "Save export changes?"
	_confirm.ok_button_text = "Back up and apply"
	_confirm.confirmed.connect(_start.bind(true))
	add_child(_confirm)


func _button(parent: Control, label: String, icon_name: String, action: Callable) -> Button:
	var button: Button = Button.new()
	button.text = label
	if icon_name and parent.has_theme_icon(icon_name, "EditorIcons"):
		button.icon = parent.get_theme_icon(icon_name, "EditorIcons")
	button.pressed.connect(action)
	parent.add_child(button)
	return button


func _input_window(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		if _filter.text:
			_filter.clear()
			_refresh()
		else:
			hide()
		set_input_as_handled()


func open_manager() -> void:
	popup_centered_clamped(Vector2i(Vector2(905, 620) * _scale), 0.92)
	if not _worker:
		_start()


func _backups() -> void:
	var path: String = ProjectSettings.globalize_path(BACKUPS)
	DirAccess.make_dir_recursive_absolute(path)
	OS.shell_show_in_file_manager(path, false)


func _guide() -> void:
	OS.shell_open(ProjectSettings.globalize_path("res://.github/scripts/EXPORT_LISTS.md"))


func _start(apply: bool = false) -> void:
	if _worker:
		return
	if not apply:
		_discard_preview()
		_preview = EditorInterface.get_editor_paths().get_cache_dir().path_join("vane-export-%d-%d.json" % [OS.get_process_id(), Time.get_ticks_usec()])
	_status.text = "Saving changes…" if apply else "Checking exports…"
	_hint.text = "Rechecking the preview and backing up both files." if apply else "Scanning the project in the background. No export files will be changed."
	_status.remove_theme_color_override("font_color")
	_apply.disabled = true
	_assign.disabled = true
	_reset.disabled = true
	_scan.disabled = true
	_mode.disabled = true
	_report.clear()
	_files.clear()
	for i: int in TABS.size():
		_tabs.set_tab_title(i, TABS[i])
	_refresh()
	_worker = Thread.new()
	if _worker.start(Runner.run.bind(_preview, _mode.selected == 1, apply, _staged.duplicate())):
		_worker = null
		_finish({"error": "Unable to start the background scan."})
	else:
		set_process(true)


func _process(_delta: float) -> void:
	if _worker.is_alive():
		return
	set_process(false)
	var result: Dictionary = _worker.wait_to_finish()
	_worker = null
	_finish(result)


func _finish(result: Dictionary) -> void:
	_scan.disabled = false
	_mode.disabled = false
	if result.has("saved"):
		_staged.clear()
		_saved = true
		_start()
		return
	if result.has("error"):
		_report = {"errors": [result.error], "warnings": [], "additions": [], "selections": {}}
	else:
		_report = result.report
		_read_inventory()
	_assign.disabled = not _report.has("destinations")
	_reset.disabled = false
	_reset.visible = not _staged.is_empty()
	_reset.text = "Clear staged (%d)" % _staged.size()
	var errors: int = _report.errors.size()
	var warnings: int = _report.warnings.size()
	var changes: int = _changes()
	var counts: Array[int] = [_report.selections.size(), changes, warnings, errors, _report.get("levels", {}).size()]
	for i: int in TABS.size():
		_tabs.set_tab_title(i, "%s (%d)" % [TABS[i], counts[i]])
	_apply.disabled = errors > 0 or not changes
	_apply.tooltip_text = "Review blocking errors first." if errors else ("Review proposed edits before saving." if changes else "There are no pending edits.")
	var page: int = 0
	var tone: String = "success_color"
	if errors:
		page = 3
		tone = "error_color"
		_status.text = "Export check failed"
		_hint.text = "Select an error for details. Fix the problem and scan again."
	elif changes:
		page = 1
		tone = "warning_color"
		_status.text = "Changes required"
		_hint.text = "Review the suggested updates. Apply them before starting a build."
	elif warnings:
		page = 2
		tone = "warning_color"
		_status.text = "Ready with warnings"
		_hint.text = "Select a loose file and choose Assign to Pack if it belongs in the game. Warnings do not block builds."
	else:
		_status.text = "Export lists up to date"
		_hint.text = "Select a preset to browse its files. Search for a file to see which presets include it."
	if _saved and not errors:
		_hint.text = "Changes saved. Restart Godot before using its built-in Export dialog so it reloads the updated presets."
	_summary = _hint.text
	_saved = false
	_status.add_theme_color_override("font_color", EditorInterface.get_base_control().get_theme_color(tone, "Editor"))
	_tabs.current_tab = page
	_switch_tab(page)
	if visible:
		_tabs.grab_focus()


func _read_inventory() -> void:
	var config: ConfigFile = ConfigFile.new()
	if config.load("res://export_presets.cfg") != OK:
		return
	for section: String in config.get_sections():
		if not config.has_section_key(section, "export_files"):
			continue
		var paths: PackedStringArray = config.get_value(section, "export_files")
		var raw: String = config.get_value(section, "include_filter", "")
		for path: String in raw.split(",", false):
			if not paths.has(path):
				paths.append(path)
		paths.sort()
		_files[config.get_value(section, "name")] = paths


func _changes() -> int:
	return _report.additions.size() + int(_report.get("refresh_manifest", false))


func _switch_tab(page: int) -> void:
	if _report:
		_hint.text = "Select a level to check its linked files. Use Assign to Pack to include the level or choose another asset." if page == 4 else _summary
	_filter.clear()
	_refresh()


func _reason(reason: String) -> String:
	match reason:
		"manual assignment": return "Assigned manually"
		"desktop parity": return "Match desktop platforms"
		"required ownership": return "Required by pack rules"
		"folder ownership": return "Matches folder rule"
		"runtime sequence": return "Missing frame"
		"startup": return "Needed at startup"
		"level document": return "Level information"
	return reason


func _refresh() -> void:
	_list.clear()
	_details.text = ""
	if not _report:
		return
	var page: int = _tabs.current_tab
	var headers: Array = [["Preset", "Listed files", "Pending edits"], ["File", "Destination", "Reason"], ["Review suggested"], ["Action required"], ["Level", "Document", "Level pack"]][page]
	_list.columns = headers.size()
	for i: int in headers.size():
		_list.set_column_title(i, headers[i])
		_list.set_column_expand_ratio(i, 2 if i == 0 else 1)
	var root: TreeItem = _list.create_item()
	match page:
		0:
			for preset: String in _report.selections:
				var count: int = 0
				for edit: Dictionary in _report.additions:
					if edit.preset == preset:
						count += 1
				var total: int = _report.selections[preset]
				var paths: PackedStringArray = _files.get(preset, PackedStringArray())
				var detail: String = "%s · %d listed files" % [preset, total]
				if _filter.text and preset.findn(_filter.text) < 0:
					var matching: PackedStringArray = []
					for path: String in paths:
						if path.findn(_filter.text) >= 0:
							matching.append(path)
					if not matching:
						continue
					paths = matching
					detail = "%s · %d matching files" % [preset, paths.size()]
				_row(root, [preset, str(total), str(count) if count else "—"], detail + "\n" + "\n".join(paths), {"suggested": [preset]})
		1:
			if _report.get("refresh_manifest", false):
				_row(root, ["Startup manifest", "Desktop", "Refresh"], "Update the list of files needed before the game loads its content packs.")
			for edit: Dictionary in _report.additions:
				_row(root, [edit.path.get_file(), edit.preset, _reason(edit.reason)], "%s\nAdd to %s · %s" % [edit.path, edit.preset, _reason(edit.reason)], {"path": edit.path, "suggested": [edit.preset]})
		2, 3:
			for message: String in (_report.errors if page == 3 else _report.warnings):
				var issue: Dictionary = _report.get("issues", {}).get(message, {})
				_row(root, [message.get_slice("\n", 0)], message, issue)
		4:
			for path: String in _report.get("levels", {}):
				var level: Dictionary = _report.levels[path]
				var owner: String = ", ".join(level.owners) if level.owners else "Unassigned"
				if level.desktop:
					owner = "Desktop"
				if _report.assignments.has(path):
					owner = _report.assignments[path] + " (staged)"
				var detail: String = path + "\n" + level.scene
				if level.placement:
					detail += "\n" + level.placement
				_row(root, [level.title, path.get_file(), owner], detail, {"path": path})
	if root.get_first_child():
		root.get_first_child().select(0)
		_show_details()
	else:
		_details.text = "No matches. Try a shorter search." if _filter.text else "No items in this category."


func _row(root: TreeItem, cells: Array, detail: String, selection: Dictionary = {}) -> void:
	if _filter.text and (" ".join(cells) + detail).findn(_filter.text) < 0:
		return
	var row: TreeItem = root.create_child()
	row.set_metadata(0, detail)
	row.set_meta(&"selection", selection)
	for i: int in cells.size():
		row.set_text(i, cells[i])
		if _tabs.current_tab == 0 and i > 0:
			row.set_text_alignment(i, HORIZONTAL_ALIGNMENT_CENTER)
		row.set_tooltip_text(i, detail.get_slice("\n", 0))
		row.set_text_overrun_behavior(i, TextServer.OVERRUN_TRIM_ELLIPSIS)


func _show_details() -> void:
	var selected: TreeItem = _list.get_selected()
	if selected:
		_details.text = selected.get_metadata(0)
		_details.scroll_vertical = 0


func _assign_selected() -> void:
	if _assign.disabled:
		return
	var row: TreeItem = _list.get_selected()
	var selection: Dictionary = row.get_meta(&"selection") if row else {}
	_assignment.show_for(_report, _files, selection.get("path", ""), selection.get("suggested", []))


func _stage(path: String, destination: String) -> void:
	_staged[path] = destination
	_start()


func _clear_assignments() -> void:
	_staged.clear()
	_start()


func _review() -> void:
	_tabs.current_tab = 1
	_switch_tab(1)
	_confirm.dialog_text = "Apply all %d pending edits?\n\nThe current lists and startup manifest will be backed up first.\nExisting assignments will be kept. No game build will start." % _changes()
	_confirm.popup_centered()


func _discard_preview() -> void:
	if _preview and FileAccess.file_exists(_preview):
		DirAccess.remove_absolute(_preview)


func _exit_tree() -> void:
	if _worker:
		_worker.wait_to_finish()
	_discard_preview()
