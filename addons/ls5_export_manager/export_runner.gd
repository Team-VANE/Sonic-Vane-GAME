@tool
extends RefCounted

const SCRIPT: String = "res://.github/scripts/validate_export_lists.py"


static func _candidates() -> PackedStringArray:
	var paths: PackedStringArray = []
	var override: String = OS.get_environment("VANE_PYTHON")
	if override:
		paths.append(override)
		return paths
	if OS.get_name() != "Windows":
		return PackedStringArray(["python3", "/opt/homebrew/bin/python3", "/usr/local/bin/python3"])
	for folder: String in OS.get_environment("PATH").split(";", false):
		if folder.to_lower().contains("windowsapps"):
			continue
		for name: String in ["python.exe", "py.exe"]:
			var exe: String = folder.strip_edges().trim_prefix('"').trim_suffix('"').path_join(name)
			if FileAccess.file_exists(exe) and not paths.has(exe):
				paths.append(exe)
	var foundation: String = OS.get_environment("ProgramFiles").path_join("Blender Foundation")
	if DirAccess.dir_exists_absolute(foundation):
		var versions: PackedStringArray = DirAccess.get_directories_at(foundation)
		versions.reverse()
		for folder: String in versions:
			if folder.begins_with("Blender "):
				var exe: String = foundation.path_join(folder).path_join(folder.trim_prefix("Blender ")).path_join("python/bin/python.exe")
				if FileAccess.file_exists(exe):
					paths.append(exe)
	return paths


static func run(preview: String, deep: bool, apply: bool, assignments: Dictionary) -> Dictionary:
	var python: String = ""
	for candidate: String in _candidates():
		if OS.execute(candidate, ["-B", "-c", "import sys; sys.exit(sys.version_info < (3, 10))"]) == 0:
			python = candidate
			break
	if not python:
		return {"error": "Python 3.10 or newer is required. Set VANE_PYTHON to the executable path and restart Godot."}
	var args: PackedStringArray = ["-B", "-X", "utf8", ProjectSettings.globalize_path(SCRIPT)]
	for path: String in assignments:
		args.append_array(["--assign", path, assignments[path]])
	if deep:
		args.append_array(["--godot", OS.get_executable_path()])
	args.append_array(["--apply" if apply else "--preview", preview])
	var output: Array = []
	var code: int = OS.execute(python, args, output, true)
	var log_text: String = "\n".join(output).strip_edges()
	if not apply and FileAccess.file_exists(preview):
		var report: Variant = JSON.parse_string(FileAccess.get_file_as_string(preview))
		if report is Dictionary and (not code or report.get("errors", [])):
			return {"report": report}
	if code or not apply:
		return {"error": log_text.right(1500) if log_text else "The export check could not start. Check the Python path."}
	return {"saved": true}
