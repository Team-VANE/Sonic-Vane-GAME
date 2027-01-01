@tool
extends Control

const Preview = preload("res://addons/ls5_cutscenes/editor/cutscene_preview.gd")
const Catalog = preload("res://LS5Framework/Scripts/World/CharacterCatalog.gd")
const Document = preload("res://addons/ls5_cutscenes/editor/director_document.gd")
const Timeline = preload("res://addons/ls5_cutscenes/editor/director_timeline.gd")
const Staging = preload("res://addons/ls5_cutscenes/editor/director_staging.gd")
const SequenceData = preload("res://LS5Framework/Objects/Cutscenes/CutsceneSequence.gd")
const Beat = preload("res://LS5Framework/Objects/Cutscenes/CutsceneBeat.gd")
const DialogueSequence = preload("res://LS5Framework/Objects/Dialogue/DialogueSequence.gd")
const RuntimeDirector = preload("res://LS5Framework/Objects/Cutscenes/ResourceCutscene.gd")
const FRAME_TIME: float = 1.0 / 30.0

var _level_id: int = 0
var _director_path: NodePath
var _directors: Array[Node] = []
var _characters: Array[Dictionary] = []
var _preview: Preview
var _time: float = 0.0
var _playing: bool = false
var _scene_name: Label
var _cutscene_menu: OptionButton
var _character_menu: OptionButton
var _buddy_menu: OptionButton
var _edit: Button
var _frame: PanelContainer
var _message: Label
var _cue_panel: VBoxContainer
var _cues: ItemList
var _play: Button
var _audio: CheckButton
var _volume_slider: HSlider
var _volume_value: Label
var _expand: CheckButton
var _timecode: Label
var _playhead: HSlider
var _transport: Array[BaseButton] = []
var _document: Document = Document.new()
var _workspace_active: bool = false
var _selected_beat: int = -1
## Toggles preview looping over the selected time range.
var _loop_button: CheckButton
## Number of clips affected by group commands.
var _selection_count: Label
var _timeline_view: Timeline
var _clip_fields: VBoxContainer
var _sequence_fields: VBoxContainer
var _bindings: ItemList
var _document_title: Label
var _status: Label
var _file_dialog: EditorFileDialog
var _confirmation: ConfirmationDialog
var _confirmed_action: Callable
var _save_button: Button
var _undo_button: Button
var _redo_button: Button
var _use_scene_button: Button
var _duplicate_button: Button
var _delete_button: Button
var _add_beat_menu: MenuButton
var _validation_dialog: AcceptDialog
var _draft_toolbar: HFlowContainer
var _inspector_tabs: TabContainer
var _timeline_area: HBoxContainer
var _rebuilding_form: bool = false
var _can_auto_open: bool = true
var _staging_view: Staging
## Viewport overlay for first-person shot controls.
var _shot_input: Control
## Opens the selected camera endpoint for editing.
var _edit_button: Button
## Commit and discard controls for the active shot edit.
var _shot_actions: HFlowContainer
var _saved_shot: Transform3D
var _saved_lens: float
var _view_picker: OptionButton
var _staging_tools: HFlowContainer
var _view_help: Label
## Active player movement and preview accuracy at the playhead.
var _movement_status: Label
var _tool_buttons: Array[Button] = []


func _ready() -> void:
	_build_layout()
	focus_mode = Control.FOCUS_CLICK
	set_process(false)
	set_process_input(false)


func set_workspace_active(active: bool) -> void:
	if _workspace_active == active:
		return
	_workspace_active = active
	set_process_input(active)
	if active:
		refresh_level()
		_focus_workspace.call_deferred()
	else:
		_file_dialog.hide()
		_confirmation.hide()
		_validation_dialog.hide()
		_confirmed_action = Callable()
		_release_preview()


func _focus_workspace() -> void:
	if _workspace_active and is_visible_in_tree():
		grab_focus()


func refresh_level() -> void:
	if not is_inside_tree():
		return
	_release_preview()
	_directors.clear()
	_cues.clear()
	_cutscene_menu.clear()
	_edit.disabled = true
	if not _workspace_active:
		return
	var level: Node = EditorInterface.get_edited_scene_root()
	if not level:
		_scene_name.text = ""
		_message.text = "Open a level or cutscene scene."
		_set_transport_enabled(false)
		_refresh_document()
		return
	if level.get_instance_id() != _level_id:
		_level_id = level.get_instance_id()
		_director_path = NodePath("")
		if not _document.data:
			_time = 0.0
	_scene_name.text = String(level.name)
	var selected: int = 0
	for director: Node in level.get_tree().get_nodes_in_group(&"cutscene_director"):
		if director != level and not level.is_ancestor_of(director):
			continue
		var path: NodePath = level.get_path_to(director)
		if path == _director_path:
			selected = _directors.size()
		_directors.append(director)
		_cutscene_menu.add_item(String(director.name))
		_cutscene_menu.set_item_tooltip(_directors.size() - 1, String(path))
	_cutscene_menu.disabled = _directors.size() <= 1
	if _directors.is_empty():
		_set_transport_enabled(false)
		_message.text = "No cutscenes in this scene."
		_refresh_document()
		return
	_load_characters()
	_cutscene_menu.select(selected)
	var director: Node = _selected_director()
	if _can_auto_open and not _document.data and director is RuntimeDirector and director.sequence_data:
		_can_auto_open = false
		var path: String = director.sequence_data.resource_path
		_document.load_draft(director.sequence_data, path if not path.contains("::") else "")
	_refresh_document()
	_rebuild_preview()


func _load_characters() -> void:
	if not _characters.is_empty():
		return
	_characters.append({})
	_character_menu.add_item("No player")
	_buddy_menu.add_item("No preview buddy")
	var selected: int = 0
	for entry: Dictionary in Catalog.load_character_entries("res://LS5Framework/Characters"):
		if entry.get("hidden_from_character_select", false):
			continue
		if not ResourceLoader.exists(entry.scene):
			continue
		_characters.append({"id": entry.id, "name": entry.name, "scene": entry.scene})
		_character_menu.add_item(entry.name)
		_buddy_menu.add_item("Buddy: %s" % entry.name)
		if entry.id == Catalog.DEFAULT_CHARACTER_ID or selected == 0:
			selected = _characters.size() - 1
	_character_menu.select(selected)
	_buddy_menu.select(0)
	_character_menu.disabled = _characters.size() <= 1


func _rebuild_preview() -> void:
	_release_preview()
	_cues.clear()
	_set_transport_enabled(false)
	var level: Node = EditorInterface.get_edited_scene_root()
	var director: Node = _selected_director()
	if not level or not director:
		_refresh_bindings()
		return
	var path: NodePath = level.get_path_to(director)
	if _director_path != path:
		_director_path = path
		if not _document.data:
			_time = 0.0
	var resource_director: bool = _is_resource_director(director)
	_edit.text = "Edit Scene Bindings" if resource_director else "Edit Animation"
	_edit.disabled = not is_instance_valid(director.get("timeline"))
	_refresh_bindings()
	if resource_director and not _document.data:
		_message.text = "Open the scene’s sequence or create a new draft to preview it."
		return
	if not resource_director and _document.data:
		_message.text = "Choose a resource cutscene to preview the draft. Close the draft to preview this AnimationPlayer cutscene."
		return
	_preview = Preview.new()
	_frame.add_child(_preview)
	_frame.move_child(_staging_view, -1)
	_frame.move_child(_shot_input, -1)
	var problem: String = _preview.setup(level, director, _characters[_character_menu.selected], _document.data if resource_director else null, _characters[_buddy_menu.selected])
	if not problem.is_empty():
		_release_preview()
		_message.text = problem
		return
	_message.hide()
	_apply_view()
	_preview.set_preview_volume(_volume_slider.value)
	_refresh_preview_rows()
	_set_transport_enabled(true)
	_seek(_time)


func _refresh_preview_rows() -> void:
	_cues.clear()
	_staging_view.queue_redraw()
	_timeline_view.traversal_estimates = _preview.traversal_estimates.duplicate()
	_timeline_view.queue_redraw()
	for row: Dictionary in _preview.rows:
		_cues.add_item(row.caption)
		var index: int = _cues.item_count - 1
		_cues.set_item_metadata(index, row.time)
		_cues.set_item_selectable(index, row.time >= 0.0)
	_playhead.max_value = _preview.duration


func _selected_director() -> Node:
	var index: int = _cutscene_menu.selected
	if index < 0 or index >= _directors.size() or not is_instance_valid(_directors[index]):
		return null
	return _directors[index]


func _release_preview() -> void:
	_finish_shot()
	_edit_button.hide()
	_set_playing(false)
	if _preview:
		_preview.silence()
		_preview.free()
		_preview = null
	_staging_view.hide()
	_staging_tools.hide()
	_view_help.hide()
	_movement_status.hide()
	_staging_view.configure(null, null, null, -1)
	_timeline_view.traversal_estimates.clear()
	_timeline_view.queue_redraw()
	_message.show()


func _set_transport_enabled(enabled: bool) -> void:
	for button: BaseButton in _transport:
		button.disabled = not enabled
	_playhead.editable = enabled
	_volume_slider.editable = enabled
	if not enabled:
		_timecode.text = "0.00 / 0.00 s"
		_playhead.set_value_no_signal(0.0)


func _edit_timeline() -> void:
	var director: Node = _selected_director()
	if director:
		var target: Node = director if _is_resource_director(director) else director.get("timeline") as AnimationPlayer
		if target:
			EditorInterface.set_main_screen_editor("3D")
			EditorInterface.edit_node(target)


func _process(delta: float) -> void:
	if _shot_input.visible:
		_fly_shot(delta)
		return
	var bounds: Vector2 = _timeline_view.loop_range
	if bounds and _time + delta >= bounds.y:
		_preview.silence()
		_sample(bounds.x + fposmod(_time + delta - bounds.x, bounds.y - bounds.x))
	elif _time + delta >= _preview.duration:
		_seek(_preview.duration)
	else:
		_sample(_time + delta)


func _seek(time: float) -> void:
	_set_playing(false)
	if not _preview and _document.data:
		_time = clampf(time, 0.0, _document.data.duration)
		_timeline_view.set_playhead(_time)
		_timecode.text = "%.2f / %.2f s" % [_time, _document.data.duration]
	_sample(time)


func _sample(time: float) -> void:
	if not _preview:
		return
	_time = clampf(time, 0.0, _preview.duration)
	_timeline_view.set_playhead(_time)
	_playhead.set_value_no_signal(_time)
	_timecode.text = "%.2f / %.2f s" % [_time, _preview.duration]
	_preview.seek(_time, _playing and _audio.button_pressed)
	if _staging_view.visible and _beat() and _beat().aim != Beat.Aim.FREE:
		_staging_view.queue_redraw()
	_show_movement(_preview.gameplay_active)


