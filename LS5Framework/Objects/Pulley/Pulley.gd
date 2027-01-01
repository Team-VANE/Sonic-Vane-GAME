@tool
extends Node3D

const ObjectPresets = preload("res://LS5Framework/Objects/Base/ObjectPresets.gd")
const PULSE_SHADER = preload("res://LS5Framework/Objects/Pulley/PulleyPulse.gdshader")
const BLUE_TRIM = preload("res://LS5Framework/Objects/Pulley/Mesh-SA2/Pulley_sikake_11_64 - BLUE.png")
const BLUE_TEXTURE = preload("res://LS5Framework/Objects/Pulley/Mesh-SA2/Pulley_sikake_02_128 - BLUE.png")
# Imported grip offset, cable overlap and unscaled cable length.
const GRIP_OFFSET: float = 0.9983
const HANDLE_LENGTH: float = 1.72
const CABLE_LENGTH: float = 20.0

enum Motor { OFF, CONSTANT, ACCELERATE, TORQUE }
enum RotationDirection { FORWARD, REVERSE, ENTRY }
enum Motion { IDLE, WAITING, RISING, HOLDING, RETURNING, BROKEN }

const DEFAULTS = {
	"free_swing": false, "momentum_retention": 1.0, "reel_speed": 0.0,
	"motor": Motor.OFF, "rotation_direction": RotationDirection.FORWARD,
	"rotation_speed": 180.0, "rotation_acceleration": 360.0, "continuous_rotation": false,
	"moving_anchor": false, "break_time": 0.0, "break_speed": 0.0, "repair_delay": 3.0,
	"rest_length": 18.0, "minimum_length": 3.0, "retraction_speed": 24.0,
	"acceleration": 80.0, "deceleration": 0.0, "activation_delay": 0.12,
	"return_delay": 0.6, "return_speed": 12.0, "auto_release": false,
	"maximum_stretch": 0.0, "compression_distance": 0.0, "spring_strength": 100.0,
	"spring_damping": 4.0, "rebound_multiplier": 1.0,
	"swing_enabled": false, "swing_limit": 85.0, "swing_damping": 0.08,
	"swing_gravity": 1.0, "pump_strength": 36.0, "entry_multiplier": 1.0, "entry_assist": 0.75, "speed_limit": 120.0,
}
const PRESETS = {
	"Free Swing": {"swing_enabled": true, "free_swing": true, "retraction_speed": 0.0, "swing_limit": 180.0, "momentum_retention": 1.0},
	"Manual Swing": {"swing_enabled": true, "free_swing": true, "retraction_speed": 0.0, "swing_limit": 180.0, "reel_speed": 10.0, "momentum_retention": 1.0},
	"Rotor": {"swing_enabled": true, "motor": Motor.CONSTANT, "retraction_speed": 0.0, "swing_limit": 180.0, "continuous_rotation": true},
	"Spiral Launcher": {"swing_enabled": true, "motor": Motor.ACCELERATE, "swing_limit": 180.0, "retraction_speed": 7.0, "minimum_length": 6.0, "activation_delay": 0.6, "rotation_speed": 360.0, "rotation_acceleration": 120.0, "rotation_direction": RotationDirection.ENTRY, "momentum_retention": 1.0},
	"Breakaway": {"swing_enabled": true, "free_swing": true, "retraction_speed": 0.0, "break_time": 2.0},
	"Moving Swing": {"swing_enabled": true, "free_swing": true, "retraction_speed": 0.0, "moving_anchor": true},
	"Fixed": {"rest_length": 5.52, "retraction_speed": 0.0},
	"Classic Lift": {},
	"Soft Stop": {"retraction_speed": 16.0, "acceleration": 32.0, "deceleration": 24.0},
	"Auto Launch": {"rest_length": 26.0, "retraction_speed": 40.0, "acceleration": 100.0, "auto_release": true},
	"Bungee": {"maximum_stretch": 6.0, "retraction_speed": 0.0},
	"Top Bounce": {"compression_distance": 3.0},
	"Elastic Swing": {"swing_enabled": true, "maximum_stretch": 5.0, "retraction_speed": 0.0},
	"Rope Swing": {"swing_enabled": true, "retraction_speed": 0.0},
	"Loop Swing": {"swing_enabled": true, "retraction_speed": 0.0, "swing_limit": 180.0, "swing_damping": 0.02},
	"Rising Swing": {"swing_enabled": true, "retraction_speed": 10.0, "minimum_length": 7.0},
}

signal line_broken
signal retraction_started
signal reached_top
signal reset_completed

signal grabbed(player: PlayerController)
signal released(player: PlayerController, launch_velocity: Vector3)

## Applies a movement preset. Custom indicates modified settings.
@export_custom(PROPERTY_HINT_ENUM, "", PROPERTY_USAGE_EDITOR) var preset: String:
	get:
		return ObjectPresets.current(self, DEFAULTS, PRESETS)
	set(value):
		ObjectPresets.apply(self, DEFAULTS, PRESETS, value)

@export_group("Movement")
## Distance from the base origin to the resting grip.
@export_range(3.0, 200.0, 0.1, "or_greater", "suffix:m") var rest_length: float = 18.0:
	set(value):
		rest_length = maxf(3.0, value)
		if is_node_ready() and (Engine.is_editor_hint() or _motion == Motion.IDLE):
			_pose(rest_length)
