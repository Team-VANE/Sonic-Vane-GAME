extends Node3D
class_name PrecipitationController

signal cover_exposure_changed(exposure: float)
signal cover_edge_distance_changed(distance: float)
const COVER_PROBE_MOVEMENT: float = 0.75
const COVER_FADE_DISTANCE: float = 6.0
const CLOSED_EDGE: float = 10000.0
const STATIONARY_COVER_INTERVAL: float = 1.25
const COVER_EDGE_PROBE_MOVEMENT: float = 2.0
const STATIONARY_COVER_EDGE_INTERVAL: float = 3.0
const RAIN_SHELTER_GROUP: StringName = &"rain_shelter_volume"
@export_group("Camera Tracking")
## Camera followed by the local rain volume. Leave empty to use the viewport's active Camera3D.
@export_node_path("Camera3D") var camera_path: NodePath

@export_group("Cover Occlusion")
## Uses overhead and wind-aligned physics probes to measure camera exposure.
@export var cover_detection_enabled: bool = true
## Multiplies distant rain by camera exposure as well as suppressing it in deep shelter.
@export var cover_suppresses_visual_emission: bool = false
## Reduces nearby rain when the camera moves under cover.
@export var cover_suppresses_near_emission: bool = true
## Maximum vertical reach of the roof probe, independent of the particle spawn height.
@export_range(1.0, 500.0, 1.0, "or_greater", "suffix:m") var roof_probe_height: float = 200.0
## Physics layers treated as rain-blocking cover.
@export_flags_3d_physics var cover_collision_mask: int = 1 | (1 << 29)
## Physics layers used by deep-shelter volumes.
@export_flags_3d_physics var shelter_collision_mask: int = 1 << 30
## Distance to open sky beyond which all precipitation layers are culled.
@export_range(1.0, 200.0, 1.0, "or_greater", "suffix:m") var deep_shelter_distance: float = 60.0
## Fraction of the deep shelter distance at which an opening restores precipitation.
@export_range(0.1, 1.0, 0.05) var shelter_exit_ratio: float = 0.75
## Time ahead of camera travel checked for open sky. Zero disables prediction.
@export_range(0.0, 1.0, 0.05, "suffix:s") var shelter_lookahead: float = 0.3
## Allows Area3D nodes on the cover mask to block exposure probes.
@export var cover_collide_with_areas: bool = false
## Seconds between exposure samples during normal camera movement.
@export_range(0.02, 1.0, 0.01) var cover_check_interval_seconds: float = 0.3
## Odd number of probes per axis. Five creates a 5 by 5 grid.
@export_range(1, 5, 2) var cover_grid_size: int = 3
## Horizontal radius sampled around the camera for partial-cover detection.
@export_range(0.0, 30.0, 0.25) var cover_probe_radius: float = 4.0
## Additional far-rain radius and viewing distance used at complete shelter so rain beyond distant cover remains visible.
@export_range(0.0, 200.0, 0.5) var sheltered_far_range_extension: float = 90.0
## Height above the camera used as the lower endpoint of cover rays.
@export_range(0.0, 10.0, 0.1) var cover_probe_height: float = 1.0
## Extra wind-aligned ray length beyond the rain emission plane.
@export_range(0.0, 30.0, 0.5) var cover_ray_margin: float = 4.0
## Exposure values at or below this threshold report complete shelter.
@export_range(0.0, 0.9, 0.01) var full_cover_exposure_threshold: float = 0.12
## Speed at which measured exposure falls when moving beneath cover.
@export_range(0.1, 30.0, 0.1) var cover_fade_out_speed: float = 10.0
## Speed at which measured exposure rises after leaving cover.
@export_range(0.1, 30.0, 0.1) var cover_fade_in_speed: float = 3.5