func _show_movement(gameplay: bool) -> void:
	var caption: String = "Gameplay movement · Preview is an approximation" if gameplay else "Cinematic movement · Timeline controlled"
	if _movement_status.text != caption:
		_movement_status.text = caption
		_movement_status.add_theme_color_override("font_color", Color("ffcf76") if gameplay else Color("8fefac"))
	_movement_status.show()


func _toggle_playback() -> void:
	if not _preview:
		return
	if _playing:
		_set_playing(false)
		return
	_set_playing(true)
	var bounds: Vector2 = _timeline_view.loop_range
	if bounds and (_time < bounds.x or _time >= bounds.y):
		_sample(bounds.x)
	else:
		_sample(0.0 if _time >= _preview.duration else _time)


func _step_frame(direction: int) -> void:
	_seek(_time + direction * FRAME_TIME)
	_timeline_view.grab_focus()


func _toggle_loop(enabled: bool) -> void:
	if not enabled:
		_timeline_view.set_loop(Vector2.ZERO)
		return
	var data: SequenceData = _document.data
	var start: float = data.duration
	var stop: float = 0.0
	for i: int in _timeline_view.selected:
		var beat: Beat = data.beats[i]
		start = minf(start, beat.start)
		stop = maxf(stop, RuntimeDirector.authored_end(beat))
	_timeline_view.set_loop(Vector2(start, stop) if stop > start else Vector2(0.0, data.duration))


func _set_playing(playing: bool) -> void:
	_finish_shot()
	_playing = playing
	_play.text = "Pause" if playing else "Play"
	set_process(playing)
	if not playing and _preview:
		_preview.silence()


func _on_preview_volume_changed(value: float) -> void:
	_volume_value.text = "%d%%" % int(value)
	if _preview:
		_preview.set_preview_volume(value)


func _input(event: InputEvent) -> void:
	if not _workspace_active or not event is InputEventKey or _file_dialog.visible or _confirmation.visible or _validation_dialog.visible:
		return
	var focus: Control = get_viewport().gui_get_focus_owner()
	if focus and focus.get_window() != get_window():
		return
	if _shot_input.visible and focus == _shot_input:
		if event.keycode in [KEY_ENTER, KEY_KP_ENTER, KEY_ESCAPE]:
			if event.pressed and not event.echo:
				_finish_shot(event.keycode != KEY_ESCAPE)
		elif event.physical_keycode not in [KEY_W, KEY_A, KEY_S, KEY_D, KEY_Q, KEY_E, KEY_Z, KEY_X]:
			return
		get_viewport().set_input_as_handled()
		return
	if event.pressed and event.keycode == KEY_ESCAPE and _timeline_view.cancel_drag():
		get_viewport().set_input_as_handled()
		return
	if event.pressed and event.keycode == KEY_ESCAPE and _staging_view.visible and _staging_view.cancel_drag():
		get_viewport().set_input_as_handled()
		return
	var command: bool = event.is_command_or_control_pressed() and not event.alt_pressed
	var editor_settings: EditorSettings = EditorInterface.get_editor_settings()
	var redo: bool = (editor_settings.has_shortcut("editor/redo") and editor_settings.is_shortcut("editor/redo", event)) or (command and (event.keycode == KEY_Y or (event.keycode == KEY_Z and event.shift_pressed)))
	var undo: bool = (editor_settings.has_shortcut("editor/undo") and editor_settings.is_shortcut("editor/undo", event)) or (command and event.keycode == KEY_Z)
	if redo or undo:
		get_viewport().set_input_as_handled()
		if event.pressed and not event.echo:
			if redo:
				_redo()
			else:
				_undo()
		return
	if command:
		if event.keycode == KEY_A and focus == _timeline_view and _document.data:
			get_viewport().set_input_as_handled()
			if event.pressed and not event.echo:
				var indices: Array[int] = []
				for i: int in _document.data.beats.size():
					if _document.data.beats[i]:
						indices.append(i)
				_timeline_view.select_indices(indices)
			return
		if event.keycode == KEY_D and focus == _timeline_view:
			get_viewport().set_input_as_handled()
			if event.pressed and not event.echo:
				_duplicate_beat()
			return
		if event.keycode != KEY_S or not _document.data:
			return
		get_viewport().set_input_as_handled()
		if event.pressed and not event.echo:
			if event.shift_pressed:
				_save_as()
			else:
				_save()
		return
	if event.keycode == KEY_DELETE and focus == _timeline_view:
		get_viewport().set_input_as_handled()
		if event.pressed and not event.echo:
			_delete_beat()
		return
	if not _preview or not event.pressed or event.alt_pressed or event.shift_pressed or (focus and (not is_ancestor_of(focus) or focus is LineEdit or focus is TextEdit)):
		return
	match event.keycode:
		KEY_Q, KEY_W, KEY_E, KEY_R, KEY_F:
			if not _staging_view.visible or event.is_command_or_control_pressed():
				return
			if event.keycode == KEY_F:
				_frame_staging()
			else:
				_set_tool([KEY_Q, KEY_W, KEY_E, KEY_R].find(event.keycode))
		KEY_SPACE:
			if not event.echo:
				_toggle_playback()
		KEY_LEFT, KEY_RIGHT:
			if focus != _playhead and focus != _timeline_view:
				return
			_seek(_time + FRAME_TIME * (-1.0 if event.keycode == KEY_LEFT else 1.0))
		KEY_ESCAPE:
			if not _expand.button_pressed:
				return
			_expand.button_pressed = false
		_:
			return
	get_viewport().set_input_as_handled()


func _build_layout() -> void:
	var margins: MarginContainer = MarginContainer.new()
	add_child(margins)
	margins.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side: String in ["top", "right", "bottom", "left"]:
		margins.add_theme_constant_override("margin_" + side, 8)
	var layout: VBoxContainer = VBoxContainer.new()
	margins.add_child(layout)
	_build_document_toolbar(layout)
	var toolbar: HFlowContainer = HFlowContainer.new()
	layout.add_child(toolbar)
	_scene_name = Label.new()
	toolbar.add_child(_scene_name)
	_cutscene_menu = _make_picker(toolbar, "Cutscene in the edited scene.")
	_cutscene_menu.item_selected.connect(_on_cutscene_selected)
	_character_menu = _make_picker(toolbar, "Character to bind to the player role.")
	_character_menu.item_selected.connect(func(_index: int) -> void: _rebuild_preview())
	_buddy_menu = _make_picker(toolbar, "Optional buddy stand-in for in-editor preview.")
	_buddy_menu.item_selected.connect(func(_index: int) -> void: _rebuild_preview())
	_use_scene_button = _button(toolbar, "Open Scene Sequence", _open_scene_sequence, "Open the sequence assigned to this cutscene instance.")
	_button(toolbar, "Refresh", refresh_level, "Rebuild from the current editor scene, including unsaved changes.")
	_edit = _button(toolbar, "Edit Animation", _edit_timeline, "Open the native Animation panel.")
	_expand = CheckButton.new()
	_expand.text = "Hide Inspector"
	toolbar.add_child(_expand)
	var vertical: VSplitContainer = VSplitContainer.new()
	vertical.size_flags_vertical = Control.SIZE_EXPAND_FILL
	layout.add_child(vertical)
	var split: HSplitContainer = HSplitContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.size_flags_stretch_ratio = 3.0
	vertical.add_child(split)
	var viewport_column: VBoxContainer = VBoxContainer.new()
	viewport_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	viewport_column.size_flags_stretch_ratio = 3.0
	split.add_child(viewport_column)
	_build_view_toolbar(viewport_column)
	_frame = PanelContainer.new()
	_frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_frame.custom_minimum_size = Vector2(160.0, 100.0)
	viewport_column.add_child(_frame)
	_message = Label.new()
	_message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_message.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_frame.add_child(_message)
	_shot_input = Control.new()
	_shot_input.focus_mode = Control.FOCUS_ALL
	_shot_input.mouse_force_pass_scroll_events = false
	_shot_input.gui_input.connect(_shot_mouse)
	_shot_input.hide()
	_frame.add_child(_shot_input)
	_staging_view = Staging.new()
	_frame.add_child(_staging_view)
	_staging_view.hide()
	_staging_view.beat_picked.connect(func(index: int) -> void: _timeline_view.select_indices([index]))
	_staging_view.beat_picked.connect(func(_index: int) -> void: _timeline_view.reveal_selection())
	_staging_view.pose_committed.connect(_commit_view_pose)
	_staging_view.path_committed.connect(_commit_path)
	_cue_panel = VBoxContainer.new()
	_cue_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cue_panel.custom_minimum_size.x = 216.0
	split.add_child(_cue_panel)
	_expand.toggled.connect(func(expanded: bool) -> void: _cue_panel.visible = not expanded and split.size.x >= 510.0)
	split.resized.connect(func() -> void: _cue_panel.visible = not _expand.button_pressed and split.size.x >= 510.0)
	_inspector_tabs = TabContainer.new()
	_inspector_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_cue_panel.add_child(_inspector_tabs)
	_clip_fields = _form_tab("Clip")
	_sequence_fields = _form_tab("Sequence")
	_bindings = ItemList.new()
	_bindings.name = "Bindings"
	_bindings.allow_reselect = true
	_inspector_tabs.add_child(_bindings)
	_cues = ItemList.new()
	_cues.name = "Cues"
	_cues.item_selected.connect(func(index: int) -> void: _seek(float(_cues.get_item_metadata(index))))
	_inspector_tabs.add_child(_cues)
	var bottom: VBoxContainer = VBoxContainer.new()
	bottom.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vertical.add_child(bottom)
	_build_transport(bottom)
	_build_authoring_timeline(bottom)
	_status = Label.new()
	_status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	layout.add_child(_status)
	_build_dialogs()
	_refresh_document()


