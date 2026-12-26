extends RefCounted
class_name PlayerAnimation

# SUMMARY:
# - Animation helpers for PlayerController, isolated from gameplay logic.
# - Reads player state (velocity, flags, model orientation) and writes AnimationTree params.
# - BRIDGE: PlayerModel updates visual_up and model_root orientation; this module reads them
#   for blend calculations and model-relative momentum.

const SM_BASE: String = "parameters/StateMachine"
const SM_GROUND: String = SM_BASE + "/GROUND_MACHINE"
const JUMP_FALL_BLEND_CONDITION: String = "conditions/UseFallBlendForJump"
const NOT_JUMP_FALL_BLEND_CONDITION: String = "conditions/NotUseFallBlendForJump"
const RAIL_SWITCH_ANIM_DURATION: float = 0.5
const RAIL_GRIND: String = SM_BASE + "/RAIL/GRIND"
const TURN_MODE_INTENTION: int = 1
const TURN_MODE_HYBRID: int = 2

var _owner: Node = null
var _jog_intent: float = 0.0
var _uphill_struggle: float = 0.0
var _anim_param_cache: Dictionary = {}
var _anim_param_types: Dictionary = {}
var _anim_value_cache: Dictionary = {}
var _anim_playback_cache: Dictionary = {}
var _cached_tree: AnimationTree = null
var _cached_root: AnimationRootNode = null
var _anim_properties_cached: bool = false
var _movement_time_name_cache: Dictionary = {}
var _anim_turn_raw: float = 0.0
var _anim_turn_smooth: float = 0.0
var _anim_turn_prev_lateral_dir: Vector3 = Vector3.ZERO
var _anim_turn_prev_up: Vector3 = Vector3.UP
var _anim_turn_last_side: float = 1.0
var _anim_turn_offset_deg: float = 0.0
var _fall_blend_smoothed: Vector2 = Vector2.ZERO
var _fall_blend_initialized: bool = false
var _rail_lean_blend: float = 0.0
var _rail_crouch_blend: float = 0.0
var _movement_time_exclusion_pattern: RegEx = RegEx.new()
var _network_tree_id: int = 0
var _network_playback_paths: Array[String] = []
var _network_value_paths: Array[String] = []
var _network_puppet_tree_id: int = 0
var _network_oneshot_states: Dictionary = {}
var _network_authority_tree_root: AnimationRootNode = null


func _init(owner: Node) -> void:
	_owner = owner
	_movement_time_exclusion_pattern.compile("(?i)_movement-time-scale\\s*=\\s*(false|0|no|off)(?=$|[\\s;_])")


func dispose() -> void:
	if is_instance_valid(_cached_tree) and _cached_tree.property_list_changed.is_connected(_invalidate_animation_cache):
		_cached_tree.property_list_changed.disconnect(_invalidate_animation_cache)
	if _cached_root and _cached_root.changed.is_connected(_invalidate_animation_cache):
		_cached_root.changed.disconnect(_invalidate_animation_cache)
	_cached_tree = null
	_cached_root = null
	_owner = null
	_invalidate_animation_cache()
	_movement_time_name_cache.clear()


func _invalidate_animation_cache() -> void:
	_anim_param_cache.clear()
	_anim_param_types.clear()
	_anim_value_cache.clear()
	_anim_playback_cache.clear()
	_anim_properties_cached = false
	_network_tree_id = 0


func _sync_animation_cache(tree: AnimationTree) -> void:
	if tree == _cached_tree and tree.tree_root == _cached_root:
		return
	if is_instance_valid(_cached_tree) and _cached_tree.property_list_changed.is_connected(_invalidate_animation_cache):
		_cached_tree.property_list_changed.disconnect(_invalidate_animation_cache)
	if _cached_root and _cached_root.changed.is_connected(_invalidate_animation_cache):
		_cached_root.changed.disconnect(_invalidate_animation_cache)
	_cached_tree = tree
	_cached_root = tree.tree_root
	tree.property_list_changed.connect(_invalidate_animation_cache)
	if _cached_root:
		_cached_root.changed.connect(_invalidate_animation_cache)
	_invalidate_animation_cache()
	_refresh_owner_playbacks(tree)


func _node_excludes_movement_time(node: AnimationNode) -> bool:
	var label: String = node.resource_name
	if not _movement_time_name_cache.has(label):
		_movement_time_name_cache[label] = _movement_time_exclusion_pattern.search(label) != null
	return _movement_time_name_cache[label]


func capture_network_snapshot() -> Dictionary:
	var snapshot: Dictionary = {}
	var tree: AnimationTree = _owner.anim_tree
	if tree == null:
		return snapshot
	_refresh_network_paths(tree)
	var states: Dictionary = {}
	var values: Array = []
	for path: String in _network_playback_paths:
		var playback: AnimationNodeStateMachinePlayback = tree.get(path) as AnimationNodeStateMachinePlayback
		if playback != null:
			states[path] = playback.get_current_node()
	var seeks: Dictionary[String, String] = _owner.get_animation_director().get_network_seeks()
	for path: String in _network_value_paths:
		values.append(_owner.get_animation_director().capture_seek_position(seeks[path]) if seeks.has(path) else tree.get(path))
	snapshot["states"] = states
	snapshot["values"] = values
	return snapshot


