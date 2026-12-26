class_name GroundedAction
extends CharacterAction

@export_group("Grounded Movement")

@export_subgroup("Speed")
@export var run_top_speed: float = 110.0
## Top speed used while walk input is held.
@export var walk_top_speed: float = 22.0
## Ground deceleration used when no curve is assigned.
## 15 m/s² gives a longer coast and less speed loss in sharp turns than 35 m/s².
@export var decel: float = 25.0
## Optional ground deceleration by lateral speed.
## X is lateral speed. Y is deceleration in m/s² and overrides Decel.
## At the same speed, Y = 15 gives a longer coast and less turn slowdown than Y = 35.
@export var ground_decel_curve: Curve
## Ground acceleration by lateral speed.
@export var ground_accel_curve: Curve
## Ground acceleration by lateral speed while walk input is held.
@export var walk_ground_accel_curve: Curve

@export_subgroup("Turning")
## Ground turn rate by lateral speed.
## At the same speed, Y = 180°/s allows a tighter turn than Y = 90°/s.
@export var ground_turn_angle_curve: Curve
## Ground turn rate by lateral speed while walk input is held.
## At the same speed, Y = 360°/s redirects walking more quickly than Y = 180°/s.
@export var walk_turn_angle_curve: Curve
## Turn-rate multiplier for ordinary sharp turns, relative to the speed-based curve.
## 1.0 uses the curve alone. 1.5 allows up to 50% faster steering.
@export_range(1.0, 3.0, 0.05) var ground_turn_sharp_rate_multiplier: float = 1.35
## Fraction of turn deceleration skipped during sharp turns on regular ground.
## 0.0 applies the full turn penalty, 0.5 applies half, and 1.0 skips it.
## Reverse braking and skid deceleration are separate.
@export_range(0.0, 1.0, 0.05) var ground_turn_speed_preservation: float = 0.65
## Speeds in m/s where extra sharp-turn slowdown fades. X ends the full effect and Y ends the fade.
@export var low_speed_turn_slowdown_range: Vector2 = Vector2(45.0, 70.0)
## Multiplier for sharp-turn deceleration at low speeds, after turn speed preservation.
## 1.0 uses the usual penalty. 3.0 triples it at full effect.
@export_range(1.0, 5.0, 0.05, "or_greater", "suffix:x") var low_speed_turn_slowdown_multiplier: float = 3.0
## Deceleration applied when movement input opposes the current course.
## 35 m/s² softens pullback braking. 70 m/s² applies twice as much at the same angle.
@export var ground_brake_decel: float = 70.0

## Ground speed range for side-back assist. X starts the blend and Y gives full effect.
## Lower values make the assist available sooner.
@export var side_back_turn_speed_range: Vector2 = Vector2(45.0, 85.0)
## Stick strength where side-back assist starts blending in. 0.70 requires 70% tilt.
@export_range(0.0, 0.99, 0.01) var side_back_turn_min_input: float = 0.70
## Maximum turn-rate multiplier relative to the same curve during side-back input.
## With ordinary sharp turns at 2.0, a setting of 2.2 allows up to 10% more turn rate. 1.0 disables the assist.
@export_range(1.0, 3.0, 0.05, "suffix:x") var side_back_turn_rate_multiplier: float = 1.6
## Scales turn deceleration and reverse braking in proportion to the extra steering used.
## 1.0 keeps the usual slowdown. 2.0 doubles it when the full boost is used.
@export_range(1.0, 4.0, 0.05, "suffix:x") var side_back_turn_slowdown_multiplier: float = 2.0

@export_storage var ground_turn_free_angle_deg: float = 11.0
@export_storage var ground_turn_max_penalty_angle_deg: float = 360.0
@export_storage var ground_turn_max_penalty_angle_curve: Curve
@export_storage var ground_turn_free_angle_curve: Curve
@export_storage var ground_turn_min_speed_factor: float = 0.965

