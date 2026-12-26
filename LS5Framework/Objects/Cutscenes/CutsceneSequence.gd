@tool
class_name VaneCutsceneSequence
extends Resource

const Beat = preload("res://LS5Framework/Objects/Cutscenes/CutsceneBeat.gd")

enum ExitVelocity { STOP, CINEMATIC, ENTRY, CUSTOM, PARENT }
enum ExitContact { UNCHANGED, GROUNDED, AIRBORNE }

## Version of the stored sequence format.
@export var format_version: int = 1
## Timeline length, excluding time spent at dialogue holds.
@export_range(0.01, 600.0, 0.01, "or_greater", "suffix:s") var duration: float = 1.0
## Actor roles that must be bound before playback starts.
@export var required_roles: Array[StringName] = []
## Flags passed to conditional dialogue lines.
@export var dialogue_flags: PackedStringArray = []
## Source of world velocity when cinematic player control ends.
@export var exit_velocity: ExitVelocity = ExitVelocity.STOP
## Velocity in director axes for a custom gameplay launch.
@export var launch_velocity: Vector3 = Vector3.ZERO
## Surface state to resume after the last cinematic pose.
@export var exit_contact: ExitContact = ExitContact.UNCHANGED
## Seconds to blend position and field of view into gameplay. Zero cuts immediately. Both retain the final shot direction.
@export_range(0.0, 3.0, 0.01, "suffix:s") var camera_return: float = 0.45
## Beats evaluated in timeline order.
@export var beats: Array[Beat] = []
