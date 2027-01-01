@tool
extends MeshInstance3D

## Texture sampling speed in repetitions per second on the plane's UV axes.
@export var scroll_speed: Vector2 = Vector2(0.012, 0.004)
## Offset from the starting position to the far end of the path in parent space.
@export var travel_offset: Vector3 = Vector3.ZERO
## Seconds for a complete outward and return trip. Zero disables translation.
@export_range(0, 600, 0.1, "or_greater") var travel_period: float = 60.0
## Starting fraction of the travel cycle.
@export_range(0, 1, 0.01) var travel_phase: float = 0.0
## Preview texture drift in the editor without moving the scene node.
@export var preview_scroll: bool = false
## Freeze texture and path motion at their current positions.
@export var motion_paused: bool = false

var _offset: Vector2 = Vector2.ZERO
var _origin: Vector3
var _seconds: float = 0.0


func _ready() -> void:
	_origin = position


func _process(delta: float) -> void:
	if motion_paused or (Engine.is_editor_hint() and not preview_scroll):
		return
	if not scroll_speed.is_zero_approx():
		_offset = (_offset + scroll_speed * delta).posmod(1.0)
		set_instance_shader_parameter(&"drift", _offset)
	if not Engine.is_editor_hint() and travel_period > 0.0 and not travel_offset.is_zero_approx():
		_seconds = fposmod(_seconds + delta, travel_period)
		position = _origin + travel_offset * (0.5 - 0.5 * cos(TAU * (_seconds / travel_period + travel_phase)))
