@tool
extends Panel
class_name OptionsPanelLayout

const MAXIMUM_PANEL_WIDTH: float = 1180.0
const SETTINGS_CONTROLS: Dictionary = {
	&"item_selected": [
		"OptionResolution",
		"OptionLOD",
		"OptionHomingTargetMode",
		"OptionMouseHomingTargetMode",
		"OptionLightspeedDashTargetMode",
		"OptionGhostRecordingRate",
		"OptionGhostPlaybackRate",
	],
	&"pressed": [
		"ButtonApplyResolution",
		"ButtonResetDefaults",
		"ButtonOptionsBack",
	],
	&"toggled": [
		"CheckFullscreen",
		"CheckVsync",
		"CheckSSAO",
		"CheckSSIL",
		"CheckSDFGI",
		"CheckShadows",
		"CheckGlow",
		"CheckDepthOfField",
		"CheckWaterDisplacement",
		"CheckWaterRefraction",
		"CheckWaterNormals",
		"CheckWaterDepthFx",
		"CheckSeparateHomingTargeting",
		"CheckCameraDolly",
		"CheckTerrainCutaway",
		"CheckCameraTargetLookahead",
		"CheckAutoFollowCamera",
		"CheckAutoFollowControllerOnly",
		"CheckCenterReticle",
		"CheckRememberEmotePage",
		"CheckComboSystem",
		"CheckRecordRaceGhosts",
		"CheckUseCharacterColorsOffline",
	],
	&"value_changed": [
		"SliderCameraFar",
		"SliderCameraFov",
		"SliderMaster",
		"SliderMusic",
		"SliderSfx",
		"SliderUi",
		"SliderVoice",
		"SliderHomingRadius",
		"SliderCameraFollowSmoothing",
		"SliderCameraTargetLookaheadAmount",
		"SliderAutoFollowSensitivity",
		"SliderAutoFollowInterruptDelay",
		"SliderCenterReticleScale",
		"SliderCenterReticleOpacity",
		"SliderReticleVerticalOffset",
	],
	&"color_changed": [
		"ColorCenterReticle",
		"ColorOfflinePrimary",
		"ColorOfflineSecondary",
		"ColorOfflineTrail",
	],
}

## Container spanning the options viewport.
var _frame: Control
## Displays navigation bindings for the active input device.
var _navigation_hint: Label
var _hint_signature: String = ""
var _focus_layout_frames: int = 0
## Displays the game window's current output format.
@onready var _hdr_output_status: Label = get_node_or_null("%HDROutputStatus") as Label
## Selects a group of staged graphics options.
@onready var _preset: OptionButton = %OptionGraphicsPreset
## Displays the staged 3D rendering size.
@onready var _internal_size: Label = %InternalResolution
## Stages the GPU frame budget or fixed rendering.
@onready var dynamic_target: OptionButton = %OptionDynamicTarget
## Stages the lowest permitted rendering percentage.
@onready var dynamic_minimum: OptionButton = %OptionDynamicMinimum
## Stages the Photo Mode resolution override.
@onready var dynamic_photo: OptionButton = %OptionDynamicPhoto
## Windowed resolution used for the render size estimate.
@onready var _resolution: OptionButton = find_child("OptionResolution") as OptionButton
## Fullscreen uses the current monitor size.
@onready var _fullscreen: CheckBox = find_child("CheckFullscreen") as CheckBox
## Controls affected by presets, indexed by option name.
var _quality_controls: Dictionary[StringName, OptionButton] = {}
var _presets: Dictionary = {}


func _ready() -> void:
	_frame = get_parent() as Control
	if not _frame:
		return
	_frame.resized.connect(_queue_layout)
	visibility_changed.connect(_queue_layout)
	if not Engine.is_editor_hint():
		_create_navigation_footer()
		_update_hdr_output_status()
		_populate_anti_aliasing()
		_setup_graphics_presets()
		get_viewport().gui_focus_changed.connect(_queue_focus_reveal)
	_queue_layout()


func _update_hdr_output_status() -> void:
	if not _hdr_output_status:
		return
	var window_id: int = get_tree().root.get_window_id()
	var hdr_enabled: bool = DisplayServer.window_is_hdr_output_enabled(window_id)
	var status: String = tr("HDR active") if hdr_enabled else tr("SDR active")
	if _hdr_output_status.text != status:
		_hdr_output_status.text = status


