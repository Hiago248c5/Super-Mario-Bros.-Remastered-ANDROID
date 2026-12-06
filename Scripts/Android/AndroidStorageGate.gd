extends Control
## Android port: first-boot screen that asks for access to the internal storage
## so the game can create the SMB1RANDROIDAPPDATA folder.

const NEXT_SCENE := "res://Scenes/Levels/Disclaimer.tscn"

var status_label: Label
var allow_button: Button
var skip_button: Button
var waiting := false
var finished := false
var poll_time := 0.0


func _ready() -> void:
	print("[SMB1R] storage gate opened")
	process_mode = Node.PROCESS_MODE_ALWAYS
	Global.get_node("GameHUD").hide()
	build_ui()
	get_tree().on_request_permissions_result.connect(on_permission_result)
	allow_button.grab_focus.call_deferred()


func _exit_tree() -> void:
	Global.get_node("GameHUD").show()


func build_ui() -> void:
	var bg := ColorRect.new()
	bg.color = Color.BLACK
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top"]:
		margin.add_theme_constant_override("margin_" + side, 12)
	# Keep the text and buttons above the on-screen controls.
	margin.add_theme_constant_override("margin_bottom", 44)
	add_child(margin)

	var box := VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 6)
	margin.add_child(box)

	var title := make_label("STORAGE ACCESS")
	title.modulate = Color("fca044")
	box.add_child(title)

	box.add_child(make_label("SMB1R WILL CREATE THE FOLDER " + AndroidStorage.FOLDER_NAME + " IN YOUR INTERNAL STORAGE FOR RESOURCE PACKS, MODS, CUSTOM CHARACTERS, LEVELS AND SAVES."))
	box.add_child(make_label("TAP ALLOW AND TURN ON \"ALLOW ACCESS TO MANAGE ALL FILES\"."))

	var hint := make_label("SKIP: USE THE PRIVATE APP STORAGE (YOU CAN CHANGE IT LATER IN SETTINGS).")
	hint.modulate = Color(1, 1, 1, 0.6)
	box.add_child(hint)

	status_label = make_label("")
	status_label.modulate = Color("80d010")
	status_label.visible = false
	box.add_child(status_label)

	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 16)
	box.add_child(buttons)

	allow_button = make_button("ALLOW")
	allow_button.pressed.connect(on_allow)
	buttons.add_child(allow_button)

	skip_button = make_button("SKIP")
	skip_button.pressed.connect(on_skip)
	buttons.add_child(skip_button)

	allow_button.focus_neighbor_right = allow_button.get_path_to(skip_button)
	skip_button.focus_neighbor_left = skip_button.get_path_to(allow_button)



func set_status(text: String) -> void:
	status_label.text = text
	status_label.visible = text != ""


func make_label(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.uppercase = true
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.custom_minimum_size.x = 200
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return label


func make_button(text: String) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(64, 18)
	button.focus_mode = Control.FOCUS_ALL
	return button


func on_allow() -> void:
	if finished:
		return
	AudioManager.play_global_sfx("menu_move")
	if AndroidStorage.has_access():
		granted()
		return
	waiting = true
	set_status("WAITING FOR PERMISSION...")
	AndroidStorage.request_access()


func on_skip() -> void:
	if finished:
		return
	finished = true
	AndroidStorage.set_state("skipped", true)
	get_tree().change_scene_to_file(NEXT_SCENE)


func on_permission_result(_permission: String, _granted: bool) -> void:
	check_access()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_RESUMED or what == NOTIFICATION_APPLICATION_FOCUS_IN:
		check_access()


func _process(delta: float) -> void:
	if not waiting or finished:
		return
	poll_time += delta
	if poll_time >= 1.0:
		poll_time = 0.0
		check_access()


func check_access() -> void:
	if not waiting or finished:
		return
	if AndroidStorage.has_access():
		granted()
	else:
		set_status("PERMISSION NOT GRANTED YET.")


func granted() -> void:
	finished = true
	waiting = false
	set_status("ACCESS GRANTED! RESTARTING...")
	allow_button.disabled = true
	skip_button.disabled = true
	await get_tree().create_timer(1.0, true, false, true).timeout
	# Everything (settings, saves, mods...) must be reloaded from the new folder.
	AndroidStorage.restart_app(get_tree())
