@tool
extends ConfirmationDialog

signal staged(path: String, destination: String)

## Resource path and linked level files.
var _paths: Label
## Target preset for the pending addition.
var _packs: OptionButton
## Existing assignments and validation feedback.
var _note: Label
## Project resource selector.
var _picker: FileDialog
var _report: Dictionary
var _files: Dictionary
var _path: String
var _destinations: Array
var _scale: float


func _ready() -> void:
	title = "Assign to Pack"
	ok_button_text = "Preview assignment"
	_scale = EditorInterface.get_editor_scale()
	var body: VBoxContainer = VBoxContainer.new()
	add_child(body)
	body.add_theme_constant_override("separation", roundi(10 * _scale))
	var header: HBoxContainer = HBoxContainer.new()
	body.add_child(header)
	var label: Label = Label.new()
	label.text = "Resource"
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(label)
	var browse: Button = Button.new()
	browse.text = "Choose file…"
	header.add_child(browse)
	_paths = Label.new()
	_paths.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_paths.custom_minimum_size.y = 84 * _scale
	body.add_child(_paths)
	var destination: Label = Label.new()
	destination.text = "Destination"
	body.add_child(destination)
	_packs = OptionButton.new()
	body.add_child(_packs)
	_packs.item_selected.connect(_validate)
	_note = Label.new()
	_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_note.custom_minimum_size.y = 60 * _scale
	body.add_child(_note)
	_picker = FileDialog.new()
	_picker.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_picker.access = FileDialog.ACCESS_RESOURCES
	_picker.root_subfolder = "res://LS5Framework"
	_picker.current_dir = "res://LS5Framework"
	_picker.title = "Choose a resource or level document"
	_picker.file_selected.connect(_picked)
	add_child(_picker)
	browse.pressed.connect(func() -> void: _picker.popup_centered_ratio(0.85))
	confirmed.connect(func() -> void: staged.emit(_path, _destinations[_packs.selected]))


func show_for(report: Dictionary, files: Dictionary, path: String, suggested: Array) -> void:
	_report = report
	_files = files
	_populate(path, suggested)
	popup_centered_clamped(Vector2i(Vector2(570, 365) * _scale))
	_packs.grab_focus()


func _picked(path: String) -> void:
	var selected: Array = [_destinations[_packs.selected]] if _packs.selected >= 0 else []
	_populate(path, selected)


func _populate(path: String, suggested: Array) -> void:
	_path = path
	var level: Dictionary = _report.levels.get(path, {})
	_destinations = _report.level_packs if level else _report.destinations
	_paths.text = path if path else "Choose a file under LS5Framework. Select an LVL_ resource to include its linked files."
	if level:
		_paths.text += "\n" + level.scene
		if level.placement:
			_paths.text += "\n" + level.placement
		suggested = level.suggested
	_packs.clear()
	for name: String in _destinations:
		_packs.add_item("All desktop platforms" if name == "desktop" else name)
	var choice: String = _report.assignments.get(path, suggested[0] if suggested.size() == 1 else "")
	_packs.select(_destinations.find(choice))
	if _packs.selected < 0:
		_packs.text = "Select a pack…"
	_validate(_packs.selected)


func _validate(index: int) -> void:
	get_ok_button().disabled = true
	if not _path or index < 0:
		_note.text = "Choose a resource and its destination to preview the changes."
		return
	var pack: String = _destinations[index]
	var level: Dictionary = _report.levels.get(_path, {})
	if _report.assignments.get(_path) == pack or _files.get(pack, []).has(_path):
		_note.text = "Already assigned here. Choose another file to add it to this pack."
		return
	if _path.get_file().match("LVL*.tres") and not level:
		_note.text = "This level document was not scanned. Check exclusions and its scene path."
		return
	_note.text = "Existing assignments stay in place. Review all additions before saving."
	if level:
		_note.text = "The level document, scene and any placement file will be checked together. Existing assignments stay in place."
	get_ok_button().disabled = false
