class_name JumpAbility
extends CharacterAbility

@export_group("Jump")

@export_subgroup("Presentation")
## Displays the contextual Wall Kick prompt during wall run or cling, independently of normal jump prompts.
@export var wall_kick_prompt_enabled: bool = true

@export_subgroup("Movement/Launch")
## Launch speed applied along the current surface normal.
@export var jump_speed: float = 33.0

@export_subgroup("Movement/Speed-Dependent Ascent")
## Scales ordinary ground and coyote jump launches by takeoff speed.
@export var speed_dependent_ascent_enabled: bool = true
## Launch multiplier by surface-relative speed in m/s. An empty curve keeps the base jump.
@export var jump_ascent_speed_curve: Curve
## Scales rising gravity by the squared launch multiplier to approximate the original jump height.
@export var preserve_jump_height: bool = true
## Scales the takeoff speed bonus into extra height for early releases. Zero keeps normal release gravity.
@export_range(0.0, 3.0, 0.05) var short_hop_strength: float = 2.2
## Seconds after takeoff for the short-hop bonus to fade out. Zero disables the bonus.
@export_range(0.0, 0.5, 0.01, "suffix:s") var short_hop_release_window: float = 0.2

@export_subgroup("Movement/Variable Height")
## Maximum surface angle from gravity-up that permits variable jump height.
@export var variable_jump_max_surface_angle_deg: float = 95.0
## Duration that holding jump can influence upward motion.
@export var jump_hold_time_max: float = 0.77
## Gravity scale while rising with jump held.
@export var jump_hold_gravity_scale: float = 0.8
## Gravity scale near the apex while jump remains held.
@export var jump_apex_gravity_scale: float = 0.3
## Vertical speed range treated as the jump apex.
@export var jump_apex_speed_threshold: float = 2.0
## Gravity scale after jump is released during ascent.
@export var jump_release_gravity_scale: float = 1.8

@export_subgroup("Movement/Coyote Jump")
## Enables jumping shortly after a valid floor detach.
@export var coyote_jump_enabled: bool = true
## Coyote jump window. Zero keeps eligibility until another state invalidates it.
@export var coyote_jump_duration: float = 2.0
## Maximum detached surface-normal angle eligible for coyote jump.
@export var coyote_jump_max_angle_deg: float = 361.0
## Gives homing attack priority when homing and coyote jump are both valid.
@export var coyote_jump_homing_priority: bool = true

@export_subgroup("Movement/Ramp Launch")
## Allows timed jumps at rising terrain edges and crests.
@export var ramp_launch_enabled: bool = true
## Minimum uphill travel angle relative to the gravity horizon.
@export_range(1.0, 45.0, 0.5) var ramp_min_angle: float = 6.0
## Minimum approach speed as a fraction of run top speed.
@export_range(0.01, 1.0, 0.01) var ramp_min_speed_fraction: float = 0.2
## Speed fraction at which the full launch reward is available.
@export_range(0.1, 2.0, 0.01) var ramp_full_speed_fraction: float = 0.75
## Uphill approach length in main collision radii.
@export_range(0.0, 10.0, 0.1) var ramp_min_travel: float = 1.5
## Maximum seconds before the predicted departure.
@export_range(0.01, 0.4, 0.01) var ramp_early_window: float = 0.16
## Maximum seconds after departure, limited by coyote jump eligibility.
@export_range(0.01, 0.4, 0.01) var ramp_late_window: float = 0.15
## Seconds on either side of the edge that award a perfect launch.
@export_range(0.0, 0.1, 0.005) var ramp_perfect_window: float = 0.04
## Fraction of approach speed added along the ramp tangent.
@export_range(0.0, 0.5, 0.01) var ramp_speed_bonus: float = 0.18
## Maximum tangent bonus as a fraction of run top speed.
@export_range(0.0, 0.5, 0.01) var ramp_bonus_limit: float = 0.15
## Normal jump impulse retained on shallow inclines.
@export_range(0.0, 1.0, 0.01) var ramp_shallow_lift: float = 0.85
## Normal jump impulse retained for separation at a vertical lip.
@export_range(0.0, 1.0, 0.01) var ramp_vertical_clearance: float = 0.2
## Seconds before air and held-jump speed damping start recovering after a ramp or rail launch.
@export_range(0.0, 1.0, 0.01) var ramp_damping_grace: float = 0.12
## Controller vibration strength at perfect timing. Zero disables vibration.
@export_range(0.0, 1.0, 0.05) var ramp_vibration: float = 0.35
## Logs timing, approach direction and launch velocity for ramp tuning.
@export var ramp_debug: bool = false

