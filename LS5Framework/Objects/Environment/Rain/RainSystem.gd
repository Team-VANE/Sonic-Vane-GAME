extends PrecipitationController
class_name RainSystem
const SnowLayers = preload("../Snow/SnowSystem.gd")

signal profile_transition_finished(profile: RainProfile)
signal thunder_played(stream: AudioStream)
signal lightning_struck

const COLLISION_RANGE_STEP: float = 16.0

@export_group("Rain")
## Rain appearance and motion settings applied to both distance-detail layers.
@export var profile: RainProfile
## Enables rain emission while keeping the system ready for transitions.
@export var rain_enabled: bool = true
## Additional runtime multiplier for scripted intensity changes without modifying the profile resource.
@export_range(0.0, 1.0, 0.01) var intensity_multiplier: float = 1.0


@export_group("Performance")
## Maximum detailed drop allocation. Runtime intensity uses Amount Ratio and does not restart particles.
@export_range(64, 4096, 1) var near_particle_capacity: int = 1100
## Maximum simplified distant drop allocation. Runtime intensity uses Amount Ratio and does not restart particles.
@export_range(64, 4096, 1) var far_particle_capacity: int = 1400
## Particle simulation frequency. Fast collision is more reliable at higher values.
@export_range(15, 120, 1) var particle_fixed_fps: int = 60

@export_group("Audio")
## Enables listener-centered rain ambience and cover filtering.
@export var audio_enabled: bool = true
## Rain loop filtered according to the camera's distance beneath cover.
@export var outdoor_rain_stream: AudioStream
## Dedicated audio bus containing the rain low-pass filter and routed through SFX.
@export var audio_bus: StringName = &"Rain"
## Weather low-pass cutoff while the active camera is underwater.
@export_range(100.0, 5000.0, 10.0, "suffix:Hz") var underwater_cutoff_hz: float = 650.0
## Additional rain, thunder and snow wind attenuation underwater.
@export_range(-36.0, 0.0, 0.5, "suffix:dB") var underwater_gain_db: float = -10.0
## Additional volume applied after profile intensity and cover filtering.
@export_range(-40.0, 12.0, 0.1) var audio_volume_offset_db: float = 0.0
## Exponent applied to rain intensity before calculating audible volume.
@export_range(0.1, 4.0, 0.01) var audio_intensity_exponent: float = 0.65
## Maximum volume change per second for rain-loop fades.
@export_range(1.0, 120.0, 0.5) var audio_fade_speed_db_per_second: float = 36.0
## Volume treated as silent before inactive rain loops are stopped.
@export_range(-80.0, -20.0, 1.0) var audio_silence_db: float = -60.0

@export_group("Thunder")
## Enables profile-driven automatic and manually triggered thunder playback.
@export var thunder_audio_enabled: bool = true
## Loud thunder variations selected without immediate repetition.
@export var loud_thunder_streams: Array[AudioStream] = []
## Distant rumbling thunder variations selected without immediate repetition.
@export var rumbling_thunder_streams: Array[AudioStream] = []
## Additional volume applied to every thunder event.
@export_range(-40.0, 12.0, 0.1) var thunder_volume_offset_db: float = 0.0
## Minimum and maximum delay before the first automatic thunder event after activation.
@export var thunder_initial_delay_range_seconds: Vector2 = Vector2(4.0, 12.0)
## Fixed random seed for repeatable thunder timing. Zero generates a random seed during scene loading.
@export var thunder_random_seed: int = 0

## Low-pass cutoff used in open rain or at the edge of cover.
@export_range(500.0, 20500.0, 10.0) var audio_exposed_cutoff_hz: float = 18000.0
## Low-pass cutoff used at or beyond the full-filter distance.
@export_range(200.0, 16000.0, 10.0) var audio_deep_cover_cutoff_hz: float = 1800.0
## Volume reduction applied at or beyond the full-filter distance.
@export_range(-24.0, 0.0, 0.1) var audio_deep_cover_attenuation_db: float = -4.0
## Shapes how quickly filtering increases with distance from the cover edge.
@export_range(0.1, 4.0, 0.01) var audio_cover_depth_exponent: float = 0.8

@export_group("Ambient Lighting")
## Modulates rain brightness using the active Environment ambient light.
@export var ambient_lighting_enabled: bool = true
## WorldEnvironment sampled for rain brightness. Leave empty to use the active World3D Environment.
@export_node_path("WorldEnvironment") var lighting_environment_path: NodePath
## Ambient luminance treated as full daytime rain brightness.
@export_range(0.01, 4.0, 0.01) var ambient_reference_luminance: float = 0.5
## Minimum rain brightness retained in very dark environments.
@export_range(0.0, 1.0, 0.01) var minimum_ambient_brightness: float = 0.08
## Maximum rain brightness produced by ambient lighting.
@export_range(0.0, 2.0, 0.01) var maximum_ambient_brightness: float = 1.0
## Shapes the response between night and daytime ambient light.
@export_range(0.1, 4.0, 0.01) var ambient_response_exponent: float = 0.75
## Additional multiplier applied after ambient-light adaptation.
@export_range(0.0, 2.0, 0.01) var rain_brightness_multiplier: float = 1.0
## Seconds between Environment lighting samples.
@export_range(0.02, 1.0, 0.01) var ambient_lighting_update_interval_seconds: float = 0.1
## Speed at which rain adapts to changing ambient light.
@export_range(0.1, 20.0, 0.1) var ambient_lighting_adaptation_speed: float = 3.0

@export_group("Scene References")
## Camera-following anchor containing both particle detail layers.
@export_node_path("Node3D") var emitter_anchor_path: NodePath = NodePath("EmitterAnchor")
## Detailed four-sided low-poly drop layer.
@export_node_path("GPUParticles3D") var near_particles_path: NodePath = NodePath("EmitterAnchor/NearRain")
## Simplified three-sided low-poly drop layer used at greater camera distances.
@export_node_path("GPUParticles3D") var far_particles_path: NodePath = NodePath("EmitterAnchor/FarRain")
## Listener-centered outdoor rain ambience player.
@export_node_path("AudioStreamPlayer") var outdoor_audio_player_path: NodePath = NodePath("OutdoorRainAudio")
## Listener-centered one-shot thunder player routed through the filtered Rain bus.
@export_node_path("AudioStreamPlayer") var thunder_audio_player_path: NodePath = NodePath("ThunderAudio")

var _emitter_anchor: Node3D
var _near_particles: GPUParticles3D
var _far_particles: GPUParticles3D
var _near_process_material: ParticleProcessMaterial
var _far_process_material: ParticleProcessMaterial
var _near_mesh: PrimitiveMesh
var _far_mesh: PrimitiveMesh
var _near_draw_material: ShaderMaterial
var _far_draw_material: ShaderMaterial
var _outdoor_audio_player: AudioStreamPlayer
var _thunder_audio_player: AudioStreamPlayer
var _rain_low_pass_filter: AudioEffectLowPassFilter
var _water_mix: float = 0.0

