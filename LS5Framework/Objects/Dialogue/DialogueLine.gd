@tool
class_name VaneDialogueLine
extends Resource

enum AdvanceMode { INPUT, TIMED }
enum Context { GUIDE = 1, NPC = 2, PLAYER = 4, BUDDY = 8, CUTSCENE = 16 }

## Role resolved from the actors supplied at playback, such as guide, npc, player, or buddy.
@export var speaker_role: StringName = &"npc"
## Speaker name or translation key. Leave empty to hide the speaker name.
@export var speaker_name: String = ""
## Translation key for the spoken text.
@export var localization_key: StringName = &""
## Text displayed when the current locale has no translation for the key.
@export_multiline var fallback_text: String = ""
## Optional voice clip for this line.
@export var voice: AudioStream
## Optional cue from the cutscene actor profile when no voice clip is assigned.
@export var voice_cue: StringName = &""

@export_group("Advance")
## Wait for an explicit advance or advance after a duration.
@export var advance_mode: AdvanceMode = AdvanceMode.INPUT
## Seconds before a timed line advances. Zero uses the voice length or a three-second default.
@export_range(0.0, 120.0, 0.05, "or_greater", "suffix:s") var duration: float = 0.0

@export_group("Camera")
## Optional camera position marker, relative to the ConversationCamera node.
@export_node_path("Node3D") var camera_position_marker: NodePath
## Replace the conversation camera's automatic shot offset for this line.
@export var override_camera_offset: bool = false
## Side, height, and setback of this line's automatic shot, in metres.
@export var camera_offset: Vector3 = Vector3(3.1, 0.35, 2.3)
## Seconds to blend into this line's shot. Minus one inherits the conversation setting. Zero cuts.
@export_range(-1.0, 10.0, 0.05, "or_greater", "suffix:s") var camera_transition_seconds: float = -1.0

@export_group("Conditions")
## Contexts that can show this line. Leave all unchecked to use it in any context.
@export_flags("Guide", "Environmental NPC", "Player", "Buddy", "Cutscene") var contexts: int = 0
## Optional flag the caller must supply for this line to play.
@export var required_flag: String = ""
## Skip this line if its role has no valid actor at playback.
@export var requires_speaker: bool = false
## Include this line only when the specified role has no bound actor.
@export var requires_absent_role: StringName = &""


func is_eligible(context: int, flags: PackedStringArray, find_actor: Callable) -> bool:
	return (not contexts or (contexts & context) != 0) and (required_flag.is_empty() or flags.has(required_flag)) and (not requires_speaker or find_actor.call(speaker_role) != null) and (requires_absent_role.is_empty() or find_actor.call(requires_absent_role) == null)


func timed_seconds(clip: AudioStream) -> float:
	if duration > 0.0:
		return duration
	var length: float = clip.get_length() if clip else 0.0
	return length if length > 0.0 else 3.0
