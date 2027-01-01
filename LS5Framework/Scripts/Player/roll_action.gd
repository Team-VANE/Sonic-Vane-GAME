class_name RollAction
extends CharacterAction

@export_group("Roll")

@export_subgroup("Activation")
@export var roll_enabled: bool = true

@export_subgroup("Movement")
## Constant ground resistance while rolling. 1.5 m/s² coasts longer than 3 m/s².
@export var roll_decel: float = 3.0
## Speed-proportional resistance applied while rolling on a surface.
@export var roll_linear_drag: float = 0.0
## Squared-speed resistance applied while rolling on a surface.
@export var roll_quadratic_drag: float = 0.0005
@export var roll_air_decel: float = 2.5
## Full-stick roll steering rate in degrees per second. Zero disables roll steering.
@export var roll_turn_deg_per_sec: float = 140.0
## Optional steering multiplier by lateral speed in m/s. 1 keeps the full rate and 0.5 halves it.
@export var roll_turn_rate_curve: Curve
## Applies airborne top-speed soft-cap rules while rolling in air.
@export var roll_air_damping_enabled: bool = false
## Fraction of airborne damping applied while rolling.
@export var roll_air_damping_scale: float = 0.2

@export_subgroup("Movement/Slope")
## Surface angle where uphill gravity resumes during the initial spindash roll.
@export_range(0.0, 180.0, 1.0, "degrees") var spindash_roll_gravity_angle_deg: float = 180.0
## Overall rolling downhill tangential gravity scale, applied in addition to roll response curves.
@export_range(0.0, 5.0, 0.01, "or_greater", "suffix:x") var roll_slope_downhill_gravity_multiplier: float = 1.0
## Overall rolling uphill tangential gravity scale, applied in addition to roll response curves.
@export_range(0.0, 5.0, 0.01, "or_greater", "suffix:x") var roll_slope_uphill_gravity_multiplier: float = 0.7
## Applies ordinary roll surface resistance while rolling on slopes and loop surfaces.
@export var roll_slope_surface_resistance_enabled: bool = false
@export var roll_downhill_accel_multiplier: float = 2.4
## Optional rolling downhill acceleration multiplier by lateral speed.
## X: lateral speed, Y: multiplier.
@export var roll_downhill_accel_multiplier_curve: Curve
@export var roll_uphill_decel_multiplier: float = 2.3
## Optional rolling uphill deceleration multiplier by lateral speed.
## X: lateral speed, Y: multiplier.
@export var roll_uphill_decel_multiplier_curve: Curve
## Final rolling slope response power by surface angle.
## X: surface angle in degrees, Y: power multiplier.
@export var roll_slope_gravity_angle_curve: Curve

@export_subgroup("Animation")
## Minimum roll animation playback scale.
@export var roll_anim_min_scale: float = 0.0
## Maximum roll animation playback scale.
@export var roll_anim_max_scale: float = 1.4
## Lateral speed that reaches the maximum roll animation scale.
@export var roll_anim_speed_for_max: float = 90.0

@export_subgroup("Audio/Transitions")
## Sound played when entering the curled roll state.
@export var roll_start_sound: AudioStream = preload("res://LS5Framework/Sounds/Abilities/Roll_Start.wav")
## Roll-start sound volume.
@export var roll_start_volume_db: float = -15.0
## Roll-start sound pitch.
@export var roll_start_pitch_scale: float = 1.0
## Sound played when leaving the curled roll state.
@export var roll_end_sound: AudioStream = preload("res://LS5Framework/Sounds/Abilities/Roll_End.wav")
## Roll-end sound volume.
@export var roll_end_volume_db: float = -15.0
## Roll-end sound pitch.
@export var roll_end_pitch_scale: float = 1.0

@export_subgroup("Audio/Loop")
## Speed-driven loop played while rolling.
@export var roll_loop_sound: AudioStream = preload("res://LS5Framework/Sounds/Abilities/Roll_Loop.ogg")
## Tangential speed where the roll loop starts fading in at minimum volume.
@export var roll_loop_volume_min_speed: float = 5.0
## Tangential speed where the roll loop reaches maximum volume.
@export var roll_loop_volume_full_speed: float = 90.0
## Roll-loop volume at the volume minimum speed.
@export var roll_loop_volume_min_db: float = -50.0
## Roll-loop volume at full speed.
@export var roll_loop_volume_max_db: float = -21.0
## Tangential speed where roll-loop pitch begins increasing.
@export var roll_loop_pitch_min_speed: float = 5.0
## Tangential speed where roll-loop pitch reaches its maximum value.
@export var roll_loop_pitch_full_speed: float = 90.0
## Roll-loop pitch at the pitch minimum speed.
@export var roll_loop_pitch_min: float = 0.45
## Roll-loop pitch at full speed.
@export var roll_loop_pitch_max: float = 1.0
## Blend speed for tangential-speed-driven volume and pitch changes.
@export var roll_loop_lerp_speed: float = 500.0
## Fade-in rate in decibels per second.
@export var roll_loop_fade_in_speed_db: float = 500.0
## Fade-out rate in decibels per second.
@export var roll_loop_fade_out_speed_db: float = 500.0
## Volume where the inactive roll loop stops playback.
@export var roll_loop_stop_volume_db: float = -80.0

