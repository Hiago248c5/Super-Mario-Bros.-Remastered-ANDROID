extends Control
## Co-op lobby (Extras > CO-OP).
##
## MENU      LOCAL CO-OP / HOST LAN GAME / JOIN LAN GAME / BACK
## LOCAL     up to 4 players on this device: P1 = touch / keyboard (or a
##           controller after pressing START on it), P2-P4 join by pressing A
##           on their controller. Left / right changes the character.
## LAN_HOST  creates the game on this device and waits for other devices.
## LAN_JOIN  lists the games found on the network, or connects to an IP.
## LAN_ROOM  joined a game: pick a character and wait for the host.

enum Screen { MENU, LOCAL, LAN_HOST, LAN_JOIN, LAN_ROOM }

const TITLE_SCENE := "res://Scenes/Levels/TitleScreen.tscn"
const CHARACTER_COUNT := 4

var screen := Screen.MENU
var content: VBoxContainer
var status_label: Label
var slot_labels: Array[Label] = []
var hosts_box: VBoxContainer
var ip_edit: LineEdit
var shown_hosts := ""
var axis_state := {}            ## device -> -1 / 0 / 1 (local lobby stick edge detection)
var message := ""


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().paused = false
	Global.get_node("GameHUD").hide()
	Coop.lobby_changed.connect(_on_lobby_changed)
	Coop.session_ended.connect(_on_session_ended)

	var bg := ColorRect.new()
	bg.color = Color("101020")
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top"]:
		margin.add_theme_constant_override("margin_" + side, 10)
	margin.add_theme_constant_override("margin_bottom", 40)
	add_child(margin)

	content = VBoxContainer.new()
	content.alignment = BoxContainer.ALIGNMENT_CENTER
	content.add_theme_constant_override("separation", 4)
	margin.add_child(content)

	if Coop.is_lan():
		show_screen(Screen.LAN_HOST if Coop.is_host else Screen.LAN_ROOM)
	elif Coop.mode == Coop.Mode.LOCAL:
		show_screen(Screen.LOCAL)
	else:
		show_screen(Screen.MENU)


func _exit_tree() -> void:
	Global.get_node("GameHUD").show()
	if screen == Screen.LAN_JOIN and Coop.mode == Coop.Mode.NONE:
		Coop.close_discovery()


# --- UI helpers ----------------------------------------------------------------

func clear() -> void:
	for c in content.get_children():
		c.queue_free()
	slot_labels.clear()
	hosts_box = null
	ip_edit = null
	status_label = null
	shown_hosts = ""


func add_label(text: String, colour := Color.WHITE) -> Label:
	var label := Label.new()
	label.text = text
	label.uppercase = true
	label.modulate = colour
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.add_theme_color_override("font_shadow_color", Color.BLACK)
	content.add_child(label)
	return label


func add_button(text: String, callback: Callable, parent: Node = null, focusable := true) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(0, 16)
	button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	button.focus_mode = Control.FOCUS_ALL if focusable else Control.FOCUS_NONE
	button.pressed.connect(func():
		AudioManager.play_global_sfx("menu_move")
		callback.call())
	(parent if parent else content).add_child(button)
	return button


func add_row() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 8)
	content.add_child(row)
	return row


func add_slot_labels() -> void:
	for i in Coop.MAX_PLAYERS:
		slot_labels.append(add_label(""))


func focus_first() -> void:
	await get_tree().process_frame
	for c in content.get_children():
		if c is Button and c.focus_mode != Control.FOCUS_NONE:
			c.grab_focus()
			return
		if c is HBoxContainer:
			for b in c.get_children():
				if b is Button and b.focus_mode != Control.FOCUS_NONE:
					b.grab_focus()
					return


func character_name(c: int) -> String:
	if c >= 0 and c < Player.CHARACTER_NAMES.size():
		return tr(Player.CHARACTER_NAMES[c])
	return "?"