@export_subgroup("Turning/Turn in Place")
## Maximum ground speed for turning before moving. Zero disables the turn.
## Higher values also allow skids to hand off into a turnaround sooner.
@export_range(0.0, 20.0, 0.1, "or_greater", "suffix:m/s") var turn_in_place_max_speed: float = 2.0
## Facing error within which normal ground acceleration can start.
## 15° requires closer alignment than 30°.
@export_range(0.0, 90.0, 0.5, "suffix:deg") var turn_in_place_drive_angle_deg: float = 22.5
## Facing speed while turning in place, independent of stick tilt.
## At 1080°/s, a quarter turn takes about 0.08 seconds.
@export_range(1.0, 2700.0, 15.0, "or_greater", "suffix:deg/s") var turn_in_place_rate_deg_per_sec: float = 1080.0

@export_subgroup("Slope/Acceleration")
## Overall downhill tangential gravity scale, applied in addition to slope response curves.
@export_range(0.0, 5.0, 0.01, "or_greater", "suffix:x") var slope_downhill_gravity_multiplier: float = 1.0
## Overall uphill tangential gravity scale, applied in addition to slope response curves.
@export_range(0.0, 5.0, 0.01, "or_greater", "suffix:x") var slope_uphill_gravity_multiplier: float = 0.7
## Downhill response acceleration at full slope effect under the character's baseline gravity.
@export var slope_downhill_accel: float = 90.0
## Optional downhill acceleration by lateral speed.
## X: lateral speed, Y: acceleration.
@export var slope_downhill_accel_curve: Curve
## Uphill response acceleration at full slope effect under the character's baseline gravity.
@export var slope_uphill_decel: float = 45.0
## Optional uphill response acceleration by lateral speed.
## X: lateral speed, Y: deceleration.
@export var slope_uphill_decel_curve: Curve
## Uphill speed range used to blend continuously from downhill response to uphill response.
@export var slope_uphill_response_blend_speed: float = 4.0
## Uphill slope response power by surface angle; values above one also amplify downhill response.
## X: surface angle in degrees, Y: power multiplier.
@export var slope_gravity_angle_curve: Curve
## Uphill speed below which walkable-slope traction prevents immediate backward sliding.
@export var slope_uphill_start_traction_speed: float = 5
## Fraction of uphill motor acceleration retained during low-speed starting traction.
@export_range(0.0, 1.0, 0.01) var slope_uphill_start_accel_ratio: float = 0.25

@export_subgroup("Slope/Propulsion")
## X is the surface angle from gravity-up in degrees. Y scales running acceleration in all directions.
## As propulsion falls to zero, running and rolling gravity converge to Wall Gravity.
@export var slope_propulsion_curve: Curve
## Running and rolling acceleration down a vertical wall at baseline gravity.
@export_range(0.0, 150.0, 0.5, "or_greater", "suffix:m/s²") var wall_gravity: float = 37.0
## Fraction of the angle toward downhill applied to running and rolling input at rest on a wall.
@export_range(0.0, 1.0, 0.01) var low_speed_pull_strength: float = 0.8
## Surface speed where downhill steering assistance fades out. Set to zero to disable it.
@export_range(0.0, 150.0, 1.0, "or_greater", "suffix:m/s") var low_speed_pull_fade_speed: float = 30.0

@export_subgroup("Slope/Walkable Limit and Sliding")
## Non-rolling ground speed below which static slope traction can hold the player at rest.
## Set to 0.0 to disable stationary slope holding.
@export var slope_idle_hold_speed: float = 2.0
## Surface angle above which passive static traction releases.
@export var slope_slide_start_angle_deg: float = 40.0
## Angle below the release threshold required to regain passive static traction.
@export var slope_static_hold_hysteresis_deg: float = 3.0
## Constant resistance applied while passively sliding without input.
@export var slope_slide_resistance: float = 6.0
## Speed-proportional resistance applied while passively sliding without input.
@export var slope_slide_linear_drag: float = 0.0
## Squared-speed resistance applied while passively sliding without input.
@export var slope_slide_quadratic_drag: float = 0.0015
@export_storage var slope_slide_accel: float = 50.0
@export_storage var slope_max_effect_angle_deg: float = 90.0

