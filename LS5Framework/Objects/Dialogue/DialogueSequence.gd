class_name VaneDialogueSequence
extends Resource

const DialogueLine = preload("res://LS5Framework/Objects/Dialogue/DialogueLine.gd")

## Lines in playback order. Each line can restrict when it appears.
@export var lines: Array[DialogueLine] = []
