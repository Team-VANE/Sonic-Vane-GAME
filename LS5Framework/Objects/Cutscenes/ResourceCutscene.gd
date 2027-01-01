extends "res://LS5Framework/Scripts/World/LevelCutscene.gd"

const SequenceData = preload("res://LS5Framework/Objects/Cutscenes/CutsceneSequence.gd")
const Attachment = preload("res://LS5Framework/Objects/Cutscenes/CinematicAttachment.gd")
const Beat = preload("res://LS5Framework/Objects/Cutscenes/CutsceneBeat.gd")
const DialogueLine = preload("res://LS5Framework/Objects/Dialogue/DialogueLine.gd")
const DialogueRunner = preload("res://LS5Framework/Objects/Dialogue/DialogueRunner.gd")
const NO_ALIGNMENT_LAYER: int = 1 << 6
const GENERATED_LIBRARY: StringName = &"resource_sequence"

## Reusable sequence authored independently of the level instance.
@export var sequence_data: SequenceData
## Marker paths relative to this cutscene, keyed by beat binding.
@export var marker_paths: Dictionary[StringName, NodePath] = {}
## Optional transform roots for actor blocking, keyed by actor role.
@export var actor_motion_paths: Dictionary[StringName, NodePath] = {}
## Place the player at Player Pose before starting live gameplay movement.
@export var stage_player_on_entry: bool = false
## Runner used for subtitles and voice while the cutscene clock is held.
@export var dialogue_runner: DialogueRunner
## Tap this action to advance dialogue. Holding Interact skips a skippable cutscene.
@export var dialogue_advance_action: StringName = &"interact"

signal traversal_finished(beat_id: StringName, reached: bool)

var _camera_beats: Array[Beat] = []
var _skipping: bool = false
var _authored_basis: Basis
var _event_beats: Array[Beat] = []
var _clock: float = 0.0
var _event_index: int = 0
var _fixed_dialogue_end: float = -1.0
var _traversal: Beat
var _traversal_remaining: float = 0.0
var _traversal_airborne: bool = false
var _bound_buddy: bool = false
var _initial_shot: Transform3D
var _initial_fov: float = 65.0
var _initial_player_pose: Transform3D
var _initial_actor_poses: Dictionary[StringName, Transform3D] = {}
var _traversal_target: Marker3D
var _entry_velocity: Vector3
var _parent_velocity: Vector3
var _exit_velocity: Vector3
var _return_tween: Tween
var _return_interpolation: Node.PhysicsInterpolationMode
## Gameplay camera tracked during the return blend.
var _return_target: Camera3D


func _ready() -> void:
	super._ready()
	if shot_camera:
		_initial_shot = shot_camera.transform
		_initial_fov = shot_camera.fov
	if player_pose:
		_initial_player_pose = player_pose.transform
	var roles: Dictionary = actor_paths.duplicate()
	roles.merge(actor_motion_paths)
	for role: StringName in roles:
		var target: Node3D = motion_actor(self, role)
		if target:
			_initial_actor_poses[role] = target.transform


func play_for(player: PlayerController) -> bool:
	if _running or (play_once and _played) or not is_instance_valid(player) or not player._network_is_local_authority():
		return false
	var errors: PackedStringArray = validate_sequence(player)
	if not errors.is_empty():
		push_warning("%s: %s" % [name, "; ".join(errors)])
		return false
	_end_camera_return()
	_entry_velocity = player.get_world_movement_velocity()
	_build_timeline()
	if not get_actor(&"buddy"):
		var buddy: Node3D = player._get_valid_buddy_instance() as Node3D
		if buddy:
			register_actor(&"buddy", buddy)
			_bound_buddy = true
	_clock = 0.0
	_event_index = 0
	_fixed_dialogue_end = -1.0
	var scene_gameplay: bool = gameplay_movement
	gameplay_movement = starts_in_gameplay(sequence_data, scene_gameplay)
	var stage_entry: bool = gameplay_movement and stage_player_on_entry
	if stage_entry:
		gameplay_movement = false
	var started: bool = super.play_for(player)
	gameplay_movement = scene_gameplay
	if not started:
		_clear_buddy()
		return false
	if stage_entry:
		set_player_gameplay_movement(true)
	set_process(true)
	_tick(0.0)
	return true


static func starts_in_gameplay(data: SequenceData, scene_default: bool) -> bool:
	if scene_default and data:
		for beat: Beat in ordered_beats(data):
			if beat.is_player_motion():
				return beat.kind == Beat.Kind.TRAVERSAL
	return scene_default


static func movement_errors(data: SequenceData, scene_default: bool) -> PackedStringArray:
	var errors: PackedStringArray = []
	var gameplay: bool = starts_in_gameplay(data, scene_default)
	var end: float = -1.0
	var previous: Beat
	for beat: Beat in ordered_beats(data):
		if beat.is_player_motion():
			if (beat.start < end and not is_equal_approx(beat.start, end)) or (previous and previous.start == beat.start and previous.kind != beat.kind):
				errors.append("Player movement overlaps at '%s'." % beat.id)
			gameplay = beat.kind == Beat.Kind.TRAVERSAL
			end = maxf(end, authored_end(beat))
			previous = beat
		elif beat.kind == Beat.Kind.PLAYER_FACING and not gameplay:
			errors.append("Facing cue '%s' requires gameplay movement. Use pose rotation for cinematic clips." % beat.id)
	return errors


