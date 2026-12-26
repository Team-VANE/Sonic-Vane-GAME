extends CanvasLayer

const DialogueLine = preload("res://LS5Framework/Objects/Dialogue/DialogueLine.gd")
const DialogueSequence = preload("res://LS5Framework/Objects/Dialogue/DialogueSequence.gd")
const DialogueCamera = preload("res://LS5Framework/Objects/Dialogue/DialogueCamera.gd")
const DialoguePrompt = preload("res://LS5Framework/Objects/Dialogue/DialoguePrompt.gd")
const ACTIVE_GROUP: StringName = &"ActiveVaneDialogue"

signal line_started(line: DialogueLine, text: String, speaker: Node)
signal dialogue_finished(sequence: DialogueSequence, cancelled: bool)

## Suspend the recipient's gameplay controls until the dialogue ends.
@export var lock_player_input: bool = false
## Brake the player's horizontal motion when the input lock begins. Gravity-axis velocity is preserved.
@export var brake_on_lock: bool = false
## Optional camera constraint used during playback.
@export var conversation_camera: DialogueCamera

@export_group("Player Attention")
## Aim the player's head and eyes toward the dialogue giver during playback.
@export var gaze_at_giver: bool = true
## Optional look-at marker. Without it, the gaze point is relative to the giver's origin.
@export var gaze_anchor: Node3D
## Local offset above the giver's origin when no gaze anchor is assigned.
@export var gaze_offset: Vector3 = Vector3(0.0, 1.4, 0.0)
## Require the active animation to allow gaze tracking during dialogue.
@export var respect_animation_gaze: bool = false
## Turn a grounded, low-speed player toward the giver using their Turn In Place settings.
@export var face_giver: bool = false

var _sequence: DialogueSequence
var _line: DialogueLine
var _context: int = 0
var _actors: Dictionary = {}
var _flags: PackedStringArray = []
var _recipient: Node
var _cutscene_actors: Node
var _next_index: int = 0
var _voice_player: Node
var _voice_clip: AudioStream
var _advance_action: StringName
var _advance_pressed_at: int = -1
var _force_timed: bool = false
var _locked_player: PlayerController
var _facing_player: PlayerController
var _gaze_controller: PlayerGazeController

@onready var _panel: PanelContainer = $Panel
@onready var _speaker_name: Label = $Panel/Lines/Speaker
@onready var _body: Label = $Panel/Lines/Body
@onready var _continue_prompt: Control = $Panel/Lines/Continue
@onready var _talk_prompt: DialoguePrompt = $TalkPrompt
@onready var _voice_fallback: AudioStreamPlayer = $Voice
@onready var _timer: Timer = $AdvanceTimer


func _ready() -> void:
	_timer.timeout.connect(advance)
	get_viewport().size_changed.connect(_layout)
	set_process(false)
	_layout()


func play(sequence: DialogueSequence, context: int, actors: Dictionary = {}, flags: PackedStringArray = [], recipient: Node = null, cutscene_actors: Node = null, giver: Node3D = null, cutscene_advance_action: StringName = &"", force_timed: bool = false) -> bool:
	if not is_node_ready() or not is_inside_tree() or not sequence or is_playing():
		return false
	if _viewport_has_dialogue():
		return false
	_sequence = sequence
	_context = context
	_advance_action = cutscene_advance_action if context == DialogueLine.Context.CUTSCENE else &"interact"
	_force_timed = force_timed
	_actors = actors.duplicate()
	_flags = flags.duplicate()
	_recipient = recipient
	_cutscene_actors = cutscene_actors
	_next_index = 0
	if not _find_next_line():
		_reset()
		return false
	if lock_player_input:
		var player: PlayerController = recipient as PlayerController
		if not player or not player.set_dialogue_input_lock(self, true):
			_reset()
			return false
		_locked_player = player
		if brake_on_lock:
			player.velocity = player.velocity.project(player.get_gravity_up().normalized())
	add_to_group(ACTIVE_GROUP)
	if is_instance_valid(_recipient):
		_recipient.tree_exiting.connect(cancel)
	if is_instance_valid(_cutscene_actors) and _cutscene_actors != _recipient:
		_cutscene_actors.tree_exiting.connect(cancel)
	if is_instance_valid(_cutscene_actors) and _cutscene_actors.has_signal(&"dialogue_context_ended"):
		_cutscene_actors.connect(&"dialogue_context_ended", cancel)
	if conversation_camera and recipient is Node3D:
		conversation_camera.begin(recipient as Node3D, _resolve_actor(_line.speaker_role) as Node3D, _line)
	if recipient is PlayerController:
		var attention_target: Node3D = giver if is_instance_valid(giver) else _resolve_actor(_line.speaker_role) as Node3D
		_begin_player_attention(recipient, attention_target)
	set_process(recipient is PlayerController)
	_talk_prompt.hide()
	_show_line()
	return true


