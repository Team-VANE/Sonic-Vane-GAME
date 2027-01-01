@tool
class_name SkyboxLayer
extends Resource

enum Placement { BEHIND_CELESTIALS, BEHIND_CLOUDS, IN_FRONT_OF_CLOUDS }
enum ProjectionMode { CYLINDRICAL, EQUIRECTANGULAR, DIRECTIONAL, PLANAR, PLANAR_CAP }
enum PlaneCrossing { FADE_OUT, KEEP_SIDE, SWITCH_SIDE, HANDOFF }
enum MotionSource { INDEPENDENT, ENVIRONMENT_TIME, WEATHER_WIND }
enum Wrap { REPEAT, MIRROR, SINGLE, CLAMP }
enum Blend { ALPHA, ADDITIVE, MULTIPLY, SCREEN, REPLACE }
enum Lighting { UNLIT, ENVIRONMENT, AMBIENT, CUSTOM, EMISSIVE }
enum WeatherVisibility { TRANSPARENCY, ATMOSPHERIC_FADE, COMBINED }
enum ElevationMode { FIXED, OFFSET, ABSOLUTE }
enum Interpolation { LINEAR, SMOOTHSTEP, EASE_IN, EASE_OUT, CUSTOM }
enum Anchor { NONE, ZENITH, NADIR }

## Hide this layer without removing it from the stack.
@export var enabled: bool = true:
	set(value):
		enabled = value
		emit_changed()

## Source image. Transparent pixels reveal earlier layers in Alpha mode.
@export var texture: Texture2D:
	set(value):
		texture = value
		emit_changed()

## Rendering stage. Later entries in the same stage draw on top.
@export var placement: Placement = Placement.BEHIND_CLOUDS:
	set(value):
		placement = value
		emit_changed()

## Directional places a single rectangle. Planar recedes towards the horizon. Planar Cap maps a flat disk around the pole.
@export var projection: ProjectionMode = ProjectionMode.CYLINDRICAL:
	set(value):
		projection = value
		emit_changed()

## Replace ignores image alpha. All modes respect opacity and edge fades.
@export var blend: Blend = Blend.ALPHA:
	set(value):
		blend = value
		emit_changed()

## Overall layer visibility.
@export_range(0, 1, 0.01) var opacity: float = 1.0:
	set(value):
		opacity = value
		emit_changed()

## Colour multiplier applied before blending.
@export_color_no_alpha var tint: Color = Color.WHITE:
	set(value):
		tint = value
		emit_changed()

## Linear brightness multiplier.
@export_range(0, 8, 0.01, "or_greater") var brightness: float = 1.0:
	set(value):
		brightness = value
		emit_changed()

@export_group("Tiling")

## Copies around the horizon, across the image, or across two plane heights. Use even counts for mirrored panoramas.
@export_range(1, 64) var horizontal_repetitions: int = 1:
	set(value):
		horizontal_repetitions = value
		emit_changed()

## Copies across the band height or plane depth. Match horizontal repetitions for square planar tiles.
@export_range(1, 32) var vertical_repetitions: int = 1:
	set(value):
		vertical_repetitions = value
		emit_changed()

## Single hides samples outside one copy. Clamp extends edge pixels.
@export var horizontal_wrap: Wrap = Wrap.REPEAT:
	set(value):
		horizontal_wrap = value
		emit_changed()

## Vertical sampling inside the band. Increase angular height to extend the band.
@export var vertical_wrap: Wrap = Wrap.SINGLE:
	set(value):
		vertical_wrap = value
		emit_changed()

## Reverse the sampled image horizontally.
@export var flip_horizontal: bool = false:
	set(value):
		flip_horizontal = value
		emit_changed()

## Reverse the sampled image vertically.
@export var flip_vertical: bool = false:
	set(value):
		flip_vertical = value
		emit_changed()

## Sampling offset in texture widths and heights.
@export var uv_offset: Vector2 = Vector2.ZERO:
	set(value):
		uv_offset = value
		emit_changed()

## Sampling scale around the centre of the band. Larger values show more copies.
@export var uv_scale: Vector2 = Vector2.ONE:
	set(value):
		uv_scale = value
		emit_changed()