@export_subgroup("Movement/Rail Launch")
## Uses ramp timing, speed thresholds, vertical clearance and damping at open rail ends.
@export var rail_launch_enabled: bool = true
## Fraction of grinding speed added along the exit tangent.
@export_range(0.0, 0.5, 0.01) var rail_launch_bonus: float = 0.18
## Maximum rail launch bonus as a fraction of run top speed.
@export_range(0.0, 0.5, 0.01) var rail_launch_limit: float = 0.15

@export_subgroup("Movement/Horizontal Damping")
## Minimum lateral speed where variable-height jump damping begins.
@export var jump_damp_min_speed: float = 12.0
## Horizontal damping strength applied during the variable-height jump hold window.
@export var jump_damp_strength: float = 3.0
## Horizontal damping strength by lateral speed during the variable-height jump hold window.
## X: lateral speed, Y: damping strength per second.
@export var jump_damp_curve: Curve

@export_subgroup("Routes/Jump")
@export_multiline var on_air_jump_pressed_homing_action_tooltip: String = "Primary in-air route. Set this node path to the action to try first when jump is pressed in the air."
@export var on_air_jump_pressed_homing_action: NodePath
@export_multiline var on_air_jump_pressed_action_tooltip: String = "Fallback in-air route. Used when the primary route does not execute."
@export var on_air_jump_pressed_action: NodePath
@export_subgroup("Routes/Action Chain")
@export_multiline var on_air_action_pressed_action_tooltip: String = "Route for Ability Slot 2 while the jump action is active in the air. Set this to the bounce or stomp action if this chain should be allowed."
@export var on_air_action_pressed_action: NodePath


var _ramp_direction: Vector3 = Vector3.ZERO
var _ramp_normal: Vector3 = Vector3.ZERO
var _ramp_speed: float = 0.0
var _ramp_radius: float = 0.0
var _ramp_distance: float = 0.0
var _ramp_age: float = INF
var _ramp_frame: int = -2
var _ramp_airborne: bool = false
var ramp_jump_active: bool = false
var rail_exit_age: float = INF
var _rail_exit_velocity: Vector3 = Vector3.ZERO
var _rail_exit_up: Vector3 = Vector3.UP


func track_ramp(lateral: Vector3, normal: Vector3, up: Vector3, grounded: bool, motion_delta: float, timer_delta: float) -> void:
	var frame: int = Engine.get_physics_frames()
	if frame != _ramp_frame + 1:
		_ramp_age = INF
	_ramp_frame = frame
	_ramp_age += timer_delta
	if not grounded:
		_ramp_airborne = true
		return
	if _ramp_airborne:
		_ramp_age = INF
		_ramp_airborne = false
	var speed: float = lateral.length()
	if speed < maxf(owner_player.run_top_speed * ramp_min_speed_fraction, 0.01) or normal.dot(up) < -0.02:
		_ramp_age = INF
		return
	var direction: Vector3 = lateral / speed
	if direction.dot(up) < sin(deg_to_rad(ramp_min_angle)):
		if direction.dot(_ramp_direction) < 0.65 or direction.dot(up) < -0.1:
			_ramp_age = INF
		return
	if _ramp_age > timer_delta or direction.dot(_ramp_direction) < 0.7:
		_ramp_distance = 0.0
		_ramp_radius = maxf(owner_player.get_main_collision_world_radius(), 0.1)
	_ramp_distance += speed * motion_delta
	_ramp_speed = speed
	_ramp_direction = direction
	_ramp_normal = normal
	_ramp_age = 0.0


