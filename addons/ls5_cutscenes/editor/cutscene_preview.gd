@tool
extends SubViewportContainer

const Actor = preload("res://addons/ls5_cutscenes/editor/cutscene_preview_actor.gd")
const Resolver = preload("res://LS5Framework/Scripts/World/CutsceneActorHandler.gd")
const ResourceDirector = preload("res://LS5Framework/Objects/Cutscenes/ResourceCutscene.gd")
const SequenceData = preload("res://LS5Framework/Objects/Cutscenes/CutsceneSequence.gd")
const Beat = preload("res://LS5Framework/Objects/Cutscenes/CutsceneBeat.gd")
const DialogueLine = preload("res://LS5Framework/Objects/Dialogue/DialogueLine.gd")
const SAMPLE_LIBRARY: StringName = &"CutscenePreviewSamples"
const DRAFT_LIBRARY: StringName = &"CutsceneDirectorDraft"

var rows: Array[Dictionary] = []
var duration: float = 0.0

var _viewport: SubViewport
var _stage: Node
var _shot: Camera3D
var _marker: Node3D
var _player: Node3D
var _lip_sync: LipSyncDriver
var _master: Dictionary
var _settings: Resolver
var _samples: Dictionary[AnimationPlayer, Dictionary] = {}
var _motions: Dictionary[AnimationPlayer, Array] = {}
var _speech: Dictionary[StringName, Array] = {}
var _voices: Dictionary[StringName, AudioStreamPlayer] = {}
var _voice_keys: Dictionary[StringName, float] = {}
var _volume_db: float = 0.0
var _time: float = 0.0
var _draft_mixer: AnimationPlayer
var _draft_director: Node3D
var _cast_rows: Array[Dictionary] = []
var motion_paths_cache: Dictionary = {}
var traversal_estimates: Dictionary[StringName, float] = {}
var _camera_beats: Array[Beat] = []
## Preview counterparts of actor and marker bindings for each targeted shot.
var _aim_nodes: Dictionary[Beat, Node3D] = {}
var _traversals: Array[Dictionary] = []
var _starts_gameplay: bool = false
var gameplay_active: bool = false
var _buddy: Node3D
var _staging_camera: Camera3D
var _staging: bool = false
var _orbit_target: Vector3
var _orbit_angles: Vector2 = Vector2(0.45, 0.42)
var _orbit_distance: float = 11.0


func setup(level: Node, director: Node, character: Dictionary, draft: SequenceData = null, buddy_character: Dictionary = {}) -> String:
	var timeline: AnimationPlayer = director.get("timeline") as AnimationPlayer
	var camera: Camera3D = director.get("shot_camera") as Camera3D
	var marker: Node3D = director.get("player_pose") as Node3D
	var sequence: StringName = director.get("sequence")
	if not timeline or not camera or (not draft and not timeline.has_animation(sequence)):
		return "Assign a Shot Camera and an animation in the cutscene’s Timeline."
	if draft and (not marker or not timeline.get_node_or_null(timeline.root_node)):
		return "Assign a player pose and a timeline root to preview this resource."
	for target: Node in [timeline, camera]:
		if target != level and not level.is_ancestor_of(target):
			return "Keep the timeline and camera inside the edited scene."

	stretch = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_viewport = SubViewport.new()
	_viewport.own_world_3d = true
	_viewport.gui_disable_input = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	add_child(_viewport)

	_stage = level.duplicate(0)
	_prepare_nodes(_stage)
	_viewport.add_child(_stage)
	if level == director:
		_add_preview_floor()
	if not _stage is Light3D and _stage.find_children("*", "Light3D", true, false).is_empty():
		var light: DirectionalLight3D = DirectionalLight3D.new()
		light.rotation_degrees = Vector3(-45.0, 25.0, 0.0)
		_viewport.add_child(light)
	_shot = _stage.get_node_or_null(level.get_path_to(camera)) as Camera3D
	var mixer: AnimationPlayer = _stage.get_node_or_null(level.get_path_to(timeline)) as AnimationPlayer
	if not _shot or not mixer:
		return "The preview could not resolve the camera or timeline."
	if marker and level.is_ancestor_of(marker):
		_marker = _stage.get_node_or_null(level.get_path_to(marker)) as Node3D
	_shot.make_current()
	_staging_camera = Camera3D.new()
	_staging_camera.fov = 58.0
	_staging_camera.far = _shot.far
	_viewport.add_child(_staging_camera)
	_orbit_target = _marker.global_position if _marker else _shot.global_position - _shot.global_basis.z * 8.0
	_update_staging_camera()
	_hide_other_casts(level)
	_player = _add_preview_actor(character, &"player")
	_buddy = _add_preview_actor(buddy_character, &"buddy")
	_starts_gameplay = bool(director.get("gameplay_movement"))
	_bind_roles(level, director)
	if draft:
		_draft_mixer = mixer
		_draft_director = director as Node3D
		_cast_rows.assign(rows)
		update_draft(draft)
		return ""

	var source: Animation = timeline.get_animation(sequence)
	duration = source.length
	_master = _pose_sample(mixer, sequence)
	var handler: Node = director.get("actor_handler")
	var copied_handler: Node = _stage.get_node_or_null(level.get_path_to(handler)) if handler and level.is_ancestor_of(handler) else null
	_index_timeline(source, mixer, director, _stage.get_node_or_null(level.get_path_to(director)), copied_handler)
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.time < b.time)
	seek(0.0, false)
	return ""


