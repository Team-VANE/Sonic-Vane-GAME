extends RefCounted

const WINDOW: Shader = preload("res://LS5Framework/Shaders/TerrainCutaway.gdshader")
const ALPHA_WINDOW: Shader = preload("res://LS5Framework/Shaders/TerrainCutawayAlpha.gdshader")
const MAPPED_WINDOW: Shader = preload("res://LS5Framework/Shaders/TerrainCutawayMapped.gdshader")
const OPEN_TIME: float = 0.08
const CLEAR_TIME: float = 0.08
const CLOSE_TIME: float = 0.16

## Track section between the player and the camera.
var _track: MeshInstance3D
## Uncut shadow geometry during the transition.
var _caster: MeshInstance3D
var _override: Material
var _originals: Array[Material] = []
var _windows: Array[ShaderMaterial] = []
var _opening: float = 0.0
var _hold: float = 0.0
var _body: RID


func reset() -> void:
	if not _body.is_valid():
		return
	if is_instance_valid(_track):
		_track.set_instance_shader_parameter(&"cutaway_focus", null)
		_track.set_instance_shader_parameter(&"cutaway_blocked", null)
		if _override and not _track.material_override:
			_track.material_override = _override
		for i: int in _originals.size():
			if _track.get_surface_override_material(i) == _windows[i]:
				_track.set_surface_override_material(i, _originals[i])
		if is_instance_valid(_caster):
			_track.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			_caster.hide()
			_caster.queue_free()
	_caster = null
	_track = null
	_body = RID()
	_override = null
	_originals.clear()
	_windows.clear()
	_opening = 0.0
	_hold = 0.0


func _channel_mask(channel: int) -> Vector4:
	if channel == BaseMaterial3D.TEXTURE_CHANNEL_GRAYSCALE:
		return Vector4(1.0 / 3.0, 1.0 / 3.0, 1.0 / 3.0, 0.0)
	var mask: Vector4 = Vector4.ZERO
	mask[channel] = 1.0
	return mask


func _make_window(source: StandardMaterial3D) -> ShaderMaterial:
	if not source or source.next_pass or source.shading_mode != BaseMaterial3D.SHADING_MODE_PER_PIXEL:
		return null
	if source.emission_texture or source.uv1_triplanar:
		return null
	var mapped: bool = source.normal_enabled or source.roughness_texture or source.metallic_texture
	if mapped and source.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS:
		return null
	if source.roughness_texture and source.metallic_texture and source.roughness_texture != source.metallic_texture:
		return null
	var window: ShaderMaterial = ShaderMaterial.new()
	match source.transparency:
		BaseMaterial3D.TRANSPARENCY_DISABLED:
			window.shader = MAPPED_WINDOW if mapped else WINDOW
		BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR:
			window.shader = MAPPED_WINDOW if mapped else WINDOW
			window.set_shader_parameter("alpha_cutoff", source.alpha_scissor_threshold)
		BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS:
			window.shader = ALPHA_WINDOW
		_:
			return null
	if mapped:
		if source.normal_enabled:
			window.set_shader_parameter("normal_texture", source.normal_texture)
			window.set_shader_parameter("normal_strength", source.normal_scale)
		# Imported glTF surfaces share one metallic-roughness texture.
		if source.roughness_texture or source.metallic_texture:
			window.set_shader_parameter("surface_texture", source.roughness_texture if source.roughness_texture else source.metallic_texture)
		if source.roughness_texture:
			window.set_shader_parameter("roughness_mask", _channel_mask(source.roughness_texture_channel))
		if source.metallic_texture:
			window.set_shader_parameter("metallic_mask", _channel_mask(source.metallic_texture_channel))
	var pixel: bool = source.texture_filter in [BaseMaterial3D.TEXTURE_FILTER_NEAREST, BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS]
	window.set_shader_parameter("pixel_filter", pixel)
	window.set_shader_parameter("pixel_texture" if pixel else "base_texture", source.albedo_texture)
	window.set_shader_parameter("tint", source.albedo_color)
	window.set_shader_parameter("use_vertex_color", source.vertex_color_use_as_albedo)
	window.set_shader_parameter("uv_transform", Vector4(source.uv1_scale.x, source.uv1_scale.y, source.uv1_offset.x, source.uv1_offset.y))
	window.set_shader_parameter("roughness", source.roughness)
	window.set_shader_parameter("metallic", source.metallic)
	window.set_shader_parameter("culling", source.cull_mode)
	if source.emission_enabled:
		window.set_shader_parameter("glow", source.emission)
		window.set_shader_parameter("glow_energy", source.emission_energy_multiplier)
	return window


