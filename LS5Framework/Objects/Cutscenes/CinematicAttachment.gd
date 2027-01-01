@tool
extends RefCounted

const Beat = preload("res://LS5Framework/Objects/Cutscenes/CutsceneBeat.gd")

# Match the incoming tangent and fade the correction to zero with zero end slope.
class Momentum:
	var duration: float
	var start: Transform3D
	var velocity: Vector3
	var spin: Quaternion
	var interval: float
	var lens_speed: float
	var correction: Vector3
	var turn: Quaternion
	var zoom: float
	var step: float

	func _init(source: Animation, pair: Vector2i, lens_track: int, parent: Transform3D, beat: Beat, previous_duration: float) -> void:
		duration = minf(beat.momentum_time, beat.duration)
		interval = minf(0.01, previous_duration * 0.5)
		var before: float = beat.start - interval
		start = parent * Transform3D(Basis(source.rotation_track_interpolate(pair.y, beat.start)), source.position_track_interpolate(pair.x, beat.start))
		var prior: Transform3D = parent * Transform3D(Basis(source.rotation_track_interpolate(pair.y, before)), source.position_track_interpolate(pair.x, before))
		velocity = (start.origin - prior.origin) / interval
		spin = (start.basis.get_rotation_quaternion() * prior.basis.get_rotation_quaternion().inverse()).normalized()
		if lens_track >= 0:
			lens_speed = (float(source.value_track_interpolate(lens_track, beat.start)) - float(source.value_track_interpolate(lens_track, before))) / interval

	# Normalize at the first baked key so the first linear interval retains the incoming speed.
	func weight(t: float, spacing: float) -> float:
		if t >= duration or spacing >= duration:
			return 0.0
		return t * pow((duration - t) / (duration - spacing), 2.0)

	func apply(world: Transform3D, t: float, index: int) -> Transform3D:
		if not index or t >= duration:
			return world
		if index == 1:
			step = t
			correction = velocity - (world.origin - start.origin) / t
			var expected: Quaternion = Quaternion.IDENTITY.slerp(spin, t / interval) * start.basis.get_rotation_quaternion()
			turn = expected * world.basis.get_rotation_quaternion().inverse()
			turn = turn.normalized()
		var amount: float = weight(t, step)
		world.origin += correction * amount
		world.basis = Basis(Quaternion.IDENTITY.slerp(turn, amount / step).normalized()) * world.basis
		return world

	func sample_count(seconds: float) -> int:
		return clampi(ceili(seconds * maxf(60.0, 12.0 / duration)), 24, 3600)


var animation: Animation
var tracks: Dictionary = {}
## Reference root for attachment targets and offsets.
var director: Node3D
var paths: Dictionary


func _init(owner: Node3D, generated: Animation, samples: Dictionary) -> void:
	director = owner
	animation = generated
	paths = samples


static func target(owner: Node3D, beat: Beat) -> Node3D:
	if beat.space == Beat.Space.ACTOR:
		if beat.attachment_role == &"player":
			return owner.get("player_pose") as Node3D
		var actors: Dictionary = owner.get("actor_paths")
		var roots: Dictionary = owner.get("actor_motion_paths")
		var path: NodePath = roots.get(beat.attachment_role, actors.get(beat.attachment_role, NodePath()))
		return owner.get_node_or_null(path) as Node3D if path else null
	return owner.get_node_or_null(beat.attachment_node) as Node3D if beat.attachment_node else null


static func source_player(owner: Node3D, beat: Beat) -> AnimationPlayer:
	return owner.get_node_or_null(beat.attachment_mixer) as AnimationPlayer if beat.attachment_mixer else null


static func problem(owner: Node3D, beat: Beat) -> String:
	var node: Node3D = target(owner, beat)
	if not node:
		return "Select an attachment target."
	if beat.space == Beat.Space.PATH and (not node is Path3D or not node.curve or node.curve.get_baked_length() <= 0.0):
		return "Choose a Path3D with a nonempty curve."
	if beat.space == Beat.Space.BONE and (not node is Skeleton3D or node.find_bone(beat.attachment_bone) < 0):
		return "Choose a skeleton and an existing bone."
	if beat.attachment_mixer or beat.attachment_clip:
		var mixer: AnimationPlayer = source_player(owner, beat)
		if not mixer or not mixer.has_animation(beat.attachment_clip) or not mixer.get_node_or_null(mixer.root_node):
			return "Choose an AnimationPlayer and a valid reference animation."
	return ""