var _current_state: Dictionary = {}
var _applied_profile: RainProfile
var _ambient_lighting_elapsed: float = 0.0
var _lighting_target: float = 1.0
var _lighting_multiplier: float = 1.0
var _collision_cover_extension: float = 0.0
var _thunder_timer: float = -1.0
var _thunder_was_enabled: bool = false
var _last_thunder_stream: AudioStream
var _active_thunder_base_volume_db: float = -1.0
var _thunder_rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _system_active: bool = true
var _global_particle_quality_multiplier: float = 1.0

var _profile_transition_active: bool = false
var _profile_transition_from: Dictionary = {}
var _profile_transition_target: RainProfile
var _profile_transition_duration: float = 0.0
var _profile_transition_elapsed: float = 0.0
## Rain profile rendered while the photo weather override is active.
var _photo_rain: RainProfile


## Optional snow layers sharing the camera and collision field.
var _snow: SnowLayers


## Isolated particles for paused weather previews.
var _photo_snow: SnowLayers


func set_photo_snow(preview: SnowLayers.Profile, closing: bool) -> void:
	if _photo_snow and not preview:
		_photo_snow.suspend()
		_photo_snow.queue_free()
		_photo_snow = null
	if _snow:
		_snow.visible = not _photo_rain and _snow.intensity > 0.0 and _cover_exposure > 0.0
	if preview:
		if not _photo_snow:
			_photo_snow = SnowLayers.new()
			add_child(_photo_snow)
		_photo_snow.begin_transition(preview)
		_photo_snow.blend(1.0)
	if closing:
		_collision_anchor_initialized = false
	_update_collision_visibility(_has_active_rain(_sample_profile(_photo_rain) if _photo_rain else _current_state)
		or preview != null or (not _photo_rain and _snow_active()))


func set_photo_rain(preview: RainProfile) -> void:
	if preview == _photo_rain:
		if preview:
			_refresh_photo_rain_lighting()
		return
	_photo_rain = preview
	apply_shelter_mask(_near_draw_material, not preview and cover_suppresses_near_emission)
	apply_shelter_mask(_far_draw_material, not preview)
	var state: Dictionary = _sample_profile(preview) if preview else _current_state
	_apply_profile_state(state)
	_update_collision_visibility(_has_active_rain(state))
	_refresh_photo_rain_lighting()
	var intensity: float = clampf(float(state.get("intensity", 0.0)) * intensity_multiplier, 0.0, 1.0)
	var emission: float = intensity * _global_particle_quality_multiplier if rain_enabled else 0.0
	for particles: GPUParticles3D in [_near_particles, _far_particles]:
		if not particles:
			continue
		particles.restart(true)
		particles.visible = not preview or emission > 0.001
		_set_particle_emission(particles, emission)
		if preview and particles.emitting:
			particles.request_particles_process(particles.lifetime)
	if not preview:
		_cover_camera_id = 0
		_update_camera()
		update_photo_precipitation_camera(_camera, true)
		_update_emission()


func update_photo_precipitation_camera(camera: Camera3D, force: bool = false) -> void:
	if (_photo_rain or force) and camera and _emitter_anchor:
		_emitter_anchor.global_position = camera.global_position
	_sample_water(camera)
	_water_mix = 1.0 if _submerged else 0.0
	_update_rain_low_pass_filter(get_audio_cover_depth())
	apply_shelter_mask(_near_draw_material, not _photo_rain and cover_suppresses_near_emission)
	apply_shelter_mask(_far_draw_material, not _photo_rain)
	var layers: SnowLayers = _photo_snow if _photo_rain else _snow
	if camera and layers and layers.intensity > 0.0 and _system_active:
		if _collision_heightfield and _collision_heightfield.visible:
			_collision_heightfield.global_position = camera.global_position
		layers.advance(camera, 0.0, _global_particle_quality_multiplier, 1.0 if _photo_rain else _cover_exposure,
			_lighting_multiplier, _global_weather_occlusion_enabled, self, true)


func _refresh_photo_rain_lighting() -> void:
	_update_ambient_lighting_target()
	_lighting_multiplier = _lighting_target
	_apply_lighting_multiplier()


func _ready() -> void:
	add_to_group(&"rain_system")
	if thunder_random_seed == 0:
		_thunder_rng.randomize()
	else:
		_thunder_rng.seed = thunder_random_seed
	_resolve_nodes()
	_sync_global_graphics_settings()
	_configure_static_resources()
	_current_state = _sample_profile(profile)
	_apply_profile_state(_current_state)
	_update_collision_visibility(_has_active_rain(_current_state))
	_update_ambient_lighting_target()
	_lighting_multiplier = _lighting_target
	_apply_lighting_multiplier()
	_update_camera()
	_update_emission()
	_update_audio(0.0)


func _process(delta: float) -> void:
	if is_instance_valid(_snow) and _snow.visible and _photo_rain:
		_snow.suspend()
	if _photo_rain:
		return
	_update_camera()
	var dormant: bool = (_deep_confirmed or _cover_in_volume) and _deep_shelter_fade >= 1.0
	_sample_water(_camera, not dormant)
	_water_mix = move_toward(_water_mix, 1.0 if _submerged else 0.0, delta * 5.0)
	if not dormant:
		_update_ambient_lighting(delta)
	if not dormant and _camera and _emitter_anchor:
		_emitter_anchor.global_transform = Transform3D(Basis.IDENTITY, _camera.global_position)
	if _snow:
		_snow.advance_transition(delta)
	_advance_profile_transition(delta)
	if not _profile_transition_active and profile != _applied_profile:
		_current_state = _sample_profile(profile)
		_apply_profile_state(_current_state)
	var raining: bool = _has_active_rain(_current_state)
	var snowing: bool = _snow_active()
	var drained: bool = _sheltered_particles_drained() if raining else _deep_shelter_fade >= 1.0 and _cover_target <= 0.0
	_advance_cover(delta, (raining or snowing) and not water_occluded(), drained)
	var suspended: bool = drained and _deep_shelter_fade >= 1.0
	var emitting: bool = (_near_particles and _near_particles.emitting) or (_far_particles and _far_particles.emitting)
	if not suspended and (raining or emitting or _submerged):
		apply_shelter_mask(_near_draw_material, cover_suppresses_near_emission)
		apply_shelter_mask(_far_draw_material, true)
	if is_instance_valid(_snow) and _snow.intensity > 0.0:
		var sheltered_gain: float = lerpf(0.05, 0.65, _opening_ratio) * (1.0 - get_audio_cover_depth())
		var wind_gain: float = lerpf(sheltered_gain, 1.0, _cover_exposure)
		_snow.update_wind(delta, wind_gain * db_to_linear(underwater_gain_db * _water_mix), audio_enabled, audio_bus)
		if not suspended or _snow.visible:
			var visibility_gain: float = 1.0 - _deep_shelter_fade if _exterior_visible() else _cover_exposure
			_snow.advance(_camera, delta, _global_particle_quality_multiplier, visibility_gain, _lighting_multiplier, _global_weather_occlusion_enabled, self)
	if raining and _deep_shelter_fade < 1.0:
		_update_far_cover_visibility()
	if not suspended or emitting:
		_update_emission()
	_update_audio(delta)
	_update_thunder(delta)


