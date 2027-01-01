@tool
extends Control

const RuntimeDirector = preload("res://LS5Framework/Objects/Cutscenes/ResourceCutscene.gd")
const SequenceData = preload("res://LS5Framework/Objects/Cutscenes/CutsceneSequence.gd")
const Beat = preload("res://LS5Framework/Objects/Cutscenes/CutsceneBeat.gd")
const Preview = preload("res://addons/ls5_cutscenes/editor/cutscene_preview.gd")
const AXES: Array[Vector3] = [Vector3.RIGHT, Vector3.UP, Vector3.BACK]
const COLORS: Array[Color] = [Color("ee7676"), Color("82d98f"), Color("79a8ff")]

const STEPS: int = 96
const CENTER: int = 3
const GOLD: Color = Color("ffdb79")
const OUTLINE: Color = Color("101725")
const NAMES: PackedStringArray = ["X", "Y", "Z", "View"]

enum Tool { SELECT, MOVE, ROTATE, PATH }
const HANDLE_NAMES: PackedStringArray = ["Departure", "Arrival"]

signal beat_picked(index: int)
signal path_committed(index: int, handle: int, offset: Vector3)
signal pose_committed(index: int, pose: Transform3D)

var preview: Preview
var director: Node3D
var sequence: SequenceData
var selection: int = -1
var tool: Tool = Tool.SELECT
var snap_edits: bool = true
var local_axes: bool = false
var _paths: Array[Beat] = []
var _previous: Dictionary[Beat, Beat] = {}
var _path_handle: int = -1
var _hover: int = -1
var _direction: Vector3
var _plane: Plane
var _start: Vector3
var _tangent: Vector2
var _angle: float
var _last_angle: float
var _readout: String
var _dragging: bool = false
var _axis: int = -1
var _origin: Transform3D
var _ghost: Transform3D
var _press: Vector2


func configure(source: Preview, scene_director: Node3D, data: SequenceData, selected: int) -> void:
	preview = source
	director = scene_director
	sequence = data
	selection = selected
	_paths.clear()
	_previous.clear()
	if sequence and director:
		var last: Dictionary[String, Beat] = {}
		for beat: Beat in RuntimeDirector.ordered_beats(sequence):
			if not beat.has_pose() or not RuntimeDirector.has_pose_binding(director, beat):
				continue
			var channel: String = "player" if beat.is_player_motion() else ("actor/" + String(beat.actor_role) if beat.kind == Beat.Kind.ACTOR_MOVE else "camera")
			if last.has(channel):
				_previous[beat] = last[channel]
			last[channel] = beat
			if beat.supports_easing() and beat.duration > 0.0:
				_paths.append(beat)
	cancel_drag()


func selected_pose() -> Transform3D:
	var beat: Beat = _selected_beat()
	return _pose(beat) if beat else Transform3D.IDENTITY


func _selected_beat() -> Beat:
	if not sequence or not director or selection < 0 or selection >= sequence.beats.size():
		return null
	var beat: Beat = sequence.beats[selection]
	return beat if beat and beat.has_pose() and RuntimeDirector.has_pose_binding(director, beat) else null


func _pose(beat: Beat) -> Transform3D:
	if beat.has_attachment() and preview and preview.motion_paths_cache.has(beat):
		return preview.motion_paths_cache[beat].to
	return RuntimeDirector.pose_reference(director, beat) * beat.pose_offset



func _ready() -> void:
	clip_contents = true
	focus_mode = Control.FOCUS_CLICK
	mouse_exited.connect(func() -> void: _highlight(-1))
	visibility_changed.connect(cancel_drag)
	resized.connect(cancel_drag)


func cancel_drag() -> bool:
	var active: bool = _dragging
	_dragging = false
	_highlight(-1)
	queue_redraw()
	return active


func _highlight(index: int) -> void:
	if index != _hover:
		_hover = index
		mouse_default_cursor_shape = CURSOR_CROSS if index >= 0 else CURSOR_ARROW
		queue_redraw()