@export_group("Orientation")

## Heading around world up in degrees.
@export_range(-360,360,0.1,"degrees") var yaw: float = 0.0:
	set(value):
		yaw = value
		emit_changed()

## Tilt the local horizon in degrees.
@export_range(-180,180,0.1,"degrees") var pitch: float = 0.0:
	set(value):
		pitch = value
		emit_changed()

## Bank the local horizon in degrees.
@export_range(-180,180,0.1,"degrees") var roll: float = 0.0:
	set(value):
		roll = value
		emit_changed()

## Band or image centre above the local horizon. Planes use Above Horizon instead.
@export_range(-90,90,0.1,"degrees") var elevation: float = 0.0:
	set(value):
		elevation = value
		emit_changed()

## Vertical coverage for bands and directional images. Perspective angles are limited to 179 degrees.
@export_range(0.1,180,0.1,"degrees") var angular_height: float = 90.0:
	set(value):
		angular_height = value
		emit_changed()

## Horizontal field of view for a directional image centred on the layer heading.
@export_range(0.1,179,0.1,"degrees") var angular_width: float = 45.0:
	set(value):
		angular_width = value
		emit_changed()

@export_group("Height UV Scroll")

## Use the elevation range and response curve to change texture coordinates independently of the layer boundaries.
@export var height_uv_enabled: bool = false:
	set(value):
		height_uv_enabled = value
		emit_changed()

## Additional UV offset at minimum height, in texture copies. Use Repeat or Mirror for a continuous scroll.
@export var low_uv_offset: Vector2 = Vector2.ZERO:
	set(value):
		low_uv_offset = value
		emit_changed()

## Additional UV offset at maximum height, in texture copies.
@export var high_uv_offset: Vector2 = Vector2.ZERO:
	set(value):
		high_uv_offset = value
		emit_changed()

## UV scale multipliers at low and high altitude. Larger values show more texture copies.
@export var height_uv_scale: Vector2 = Vector2.ONE:
	set(value):
		height_uv_scale = value
		emit_changed()

@export_group("World Height Tracking")

## For Directional images, aim at a fixed world height. For Planar layers, project a horizontal plane at that height. Overrides angular elevation response.
@export var track_world_height: bool = false:
	set(value):
		track_world_height = value
		emit_changed()

## World Y of the virtual plane or the centre of a directional image in metres.
@export var world_height: float = 0.0:
	set(value):
		world_height = value
		emit_changed()

## Horizontal distance to the directional image in metres. Larger distances reduce angular movement.
@export_range(1,100000,1,"or_greater") var tracking_distance: float = 2000.0:
	set(value):
		tracking_distance = value
		emit_changed()

## Shrink directional images with increasing distance from their world height.
@export var scale_with_distance: bool = false:
	set(value):
		scale_with_distance = value
		emit_changed()

## Fraction of a directional image faded at each horizontal edge.
@export_range(0,0.5,0.001) var side_fade: float = 0.0:
	set(value):
		side_fade = value
		emit_changed()

## World metres per texture copy on a virtual plane before repetitions and UV scale.
@export_range(1,50000,1,"or_greater") var plane_tile_size: float = 1000.0:
	set(value):
		plane_tile_size = value
		emit_changed()

## Virtual plane extent in metres from the viewer along the horizontal plane. Zero uses only the horizon cutoff.
@export_range(0,100000,1,"or_greater") var plane_radius: float = 12000.0:
	set(value):
		plane_radius = value
		emit_changed()

## Fade Out hides the plane beyond the crossing. Keep Side holds it on its authored side. Switch Side crosses to the opposite hemisphere. Handoff leaves a clear zone for physical clouds.
@export var plane_crossing: PlaneCrossing = PlaneCrossing.FADE_OUT:
	set(value):
		plane_crossing = value
		emit_changed()

## Vertical metres over which the plane fades near a crossing. Keep Side uses this as a minimum apparent distance.
@export_range(0.1,5000,0.1,"or_greater") var crossing_fade: float = 40.0:
	set(value):
		crossing_fade = value
		emit_changed()

