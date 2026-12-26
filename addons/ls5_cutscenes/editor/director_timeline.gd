@tool
extends Control

const Beat = preload("res://LS5Framework/Objects/Cutscenes/CutsceneBeat.gd")
const SequenceData = preload("res://LS5Framework/Objects/Cutscenes/CutsceneSequence.gd")
const RuntimeDirector = preload("res://LS5Framework/Objects/Cutscenes/ResourceCutscene.gd")
const RULER_HEIGHT: float = 28.0
const ROW_HEIGHT: float = 36.0
const PADDING: float = 12.0
const LABELS: PackedStringArray = ["Camera", "Player movement", "Dialogue", "Traversal", "Actor blocking", "Actor cue", "Player facing"]
const COLORS: Array[Color] = [Color("386486"), Color("35685b"), Color("725485"), Color("845f38"), Color("76653d"), Color("496483"), Color("625967")]

signal seek_requested(time: float)
signal beat_selected(index: int)
signal beat_changed(index: int, start: float, duration: float)

var sequence: SequenceData
var selection: int = -1
var playhead: float = 0.0
var pixels_per_second: float = 110.0
var snap: float = 1.0 / 30.0
var traversal_estimates: Dictionary[StringName, float] = {}
var _drag_index: int = -1
var _drag_origin: float
var _ghost_start: float
var _ghost_duration: float
var _trimming: bool
var _scrubbing: bool


func configure(data: SequenceData, selected: int) -> void:
	sequence = data
	selection = selected
	_drag_index = -1
	_refresh_size()


func set_zoom(value: float) -> void:
	pixels_per_second = value
	_refresh_size()


func set_playhead(time: float) -> void:
	playhead = time
	queue_redraw()


func _refresh_size() -> void:
	var length: float = sequence.duration if sequence else 1.0
	custom_minimum_size = Vector2(length * pixels_per_second + PADDING * 2.0, RULER_HEIGHT + ROW_HEIGHT * LABELS.size())
	queue_redraw()


func _draw() -> void:
	var font: Font = get_theme_default_font()
	var ink: Color = get_theme_color("font_color", "Label")
	var dim: Color = Color(ink, 0.65)
	draw_rect(Rect2(Vector2.ZERO, size), get_theme_color("dark_color_2", "Editor"))
	if not sequence:
		return
	for row: int in LABELS.size():
		var y: float = RULER_HEIGHT + row * ROW_HEIGHT
		if row % 2 == 0:
			draw_rect(Rect2(0, y, size.x, ROW_HEIGHT), Color(ink, 0.035))
		draw_line(Vector2(0, y), Vector2(size.x, y), Color(ink, 0.14))
	var tick: float = 0.5 if pixels_per_second >= 100.0 else 1.0
	if pixels_per_second < 60.0:
		tick = 2.0
	for n: int in range(int(sequence.duration / tick) + 1):
		var time: float = n * tick
		var x: float = _x(time)
		draw_line(Vector2(x, RULER_HEIGHT - 7.0), Vector2(x, custom_minimum_size.y), Color(ink, 0.13))
		draw_string(font, Vector2(x + 3.0, 17.0), "%.1f" % time, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, dim)
	for index: int in sequence.beats.size():
		var beat: Beat = sequence.beats[index]
		if not beat:
			continue
		var rect: Rect2 = _beat_rect(index)
		var tint: Color = COLORS[beat.kind]
		if beat.kind == Beat.Kind.TRAVERSAL:
			tint.a = 0.64
		draw_rect(rect, tint)
		if index == selection:
			draw_rect(rect, get_theme_color("accent_color", "Editor"), false, 2.0)
		if rect.size.x >= 22.0:
			var title: String = String(beat.id).replace("_", " ")
			draw_string(font, rect.position + Vector2(5, 17), title, HORIZONTAL_ALIGNMENT_LEFT, rect.size.x - 10, 12, Color.WHITE)
		if _can_trim(beat):
			draw_line(rect.end - Vector2(5, rect.size.y - 6), rect.end - Vector2(5, 6), Color(Color.WHITE, 0.55), 1.0)
	var cursor: float = _x(playhead)
	draw_line(Vector2(cursor, 0), Vector2(cursor, custom_minimum_size.y), get_theme_color("accent_color", "Editor"), 2.0)