func _radius() -> float:
	return clampf(minf(size.x, size.y) * 0.24, 32.0, get_theme_default_font_size() * 6.0)


func _length(camera: Camera3D, point: Vector3) -> float:
	var depth: float = (camera.global_position - point).dot(camera.global_basis.z)
	var pixel: Vector2 = camera.unproject_position(point)
	return minf(depth * 0.65, point.distance_to(camera.project_position(pixel + Vector2.RIGHT * _radius(), depth)))


func _draw() -> void:
	if not is_instance_valid(preview) or not sequence or not is_instance_valid(director):
		return
	var camera: Camera3D = preview.get_staging_camera()
	_draw_paths(camera)
	for index: int in sequence.beats.size():
		var beat: Beat = sequence.beats[index]
		if index == selection or not beat or not beat.has_pose() or not RuntimeDirector.has_pose_binding(director, beat):
			continue
		var pose: Transform3D = _pose(beat)
		if camera.is_position_behind(pose.origin):
			continue
		var point: Vector2 = camera.unproject_position(pose.origin)
		draw_circle(point, 6, OUTLINE)
		draw_circle(point, 4, Color("b2d4df"))
		if beat.kind == Beat.Kind.CAMERA:
			_line(point, camera.unproject_position(pose.origin - pose.basis.z.normalized() * _length(camera, pose.origin) * 0.35), Color("b2d4df"), 1.5)
	var selected: Beat = _selected_beat()
	if not selected:
		return
	var current: Transform3D = _ghost if _dragging and tool != Tool.PATH else selected_pose()
	if tool == Tool.PATH:
		current = _path_pose(selected)
	if camera.is_position_behind(current.origin):
		_caption("Behind view · F to frame")
		return
	var center: Vector2 = camera.unproject_position(current.origin)
	if selected.has_attachment() and preview.motion_paths_cache.has(selected):
		var pivot: Vector3 = preview.motion_paths_cache[selected].reference.origin
		if not camera.is_position_behind(pivot):
			var anchor: Vector2 = camera.unproject_position(pivot)
			if anchor.distance_to(center) > 12.0:
				draw_dashed_line(anchor, center, GOLD, 1.5, 5.0)
				draw_circle(anchor, 6.0, GOLD, false, 2.0, true)
	if selected.kind == Beat.Kind.CAMERA:
		_draw_camera(camera, current)
		if selected.aim != Beat.Aim.FREE:
			var target: Variant = preview.target_point(selected)
			if target != null and not camera.is_position_behind(target):
				var pixel: Vector2 = camera.unproject_position(target)
				var tint: Color = Color("67f5c1")
				draw_dashed_line(center, pixel, tint, 1.5, 6.0)
				draw_circle(pixel, 8.0, tint, false, 2.0, true)
				draw_circle(pixel, 2.0, tint)
	if tool != Tool.PATH and tool != Tool.SELECT:
		_handles(camera, _origin if _dragging and tool == Tool.ROTATE else current, Vector2.ZERO, true)
	draw_circle(center, 8, OUTLINE)
	draw_circle(center, 6, Color.WHITE if _hover == CENTER else GOLD)
	if tool == Tool.PATH:
		_draw_controls(camera)
	var title: String = String(selected.id).replace("_", " ")
	if _dragging:
		title += "   |   " + _readout
	elif _hover >= 0:
		title += "   |   " + (HANDLE_NAMES[_hover] if tool == Tool.PATH else NAMES[_hover])
	elif tool == Tool.PATH:
		title += "   |   Drag a diamond" if selected_path() else "   |   Select a timed cinematic move"
	elif not Rect2(Vector2.ZERO, size).has_point(center):
		title += "   |   F to frame"
	if selected.has_attachment():
		title += "   |   " + str(Beat.Space.keys()[selected.space]).capitalize()
	if preview.motion_paths_cache.has(selected) and preview.motion_paths_cache[selected].missed:
		title += "   |   Missing ground contact"
	_caption(title)


