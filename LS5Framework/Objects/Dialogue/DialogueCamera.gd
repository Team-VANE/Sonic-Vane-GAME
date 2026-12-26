extends Node3D

const Constraint = preload("res://LS5Framework/Objects/Camera/CameraConstraint.gd")
const PositionTrait = preload("res://LS5Framework/Scripts/Camera/Constraints/CameraPositionTrait.gd")
const OrientationTrait = preload("res://LS5Framework/Scripts/Camera/Constraints/CameraOrientationTrait.gd")
const TransitionTrait = preload("res://LS5Framework/Scripts/Camera/Constraints/CameraTransitionTrait.gd")
const LensTrait = preload("res://LS5Framework/Scripts/Camera/Constraints/CameraLensTrait.gd")
const DialogueLine = preload("res://LS5Framework/Objects/Dialogue/DialogueLine.gd")

## Priority relative to other active camera constraints.
@export var priority: int = 40
## Blend from gameplay framing into the conversation. Zero cuts immediately.
@export_range(0.0, 10.0, 0.05, "or_greater", "suffix:s") var enter_seconds: float = 0.45
## Blend back to the previous camera framing. Zero cuts immediately.
@export_range(0.0, 10.0, 0.05, "or_greater", "suffix:s") var exit_seconds: float = 0.5
## Easing curve used by both camera transitions.
@export var easing: TransitionTrait.Easing = TransitionTrait.Easing.SMOOTHSTEP
## Blend time when the speaker or an authored shot changes. Zero cuts between shots.
@export_range(0.0, 10.0, 0.05, "or_greater", "suffix:s") var speaker_change_seconds: float = 0.0
## Check for clear space beside either participant before committing to an automatic shot.
@export var probe_open_positions: bool = true
## Minimum clearance around the camera during automatic shot selection.
@export_range(0.05, 1.0, 0.01, "suffix:m") var probe_radius: float = 0.22
## Position and aim tracking response. Lower values produce slower reframing.
@export_range(0.0, 30.0, 0.1, "or_greater") var tracking_response: float = 5.0
## Use the current speaker as the shot's focus as dialogue changes.
@export var follow_current_speaker: bool = true
## Weight toward the current speaker. Half frames the midpoint between speaker and player.
@export_range(0.5, 1.0, 0.05) var speaker_focus: float = 0.85
## Eye height above the player's origin, relative to gravity up.
@export var player_eye_height: float = 0.55
## Eye height above a non-player speaker's origin when no marker is supplied.
@export var speaker_eye_height: float = 1.4
## Side, height, and setback of the camera relative to the midpoint of the conversation.
## Positive X chooses the side nearest the existing camera. Negative X chooses the opposite side.
@export var shot_offset: Vector3 = Vector3(3.1, 0.35, 2.3)
## Optional head marker for the initial non-player speaker.
@export var speaker_anchor: Node3D
## Optional fixed camera position. Without this marker, the shot follows the participants.
@export var position_marker: Node3D
## Apply the conversation field of view when enabled.
@export var override_fov: bool = true
## Vertical field of view used during the conversation.
@export_range(25.0, 100.0, 0.5, "suffix:deg") var fov: float = 54.0

var _constraint: Constraint
var _aim_point: Node3D
var _listener: Node3D
var _host: Node3D
var _speaker: Node3D
var _shot_axis: Vector3 = Vector3.BACK
var _camera_side: float = 1.0
var _line: DialogueLine
var _shot_dirty: bool = false
var _reframe_pending: bool = false
var _selected_offset: Vector3


func _ready() -> void:
	set_physics_process(false)