func _physics_process(delta: float) -> void:
	if _photo_rain:
		return
	var raining: bool = _has_active_rain(_current_state)
	var direction: Vector3 = _rain_direction if raining or not _snow_active() else _snow.cover_direction()
	_probe_cover(delta, (raining or _snow_active()) and not water_occluded(), direction)


func _snow_active() -> bool:
	return _system_active and is_instance_valid(_snow) and _snow.intensity > 0.0 and _global_particle_quality_multiplier > 0.0


func _sheltered_particles_drained() -> bool:
	var near_lifetime: float = _near_particles.lifetime if _near_particles else 0.0
	var far_lifetime: float = _far_particles.lifetime if _far_particles else 0.0
	return _deep_shelter_fade >= 1.0 and _deep_shelter_drain_time >= maxf(near_lifetime, far_lifetime)


func set_profile(target_profile: RainProfile) -> void:
	if _snow:
		_snow.begin_transition(null)
		_snow.blend(1.0)
	_set_rain_profile(target_profile)


func _set_rain_profile(target_profile: RainProfile) -> void:
	_profile_transition_active = false
	profile = target_profile
	_current_state = _sample_profile(profile)
	_apply_profile_state(_current_state)


func _ensure_snow() -> void:
	if not _snow:
		_snow = SnowLayers.new()
		_snow.name = "SnowSystem"
		add_child(_snow)


func snow_snapshot() -> PackedFloat32Array:
	return _snow.snapshot() if _snow and _system_active else PackedFloat32Array()


func restore_snow(state: PackedFloat32Array, target: SnowLayers.Profile) -> void:
	if state.size() == 9:
		_ensure_snow()
		_snow.restore_transition(state, target)
	elif _snow and _snow.is_transitioning():
		_snow.begin_transition(target)
		_snow.blend(1.0)


func transition_to_profile(target_profile: RainProfile, duration_seconds: float, snow_profile: SnowLayers.Profile = null) -> void:
	if not target_profile:
		return
	if snow_profile:
		_ensure_snow()
	if _snow:
		_snow.begin_transition(snow_profile, duration_seconds)
	if duration_seconds <= 0.0:
		if _snow:
			_snow.blend(1.0)
		_set_rain_profile(target_profile)
		profile_transition_finished.emit(profile)
		return
	_profile_transition_from = _current_state.duplicate(true)
	_profile_transition_target = target_profile
	_profile_transition_duration = duration_seconds
	_profile_transition_elapsed = 0.0
	_profile_transition_active = true


func _exit_tree() -> void:
	_reset_water_audio()


func _reset_water_audio() -> void:
	if _water_mix > 0.0:
		_water_mix = 0.0
		_update_rain_low_pass_filter(0.0)


func set_system_active(active: bool) -> void:
	_system_active = active
	if not active:
		_reset_water_audio()
	if not active and _snow:
		_snow.suspend()
	visible = active
	set_process(active)
	set_physics_process(active)
	if active:
		_update_camera()
		_update_emission()
		_update_audio(0.0)
		return
	_cover_camera_id = 0
	_cover_in_volume = false
	_cover_high_roof = false
	_deep_shelter_fade = 0.0
	_deep_shelter_drain_time = 0.0
	_reset_cover_edge()
	_update_collision_visibility(false)
	_set_particle_emission(_near_particles, 0.0)
	_set_particle_emission(_far_particles, 0.0)
	if _outdoor_audio_player:
		_outdoor_audio_player.stop()
	if _thunder_audio_player:
		_thunder_audio_player.stop()


func refresh_profile() -> void:
	_current_state = _sample_profile(profile)
	_apply_profile_state(_current_state)


func get_skybox_precipitation() -> float:
	if _photo_rain:
		return clampf(_photo_rain.intensity * intensity_multiplier + (_photo_snow.intensity if _photo_snow else 0.0), 0.0, 1.0)
	if not _system_active:
		return 0.0
	var rainfall: float = float(_current_state.get("intensity", 0.0)) * intensity_multiplier if rain_enabled else 0.0
	return clampf(rainfall + (_snow.intensity if _snow else 0.0), 0.0, 1.0)


func get_current_precipitation_state() -> Dictionary:
	var state: Dictionary = _current_state if not _current_state.is_empty() else _sample_profile(profile)
	return {
		"intensity": float(state.get("intensity", 0.0)) * intensity_multiplier if _system_active and rain_enabled else 0.0,
		"wind_velocity": state.get("wind_velocity", Vector2.ZERO),
	}


func get_cover_exposure() -> float:
	return _cover_exposure


func get_cover_edge_distance() -> float:
	return _cover_edge_distance


func get_audio_cover_depth() -> float:
	if not _global_weather_occlusion_enabled or not cover_detection_enabled or not cover_edge_audio_enabled:
		return 0.0
	var normalized_distance: float = clampf(
		_cover_edge_distance / maxf(audio_full_filter_distance, 0.001),
		0.0,
		1.0
	)
	return float(pow(normalized_distance, audio_cover_depth_exponent))


func _resolve_nodes() -> void:
	_emitter_anchor = get_node_or_null(emitter_anchor_path) as Node3D
	_near_particles = get_node_or_null(near_particles_path) as GPUParticles3D
	_far_particles = get_node_or_null(far_particles_path) as GPUParticles3D
	_collision_heightfield = get_node_or_null(collision_heightfield_path) as GPUParticlesCollisionHeightField3D
	_outdoor_audio_player = get_node_or_null(outdoor_audio_player_path) as AudioStreamPlayer
	_thunder_audio_player = get_node_or_null(thunder_audio_player_path) as AudioStreamPlayer
	if _near_particles:
		_near_process_material = _near_particles.process_material as ParticleProcessMaterial
		_near_mesh = _near_particles.draw_pass_1 as PrimitiveMesh
		if _near_mesh:
			_near_draw_material = _near_mesh.material as ShaderMaterial
	if _far_particles:
		_far_process_material = _far_particles.process_material as ParticleProcessMaterial
		_far_mesh = _far_particles.draw_pass_1 as PrimitiveMesh
		if _far_mesh:
			_far_draw_material = _far_mesh.material as ShaderMaterial


