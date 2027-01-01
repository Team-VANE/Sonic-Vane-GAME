@tool
extends RefCounted

const Profile = preload("res://LS5Framework/Objects/Environment/DayNightCycle/SkyboxProfile.gd")
const Layer = Profile.Layer

var bounds: Dictionary = {}
var warnings: PackedStringArray = []
var _order: Array[Layer] = []
var _links: Dictionary = {}
var _visiting: Dictionary = {}
var _player: Node3D
var _retry: float = 0.0
var _source_id: int = -1
var _previous: float = 0.0
var _target: float = 0.0
var _height: float = 0.0
var _last_applied: float = INF
var _clamp_shared: bool = true
var _has_world_plane: bool = false
var _responses: Dictionary = {}
var _uv_weights: Dictionary = {}
var _global_rotation: float = 0.0
var _settling: bool = false
var _camera_id: int = 0
var _rig: Node
var _view_rig: Node
var _revision: int = 0


func configure(profile: Profile) -> void:
	_order.clear()
	_responses.clear()
	_uv_weights.clear()
	_settling = false
	_links.clear()
	bounds.clear()
	warnings.clear()
	_last_applied = INF
	_clamp_shared = true
	_has_world_plane = false
	snap()
	if not profile or not profile.elevation_enabled:
		return
	var names: Dictionary = {}
	_global_rotation = profile.global_rotation
	if profile.height_range.x >= profile.height_range.y:
		warnings.append("Skybox minimum height must be below maximum height.")
	for layer in profile.layers:
		if layer and layer.resource_name:
			var key: StringName = layer.resource_name
			names[key] = null if names.has(key) else layer
	for layer in profile.layers:
		if layer:
			_visit(layer, names)


func _visit(layer: Layer, names: Dictionary) -> void:
	if layer in _order:
		return
	_visiting[layer] = true
	if layer.track_world_height or ((layer.elevation_mode or layer.height_uv_enabled) and (not layer.clamp_height or not layer.inherit_height_range)):
		_clamp_shared = false
	if layer.track_world_height and layer.projection == Layer.ProjectionMode.PLANAR:
		_has_world_plane = true
	if not layer.inherit_height_range and layer.height_range.x >= layer.height_range.y:
		warnings.append("%s has an invalid height range." % layer.resource_name)
	if layer.projection in [Layer.ProjectionMode.PLANAR, Layer.ProjectionMode.DIRECTIONAL]:
		if layer.anchor or layer.follow_layer:
			warnings.append("%s cannot use cap anchors or links." % layer.resource_name)
		if layer.track_world_height and layer.elevation_mode:
			warnings.append("%s uses World Height instead of angular elevation." % layer.resource_name)
		if layer.track_world_height and layer.projection == Layer.ProjectionMode.PLANAR and (layer.pitch or layer.roll):
			warnings.append("%s ignores pitch and roll to keep its world plane horizontal." % layer.resource_name)
	elif layer.anchor:
		if layer.cap_height_limits.x <= 0.0 or layer.cap_height_limits.y < layer.cap_height_limits.x or layer.cap_height_limits.y > 180.0:
			warnings.append("%s has invalid cap height limits." % layer.resource_name)
		if layer.boundary_fade > layer.cap_height_limits.y:
			warnings.append("%s has a fade wider than its maximum cap height." % layer.resource_name)
		if layer.follow_layer:
			var source: Layer = names.get(layer.follow_layer)
			if not source:
				warnings.append("Missing or ambiguous skybox layer: %s." % layer.follow_layer)
			elif _visiting.has(source):
				warnings.append("Circular skybox boundary link at %s. Using its authored edge." % layer.resource_name)
			elif source.projection in [Layer.ProjectionMode.PLANAR, Layer.ProjectionMode.DIRECTIONAL]:
				warnings.append("%s cannot follow a directional image or perspective plane." % layer.resource_name)
			else:
				_visit(source, names)
				_links[layer] = source
				if layer.boundary_overlap < layer.boundary_fade:
					warnings.append("%s has less overlap than boundary fade." % layer.resource_name)
				if layer.pitch != source.pitch or layer.roll != source.roll:
					warnings.append("%s and its linked layer have different horizon tilts." % layer.resource_name)
	elif layer.follow_layer or (layer.elevation_mode and layer.projection == Layer.ProjectionMode.PLANAR_CAP):
		warnings.append("%s needs a zenith or nadir anchor." % layer.resource_name)
	if layer.track_world_height and layer.projection not in [Layer.ProjectionMode.PLANAR, Layer.ProjectionMode.DIRECTIONAL]:
		warnings.append("%s needs Planar or Directional projection for World Height tracking." % layer.resource_name)
	_order.append(layer)
	_visiting.erase(layer)