func validate_sequence(player: PlayerController = null) -> PackedStringArray:
	var errors: PackedStringArray = []
	if not sequence_data or sequence_data.format_version != 1 or sequence_data.duration <= 0.0:
		return ["Missing or unsupported cutscene sequence"]
	if not timeline or not player_pose or not shot_camera:
		errors.append("Resource playback requires a timeline, camera and player pose marker")
	var advance_action: StringName = _advance_binding()
	if not advance_action.is_empty() and not InputMap.has_action(advance_action):
		errors.append("Dialogue needs a valid advance action")
	for role: StringName in sequence_data.required_roles:
		var role_available: bool = get_actor(role) != null
		if player and role == &"player":
			role_available = true
		elif player and role == &"buddy":
			role_available = role_available or is_instance_valid(player._get_valid_buddy_instance())
		if not role_available:
			errors.append("Missing actor role '%s'" % role)
	errors.append_array(movement_errors(sequence_data, gameplay_movement))
	errors.append_array(attachment_errors(self, sequence_data))
	var ids: Dictionary[StringName, bool] = {}
	var channel_ends: Dictionary[String, float] = {}
	var event_start: float = -1.0
	var fixed_end: float = -1.0
	if sequence_data.beats.has(null):
		errors.append("Sequence contains an empty beat")
	for beat: Beat in ordered_beats(sequence_data):
		if beat.id.is_empty() or ids.has(beat.id):
			errors.append("Beat IDs must be present and unique")
		ids[beat.id] = true
		if beat.start < 0.0 or beat.duration < 0.0 or beat.start >= sequence_data.duration or (authored_end(beat) > sequence_data.duration and not is_equal_approx(authored_end(beat), sequence_data.duration)):
			errors.append("Beat '%s' falls outside the timeline" % beat.id)
		if beat.kind == Beat.Kind.DIALOGUE or beat.kind == Beat.Kind.TRAVERSAL:
			if beat.start < fixed_end or beat.start == event_start:
				errors.append("Beat '%s' overlaps another dialogue or traversal cue" % beat.id)
			event_start = beat.start
		if beat.kind == Beat.Kind.DIALOGUE:
			if not beat.dialogue or not dialogue_runner:
				errors.append("Beat '%s' needs a dialogue sequence and runner" % beat.id)
			if beat.dialogue_timing == Beat.DialogueTiming.FIXED:
				if beat.duration <= 0.0:
					errors.append("Beat '%s' needs a positive fixed window" % beat.id)
				fixed_end = maxf(fixed_end, beat.start + beat.duration)
		elif beat.kind == Beat.Kind.ACTOR_CUE:
			if beat.actor_role.is_empty() or (beat.actor_cue.is_empty() and beat.actor_role != &"player"):
				errors.append("Beat '%s' needs an actor and animation cue" % beat.id)
		elif beat.kind == Beat.Kind.PLAYER_FACING:
			continue
		elif not has_pose_binding(self, beat):
			errors.append("Beat '%s' has no marker binding for '%s'" % [beat.id, beat.marker])
		elif beat.kind == Beat.Kind.TRAVERSAL:
			if skippable and not gameplay_skip_pose:
				errors.append("Skippable gameplay traversal needs a skip pose")
			if beat.follows_route() and (not gameplay_route or not gameplay_route.curve or gameplay_route.curve.get_baked_length() <= 0.0):
				errors.append("Beat '%s' needs a gameplay route with a nonempty curve" % beat.id)
			fixed_end = maxf(fixed_end, beat.start + beat.traversal_lead_in)
		elif beat.kind == Beat.Kind.ACTOR_MOVE and not motion_actor(self, beat.actor_role):
			errors.append("Beat '%s' needs a bound actor transform" % beat.id)
		else:
			var channel: String = "%d:%s" % [beat.kind, beat.actor_role if beat.kind == Beat.Kind.ACTOR_MOVE else &""]
			var end: float = channel_ends.get(channel, 0.0)
			if beat.start < end and not is_equal_approx(beat.start, end):
				errors.append("Beat '%s' overlaps another beat on the same channel" % beat.id)
			channel_ends[channel] = beat.start + beat.duration
	return errors


static func authored_end(beat: Beat) -> float:
	if beat.kind == Beat.Kind.TRAVERSAL:
		return beat.start + beat.traversal_lead_in
	if beat.kind in [Beat.Kind.ACTOR_CUE, Beat.Kind.PLAYER_FACING] or (beat.kind == Beat.Kind.DIALOGUE and beat.dialogue_timing == Beat.DialogueTiming.HOLD):
		return beat.start
	return beat.start + beat.duration


static func ordered_beats(data: SequenceData) -> Array[Beat]:
	var ordered: Array[Beat] = []
	for beat: Beat in data.beats:
		if beat:
			ordered.append(beat)
	ordered.sort_custom(func(a: Beat, b: Beat) -> bool:
		if a.start != b.start:
			return a.start < b.start
		var a_cut: bool = a.has_pose() and a.duration == 0.0
		var b_cut: bool = b.has_pose() and b.duration == 0.0
		if a_cut != b_cut:
			return a_cut
		var a_cue: bool = a.kind in [Beat.Kind.ACTOR_CUE, Beat.Kind.PLAYER_FACING]
		var b_cue: bool = b.kind in [Beat.Kind.ACTOR_CUE, Beat.Kind.PLAYER_FACING]
		if a_cue != b_cue:
			return a_cue
		return String(a.id) < String(b.id))
	return ordered


