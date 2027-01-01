@tool
extends Area3D

enum Aim { GRAVITY_UP, LOCAL_DIRECTION, RICOCHET }
enum EntrySpace { WORLD, LOCAL }

const HomingPoint = preload("res://LS5Framework/Objects/Homing/HomingTarget.gd")

const ENTRY_AXES: Array[Vector3] = [Vector3.RIGHT, Vector3.LEFT, Vector3.UP, Vector3.DOWN, Vector3.BACK, Vector3.FORWARD]
const ENTRY_LABELS: Array[String] = ["+X", "-X", "+Y", "-Y", "+Z", "-Z"]

@export_group("Tightrope")
## Accepts new impacts when enabled.
@export var active: bool = true:
	set(value):
		active = value
		_sync_targets()
## Distance between the two anchors along local X.
@export_range(2.0, 100.0, 0.5, "or_greater") var span: float = 16.0:
	set(value):
		span = value
		if is_node_ready():
			_layout()
			_rebuild_targets()
## Trigger thickness across local Y and Z. Wider volumes catch faster crossings.
@export_range(0.2, 10.0, 0.1) var catch_width: float = 3.5:
	set(value):
		catch_width = value
		if is_node_ready():
			_layout()
## Minimum approach speed across the band, or total entry speed with direction filtering enabled.
@export_range(0.0, 100.0, 0.5) var minimum_entry_speed: float = 4.0
## Seconds before this band can accept a new impact after release.
@export_range(0.0, 2.0, 0.01) var rehit_cooldown: float = 0.25

@export_group("Homing")
## Enables homing attacks on the centre and paired points along the band.
@export var homing_enabled: bool = true:
	set(value):
		homing_enabled = value
		_rebuild_targets()
## Minimum local distance between targets. Outer points stay half a spacing from the anchors.
@export_range(1.0, 50.0, 0.5) var target_spacing: float = 5.0:
	set(value):
		target_spacing = maxf(value, 1.0)
		_rebuild_targets()

@export_group("Entry Directions")
## Filters incoming travel by its strongest velocity component. Allows end-on impacts along the band.
@export var filter_entry: bool = false:
	set(value):
		filter_entry = value
		_refresh_entry_preview()
## World uses level axes. Local follows the rotation of the band.
@export var entry_space: EntrySpace = EntrySpace.WORLD:
	set(value):
		entry_space = value
		_refresh_entry_preview()
## Allowed travel directions. Positive X approaches from the negative X side.
@export_flags("+X", "-X", "+Y", "-Y", "+Z", "-Z") var allowed_directions: int = 63:
	set(value):
		allowed_directions = value
		_refresh_entry_preview()
## Shows green incoming arrows and red stop bars for filtered directions in the editor.
@export var show_entry_preview: bool = true:
	set(value):
		show_entry_preview = value
		_refresh_entry_preview()

@export_group("Elasticity")
## Movement seconds from impact to release.
@export_range(0.05, 1.5, 0.01) var wind_up: float = 0.32
## Band deflection at low entry speed, in local units.
@export_range(0.1, 10.0, 0.1) var minimum_stretch: float = 1.5
## Band deflection at the character's run top speed.
@export_range(0.1, 30.0, 0.1) var maximum_stretch: float = 6.0
## Seconds of residual vibration after release.
@export_range(0.0, 1.0, 0.01) var settle_time: float = 0.32

@export_group("Launch")
## Gravity Up follows the player's gravity. Ricochet reverses travel across the band and preserves travel along it.
@export var aim: Aim = Aim.GRAVITY_UP
## Local launch vector in Local Direction mode. A zero vector falls back to gravity up.
@export var local_direction: Vector3 = Vector3.UP
## Minimum outward speed in movement units per second.
@export_range(1.0, 250.0, 1.0, "or_greater") var minimum_launch_speed: float = 65.0
## Outgoing share of entry speed. One mirrors speed and values above one amplify it.
@export_range(0.0, 3.0, 0.05) var mirror_ratio: float = 1.0
## Additional outward speed after applying the minimum and mirror ratio.
@export_range(0.0, 100.0, 0.5) var extra_speed: float = 8.0
## Launch speed ceiling. Zero uses only the character's maximum speed.
@export_range(0.0, 500.0, 1.0) var launch_speed_cap: float = 180.0
## Seconds of movement and action lock after release.
@export_range(0.0, 1.0, 0.01) var release_lock: float = 0.1
## Seconds before airborne speed damping resumes.
@export_range(0.0, 2.0, 0.01) var damping_grace: float = 0.35