func _add_preview_floor() -> void:
	var floor_mesh: PlaneMesh = PlaneMesh.new()
	floor_mesh.size = Vector2(24.0, 24.0)
	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.albedo_color = Color(0.18, 0.21, 0.25)
	floor_mesh.material = material
	var floor_instance: MeshInstance3D = MeshInstance3D.new()
	floor_instance.mesh = floor_mesh
	_stage.add_child(floor_instance)


func update_draft(draft: SequenceData) -> void:
	if not is_instance_valid(_draft_director) or not is_instance_valid(_draft_mixer):
		return
	silence()
	rows.assign(_cast_rows)
	_motions.clear()
	_speech.clear()
	_traversals.clear()
	_camera_beats.clear()
	_aim_nodes.clear()
	_starts_gameplay = ResourceDirector.starts_in_gameplay(draft, bool(_draft_director.get("gameplay_movement")))
	traversal_estimates.clear()
	var camera: Camera3D = _draft_director.get("shot_camera") as Camera3D
	var pose: Node3D = _draft_director.get("player_pose") as Node3D
	motion_paths_cache.clear()
	var source: Animation = ResourceDirector.build_animation(_draft_director, draft, camera.transform, pose.transform, {}, -1.0, motion_paths_cache)
	for beat: Beat in motion_paths_cache:
		if motion_paths_cache[beat].missed:
			_add_row(beat.start, "%s · Ground contact missing. Check reach or add a Drop." % beat.id)
	var sequence: StringName = &"CutsceneDirectorDraft/sequence"
	if _draft_mixer.has_animation_library(DRAFT_LIBRARY):
		var samples: Dictionary = _samples.get(_draft_mixer, {})
		if not samples.is_empty() and samples.clips.has(sequence):
			samples.mixer.stop(true)
			samples.library.remove_animation(StringName(String(samples.clips[sequence]).get_file()))
			samples.clips.erase(sequence)
		_draft_mixer.remove_animation_library(DRAFT_LIBRARY)
	var library: AnimationLibrary = AnimationLibrary.new()
	library.add_animation(&"sequence", source)
	_draft_mixer.add_animation_library(DRAFT_LIBRARY, library)
	duration = source.length
	_master = _pose_sample(_draft_mixer, sequence)
	var source_root: Node = (_draft_director.get("timeline") as AnimationPlayer).get_node((_draft_director.get("timeline") as AnimationPlayer).root_node)
	var clone_root: Node = _draft_mixer.get_node(_draft_mixer.root_node)
	var clone_director: Node = clone_root.get_node_or_null(source_root.get_path_to(_draft_director))
	_index_timeline(source, _draft_mixer, _draft_director, clone_director, null)
	var player_pose: Vector3 = pose.global_position
	var route: Path3D = _draft_director.get("gameplay_route") as Path3D
	var ordered: Array[Beat] = ResourceDirector.ordered_beats(draft)
	var next_move: Dictionary[Beat, float] = {}
	var boundary: float = draft.duration
	for i: int in range(ordered.size() - 1, -1, -1):
		var move: Beat = ordered[i]
		if move.is_player_motion():
			next_move[move] = boundary
			boundary = move.start
	for beat: Beat in ordered:
		if beat.kind == Beat.Kind.CAMERA:
			_camera_beats.append(beat)
			var binding_node: Node3D
			if beat.aim == Beat.Aim.MARKER:
				binding_node = ResourceDirector.bound_marker(_draft_director, beat.aim_marker)
			elif beat.aim == Beat.Aim.ACTOR:
				if beat.aim_role == &"player":
					_aim_nodes[beat] = _player if _player else _marker
				else:
					var paths: Dictionary = _draft_director.get("actor_paths")
					binding_node = _draft_director.get_node_or_null(paths[beat.aim_role]) as Node3D if paths.has(beat.aim_role) else ResourceDirector.motion_actor(_draft_director, beat.aim_role)
					if not binding_node and beat.aim_role == &"buddy":
						_aim_nodes[beat] = _buddy
			if binding_node and clone_director:
				_aim_nodes[beat] = clone_director.get_node_or_null(_draft_director.get_path_to(binding_node)) as Node3D
			if beat.aim in [Beat.Aim.MARKER, Beat.Aim.ACTOR] and not _aim_nodes.get(beat):
				_add_row(beat.start, "%s · Camera target missing. Using authored rotation." % beat.id)
		if beat.kind == Beat.Kind.ACTOR_CUE:
			var binding: Dictionary = _settings.resolve_animation(beat.actor_role, beat.actor_cue) if not beat.actor_cue.is_empty() else _settings.resolve_animation(&"player", &"idle")
			_add_motion(binding, beat.start)
			_add_row(beat.start, "%s · %s" % [beat.actor_role, beat.actor_cue if not beat.actor_cue.is_empty() else "Fade overlay"])
		if beat.kind == Beat.Kind.PLAYER_MOVE:
			_traversals.append({"time": beat.start, "cinematic": true})
			if ResourceDirector.has_pose_binding(_draft_director, beat):
				player_pose = motion_paths_cache[beat].to.origin if motion_paths_cache.has(beat) else (ResourceDirector.pose_reference(_draft_director, beat) * beat.pose_offset).origin
		if beat.kind == Beat.Kind.TRAVERSAL:
			if ResourceDirector.has_pose_binding(_draft_director, beat):
				var target: Transform3D = ResourceDirector.pose_reference(_draft_director, beat) * beat.pose_offset
				player_pose = _add_traversal_estimate(beat, player_pose, target.origin, route, next_move[beat])
			else:
				_traversals.append({"time": beat.start})
		if beat.kind != Beat.Kind.DIALOGUE or not beat.dialogue:
			continue
		var fixed: bool = beat.dialogue_timing == Beat.DialogueTiming.FIXED
		var cue_time: float = beat.start
		var last_time: float = beat.start + beat.duration
		var first: bool = true
		for line: DialogueLine in beat.dialogue.lines:
			if not line or not line.is_eligible(DialogueLine.Context.CUTSCENE, draft.dialogue_flags, _settings.get_actor):
				continue
			var voice: AudioStream = line.voice if line.voice else _settings.resolve_dialogue(line.speaker_role, line.voice_cue)
			if fixed and cue_time >= last_time:
				break
			var seconds: float = line.timed_seconds(voice)
			var end_trim: float = maxf(voice.get_length() - minf(seconds, last_time - cue_time), 0.0) if fixed and voice else 0.0
			if fixed or first:
				_add_dialogue(line.speaker_role, voice, cue_time, 0.0, end_trim)
			_add_row(cue_time, "%s  ·  %s" % [line.speaker_role, "Fixed dialogue" if fixed else "Dialogue hold"])
			first = false
			if fixed:
				cue_time += seconds
	for cues: Array in _motions.values():
		cues.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.time < b.time)
	seek(_time, false)


