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
signal easing_changed(index: int, times: Vector2)
signal group_moved(delta: float)
signal zoom_changed(value: float)
signal loop_changed(bounds: Vector2)
signal beat_changed(index: int, start: float, duration: float)

var sequence: SequenceData
var selected: Array[int] = []
var loop_range: Vector2
var _boxing: bool
var _add_box: bool
var _looping: bool
var _panning: bool
var _collapse: bool
var _anchor: Vector2
var _pointer: Vector2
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
var _easing_edge: int = -1
var _ghost_times: Vector2


func configure(data: SequenceData, active: int) -> void:
	if data != sequence or active not in selected:
		selected.clear()
		if active >= 0:
			selected.append(active)
	sequence = data
	selection = active
	_boxing = false
	_looping = false
	_panning = false
	_easing_edge = -1
	_scrubbing = false
	_drag_index = -1
	_refresh_size()


func set_zoom(value: float) -> void:
	pixels_per_second = value
	_refresh_size()


func set_playhead(time: float) -> void:
	playhead = time
	queue_redraw()


func reveal_selection() -> void:
	if not sequence or selection < 0 or selection >= sequence.beats.size():
		return
	var scroll: ScrollContainer = get_parent() as ScrollContainer
	if not scroll:
		return
	var rect: Rect2 = _beat_rect(selection).grow(5.0)
	var page: Vector2 = Vector2(scroll.get_h_scroll_bar().page, scroll.get_v_scroll_bar().page)
	if rect.position.x < scroll.scroll_horizontal or rect.end.x > scroll.scroll_horizontal + page.x:
		scroll.scroll_horizontal = maxi(0, int(rect.position.x - page.x * 0.15))
	if rect.position.y < scroll.scroll_vertical or rect.end.y > scroll.scroll_vertical + page.y:
		scroll.scroll_vertical = maxi(0, int(rect.get_center().y - page.y * 0.5))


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
	var bounds_time: Vector2 = loop_range
	if _looping:
		bounds_time = Vector2(_time_at(_anchor.x), _time_at(_pointer.x))
	if bounds_time.x != bounds_time.y:
		var region: Rect2 = Rect2(_x(bounds_time.x), 0, (bounds_time.y - bounds_time.x) * pixels_per_second, size.y).abs()
		draw_rect(region, Color("61e9bf", 0.10))
		draw_rect(Rect2(region.position, Vector2(region.size.x, 4.0)), Color("61e9bf"))
	for index: int in sequence.beats.size():
		var beat: Beat = sequence.beats[index]
		if not beat:
			continue
		var rect: Rect2 = _beat_rect(index)
		var tint: Color = COLORS[beat.kind]
		if beat.kind == Beat.Kind.TRAVERSAL:
			tint.a = 0.64
		draw_rect(rect, tint.lightened(0.13) if index in selected else tint)
		if rect.size.x >= 22.0:
			var title: String = String(beat.id).replace("_", " ")
			if beat.kind == Beat.Kind.TRAVERSAL:
				title = "≈ " + title
			elif beat.kind in [Beat.Kind.PLAYER_MOVE, Beat.Kind.ACTOR_MOVE] and beat.motion != Beat.Motion.MOVE:
				title = ["", "Jump · ", "Flight · ", "Drop · "][beat.motion] + title
			if beat.kind == Beat.Kind.CAMERA and beat.aim != Beat.Aim.FREE:
				title = "◎ " + title
			if beat.has_attachment():
				title = "↳ " + title
			draw_string(font, rect.position + Vector2(5, 17), title, HORIZONTAL_ALIGNMENT_LEFT, rect.size.x - 10, 12, Color.WHITE)
		if beat.supports_easing() and beat.duration > 0.0:
			var times: Vector2 = _ghost_times if index == _drag_index and _easing_edge >= 0 else beat.easing_times()
			_draw_easing(rect, times, beat.duration)
			if beat.momentum_time > 0.0:
				var width: float = rect.size.x * minf(1.0, beat.momentum_time / beat.duration)
				draw_rect(Rect2(rect.position + Vector2(0, 2), Vector2(width, 2)), Color("7affed"))
		if _can_trim(beat):
			draw_line(rect.end - Vector2(5, rect.size.y - 6), rect.end - Vector2(5, 6), Color(Color.WHITE, 0.55), 1.0)
	for index: int in selected:
		if index < sequence.beats.size() and sequence.beats[index]:
			draw_rect(_beat_rect(index), Color("ffdb79") if index == selection else Color("99ddff"), false, 2.0)
	if _boxing:
		var box: Rect2 = Rect2(_anchor, _pointer - _anchor).abs()
		draw_rect(box, Color("99ddff", 0.15))
		draw_rect(box, Color("99ddff"), false, 1.0)
	var cursor: float = _x(playhead)
	draw_line(Vector2(cursor, 0), Vector2(cursor, custom_minimum_size.y), get_theme_color("accent_color", "Editor"), 2.0)
	if _easing_edge >= 0:
		var clip: Rect2 = _beat_rect(_drag_index)
		var label: String = "Ease %s   %.3f s" % ["in" if _easing_edge == 0 else "out", _ghost_times[_easing_edge]]
		var width: float = font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x + 16
		var bounds: Rect2 = Rect2(-position, get_parent_control().size) if get_parent_control() else Rect2(Vector2.ZERO, size)
		var x: float = clampf(get_local_mouse_position().x - width * 0.5, bounds.position.x, maxf(bounds.position.x, bounds.end.x - width - 16))
		var y: float = clip.position.y - clip.size.y - 2
		if y < bounds.position.y:
			y = clip.end.y + 2
		draw_rect(Rect2(x, y, width, clip.size.y), Color("182331"))
		draw_string(font, Vector2(x + 8, y + 17), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color("ffdf8f"))