func _build_transport(layout: VBoxContainer) -> void:
	_playhead = HSlider.new()
	_playhead.step = 0.0
	_playhead.value_changed.connect(_seek)
	layout.add_child(_playhead)
	var controls: HFlowContainer = HFlowContainer.new()
	layout.add_child(controls)
	_play = _button(controls, "Play", _toggle_playback, "Space toggles playback.")
	_transport.append(_play)
	_transport.append(_button(controls, "Stop", _seek.bind(0.0), "Pause and return to the start."))
	_transport.append(_button(controls, "−1 Frame", func() -> void: _seek(_time - FRAME_TIME), "Step back at 30 fps."))
	_transport.append(_button(controls, "+1 Frame", func() -> void: _seek(_time + FRAME_TIME), "Step forward at 30 fps."))
	_audio = CheckButton.new()
	_audio.text = "Audio"
	_audio.button_pressed = true
	_audio.toggled.connect(func(_enabled: bool) -> void: _sample(_time))
	controls.add_child(_audio)
	_transport.append(_audio)
	var volume: HBoxContainer = HBoxContainer.new()
	controls.add_child(volume)
	var volume_label: Label = Label.new()
	volume_label.text = "Volume"
	volume.add_child(volume_label)
	_volume_slider = HSlider.new()
	_volume_slider.custom_minimum_size.x = 80.0
	_volume_slider.max_value = 100.0
	_volume_slider.step = 1.0
	_volume_slider.value = 100.0
	_volume_slider.tooltip_text = "Cutscene preview audio volume."
	_volume_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	volume.add_child(_volume_slider)
	_volume_value = Label.new()
	_volume_value.text = "100%"
	_volume_value.custom_minimum_size.x = _volume_value.get_minimum_size().x
	volume.add_child(_volume_value)
	_volume_slider.value_changed.connect(_on_preview_volume_changed)
	_timecode = Label.new()
	_timecode.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_timecode.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	controls.add_child(_timecode)


func _build_view_toolbar(parent: VBoxContainer) -> void:
	var bar: HFlowContainer = HFlowContainer.new()
	parent.add_child(bar)
	_view_picker = OptionButton.new()
	_view_picker.add_item("Shot Camera")
	_view_picker.add_item("Staging View")
	_view_picker.tooltip_text = "Watch the authored shot or work from an independent editor camera."
	_view_picker.item_selected.connect(func(_index: int) -> void: _apply_view())
	bar.add_child(_view_picker)
	_edit_button = _button(bar, "Edit Shot", _edit_shot, "Select a camera clip to move and rotate its endpoint from inside the shot.")
	_edit_button.hide()
	_shot_actions = HFlowContainer.new()
	bar.add_child(_shot_actions)
	_button(_shot_actions, "Apply ↵", _finish_shot.bind(true), "Save this shot pose as one edit.")
	_button(_shot_actions, "Cancel Esc", _finish_shot, "Discard the preview pose.")
	_shot_actions.hide()
	_staging_tools = HFlowContainer.new()
	_staging_tools.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(_staging_tools)
	_staging_tools.hide()
	var group: ButtonGroup = ButtonGroup.new()
	var captions: PackedStringArray = ["Select Q", "Move W", "Rotate E", "Path R"]
	var hints: PackedStringArray = ["Pick a clip by its marker.", "Drag an arrow or the center to move in the view plane.", "Drag a ring around its colored axis.", "Drag departure or arrival handles. F frames the motion path."]
	for i: int in captions.size():
		var button: Button = _button(_staging_tools, captions[i], _set_tool.bind(i), hints[i])
		button.toggle_mode = true
		button.button_group = group
		_tool_buttons.append(button)
	_tool_buttons[0].button_pressed = true
	var space: OptionButton = OptionButton.new()
	space.add_item("World")
	space.add_item("Local")
	space.tooltip_text = "Align handles to the world or the selected pose."
	space.item_selected.connect(func(index: int) -> void:
		_staging_view.cancel_drag()
		_staging_view.local_axes = index == 1)
	_staging_tools.add_child(space)
	var snap: CheckButton = CheckButton.new()
	snap.text = "Snap"
	snap.button_pressed = true
	snap.tooltip_text = "Move by 0.25 units or rotate by 5°. Hold Ctrl while dragging to invert."
	snap.toggled.connect(func(enabled: bool) -> void: _staging_view.snap_edits = enabled)
	_staging_tools.add_child(snap)
	_button(_staging_tools, "Frame F", _frame_staging, "Center the staging camera on the selected clip.")
	_button(_staging_tools, "Use View for Shot", _capture_view, "Set the selected camera clip from this view, or add a camera clip at the playhead.")
	_movement_status = Label.new()
	_movement_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_movement_status.tooltip_text = "Player movement at the playhead. Gameplay uses live physics and arrival checks in game."
	parent.add_child(_movement_status)
	_movement_status.hide()
	_view_help = Label.new()
	_view_help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_view_help.modulate.a = 0.85
	_view_help.hide()
	parent.add_child(_view_help)


func _set_tool(index: int) -> void:
	_staging_view.cancel_drag()
	_staging_view.tool = index as Staging.Tool
	_tool_buttons[index].button_pressed = true


func _edit_shot() -> void:
	var beat: Beat = _beat()
	if not _preview or not beat or beat.kind != Beat.Kind.CAMERA:
		return
	_seek(beat.start + beat.duration)
	var camera: Camera3D = _preview.get_shot_camera()
	_saved_shot = camera.global_transform
	_saved_lens = camera.fov
	if RuntimeDirector.has_pose_binding(_selected_director(), beat):
		camera.global_transform = _staging_view.selected_pose()
	if beat.override_fov:
		camera.fov = beat.fov
	_shot_input.show()
	_shot_input.grab_focus()
	_edit_button.hide()
	_shot_actions.show()
	_view_help.text = "RMB look · MMB pan · Wheel dolly · WASD fly · Q/E down/up · Z/X roll · Shift fast · Ctrl fine"
	_view_help.show()
	set_process(true)


func _finish_shot(apply: bool = false) -> void:
	if not _shot_input.visible:
		return
	var camera: Camera3D = _preview.get_shot_camera()
	var pose: Transform3D = camera.global_transform
	camera.global_transform = _saved_shot
	camera.fov = _saved_lens
	_shot_input.hide()
	_shot_actions.hide()
	_edit_button.show()
	_view_help.hide()
	set_process(false)
	if apply:
		_commit_view_pose(_selected_beat, pose)


func _shot_speed() -> float:
	return 0.15 if Input.is_key_pressed(KEY_CTRL) else (4.0 if Input.is_key_pressed(KEY_SHIFT) else 1.0)


func _fly_shot(delta: float) -> void:
	if not _shot_input.has_focus() or not get_window().has_focus():
		return
	var direction: Vector3 = Vector3(
		int(Input.is_physical_key_pressed(KEY_D)) - int(Input.is_physical_key_pressed(KEY_A)),
		int(Input.is_physical_key_pressed(KEY_E)) - int(Input.is_physical_key_pressed(KEY_Q)),
		int(Input.is_physical_key_pressed(KEY_S)) - int(Input.is_physical_key_pressed(KEY_W)))
	var roll: int = int(Input.is_physical_key_pressed(KEY_Z)) - int(Input.is_physical_key_pressed(KEY_X))
	var camera: Camera3D = _preview.get_shot_camera()
	var step: float = minf(delta, 0.1) * _shot_speed()
	if direction:
		camera.translate_object_local(direction.normalized() * step * 6.0)
	if roll:
		camera.rotate_object_local(Vector3.BACK, roll * step)


func _shot_mouse(event: InputEvent) -> void:
	var camera: Camera3D = _preview.get_shot_camera()
	if event is InputEventMouseButton and event.pressed:
		_shot_input.grab_focus()
		if event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			var distance: float = 0.5 * _shot_speed() * (1.0 if event.button_index == MOUSE_BUTTON_WHEEL_UP else -1.0)
			camera.translate_object_local(Vector3.FORWARD * distance)
	elif event is InputEventMouseMotion and _shot_input.has_focus():
		var movement: Vector2 = event.relative * _shot_speed() / maxf(_shot_input.size.y, 100.0)
		if event.button_mask & MOUSE_BUTTON_MASK_RIGHT:
			camera.rotate_object_local(Vector3.UP, -movement.x * 2.0)
			camera.rotate_object_local(Vector3.RIGHT, -movement.y * 2.0)
			camera.orthonormalize()
		elif event.button_mask & MOUSE_BUTTON_MASK_MIDDLE:
			camera.translate_object_local(Vector3(-movement.x, movement.y, 0.0) * 6.0)
	if event is InputEventMouse:
		_shot_input.accept_event()


func _apply_view() -> void:
	_finish_shot()
	_view_help.text = "RMB orbit   ·   MMB pan   ·   Wheel zoom   ·   Ctrl invert snap   ·   Esc cancel"
	var staging: bool = _view_picker.selected == 1
	_staging_tools.visible = staging and is_instance_valid(_preview)
	_view_help.visible = _staging_tools.visible
	_staging_view.visible = _staging_tools.visible
	if _preview:
		_preview.set_staging(staging)
	_refresh_staging()


func _refresh_staging() -> void:
	_finish_shot()
	_edit_button.visible = _preview != null and _document.data != null and _view_picker.selected == 0
	_edit_button.disabled = not _beat() or _beat().kind != Beat.Kind.CAMERA
	var director: Node3D = _selected_director() as Node3D
	_staging_view.configure(_preview, director, _document.data if _is_resource_director(director) else null, _selected_beat)


func _frame_staging() -> void:
	if not _preview:
		return
	var beat: Beat = _staging_view._selected_beat()
	var director: Node3D = _selected_director() as Node3D
	var point: Vector3 = _staging_view.selected_pose().origin if beat else director.global_position
	_staging_view.cancel_drag()
	var path: PackedVector3Array = _staging_view.selected_path() if _staging_view.tool == Staging.Tool.PATH else PackedVector3Array()
	if path:
		if beat and beat.has_attachment() and _preview.motion_paths_cache.has(beat):
			path.append_array(_preview.motion_paths_cache[beat].samples)
		_preview.frame_path(path)
	else:
		_preview.frame_point(point)
	_staging_view.queue_redraw()


func _commit_path(index: int, handle: int, offset: Vector3) -> void:
	if index != _selected_beat or not _beat() or not _beat().supports_easing():
		return
	_change_beat(&"path_arrival" if handle else &"path_departure", offset)
	_refresh_clip_fields()


func _reset_path() -> void:
	var shot: Beat = _beat()
	if not shot or not shot.supports_easing() or not (shot.path_departure or shot.path_arrival):
		return
	_document.remember()
	shot.path_departure = Vector3.ZERO
	shot.path_arrival = Vector3.ZERO
	_document_changed()


func _commit_view_pose(index: int, world_pose: Transform3D, shot_fov: float = -1.0) -> void:
	if not _document.data or index < 0 or index >= _document.data.beats.size():
		return
	var director: Node3D = _selected_director() as Node3D
	if not _is_resource_director(director):
		return
	var beat: Beat = _document.data.beats[index]
	_document.remember()
	if not RuntimeDirector.has_pose_binding(director, beat):
		beat.marker = &""
		beat.space = Beat.Space.DIRECTOR
		beat.use_local_pose = true
	var reference: Transform3D = RuntimeDirector.pose_reference(director, beat)
	if beat.has_attachment() and _preview and _preview.motion_paths_cache.has(beat) and _preview.motion_paths_cache[beat].has("reference"):
		reference = _preview.motion_paths_cache[beat].reference
	beat.pose_offset = reference.affine_inverse() * world_pose
	if beat.kind == Beat.Kind.CAMERA and shot_fov > 0.0:
		beat.override_fov = true
		beat.fov = shot_fov
	_document_changed()