func _add_traversal_estimate(beat: Beat, from: Vector3, destination: Vector3, route: Path3D, next_start: float) -> Vector3:
	var uses_route: bool = beat.follows_route() and route and route.curve != null
	var start_offset: float = route.curve.get_closest_offset(route.to_local(from)) if uses_route else 0.0
	var end_offset: float = maxf(start_offset, route.curve.get_closest_offset(route.to_local(destination))) if uses_route else 0.0
	var distance: float = end_offset - start_offset if uses_route else from.distance_to(destination)
	var seconds: float = beat.duration if beat.duration > 0.0 else clampf(distance / maxf(beat.traversal_speed, 0.1), 0.1, beat.traversal_timeout)
	traversal_estimates[beat.id] = seconds
	_traversals.append({"time": beat.start, "length": seconds, "height": beat.jump_height if beat.jumps() else 0.0, "from": from, "destination": destination, "route": route if uses_route else null, "start_offset": start_offset, "end_offset": end_offset})
	var cue: StringName = ResourceDirector.motion_cue(_settings, 2 if beat.jumps() else 1)
	_add_motion(_settings.resolve_animation(&"player", cue), beat.start)
	if beat.start + seconds < next_start:
		_add_motion(_settings.resolve_animation(&"player", &"idle"), beat.start + seconds)
	_add_row(beat.start, "%s  ·  Gameplay · ~%.2f s approximate preview" % [beat.id, seconds])
	return destination


