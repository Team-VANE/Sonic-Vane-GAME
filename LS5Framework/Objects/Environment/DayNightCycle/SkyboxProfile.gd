@tool
class_name SkyboxProfile
extends Resource

const Layer = preload("res://LS5Framework/Objects/Environment/DayNightCycle/SkyboxLayer.gd")
const MAX_LAYERS: int = 8
enum HeightSource { LOCAL_PLAYER, ACTIVE_CAMERA, FIXED, CUSTOM_NODE, PLAYER_CAMERA_BLEND }
enum SpectatorSource { TRACKED_PLAYER, CAMERA, KEEP_PROFILE }
enum Smoothing { IMMEDIATE, EXPONENTIAL, SPEED_ADAPTIVE }

## Preview independent scrolling and rotation in the editor. Clock and wind layers follow the environment inputs.
@export var preview_motion: bool = false:
	set(value):
		preview_motion = value
		emit_changed()

## Disable the entire stack while retaining its configuration.
@export var enabled: bool = true:
	set(value):
		enabled = value
		emit_changed()

## Rotate all layers together around world up.
@export_range(-360,360,0.1,"degrees") var global_rotation: float = 0.0:
	set(value):
		global_rotation = value
		emit_changed()

## Brightness multiplier for all images.
@export_range(0,8,0.01,"or_greater") var master_brightness: float = 1.0:
	set(value):
		master_brightness = value
		emit_changed()

## First eight visible textures in array order. Later layers draw above earlier layers within each placement.
@export var layers: Array[Layer] = []:
	set(value):
		layers = value
		refresh_connections()
		emit_changed()

@export_group("Elevation")

## Enable world-height response and linked cap boundaries for this profile.
@export var elevation_enabled: bool = false:
	set(value):
		elevation_enabled = value
		emit_changed()

## Active Camera follows the rendered viewpoint. Local Player falls back to the camera when no local character is available.
@export var height_source: HeightSource = HeightSource.ACTIVE_CAMERA:
	set(value):
		height_source = value
		emit_changed()

## Height source when a camera rig follows another player or the active camera belongs to SpectatorCamera. Free views fall back to camera height.
@export var spectator_source: SpectatorSource = SpectatorSource.CAMERA:
	set(value):
		spectator_source = value
		emit_changed()

## Shared world Y limits in metres, low then high.
@export var height_range: Vector2 = Vector2(-500.0, 1500.0):
	set(value):
		height_range = value
		emit_changed()

## Fixed source height and editor preview height in metres.
@export var fixed_height: float = 0.0:
	set(value):
		fixed_height = value
		emit_changed()

## Camera contribution when blending the player and camera positions.
@export_range(0,1,0.01) var camera_weight: float = 0.5:
	set(value):
		camera_weight = value
		emit_changed()

## Filter world height before applying layer curves.
@export var height_smoothing: Smoothing = Smoothing.SPEED_ADAPTIVE:
	set(value):
		height_smoothing = value
		emit_changed()

## Time constant in seconds for normal vertical travel.
@export_range(0,5,0.01) var smoothing_seconds: float = 0.25:
	set(value):
		smoothing_seconds = value
		emit_changed()

## Time constant in seconds at or above the adaptive speed threshold.
@export_range(0,5,0.01) var fast_smoothing_seconds: float = 0.08:
	set(value):
		fast_smoothing_seconds = value
		emit_changed()

## Vertical speed in metres per second at which fast smoothing applies.
@export_range(1,1000,1,"or_greater") var adaptive_speed: float = 40.0:
	set(value):
		adaptive_speed = value
		emit_changed()

## Ignore small changes from the last accepted height in metres.
@export_range(0,20,0.1) var height_dead_zone: float = 1.0:
	set(value):
		height_dead_zone = value
		emit_changed()

## Snap when a vertical jump exceeds this distance plus expected travel in the frame. Zero disables distance detection.
@export_range(0,2000,1,"or_greater") var teleport_distance: float = 100.0:
	set(value):
		teleport_distance = value
		emit_changed()

## Skip smoothing above this vertical speed in metres per second. Zero disables speed detection. Camera cuts always snap.
@export_range(0,2000,10,"or_greater") var snap_speed: float = 600.0:
	set(value):
		snap_speed = value
		emit_changed()

var _observed: Array[Layer] = []


func refresh_connections() -> void:
	for layer in _observed:
		if layer and layer.changed.is_connected(emit_changed):
			layer.changed.disconnect(emit_changed)
	_observed = layers.duplicate()
	for layer in layers:
		if layer and not layer.changed.is_connected(emit_changed):
			layer.changed.connect(emit_changed)


func active_layers(solo: int = -1) -> Array[Layer]:
	var result: Array[Layer] = []
	if solo >= 0:
		if solo < layers.size() and layers[solo] and layers[solo].texture:
			result.append(layers[solo])
		return result
	if enabled:
		for layer in layers:
			if layer and layer.enabled and layer.texture and layer.opacity > 0.0:
				result.append(layer)
	return result