## Half-height of the clear zone around the plane in Handoff mode, in metres.
@export_range(0,5000,0.1,"or_greater") var handoff_distance: float = 25.0:
	set(value):
		handoff_distance = value
		emit_changed()

@export_group("Planar Mapping")

## Place the plane overhead instead of below the horizon.
@export var above_horizon: bool = false:
	set(value):
		above_horizon = value
		emit_changed()

## Minimum angle away from the horizon. Perspective planes stop at least one degree from the horizon.
@export_range(0,89,0.1,"degrees") var horizon_cutoff: float = 5.0:
	set(value):
		horizon_cutoff = value
		emit_changed()

## Fade in from the horizon cutoff over this angle.
@export_range(0,90,0.1,"degrees") var horizon_fade: float = 10.0:
	set(value):
		horizon_fade = value
		emit_changed()

@export_group("Motion")

## Independent uses elapsed seconds. Environment Time follows the day clock. Weather Wind samples the procedural cloud offset.
@export var motion_source: MotionSource = MotionSource.INDEPENDENT:
	set(value):
		motion_source = value
		emit_changed()

## Texture sampling offset per second for independent motion. Use Repeat or Mirror on scrolling axes.
@export var scroll_speed: Vector2 = Vector2.ZERO:
	set(value):
		scroll_speed = value
		emit_changed()

## Independent heading rotation in degrees per second.
@export_range(-360,360,0.01,"or_greater","or_less") var rotation_speed: float = 0.0:
	set(value):
		rotation_speed = value
		emit_changed()

## Whole texture cycles per game day. Mirrored axes advance two copies per cycle.
@export var scroll_cycles_per_day: Vector2i = Vector2i.ZERO:
	set(value):
		scroll_cycles_per_day = value
		emit_changed()

## Whole heading revolutions per game day.
@export var turns_per_day: int = 0:
	set(value):
		turns_per_day = value
		emit_changed()

## Cloud offset multiplier for Weather Wind. Negative values reverse the drift.
@export_range(-10,10,0.01,"or_greater","or_less") var wind_influence: float = 1.0:
	set(value):
		wind_influence = value
		emit_changed()

@export_group("Edge Fading")

## Fraction of the band faded at the top.
@export_range(0,1,0.001) var top_fade: float = 0.0:
	set(value):
		top_fade = value
		emit_changed()

## Fraction of the band faded at the bottom.
@export_range(0,1,0.001) var bottom_fade: float = 0.0:
	set(value):
		bottom_fade = value
		emit_changed()

@export_group("Lighting")

## Environment uses horizon colour. Ambient includes ambient energy. Custom samples the daily gradient. Emissive bypasses scene tint and lightning.
@export var lighting_mode: Lighting = Lighting.UNLIT:
	set(value):
		lighting_mode = value
		emit_changed()

## Custom colour over 24 hours from midnight. Alpha scales opacity in all lighting modes.
@export var daily_tint: Gradient:
	set(value):
		if daily_tint and daily_tint.changed.is_connected(emit_changed):
			daily_tint.changed.disconnect(emit_changed)
		daily_tint = value
		if daily_tint:
			daily_tint.changed.connect(emit_changed)
		emit_changed()

## Strength of the selected lighting tint.
@export_range(0,1,0.01) var lighting_influence: float = 1.0:
	set(value):
		lighting_influence = value
		emit_changed()

## Minimum linear channel value in the daily lighting multiplier.
@export_range(0,1,0.01) var minimum_brightness: float = 0.0:
	set(value):
		minimum_brightness = value
		emit_changed()

## Extra cool illumination at the peak of a lightning strike. Zero disables flashes.
@export_range(0,3,0.01) var lightning_influence: float = 0.0:
	set(value):
		lightning_influence = value
		emit_changed()

@export_group("Elevation Response")

## Offset adds to the authored centre. Absolute replaces it. Caps move the free edge and planes change the horizon cutoff.
@export var elevation_mode: ElevationMode = ElevationMode.FIXED:
	set(value):
		elevation_mode = value
		emit_changed()

## Use the profile height range instead of the layer range.
@export var inherit_height_range: bool = true:
	set(value):
		inherit_height_range = value
		emit_changed()