func seek(time: float, audible: bool) -> void:
	_time = clampf(time, 0.0, duration)
	var camera: Camera3D = _staging_camera if _staging else _shot
	if _viewport.get_camera_3d() != camera:
		camera.make_current()
	_sample(_master, _time, false)
	var traversal: Dictionary = _at_time(_traversals, _time)
	gameplay_active = _starts_gameplay if traversal.is_empty() else not traversal.has("cinematic")
	if _player and _marker:
		_player.global_transform = _marker.global_transform
		if traversal.has("length"):
			var weight: float = clampf((_time - float(traversal.time)) / float(traversal.length), 0.0, 1.0)
			var route: Path3D = traversal.route as Path3D
			var from: Vector3 = traversal.from
			var destination: Vector3 = traversal.destination
			_player.global_position = route.to_global(route.curve.sample_baked(lerpf(traversal.start_offset, traversal.end_offset, weight))) if is_instance_valid(route) else from.lerp(destination, weight)
			_player.global_position += Vector3.UP * (4.0 * float(traversal.height) * weight * (1.0 - weight))
	if _buddy and _player:
		_buddy.global_transform = _player.global_transform.translated_local(Vector3(1.2, 0.0, 0.65))
	for mixer: AnimationPlayer in _motions:
		var cue: Dictionary = _at_time(_motions[mixer], _time)
		if cue.is_empty():
			cue = _motions[mixer].front()
		_sample(cue.sample, float(cue.get("hold", maxf(_time - float(cue.time), 0.0))))
	var shot: Beat = ResourceDirector.active_shot(_camera_beats, _time)
	if shot:
		ResourceDirector.aim_camera(_shot, shot, _time, _aim_nodes.get(shot))
	_sample_dialogue(audible)


func set_staging(enabled: bool) -> void:
	_staging = enabled
	var camera: Camera3D = _staging_camera if enabled else _shot
	if camera:
		camera.make_current()


func target_point(beat: Beat) -> Variant:
	if beat.aim == Beat.Aim.POINT:
		return beat.aim_offset
	var node: Node3D = _aim_nodes.get(beat)
	return node.to_global(beat.aim_offset) if is_instance_valid(node) else null


func get_shot_camera() -> Camera3D:
	return _shot


func get_staging_camera() -> Camera3D:
	return _staging_camera


func actor_cue_names(role: StringName) -> PackedStringArray:
	var names: PackedStringArray = []
	var mixer: AnimationPlayer = _settings._animation_player(role)
	if mixer:
		names.append_array(mixer.get_animation_list())
	for profile: Resource in _settings._profiles_for(role):
		for cue: StringName in profile.animation_cues:
			if not names.has(String(cue)):
				names.append(String(cue))
	names.sort()
	return names


func orbit(relative: Vector2) -> void:
	_orbit_angles.x -= relative.x * 0.008
	_orbit_angles.y = clampf(_orbit_angles.y + relative.y * 0.008, -1.45, 1.45)
	_update_staging_camera()


func pan(relative: Vector2) -> void:
	var factor: float = _orbit_distance * 0.002
	_orbit_target += (_staging_camera.global_basis.y * relative.y - _staging_camera.global_basis.x * relative.x) * factor
	_update_staging_camera()


func zoom(direction: float) -> void:
	_orbit_distance = clampf(_orbit_distance * pow(1.14, direction), 0.5, 800.0)
	_update_staging_camera()