## Starting and return angle from local down around local X. Swing limits apply when enabled.
@export_range(-180.0, 180.0, 0.1, "degrees") var resting_rotation: float = 0.0:
	set(value):
		resting_rotation = value
		_refresh_rest_pose()
## Free swing resting direction around local up. Zero points along local forward.
@export_range(-180.0, 180.0, 0.1, "degrees") var resting_direction: float = 0.0:
	set(value):
		resting_direction = value
		_refresh_rest_pose()
## Shortest distance from the base origin to the grip.
@export_range(3.0, 200.0, 0.1, "or_greater", "suffix:m") var minimum_length: float = 3.0
## Maximum upward line speed. Zero keeps the handle stationary.
@export_range(0.0, 100.0, 0.5, "or_greater", "suffix:m/s") var retraction_speed: float = 24.0
## Pull acceleration. Zero starts at full speed.
@export_range(0.0, 300.0, 1.0, "or_greater", "suffix:m/s²") var acceleration: float = 80.0
## Braking near the top. Zero keeps full speed until the stop.
@export_range(0.0, 300.0, 1.0, "or_greater", "suffix:m/s²") var deceleration: float = 0.0
## Time between grabbing the handle and starting the motor.
@export_range(0.0, 5.0, 0.01, "suffix:s") var activation_delay: float = 0.12
## Releases riders at the top with the final approach velocity.
@export var auto_release: bool = false
## Delay after the last rider releases before the line extends.
@export_range(0.0, 10.0, 0.05, "suffix:s") var return_delay: float = 0.6
## Extension speed of the empty handle.
@export_range(0.1, 100.0, 0.5, "or_greater", "suffix:m/s") var return_speed: float = 12.0

@export_group("Swing")
## Enables pendulum motion. Planar swings rotate about local X.
@export var swing_enabled: bool = false:
	set(value):
		swing_enabled = value
		if is_node_ready():
			_update_handle_material()
			_refresh_rest_pose()
## Allows motion in every direction. Steering follows the current camera heading. Overrides planar rotation.
@export var free_swing: bool = false:
	set(value):
		free_swing = value
		_refresh_rest_pose()
## Fraction of angular momentum conservation applied as line length changes.
@export_range(0.0, 1.0, 0.01) var momentum_retention: float = 1.0
## Manual winding speed. Slot 07 reels in and slot 06 pays out. Replaces automatic retraction.
@export_range(0.0, 60.0, 0.5, "suffix:m/s") var reel_speed: float = 0.0
## Maximum angle from local down. 180 degrees allows continuous loops.
@export_range(5.0, 180.0, 1.0, "degrees") var swing_limit: float = 85.0:
	set(value):
		swing_limit = value
		_refresh_rest_pose()
## Fractional speed decay rate while swinging.
@export_range(0.0, 3.0, 0.01) var swing_damping: float = 0.08
## Multiplier for the rider's gravity projected onto the arc.
@export_range(0.0, 4.0, 0.05) var swing_gravity: float = 1.0
## Tangential acceleration from forward and backward input throughout the arc.
@export_range(0.0, 150.0, 1.0, "suffix:m/s²") var pump_strength: float = 36.0
## Fraction of lost approach speed redirected along the swing. Fades near perpendicular catches.
@export_range(0.0, 1.0, 0.05) var entry_assist: float = 0.75
## Multiplier applied to the assisted swing speed on grab.
@export_range(0.0, 2.0, 0.05) var entry_multiplier: float = 1.0
## Maximum tangential speed along the arc.
@export_range(1.0, 300.0, 1.0, "or_greater", "suffix:m/s") var speed_limit: float = 120.0

@export_group("Jump Release")
## Seconds after releasing before new abilities can start. Steering remains available.
@export_range(0.0, 1.0, 0.01, "suffix:s") var release_action_lock: float = 0.15
## Multiplier for angular velocity carried into airborne torque on release. Zero disables transfer.
@export_range(0.0, 5.0, 0.05, "or_greater") var release_torque_multiplier: float = 4.0
## Tangential speed where jumping starts to favour the swing direction over gravity-up.
@export_range(0.0, 150.0, 1.0, "or_greater", "suffix:m/s") var directional_jump_start: float = 8.0
## Tangential speed where the jump impulse follows the arc entirely.
@export_range(1.0, 200.0, 1.0, "or_greater", "suffix:m/s") var directional_jump_full: float = 60.0

@export_group("Rotation")
## Planar motor mode. Torque adds drive to gravity and player input.
@export var motor: Motor = Motor.OFF
## Positive rotation, negative rotation or the first rider's approach direction.
@export var rotation_direction: RotationDirection = RotationDirection.FORWARD
## Target motor speed around local X.
@export_range(0.0, 1080.0, 1.0, "suffix:°/s") var rotation_speed: float = 180.0
## Rate of angular speed change for acceleration and torque modes.
@export_range(0.0, 2160.0, 1.0, "suffix:°/s²") var rotation_acceleration: float = 360.0
## Runs the planar motor while the handle is empty.
@export var continuous_rotation: bool = false

