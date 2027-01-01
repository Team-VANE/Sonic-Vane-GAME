extends Panel

signal closed

const ACCENT: Color = Color("60d6ff")
const PENDING: Color = Color("ffda85")
const MUTED: Color = Color("afc9e5")
const PRESET_HELP: String = "Choosing a preset sets Fixed mode. Switch back to Automatic before applying to start the cycle with this preset."
const RESET_HELP: String = "Restore starting conditions, modes and normal speeds on Apply. Random starts will be rolled again."
const RATE_LABELS: Dictionary = {
	"weather_frequency": "Weather frequency",
	"transition_speed": "Transition speed",
	"time_speed": "Time speed",
}

var resolve_target: Callable
var _state: Dictionary = {}
var _changes: Dictionary = {}
var _before_reset: Dictionary = {}
var _message: String = ""
var _held_preset: String = ""
var _held_hour: float = -1.0
var _preview_rng: RandomNumberGenerator = RandomNumberGenerator.new()
## Rate selectors keyed by the corresponding environment setting.
var _rates: Dictionary[String, OptionButton] = {}
## Stages an alternative preset without advancing the scheduler.
var _random_weather: Button
## Stages a different local time in quarter-hour steps.
var _random_time: Button
## Environment selected by the terminal's scene branch.
var _target: EnvironmentWeatherSystem
## Constrains both pages after text wrapping and theme changes.
var _content: MarginContainer
## Main controls retained while confirming changes.
var _editor: VBoxContainer
## Focus scope for the exit decision.
var _confirm: VBoxContainer
## Safe default action on the confirmation screen.
var _cancel: Button
## Conditions currently active in the world.
var _live: Label
## Pending edits and apply feedback.
var _status: Label
## Explanation for the focused or hovered control.
var _help: Label
## Automatic scheduling or a fixed preset.
var _weather_mode: OptionButton
## Presets supported by the current level.
var _preset: OptionButton
## Clock progression or a fixed hour.
var _time_mode: OptionButton
## Local solar hour in quarter-hour increments.
var _hour: HSlider
## Local time selected by the slider.
var _hour_value: Label
## Stages or undoes a return to authored defaults.
var _reset: Button
## Commits pending edits without leaving the editor.
var _apply: Button
## Summary shown before leaving the editor.
var _summary: Label


func _exit_tree() -> void:
	MenuNavigation.forget_focus(_editor)
	MenuNavigation.forget_focus(_confirm)


func _ready() -> void:
	_target = resolve_target.call()
	_content = MarginContainer.new()
	add_child(_content)
	_editor = VBoxContainer.new()
	_content.add_child(_editor)
	_editor.add_theme_constant_override("separation", 8)
	_label(_editor, "Weather & Time", 25, ACCENT)
	_live = _label(_editor, "", 16)
	var list: VBoxContainer = _scroll_body(_editor)
	_status = _label(_editor, "", 15, PENDING)
	_help = _label(_editor, "", 16, MUTED)
	_help.custom_minimum_size.y = 52.0
	var actions: HBoxContainer = HBoxContainer.new()
	actions.add_theme_constant_override("separation", 10)
	_editor.add_child(actions)
	if _target:
		_state = _target.get_terminal_weather_state()
		_build_settings(list)
		_apply = _button(actions, "Apply", _apply_changes.bind(false), "Save the pending changes and stay on this screen.")
	else:
		_live.text = "No weather system is available here."
	_button(actions, "Back", go_back, "Return to the terminal. You can review unsaved changes before leaving.")
	_build_confirmation()
	get_parent().resized.connect(_layout)
	_layout()
	_settle_layout()
	if _target:
		_refresh()
		var timer: Timer = Timer.new()
		timer.wait_time = 0.5
		add_child(timer)
		timer.timeout.connect(_refresh)
		timer.start()


func _settle_layout() -> void:
	await get_tree().process_frame
	if is_visible_in_tree():
		_layout()