@export_group("Perfect Release")
## Accepts a Jump press at any point between contact and launch.
@export var perfect_release_enabled: bool = true
## Fraction of launch speed added on success, subject to rope and character speed limits.
@export_range(0.0, 1.0, 0.01) var perfect_speed_bonus: float = 0.18

## Detection volume spanning the two anchors.
@onready var _trigger: CollisionShape3D = $Trigger
## Primitive anchor at the negative end of the span.
@onready var _left: Node3D = $Left
## Primitive anchor at the positive end of the span.
@onready var _right: Node3D = $Right
## Band segment from the left anchor to the contact point.
@onready var _a: MeshInstance3D = $BandA
## Band segment from the contact point to the right anchor.
@onready var _b: MeshInstance3D = $BandB
## Spatial stretch sound at the impact point.
@onready var _tension: AudioStreamPlayer3D = $Tension
## Spatial snap sound at release.
@onready var _launch: AudioStreamPlayer3D = $Launch
## Player currently stretching the band.
var _rider: PlayerController
## Temporary spring trajectory owned by the current bounce.
var _path: Path3D
var _winding: bool = false
## Runtime lock-on points along the relaxed band.
var _targets: Array[HomingPoint] = []
var _perfect: bool = false
var _contact: Vector3 = Vector3.ZERO
var _outward: Vector3 = Vector3.UP
var _speed: float = 0.0
var _cooldown: float = 0.0
var _settle: float = 0.0
## Unsaved editor guides for the six incoming travel directions.
var _entry_preview: Node3D


func _ready() -> void:
	set_physics_process(false)
	_layout()
	if Engine.is_editor_hint():
		set_notify_transform(true)
	else:
		body_entered.connect(_on_body_entered)
		_rebuild_targets()


func _rebuild_targets() -> void:
	if Engine.is_editor_hint() or not is_node_ready():
		return
	for point: HomingPoint in _targets:
		point.enabled = false
		point.queue_free()
	_targets.clear()
	if not homing_enabled:
		return
	var pairs: int = maxi(0, floori((span / target_spacing - 1.0) * 0.5))
	var step: float = span / (2 * pairs + 1)
	for index: int in range(-pairs, pairs + 1):
		var point: HomingPoint = HomingPoint.new()
		point.position.x = index * step
		point.pass_through = true
		point.attack_magnetism_enabled = false
		point.thrown_object_targeting_enabled = false
		point.collision_layer = 0
		point.collision_mask = 0
		point.monitoring = false
		add_child(point)
		point.set_physics_process(false)
		_targets.append(point)
	_sync_targets()


func _sync_targets() -> void:
	for point: HomingPoint in _targets:
		point.enabled = active and not _winding and _cooldown <= 0.0


func _layout() -> void:
	_left.position = Vector3.LEFT * span * 0.5
	_right.position = -_left.position
	(_trigger.shape as BoxShape3D).size = Vector3(span, catch_width, catch_width)
	_draw_band(Vector3.ZERO)
	_refresh_entry_preview()


func _entry_basis() -> Basis:
	return global_basis.orthonormalized() if entry_space == EntrySpace.LOCAL else Basis.IDENTITY


func _allows_entry(velocity: Vector3) -> bool:
	if velocity.is_zero_approx():
		return false
	if not filter_entry:
		var across: Vector3 = velocity.slide(global_basis.x.normalized())
		return not across.is_zero_approx() and across.length() >= minimum_entry_speed
	var travel: Vector3 = _entry_basis().transposed() * velocity
	var axis: int = travel.abs().max_axis_index()
	var index: int = axis * 2 + int(travel[axis] < 0.0)
	return bool(allowed_directions & (1 << index)) and travel.length() >= minimum_entry_speed


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSFORM_CHANGED and is_instance_valid(_entry_preview):
		_entry_preview.global_transform = Transform3D(_entry_basis(), global_position)


