@tool
class_name VaneCutsceneSequence
extends Resource

const Beat = preload("res://LS5Framework/Objects/Cutscenes/CutsceneBeat.gd")

## Version of the stored sequence format.
@export var format_version: int = 1
## Timeline length, excluding time spent at dialogue holds.
@export_range(0.01, 600.0, 0.01, "or_greater", "suffix:s") var duration: float = 1.0
## Actor roles that must be bound before playback starts.
@export var required_roles: Array[StringName] = []
## Flags passed to conditional dialogue lines.
@export var dialogue_flags: PackedStringArray = []
## Beats evaluated in timeline order.
@export var beats: Array[Beat] = []
