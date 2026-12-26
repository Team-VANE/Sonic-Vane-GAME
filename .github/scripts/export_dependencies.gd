extends MainLoop


func _initialize() -> void:
	var path: String = OS.get_cmdline_user_args()[0]
	var queue: Array = JSON.parse_string(FileAccess.get_file_as_string(path))
	var graph: Dictionary = {}
	while queue:
		var source: String = queue.pop_back()
		if graph.has(source) or not FileAccess.file_exists(source):
			continue
		var children: PackedStringArray = []
		for dependency: String in ResourceLoader.get_dependencies(source):
			var target: String = dependency.split("::")[-1]
			if target.begins_with("uid://"):
				target = ResourceUID.get_id_path(ResourceUID.text_to_id(target))
			if target.begins_with("res://"):
				children.append(target)
				queue.append(target)
		graph[source] = children
	var output: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if not output:
		push_error("Unable to write dependency report.")
		return
	output.store_string(JSON.stringify(graph))
	output.close()


func _process(_delta: float) -> bool:
	return true