func _populate_anti_aliasing() -> void:
	var option: OptionButton = get_node_or_null("%OptionAntiAliasing") as OptionButton
	if not option:
		return
	option.add_item("Off", SettingsManager.AntiAliasing.OFF)
	option.add_item("MSAA 2×", SettingsManager.AntiAliasing.MSAA_2X)
	option.add_item("MSAA 4×", SettingsManager.AntiAliasing.MSAA)
	option.add_item("TAA", SettingsManager.AntiAliasing.TAA)
	option.add_item("FXAA (Fast)", SettingsManager.AntiAliasing.FXAA)
	for index: int in range(option.item_count):
		option.set_item_disabled(index, not SettingsManager.is_anti_aliasing_supported(option.get_item_id(index)))


func _setup_graphics_presets() -> void:
	for fps: int in SettingsManager.DYNAMIC_TARGETS:
		dynamic_target.add_item("%d FPS" % fps if fps else "Off", fps)
	for percent: int in SettingsManager.DYNAMIC_MINIMUMS:
		dynamic_minimum.add_item("%d%%" % percent, percent)
	dynamic_photo.add_item("Hold current", 0)
	dynamic_photo.add_item("Native", 1)
	dynamic_target.item_selected.connect(refresh_graphics_summary.unbind(1))
	dynamic_minimum.item_selected.connect(refresh_graphics_summary.unbind(1))
	var distance: OptionButton = find_child("OptionShadowDistance") as OptionButton
	var cascades: OptionButton = find_child("OptionShadowCascades") as OptionButton
	var detail: OptionButton = find_child("OptionDetailShadowDistance") as OptionButton
	for metres: int in SettingsManager.SHADOW_DISTANCES:
		distance.add_item("%d m" % metres, metres)
	for count: int in SettingsManager.CASCADE_COUNTS:
		cascades.add_item("Single" if count == 1 else "%d cascades" % count, count)
	for metres: int in SettingsManager.DETAIL_SHADOW_DISTANCES:
		detail.add_item("Up to %d m" % metres if metres else "Full range", metres)
	for title: String in ["Off", "Low", "Medium", "High", "Ultra"]:
		%OptionSSR.add_item(title)
	_presets = {
		"Performance": _quality_profile(2, SettingsManager.AntiAliasing.FXAA, SettingsManager.SSRQuality.OFF, 0),
		"Balanced": _quality_profile(1, SettingsManager.AntiAliasing.FXAA, SettingsManager.SSRQuality.MEDIUM, 1),
		"Quality": _quality_profile(0, SettingsManager.AntiAliasing.MSAA_2X, SettingsManager.SSRQuality.HIGH, 2),
		"Ultra": _quality_profile(0, SettingsManager.AntiAliasing.MSAA, SettingsManager.SSRQuality.ULTRA, 3),
	}
	_preset.add_item("Custom")
	_preset.set_item_disabled(0, true)
	for title: String in _presets:
		_preset.add_item(title)
	for key: StringName in _presets["Balanced"]:
		var option: OptionButton = find_child(key) as OptionButton
		_quality_controls[key] = option
		option.item_selected.connect(refresh_graphics_summary.unbind(1))
	_preset.item_selected.connect(_stage_preset)
	_resolution.item_selected.connect(refresh_graphics_summary.unbind(1))
	_fullscreen.toggled.connect(refresh_graphics_summary.unbind(1))


func _quality_profile(ratio_id: int, aa: int, reflections: int, detail: int) -> Dictionary:
	return {
		&"OptionRenderScaleMode": SettingsManager.RENDER_SCALE_MODE_FSR if ratio_id else SettingsManager.RENDER_SCALE_MODE_DIRECT,
		&"OptionRenderScaleRatio": ratio_id,
		&"OptionAntiAliasing": aa if SettingsManager.is_anti_aliasing_supported(aa) else SettingsManager.AntiAliasing.OFF,
		&"OptionSSR": reflections,
		&"OptionShadowResolution": detail,
		&"OptionShadowDistance": [100, 150, 250, 500][detail],
		&"OptionShadowCascades": [1, 2, 4, 4][detail],
		&"OptionDetailShadowDistance": SettingsManager.DETAIL_SHADOW_DISTANCES[detail],
		&"OptionParticleQuality": detail,
	}