static func bound_marker(director: Node, key: StringName) -> Node3D:
	var paths: Dictionary = director.get("marker_paths")
	var path: NodePath = paths.get(key, NodePath())
	return null if path.is_empty() else director.get_node_or_null(path) as Node3D


static func pose_reference(director: Node3D, beat: Beat) -> Transform3D:
	if beat.supports_easing() and beat.space == Beat.Space.WORLD:
		return Transform3D.IDENTITY
	if beat.has_attachment():
		var node: Node3D = Attachment.target(director, beat)
		return node.global_transform if node else director.global_transform
	var marker: Node3D = bound_marker(director, beat.marker)
	return marker.global_transform if marker else director.global_transform


static func has_pose_binding(director: Node, beat: Beat) -> bool:
	if beat.has_attachment():
		return Attachment.problem(director, beat).is_empty()
	if beat.supports_easing() and beat.space == Beat.Space.WORLD:
		return true
	return (beat.use_local_pose and beat.marker.is_empty()) or bound_marker(director, beat.marker) != null


static func motion_actor(director: Node, role: StringName) -> Node3D:
	var paths: Dictionary = director.get("actor_motion_paths")
	var actors: Dictionary = director.get("actor_paths")
	var path: NodePath = paths.get(role, actors.get(role, NodePath()))
	return null if path.is_empty() else director.get_node_or_null(path) as Node3D


func _build_timeline() -> void:
	var paths: Dictionary = {}
	var animation: Animation = build_animation(self, sequence_data, _initial_shot, _initial_player_pose, _initial_actor_poses, _initial_fov, paths)
	_parent_velocity = Vector3.ZERO
	_exit_velocity = Vector3.ZERO
	var track: int = animation.find_track(timeline.get_node(timeline.root_node).get_path_to(player_pose), Animation.TYPE_POSITION_3D)
	if track >= 0:
		var step: float = minf(animation.length, 1.0 / 120.0)
		var end: Vector3 = animation.position_track_interpolate(track, animation.length)
		var before: Vector3 = animation.position_track_interpolate(track, animation.length - step)
		_exit_velocity = player_pose.get_parent_node_3d().global_basis * ((end - before) / step)
	_event_beats.clear()
	_camera_beats.clear()
	for beat: Beat in ordered_beats(sequence_data):
		if beat.kind == Beat.Kind.CAMERA:
			_camera_beats.append(beat)
		if beat.kind == Beat.Kind.PLAYER_MOVE and is_equal_approx(beat.start + beat.duration, animation.length):
			if paths.has(beat):
				_parent_velocity = paths[beat].get("parent_velocity", Vector3.ZERO)
			if not beat.duration:
				_exit_velocity = Vector3.ZERO
		if beat.kind in [Beat.Kind.DIALOGUE, Beat.Kind.TRAVERSAL, Beat.Kind.PLAYER_MOVE, Beat.Kind.ACTOR_CUE, Beat.Kind.PLAYER_FACING]:
			_event_beats.append(beat)
	var library: AnimationLibrary = AnimationLibrary.new()
	library.add_animation(&"sequence", animation)
	if timeline.has_animation_library(GENERATED_LIBRARY):
		timeline.remove_animation_library(GENERATED_LIBRARY)
	timeline.add_animation_library(GENERATED_LIBRARY, library)
	timeline.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	sequence = &"resource_sequence/sequence"


static func _channels(director: Node3D, ordered: Array[Beat], initial_shot: Transform3D, initial_player_pose: Transform3D, actor_poses: Dictionary) -> Array[Dictionary]:
	var camera: Camera3D = director.get("shot_camera") as Camera3D
	var channels: Array[Dictionary] = [
		{"kind": Beat.Kind.CAMERA, "node": camera, "pose": initial_shot, "role": &""},
		{"kind": Beat.Kind.PLAYER_MOVE, "node": director.get("player_pose"), "pose": initial_player_pose, "role": &""},
	]
	var actor_roles: Array[StringName] = []
	for beat: Beat in ordered:
		if beat.kind != Beat.Kind.ACTOR_MOVE or actor_roles.has(beat.actor_role):
			continue
		var actor: Node3D = motion_actor(director, beat.actor_role)
		if actor:
			actor_roles.append(beat.actor_role)
			channels.append({"kind": beat.kind, "node": actor, "pose": actor_poses.get(beat.actor_role, actor.transform), "role": beat.actor_role})
	return channels


static func attachment_errors(director: Node3D, data: SequenceData) -> PackedStringArray:
	var issues: PackedStringArray = []
	var ordered: Array[Beat] = ordered_beats(data)
	var channels: Array[Dictionary] = _channels(director, ordered, Transform3D.IDENTITY, Transform3D.IDENTITY, {})
	Attachment.sort_channels(director, channels, ordered, issues)
	for beat: Beat in ordered:
		if beat.kind != Beat.Kind.CAMERA:
			continue
		if beat.aim == Beat.Aim.MARKER and not bound_marker(director, beat.aim_marker):
			issues.append("%s · Missing camera target marker '%s'." % [beat.id, beat.aim_marker])
		if beat.aim == Beat.Aim.ACTOR and beat.aim_role not in [&"player", &"buddy"] and not motion_actor(director, beat.aim_role) and (Engine.is_editor_hint() or not director.get_actor(beat.aim_role)):
			issues.append("%s · Missing camera target actor '%s'." % [beat.id, beat.aim_role])
	return issues