func _refresh_entry_preview() -> void:
	if not Engine.is_editor_hint() or not is_node_ready():
		return
	if is_instance_valid(_entry_preview):
		remove_child(_entry_preview)
		_entry_preview.queue_free()
		_entry_preview = null
	if not filter_entry or not show_entry_preview:
		return
	_entry_preview = Node3D.new()
	_entry_preview.top_level = true
	add_child(_entry_preview, false, Node.INTERNAL_MODE_BACK)
	_entry_preview.global_transform = Transform3D(_entry_basis(), global_position)
	for i: int in ENTRY_AXES.size():
		_draw_entry_guide(ENTRY_AXES[i], ENTRY_LABELS[i], bool(allowed_directions & (1 << i)))


func _draw_entry_guide(direction: Vector3, caption: String, allowed: bool) -> void:
	var color: Color = Color("41ed9d") if allowed else Color("ff5353")
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.no_depth_test = true
	material.albedo_color = color
	var shaft := CylinderMesh.new()
	shaft.top_radius = 0.07
	shaft.bottom_radius = 0.07
	shaft.height = 1.5
	var tip := CylinderMesh.new()
	tip.top_radius = 0.0 if allowed else 0.36
	tip.bottom_radius = 0.36
	tip.height = 0.65 if allowed else 0.12
	var distance: float = maxf(1.2, catch_width * 0.5)
	for part: CylinderMesh in [shaft, tip]:
		var marker := MeshInstance3D.new()
		marker.mesh = part
		marker.material_override = material
		marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		marker.basis = Basis(Quaternion(Vector3.UP, direction))
		marker.position = -direction * (distance + (0.75 if part == shaft else -part.height * 0.5))
		_entry_preview.add_child(marker)
	var label := Label3D.new()
	label.text = caption + ("  IN" if allowed else "  BLOCK")
	label.modulate = color
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.fixed_size = true
	label.pixel_size = 0.001
	label.font_size = 30
	label.position = -direction * (distance + 2.2)
	_entry_preview.add_child(label)


func _draw_band(point: Vector3) -> void:
	_segment(_a, _left.position, point)
	_segment(_b, point, _right.position)


func _segment(mesh: MeshInstance3D, start: Vector3, end: Vector3) -> void:
	var axis: Vector3 = end - start
	mesh.visible = axis.length_squared() > 0.0001
	if mesh.visible:
		var rotation_basis: Basis = Basis(Quaternion(Vector3.UP, axis.normalized()))
		rotation_basis.y *= axis.length()
		mesh.transform = Transform3D(rotation_basis, (start + end) * 0.5)
		if not mesh.material_override:
			mesh.material_override = mesh.mesh.material.duplicate()
		var braid: StandardMaterial3D = mesh.material_override
		var circumference: float = TAU * (mesh.mesh as CylinderMesh).top_radius
		braid.uv1_scale.y = 2.0 * axis.length() / circumference