func apply_to(material: ShaderMaterial, solo: int = -1, render_order: Array[Layer] = []) -> int:
	var authored: Array[Layer] = active_layers(solo)
	var limit: int = mini(authored.size(), MAX_LAYERS)
	# Apply the layer limit before grouping to preserve authored priority.
	render_order.clear()
	var ends: Vector2i = Vector2i.ZERO
	for stage in Layer.Placement.size():
		for i in limit:
			if authored[i].placement == stage:
				render_order.append(authored[i])
		if stage < Layer.Placement.IN_FRONT_OF_CLOUDS:
			ends[stage] = render_order.size()
	var count: int = render_order.size()
	material.set_shader_parameter("sky_stage_ends", ends)
	var sources: int = 0
	var data := PackedVector4Array()
	data.resize(MAX_LAYERS * 9)
	for i in MAX_LAYERS:
		material.set_shader_parameter("sky_image_%d" % i, render_order[i].texture if i < count else null)
		if i >= count:
			continue
		var layer: Layer = render_order[i]
		var axes: Basis = Basis.from_euler(Vector3(deg_to_rad(layer.pitch), deg_to_rad(global_rotation + layer.yaw), deg_to_rad(layer.roll)))
		if elevation_enabled and layer.projection == Layer.ProjectionMode.PLANAR and layer.track_world_height:
			axes = Basis(Vector3.UP, deg_to_rad(global_rotation + layer.yaw))
		var tint: Color = layer.tint.srgb_to_linear() * (master_brightness * layer.brightness)
		var scale: Vector2 = layer.uv_scale * Vector2(layer.horizontal_repetitions, layer.vertical_repetitions)
		var height: float = deg_to_rad(maxf(0.1, layer.angular_height))
		if layer.projection == Layer.ProjectionMode.CYLINDRICAL:
			height = -2.0 * tan(minf(height, deg_to_rad(179.0)) * 0.5)
		var base: int = i * 9
		var width: float = 2.0 * tan(deg_to_rad(clampf(layer.angular_width, 0.1, 179.0)) * 0.5)
		if layer.projection == Layer.ProjectionMode.DIRECTIONAL:
			axes = axes * Basis(Vector3.RIGHT, deg_to_rad(layer.elevation))
			height = 2.0 * tan(minf(height, deg_to_rad(179.0)) * 0.5)
		var cutoff: float = maxf(layer.horizon_cutoff, 1.0 if layer.projection == Layer.ProjectionMode.PLANAR else 0.0)
		var motion: Vector4 = Vector4.ZERO
		match layer.motion_source:
			Layer.MotionSource.INDEPENDENT:
				motion = Vector4(layer.scroll_speed.x, layer.scroll_speed.y, deg_to_rad(layer.rotation_speed), 0.0)
			Layer.MotionSource.ENVIRONMENT_TIME:
				var cycles: Vector2 = Vector2(layer.scroll_cycles_per_day)
				if layer.horizontal_wrap == Layer.Wrap.MIRROR:
					cycles.x *= 2.0
				if layer.vertical_wrap == Layer.Wrap.MIRROR:
					cycles.y *= 2.0
				motion = Vector4(cycles.x, cycles.y, TAU * layer.turns_per_day, 1.0)
			Layer.MotionSource.WEATHER_WIND:
				motion = Vector4(layer.wind_influence, layer.wind_influence, 0.0, 2.0)
		if motion.x != 0.0 or motion.y != 0.0 or motion.z != 0.0:
			sources |= 1 << layer.motion_source
		data[base] = Vector4(axes.x.x, axes.x.y, axes.x.z, layer.placement)
		data[base + 1] = Vector4(axes.y.x, axes.y.y, axes.y.z, deg_to_rad(layer.elevation))
		data[base + 2] = Vector4(axes.z.x, axes.z.y, axes.z.z, height)
		data[base + 3] = Vector4(scale.x, scale.y, layer.uv_offset.x, layer.uv_offset.y)
		data[base + 4] = Vector4(layer.horizontal_wrap, layer.vertical_wrap, layer.top_fade, layer.bottom_fade)
		data[base + 5] = Vector4(tint.r, tint.g, tint.b, layer.opacity)
		data[base + 6] = Vector4(layer.blend, float(layer.flip_horizontal), float(layer.flip_vertical), layer.projection)
		data[base + 7] = Vector4(width, 1.0 if layer.above_horizon else -1.0, sin(deg_to_rad(cutoff)), sin(deg_to_rad(minf(90.0, cutoff + layer.horizon_fade))))
		if layer.projection == Layer.ProjectionMode.DIRECTIONAL:
			data[base + 7] = Vector4(width, layer.side_fade, 0.0, 0.0)
		data[base + 8] = motion
	material.set_shader_parameter("sky_layer_data", data)
	material.set_shader_parameter("sky_layer_count", count)
	return sources
