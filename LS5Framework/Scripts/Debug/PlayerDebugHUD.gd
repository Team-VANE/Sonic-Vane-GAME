extends "res://LS5Framework/Scripts/UI/HUDResolutionScale.gd"
class_name PlayerDebugHUD

const HISTORY: int = 180
const GPU_COLOR: Color = Color("#58e2ff")
const FRAME_COLOR: Color = Color("#c9b0ff")
const RESIZE_COLOR: Color = Color("#ffbd57")
## Frame intervals and viewport GPU times with scale change markers.
@onready var render_graph: Control = $SafeArea/MainFrame/Content/Rendering/Row/Timeline/Graph
## Live graphics settings and viewport counters.
@onready var render_values: Label = $SafeArea/MainFrame/Content/Rendering/Row/Values
var _timing_active: bool = false
var _history := PackedVector3Array()
var _cursor: int = 0
var _samples: int = 0
var _previous_us: int = 0
var _refresh_us: int = 0
var _previous_scale: float = 0.0
var _peak_ms: float = 0.0

## Diagnostics frame used to dock adjacent debug overlays.
@onready var main_frame: Control = $SafeArea/MainFrame
var _sidecar_width: float = 0.0
var _last_status: StringName = &""
@onready var status_label: Label = $SafeArea/MainFrame/Content/Header/Status
@onready var overview_label: Label = $SafeArea/MainFrame/Content/Categories/Overview/CardContent/Values
@onready var movement_label: Label = $SafeArea/MainFrame/Content/Categories/Movement/CardContent/Values
@onready var surface_label: Label = $SafeArea/MainFrame/Content/Categories/Surface/CardContent/Values
@onready var ledge_label: Label = $SafeArea/MainFrame/Content/Categories/LedgeGrab/CardContent/Values
## Heading shared by ledge and rail diagnostics.
@onready var ledge_heading: Label = $SafeArea/MainFrame/Content/Categories/LedgeGrab/CardContent/Heading
## Signed lean targets and input while grinding.
@onready var rail_guide: Control = $SafeArea/MainFrame/Content/Categories/LedgeGrab/CardContent/RailGuide
var _rail_lean: Vector2 = Vector2.ZERO
@onready var extended_panel: PanelContainer = $SafeArea/MainFrame/Content/Extended
@onready var legacy_label: Label = $SafeArea/MainFrame/Content/Extended/ExtendedContent/LegacyScroll/LegacyText


func _ready() -> void:
	super._ready()
	main_frame.resized.connect(_queue_scale_update)
	rail_guide.draw.connect(_draw_rail_guide)
	render_graph.draw.connect(_draw_render_graph)
	_history.resize(HISTORY)
	visibility_changed.connect(_sync_timing)
	_sync_timing()


func _exit_tree() -> void:
	if _timing_active:
		SettingsManager.track_render_diagnostics(false)
		_timing_active = false


func _sync_timing() -> void:
	var active: bool = is_visible_in_tree()
	set_process(active)
	if active == _timing_active:
		return
	_timing_active = active
	SettingsManager.track_render_diagnostics(active)
	_cursor = 0
	_samples = 0
	_previous_us = 0
	_refresh_us = 0
	_previous_scale = get_viewport().scaling_3d_scale


func _process(_delta: float) -> void:
	var now: int = Time.get_ticks_usec()
	var interval: float = (now - _previous_us) * 0.001 if _previous_us else 0.0
	_previous_us = now
	var vp: Viewport = get_viewport()
	var gpu: float = RenderingServer.viewport_get_measured_render_time_gpu(vp.get_viewport_rid())
	if not is_finite(gpu) or gpu < 0.0:
		gpu = 0.0
	var ratio: float = vp.scaling_3d_scale
	_history[_cursor] = Vector3(interval, gpu, 0.0 if is_equal_approx(ratio, _previous_scale) else 1.0)
	_previous_scale = ratio
	_cursor = (_cursor + 1) % HISTORY
	_samples = mini(_samples + 1, HISTORY)
	if now < _refresh_us:
		return
	_refresh_us = now + 100000
	_peak_ms = 0.0
	for i in _samples:
		_peak_ms = maxf(_peak_ms, _history[i].x)
	_update_render_values(vp, interval, gpu)
	render_graph.queue_redraw()


