extends Node3D

const CAPACITIES: Array[int] = [2400, 5200, 6400]
const MOTION = preload("SnowMotion.gdshader")
const DRAW = preload("SnowDraw.gdshader")

const Profile = preload("SnowProfile.gd")
const WIND_LOOP = preload("res://LS5Framework/Sounds/General/Movement_Wind_Loop.ogg")

var intensity: float = 0.0
var wind: Vector2 = Vector2.ZERO
var fall_speed: float = 2.2
var _gust: float = 0.0
var _gain: float = 0.0
var _wind_exposure: float = 1.0
var _phase: float = 0.0
var _from := Profile.new()
var _target: Profile
var _duration: float = 0.0
var _elapsed: float = 0.0
## Local wind ambience attenuated by shelter exposure.
var _audio := AudioStreamPlayer.new()
var _layers: Array[GPUParticles3D] = []
var _quality: float = 0.0
var _previous: Vector3
var _lead: Vector3 = Vector3.ZERO


func _ready() -> void:
	_audio.stream = WIND_LOOP
	add_child(_audio)


func is_transitioning() -> bool:
	return _duration > _elapsed


func snapshot() -> PackedFloat32Array:
	if not is_transitioning():
		return PackedFloat32Array()
	return PackedFloat32Array([_duration, _elapsed, _from.intensity, _from.wind.x, _from.wind.y,
		_from.fall_speed, _from.gust_strength, _from.wind_gain, _phase])


func restore_transition(state: PackedFloat32Array, target: Profile) -> void:
	_target = target
	_duration = state[0]
	_elapsed = state[1]
	_from.intensity = state[2]
	_from.wind = Vector2(state[3], state[4])
	_from.fall_speed = state[5]
	_from.gust_strength = state[6]
	_from.wind_gain = state[7]
	_phase = state[8]
	advance_transition(0.0)


func advance_transition(delta: float) -> void:
	if _duration <= 0.0:
		return
	_elapsed = minf(_elapsed + delta, _duration)
	blend(smoothstep(0.0, _duration, _elapsed))
	if _elapsed >= _duration:
		_duration = 0.0


func begin_transition(target: Profile, duration: float = 0.0) -> void:
	_duration = duration if target or intensity > 0.0 else 0.0
	_elapsed = 0.0
	_from.intensity = intensity
	_from.wind = wind if intensity > 0.0 or not target else target.wind
	_from.fall_speed = fall_speed if intensity > 0.0 or not target else target.fall_speed
	_from.gust_strength = _gust
	_from.wind_gain = _gain
	_target = target


func blend(weight: float) -> void:
	intensity = lerpf(_from.intensity, _target.intensity if _target else 0.0, weight)
	_gain = lerpf(_from.wind_gain, _target.wind_gain if _target else 0.0, weight)
	if _target:
		wind = _from.wind.lerp(_target.wind, weight)
		fall_speed = lerpf(_from.fall_speed, _target.fall_speed, weight)
		_gust = lerpf(_from.gust_strength, _target.gust_strength, weight)
	if intensity <= 0.0:
		suspend()


func suspend() -> void:
	visible = false
	_audio.stop()


func update_wind(delta: float, exposure: float, enabled: bool, bus: StringName) -> void:
	_phase = fmod(_phase + delta, TAU * 10.0)
	_wind_exposure = move_toward(_wind_exposure, exposure, delta * 3.5)
	var gain: float = _gain * _wind_exposure * (1.0 + _gust * sin(_phase))
	if not enabled or gain <= 0.001 or intensity <= 0.0:
		_audio.stop()
		return
	if _audio.bus != bus:
		_audio.bus = bus
	_audio.volume_linear = gain
	if not _audio.playing:
		_audio.play()


func cover_direction() -> Vector3:
	# Limit the wind shadow cast by roofs in strong crosswinds.
	var probe: Vector2 = wind.limit_length(fall_speed * 0.5)
	return Vector3(probe.x, -fall_speed, probe.y).normalized()


func _add_layer(radius: float, inner: float, size: float, quality: float) -> void:
	var particles := GPUParticles3D.new()
	particles.amount = maxi(1, roundi(CAPACITIES[_layers.size()] * quality))
	particles.lifetime = 600.0
	particles.explosiveness = 1.0
	particles.fixed_fps = 0
	particles.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	particles.local_coords = false
	particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	particles.visibility_aabb = AABB(-Vector3.ONE * radius, Vector3.ONE * radius * 2.0)
	var motion := ShaderMaterial.new()
	motion.shader = MOTION
	motion.set_shader_parameter("radius", radius)
	particles.process_material = motion
	var draw := ShaderMaterial.new()
	draw.shader = DRAW
	draw.set_shader_parameter("radius", radius)
	draw.set_shader_parameter("inner", inner)
	draw.set_shader_parameter("size", size)
	var quad := QuadMesh.new()
	quad.material = draw
	particles.draw_pass_1 = quad
	add_child(particles)
	_layers.append(particles)


func advance(camera: Camera3D, delta: float, quality: float, exposure: float, light: float, occlusion: bool, shelter: PrecipitationController, photo: bool = false) -> void:
	var was_visible: bool = visible and not _layers.is_empty()
	var density: float = intensity * exposure
	visible = is_instance_valid(camera) and quality > 0.0 and density > 0.001 and not shelter.water_occluded()
	if not visible:
		return
	var origin: Vector3 = camera.global_position
	if not _layers:
		top_level = true
		_previous = origin
		_add_layer(12.0, 0.6, 0.055, quality)
		_add_layer(30.0, 8.6, 0.11, quality)
		_add_layer(48.0, 21.6, 0.18, quality)
		_quality = quality
	var resized: bool = not is_equal_approx(_quality, quality)
	if resized:
		_quality = quality
		for index: int in range(_layers.size()):
			_layers[index].amount = maxi(1, roundi(CAPACITIES[index] * quality))
	var travel: Vector3 = origin - _previous
	var prefill: bool = delta == 0.0 and (not was_visible or resized or not travel.is_zero_approx())
	_previous = origin
	var velocity: Vector3 = travel / maxf(delta, 0.001)
	_lead = Vector3.ZERO if delta == 0.0 else _lead.lerp((velocity * 0.05).limit_length(0.65), minf(delta * 10.0, 1.0))
	global_transform = Transform3D(Basis.IDENTITY, origin + _lead)
	if prefill or travel.length_squared() > 144.0:
		reset_physics_interpolation()
	var gust: float = 1.0 + _gust * sin(_phase)
	var drift: Vector3 = Vector3(wind.x * gust, -fall_speed, wind.y * gust)
	for particles: GPUParticles3D in _layers:
		var motion := particles.process_material as ShaderMaterial
		motion.set_shader_parameter("volume_center", global_position)
		motion.set_shader_parameter("drift", drift)
		motion.set_shader_parameter("occlusion", occlusion)
		var draw := particles.draw_pass_1.material as ShaderMaterial
		if shelter:
			shelter.apply_shelter_mask(draw, not photo)
			particles.visible = photo or shelter.layer_reaches_exterior(float(draw.get_shader_parameter("radius")))
		draw.set_shader_parameter("brightness", light)
		draw.set_shader_parameter("density", density)
		if prefill:
			particles.force_update_transform()
			particles.request_particles_process(1.0 / 60.0)