func _sync_global_graphics_settings() -> void:
	var settings_manager: Node = get_node_or_null("/root/SettingsManager")
	if settings_manager == null:
		return
	var quality_multiplier: float = 1.0
	if settings_manager.has_method("get_particle_quality_multiplier"):
		quality_multiplier = float(settings_manager.call("get_particle_quality_multiplier"))
	var occlusion_enabled: bool = bool(settings_manager.get("weather_occlusion_enabled"))
	apply_global_graphics_settings(quality_multiplier, occlusion_enabled)


func apply_global_graphics_settings(particle_multiplier: float, occlusion_enabled: bool) -> void:
	_global_particle_quality_multiplier = clampf(particle_multiplier, 0.0, 1.0)
	if _global_weather_occlusion_enabled != occlusion_enabled:
		_cover_camera_id = 0
		_cover_in_volume = false
		_cover_high_roof = false
		_deep_shelter_fade = 0.0
		_deep_shelter_drain_time = 0.0
		_reset_cover_edge()
	_global_weather_occlusion_enabled = occlusion_enabled
	var rain_state: Dictionary = _sample_profile(_photo_rain) if _photo_rain else _current_state
	_update_collision_visibility(_has_active_rain(rain_state) or (_photo_snow != null if _photo_rain else _snow_active()))
	if not occlusion_enabled:
		_cover_target = 1.0
		_cover_edge_distance_target = 0.0
	if not _current_state.is_empty():
		_apply_profile_state(_current_state)
		_update_emission()


func _configure_static_resources() -> void:
	if _near_particles:
		_near_particles.amount = maxi(near_particle_capacity, 1)
		_near_particles.fixed_fps = maxi(particle_fixed_fps, 1)
		_near_particles.interpolate = true
		_near_particles.fract_delta = true
	if _far_particles:
		_far_particles.amount = maxi(far_particle_capacity, 1)
		_far_particles.fixed_fps = maxi(particle_fixed_fps, 1)
		_far_particles.interpolate = true
		_far_particles.fract_delta = true
	if _collision_heightfield:
		_collision_heightfield.heightfield_mask = collision_visual_mask
		_collision_heightfield.size = collision_heightfield_size
		_collision_heightfield.resolution = collision_heightfield_resolution
		_collision_heightfield.update_mode = (
			GPUParticlesCollisionHeightField3D.UPDATE_MODE_ALWAYS
			if collision_update_always
			else GPUParticlesCollisionHeightField3D.UPDATE_MODE_WHEN_MOVED
		)
		_collision_heightfield.follow_camera_enabled = false
	_configure_audio_player(_outdoor_audio_player, outdoor_rain_stream)
	_configure_audio_player(_thunder_audio_player, null)
	_resolve_rain_low_pass_filter()
	_cover_query.collision_mask = cover_collision_mask
	_cover_query.collide_with_bodies = true
	_cover_query.collide_with_areas = cover_collide_with_areas
	_cover_query.hit_from_inside = true
	_cover_query.hit_back_faces = true
	_shelter_query.collide_with_bodies = false
	_shelter_query.collide_with_areas = true


func _configure_audio_player(player: AudioStreamPlayer, configured_stream: AudioStream) -> void:
	if not player:
		return
	if configured_stream:
		player.stream = configured_stream
	player.bus = audio_bus
	player.volume_db = audio_silence_db


func _resolve_rain_low_pass_filter() -> void:
	_rain_low_pass_filter = null
	var bus_index: int = AudioServer.get_bus_index(audio_bus)
	if bus_index < 0:
		push_warning("RainSystem: Audio bus '%s' was not found." % audio_bus)
		return
	var effect_count: int = AudioServer.get_bus_effect_count(bus_index)
	for effect_index: int in range(effect_count):
		var effect: AudioEffect = AudioServer.get_bus_effect(bus_index, effect_index)
		if effect is AudioEffectLowPassFilter:
			_rain_low_pass_filter = effect as AudioEffectLowPassFilter
			return
	push_warning("RainSystem: Audio bus '%s' has no low-pass filter." % audio_bus)


func _update_ambient_lighting(delta: float) -> void:
	_ambient_lighting_elapsed += delta
	if _ambient_lighting_elapsed >= ambient_lighting_update_interval_seconds:
		_ambient_lighting_elapsed = 0.0
		_update_ambient_lighting_target()
	var previous_multiplier: float = _lighting_multiplier
	_lighting_multiplier = move_toward(
		_lighting_multiplier,
		_lighting_target,
		ambient_lighting_adaptation_speed * delta
	)
	if not is_equal_approx(previous_multiplier, _lighting_multiplier):
		_apply_lighting_multiplier()


func _update_ambient_lighting_target() -> void:
	if not ambient_lighting_enabled:
		_lighting_target = rain_brightness_multiplier
		return
	var environment: Environment = _resolve_lighting_environment()
	if not environment:
		_lighting_target = rain_brightness_multiplier
		return
	var ambient_color: Color = environment.ambient_light_color
	var color_luminance: float = (
		ambient_color.r * 0.2126
		+ ambient_color.g * 0.7152
		+ ambient_color.b * 0.0722
	)
	var measured_luminance: float = maxf(color_luminance * environment.ambient_light_energy, 0.0)
	var normalized_luminance: float = clampf(
		measured_luminance / maxf(ambient_reference_luminance, 0.001),
		0.0,
		1.0
	)
	var response: float = float(pow(normalized_luminance, ambient_response_exponent))
	var minimum_brightness: float = minf(minimum_ambient_brightness, maximum_ambient_brightness)
	var maximum_brightness: float = maxf(minimum_ambient_brightness, maximum_ambient_brightness)
	_lighting_target = lerpf(minimum_brightness, maximum_brightness, response) * rain_brightness_multiplier


func _resolve_lighting_environment() -> Environment:
	if not lighting_environment_path.is_empty():
		var world_environment: WorldEnvironment = get_node_or_null(lighting_environment_path) as WorldEnvironment
		if world_environment and world_environment.environment:
			return world_environment.environment
	var world: World3D = get_world_3d()
	if world:
		return world.environment
	return null


func _apply_lighting_multiplier() -> void:
	if _near_draw_material:
		_near_draw_material.set_shader_parameter("lighting_multiplier", _lighting_multiplier)
	if _far_draw_material:
		_far_draw_material.set_shader_parameter("lighting_multiplier", _lighting_multiplier)


func _has_active_rain(state: Dictionary) -> bool:
	return _system_active and rain_enabled and float(state.get("intensity", 0.0)) * intensity_multiplier > 0.0001