func _update_render_values(vp: Viewport, interval: float, gpu: float) -> void:
	var output: Vector2i = vp.get_texture().get_size()
	var internal: Vector2i = Vector2i(Vector2(output) * vp.scaling_3d_scale)
	var cpu: float = RenderingServer.viewport_get_measured_render_time_cpu(vp.get_viewport_rid())
	var draws: int = vp.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME)
	var shadows: int = vp.get_render_info(Viewport.RENDER_INFO_TYPE_SHADOW, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME)
	var video: float = RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED) / 1048576.0
	var textures: float = RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED) / 1048576.0
	var aa: String = "Off"
	if vp.msaa_3d:
		aa = "MSAA %d×" % (1 << vp.msaa_3d)
	elif vp.use_taa:
		aa = "TAA"
	elif vp.screen_space_aa:
		aa = "FXAA"
	var target: int = SettingsManager.dynamic_target
	var state: String = SettingsManager.resolution_status()
	var shadow_quality: String = "Off"
	if SettingsManager.shadows:
		var cascades: String = "Single" if SettingsManager.shadow_cascades == 1 else "%d cascades" % SettingsManager.shadow_cascades
		shadow_quality = "%d / %d m / %s" % [SettingsManager.get_shadow_resolution_size(), SettingsManager.shadow_distance, cascades]
	var ssr: String = ["Off", "Low", "Medium", "High", "Ultra"][SettingsManager.ssr_quality]
	if target:
		state = "%s   %d FPS   %d–%d%%" % [state, target, SettingsManager.dynamic_minimum, roundi(SettingsManager.render_scale_ratio * 100)]
	var lines: PackedStringArray = [
		"%d FPS   Frame %.2f ms   Peak %.2f ms" % [Engine.get_frames_per_second(), interval, _peak_ms],
		"Render CPU %.2f ms   GPU %s" % [cpu, "%.2f ms" % gpu if gpu else "N/A"],
		"3D %d×%d  →  %d×%d   %d%% %s" % [internal.x, internal.y, output.x, output.y, roundi(vp.scaling_3d_scale * 100), "FSR" if vp.scaling_3d_mode == Viewport.SCALING_3D_MODE_FSR else "Direct"],
		"Scale   " + state,
		"Draws %d   Shadow draws %d   %s" % [draws, shadows, aa],
		"Shadows %s   SSR %s" % [shadow_quality, ssr],
		"Video %.0f MiB   Textures %.0f MiB" % [video, textures],
	]
	_set_section_text(render_values, "\n".join(lines))


func _draw_render_graph() -> void:
	var font: Font = render_values.get_theme_font("font")
	var width: float = render_graph.size.x
	var height: float = render_graph.size.y - 24.0
	var target: int = SettingsManager.dynamic_target
	var budget: float = 1000.0 / (target if target else 60)
	var limit: float = maxf(budget * 1.5, minf(100.0, ceilf(_peak_ms / 10.0) * 10.0))
	var y: float = height * (1.0 - budget / limit)
	render_graph.draw_rect(Rect2(0, 0, width, height), Color("#061020"))
	render_graph.draw_dashed_line(Vector2(0, y), Vector2(width, y), Color("#8396ab"), 1.0, 4.0)
	var frames := PackedVector2Array()
	var gpu := PackedVector2Array()
	for i in _samples:
		var sample: Vector3 = _history[(_cursor - _samples + HISTORY + i) % HISTORY]
		var x: float = width * (HISTORY - _samples + i) / (HISTORY - 1)
		if sample.z:
			render_graph.draw_line(Vector2(x, 0), Vector2(x, height), RESIZE_COLOR, 2.0)
		frames.append(Vector2(x, height * (1.0 - minf(sample.x / limit, 1.0))))
		if sample.y:
			gpu.append(Vector2(x, height * (1.0 - minf(sample.y / limit, 1.0))))
	if frames.size() > 1:
		render_graph.draw_polyline(frames, FRAME_COLOR, 1.5)
	if gpu.size() > 1:
		render_graph.draw_polyline(gpu, GPU_COLOR, 1.5)
	var baseline: float = height + 18.0
	var last_set: float = SettingsManager.last_scale_set_ms
	var caption: String = "Last DRS call %.1f ms" % last_set if last_set else "%d frames" % HISTORY
	render_graph.draw_string(font, Vector2(0, 14), caption, HORIZONTAL_ALIGNMENT_RIGHT, width - 4.0, 12, RESIZE_COLOR if last_set else Color("#aec1d4"))
	render_graph.draw_string(font, Vector2(0, baseline), "Frame", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, FRAME_COLOR)
	render_graph.draw_string(font, Vector2(64, baseline), "GPU", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, GPU_COLOR)
	render_graph.draw_string(font, Vector2(112, baseline), "Resize", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, RESIZE_COLOR)
	render_graph.draw_string(font, Vector2(182, baseline), "– –  %.2f ms" % budget, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color("#aec1d4"))