func apply_network_snapshot(states: Dictionary, values: Array) -> void:
	var tree: AnimationTree = _owner.anim_tree
	if tree == null:
		return
	_prepare_network_puppet_tree(tree)
	_sync_animation_cache(tree)
	_anim_value_cache.clear()
	_refresh_network_paths(tree)
	var seeks: Dictionary[String, float] = {}
	for index: int in mini(values.size(), _network_value_paths.size()):
		var path: String = _network_value_paths[index]
		if path.ends_with("/seek_request"):
			seeks[path] = maxf(float(values[index]), 0.0)
		elif path.ends_with("/current_state"):
			if tree.get(path) != values[index]:
				tree.set(path.get_base_dir() + "/transition_request", values[index])
		elif path.ends_with("/active"):
			var active: bool = bool(values[index])
			if bool(_network_oneshot_states.get(path, false)) != active:
				var request_path: String = path.get_base_dir() + "/request"
				tree.set(request_path, AnimationNodeOneShot.ONE_SHOT_REQUEST_FIRE if active else AnimationNodeOneShot.ONE_SHOT_REQUEST_ABORT)
			_network_oneshot_states[path] = active
		elif tree.get(path) != values[index]:
			tree.set(path, values[index])
	var paths: Array[String] = []
	for path: String in states:
		paths.append(path)
	paths.sort_custom(func(a: String, b: String) -> bool: return a.length() < b.length())
	var brake_reversal_started: bool = false
	for path: String in paths:
		if not _anim_param_exists(path):
			continue
		var state_path: String = path.get_base_dir()
		var parent_path: String = state_path.get_base_dir() + "/playback"
		if states.has(parent_path) and StringName(states[parent_path]) != StringName(state_path.get_file()):
			continue
		var state: StringName = StringName(states[path])
		if state == &"":
			continue
		var playback: AnimationNodeStateMachinePlayback = tree.get(path) as AnimationNodeStateMachinePlayback
		if playback != null and playback.get_current_node() != state:
			playback.start(state)
			if path == PlayerAnimationMotionBackend.GROUND + "/playback" and state == PlayerAnimationMotionBackend.BRAKE_REVERSAL_STATE:
				brake_reversal_started = true
	if brake_reversal_started or not seeks.is_empty():
		tree.advance(0.0)
		for path: String in seeks:
			tree.set(path, seeks[path])
	if brake_reversal_started and _owner.model_root:
		_owner.model_root.reset_physics_interpolation()


func _prepare_network_puppet_tree(tree: AnimationTree) -> void:
	if _network_puppet_tree_id == tree.get_instance_id():
		return
	_network_puppet_tree_id = tree.get_instance_id()
	if tree.tree_root:
		_network_authority_tree_root = tree.tree_root
		tree.tree_root = tree.tree_root.duplicate_deep(Resource.DEEP_DUPLICATE_ALL) as AnimationRootNode
		_disable_network_auto_transitions(tree.tree_root)
	_invalidate_animation_cache()
	_network_tree_id = 0
	_refresh_owner_playbacks(tree)


func restore_authority_tree() -> void:
	var tree: AnimationTree = _owner.anim_tree
	if tree and _network_authority_tree_root:
		tree.tree_root = _network_authority_tree_root
	_network_authority_tree_root = null
	_network_puppet_tree_id = 0
	_network_tree_id = 0
	_network_oneshot_states.clear()
	_invalidate_animation_cache()
	if tree:
		_refresh_owner_playbacks(tree)


func _refresh_owner_playbacks(tree: AnimationTree) -> void:
	_owner.anim_state = tree.get(SM_BASE + "/playback") as AnimationNodeStateMachinePlayback
	_owner.ground_state = tree.get(_owner.get_animation_director().get_motion_backend().ground_path() + "/playback") as AnimationNodeStateMachinePlayback


func _disable_network_auto_transitions(node: AnimationNode) -> void:
	if node is AnimationNodeStateMachine:
		var machine: AnimationNodeStateMachine = node as AnimationNodeStateMachine
		for index: int in machine.get_transition_count():
			machine.get_transition(index).advance_mode = AnimationNodeStateMachineTransition.ADVANCE_MODE_DISABLED
		for name: StringName in machine.get_node_list():
			_disable_network_auto_transitions(machine.get_node(name))
	elif node is AnimationNodeBlendTree:
		var blend_tree: AnimationNodeBlendTree = node as AnimationNodeBlendTree
		for name: StringName in blend_tree.get_node_list():
			_disable_network_auto_transitions(blend_tree.get_node(name))
	elif node is AnimationNodeBlendSpace1D or node is AnimationNodeBlendSpace2D:
		for index: int in node.get_blend_point_count():
			_disable_network_auto_transitions(node.get_blend_point_node(index))


func _refresh_network_paths(tree: AnimationTree) -> void:
	_sync_animation_cache(tree)
	var tree_id: int = tree.get_instance_id()
	if _network_tree_id == tree_id:
		return
	_network_tree_id = tree_id
	_network_playback_paths.clear()
	_network_value_paths.clear()
	var seeks: Dictionary[String, String] = _owner.get_animation_director().get_network_seeks()
	for property: Dictionary in tree.get_property_list():
		var path: String = String(property.get("name", ""))
		if not path.begins_with("parameters/"):
			continue
		if path.ends_with("/playback"):
			_network_playback_paths.append(path)
		elif path.contains("/conditions/") or path.ends_with("/blend_position") or path.ends_with("/blend_amount") or path.ends_with("/scale") or path.ends_with("/active") or path.ends_with("/current_state") or seeks.has(path):
			_network_value_paths.append(path)
	_network_value_paths.sort()


func _get_owner_gravity_up() -> Vector3:
	if _owner != null and is_instance_valid(_owner) and _owner.has_method("get_gravity_up"):
		var gravity_up_value = _owner.call("get_gravity_up")
		if gravity_up_value is Vector3:
			var gravity_up: Vector3 = (gravity_up_value as Vector3).normalized()
			if gravity_up.length() >= 0.001:
				return gravity_up
	return Vector3.UP