func _draw_easing(rect: Rect2, times: Vector2, duration: float) -> void:
	if not times:
		return
	var left: Vector2 = Vector2(rect.position.x, rect.end.y - 2)
	var right: Vector2 = Vector2(rect.end.x, left.y)
	var ramp_in: Vector2 = left + Vector2(rect.size.x * times.x / duration, -5)
	var ramp_out: Vector2 = right - Vector2(rect.size.x * times.y / duration, 5)
	if times.x > 0.0:
		draw_rect(Rect2(rect.position, Vector2(ramp_in.x - left.x, rect.size.y)), Color(0, 0, 0, 0.2))
	if times.y > 0.0:
		draw_rect(Rect2(ramp_out.x, rect.position.y, right.x - ramp_out.x, rect.size.y), Color(0, 0, 0, 0.2))
	draw_polyline([left, ramp_in, ramp_out, right], Color("ffdf8f"), 1.5, true)


func _x(time: float) -> float:
	return PADDING + time * pixels_per_second


func _beat_rect(index: int) -> Rect2:
	var beat: Beat = sequence.beats[index]
	var start: float = _ghost_start if index == _drag_index else beat.start
	if _drag_index >= 0 and index != _drag_index and index in selected and not _trimming and _easing_edge < 0:
		start += _ghost_start - sequence.beats[_drag_index].start
	var length: float = _ghost_duration if index == _drag_index else beat.duration
	if beat.kind == Beat.Kind.TRAVERSAL and length <= 0.0:
		length = traversal_estimates.get(beat.id, 0.0)
	length = minf(length, maxf(sequence.duration - start, 0.0))
	return Rect2(_x(start), RULER_HEIGHT + beat.kind * ROW_HEIGHT + 5.0, maxf(length * pixels_per_second, 14.0), ROW_HEIGHT - 10.0)


func cancel_drag() -> bool:
	if _drag_index < 0 and not _boxing and not _looping and not _panning and not _scrubbing:
		return false
	_drag_index = -1
	_easing_edge = -1
	_boxing = false
	_looping = false
	_scrubbing = false
	_panning = false
	queue_redraw()
	return true