func slot_text(i: int) -> String:
	var s: Dictionary = Coop.slots[i]
	if not s.active:
		if screen == Screen.LOCAL:
			return "P%d  PRESS A ON A CONTROLLER" % (i + 1)
		return "P%d  ---" % (i + 1)
	var who := ""
	match str(s.source):
		"touch":
			who = "TOUCH/KEYS"
		"joy":
			who = "PAD %d" % (int(s.device) + 1)
		"net":
			who = str(s.name)
	if Coop.is_lan():
		who = str(s.name)
		if i == Coop.my_slot:
			who += " (YOU)"
	return "P%d  < %s >  %s" % [i + 1, character_name(int(s.character)), who]


func refresh_slots() -> void:
	for i in slot_labels.size():
		var label := slot_labels[i]
		label.text = slot_text(i)
		var active: bool = Coop.slots[i].active
		var col: Color = Coop.colour(i)
		label.modulate = col if active else Color(1, 1, 1, 0.4)


# --- Screens ---------------------------------------------------------------------

func show_screen(new_screen: int) -> void:
	screen = new_screen
	clear()
	match screen:
		Screen.MENU:
			build_menu()
		Screen.LOCAL:
			build_local()
		Screen.LAN_HOST:
			build_lan_host()
		Screen.LAN_JOIN:
			build_lan_join()
		Screen.LAN_ROOM:
			build_lan_room()
	focus_first()


func build_menu() -> void:
	add_label("CO-OP", Color("fca044"))
	add_label("UP TO 4 PLAYERS. IF SOMEONE DIES, THEY COME BACK IN A BUBBLE!", Color(1, 1, 1, 0.7))
	if message != "":
		add_label(message, Color("ff6060"))
		message = ""
	add_button("LOCAL CO-OP (THIS DEVICE)", func():
		Coop.stop_session(false)
		Coop.mode = Coop.Mode.LOCAL
		Coop.reset_slots()
		show_screen(Screen.LOCAL))
	add_button("HOST LAN GAME", start_host)
	add_button("JOIN LAN GAME", func(): show_screen(Screen.LAN_JOIN))
	add_button("BACK", leave_to_title)


func build_local() -> void:
	add_label("LOCAL CO-OP", Color("fca044"))
	add_slot_labels()
	add_label("PRESS A ON A CONTROLLER TO JOIN, B TO LEAVE. LEFT/RIGHT: CHARACTER. START ON A PAD: USE IT AS P1.", Color(1, 1, 1, 0.6))
	status_label = add_label("", Color("80d010"))
	var row := add_row()
	add_button("START", start_local, row, false)
	add_button("BACK", func():
		Coop.stop_session(false)
		show_screen(Screen.MENU), row, false)
	refresh_slots()


func start_host() -> void:
	var err := Coop.host_lan()
	if err != OK:
		message = "COULD NOT HOST THE GAME (ERROR %d)" % err
		show_screen(Screen.MENU)
		return
	show_screen(Screen.LAN_HOST)


func build_lan_host() -> void:
	add_label("HOSTING LAN GAME", Color("fca044"))
	var ips := Coop.get_local_ips()
	add_label("IP: " + (", ".join(ips) if not ips.is_empty() else "NOT CONNECTED TO A NETWORK"), Color("80d0ff"))
	add_slot_labels()
	add_character_buttons()
	status_label = add_label("", Color("80d010"))
	var row := add_row()
	add_button("START", start_lan_game, row)
	add_button("CLOSE", func():
		Coop.stop_session(false)
		show_screen(Screen.MENU), row)
	refresh_slots()


func build_lan_join() -> void:
	add_label("JOIN LAN GAME", Color("fca044"))
	if not Coop.open_discovery_listener():
		add_label("AUTOMATIC SEARCH UNAVAILABLE, TYPE THE HOST IP.", Color(1, 1, 1, 0.6))
	add_label("GAMES FOUND:", Color(1, 1, 1, 0.7))
	hosts_box = VBoxContainer.new()
	hosts_box.alignment = BoxContainer.ALIGNMENT_CENTER
	content.add_child(hosts_box)
	var row := add_row()
	ip_edit = LineEdit.new()
	ip_edit.placeholder_text = "192.168.0.10"
	ip_edit.custom_minimum_size = Vector2(110, 16)
	ip_edit.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER_DECIMAL
	ip_edit.text = load_last_ip()
	row.add_child(ip_edit)
	add_button("CONNECT", func(): connect_to(ip_edit.text.strip_edges()), row)
	status_label = add_label("", Color("80d010"))
	add_button("BACK", func():
		Coop.close_discovery()
		show_screen(Screen.MENU))
	refresh_hosts()