func frame_path(points: PackedVector3Array) -> void:
	var bounds: AABB = AABB(points[0], Vector3.ZERO)
	for point: Vector3 in points:
		bounds = bounds.expand(point)
	var aspect: float = float(_viewport.size.x) / maxi(1, _viewport.size.y)
	var half_angle: float = atan(tan(deg_to_rad(_staging_camera.fov * 0.5)) * minf(aspect, 1.0))
	_orbit_distance = maxf(1.0, bounds.size.length() * 0.65 / sin(half_angle))
	frame_point(bounds.get_center())


func frame_point(point: Vector3) -> void:
	_orbit_target = point
	_update_staging_camera()


func _update_staging_camera() -> void:
	var azimuth: float = _orbit_angles.x
	var elevation: float = _orbit_angles.y
	var orbit_vector: Vector3 = Vector3(sin(azimuth) * cos(elevation), sin(elevation), cos(azimuth) * cos(elevation))
	_staging_camera.look_at_from_position(_orbit_target + orbit_vector * _orbit_distance, _orbit_target)


func silence() -> void:
	for player: AudioStreamPlayer in _voices.values():
		player.stop()
	_voice_keys.clear()


func set_preview_volume(percent: float) -> void:
	_volume_db = -80.0 if percent <= 0.0 else linear_to_db(percent / 100.0)
	for player: AudioStreamPlayer in _voices.values():
		player.volume_db = _volume_db


func _prepare_nodes(node: Node) -> void:
	node.process_mode = Node.PROCESS_MODE_DISABLED
	if node is AnimationMixer:
		node.active = false
	if node is AnimationPlayer or node is AudioStreamPlayer or node is AudioStreamPlayer3D or node is AudioStreamPlayer2D:
		if node is AnimationPlayer:
			node.autoplay = ""
		else:
			node.autoplay = false
	if node is CanvasLayer or node is CanvasItem:
		node.hide()
	if node is GPUParticles3D or node is CPUParticles3D:
		node.emitting = false
	for child: Node in node.get_children():
		_prepare_nodes(child)


func _hide_other_casts(level: Node) -> void:
	for director: Node in level.get_tree().get_nodes_in_group(&"cutscene_director"):
		if director != level and not level.is_ancestor_of(director):
			continue
		var paths: Dictionary = director.get("actor_paths")
		for role: StringName in director.get("staged_roles"):
			var source: Node = director.get_node_or_null(paths.get(role, NodePath("")))
			if source and level.is_ancestor_of(source):
				var actor: Node3D = _stage.get_node_or_null(level.get_path_to(source)) as Node3D
				if actor:
					actor.hide()


func _add_preview_actor(character: Dictionary, role: StringName) -> Node3D:
	if not _marker or character.is_empty():
		return null
	var packed: PackedScene = load(character.scene) as PackedScene
	if not packed:
		return null
	var source: Node = packed.instantiate()
	var model: Node3D = source.get("model_root") as Node3D
	if not model:
		source.free()
		return null
	var profile: Resource = source.get("character_settings_profile") as Resource
	var tree: AnimationTree = source.get("anim_tree") as AnimationTree
	var mixer: AnimationPlayer = tree.get_node_or_null(tree.anim_player) as AnimationPlayer if tree else null
	var source_lip: Node = model.find_child("LipSyncDriver", true, false)
	var visual: Node3D = model.duplicate(0) as Node3D
	_prepare_nodes(visual)
	var actor: Actor = Actor.new()
	actor.name = "PreviewPlayer" if role == &"player" else "PreviewBuddy"
	actor.character_id = StringName(character.id)
	if profile:
		actor.cue_profile = profile.get("cutscene_profile")
	actor.add_child(visual)
	if mixer and model.is_ancestor_of(mixer):
		actor.animation_player = visual.get_node_or_null(model.get_path_to(mixer))
	_viewport.add_child(actor)
	actor.global_transform = _marker.global_transform
	_bind_eye_projection(model, visual)
	if role == &"player" and source_lip and source_lip.get_parent() is Skeleton3D:
		var lip_profile: LipSyncProfile = source_lip.get("profile") as LipSyncProfile
		var skeleton: Skeleton3D = visual.get_node_or_null(model.get_path_to(source_lip.get_parent())) as Skeleton3D
		if lip_profile and skeleton:
			_lip_sync = LipSyncDriver.new()
			_lip_sync.profile = lip_profile.duplicate()
			_lip_sync.set_editor_preview_enabled(true)
			skeleton.add_child(_lip_sync)
	source.free()
	return actor