@export_subgroup("Terrain Pump")
## Allows a timed uncurl as the surface curves into the direction of travel.
@export var terrain_pump_enabled: bool = true
## Minimum surface speed as a fraction of the character's run top speed.
@export_range(0.01, 1.0, 0.01) var pump_min_speed_fraction: float = 0.12
## Forward bend required to pump, in degrees.
@export_range(0.5, 30.0, 0.5) var pump_bend_degrees: float = 2.0
## Distance in collision radii over which previous changes in slope fade.
@export_range(1.0, 64.0, 1.0) var pump_bend_distance: float = 18.0
## Uncurl tolerance in gameplay seconds before or after a bend.
@export_range(0.01, 0.5, 0.01) var pump_timing_window: float = 0.2
## Minimum gameplay seconds between successful pumps.
@export_range(0.0, 2.0, 0.05) var pump_cooldown: float = 0.45
## Peak fraction of surface speed gained on a bend.
@export_range(0.0, 0.5, 0.01) var pump_speed_fraction: float = 0.12
## Maximum speed gain as a fraction of the character's run top speed.
@export_range(0.0, 0.5, 0.00001) var pump_boost_limit_fraction: float = 1.0 / 12.0
## Base combo score before repeated feat penalties.
@export var pump_score: float = 250.0
## Seconds added to an active combo by a successful pump.
@export var pump_combo_time: float = 0.8

@export_subgroup("Transitions")
## Roll-spindash lockout when rolling from skydive.
@export var skydive_roll_spindash_lockout: float = 0.6

var is_rolling: bool = false
const SPINDASH_ROLL_DURATION: float = 0.7
var spindash_roll_remaining: float = 0.0
var routed_toggle_active: bool = false
var _collision_uncurl_requested: bool = false
var _roll_input_held: bool = false
var _pump_release_frame: int = -1
var _pump_sample_frame: int = -2
var _pump_previous_normal: Vector3 = Vector3.ZERO
var _pump_distance: float = 0.0
var _pump_bend: float = 0.0
var _pump_bend_age: float = INF
var _pump_release_age: float = INF
var _pump_cooldown_remaining: float = 0.0


func _on_action_initialized() -> void:
	action_id = &"roll"
	input_action = &"ability_slot_04"
	trigger_mode = ActionTrigger.PRESSED
	continuous_update = false
	allow_when_inactive = true
	permits_attack_magnetism = true


func process_input_event(input_name: StringName, mode: ActionTrigger) -> bool:
	if not should_trigger_from_input(input_name, mode):
		return false
	if is_rolling:
		if spindash_roll_remaining > 0.0:
			return true
		if routed_toggle_active:
			routed_toggle_active = false
			_pump_release_frame = Engine.get_physics_frames()
			_set_rolling(false)
			_clear_active_roll()
		return true
	return execute({"reason": &"roll_pressed", "source_action": _get_current_source_action()})


func can_execute(context: Dictionary = {}) -> bool:
	if owner_player == null:
		return false
	if not enabled or not roll_enabled:
		return false
	if owner_player.has_method("is_surface_roll_blocked") and owner_player.is_surface_roll_blocked():
		return false
	if not owner_player.is_surface_roll_forced() and not _route_policy_allows(context):
		return false
	return _can_start_roll()


func get_input_prompt_stage() -> InputPromptStage:
	return InputPromptStage.BEFORE_ROUTES


func get_input_prompt(context: Dictionary = {}) -> Dictionary:
	if not input_prompt_enabled or not enabled:
		return {}
	if StringName(context.get("activation", &"")) == &"toggle_off":
		return {"label": "Uncurl"} if routed_toggle_active else {}
	var prompt: Dictionary = super.get_input_prompt(context)
	if not prompt.is_empty() and not context.has("route"):
		prompt["gesture"] = &"hold"
	return prompt