func _begin_player_attention(player: PlayerController, giver: Node3D) -> void:
	if face_giver and giver and giver != player:
		_facing_player = player
		_facing_player.set_dialogue_facing_target(self, giver)
	if not gaze_at_giver:
		return
	var anchor: Node3D = gaze_anchor if is_instance_valid(gaze_anchor) else giver
	if not anchor or anchor == player:
		return
	_gaze_controller = player.find_child("PlayerGazeController", true, false) as PlayerGazeController
	if _gaze_controller:
		var offset: Vector3 = Vector3.ZERO if anchor == gaze_anchor else gaze_offset
		_gaze_controller.set_dialogue_gaze(self, anchor, offset, respect_animation_gaze)


func is_playing() -> bool:
	return _sequence != null


func advance() -> void:
	if not is_playing():
		return
	_timer.stop()
	_stop_voice()
	if _find_next_line():
		_show_line()
	else:
		_finish(false)


func cancel() -> void:
	if is_playing():
		_finish(true)


func handle_advance_event(event: InputEvent, player: Node) -> bool:
	if not is_playing() or _advance_action.is_empty() or (is_instance_valid(_recipient) and _recipient != player):
		return false
	if event.is_action_pressed(_advance_action):
		if _advance_pressed_at < 0 and _line.advance_mode == DialogueLine.AdvanceMode.INPUT and not _force_timed:
			_advance_pressed_at = Time.get_ticks_msec()
		return true
	if not event.is_action_released(_advance_action):
		return false
	var pressed_at: int = _advance_pressed_at
	_advance_pressed_at = -1
	if pressed_at >= 0 and Time.get_ticks_msec() - pressed_at < 1000 and not event.is_canceled():
		try_advance_from_player(player)
	return true


func is_advance_hold_release(event: InputEvent, seconds: float) -> bool:
	return _advance_pressed_at >= 0 and not _advance_action.is_empty() and event.is_action_released(_advance_action) and not event.is_canceled() and Time.get_ticks_msec() - _advance_pressed_at >= roundi(seconds * 1000.0)


func try_advance_from_player(player: Node) -> bool:
	if not is_playing() or _advance_action.is_empty():
		return false
	if is_instance_valid(_recipient) and _recipient != player:
		return false
	if _line.advance_mode == DialogueLine.AdvanceMode.INPUT and not _force_timed:
		advance()
	return true


func show_talk_prompt(anchor: Node3D, caption: String) -> void:
	if not is_inside_tree():
		return
	var viewport: Viewport = get_viewport()
	var camera: Camera3D = viewport.get_camera_3d()
	if not anchor or not camera or camera.is_position_behind(anchor.global_position) or _viewport_has_dialogue():
		_talk_prompt.hide()
		return
	var point: Vector2 = camera.unproject_position(anchor.global_position)
	_talk_prompt.visible = viewport.get_visible_rect().has_point(point)
	if _talk_prompt.visible:
		if _talk_prompt.caption != caption:
			_talk_prompt.set_caption(caption)
		var viewport_size: Vector2 = viewport.get_visible_rect().size
		var top_left: Vector2 = point - Vector2(_talk_prompt.size.x * 0.5, _talk_prompt.size.y)
		_talk_prompt.position = top_left.clamp(Vector2.ZERO, (viewport_size - _talk_prompt.size).max(Vector2.ZERO))


func _viewport_has_dialogue() -> bool:
	for active: Node in get_tree().get_nodes_in_group(ACTIVE_GROUP):
		if active.get_viewport() == get_viewport():
			return true
	return false


func _process(_delta: float) -> void:
	if _recipient is PlayerController and not _recipient.can_continue_dialogue() and _context != DialogueLine.Context.CUTSCENE:
		cancel()


func _find_next_line() -> bool:
	_line = null
	while _next_index < _sequence.lines.size():
		var candidate: DialogueLine = _sequence.lines[_next_index]
		_next_index += 1
		if not candidate or not candidate.is_eligible(_context, _flags, _resolve_actor):
			continue
		_line = candidate
		return true
	return false


func _resolve_actor(role: StringName) -> Node:
	var actor: Node = _actors.get(role) as Node
	if is_instance_valid(actor) and actor.is_inside_tree() and not actor.is_queued_for_deletion():
		return actor
	if is_instance_valid(_cutscene_actors) and _cutscene_actors.has_method(&"get_actor"):
		return _cutscene_actors.call(&"get_actor", role) as Node
	return null