func _attach(body: StaticBody3D) -> bool:
	var track: MeshInstance3D = body.get_parent() as MeshInstance3D
	if not track or not track.mesh or track.material_overlay or not track.is_visible_in_tree():
		return false
	if not track.mesh.resource_path.begins_with("res://LS5Framework/Scenes/Levels/"):
		return false
	if track.cast_shadow > GeometryInstance3D.SHADOW_CASTING_SETTING_ON:
		return false
	var surfaces: int = track.mesh.get_surface_count()
	if not surfaces:
		return false
	# Resolve the whole section before bypassing its collision body.
	var variants: Dictionary[Material, ShaderMaterial] = {}
	var windows: Array[ShaderMaterial] = []
	for i: int in surfaces:
		var source: StandardMaterial3D = track.get_active_material(i) as StandardMaterial3D
		if not source:
			return false
		if not variants.has(source):
			var window: ShaderMaterial = _make_window(source)
			if not window:
				return false
			variants[source] = window
		windows.append(variants[source])
	reset()
	_track = track
	_body = body.get_rid()
	_windows = windows
	_override = track.material_override
	if track.cast_shadow:
		_caster = MeshInstance3D.new()
		_caster.mesh = track.mesh
		_caster.layers = track.layers
		_caster.material_override = _override
		_caster.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		track.add_child(_caster, false, Node.INTERNAL_MODE_BACK)
		track.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	track.material_override = null
	for i: int in surfaces:
		_originals.append(track.get_surface_override_material(i))
		if _caster:
			_caster.set_surface_override_material(i, _originals[i])
		track.set_surface_override_material(i, _windows[i])
	return true


func resolve(space: PhysicsDirectSpaceState3D, query: PhysicsRayQueryParameters3D, hit: Dictionary, up: Vector3, lead: float, delta: float) -> Dictionary:
	if not up and not _body.is_valid():
		return hit
	var origin: Vector3 = query.from
	var lens: Vector3 = query.to
	var candidate: Dictionary = hit
	if up and not hit:
		# Follow the collision ray through one-sided track faces.
		query.from = lens
		query.to = lens + origin.direction_to(lens) * lead
		candidate = space.intersect_ray(query)
		query.from = origin
		query.to = lens
	# Only the supporting section can start a cutaway.
	if up and candidate and candidate.rid != _body and candidate.collider is StaticBody3D:
		query.to = origin - up * 3.0
		var support: Dictionary = space.intersect_ray(query)
		query.to = lens
		if support and support.rid == candidate.rid:
			_attach(candidate.collider)
	if not is_instance_valid(_track):
		if _body.is_valid():
			reset()
		return hit

	var blocked: bool = hit and hit.rid == _body
	if blocked:
		var excluded: Array[RID] = query.exclude
		excluded.append(_body)
		query.exclude = excluded
		hit = space.intersect_ray(query)
	if candidate and candidate.rid == _body:
		_hold = CLEAR_TIME
		_opening = move_toward(_opening, 1.0, delta / OPEN_TIME)
	else:
		var fade: float = maxf(delta - _hold, 0.0)
		_hold = maxf(_hold - delta, 0.0)
		_opening = move_toward(_opening, 0.0, fade / CLOSE_TIME)
		if not _opening:
			reset()
			return hit
	_track.set_instance_shader_parameter(&"cutaway_focus", Vector4(origin.x, origin.y, origin.z, _opening))
	_track.set_instance_shader_parameter(&"cutaway_blocked", blocked)
	return hit