func _capture_view() -> void:
	var director: Node3D = _selected_director() as Node3D
	if not _preview or not _document.data or not _is_resource_director(director):
		return
	var camera: Camera3D = _preview.get_staging_camera()
	if _beat() and _beat().kind == Beat.Kind.CAMERA:
		_commit_view_pose(_selected_beat, camera.global_transform, camera.fov)
		return
	var shot: Beat = Beat.new()
	shot.id = _unique_beat_id(Beat.Kind.CAMERA)
	shot.start = minf(_time, maxf(_document.data.duration - FRAME_TIME, 0.0))
	shot.use_local_pose = true
	shot.pose_offset = director.global_transform.affine_inverse() * camera.global_transform
	shot.override_fov = true
	shot.fov = camera.fov
	_append_beat(shot)


func _make_picker(parent: Container, tooltip: String) -> OptionButton:
	var picker: OptionButton = OptionButton.new()
	picker.fit_to_longest_item = false
	picker.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	picker.custom_minimum_size.x = 150.0
	picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	picker.tooltip_text = tooltip
	parent.add_child(picker)
	return picker


func _button(parent: Container, caption: String, callback: Callable, tooltip: String) -> Button:
	var button: Button = Button.new()
	button.text = caption
	button.tooltip_text = tooltip
	button.pressed.connect(callback)
	parent.add_child(button)
	return button


func _build_document_toolbar(layout: VBoxContainer) -> void:
	var toolbar: HFlowContainer = HFlowContainer.new()
	layout.add_child(toolbar)
	_button(toolbar, "New", _new_draft, "Create a cutscene sequence.")
	_button(toolbar, "Open…", _open_file, "Open a saved sequence resource.")
	_save_button = _button(toolbar, "Save", _save, "Save the sequence. Ctrl/Cmd+S.")
	var menu: MenuButton = MenuButton.new()
	menu.text = "File"
	menu.get_popup().add_item("Save As…", 0)
	menu.get_popup().add_item("Close Sequence", 1)
	menu.get_popup().id_pressed.connect(func(id: int) -> void:
		if id == 0:
			_save_as()
		else:
			_replace_draft(null))
	toolbar.add_child(menu)
	_undo_button = _button(toolbar, "Undo", _undo, "Undo a Director edit. Ctrl/Cmd+Z.")
	_redo_button = _button(toolbar, "Redo", _redo, "Redo a Director edit. Ctrl/Cmd+Shift+Z or Ctrl+Y.")
	_button(toolbar, "Validate", _validate, "Check the current draft and scene bindings.")
	_button(toolbar, "Run Scene", _run_scene, "Run the open scene with its saved cutscene sequence.")
	_document_title = Label.new()
	_document_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_document_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	toolbar.add_child(_document_title)


func _build_authoring_timeline(layout: VBoxContainer) -> void:
	_draft_toolbar = HFlowContainer.new()
	layout.add_child(_draft_toolbar)
	_add_beat_menu = MenuButton.new()
	_add_beat_menu.text = "Add Clip"
	for index: int in Timeline.LABELS.size():
		var title: String = Timeline.LABELS[index]
		if index == Beat.Kind.PLAYER_MOVE:
			title = "Player movement · Cinematic"
		elif index == Beat.Kind.TRAVERSAL:
			title = "Gameplay traversal · Approximate preview"
		_add_beat_menu.get_popup().add_item(title, index)
	_add_beat_menu.get_popup().id_pressed.connect(_add_beat)
	_draft_toolbar.add_child(_add_beat_menu)
	_duplicate_button = _button(_draft_toolbar, "Duplicate", _duplicate_beat, "Duplicate selected clips together with new IDs. Extends the sequence if necessary.")
	_delete_button = _button(_draft_toolbar, "Delete", _delete_beat, "Remove all selected clips.")
	_selection_count = Label.new()
	_draft_toolbar.add_child(_selection_count)
	_button(_draft_toolbar, "−1f", _step_frame.bind(-1), "Step back one frame at 30 fps. Left arrow on the timeline.")
	_button(_draft_toolbar, "+1f", _step_frame.bind(1), "Step forward one frame at 30 fps. Right arrow on the timeline.")
	_loop_button = CheckButton.new()
	_loop_button.text = "Loop"
	_loop_button.tooltip_text = "Loop the selection or entire draft. Shift-drag on the ruler to set a custom range."
	_loop_button.toggled.connect(_toggle_loop)
	_draft_toolbar.add_child(_loop_button)
	var snap: CheckButton = CheckButton.new()
	snap.button_pressed = true
	snap.tooltip_text = "Snap timeline edits to 30 fps."
	snap.toggled.connect(func(enabled: bool) -> void: _timeline_view.snap = FRAME_TIME if enabled else 0.0)
	snap.text = "Frame snap"
	_draft_toolbar.add_child(snap)
	var zoom: HSlider = HSlider.new()
	zoom.min_value = 35.0
	zoom.max_value = 300.0
	zoom.value = 110.0
	zoom.custom_minimum_size.x = 90.0
	zoom.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	zoom.tooltip_text = "Timeline zoom."
	zoom.value_changed.connect(func(value: float) -> void: _timeline_view.set_zoom(value))
	var zoom_label: Label = Label.new()
	zoom_label.text = "Zoom"
	_draft_toolbar.add_child(zoom_label)
	_draft_toolbar.add_child(zoom)
	_timeline_area = HBoxContainer.new()
	_timeline_area.size_flags_vertical = Control.SIZE_EXPAND_FILL
	layout.add_child(_timeline_area)
	var lane_scroll: ScrollContainer = ScrollContainer.new()
	lane_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	lane_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	lane_scroll.custom_minimum_size.x = 113.0
	lane_scroll.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_timeline_area.add_child(lane_scroll)
	var lanes: VBoxContainer = VBoxContainer.new()
	lanes.add_theme_constant_override("separation", 0)
	lane_scroll.add_child(lanes)
	for title: String in ["Seconds", "Camera", "Cinematic", "Dialogue", "Gameplay ≈", "Actor blocking", "Actor cue", "Player facing"]:
		var label: Label = Label.new()
		label.text = title
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.custom_minimum_size = Vector2(88.0, Timeline.RULER_HEIGHT if lanes.get_child_count() == 0 else Timeline.ROW_HEIGHT)
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		lanes.add_child(label)
	var scroller: ScrollContainer = ScrollContainer.new()
	scroller.custom_minimum_size.y = Timeline.RULER_HEIGHT + Timeline.ROW_HEIGHT * 4.0 + 14.0
	scroller.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_timeline_area.add_child(scroller)
	scroller.get_v_scroll_bar().value_changed.connect(func(value: float) -> void: lane_scroll.scroll_vertical = int(value))
	_timeline_view = Timeline.new()
	_timeline_view.focus_mode = Control.FOCUS_ALL
	_timeline_view.mouse_filter = Control.MOUSE_FILTER_PASS
	_timeline_view.mouse_force_pass_scroll_events = false
	_timeline_view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroller.add_child(_timeline_view)
	_timeline_view.group_moved.connect(_move_group)
	_timeline_view.zoom_changed.connect(zoom.set_value_no_signal)
	_timeline_view.loop_changed.connect(func(bounds: Vector2) -> void:
		_loop_button.set_pressed_no_signal(bounds != Vector2.ZERO)
		_loop_button.text = "Loop %.2f–%.2f" % [bounds.x, bounds.y] if bounds else "Loop")
	_timeline_view.seek_requested.connect(_seek)
	_timeline_view.beat_selected.connect(_select_beat)
	_timeline_view.beat_changed.connect(_move_beat)
	_timeline_view.easing_changed.connect(_set_easing)


func _form_tab(title: String) -> VBoxContainer:
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.name = title
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_inspector_tabs.add_child(scroll)
	var form: VBoxContainer = VBoxContainer.new()
	form.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(form)
	return form


func _build_dialogs() -> void:
	_file_dialog = EditorFileDialog.new()
	_file_dialog.access = EditorFileDialog.ACCESS_RESOURCES
	_file_dialog.filters = PackedStringArray(["*.tres, *.res ; Cutscene resource"])
	_file_dialog.file_selected.connect(_file_selected)
	add_child(_file_dialog)
	_confirmation = ConfirmationDialog.new()
	_confirmation.confirmed.connect(func() -> void:
		var pending: Callable = _confirmed_action
		_confirmed_action = Callable()
		if pending.is_valid():
			pending.call())
	add_child(_confirmation)
	_validation_dialog = AcceptDialog.new()
	_validation_dialog.title = "Validate Cutscene"
	add_child(_validation_dialog)


func _new_draft() -> void:
	var data: SequenceData = SequenceData.new()
	data.duration = 5.0
	data.required_roles.append(&"player")
	_replace_draft(data)


func _open_file() -> void:
	_file_dialog.file_mode = EditorFileDialog.FILE_MODE_OPEN_FILE
	_file_dialog.title = "Open Cutscene Sequence"
	_file_dialog.popup_centered_ratio(0.65)


func _open_scene_sequence() -> void:
	var director: Node = _selected_director()
	if _is_resource_director(director):
		var source: SequenceData = director.get("sequence_data") as SequenceData
		if source:
			_replace_draft(source, source.resource_path if source.resource_path.find("::") < 0 else "")


func _on_cutscene_selected(_index: int) -> void:
	var director: Node = _selected_director()
	if _is_resource_director(director) and not _document.is_dirty():
		var source: SequenceData = director.get("sequence_data") as SequenceData
		if source and source.resource_path != _document.path:
			_open_scene_sequence()
			return
	if _document.is_dirty():
		_status.text = "Unsaved draft retained. Use Open Scene Sequence to switch drafts."
	_rebuild_preview()


func _replace_draft(source: SequenceData, path: String = "") -> void:
	if _document.is_dirty():
		_confirm("Discard Unsaved Edits?", "The current sequence has unsaved changes.", "Discard", _load_document.bind(source, path))
	else:
		_load_document(source, path)


func _load_document(source: SequenceData, path: String) -> void:
	_can_auto_open = false
	_timeline_view.set_loop(Vector2.ZERO)
	_document.load_draft(source, path)
	_selected_beat = -1
	_time = 0.0
	_status.text = ""
	_refresh_document()
	_rebuild_preview()
	_seek(0.0)