func _bind_eye_projection(model: Node3D, visual: Node3D) -> void:
	var original: CharacterEyeProjection = model.find_child("EyeProjection", true, false) as CharacterEyeProjection
	if not original or not original.eye_mesh or not model.is_ancestor_of(original.eye_mesh):
		return
	var projection: CharacterEyeProjection = CharacterEyeProjection.new()
	projection.eye_mesh = visual.get_node_or_null(model.get_path_to(original.eye_mesh)) as MeshInstance3D
	projection.projection_material = original.projection_material
	projection.surface_index = original.surface_index
	projection.match_physics_interpolation = false
	if original.left_projector and model.is_ancestor_of(original.left_projector):
		projection.left_projector = visual.get_node_or_null(model.get_path_to(original.left_projector)) as Node3D
	if original.right_projector and model.is_ancestor_of(original.right_projector):
		projection.right_projector = visual.get_node_or_null(model.get_path_to(original.right_projector)) as Node3D
	visual.add_child(projection)


func _bind_roles(level: Node, director: Node) -> void:
	var roles: Dictionary[StringName, Node3D] = {}
	var paths: Dictionary = director.get("actor_paths")
	for role: StringName in paths:
		var source: Node = director.get_node_or_null(paths[role])
		if source and (source == level or level.is_ancestor_of(source)):
			var actor: Node3D = _stage.get_node_or_null(level.get_path_to(source)) as Node3D
			if actor:
				roles[role] = actor
				if role in director.get("staged_roles"):
					actor.show()
		rows.append({"time": -1.0, "caption": "%s  ·  %s" % [role, roles[role].name if roles.has(role) else "Missing actor"]})
	if _player:
		roles[&"player"] = _player
	if _buddy:
		if roles.has(&"buddy"):
			_buddy.hide()
		else:
			roles[&"buddy"] = _buddy
			rows.append({"time": -1.0, "caption": "buddy  ·  %s" % _buddy.character_id})
	rows.append({"time": -1.0, "caption": "player  ·  %s" % [String(_player.character_id) if _player else "No preview character"]})
	rows.append({"time": -1.0, "caption": "camera  ·  %s" % _shot.name})
	_settings = Resolver.new()
	add_child(_settings)
	var configured: Node = director.get("actor_handler")
	if configured:
		_settings.role_profiles = configured.get("role_profiles")
		_settings.character_profiles = configured.get("character_profiles")
		_settings.fallback_profile = configured.get("fallback_profile")
	var fallback: Dictionary[StringName, PackedStringArray] = {
		&"idle": PackedStringArray(director.get("idle_clips")),
		&"walk": PackedStringArray(director.get("walk_clips")),
	}
	_settings.begin(roles, fallback)