@export_group("Anchor and Breakaway")
## Tracks a moving parent for targeting, momentum and release velocity.
@export var moving_anchor: bool = false
## Seconds of continuous occupancy before the cable breaks. Zero disables the timer.
@export_range(0.0, 60.0, 0.1, "suffix:s") var break_time: float = 0.0
## Handle speed relative to its anchor that breaks the cable. Zero disables the limit.
@export_range(0.0, 300.0, 1.0, "suffix:m/s") var break_speed: float = 0.0
## Delay before a broken cable respawns. Zero keeps it broken.
@export_range(0.0, 60.0, 0.1, "suffix:s") var repair_delay: float = 3.0

@export_group("Elasticity")
## Extra line travel on an outward catch. Zero disables stretch.
@export_range(0.0, 50.0, 0.1, "or_greater", "suffix:m") var maximum_stretch: float = 0.0
## Travel reserved above the motor stop for compression. Zero disables the top spring.
@export_range(0.0, 30.0, 0.1, "suffix:m") var compression_distance: float = 0.0
## Radial restoring acceleration per metre of displacement.
@export_range(1.0, 900.0, 1.0) var spring_strength: float = 100.0
## Radial velocity damping per second. Zero sustains oscillation.
@export_range(0.0, 60.0, 0.1) var spring_damping: float = 4.0
## Speed transferred to the spring on catch or motor stop.
@export_range(0.0, 3.0, 0.05) var rebound_multiplier: float = 1.0

@export_group("Interaction")
## Surface used for footsteps on the upper face of the base.
@export var top_material: Material
## Enables contact and homing attachment.
@export var active: bool = true:
	set(value):
		active = value
		if is_node_ready() and is_inside_tree() and not Engine.is_editor_hint():
			_sync_target()
			if not active:
				_cancel_grips()
			if _motion == Motion.IDLE:
				set_physics_process(moving_anchor or _runs_empty())
## Allows a homing attack to catch the handle.
@export var homing_target_enabled: bool = true:
	set(value):
		homing_target_enabled = value
		if is_node_ready() and is_inside_tree() and not Engine.is_editor_hint():
			_sync_target()
## Maximum targeting distance. Zero uses the player range.
@export_range(0.0, 1000.0, 0.1, "suffix:m") var homing_target_max_distance: float = 0.0
## Distance from the grip to the player origin along the rotating line.
@export_range(0.0, 4.0, 0.05, "suffix:m") var hang_offset: float = 1.15
## Minimum delay before the same player can catch the handle again.
@export_range(0.0, 2.0, 0.01, "suffix:s") var regrab_delay: float = 0.35

## Contact volume and homing aim point.
@onready var _handle: Area3D = $GrabArea
## Imported handle mesh aligned with the grip.
@onready var _mesh: MeshInstance3D = $Model/PulleyHandle
## Cable mesh with its local Z axis pointing down the line.
@onready var _line: Node3D = $Model/PulleyLine
## Looping retraction motor.
@onready var _rise: AudioStreamPlayer3D = $RiseSFX
## Mechanical stop at the end of travel.
@onready var _stop: AudioStreamPlayer3D = $GrabArea/StopSFX

static var _blue_materials: Dictionary[Material, Material] = {}
static var _pulse_materials: Dictionary[bool, ShaderMaterial] = {}
static var _two_sided: Dictionary[Material, Material] = {}

var _grips: Dictionary[int, PlayerController] = {}
var _cooldowns: Dictionary[int, int] = {}

var _motion: Motion = Motion.IDLE
var _length: float = 0.0
var _motor_length: float = 0.0
var _extension: float = 0.0
var _radial_speed: float = 0.0
var _speed: float = 0.0
var _delay: float = 0.0
var _velocity: Vector3 = Vector3.ZERO
var _swing_velocity: Vector3 = Vector3.ZERO
var _anchor_spin: Vector3 = Vector3.ZERO

var _previous_anchor: Vector3 = Vector3.ZERO
var _directions: Dictionary[int, float] = {}
var _angle: float = 0.0
var _tangent_speed: float = 0.0
var _line_basis: Basis
var _mesh_basis: Basis
var _rider: PlayerController
var _free_frame: Basis = Basis.IDENTITY
var _heading: Basis = Basis.IDENTITY
var _free_velocity: Vector3 = Vector3.ZERO
var _steering_offset: Basis = Basis.IDENTITY
var _camera_heading: Vector3 = Vector3.FORWARD
var _motor_sign: float = 1.0
var _ride_time: float = 0.0
var _last_transform: Transform3D
var _anchor_velocity: Vector3 = Vector3.ZERO
var _pivot_velocity: Vector3 = Vector3.ZERO
var _pivot_acceleration: Vector3 = Vector3.ZERO
## Base collider for moving surface velocity.
var _base: StaticBody3D


func _validate_property(property: Dictionary) -> void:
	if property.name == "preset":
		ObjectPresets.configure(property, PRESETS)


func _update_handle_material() -> void:
	_update_mesh_materials($Model/PulleyBody)
	_update_mesh_materials(_mesh)