func _layout() -> void:
	var available: Vector2 = get_parent().size
	var margin: float = clampf(floorf((available.y - 840.0) / 4.0), 10.0, 22.0)
	var height: float = 460.0 if _confirm.visible else 900.0
	size = (available - Vector2.ONE * margin * 2.0).min(Vector2(720.0, height))
	position = ((available - size) * 0.5).round()
	_content.position = Vector2.ONE * margin
	_content.size = size - Vector2.ONE * margin * 2.0
	for page: VBoxContainer in [_editor, _confirm]:
		page.add_theme_constant_override("separation", 4 if available.y < 540.0 else 8)
	_help.custom_minimum_size.y = 48.0 if available.y < 540.0 else 56.0
	_help.add_theme_font_size_override("font_size", 14 if available.y < 540.0 else 16)
	var focus: Control = get_viewport().gui_get_focus_owner()
	if focus and is_ancestor_of(focus):
		MenuNavigation.restore_focus.call_deferred()


func _scroll_body(page: VBoxContainer) -> VBoxContainer:
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.follow_focus = true
	scroll.resized.connect(func() -> void:
		var focus: Control = get_viewport().gui_get_focus_owner()
		if focus and scroll.is_ancestor_of(focus):
			scroll.ensure_control_visible(focus)
	)
	page.add_child(scroll)
	var list: VBoxContainer = VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 8)
	scroll.add_child(list)
	return list


func _label(parent: Control, text: String, font_size: int, tint: Color = Color.WHITE) -> Label:
	var label: Label = Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", tint)
	parent.add_child(label)
	return label


func _describe(control: Control, description: String) -> void:
	control.tooltip_text = description
	control.mouse_entered.connect(func() -> void: _help.text = control.tooltip_text)
	control.mouse_exited.connect(func() -> void:
		var focus: Control = get_viewport().gui_get_focus_owner()
		if focus and _editor.is_ancestor_of(focus):
			_help.text = focus.tooltip_text
	)


func _button(parent: Control, title: String, callback: Callable, description: String = "") -> Button:
	var button: Button = Button.new()
	button.text = title
	button.custom_minimum_size.y = 44.0
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.pressed.connect(callback)
	parent.add_child(button)
	if description:
		_describe(button, description)
	return button


func _row(parent: Control, title: String, control: Control, description: String) -> void:
	var row: HBoxContainer = HBoxContainer.new()
	parent.add_child(row)
	var label: Label = _label(row, title, 16)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	control.custom_minimum_size.y = 46.0
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	control.size_flags_stretch_ratio = 1.5
	row.add_child(control)
	_describe(control, description)


func _mode(parent: Control, title: String, active: String, description: String) -> OptionButton:
	var mode: OptionButton = OptionButton.new()
	mode.fit_to_longest_item = false
	mode.add_item(active)
	mode.add_item("Fixed")
	_row(parent, title, mode, description)
	return mode


func _section(list: Control, title: String, shared: bool) -> void:
	var header: HBoxContainer = HBoxContainer.new()
	list.add_child(header)
	var heading: Label = _label(header, title, 17, ACCENT)
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var scope: Label = _label(header, "Shared across levels" if shared else "This level only", 14, MUTED)
	scope.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scope.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT


func _add_rate(list: VBoxContainer, key: String, choices: Array[float], description: String) -> void:
	var selector: OptionButton = OptionButton.new()
	selector.name = key
	selector.fit_to_longest_item = false
	for rate: float in choices:
		var text: String = str(rate).trim_suffix(".0") + "×"
		if rate == 1.0:
			text = "Normal (1×)"
		elif rate == 0.0:
			text = "Instant"
		selector.add_item(text)
		selector.set_item_metadata(selector.item_count - 1, rate)
	_row(list, RATE_LABELS[key], selector, description)
	_rates[key] = selector
	selector.item_selected.connect(func(index: int) -> void:
		_stage(key, selector.get_item_metadata(index))
		_refresh()
	)