@export_subgroup("Skidding")
## Minimum speed required to enter a skid. 10 m/s allows skids at lower speeds than 20 m/s.
@export var skid_enter_min_speed: float = 20.0
## Angle between input and velocity required to start a skid.
## 140° allows diagonal pullbacks to skid sooner than 160°.
@export var skid_enter_angle_deg: float = 160.0
## A skid ends when the input angle falls to this value or lower.
## 130° keeps the skid active through a wider range of input than 150°.
@export var skid_exit_angle_deg: float = 150.0
## Ends the skid at or below this speed. Turn in Place Max Speed supplies the minimum while enabled.
## Continued opposing input triggers a brake reversal when the character has a reverse animation state.
@export var skid_exit_min_speed: float = 0.0
## Full-strength skid deceleration, scaled by input from the stick deadzone to near-full tilt.
## 65 m/s² gives a longer skid than 130 m/s² at the same input strength.
@export var skid_decel: float = 130.0
## Steering rate while skidding. 10°/s allows twice as much steering as 5°/s.
@export var skid_turn_deg_per_sec: float = 5.0
@export var skid_max_ground_angle_deg: float = 80.0

@export_subgroup("Audio/Engine Loop")
## Loop played during high-speed default grounded movement.
@export var engine_loop_sound: AudioStream = preload("res://LS5Framework/Sounds/Footstep/Engine_Loop.wav")
## Tangential speed where the engine loop starts fading in at minimum volume.
@export var engine_sound_volume_min_speed: float = 50.0
## Tangential speed where the engine loop reaches maximum volume.
@export var engine_sound_volume_full_speed: float = 130.0
## Engine loop volume at the volume minimum speed.
@export var engine_sound_volume_min_db: float = -43.0
## Engine loop volume at full speed.
@export var engine_sound_volume_max_db: float = -26.0
## Tangential speed where engine pitch begins increasing.
@export var engine_sound_pitch_min_speed: float = 50.0
## Tangential speed where engine pitch reaches its maximum value.
@export var engine_sound_pitch_full_speed: float = 200.0
## Engine loop pitch at the pitch minimum speed.
@export var engine_sound_pitch_min: float = 1.3
## Engine loop pitch at full speed.
@export var engine_sound_pitch_max: float = 1.8
## Blend speed for tangential-speed-driven volume and pitch changes.
@export var engine_sound_lerp_speed: float = 300.0
## Fade-in rate in decibels per second.
@export var engine_sound_fade_in_speed_db: float = 90.0
## Fade-out rate in decibels per second.
@export var engine_sound_fade_out_speed_db: float = 40.0
## Volume where the faded-out engine loop stops playing.
@export var engine_sound_stop_volume_db: float = -60.0


func get_slope_input(direction: Vector3, downhill: Vector3, up: Vector3, velocity: Vector3, propulsion: float) -> Vector3:
	var speed: float = velocity.length()
	if speed >= low_speed_pull_fade_speed or not low_speed_pull_strength:
		return direction
	var weight: float = 1.0 - smoothstep(0.0, low_speed_pull_fade_speed, speed)
	var bias: float = low_speed_pull_strength * weight * (1.0 - propulsion)
	var angle: float = direction.signed_angle_to(downhill, up)
	# Carry the current turn side through directly opposing input.
	if absf(angle) > PI - 0.01:
		angle = -PI if velocity.cross(downhill).dot(up) < 0.0 else PI
	return direction.rotated(up, angle * bias)

func get_low_speed_turn_slowdown_scale(speed: float) -> float:
	var fade_start: float = maxf(low_speed_turn_slowdown_range.x, 0.0)
	var fade_end: float = maxf(low_speed_turn_slowdown_range.y, fade_start + 0.001)
	if speed >= fade_end:
		return 1.0
	return lerpf(maxf(low_speed_turn_slowdown_multiplier, 1.0), 1.0, smoothstep(fade_start, fade_end, speed))


func _on_action_initialized() -> void:
	action_id = &"grounded"
	input_action = &""
	continuous_update = false
	allow_when_inactive = true