func _update_animation(delta: float) -> void:
	var p = _owner
	if p == null or not is_instance_valid(p):
		_fall_blend_smoothed = Vector2.ZERO
		_fall_blend_initialized = false
		return
	
	var anim_tree: AnimationTree = p.anim_tree
	if anim_tree:
		_sync_animation_cache(anim_tree)
	var anim_state: AnimationNodeStateMachinePlayback = p.anim_state
	if anim_tree == null or anim_state == null:
		return
	var motion: PlayerAnimationMotionBackend = p.get_animation_director().get_motion_backend()
	var hierarchical_motion: bool = motion.is_enabled()
	var presentation = p.get_animation_director().get_action_backend()
	var hierarchical_actions: bool = presentation.is_enabled()
	if p._is_dead:
		_set_anim_bool_param("conditions/Grounded", p.attached)
		_set_anim_bool_param("conditions/Airborne", not p.attached)
		_set_anim_bool_param("conditions/Moving", false)
		_set_anim_bool_param("conditions/Falling", false)
		_set_anim_bool_param("conditions/Landing", false)
		_set_anim_bool_param("conditions/LandMoving", false)
		_safe_set_anim_param("MoveTimeScale/scale", _get_animation_movement_time_scale())
		return

	var rail_playback: AnimationNodeStateMachinePlayback = _get_rail_state_playback(anim_tree)
	if hierarchical_actions and p._rail_switch_active and not p._rail_switch_animation_started:
		presentation.start_rail_switch(p._rail_switch_animation_side)
	if p._rail_switch_active and not hierarchical_actions:
		p._pending_anim_command = &""
		p._pending_anim_crossfade = -1.0
		if not p._rail_switch_animation_started:
			var rail_switch_state: StringName = &"SWITCH_LEFT" if p._rail_switch_animation_side < 0.0 else &"SWITCH_RIGHT"
			anim_state.start(&"RAIL")
			if rail_playback != null:
				rail_playback.start(rail_switch_state)
			p._rail_switch_animation_started = true

	# Optimize: Capture state flags once for all checks this frame.
	var flags: int = p.state_flags

	# Force-enter the rail animation state when transitions miss.
	var spindash_rail_active: bool = (flags & p.STATE_SPINDASHRAIL) != 0 or (p._rail_active and p._spindash_charging)
	if not hierarchical_actions and (p._rail_active or p._rail_switch_active) and not spindash_rail_active and p.get_animation_director().get_current_state() != "RAIL":
		anim_state.travel("RAIL")
	
	# Force-enter GROUND_MACHINE if grounded and not in any other override state.
	var grounded: bool = p.attached
	var landing_entry_pending: bool = grounded and p._landing_animation_pending
	var st_spring: bool = (flags & (p.STATE_SPRING | p.STATE_SPLINE)) != 0
	var st_hard_land: bool = p.is_ground_hit_hard()
	var st_jump: bool = (flags & p.STATE_JUMPING) != 0
	var st_fall: bool = (flags & p.STATE_FALLING) != 0 or p._current_action_id == &"fall"
	var st_roll: bool = (flags & p.STATE_ROLL) != 0
	var st_spindash: bool = (flags & p.STATE_SPINDASH) != 0
	var st_drift: bool = (flags & p.STATE_DRIFT) != 0
	var st_skydive: bool = (flags & p.STATE_SKYDIVE) != 0
	var st_landing_animation_override: bool = p.has_action_landing_animation_override()
	var st_carry_anim: bool = p.has_method("is_carry_animation_locked") and bool(p.call("is_carry_animation_locked"))
	var fall_blend_jump_active: bool = (
		not grounded
		and st_jump
		and (flags & p.STATE_JUMP_FALL_BLEND) != 0
	)
	
	var in_override_state: bool = p._rail_active or p._rail_switch_active or st_spring or st_hard_land or st_jump or st_fall or st_roll or st_spindash or st_drift or st_skydive or st_landing_animation_override or st_carry_anim
	var landing_node: StringName = p.get_animation_director().get_current_state()
	var landing_animation_active: bool = (
		landing_node == &"To_Any_Grounded_State"
		or landing_node == &"LAND"
		or landing_node == &"LAND_MOVING"
		or landing_node == &"GAME_Land_Hard"
	)
	if not hierarchical_motion and (not grounded or st_landing_animation_override or (
		landing_node == &"LAND" or landing_node == &"LAND_MOVING" or landing_node == &"GAME_Land_Hard" or landing_node == &"GROUND_MACHINE"
	)):
		p._landing_animation_pending = false
		
	if not hierarchical_motion and grounded and not in_override_state and not landing_entry_pending and not landing_animation_active:
		if p.get_animation_director().get_current_state() != "GROUND_MACHINE":
			anim_state.travel("GROUND_MACHINE")

	# Step 1: Basic kinematics used by animations.
	var up: Vector3 = p._physics_up_last.normalized()
	if up.length() < 0.001:
		up = _get_owner_gravity_up()

	var animation_speed_scale: float = _get_speed_based_animation_scale()
	var animation_velocity: Vector3 = p.velocity * animation_speed_scale
	p._horizontal_speed = p._get_lateral_speed_for_anim()
	p._vertical_speed = p.velocity.dot(up)
	var speed: float = p._horizontal_speed * animation_speed_scale
	var vertical_speed: float = animation_velocity.dot(up)

	# Model-root-relative momentum for fall/landing blends.
	var mb: Basis = p.global_transform.basis
	if p.model_root != null:
		mb = p.model_root.global_transform.basis
	mb = mb.orthonormalized()
	var v_model: Vector3 = mb.transposed() * p.velocity
	p._model_vertical_momentum = v_model.y
	p._model_horizontal_momentum = Vector2(v_model.x, v_model.z).length()
	var configured_min: Vector2 = p.anim_fall_blend_min_position
	var configured_max: Vector2 = p.anim_fall_blend_max_position
	var fall_blend_min: Vector2 = Vector2(
		min(configured_min.x, configured_max.x),
		min(configured_min.y, configured_max.y)
	)
	var fall_blend_max: Vector2 = Vector2(
		max(configured_min.x, configured_max.x),
		max(configured_min.y, configured_max.y)
	)
	var fall_blend_target: Vector2 = Vector2(
		clamp(p._model_horizontal_momentum * animation_speed_scale, fall_blend_min.x, fall_blend_max.x),
		clamp(p._model_vertical_momentum * animation_speed_scale, fall_blend_min.y, fall_blend_max.y)
	)
	if not _fall_blend_initialized:
		_fall_blend_smoothed = fall_blend_target
		_fall_blend_initialized = true
	else:
		var fall_blend_speed: float = max(p.anim_fall_blend_smooth_speed, 0.0)
		if fall_blend_speed <= 0.0 or delta <= 0.0:
			_fall_blend_smoothed = fall_blend_target
		else:
			var s: float = 1.0 - exp(-fall_blend_speed * delta)
			_fall_blend_smoothed = _fall_blend_smoothed.lerp(fall_blend_target, s)

	var land_moving: bool = landing_entry_pending and p.should_play_moving_landing_animation()

	# Step 2: Animation conditions.
	var current_action_id: StringName = p._current_action_id
	
	_set_anim_bool_param("conditions/Grounded", grounded)
	_set_anim_bool_param("conditions/Airborne", not grounded)
	_set_anim_bool_param("conditions/Moving", (flags & p.STATE_MOVING) != 0)
	_set_anim_bool_param("conditions/Skidding", (flags & p.STATE_SKIDDING) != 0)
	
	# Action-based conditions
	_set_anim_bool_param("conditions/Drifting", st_drift)
	_set_anim_bool_param("conditions/NotDrifting", not st_drift)
	_set_anim_bool_param("conditions/DriftLeft", st_drift and p._get_drift_anim_direction() < 0)
	_set_anim_bool_param("conditions/DriftRight", st_drift and p._get_drift_anim_direction() > 0)
	_update_skydive_animation_latch(delta)
	_set_anim_bool_param("conditions/Skydiving", st_skydive)
	_set_anim_bool_param("conditions/SkydiveDiving", p._is_skydive_anim_diving())
	_set_anim_bool_param("conditions/SkydiveGliding", p._is_skydive_anim_gliding())
	_set_anim_bool_param("conditions/Rolling", (flags & p.STATE_ROLL) != 0)
	_set_anim_bool_param("conditions/Spindashing", (flags & p.STATE_SPINDASH) != 0)
	_set_anim_bool_param("conditions/NotSpindashing", not (flags & p.STATE_SPINDASH) != 0)
	_set_anim_bool_param("conditions/Jumping", (flags & p.STATE_JUMPING) != 0)
	var use_fall_blend_for_jump: bool = (
		fall_blend_jump_active
		or (not grounded and st_jump and vertical_speed < -max(p.fall_vertical_speed_threshold, 0.0))
	)
	_set_anim_bool_param(JUMP_FALL_BLEND_CONDITION, use_fall_blend_for_jump)
	_set_anim_bool_param(NOT_JUMP_FALL_BLEND_CONDITION, not use_fall_blend_for_jump)
	_set_anim_bool_param("conditions/Spring", (flags & (p.STATE_SPRING | p.STATE_SPLINE)) != 0)
	_set_anim_bool_param("conditions/HardLanding", st_hard_land)
	_safe_set_anim_param(SM_BASE + "/GAME_Land_Hard/blend_position", p.get_ground_hit_strength())
	
	var fall_threshold: float = max(p.fall_vertical_speed_threshold, 0.0)
	st_fall = (flags & p.STATE_FALLING) != 0 or current_action_id == &"fall"
	if not st_fall and not grounded and vertical_speed < -fall_threshold:
		var bounce_blocked: bool = (p._bounce_state == p.BounceState.BOUNCE)
		if not bounce_blocked:
			st_fall = true
	
	_set_anim_bool_param("conditions/Falling", st_fall)
	_set_anim_bool_param("conditions/Looping", (flags & p.STATE_LOOPING) != 0)
	_set_anim_bool_param("conditions/Landing", landing_entry_pending)
	_set_anim_bool_param("conditions/LandMoving", land_moving)
	_set_anim_bool_param("conditions/JumpDashing", (flags & p.STATE_JUMP_DASH) != 0)
	
	var st_spindash_airborne: bool = not grounded and (p._spindash_charging or p._spindash_pending_release)
	_set_anim_bool_param("conditions/SpindashAirborne", st_spindash_airborne)

	# Step 3: Blend positions and time scaling.
	_smooth_turn_amount(delta)
	_update_ground_blend(speed, delta)
	_safe_set_anim_param(SM_BASE + "/FallBlend/blend_position", _fall_blend_smoothed)

	var rail_animation_speed: float = p._rail_speed * animation_speed_scale
	_update_rail_animation(rail_animation_speed, delta)

	var current_state: StringName = p.get_animation_director().get_current_state()
	var move_time_scale: float = 1.0
	var rail_sub_state: StringName = &""
	if rail_playback != null:
		rail_sub_state = rail_playback.get_current_node()
	var rail_switch_anim_playing: bool = (
		p._rail_switch_active
		or (
			current_state == &"RAIL"
			and (rail_sub_state == &"SWITCH_LEFT" or rail_sub_state == &"SWITCH_RIGHT")
		)
	)

	var in_ground_move: bool = false
	if hierarchical_motion:
		in_ground_move = motion.is_ground_moving()
	if current_state == "GROUND_MACHINE" and p.ground_state != null:
		var sub_state = p.ground_state.get_current_node()
		if sub_state == "GroundMove" or String(sub_state).begins_with("GAME_Move"):
			in_ground_move = true

	if rail_switch_anim_playing:
		var switch_duration: float = max(p.rail_switch_max_duration, 0.001)
		move_time_scale = RAIL_SWITCH_ANIM_DURATION / switch_duration
	elif st_roll and not p._spindash_charging:
		var spd_roll: float = animation_velocity.length()
		var denom_roll: float = max(p.roll_anim_speed_for_max, 0.001)
		var t_roll: float = clamp(spd_roll / denom_roll, 0.0, 1.0)
		move_time_scale = lerp(p.roll_anim_min_scale, p.roll_anim_max_scale, t_roll)
	elif current_state == "RAIL" or current_state == "SPINDASHRAIL":
		if rail_sub_state == &"" or rail_sub_state == &"GRIND":
			var spd_rail: float = abs(rail_animation_speed)
			var denom_rail: float = max(p.rail_anim_speed_for_max, 0.001)
			var t_rail: float = clamp(spd_rail / denom_rail, 0.0, 1.0)
			move_time_scale = lerp(p.rail_anim_min_scale, p.rail_anim_max_scale, t_rail)
	elif st_drift:
		var steer_amount: float = p._get_drift_anim_steer_amount()
		var steer_scale: float = max(p.drift_anim_neutral_speed_scale, 0.0)
		if steer_amount < 0.0:
			steer_scale = lerp(
				max(p.drift_anim_neutral_speed_scale, 0.0),
				max(p.drift_anim_outward_speed_scale, 0.0),
				abs(steer_amount)
			)
		elif steer_amount > 0.0:
			steer_scale = lerp(
				max(p.drift_anim_neutral_speed_scale, 0.0),
				max(p.drift_anim_inward_speed_scale, 0.0),
				steer_amount
			)
		var drift_speed_denom: float = max(p.drift_anim_movement_speed_for_max, 0.001)
		var drift_speed_t: float = clamp(speed / drift_speed_denom, 0.0, 1.0)
		var movement_scale: float = lerp(
			max(p.drift_anim_movement_min_scale, 0.0),
			max(p.drift_anim_movement_max_scale, 0.0),
			drift_speed_t
		)
		move_time_scale = steer_scale * movement_scale
	elif in_ground_move:
		var speed_norm: float = 0.0
		var ground_anim_speed_for_max: float = p.run_top_speed
		if p.has_method("_get_ground_anim_speed_for_max"):
			ground_anim_speed_for_max = float(p.call("_get_ground_anim_speed_for_max"))
		if ground_anim_speed_for_max > 0.0:
			speed_norm = clamp(speed / ground_anim_speed_for_max, 0.0, 1.0)
		if p.anim_movespeed_scale_curve:
			move_time_scale = p.anim_movespeed_scale_curve.sample(speed)
		else:
			move_time_scale = lerp(p.anim_movespeed_min_scale, p.anim_movespeed_max_scale, speed_norm)

	var action_animation_scale: float = 1.0
	if p._active_action != null and is_instance_valid(p._active_action):
		action_animation_scale = max(p._active_action.get_animation_speed_multiplier(), 0.0)
	var playback_scale: float = move_time_scale * action_animation_scale * _get_animation_movement_time_scale()
	if hierarchical_motion:
		var motion_rate: float = playback_scale if p.anim_state.get_current_node() == &"Motion" else 1.0
		if motion.uses_landing_clock():
			motion_rate = maxf(p.animation_profile.action_playback_scale, 0.0) * action_animation_scale
		_safe_set_anim_param(PlayerAnimationMotionBackend.BASE + "/Clock/scale", motion_rate)
	if hierarchical_actions:
		presentation.set_clocks(playback_scale)
	_safe_set_anim_param("MoveTimeScale/scale", 1.0 if hierarchical_actions or (hierarchical_motion and current_state == &"Motion") else playback_scale)