func _build_settings(list: VBoxContainer) -> void:
	_section(list, "WEATHER", _state.shared_weather)
	if _state.presets.is_empty():
		_label(list, "This level controls its own weather.", 16, MUTED)
	else:
		_weather_mode = _mode(list, "Weather mode", "Automatic", "Automatic cycles through allowed presets. Fixed holds one preset until you change it.")
		_weather_mode.item_selected.connect(_set_mode.bind("dynamic"))
		_preset = OptionButton.new()
		_preset.name = "WeatherPreset"
		_preset.fit_to_longest_item = false
		_preset.allow_reselect = true
		for preset: Dictionary in _state.presets:
			_preset.add_item(preset.name)
			_preset.get_popup().set_item_tooltip(_preset.item_count - 1, preset.get("description", ""))
		_row(list, "Preset", _preset, PRESET_HELP)
		_preset.item_selected.connect(_select_preset)
		_add_rate(list, "weather_frequency", EnvironmentWeatherSystem.WEATHER_FREQUENCIES, "At 2× the wait between automatic changes is halved. Fixed weather pauses the countdown.")
		_add_rate(list, "transition_speed", EnvironmentWeatherSystem.TRANSITION_SPEEDS, "Controls new preset blends. At 2× they take half as long. Instant skips the blend. Active blends finish normally.")
		_random_weather = _button(list, "Randomise weather", _roll_weather, "Stage a different allowed preset using day or night odds. Your weather mode stays the same.")
	if _state.has_time:
		_section(list, "TIME", _state.shared_time)
		_time_mode = _mode(list, "Time mode", "Progressing", "Progressing advances the clock. Fixed holds the selected time. Weather runs independently.")
		_time_mode.item_selected.connect(_set_mode.bind("progression"))
		_hour = HSlider.new()
		_hour.name = "TimeOfDay"
		_hour.max_value = 23.75
		_hour.step = 0.25
		_row(list, "Local time", _hour, "Adjust in 15-minute steps with left or right. Choose Fixed to keep the clock at this time.")
		_hour_value = _label(_hour.get_parent(), "", 17, ACCENT)
		_hour_value.autowrap_mode = TextServer.AUTOWRAP_OFF
		_hour.value_changed.connect(_set_hour)
		_add_rate(list, "time_speed", EnvironmentWeatherSystem.TIME_SPEEDS, "At 2× the clock runs twice as fast. Fixed time stays paused. Weather timing and gameplay speed are unchanged.")
		_random_time = _button(list, "Randomise time", _roll_time, "Stage a random time in 15-minute steps. Your time mode stays the same.")
	if _preset or _hour:
		_reset = _button(list, "Restore level defaults", _toggle_reset, RESET_HELP)


func _build_confirmation() -> void:
	_confirm = VBoxContainer.new()
	_content.add_child(_confirm)
	_confirm.hide()
	_label(_confirm, "Unsaved changes", 25, ACCENT)
	var list: VBoxContainer = _scroll_body(_confirm)
	_summary = _label(list, "", 17)
	_button(list, "Apply", _apply_changes.bind(true))
	_button(list, "Discard", closed.emit)
	_cancel = _button(list, "Cancel", _resume)
	_label(list, "Apply saves and exits. Discard exits without saving. Cancel returns to editing.", 16, MUTED)


func navigation_scope() -> Dictionary:
	if _confirm.visible:
		return {"root": _confirm, "page": "weather_confirm", "default": _cancel, "cancel": _resume}
	return {"root": _editor, "page": "weather", "description": _help, "cancel": go_back}


func _reset_pending() -> bool:
	return _changes.has("reset_weather") or _changes.has("reset_time")


func _stage(key: String, value: Variant) -> void:
	if value == _state[key]:
		_changes.erase(key)
	else:
		_changes[key] = value
	_message = ""


func _set_mode(index: int, key: String) -> void:
	_stage(key, index == 0)
	if key == "dynamic":
		_held_preset = _state.weather_id if _changes.has(key) and index == 1 else ""
	else:
		_held_hour = _state.hour if _changes.has(key) and index == 1 else -1.0
	_refresh()