@export_group("Particle Collision")
## Visual layers captured by the camera-following rain collision heightfield.
@export_flags_3d_render var collision_visual_mask: int = 1048575
## Enables geometry collision for detailed rain close to the camera.
@export var near_collision_enabled: bool = true
## Enables geometry collision for distant rain.
@export var far_collision_enabled: bool = true
## World-space size of the camera-following particle collision heightfield.
@export var collision_heightfield_size: Vector3 = Vector3(110.0, 70.0, 110.0)
## Heightfield resolution. Higher values preserve smaller roof and terrain details at greater cost.
@export_enum("256:0", "512:1", "1024:2", "2048:3") var collision_heightfield_resolution: int = 1
## Rebuilds particle collision every frame for moving level meshes. Leave disabled for static geometry.
@export var collision_update_always: bool = false
## Camera travel required before the heightfield recenters and rebuilds for static geometry.
@export_range(0.5, 30.0, 0.5) var collision_recenter_distance: float = 6.0
@export_group("Cover Audio")
## Attenuates weather audio according to distance from visible openings.
@export var cover_edge_audio_enabled: bool = true
## Maximum number of edge-search rays cast each physics tick.
@export_range(1, 32, 1) var cover_edge_rays_per_tick: int = 8
## Maximum horizontal distance searched for an open-sky cover edge.
@export_range(4.0, 200.0, 0.5) var cover_edge_probe_max_distance: float = 60.0
## Initial open-sky probe distance. Subsequent probes double the distance.
@export_range(1.0, 20.0, 0.5) var cover_edge_probe_spacing: float = 5.0
## Number of horizontal directions checked for walls and open sky.
@export_range(4, 16, 1) var cover_edge_probe_directions: int = 8
## Speed at which the measured cover-edge distance changes in world units per second.
@export_range(1.0, 100.0, 0.5) var cover_edge_distance_smoothing_speed: float = 30.0
## Distance beneath cover that reaches the fully sheltered filter settings.
@export_range(1.0, 100.0, 0.5) var audio_full_filter_distance: float = 60.0
## Camera-following heightfield that hides drops when they contact level geometry.
@export_node_path("GPUParticlesCollisionHeightField3D") var collision_heightfield_path: NodePath = NodePath("RainCollisionHeightfield")
const WATER_SURFACE_LAYER: int = 32
const WATER_LIMIT: int = 4
var _submerged: bool = false
var _water_count: int = 0
var _water_rows := PackedVector4Array()
var _water_types := Vector4.ZERO
var _water_distances := PackedFloat32Array()

var _camera: Camera3D
var _collision_heightfield: GPUParticlesCollisionHeightField3D
var _rain_direction: Vector3 = Vector3.DOWN
var _spawn_height: float = 30.0
var _snap_cover: bool = false
var _cover_frame_origin: Vector3 = Vector3.ZERO
var _cover_elapsed: float = 0.0
var _cover_camera_id: int = 0
var _cover_sample_origin: Vector3 = Vector3.ZERO
var _cover_sample_ray: Vector3 = Vector3.ZERO
var _cover_edge_elapsed: float = 0.0
var _cover_edge_sample_origin: Vector3 = Vector3.ZERO
var _cover_edge_sample_ray: Vector3 = Vector3.ZERO
var _cover_edge_sample_valid: bool = false
var _edge_search_active: bool = false
var _edge_search_max_distance: float = 0.0
var _edge_search_spacing: float = 0.0
var _edge_search_directions: int = 0
var _initial_scan: bool = false
var _first_sector: int = 0
var _edge_wall: float = -1.0
var _edge_scan := PackedFloat32Array()
var _edges := PackedFloat32Array()
var _roof_overhead: bool = false
var _opening_ratio: float = 0.0
var _edge_search_direction: int = 0
var _edge_search_refinement: int = 0
var _edge_search_open: float = 0.0
var _edge_search_blocked: float = 0.0
var _cover_edge_distance_measured: float = 0.0
var _cover_edge_measured_origin: Vector3 = Vector3.ZERO
var _cover_grid_cursor: int = 0
var _cover_high_roof: bool = false
var _cover_in_volume: bool = false
var _deep_confirmed: bool = false
var _deep_shelter_fade: float = 0.0
var _deep_shelter_drain_time: float = 0.0
var _cover_target: float = 1.0
var _cover_exposure: float = 1.0
var _cover_edge_distance_target: float = 0.0
var _cover_edge_distance: float = 0.0
var _cover_query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.new()
var _shelter_query: PhysicsPointQueryParameters3D = PhysicsPointQueryParameters3D.new()
var _collision_anchor_initialized: bool = false
var _applied_far_cover_extension: float = -1.0
var _global_weather_occlusion_enabled: bool = true