func _local_player(owner: Node, delta: float) -> Node3D:
	if is_instance_valid(_player) and _player.is_inside_tree() and not _player.is_queued_for_deletion() and _player.get_viewport() == owner.get_viewport():
		return _player
	_retry -= delta
	if _retry > 0.0:
		return null
	var tree: SceneTree = owner.get_tree()
	var session: Node = tree.get_first_node_in_group(&"NetworkSession")
	if session and session.has_method("get_local_player"):
		_player = session.call("get_local_player") as Node3D
		if is_instance_valid(_player) and _player.is_inside_tree() and not _player.is_queued_for_deletion() and _player.get_viewport() == owner.get_viewport():
			return _player
		_player = null
	for candidate in tree.get_nodes_in_group(&"Player"):
		if not candidate is CharacterBody3D or candidate.is_queued_for_deletion() or candidate.get_viewport() != owner.get_viewport():
			continue
		if not candidate.get_meta(&"is_buddy", false) and candidate.is_multiplayer_authority():
			_player = candidate
			return _player
	_retry = 0.25
	return null


func snap() -> void:
	_source_id = -1
	_retry = 0.0
	_player = null


func _camera_cut(camera: Camera3D) -> bool:
	var id: int = camera.get_instance_id() if camera else 0
	if _camera_id != id:
		_camera_id = id
		_view_rig = camera
		while _view_rig and not _view_rig.is_in_group(&"CameraRig"):
			_view_rig = _view_rig.get_parent()
		_rig = camera
		while _rig and not _rig.has_method("get_teleport_revision"):
			_rig = _rig.get_parent()
		_revision = int(_rig.call("get_teleport_revision")) if _rig else 0
		return true
	if is_instance_valid(_rig):
		var revision: int = int(_rig.call("get_teleport_revision"))
		if revision != _revision:
			_revision = revision
			return true
	return false


func boundary_info(layer: Layer) -> Vector4:
	if not bounds.has(layer):
		return Vector4.ZERO
	var edges: Vector2 = bounds[layer]
	var info: Vector4 = Vector4(edges.x, edges.y, 0.0, 0.0)
	if _links.has(layer):
		var other: Vector2 = bounds[_links[layer]]
		var top: bool = layer.anchor == Layer.Anchor.ZENITH
		info.z = other.y if top else other.x
		var overlap: float = other.y - edges.x if top else edges.y - other.x
		info.w = 1.0 if top else -1.0
		if absf(overlap - layer.boundary_overlap) > 0.001:
			info.w *= 2.0
	return info


func current_height() -> float:
	return _height


func _spectator_source(camera: Camera3D, profile: Profile) -> Node3D:
	if not camera or profile.spectator_source == Profile.SpectatorSource.KEEP_PROFILE:
		return null
	var target: Node3D
	if is_instance_valid(_view_rig):
		target = _view_rig.get("target") as Node3D
	if not is_instance_valid(target) or not target.is_inside_tree() or target.is_queued_for_deletion():
		target = null
	if not camera.is_in_group(&"SpectatorCamera"):
		if not target or target == _player or not target.is_in_group(&"Player") or target.get_meta(&"is_buddy", false):
			return null
		if target.is_multiplayer_authority() and not is_instance_valid(_player):
			return null
	return target if target and profile.spectator_source == Profile.SpectatorSource.TRACKED_PLAYER else camera