func _select_preset(index: int) -> void:
	if _state.sky_override:
		_changes["weather_id"] = _state.presets[index].id
	else:
		_stage("weather_id", _state.presets[index].id)
	_set_mode(1, "dynamic")


func _set_hour(hour: float) -> void:
	var original: float = _held_hour if _held_hour >= 0.0 else _state.hour
	if is_equal_approx(hour, minf(snappedf(original, _hour.step), _hour.max_value)):
		_changes.erase("hour")
		_message = ""
	else:
		_stage("hour", hour)
	_refresh()


func _roll_weather() -> void:
	if not is_instance_valid(_target):
		return
	var excluded: StringName = &""
	if _preset.selected >= 0:
		excluded = StringName(_state.presets[_preset.selected].id)
	var picked: StringName = _target.random_terminal_preset(_preview_rng, excluded)
	if picked:
		_stage("weather_id", String(picked))
	else:
		_message = "No other eligible preset is available right now."
	_refresh()


func _roll_time() -> void:
	var current: int = roundi(_hour.value / _hour.step)
	var slot: int = (current + _preview_rng.randi_range(1, 95)) % 96
	_set_hour(float(slot) * _hour.step)


func _toggle_reset() -> void:
	if _reset_pending():
		_changes = _before_reset
		_before_reset = {}
	else:
		_before_reset = _changes
		_changes = {}
		if _preset:
			_changes["reset_weather"] = true
		if _hour:
			_changes["reset_time"] = true
	_reset.tooltip_text = "Return to your previous edits without applying the defaults." if _reset_pending() else RESET_HELP
	_help.text = _reset.tooltip_text
	_message = ""
	_refresh()


func _format_time(hour: float) -> String:
	var minutes: int = roundi(wrapf(hour, 0.0, 24.0) * 60.0) % 1440
	return "%02d:%02d" % [minutes / 60, minutes % 60]


func _conditions() -> String:
	var parts: PackedStringArray = []
	if _preset:
		for preset: Dictionary in _state.presets:
			if preset.id == _state.weather_id:
				parts.append(preset.name)
				break
		if _state.sky_override:
			parts.append("Level sky override")
		if _state.transition_remaining > 0.0:
			parts.append("Blending · %ds left" % ceili(_state.transition_remaining))
		elif _state.dynamic:
			var seconds: int = ceili(_state.duration_remaining)
			parts.append("Next check in %d:%02d" % [seconds / 60, seconds % 60])
		else:
			parts.append("Fixed weather")
	if _hour:
		parts.append(_format_time(_state.hour) + ("" if _state.progression else " fixed"))
	return "Live   ·   " + "   ·   ".join(parts) if parts else "Level-controlled environment"