func _predict_ramp_lip(up: Vector3) -> float:
	var world_speed: float = _ramp_speed * owner_player.get_movement_time_scale()
	var reach: float = world_speed * ramp_early_window
	var steps: int = clampi(ceili(reach / (2.5 * _ramp_radius)), 2, 12)
	var stride: float = reach / steps
	var normal: Vector3 = _ramp_normal
	var direction: Vector3 = _ramp_direction
	var point: Vector3 = owner_player.get_main_collision_world_center() - normal * _ramp_radius
	var space: PhysicsDirectSpaceState3D = owner_player.get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.new()
	query.collision_mask = owner_player.collision_mask
	query.exclude = owner_player._get_collision_query_exclusions()
	for i: int in range(steps):
		point += direction * stride
		query.from = point + normal * (_ramp_radius + stride)
		query.to = point - normal * (_ramp_radius * 0.6)
		var hit: Dictionary = space.intersect_ray(query)
		var seconds: float = (i + 0.5) * stride / world_speed
		if hit.is_empty():
			# Confirm clearance across the collision footprint at mesh seams.
			var offset: Vector3 = direction * _ramp_radius
			query.from += offset
			query.to += offset
			hit = space.intersect_ray(query)
			if hit.is_empty():
				return seconds
		var next_normal: Vector3 = hit.normal
		if next_normal.dot(up) < -0.02 or next_normal.dot(direction) < -0.65:
			return INF
		var tangent: Vector3 = direction.slide(next_normal).normalized()
		if tangent.dot(up) <= 0.05 and next_normal.dot(direction) > 0.05:
			return seconds
		point += normal * (hit.position - point).dot(normal)
		normal = next_normal
		direction = tangent
	return INF


func remember_rail_exit(motion: Vector3, normal: Vector3, seconds: float) -> void:
	_ramp_age = INF
	rail_exit_age = seconds
	_rail_exit_velocity = motion
	_rail_exit_up = normal


func resolve_rail_launch(ordinary: Vector3, carried: Vector3, up: Vector3, airborne: bool) -> Vector3:
	var timing: float = rail_exit_age
	rail_exit_age = INF
	var window: float = ramp_late_window if airborne else ramp_early_window
	var speed: float = _rail_exit_velocity.length()
	var reference: float = maxf(owner_player.run_top_speed, 0.01)
	if not rail_launch_enabled or timing >= window or speed < reference * ramp_min_speed_fraction:
		return ordinary
	var perfect_window: float = minf(ramp_perfect_window, window * 0.95)
	var weight: float = 1.0 - smoothstep(perfect_window, window, timing)
	var direction: Vector3 = _rail_exit_velocity / speed
	var ratio: float = minf(speed / (reference * ramp_full_speed_fraction), 1.0)
	var bonus: float = minf(speed * rail_launch_bonus, reference * rail_launch_limit) * ratio
	var limit: float = owner_player.max_speed
	if limit > 0.0:
		bonus = minf(bonus, maxf(limit - speed, 0.0))
	var steepness: float = smoothstep(0.1, 0.96, direction.dot(up))
	var lift: Vector3 = up.lerp(_rail_exit_up, steepness).normalized()
	var impulse: float = owner_player.rail_jump_vertical_speed * lerpf(1.0, ramp_vertical_clearance, steepness)
	var launch: Vector3 = carried + direction * bonus + lift * impulse
	# Downhill exits retain at least the ordinary jump's rise.
	if direction.dot(up) < 0.0:
		launch += up * maxf((ordinary - launch).dot(up), 0.0)
	_award_launch(true, timing <= perfect_window, weight, direction, _rail_exit_up, bonus, reference * rail_launch_limit)
	return ordinary.lerp(launch, weight)


func resolve_ramp_launch(ordinary: Vector3, carried: Vector3, up: Vector3, airborne: bool) -> Vector3:
	if not ramp_launch_enabled or _ramp_frame != Engine.get_physics_frames() or _ramp_age > ramp_late_window:
		return ordinary
	if _ramp_distance < _ramp_radius * ramp_min_travel or _ramp_direction.dot(up) <= 0.0:
		return ordinary
	var timing: float = _ramp_age
	var window: float = ramp_late_window
	if not airborne and _ramp_age == 0.0:
		timing = _predict_ramp_lip(up)
		window = ramp_early_window
	if timing >= window:
		return ordinary

	var perfect_window: float = minf(ramp_perfect_window, window * 0.95)
	var perfect: bool = timing <= perfect_window
	var weight: float = 1.0 - smoothstep(perfect_window, window, timing)
	var reference: float = maxf(owner_player.run_top_speed, 0.01)
	var speed_ratio: float = clampf(_ramp_speed / (reference * ramp_full_speed_fraction), 0.0, 1.0)
	var bonus: float = minf(_ramp_speed * ramp_speed_bonus, reference * ramp_bonus_limit) * speed_ratio
	var steepness: float = smoothstep(0.1, 0.96, _ramp_direction.dot(up))
	var separation: float = jump_speed * lerpf(ramp_shallow_lift, ramp_vertical_clearance, steepness)
	var lift_axis: Vector3 = up.lerp(_ramp_normal, steepness).normalized()
	var launch: Vector3 = carried + _ramp_direction * bonus + lift_axis * separation
	_ramp_age = INF
	var result: Vector3 = ordinary.lerp(launch, weight)
	if ramp_debug:
		print("[Ramp Launch] offset=%.3f weight=%.2f tangent=%v velocity=%v" % [
			timing if airborne else -timing, weight, _ramp_direction, result
		])
	_award_launch(false, perfect, weight, _ramp_direction, _ramp_normal, bonus, reference * ramp_bonus_limit)
	owner_player.remember_landing_launch(_ramp_direction * (_ramp_speed + bonus * weight), _ramp_normal, up)
	return result