func _update_mesh_materials(instance: MeshInstance3D) -> void:
	for surface: int in instance.mesh.get_surface_count():
		var source: BaseMaterial3D = instance.mesh.surface_get_material(surface) as BaseMaterial3D
		if not source:
			continue
		if source.resource_name == "EMISSIVE":
			if not _pulse_materials.has(swing_enabled):
				var pulse: ShaderMaterial = ShaderMaterial.new()
				pulse.shader = PULSE_SHADER
				var color: Color = Color(0.04, 0.45, 1.0) if swing_enabled else Color(1.0, 0.08, 0.04)
				pulse.set_shader_parameter(&"pulse_color", color)
				_pulse_materials[swing_enabled] = pulse
			instance.set_surface_override_material(surface, _pulse_materials[swing_enabled])
			continue
		var material: BaseMaterial3D = source
		if source.resource_name in [&"material_5_4", &"material_1_3"]:
			if not _two_sided.has(source):
				material = source.duplicate() as BaseMaterial3D
				material.cull_mode = BaseMaterial3D.CULL_DISABLED
				_two_sided[source] = material
			material = _two_sided[source] as BaseMaterial3D
		if source.resource_name in [&"material_2_0", &"material_2_3", &"material_1_3"]:
			if swing_enabled and not _blue_materials.has(source):
				var blue: BaseMaterial3D = material.duplicate() as BaseMaterial3D
				blue.albedo_texture = BLUE_TEXTURE if source.resource_name == "material_2_0" else BLUE_TRIM
				_blue_materials[source] = blue
			if swing_enabled:
				material = _blue_materials[source] as BaseMaterial3D
		elif material == source:
			continue
		instance.set_surface_override_material(surface, material if material != source else null)


func _ready() -> void:
	_update_handle_material()
	set_physics_process(false)
	_mesh_basis = _mesh.basis
	_line_basis = _line.basis.orthonormalized()
	_line_basis.x *= _line.basis.x.length()
	_line_basis.y *= _line.basis.y.length()
	_set_rest_pose()
	if Engine.is_editor_hint():
		return
	_base = $Model.find_child("PulleyCol*", false, false) as StaticBody3D
	if _base and top_material:
		_base.set_meta(&"top_surface_material", top_material)
	_last_transform = global_transform
	_motor_sign = -1.0 if rotation_direction == RotationDirection.REVERSE else 1.0
	set_physics_process(moving_anchor or _runs_empty())
	process_physics_priority = -10
	_sync_target()


func _rest_angle() -> float:
	return deg_to_rad(clampf(resting_rotation, -swing_limit, swing_limit) if swing_enabled else resting_rotation)


func _refresh_rest_pose() -> void:
	if is_node_ready() and (Engine.is_editor_hint() or _motion == Motion.IDLE):
		_set_rest_pose()


func _free_rest_basis(angle: float) -> Basis:
	return Basis(Vector3.UP, deg_to_rad(resting_direction)) * Basis(Vector3.RIGHT, angle)


func _set_rest_pose() -> void:
	_angle = _rest_angle()
	_free_frame = _free_rest_basis(_angle)
	_heading = Basis.IDENTITY
	_pose(rest_length)


func _pose(length_m: float) -> void:
	if not Engine.is_editor_hint():
		_previous_anchor = _anchor()
	_length = length_m
	var rotation_basis: Basis = _free_frame * _heading if swing_enabled and free_swing else Basis(Vector3.RIGHT, _angle)
	_handle.transform = Transform3D(rotation_basis, -rotation_basis.y * _length)
	_mesh.transform = Transform3D(rotation_basis * _mesh_basis, rotation_basis.y * (GRIP_OFFSET - _length))
	var cable: Basis = _line_basis
	cable.z *= (_length - HANDLE_LENGTH) / CABLE_LENGTH
	_line.basis = rotation_basis * cable
	if not Engine.is_editor_hint() and is_in_group("HomingTarget"):
		HomingTargetManager.update_target(self)


func _anchor() -> Vector3:
	return _handle.global_position - _handle.global_basis.y.normalized() * hang_offset


func _rider_basis(direction: float) -> Basis:
	var frame: Basis = _handle.global_basis.orthonormalized()
	return Basis(frame.x * direction, frame.y, frame.z * direction)


func _runs_empty() -> bool:
	return active and continuous_rotation and swing_enabled and not free_swing and motor != Motor.OFF


