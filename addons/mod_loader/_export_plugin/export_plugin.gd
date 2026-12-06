extends EditorExportPlugin

static var hook_pre_processor: _ModLoaderModHookPreProcessor
# Android port: an APK is a zip and can't contain the same path twice. On .pck
# exports the hooked copy added below overrides the original script, so on
# Android the original is skipped and only the hooked copy is exported.
static var is_android_export := false

func _get_name() -> String:
	return "Godot Mod Loader Export Plugin"

func _export_begin(features: PackedStringArray, is_debug: bool, path: String, flags: int) -> void:
	is_android_export = features.has("android")
	hook_pre_processor = _ModLoaderModHookPreProcessor.new()
	hook_pre_processor.process_begin()

func _export_file(path: String, type: String, features: PackedStringArray) -> void:
	if path.begins_with("res://addons") or path.begins_with("res://mods-unpacked"):
		return

	if type != "GDScript":
		return

	# Co-op: the hook pre-processor renames every function and puts a wrapper in
	# its place, which leaves @rpc on the renamed function and breaks networking.
	# Scripts with RPCs are exported untouched.
	if FileAccess.get_file_as_string(path).contains("@rpc"):
		return
	
	# skip() 
	# We can't skip any files anymore. 
	# Godot has now a weird bug where any file that's skipped cannot be added
	# During the project exporting process.
	var hookableFile = hook_pre_processor.process_script(path, true).to_utf8_buffer()
	add_file(path, hookableFile, false)
	if is_android_export:
		skip()
