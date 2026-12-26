extends Node3D

const DialogueLine = preload("res://LS5Framework/Objects/Dialogue/DialogueLine.gd")
const DialogueSequence = preload("res://LS5Framework/Objects/Dialogue/DialogueSequence.gd")
const DialogueRunner = preload("res://LS5Framework/Objects/Dialogue/DialogueRunner.gd")

## Sequence offered when the player interacts with this NPC.
@export var dialogue: DialogueSequence
## Context used to filter the sequence's conditional lines.
@export_enum("Guide:1", "Environmental NPC:2") var dialogue_context: int = DialogueLine.Context.NPC
## Role that resolves to this NPC during playback. Player and buddy roles are supplied separately.
@export var speaker_role: StringName = &"npc"
## Flags supplied to the sequence. Events can update these before the next interaction.
@export var dialogue_flags: PackedStringArray = []
## Translation key or caption for the interaction prompt.
@export var prompt_caption: String = "Talk"

@export_group("Nodes")
## Area that detects players close enough to talk.
@export var interaction_area: Area3D
## Dialogue player that presents this NPC's sequence.
@export var dialogue_runner: DialogueRunner
## Optional world anchor for the interaction prompt.
@export var interaction_prompt: Node3D
## Optional positional voice output for this NPC.
@export var voice_player: AudioStreamPlayer3D

var _nearby: Array[Node3D] = []
var _listener: Node3D


func _ready() -> void:
	set_process(false)
	if not interaction_area or not dialogue_runner:
		return
	add_to_group(&"VaneDialogueNPC")
	interaction_area.body_entered.connect(_on_body_entered)
	interaction_area.body_exited.connect(_on_body_exited)
	dialogue_runner.dialogue_finished.connect(_on_dialogue_finished)
	if interaction_prompt is Label3D:
		interaction_prompt.hide()


func can_interact_with_player(player: Node3D) -> bool:
	return dialogue != null and dialogue_runner != null and not dialogue_runner.is_playing() and _nearby.has(player)


func try_interact_with_player(player: PlayerController) -> bool:
	if not can_interact_with_player(player) or not player.can_continue_dialogue():
		return false
	var actors: Dictionary = {&"player": player, &"buddy": player._get_valid_buddy_instance()}
	actors[speaker_role] = self
	_listener = player
	if not dialogue_runner.play(dialogue, dialogue_context, actors, dialogue_flags, player, null, self):
		_listener = null
		return false
	_refresh_prompt()
	return true


func get_dialogue_player() -> AudioStreamPlayer3D:
	return voice_player


func _on_body_entered(body: Node3D) -> void:
	if body is PlayerController and not body._is_buddy_actor() and body._network_is_local_authority():
		_nearby.append(body)
		_refresh_prompt()


func _on_body_exited(body: Node3D) -> void:
	_nearby.erase(body)
	if body == _listener and dialogue_runner:
		dialogue_runner.cancel()
	_refresh_prompt()


func _on_dialogue_finished(_sequence: DialogueSequence, _cancelled: bool) -> void:
	_listener = null
	_refresh_prompt()


func _refresh_prompt() -> void:
	var track_prompt: bool = not _nearby.is_empty() and dialogue != null and is_instance_valid(interaction_prompt) and not dialogue_runner.is_playing()
	set_process(track_prompt)
	if not track_prompt:
		dialogue_runner.show_talk_prompt(null, prompt_caption)


func _process(_delta: float) -> void:
	var player: PlayerController = _nearby.front() as PlayerController
	var available: bool = is_instance_valid(player) and not player.is_ui_input_blocked() and player.can_continue_dialogue()
	dialogue_runner.show_talk_prompt(interaction_prompt if available else null, prompt_caption)