## Local low and high world Y limits in metres.
@export var height_range: Vector2 = Vector2(-500.0, 1500.0):
	set(value):
		height_range = value
		emit_changed()

## Degrees at minimum world height. Positive values move upwards.
@export_range(-180,180,0.1,"degrees") var low_elevation: float = 0.0:
	set(value):
		low_elevation = value
		emit_changed()

## Degrees at maximum world height.
@export_range(-180,180,0.1,"degrees") var high_elevation: float = 0.0:
	set(value):
		high_elevation = value
		emit_changed()

## Interpolation between the two elevation endpoints.
@export var height_interpolation: Interpolation = Interpolation.SMOOTHSTEP:
	set(value):
		height_interpolation = value
		emit_changed()

## Hold endpoint values outside the height range. Disable for linear extrapolation beyond the endpoints.
@export var clamp_height: bool = true:
	set(value):
		clamp_height = value
		emit_changed()

## Normalised response over the height range when using Custom interpolation.
@export var height_curve: Curve:
	set(value):
		if height_curve and height_curve.changed.is_connected(emit_changed):
			height_curve.changed.disconnect(emit_changed)
		height_curve = value
		if height_curve:
			height_curve.changed.connect(emit_changed)
		emit_changed()

## Extra smoothing in seconds after the profile response. Linked caps inherit their source's final movement.
@export_range(0,5,0.01) var layer_smoothing: float = 0.0:
	set(value):
		layer_smoothing = value
		emit_changed()

## Maximum elevation change in degrees per second. Zero is unrestricted. Teleports bypass this limit.
@export_range(0,360,0.1,"or_greater") var max_angular_speed: float = 0.0:
	set(value):
		max_angular_speed = value
		emit_changed()

@export_group("Cap Boundaries")

## Lock the top or bottom edge to its pole. The opposite edge follows height or a linked layer.
@export var anchor: Anchor = Anchor.NONE:
	set(value):
		anchor = value
		emit_changed()

## Resource name of the layer whose upper edge meets a zenith cap or lower edge meets a nadir cap. Overrides independent scrolling.
@export var follow_layer: StringName = &"":
	set(value):
		follow_layer = value
		emit_changed()

## Degrees of coverage beyond the linked edge.
@export_range(0,90,0.1,"degrees") var boundary_overlap: float = 5.0:
	set(value):
		boundary_overlap = value
		emit_changed()

## Degrees faded inward from the moving edge. The pole remains fully covered.
@export_range(0,90,0.1,"degrees") var boundary_fade: float = 3.0:
	set(value):
		boundary_fade = value
		emit_changed()

## Minimum and maximum cap span in degrees.
@export var cap_height_limits: Vector2 = Vector2(1.0,180.0):
	set(value):
		cap_height_limits = value
		emit_changed()

## Keep the original vertical texture scale anchored at the pole. Single extends its edge. Planar caps always keep their scale.
@export var preserve_texture_scale: bool = false:
	set(value):
		preserve_texture_scale = value
		emit_changed()

@export_group("Weather Response")

## Transparency reveals the background. Atmospheric Fade replaces lost detail with air colour. Combined also reduces opacity.
@export var weather_visibility: WeatherVisibility = WeatherVisibility.TRANSPARENCY:
	set(value):
		weather_visibility = value
		emit_changed()

## Fraction of weather visibility loss applied to opacity in Combined mode. The remainder fades detail into the atmosphere.
@export_range(0,1,0.01) var transparency_share: float = 0.5:
	set(value):
		transparency_share = value
		emit_changed()

## Block celestial light and lens flare using the authored silhouette even when weather lowers opacity. Applies in front of celestial bodies only.
@export var solid_silhouette: bool = false:
	set(value):
		solid_silhouette = value
		emit_changed()

## Overall influence of clouds, fog and precipitation on visibility and haze.
@export_range(0,1,0.01) var weather_influence: float = 1.0:
	set(value):
		weather_influence = value
		emit_changed()

## Permanent blend towards the horizon colour, including in clear weather.
@export_range(0,1,0.01) var atmospheric_haze: float = 0.0:
	set(value):
		atmospheric_haze = value
		emit_changed()