func _advance_swing(delta: float) -> void:
	var input: Vector2 = Vector2.ZERO
	var gravity: Vector3 = Vector3.ZERO
	if is_instance_valid(_rider):
		gravity = _rider.get_gravity_acceleration_vector() * swing_gravity - _pivot_acceleration
		if pump_strength > 0.0 and not _rider._action_input_locked():
			input = _rider.get_pulley_input()
	if free_swing:
		_advance_free_swing(delta, input, gravity)
		return
	var tangent: Vector3 = -_handle.global_basis.z
	var radius: float = _length * tangent.length()
	var target: float = deg_to_rad(rotation_speed) * radius * _motor_sign
	var change: float = deg_to_rad(rotation_acceleration) * radius * delta
	if motor == Motor.CONSTANT:
		_tangent_speed = target
	elif motor == Motor.ACCELERATE:
		_tangent_speed = move_toward(_tangent_speed, target, change)
	else:
		var drive: float = gravity.dot(tangent.normalized())
		if _rider:
			drive += input.y * _directions[_rider.get_instance_id()] * pump_strength
		_tangent_speed = (_tangent_speed + drive * delta) * exp(-swing_damping * delta)
		if motor == Motor.TORQUE:
			_tangent_speed = move_toward(_tangent_speed, target, change)
	_tangent_speed = clampf(_tangent_speed, -speed_limit, speed_limit)
	_angle += _tangent_speed * delta / radius
	if swing_limit >= 180.0:
		_angle = wrapf(_angle, -PI, PI)
	elif absf(_angle) >= deg_to_rad(swing_limit):
		_angle = clampf(_angle, -deg_to_rad(swing_limit), deg_to_rad(swing_limit))
		_tangent_speed = 0.0


func _camera_axes(player: PlayerController) -> Basis:
	var up: Vector3 = player.get_gravity_up()
	if is_instance_valid(player.camera_rig) and player.camera_rig.has_method("get_yaw_forward"):
		_camera_heading = player._get_camera_forward_world_up(up)
	elif is_instance_valid(player.camera):
		var view: Basis = player.camera.global_basis
		_camera_heading = (-view.z).slide(up)
		if _camera_heading.length_squared() < 0.0001:
			_camera_heading = up.cross(view.x)
	var forward: Vector3 = _camera_heading.slide(up)
	if forward.length_squared() < 0.0001:
		forward = up.cross(Vector3.RIGHT if absf(up.x) < 0.9 else Vector3.BACK)
	return global_basis.orthonormalized().transposed() * Basis.looking_at(forward, up)


func _steering_axes(camera_axes: Basis) -> Basis:
	# Align gravity-up to the cable without inheriting twist from earlier orbits.
	var alignment: float = camera_axes.y.dot(_free_frame.y)
	var tilt: Basis
	if alignment < -0.8:
		var carried: Basis = _free_frame * _steering_offset
		var carried_up: Vector3 = carried * camera_axes.y
		if not carried_up.is_equal_approx(_free_frame.y):
			carried = Basis(Quaternion(carried_up.normalized(), _free_frame.y)) * carried
		if alignment <= -0.98:
			_steering_offset = (_free_frame.transposed() * carried).orthonormalized()
			return carried * camera_axes
		tilt = Basis(Quaternion(camera_axes.y, _free_frame.y))
		# Transport through the inverted pole where the shortest arc is ambiguous.
		var twist: float = (carried * camera_axes.x).signed_angle_to(tilt * camera_axes.x, _free_frame.y)
		tilt = Basis(_free_frame.y, twist * smoothstep(-0.98, -0.8, alignment)) * carried
	else:
		tilt = Basis(Quaternion(camera_axes.y, _free_frame.y))
	_steering_offset = (_free_frame.transposed() * tilt).orthonormalized()
	return tilt * camera_axes


func _advance_free_swing(delta: float, input: Vector2, gravity: Vector3) -> void:
	# Transport the tangent frame along the sphere without twisting at the poles.
	var local_gravity: Vector3 = global_basis.orthonormalized().transposed() * gravity
	var axes: Basis = _steering_axes(_camera_axes(_rider))
	var drive: Vector3 = axes * Vector3(input.x, 0.0, -input.y)
	var acceleration_local: Vector3 = local_gravity.slide(_free_frame.y) + drive * pump_strength
	_free_velocity = ((_free_velocity + acceleration_local * delta) * exp(-swing_damping * delta)).limit_length(speed_limit)
	var speed: float = _free_velocity.length()
	if speed < 0.0001:
		_free_velocity = Vector3.ZERO
		return
	var axis: Vector3 = _free_velocity.cross(_free_frame.y).normalized()
	var radius: float = _length * (global_basis * _free_velocity.normalized()).length()
	var step: Basis = Basis(axis, speed * delta / radius)
	_free_frame = (step * _free_frame).orthonormalized()
	_free_velocity = (step * _free_velocity).slide(_free_frame.y)
	if swing_limit >= 180.0:
		return
	var limit: float = deg_to_rad(swing_limit)
	var tilt: float = Vector3.UP.angle_to(_free_frame.y)
	if tilt > limit:
		var rim: Vector3 = Vector3.UP.cross(_free_frame.y).normalized()
		if rim.is_zero_approx():
			rim = axis
		_free_frame = (Basis(rim, limit - tilt) * _free_frame).orthonormalized()
		_free_velocity = _free_velocity.project(rim)


func _advance_reel(delta: float) -> void:
	var command: float = 0.0
	if not _rider._action_input_locked():
		command = float(SettingsManager.is_gameplay_action_pressed(&"ability_slot_07")) - float(SettingsManager.is_gameplay_action_pressed(&"ability_slot_06"))
	var length_before: float = _motor_length
	_motor_length = clampf(_motor_length - command * reel_speed * delta, _stop_length(), rest_length)
	_speed = (length_before - _motor_length) / delta
	if _speed and not _rise.playing:
		_rise.play()
	elif not _speed and _rise.playing:
		_rise.stop()
		_stop.play()