func advance(owner: Node, profile: Profile, custom: Node3D, delta: float, preview: float = INF) -> bool:
	if is_finite(preview) and preview == _last_applied and preview == _height and _source_id == 0 and not _settling:
		return false
	var camera: Camera3D = owner.get_viewport().get_camera_3d()
	var source: Node3D
	var cut: bool = false
	var blend_camera: bool = false
	if not Engine.is_editor_hint() and not is_finite(preview):
		cut = _camera_cut(camera)
		match profile.height_source:
			Profile.HeightSource.LOCAL_PLAYER, Profile.HeightSource.PLAYER_CAMERA_BLEND:
				source = _local_player(owner, delta)
				if not source:
					source = camera
				blend_camera = profile.height_source == Profile.HeightSource.PLAYER_CAMERA_BLEND
			Profile.HeightSource.ACTIVE_CAMERA:
				source = camera
			Profile.HeightSource.CUSTOM_NODE:
				source = custom if is_instance_valid(custom) and custom.is_inside_tree() else null
		var spectator: Node3D
		if source != camera or blend_camera or profile.spectator_source == Profile.SpectatorSource.TRACKED_PLAYER:
			spectator = _spectator_source(camera, profile)
		if spectator:
			source = spectator
			blend_camera = false
		elif profile.height_source == Profile.HeightSource.FIXED or profile.height_source == Profile.HeightSource.CUSTOM_NODE:
			cut = false
	var value: float = source.global_position.y if source else profile.fixed_height
	if is_finite(preview):
		value = preview
	elif camera and (source == camera or blend_camera):
		var eye_height: float = camera.get_camera_transform().origin.y
		value = lerpf(value, eye_height, profile.camera_weight) if blend_camera and source != camera else eye_height
	var id: int = source.get_instance_id() if source else 0
	var previous_target: float = _target
	var travel: float = absf(value - _previous)
	var jump: bool = profile.teleport_distance > 0.0 and travel > profile.teleport_distance + delta * maxf(300.0, profile.adaptive_speed)
	if profile.snap_speed > 0.0 and delta > 0.0:
		# A physics-driven camera can advance a full tick between shorter render frames.
		var interval: float = maxf(delta, 1.0 / Engine.physics_ticks_per_second)
		jump = jump or travel > maxf(profile.height_dead_zone, profile.snap_speed * interval)
	if id != _source_id or jump or cut or Engine.is_editor_hint() or is_finite(preview):
		_responses.clear()
		_height = value
		_target = value
		_source_id = id
	else:
		if not _settling and _height == _target and (value == _target or absf(value - _target) < profile.height_dead_zone):
			_previous = value
			return false
		if absf(value - _target) >= profile.height_dead_zone:
			_target = value
		var seconds: float = profile.smoothing_seconds
		if profile.height_smoothing == Profile.Smoothing.SPEED_ADAPTIVE:
			var speed: float = travel / maxf(delta, 0.00001)
			seconds = lerpf(seconds, profile.fast_smoothing_seconds, clampf(speed / maxf(profile.adaptive_speed, 0.001), 0.0, 1.0))
		if not profile.height_smoothing or seconds <= 0.0 or absf(_height - _target) < 0.001:
			_height = _target
		else:
			_height = lerpf(_height, _target, 1.0 - exp(-delta / seconds))
	_previous = value
	var limits: Vector2 = profile.height_range
	var applied: float = clampf(_height, limits.x, limits.y) if _clamp_shared and limits.y > limits.x else _height
	var changed: bool = _has_world_plane and (applied != _last_applied or previous_target != _target)
	if not changed and applied == _last_applied and not _settling:
		return false
	_last_applied = applied
	_settling = false
	var shared_t: float = inverse_lerp(limits.x, limits.y, _height) if limits.y > limits.x else 0.0
	for layer in _order:
		var t: float = _fraction(layer, shared_t) if layer.elevation_mode or layer.height_uv_enabled else 0.0
		if layer.height_uv_enabled and _uv_weights.get(layer) != t:
			_uv_weights[layer] = t
			changed = true
		var result: Vector2 = _resolve(layer, t, delta)
		if bounds.get(layer) != result:
			bounds[layer] = result
			changed = true
	return changed


func _fraction(layer: Layer, shared_t: float) -> float:
	var t: float = shared_t
	if not layer.inherit_height_range:
		var limits: Vector2 = layer.height_range
		t = inverse_lerp(limits.x, limits.y, _height) if limits.y > limits.x else 0.0
	if layer.clamp_height:
		t = clampf(t, 0.0, 1.0)
	if t >= 0.0 and t <= 1.0:
		match layer.height_interpolation:
			Layer.Interpolation.SMOOTHSTEP: t = smoothstep(0.0, 1.0, t)
			Layer.Interpolation.EASE_IN: t *= t
			Layer.Interpolation.EASE_OUT: t = t * (2.0 - t)
			Layer.Interpolation.CUSTOM:
				if layer.height_curve:
					t = layer.height_curve.sample(t)
	return t


