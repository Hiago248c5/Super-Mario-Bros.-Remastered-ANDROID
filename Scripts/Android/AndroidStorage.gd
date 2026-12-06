class_name AndroidStorage
extends RefCounted
## Android port: decides where the game keeps its user data.
##
## On Android the game stores everything (resource packs, mods, custom
## characters, levels, saves, screenshots...) inside a folder called
## SMB1RANDROIDAPPDATA at the root of the device's internal storage
## (/storage/emulated/0/SMB1RANDROIDAPPDATA) instead of the hidden
## Android/data app folder, so the user can manage it with any file manager.
##
## That requires "All files access" (MANAGE_EXTERNAL_STORAGE) on Android 11+,
## or WRITE_EXTERNAL_STORAGE on older versions. Until it is granted the game
## falls back to the private app storage (user://).

const FOLDER_NAME := "SMB1RANDROIDAPPDATA"
const STATE_FILE := "user://android_storage.cfg"
const GATE_SCENE := "res://Scenes/Android/AndroidStorageGate.tscn"
## Entries of user:// that are never copied when migrating to the shared folder.
const MIGRATION_EXCLUDES := ["shader_cache", "vulkan", "logs", "android_storage.cfg", "mod_loader_cache.json"]

static var _resolved := false
static var _cached_dir := ""


static func is_android() -> bool:
	return OS.has_feature("android")


## Root of the shared internal storage, normally /storage/emulated/0
static func get_external_root() -> String:
	var docs := OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS)
	if docs != "":
		return docs.get_base_dir()
	return "/storage/emulated/0"


static func get_target_dir() -> String:
	return get_external_root().path_join(FOLDER_NAME)


## Creates the folder (if needed) and checks that we can really write into it.
static func can_write_to(dir: String) -> bool:
	if not DirAccess.dir_exists_absolute(dir):
		if DirAccess.make_dir_recursive_absolute(dir) != OK:
			return false
	var test_path := dir.path_join(".smb1r_write_test")
	var f := FileAccess.open(test_path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string("ok")
	f.close()
	DirAccess.remove_absolute(test_path)
	return true


## Non cached check, used by the permission screen while waiting for the user.
static func has_access() -> bool:
	if not is_android():
		return false
	return can_write_to(get_target_dir())


## Returns the SMB1RANDROIDAPPDATA path when it is usable, "" otherwise.
## The result is cached for the whole session: the data folder never changes
## while the game is running (the game restarts after the permission is granted).
static func get_data_dir() -> String:
	if _resolved:
		return _cached_dir
	_resolved = true
	_cached_dir = ""
	if not is_android():
		return ""
	var target := get_target_dir()
	print("[SMB1R] storage target: ", target)
	if can_write_to(target):
		_cached_dir = target
		_migrate_private_data(target)
	print("[SMB1R] storage in use: ", _cached_dir if _cached_dir != "" else "user://")
	return _cached_dir


## True when the game should show the storage permission screen at boot.
static func needs_gate() -> bool:
	return is_android() and get_data_dir() == "" and not get_state("skipped", false)


static func request_access() -> void:
	set_state("skipped", false)
	# Android 11+: opens the "All files access" system screen. Returns true without
	# doing anything on older versions, where WRITE_EXTERNAL_STORAGE is used instead.
	var nothing_dispatched := OS.request_permission("android.permission.MANAGE_EXTERNAL_STORAGE")
	if nothing_dispatched and not has_access():
		OS.request_permission("android.permission.WRITE_EXTERNAL_STORAGE")


## Relaunches the whole app so every autoload re-reads its paths.
static func restart_app(tree: SceneTree) -> void:
	if OS.create_instance(PackedStringArray()) != OK:
		OS.set_restart_on_exit(true)
		tree.quit()


static func get_state(key: String, default = null):
	var cfg := ConfigFile.new()
	if cfg.load(STATE_FILE) != OK:
		return default
	return cfg.get_value("storage", key, default)


static func set_state(key: String, value) -> void:
	var cfg := ConfigFile.new()
	cfg.load(STATE_FILE)
	cfg.set_value("storage", key, value)
	cfg.save(STATE_FILE)


## Copies data from the private storage the first time the shared folder is
## used, so progress made before granting the permission is not lost.
static func _migrate_private_data(target: String) -> void:
	if get_state("migrated", false):
		return
	if FileAccess.file_exists(target.path_join("settings.cfg")):
		set_state("migrated", true)
		return
	if FileAccess.file_exists("user://settings.cfg"):
		_copy_dir_recursive("user://", target, true)
	set_state("migrated", true)


static func _copy_dir_recursive(from: String, to: String, is_root := false) -> void:
	DirAccess.make_dir_recursive_absolute(to)
	for file_name in DirAccess.get_files_at(from):
		if is_root and MIGRATION_EXCLUDES.has(file_name):
			continue
		var dest := to.path_join(file_name)
		if FileAccess.file_exists(dest):
			continue
		var src := FileAccess.open(from.path_join(file_name), FileAccess.READ)
		if src == null:
			continue
		var dst := FileAccess.open(dest, FileAccess.WRITE)
		if dst != null:
			dst.store_buffer(src.get_buffer(src.get_length()))
			dst.close()
		src.close()
	for dir_name in DirAccess.get_directories_at(from):
		if is_root and MIGRATION_EXCLUDES.has(dir_name):
			continue
		_copy_dir_recursive(from.path_join(dir_name), to.path_join(dir_name))


## Deletes a file or a folder with all its contents.
static func remove_recursive(path: String) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)
		return
	if not DirAccess.dir_exists_absolute(path):
		return
	for file_name in DirAccess.get_files_at(path):
		DirAccess.remove_absolute(path.path_join(file_name))
	for dir_name in DirAccess.get_directories_at(path):
		remove_recursive(path.path_join(dir_name))
	DirAccess.remove_absolute(path)


## OS.move_to_trash() is not available on Android, delete the folder instead.
static func trash(path: String) -> void:
	if not is_android():
		if OS.move_to_trash(ProjectSettings.globalize_path(path)) == OK:
			return
	remove_recursive(path)


## Replacement for OS.shell_show_in_file_manager(), which Android lacks.
## Tries to open the folder in the system Files app and always shows the path.
static func open_folder(path: String) -> void:
	var global_path := ProjectSettings.globalize_path(path)
	if not is_android():
		OS.shell_show_in_file_manager(global_path, true)
		return
	var root := get_external_root()
	if global_path.begins_with(root + "/"):
		var relative := global_path.trim_prefix(root + "/")
		OS.shell_open("content://com.android.externalstorage.documents/document/primary%3A" + relative.uri_encode())
		Global.log_comment(FOLDER_NAME + "/" + relative.trim_prefix(FOLDER_NAME + "/"), 6)
	else:
		Global.log_warning("Private storage in use. Enable SMB1RANDROIDAPPDATA in Settings > Android to access this folder.", 6)