static func build_animation(director: Node3D, data: SequenceData, initial_shot: Transform3D, initial_player_pose: Transform3D, actor_poses: Dictionary = {}, initial_fov: float = -1.0, motion_paths_cache: Dictionary = {}) -> Animation:
	var timeline_node: AnimationPlayer = director.get("timeline") as AnimationPlayer
	var root: Node = timeline_node.get_node(timeline_node.root_node)
	var animation: Animation = Animation.new()
	animation.length = data.duration
	var ordered: Array[Beat] = ordered_beats(data)
	var motion_track: int = animation.add_track(Animation.TYPE_VALUE)
	animation.track_set_path(motion_track, NodePath("%s:player_motion" % root.get_path_to(director)))
	animation.track_set_interpolation_type(motion_track, Animation.INTERPOLATION_NEAREST)
	animation.track_insert_key(motion_track, 0.0, 0)
	var channels: Array[Dictionary] = _channels(director, ordered, initial_shot, initial_player_pose, actor_poses)
	var camera: Camera3D = director.get("shot_camera") as Camera3D
	var sampler: Attachment = Attachment.new(director, animation, motion_paths_cache)
	var issues: PackedStringArray = []
	channels = Attachment.sort_channels(director, channels, ordered, issues)
	for channel: Dictionary in channels:
		var kind: int = channel.kind
		var node: Node3D = channel.node
		var parent: Node3D = node.get_parent() as Node3D
		var position_track: int = animation.add_track(Animation.TYPE_POSITION_3D)
		var rotation_track: int = animation.add_track(Animation.TYPE_ROTATION_3D)
		sampler.tracks[node] = Vector2i(position_track, rotation_track)
		var carry: Vector3 = Vector3.ZERO
		var release: float = -1.0
		var previous_duration: float = 0.0
		var path: NodePath = root.get_path_to(node)
		animation.track_set_path(position_track, path)
		animation.track_set_path(rotation_track, path)
		var pose: Transform3D = channel.pose
		var lens_track: int = -1
		var lens: float = initial_fov if initial_fov > 0.0 else camera.fov
		animation.position_track_insert_key(position_track, 0.0, pose.origin)
		animation.rotation_track_insert_key(rotation_track, 0.0, pose.basis.get_rotation_quaternion())
		for beat: Beat in ordered:
			if kind == Beat.Kind.PLAYER_MOVE and beat.kind == Beat.Kind.TRAVERSAL and has_pose_binding(director, beat):
				carry = Vector3.ZERO
				previous_duration = 0.0
				# Hold the last cinematic pose until the next authored move starts at the traversal target.
				pose = parent.global_transform.affine_inverse() * pose_reference(director, beat) * beat.pose_offset
				for track: int in [position_track, rotation_track]:
					animation.track_set_key_transition(track, animation.track_get_key_count(track) - 1, 0.0)
				continue
			if beat.kind != kind or (kind == Beat.Kind.ACTOR_MOVE and beat.actor_role != channel.role) or not has_pose_binding(director, beat):
				continue
			var destination: Transform3D = parent.global_transform.affine_inverse() * pose_reference(director, beat) * beat.pose_offset
			var stop: float = beat.start + beat.duration
			var times: Vector2 = beat.easing_times()
			if not is_equal_approx(beat.start, release):
				carry = Vector3.ZERO
			var attached: bool = beat.has_attachment()
			var grounded: bool = beat.uses_ground()
			var momentum: Attachment.Momentum = null
			if beat.momentum_time > 0.0 and beat.duration > 0.0 and previous_duration > 0.0 and absf(beat.start - release) < 0.00001 and (not attached or beat.keep_world_pose):
				momentum = Attachment.Momentum.new(animation, sampler.tracks[node], lens_track, parent.global_transform, beat, previous_duration)
				carry = Vector3.ZERO
			previous_duration = beat.duration
			if attached:
				destination = sampler.bake(beat, node, pose, carry, momentum)
			if grounded:
				destination = _ground_motion(animation, position_track, rotation_track, parent, director, beat, pose, destination, times, motion_paths_cache, carry, momentum)
			if not attached and (not grounded or beat.motion != Beat.Motion.MOVE):
				if momentum:
					_continuous_motion(animation, sampler.tracks[node], parent.global_transform, director.global_basis, beat, pose, destination, motion_paths_cache, momentum)
				elif beat.duration > 0.0 and (carry or beat.is_jump() or beat.motion == Beat.Motion.DROP or beat.path_departure or beat.path_arrival):
					var points: PackedVector3Array = beat.motion_path(parent.global_transform * pose, parent.global_transform * destination.origin, director.global_basis)
					var impulse: Vector3 = carry * beat.duration / 3.0
					points[1] += impulse
					if carry:
						var info: Dictionary = motion_paths_cache.get(beat, {"from": parent.global_transform * pose, "to": parent.global_transform * destination, "missed": false})
						info.impulse = impulse
						motion_paths_cache[beat] = info
					for i: int in points.size():
						points[i] = parent.to_local(points[i])
					animation.position_track_insert_key(position_track, beat.start, pose.origin)
					_insert_curve(animation, position_track, beat, times, points, 0.0, beat.duration, pose.origin, destination.origin, 0)
				else:
					_insert_motion(animation, position_track, beat, times, pose.origin, destination.origin)
				if not momentum:
					_insert_motion(animation, rotation_track, beat, times, pose.basis.get_rotation_quaternion(), destination.basis.orthonormalized().get_rotation_quaternion())
			carry = Vector3.ZERO
			release = stop
			var moving: bool = not pose.origin.is_equal_approx(destination.origin)
			if attached:
				var info: Dictionary = motion_paths_cache[beat]
				moving = info.moving
				if beat.inherit_velocity:
					carry += Vector3(info.parent_velocity)
				if beat.preserve_momentum:
					carry += info.velocity - info.parent_velocity
			if kind == Beat.Kind.PLAYER_MOVE and beat.duration > 0.0 and (beat.motion != Beat.Motion.MOVE or beat.path_departure or beat.path_arrival or moving):
				animation.track_insert_key(motion_track, beat.start, 1 + int(beat.motion))
				animation.track_insert_key(motion_track, stop, 0)
			pose = destination
			if kind == Beat.Kind.CAMERA and beat.override_fov:
				if lens_track < 0:
					lens_track = animation.add_track(Animation.TYPE_VALUE)
					animation.track_set_path(lens_track, NodePath("%s:fov" % path))
					animation.track_insert_key(lens_track, 0.0, lens)
				if momentum:
					var count: int = momentum.sample_count(beat.duration)
					for i: int in range(count + 1):
						var elapsed: float = beat.duration * i / count
						var value: float = lerpf(lens, beat.fov, beat.motion_fraction(elapsed, times))
						if i == 1:
							momentum.zoom = momentum.lens_speed - (value - lens) / elapsed
						animation.track_insert_key(lens_track, beat.start + elapsed, clampf(value + momentum.zoom * momentum.weight(elapsed, beat.duration / count), 1.0, 179.0))
				else:
					_insert_motion(animation, lens_track, beat, times, lens, beat.fov)
				lens = beat.fov
	return animation


