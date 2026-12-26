@tool
extends RefCounted

const SequenceData = preload("res://LS5Framework/Objects/Cutscenes/CutsceneSequence.gd")
const Beat = preload("res://LS5Framework/Objects/Cutscenes/CutsceneBeat.gd")

var data: SequenceData
var path: String = ""
var disk_hash: String = ""
var _saved_state: Array = []
var _undo: Array[SequenceData] = []
var _redo: Array[SequenceData] = []


func load_draft(source: SequenceData, source_path: String = "") -> void:
	data = _copy(source) if source else null
	path = source_path
	disk_hash = FileAccess.get_sha256(path) if not path.is_empty() else ""
	_saved_state = _state() if not path.is_empty() else []
	_undo.clear()
	_redo.clear()


func is_dirty() -> bool:
	return data != null and _state() != _saved_state


func remember() -> void:
	if not data:
		return
	_undo.append(_copy(data))
	if _undo.size() > 100:
		_undo.pop_front()
	_redo.clear()


func can_undo() -> bool:
	return not _undo.is_empty()


func can_redo() -> bool:
	return not _redo.is_empty()


func undo() -> void:
	if can_undo():
		_redo.append(_copy(data))
		data = _undo.pop_back()


func redo() -> void:
	if can_redo():
		_undo.append(_copy(data))
		data = _redo.pop_back()


func save_to(destination: String) -> Error:
	var result: Error = ResourceSaver.save(data, destination)
	if result == OK:
		path = destination
		disk_hash = FileAccess.get_sha256(path)
		_saved_state = _state()
		ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_REPLACE)
	return result


func _copy(source: SequenceData) -> SequenceData:
	var copy: SequenceData = source.duplicate() as SequenceData
	var beats: Array[Beat] = []
	for beat: Beat in source.beats:
		beats.append(beat.duplicate() as Beat if beat else null)
	copy.beats = beats
	return copy


func _state() -> Array:
	var values: Array = [data.format_version, data.duration, data.exit_velocity, data.exit_contact, data.launch_velocity, data.camera_return, data.required_roles.duplicate(), data.dialogue_flags.duplicate()]
	for beat: Beat in data.beats:
		var fields: Dictionary = {}
		if beat:
			for property: Dictionary in beat.get_property_list():
				if int(property.usage) & PROPERTY_USAGE_SCRIPT_VARIABLE and int(property.usage) & PROPERTY_USAGE_STORAGE:
					fields[property.name] = beat.get(property.name)
		values.append(fields)
	return values