## Apparent distance in metres for fog attenuation. Zero ignores environmental fog.
@export_range(0,10000,1,"or_greater") var fog_distance: float = 0.0:
	set(value):
		fog_distance = value
		emit_changed()

## Strength of the fog colour blended into this layer.
@export_range(0,1,0.01) var fog_influence: float = 1.0:
	set(value):
		fog_influence = value
		emit_changed()

## Visibility loss under dense fog at the configured distance, applied through Weather Visibility.
@export_range(0,1,0.01) var fog_visibility_loss: float = 0.0:
	set(value):
		fog_visibility_loss = value
		emit_changed()

## Visibility loss under fully opaque clouds.
@export_range(0,1,0.01) var cloud_cover_influence: float = 0.0:
	set(value):
		cloud_cover_influence = value
		emit_changed()

## Visibility loss at full combined rain and snow intensity.
@export_range(0,1,0.01) var precipitation_influence: float = 0.0:
	set(value):
		precipitation_influence = value
		emit_changed()

## Minimum fraction of image detail retained during adverse weather.
@export_range(0,1,0.01) var minimum_visibility: float = 0.0:
	set(value):
		minimum_visibility = value
		emit_changed()


func sample_environment(hour_fraction: float, horizon: Color, ambient: Color, fog_color: Color,
		density: float, overcast: float, precipitation: float, output: PackedVector4Array, index: int) -> float:
	var daily: Color = daily_tint.sample(hour_fraction) if daily_tint else Color.WHITE
	var light: Color = Color.WHITE
	match lighting_mode:
		Lighting.ENVIRONMENT:
			light = horizon
		Lighting.AMBIENT:
			light = ambient
		Lighting.CUSTOM:
			light = daily.srgb_to_linear()
	light = Color.WHITE.lerp(light, lighting_influence)
	var fog: float = 1.0 - exp(-density * fog_distance)
	var visibility: float = (1.0 - overcast * cloud_cover_influence) * (1.0 - precipitation * precipitation_influence)
	visibility *= 1.0 - fog * fog_visibility_loss
	visibility = lerpf(1.0, maxf(minimum_visibility, visibility), weather_influence)
	var fog_mix: float = fog * fog_influence * weather_influence
	var transmission: float = (1.0 - atmospheric_haze) * (1.0 - fog_mix)
	var scatter: Color = horizon * (atmospheric_haze * (1.0 - fog_mix)) + fog_color * fog_mix
	var opacity_factor: float = visibility
	if weather_visibility != WeatherVisibility.TRANSPARENCY:
		var share: float = transparency_share if weather_visibility == WeatherVisibility.COMBINED else 0.0
		opacity_factor = lerpf(1.0, visibility, share)
		var detail: float = visibility / opacity_factor if opacity_factor > 0.0 else 0.0
		transmission *= detail
		scatter = horizon.lerp(fog_color, fog_mix).lerp(scatter, detail)
	var flash: float = 0.0 if lighting_mode == Lighting.EMISSIVE else lightning_influence * transmission
	output[index] = Vector4(maxf(light.r, minimum_brightness) * transmission,
		maxf(light.g, minimum_brightness) * transmission, maxf(light.b, minimum_brightness) * transmission,
		opacity_factor * daily.a)
	output[index + 1] = Vector4(scatter.r, scatter.g, scatter.b, flash)
	return daily.a if solid_silhouette and placement != Placement.BEHIND_CELESTIALS else -1.0