func _file_selected(path: String) -> void:
	if _file_dialog.file_mode == EditorFileDialog.FILE_MODE_SAVE_FILE:
		if path.get_extension().to_lower() not in ["tres", "res"]:
			path += ".tres"
			if FileAccess.file_exists(path):
				_confirm("Replace Sequence?", "A resource already exists at %s." % path, "Replace", _save_to.bind(path))
				return
		_save_to(path)
		return
	var source: SequenceData = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as SequenceData
	if source:
		_replace_draft(source, path)
	else:
		_status.text = "This file is not a cutscene sequence."


func _save() -> void:
	if not _document.data:
		return
	if _document.path.is_empty():
		_save_as()
	elif FileAccess.get_sha256(_document.path) != _document.disk_hash:
		_confirm("Sequence Changed on Disk", "Overwrite the version currently on disk? Save As keeps both versions.", "Overwrite", _save_to.bind(_document.path))
	else:
		_save_to(_document.path)


func _save_as() -> void:
	if not _document.data:
		return
	_file_dialog.file_mode = EditorFileDialog.FILE_MODE_SAVE_FILE
	_file_dialog.title = "Save Cutscene Sequence As"
	_file_dialog.current_file = _document.path.get_file() if not _document.path.is_empty() else "CutsceneSequence.tres"
	_file_dialog.popup_centered_ratio(0.65)


func _save_to(path: String) -> void:
	if path.get_extension().to_lower() not in ["tres", "res"]:
		path += ".tres"
	var error: Error = _document.save_to(path)
	if error == OK:
		EditorInterface.get_resource_filesystem().update_file(path)
		_status.text = "Saved %s" % path
	else:
		_status.text = "Could not save %s (%s)." % [path, error_string(error)]
	_refresh_document(false)


func _confirm(title: String, message: String, caption: String, action: Callable) -> void:
	_confirmed_action = action
	_confirmation.title = title
	_confirmation.dialog_text = message
	_confirmation.ok_button_text = caption
	_confirmation.popup_centered()


func _is_resource_director(director: Node) -> bool:
	return director is RuntimeDirector


func _refresh_document(rebuild_forms: bool = true) -> void:
	var data: SequenceData = _document.data
	_document_title.text = ("Untitled" if _document.path.is_empty() else _document.path.get_file()) if data else "No sequence open"
	if _document.is_dirty():
		_document_title.text += " *"
	_document_title.tooltip_text = _document.path
	_save_button.disabled = data == null
	_undo_button.disabled = not _document.can_undo()
	_redo_button.disabled = not _document.can_redo()
	_draft_toolbar.visible = data != null
	_timeline_area.visible = data != null
	_playhead.visible = data == null
	_timeline_view.configure(data, _selected_beat)
	if data and _timeline_view.loop_range.y > data.duration:
		_timeline_view.set_loop(_timeline_view.loop_range)
	var count: int = _timeline_view.selected.size()
	_selection_count.text = "%d selected" % count if count > 1 else ""
	_refresh_staging()
	_timeline_view.set_playhead(_time)
	_duplicate_button.disabled = _beat() == null
	_delete_button.disabled = _duplicate_button.disabled
	_refresh_bindings()
	if rebuild_forms:
		_refresh_clip_fields()
		_refresh_sequence_fields()


func _refresh_bindings() -> void:
	_bindings.clear()
	var director: Node = _selected_director()
	_use_scene_button.disabled = not _is_resource_director(director) or not director.get("sequence_data")
	if not _is_resource_director(director):
		_bindings.add_item("Choose a resource cutscene in the scene.")
		return
	var source: Resource = director.get("sequence_data") as Resource
	_bindings.add_item("Scene sequence: %s" % (source.resource_path.get_file() if source else "Unassigned"))
	_bindings.add_item("player  ·  Triggering player")
	var actors: Dictionary = director.get("actor_paths")
	if not actors.has(&"buddy"):
		_bindings.add_item("buddy  ·  Active companion, if present")
	for role: StringName in actors:
		_bindings.add_item("%s  ·  %s" % [role, _binding_label(director, actors[role])])
	var markers: Dictionary = director.get("marker_paths")
	for key: StringName in markers:
		_bindings.add_item("%s  ·  %s" % [key, _binding_label(director, markers[key])])


func _binding_label(director: Node, path: NodePath) -> String:
	var node: Node3D = director.get_node_or_null(path) as Node3D if not path.is_empty() else null
	return String(node.name) if node else "Missing"


func _run_scene() -> void:
	var root: Node = EditorInterface.get_edited_scene_root()
	if not root:
		_status.text = "Open a level scene to test in game."
		return
	if root.is_in_group(&"cutscene_director"):
		_status.text = "Use Play to preview this cutscene. To test in game, open a level containing the cutscene and its player spawn."
		return
	if _document.is_dirty():
		_status.text = "Save the sequence before running the scene."
		return
	var director: Node = _selected_director()
	if _document.data and _is_resource_director(director):
		var assigned: Resource = director.get("sequence_data") as Resource
		if not assigned or assigned.resource_path != _document.path:
			_status.text = "Assign the saved sequence with Edit Scene Bindings before running the scene."
			return
	EditorInterface.play_current_scene()


func _form_label(parent: VBoxContainer, title: String) -> void:
	var label: Label = Label.new()
	label.text = title
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(label)


func _number_field(parent: VBoxContainer, title: String, value: float, minimum: float, maximum: float, change: Callable, suffix: String = "s") -> SpinBox:
	_form_label(parent, title)
	var field: SpinBox = SpinBox.new()
	field.min_value = minimum
	field.max_value = maximum
	field.step = 0.001
	field.suffix = suffix
	field.set_value_no_signal(value)
	field.value_changed.connect(change)
	parent.add_child(field)
	return field


func _text_field(parent: VBoxContainer, title: String, value: String, change: Callable) -> void:
	_form_label(parent, title)
	var field: LineEdit = LineEdit.new()
	field.text = value
	field.text_submitted.connect(func(text: String) -> void: change.call(text.strip_edges()))
	field.focus_exited.connect(func() -> void:
		if not _rebuilding_form:
			change.call(field.text.strip_edges()))
	parent.add_child(field)


func _clear_form(parent: VBoxContainer) -> void:
	_rebuilding_form = true
	for child: Node in parent.get_children():
		parent.remove_child(child)
		child.queue_free()
	_rebuilding_form = false


func _refresh_clip_fields() -> void:
	_clear_form(_clip_fields)
	var beat: Beat = _beat()
	if not beat:
		_form_label(_clip_fields, "Select a clip on the timeline." if _document.data else "Open or create a sequence.")
		return
	if _timeline_view.selected.size() > 1:
		_form_label(_clip_fields, "Inspector edits the gold clip. Move, duplicate and delete affect the selection.")
	_form_label(_clip_fields, Timeline.LABELS[beat.kind])
	_text_field(_clip_fields, "Clip ID", String(beat.id), func(value: String) -> void: _change_beat(&"id", StringName(value)))
	_number_field(_clip_fields, "Start", beat.start, 0.0, _document.data.duration, func(value: float) -> void: _change_beat(&"start", value))
	if beat.kind == Beat.Kind.DIALOGUE:
		_form_label(_clip_fields, "Dialogue sequence")
		var picker: EditorResourcePicker = EditorResourcePicker.new()
		picker.base_type = "VaneDialogueSequence"
		picker.edited_resource = beat.dialogue
		picker.resource_changed.connect(func(resource: Resource) -> void: _change_beat(&"dialogue", resource as DialogueSequence))
		picker.resource_selected.connect(func(resource: Resource, inspect: bool) -> void:
			if inspect:
				EditorInterface.set_main_screen_editor("3D")
				EditorInterface.inspect_object(resource))
		_clip_fields.add_child(picker)
		_enum_field("Timing", ["Hold until finished", "Fixed window"], beat.dialogue_timing, &"dialogue_timing")
		if beat.dialogue_timing == Beat.DialogueTiming.FIXED:
			_number_field(_clip_fields, "Window", beat.duration, 0.0, _document.data.duration, func(value: float) -> void: _change_beat(&"duration", value))
	elif beat.kind in [Beat.Kind.ACTOR_CUE, Beat.Kind.PLAYER_FACING]:
		_role_field(beat, "Actor role" if beat.kind == Beat.Kind.ACTOR_CUE else "Face role (empty clears)")
		if beat.kind == Beat.Kind.ACTOR_CUE:
			_text_field(_clip_fields, "Animation cue (empty fades player overlay)", String(beat.actor_cue), func(value: String) -> void: _change_beat(&"actor_cue", StringName(value)))
			if _preview:
				_choice_field("Choose animation cue…", _preview.actor_cue_names(beat.actor_role), &"actor_cue")
			_number_field(_clip_fields, "Blend", beat.duration, 0.0, 10.0, func(value: float) -> void: _change_beat(&"duration", value))
		else:
			_number_field(_clip_fields, "Turn rate", beat.facing_rate, 0.0, 1080.0, func(value: float) -> void: _change_beat(&"facing_rate", value), "°/s")
	elif beat.has_pose():
		if beat.kind == Beat.Kind.ACTOR_MOVE:
			_role_field(beat, "Actor role")
		if beat.is_player_motion():
			_movement_picker(beat)
		if beat.kind == Beat.Kind.TRAVERSAL:
			_form_label(_clip_fields, "Approximate preview only. In game, physics and arrival checks determine timing.")
			_enum_field("Traversal", ["Walk to marker", "Follow gameplay route", "Jump to marker", "Jump along route"], beat.traversal_mode, &"traversal_mode")
			_enum_field("On timeout", ["Cancel cutscene", "Continue"], beat.timeout_policy, &"timeout_policy")
			_number_field(_clip_fields, "Scrub estimate (0 = automatic)", beat.duration, 0.0, 120.0, func(value: float) -> void: _change_beat(&"duration", value))
			_number_field(_clip_fields, "Speed (m/s)", beat.traversal_speed, 0.1, 100.0, func(value: float) -> void: _change_beat(&"traversal_speed", value), "")
			_number_field(_clip_fields, "Arrival radius (m)", beat.arrival_radius, 0.25, 10.0, func(value: float) -> void: _change_beat(&"arrival_radius", value), "")
			_number_field(_clip_fields, "Timeout", beat.traversal_timeout, 0.1, 120.0, func(value: float) -> void: _change_beat(&"traversal_timeout", value))
			_number_field(_clip_fields, "Play before holding", beat.traversal_lead_in, 0.0, 30.0, func(value: float) -> void: _change_beat(&"traversal_lead_in", value))
			if beat.follows_route():
				_number_field(_clip_fields, "Route lookahead (m)", beat.route_lookahead, 0.1, 20.0, func(value: float) -> void: _change_beat(&"route_lookahead", value), "")
				_clip_checkbox("Planar route arrival", &"route_arrival_planar", beat.route_arrival_planar)
			if beat.jumps():
				_number_field(_clip_fields, "Jump hold", beat.jump_hold, 0.01, 1.0, func(value: float) -> void: _change_beat(&"jump_hold", value))
		else:
			_motion_fields(beat)
			_attachment_fields(beat)
			if beat.kind in [Beat.Kind.PLAYER_MOVE, Beat.Kind.ACTOR_MOVE]:
				_enum_field("Cinematic path", ["Move", "Jump", "Flight", "Drop"], beat.motion, &"motion")
				if not beat.has_attachment() and beat.motion != Beat.Motion.FLIGHT:
					_clip_checkbox("Attach to ground" if beat.motion == Beat.Motion.MOVE else "Ground landing", &"attach_ground", beat.attach_ground)
					if beat.attach_ground:
						_clip_checkbox("Probe along starting up", &"ground_local_up", beat.ground_local_up)
						_number_field(_clip_fields, "Ground clearance", beat.ground_clearance, 0.0, 100.0, func(value: float) -> void: _change_beat(&"ground_clearance", value), "m")
						_number_field(_clip_fields, "Ground reach", beat.ground_reach, 0.01, 100.0, func(value: float) -> void: _change_beat(&"ground_reach", value), "m")
						_number_field(_clip_fields, "Collision layer mask", beat.ground_mask, 0.0, 4294967295.0, func(value: float) -> void: _change_beat(&"ground_mask", int(value)), "").step = 1.0
						_form_label(_clip_fields, "Static ground only. Move holds height across gaps. Add a Drop for a ledge.")
				if beat.is_jump():
					_number_field(_clip_fields, "Jump height", beat.jump_height, 0.0, maxf(1000.0, beat.jump_height), func(value: float) -> void: _change_beat(&"jump_height", value), "m")
					_clip_checkbox("Use takeoff up", &"jump_takeoff_up", beat.jump_takeoff_up)
				_form_label(_clip_fields, "R edits the path in Staging View. Zero duration places the pose instantly.")
		if beat.kind == Beat.Kind.CAMERA:
			_target_fields(beat)
			_clip_checkbox("Override FOV", &"override_fov", beat.override_fov)
			if beat.override_fov:
				_number_field(_clip_fields, "Field of view", beat.fov, 1.0, 179.0, func(value: float) -> void: _change_beat(&"fov", value), "°")
		if beat.supports_easing() and beat.space != Beat.Space.DIRECTOR:
			_pose_fields(beat)
			return
		_text_field(_clip_fields, "Marker binding", String(beat.marker), func(value: String) -> void: _change_beat(&"marker", StringName(value)))
		if beat.marker.is_empty():
			_clip_checkbox("Director-relative pose", &"use_local_pose", beat.use_local_pose)
		_pose_fields(beat)
		var director: Node = _selected_director()
		if _is_resource_director(director):
			var markers: Dictionary = director.get("marker_paths")
			if not markers.is_empty():
				var list: OptionButton = _make_picker(_clip_fields, "Choose a marker bound in the selected scene.")
				list.add_item("Choose scene marker…")
				for key: StringName in markers:
					list.add_item(String(key))
				list.item_selected.connect(func(index: int) -> void:
					if index > 0:
						_change_beat(&"marker", StringName(list.get_item_text(index)))
						_refresh_clip_fields.call_deferred())


