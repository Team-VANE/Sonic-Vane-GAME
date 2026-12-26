extends "res://LS5Framework/Scripts/World/LevelCutscene.gd"

const SequenceData = preload("res://LS5Framework/Objects/Cutscenes/CutsceneSequence.gd")
const Beat = preload("res://LS5Framework/Objects/Cutscenes/CutsceneBeat.gd")
const DialogueLine = preload("res://LS5Framework/Objects/Dialogue/DialogueLine.gd")
const DialogueRunner = preload("res://LS5Framework/Objects/Dialogue/DialogueRunner.gd")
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
	_build_timeline()
	if not get_actor(&"buddy"):
		var buddy: Node3D = player._get_valid_buddy_instance() as Node3D
		if buddy:
			register_actor(&"buddy", buddy)
			_bound_buddy = true
	_clock = 0.0
	_event_index = 0
	_fixed_dialogue_end = -1.0
	var stage_entry: bool = gameplay_movement and stage_player_on_entry
	if stage_entry:
		gameplay_movement = false
	var started: bool = super.play_for(player)
	if stage_entry:
		gameplay_movement = true
	if not started:
		_clear_buddy()
		return false
	if stage_entry:
		set_player_gameplay_movement(true)
	set_process(true)
	_tick(0.0)
	return true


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
			if not gameplay_movement:
				errors.append("Beat '%s' needs Gameplay Movement" % beat.id)
		elif not has_pose_binding(self, beat):
			errors.append("Beat '%s' has no marker binding for '%s'" % [beat.id, beat.marker])
		elif beat.kind == Beat.Kind.TRAVERSAL:
			if not gameplay_movement or (skippable and not gameplay_skip_pose):
				errors.append("Traversal needs Gameplay Movement and a skip pose when skippable")
			if beat.follows_route() and (not gameplay_route or not gameplay_route.curve or gameplay_route.curve.get_baked_length() <= 0.0):
				errors.append("Beat '%s' needs a gameplay route with a nonempty curve" % beat.id)
			fixed_end = maxf(fixed_end, beat.start + beat.traversal_lead_in)
		elif beat.kind == Beat.Kind.PLAYER_MOVE and gameplay_movement:
			errors.append("Use traversal clips for player motion while Gameplay Movement is enabled")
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
	var marker: Node3D = bound_marker(director, beat.marker)
	return marker.global_transform if marker else director.global_transform


static func has_pose_binding(director: Node, beat: Beat) -> bool:
	return (beat.use_local_pose and beat.marker.is_empty()) or bound_marker(director, beat.marker) != null


static func motion_actor(director: Node, role: StringName) -> Node3D:
	var paths: Dictionary = director.get("actor_motion_paths")
	var actors: Dictionary = director.get("actor_paths")
	var path: NodePath = paths.get(role, actors.get(role, NodePath()))
	return null if path.is_empty() else director.get_node_or_null(path) as Node3D


func _build_timeline() -> void:
	var animation: Animation = build_animation(self, sequence_data, _initial_shot, _initial_player_pose, _initial_actor_poses, _initial_fov)
	_event_beats.clear()
	for beat: Beat in ordered_beats(sequence_data):
		if beat.kind in [Beat.Kind.DIALOGUE, Beat.Kind.TRAVERSAL, Beat.Kind.ACTOR_CUE, Beat.Kind.PLAYER_FACING]:
			_event_beats.append(beat)
	var library: AnimationLibrary = AnimationLibrary.new()
	library.add_animation(&"sequence", animation)
	if timeline.has_animation_library(GENERATED_LIBRARY):
		timeline.remove_animation_library(GENERATED_LIBRARY)
	timeline.add_animation_library(GENERATED_LIBRARY, library)
	timeline.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	sequence = &"resource_sequence/sequence"