func _path_pose(beat: Beat) -> Transform3D:
	if _dragging and tool in [Tool.MOVE, Tool.ROTATE] and beat == _selected_beat():
		return _ghost
	if preview and preview.motion_paths_cache.has(beat):
		return preview.motion_paths_cache[beat].to
	return _pose(beat)


func _path_points(beat: Beat) -> PackedVector3Array:
	var from: Transform3D
	if _previous.has(beat):
		from = _path_pose(_previous[beat])
	else:
		var source: Node3D
		match beat.kind:
			Beat.Kind.CAMERA:
				source = director.get("shot_camera") as Node3D
			Beat.Kind.PLAYER_MOVE:
				source = director.get("player_pose") as Node3D
			Beat.Kind.ACTOR_MOVE:
				source = RuntimeDirector.motion_actor(director, beat.actor_role)
		if not source:
			return []
		from = source.global_transform
	var points: PackedVector3Array = beat.motion_path(from, _path_pose(beat).origin, director.global_basis)
	if preview and preview.motion_paths_cache.has(beat):
		points[1] += Vector3(preview.motion_paths_cache[beat].get("impulse", Vector3.ZERO))
	if _dragging and tool == Tool.PATH and beat == _selected_beat():
		points[_path_handle + 1] = _ghost.origin
	return points


func selected_path() -> PackedVector3Array:
	var beat: Beat = _selected_beat()
	if not beat or not beat.supports_easing() or beat.duration <= 0.0:
		return []
	return _path_points(beat)


func _draw_paths(camera: Camera3D) -> void:
	var selected: Beat = _selected_beat()
	for beat: Beat in _paths:
		if beat != selected and tool != Tool.PATH:
			continue
		var points: PackedVector3Array = _path_points(beat)
		if not points:
			continue
		var color: Color = Color("57e8ef") if beat.kind == Beat.Kind.CAMERA else Color("8fefac")
		if beat != selected:
			color = color.darkened(0.4)
		var samples: PackedVector3Array = []
		if (not _dragging or beat.has_attachment()) and (beat.motion == Beat.Motion.MOVE or beat.has_attachment() or beat.momentum_time > 0.0) and preview.motion_paths_cache.has(beat):
			samples = preview.motion_paths_cache[beat].get("samples", PackedVector3Array())
			if samples.size() < 2:
				samples = PackedVector3Array()
			if preview.motion_paths_cache[beat].missed:
				color = Color("ff965a")
		var count: int = samples.size() - 1 if samples else (64 if beat == selected else 24)
		var previous: Vector3 = samples[0] if samples else points[0]
		var times: Vector2 = beat.easing_times()
		for step: int in range(1, count + 1):
			var next: Vector3 = samples[step] if samples else points[0].bezier_interpolate(points[1], points[2], points[3], float(step) / count)
			if samples and _dragging and beat == selected and beat.has_attachment():
				var weight: float = beat.motion_fraction(beat.duration * float(step) / count, times)
				var delta: Vector3 = _ghost.origin - _origin.origin
				if tool == Tool.PATH:
					next += delta * 3.0 * weight * (1.0 - weight) * (weight if _path_handle else 1.0 - weight)
				elif tool == Tool.MOVE:
					next += delta * weight
			if not camera.is_position_behind(previous) and not camera.is_position_behind(next):
				var pixel: Vector2 = camera.unproject_position(next)
				_line(camera.unproject_position(previous), pixel, color, 2.5 if beat == selected else 1.5)
				if beat == selected and step % 8 == 0:
					draw_circle(pixel, 3, Color.WHITE)
			previous = next


func _handle_pixel(camera: Camera3D, points: PackedVector3Array, index: int) -> Vector2:
	var pixel: Vector2 = camera.unproject_position(points[index + 1])
	var other: Vector3 = points[2 - index]
	if not camera.is_position_behind(other) and pixel.distance_to(camera.unproject_position(other)) < 22.0:
		pixel.y += 16.0 if index else -16.0
	return pixel