func _advance_cover(delta: float, precipitating: bool, drained: bool) -> void:
	_update_deep_shelter(delta)
	_update_collision_visibility(precipitating and (not drained or _deep_shelter_fade < 1.0))
	if precipitating and _collision_heightfield and _collision_heightfield.visible:
		_update_collision_anchor()
	var cover_speed: float = cover_fade_in_speed if _cover_target > _cover_exposure else cover_fade_out_speed
	var previous_exposure: float = _cover_exposure
	var step: float = 1.0 if _snap_cover else cover_speed * delta
	if precipitating and is_instance_valid(_camera):
		# Bound the fade distance when crossing shelter at speed.
		step = maxf(step, _camera.global_position.distance_to(_cover_frame_origin) / COVER_FADE_DISTANCE)
		_cover_frame_origin = _camera.global_position
	_cover_exposure = move_toward(_cover_exposure, _cover_target, step)
	if not is_equal_approx(previous_exposure, _cover_exposure):
		cover_exposure_changed.emit(_cover_exposure)
	var previous_edge_distance: float = _cover_edge_distance
	_cover_edge_distance = move_toward(
		_cover_edge_distance,
		_cover_edge_distance_target,
		cover_edge_probe_max_distance if _snap_cover else cover_edge_distance_smoothing_speed * delta
	)
	_snap_cover = false
	if not is_equal_approx(previous_edge_distance, _cover_edge_distance):
		cover_edge_distance_changed.emit(_cover_edge_distance)

func _probe_cover(delta: float, active: bool, direction: Vector3) -> void:
	if not _global_weather_occlusion_enabled or not cover_detection_enabled or not active or not is_instance_valid(_camera):
		_cover_camera_id = 0
		_cover_in_volume = false
		_cover_high_roof = false
		_roof_overhead = false
		_cover_target = 1.0
		_reset_cover_edge()
		return
	_cover_elapsed += delta
	_cover_edge_elapsed += delta
	var world: World3D = get_world_3d()
	if not world:
		return
	var space: PhysicsDirectSpaceState3D = world.direct_space_state
	if _is_in_shelter_volume(space, _camera.global_position):
		if not _cover_in_volume:
			_reset_cover_edge()
		_roof_overhead = false
		_cover_in_volume = true
		_cover_target = 0.0
		_cover_edge_distance_target = audio_full_filter_distance
		return
	if _cover_in_volume:
		_cover_camera_id = 0
		_cover_in_volume = false
		_cover_high_roof = false
		_reset_cover_edge()
	var camera_id: int = _camera.get_instance_id()
	var camera_changed: bool = camera_id != _cover_camera_id
	var origin: Vector3 = _camera.global_position + Vector3.UP * cover_probe_height
	var fast_sample_distance: float = maxf(cover_probe_radius, 2.0)
	var fast_sample: bool = origin.distance_squared_to(_cover_sample_origin) >= fast_sample_distance * fast_sample_distance
	if not camera_changed and not fast_sample and _cover_elapsed < cover_check_interval_seconds:
		_advance_cover_edge_search(space)
		return
	var vertical_distance: float = maxf(_spawn_height - cover_probe_height, 1.0)
	var ray_length: float = vertical_distance / maxf(-direction.y, 0.05) + cover_ray_margin
	var ray: Vector3 = -direction * ray_length
	if not camera_changed and _cover_elapsed < STATIONARY_COVER_INTERVAL:
		var movement_squared: float = COVER_PROBE_MOVEMENT * COVER_PROBE_MOVEMENT
		var camera_still: bool = origin.distance_squared_to(_cover_sample_origin) < movement_squared
		var rain_still: bool = ray.distance_squared_to(_cover_sample_ray) < movement_squared
		if camera_still and rain_still:
			_advance_cover_edge_search(space)
			return
	var motion: Vector3 = origin - _cover_sample_origin
	_cover_camera_id = camera_id
	if camera_changed or motion.length_squared() > 900.0:
		_reset_cover_edge()
		_snap_cover = true
		_deep_shelter_fade = 0.0
		_deep_shelter_drain_time = 0.0
	_cover_sample_origin = origin
	_cover_sample_ray = ray
	var velocity: Vector3 = motion / maxf(_cover_elapsed, 0.001)
	_cover_elapsed = 0.0
	_update_cover_target(space, origin, ray, velocity)
	_advance_cover_edge_search(space)