func _track_anchor(delta: float) -> void:
	var current: Transform3D = global_transform
	_anchor_spin = Vector3.ZERO
	if current.basis != _last_transform.basis and not _grips.is_empty():
		var turn: Quaternion = (current.basis.orthonormalized() * _last_transform.basis.orthonormalized().transposed()).get_rotation_quaternion()
		if turn.w < 0.0:
			turn = -turn
		var axis: Vector3 = Vector3(turn.x, turn.y, turn.z)
		_anchor_spin = axis.normalized() * (2.0 * atan2(axis.length(), turn.w) / delta)
	_anchor_velocity = (current * _handle.position - _last_transform * _handle.position) / delta
	var velocity: Vector3 = (current.origin - _last_transform.origin) / delta
	_pivot_acceleration = (velocity - _pivot_velocity) / delta
	_pivot_velocity = velocity
	if _base:
		_base.constant_linear_velocity = velocity
	if current != _last_transform and is_in_group("HomingTarget"):
		if (_motion == Motion.IDLE or _motion == Motion.RETURNING and _delay > 0.0) and not _runs_empty():
			HomingTargetManager.update_target(self)
	_last_transform = current


func _stop_length() -> float:
	return minf(rest_length, maxf(3.0, minimum_length) + compression_distance)


func _advance_spring(delta: float) -> void:
	# Positive displacement extends the cable beyond the motor position.
	var lower: float = minf(0.0, maxf(3.0, minimum_length) - _motor_length)
	var upper: float = minf(rest_length + maximum_stretch - _motor_length, maxf(maximum_stretch, compression_distance))
	var steps: int = maxi(1, ceili(delta * 120.0))
	var step: float = delta / steps
	for i in steps:
		_radial_speed = (_radial_speed - spring_strength * _extension * step) / (1.0 + spring_damping * step)
		_extension += _radial_speed * step
		if _extension < lower:
			_extension = lower
			_radial_speed = maxf(0.0, _radial_speed)
		elif _extension > upper:
			_extension = upper
			_radial_speed = minf(0.0, _radial_speed)
	if absf(_extension) < 0.001 and absf(_radial_speed) < 0.01:
		_extension = 0.0
		_radial_speed = 0.0


func _advance_motor(delta: float) -> bool:
	var remaining: float = maxf(0.0, _motor_length - _stop_length())
	var limit: float = retraction_speed
	if deceleration > 0.0:
		limit = minf(limit, sqrt(2.0 * deceleration * remaining))
	_speed = minf(limit, _speed + acceleration * delta) if acceleration > 0.0 else limit
	var travel: float = minf(remaining, _speed * delta)
	_motor_length -= travel
	if travel < remaining:
		return false
	_motion = Motion.HOLDING
	_rise.stop()
	_stop.play()
	if not auto_release:
		if compression_distance > 0.0:
			_radial_speed -= _speed * rebound_multiplier
		_speed = 0.0
	return true


func _reset_idle() -> void:
	_motion = Motion.IDLE
	_tangent_speed = 0.0
	_free_velocity = Vector3.ZERO
	_set_rest_pose()
	set_physics_process(moving_anchor or _runs_empty())
	reset_completed.emit()


func _return_handle(delta: float) -> void:
	var step: float = return_speed * delta / _length
	var target: float = _rest_angle()
	var aligned: bool = false
	if _runs_empty():
		_advance_swing(delta)
	elif swing_enabled and free_swing:
		var rotation: Basis = _free_frame * _heading
		var rest: Basis = _free_rest_basis(target)
		var distance: float = rotation.get_rotation_quaternion().angle_to(rest.get_rotation_quaternion())
		aligned = distance <= step
		_free_frame = rest if aligned else rotation.slerp(rest, step / distance)
		_heading = Basis.IDENTITY
	else:
		var remaining: float = angle_difference(_angle, target) if swing_limit >= 180.0 else target - _angle
		aligned = absf(remaining) <= step
		_angle = target if aligned else _angle + signf(remaining) * step
	_pose(move_toward(_length, rest_length, return_speed * delta))
	if _length == rest_length and _runs_empty():
		_motion = Motion.IDLE
		reset_completed.emit()
	elif _length == rest_length and aligned:
		_reset_idle()


func _break_line() -> void:
	_motion = Motion.BROKEN
	_delay = repair_delay
	_rise.stop()
	_stop.play()
	_mesh.hide()
	_line.hide()
	_sync_target(false)
	set_physics_process(repair_delay > 0.0 or moving_anchor)
	line_broken.emit()