func _draw_controls(camera: Camera3D) -> void:
	var points: PackedVector3Array = selected_path()
	if not points:
		return
	for i: int in 2:
		var anchor: Vector3 = points[i * 3]
		var handle: Vector3 = points[i + 1]
		if camera.is_position_behind(handle):
			continue
		var pixel: Vector2 = _handle_pixel(camera, points, i)
		var color: Color = GOLD if i == (_path_handle if _dragging else _hover) else Color("99f7ff")
		if not camera.is_position_behind(anchor):
			var anchor_pixel: Vector2 = camera.unproject_position(anchor)
			if anchor_pixel.distance_to(pixel) > 1.0:
				draw_dashed_line(anchor_pixel, pixel, color, 2.0, 6.0)
		draw_circle(pixel, 10, OUTLINE)
		draw_colored_polygon([pixel + Vector2.UP * 9, pixel + Vector2.RIGHT * 9, pixel + Vector2.DOWN * 9, pixel + Vector2.LEFT * 9], color)
		var label: Vector2 = pixel + Vector2(12, -9 if not i else 18)
		draw_string_outline(get_theme_default_font(), label, HANDLE_NAMES[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 13, 4, OUTLINE)
		draw_string(get_theme_default_font(), label, HANDLE_NAMES[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 13, color)


func _pick_handle(camera: Camera3D, point: Vector2) -> int:
	if tool == Tool.SELECT or not _selected_beat():
		return -1
	if tool != Tool.PATH:
		return _handles(camera, selected_pose(), point, false)
	var points: PackedVector3Array = selected_path()
	if not points:
		return -1
	var best: float = 13.0
	var hit: int = -1
	for i: int in 2:
		if camera.is_position_behind(points[i + 1]):
			continue
		var distance: float = _handle_pixel(camera, points, i).distance_to(point)
		if distance < best:
			hit = i
			best = distance
	return hit


func _caption(title: String) -> void:
	var font: Font = get_theme_default_font()
	var pixels: int = get_theme_default_font_size()
	var width: float = minf(size.x - 16, font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x + 20)
	draw_rect(Rect2(8, 8, width, pixels + 14), Color(OUTLINE, 0.91))
	draw_string(font, Vector2(18, pixels + 12), title, HORIZONTAL_ALIGNMENT_LEFT, width - 16, pixels, GOLD)


func _line(a: Vector2, b: Vector2, color: Color, width: float) -> void:
	draw_line(a, b, OUTLINE, width + 2, true)
	draw_line(a, b, color, width, true)


func _draw_camera(camera: Camera3D, pose: Transform3D) -> void:
	var length: float = _length(camera, pose.origin) * 0.69
	var center: Vector2 = camera.unproject_position(pose.origin)
	var corners: PackedVector2Array = []
	for offset: Vector3 in [Vector3(-0.48, 0.27, -1), Vector3(0.48, 0.27, -1), Vector3(0.48, -0.27, -1), Vector3(-0.48, -0.27, -1)]:
		var corner: Vector2 = camera.unproject_position(pose.origin + pose.basis.orthonormalized() * offset * length)
		corners.append(corner)
		_line(center, corner, GOLD, 1.5)
	corners.append(corners[0])
	draw_polyline(corners, GOLD, 2, true)
	_line(corners[0], corners[1], GOLD, 4)


# Drawing and picking share the same projected segments.
func _handles(camera: Camera3D, pose: Transform3D, mouse: Vector2, paint: bool) -> int:
	if camera.is_position_behind(pose.origin):
		return -1
	var center: Vector2 = camera.unproject_position(pose.origin)
	if not paint and tool == Tool.MOVE and mouse.distance_to(center) <= 10:
		return CENTER
	var length: float = _length(camera, pose.origin)
	var frame: Basis = pose.basis.orthonormalized() if local_axes else Basis.IDENTITY
	var best: float = 9.0
	var hit: int = -1
	var active: int = _axis if _dragging else _hover
	if not paint:
		active = -1
	for pass_index: int in 3:
		var i: int = (pass_index + active + 1) % 3 if active >= 0 and active < 3 else pass_index
		var axis: Vector3 = frame[i]
		var color: Color = GOLD if i == active else COLORS[i]
		var width: float = 4.5 if i == active else 2.5
		if tool == Tool.MOVE:
			var tip: Vector2 = camera.unproject_position(pose.origin + axis * length)
			if tip.distance_to(center) < 18:
				continue
			var along: Vector2 = center.direction_to(tip)
			if paint:
				_line(center, tip - along * 6, color, width)
				var base: Vector2 = tip - along * 13
				draw_colored_polygon([tip, base + along.orthogonal() * 6, base - along.orthogonal() * 6], color)
				var label: Vector2 = tip + along * 13 + Vector2(-5, 5)
				draw_string_outline(get_theme_default_font(), label, NAMES[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 14, 5, OUTLINE)
				draw_string(get_theme_default_font(), label, NAMES[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 14, color)
			else:
				var distance: float = mouse.distance_to(Geometry2D.get_closest_point_to_segment(mouse, center, tip))
				if distance < best:
					best = distance
					hit = i
			continue
		var u: Vector3 = frame[(i + 1) % 3]
		var v: Vector3 = axis.cross(u)
		var prev: Vector2 = camera.unproject_position(pose.origin + u * length)
		var view: Vector3 = pose.origin.direction_to(camera.global_position)
		var edge_bias: float = 1.25 * (1.0 - absf(axis.dot(view)))
		var ring: PackedVector2Array = [prev]
		var colors: PackedColorArray = [color]
		for step: int in range(1, STEPS + 1):
			var angle: float = TAU * step / STEPS
			var radial: Vector3 = u * cos(angle) + v * sin(angle)
			var next: Vector2 = camera.unproject_position(pose.origin + radial * length)
			var back: bool = radial.dot(view) < -0.02
			if paint:
				ring.append(next)
				colors.append(Color(color, 0.48 if back and active != i else 1.0))
			else:
				var distance: float = mouse.distance_to(Geometry2D.get_closest_point_to_segment(mouse, prev, next))
				distance += edge_bias
				if back:
					distance += 1.5
				if distance < best:
					best = distance
					hit = i
					_tangent = prev.direction_to(next)
			prev = next
		if paint:
			draw_polyline(ring, Color(OUTLINE, 0.6), width + 2, true)
			draw_polyline_colors(ring, colors, width, true)
	return hit


func _gui_input(event: InputEvent) -> void:
	if not is_instance_valid(preview):
		return
	if event is InputEventMouseButton:
		match event.button_index:
			MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
				if event.pressed and not _dragging:
					preview.zoom(-1.0 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0)
					_highlight(-1)
			MOUSE_BUTTON_LEFT:
				if event.pressed:
					grab_focus()
					_press_at(event.position)
				elif _dragging:
					_dragging = false
					if not _ghost.is_equal_approx(_origin):
						if tool == Tool.PATH:
							var shot: Beat = _selected_beat()
							var offset: Vector3 = shot.path_arrival if _path_handle else shot.path_departure
							offset += director.global_basis.inverse() * (_ghost.origin - _origin.origin)
							path_committed.emit(selection, _path_handle, offset)
						else:
							pose_committed.emit(selection, _ghost)
			MOUSE_BUTTON_RIGHT:
				if event.pressed:
					cancel_drag()
			_:
				return
	elif event is InputEventMouseMotion:
		if _dragging:
			_drag_to(event.position, event.ctrl_pressed != snap_edits)
		elif event.button_mask & MOUSE_BUTTON_MASK_RIGHT:
			preview.orbit(event.relative)
		elif event.button_mask & MOUSE_BUTTON_MASK_MIDDLE:
			preview.pan(event.relative)
		else:
			_highlight(_pick_handle(preview.get_staging_camera(), event.position))
			return
	else:
		return
	accept_event()
	queue_redraw()


func _press_at(point: Vector2) -> void:
	if not sequence or not director:
		return
	var camera: Camera3D = preview.get_staging_camera()
	if tool != Tool.SELECT and _selected_beat():
		_origin = selected_pose()
		_axis = _pick_handle(camera, point)
		if _axis >= 0:
			if tool == Tool.PATH:
				_path_handle = _axis
				_origin.origin = selected_path()[_path_handle + 1]
				_axis = CENTER
			_begin_drag(camera, point)
			return
	var nearest_index: int = -1
	var nearest_distance: float = 14.0
	for index: int in sequence.beats.size():
		var beat: Beat = sequence.beats[index]
		if not beat or not beat.has_pose() or not RuntimeDirector.has_pose_binding(director, beat):
			continue
		var world: Vector3 = _pose(beat).origin
		if not camera.is_position_behind(world):
			var distance: float = camera.unproject_position(world).distance_to(point)
			if distance < nearest_distance:
				nearest_index = index
				nearest_distance = distance
	if nearest_index >= 0:
		beat_picked.emit(nearest_index)


func _intersect(camera: Camera3D, point: Vector2) -> Variant:
	return _plane.intersects_ray(camera.project_ray_origin(point), camera.project_ray_normal(point))


func _begin_drag(camera: Camera3D, point: Vector2) -> void:
	_ghost = _origin
	_press = point
	_angle = 0.0
	_last_angle = 0.0
	_readout = HANDLE_NAMES[_path_handle] if tool == Tool.PATH else NAMES[_axis]
	var normal: Vector3 = camera.global_basis.z
	if _axis != CENTER:
		_direction = _origin.basis.orthonormalized()[_axis] if local_axes else AXES[_axis]
		var view: Vector3 = _origin.origin.direction_to(camera.global_position)
		if tool == Tool.MOVE:
			normal = view.slide(_direction).normalized()
		else:
			normal = _direction
			# Edge-on rings use the projected positive tangent.
			if absf(view.dot(normal)) >= 0.1:
				_tangent = Vector2.ZERO
	_plane = Plane(normal, _origin.origin)
	var start: Variant = _intersect(camera, point)
	if start is Vector3:
		_start = start
	elif tool != Tool.ROTATE or not _tangent:
		return
	_dragging = true


func _drag_to(point: Vector2, snapping: bool) -> void:
	var camera: Camera3D = preview.get_staging_camera()
	var finish: Variant = _intersect(camera, point)
	if tool == Tool.ROTATE:
		if _tangent:
			_angle = (point - _press).dot(_tangent) / _radius()
		elif finish is Vector3:
			var radial: Vector3 = finish - _origin.origin
			if radial.is_zero_approx():
				return
			var angle: float = (_start - _origin.origin).signed_angle_to(radial, _direction)
			_angle += wrapf(angle - _last_angle, -PI, PI)
			_last_angle = angle
		var applied: float = snappedf(_angle, deg_to_rad(5.0)) if snapping else _angle
		_ghost.basis = Basis(_direction, applied) * _origin.basis
		_readout = "%s  %+.1f°" % [NAMES[_axis], rad_to_deg(applied)]
	elif finish is Vector3:
		var delta: Vector3 = finish - _start
		if _axis == CENTER:
			if snapping:
				var frame: Basis = camera.global_basis
				delta = frame * (frame.inverse() * delta).snappedf(0.25)
			_readout = "%s  %s" % [HANDLE_NAMES[_path_handle] if tool == Tool.PATH else "View", delta.snappedf(0.001)]
		else:
			var distance: float = delta.dot(_direction)
			if snapping:
				distance = snappedf(distance, 0.25)
			delta = _direction * distance
			_readout = "%s  %+.3f" % [NAMES[_axis], distance]
		_ghost.origin = _origin.origin + delta