static func sort_channels(owner: Node3D, channels: Array[Dictionary], ordered: Array[Beat], issues: PackedStringArray) -> Array[Dictionary]:
	var pending: Dictionary = {}
	for channel: Dictionary in channels:
		if channel.node:
			pending[channel.node] = channel
	var dependencies: Dictionary = {}
	for subject: Node3D in pending:
		var channel: Dictionary = pending[subject]
		var parents: Array[Node3D] = []
		for beat: Beat in ordered:
			if not beat.has_attachment() or beat.kind != channel.kind or (beat.kind == Beat.Kind.ACTOR_MOVE and beat.actor_role != channel.role):
				continue
			var error: String = problem(owner, beat)
			if error:
				issues.append("%s · %s" % [beat.id, error])
				continue
			var node: Node3D = target(owner, beat)
			while node:
				if pending.has(node) and not parents.has(node):
					parents.append(node)
				node = node.get_parent_node_3d()
		dependencies[subject] = parents
	var result: Array[Dictionary] = []
	while pending:
		var before: int = pending.size()
		for subject: Node3D in pending.keys():
			var ready: bool = true
			for parent: Node3D in dependencies[subject]:
				if pending.has(parent):
					ready = false
					break
			if ready:
				result.append(pending[subject])
				pending.erase(subject)
		if pending.size() == before:
			issues.append("Circular attachment involving %s." % pending.keys()[0].name)
			for channel: Dictionary in pending.values():
				result.append(channel)
			break
	return result


static func _sample(source: Animation, path: NodePath, time: float, fallback: Transform3D) -> Transform3D:
	var p: int = source.find_track(path, Animation.TYPE_POSITION_3D)
	var r: int = source.find_track(path, Animation.TYPE_ROTATION_3D)
	if p >= 0 and source.track_get_key_count(p):
		fallback.origin = source.position_track_interpolate(p, time)
	if r >= 0 and source.track_get_key_count(r):
		fallback.basis = Basis(source.rotation_track_interpolate(r, time)) * Basis.from_scale(fallback.basis.get_scale())
	return fallback


func _reference(beat: Beat, node: Node3D, time: float, progress: float) -> Transform3D:
	var mixer: AnimationPlayer = source_player(director, beat)
	var clip: Animation
	var root: Node
	var local_time: float = time
	if mixer:
		clip = mixer.get_animation(beat.attachment_clip)
		root = mixer.get_node(mixer.root_node)
		local_time = minf(time, clip.length)
		if clip.loop_mode == Animation.LOOP_LINEAR:
			local_time = fposmod(time, clip.length)
		elif clip.loop_mode == Animation.LOOP_PINGPONG:
			local_time = pingpong(time, clip.length)
	var frame: Transform3D = Transform3D.IDENTITY
	if beat.space == Beat.Space.PATH:
		var curve: Curve3D = (node as Path3D).curve
		var distance: float = lerpf(beat.path_start, beat.path_end, progress)
		frame = curve.sample_baked_with_rotation(clampf(distance, 0.0, curve.get_baked_length()), true, true)
	elif beat.space == Beat.Space.BONE:
		var skeleton: Skeleton3D = node as Skeleton3D
		var bone: int = skeleton.find_bone(beat.attachment_bone)
		while bone >= 0:
			var local: Transform3D = skeleton.get_bone_pose(bone)
			if clip:
				var path: NodePath = NodePath("%s:%s" % [root.get_path_to(node), skeleton.get_bone_name(bone)])
				local = _sample(clip, path, local_time, local)
			frame = local * frame
			bone = skeleton.get_bone_parent(bone)
	var cursor: Node3D = node
	while cursor:
		var local: Transform3D = cursor.transform
		if tracks.has(cursor):
			var pair: Vector2i = tracks[cursor]
			local.origin = animation.position_track_interpolate(pair.x, time)
			local.basis = Basis(animation.rotation_track_interpolate(pair.y, time)) * Basis.from_scale(local.basis.get_scale())
		elif clip and (cursor == root or root.is_ancestor_of(cursor)):
			local = _sample(clip, root.get_path_to(cursor), local_time, local)
		frame = local * frame
		if cursor.top_level:
			break
		cursor = cursor.get_parent_node_3d()
	frame.basis = frame.basis.orthonormalized()
	return frame


