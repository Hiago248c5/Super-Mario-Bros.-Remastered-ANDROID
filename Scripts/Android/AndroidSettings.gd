extends Node
## Android port: handlers for the "ANDROID" category of the settings menu.

@export var storage_button: Control = null

var waiting_permission := false
var poll_time := 0.0


func touch_mode_changed(new_value := 0) -> void:
	Settings.file.touch.mode = new_value


func opacity_changed(new_value := 0) -> void:
	Settings.file.touch.opacity = new_value


func size_changed(new_value := 0) -> void:
	Settings.file.touch.size = new_value


func haptics_changed(new_value := 0) -> void:
	Settings.file.touch.haptics = new_value
	if new_value == 1:
		Input.vibrate_handheld(20)


func storage_pressed() -> void:
	if Global.config_path != "user://":
		AndroidStorage.open_folder(Global.config_path)
		return
	if AndroidStorage.has_access():
		switch_to_shared_folder()
		return
	waiting_permission = true
	AndroidStorage.request_access()


func switch_to_shared_folder() -> void:
	waiting_permission = false
	Settings.save_settings()
	Global.log_comment("RESTARTING...", 2)
	await get_tree().create_timer(1.0, true, false, true).timeout
	AndroidStorage.restart_app(get_tree())


func _process(delta: float) -> void:
	if storage_button != null:
		if Global.config_path != "user://":
			storage_button.title = "OPEN " + AndroidStorage.FOLDER_NAME
		else:
			storage_button.title = "USE " + AndroidStorage.FOLDER_NAME + " FOLDER"
	if waiting_permission:
		poll_time += delta
		if poll_time >= 1.0:
			poll_time = 0.0
			if AndroidStorage.has_access():
				switch_to_shared_folder()