static func _continuous_motion(animation: Animation, tracks: Vector2i, parent: Transform3D, frame: Basis, beat: Beat, pose: Transform3D, destination: Transform3D, paths: Dictionary, momentum: Attachment.Momentum) -> void:
	var from: Transform3D = parent * pose
	var to: Transform3D = parent * destination
	var points: PackedVector3Array = beat.motion_path(from, to.origin, frame)
	var times: Vector2 = beat.easing_times()
	var inverse: Transform3D = parent.affine_inverse()
	var count: int = momentum.sample_count(beat.duration)
	var samples: PackedVector3Array = []
	for i: int in range(count + 1):
		var elapsed: float = beat.duration * i / count
		var u: float = beat.motion_fraction(elapsed, times)
		var world: Transform3D = from.interpolate_with(to, u)
		world.origin = points[0].bezier_interpolate(points[1], points[2], points[3], u)
		world = momentum.apply(world, elapsed, i)
		var local: Transform3D = inverse * world
		animation.position_track_insert_key(tracks.x, beat.start + elapsed, local.origin)
		animation.rotation_track_insert_key(tracks.y, beat.start + elapsed, local.basis.get_rotation_quaternion())
		samples.append(world.origin)
	var info: Dictionary = paths.get(beat, {"from": from, "to": to, "missed": false})
	info.samples = samples
	paths[beat] = info


static func _is_ground(hit: Dictionary, up: Vector3) -> bool:
	if not hit or up.dot(hit.normal) < 0.5:
		return false
	var body: Object = hit.collider
	if body is AnimatableBody3D or not (body is StaticBody3D or body is CSGShape3D):
		return false
	return not (int(body.get("collision_layer")) & NO_ALIGNMENT_LAYER)


# Sample static terrain once during timeline construction. Airborne clips only resolve their landing.
static func _ground_motion(animation: Animation, position_track: int, rotation_track: int, parent: Node3D, director: Node3D, beat: Beat, pose: Transform3D, destination: Transform3D, times: Vector2, paths: Dictionary, carry: Vector3, momentum: Attachment.Momentum) -> Transform3D:
	var from: Transform3D = parent.global_transform * pose
	var to: Transform3D = parent.global_transform * destination
	var up: Vector3 = from.basis.y.normalized() if beat.ground_local_up else Vector3.UP
	var points: PackedVector3Array = beat.motion_path(from, to.origin, director.global_basis)
	if beat.motion == Beat.Motion.MOVE:
		points[1] += carry * beat.duration / 3.0
	var length: float = 0.0
	for i: int in 3:
		length += points[i].distance_to(points[i + 1])
	var walk: bool = beat.motion == Beat.Motion.MOVE and beat.duration > 0.0
	var count: int = clampi(ceili(length * 8.0), 8, 512) if walk else 0
	if walk and momentum:
		count = maxi(count, mini(512, momentum.sample_count(beat.duration)))
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.new()
	query.collision_mask = beat.ground_mask
	var space: PhysicsDirectSpaceState3D = director.get_world_3d().direct_space_state
	var inverse: Transform3D = parent.global_transform.affine_inverse()
	var result: Transform3D = pose
	var height: float = up.dot(from.origin)
	var samples: PackedVector3Array = []
	var missed: bool = false
	var normal: Vector3 = up
	for i: int in range(count + 1):
		var elapsed: float = beat.duration * float(i) / count if count else beat.duration
		var weight: float = beat.motion_fraction(elapsed, times) if count else 1.0
		var world: Transform3D = from.interpolate_with(to, weight)
		if walk:
			world.origin = points[0].bezier_interpolate(points[1], points[2], points[3], weight)
			if momentum:
				world = momentum.apply(world, elapsed, i)
			world.origin += up * (height - world.origin.dot(up))
		var foot: Vector3 = world.origin - up * beat.ground_clearance
		query.from = foot + up * beat.ground_reach
		query.to = foot - up * beat.ground_reach
		var hit: Dictionary = space.intersect_ray(query) if space else {}
		if _is_ground(hit, up):
			world.origin = hit.position + up * beat.ground_clearance
			height = world.origin.dot(up)
			normal = hit.normal
		else:
			missed = true
		var forward: Vector3 = (-world.basis.z).slide(normal)
		if not forward.is_zero_approx() and (walk or not missed):
			world.basis = Basis.looking_at(forward.normalized(), normal)
		samples.append(world.origin)
		result = inverse * world
		if walk:
			animation.position_track_insert_key(position_track, beat.start + elapsed, result.origin)
			animation.rotation_track_insert_key(rotation_track, beat.start + elapsed, result.basis.get_rotation_quaternion())
	if not count and beat.motion == Beat.Motion.MOVE:
		_insert_motion(animation, position_track, beat, times, pose.origin, result.origin)
		_insert_motion(animation, rotation_track, beat, times, pose.basis.get_rotation_quaternion(), result.basis.get_rotation_quaternion())
	paths[beat] = {"samples": samples, "missed": missed, "from": from, "to": parent.global_transform * result,
		"impulse": carry * beat.duration / 3.0}
	return result


