class_name ROMVerifier
extends Node

const VALID_HASHES := [
	"6a54024d5abe423b53338c9b418e0c2ffd86fed529556348e52ffca6f9b53b1a",
	"c9b34443c0414f3b91ef496d8cfee9fdd72405d673985afa11fb56732c96152b"
]

var args: PackedStringArray
var rom_arg: String = ""
@onready var file_dialog = $FileDialog

func _ready() -> void:
	args = OS.get_cmdline_args()
	Global.get_node("GameHUD").hide()

	# Try command line ROMs first
	for i in range(args.size()):
		match args[i]:
			"-rom":
				if i + 1 < args.size():
					rom_arg = args[i + 1].replace("\\", "/")
					print("ROM argument found: ", rom_arg)
	if rom_arg != "" and handle_rom(rom_arg):
		return
	
	# Fallback: local ROM
	var local_rom := find_local_rom()
	if local_rom != "" and handle_rom(local_rom):
		return
	
	# Otherwise wait for dropped/selected files
	# SkyanUltra: Added button to select files for convenience
	get_window().files_dropped.connect(on_file_dropped)
	file_dialog.canceled.connect(file_prompt_closed)
	%SelectRom.pressed.connect(file_prompt_open)
	if AndroidStorage.is_android():
		setup_android()
		return
	await get_tree().physics_frame

	# Window setup
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, false)

## Android port: the system file picker is used (it returns content:// URIs),
## and ROMs placed in SMB1RANDROIDAPPDATA or in Download are found automatically.
func setup_android() -> void:
	file_dialog.filters = PackedStringArray()
	var info: Label = get_node_or_null("BG/Border/MarginContainer/DefaultText/Label2")
	if info:
		var folder := AndroidStorage.FOLDER_NAME if Global.config_path != "user://" else "DOWNLOAD"
		info.text = "PLEASE PROVIDE A VANILLA ROM FILE FOR \"SUPER MARIO BROS.\" BY TAPPING BROWSE FILES, OR PUT THE .NES FILE IN THE %s FOLDER AND REOPEN THE GAME." % folder
	%SelectRom.grab_focus()

func find_android_rom() -> String:
	var dirs := [Global.config_path, OS.get_system_dir(OS.SYSTEM_DIR_DOWNLOADS)]
	for dir_path in dirs:
		if dir_path == "" or not DirAccess.dir_exists_absolute(dir_path):
			continue
		for file_name in DirAccess.get_files_at(dir_path):
			if file_name.to_lower().ends_with(".nes"):
				var full_path: String = dir_path.path_join(file_name)
				if full_path != Global.ROM_PATH and is_valid_rom(full_path):
					return full_path
	return ""

func find_local_rom() -> String:
	if AndroidStorage.is_android():
		return find_android_rom()
	var exe_dir := OS.get_executable_path().get_base_dir()
	var dir := DirAccess.open(exe_dir)
	if not dir:
		return ""
	for file_name in dir.get_files():
		if file_name.to_lower().ends_with(".nes"):
			return exe_dir.path_join(file_name)
	return ""
  
func on_file_dropped(files: PackedStringArray) -> void:
	for file in files:
		if handle_rom(file):
			return
	error()
	
func file_prompt_open() -> void:
	$FileDialog.show()
	%SelectRom.disabled = true
	
func file_prompt_closed() -> void:
	%SelectRom.disabled = false

func handle_rom(path: String) -> bool:
	file_prompt_closed()
	if path.begins_with("content://") and is_valid_rom(path):
		Global.rom_path = Global.ROM_PATH
		copy_rom(path)
		verified()
		return true
	if path.get_extension() in ["zip", "7z", "rar", "tar", "gz", "gzip", "bz2"]:
		zip_error()
		return false
	if not is_valid_rom(path):
		if path.get_extension() in ["nes", "nez", "fds", "qd", "unf", "unif", "nsf", "nsfe"]:
			error()
		else: extension_error()
		return false
	Global.rom_path = path
	copy_rom(path)
	verified()
	return true

func copy_rom(file_path: String) -> void:
	if file_path.begins_with("content://") or AndroidStorage.is_android():
		# DirAccess can't copy from content:// URIs, copy the bytes by hand.
		var src := FileAccess.open(file_path, FileAccess.READ)
		if src == null:
			return
		var dst := FileAccess.open(Global.ROM_PATH, FileAccess.WRITE)
		if dst:
			dst.store_buffer(src.get_buffer(src.get_length()))
			dst.close()
		src.close()
		return
	DirAccess.copy_absolute(file_path, Global.ROM_PATH)

static func get_hash(file_path: String) -> String:
	var file := FileAccess.open(file_path, FileAccess.READ)
	if not file:
		return ""
	var file_bytes := file.get_buffer(40976)
	var data := file_bytes.slice(16)
	return Marshalls.raw_to_base64(data).sha256_text()

static func is_valid_rom(rom_path := "") -> bool:
	return get_hash(rom_path) in VALID_HASHES


func error() -> void:
	%Error.show()
	%ZipError.hide()
	%ExtensionError.hide()
	$ErrorSFX.play()

func zip_error() -> void:
	%ZipError.show()
	%Error.hide()
	%ExtensionError.hide()
	$ErrorSFX.play()
	
func extension_error() -> void:
	%ExtensionError.show()
	%Error.hide()
	%ZipError.hide()
	$ErrorSFX.play()

func verified() -> void:
	$BGM.queue_free()
	%DefaultText.queue_free()
	%SuccessMSG.show()
	$SuccessSFX.play()
	await get_tree().create_timer(3, false).timeout
	
	var target_scene := "res://Scenes/Levels/TitleScreen.tscn"
	if not Global.rom_assets_exist:
		target_scene = "res://Scenes/Levels/RomResourceGenerator.tscn"
	Global.transition_to_scene(target_scene)

func _exit_tree() -> void:
	Global.get_node("GameHUD").show()

func create_file_pointer(file_path: String) -> void:
	var pointer := FileAccess.open(Global.ROM_POINTER_PATH, FileAccess.WRITE)
	if pointer:
		pointer.store_string(file_path)
		pointer.close()