static func build_animation(director: Node3D, data: SequenceData, initial_shot: Transform3D, initial_player_pose: Transform3D, actor_poses: Dictionary = {}, initial_fov: float = -1.0) -> Animation:
	var timeline_node: AnimationPlayer = director.get("timeline") as AnimationPlayer
	var root: Node = timeline_node.get_node(timeline_node.root_node)
	var animation: Animation = Animation.new()
	animation.length = data.duration
	var ordered: Array[Beat] = ordered_beats(data)
	var motion_track: int = animation.add_track(Animation.TYPE_VALUE)
	animation.track_set_path(motion_track, NodePath("%s:player_motion" % root.get_path_to(director)))
	animation.value_track_set_update_mode(motion_track, Animation.UPDATE_DISCRETE)
	animation.track_insert_key(motion_track, 0.0, 0)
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
	for channel: Dictionary in channels:
		var kind: int = channel.kind
		var node: Node3D = channel.node
		var parent: Node3D = node.get_parent() as Node3D
		var position_track: int = animation.add_track(Animation.TYPE_POSITION_3D)
		var rotation_track: int = animation.add_track(Animation.TYPE_ROTATION_3D)
		var path: NodePath = root.get_path_to(node)
		animation.track_set_path(position_track, path)
		animation.track_set_path(rotation_track, path)
		var pose: Transform3D = channel.pose
		var lens_track: int = -1
		var lens: float = initial_fov if initial_fov > 0.0 else camera.fov
		animation.position_track_insert_key(position_track, 0.0, pose.origin)
		animation.rotation_track_insert_key(rotation_track, 0.0, pose.basis.get_rotation_quaternion())
		for beat: Beat in ordered:
			if beat.kind != kind or (kind == Beat.Kind.ACTOR_MOVE and beat.actor_role != channel.role) or not has_pose_binding(director, beat):
				continue
			if beat.duration > 0.0:
				animation.position_track_insert_key(position_track, beat.start, pose.origin)
				animation.rotation_track_insert_key(rotation_track, beat.start, pose.basis.get_rotation_quaternion())
			elif beat.start > 0.0:
				animation.position_track_insert_key(position_track, maxf(0.0, beat.start - 0.00001), pose.origin)
				animation.rotation_track_insert_key(rotation_track, maxf(0.0, beat.start - 0.00001), pose.basis.get_rotation_quaternion())
			var destination: Transform3D = parent.global_transform.affine_inverse() * pose_reference(director, beat) * beat.pose_offset
			var stop: float = beat.start + beat.duration
			animation.position_track_insert_key(position_track, stop, destination.origin)
			animation.rotation_track_insert_key(rotation_track, stop, destination.basis.orthonormalized().get_rotation_quaternion())
			if kind == Beat.Kind.PLAYER_MOVE and beat.duration > 0.0 and not pose.origin.is_equal_approx(destination.origin):
				animation.track_insert_key(motion_track, beat.start, 1)
				animation.track_insert_key(motion_track, stop, 0)
			pose = destination
			if kind == Beat.Kind.CAMERA and beat.override_fov:
				if lens_track < 0:
					lens_track = animation.add_track(Animation.TYPE_VALUE)
					animation.track_set_path(lens_track, NodePath("%s:fov" % path))
					animation.track_insert_key(lens_track, 0.0, lens)
				var lens_start: float = beat.start if beat.duration > 0.0 else maxf(0.0, beat.start - 0.00001)
				animation.track_insert_key(lens_track, lens_start, lens)
				animation.track_insert_key(lens_track, stop, beat.fov)
				lens = beat.fov
	return animation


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
		return
	var next_time: float = minf(_clock + delta, timeline.current_animation_length)
	if _traversal:
		var hold_time: float = authored_end(_traversal)
		if _clock >= hold_time:
			return
		next_time = minf(next_time, hold_time)
	while _event_index < _event_beats.size() and _event_beats[_event_index].start <= next_time:
		var beat: Beat = _event_beats[_event_index]
		_close_fixed_dialogue(beat.start)
		_event_index += 1
		_sample(beat.start)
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


func _sample(time: float) -> void:
	_clock = time
	timeline.seek(time, true, true)
	_apply_pose()


func _unhandled_input(event: InputEvent) -> void:
	if _running and skippable and dialogue_runner and event.is_action(SKIP_ACTION) and dialogue_runner.is_advance_hold_release(event, SKIP_HOLD_SECONDS):
		skip()
		get_viewport().set_input_as_handled()
		return
	if _running and dialogue_runner and dialogue_runner.handle_advance_event(event, _player):
		get_viewport().set_input_as_handled()


func _finish(completed: bool) -> void:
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
