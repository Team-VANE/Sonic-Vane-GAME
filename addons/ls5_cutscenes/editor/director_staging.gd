@tool
extends Control

const RuntimeDirector = preload("res://LS5Framework/Objects/Cutscenes/ResourceCutscene.gd")
const SequenceData = preload("res://LS5Framework/Objects/Cutscenes/CutsceneSequence.gd")
const Beat = preload("res://LS5Framework/Objects/Cutscenes/CutsceneBeat.gd")
const Preview = preload("res://addons/ls5_cutscenes/editor/cutscene_preview.gd")
const AXES: Array[Vector3] = [Vector3.RIGHT, Vector3.UP, Vector3.BACK]
const COLORS: Array[Color] = [Color("ee7676"), Color("82d98f"), Color("79a8ff")]

enum Tool { SELECT, MOVE, ROTATE }

signal beat_picked(index: int)
signal pose_committed(index: int, pose: Transform3D)

var preview: Preview
var director: Node3D
var sequence: SequenceData
var selection: int = -1
var tool: Tool = Tool.SELECT
var snap_edits: bool = true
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
	_dragging = false
	queue_redraw()


func selected_pose() -> Transform3D:
	var beat: Beat = _selected_beat()
	return _pose(beat) if beat else Transform3D.IDENTITY


func _selected_beat() -> Beat:
	if not sequence or not director or selection < 0 or selection >= sequence.beats.size():
		return null
	var beat: Beat = sequence.beats[selection]
	return beat if beat and beat.has_pose() and RuntimeDirector.has_pose_binding(director, beat) else null


func _pose(beat: Beat) -> Transform3D:
	return RuntimeDirector.pose_reference(director, beat) * beat.pose_offset


func _draw() -> void:
	if not is_instance_valid(preview) or not sequence or not is_instance_valid(director):
		return
	var camera: Camera3D = preview.get_staging_camera()
	var font: Font = get_theme_default_font()
	for index: int in sequence.beats.size():
		var beat: Beat = sequence.beats[index]
		if not beat or not beat.has_pose() or not RuntimeDirector.has_pose_binding(director, beat):
			continue
		var pose: Transform3D = _ghost if _dragging and index == selection else _pose(beat)
		if camera.is_position_behind(pose.origin):
			continue
		var point: Vector2 = camera.unproject_position(pose.origin)
		if not Rect2(Vector2.ZERO, size).has_point(point):
			continue
		var color: Color = Color("ffd371") if index == selection else Color("b2d4df")
		var radius: float = 7.0 if index == selection else 4.0
		draw_circle(point, radius + 2.0, Color(0.05, 0.08, 0.12, 0.9))
		draw_circle(point, radius, color)
		if beat.kind == Beat.Kind.CAMERA:
			var look: Vector3 = pose.origin - pose.basis.z.normalized() * _axis_length(camera, pose.origin)
			if not camera.is_position_behind(look):
				draw_line(point, camera.unproject_position(look), color, 2.0, true)
		if index == selection:
			var title: String = String(beat.id).replace("_", " ")
			var label_at: Vector2 = point + Vector2(10, -10)
			draw_string_outline(font, label_at, title, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, 5, Color("14202a"))
			draw_string(font, label_at, title, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, color)
			if tool != Tool.SELECT:
				_draw_handles(camera, pose.origin, point)


func _draw_handles(camera: Camera3D, world: Vector3, point: Vector2) -> void:
	var length: float = _axis_length(camera, world)
	for index: int in AXES.size():
		var tip: Vector2 = camera.unproject_position(world + AXES[index] * length)
		if point.distance_to(tip) < 12.0:
			continue
		draw_line(point, tip, COLORS[index], 3.0, true)
		draw_circle(tip, 5.0, COLORS[index])
		draw_string(get_theme_default_font(), tip + Vector2(5, -5), ["X", "Y", "Z"][index], HORIZONTAL_ALIGNMENT_LEFT, -1, 13, COLORS[index])