func execute(context: Dictionary = {}) -> bool:
	if not can_execute(context):
		return false
	if not activate(context):
		return false
	_set_rolling(true)
	_apply_skydive_roll_lockout(context)
	return true


func force_start_from_surface() -> bool:
	if is_rolling:
		return true
	return execute({"reason": &"surface_force_roll", "source_action": _get_current_source_action()})


func set_routed_toggle_active(toggle_active: bool, context: Dictionary = {}) -> bool:
	if toggle_active:
		if not can_execute(context):
			return false
		routed_toggle_active = true
		if not activate(context):
			routed_toggle_active = false
			return false
		_set_rolling(true)
		_apply_skydive_roll_lockout(context)
		return true
	if owner_player.is_drop_dash_charging() or spindash_roll_remaining > 0.0:
		return false
	if not routed_toggle_active:
		return false
	routed_toggle_active = false
	_pump_release_frame = Engine.get_physics_frames()
	_end_roll_if_active()
	return true


func on_action_enter(_context: Dictionary = {}) -> void:
	_set_rolling(true)


func on_action_exit(next_action: CharacterAction) -> void:
	routed_toggle_active = false
	_set_rolling(false, next_action != null)


func begin_spindash_roll() -> void:
	if owner_player._rail_active or owner_player._rail_switch_active:
		return
	spindash_roll_remaining = SPINDASH_ROLL_DURATION
	_set_rolling(true)


func tick_spindash_roll(delta: float) -> void:
	if spindash_roll_remaining <= 0.0:
		return
	if not owner_player.attached or not _can_continue_roll() or not owner_player.get_automation_controller().motion.allows(&"roll"):
		finish_spindash_roll()
		return
	spindash_roll_remaining = maxf(spindash_roll_remaining - delta, 0.0)


func finish_spindash_roll() -> void:
	if spindash_roll_remaining <= 0.0:
		return
	cancel_spindash_roll()
	_clear_active_roll()


func cancel_spindash_roll() -> void:
	if spindash_roll_remaining > 0.0:
		_set_rolling(false, true)
		owner_player._sync_roll_state_from_action()


func physics_update_action(_delta: float) -> void:
	if owner_player == null:
		return
	if owner_player.is_pinball_moveset_locked():
		return
	var jump_slot: StringName = owner_player.get_ability_input_slot(&"jump", &"ability_slot_01")
	if SettingsManager.is_gameplay_action_just_pressed(String(jump_slot)):
		if process_ability_routes(
			jump_slot,
			ActionTrigger.JUST_PRESSED,
			{"reason": &"roll_jump", "source_action": action_id}
		):
			return
	continuous_physics_update(_delta)


func continuous_physics_update(_delta: float) -> void:
	if owner_player == null:
		return
	if owner_player._rail_active or owner_player._rail_switch_active:
		clear_for_rail()
		return
	if not owner_player._network_is_local_authority():
		_end_roll_if_active()
		return
	if owner_player._hurt_active:
		_end_roll_if_active()
		return
	if owner_player._local_pause_enabled or owner_player._ui_input_blocked or owner_player._debug_mode:
		_end_roll_if_active()
		return
	if owner_player.has_method("is_surface_roll_blocked") and owner_player.is_surface_roll_blocked():
		_end_roll_if_active()
		return

	var spindash_action = owner_player._spindash_action
	if spindash_action != null and spindash_action.is_charging:
		_set_rolling(true)
		return
	if spindash_roll_remaining > 0.0:
		_set_rolling(true)
		return

	if not roll_enabled:
		_end_roll_if_active()
		return

	var was_rolling: bool = is_rolling
	var surface_forced: bool = (
		owner_player.has_method("is_surface_roll_forced")
		and owner_player.is_surface_roll_forced()
	)
	var was_held: bool = _roll_input_held
	_roll_input_held = input_action != &"" and SettingsManager.is_gameplay_action_pressed(String(input_action))
	var want_roll: bool = routed_toggle_active or surface_forced or _roll_input_held
	if want_roll:
		_collision_uncurl_requested = false

	if is_rolling:
		if not want_roll or not _can_continue_roll():
			if was_held and not want_roll:
				_pump_release_frame = Engine.get_physics_frames()
			_set_rolling(false)
	else:
		if want_roll and _can_start_roll():
			_set_rolling(true)

	if is_rolling and not was_rolling:
		var context: Dictionary = {"reason": &"roll_pressed", "source_action": _get_current_source_action()}
		activate(context)
		_apply_skydive_roll_lockout(context)
	elif was_rolling and not is_rolling:
		if not bool(owner_player.get("attached")) and owner_player.has_method("note_airborne_roll_uncurl_attack"):
			owner_player.call("note_airborne_roll_uncurl_attack")
		_clear_active_roll()