func _update_rail_animation(rail_speed: float, delta: float) -> void:
	var p = _owner
	var direction_path: String = RAIL_GRIND + "/Direction/blend_amount"
	var balance_graph: bool = _anim_param_exists(p.get_animation_director().map_parameter(direction_path))
	var direction: float = 0.0
	if p._rail_active:
		direction = p._rail_travel_sign if balance_graph else clampf(rail_speed / maxf(p.rail_anim_dir_speed_for_full, 0.001), -1.0, 1.0)
	var smoothing: float = p.rail_anim_dir_smooth_speed
	var direction_weight: float = clampf(smoothing * delta, 0.0, 1.0) if smoothing > 0.0 else 1.0
	p._rail_anim_dir_smoothed = lerpf(p._rail_anim_dir_smoothed, direction, direction_weight)
	if balance_graph:
		var lean: float = 0.0
		var crouch: float = 0.0
		var panic: float = 0.0
		if p._rail_active:
			panic = p._rail_panic_error
			lean = clampf(p._rail_lean_input + p._rail_balance_error * 0.35, -1.0, 1.0)
			crouch = 1.0 if p._rail_crouching else 0.0
		_rail_lean_blend = move_toward(_rail_lean_blend, lean, 12.0 * delta)
		_rail_crouch_blend = move_toward(_rail_crouch_blend, crouch, 8.0 * delta)
		var pose: Vector2 = Vector2(_rail_lean_blend, _rail_crouch_blend)
		_safe_set_anim_param(RAIL_GRIND + "/Forwards/blend_position", pose)
		_safe_set_anim_param(RAIL_GRIND + "/Backwards/blend_position", pose)
		_safe_set_anim_param(direction_path, (p._rail_anim_dir_smoothed + 1.0) * 0.5)
		_safe_set_anim_param(RAIL_GRIND + "/PanicSide/blend_amount", 1.0 if panic > 0.0 else 0.0)
		_safe_set_anim_param(RAIL_GRIND + "/Panic/blend_amount", smoothstep(0.0, 0.88, absf(panic)))
		return

	var speed_target: float = clampf(absf(rail_speed), 0.0, maxf(p.anim_speed_blend_max, 0.01)) if p._rail_crouching else 0.0
	var speed_smoothing: float = p.rail_anim_blend_smooth_speed
	if not p._rail_active:
		p._rail_anim_speed_smoothed = 0.0
	elif speed_smoothing <= 0.0:
		p._rail_anim_speed_smoothed = speed_target
	else:
		p._rail_anim_speed_smoothed = move_toward(p._rail_anim_speed_smoothed, speed_target, speed_smoothing * delta)
	var legacy_pose: Vector2 = Vector2(p._rail_anim_speed_smoothed, p._rail_anim_dir_smoothed)
	_safe_set_anim_param(RAIL_GRIND + "/blend_position", legacy_pose)
	_safe_set_anim_param(SM_BASE + "/RAIL/blend_position", legacy_pose)