## Samples the same projected silhouette as day_night_sky for a directional flare.
func flare_coverage(direction: Vector3, data: PackedVector4Array, base: int, motion: Vector4, mask: Image, rotation: Vector2 = Vector2.ZERO) -> float:
	var x: Vector4 = data[base]
	var y: Vector4 = data[base + 1]
	var z: Vector4 = data[base + 2]
	var axes: Basis = Basis(Vector3(x.x, x.y, x.z), Vector3(y.x, y.y, y.z), Vector3(z.x, z.y, z.z))
	var mapping: Vector4 = data[base + 7]
	var sampling: Vector4 = data[base + 4]
	var speed: Vector4 = data[base + 8]
	var clock: float = motion.y if motion_source == MotionSource.ENVIRONMENT_TIME else motion.x
	var drift: Vector2 = Vector2(speed.x, speed.y) * (Vector2(motion.z, motion.w) if motion_source == MotionSource.WEATHER_WIND else Vector2.ONE * clock)
	if rotation == Vector2.ZERO:
		rotation = Vector2.from_angle(clock * speed.z)
	var ray: Vector3 = Vector3(direction.x * rotation.x - direction.z * rotation.y, direction.y,
		direction.x * rotation.y + direction.z * rotation.x) * axes
	var coords: Vector2
	var weight: float = data[base + 5].w
	if weight <= 0.0:
		return 0.0
	if projection == ProjectionMode.PLANAR or projection == ProjectionMode.PLANAR_CAP:
		var depth: float = ray.y * mapping.y
		if depth < mapping.z:
			return 0.0
		if mapping.w > mapping.z:
			weight *= smoothstep(mapping.z, mapping.w, depth)
		coords = Vector2(ray.x, ray.z) * 0.5 / (depth if projection == ProjectionMode.PLANAR else 1.0 + depth)
	else:
		if projection == ProjectionMode.DIRECTIONAL:
			if ray.z >= -0.000001:
				return 0.0
			coords = Vector2(ray.x, -ray.y) / (-ray.z * Vector2(mapping.x, z.w))
			if absf(coords.x) > 0.5:
				return 0.0
			if mapping.y > 0.0:
				weight *= smoothstep(0.0, mapping.y, 0.5 - absf(coords.x))
		else:
			var latitude: float = asin(clampf(ray.y, -1.0, 1.0)) - y.w
			if z.w < 0.0 and absf(latitude) >= PI * 0.5:
				return 0.0
			coords.y = tan(latitude) / z.w if z.w < 0.0 else -latitude / z.w
			coords.x = atan2(ray.x, -ray.z) / TAU if ray.x * ray.x + ray.z * ray.z >= 1e-12 else 0.0
		if absf(coords.y) > 0.500001:
			return 0.0
		coords.y = clampf(coords.y, -0.5, 0.5)
		if sampling.z > 0.0:
			weight *= smoothstep(0.0, sampling.z, coords.y + 0.5)
		if sampling.w > 0.0:
			weight *= smoothstep(0.0, sampling.w, 0.5 - coords.y)
	var transform_uv: Vector4 = data[base + 3]
	var uv: Vector2 = coords * Vector2(transform_uv.x, transform_uv.y) + Vector2(0.5, 0.5) + Vector2(transform_uv.z, transform_uv.w) + drift
	if horizontal_wrap == Wrap.SINGLE and (uv.x < 0.0 or uv.x > 1.0):
		return 0.0
	if int(sampling.y) == Wrap.SINGLE and (uv.y < 0.0 or uv.y > 1.0):
		return 0.0
	if not mask or blend == Blend.REPLACE:
		return weight
	uv.x = _wrap_sample(uv.x, horizontal_wrap, flip_horizontal)
	uv.y = _wrap_sample(uv.y, int(sampling.y) as Wrap, flip_vertical)
	var size: Vector2i = mask.get_size()
	var point: Vector2 = (uv * Vector2(size) - Vector2(0.5, 0.5)).clamp(Vector2.ZERO, Vector2(size - Vector2i.ONE))
	var lo: Vector2i = Vector2i(point)
	var hi: Vector2i = (lo + Vector2i.ONE).min(size - Vector2i.ONE)
	var a: float = lerpf(mask.get_pixel(lo.x, lo.y).a, mask.get_pixel(hi.x, lo.y).a, point.x - lo.x)
	var b: float = lerpf(mask.get_pixel(lo.x, hi.y).a, mask.get_pixel(hi.x, hi.y).a, point.x - lo.x)
	return weight * lerpf(a, b, point.y - lo.y)


func _wrap_sample(value: float, mode: Wrap, flip: bool) -> float:
	if mode == Wrap.REPEAT:
		value = fposmod(value, 1.0)
	elif mode == Wrap.MIRROR:
		value = 1.0 - absf(fposmod(value, 2.0) - 1.0)
	else:
		value = clampf(value, 0.0, 1.0)
	return 1.0 - value if flip else value