func _index_timeline(source: Animation, mixer: AnimationPlayer, source_director: Node, director: Node, handler: Node) -> void:
	var root: Node = mixer.get_node_or_null(mixer.root_node)
	_add_motion(_settings.resolve_animation(&"player", &"idle"), 0.0)
	for track: int in source.get_track_count():
		if not source.track_is_enabled(track):
			continue
		var kind: int = source.track_get_type(track)
		var path: NodePath = source.track_get_path(track)
		var target: Node = _track_node(root, path)
		if target and not _viewport.is_ancestor_of(target):
			target = null
		var player_motion: bool = kind == Animation.TYPE_VALUE and target == director and path.get_concatenated_subnames() == "player_motion"
		if not player_motion and kind not in [Animation.TYPE_METHOD, Animation.TYPE_ANIMATION, Animation.TYPE_AUDIO]:
			continue
		for key: int in source.track_get_key_count(track):
			var time: float = source.track_get_key_time(track, key)
			if kind == Animation.TYPE_METHOD:
				var method: StringName = source.method_track_get_name(track, key)
				if target == handler and handler:
					_index_actor_cue(method, source.method_track_get_params(track, key), time)
				elif director and target == director and method == &"play_player_dialogue":
					var required_id: StringName = source_director.get("dialogue_character_id")
					var stream: AudioStream = source_director.get("player_dialogue")
					if _player and stream and (required_id == &"" or required_id == _player.character_id):
						_add_dialogue(&"player", stream, time)
						_add_row(time, "player  ·  Dialogue")
					else:
						_add_row(time, "player  ·  Dialogue unavailable")
				else:
					_add_row(time, "%s  ·  Runtime event" % method)
			elif kind == Animation.TYPE_ANIMATION and target is AnimationPlayer:
				var clip: StringName = source.animation_track_get_key_animation(track, key)
				if clip == &"[stop]":
					var values: Array = _motions.get(target, [])
					if not values.is_empty():
						var prior: Dictionary = values.back()
						values.append({"time": time, "sample": prior.sample, "hold": time - float(prior.time)})
				elif target.has_animation(clip):
					_add_motion({"mixer": target, "clip": clip}, time)
					_add_row(time, "%s  ·  %s" % [target.get_parent().name, clip])
			elif kind == Animation.TYPE_AUDIO and target:
				_add_dialogue(StringName(path), source.audio_track_get_key_stream(track, key), time,
					source.audio_track_get_key_start_offset(track, key), source.audio_track_get_key_end_offset(track, key))
				_add_row(time, "%s  ·  Audio" % target.name)
			elif player_motion:
				var cue: StringName = ResourceDirector.motion_cue(_settings, int(source.track_get_key_value(track, key)))
				var available: bool = _add_motion(_settings.resolve_animation(&"player", cue), time)
				_add_row(time, "player  ·  %s%s" % [cue, "" if available else "  ·  Unavailable for this cast"])
	for cues: Array in _motions.values():
		cues.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.time < b.time)
	for cues: Array in _speech.values():
		cues.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.time < b.time)


func _index_actor_cue(method: StringName, args: Array, time: float) -> void:
	if args.size() < 2 or not (args[0] is StringName or args[0] is String) or not (args[1] is StringName or args[1] is String):
		_add_row(time, "%s  ·  Runtime event" % method)
		return
	var role: StringName = StringName(args[0])
	var cue: StringName = StringName(args[1])
	var available: bool = false
	match method:
		&"play_dialogue":
			var stream: AudioStream = _settings.resolve_dialogue(role, cue)
			if stream:
				_add_dialogue(role, stream, time)
				available = true
		&"play_animation", &"perform_action":
			var binding: Dictionary = _settings.resolve_animation(role, cue) if method == &"play_animation" else _settings.resolve_action_animation(role, cue)
			available = _add_motion(binding, time)
		_:
			_add_row(time, "%s  ·  Runtime event" % method)
			return
	var status: String = "" if available else ("  ·  Runtime action or unavailable" if method == &"perform_action" else "  ·  Unavailable for this cast")
	_add_row(time, "%s  ·  %s%s" % [role, cue, status])


func _add_row(time: float, caption: String) -> void:
	rows.append({"time": time, "caption": "%.2f s   %s" % [time, caption]})


func _add_motion(binding: Dictionary, time: float) -> bool:
	if binding.is_empty():
		return false
	var mixer: AnimationPlayer = binding.mixer
	if not _viewport.is_ancestor_of(mixer):
		return false
	var entries: Array = _motions.get(mixer, [])
	entries.append({"time": time, "sample": _pose_sample(mixer, binding.clip)})
	_motions[mixer] = entries
	return true


func _add_dialogue(role: StringName, stream: AudioStream, time: float, start: float = 0.0, end: float = 0.0) -> void:
	if not stream:
		return
	var entries: Array = _speech.get(role, [])
	var lips: LipSyncClip = null
	if role == &"player" and _lip_sync:
		lips = _find_lip_clip(stream)
	entries.append({"time": time, "stream": stream, "offset": start, "length": maxf(0.0, stream.get_length() - start - end), "lips": lips})
	_speech[role] = entries


func _find_lip_clip(stream: AudioStream) -> LipSyncClip:
	var expected: String = stream.resource_path.get_file().get_basename() + ".lipsync.tres"
	for path: String in _lip_sync.profile.clip_paths:
		if path.get_file() == expected:
			var clip: LipSyncClip = load(path) as LipSyncClip
			if clip and clip.audio == stream:
				return clip
	return _lip_sync.profile.find_clip(stream)


