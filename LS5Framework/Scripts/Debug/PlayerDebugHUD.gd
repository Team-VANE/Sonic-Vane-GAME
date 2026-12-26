extends "res://LS5Framework/Scripts/UI/HUDResolutionScale.gd"
class_name PlayerDebugHUD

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
	if _sidecar_width <= 0.0 or not is_instance_valid(main_frame):
		return
	var viewport_size: Vector2 = get_viewport().get_visible_rect().size
	var logical_right: float = get_diagnostics_frame_rect().end.x / maxf(scale.x, 0.001)
	var fitted_scale: float = minf(scale.x, viewport_size.x / maxf(logical_right + _sidecar_width + 18.0, 1.0))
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