func _is_in_shelter_volume(space: PhysicsDirectSpaceState3D, position: Vector3) -> bool:
	if not shelter_collision_mask or not get_tree().has_group(RAIN_SHELTER_GROUP):
		return false
	_shelter_query.position = position
	_shelter_query.collision_mask = shelter_collision_mask
	return not space.intersect_point(_shelter_query, 1).is_empty()


func _update_deep_shelter(delta: float) -> void:
	var shelter_enabled: bool = _global_weather_occlusion_enabled and cover_detection_enabled
	var deep: bool = shelter_enabled and (_cover_in_volume or _deep_confirmed)
	var target: float = 1.0 if deep else 0.0
	var speed: float = cover_fade_out_speed if deep else cover_fade_in_speed
	_deep_shelter_fade = move_toward(_deep_shelter_fade, target, speed * delta) if shelter_enabled else 0.0
	_deep_shelter_drain_time = _deep_shelter_drain_time + delta if deep and _deep_shelter_fade >= 1.0 else 0.0


func _update_camera() -> void:
	if not camera_path.is_empty():
		if not is_instance_valid(_camera):
			_camera = get_node_or_null(camera_path) as Camera3D
		return
	_camera = get_viewport().get_camera_3d()


func _update_collision_visibility(precipitating: bool) -> void:
	if not _collision_heightfield:
		return
	var collision_active: bool = precipitating and _global_weather_occlusion_enabled and (near_collision_enabled or far_collision_enabled)
	if _collision_heightfield.visible != collision_active:
		_collision_heightfield.visible = collision_active
		_collision_anchor_initialized = false
		if collision_active:
			_applied_far_cover_extension = -1.0


func _update_collision_anchor() -> void:
	if not _global_weather_occlusion_enabled or not _camera or not _collision_heightfield:
		return
	var camera_position: Vector3 = _camera.global_position
	var travel_distance: float = _collision_heightfield.global_position.distance_to(camera_position)
	if collision_update_always or not _collision_anchor_initialized or travel_distance >= collision_recenter_distance:
		_collision_heightfield.global_transform = Transform3D(Basis.IDENTITY, camera_position)
		_collision_anchor_initialized = true


func _approaching_exit(space: PhysicsDirectSpaceState3D, origin: Vector3, velocity: Vector3, sky: Vector3) -> bool:
	if shelter_lookahead <= 0.0 or velocity.length_squared() < 1.0:
		return false
	var reach: float = minf(deep_shelter_distance * shelter_exit_ratio, maxf(cover_probe_radius * 2.0, velocity.length() * shelter_lookahead))
	var ahead: Vector3 = velocity.normalized() * reach
	return not _is_cover_probe_blocked(space, origin + ahead, sky) and not _is_cover_probe_blocked(space, origin, ahead)


func _update_cover_target(space: PhysicsDirectSpaceState3D, origin: Vector3, ray: Vector3, velocity: Vector3) -> void:
	_cover_query.collision_mask = cover_collision_mask | WATER_SURFACE_LAYER if CameraWaterState.shapes else cover_collision_mask
	_cover_query.collide_with_areas = cover_collide_with_areas
	var roof_ray: Vector3 = Vector3.UP * roof_probe_height
	var roof_origin: Vector3 = origin - Vector3.UP * cover_probe_height
	var roof: Dictionary = _cast_cover_ray(space, roof_origin, roof_ray)
	var has_roof: bool = not roof.is_empty()
	var high_roof: bool = false
	if has_roof:
		var roof_point: Vector3 = roof["position"]
		high_roof = roof_point.y > _camera.global_position.y + _spawn_height
	if has_roof != _roof_overhead:
		_roof_overhead = has_roof
		_reset_cover_edge()
	_cover_high_roof = high_roof
	if _deep_confirmed:
		_cover_target = 0.0
		var approaching: bool = _approaching_exit(space, roof_origin, velocity, roof_ray)
		if approaching:
			_reset_cover_edge()
		_update_cover_edge_target(roof_origin, roof_ray)
		if approaching:
			_first_sector = roundi(atan2(velocity.z, velocity.x) * float(_edge_search_directions) / TAU)
		return
	var wind_blocked: bool = _is_cover_probe_blocked(space, origin, ray)
	var inside_sampled_cover: bool = high_roof and _remaining_cover_distance(roof_origin) >= deep_shelter_distance
	if (has_roof and wind_blocked) or inside_sampled_cover:
		_cover_target = 0.0
	else:
		_cover_target = _sample_cover_grid(space, origin, ray, roof_ray, has_roof or wind_blocked)
	if has_roof:
		_update_cover_edge_target(roof_origin, roof_ray)
	else:
		_reset_cover_edge()