func _physics_process(delta: float) -> void:
	if moving_anchor:
		_track_anchor(delta)
	_delay = maxf(0.0, _delay - delta)
	if _motion == Motion.BROKEN:
		if repair_delay > 0.0 and not _delay:
			_mesh.show()
			_line.show()
			_reset_idle()
			_sync_target()
		return
	if _motion == Motion.IDLE:
		if _runs_empty():
			_advance_swing(delta)
			_pose(_length)
		return
	if _motion == Motion.RETURNING:
		if not _delay:
			_return_handle(delta)
		elif _runs_empty():
			_advance_swing(delta)
			_pose(_length)
		return
	if _motion == Motion.WAITING and not _delay:
		_motion = Motion.RISING
		_rise.play()
		retraction_started.emit()
		if _motion != Motion.RISING:
			return
	if not is_instance_valid(_rider):
		return
	_ride_time += delta
	if reel_speed > 0.0:
		_advance_reel(delta)
	var arrived: bool = _motion == Motion.RISING and _advance_motor(delta)
	if _extension or _radial_speed:
		var compression_started: bool = arrived and compression_distance > 0.0 and not auto_release
		_advance_spring(0.0 if compression_started else delta)
	var next_length: float = _motor_length + _extension
	if swing_enabled:
		if momentum_retention and next_length != _length:
			var factor: float = pow(_length / next_length, momentum_retention)
			_free_velocity *= factor
			_tangent_speed *= factor
		_length = next_length
		_advance_swing(delta)
	_pose(next_length)
	var frame: Basis = _handle.global_basis
	_swing_velocity = global_basis.orthonormalized() * _free_velocity if free_swing else -frame.z.normalized() * _tangent_speed
	var relative: Vector3 = frame.y * (_speed - _radial_speed) + _swing_velocity
	_velocity = _anchor_velocity + relative
	if (break_time > 0.0 and _ride_time >= break_time) or (break_speed > 0.0 and relative.length_squared() >= break_speed * break_speed):
		_break_line()
		return
	if _motion == Motion.HOLDING and not swing_enabled and not _extension and not _radial_speed:
		set_physics_process(moving_anchor or reel_speed > 0.0 or break_time > 0.0)
	if arrived:
		reached_top.emit()


func _exit_tree() -> void:
	if Engine.is_editor_hint():
		return
	_sync_target(false)
	_cancel_grips()


func _sync_target(enabled: bool = true) -> void:
	var manager: Node = get_node_or_null("/root/HomingTargetManager")
	if enabled and active and homing_target_enabled and _motion != Motion.BROKEN:
		if not is_in_group("HomingTarget"):
			add_to_group("HomingTarget")
			if manager:
				manager.register(self)
	elif is_in_group("HomingTarget"):
		remove_from_group("HomingTarget")
		if manager:
			manager.unregister(self)


func get_homing_manager_positions(_cell_size: float) -> Array:
	return [_handle.global_position]


func get_homing_target_position(_origin: Vector3) -> Vector3:
	return _handle.global_position


func is_prop_target_available(player: Node, _homing: bool) -> bool:
	var id: int = player.get_instance_id()
	return active and _motion != Motion.BROKEN and homing_target_enabled and not _grips.has(id) and Time.get_ticks_msec() >= _cooldowns.get(id, 0)


func on_homing_hit(player: Node, _jump_held: bool) -> bool:
	return homing_target_enabled and _try_attach_player(player as PlayerController)


func _on_body_entered(body: Node3D) -> void:
	_try_attach_player(body as PlayerController)


func _entry_speed(incoming: Vector3, projected_speed: float) -> float:
	var available: float = incoming.length()
	if not available or not projected_speed:
		return 0.0
	# Reserve outward velocity for the spring before redirecting off-axis speed.
	if maximum_stretch > 0.0:
		var outward: Vector3 = -_handle.global_basis.y.normalized()
		if incoming.dot(outward) > 0.0:
			available = incoming.slide(outward).length()
	if not available:
		return 0.0
	var weight: float = entry_assist * smoothstep(0.0, 0.35, projected_speed / available)
	return minf(speed_limit, lerpf(projected_speed, available, weight) * entry_multiplier)


