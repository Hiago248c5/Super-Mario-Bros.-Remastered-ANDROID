class_name ModInstaller
extends RefCounted
## Installs a downloaded GameBanana mod (a .zip) into the right SMB1R folder,
## based on its category. Resource packs, custom characters and level packs each
## live in their own sub-folder of the data directory (SMB1RANDROIDAPPDATA on
## Android, user:// elsewhere).

## GameBanana root-category name -> sub-folder of Global.config_path.
const CATEGORY_DIRS = {
	"Resources": "resource_packs",
	"Custom Characters": "custom_characters",
	"Custom Levels": "level_packs",
}
const FALLBACK_DIR = "downloads"


static func target_dir_for(category: String) -> String:
	var sub: String = CATEGORY_DIRS.get(category, FALLBACK_DIR)
	return Global.config_path.path_join(sub)


static func _sanitize(name: String) -> String:
	var out = ""
	for c in name:
		if c in "\\/:*?\"<>|":
			out += "_"
		else:
			out += c
	out = out.strip_edges()
	return out if out != "" else "mod"


## Installs zip_path. Returns {ok, reason, folder, path}.
## reason is set when ok is false: "not_zip", "empty", "write_failed".
static func install(zip_path: String, category: String, mod_name: String) -> Dictionary:
	var reader = ZIPReader.new()
	if reader.open(zip_path) != OK:
		return {"ok": false, "reason": "not_zip"}

	var entries = reader.get_files()
	# Only real files; drop directory markers.
	var files: Array = []
	for e in entries:
		if not e.ends_with("/"):
			files.append(e)
	if files.is_empty():
		reader.close()
		return {"ok": false, "reason": "empty"}

	var base_dir = target_dir_for(category)
	if DirAccess.make_dir_recursive_absolute(base_dir) != OK and not DirAccess.dir_exists_absolute(base_dir):
		reader.close()
		return {"ok": false, "reason": "write_failed"}

	# Does every file sit under one common top-level folder?
	var common = _common_top_folder(files)
	var install_root = ""   # the folder (relative to base_dir) the mod ends up in
	var strip = ""          # prefix to remove from each entry

	if common != "":
		install_root = common
		strip = common + "/"
	else:
		# Loose files at the archive root: wrap them in a folder named after the mod.
		install_root = _sanitize(mod_name)
		strip = ""

	var dest_root = base_dir.path_join(install_root)
	# A fresh install replaces any previous copy of the same folder.
	if DirAccess.dir_exists_absolute(dest_root):
		_remove_recursive(dest_root)
	DirAccess.make_dir_recursive_absolute(dest_root)

	for entry in files:
		var rel = entry
		if strip != "" and rel.begins_with(strip):
			rel = rel.substr(strip.length())
		if rel == "":
			continue
		var out_path = dest_root.path_join(rel)
		var dir = out_path.get_base_dir()
		if not DirAccess.dir_exists_absolute(dir):
			DirAccess.make_dir_recursive_absolute(dir)
		var data = reader.read_file(entry)
		var f = FileAccess.open(out_path, FileAccess.WRITE)
		if f == null:
			reader.close()
			return {"ok": false, "reason": "write_failed"}
		f.store_buffer(data)
		f.close()

	reader.close()
	return {"ok": true, "folder": install_root, "path": dest_root}


## The single folder every entry shares, or "" if they don't share one.
static func _common_top_folder(files: Array) -> String:
	var top = ""
	for entry in files:
		var slash = entry.find("/")
		if slash == -1:
			return ""   # a file sits at the root
		var head = entry.substr(0, slash)
		if top == "":
			top = head
		elif head != top:
			return ""
	return top


static func _remove_recursive(path: String) -> void:
	var dir = DirAccess.open(path)
	if dir == null:
		return
	dir.list_dir_begin()
	var name = dir.get_next()
	while name != "":
		var full = path.path_join(name)
		if dir.current_is_dir():
			_remove_recursive(full)
		else:
			DirAccess.remove_absolute(full)
		name = dir.get_next()
	dir.list_dir_end()
	DirAccess.remove_absolute(path)