# Subdivide eased curves at build time. Quarter samples catch inflections with a linear midpoint.
static func _insert_curve(animation: Animation, track: int, beat: Beat, times: Vector2, points: PackedVector3Array, start: float, stop: float, from: Vector3, to: Vector3, depth: int) -> void:
	var middle: float = (start + stop) * 0.5
	var split: Vector3 = points[0].bezier_interpolate(points[1], points[2], points[3], beat.motion_fraction(middle, times))
	if depth < 9 and middle - start > maxf(0.0001, (beat.start + stop) * 0.00002):
		for weight: float in [0.5, 0.25, 0.75]:
			var fraction: float = beat.motion_fraction(lerpf(start, stop, weight), times)
			var sample: Vector3 = points[0].bezier_interpolate(points[1], points[2], points[3], fraction)
			if sample.distance_squared_to(from.lerp(to, weight)) > 0.000004:
				_insert_curve(animation, track, beat, times, points, start, middle, from, split, depth + 1)
				_insert_curve(animation, track, beat, times, points, middle, stop, split, to, depth + 1)
				return
	animation.position_track_insert_key(track, beat.start + stop, to)


# Quadratic ramps join a constant-speed segment. Area under the speed curve determines distance.
static func _insert_motion(animation: Animation, track: int, beat: Beat, times: Vector2, from: Variant, to: Variant) -> void:
	var start: float = beat.start
	var stop: float = start + beat.duration
	if beat.duration <= 0.0:
		var previous: int = animation.track_get_key_count(track) - 1
		if previous >= 0 and start > 0.0:
			# Preserve the incoming endpoint when a cut shares its timestamp.
			if previous > 0 and is_equal_approx(animation.track_get_key_time(track, previous), start):
				var gap: float = start - animation.track_get_key_time(track, previous - 1)
				var lead: float = minf(gap * 0.5, maxf(0.0001, start * 0.00002))
				animation.track_set_key_time(track, previous, start - lead)
			animation.track_set_key_transition(track, previous, 0.0)
		animation.track_insert_key(track, stop, to)
		return
	var cruise: float = maxf(0.0, beat.duration - times.x - times.y)
	var area: float = cruise + (times.x + times.y) * 0.5
	var transition: float = 2.0 if times.x > 0.0 else (1.0 if cruise > 0.000001 else 0.5)
	animation.track_insert_key(track, start, from, transition)
	if times.x > 0.0 and cruise > 0.000001:
		animation.track_insert_key(track, start + times.x, lerp(from, to, times.x * 0.5 / area))
	if times.y > 0.0 and (cruise > 0.000001 or times.x > 0.0):
		animation.track_insert_key(track, stop - times.y, lerp(from, to, 1.0 - times.y * 0.5 / area), 0.5)
	animation.track_insert_key(track, stop, to)


func _process(delta: float) -> void:
	if skippable:
		super._process(delta)
	if _running:
		_tick(delta)


func _tick(delta: float) -> void:
	if not is_instance_valid(_player) or not _player.owns_cutscene_pose(self):
		cancel()
		return
	if _fixed_dialogue_end < 0.0 and is_instance_valid(dialogue_runner) and dialogue_runner.is_playing():
		_refresh_held_target()
		return
	var next_time: float = minf(_clock + delta, timeline.current_animation_length)
	if _traversal:
		var hold_time: float = authored_end(_traversal)
		if _clock >= hold_time:
			_refresh_held_target()
			return
		next_time = minf(next_time, hold_time)
	while _event_index < _event_beats.size() and _event_beats[_event_index].start <= next_time:
		var beat: Beat = _event_beats[_event_index]
		_close_fixed_dialogue(beat.start)
		_event_index += 1
		if beat.kind == Beat.Kind.PLAYER_MOVE and _traversal:
			_event_index -= 1
			_sample(beat.start)
			return
		_sample(beat.start)
		if beat.kind == Beat.Kind.PLAYER_MOVE:
			if _gameplay_active:
				_entry_offset = Vector3.ZERO
				set_player_gameplay_movement(false)
			continue
		if beat.kind == Beat.Kind.ACTOR_CUE:
			if beat.actor_role == &"player" and beat.actor_cue.is_empty():
				fade_player_overlay(0.0, beat.duration)
			else:
				actor_handler.play_animation(beat.actor_role, beat.actor_cue, beat.duration)
			continue
		if beat.kind == Beat.Kind.PLAYER_FACING:
			face_player_actor(beat.actor_role, beat.facing_rate)
			continue
		if beat.kind == Beat.Kind.TRAVERSAL:
			_start_traversal(beat)
			if beat.traversal_lead_in <= 0.0:
				return
			next_time = minf(next_time, authored_end(beat))
			continue
		var fixed: bool = beat.dialogue_timing == Beat.DialogueTiming.FIXED
		if dialogue_runner.play(beat.dialogue, DialogueLine.Context.CUTSCENE, {}, sequence_data.dialogue_flags, _player, actor_handler, null, _advance_binding(), fixed):
			if not fixed:
				return
			_fixed_dialogue_end = beat.start + beat.duration
	_close_fixed_dialogue(next_time)
	_sample(next_time)
	if not _traversal and is_equal_approx(_clock, timeline.current_animation_length):
		_finish(true)


