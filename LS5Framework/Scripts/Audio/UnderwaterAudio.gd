extends Node

## Low-pass cutoff for general effects while the listener is submerged.
@export_range(100.0, 18000.0, 10.0, "suffix:Hz") var cutoff_hz: float = 1100.0
## Underwater gain relative to the normal effects level.
@export_range(-36.0, 0.0, 0.5, "suffix:dB") var attenuation_db: float = -4.0
## Time to reach full muffling after submersion.
@export_range(0.0, 2.0, 0.01, "suffix:s") var entry_seconds: float = 0.15
## Time to restore the dry mix after resurfacing.
@export_range(0.0, 2.0, 0.01, "suffix:s") var exit_seconds: float = 0.25

@export_group("World Voices")
## Applies underwater muffling to in-world speech and vocalisations.
@export var voice_muffling_enabled: bool = true
## Low-pass cutoff for submerged world voices.
@export_range(100.0, 18000.0, 10.0, "suffix:Hz") var voice_cutoff_hz: float = 2400.0
## Voice gain relative to the normal dialogue level underwater.
@export_range(-36.0, 0.0, 0.5, "suffix:dB") var voice_attenuation_db: float = -2.0

const OPEN_HZ: float = 20500.0
const TELEPORT_DISTANCE: float = 30.0

class FilterBus:
	var bus: int = -1
	var slot: int = -1
	var effect: AudioEffectLowPassFilter
	var amount: float = 0.0

	func _init(bus_name: StringName) -> void:
		bus = AudioServer.get_bus_index(bus_name)
		if bus >= 0:
			for index: int in AudioServer.get_bus_effect_count(bus):
				effect = AudioServer.get_bus_effect(bus, index) as AudioEffectLowPassFilter
				if effect:
					slot = index
					return
		push_warning("UnderwaterAudio: missing %s low-pass filter." % bus_name)

	func apply(value: float, cutoff: float, gain: float) -> void:
		if not effect or amount == value:
			return
		effect.cutoff_hz = exp(lerpf(log(OPEN_HZ), log(cutoff), value))
		AudioServer.set_bus_volume_db(bus, gain * value)
		if (amount > 0.0) != (value > 0.0):
			AudioServer.set_bus_effect_enabled(bus, slot, value > 0.0)
		amount = value


var _sfx := FilterBus.new(&"SFX")
var _voice := FilterBus.new(&"WorldVoice")
var _mix: float = 0.0
var _camera_id: int = 0
var _last_position: Vector3 = Vector3.ZERO


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	# Sample after camera movement.
	process_physics_priority = 100


func _physics_process(delta: float) -> void:
	var camera: Camera3D = get_viewport().get_camera_3d()
	if not camera or CameraWaterState.shapes.is_empty():
		_camera_id = 0
		_apply_mix(0.0)
		return
	var point: Vector3 = camera.global_position
	var snap: bool = camera.get_instance_id() != _camera_id or point.distance_squared_to(_last_position) > TELEPORT_DISTANCE * TELEPORT_DISTANCE
	_camera_id = camera.get_instance_id()
	_last_position = point
	var wet: bool = CameraWaterState.sample(camera).submerged
	var duration: float = entry_seconds if wet else exit_seconds
	var target: float = 1.0 if wet else 0.0
	if snap or duration <= 0.0:
		_apply_mix(target)
	else:
		_apply_mix(move_toward(_mix, target, delta / duration))


func _apply_mix(value: float) -> void:
	_sfx.apply(value, cutoff_hz, attenuation_db)
	_voice.apply(value if voice_muffling_enabled else 0.0, voice_cutoff_hz, voice_attenuation_db)
	_mix = value


func _exit_tree() -> void:
	_apply_mix(0.0)
