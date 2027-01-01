extends Node

class Sample:
	var submerged: bool = false
	var has_tint: bool = false
	var tint: Color = Color.WHITE
	var absorption: bool = false

## Detection boxes shared by camera sampling and precipitation clipping.
var shapes: Array[CollisionShape3D] = []
var _sample := Sample.new()
var _camera_id: int = 0
var _frame: int = -1
var _point: Vector3 = Vector3.ZERO


func _ready() -> void:
	get_tree().node_added.connect(_register_shape)
	for area: Node in get_tree().get_nodes_in_group(&"water"):
		for child: Node in area.get_children():
			_register_shape(child)


func _register_shape(node: Node) -> void:
	if not node is CollisionShape3D:
		return
	var area: Node = node.get_parent()
	if not area is Area3D or not area.is_in_group(&"water"):
		return
	shapes.append(node)
	node.tree_exiting.connect(_remove_shape.bind(node), CONNECT_ONE_SHOT)
	_frame = -1


func _remove_shape(shape: CollisionShape3D) -> void:
	shapes.erase(shape)
	_frame = -1


func sample(camera: Camera3D) -> Sample:
	var frame: int = Engine.get_physics_frames()
	var point: Vector3 = camera.global_position
	var id: int = camera.get_instance_id()
	if _frame == frame and _camera_id == id and _point == point:
		return _sample
	_frame = frame
	_camera_id = id
	_point = point
	_sample.submerged = false
	_sample.has_tint = false
	_sample.absorption = false
	var world: World3D = camera.get_world_3d()
	for shape: CollisionShape3D in shapes:
		if shape.disabled or shape.get_world_3d() != world:
			continue
		var box := shape.shape as BoxShape3D
		if not box:
			continue
		var local: Vector3 = shape.to_local(point)
		if not AABB(-box.size * 0.5, box.size).has_point(local):
			continue
		var volume: Node = shape.get_parent().get_parent()
		if volume.has_method("contains_water_point") and not volume.call("contains_water_point", point):
			continue
		_sample.submerged = true
		if volume.get("override_tint"):
			_sample.has_tint = true
			_sample.tint = volume.get("tint_color_override")
		if volume.has_method("is_depth_effect_active") and volume.call("is_depth_effect_active") and volume.get("underwater_depth_effect"):
			_sample.absorption = true
	return _sample