func build_lan_room() -> void:
	add_label("LAN GAME", Color("fca044"))
	add_slot_labels()
	add_character_buttons()
	status_label = add_label("WAITING FOR THE HOST TO START A LEVEL...", Color("80d010"))
	add_button("LEAVE", func():
		Coop.stop_session(false)
		show_screen(Screen.MENU))
	refresh_slots()


func add_character_buttons() -> void:
	var row := add_row()
	add_button("< CHARACTER", func(): change_my_character(-1), row)
	add_button("CHARACTER >", func(): change_my_character(1), row)


func change_my_character(dir: int) -> void:
	var c := posmod(int(Coop.slots[Coop.my_slot].character) + dir, CHARACTER_COUNT)
	Coop.set_my_character(c)
	refresh_slots()


func refresh_hosts() -> void:
	if hosts_box == null:
		return
	var key := JSON.stringify(Coop.found_hosts.keys()) + str(Coop.found_hosts.size())
	for ip in Coop.found_hosts:
		key += str(Coop.found_hosts[ip].players)
	if key == shown_hosts:
		return
	shown_hosts = key
	for c in hosts_box.get_children():
		c.queue_free()
	if Coop.found_hosts.is_empty():
		var label := Label.new()
		label.text = "SEARCHING..."
		label.modulate = Color(1, 1, 1, 0.5)
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		hosts_box.add_child(label)
		return
	for ip in Coop.found_hosts:
		var info: Dictionary = Coop.found_hosts[ip]
		var host_ip: String = ip
		add_button("%s  (%d/4)  %s" % [info.name, info.players, host_ip], func(): connect_to(host_ip), hosts_box)


## The last IP lives in its own file so settings.cfg stays compatible with the
## normal (non co-op) version that shares the same data folder.
func load_last_ip() -> String:
	var cfg := ConfigFile.new()
	if cfg.load("user://coop.cfg") != OK:
		return ""
	return str(cfg.get_value("lan", "last_ip", ""))


func save_last_ip(ip: String) -> void:
	var cfg := ConfigFile.new()
	cfg.load("user://coop.cfg")
	cfg.set_value("lan", "last_ip", ip)
	cfg.save("user://coop.cfg")


func connect_to(ip: String) -> void:
	if ip == "" or not ip.is_valid_ip_address():
		if status_label:
			status_label.text = "INVALID IP ADDRESS"
		return
	save_last_ip(ip)
	var err := Coop.join_lan(ip)
	if err != OK:
		message = "COULD NOT CONNECT (ERROR %d)" % err
		show_screen(Screen.MENU)
		return
	show_screen(Screen.LAN_ROOM)
	status_label.text = "CONNECTING TO " + ip + "..."


# --- Starting ------------------------------------------------------------------------

func start_local() -> void:
	if Coop.active_count() < 2:
		status_label.text = "AT LEAST 2 PLAYERS ARE NEEDED"
		return
	Coop.start_local()
	go_to_title()


func start_lan_game() -> void:
	if Coop.active_count() < 2:
		status_label.text = "WAITING FOR PLAYERS..."
		return
	Coop.broadcast_lobby()
	go_to_title()


func go_to_title() -> void:
	Global.log_comment("CO-OP: START A GAME FROM PLAY GAME", 4)
	Global.transition_to_scene(TITLE_SCENE)


func leave_to_title() -> void:
	Coop.stop_session(false)
	Global.transition_to_scene(TITLE_SCENE)


# --- Updates -------------------------------------------------------------------------