func _award_launch(rail: bool, perfect: bool, weight: float, direction: Vector3, normal: Vector3, bonus: float, full_gain: float) -> void:
	var label: String = "Perfect Launch" if perfect else "Ramp Launch"
	if rail:
		label = "Perfect Rail Launch" if perfect else "Rail Launch"
	owner_player.register_combo_feat(
		&"rail_launch" if rail else &"ramp_launch", label,
		500.0 if perfect else 300.0, 1.4 if perfect else 1.0
	)
	ramp_jump_active = ramp_damping_grace > 0.0
	owner_player.set_launch_damping_grace(ramp_damping_grace * weight)
	if not owner_player._network_is_local_authority() or owner_player._is_buddy_actor():
		return
	var strength: float = owner_player.play_launch_feedback(bonus * weight, full_gain)
	if strength <= 0.0:
		return
	if owner_player.footstep_dust_scene and owner_player.get_parent():
		var dust: Node3D = owner_player.footstep_dust_scene.instantiate()
		owner_player.get_parent().add_child(dust)
		var radius: float = maxf(owner_player.get_main_collision_world_radius(), 0.1)
		var origin: Vector3 = owner_player.get_main_collision_world_center() - normal * radius
		dust.global_transform = Transform3D(Basis.looking_at(-direction, normal), origin)
		dust.scale *= radius * (1.0 + strength)
	if ramp_vibration > 0.0 and SettingsManager.is_controller_input_active():
		var device: int = SettingsManager.get_preferred_joypad_device()
		if device >= 0:
			Input.start_joy_vibration(device, ramp_vibration * strength, ramp_vibration * strength * 0.5, 0.09)


func _on_action_initialized() -> void:
	slot_index = 0
	input_action = &"ability_slot_01"
	action_id = &"jump"
	allow_when_inactive = true
	permits_attack_magnetism = true


func get_held_jump_height(gravity: float, step: float) -> float:
	if gravity <= 0.0 or step <= 0.0:
		return 0.0
	var speed: float = maxf(jump_speed, 0.0)
	var apex_speed: float = maxf(jump_apex_speed_threshold, 0.0)
	var held_steps: int = maxi(ceili(jump_hold_time_max / step) - 1, 0)
	var hold_drop: float = gravity * maxf(jump_hold_gravity_scale, 0.0) * step
	var hold_steps: int = held_steps
	if hold_drop > 0.0:
		hold_steps = mini(held_steps, ceili(maxf(speed - apex_speed, 0.0) / hold_drop))
	elif speed <= apex_speed:
		hold_steps = 0

	# The launch tick moves at jump speed before airborne gravity applies.
	var height: float = speed * step + _sum_jump_rise(speed, hold_drop, hold_steps, step)
	speed = maxf(speed - hold_drop * hold_steps, 0.0)
	var apex_drop: float = gravity * maxf(jump_apex_gravity_scale, 0.0) * step
	var apex_steps: int = held_steps - hold_steps
	height += _sum_jump_rise(speed, apex_drop, apex_steps, step)
	speed = maxf(speed - apex_drop * apex_steps, 0.0)

	var release_drop: float = gravity * jump_release_gravity_scale * step
	if release_drop > 0.0:
		height += _sum_jump_rise(speed, release_drop, floori(speed / release_drop), step)
	return height