func _resolve(layer: Layer, t: float, delta: float) -> Vector2:
	var top: bool = layer.anchor == Layer.Anchor.ZENITH
	var span: float = minf(layer.angular_height, 179.0 if layer.projection == Layer.ProjectionMode.CYLINDRICAL else 180.0)
	var centre: float = layer.horizon_cutoff if layer.projection == Layer.ProjectionMode.PLANAR else layer.elevation
	var tracking: bool = layer.track_world_height and layer.projection == Layer.ProjectionMode.DIRECTIONAL
	var edge: float = centre + (-0.5 if top else 0.5) * span
	if layer.projection == Layer.ProjectionMode.PLANAR_CAP:
		edge = layer.horizon_cutoff if top else -layer.horizon_cutoff
	if _links.has(layer):
		var other: Vector2 = bounds[_links[layer]]
		edge = other.y - layer.boundary_overlap if top else other.x + layer.boundary_overlap
	elif layer.elevation_mode or tracking:
		var value: float = lerpf(layer.low_elevation, layer.high_elevation, t)
		if tracking:
			value = rad_to_deg(atan2(layer.world_height - _height, maxf(layer.tracking_distance, 1.0)))
		if layer.layer_smoothing > 0.0 or layer.max_angular_speed > 0.0:
			var prior: float = _responses.get(layer, value)
			var target: float = value
			if layer.layer_smoothing > 0.0:
				value = lerpf(prior, target, 1.0 - exp(-delta / layer.layer_smoothing))
			if layer.max_angular_speed > 0.0:
				value = move_toward(prior, value, delta * layer.max_angular_speed)
			if absf(target - value) < 0.0001:
				value = target
			else:
				_settling = true
			_responses[layer] = value
		var offset: bool = not tracking and layer.elevation_mode == Layer.ElevationMode.OFFSET
		centre = centre + value if offset else value
		edge = edge + value if offset else value
	if layer.projection == Layer.ProjectionMode.DIRECTIONAL or layer.projection == Layer.ProjectionMode.PLANAR:
		return Vector2(centre, centre)
	if not layer.anchor:
		return Vector2(centre - span * 0.5, centre + span * 0.5)
	var maximum: float = clampf(layer.cap_height_limits.y, 0.1, 179.0 if layer.projection == Layer.ProjectionMode.PLANAR_CAP else 180.0)
	span = clampf(90.0 - edge if top else 90.0 + edge, clampf(layer.cap_height_limits.x, 0.1, maximum), maximum)
	return Vector2(90.0 - span, 90.0) if top else Vector2(-90.0, span - 90.0)


func project(layer: Layer, data: PackedVector4Array, base: int) -> void:
	if layer.height_uv_enabled or layer.projection == Layer.ProjectionMode.PLANAR and layer.track_world_height:
		var scale: Vector2 = layer.uv_scale * Vector2(layer.horizontal_repetitions, layer.vertical_repetitions)
		var offset: Vector2 = layer.uv_offset
		if layer.height_uv_enabled:
			var t: float = _uv_weights[layer]
			offset += layer.low_uv_offset.lerp(layer.high_uv_offset, t)
			scale *= maxf(0.001, lerpf(layer.height_uv_scale.x, layer.height_uv_scale.y, t))
		data[base + 3] = Vector4(scale.x, scale.y, offset.x, offset.y)
	if layer.projection == Layer.ProjectionMode.PLANAR:
		if layer.track_world_height or layer.elevation_mode:
			_project_plane(layer, data, base)
		return
	if layer.projection == Layer.ProjectionMode.DIRECTIONAL:
		if layer.track_world_height or layer.elevation_mode:
			_project_directional(layer, data, base)
		return
	if not layer.anchor and not layer.elevation_mode:
		return
	var edges: Vector2 = bounds[layer]
	var top: bool = layer.anchor == Layer.Anchor.ZENITH
	var span: float = edges.y - edges.x
	if layer.projection == Layer.ProjectionMode.PLANAR_CAP and layer.anchor:
		var cutoff: float = 90.0 - span
		data[base + 7] = Vector4(0.0, 1.0 if top else -1.0, sin(deg_to_rad(cutoff)), sin(deg_to_rad(minf(90.0, cutoff + layer.boundary_fade))))
		return
	if layer.projection > Layer.ProjectionMode.EQUIRECTANGULAR:
		return
	var axis: Vector4 = data[base + 1]
	axis.w = deg_to_rad((edges.x + edges.y) * 0.5)
	data[base + 1] = axis
	if not layer.anchor:
		return
	# Pole-anchored bands use linear latitude to avoid cylinder singularities.
	axis = data[base + 2]
	axis.w = deg_to_rad(span)
	data[base + 2] = axis
	var fade: float = minf(layer.boundary_fade / span, 1.0)
	var sampling: Vector4 = data[base + 4]
	sampling.z = 0.0 if top else fade
	sampling.w = fade if top else 0.0
	if layer.vertical_wrap == Layer.Wrap.SINGLE:
		sampling.y = Layer.Wrap.CLAMP
	data[base + 4] = sampling
	if layer.preserve_texture_scale:
		var uv: Vector4 = data[base + 3]
		var original: float = uv.y if layer.height_uv_enabled else layer.uv_scale.y * layer.vertical_repetitions
		uv.y = original * span / maxf(layer.angular_height, 0.1)
		uv.w = (uv.w if layer.height_uv_enabled else layer.uv_offset.y) + (uv.y - original) * (0.5 if top else -0.5)
		data[base + 3] = uv