func begin(listener: Node3D, speaker: Node3D, line: DialogueLine = null) -> void:
	end()
	_listener = listener
	_host = speaker if speaker and speaker != listener else get_parent() as Node3D
	if not is_instance_valid(_host):
		_host = listener
	_speaker = speaker
	_line = line
	var up: Vector3 = _gravity_up()
	var player_axis: Vector3 = (_listener.global_position - _host.global_position).slide(up)
	var camera: Camera3D = get_viewport().get_camera_3d()
	if player_axis.is_zero_approx() and camera:
		player_axis = (camera.global_position - _host.global_position).slide(up)
	if player_axis.is_zero_approx():
		player_axis = _host.global_basis.z.slide(up)
	if player_axis.is_zero_approx():
		player_axis = Vector3.RIGHT.slide(up) if absf(up.x) < 0.9 else Vector3.BACK.slide(up)
	_shot_axis = player_axis.normalized()
	_camera_side = 1.0
	if camera and up.cross(_shot_axis).dot(camera.global_position - _host.global_position) < 0.0:
		_camera_side = -1.0
	_build_constraint()
	_shot_dirty = true
	_selected_offset = _preferred_offset(_line)
	_update_shot()
	if not _constraint.activate(listener):
		end()
		return
	set_physics_process(true)


func set_line(speaker: Node3D, line: DialogueLine) -> void:
	if not is_instance_valid(_constraint) or _line == line and _speaker == speaker:
		return
	var shot_changed: bool = _shot_marker(line) != _shot_marker(_line) or _preferred_offset(line) != _preferred_offset(_line)
	var speaker_changed: bool = follow_current_speaker and speaker != _speaker
	_speaker = speaker
	_line = line
	if speaker_changed or shot_changed:
		_shot_dirty = true
		_reframe_pending = true


func end() -> void:
	set_physics_process(false)
	if is_instance_valid(_constraint):
		_constraint.deactivate()
		_constraint.queue_free()
	_constraint = null
	_aim_point = null
	_listener = null
	_host = null
	_speaker = null
	_line = null
	_reframe_pending = false


func _build_constraint() -> void:
	_constraint = Constraint.new()
	_constraint.require_group = &""
	_constraint.constraint_priority = priority
	_constraint.retain_heading_on_release = false
	_constraint.suppress_on_manual_look = false
	_constraint.suppress_speed_effects = true
	_constraint.collision_mode = Constraint.CollisionMode.ENABLED
	_constraint.up_mode = Constraint.UpMode.GRAVITY
	_aim_point = Node3D.new()
	_constraint.add_child(_aim_point)
	add_child(_constraint)
	var position_trait: PositionTrait = PositionTrait.new()
	position_trait.source_path = NodePath("")
	position_trait.tracking_response = tracking_response
	_constraint.position_traits.assign([position_trait])
	var aim: OrientationTrait = OrientationTrait.new()
	aim.mode = OrientationTrait.Mode.FACE_TARGET
	aim.target_node = _aim_point
	aim.target_offset = Vector3.ZERO
	aim.tracking_response = tracking_response
	_constraint.orientation_traits.assign([aim])
	_constraint.transition_traits.assign([_transition(enter_seconds, TransitionTrait.Phase.ENTRY), _transition(exit_seconds, TransitionTrait.Phase.EXIT)])
	if override_fov:
		var lens: LensTrait = LensTrait.new()
		lens.mode = LensTrait.Mode.FIXED_FOV
		lens.fov = fov
		_constraint.lens_traits.append(lens)


func _transition(seconds: float, phase: TransitionTrait.Phase) -> TransitionTrait:
	var transition: TransitionTrait = TransitionTrait.new()
	transition.phase = phase
	transition.mode = TransitionTrait.Mode.TIMED if seconds > 0.0 else TransitionTrait.Mode.INSTANT
	transition.duration = seconds
	transition.easing = easing
	return transition


func _gravity_up() -> Vector3:
	if _listener.has_method(&"get_gravity_up"):
		var up: Vector3 = _listener.call(&"get_gravity_up")
		if not up.is_zero_approx():
			return up.normalized()
	return Vector3.UP


func _eye(actor: Node3D, up: Vector3) -> Vector3:
	if actor == _host and is_instance_valid(speaker_anchor):
		return speaker_anchor.global_position
	return actor.global_position + up * (player_eye_height if actor == _listener else speaker_eye_height)


func _physics_process(_delta: float) -> void:
	if not is_instance_valid(_listener) or not is_instance_valid(_host) or not is_instance_valid(_constraint):
		end()
		return
	_update_shot()