func _stage_preset(index: int) -> void:
	if index <= 0:
		return
	var profile: Dictionary = _presets.values()[index - 1]
	for key: StringName in _quality_controls:
		var option: OptionButton = _quality_controls[key]
		option.select(option.get_item_index(profile[key]))
	refresh_graphics_summary()


func sync_dynamic_options() -> void:
	dynamic_target.select(dynamic_target.get_item_index(SettingsManager.dynamic_target))
	dynamic_minimum.select(dynamic_minimum.get_item_index(SettingsManager.dynamic_minimum))
	dynamic_photo.select(int(SettingsManager.dynamic_photo_native))
	refresh_graphics_summary()


func refresh_graphics_summary() -> void:
	if _quality_controls.is_empty() or _resolution.get_selected_id() < 0:
		return
	var staged: Dictionary = {}
	for key: StringName in _quality_controls:
		staged[key] = _quality_controls[key].get_selected_id()
	var output: Vector2i = SettingsManager.get_resolution_size(_resolution.get_selected_id())
	if _fullscreen.button_pressed:
		output = DisplayServer.screen_get_size(get_window().current_screen)
	var ratios: Array[float] = [SettingsManager.RENDER_SCALE_NATIVE, SettingsManager.RENDER_SCALE_HIGH_QUALITY,
		SettingsManager.RENDER_SCALE_QUALITY, SettingsManager.RENDER_SCALE_BALANCED,
		SettingsManager.RENDER_SCALE_PERFORMANCE, SettingsManager.RENDER_SCALE_HIGH_PERFORMANCE]
	var ratio_id: int = staged[&"OptionRenderScaleRatio"]
	if ratio_id < 0 or ratio_id >= ratios.size():
		return
	var adaptive: bool = dynamic_target.get_selected_id() > 0
	var ceiling: OptionButton = _quality_controls[&"OptionRenderScaleRatio"]
	var last: int = ratios.size() - 1
	ceiling.set_item_disabled(last, adaptive)
	if adaptive and ratio_id == last:
		ratio_id = last - 1
		ceiling.select(ratio_id)
		staged[&"OptionRenderScaleRatio"] = ratio_id
	_preset.select(_presets.values().find(staged) + 1)
	%LabelRenderScaleRatio.text = "Maximum ratio" if adaptive else "Rendering Ratio"
	ceiling.tooltip_text = "Highest internal resolution during gameplay. Lowering this limit may also lower the minimum." if adaptive else "Lower internal resolution reduces GPU load. Menus stay at the output resolution."
	dynamic_minimum.get_parent().visible = adaptive
	dynamic_photo.get_parent().visible = adaptive
	var internal: Vector2i = Vector2i(Vector2(output) * ratios[ratio_id])
	var range_text: String = ""
	if adaptive:
		var maximum: int = roundi(ratios[ratio_id] * 100.0)
		for i in dynamic_minimum.item_count:
			dynamic_minimum.set_item_disabled(i, dynamic_minimum.get_item_id(i) >= maximum)
		while dynamic_minimum.get_selected_id() >= maximum:
			dynamic_minimum.select(dynamic_minimum.selected - 1)
		var low: Vector2i = Vector2i(Vector2(output) * (dynamic_minimum.get_selected_id() * 0.01))
		range_text = "%d × %d – " % [low.x, low.y]
	_internal_size.text = "3D  %s%d × %d    •    Output  %d × %d" % [range_text, internal.x, internal.y, output.x, output.y]


func connect_settings_controls(menu: Control) -> void:
	for signal_name: StringName in SETTINGS_CONTROLS:
		for control_name: String in SETTINGS_CONTROLS[signal_name]:
			var control: Node = find_child(control_name, true, false)
			var handler: Callable = Callable(menu, "_on_%s_%s" % [control_name, signal_name])
			if not control or not handler.is_valid():
				push_error("Missing options control or handler: " + control_name)
				continue
			if not control.is_connected(signal_name, handler):
				control.connect(signal_name, handler)


func _queue_focus_reveal(control: Control) -> void:
	if is_ancestor_of(control):
		_focus_layout_frames = 2