func select_indices(indices: Array) -> void:
	selected.assign(indices)
	selection = selected.back() if selected else -1
	beat_selected.emit(selection)
	queue_redraw()


func _finish_box(point: Vector2) -> void:
	_boxing = false
	var indices: Array[int] = []
	if _add_box:
		indices.assign(selected)
	if point.distance_to(_anchor) < 4.0:
		if not _add_box:
			select_indices(indices)
			_seek_at(point.x)
		return
	var box: Rect2 = Rect2(_anchor, point - _anchor).abs()
	for i: int in sequence.beats.size():
		if sequence.beats[i] and box.intersects(_beat_rect(i)) and i not in indices:
			indices.append(i)
	select_indices(indices)


func _move_limit(change: float) -> float:
	var low: float = -sequence.duration
	var high: float = sequence.duration
	for index: int in selected:
		var beat: Beat = sequence.beats[index]
		low = maxf(low, -beat.start)
		high = minf(high, sequence.duration - maxf(RuntimeDirector.authored_end(beat), beat.start + 0.001))
	return clampf(change, minf(low, 0.0), maxf(high, 0.0))


func set_loop(bounds: Vector2) -> void:
	if not sequence:
		return
	var start: float = clampf(minf(bounds.x, bounds.y), 0.0, sequence.duration)
	var stop: float = clampf(maxf(bounds.x, bounds.y), 0.0, sequence.duration)
	loop_range = Vector2(start, stop) if stop - start >= 0.001 else Vector2.ZERO
	loop_changed.emit(loop_range)
	queue_redraw()


func _zoom_at(point: Vector2, factor: float) -> void:
	var scroll: ScrollContainer = get_parent() as ScrollContainer
	var time: float = (point.x - PADDING) / pixels_per_second
	var offset: float = point.x - scroll.scroll_horizontal
	set_zoom(clampf(pixels_per_second * factor, 35.0, 300.0))
	zoom_changed.emit(pixels_per_second)
	scroll.set_deferred("scroll_horizontal", maxi(0, roundi(_x(time) - offset)))


func _time_at(x: float) -> float:
	return clampf(_snapped((x - PADDING) / pixels_per_second), 0.0, sequence.duration)


func _gui_input(event: InputEvent) -> void:
	if not sequence:
		return
	if event is InputEventMouseButton and event.ctrl_pressed and event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		_zoom_at(event.position, 1.2 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 1.2)
		accept_event()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_MIDDLE:
		_panning = event.pressed
		accept_event()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT:
		if event.pressed and _drag_index < 0 and not _scrubbing and not _boxing and not _looping:
			grab_focus()
			_press(event.position, true)
		elif not event.pressed and _easing_edge >= 0:
			var index: int = _drag_index
			cancel_drag()
			if not _ghost_times.is_equal_approx(sequence.beats[index].easing_times()):
				easing_changed.emit(index, _ghost_times)
		accept_event()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and _easing_edge < 0:
		if event.pressed:
			grab_focus()
			_press(event.position, false, event.shift_pressed, event.is_command_or_control_pressed())
		elif _boxing:
			_finish_box(event.position)
		elif _looping:
			_looping = false
			set_loop(Vector2(_time_at(_anchor.x), _time_at(event.position.x)))
		else:
			var index: int = _drag_index
			_drag_index = -1
			_scrubbing = false
			if index >= 0 and (not is_equal_approx(sequence.beats[index].start, _ghost_start) or not is_equal_approx(sequence.beats[index].duration, _ghost_duration)):
				if selected.size() > 1 and not _trimming:
					group_moved.emit(_ghost_start - sequence.beats[index].start)
				else:
					beat_changed.emit(index, _ghost_start, _ghost_duration)
			elif index >= 0 and _collapse:
				select_indices([index])
			queue_redraw()
		accept_event()
	elif event is InputEventMouseMotion:
		if _panning:
			var scroll: ScrollContainer = get_parent() as ScrollContainer
			scroll.scroll_horizontal -= roundi(event.relative.x)
			scroll.scroll_vertical -= roundi(event.relative.y)
			accept_event()
		elif _boxing or _looping:
			_pointer = event.position
			queue_redraw()
		elif _scrubbing:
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
				return "%s\nGameplay movement · Preview is approximate · %.2f s" % [beat.id, traversal_estimates.get(beat.id, beat.duration)]
			if beat.supports_easing() and beat.duration > 0.0:
				var times: Vector2 = beat.easing_times()
				return "%s · %.3f s\nDuration %.3f s\nEase in %.3f s   ·   Ease out %.3f s\nRight-drag the left or right half to adjust easing." % [beat.id, beat.start, beat.duration, times.x, times.y]
			return "%s\n%s · %.3f s\nDuration %.3f s" % [beat.id, LABELS[beat.kind], beat.start, beat.duration]
	return "Drag to scrub · Shift-drag to loop" if at_position.y < RULER_HEIGHT else "Drag to select · Shift adds · Ctrl toggles · Ctrl+wheel zooms · Middle-drag pans"