func _get_speed_based_animation_scale() -> float:
	# Stored velocity uses movement-clock units.
	return 1.0 if _owner.anim_speed_logic_compensation_enabled else _owner.get_movement_time_scale()


func _get_animation_movement_time_scale() -> float:
	var p = _owner
	var movement_scale: float = p.get_movement_time_scale()
	if movement_scale == 1.0 or p.is_movement_time_scale_debuff_active():
		return movement_scale
	var tree: AnimationTree = p.anim_tree
	if tree and tree.tree_root:
		var presentation = p.get_animation_director().get_action_backend()
		if presentation.is_enabled() and p.anim_state and p.get_animation_director().get_current_state() != &"Motion":
			var active: AnimationNode = presentation.active_node()
			return 1.0 if active and _node_excludes_movement_time(active) else movement_scale
		var motion: PlayerAnimationMotionBackend = p.get_animation_director().get_motion_backend()
		if motion.is_enabled() and p.anim_state and p.get_animation_director().get_current_state() == &"Motion":
			var family: StringName = motion.get_family()
			if family != &"":
				var motion_node: AnimationNodeBlendTree = p._get_main_animation_state_machine().get_node(&"Motion")
				if _is_movement_time_excluded(motion_node.get_node(family), PlayerAnimationMotionBackend.BASE + "/" + String(family), tree):
					return 1.0
			return movement_scale
		var root: AnimationNode = tree.tree_root
		if _node_excludes_movement_time(root):
			return 1.0
		# MoveTimeScale controls the main state machine, excluding independent overlays.
		if root is AnimationNodeBlendTree:
			var blend_tree: AnimationNodeBlendTree = root as AnimationNodeBlendTree
			if blend_tree.has_node(&"StateMachine"):
				root = blend_tree.get_node(&"StateMachine")
				if _is_movement_time_excluded(root, SM_BASE, tree):
					return 1.0
		elif _is_movement_time_excluded(root, "parameters", tree):
			return 1.0
	return movement_scale