func _show_line() -> void:
	_advance_pressed_at = -1
	var speaker: Node = _resolve_actor(_line.speaker_role)
	if is_instance_valid(conversation_camera):
		conversation_camera.set_line(speaker as Node3D, _line)
	var localized: String = ""
	if not _line.localization_key.is_empty():
		localized = tr(_line.localization_key)
		if localized == String(_line.localization_key):
			localized = ""
	_body.text = localized if not localized.is_empty() else _line.fallback_text
	_body.visible = not _body.text.is_empty()
	_speaker_name.text = tr(_line.speaker_name)
	_speaker_name.visible = not _speaker_name.text.is_empty()
	_continue_prompt.set_input_action(_advance_action)
	_continue_prompt.set_caption("Tap to continue")
	_continue_prompt.visible = _line.advance_mode == DialogueLine.AdvanceMode.INPUT and not _force_timed and not _advance_action.is_empty()
	_panel.show()
	var clip: AudioStream = _line.voice
	if not clip and not _line.voice_cue.is_empty() and is_instance_valid(_cutscene_actors) and _cutscene_actors.has_method(&"resolve_dialogue"):
		clip = _cutscene_actors.call(&"resolve_dialogue", _line.speaker_role, _line.voice_cue) as AudioStream
	if clip:
		_play_voice(speaker, clip)
	if _force_timed or _line.advance_mode == DialogueLine.AdvanceMode.TIMED:
		_timer.start(_line.timed_seconds(clip))
	line_started.emit(_line, _body.text, speaker)


func _play_voice(speaker: Node, clip: AudioStream) -> void:
	if is_instance_valid(_cutscene_actors) and _cutscene_actors.has_method(&"get_actor") and _cutscene_actors.has_method(&"play_dialogue_clip"):
		if _cutscene_actors.call(&"get_actor", _line.speaker_role) == speaker and _cutscene_actors.call(&"play_dialogue_clip", _line.speaker_role, clip):
			_voice_clip = clip
			return
	var player: Node
	if speaker and speaker.has_method(&"get_dialogue_player"):
		player = speaker.call(&"get_dialogue_player") as Node
	if player is AudioStreamPlayer3D or player is AudioStreamPlayer:
		if speaker.has_method(&"play_dialogue_voice"):
			speaker.call(&"play_dialogue_voice", clip)
		else:
			player.stream = clip
			player.play()
	else:
		player = _voice_fallback
		player.stream = clip
		player.play()
	if player.playing and player.stream == clip:
		_voice_player = player
		_voice_clip = clip


func _stop_voice() -> void:
	if _voice_clip and is_instance_valid(_voice_player):
		if _voice_player.stream == _voice_clip:
			_voice_player.stop()
	elif _voice_clip and is_instance_valid(_cutscene_actors) and _cutscene_actors.has_method(&"stop_dialogue_clip"):
		_cutscene_actors.call(&"stop_dialogue_clip", _line.speaker_role, _voice_clip)
	_voice_player = null
	_voice_clip = null


func _finish(cancelled: bool) -> void:
	var completed: DialogueSequence = _sequence
	_timer.stop()
	_stop_voice()
	_panel.hide()
	_reset()
	dialogue_finished.emit(completed, cancelled)


func _reset() -> void:
	_advance_pressed_at = -1
	set_process(false)
	if is_instance_valid(_gaze_controller):
		_gaze_controller.set_dialogue_gaze(self, null, Vector3.ZERO, false)
	_gaze_controller = null
	if is_instance_valid(_facing_player):
		_facing_player.set_dialogue_facing_target(self, null)
	_facing_player = null
	if is_instance_valid(conversation_camera):
		conversation_camera.end()
	if is_instance_valid(_locked_player):
		_locked_player.set_dialogue_input_lock(self, false)
	_locked_player = null
	if is_in_group(ACTIVE_GROUP):
		remove_from_group(ACTIVE_GROUP)
	if is_instance_valid(_recipient) and _recipient.tree_exiting.is_connected(cancel):
		_recipient.tree_exiting.disconnect(cancel)
	if is_instance_valid(_cutscene_actors) and _cutscene_actors.tree_exiting.is_connected(cancel):
		_cutscene_actors.tree_exiting.disconnect(cancel)
	if is_instance_valid(_cutscene_actors) and _cutscene_actors.has_signal(&"dialogue_context_ended") and _cutscene_actors.is_connected(&"dialogue_context_ended", cancel):
		_cutscene_actors.disconnect(&"dialogue_context_ended", cancel)
	_sequence = null
	_line = null
	_recipient = null
	_cutscene_actors = null
	_actors.clear()
	_flags.clear()


func _exit_tree() -> void:
	_stop_voice()
	_reset()


func _layout() -> void:
	var width: float = get_viewport().get_visible_rect().size.x
	var half_width: float = clampf(width * 0.34, 0.0, minf(390.0, width * 0.46))
	_panel.offset_left = -half_width
	_panel.offset_right = half_width