func _sample_cover_grid(
	space: PhysicsDirectSpaceState3D, origin: Vector3, ray: Vector3, roof_ray: Vector3, center_covered: bool
) -> float:
	var grid_size: int = clampi(cover_grid_size, 1, 5)
	if grid_size % 2 == 0:
		grid_size = mini(grid_size + 1, 5)
	var probe_count: int = grid_size * grid_size
	if probe_count == 1:
		return 0.0 if center_covered else 1.0
	var center_index: int = probe_count >> 1
	var blocked_count: int = int(center_covered)
	var sampled_index: int = -1
	if not center_covered and _cover_target >= 1.0:
		sampled_index = _cover_grid_cursor % (probe_count - 1)
		_cover_grid_cursor = sampled_index + 1
		if sampled_index >= center_index:
			sampled_index += 1
		if not _is_grid_probe_blocked(space, origin, grid_size, sampled_index, ray, roof_ray):
			return 1.0
		blocked_count += 1
	for index: int in range(probe_count):
		if index != center_index and index != sampled_index and _is_grid_probe_blocked(space, origin, grid_size, index, ray, roof_ray):
			blocked_count += 1
	var exposure: float = 1.0 - float(blocked_count) / float(probe_count)
	var center_exposure: float = 0.0 if center_covered else 1.0 / float(probe_count)
	return maxf(center_exposure, inverse_lerp(full_cover_exposure_threshold, 1.0, exposure))


func _is_grid_probe_blocked(
	space: PhysicsDirectSpaceState3D, origin: Vector3, grid_size: int, index: int, ray: Vector3, roof_ray: Vector3
) -> bool:
	var x_weight: float = floorf(float(index) / float(grid_size)) / float(grid_size - 1)
	var z_weight: float = float(index % grid_size) / float(grid_size - 1)
	var offset: Vector3 = Vector3(x_weight * 2.0 - 1.0, 0.0, z_weight * 2.0 - 1.0) * cover_probe_radius
	return (
		_is_cover_probe_blocked(space, origin + offset, ray)
		or _is_cover_probe_blocked(space, origin + offset - Vector3.UP * cover_probe_height, roof_ray)
	)


func _reset_cover_edge() -> void:
	_deep_confirmed = false
	_edges.clear()
	_opening_ratio = 0.0
	_cover_edge_sample_valid = false
	_edge_search_active = false
	_cover_edge_distance_measured = 0.0
	_cover_edge_distance_target = 0.0


func _update_cover_edge_target(origin: Vector3, ray: Vector3) -> void:
	var travel: float = origin.distance_to(_cover_edge_sample_origin)
	# Keep the last closed result until the replacement scan completes.
	if _deep_confirmed:
		if _edge_search_active or _cover_edge_elapsed < 0.3:
			return
	elif _cover_edge_sample_valid and not _edges.is_empty() and travel > maxf(cover_probe_radius * 2.0, 8.0):
		_reset_cover_edge()
	if _edge_search_active:
		return
	if _cover_edge_sample_valid and travel < COVER_EDGE_PROBE_MOVEMENT and _cover_edge_elapsed < STATIONARY_COVER_EDGE_INTERVAL:
		return
	_cover_edge_sample_valid = true
	_cover_edge_elapsed = 0.0
	_cover_edge_sample_origin = origin
	_cover_edge_sample_ray = ray
	_edge_search_active = true
	_edge_search_max_distance = maxf(cover_edge_probe_max_distance, deep_shelter_distance)
	_edge_search_spacing = clampf(cover_edge_probe_spacing, 0.5, _edge_search_max_distance)
	_edge_search_directions = clampi(cover_edge_probe_directions, 4, 16)
	var forward: Vector3 = -_camera.global_basis.z
	_first_sector = roundi(atan2(forward.z, forward.x) * float(_edge_search_directions) / TAU)
	_initial_scan = _edges.is_empty()
	_edge_scan.resize(16)
	_edge_scan.fill(CLOSED_EDGE)
	_edge_search_direction = 0
	_edge_wall = -1.0