func _project_directional(layer: Layer, data: PackedVector4Array, base: int) -> void:
	var angle: float = deg_to_rad(clampf(bounds[layer].x, -90.0, 90.0))
	var axes: Basis = Basis.from_euler(Vector3(deg_to_rad(layer.pitch), deg_to_rad(_global_rotation + layer.yaw), deg_to_rad(layer.roll)))
	axes *= Basis(Vector3.RIGHT, angle)
	var scale: float = maxf(0.0001, cos(angle)) if layer.track_world_height and layer.scale_with_distance else 1.0
	var width: float = 2.0 * tan(deg_to_rad(clampf(layer.angular_width, 0.1, 179.0)) * 0.5) * scale
	var height: float = 2.0 * tan(deg_to_rad(clampf(layer.angular_height, 0.1, 179.0)) * 0.5) * scale
	data[base] = Vector4(axes.x.x, axes.x.y, axes.x.z, layer.placement)
	data[base + 1] = Vector4(axes.y.x, axes.y.y, axes.y.z, angle)
	data[base + 2] = Vector4(axes.z.x, axes.z.y, axes.z.z, height)
	data[base + 7] = Vector4(width, layer.side_fade, 0.0, 0.0)


func _project_plane(layer: Layer, data: PackedVector4Array, base: int) -> void:
	var side: float = 1.0 if layer.above_horizon else -1.0
	var cutoff: float = bounds[layer].x
	if layer.track_world_height:
		var separation: float = layer.world_height - _height
		var distance: float = absf(separation)
		var fade: float = maxf(0.1, layer.crossing_fade)
		var visibility: float = 1.0
		match layer.plane_crossing:
			Layer.PlaneCrossing.FADE_OUT:
				visibility = smoothstep(0.0, fade, separation * side)
			Layer.PlaneCrossing.KEEP_SIDE:
				distance = maxf(fade, separation * side)
			Layer.PlaneCrossing.SWITCH_SIDE, Layer.PlaneCrossing.HANDOFF:
				side = 1.0 if separation > 0.0 else -1.0
				var gap: float = layer.handoff_distance if layer.plane_crossing == Layer.PlaneCrossing.HANDOFF else 0.0
				# Hide the virtual sea as soon as the source enters the physical cloud bank.
				var clearance: float = minf(distance, (layer.world_height - _target) * side) if gap > 0.0 else distance
				visibility = smoothstep(gap, gap + fade, clearance)
		var tint: Vector4 = data[base + 5]
		tint.w = layer.opacity * visibility
		data[base + 5] = tint
		# Plane projection uses half the ray slope per UV unit.
		var uv: Vector4 = data[base + 3]
		var copies: float = 2.0 * maxf(distance, 0.1) / maxf(1.0, layer.plane_tile_size)
		data[base + 3] = Vector4(uv.x * copies, uv.y * copies, uv.z, uv.w)
		cutoff = layer.horizon_cutoff
		if layer.plane_radius > 0.0:
			cutoff = maxf(cutoff, rad_to_deg(atan2(distance, layer.plane_radius)))
	cutoff = clampf(cutoff, 1.0, 89.99)
	data[base + 7] = Vector4(0.0, side, sin(deg_to_rad(cutoff)), sin(deg_to_rad(minf(90.0, cutoff + layer.horizon_fade))))