func _press(point: Vector2, easing: bool = false, additive: bool = false, toggle: bool = false) -> void:
	_anchor = point
	_pointer = point
	_collapse = false
	for index: int in range(sequence.beats.size() - 1, -1, -1):
		var beat: Beat = sequence.beats[index]
		if not beat:
			continue
		var rect: Rect2 = _beat_rect(index)
		if rect.has_point(point):
			if easing and (not beat.supports_easing() or beat.duration <= 0.0):
				return
			var indices: Array[int] = selected.duplicate()
			if toggle and index in indices:
				indices.erase(index)
				select_indices(indices)
				return
			if not additive and not toggle and index not in indices:
				indices.clear()
			_collapse = index in indices and indices.size() > 1 and not (additive or toggle or easing)
			indices.erase(index)
			indices.append(index)
			select_indices(indices)
			_drag_index = index
			_drag_origin = point.x
			_ghost_start = beat.start
			_ghost_duration = beat.duration
			if easing:
				_easing_edge = 0 if point.x < rect.get_center().x else 1
				_ghost_times = beat.easing_times()
				queue_redraw()
			_trimming = _can_trim(beat) and rect.end.x - point.x <= 7.0
			return
	if easing:
		return
	if point.y >= RULER_HEIGHT:
		_boxing = true
		_add_box = additive or toggle
	elif additive:
		_looping = true
	else:
		_scrubbing = true
		_seek_at(point.x)


func _can_trim(beat: Beat) -> bool:
	return beat.duration > 0.0 and RuntimeDirector.authored_end(beat) > beat.start and beat.kind != Beat.Kind.TRAVERSAL


func _seek_at(x: float) -> void:
	seek_requested.emit(_time_at(x))


func _update_drag(x: float) -> void:
	var beat: Beat = sequence.beats[_drag_index]
	var change: float = (x - _drag_origin) / pixels_per_second
	if _easing_edge >= 0:
		var times: Vector2 = beat.easing_times()
		var limit: float = beat.duration - times[1 - _easing_edge]
		var delta: float = _snapped(change) if _easing_edge == 0 else -_snapped(change)
		_ghost_times[_easing_edge] = clampf(times[_easing_edge] + delta, 0.0, maxf(0.0, limit))
		queue_redraw()
		return
	if _trimming:
		_ghost_duration = clampf(_snapped(beat.duration + change), 0.0, sequence.duration - beat.start)
	else:
		_ghost_start = beat.start + _move_limit(_snapped(beat.start + change) - beat.start)
	queue_redraw()


func _snapped(value: float) -> float:
	return snappedf(value, snap) if snap > 0.0 else value