func _try_attach_player(player: PlayerController) -> bool:
	if Engine.is_editor_hint() or not active or not player or _motion == Motion.BROKEN:
		return false
	var id: int = player.get_instance_id()
	if _grips.has(id):
		return true
	if Time.get_ticks_msec() < _cooldowns.get(id, 0):
		return false
	var incoming: Vector3 = player.velocity - _anchor_velocity
	var tangent: Vector3 = -_handle.global_basis.z.normalized()
	var facing: Vector3 = -player.model_root.global_basis.z.normalized()
	var alignment: float = facing.dot(tangent)
	var approach: float = incoming.dot(tangent)
	if absf(alignment) < 0.1:
		alignment = approach if absf(approach) >= 0.1 else 0.0
	var direction: float = -1.0 if alignment < 0.0 else 1.0
	if swing_enabled and free_swing and _grips.is_empty():
		_camera_heading = player._get_camera_forward_world_up(player.get_gravity_up())
	if not player.begin_pulley_grip(self, _anchor(), _rider_basis(direction)):
		return false
	_directions[id] = direction
	_grips[id] = player
	player.tree_exiting.connect(_on_rider_exiting.bind(player), CONNECT_ONE_SHOT)
	if _grips.size() == 1:
		_previous_anchor = _anchor()
		_rider = player
		_ride_time = 0.0
		if rotation_direction == RotationDirection.ENTRY:
			_motor_sign = signf(approach) if absf(approach) >= 0.1 else direction
		if swing_enabled and free_swing:
			var inverse: Basis = global_basis.orthonormalized().transposed()
			_steering_offset = Basis.IDENTITY
			var axes: Basis = _steering_axes(_camera_axes(player))
			var projected: Vector3 = (inverse * incoming).slide(_free_frame.y)
			_free_velocity = projected.normalized() * _entry_speed(incoming, projected.length())
			var heading: Vector3 = (_free_frame.transposed() * inverse * facing).slide(Vector3.UP)
			if heading.length_squared() <= 0.01:
				heading = _free_frame.transposed() * _free_velocity
			_heading = Basis.looking_at(heading, Vector3.UP) if heading.length_squared() > 0.01 else _free_frame.transposed() * axes
			_directions[id] = 1.0
			_pose(_length)
			player.set_vault_bar_pose(self, _anchor(), _rider_basis(1.0))
			_velocity = global_basis.orthonormalized() * _free_velocity
		elif swing_enabled:
			if not _runs_empty():
				var projected: float = incoming.dot(tangent)
				_tangent_speed = signf(projected) * _entry_speed(incoming, absf(projected))
			_velocity = tangent * _tangent_speed
		_swing_velocity = _velocity
		_motor_length = minf(_length, rest_length)
		_extension = _length - _motor_length
		if maximum_stretch > 0.0:
			var radial: Vector3 = -_handle.global_basis.y
			_radial_speed = maxf(0.0, incoming.dot(radial) / radial.length_squared()) * rebound_multiplier
			_velocity += radial * _radial_speed
		_velocity += _anchor_velocity
		if not reel_speed and retraction_speed > 0.0 and _motor_length > _stop_length():
			_motion = Motion.WAITING
			_delay = activation_delay
			set_physics_process(true)
		else:
			_motion = Motion.HOLDING
			set_physics_process(swing_enabled or _extension or _radial_speed or moving_anchor or reel_speed or break_time or break_speed)
			_stop.play()
	grabbed.emit(player)
	return true


func _jump_axis(player: PlayerController) -> Vector3:
	var up: Vector3 = player.get_gravity_up()
	var speed: float = _swing_velocity.length()
	if speed <= directional_jump_start:
		return up
	var full: float = maxf(directional_jump_full, directional_jump_start + 0.01)
	var weight: float = smoothstep(directional_jump_start, full, speed)
	# Blend impulse components without normalizing opposing vectors on the downswing.
	return up.lerp(_swing_velocity / speed, weight)


func _release_spin() -> Vector3:
	var spin: Vector3 = _anchor_spin if moving_anchor else Vector3.ZERO
	if swing_enabled:
		var radius: Vector3 = _handle.global_position - global_position
		spin += radius.cross(_swing_velocity) / maxf(radius.length_squared(), 0.0001)
	return spin * release_torque_multiplier


func update_vault_bar_player(player: PlayerController, _delta: float) -> void:
	var anchor: Vector3 = _anchor()
	var outside_grip: bool = player.global_position.distance_squared_to(anchor) > 4.0
	if player._hurt_active or (outside_grip and player.global_position.distance_squared_to(_previous_anchor) > 4.0):
		var motion: Vector3 = player.velocity
		player.cancel_vault_bar(self)
		player.velocity = motion
		return
	player.set_vault_bar_pose(self, anchor, _rider_basis(_directions[player.get_instance_id()]))
	var launch: bool = _motion == Motion.BROKEN or (auto_release and not reel_speed and _motion == Motion.HOLDING and _speed > 0.0)
	var input_allowed: bool = not player._action_input_locked() and not player.race_in_countdown
	var jump: bool = input_allowed and SettingsManager.is_gameplay_action_just_pressed(player.get_ability_input_slot(&"jump", &"ability_slot_01"))
	var drop: bool = input_allowed and SettingsManager.is_gameplay_action_just_pressed(player.get_ability_input_slot(&"roll", &"ability_slot_04"))
	if jump or drop or launch:
		player.release_pulley_grip(self, _velocity, jump, _jump_axis(player) if jump else Vector3.ZERO, release_action_lock, _release_spin())
		released.emit(player, player.velocity)


func _on_rider_exiting(player: PlayerController) -> void:
	player.cancel_vault_bar(self)


func on_vault_bar_player_cancelled(player: PlayerController) -> void:
	var cleanup: Callable = _on_rider_exiting.bind(player)
	if player.tree_exiting.is_connected(cleanup):
		player.tree_exiting.disconnect(cleanup)
	var id: int = player.get_instance_id()
	_grips.erase(id)
	_directions.erase(id)
	if _rider == player:
		_rider = null if _grips.is_empty() else _grips.values().front()
	if _grips.is_empty():
		if not _runs_empty():
			_tangent_speed = 0.0
		_free_velocity = Vector3.ZERO
		_extension = 0.0
		_radial_speed = 0.0
		_rise.stop()
		_speed = 0.0
		_velocity = Vector3.ZERO
		_swing_velocity = Vector3.ZERO
		if _motion != Motion.BROKEN:
			_motion = Motion.RETURNING
			_delay = return_delay
			set_physics_process(true)
	_cooldowns[id] = Time.get_ticks_msec() + roundi(regrab_delay * 1000.0)


func _cancel_grips() -> void:
	for player in _grips.values():
		if is_instance_valid(player):
			player.cancel_vault_bar(self)
	_grips.clear()