func _sum_jump_rise(speed: float, speed_drop: float, steps: int, step: float) -> float:
	var rising_steps: int = mini(steps, floori(speed / speed_drop)) if speed_drop > 0.0 else steps
	return step * rising_steps * (speed - speed_drop * (rising_steps + 1) * 0.5)


func on_action_pressed() -> void:
	if owner_player == null:
		return

	if owner_player.attached:
		if owner_player.has_method("queue_jump"):
			if owner_player.queue_jump() and activate({"reason": &"ground_jump"}):
				play_presentation(action_id)
		return

	if process_ability_routes(
		&"ability_slot_01",
		ActionTrigger.JUST_PRESSED,
		{"reason": &"jump_pressed_in_air", "source_action": action_id}
	):
		return

	if on_air_jump_pressed_homing_action != NodePath():
		if execute_routed_action(
			on_air_jump_pressed_homing_action,
			{"reason": &"jump_pressed_in_air", "source_action": action_id, "route": &"homing"}
		):
			return

	if on_air_jump_pressed_action != NodePath():
		execute_routed_action(
			on_air_jump_pressed_action,
			{"reason": &"jump_pressed_in_air", "source_action": action_id, "route": &"fallback"}
		)


func physics_update_action(_delta: float) -> void:
	if owner_player == null:
		return
	if owner_player.attached:
		var launch_pending: bool = (
			owner_player.has_method("is_jump_launch_pending")
			and bool(owner_player.call("is_jump_launch_pending"))
		)
		if launch_pending:
			return
		if owner_player.has_method("clear_active_action"):
			owner_player.call("clear_active_action")
		return
	if not owner_player.uses_character_ability_profile() and SettingsManager.is_gameplay_action_just_pressed("ability_slot_02"):
		if process_ability_routes(
			&"ability_slot_02",
			ActionTrigger.JUST_PRESSED,
			{"reason": &"air_action_pressed", "source_action": action_id}
		):
			return
	if not owner_player.uses_character_ability_profile() and SettingsManager.is_gameplay_action_just_pressed("ability_slot_02") and on_air_action_pressed_action != NodePath():
		if execute_routed_action(
			on_air_action_pressed_action,
			{"reason": &"air_action_pressed", "source_action": action_id}
		):
			return


func on_action_exit(_next_action: CharacterAction) -> void:
	ramp_jump_active = false
	if owner_player == null:
		return
	owner_player._is_jumping = false
	owner_player._jump_variable = false
	owner_player._jump_hang_allowed = false
	owner_player._jump_time = 0.0


func _wall_kick_prompt_available() -> bool:
	if not wall_kick_prompt_enabled or not owner_player:
		return false
	var parkour: ParkourAbility = owner_player._get_action_by_id(&"parkour") as ParkourAbility
	return parkour and parkour.enabled and parkour.is_wall_kick_prompt_available()


func get_input_prompt_stage() -> int:
	return InputPromptStage.PRIORITY if _wall_kick_prompt_available() else InputPromptStage.NORMAL


func get_input_prompt(_context: Dictionary = {}) -> Dictionary:
	if not enabled or not owner_player:
		return {}
	if _wall_kick_prompt_available():
		return {"label": "Wall Kick", "gesture": &"press", "display_priority": 100, "contextual": true}
	if not input_prompt_enabled:
		return {}
	if owner_player.attached and owner_player.can_queue_jump():
		return {"label": input_prompt_name}
	if owner_player.can_consume_coyote_jump() and owner_player.can_queue_coyote_jump():
		return {"label": input_prompt_name}
	return {}


func execute(context: Dictionary = {}) -> bool:
	if owner_player == null:
		return false
	if owner_player.attached:
		if owner_player.has_method("queue_jump"):
			if not owner_player.queue_jump():
				return false
		if not activate(context):
			return false
		play_presentation(action_id)
		return true
	return true


func process_input_event(input_name: StringName, mode: ActionTrigger) -> bool:
	if mode != ActionTrigger.JUST_PRESSED:
		return false
	if not should_trigger_from_input(input_name, mode):
		return false
	if owner_player != null and owner_player.uses_character_ability_profile():
		if not owner_player.attached:
			return false
		return execute({"reason": &"ground_jump"})
	on_action_pressed()
	return true