func _close_fixed_dialogue(time: float) -> void:
	if _fixed_dialogue_end >= 0.0 and time >= _fixed_dialogue_end:
		_fixed_dialogue_end = -1.0
		dialogue_runner.cancel()


func _start_traversal(beat: Beat) -> void:
	set_player_gameplay_movement(true)
	_traversal = beat
	_traversal_remaining = beat.traversal_timeout
	_traversal_airborne = false
	if not _traversal_target:
		_traversal_target = Marker3D.new()
		add_child(_traversal_target)
	_traversal_target.global_transform = pose_reference(self, beat) * beat.pose_offset
	if beat.follows_route():
		follow_player_route(beat.traversal_speed, beat.route_lookahead)
	else:
		move_player_to(get_path_to(_traversal_target), beat.traversal_speed)
	if beat.jumps():
		jump_player(beat.jump_hold)


func _physics_process(delta: float) -> void:
	var valid_target: bool = not _traversal or has_pose_binding(self, _traversal)
	if _traversal and valid_target:
		_traversal_target.global_transform = pose_reference(self, _traversal) * _traversal.pose_offset
	super._physics_process(delta)
	if not _running or not _traversal:
		return
	var beat: Beat = _traversal
	var marker: Node3D = _traversal_target
	_traversal_remaining -= delta
	_traversal_airborne = _traversal_airborne or not _player.attached
	var landed: bool = not beat.jumps() or _traversal_airborne
	var near: bool = _player.global_position.distance_to(marker.global_position) <= beat.arrival_radius
	if beat.follows_route() and beat.route_arrival_planar:
		_wait_radius = beat.arrival_radius
		near = _to_marker(marker).length() <= beat.arrival_radius or _passed_route_marker(marker)
	var reached: bool = valid_target and _player.attached and landed and near
	if not reached and valid_target and _traversal_remaining > 0.0:
		return
	_traversal = null
	stop_player_movement()
	if not reached and beat.timeout_policy == Beat.TimeoutPolicy.CANCEL:
		cancel()
	traversal_finished.emit(beat.id, reached)


static func active_shot(shots: Array[Beat], time: float) -> Beat:
	for i: int in range(shots.size() - 1, -1, -1):
		if shots[i].start <= time:
			return shots[i]
	return null


static func aim_camera(camera: Camera3D, beat: Beat, time: float, target: Node3D) -> void:
	if not beat or beat.aim == Beat.Aim.FREE or beat.aim_strength <= 0.0:
		return
	var point: Vector3 = beat.aim_offset
	if beat.aim != Beat.Aim.POINT:
		if not is_instance_valid(target) or not target.is_inside_tree():
			return
		point = target.to_global(point)
	var direction: Vector3 = point - camera.global_position
	if direction.is_zero_approx():
		return
	var weight: float = clampf(beat.aim_strength, 0.0, 1.0)
	if beat.duration > 0.0:
		var elapsed: float = time - beat.start
		if beat.aim_in > 0.0:
			weight *= smoothstep(0.0, minf(beat.duration, beat.aim_in), elapsed)
		if beat.aim_out > 0.0:
			weight *= smoothstep(0.0, minf(beat.duration, beat.aim_out), beat.duration - elapsed)
	var basis: Basis = camera.global_basis.orthonormalized()
	var forward: Vector3 = direction.normalized()
	var up: Vector3 = basis.y
	if absf(up.dot(forward)) > 0.999:
		up = basis.x.cross(forward).normalized()
	camera.global_basis = basis.slerp(Basis.looking_at(forward, up), weight)


func _refresh_held_target() -> void:
	var beat: Beat = active_shot(_camera_beats, _clock)
	if beat and beat.aim != Beat.Aim.FREE:
		shot_camera.basis = _authored_basis
		_aim_shot(_clock)


func _aim_shot(time: float) -> void:
	var beat: Beat = active_shot(_camera_beats, time)
	if not beat or beat.aim == Beat.Aim.FREE:
		return
	var target: Node3D
	if beat.aim == Beat.Aim.MARKER:
		target = bound_marker(self, beat.aim_marker)
	elif beat.aim == Beat.Aim.ACTOR:
		target = _player if beat.aim_role == &"player" else get_actor(beat.aim_role)
		if not target:
			target = motion_actor(self, beat.aim_role)
	aim_camera(shot_camera, beat, time, target)


func _sample(time: float) -> void:
	_clock = time
	timeline.seek(time, true, true)
	_authored_basis = shot_camera.basis
	_apply_pose()
	_aim_shot(time)