func _reset_pump() -> void:
	_pump_previous_normal = Vector3.ZERO
	_pump_bend = 0.0
	_pump_bend_age = INF
	_pump_release_age = INF


func tick_pump_cooldown(delta: float) -> void:
	_pump_cooldown_remaining = maxf(_pump_cooldown_remaining - delta, 0.0)


func apply_terrain_pump(lateral: Vector3, normal: Vector3, motion_delta: float, timer_delta: float) -> Vector3:
	if _pump_cooldown_remaining > 0.0:
		return lateral
	if not is_rolling and _pump_previous_normal == Vector3.ZERO:
		return lateral
	var frame: int = Engine.get_physics_frames()
	if _pump_sample_frame != frame - 1:
		_reset_pump()
	_pump_sample_frame = frame
	var speed: float = lateral.length()
	var reference_speed: float = owner_player.run_top_speed
	if speed < maxf(reference_speed * pump_min_speed_fraction, 0.01) or normal.is_zero_approx():
		_reset_pump()
		return lateral
	if _pump_previous_normal == Vector3.ZERO:
		if is_rolling:
			_pump_previous_normal = normal
			_pump_distance = maxf(owner_player.get_main_collision_world_radius(), 0.1) * pump_bend_distance
		return lateral

	_pump_release_age += timer_delta
	_pump_bend_age += timer_delta
	if not is_rolling and _pump_release_frame == frame:
		_pump_release_age = 0.0
	if (not is_rolling and _pump_release_age > pump_timing_window) or (is_rolling and is_finite(_pump_release_age)):
		_reset_pump()
		return lateral

	# Signed forward curvature excludes steering on a constant plane and convex crests.
	var direction: Vector3 = lateral / speed
	var bend: float = (_pump_previous_normal - normal).dot(direction)
	_pump_previous_normal = normal
	var threshold: float = sin(deg_to_rad(pump_bend_degrees))
	var retention: float = exp(-speed * motion_delta / _pump_distance)
	_pump_bend = clampf(_pump_bend * retention + bend, 0.0, threshold * 2.0)
	if bend > 0.0001 and _pump_bend >= threshold:
		_pump_bend_age = 0.0
	if is_rolling or _pump_bend_age > pump_timing_window:
		return lateral

	var timing: float = maxf(_pump_release_age, _pump_bend_age) / pump_timing_window
	var full_gain: float = reference_speed * pump_boost_limit_fraction
	var gain: float = minf(speed * pump_speed_fraction, full_gain) * lerpf(1.0, 0.5, timing)
	_reset_pump()
	_pump_cooldown_remaining = pump_cooldown
	owner_player.register_combo_feat(&"terrain_pump", "Pumping", pump_score, pump_combo_time)
	owner_player.play_launch_feedback(gain, full_gain)
	return lateral + direction * gain


func _can_start_roll() -> bool:
	if not owner_player.get_automation_controller().motion.allows(&"roll"):
		return false
	if owner_player._is_dead or owner_player._hurt_active or owner_player._local_pause_enabled or owner_player._ui_input_blocked or owner_player._debug_mode:
		return false
	if owner_player.has_method("is_surface_roll_blocked") and owner_player.is_surface_roll_blocked():
		return false
	if not owner_player.is_surface_roll_forced() and not _route_policy_allows({"source_action": _get_current_source_action()}):
		return false
	if owner_player._spring_action_lock_timer > 0.0 or owner_player._spring_movement_lock_timer > 0.0:
		return false
	if owner_player._spring_align_timer > 0.0:
		return false
	if owner_player._rail_active or owner_player._rail_switch_active or owner_player._spline_active:
		return false
	if owner_player._homing_active:
		return false
	if owner_player._bounce_state != owner_player.BounceState.NONE:
		return false
	return true


func _can_continue_roll() -> bool:
	if owner_player.has_method("is_surface_roll_blocked") and owner_player.is_surface_roll_blocked():
		return false
	if owner_player._spring_action_lock_timer > 0.0 or owner_player._spring_movement_lock_timer > 0.0:
		return false
	if owner_player._spring_align_timer > 0.0:
		return false
	if owner_player._rail_active or owner_player._rail_switch_active or owner_player._spline_active:
		return false
	if owner_player._homing_active:
		return false
	if owner_player._bounce_state != owner_player.BounceState.NONE:
		return false
	return true