func _axis_length(camera: Camera3D, point: Vector3) -> float:
	return maxf(absf((point - camera.global_position).dot(camera.global_basis.z)) * 0.1, 0.02)


func _gui_input(event: InputEvent) -> void:
	if not is_instance_valid(preview):
		return
	if event is InputEventMouseButton:
		match event.button_index:
			MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
				if event.pressed:
					preview.zoom(-1.0 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0)
			MOUSE_BUTTON_LEFT:
				if event.pressed:
					_press_at(event.position)
				elif _dragging:
					_dragging = false
					if not _ghost.is_equal_approx(_origin):
						pose_committed.emit(selection, _ghost)
			_:
				return
		accept_event()
		queue_redraw()
	elif event is InputEventMouseMotion:
		if _dragging:
			_drag_to(event.position)
		elif event.button_mask & MOUSE_BUTTON_MASK_RIGHT:
			preview.orbit(event.relative)
		elif event.button_mask & MOUSE_BUTTON_MASK_MIDDLE:
			preview.pan(event.relative)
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
		var center: Vector2 = camera.unproject_position(_origin.origin)
		var length: float = _axis_length(camera, _origin.origin)
		_axis = -1
		var nearest: float = 11.0
		for index: int in AXES.size():
			var tip: Vector2 = camera.unproject_position(_origin.origin + AXES[index] * length)
			if center.distance_to(tip) < 12.0:
				continue
			var distance: float = point.distance_to(Geometry2D.get_closest_point_to_segment(point, center.lerp(tip, 0.25), tip))
			if distance < nearest:
				_axis = index
				nearest = distance
		if _axis >= 0 or point.distance_to(center) <= 10.0:
			_dragging = true
			_ghost = _origin
			_press = point
			return
	var nearest_index: int = -1
	var nearest_distance: float = 14.0
	for index: int in sequence.beats.size():
		var beat: Beat = sequence.beats[index]
		if not beat or not beat.has_pose() or not RuntimeDirector.has_pose_binding(director, beat):
			continue
		var position: Vector3 = _pose(beat).origin
		if not camera.is_position_behind(position):
			var distance: float = camera.unproject_position(position).distance_to(point)
			if distance < nearest_distance:
				nearest_index = index
				nearest_distance = distance
	if nearest_index >= 0:
		beat_picked.emit(nearest_index)


func _drag_to(point: Vector2) -> void:
	var camera: Camera3D = preview.get_staging_camera()
	var axis: Vector3 = AXES[_axis] if _axis >= 0 else Vector3.UP
	var displacement: Vector2 = point - _press
	_ghost = _origin
	if tool == Tool.ROTATE:
		var angle: float = (displacement.x - displacement.y) * 0.012
		if snap_edits:
			angle = snappedf(angle, deg_to_rad(5.0))
		_ghost.basis = Basis(axis, angle) * _origin.basis
		return
	if _axis >= 0:
		var length: float = _axis_length(camera, _origin.origin)
		var from: Vector2 = camera.unproject_position(_origin.origin)
		var line: Vector2 = camera.unproject_position(_origin.origin + axis * length) - from
		if line.length_squared() > 1.0:
			var distance: float = displacement.dot(line) / line.length_squared() * length
			_ghost.origin += axis * (snappedf(distance, 0.25) if snap_edits else distance)
	else:
		var plane: Plane = Plane(camera.global_basis.z, _origin.origin)
		var start: Variant = plane.intersects_ray(camera.project_ray_origin(_press), camera.project_ray_normal(_press))
		var finish: Variant = plane.intersects_ray(camera.project_ray_origin(point), camera.project_ray_normal(point))
		if start is Vector3 and finish is Vector3:
			var delta: Vector3 = finish - start
			_ghost.origin += delta.snappedf(0.25) if snap_edits else delta