func _reveal_scaled_focus() -> void:
	if not is_inside_tree() or not is_visible_in_tree():
		return
	var control: Control = get_viewport().gui_get_focus_owner()
	if not control or not is_ancestor_of(control):
		return
	var content: Control = control
	while content and content != self:
		var scroll: ScrollContainer = content.get_parent() as ScrollContainer
		if scroll:
			var bounds: Rect2 = content.get_global_transform().affine_inverse() * control.get_global_rect()
			var lower: int = ceili(bounds.end.y - scroll.size.y) + 2
			var upper: int = floori(bounds.position.y) - 2
			if lower <= upper:
				scroll.scroll_vertical = clampi(scroll.scroll_vertical, lower, upper)
		content = content.get_parent() as Control


func _queue_layout() -> void:
	_apply_layout.call_deferred()


func _apply_layout() -> void:
	if not is_instance_valid(_frame) or not is_inside_tree():
		return
	var available: Vector2 = (_frame.size - Vector2.ONE * 48.0).max(Vector2.ONE)
	set_anchors_preset(Control.PRESET_TOP_LEFT)
	var factor: float = minf(1.0, minf(available.x / 900.0, available.y / 600.0))
	scale = Vector2.ONE * factor
	custom_minimum_size = Vector2.ZERO
	size = Vector2(minf(MAXIMUM_PANEL_WIDTH, available.x / factor), available.y / factor)
	position = (_frame.size - size * factor) * 0.5
	_fit_rows(self)
	_focus_layout_frames = 2


func _create_navigation_footer() -> void:
	var content: VBoxContainer = get_node_or_null("VBoxOptions") as VBoxContainer
	if not content or content.has_node("MenuDescription"):
		return
	var description: Label = Label.new()
	description.name = "MenuDescription"
	description.text = "Choose an option. Use left and right to adjust values."
	description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	description.custom_minimum_size.y = 48.0
	description.add_theme_font_size_override("font_size", 18)
	description.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_child(description)
	content.move_child(description, maxi(0, content.get_child_count() - 3))
	var hint: Label = Label.new()
	_navigation_hint = hint
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_font_size_override("font_size", 16)
	hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_child(hint)
	var old_hint: Control = content.get_node_or_null("LabelTabHint") as Control
	if old_hint:
		old_hint.hide()
	_update_navigation_hint()


func _process(_delta: float) -> void:
	if not Engine.is_editor_hint() and is_visible_in_tree():
		if _focus_layout_frames:
			_focus_layout_frames -= 1
			_reveal_scaled_focus()
		_update_navigation_hint()
		_update_hdr_output_status()


func _update_navigation_hint() -> void:
	if not _navigation_hint:
		return
	var controller: bool = SettingsManager.is_controller_input_active()
	var signature: String = str(controller) + ":" + str(InputBindingGlyphs.resolve_style())
	if signature == _hint_signature:
		return
	_hint_signature = signature
	if controller:
		var presentation = preload("res://LS5Framework/Scripts/UI/MenuPresentation.gd")
		_navigation_hint.text = "↑ ↓  Navigate    ← →  Adjust    %s / %s  Category    %s  Back" % [presentation.button_label(JOY_BUTTON_LEFT_SHOULDER), presentation.button_label(JOY_BUTTON_RIGHT_SHOULDER), presentation.button_label(JOY_BUTTON_B)]
	else:
		_navigation_hint.text = "↑ ↓  Navigate    ← →  Adjust    PgUp / PgDn  Category    Esc  Back"


func _fit_rows(node: Node) -> void:
	for child: Node in node.get_children():
		if child is HBoxContainer:
			var row: HBoxContainer = child as HBoxContainer
			row.custom_minimum_size.y = 52.0
			for item: Node in row.get_children():
				if item is Label:
					var label: Label = item as Label
					if label.name == &"MenuValue":
						continue
					label.custom_minimum_size.x = 0.0
					label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
					label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
				elif item is Slider or item is OptionButton:
					(item as Control).custom_minimum_size.x = clampf(size.x * 0.34, 120.0, 360.0)
					if item is Slider and not row.has_node("MenuValue"):
						var value_label: Label = Label.new()
						value_label.name = "MenuValue"
						value_label.custom_minimum_size.x = 72.0
						value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
						value_label.add_theme_font_size_override("font_size", 20)
						row.add_child(value_label)
						_update_value(item as Range, value_label)
						(item as Range).value_changed.connect(func(_value: float) -> void: _update_value(item as Range, value_label))
		if child is ScrollContainer:
			(child as ScrollContainer).horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		_fit_rows(child)


func _update_value(control: Range, label: Label) -> void:
	label.text = String.num(control.value, 2).trim_suffix(".00")