func skip() -> void:
	if not _running or not skippable:
		return
	var final_gameplay: bool = _gameplay_active
	for beat: Beat in _event_beats:
		if beat.is_player_motion():
			final_gameplay = beat.kind == Beat.Kind.TRAVERSAL
			if final_gameplay:
				_entry_offset = Vector3.ZERO
	if not final_gameplay:
		_sample(timeline.current_animation_length)
	set_player_gameplay_movement(final_gameplay)
	_skipping = true
	super.skip()
	_skipping = false


func _unhandled_input(event: InputEvent) -> void:
	if _running and skippable and dialogue_runner and event.is_action(SKIP_ACTION) and dialogue_runner.is_advance_hold_release(event, SKIP_HOLD_SECONDS):
		skip()
		get_viewport().set_input_as_handled()
		return
	if _running and dialogue_runner and dialogue_runner.handle_advance_event(event, _player):
		get_viewport().set_input_as_handled()


func _release_player(completed: bool) -> void:
	var transfer: bool = completed and not _gameplay_active and _player.owns_cutscene_pose(self)
	super._release_player(completed)
	if not transfer:
		return
	var velocity: Vector3 = Vector3.ZERO
	match sequence_data.exit_velocity:
		SequenceData.ExitVelocity.CINEMATIC:
			velocity = _exit_velocity
		SequenceData.ExitVelocity.PARENT:
			velocity = _parent_velocity
		SequenceData.ExitVelocity.ENTRY:
			velocity = _entry_velocity
		SequenceData.ExitVelocity.CUSTOM:
			velocity = global_basis.orthonormalized() * sequence_data.launch_velocity
	if sequence_data.exit_contact == SequenceData.ExitContact.GROUNDED:
		var up: Vector3 = player_pose.global_basis.y.normalized()
		_player._apply_grounded_from_downwarp(_player.global_position - up * _player.collision_ground_distance, up)
		velocity = velocity.slide(up)
	elif sequence_data.exit_contact == SequenceData.ExitContact.AIRBORNE:
		_player.attached = false
		_player._prev_attached = false
		_player.remove_coyote_jump_eligibility()
		_player.protect_airborne_launch_from_damping(0.12)
	_player.velocity = _player.world_to_movement_velocity(velocity)


func _end_camera_return() -> void:
	if _return_tween and _return_tween.is_valid():
		_return_tween.kill()
	if _return_tween and is_instance_valid(shot_camera):
		if shot_camera.current:
			if is_instance_valid(_return_target) and _return_target.is_inside_tree():
				_return_target.make_current()
			else:
				shot_camera.clear_current()
		shot_camera.physics_interpolation_mode = _return_interpolation
		shot_camera.reset_physics_interpolation()
	_return_tween = null
	_return_target = null


static func _vertical_span(fov: float, keep: Camera3D.KeepAspect, aspect: float) -> float:
	var span: float = tan(deg_to_rad(fov * 0.5))
	return span / aspect if keep == Camera3D.KEEP_WIDTH else span


func _blend_camera_return(weight: float, start: Transform3D, lens: float) -> void:
	if not shot_camera.current or not is_instance_valid(_return_target) or not _return_target.is_inside_tree():
		return
	shot_camera.global_transform = start.interpolate_with(_return_target.global_transform, weight)
	# Blend equivalent perspective lenses even when the cameras lock different axes.
	var size: Vector2 = get_viewport().get_visible_rect().size
	var aspect: float = size.x / size.y if size.x > 0.0 and size.y > 0.0 else 1.0
	var from: float = _vertical_span(lens, shot_camera.keep_aspect, aspect)
	var to: float = _vertical_span(_return_target.fov, _return_target.keep_aspect, aspect)
	var span: float = exp(lerpf(log(from), log(to), weight))
	if shot_camera.keep_aspect == Camera3D.KEEP_WIDTH:
		span *= aspect
	shot_camera.fov = clampf(rad_to_deg(2.0 * atan(span)), 1.0, 179.0)


func _restore_camera(completed: bool) -> void:
	if not completed or not is_instance_valid(_previous_camera) or not _previous_camera.is_inside_tree() or _previous_camera == shot_camera or not shot_camera.current:
		super._restore_camera(completed)
		return
	var duration: float = sequence_data.camera_return
	var rig: Node = _previous_camera.get_parent()
	while rig and not rig.has_method(&"adopt_cutscene_view"):
		rig = rig.get_parent()
	if rig:
		rig.call(&"adopt_cutscene_view", _previous_camera, -shot_camera.global_basis.z.normalized(), duration)
	if duration <= 0.0:
		super._restore_camera(completed)
		return
	_return_target = _previous_camera
	_return_interpolation = shot_camera.physics_interpolation_mode
	shot_camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_return_tween = create_tween()
	_return_tween.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_return_tween.tween_method(_blend_camera_return.bind(shot_camera.global_transform, shot_camera.fov), 0.0, 1.0, duration)
	_return_tween.tween_callback(_end_camera_return)


func _finish(completed: bool) -> void:
	if completed and _skipping:
		_aim_shot(timeline.current_animation_length)
	_traversal = null
	_fixed_dialogue_end = -1.0
	_clear_buddy()
	super._finish(completed)


func _clear_buddy() -> void:
	if _bound_buddy:
		_actors.erase(&"buddy")
		_bound_buddy = false


func _advance_binding() -> StringName:
	return &"interact" if dialogue_advance_action in [&"ui_accept", &"dialogue_advance"] else dialogue_advance_action