func _set_rolling(rolling_now: bool, action_transition: bool = false) -> void:
	if rolling_now and owner_player and (owner_player._rail_active or owner_player._rail_switch_active):
		return
	if not rolling_now:
		spindash_roll_remaining = 0.0
	if rolling_now or action_transition:
		_collision_uncurl_requested = false
	if is_rolling == rolling_now:
		return
	if not rolling_now and not action_transition and owner_player != null:
		if owner_player.has_method("try_uncurl_with_wall_recovery") and not owner_player.try_uncurl_with_wall_recovery():
			_collision_uncurl_requested = true
			return
	_collision_uncurl_requested = false
	is_rolling = rolling_now
	if not rolling_now:
		_roll_input_held = false
	_notify_roll_changed(is_rolling)


func resolve_collision_uncurl_after_movement() -> bool:
	if not _collision_uncurl_requested or not is_rolling or owner_player == null:
		return false
	_collision_uncurl_requested = false
	if owner_player._active_action != self or not owner_player.attached:
		return false
	if owner_player._hurt_active or owner_player._spindash_charging:
		return false
	_set_rolling(false)
	_clear_active_roll()
	return not is_rolling


func _end_roll_if_active() -> void:
	routed_toggle_active = false
	if not is_rolling:
		return
	_set_rolling(false)
	_clear_active_roll()


func clear_for_rail() -> void:
	clear_for_movement_transition()


func clear_for_movement_transition() -> void:
	routed_toggle_active = false
	_set_rolling(false, true)
	_clear_active_roll()


func _clear_active_roll() -> void:
	if owner_player == null:
		return
	if is_rolling:
		return
	if not owner_player.has_method("get_current_action_id"):
		return
	if owner_player.get_current_action_id() != action_id:
		return
	if owner_player.has_method("clear_active_action"):
		owner_player.clear_active_action()


func _route_policy_allows(context: Dictionary = {}) -> bool:
	var source_action: StringName = _get_policy_source_action(context)
	if owner_player != null and owner_player.has_method("has_character_profile_route_channel"):
		if bool(owner_player.call("has_character_profile_route_channel", action_id, CharacterProfileManager.ROUTE_EVENT_POLICY)):
			return bool(owner_player.call("is_character_profile_action_allowed", action_id, source_action))
	if uses_authoritative_profile_routes():
		return true
	if routes.is_empty():
		return true
	var has_policy: bool = false
	var allow_match: bool = false
	var has_allow_list: bool = false
	for route_resource: Resource in routes:
		if not (route_resource is AbilityRoute):
			continue
		var route: AbilityRoute = route_resource
		if route == null or not route.enabled:
			continue
		if route.target_action != NodePath():
			continue
		if route.trigger_input != &"":
			continue
		has_policy = true
		for blocked_source: StringName in route.blocked_source_actions:
			if blocked_source == source_action:
				return false
		if route.allowed_source_actions.is_empty():
			allow_match = true
			continue
		has_allow_list = true
		for allowed_source: StringName in route.allowed_source_actions:
			if allowed_source == source_action:
				allow_match = true
				break
	if not has_policy:
		return true
	if has_allow_list:
		return allow_match
	return true


func _get_policy_source_action(context: Dictionary = {}) -> StringName:
	if context.has("source_action"):
		return StringName(context.get("source_action", &""))
	return _get_current_source_action()


func _get_current_source_action() -> StringName:
	if owner_player == null:
		return &""
	if owner_player.has_method("get_current_action_id"):
		var current_action_id: StringName = owner_player.get_current_action_id()
		if current_action_id != &"":
			return current_action_id
	if bool(owner_player.get("attached")):
		return &"grounded"
	return &"fall"


func _apply_skydive_roll_lockout(context: Dictionary = {}) -> void:
	if owner_player == null:
		return
	if StringName(context.get("source_action", &"")) != &"skydive":
		return
	if owner_player.has_method("set_spindash_roll_route_lockout"):
		owner_player.set_spindash_roll_route_lockout(skydive_roll_spindash_lockout)


func _notify_roll_changed(rolling_now: bool) -> void:
	if rolling_now and owner_player.has_method("_trigger_anim_command"):
		var spindash_action = owner_player._spindash_action
		if spindash_action == null or not spindash_action.is_charging:
			owner_player.play_action_command_if_exists(&"roll")
	if owner_player.has_method("_notify_buddy_leader_roll_changed"):
		owner_player._notify_buddy_leader_roll_changed(rolling_now)