func _movement_picker(beat: Beat) -> void:
	_form_label(_clip_fields, "Player movement")
	var picker: OptionButton = _make_picker(_clip_fields, "Cinematic follows the timeline. Gameplay uses live physics and previews approximately.")
	picker.add_item("Cinematic")
	picker.add_item("Gameplay")
	picker.select(1 if beat.kind == Beat.Kind.TRAVERSAL else 0)
	picker.item_selected.connect(_set_movement_mode)


func _set_movement_mode(index: int) -> void:
	var beat: Beat = _beat()
	if not beat or not beat.is_player_motion():
		return
	var gameplay: bool = index == 1
	if gameplay == (beat.kind == Beat.Kind.TRAVERSAL):
		return
	_document.remember()
	beat.kind = Beat.Kind.TRAVERSAL if gameplay else Beat.Kind.PLAYER_MOVE
	if not gameplay:
		if beat.jumps() and beat.motion == Beat.Motion.MOVE:
			beat.motion = Beat.Motion.JUMP
		var seconds: float = beat.duration if beat.duration > 0.0 else _timeline_view.traversal_estimates.get(beat.id, 1.0)
		beat.duration = clampf(seconds, 0.0, maxf(0.0, _document.data.duration - beat.start))
	elif beat.motion == Beat.Motion.JUMP and not beat.jumps():
		beat.traversal_mode = Beat.TraversalMode.JUMP_ALONG_ROUTE if beat.follows_route() else Beat.TraversalMode.JUMP_TO_MARKER
	_document_changed(false)
	_refresh_clip_fields.call_deferred()


func _motion_fields(beat: Beat) -> void:
	var fields: Array[SpinBox] = []
	_number_field(_clip_fields, "Duration", beat.duration, 0.0, _document.data.duration, func(value: float) -> void:
		_move_beat(_selected_beat, beat.start, value, false)
		_sync_easing_fields(fields, beat))
	for edge: int in 2:
		var field: SpinBox = _number_field(_clip_fields, "Ease in" if edge == 0 else "Ease out", 0.0, 0.0, beat.duration, func(value: float) -> void:
			var times: Vector2 = beat.easing_times()
			times[edge] = clampf(value, 0.0, maxf(0.0, beat.duration - times[1 - edge]))
			_set_easing(_selected_beat, times, false)
			_sync_easing_fields(fields, beat))
		field.tooltip_text = "Right-drag the left half of a clip for ease in or the right half for ease out."
		fields.append(field)
	_sync_easing_fields(fields, beat)
	var momentum: SpinBox = _number_field(_clip_fields, "Momentum blend", beat.momentum_time, 0.0, 3.0, func(value: float) -> void:
		_change_beat(&"momentum_time", value))
	momentum.tooltip_text = "Match speed, turn and zoom from a touching previous move. Zero disables. Cuts, gaps and snapped attachments break continuity."


func _sync_easing_fields(fields: Array[SpinBox], beat: Beat) -> void:
	var times: Vector2 = beat.easing_times()
	for edge: int in 2:
		fields[edge].set_block_signals(true)
		fields[edge].max_value = maxf(0.0, beat.duration - times[1 - edge])
		fields[edge].set_value_no_signal(times[edge])
		fields[edge].editable = beat.duration > 0.0
		fields[edge].set_block_signals(false)


func _set_easing(index: int, times: Vector2, rebuild: bool = true) -> void:
	_selected_beat = index
	var beat: Beat = _beat()
	if not beat or not beat.supports_easing() or times.is_equal_approx(beat.easing_times()):
		return
	_document.remember()
	beat.ease_in_time = times.x
	beat.ease_out_time = times.y
	_document_changed(rebuild)


func _vector_fields(title: String, value: Vector3, step: float, hint: String, change: Callable) -> void:
	_form_label(_clip_fields, title)
	for i: int in 3:
		var row: HBoxContainer = HBoxContainer.new()
		_clip_fields.add_child(row)
		var axis: Label = Label.new()
		axis.text = Staging.NAMES[i]
		axis.add_theme_color_override("font_color", Staging.COLORS[i])
		row.add_child(axis)
		var field: SpinBox = SpinBox.new()
		field.tooltip_text = hint
		field.min_value = -1000000.0
		field.max_value = 1000000.0
		field.allow_greater = true
		field.allow_lesser = true
		field.step = step
		field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		field.set_value_no_signal(value[i])
		field.value_changed.connect(change.bind(i))
		row.add_child(field)


func _pose_fields(beat: Beat) -> void:
	var offset: Transform3D = beat.pose_offset
	var angles: Vector3 = offset.basis.get_euler()
	var rotation: Array[float] = [angles.x, angles.y, angles.z]
	_vector_fields("Position offset", offset.origin, 0.001, "Position in the selected reference space.", func(value: float, i: int) -> void:
		var pose: Transform3D = beat.pose_offset
		pose.origin[i] = value
		_change_beat(&"pose_offset", pose))
	_vector_fields("Rotation offset (°)", angles * (180.0 / PI), 0.01, "Rotation in the selected reference space in degrees.", func(value: float, i: int) -> void:
		var pose: Transform3D = beat.pose_offset
		rotation[i] = deg_to_rad(value)
		pose.basis = Basis.from_euler(Vector3(rotation[0], rotation[1], rotation[2])) * Basis.from_scale(offset.basis.get_scale())
		_change_beat(&"pose_offset", pose))
	if beat.supports_easing():
		_button(_clip_fields, "Reset handles" if beat.is_jump() or beat.motion == Beat.Motion.DROP else "Straighten path", _reset_path, "Reset both Bézier handles without changing timing or shot poses.")
		for property: StringName in [&"path_departure", &"path_arrival"]:
			var title: String = "Departure handle" if property == &"path_departure" else "Arrival handle"
			_vector_fields(title, beat.get(property), 0.001, "Director-space displacement from the base path. Requires a nonzero duration.", func(value: float, i: int) -> void:
				var handle: Vector3 = beat.get(property)
				handle[i] = value
				_change_beat(property, handle))


func _clip_checkbox(title: String, property: StringName, enabled: bool) -> void:
	var checkbox: CheckBox = CheckBox.new()
	checkbox.text = title
	checkbox.button_pressed = enabled
	checkbox.toggled.connect(func(value: bool) -> void:
		_change_beat(property, value)
		_refresh_clip_fields.call_deferred())
	_clip_fields.add_child(checkbox)


func _role_field(beat: Beat, title: String) -> void:
	_text_field(_clip_fields, title, String(beat.actor_role), func(value: String) -> void:
		if beat.actor_role != StringName(value):
			_change_beat(&"actor_role", StringName(value))
			_refresh_clip_fields.call_deferred())
	_choice_field("Choose actor…", _actor_choices(), &"actor_role")


func _actor_choices() -> PackedStringArray:
	var choices: PackedStringArray = ["player", "buddy"]
	var director: Node = _selected_director()
	if director:
		var actors: Dictionary = director.get("actor_paths")
		for role: StringName in actors:
			if not choices.has(String(role)):
				choices.append(String(role))
	if director is RuntimeDirector:
		var roots: Dictionary = director.get("actor_motion_paths")
		for role: StringName in roots:
			if not choices.has(role):
				choices.append(role)
	return choices