func _x(time: float) -> float:
	return PADDING + time * pixels_per_second


func _beat_rect(index: int) -> Rect2:
	var beat: Beat = sequence.beats[index]
	var start: float = _ghost_start if index == _drag_index else beat.start
	var length: float = _ghost_duration if index == _drag_index else beat.duration
	if beat.kind == Beat.Kind.TRAVERSAL and length <= 0.0:
		length = traversal_estimates.get(beat.id, 0.0)
	length = minf(length, maxf(sequence.duration - start, 0.0))
	return Rect2(_x(start), RULER_HEIGHT + beat.kind * ROW_HEIGHT + 5.0, maxf(length * pixels_per_second, 14.0), ROW_HEIGHT - 10.0)


func _gui_input(event: InputEvent) -> void:
	if not sequence:
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			grab_focus()
			_press(event.position)
		else:
			var index: int = _drag_index
			_drag_index = -1
			_scrubbing = false
			if index >= 0 and (not is_equal_approx(sequence.beats[index].start, _ghost_start) or not is_equal_approx(sequence.beats[index].duration, _ghost_duration)):
				beat_changed.emit(index, _ghost_start, _ghost_duration)
			queue_redraw()
		accept_event()
	elif event is InputEventMouseMotion:
		if _scrubbing:
			_seek_at(event.position.x)
		elif _drag_index >= 0:
			_update_drag(event.position.x)


func _get_tooltip(at_position: Vector2) -> String:
	if not sequence:
		return ""
	for index: int in range(sequence.beats.size() - 1, -1, -1):
		var beat: Beat = sequence.beats[index]
		if beat and _beat_rect(index).has_point(at_position):
			if beat.kind == Beat.Kind.TRAVERSAL:
				return "%s\nTraversal estimate · %.2f s" % [beat.id, traversal_estimates.get(beat.id, beat.duration)]
			return "%s\n%s · %.3f s" % [beat.id, LABELS[beat.kind], beat.start]
	return ""


func _press(point: Vector2) -> void:
	for index: int in range(sequence.beats.size() - 1, -1, -1):
		var beat: Beat = sequence.beats[index]
		if not beat:
			continue
		var rect: Rect2 = _beat_rect(index)
		if rect.has_point(point):
			beat_selected.emit(index)
			_drag_index = index
			_drag_origin = point.x
			_ghost_start = beat.start
			_ghost_duration = beat.duration
			_trimming = _can_trim(beat) and rect.end.x - point.x <= 7.0
			return
	_scrubbing = true
	_seek_at(point.x)


func _can_trim(beat: Beat) -> bool:
	return beat.duration > 0.0 and RuntimeDirector.authored_end(beat) > beat.start and beat.kind != Beat.Kind.TRAVERSAL


func _seek_at(x: float) -> void:
	seek_requested.emit(clampf(_snapped((x - PADDING) / pixels_per_second), 0.0, sequence.duration))


func _update_drag(x: float) -> void:
	var beat: Beat = sequence.beats[_drag_index]
	var change: float = (x - _drag_origin) / pixels_per_second
	if _trimming:
		_ghost_duration = clampf(_snapped(beat.duration + change), 0.0, sequence.duration - beat.start)
	else:
		var length: float = 0.0 if beat.kind == Beat.Kind.TRAVERSAL else beat.duration
		var limit: float = maxf(0.0, sequence.duration - maxf(length, 0.01))
		_ghost_start = clampf(_snapped(beat.start + change), 0.0, limit)
	queue_redraw()


func _snapped(value: float) -> float:
	return snappedf(value, snap) if snap > 0.0 else value