func _on_body_entered(body: Node3D) -> void:
	if not active or _winding or _cooldown > 0.0 or not body is PlayerController:
		return
	var player: PlayerController = body
	if not player._network_is_local_authority() or player._is_dead or player._spline_active or player._vault_bar_active:
		return
	var entry: Vector3 = player.get_external_pre_collision_velocity()
	if entry.is_zero_approx():
		entry = player.velocity
	if not _allows_entry(entry):
		return
	var axis: Vector3 = global_basis.x.normalized()
	var across: Vector3 = entry.slide(axis)
	var incoming: Vector3 = entry.normalized()
	_outward = player.get_gravity_up()
	if aim == Aim.LOCAL_DIRECTION and not local_direction.is_zero_approx():
		_outward = (global_basis.orthonormalized() * local_direction).normalized()
	elif aim == Aim.RICOCHET:
		_outward = incoming.reflect(axis)
	_speed = maxf(minimum_launch_speed, entry.length() * mirror_ratio) + extra_speed
	_contact = Vector3.RIGHT * clampf(to_local(player.global_position).x, -span * 0.48, span * 0.48)
	var charge: float = clampf(entry.length() / maxf(player.run_top_speed, 1.0), 0.0, 1.0)
	var depth: float = lerpf(minimum_stretch, maximum_stretch, charge) * global_basis.y.length()
	var pivot: Vector3 = to_global(_contact)
	var curve := Curve3D.new()
	curve.bake_interval = 0.08
	var start: Vector3 = player.global_position
	var first: Vector3 = start + incoming * (depth + maxf((pivot - start).dot(incoming), 0.0))
	var last: Vector3 = pivot - _outward * depth
	if aim == Aim.RICOCHET:
		# Stretch across the band without pulling the rider backwards along its length.
		var offset: Vector3 = across.normalized() * depth
		first = pivot + offset
		last = first
	var probe: Transform3D = player.global_transform
	var collision := KinematicCollision3D.new()
	curve.add_point(start)
	# Sweep the wind-up against nearby floors and walls only on impact.
	for i: int in range(1, 17):
		var t: float = i / 16.0
		var sample: Vector3 = start.bezier_interpolate(first, last, pivot, t)
		var step: Vector3 = sample - probe.origin
		if player.test_move(probe, step, collision):
			var slide: Vector3 = collision.get_remainder().slide(collision.get_normal())
			probe.origin += collision.get_travel()
			step = collision.get_travel() if player.test_move(probe, slide, collision) else slide
		probe.origin += step
		curve.add_point(probe.origin)
	var length: float = curve.get_baked_length()
	if length < 0.01:
		return
	_winding = true
	_sync_targets()
	_perfect = false
	_rider = player
	_path = Path3D.new()
	_path.top_level = true
	_path.curve = curve
	_path.set_meta(&"runtime_trajectory_arc", true)
	_path.set_meta(&"vault_arrival_callback", _release)
	if perfect_release_enabled:
		_path.set_meta(&"perfect_release", _check_release)
	add_child(_path)
	player.start_spline_spring(_path, length / wind_up, false, true, false)
	_tension.position = _contact
	_tension.play()
	_settle = 0.0
	set_physics_process(true)


func _check_release(pressed: bool) -> bool:
	if _perfect or not _winding:
		return false
	if pressed:
		_perfect = true
	return true


func _release(player: PlayerController) -> void:
	if player != _rider:
		return
	var base_speed: float = _speed
	if _perfect:
		_speed *= 1.0 + perfect_speed_bonus
	if launch_speed_cap > 0.0:
		_speed = minf(_speed, launch_speed_cap)
	if player.max_speed > 0.0:
		_speed = minf(_speed, player.max_speed)
	player.apply_spring_impulse(
		player.global_position, _outward, _speed, false, true, 0, 0.0, 0.0, 0.0,
		release_lock, release_lock, release_lock, global_basis.orthonormalized(),
		true, true, true, 1.0, true, false
	)
	player.set_launch_damping_grace(damping_grace)
	if _perfect:
		player.register_combo_feat(&"perfect_release", "Perfect Release", 500.0, 1.4)
		player.play_launch_feedback(_speed - base_speed, player.run_top_speed * perfect_speed_bonus)
	_launch.position = _contact
	_launch.play()
	_reset_band()


func _reset_band() -> void:
	_winding = false
	_rider = null
	if is_instance_valid(_path) and not _path.is_queued_for_deletion():
		_path.queue_free()
	_path = null
	_cooldown = rehit_cooldown
	_sync_targets()
	_settle = settle_time


func _physics_process(delta: float) -> void:
	if _winding and is_instance_valid(_rider) and _rider._spline_active and _rider._spline_path == _path:
		_draw_band(to_local(_rider.global_position))
		return
	if _winding:
		_tension.stop()
		_reset_band()
	if _cooldown > 0.0:
		_cooldown = maxf(_cooldown - delta, 0.0)
		if not _cooldown:
			_sync_targets()
	_settle = maxf(_settle - delta, 0.0)
	var t: float = _settle / maxf(settle_time, 0.001)
	var vibration: float = sin((1.0 - t) * TAU * 2.0) * t * t * 0.65
	_draw_band(_contact + global_basis.inverse() * _outward * vibration)
	if not _cooldown and not _settle:
		_draw_band(Vector3.ZERO)
		set_physics_process(false)