func _sample_dialogue(audible: bool) -> void:
	for role: StringName in _speech:
		var cue: Dictionary = _at_time(_speech[role], _time)
		var elapsed: float = 0.0 if cue.is_empty() else _time - float(cue.time)
		var playing: bool = not cue.is_empty() and elapsed < float(cue.length)
		if role == &"player" and _lip_sync:
			if not cue.is_empty() and cue.lips and elapsed + float(cue.offset) <= cue.lips.get_influence_duration():
				_lip_sync.set_preview(cue.lips, elapsed + float(cue.offset), audible)
			else:
				_lip_sync.clear_preview()
		if not audible or not playing:
			if _voices.has(role):
				_voices[role].stop()
				_voice_keys.erase(role)
			continue
		if not _voices.has(role):
			var voice: AudioStreamPlayer = AudioStreamPlayer.new()
			voice.volume_db = _volume_db
			_viewport.add_child(voice)
			_voices[role] = voice
		if not _voice_keys.has(role) or _voice_keys[role] != cue.time:
			_voices[role].stream = cue.stream
			_voices[role].play(elapsed + float(cue.offset))
			_voice_keys[role] = cue.time


func _at_time(cues: Array, time: float) -> Dictionary:
	for index: int in range(cues.size() - 1, -1, -1):
		if float(cues[index].time) <= time:
			return cues[index]
	return {}


func _pose_sample(mixer: AnimationPlayer, name: StringName) -> Dictionary:
	var state: Dictionary = _samples.get(mixer, {})
	if state.is_empty():
		var sampler: AnimationPlayer = AnimationPlayer.new()
		sampler.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
		mixer.get_parent().add_child(sampler)
		sampler.root_node = sampler.get_path_to(mixer.get_node(mixer.root_node))
		var library: AnimationLibrary = AnimationLibrary.new()
		sampler.add_animation_library(SAMPLE_LIBRARY, library)
		state = {"library": library, "mixer": sampler, "clips": {}}
		_samples[mixer] = state
	if not state.clips.has(name):
		var clip: Animation = mixer.get_animation(name).duplicate()
		var root: Node = mixer.get_node_or_null(mixer.root_node)
		for index: int in range(clip.get_track_count() - 1, -1, -1):
			if not _safe_pose_track(clip, index, root):
				clip.remove_track(index)
		var key: StringName = StringName("Pose%d" % state.clips.size())
		state.library.add_animation(key, clip)
		state.clips[name] = StringName("%s/%s" % [SAMPLE_LIBRARY, key])
	return {"mixer": state.mixer, "clip": state.clips[name]}


func _safe_pose_track(clip: Animation, index: int, root: Node) -> bool:
	var kind: int = clip.track_get_type(index)
	if kind in [Animation.TYPE_AUDIO, Animation.TYPE_METHOD, Animation.TYPE_ANIMATION]:
		return false
	var path: NodePath = clip.track_get_path(index)
	var target: Node = _track_node(root, path)
	if not target or target is AnimationMixer or not _viewport.is_ancestor_of(target):
		return false
	if kind in [Animation.TYPE_VALUE, Animation.TYPE_BEZIER]:
		if path.get_subname_count() == 0:
			return false
		var property: StringName = path.get_subname(0)
		if property in [&"script", &"process_mode", &"autoplay", &"playing", &"emitting"] or not property in target:
			return false
		var prefix: PackedStringArray = []
		for component: int in range(path.get_subname_count() - 1):
			prefix.append(path.get_subname(component))
			if target.get_indexed(NodePath(":".join(prefix))) is Object:
				return false
	return true


func _track_node(root: Node, path: NodePath) -> Node:
	if not root:
		return null
	var names: String = path.get_concatenated_names()
	return root if names.is_empty() else root.get_node_or_null(NodePath(names))


func _sample(binding: Dictionary, time: float, wrap: bool = true) -> void:
	if binding.is_empty():
		return
	var mixer: AnimationPlayer = binding.mixer
	var clip: Animation = mixer.get_animation(binding.clip)
	if mixer.assigned_animation != binding.clip or not mixer.is_playing():
		mixer.play(binding.clip, 0.0)
	var position: float = minf(time, clip.length)
	if wrap and clip.length > 0.0:
		if clip.loop_mode == Animation.LOOP_LINEAR:
			position = fposmod(time, clip.length)
		elif clip.loop_mode == Animation.LOOP_PINGPONG:
			position = pingpong(time, clip.length)
	mixer.seek(position, true, true)