func _is_movement_time_excluded(node: AnimationNode, parameter_path: String, tree: AnimationTree) -> bool:
	if not node:
		return false
	if _node_excludes_movement_time(node):
		return true
	if node is AnimationNodeStateMachine:
		var machine: AnimationNodeStateMachine = node as AnimationNodeStateMachine
		var playback: AnimationNodeStateMachinePlayback = tree.get(parameter_path + "/playback") as AnimationNodeStateMachinePlayback
		if not playback:
			return false
		var state: StringName = playback.get_current_node()
		if state != &"" and machine.has_node(state):
			return _is_movement_time_excluded(machine.get_node(state), parameter_path + "/" + String(state), tree)
	elif node is AnimationNodeBlendTree:
		var blend_tree: AnimationNodeBlendTree = node as AnimationNodeBlendTree
		for child_name: StringName in blend_tree.get_node_list():
			if _is_movement_time_excluded(blend_tree.get_node(child_name), parameter_path + "/" + String(child_name), tree):
				return true
	elif node is AnimationNodeBlendSpace1D:
		var blend_space: AnimationNodeBlendSpace1D = node as AnimationNodeBlendSpace1D
		for point_index: int in range(blend_space.get_blend_point_count()):
			if _is_movement_time_excluded(blend_space.get_blend_point_node(point_index), parameter_path, tree):
				return true
	elif node is AnimationNodeBlendSpace2D:
		var blend_space: AnimationNodeBlendSpace2D = node as AnimationNodeBlendSpace2D
		for point_index: int in range(blend_space.get_blend_point_count()):
			if _is_movement_time_excluded(blend_space.get_blend_point_node(point_index), parameter_path, tree):
				return true
	return false


func _get_rail_state_playback(anim_tree: AnimationTree) -> AnimationNodeStateMachinePlayback:
	var rail_playback_path: String = _owner.get_animation_director().map_parameter(SM_BASE + "/RAIL/playback")
	if not _anim_param_exists(rail_playback_path):
		return null
	if not _anim_playback_cache.has(rail_playback_path):
		_anim_playback_cache[rail_playback_path] = anim_tree.get(rail_playback_path)
	return _anim_playback_cache[rail_playback_path] as AnimationNodeStateMachinePlayback


func _update_skydive_animation_latch(delta: float) -> void:
	var p = _owner
	if p == null or not is_instance_valid(p):
		return
	if p.get_animation_director().get_action_backend().is_enabled():
		return
	if p._skydive_anim_exit_timer > 0.0:
		p._skydive_anim_exit_timer = max(p._skydive_anim_exit_timer - max(delta, 0.0), 0.0)
		var in_skydive_machine: bool = p.anim_state != null and p.get_animation_director().get_current_state() == &"SKYDIVE_MACHINE"
		if p._current_action_id != &"skydive" and not in_skydive_machine:
			p._skydive_anim_phase = p.SKYDIVE_ANIM_NONE
			p._skydive_anim_exit_timer = 0.0
		elif p._skydive_anim_exit_timer <= 0.0 and p._current_action_id != &"skydive":
			p._skydive_anim_phase = p.SKYDIVE_ANIM_NONE


func _safe_set_anim_param(path: String, value) -> void:
	# Commands remain write-through; persistent parameters use change detection.
	var p = _owner
	if p == null or not is_instance_valid(p):
		return
	var anim_tree: AnimationTree = p.anim_tree
	if anim_tree == null:
		return

	var full_path: String = path
	if not full_path.begins_with("parameters/"):
		full_path = "parameters/" + full_path
	full_path = p.get_animation_director().get_motion_backend().map_parameter(full_path)
	full_path = p.get_animation_director().map_parameter(full_path)

	if not _anim_param_exists(full_path):
		return

	var is_command: bool = full_path.ends_with("/request")
	if not is_command and _anim_value_cache.has(full_path) and typeof(_anim_value_cache[full_path]) == typeof(value) and _anim_value_cache[full_path] == value:
		if full_path != String(p.carry_hold_blend_parameter):
			return

	var current_type: int = int(_anim_param_types.get(full_path, TYPE_NIL))
	var new_type: int = typeof(value)
	var numeric_types: bool = (current_type == TYPE_INT or current_type == TYPE_FLOAT) and (new_type == TYPE_INT or new_type == TYPE_FLOAT)
	if current_type != TYPE_NIL and current_type != new_type and not numeric_types:
		return

	anim_tree.set(full_path, value)
	if not is_command:
		_anim_value_cache[full_path] = value


func _anim_values_compatible(current_value: Variant, new_value: Variant) -> bool:
	var current_type: int = typeof(current_value)
	var new_type: int = typeof(new_value)
	if current_type == TYPE_NIL:
		return true
	if current_type == new_type:
		return true
	var current_is_number: bool = current_type == TYPE_INT or current_type == TYPE_FLOAT
	var new_is_number: bool = new_type == TYPE_INT or new_type == TYPE_FLOAT
	return current_is_number and new_is_number


func _update_ground_blend(speed: float, delta: float) -> void:
	var p = _owner
	var profile: PlayerAnimationProfile = p.animation_profile
	var blend_speed: float = speed
	if profile and profile.input_based_gait:
		var jogging: bool = p._move_input != Vector2.ZERO and not p._walk_input_held
		var target: float = 1.0 if jogging else 0.0
		var step: float = delta / profile.gait_blend_duration if profile.gait_blend_duration > 0.0 else 1.0
		var state: StringName = p.ground_state.get_current_node() if p.ground_state else &""
		if state == &"GroundMove" or state == &"IDLE_TO_MOVE":
			_jog_intent = move_toward(_jog_intent, target, step)
		else:
			_jog_intent = target
		_safe_set_anim_param(SM_GROUND + "/IDLE_TO_MOVE/blend_position", _jog_intent)

		# Skip the constant walk region during a gait change.
		if _jog_intent > 0.0 and speed < profile.jog_blend_speed:
			var walk_speed: float = minf(profile.walk_blend_speed, profile.jog_blend_speed)
			blend_speed = lerpf(maxf(speed, walk_speed), profile.jog_blend_speed, _jog_intent)

		var struggle: float = 0.0
		if jogging and p.attached and speed <= profile.jog_blend_speed:
			var up: Vector3 = p._physics_up_last.normalized()
			var push: Vector3 = p._move_direction.slide(up).normalized()
			var angle: float = profile.uphill_struggle_angle
			var full_angle: float = minf(angle + 15.0, 90.0)
			struggle = smoothstep(sin(deg_to_rad(angle)), sin(deg_to_rad(full_angle)), push.dot(_get_owner_gravity_up()))
		_uphill_struggle = move_toward(_uphill_struggle, struggle, step)
		_safe_set_anim_param(SM_GROUND + "/GroundMove/Jog/blend_position", _uphill_struggle)
	_safe_set_anim_param(SM_GROUND + "/GroundMove/blend_position", Vector2(blend_speed, _anim_turn_smooth))


