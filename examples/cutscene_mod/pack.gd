extends SceneTree

const SOURCE_DIR: String = "res://examples/cutscene_mod/"
const PACK_NAME: String = "lookout_relay.pck"
const FILES: Dictionary[String, String] = {
	"LVL_LookoutRelay.tres": "res://LS5Framework/Scenes/Levels/LVL_LookoutRelay.tres",
	"LookoutRelay.tscn": SOURCE_DIR + "LookoutRelay.tscn",
	"LookoutRelaySequence.tres": SOURCE_DIR + "LookoutRelaySequence.tres",
}


func _initialize() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.size() != 1 or not args[0].is_absolute_path():
		printerr("Pass the absolute output directory after --.")
		quit(2)
		return
	var output: String = args[0]
	var error: Error = DirAccess.make_dir_recursive_absolute(output)
	var packer: PCKPacker = PCKPacker.new()
	if error == OK:
		error = packer.pck_start(output.path_join(PACK_NAME))
	for file: String in FILES:
		if error == OK:
			error = packer.add_file(FILES[file], SOURCE_DIR + file)
	if error == OK:
		error = packer.flush()
	if error == OK:
		var manifest: String = PACK_NAME + ".manifest.json"
		error = DirAccess.copy_absolute(SOURCE_DIR + manifest, output.path_join(manifest))
	if error != OK:
		printerr("Could not package Lookout Relay: ", error_string(error))
	else:
		print("Packaged Lookout Relay: ", output.path_join(PACK_NAME))
	quit(0 if error == OK else 1)