func _advance_profile_transition(delta: float) -> void:
	if not _profile_transition_active or not _profile_transition_target:
		return
	_profile_transition_elapsed = minf(_profile_transition_elapsed + delta, _profile_transition_duration)
	var weight: float = smoothstep(0.0, 1.0, _profile_transition_elapsed / _profile_transition_duration)
	var target_state: Dictionary = _sample_profile(_profile_transition_target)
	_current_state = _blend_profile_states(_profile_transition_from, target_state, weight)
	_apply_profile_state(_current_state)
	if _profile_transition_elapsed >= _profile_transition_duration:
		profile = _profile_transition_target
		_profile_transition_active = false
		_applied_profile = profile
		profile_transition_finished.emit(profile)


func _apply_profile_state(state: Dictionary) -> void:
	_applied_profile = profile if not _profile_transition_active else null
	var fall_speed: float = maxf(float(state["fall_speed"]), 0.1)
	var wind_velocity: Vector2 = state["wind_velocity"]
	var velocity: Vector3 = Vector3(wind_velocity.x, -fall_speed, wind_velocity.y)
	var velocity_magnitude: float = maxf(velocity.length(), 0.1)
	_rain_direction = velocity / velocity_magnitude
	_spawn_height = maxf(float(state["spawn_height"]), 1.0)
	var fall_time: float = _spawn_height / fall_speed
	var lifetime: float = fall_time * (1.0 + maxf(float(state["lifetime_margin"]), 0.0))
	var source_shift: Vector3 = Vector3(-wind_velocity.x * fall_time, 0.0, -wind_velocity.y * fall_time)
	var emitter_position: Vector3 = source_shift + Vector3.UP * _spawn_height
	var speed_randomness: float = clampf(float(state["velocity_randomness"]), 0.0, 0.95)
	var minimum_speed: float = velocity_magnitude * (1.0 - speed_randomness)
	var maximum_speed: float = velocity_magnitude * (1.0 + speed_randomness)
	_configure_particle_layer(
		_near_particles,
		_near_process_material,
		emitter_position,
		float(state["near_radius"]),
		lifetime,
		minimum_speed,
		maximum_speed,
		float(state["direction_spread_degrees"]),
		float(state["near_scale_min"]),
		float(state["near_scale_max"]),
		near_collision_enabled and _global_weather_occlusion_enabled
	)
	_configure_particle_layer(
		_far_particles,
		_far_process_material,
		emitter_position,
		float(state["far_radius"]),
		lifetime,
		minimum_speed,
		maximum_speed,
		float(state["direction_spread_degrees"]),
		float(state["far_scale_min"]),
		float(state["far_scale_max"]),
		far_collision_enabled and _global_weather_occlusion_enabled
	)
	_configure_draw_material(
		_near_draw_material,
		state["tint"],
		state["near_drop_size"],
		float(state["edge_highlight_strength"]),
		float(state["emission_strength"]),
		float(state["tip_softness"]),
		0.0,
		0.01,
		float(state["near_fade_out_start"]),
		float(state["near_fade_out_end"])
	)
	_configure_draw_material(
		_far_draw_material,
		state["tint"],
		state["far_drop_size"],
		float(state["edge_highlight_strength"]),
		float(state["emission_strength"]),
		float(state["tip_softness"]),
		float(state["far_fade_in_start"]),
		float(state["far_fade_in_end"]),
		float(state["far_fade_out_start"]),
		float(state["far_fade_out_end"])
	)
	_update_far_cover_visibility(true)


func _configure_particle_layer(
	particles: GPUParticles3D,
	process_material: ParticleProcessMaterial,
	emitter_position: Vector3,
	radius: float,
	lifetime: float,
	minimum_speed: float,
	maximum_speed: float,
	spread_degrees: float,
	scale_minimum: float,
	scale_maximum: float,
	collision_enabled: bool
) -> void:
	if not particles or not process_material:
		return
	var safe_radius: float = maxf(radius, 1.0)
	particles.position = emitter_position
	particles.lifetime = maxf(lifetime, 0.1)
	var horizontal_travel: float = Vector2(emitter_position.x, emitter_position.z).length()
	var horizontal_extent: float = safe_radius + horizontal_travel + 5.0
	var vertical_extent: float = _spawn_height * (1.0 + float(_current_state.get("lifetime_margin", 0.28))) + 8.0
	particles.visibility_aabb = AABB(
		Vector3(-horizontal_extent, -vertical_extent, -horizontal_extent),
		Vector3(horizontal_extent * 2.0, vertical_extent + 12.0, horizontal_extent * 2.0)
	)
	process_material.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	process_material.emission_box_extents = Vector3(safe_radius, 0.1, safe_radius)
	process_material.direction = _rain_direction
	process_material.spread = clampf(spread_degrees, 0.0, 89.0)
	process_material.initial_velocity_min = maxf(minimum_speed, 0.1)
	process_material.initial_velocity_max = maxf(maximum_speed, minimum_speed)
	process_material.gravity = Vector3.ZERO
	process_material.scale_min = maxf(minf(scale_minimum, scale_maximum), 0.01)
	process_material.scale_max = maxf(maxf(scale_minimum, scale_maximum), 0.01)
	process_material.collision_mode = (
		ParticleProcessMaterial.COLLISION_HIDE_ON_CONTACT
		if collision_enabled
		else ParticleProcessMaterial.COLLISION_DISABLED
	)


func _configure_draw_material(
	draw_material: ShaderMaterial,
	tint: Color,
	drop_size: Vector2,
	edge_highlight_strength: float,
	emission_strength: float,
	tip_softness: float,
	fade_in_start: float,
	fade_in_end: float,
	fade_out_start: float,
	fade_out_end: float
) -> void:
	if not draw_material:
		return
	draw_material.set_shader_parameter("rain_tint", tint)
	draw_material.set_shader_parameter("drop_diameter", maxf(drop_size.x, 0.001))
	draw_material.set_shader_parameter("drop_length", maxf(drop_size.y, 0.05))
	draw_material.set_shader_parameter("edge_highlight_strength", maxf(edge_highlight_strength, 0.0))
	draw_material.set_shader_parameter("emission_strength", maxf(emission_strength, 0.0))
	draw_material.set_shader_parameter("lighting_multiplier", _lighting_multiplier)
	draw_material.set_shader_parameter("tip_softness", clampf(tip_softness, 0.01, 0.49))
	draw_material.set_shader_parameter("fade_in_start", fade_in_start)
	draw_material.set_shader_parameter("fade_in_end", fade_in_end)
	draw_material.set_shader_parameter("fade_out_start", fade_out_start)
	draw_material.set_shader_parameter("fade_out_end", fade_out_end)