func _target_fields(beat: Beat) -> void:
	_enum_field("Camera target", ["Free rotation", "Actor", "Marker", "World point"], beat.aim, &"aim")
	if beat.aim == Beat.Aim.FREE:
		return
	if beat.aim == Beat.Aim.ACTOR:
		_text_field(_clip_fields, "Target role", String(beat.aim_role), func(value: String) -> void: _change_beat(&"aim_role", StringName(value)))
		_choice_field("Choose actor…", _actor_choices(), &"aim_role")
	elif beat.aim == Beat.Aim.MARKER:
		_text_field(_clip_fields, "Target marker", String(beat.aim_marker), func(value: String) -> void: _change_beat(&"aim_marker", StringName(value)))
		var director: Node = _selected_director()
		if director is RuntimeDirector:
			_choice_field("Choose target marker…", PackedStringArray(director.marker_paths.keys()), &"aim_marker")
	_vector_fields("World point" if beat.aim == Beat.Aim.POINT else "Target offset", beat.aim_offset, 0.001, "World coordinates for a fixed point, local axes for an actor or marker.", func(value: float, axis: int) -> void:
		var offset: Vector3 = beat.aim_offset
		offset[axis] = value
		_change_beat(&"aim_offset", offset))
	_number_field(_clip_fields, "Tracking strength", beat.aim_strength * 100.0, 0.0, 100.0, func(value: float) -> void: _change_beat(&"aim_strength", value / 100.0), "%")
	_number_field(_clip_fields, "Track in", beat.aim_in, 0.0, 60.0, func(value: float) -> void: _change_beat(&"aim_in", value))
	_number_field(_clip_fields, "Track out", beat.aim_out, 0.0, 60.0, func(value: float) -> void: _change_beat(&"aim_out", value))
	_form_label(_clip_fields, "Edit Shot adjusts the base pose. Zero track out keeps tracking until the next shot.")


func _choice_field(prompt: String, choices: PackedStringArray, property: StringName) -> void:
	if choices.is_empty():
		return
	var picker: OptionButton = _make_picker(_clip_fields, prompt)
	picker.add_item(prompt)
	for option: String in choices:
		picker.add_item(option)
	picker.item_selected.connect(func(index: int) -> void:
		if index > 0:
			_change_beat(property, StringName(picker.get_item_text(index)))
			_refresh_clip_fields.call_deferred())


func _attachment_fields(beat: Beat) -> void:
	_enum_field("Reference space", ["Director / marker", "World", "Node", "Actor", "Bone", "Path"], beat.space, &"space")
	if not beat.has_attachment():
		return
	var director: Node3D = _selected_director() as Node3D
	if beat.space == Beat.Space.ACTOR:
		_text_field(_clip_fields, "Parent role", String(beat.attachment_role), func(value: String) -> void: _change_beat(&"attachment_role", StringName(value)))
		var roles: PackedStringArray = ["player"]
		if _is_resource_director(director):
			for key: StringName in [&"actor_paths", &"actor_motion_paths"]:
				var mappings: Dictionary = director.get(key)
				for role: StringName in mappings:
					if not roles.has(role):
						roles.append(role)
		_choice_field("Choose parent…", roles, &"attachment_role")
	else:
		_node_field(director, "Target relative to Director", &"attachment_node", beat.attachment_node, {Beat.Space.PATH: "Path3D", Beat.Space.BONE: "Skeleton3D"}.get(beat.space, "Node3D"))
	if beat.space == Beat.Space.BONE:
		_text_field(_clip_fields, "Bone", String(beat.attachment_bone), func(value: String) -> void: _change_beat(&"attachment_bone", StringName(value)))
		var skeleton: Skeleton3D = RuntimeDirector.Attachment.target(director, beat) as Skeleton3D if director else null
		if skeleton:
			var names: PackedStringArray = []
			for i: int in skeleton.get_bone_count():
				names.append(skeleton.get_bone_name(i))
			_choice_field("Choose bone…", names, &"attachment_bone")
	if beat.space == Beat.Space.PATH:
		_number_field(_clip_fields, "Start distance", beat.path_start, 0.0, 100000.0, func(value: float) -> void: _change_beat(&"path_start", value), "m")
		_number_field(_clip_fields, "End distance", beat.path_end, 0.0, 100000.0, func(value: float) -> void: _change_beat(&"path_end", value), "m")
	if _preview and _preview.motion_paths_cache.has(beat) and _preview.motion_paths_cache[beat].has("entry_offset"):
		_button(_clip_fields, "Match starting offset", _match_parent_offset, "Keep the original spacing and facing relative to the parent for this ride.")
	_clip_checkbox("Keep world pose on entry", &"keep_world_pose", beat.keep_world_pose)
	_clip_checkbox("Inherit position", &"inherit_position", beat.inherit_position)
	_clip_checkbox("Inherit rotation", &"inherit_rotation", beat.inherit_rotation)
	_clip_checkbox("Inherit parent velocity", &"inherit_velocity", beat.inherit_velocity)
	_clip_checkbox("Keep relative momentum", &"preserve_momentum", beat.preserve_momentum)
	_number_field(_clip_fields, "Attach blend", beat.blend_in, 0.0, 60.0, func(value: float) -> void: _change_beat(&"blend_in", value))
	_number_field(_clip_fields, "Detach blend", beat.blend_out, 0.0, 60.0, func(value: float) -> void: _change_beat(&"blend_out", value))
	_form_label(_clip_fields, "Offsets use the parent frame. Velocity carries into the next adjacent move.")
	_node_field(director, "Optional reference mixer", &"attachment_mixer", beat.attachment_mixer, "AnimationPlayer")
	if beat.attachment_mixer:
		_text_field(_clip_fields, "Reference animation", String(beat.attachment_clip), func(value: String) -> void: _change_beat(&"attachment_clip", StringName(value)))
		var mixer: AnimationPlayer = RuntimeDirector.Attachment.source_player(director, beat) if director else null
		if mixer:
			_choice_field("Sample animation…", mixer.get_animation_list(), &"attachment_clip")
	if director:
		var issue: String = RuntimeDirector.Attachment.problem(director, beat)
		if issue:
			_form_label(_clip_fields, issue)


func _match_parent_offset() -> void:
	var beat: Beat = _beat()
	if beat and _preview and _preview.motion_paths_cache.has(beat):
		_change_beat(&"pose_offset", _preview.motion_paths_cache[beat].entry_offset)
		_refresh_clip_fields.call_deferred()


func _node_field(director: Node3D, title: String, property: StringName, path: NodePath, type: String) -> void:
	var apply: Callable = func(value: String) -> void:
		if not _beat() or _beat().get(property) == NodePath(value):
			return
		if property == &"attachment_mixer" and not value:
			_document.remember()
			_beat().attachment_mixer = NodePath()
			_beat().attachment_clip = &""
			_document_changed(false)
		else:
			_change_beat(property, NodePath(value))
		_refresh_clip_fields.call_deferred()
	_text_field(_clip_fields, title, String(path), apply)
	if director:
		var picker: OptionButton = _make_picker(_clip_fields, "Select a child or enter a relative path above.")
		picker.add_item("Choose %s…" % type)
		for node: Node in director.find_children("*", type, true, false):
			picker.add_item(String(director.get_path_to(node)))
		picker.item_selected.connect(func(index: int) -> void:
			if index:
				apply.call(picker.get_item_text(index)))


func _handoff_option(title: String, property: StringName, options: PackedStringArray) -> void:
	_form_label(_sequence_fields, title)
	var picker: OptionButton = _make_picker(_sequence_fields, "Applied on completion or skip from a cinematic final pose.")
	for option: String in options:
		picker.add_item(option)
	picker.select(_document.data.get(property))
	picker.item_selected.connect(func(index: int) -> void:
		_change_exit(property, index)
		_refresh_sequence_fields.call_deferred())


func _change_exit(property: StringName, value: Variant) -> void:
	if _document.data.get(property) != value:
		_document.remember()
		_document.data.set(property, value)
		_document_changed(false)


func _refresh_sequence_fields() -> void:
	_clear_form(_sequence_fields)
	if not _document.data:
		return
	_handoff_option("Gameplay exit velocity", &"exit_velocity", ["Stop", "Cinematic velocity", "Entry velocity", "Custom launch", "Parent velocity"])
	if _document.data.exit_velocity == SequenceData.ExitVelocity.CUSTOM:
		for i: int in 3:
			_number_field(_sequence_fields, "Launch " + Staging.NAMES[i], _document.data.launch_velocity[i], -10000.0, 10000.0, func(value: float) -> void:
				var velocity: Vector3 = _document.data.launch_velocity
				velocity[i] = value
				_change_exit(&"launch_velocity", velocity), "m/s")
	_handoff_option("Exit contact", &"exit_contact", ["Keep current", "Grounded", "Airborne"])
	_number_field(_sequence_fields, "Camera and FOV blend", _document.data.camera_return, 0.0, 3.0, func(value: float) -> void: _change_exit(&"camera_return", value))
	_form_label(_sequence_fields, "Gameplay adopts the last shot’s direction. Zero seconds cuts directly to the gameplay lens.")
	_number_field(_sequence_fields, "Timeline duration", _document.data.duration, 0.01, 600.0, _set_sequence_duration)
	_text_field(_sequence_fields, "Required roles (comma-separated)", ", ".join(PackedStringArray(_document.data.required_roles)), _set_required_roles)
	_text_field(_sequence_fields, "Dialogue flags (comma-separated)", ", ".join(_document.data.dialogue_flags), _set_flags)


func _enum_field(title: String, options: PackedStringArray, selected: int, property: StringName) -> void:
	_form_label(_clip_fields, title)
	var picker: OptionButton = OptionButton.new()
	for option: String in options:
		picker.add_item(option)
	picker.select(selected)
	picker.item_selected.connect(func(index: int) -> void:
		_change_beat(property, index)
		_refresh_clip_fields.call_deferred())
	_clip_fields.add_child(picker)


func _beat() -> Beat:
	return _document.data.beats[_selected_beat] if _document.data and _selected_beat >= 0 and _selected_beat < _document.data.beats.size() else null


func _select_beat(index: int) -> void:
	_selected_beat = index
	_refresh_document()
	_inspector_tabs.current_tab = 0
	if _beat():
		_seek(_beat().start)


func _change_beat(property: StringName, value: Variant) -> void:
	var beat: Beat = _beat()
	if not beat or beat.get(property) == value:
		return
	_document.remember()
	beat.set(property, value)
	_document_changed(false)