func _advance_cover_edge_search(space: PhysicsDirectSpaceState3D) -> void:
	if not _edge_search_active:
		return
	# Each iteration spends one ray, including wall tests and edge refinement.
	for _probe: int in range(maxi(cover_edge_rays_per_tick, 1)):
		var sector: int = posmod(_first_sector + _edge_search_direction, _edge_search_directions)
		var angle: float = TAU * float(sector) / float(_edge_search_directions)
		var direction: Vector3 = Vector3(cos(angle), 0.0, sin(angle))
		if _edge_wall < 0.0:
			var hit: Dictionary = _cast_cover_ray(space, _cover_edge_sample_origin, direction * _edge_search_max_distance)
			_edge_wall = _edge_search_max_distance
			if hit:
				_edge_wall = maxf(0.0, _cover_edge_sample_origin.distance_to(hit.position) - 0.05)
			_edge_search_blocked = 0.0
			_edge_search_open = minf(_edge_search_spacing, _edge_wall)
			_edge_search_refinement = 0
			continue
		var distance: float = _edge_search_open
		if _edge_search_refinement:
			distance = (_edge_search_blocked + _edge_search_open) * 0.5
		var sample: Vector3 = _cover_edge_sample_origin + direction * distance
		var blocked: bool = _is_cover_probe_blocked(space, sample, _cover_edge_sample_ray)
		if _edge_search_refinement:
			if blocked:
				_edge_search_blocked = distance
			else:
				_edge_search_open = distance
			_edge_search_refinement -= 1
			if _edge_search_refinement:
				continue
			_edge_scan[sector] = _edge_search_open
			if _initial_scan:
				_publish_openings()
		elif not blocked:
			# Publish a conservative opening before refining the roof boundary.
			if _initial_scan and _edges.is_empty():
				_edge_scan[sector] = distance
				_publish_openings()
			_edge_search_refinement = 4
			continue
		elif distance < _edge_wall:
			_edge_search_blocked = distance
			_edge_search_open = minf(distance * 2.0, _edge_wall)
			continue
		_edge_wall = -1.0
		_edge_search_direction += 1
		if _edge_search_direction >= _edge_search_directions:
			_edge_search_active = false
			_publish_openings()
			return


func _publish_openings() -> void:
	_edges = _edge_scan.duplicate()
	_cover_edge_measured_origin = _cover_edge_sample_origin
	_cover_edge_distance_measured = _edge_search_max_distance
	var openings: int = 0
	for distance: float in _edges:
		if distance < CLOSED_EDGE:
			openings += 1
			_cover_edge_distance_measured = minf(distance, _cover_edge_distance_measured)
	if not _edge_search_active:
		var threshold: float = deep_shelter_distance * (shelter_exit_ratio if _deep_confirmed else 1.0)
		_deep_confirmed = _cover_edge_distance_measured >= threshold
		if _deep_confirmed:
			_cover_target = 0.0
	_opening_ratio = float(openings) / float(_edge_search_directions)
	_cover_edge_distance_target = minf(_cover_edge_distance_measured, cover_edge_probe_max_distance) if cover_edge_audio_enabled else 0.0


func _exterior_visible() -> bool:
	return not _deep_confirmed and _roof_overhead and not _cover_in_volume and not _edges.is_empty() and _cover_edge_distance_measured < deep_shelter_distance


func layer_reaches_exterior(radius: float) -> bool:
	return not _exterior_visible() or _remaining_cover_distance(_camera.global_position) < radius