func _update_far_cover_visibility(force_update: bool = false) -> void:
	if not _far_particles or _current_state.is_empty():
		return
	var shelter: float = 1.0 - clampf(_cover_exposure, 0.0, 1.0) if _global_weather_occlusion_enabled and cover_detection_enabled else 0.0
	var range_extension: float = maxf(sheltered_far_range_extension, 0.0) * shelter
	if not force_update and is_equal_approx(range_extension, _applied_far_cover_extension):
		return
	_applied_far_cover_extension = range_extension
	var base_far_radius: float = maxf(float(_current_state.get("far_radius", 48.0)), 1.0)
	var effective_far_radius: float = base_far_radius + range_extension
	if _far_process_material:
		_far_process_material.emission_box_extents = Vector3(
			effective_far_radius,
			0.1,
			effective_far_radius
		)
	var horizontal_travel: float = Vector2(_far_particles.position.x, _far_particles.position.z).length()
	var horizontal_extent: float = effective_far_radius + horizontal_travel + 5.0
	var lifetime_margin: float = float(_current_state.get("lifetime_margin", 0.28))
	var vertical_extent: float = _spawn_height * (1.0 + lifetime_margin) + 8.0
	_far_particles.visibility_aabb = AABB(
		Vector3(-horizontal_extent, -vertical_extent, -horizontal_extent),
		Vector3(horizontal_extent * 2.0, vertical_extent + 12.0, horizontal_extent * 2.0)
	)
	if _far_draw_material:
		var base_fade_out_start: float = float(_current_state.get("far_fade_out_start", 200.0))
		var base_fade_out_end: float = float(_current_state.get("far_fade_out_end", 240.0))
		_far_draw_material.set_shader_parameter("fade_out_start", base_fade_out_start + range_extension * 0.72)
		_far_draw_material.set_shader_parameter("fade_out_end", base_fade_out_end + range_extension)
	if _collision_heightfield and (
		_collision_heightfield.visible
		or (_photo_rain and _global_weather_occlusion_enabled and (near_collision_enabled or far_collision_enabled))
	):
		var collision_extension: float = ceilf(range_extension / COLLISION_RANGE_STEP) * COLLISION_RANGE_STEP
		if collision_extension > 0.0 and collision_extension < _collision_cover_extension and range_extension > _collision_cover_extension - COLLISION_RANGE_STEP - 2.0:
			collision_extension = _collision_cover_extension
		_collision_cover_extension = collision_extension
		var collision_radius: float = base_far_radius + _collision_cover_extension
		if not far_collision_enabled:
			collision_radius = float(_current_state.get("near_radius", 15.0))
		var required_horizontal_size: float = (collision_radius + horizontal_travel + 5.0) * 2.0
		var required_vertical_size: float = _spawn_height * 2.0 + 10.0
		var collision_size: Vector3 = Vector3(
			maxf(collision_heightfield_size.x, required_horizontal_size),
			maxf(collision_heightfield_size.y, required_vertical_size),
			maxf(collision_heightfield_size.z, required_horizontal_size)
		)
		if not _collision_heightfield.size.is_equal_approx(collision_size):
			_collision_heightfield.size = collision_size


func _update_emission() -> void:
	var intensity: float = float(_current_state.get("intensity", 0.0))
	var use_cover: bool = _global_weather_occlusion_enabled and cover_detection_enabled
	var exposure: float = _cover_exposure if use_cover else 1.0
	var dry_factor: float = 1.0 - _deep_shelter_fade if use_cover else 1.0
	var near_exposure: float = exposure if cover_suppresses_near_emission or cover_suppresses_visual_emission else 1.0
	if _exterior_visible() and not cover_suppresses_visual_emission:
		near_exposure = 1.0 if layer_reaches_exterior(float(_current_state.get("near_radius", 12.0))) else 0.0
	var far_exposure: float = exposure if cover_suppresses_visual_emission else 1.0
	var emission_ratio: float = clampf(intensity * intensity_multiplier, 0.0, 1.0)
	emission_ratio *= _global_particle_quality_multiplier
	if not rain_enabled or water_occluded():
		emission_ratio = 0.0
	_set_particle_emission(_near_particles, emission_ratio * minf(near_exposure, dry_factor))
	_set_particle_emission(_far_particles, emission_ratio * minf(far_exposure, dry_factor))


func _update_audio(delta: float) -> void:
	var intensity: float = clampf(
		float(_current_state.get("intensity", 0.0)) * intensity_multiplier,
		0.0,
		1.0
	)
	if not rain_enabled or not audio_enabled:
		intensity = 0.0
	var intensity_gain: float = float(pow(intensity, audio_intensity_exponent))
	var cover_depth: float = get_audio_cover_depth()
	var profile_volume_db: float = float(_current_state.get("audio_volume_db", -3.0))
	var pitch_scale: float = maxf(float(_current_state.get("audio_pitch_scale", 1.0)), 0.01)
	if _outdoor_audio_player:
		_outdoor_audio_player.pitch_scale = pitch_scale
	var cover_attenuation_db: float = lerpf(0.0, audio_deep_cover_attenuation_db, cover_depth)
	if cover_edge_audio_enabled and _global_weather_occlusion_enabled and cover_detection_enabled:
		cover_attenuation_db += lerpf(-12.0, -2.0, _opening_ratio) * (1.0 - _cover_exposure)
	var target_volume_db: float = _calculate_audio_target_db(
		intensity_gain,
		profile_volume_db + audio_volume_offset_db + cover_attenuation_db + underwater_gain_db * _water_mix
	)
	_update_rain_low_pass_filter(cover_depth)
	var should_play: bool = intensity_gain > 0.0001
	_update_audio_player(_outdoor_audio_player, target_volume_db, should_play, delta)


func _update_rain_low_pass_filter(cover_depth: float) -> void:
	if not _rain_low_pass_filter:
		return
	var exposed_cutoff: float = clampf(audio_exposed_cutoff_hz, 20.0, 20500.0)
	var sheltered_cutoff: float = clampf(audio_deep_cover_cutoff_hz, 20.0, 20500.0)
	var logarithmic_cutoff: float = exp(
		lerpf(log(exposed_cutoff), log(sheltered_cutoff), clampf(cover_depth, 0.0, 1.0))
	)
	var underwater: float = minf(logarithmic_cutoff, underwater_cutoff_hz)
	_rain_low_pass_filter.cutoff_hz = exp(lerpf(log(logarithmic_cutoff), log(underwater), _water_mix))


func _update_thunder(delta: float) -> void:
	_update_active_thunder_cover_mix()
	var thunder_enabled_value: Variant = _current_state.get("thunder_enabled", false)
	var profile_thunder_enabled: bool = false
	if thunder_enabled_value == true:
		profile_thunder_enabled = true
	if not profile_thunder_enabled:
		_thunder_timer = -1.0
		_thunder_was_enabled = false
		return
	if not _thunder_was_enabled:
		_thunder_was_enabled = true
		_schedule_next_thunder(true)
	_thunder_timer -= delta
	if _thunder_timer > 0.0:
		return
	if _thunder_audio_player and _thunder_audio_player.playing:
		_thunder_timer = 1.0
		return
	if audio_enabled and thunder_audio_enabled:
		_play_random_thunder()
	else:
		lightning_struck.emit()
	_schedule_next_thunder(false)


