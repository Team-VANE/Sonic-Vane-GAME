@tool
class_name VaneCutsceneBeat
extends Resource

const DialogueSequence = preload("res://LS5Framework/Objects/Dialogue/DialogueSequence.gd")

enum Kind { CAMERA, PLAYER_MOVE, DIALOGUE, TRAVERSAL, ACTOR_MOVE, ACTOR_CUE, PLAYER_FACING }
enum DialogueTiming { HOLD, FIXED }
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
## Scene binding to a camera or player staging marker.
@export var marker: StringName
## Pose relative to the bound marker, or to the director when no marker is selected.
@export var pose_offset: Transform3D = Transform3D.IDENTITY
## Uses the director-relative pose when the clip has no marker binding.
@export var use_local_pose: bool = false
## Actor role for blocking, animation cues or player facing. Empty clears facing.
@export var actor_role: StringName
## Animation cue resolved by the actor's cutscene profile. An empty player cue fades the overlay.
@export var actor_cue: StringName
## Player turn speed used by a facing cue.
@export_range(0.0, 1080.0, 1.0, "or_greater", "suffix:deg/s") var facing_rate: float = 360.0
## Use the shot's field of view override.
@export var override_fov: bool = false
## Vertical field of view at the end of this shot.
@export_range(1.0, 179.0, 0.1, "suffix:deg") var fov: float = 65.0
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
