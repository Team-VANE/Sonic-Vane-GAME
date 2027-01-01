@tool
class_name VaneCutsceneBeat
extends Resource

const DialogueSequence = preload("res://LS5Framework/Objects/Dialogue/DialogueSequence.gd")

enum Kind { CAMERA, PLAYER_MOVE, DIALOGUE, TRAVERSAL, ACTOR_MOVE, ACTOR_CUE, PLAYER_FACING }
enum DialogueTiming { HOLD, FIXED }
enum Motion { MOVE, JUMP, FLIGHT, DROP }
enum Aim { FREE, ACTOR, MARKER, POINT }
enum Space { DIRECTOR, WORLD, NODE, ACTOR, BONE, PATH }
enum TraversalMode { WALK_TO_MARKER, FOLLOW_ROUTE, JUMP_TO_MARKER, JUMP_ALONG_ROUTE }
enum TimeoutPolicy { CANCEL, CONTINUE }

## Stable identifier within the sequence.
@export var id: StringName
## Channel evaluated at the beat's start time.
@export var kind: Kind = Kind.CAMERA
## Start time on the cutscene timeline.
@export_range(0.0, 600.0, 0.01, "or_greater", "suffix:s") var start: float = 0.0
## Blend time for keyframes, window length for fixed dialogue, or optional traversal scrub estimate.
@export_range(0.0, 60.0, 0.01, "or_greater", "suffix:s") var duration: float = 0.0
## Seconds spent accelerating into a camera, player or actor move. Zero starts at full speed.
@export_range(0.0, 60.0, 0.001, "or_greater", "suffix:s") var ease_in_time: float = 0.0
## Seconds spent slowing to a stop at the destination. Zero ends at full speed.
@export_range(0.0, 60.0, 0.001, "or_greater", "suffix:s") var ease_out_time: float = 0.0
## Match incoming velocity, turn rate and lens speed from the preceding touching clip, then return to this path. Zero disables continuity.
@export_range(0.0, 3.0, 0.01, "suffix:s") var momentum_time: float = 0.0
## Scene binding to a camera or player staging marker.
@export var marker: StringName
## Pose relative to the bound marker, or to the director when no marker is selected.
@export var pose_offset: Transform3D = Transform3D.IDENTITY
## Uses the director-relative pose when the clip has no marker binding.
@export var use_local_pose: bool = false
@export_group("Attachment")
## Reference frame for the pose offset. Director uses the marker binding when present.
@export var space: Space = Space.DIRECTOR
## Node, Skeleton3D or Path3D relative to the cutscene.
@export var attachment_node: NodePath
## Bound actor role supplying the reference transform.
@export var attachment_role: StringName
## Bone on the selected skeleton.
@export var attachment_bone: StringName
## Optional AnimationPlayer relative to the cutscene for time-sampled node and bone tracks.
@export var attachment_mixer: NodePath
## Animation sampled from sequence time zero on the reference mixer.
@export var attachment_clip: StringName
## Starting distance along the reference path.
@export_range(0.0, 1000.0, 0.01, "or_greater", "suffix:m") var path_start: float = 0.0
## Ending distance along the reference path.
@export_range(0.0, 1000.0, 0.01, "or_greater", "suffix:m") var path_end: float = 0.0
## Follow translation of the reference frame.
@export var inherit_position: bool = true
## Follow the reference orientation and rotate the local offset around its pivot.
@export var inherit_rotation: bool = true
## Start at the previous world pose. Disable to bind directly to the local offset.
@export var keep_world_pose: bool = true
## Carry reference velocity, including rotation about the pivot, into the next move.
@export var inherit_velocity: bool = false
## Preserve the subject's own motion on release in addition to inherited motion.
@export var preserve_momentum: bool = false
## Seconds to blend from the free trajectory into the reference frame.
@export_range(0.0, 60.0, 0.01, "suffix:s") var blend_in: float = 0.0
## Seconds to ease away from the reference frame before release.
@export_range(0.0, 60.0, 0.01, "suffix:s") var blend_out: float = 0.0
@export_group("")
## Actor role for blocking, animation cues or player facing. Empty clears facing.
@export var actor_role: StringName
## Animation cue resolved by the actor's cutscene profile. An empty player cue fades the overlay.
@export var actor_cue: StringName
## Player turn speed used by a facing cue.
@export_range(0.0, 1080.0, 1.0, "or_greater", "suffix:deg/s") var facing_rate: float = 360.0
## Cinematic movement follows the timeline. Jump adds an arc and flight uses freeform controls.
@export var motion: Motion = Motion.MOVE
## Project Move onto static collision. Jump and Drop only project the landing.
@export var attach_ground: bool = false
## Root height above the contact plane along the probe axis.
@export_range(0.0, 10.0, 0.01, "or_greater", "suffix:m") var ground_clearance: float = 1.0
## Maximum height change for each ground sample or authored landing.
@export_range(0.01, 10.0, 0.01, "or_greater", "suffix:m") var ground_reach: float = 0.5
## Static collision layers used for cinematic ground attachment.
@export_flags_3d_physics var ground_mask: int = 1
## Cast along the initial pose's down axis instead of world down.
@export var ground_local_up: bool = false
## Height above the straight path at the midpoint of an unmodified jump.
@export_range(0.0, 100.0, 0.01, "or_greater", "suffix:m") var jump_height: float = 3.0
## Use the starting pose's up axis for the arc instead of world up.
@export var jump_takeoff_up: bool = false
## Departure control point displacement from one third of the straight path, in director space.
@export var path_departure: Vector3 = Vector3.ZERO
## Arrival control point displacement from two thirds of the straight path, in director space.
@export var path_arrival: Vector3 = Vector3.ZERO
## Use the shot's field of view override.
@export var override_fov: bool = false
## Vertical field of view at the end of this shot.
@export_range(1.0, 179.0, 0.1, "suffix:deg") var fov: float = 65.0
@export_group("Camera targeting")
## Aim at a moving actor, a scene marker or a fixed world point. Free uses the authored rotation.
@export var aim: Aim = Aim.FREE
## Bound role to follow, including player and buddy.
@export var aim_role: StringName = &"player"
## Marker binding to follow independently of the shot position.
@export var aim_marker: StringName
## Absolute target for World point, or target-local displacement for an actor or marker.
@export var aim_offset: Vector3 = Vector3.ZERO
## Rotation weight from the authored view to the target.
@export_range(0.0, 1.0, 0.01) var aim_strength: float = 1.0
## Seconds to engage tracking at the start of a timed shot.
@export_range(0.0, 60.0, 0.01, "suffix:s") var aim_in: float = 0.0
## Seconds to release tracking before the shot ends. Zero holds until the next shot.
@export_range(0.0, 60.0, 0.01, "suffix:s") var aim_out: float = 0.0
@export_group("")
## Dialogue content played by this beat.
@export var dialogue: DialogueSequence
## Holds the timeline until dialogue ends or uses a fixed timeline window.
@export var dialogue_timing: DialogueTiming = DialogueTiming.HOLD