func trigger_random_thunder() -> void:
	if not audio_enabled or not thunder_audio_enabled:
		return
	_play_random_thunder()
	_schedule_next_thunder(false)


func trigger_loud_thunder() -> void:
	if not audio_enabled or not thunder_audio_enabled:
		return
	_play_thunder_from_collection(loud_thunder_streams, rumbling_thunder_streams)
	_schedule_next_thunder(false)


func trigger_rumbling_thunder() -> void:
	if not audio_enabled or not thunder_audio_enabled:
		return
	_play_thunder_from_collection(rumbling_thunder_streams, loud_thunder_streams)
	_schedule_next_thunder(false)


func _schedule_next_thunder(use_initial_delay: bool) -> void:
	var minimum_delay: float = 0.0
	var maximum_delay: float = 0.0
	if use_initial_delay:
		minimum_delay = maxf(
			minf(thunder_initial_delay_range_seconds.x, thunder_initial_delay_range_seconds.y),
			0.0
		)
		maximum_delay = maxf(
			maxf(thunder_initial_delay_range_seconds.x, thunder_initial_delay_range_seconds.y),
			minimum_delay
		)
	else:
		var profile_minimum: float = float(_current_state.get("thunder_interval_min_seconds", 12.0))
		var profile_maximum: float = float(_current_state.get("thunder_interval_max_seconds", 30.0))
		minimum_delay = maxf(minf(profile_minimum, profile_maximum), 0.1)
		maximum_delay = maxf(maxf(profile_minimum, profile_maximum), minimum_delay)
	_thunder_timer = _thunder_rng.randf_range(minimum_delay, maximum_delay)


func _play_random_thunder() -> void:
	var loud_probability: float = clampf(
		float(_current_state.get("thunder_loud_probability", 0.55)),
		0.0,
		1.0
	)
	if _thunder_rng.randf() <= loud_probability:
		_play_thunder_from_collection(loud_thunder_streams, rumbling_thunder_streams)
	else:
		_play_thunder_from_collection(rumbling_thunder_streams, loud_thunder_streams)


func _play_thunder_from_collection(
	preferred_streams: Array[AudioStream],
	fallback_streams: Array[AudioStream]
) -> void:
	lightning_struck.emit()
	if not _thunder_audio_player:
		return
	var streams: Array[AudioStream] = preferred_streams
	if streams.is_empty():
		streams = fallback_streams
	if streams.is_empty():
		return
	var stream_index: int = _thunder_rng.randi_range(0, streams.size() - 1)
	if streams.size() > 1 and streams[stream_index] == _last_thunder_stream:
		stream_index = (stream_index + _thunder_rng.randi_range(1, streams.size() - 1)) % streams.size()
	var selected_stream: AudioStream = streams[stream_index]
	if not selected_stream:
		return
	_last_thunder_stream = selected_stream
	var minimum_pitch: float = float(_current_state.get("thunder_pitch_min", 0.92))
	var maximum_pitch: float = float(_current_state.get("thunder_pitch_max", 1.06))
	var pitch_lower_bound: float = maxf(minf(minimum_pitch, maximum_pitch), 0.01)
	var pitch_upper_bound: float = maxf(maxf(minimum_pitch, maximum_pitch), pitch_lower_bound)
	_active_thunder_base_volume_db = (
		float(_current_state.get("thunder_volume_db", -1.0))
		+ thunder_volume_offset_db
	)
	_thunder_audio_player.stop()
	_thunder_audio_player.stream = selected_stream
	_thunder_audio_player.pitch_scale = _thunder_rng.randf_range(pitch_lower_bound, pitch_upper_bound)
	_update_active_thunder_cover_mix()
	_thunder_audio_player.play()
	thunder_played.emit(selected_stream)


func _update_active_thunder_cover_mix() -> void:
	if not _thunder_audio_player:
		return
	var cover_attenuation_db: float = lerpf(
		0.0,
		audio_deep_cover_attenuation_db,
		get_audio_cover_depth()
	)
	_thunder_audio_player.volume_db = _active_thunder_base_volume_db + cover_attenuation_db + underwater_gain_db * _water_mix


func _calculate_audio_target_db(gain: float, maximum_volume_db: float) -> float:
	if gain <= 0.0001:
		return audio_silence_db
	return maxf(audio_silence_db, maximum_volume_db + linear_to_db(gain))


func _update_audio_player(
	player: AudioStreamPlayer,
	target_volume_db: float,
	should_play: bool,
	delta: float
) -> void:
	if not player or not player.stream:
		return
	if should_play and not player.playing:
		player.play()
	var volume_step: float = audio_fade_speed_db_per_second * delta
	player.volume_db = move_toward(player.volume_db, target_volume_db, volume_step)
	if not should_play and player.playing and player.volume_db <= audio_silence_db + 0.1:
		player.stop()


func _set_particle_emission(particles: GPUParticles3D, emission_ratio: float) -> void:
	if not particles:
		return
	particles.amount_ratio = emission_ratio
	particles.emitting = emission_ratio > 0.001