func _update_shot() -> void:
	var up: Vector3 = _gravity_up()
	var target: Node3D = _speaker if follow_current_speaker and is_instance_valid(_speaker) else _host
	var partner: Node3D = _host if target == _listener else _listener
	var eye: Vector3 = _eye(target, up)
	var partner_eye: Vector3 = _eye(partner, up)
	var center: Vector3 = eye.lerp(partner_eye, 0.5)
	_aim_point.global_position = center.lerp(eye, speaker_focus * 2.0 - 1.0)
	var forward: Vector3 = (partner_eye - eye).slide(up).normalized()
	if forward.is_zero_approx():
		forward = _shot_axis.slide(up).normalized()
	if forward.is_zero_approx():
		forward = Vector3.RIGHT.slide(up).normalized() if absf(up.x) < 0.9 else Vector3.BACK.slide(up).normalized()
	var side: Vector3 = up.cross(forward) * _camera_side
	if side.dot(up.cross(_shot_axis) * _camera_side) < 0.0:
		side = -side
	var frame: Transform3D = Transform3D(Basis(side, up, forward), center)
	var marker: Node3D = _shot_marker(_line)
	if _shot_dirty and Engine.is_in_physics_frame():
		_selected_offset = _preferred_offset(_line)
		if probe_open_positions and not marker:
			_selected_offset = _probe_offset(frame, eye, target, partner, _selected_offset)
		_shot_dirty = false
	var origin: Vector3 = marker.global_position if marker else frame * _selected_offset
	_constraint.set_locked_transform(Transform3D(Basis.IDENTITY, origin))
	if _reframe_pending and not _shot_dirty:
		_reframe_pending = false
		var duration: float = _line.camera_transition_seconds if _line and _line.camera_transition_seconds >= 0.0 else speaker_change_seconds
		var rig: Node3D = _constraint._camera_rig
		if is_instance_valid(rig):
			rig.call(&"reframe_camera_constraint", _constraint, _transition(duration, TransitionTrait.Phase.ENTRY))


func _preferred_offset(line: DialogueLine) -> Vector3:
	return line.camera_offset if line and line.override_camera_offset else shot_offset


func _shot_marker(line: DialogueLine) -> Node3D:
	if line and not line.camera_position_marker.is_empty():
		var marker: Node3D = get_node_or_null(line.camera_position_marker) as Node3D
		if marker:
			return marker
	return position_marker if is_instance_valid(position_marker) else null


func _probe_offset(frame: Transform3D, eye: Vector3, target: Node3D, partner: Node3D, preferred: Vector3) -> Vector3:
	var query: PhysicsShapeQueryParameters3D = PhysicsShapeQueryParameters3D.new()
	var sphere: SphereShape3D = SphereShape3D.new()
	sphere.radius = probe_radius
	query.shape = sphere
	var rig: Node3D = _constraint._camera_rig
	query.collision_mask = int(rig.get("camera_collision_mask")) if is_instance_valid(rig) else 1
	var excludes: Array[RID] = []
	for actor: Node3D in [target, partner]:
		if actor is CollisionObject3D:
			excludes.append(actor.get_rid())
	query.exclude = excludes
	query.transform = Transform3D(Basis.IDENTITY, eye)
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var mirrored: Vector3 = Vector3(-preferred.x, preferred.y, preferred.z)
	var tight: Vector3 = Vector3(preferred.x * 0.65, preferred.y, preferred.z * 0.6)
	var options: Array[Vector3] = [preferred, mirrored, tight, Vector3(-tight.x, tight.y, tight.z)]
	var camera: Camera3D = get_viewport().get_camera_3d()
	for offset: Vector3 in options:
		query.motion = frame * offset - eye
		var travel: PackedFloat32Array = space.cast_motion(query)
		if not travel.is_empty() and travel[0] >= 1.0:
			return offset
	if camera:
		return frame.affine_inverse() * camera.global_position
	return preferred


func _exit_tree() -> void:
	end()