func _refresh() -> void:
	if not is_instance_valid(_target):
		_state.editable = false
	else:
		_state = _target.get_terminal_weather_state()
	_live.text = _conditions()
	var reset: bool = _reset_pending()
	var editable: bool = _state.editable and not reset
	for key: String in _rates:
		var selector: OptionButton = _rates[key]
		selector.disabled = not editable
		var rate: float = 1.0 if reset else _changes.get(key, _state[key])
		for index: int in range(selector.item_count):
			if selector.get_item_metadata(index) == rate:
				selector.select(index)
				break
	if _preset:
		_random_weather.disabled = not editable
		_weather_mode.disabled = not editable
		_preset.disabled = not editable
		var automatic: bool = _state.default_dynamic if reset else _changes.get("dynamic", _state.dynamic)
		_weather_mode.select(0 if automatic else 1)
		if not _preset.get_popup().visible:
			var selected: String = _changes.get("weather_id", _held_preset if _held_preset else _state.weather_id)
			if reset or not selected:
				_preset.select(-1)
			if reset:
				_preset.text = "Level default"
			else:
				for index: int in range(_state.presets.size()):
					if _state.presets[index].id == selected:
						_preset.select(index)
						break
			var detail: String = _state.presets[_preset.selected].get("description", "") if _preset.selected >= 0 else ""
			_preset.tooltip_text = detail + " Selecting it sets Fixed mode." if detail else PRESET_HELP
			if _preset.has_focus():
				_help.text = _preset.tooltip_text
	if _hour:
		_random_time.disabled = not editable
		_time_mode.disabled = not editable
		_hour.editable = editable
		var progressing: bool = _state.default_progression if reset else _changes.get("progression", _state.progression)
		_time_mode.select(0 if progressing else 1)
		var hour: float = _changes.get("hour", _held_hour if _held_hour >= 0.0 else _state.hour)
		_hour.set_value_no_signal(hour)
		_hour_value.text = "Default" if reset else _format_time(hour)
	if _reset:
		_reset.disabled = not _state.editable
		_reset.text = "Undo restore defaults" if reset else "Restore level defaults"
	_apply.disabled = not _state.editable or _changes.is_empty()
	_status.add_theme_color_override("font_color", PENDING if _changes else ACCENT)
	if not is_instance_valid(_target):
		_status.text = "The environment is no longer available."
	elif not _state.ready:
		_status.text = "Waiting for the environment to load."
	elif not _state.editable:
		_status.text = "Only the host can change weather and time."
	elif _message:
		_status.text = _message
	elif reset:
		_status.text = "Level defaults will be restored on Apply."
	elif _changes:
		var pending: PackedStringArray = []
		if _changes.has("weather_id") or _changes.has("dynamic") or _changes.has("weather_frequency") or _changes.has("transition_speed"):
			pending.append("weather")
		if _changes.has("hour") or _changes.has("progression") or _changes.has("time_speed"):
			pending.append("time")
		_status.text = "Unsaved changes to " + " and ".join(pending)
	else:
		_status.text = "Left / right to adjust   ·   Up / down to navigate"


func go_back() -> void:
	if _confirm.visible:
		_resume()
	elif _changes.is_empty():
		closed.emit()
	else:
		var lines: PackedStringArray = ["Save changes before returning to the terminal?"]
		if _reset_pending():
			lines.append("Restore level defaults")
		else:
			if _changes.has("weather_id") or _changes.has("dynamic"):
				lines.append("Weather    %s  ·  %s" % [_weather_mode.text, _preset.text])
			if _changes.has("hour") or _changes.has("progression"):
				lines.append("Time    %s  ·  %s" % [_time_mode.text, _hour_value.text])
			for key: String in _rates:
				if _changes.has(key):
					lines.append("%s    %s" % [RATE_LABELS[key], _rates[key].text])
		_summary.text = "\n".join(lines)
		_editor.hide()
		_confirm.show()
		_layout()
		MenuNavigation.forget_focus(_confirm)
		MenuNavigation.restore_focus()


func _resume() -> void:
	_confirm.hide()
	_editor.show()
	_layout()
	MenuNavigation.restore_focus()


func _pending_values() -> Dictionary:
	var values: Dictionary = _changes.duplicate()
	if not _reset_pending():
		if _held_preset and not values.has("weather_id"):
			values["weather_id"] = _held_preset
		if values.has("weather_id"):
			values["dynamic"] = _weather_mode.selected == 0
		if _held_hour >= 0.0 and not values.has("hour"):
			values["hour"] = _held_hour
	return values


func _apply_changes(leave: bool) -> void:
	if not is_instance_valid(_target) or resolve_target.call() != _target:
		_message = "The environment changed. Discard these edits and reopen Weather."
	elif not _target.apply_terminal_weather_changes(_pending_values()):
		_message = "Changes could not be applied. Review the settings and try again."
	else:
		_changes.clear()
		_before_reset.clear()
		_held_preset = ""
		_held_hour = -1.0
		_message = "Changes applied."
		if leave:
			closed.emit()
			return
	_refresh()
	if _confirm.visible:
		_resume()
	elif _apply.has_focus() and _apply.disabled:
		MenuNavigation.restore_focus()