@export_group("Traversal")
## Native player motion used to approach the bound arrival marker.
@export var traversal_mode: TraversalMode = TraversalMode.WALK_TO_MARKER
## Requested movement speed along the ground or route.
@export_range(0.1, 100.0, 0.1, "or_greater", "suffix:m/s") var traversal_speed: float = 5.0
## Distance from the arrival marker required to end the hold.
@export_range(0.25, 10.0, 0.05, "or_greater", "suffix:m") var arrival_radius: float = 0.6
## Time allowed for the live player to reach the marker.
@export_range(0.1, 120.0, 0.1, "or_greater", "suffix:s") var traversal_timeout: float = 5.0
## Action taken when the player cannot reach the marker in time.
@export var timeout_policy: TimeoutPolicy = TimeoutPolicy.CANCEL
## Time to hold jump input for a jump traversal.
@export_range(0.01, 1.0, 0.01, "suffix:s") var jump_hold: float = 0.15
## Route steering lookahead measured along the path.
@export_range(0.1, 20.0, 0.1, "or_greater", "suffix:m") var route_lookahead: float = 2.0
## Accept grounded arrival at a route marker's horizontal projection.
@export var route_arrival_planar: bool = false
## Authored time that can play before this traversal holds the timeline.
@export_range(0.0, 30.0, 0.01, "or_greater", "suffix:s") var traversal_lead_in: float = 0.0


func follows_route() -> bool:
	return traversal_mode == TraversalMode.FOLLOW_ROUTE or traversal_mode == TraversalMode.JUMP_ALONG_ROUTE


func jumps() -> bool:
	return traversal_mode == TraversalMode.JUMP_TO_MARKER or traversal_mode == TraversalMode.JUMP_ALONG_ROUTE


func has_pose() -> bool:
	return kind in [Kind.CAMERA, Kind.PLAYER_MOVE, Kind.TRAVERSAL, Kind.ACTOR_MOVE]


func supports_easing() -> bool:
	return kind in [Kind.CAMERA, Kind.PLAYER_MOVE, Kind.ACTOR_MOVE]


func easing_times() -> Vector2:
	var times: Vector2 = Vector2(maxf(0.0, ease_in_time), maxf(0.0, ease_out_time))
	if not supports_easing() or duration <= 0.0:
		return Vector2.ZERO
	if times.x + times.y > duration:
		times *= duration / (times.x + times.y)
	return times


func has_attachment() -> bool:
	return supports_easing() and space >= Space.NODE


func is_player_motion() -> bool:
	return kind in [Kind.PLAYER_MOVE, Kind.TRAVERSAL]


func is_jump() -> bool:
	return kind in [Kind.PLAYER_MOVE, Kind.ACTOR_MOVE] and motion == Motion.JUMP


func uses_ground() -> bool:
	return not has_attachment() and attach_ground and kind in [Kind.PLAYER_MOVE, Kind.ACTOR_MOVE] and motion != Motion.FLIGHT


func motion_path(from: Transform3D, to: Vector3, frame: Basis) -> PackedVector3Array:
	var lift: Vector3 = Vector3.ZERO
	if is_jump():
		var up: Vector3 = from.basis.y.normalized() if jump_takeoff_up else Vector3.UP
		lift = up * (4.0 * jump_height / 3.0)
	elif kind in [Kind.PLAYER_MOVE, Kind.ACTOR_MOVE] and motion == Motion.DROP:
		var up: Vector3 = from.basis.y.normalized() if ground_local_up else Vector3.UP
		lift = -up * (to - from.origin).dot(up) / 3.0
	return [from.origin, from.origin.lerp(to, 1.0 / 3.0) + frame * path_departure + lift,
			from.origin.lerp(to, 2.0 / 3.0) + frame * path_arrival + lift, to]


func motion_fraction(elapsed: float, times: Vector2) -> float:
	if elapsed >= duration:
		return 1.0
	if elapsed <= 0.0:
		return 0.0
	var area: float = duration - (times.x + times.y) * 0.5
	if elapsed < times.x:
		return elapsed * elapsed / (2.0 * times.x * area)
	var remaining: float = duration - elapsed
	if remaining < times.y:
		return 1.0 - remaining * remaining / (2.0 * times.y * area)
	return (elapsed - times.x * 0.5) / area