func _process(_delta: float) -> void:
	match screen:
		Screen.LAN_JOIN:
			refresh_hosts()
		Screen.LAN_HOST:
			refresh_slots()
			if status_label:
				status_label.text = "WAITING FOR PLAYERS..." if Coop.active_count() < 2 else "%d PLAYERS READY. PRESS START!" % Coop.active_count()
		Screen.LAN_ROOM:
			refresh_slots()
			if status_label and Coop.slots[Coop.my_slot].active and Coop.slots[Coop.my_slot].peer != 0:
				status_label.text = "WAITING FOR THE HOST TO START A LEVEL..."
		Screen.LOCAL:
			refresh_slots()
			if status_label and status_label.text == "":
				status_label.text = "%d PLAYER(S)" % Coop.active_count()


func _on_lobby_changed() -> void:
	if is_inside_tree() and slot_labels.size() > 0:
		refresh_slots()


func _on_session_ended(reason: String) -> void:
	if not is_inside_tree():
		return
	message = reason
	show_screen(Screen.MENU)


# --- Local lobby input (per device) ------------------------------------------------

func _input(event: InputEvent) -> void:
	if screen != Screen.LOCAL:
		return
	if event is InputEventJoypadButton:
		if event.pressed:
			handle_joy_button(event.device, event.button_index)
		get_viewport().set_input_as_handled()
	elif event is InputEventJoypadMotion:
		if event.axis == JOY_AXIS_LEFT_X:
			var dir := 0
			if event.axis_value > 0.6:
				dir = 1
			elif event.axis_value < -0.6:
				dir = -1
			if axis_state.get(event.device, 0) != dir:
				axis_state[event.device] = dir
				if dir != 0:
					var slot := slot_of_device(event.device)
					if slot != -1:
						cycle_character(slot, dir)
		get_viewport().set_input_as_handled()
	elif event is InputEventAction or event is InputEventKey:
		# Touch controls and keyboard belong to P1.
		if event.is_action_pressed("ui_left"):
			cycle_character(0, -1)
		elif event.is_action_pressed("ui_right"):
			cycle_character(0, 1)
		elif event.is_action_pressed("ui_accept"):
			start_local()
		elif event.is_action_pressed("ui_back"):
			Coop.stop_session(false)
			show_screen(Screen.MENU)
		else:
			return
		get_viewport().set_input_as_handled()


func slot_of_device(device: int) -> int:
	for i in Coop.MAX_PLAYERS:
		var s: Dictionary = Coop.slots[i]
		if s.active and s.source == "joy" and int(s.device) == device:
			return i
	return -1


func handle_joy_button(device: int, button: int) -> void:
	var slot := slot_of_device(device)
	match button:
		JOY_BUTTON_A:
			if slot == -1:
				join_device(device)
			elif slot == 0:
				start_local()
		JOY_BUTTON_B:
			if slot > 0:
				Coop.slots[slot] = {"active": false, "source": "", "device": -1, "peer": 0, "name": "", "character": slot}
				AudioManager.play_global_sfx("menu_move")
			elif slot == 0:
				Coop.stop_session(false)
				show_screen(Screen.MENU)
		JOY_BUTTON_START:
			if slot == -1 and Coop.slots[0].source == "touch":
				Coop.slots[0].source = "joy"
				Coop.slots[0].device = device
				AudioManager.play_global_sfx("menu_move")
			elif slot != -1:
				start_local()
		JOY_BUTTON_DPAD_LEFT:
			if slot != -1:
				cycle_character(slot, -1)
		JOY_BUTTON_DPAD_RIGHT:
			if slot != -1:
				cycle_character(slot, 1)
	if status_label:
		status_label.text = ""


func join_device(device: int) -> void:
	for i in range(1, Coop.MAX_PLAYERS):
		if not Coop.slots[i].active:
			Coop.slots[i] = {"active": true, "source": "joy", "device": device, "peer": 0, "name": "", "character": i}
			AudioManager.play_global_sfx("coin")
			refresh_slots()
			return


func cycle_character(slot: int, dir: int) -> void:
	if not Coop.slots[slot].active:
		return
	Coop.slots[slot].character = posmod(int(Coop.slots[slot].character) + dir, CHARACTER_COUNT)
	AudioManager.play_global_sfx("menu_move")
	refresh_slots()