func bake(beat: Beat, subject: Node3D, start: Transform3D, incoming: Vector3, momentum: Momentum = null) -> Transform3D:
	var node: Node3D = target(director, beat)
	var pair: Vector2i = tracks[subject]
	var parent: Transform3D = subject.get_parent_node_3d().global_transform
	var inverse: Transform3D = parent.affine_inverse()
	var first: Transform3D = _reference(beat, node, beat.start, 0.0)
	var last: Transform3D = _reference(beat, node, beat.start + beat.duration, 1.0)
	if not beat.inherit_position:
		last.origin = first.origin
	if not beat.inherit_rotation:
		last.basis = first.basis
	var from: Transform3D = parent * start
	var local: Transform3D = first.affine_inverse() * from if beat.keep_world_pose else beat.pose_offset
	var to: Transform3D = last * beat.pose_offset
	var times: Vector2 = beat.easing_times()
	var points: PackedVector3Array = beat.motion_path(from, to.origin, director.global_basis)
	var count: int = clampi(ceili(beat.duration * 60.0), 2, 3600) if beat.duration > 0.0 else 0
	if momentum:
		count = momentum.sample_count(beat.duration)
	var previous: Transform3D = first
	var samples: PackedVector3Array = []
	var reference_velocity: Vector3 = Vector3.ZERO
	var result: Transform3D = start
	for i: int in range(count + 1):
		var elapsed: float = beat.duration * float(i) / count if count else 0.0
		var u: float = beat.motion_fraction(elapsed, times) if count else 1.0
		var time: float = beat.start + elapsed
		var frame: Transform3D = _reference(beat, node, time, u)
		if not beat.inherit_position:
			frame.origin = first.origin
		if not beat.inherit_rotation:
			frame.basis = first.basis
		var relative: Transform3D = local.interpolate_with(beat.pose_offset, u)
		var world: Transform3D = frame * relative
		if i == count and count:
			reference_velocity = (world.origin - previous * relative.origin) * count / beat.duration
		previous = frame
		var influence: float = 1.0
		if beat.blend_in > 0.0:
			influence *= smoothstep(0.0, beat.blend_in, elapsed)
		if beat.blend_out > 0.0:
			influence *= smoothstep(0.0, beat.blend_out, beat.duration - elapsed)
		if influence < 1.0:
			var free: Transform3D = from.interpolate_with(to, u)
			world = free.interpolate_with(world, influence)
		# Keep authored arcs and handles in director axes while the reference turns.
		world.origin += points[0].bezier_interpolate(points[1], points[2], points[3], u) - from.origin.lerp(to.origin, u)
		if count:
			world.origin += incoming * elapsed * pow(1.0 - elapsed / beat.duration, 2.0)
		if momentum:
			world = momentum.apply(world, elapsed, i)
		if not i and beat.start > 0.0 and not world.is_equal_approx(from):
			for track: int in [pair.x, pair.y]:
				var key: int = animation.track_get_key_count(track) - 1
				if key > 0 and is_equal_approx(animation.track_get_key_time(track, key), time):
					animation.track_set_key_time(track, key, time - minf((time - animation.track_get_key_time(track, key - 1)) * 0.5, maxf(0.0001, time * 0.00002)))
				animation.track_set_key_transition(track, key, 0.0)
		result = inverse * world
		animation.position_track_insert_key(pair.x, time, result.origin)
		animation.rotation_track_insert_key(pair.y, time, result.basis.get_rotation_quaternion())
		samples.append(world.origin)
	if beat.blend_out > 0.0:
		reference_velocity = Vector3.ZERO
	var velocity: Vector3 = (samples[-1] - samples[-2]) * count / beat.duration if count else Vector3.ZERO
	paths[beat] = {"from": from, "to": to, "reference": last, "entry_offset": first.affine_inverse() * from, "samples": samples, "missed": false,
		"parent_velocity": reference_velocity, "velocity": velocity, "moving": not local.origin.is_equal_approx(beat.pose_offset.origin)}
	return result