func _sample_water(camera: Camera3D, prepare_mask: bool = true) -> void:
	_submerged = false
	_water_count = 0
	if not is_instance_valid(camera):
		return
	_submerged = CameraWaterState.sample(camera).submerged
	if not prepare_mask or not _global_weather_occlusion_enabled:
		return
	if _water_rows.is_empty():
		_water_rows.resize(WATER_LIMIT * 3)
		_water_distances.resize(WATER_LIMIT)
	var point: Vector3 = camera.global_position
	var world: World3D = camera.get_world_3d()
	for shape: CollisionShape3D in CameraWaterState.shapes:
		if shape.disabled or shape.get_world_3d() != world or not shape.shape is BoxShape3D:
			continue
		var half: Vector3 = (shape.shape as BoxShape3D).size * 0.5
		var local: Vector3 = shape.to_local(point)
		var outside: Vector3 = (local.abs() - half).max(Vector3.ZERO)
		var distance: float = (shape.global_basis * outside).length_squared()
		var volume: Node = shape.get_parent().get_parent()
		var kind: int = volume.geometry if volume is AdventureWaterVolume else 0
		if kind == AdventureWaterVolume.Geometry.CUSTOM or distance > 200.0 * 200.0:
			continue
		# Keep the closest primitive volumes in the particle shader.
		var slot: int = _water_count
		if slot == WATER_LIMIT:
			slot = 0
			for index: int in range(1, WATER_LIMIT):
				if _water_distances[index] > _water_distances[slot]:
					slot = index
			if distance >= _water_distances[slot]:
				continue
		else:
			_water_count += 1
		_water_distances[slot] = distance
		_water_types[slot] = float(kind)
		var inverse: Transform3D = shape.global_transform.affine_inverse()
		var rows: Basis = inverse.basis.transposed()
		for axis: int in 3:
			var row: Vector3 = rows[axis]
			_water_rows[slot * 3 + axis] = Vector4(row.x, row.y, row.z, inverse.origin[axis]) / maxf(half[axis], 0.001)


func water_occluded() -> bool:
	return _global_weather_occlusion_enabled and _submerged


func apply_shelter_mask(material: ShaderMaterial, enabled: bool) -> void:
	if not material:
		return
	material.set_shader_parameter("water_count", _water_count if _global_weather_occlusion_enabled else 0)
	if _water_count:
		material.set_shader_parameter("water_rows", _water_rows)
		material.set_shader_parameter("water_types", _water_types)
	if water_occluded():
		material.set_shader_parameter("shelter_sectors", -1)
		return
	var masked: bool = enabled and cover_detection_enabled and _global_weather_occlusion_enabled and (_roof_overhead or _cover_in_volume)
	material.set_shader_parameter("shelter_sectors", _edge_search_directions if masked and _exterior_visible() else (-1 if masked else 0))
	if masked and _exterior_visible():
		material.set_shader_parameter("shelter_origin", _cover_edge_measured_origin)
		material.set_shader_parameter("shelter_edges", _edges)


func _remaining_cover_distance(origin: Vector3) -> float:
	var travel: Vector3 = origin - _cover_edge_measured_origin
	return _cover_edge_distance_measured - Vector2(travel.x, travel.z).length()


func _is_cover_probe_blocked(space: PhysicsDirectSpaceState3D, origin: Vector3, ray: Vector3) -> bool:
	return not _cast_cover_ray(space, origin, ray).is_empty()


func _cast_cover_ray(space: PhysicsDirectSpaceState3D, origin: Vector3, ray: Vector3) -> Dictionary:
	_cover_query.from = origin
	_cover_query.to = origin + ray
	var hit: Dictionary = space.intersect_ray(_cover_query)
	if hit.is_empty() or _cover_query.collision_mask == cover_collision_mask:
		return hit
	var body: CollisionObject3D = hit.collider as CollisionObject3D
	if body and (body.collision_layer & cover_collision_mask or body.is_in_group(&"water_surface")):
		return hit
	# Layer 6 also carries gameplay triggers and props.
	_cover_query.collision_mask = cover_collision_mask
	hit = space.intersect_ray(_cover_query)
	_cover_query.collision_mask = cover_collision_mask | WATER_SURFACE_LAYER
	return hit