func _update_locomotion_anim(delta: float) -> void:
	# SUMMARY: Optional locomotion blend based on turn and speed.
	# STEPS:
	# - Step 1: Compute raw and smoothed turn values.
	# - Step 2: Derive lateral speed and normalized speed param.
	# - Step 3: Write blend positions and basic conditions.
	var p
	p = _owner
	if p == null or not is_instance_valid(p):
		return
	var anim_tree: AnimationTree = p.anim_tree
	var anim_state: AnimationNodeStateMachinePlayback = p.anim_state
	if anim_tree == null or anim_state == null:
		return

	_update_turn_amount(delta)

	var up: Vector3 = p._physics_up_last.normalized()
	if up.length() < 0.001:
		up = _get_owner_gravity_up()

	var v: Vector3 = p.velocity * _get_speed_based_animation_scale()
	var vertical: float = v.dot(up)
	var lateral: Vector3 = v - up * vertical
	var lateral_speed: float = lateral.length()

	_update_ground_blend(lateral_speed, delta)

	var grounded: bool = p.attached
	_set_anim_bool_param("conditions/Grounded", grounded)
	_set_anim_bool_param("conditions/Moving", lateral_speed > 0.5)

func _update_turn_amount(delta: float) -> void:
	_sample_turn_amount(delta)
	_smooth_turn_amount(delta)


func _sample_turn_amount(delta: float) -> void:
	if not is_instance_valid(_owner):
		_reset_turn_amount()
		return
	if delta <= 0.0:
		return
	var p: Node = _owner
	if not p.attached:
		_reset_turn_amount()
		return
	var up: Vector3 = p._physics_up_last.normalized()
	if up.length_squared() < 0.000001:
		up = _get_owner_gravity_up()
	var v: Vector3 = p.velocity * _get_speed_based_animation_scale()
	var lateral: Vector3 = v.slide(up)
	var lateral_speed: float = lateral.length()
	if lateral_speed < maxf(p.anim_turn_min_speed, 0.001):
		_anim_turn_prev_lateral_dir = Vector3.ZERO
		_anim_turn_raw = 0.0
		_anim_turn_offset_deg = 0.0
		if p.anim_turn_reset_below_min_speed:
			_anim_turn_smooth = 0.0
		return
	var lateral_dir: Vector3 = lateral / lateral_speed
	var previous: Vector3 = _transport_turn_heading(_anim_turn_prev_lateral_dir, _anim_turn_prev_up, up)
	var target: float = 0.0
	var intent_target: float = 0.0
	var correction: float = p.anim_turn_correction_angle_deg if p.anim_turn_mode == TURN_MODE_HYBRID else 0.0
	var intention_mode: bool = (p.anim_turn_mode == TURN_MODE_INTENTION or p.anim_turn_mode == TURN_MODE_HYBRID) and p._network_is_local_authority()
	if intention_mode:
		var strength: float = clampf(p._move_input.length(), 0.0, 1.0)
		var intent: Vector3 = (p._control_forward * p._move_input.y + p._control_right * p._move_input.x).slide(up)
		var deadzone: float = clampf(p.anim_turn_intent_strength_deadzone, 0.0, 0.95)
		if strength > deadzone and intent.length_squared() >= 0.000001:
			var reference: Vector3 = previous if previous.length_squared() >= 0.000001 else lateral_dir
			var preferred_side: float = -signf(p._move_input.x) if absf(p._move_input.x) > 0.001 else _anim_turn_last_side
			var angle: float = _signed_turn_angle(reference, intent.normalized(), up, preferred_side)
			if correction > 0.0 and PI - absf(angle) <= deg_to_rad(correction):
				angle = _anim_turn_last_side * absf(angle)
			# A correction can span both sides of the neutral heading.
			var start_angle: float = maxf(p.anim_turn_intent_start_angle_deg, 2.0 * correction)
			var amount: float = _turn_activation_weight(absf(rad_to_deg(angle)), start_angle, p.anim_turn_intent_full_angle_deg)
			var analog: float = pow(clampf((strength - deadzone) / (1.0 - deadzone), 0.0, 1.0), maxf(p.anim_turn_intent_strength_exponent, 0.1))
			intent_target = signf(angle) * amount * analog
	if (not intention_mode or p.anim_turn_mode == TURN_MODE_HYBRID) and previous.length_squared() >= 0.000001:
		var angle: float = _signed_turn_angle(previous, lateral_dir, up, _anim_turn_last_side)
		var change: float = rad_to_deg(angle)
		var rate: float = absf(change) / delta
		if correction > 0.0:
			# Accumulate sustained turns and cancel alternating corrections.
			var full_angle: float = 2.0 * correction
			_anim_turn_offset_deg = clampf(_anim_turn_offset_deg + change, -full_angle, full_angle)
			rate *= smoothstep(correction, full_angle, signf(change) * _anim_turn_offset_deg)
		else:
			_anim_turn_offset_deg = 0.0
		target = signf(change) * _turn_activation_weight(rate, p.anim_turn_start_rate_deg_per_sec, p.anim_turn_full_rate_deg_per_sec)
	else:
		_anim_turn_offset_deg = 0.0
	if intention_mode:
		if p.anim_turn_mode == TURN_MODE_INTENTION:
			target = intent_target
		elif target * intent_target < 0.0 or absf(intent_target) > absf(target):
			# Opposing intent replaces the rate contribution rather than cancelling against it.
			target = intent_target
	_anim_turn_prev_lateral_dir = lateral_dir
	_anim_turn_prev_up = up
	if absf(target) > 0.000001:
		_anim_turn_last_side = signf(target)
	var speed_weight: float = _turn_activation_weight(lateral_speed, p.anim_turn_min_speed, p.anim_turn_full_speed) if p.anim_turn_full_speed > p.anim_turn_min_speed else 1.0
	_anim_turn_raw = target * speed_weight * clampf(p.anim_turn_max_amount, 0.0, 1.0)


func _reset_turn_amount() -> void:
	_anim_turn_raw = 0.0
	_anim_turn_smooth = 0.0
	_anim_turn_prev_lateral_dir = Vector3.ZERO
	_anim_turn_prev_up = Vector3.UP
	_anim_turn_last_side = 1.0
	_anim_turn_offset_deg = 0.0