func update_rail_guide(required: float, lean: float) -> void:
	var values: Vector2 = Vector2(required, lean)
	if values != _rail_lean:
		_rail_lean = values
		rail_guide.queue_redraw()


func _draw_rail_guide() -> void:
	var font: Font = ledge_label.get_theme_font("font")
	var target_color: Color = Color("#ffcd65")
	var input_color: Color = Color("#58e2ff")
	var center: Vector2 = Vector2(rail_guide.size.x * 0.5, 13.0)
	var radius: float = center.x - 25.0
	var axis: Vector2 = Vector2.RIGHT * radius
	rail_guide.draw_line(center - axis, center + axis, Color("#536983"), 4.0)
	for tick: int in range(-2, 3):
		var point: Vector2 = center + axis * (tick * 0.5)
		var mark: Vector2 = Vector2.DOWN * (8.0 if not tick else 4.0)
		rail_guide.draw_line(point - mark, point + mark, Color("#aec1d4"), 2.0)
	rail_guide.draw_line(center, center + axis * _rail_lean.y, input_color, 4.0)
	rail_guide.draw_circle(center + axis * _rail_lean.x, 10.0, target_color, false, 3.0, true)
	rail_guide.draw_circle(center + axis * _rail_lean.y, 5.0, input_color, true, -1.0, true)
	rail_guide.draw_string(font, Vector2(2, 18), "L", HORIZONTAL_ALIGNMENT_LEFT, -1, 14)
	rail_guide.draw_string(font, Vector2(rail_guide.size.x - 13, 18), "R", HORIZONTAL_ALIGNMENT_LEFT, -1, 14)
	rail_guide.draw_circle(Vector2(28, 38), 6.0, target_color, false, 2.0, true)
	rail_guide.draw_string(font, Vector2(41, 43), "Required lean", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, target_color)
	rail_guide.draw_circle(Vector2(center.x + 12, 38), 4.0, input_color, true, -1.0, true)
	rail_guide.draw_string(font, Vector2(center.x + 24, 43), "Player input", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, input_color)


func update_sections(data: Dictionary) -> void:
	visible = bool(data.get("visible", false))
	if not visible:
		return
	_set_section_text(overview_label, String(data.get("overview", "")))
	_set_section_text(movement_label, String(data.get("movement", "")))
	_set_section_text(surface_label, String(data.get("surface", "")))
	var rail_text: String = data.get("rail", "")
	rail_guide.visible = not rail_text.is_empty()
	_set_section_text(ledge_heading, "RAIL BALANCE" if rail_guide.visible else "LEDGE GRAB")
	_set_section_text(ledge_label, rail_text if rail_guide.visible else String(data.get("ledge", "")))
	var status: StringName = StringName(data.get("status", &"IDLE"))
	if status != _last_status:
		_last_status = status
		_set_section_text(status_label, String(status))
		_apply_status_color(status)
	var show_extended: bool = bool(data.get("show_extended", false))
	extended_panel.visible = show_extended
	legacy_label.visible = show_extended


func _set_section_text(label: Label, text_value: String) -> void:
	if label.text != text_value:
		label.text = text_value


func get_legacy_label() -> Label:
	return legacy_label


func get_diagnostics_frame_rect() -> Rect2:
	return main_frame.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, main_frame.size)


func set_sidecar_width(width: float) -> void:
	if is_equal_approx(_sidecar_width, width):
		return
	_sidecar_width = maxf(width, 0.0)
	_update_scale()


func _update_scale() -> void:
	super._update_scale()
	if not is_instance_valid(main_frame):
		return
	var viewport_size: Vector2 = get_viewport().get_visible_rect().size
	var logical_right: float = get_diagnostics_frame_rect().end.x / maxf(scale.x, 0.001)
	var fitted_scale: float = minf(scale.x, viewport_size.x / maxf(logical_right + _sidecar_width + 18.0, 1.0))
	fitted_scale = minf(fitted_scale, viewport_size.y / (main_frame.size.y + 36.0))
	size = viewport_size / fitted_scale
	scale = Vector2.ONE * fitted_scale


func _apply_status_color(status: StringName) -> void:
	var color: Color = Color(0.55, 0.68, 0.82, 1.0)
	if status == &"ACTIVE":
		color = Color(0.35, 1.0, 0.58, 1.0)
	elif status == &"PROBING":
		color = Color(1.0, 0.82, 0.25, 1.0)
	elif status == &"BLOCKED":
		color = Color(1.0, 0.4, 0.32, 1.0)
	status_label.add_theme_color_override(&"font_color", color)