func _move_beat(index: int, start: float, duration: float, rebuild: bool = true) -> void:
	_selected_beat = index
	var beat: Beat = _beat()
	if not beat:
		return
	_document.remember()
	beat.start = start
	beat.duration = duration
	if beat.supports_easing():
		var times: Vector2 = beat.easing_times()
		beat.ease_in_time = times.x
		beat.ease_out_time = times.y
	_document_changed(rebuild)
	if rebuild:
		_seek(start)


func _unique_beat_id(kind: int) -> StringName:
	var prefix: String = Timeline.LABELS[kind].to_lower().replace(" ", "_")
	var used: Dictionary = {}
	for beat: Beat in _document.data.beats:
		if beat:
			used[beat.id] = true
	var suffix: int = 1
	while used.has(StringName("%s_%s" % [prefix, suffix])):
		suffix += 1
	return StringName("%s_%s" % [prefix, suffix])


func _add_beat(kind: int) -> void:
	if not _document.data:
		return
	var beat: Beat = Beat.new()
	beat.kind = kind as Beat.Kind
	beat.id = _unique_beat_id(kind)
	beat.start = minf(_time, maxf(0.0, _document.data.duration - FRAME_TIME))
	if kind == Beat.Kind.PLAYER_MOVE:
		beat.duration = minf(1.0, _document.data.duration - beat.start)
	var director: Node = _selected_director()
	if _is_resource_director(director):
		var actors: Dictionary = director.get("actor_paths")
		if kind in [Beat.Kind.ACTOR_MOVE, Beat.Kind.ACTOR_CUE, Beat.Kind.PLAYER_FACING] and not actors.is_empty():
			beat.actor_role = actors.keys().front()
	if beat.has_pose() and _is_resource_director(director):
		var bindings: Dictionary = director.get("marker_paths")
		if bindings.size() == 1 and kind != Beat.Kind.ACTOR_MOVE:
			beat.marker = bindings.keys().front()
		else:
			beat.use_local_pose = true
			var source: Node3D = director.get("shot_camera" if kind == Beat.Kind.CAMERA else "player_pose") as Node3D
			if kind == Beat.Kind.ACTOR_MOVE:
				source = RuntimeDirector.motion_actor(director, beat.actor_role)
			if source:
				beat.pose_offset = (director as Node3D).global_transform.affine_inverse() * source.global_transform
	_append_beat(beat)


func _append_beat(beat: Beat) -> void:
	_document.remember()
	_document.data.beats.append(beat)
	_selected_beat = _document.data.beats.size() - 1
	_document_changed()
	_inspector_tabs.current_tab = 0


func _move_group(delta: float) -> void:
	if not _beat() or is_zero_approx(delta):
		return
	_document.remember()
	for index: int in _timeline_view.selected:
		_document.data.beats[index].start += delta
	_document_changed()
	_seek(_beat().start)


func _duplicate_beat() -> void:
	if not _beat():
		return
	var data: SequenceData = _document.data
	var first: float = data.duration
	var last: float = 0.0
	var originals: Array[int] = _timeline_view.selected.duplicate()
	for index: int in originals:
		var beat: Beat = data.beats[index]
		first = minf(first, beat.start)
		last = maxf(last, maxf(RuntimeDirector.authored_end(beat), beat.start + FRAME_TIME))
	# Advance past occupied intervals on the affected channels.
	var offset: float = last - first
	var blocked: Array[Vector2] = []
	for occupied: Beat in data.beats:
		if not occupied:
			continue
		for index: int in originals:
			var source: Beat = data.beats[index]
			if source.kind != occupied.kind or (source.kind == Beat.Kind.ACTOR_MOVE and source.actor_role != occupied.actor_role):
				continue
			var end: float = maxf(RuntimeDirector.authored_end(occupied), occupied.start + FRAME_TIME)
			if end - source.start > offset:
				var source_end: float = maxf(RuntimeDirector.authored_end(source), source.start + FRAME_TIME)
				blocked.append(Vector2(occupied.start - source_end, end - source.start))
	blocked.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.x < b.x)
	for interval: Vector2 in blocked:
		if interval.x >= offset - 0.00001:
			break
		offset = maxf(offset, interval.y)
	_document.remember()
	_timeline_view.selected.clear()
	for index: int in originals:
		var copy: Beat = data.beats[index].duplicate() as Beat
		copy.id = _unique_beat_id(copy.kind)
		copy.start += offset
		_timeline_view.selected.append(data.beats.size())
		data.beats.append(copy)
	data.duration = maxf(data.duration, last + offset)
	_selected_beat = _timeline_view.selected.back()
	_document_changed()
	_seek(_beat().start)
	_timeline_view.reveal_selection.call_deferred()


func _delete_beat() -> void:
	if not _beat():
		return
	_document.remember()
	var indices: Array[int] = _timeline_view.selected.duplicate()
	indices.sort()
	indices.reverse()
	for index: int in indices:
		_document.data.beats.remove_at(index)
	_timeline_view.selected.clear()
	_selected_beat = -1
	_document_changed()


func _set_sequence_duration(value: float) -> void:
	if not is_equal_approx(value, _document.data.duration):
		_document.remember()
		_document.data.duration = value
		_document_changed(false)


func _set_required_roles(value: String) -> void:
	var roles: Array[StringName] = []
	for name: String in _tokens(value):
		roles.append(StringName(name))
	if roles != _document.data.required_roles:
		_document.remember()
		_document.data.required_roles = roles
		_document_changed(false)


func _set_flags(value: String) -> void:
	var flags: PackedStringArray = _tokens(value)
	if flags != _document.data.dialogue_flags:
		_document.remember()
		_document.data.dialogue_flags = flags
		_document_changed(false)


func _tokens(value: String) -> PackedStringArray:
	var tokens: PackedStringArray = []
	for piece: String in value.split(",", false):
		var trimmed: String = piece.strip_edges()
		if not trimmed.is_empty() and not tokens.has(trimmed):
			tokens.append(trimmed)
	return tokens


func _undo() -> void:
	if _document.can_undo():
		_document.undo()
		_selected_beat = mini(_selected_beat, _document.data.beats.size() - 1)
		_document_changed()


func _redo() -> void:
	if _document.can_redo():
		_document.redo()
		_selected_beat = mini(_selected_beat, _document.data.beats.size() - 1)
		_document_changed()


func _document_changed(rebuild_forms: bool = true) -> void:
	_refresh_document(rebuild_forms)
	if _preview and _is_resource_director(_selected_director()):
		_seek(_time)
		_preview.update_draft(_document.data)
		_refresh_preview_rows()
	_seek(_time)


func _validate() -> void:
	var issues: PackedStringArray = []
	var data: SequenceData = _document.data
	var director: Node = _selected_director()
	if not data:
		issues.append("Open or create a cutscene sequence first.")
	else:
		var starts: Dictionary[String, float] = {}
		var ids: Dictionary[StringName, bool] = {}
		var fixed_end: float = -1.0
		var event_start: float = -1.0
		var resource_setup: bool = _is_resource_director(director)
		if resource_setup:
			issues.append_array(RuntimeDirector.attachment_errors(director, data))
		issues.append_array(RuntimeDirector.movement_errors(data, resource_setup and bool(director.get("gameplay_movement"))))
		if not resource_setup:
			issues.append("Choose a resource cutscene to validate scene bindings.")
		for missing: Beat in data.beats:
			if not missing:
				issues.append("Sequence contains an empty clip.")
		for beat: Beat in RuntimeDirector.ordered_beats(data):
			if beat.id.is_empty() or ids.has(beat.id):
				issues.append("Each clip needs a unique ID.")
			ids[beat.id] = true
			var stop: float = RuntimeDirector.authored_end(beat)
			if beat.start >= data.duration or (stop > data.duration and not is_equal_approx(stop, data.duration)):
				issues.append("%s extends beyond the timeline." % beat.id)
			if beat.kind == Beat.Kind.DIALOGUE or beat.kind == Beat.Kind.TRAVERSAL:
				if beat.start < fixed_end or beat.start == event_start:
					issues.append("%s overlaps a dialogue or traversal cue." % beat.id)
				event_start = beat.start
			if beat.kind == Beat.Kind.DIALOGUE:
				if not beat.dialogue:
					issues.append("%s needs a dialogue sequence." % beat.id)
				if beat.dialogue_timing == Beat.DialogueTiming.FIXED and beat.duration <= 0.0:
					issues.append("%s needs a positive fixed window." % beat.id)
				if beat.dialogue_timing == Beat.DialogueTiming.FIXED:
					fixed_end = maxf(fixed_end, beat.start + beat.duration)
			elif beat.kind == Beat.Kind.ACTOR_CUE:
				if beat.actor_role.is_empty() or (beat.actor_cue.is_empty() and beat.actor_role != &"player"):
					issues.append("%s needs an actor role and animation cue." % beat.id)
			elif beat.has_pose():
				if (resource_setup and not RuntimeDirector.has_pose_binding(director, beat)) or (not resource_setup and beat.marker.is_empty() and not beat.use_local_pose):
					issues.append("%s needs a valid marker binding." % beat.id)
				if beat.kind == Beat.Kind.TRAVERSAL:
					if resource_setup and bool(director.get("skippable")) and not director.get("gameplay_skip_pose"):
						issues.append("Assign a Gameplay Skip Pose for %s." % beat.id)
					if resource_setup and beat.follows_route():
						var route: Path3D = director.get("gameplay_route") as Path3D
						if not route or not route.curve or route.curve.get_baked_length() <= 0.0:
							issues.append("Assign a Gameplay Route with a curve for %s." % beat.id)
					fixed_end = maxf(fixed_end, stop)
					continue
				if beat.kind == Beat.Kind.ACTOR_MOVE and resource_setup and not RuntimeDirector.motion_actor(director, beat.actor_role):
					issues.append("%s needs a bound actor transform." % beat.id)
				var channel: String = "%d:%s" % [beat.kind, beat.actor_role if beat.kind == Beat.Kind.ACTOR_MOVE else &""]
				var previous: float = starts.get(channel, 0.0)
				if beat.start < previous and not is_equal_approx(beat.start, previous):
					issues.append("%s overlaps another clip on its track." % beat.id)
				starts[channel] = maxf(previous, stop)
		if resource_setup:
			var actors: Dictionary = director.get("actor_paths")
			for role: StringName in data.required_roles:
				if role not in [&"player", &"buddy"] and _binding_label(director, actors.get(role, NodePath())) == "Missing":
					issues.append("Required actor '%s' has no scene binding." % role)
	_validation_dialog.dialog_text = "No issues found." if issues.is_empty() else "\n".join(issues)
	_validation_dialog.popup_centered()