func _transport_turn_heading(direction: Vector3, from_up: Vector3, to_up: Vector3) -> Vector3:
	# Transport heading with the support normal without adding pitch or bank to steering.
	if direction.length_squared() < 0.000001:
		return Vector3.ZERO
	var transported: Vector3 = direction
	var alignment: float = clampf(from_up.dot(to_up), -1.0, 1.0)
	if alignment < -0.9999:
		var axis: Vector3 = direction.slide(from_up).normalized()
		if axis.length_squared() >= 0.000001:
			transported = direction.rotated(axis, PI)
	elif alignment < 0.999999:
		transported = Quaternion(from_up, to_up) * direction
	return transported.slide(to_up).normalized()


func _signed_turn_angle(from_direction: Vector3, to_direction: Vector3, up: Vector3, preferred_side: float) -> float:
	var cross: float = up.dot(from_direction.cross(to_direction))
	var dot: float = clampf(from_direction.dot(to_direction), -1.0, 1.0)
	if absf(cross) < 0.000001 and dot < -0.999999:
		# Antiparallel headings retain the last intentional side.
		return PI * (-1.0 if preferred_side < 0.0 else 1.0)
	return atan2(cross, dot)


func _turn_activation_weight(value: float, start: float, full: float) -> float:
	var minimum: float = maxf(start, 0.0)
	if value <= minimum:
		return 0.0
	var maximum: float = maxf(full, minimum + 0.001)
	return smoothstep(minimum, maximum, value)


func _smooth_turn_amount(delta: float) -> void:
	if delta <= 0.0 or not is_instance_valid(_owner):
		return
	var target: float = _anim_turn_raw
	var response: float = _owner.anim_turn_response
	if absf(target) < 0.000001 or (target * _anim_turn_smooth >= 0.0 and absf(target) < absf(_anim_turn_smooth)):
		response = _owner.anim_turn_return_response
	elif target * _anim_turn_smooth < 0.0:
		response = _owner.anim_turn_reverse_response
	if response <= 0.0:
		_anim_turn_smooth = target
	else:
		_anim_turn_smooth = lerpf(_anim_turn_smooth, target, 1.0 - exp(-response * delta))
	var maximum: float = clampf(_owner.anim_turn_max_amount, 0.0, 1.0)
	_anim_turn_smooth = clampf(_anim_turn_smooth, -maximum, maximum)
	if absf(_anim_turn_smooth) < 0.000001:
		_anim_turn_smooth = 0.0


func _get_turn_amount_for_anim() -> float:
	return _anim_turn_smooth


func _set_anim_bool_param(rel_path: String, value: bool) -> void:
	# SUMMARY: Set a boolean parameter in the AnimationTree with change detection.
	var p = _owner
	if p == null or not is_instance_valid(p):
		return
	
	var full_path: String = rel_path
	if not full_path.begins_with("parameters/"):
		full_path = SM_BASE + "/" + rel_path

	_safe_set_anim_param(full_path, value)


func set_next_foot_right() -> void:
	# SUMMARY: Mark the next walk stop as right-footed.
	# STEPS:
	# - Step 1: Set the internal flag.
	var p
	p = _owner
	if p == null or not is_instance_valid(p):
		return
	p._last_walk_foot_left = true


func set_next_foot_left() -> void:
	# SUMMARY: Mark the next walk stop as left-footed.
	# STEPS:
	# - Step 1: Set the internal flag.
	var p
	p = _owner
	if p == null or not is_instance_valid(p):
		return
	p._last_walk_foot_left = false


func request_walk_stop() -> void:
	# SUMMARY: Briefly arm a walk stop window for the animation graph.
	# STEPS:
	# - Step 1: Set the pending flag.
	# - Step 2: Clear it after a short delay.
	var p
	p = _owner
	if p == null or not is_instance_valid(p):
		return
	p._pending_walk_stop = true
	await p.get_tree().create_timer(0.05).timeout
	p._pending_walk_stop = false


func _debug_anim_tree_params() -> void:
	# SUMMARY: Print common animation parameter paths for quick verification.
	# STEPS:
	# - Step 1: Validate animation references.
	# - Step 2: Print a short list of expected parameters.
	var p
	p = _owner
	if p == null or not is_instance_valid(p):
		return
	var anim_tree: AnimationTree = p.anim_tree
	var anim_state: AnimationNodeStateMachinePlayback = p.anim_state

	print("\n=== ANIM TREE DEBUG ===")

	if anim_tree == null:
		print("anim_tree is NULL")
		return
	else:
		print("anim_tree OK, active =", anim_tree.active)

	if anim_state == null:
		print("anim_state (%s/playback) is NULL" % SM_BASE)
	else:
		print("anim_state OK, current state =", p.get_animation_director().get_current_state())

	var paths: Array[String] = [
		"%s/conditions/Grounded" % SM_BASE,
		"%s/conditions/Moving" % SM_BASE,
		"%s/conditions/Landing" % SM_BASE,
		"%s/conditions/HardLanding" % SM_BASE,
		"%s/conditions/JumpDashing" % SM_BASE,
	]

	for pth in paths:
		var exists: bool = _anim_param_exists(pth)
		print("param '%s' exists? %s" % [pth, exists])

	print("=== END ANIM TREE DEBUG ===\n")


func _anim_param_exists(prop_path: String) -> bool:
	# Index all parameters once per tree structure.
	var p
	p = _owner
	if p == null or not is_instance_valid(p):
		return false
	var anim_tree: AnimationTree = p.anim_tree
	if anim_tree == null:
		return false

	_sync_animation_cache(anim_tree)
	if not _anim_properties_cached:
		for entry: Dictionary in anim_tree.get_property_list():
			var name: String = String(entry.get("name", ""))
			_anim_param_cache[name] = true
			_anim_param_types[name] = int(entry.get("type", TYPE_NIL))
		_anim_properties_cached = true
	return _anim_param_cache.has(prop_path)


func _dump_animtree_params() -> void:
	# SUMMARY: Print all AnimationTree parameters for debugging.
	# STEPS:
	# - Step 1: Iterate through parameters.
	# - Step 2: Print each value.
	var p
	p = _owner
	if p == null or not is_instance_valid(p):
		return
	var anim_tree: AnimationTree = p.anim_tree
	if anim_tree == null:
		return
	print("\n=== ANIMTREE PARAMS ===")
	for entry in anim_tree.get_property_list():
		var n: String = String(entry.name)
		if n.begins_with("parameters"):
			print(n, " = ", anim_tree.get(n))
	print("=== END PARAMS ===\n")