func _sample_profile(source: RainProfile) -> Dictionary:
	if not source:
		return {
			"intensity": 0.0,
			"tint": Color(0.72, 0.82, 0.92, 0.58),
			"edge_highlight_strength": 0.65,
			"emission_strength": 0.18,
			"tip_softness": 0.16,
			"fall_speed": 32.0,
			"wind_velocity": Vector2.ZERO,
			"velocity_randomness": 0.12,
			"direction_spread_degrees": 1.8,
			"audio_volume_db": -3.0,
			"audio_pitch_scale": 1.0,
			"thunder_enabled": false,
			"thunder_interval_min_seconds": 12.0,
			"thunder_interval_max_seconds": 30.0,
			"thunder_loud_probability": 0.55,
			"thunder_volume_db": -1.0,
			"thunder_pitch_min": 0.92,
			"thunder_pitch_max": 1.06,
			"spawn_height": 30.0,
			"near_radius": 15.0,
			"far_radius": 48.0,
			"lifetime_margin": 0.28,
			"near_drop_size": Vector2(0.02, 1.25),
			"near_scale_min": 0.65,
			"near_scale_max": 1.35,
			"near_fade_out_start": 12.0,
			"near_fade_out_end": 23.0,
			"far_drop_size": Vector2(0.027, 2.0),
			"far_scale_min": 0.75,
			"far_scale_max": 1.3,
			"far_fade_in_start": 12.0,
			"far_fade_in_end": 20.0,
			"far_fade_out_start": 200.0,
			"far_fade_out_end": 240.0,
		}
	var edge_highlight_value: Variant = source.get("edge_highlight_strength")
	var sampled_edge_highlight_strength: float = 0.65
	if edge_highlight_value != null:
		sampled_edge_highlight_strength = float(edge_highlight_value)
	var emission_value: Variant = source.get("emission_strength")
	var sampled_emission_strength: float = 0.18
	if emission_value != null:
		sampled_emission_strength = float(emission_value)
	var tip_softness_value: Variant = source.get("tip_softness")
	var sampled_tip_softness: float = 0.16
	if tip_softness_value != null:
		sampled_tip_softness = float(tip_softness_value)
	var far_drop_size_value: Variant = source.get("far_drop_size")
	var sampled_far_drop_size: Vector2 = Vector2(0.027, 2.0)
	if far_drop_size_value is Vector2:
		sampled_far_drop_size = far_drop_size_value
	var audio_volume_value: Variant = source.get("audio_volume_db")
	var sampled_audio_volume_db: float = -3.0
	if audio_volume_value != null:
		sampled_audio_volume_db = float(audio_volume_value)
	var audio_pitch_value: Variant = source.get("audio_pitch_scale")
	var sampled_audio_pitch_scale: float = 1.0
	if audio_pitch_value != null:
		sampled_audio_pitch_scale = float(audio_pitch_value)
	var thunder_enabled_value: Variant = source.get("thunder_enabled")
	var sampled_thunder_enabled: bool = false
	if thunder_enabled_value == true:
		sampled_thunder_enabled = true
	var thunder_interval_min_value: Variant = source.get("thunder_interval_min_seconds")
	var sampled_thunder_interval_min: float = 12.0
	if thunder_interval_min_value != null:
		sampled_thunder_interval_min = float(thunder_interval_min_value)
	var thunder_interval_max_value: Variant = source.get("thunder_interval_max_seconds")
	var sampled_thunder_interval_max: float = 30.0
	if thunder_interval_max_value != null:
		sampled_thunder_interval_max = float(thunder_interval_max_value)
	var thunder_loud_probability_value: Variant = source.get("thunder_loud_probability")
	var sampled_thunder_loud_probability: float = 0.55
	if thunder_loud_probability_value != null:
		sampled_thunder_loud_probability = float(thunder_loud_probability_value)
	var thunder_volume_value: Variant = source.get("thunder_volume_db")
	var sampled_thunder_volume_db: float = -1.0
	if thunder_volume_value != null:
		sampled_thunder_volume_db = float(thunder_volume_value)
	var thunder_pitch_min_value: Variant = source.get("thunder_pitch_min")
	var sampled_thunder_pitch_min: float = 0.92
	if thunder_pitch_min_value != null:
		sampled_thunder_pitch_min = float(thunder_pitch_min_value)
	var thunder_pitch_max_value: Variant = source.get("thunder_pitch_max")
	var sampled_thunder_pitch_max: float = 1.06
	if thunder_pitch_max_value != null:
		sampled_thunder_pitch_max = float(thunder_pitch_max_value)
	return {
		"intensity": source.intensity,
		"tint": source.tint,
		"edge_highlight_strength": sampled_edge_highlight_strength,
		"emission_strength": sampled_emission_strength,
		"tip_softness": sampled_tip_softness,
		"fall_speed": source.fall_speed,
		"wind_velocity": source.wind_velocity,
		"velocity_randomness": source.velocity_randomness,
		"direction_spread_degrees": source.direction_spread_degrees,
		"audio_volume_db": sampled_audio_volume_db,
		"audio_pitch_scale": sampled_audio_pitch_scale,
		"thunder_enabled": sampled_thunder_enabled,
		"thunder_interval_min_seconds": sampled_thunder_interval_min,
		"thunder_interval_max_seconds": sampled_thunder_interval_max,
		"thunder_loud_probability": sampled_thunder_loud_probability,
		"thunder_volume_db": sampled_thunder_volume_db,
		"thunder_pitch_min": sampled_thunder_pitch_min,
		"thunder_pitch_max": sampled_thunder_pitch_max,
		"spawn_height": source.spawn_height,
		"near_radius": source.near_radius,
		"far_radius": source.far_radius,
		"lifetime_margin": source.lifetime_margin,
		"near_drop_size": source.near_drop_size,
		"near_scale_min": source.near_scale_min,
		"near_scale_max": source.near_scale_max,
		"near_fade_out_start": source.near_fade_out_start,
		"near_fade_out_end": source.near_fade_out_end,
		"far_drop_size": sampled_far_drop_size,
		"far_scale_min": source.far_scale_min,
		"far_scale_max": source.far_scale_max,
		"far_fade_in_start": source.far_fade_in_start,
		"far_fade_in_end": source.far_fade_in_end,
		"far_fade_out_start": source.far_fade_out_start,
		"far_fade_out_end": source.far_fade_out_end,
	}


func _blend_profile_states(from_state: Dictionary, to_state: Dictionary, weight: float) -> Dictionary:
	var result: Dictionary = {}
	var float_keys: Array[String] = [
		"intensity", "edge_highlight_strength", "emission_strength", "tip_softness",
		"fall_speed", "velocity_randomness", "direction_spread_degrees", "audio_volume_db",
		"audio_pitch_scale", "thunder_interval_min_seconds", "thunder_interval_max_seconds",
		"thunder_loud_probability", "thunder_volume_db", "thunder_pitch_min", "thunder_pitch_max",
		"spawn_height", "near_radius", "far_radius", "lifetime_margin", "near_scale_min",
		"near_scale_max", "near_fade_out_start", "near_fade_out_end", "far_scale_min",
		"far_scale_max", "far_fade_in_start", "far_fade_in_end", "far_fade_out_start",
		"far_fade_out_end"
	]
	for key: String in float_keys:
		result[key] = lerpf(float(from_state.get(key, to_state[key])), float(to_state[key]), weight)
	result["thunder_enabled"] = (
		to_state.get("thunder_enabled", false)
		if weight >= 0.5
		else from_state.get("thunder_enabled", false)
	)
	var from_tint: Color = from_state.get("tint", to_state["tint"])
	var to_tint: Color = to_state["tint"]
	result["tint"] = from_tint.lerp(to_tint, weight)
	var from_wind: Vector2 = from_state.get("wind_velocity", to_state["wind_velocity"])
	var to_wind: Vector2 = to_state["wind_velocity"]
	result["wind_velocity"] = from_wind.lerp(to_wind, weight)
	var from_near_size: Vector2 = from_state.get("near_drop_size", to_state["near_drop_size"])
	var to_near_size: Vector2 = to_state["near_drop_size"]
	result["near_drop_size"] = from_near_size.lerp(to_near_size, weight)
	var from_far_size: Vector2 = from_state.get("far_drop_size", to_state["far_drop_size"])
	var to_far_size: Vector2 = to_state["far_drop_size"]
	result["far_drop_size"] = from_far_size.lerp(to_far_size, weight)
	return result
