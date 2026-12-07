extends Node
## Co-op mode (autoload "Coop").
##
## LOCAL: up to 4 players on one device. P1 uses the touch controls / keyboard
##        (optionally a controller), P2-P4 use controllers.
## LAN:   up to 4 devices on the same network. Every device simulates every
##        player: the inputs of each player are relayed to the other devices and
##        the owner of a player periodically sends its real position/state to
##        correct drift. Deaths, bubbles, lives, level changes and pauses are
##        decided by their owner (or the host) and broadcast.
##
## When a player dies while another one is still alive, they come back inside
## a bubble that floats to the nearest player; touching that player (or
## pressing jump next to them) pops it. Every player has their own lives.

enum Mode { NONE, LOCAL, LAN }

const MAX_PLAYERS := 4
const PORT := 24690
const DISCOVERY_PORT := 24691
const PROTOCOL := "SMB1R_COOP_2"
const STARTING_LIVES := 3
const PLAYER_SCENE := "res://Scenes/Prefabs/Entities/Player.tscn"
## Game classes are reached through their scripts at runtime (never as static
## dependencies): Global depends on this autoload, and a static dependency on
## Player / Level / PipeArea / LevelTransition creates cyclic resource loads.
const PLAYER_SCRIPT := "res://Scripts/Classes/Entities/Player.gd"
const LEVEL_SCRIPT := "res://Scripts/Classes/LevelClass.gd"
const PIPE_SCRIPT := "res://Scripts/Classes/Entities/PipeArea.gd"
const TRANSITION_SCRIPT := "res://Scripts/Parts/LevelTransition.gd"
const TRANSITION_SCENE := "res://Scenes/Levels/LevelTransition.tscn"
const LOBBY_SCENE := "res://Scenes/Coop/CoopLobby.tscn"
const PLAYER_COLOURS := [Color("5050FF"), Color("F73910"), Color("1A912E"), Color("FFB762")]
const INPUT_ACTIONS := ["jump", "run", "action", "move_left", "move_right", "move_up", "move_down"]
# Loaded on demand (not preloaded) to avoid cyclic resource loads at export.
const BUBBLE_STATE_PATH := "res://Scripts/Coop/CoopBubbleState.gd"
const TAG_PATH := "res://Scripts/Coop/CoopPlayerTag.gd"
const HUD_PATH := "res://Scripts/Coop/CoopLivesHUD.gd"
## States in which the position of a remote player is never corrected.
## Network sync (LAN). Inputs and state travel together in one unreliable
## packet, on their own ENet channel so a lost reliable message (deaths, level
## changes) never holds them back.
const SYNC_EVERY_FRAMES := 2          ## 30 packets per second
const SYNC_CHANNEL := 1
const GLOBALS_CHANNEL := 2
## Remote players are shown INTERP_DELAY_MS in the past, interpolated between
## two real snapshots of their owner (snapshot interpolation): smooth movement
## whatever the Wi-Fi jitter, at the cost of ~0.1 s of visual delay.
const INTERP_DELAY_MS := 100
const MAX_EXTRAPOLATION_MS := 150
const SNAP_DISTANCE := 64.0           ## farther than this: teleport (respawns, warps)
const SNAPSHOT_BUFFER := 32
const NO_CORRECTION_STATES := ["Pipe", "FlagPole", "LevelExit", "Dead", "CoopBubble", "PipeCutscene", "Climb"]

signal lobby_changed
signal session_ended(reason: String)

var mode := Mode.NONE
var is_host := false
var my_slot := 0
## Slot data: {"active": bool, "source": "touch"/"joy", "device": int, "peer": int, "name": String}
var slots: Array = []
var lives: Array = [STARTING_LIVES, STARTING_LIVES, STARTING_LIVES, STARTING_LIVES]

var saved_input_events := {}
var inputs_saved := false

# --- LAN state ---
var peer: ENetMultiplayerPeer = null
var discovery: PacketPeerUDP = null
var discovery_timer := 0.0
var found_hosts := {}             ## ip -> {"name", "players", "time"}
var last_sent_mask := -1
var input_frame := 0
var remote_masks := [0, 0, 0, 0]
var remote_seq := [-1, -1, -1, -1]
var remote_snapshots := [[], [], [], []]   ## slot -> [{"stamp", "pos", "vel", "state", "dir", "power"}]
var clock_offset := [INF, INF, INF, INF]   ## slot -> local msec - sender msec (minimum seen)
var sync_seq := 0
var remote_paused := false
var last_local_paused := false
var last_scene: Node = null
var sync_timer := 0.0
var level_seq := 0
var pause_overlay: CanvasLayer = null


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	reset_slots()
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)
	Global.level_complete_begin.connect(_on_level_complete)


func reset_slots() -> void:
	slots.clear()
	for i in MAX_PLAYERS:
		slots.append({"active": false, "source": "", "device": -1, "peer": 0, "name": "", "character": i})
	slots[0].active = true
	slots[0].source = "touch"


# =============================================================================
# Queries used by the game
# =============================================================================

func is_enabled() -> bool:
	return mode != Mode.NONE


## True when co-op applies to the current game mode.
func in_play() -> bool:
	if mode == Mode.NONE:
		return false
	var allowed := [Global.GameMode.CAMPAIGN]
	if mode == Mode.LOCAL:
		allowed.append(Global.GameMode.CUSTOM_LEVEL)
	return allowed.has(Global.current_game_mode)


func is_lan() -> bool:
	return mode == Mode.LAN


func is_lan_client() -> bool:
	return mode == Mode.LAN and not is_host


func active_count() -> int:
	var n := 0
	for s in slots:
		if s.active:
			n += 1
	return n


## Slot controlled by the player node that comes with the level scene.
func primary_slot() -> int:
	return my_slot if mode == Mode.LAN else 0


## Suffix of the input actions read by a player ("jump_" + suffix).
func input_suffix(player_id) -> String:
	if mode == Mode.LAN and in_play() and player_id is int:
		return str(input_id_for_slot(player_id))
	return str(player_id)


## On LAN the local player always reads the "_0" actions (touch, keyboard and
## every controller). Remote players are mapped to the free "_1".."_3" sets,
## which only receive the inputs relayed through the network.
func input_id_for_slot(slot: int) -> int:
	return posmod(slot - my_slot, MAX_PLAYERS)


func is_local_player(player: Node) -> bool:
	if mode == Mode.LAN:
		return player.player_id == my_slot
	return true


func is_remote_player(player: Node) -> bool:
	return mode == Mode.LAN and in_play() and player.player_id != my_slot


func get_players() -> Array:
	return get_tree().get_nodes_in_group("Players")


func get_player(slot: int) -> Node:
	for p in get_players():
		if p.player_id == slot:
			return p
	return null


func is_bubbled(player: Node) -> bool:
	return player.get_meta("coop_bubble", false)


func is_out(player: Node) -> bool:
	return player.get_meta("coop_out", false)


## Alive and playing (not dead, in a bubble or out of lives).
func is_player_active(player: Node) -> bool:
	if not is_instance_valid(player):
		return false
	return not player.is_dead and not is_bubbled(player) and not is_out(player) and not player.get_meta("coop_hidden", false)


func get_active_players() -> Array:
	return get_players().filter(func(p): return is_player_active(p))


func ignored_by_camera(player: Node) -> bool:
	if not in_play():
		return false
	return not is_player_active(player)


func nearest_active_player(from: Node) -> Node:
	var best: Node = null
	var best_dist := INF
	for p in get_active_players():
		if p == from:
			continue
		var d: float = p.global_position.distance_to(from.global_position)
		if d < best_dist:
			best_dist = d
			best = p
	return best


func get_lives(slot: int) -> int:
	return int(lives[slot])


func infinite_lives() -> bool:
	return Settings.file.difficulty.inf_lives == 1


func all_out_of_lives() -> bool:
	for i in MAX_PLAYERS:
		if slots[i].active and lives[i] > 0:
			return false
	return true


func reset_lives(amount := STARTING_LIVES) -> void:
	for i in MAX_PLAYERS:
		lives[i] = amount


## Extra lives (1-up mushrooms, 100 coins, flagpole...) are shared by every player.
func on_life_gained(amount: int) -> void:
	if not in_play():
		return
	for i in MAX_PLAYERS:
		if slots[i].active:
			lives[i] = clampi(lives[i] + amount, 0, 99)


func colour(slot: int) -> Color:
	return PLAYER_COLOURS[clampi(slot, 0, 3)]


# =============================================================================
# Session control
# =============================================================================

func start_local() -> void:
	var lobby_slots := slots.duplicate(true)
	stop_session(false)
	slots = lobby_slots
	mode = Mode.LOCAL
	is_host = true
	my_slot = 0
	reset_lives()
	apply_character_choices()
	apply_local_input_map()
	Global.connected_players = active_count()


func stop_session(notify := true, reason := "") -> void:
	if mode == Mode.LAN:
		close_network()
	restore_inputs()
	mode = Mode.NONE
	is_host = false
	my_slot = 0
	reset_slots()
	Global.connected_players = 1
	remote_paused = false
	if pause_overlay:
		pause_overlay.queue_free()
		pause_overlay = null
	if notify:
		session_ended.emit(reason)


func apply_character_choices() -> void:
	for i in MAX_PLAYERS:
		if slots[i].active:
			var c: int = int(slots[i].character)
			if c >= load(PLAYER_SCRIPT).CHARACTERS.size():
				c = i
			Global.player_characters[i] = c


# =============================================================================
# Input maps
# =============================================================================

func save_inputs() -> void:
	if inputs_saved:
		return
	saved_input_events.clear()
	for s in MAX_PLAYERS:
		for base in INPUT_ACTIONS:
			var action: String = base + "_" + str(s)
			if InputMap.has_action(action):
				saved_input_events[action] = InputMap.action_get_events(action).duplicate()
	inputs_saved = true


func restore_inputs() -> void:
	if not inputs_saved:
		return
	for s in MAX_PLAYERS:
		for base in INPUT_ACTIONS:
			var action: String = base + "_" + str(s)
			if not InputMap.has_action(action):
				continue
			InputMap.action_erase_events(action)
			for e in saved_input_events.get(action, []):
				InputMap.action_add_event(action, e)
	inputs_saved = false


func ensure_actions() -> void:
	for s in MAX_PLAYERS:
		for base in INPUT_ACTIONS:
			var action: String = base + "_" + str(s)
			if not InputMap.has_action(action):
				InputMap.add_action(action, 0.5)


## Local co-op: P1 keeps the keyboard (and the touch controls, which send the
## "_0" actions); each joined controller drives its own player only.
func apply_local_input_map() -> void:
	save_inputs()
	ensure_actions()
	for s in MAX_PLAYERS:
		for base in INPUT_ACTIONS:
			var action: String = base + "_" + str(s)
			InputMap.action_erase_events(action)
			var original: Array = saved_input_events.get(base + "_0", [])
			for e in original:
				if e is InputEventJoypadButton or e is InputEventJoypadMotion:
					if slots[s].active and slots[s].source == "joy":
						var copy: InputEvent = e.duplicate()
						copy.device = slots[s].device
						InputMap.action_add_event(action, copy)
				elif s == 0:
					InputMap.action_add_event(action, e)


## LAN: "_0" stays as configured (local player); "_1".."_3" are virtual.
func apply_lan_input_map() -> void:
	save_inputs()
	ensure_actions()
	for s in range(1, MAX_PLAYERS):
		for base in INPUT_ACTIONS:
			InputMap.action_erase_events(base + "_" + str(s))
	remote_masks = [0, 0, 0, 0]
	remote_seq = [-1, -1, -1, -1]
	remote_snapshots = [[], [], [], []]
	clock_offset = [INF, INF, INF, INF]


# =============================================================================
# Level hooks
# =============================================================================

## Called by Player._ready() for the player placed in the level scene.
func setup_primary_player(player: Node) -> void:
	if not in_play() or player.has_meta("coop_spawned"):
		return
	player.player_id = primary_slot()


## Called by Level._ready() (spawn_in_extra_players).
func spawn_players(level: Node) -> void:
	if not in_play():
		return
	var primary: Node = null
	for p in get_players():
		if not p.has_meta("coop_spawned"):
			primary = p
			break
	if primary == null:
		return
	var spawn_pos: Vector2 = primary.global_position
	var from_pipe: bool = load(PIPE_SCRIPT).exiting_pipe_id != -1
	var scene: PackedScene = load(PLAYER_SCENE)
	for s in MAX_PLAYERS:
		if not slots[s].active or s == primary.player_id:
			continue
		if get_player(s) != null:
			continue
		var p: Node = scene.instantiate()
		p.player_id = s
		p.set_meta("coop_spawned", true)
		p.position = primary.position
		primary.add_sibling(p)
		disable_extra_camera(p)
		if not from_pipe:
			p.global_position = spawn_pos + Vector2(14 * s, 0)
		p.reset_physics_interpolation()
	if not from_pipe:
		primary.global_position = spawn_pos + Vector2(14 * primary.player_id, 0)
		primary.reset_physics_interpolation()
	for p in get_players():
		add_tag(p)
		p.remove_meta("coop_bubble")
		p.remove_meta("coop_out")
		p.remove_meta("coop_hidden")
		if not infinite_lives() and lives[p.player_id] <= 0:
			set_out(p)
	if mode == Mode.LAN:
		on_lan_level_ready(level)


func disable_extra_camera(p: Node) -> void:
	var cam: Camera2D = p.get_node_or_null("Camera")
	if cam:
		cam.enabled = false
	for node_name in ["CameraHandler", "CameraCenterJoint"]:
		var n: Node = p.get_node_or_null(node_name)
		if n:
			n.process_mode = Node.PROCESS_MODE_DISABLED
	var joint: Node = p.get_node_or_null("CameraCenterJoint")
	if joint:
		for wall in joint.get_children():
			if wall is CollisionObject2D:
				wall.collision_layer = 0
				wall.collision_mask = 0
	# Each extra player shows its power-up timers on screen only once (P1's HUD).
	var canvas: Node = p.get_node_or_null("CanvasLayer")
	if canvas:
		canvas.visible = false


func add_tag(p: Node) -> void:
	# The game's own multiplayer number under the player is replaced by the tag.
	var old_label: CanvasItem = p.get_node_or_null("Checkpoint/Label")
	if old_label:
		old_label.visible = false
	if p.get_node_or_null("CoopTag") != null:
		return
	var tag := Node2D.new()
	tag.name = "CoopTag"
	tag.set_script(load(TAG_PATH))
	p.add_child(tag)


func attach_hud(hud: Node) -> void:
	if hud.get_node_or_null("CoopLivesHUD") != null:
		return
	var node := Control.new()
	node.name = "CoopLivesHUD"
	node.set_script(load(HUD_PATH))
	hud.add_child(node)


func _on_level_complete() -> void:
	if not in_play():
		return
	# Players that ran out of lives come back in the next level with 1 life.
	for i in MAX_PLAYERS:
		if slots[i].active and lives[i] <= 0:
			lives[i] = 1
	# Players that didn't reach the goal "follow" the one that did.
	await get_tree().physics_frame
	for p in get_players():
		if not is_instance_valid(p):
			continue
		if ["FlagPole", "LevelExit"].has(p.state_machine.get_state()):
			continue
		if is_bubbled(p):
			p.state_machine.transition_to("Normal")
		hide_player(p)


func hide_player(p: Node) -> void:
	p.set_meta("coop_hidden", true)
	p.hide()
	p.velocity = Vector2.ZERO
	p.collision_layer = 0
	p.collision_mask = 0
	p.set_physics_process(false)
	p.state_machine.process_mode = Node.PROCESS_MODE_DISABLED
	var shape: CollisionShape2D = p.get_node_or_null("Hitbox/Shape")
	if shape:
		shape.set_deferred("disabled", true)


func set_out(p: Node) -> void:
	p.set_meta("coop_out", true)
	hide_player(p)


# =============================================================================
# Death / bubbles
# =============================================================================

## Called at the start of Player.die(). Returns true when co-op handled the
## death (bubble, out of lives, or a remote player on LAN) and the normal death
## sequence must not run.
func handle_player_death(player: Node, pit: bool) -> bool:
	if not in_play():
		return false
	if player.get_meta("coop_force_die", false):
		player.remove_meta("coop_force_die")
		return false
	if is_bubbled(player) or is_out(player) or player.get_meta("coop_hidden", false):
		return true
	# On LAN only the owner of a player decides that it died.
	if is_remote_player(player):
		return true
	var slot: int = player.player_id
	if not infinite_lives():
		lives[slot] = maxi(lives[slot] - 1, 0)
	var others_alive := false
	for p in get_active_players():
		if p != player:
			others_alive = true
			break
	if Global.time <= 0:
		others_alive = false
	var result := "full"
	if others_alive:
		result = "bubble" if (infinite_lives() or lives[slot] > 0) else "out"
	if mode == Mode.LAN:
		rpc("rpc_player_died", slot, pit, lives[slot], result)
	return apply_death_result(player, pit, result)


func apply_death_result(player: Node, pit: bool, result: String) -> bool:
	match result:
		"bubble":
			enter_bubble(player, pit)
			return true
		"out":
			AudioManager.play_sfx("damage", player.global_position)
			set_out(player)
			return true
	# Nobody left: normal death sequence (level reload / game over).
	for p in get_players():
		if p != player and is_bubbled(p):
			p.state_machine.transition_to("Normal")
			hide_player(p)
	return false


func enter_bubble(player: Node, pit: bool) -> void:
	if player.state_machine.get_node_or_null("CoopBubble") == null:
		var state := Node.new()
		state.name = "CoopBubble"
		state.set_script(load(BUBBLE_STATE_PATH))
		player.state_machine.add_child(state)
	player.set_meta("coop_bubble", true)
	player.state_machine.transition_to("CoopBubble", {"pit": pit})


## Pops a bubble (called by the owner of the player).
func pop_bubble(player: Node) -> void:
	if not is_bubbled(player):
		return
	if mode == Mode.LAN:
		rpc("rpc_bubble_pop", player.player_id, player.global_position)
	do_pop(player)


func do_pop(player: Node) -> void:
	player.state_machine.transition_to("Normal")
	player.power_state = player.get_node("PowerStates/Small")
	Global.player_power_states[player.player_id] = "0"
	player.set_power_state_frame()
	player.velocity = Vector2(0, -180) * player.gravity_vector.y
	AudioManager.play_sfx("kick", player.global_position)
	player.do_i_frames()


## Used by Player.death_load(): true when everybody is out of lives.
func should_game_over() -> bool:
	return not infinite_lives() and all_out_of_lives()


# =============================================================================
# LAN: hosting / joining
# =============================================================================

func host_lan() -> Error:
	stop_session(false)
	peer = ENetMultiplayerPeer.new()
	var err := peer.create_server(PORT, MAX_PLAYERS - 1)
	if err != OK:
		peer = null
		return err
	multiplayer.multiplayer_peer = peer
	mode = Mode.LAN
	is_host = true
	my_slot = 0
	reset_slots()
	slots[0].peer = 1
	slots[0].name = device_name()
	reset_lives()
	apply_lan_input_map()
	open_discovery_broadcast()
	Global.connected_players = active_count()
	lobby_changed.emit()
	return OK


func join_lan(ip: String) -> Error:
	stop_session(false)
	peer = ENetMultiplayerPeer.new()
	var err := peer.create_client(ip, PORT)
	if err != OK:
		peer = null
		return err
	multiplayer.multiplayer_peer = peer
	mode = Mode.LAN
	is_host = false
	reset_slots()
	slots[0].active = false
	apply_lan_input_map()
	return OK


func close_network() -> void:
	close_discovery()
	if peer != null:
		peer.close()
	peer = null
	multiplayer.multiplayer_peer = null


func device_name() -> String:
	var model := OS.get_model_name()
	if model == "" or model == "GenericDevice":
		model = OS.get_name()
	return model.to_upper().left(14)


func get_local_ips() -> Array:
	var result := []
	for ip in IP.get_local_addresses():
		if ip.begins_with("192.168.") or ip.begins_with("10.") or ip.begins_with("172."):
			if not result.has(ip):
				result.append(ip)
	return result


# --- Discovery (UDP broadcast) -------------------------------------------------

func open_discovery_broadcast() -> void:
	close_discovery()
	discovery = PacketPeerUDP.new()
	discovery.set_broadcast_enabled(true)


func open_discovery_listener() -> bool:
	close_discovery()
	found_hosts.clear()
	discovery = PacketPeerUDP.new()
	discovery.set_broadcast_enabled(true)
	return discovery.bind(DISCOVERY_PORT) == OK


func close_discovery() -> void:
	if discovery != null:
		discovery.close()
	discovery = null


func _process_discovery(delta: float) -> void:
	if discovery == null:
		return
	if mode == Mode.LAN and is_host:
		discovery_timer -= delta
		if discovery_timer <= 0.0:
			discovery_timer = 1.0
			var msg := JSON.stringify({"p": PROTOCOL, "name": slots[0].name, "n": active_count(), "v": Global.version_number}).to_utf8_buffer()
			var targets := ["255.255.255.255"]
			for ip in get_local_ips():
				var parts: PackedStringArray = ip.split(".")
				targets.append("%s.%s.%s.255" % [parts[0], parts[1], parts[2]])
			for t in targets:
				discovery.set_dest_address(t, DISCOVERY_PORT)
				discovery.put_packet(msg)
	elif mode == Mode.NONE:
		while discovery.get_available_packet_count() > 0:
			var data := discovery.get_packet().get_string_from_utf8()
			var ip := discovery.get_packet_ip()
			var info = JSON.parse_string(data)
			if info is Dictionary and info.get("p", "") == PROTOCOL:
				found_hosts[ip] = {"name": str(info.get("name", ip)), "players": int(info.get("n", 1)), "time": Time.get_ticks_msec()}
		for ip in found_hosts.keys():
			if Time.get_ticks_msec() - found_hosts[ip].time > 4000:
				found_hosts.erase(ip)


# --- Connection events -------------------------------------------------------

func _on_peer_connected(_id: int) -> void:
	pass


func _on_peer_disconnected(id: int) -> void:
	if not is_host:
		return
	for i in MAX_PLAYERS:
		if slots[i].peer == id:
			slots[i].active = false
			slots[i].peer = 0
			var p := get_player(i)
			if p != null and p.has_meta("coop_spawned"):
				p.queue_free()
			Global.log_warning("P%d LEFT THE GAME" % (i + 1), 3)
	Global.connected_players = active_count()
	broadcast_lobby()


func _on_connected_to_server() -> void:
	rpc_id(1, "rpc_request_join", device_name(), Global.version_number + "/" + PROTOCOL, int(Global.player_characters[0]))


func _on_connection_failed() -> void:
	stop_session(true, "COULD NOT CONNECT")


func _on_server_disconnected() -> void:
	var was_playing := mode == Mode.LAN
	stop_session(true, "HOST DISCONNECTED")
	if was_playing:
		Global.log_warning("HOST DISCONNECTED", 4)
		get_tree().paused = false
		Global.transition_to_scene(LOBBY_SCENE)


# --- Lobby RPCs ----------------------------------------------------------------

@rpc("any_peer", "call_remote", "reliable")
func rpc_request_join(player_name: String, version: String, character: int) -> void:
	if not is_host:
		return
	var sender := multiplayer.get_remote_sender_id()
	if version != Global.version_number + "/" + PROTOCOL:
		rpc_id(sender, "rpc_join_refused", "VERSION MISMATCH (HOST " + Global.version_number + ")")
		return
	var free_slot := -1
	for i in MAX_PLAYERS:
		if not slots[i].active:
			free_slot = i
			break
	if free_slot == -1:
		rpc_id(sender, "rpc_join_refused", "THE GAME IS FULL")
		return
	slots[free_slot] = {"active": true, "source": "net", "device": -1, "peer": sender, "name": player_name.left(14), "character": clampi(character, 0, 3)}
	lives[free_slot] = STARTING_LIVES
	rpc_id(sender, "rpc_join_accepted", free_slot)
	Global.connected_players = active_count()
	broadcast_lobby()


@rpc("authority", "call_remote", "reliable")
func rpc_join_refused(reason: String) -> void:
	stop_session(true, reason)


@rpc("authority", "call_remote", "reliable")
func rpc_join_accepted(slot: int) -> void:
	my_slot = slot
	lobby_changed.emit()


func broadcast_lobby() -> void:
	if not is_host:
		return
	apply_character_choices()
	rpc("rpc_lobby_state", slots, lives)
	lobby_changed.emit()


@rpc("authority", "call_remote", "reliable")
func rpc_lobby_state(new_slots: Array, new_lives: Array) -> void:
	slots = new_slots
	lives = new_lives
	apply_character_choices()
	Global.connected_players = active_count()
	lobby_changed.emit()


func set_my_character(character: int) -> void:
	slots[my_slot].character = character
	Global.player_characters[my_slot] = character
	if mode == Mode.LAN:
		if is_host:
			broadcast_lobby()
		else:
			rpc_id(1, "rpc_set_character", character)
	lobby_changed.emit()


@rpc("any_peer", "call_remote", "reliable")
func rpc_set_character(character: int) -> void:
	if not is_host:
		return
	var sender := multiplayer.get_remote_sender_id()
	for i in MAX_PLAYERS:
		if slots[i].peer == sender:
			slots[i].character = clampi(character, 0, 3)
	broadcast_lobby()


# =============================================================================
# LAN: in-game sync
# =============================================================================

func _process(delta: float) -> void:
	# Extra players only exist in the modes that support co-op.
	Global.connected_players = active_count() if in_play() else 1
	_process_discovery(delta)
	if mode != Mode.LAN or peer == null:
		return
	_watch_scene_changes()
	_watch_pause()
	if is_host:
		sync_timer -= delta
		if sync_timer <= 0.0:
			sync_timer = 1.0
			if in_play() and is_instance_valid(Global.current_level):
				rpc("rpc_globals", Global.time, Global.score, Global.coins, lives)
	_update_rtt()


func _physics_process(_delta: float) -> void:
	if mode != Mode.LAN or peer == null or not in_play():
		return
	input_frame += 1
	var mask := 0
	for i in INPUT_ACTIONS.size():
		if Input.is_action_pressed(INPUT_ACTIONS[i] + "_0"):
			mask |= 1 << i
	# Send right away when a button changes (lowest latency), otherwise 30 times
	# per second. Every packet carries the full button mask, so a lost packet
	# is fixed by the next one.
	if mask != last_sent_mask or input_frame % SYNC_EVERY_FRAMES == 0:
		last_sent_mask = mask
		_send_sync(mask)
	_correct_remote_players()
	if input_frame % ENEMY_SYNC_EVERY_FRAMES == 0:
		_send_enemy_states()
	_correct_enemies()


func _send_sync(mask: int) -> void:
	var p := get_player(my_slot)
	if p == null or not is_instance_valid(Global.current_level) or not p.is_node_ready():
		return
	sync_seq += 1
	rpc("rpc_sync", my_slot, sync_seq, Time.get_ticks_msec(), mask, Global.current_level.scene_file_path.hash(), p.global_position, p.velocity, p.power_state.get_index(), p.state_machine.get_state(), p.direction)


## Testing only: SMB1R_FAKE_LAG (ms) and SMB1R_FAKE_LOSS (%) simulate Wi-Fi.
var fake_lag_ms := int(OS.get_environment("SMB1R_FAKE_LAG"))
var fake_loss := int(OS.get_environment("SMB1R_FAKE_LOSS"))


@rpc("any_peer", "call_remote", "unreliable", SYNC_CHANNEL)
func rpc_sync(slot: int, seq: int, stamp: int, mask: int, level_hash: int, pos: Vector2, vel: Vector2, power_idx: int, state_name: String, dir: int) -> void:
	if fake_lag_ms > 0 or fake_loss > 0:
		if randi() % 100 < fake_loss:
			return
		var jitter := randi_range(-fake_lag_ms / 3, fake_lag_ms / 3)
		get_tree().create_timer((fake_lag_ms + jitter) / 1000.0, true, true).timeout.connect(_receive_sync.bind(slot, seq, stamp, mask, level_hash, pos, vel, power_idx, state_name, dir))
		return
	_receive_sync(slot, seq, stamp, mask, level_hash, pos, vel, power_idx, state_name, dir)


func _receive_sync(slot: int, seq: int, stamp: int, mask: int, level_hash: int, pos: Vector2, vel: Vector2, power_idx: int, state_name: String, dir: int) -> void:
	if slot == my_slot or slot < 0 or slot >= MAX_PLAYERS:
		return
	# Unreliable packets can arrive out of order: keep only the newest one.
	if seq <= remote_seq[slot] and remote_seq[slot] - seq < 100000:
		return
	remote_seq[slot] = seq
	_apply_remote_mask(slot, mask)
	if not in_play() or not is_instance_valid(Global.current_level):
		return
	if Global.current_level.scene_file_path.hash() != level_hash:
		remote_snapshots[slot] = []
		return
	# Clock offset between the two devices (plus the smallest network delay).
	var offset := float(Time.get_ticks_msec() - stamp)
	if offset < clock_offset[slot]:
		clock_offset[slot] = offset
	var buffer: Array = remote_snapshots[slot]
	buffer.append({"stamp": stamp, "pos": pos, "vel": vel, "state": state_name, "dir": dir, "power": power_idx})
	if buffer.size() > SNAPSHOT_BUFFER:
		buffer.pop_front()


func _apply_remote_mask(slot: int, mask: int) -> void:
	var old_mask: int = remote_masks[slot]
	if old_mask == mask:
		return
	remote_masks[slot] = mask
	var vid := input_id_for_slot(slot)
	for i in INPUT_ACTIONS.size():
		var was := (old_mask >> i) & 1
		var now := (mask >> i) & 1
		if was != now:
			var ev := InputEventAction.new()
			ev.action = INPUT_ACTIONS[i] + "_" + str(vid)
			ev.pressed = now == 1
			ev.strength = 1.0 if now == 1 else 0.0
			Input.parse_input_event(ev)


## Every physics frame, place each remote player where its owner was
## INTERP_DELAY_MS ago, interpolated between the two snapshots around that time.
func _correct_remote_players() -> void:
	var now := Time.get_ticks_msec()
	for slot in MAX_PLAYERS:
		if slot == my_slot:
			continue
		var buffer: Array = remote_snapshots[slot]
		if buffer.is_empty():
			continue
		# The minimum offset slowly relaxes so clock drift and route changes are followed.
		clock_offset[slot] += 0.02
		var p := get_player(slot)
		if p == null or not p.is_node_ready():
			continue
		if is_bubbled(p) or is_out(p) or p.get_meta("coop_hidden", false):
			continue
		var newest: Dictionary = buffer[buffer.size() - 1]
		if NO_CORRECTION_STATES.has(p.state_machine.get_state()) or NO_CORRECTION_STATES.has(newest.state):
			continue
		var render_time: float = now - clock_offset[slot] - INTERP_DELAY_MS
		var target: Vector2
		var target_vel: Vector2
		var ref: Dictionary = newest
		if render_time >= float(newest.stamp):
			var ahead := minf(render_time - float(newest.stamp), MAX_EXTRAPOLATION_MS) / 1000.0
			target = newest.pos + newest.vel * ahead
			target_vel = newest.vel
		elif render_time <= float(buffer[0].stamp):
			ref = buffer[0]
			target = ref.pos
			target_vel = ref.vel
		else:
			var i := buffer.size() - 1
			while i > 0 and float(buffer[i - 1].stamp) > render_time:
				i -= 1
			var a: Dictionary = buffer[i - 1]
			var b: Dictionary = buffer[i]
			var span := maxf(float(b.stamp - a.stamp), 1.0)
			var w := clampf((render_time - float(a.stamp)) / span, 0.0, 1.0)
			target = a.pos.lerp(b.pos, w)
			target_vel = a.vel.lerp(b.vel, w)
			ref = a if w < 0.5 else b
		# Power-up state
		if p.power_state.get_index() != int(ref.power) and not p.transforming:
			var states: Node = p.get_node("PowerStates")
			if int(ref.power) >= 0 and int(ref.power) < states.get_child_count():
				p.power_state = states.get_child(int(ref.power))
				Global.player_power_states[slot] = str(ref.power)
				p.set_power_state_frame()
		if p.global_position.distance_to(target) > SNAP_DISTANCE:
			p.reset_physics_interpolation()
		p.global_position = target
		p.velocity = target_vel
		p.direction = int(ref.dir)


# --- Latency -----------------------------------------------------------------

var rtt_by_peer := {}     ## peer id -> round trip time in seconds
var rtt_timer := 0.0


func _update_rtt() -> void:
	rtt_timer -= get_process_delta_time()
	if rtt_timer > 0.0 or peer == null:
		return
	rtt_timer = 0.5
	for slot in MAX_PLAYERS:
		var peer_id: int = int(slots[slot].peer)
		if peer_id == 0 or (is_host and peer_id == 1):
			continue
		var target_id := peer_id if is_host else 1
		var enet_peer := peer.get_peer(target_id)
		if enet_peer != null:
			rtt_by_peer[target_id] = enet_peer.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME) / 1000.0


## One way delay of packets coming from the player in that slot.
func latency_to(slot: int) -> float:
	var server_rtt: float = rtt_by_peer.get(1, 0.03)
	if is_host:
		return float(rtt_by_peer.get(int(slots[slot].peer), 0.03)) / 2.0
	if slot == 0:
		return server_rtt / 2.0
	# Another client: relayed by the host (client -> host -> me).
	return server_rtt


@rpc("any_peer", "call_remote", "reliable")
func rpc_player_died(slot: int, pit: bool, new_lives: int, result: String) -> void:
	lives[slot] = new_lives
	var p := get_player(slot)
	if p == null or not in_play():
		return
	if result == "full":
		p.set_meta("coop_force_die", true)
		p.die(pit)
	else:
		apply_death_result(p, pit, result)


@rpc("any_peer", "call_remote", "reliable")
func rpc_bubble_pop(slot: int, pos: Vector2) -> void:
	var p := get_player(slot)
	if p == null or not is_bubbled(p):
		return
	p.global_position = pos
	do_pop(p)


@rpc("authority", "call_remote", "unreliable_ordered", GLOBALS_CHANNEL)
func rpc_globals(time: int, score: int, coins: int, new_lives: Array) -> void:
	if not in_play():
		return
	Global.time = time
	Global.score = score
	if Global.coins != coins:
		Global.coins = coins
	lives = new_lives


# --- Level following ---------------------------------------------------------

func _watch_scene_changes() -> void:
	var scene := get_tree().current_scene
	if scene == last_scene or scene == null:
		return
	last_scene = scene
	if not is_host:
		return
	if scene.scene_file_path == TRANSITION_SCENE:
		send_level_goto(load(TRANSITION_SCRIPT).level_to_transition_to, true)
	elif scene.scene_file_path == "res://Scenes/Levels/TitleScreen.tscn":
		rpc("rpc_back_to_lobby")


func on_lan_level_ready(level: Node) -> void:
	if is_host:
		send_level_goto(level.scene_file_path, false)
	watch_level_enemies(level)


# --- Enemy sync (LAN) ------------------------------------------------------------
# Every device simulates the level, so the enemies placed in it exist everywhere
# with the same node path. Shells get a fixed name ("<Koopa>_Shell") so they can
# be found too. On top of that:
#  * events, sent by any device: killed, turned into a shell, shell kicked /
#    stopped / woke up (and despawns, decided by the host);
#  * the host sends the position of the enemies around the screen 10 times per
#    second and the other devices correct theirs smoothly.

const ENEMY_SYNC_EVERY_FRAMES := 6
const ENEMY_SNAP_DISTANCE := 40.0
const ENEMY_CORRECTION := 0.15
const ENEMY_MAX_STEP := 3.0

var net_entities := {}        ## path -> node
var enemy_targets := {}       ## path -> {"pos", "vel", "dir", "time"}


func watch_level_enemies(level: Node) -> void:
	net_entities.clear()
	enemy_targets.clear()
	for enemy in get_tree().get_nodes_in_group("Enemies"):
		if enemy.owner == level:
			register_net_entity(enemy)


func register_net_entity(node: Node) -> void:
	if not is_lan() or not is_instance_valid(Global.current_level) or not node.is_inside_tree():
		return
	var path := String(Global.current_level.get_path_to(node))
	node.set_meta("coop_path", path)
	net_entities[path] = node
	if not node.tree_exiting.is_connected(_on_entity_exiting):
		node.tree_exiting.connect(_on_entity_exiting.bind(node))


func _level_hash() -> int:
	return Global.current_level.scene_file_path.hash() if is_instance_valid(Global.current_level) else 0


func _get_entity(level_hash: int, path: String) -> Node:
	if not in_play() or not is_instance_valid(Global.current_level) or _level_hash() != level_hash:
		return null
	var node: Node = Global.current_level.get_node_or_null(NodePath(path))
	if node == null or node.is_queued_for_deletion():
		return null
	return node


func _on_entity_exiting(node: Node) -> void:
	var path: String = node.get_meta("coop_path", "")
	if net_entities.get(path) == node:
		net_entities.erase(path)
	if not is_lan() or peer == null or not in_play():
		return
	if node.get_meta("coop_remote", false) or node.get_meta("coop_handled", false):
		return
	# Deaths and despawns use queue_free(); unloading the level frees the level root.
	if not node.is_queued_for_deletion():
		return
	var level: Node = Global.current_level
	if not is_instance_valid(level) or level.is_queued_for_deletion():
		return
	if is_on_screen(node.global_position):
		rpc("rpc_entity_removed", _level_hash(), path, node.global_position, "kill")
	elif is_host:
		rpc("rpc_entity_removed", _level_hash(), path, node.global_position, "despawn")


func is_on_screen(pos: Vector2, margin := 32.0) -> bool:
	var camera := get_viewport().get_camera_2d()
	if camera == null:
		return false
	var size := get_viewport().get_visible_rect().size
	var rect := Rect2(camera.get_screen_center_position() - size / 2.0, size).grow(margin)
	return rect.has_point(pos)


@rpc("any_peer", "call_remote", "reliable")
func rpc_entity_removed(level_hash: int, path: String, sender_pos: Vector2, kind: String) -> void:
	var node := _get_entity(level_hash, path)
	if node == null:
		return
	node.set_meta("coop_remote", true)
	if kind == "despawn":
		node.queue_free()
		return
	# The enemy's own death (knocked off the screen), like a fireball or shell hit.
	if node.has_method("die_from_object"):
		var hit_from := Node2D.new()
		var side := signf(node.global_position.x - sender_pos.x)
		hit_from.position = node.global_position - Vector2((side if side != 0.0 else 1.0) * 8.0, 0.0)
		node.die_from_object(hit_from)
		hit_from.queue_free()
	else:
		node.queue_free()
	AudioManager.play_sfx("kick", node.global_position)
	# The host's score is the one shared with everybody: count the kill there too.
	if is_host:
		Global.score += 100


# Hooks called by KoopaTroopa.gd / ShellClass.gd ----------------------------------

## A Koopa turned into a shell (stomped or hit from below).
func on_shell_spawned(koopa: Node, shell: Node, flipped: bool, launch: bool) -> void:
	if not is_lan() or not in_play():
		return
	register_net_entity(shell)
	koopa.set_meta("coop_handled", true)
	if koopa.get_meta("coop_remote", false) or not koopa.has_meta("coop_path"):
		return
	rpc("rpc_koopa_shelled", _level_hash(), koopa.get_meta("coop_path"), koopa.global_position, int(koopa.direction), flipped, launch)


func on_shell_kicked(shell: Node) -> void:
	if not is_lan() or not in_play() or not shell.has_meta("coop_path"):
		return
	rpc("rpc_shell_kicked", _level_hash(), shell.get_meta("coop_path"), shell.global_position, int(shell.direction))


func on_shell_stopped(shell: Node) -> void:
	if not is_lan() or not in_play() or not shell.has_meta("coop_path"):
		return
	rpc("rpc_shell_stopped", _level_hash(), shell.get_meta("coop_path"), shell.global_position)


## The shell woke up and the Koopa came back.
func on_shell_woke(shell: Node, koopa: Node) -> void:
	if not is_lan() or not in_play():
		return
	shell.set_meta("coop_handled", true)
	register_net_entity(koopa)
	if shell.get_meta("coop_remote", false) or not shell.has_meta("coop_path"):
		return
	rpc("rpc_shell_woke", _level_hash(), shell.get_meta("coop_path"), shell.global_position)


@rpc("any_peer", "call_remote", "reliable")
func rpc_koopa_shelled(level_hash: int, path: String, pos: Vector2, dir: int, flipped: bool, launch: bool) -> void:
	var koopa := _get_entity(level_hash, path)
	if koopa == null or not koopa.has_method("summon_shell"):
		return
	koopa.set_meta("coop_remote", true)
	koopa.global_position = pos
	koopa.direction = dir
	if not launch:
		AudioManager.play_sfx("enemy_stomp", pos)
	koopa.summon_shell(flipped, launch)
	koopa.queue_free()


@rpc("any_peer", "call_remote", "reliable")
func rpc_shell_kicked(level_hash: int, path: String, pos: Vector2, dir: int) -> void:
	var shell := _get_entity(level_hash, path)
	if shell == null or not shell.has_method("kick"):
		return
	shell.global_position = pos
	shell.direction = dir
	shell.moving = true
	shell.moving_time = 0.0
	shell.wake_meter = 0.0
	shell.update_hitbox()
	AudioManager.play_sfx("kick", pos)


@rpc("any_peer", "call_remote", "reliable")
func rpc_shell_stopped(level_hash: int, path: String, pos: Vector2) -> void:
	var shell := _get_entity(level_hash, path)
	if shell == null or not shell.has_method("kick"):
		return
	shell.global_position = pos
	shell.moving = false
	shell.velocity.x = 0.0
	AudioManager.play_sfx("enemy_stomp", pos)


@rpc("any_peer", "call_remote", "reliable")
func rpc_shell_woke(level_hash: int, path: String, pos: Vector2) -> void:
	var shell := _get_entity(level_hash, path)
	if shell == null or not shell.has_method("summon_original_entity"):
		return
	shell.set_meta("coop_remote", true)
	shell.global_position = pos
	shell.summon_original_entity()


# Position correction ---------------------------------------------------------------

func _send_enemy_states() -> void:
	if not is_host or not is_instance_valid(Global.current_level):
		return
	var paths := PackedStringArray()
	var positions := PackedVector2Array()
	var velocities := PackedVector2Array()
	var dirs := PackedInt32Array()
	for path in net_entities:
		var node: Node = net_entities[path]
		if not is_instance_valid(node) or node.is_queued_for_deletion() or not node.is_inside_tree():
			continue
		if not is_near_a_player(node.global_position):
			continue
		paths.append(path)
		positions.append(node.global_position)
		velocities.append(node.velocity if "velocity" in node else Vector2.ZERO)
		dirs.append(int(node.direction) if "direction" in node else 0)
	if not paths.is_empty():
		rpc("rpc_enemy_states", _level_hash(), paths, positions, velocities, dirs)


## Around the players (a bit more than one screen), whatever each phone's camera shows.
func is_near_a_player(pos: Vector2) -> bool:
	for p in get_active_players():
		var d: Vector2 = (pos - p.global_position).abs()
		if d.x < 400.0 and d.y < 260.0:
			return true
	return false


@rpc("authority", "call_remote", "unreliable_ordered", GLOBALS_CHANNEL)
func rpc_enemy_states(level_hash: int, paths: PackedStringArray, positions: PackedVector2Array, velocities: PackedVector2Array, dirs: PackedInt32Array) -> void:
	if not in_play() or _level_hash() != level_hash:
		return
	var now := Time.get_ticks_msec()
	for i in paths.size():
		enemy_targets[paths[i]] = {"pos": positions[i], "vel": velocities[i], "dir": dirs[i], "time": now}


func _correct_enemies() -> void:
	if is_host or enemy_targets.is_empty() or not is_instance_valid(Global.current_level):
		return
	var now := Time.get_ticks_msec()
	var latency := latency_to(0)
	for path in enemy_targets.keys():
		var t: Dictionary = enemy_targets[path]
		var age := (now - int(t.time)) / 1000.0
		if age > 0.5:
			enemy_targets.erase(path)
			continue
		var node: Node = Global.current_level.get_node_or_null(NodePath(path))
		if node == null or node.is_queued_for_deletion() or not (node is CharacterBody2D):
			continue
		var target: Vector2 = t.pos + t.vel * minf(age + latency, 0.15)
		var error: Vector2 = target - node.global_position
		if error.length() > ENEMY_SNAP_DISTANCE:
			node.global_position = target
			node.reset_physics_interpolation()
		elif error.length() > 0.5:
			node.global_position += (error * ENEMY_CORRECTION).limit_length(ENEMY_MAX_STEP)
		if "direction" in node and int(t.dir) != 0:
			node.direction = int(t.dir)


func send_level_goto(path: String, with_transition: bool) -> void:
	if not in_play():
		return
	level_seq += 1
	rpc("rpc_level_goto", path, with_transition, Global.world_num, Global.level_num, Global.current_campaign, int(Global.current_game_mode), Global.second_quest, Global.time, load(LEVEL_SCRIPT).first_load, level_seq, Global.player_characters.duplicate())


@rpc("authority", "call_remote", "reliable")
func rpc_level_goto(path: String, with_transition: bool, world: int, level: int, campaign: String, game_mode: int, second_quest: bool, time: int, first_load: bool, _seq: int, characters: Array = []) -> void:
	var scene := get_tree().current_scene
	if scene != null:
		if scene.scene_file_path == path:
			return
		if scene.scene_file_path == TRANSITION_SCENE and load(TRANSITION_SCRIPT).level_to_transition_to == path:
			return
	Global.current_campaign = campaign
	Global.world_num = world
	Global.level_num = level
	Global.current_game_mode = game_mode
	Global.second_quest = second_quest
	Global.time = time
	Global.death_load = false
	get_tree().paused = false
	if characters.size() == MAX_PLAYERS:
		Global.player_characters = characters
	if with_transition:
		load(TRANSITION_SCRIPT).level_to_transition_to = path
		load(LEVEL_SCRIPT).first_load = true
		Global.transition_to_scene(TRANSITION_SCENE)
	else:
		load(LEVEL_SCRIPT).first_load = first_load
		get_tree().change_scene_to_file(path)


@rpc("authority", "call_remote", "reliable")
func rpc_back_to_lobby() -> void:
	get_tree().paused = false
	var scene := get_tree().current_scene
	if scene != null and scene.scene_file_path == LOBBY_SCENE:
		return
	Global.transition_to_scene(LOBBY_SCENE)


# --- Pause sync --------------------------------------------------------------

func _watch_pause() -> void:
	if remote_paused:
		return
	if Global.game_paused != last_local_paused:
		last_local_paused = Global.game_paused
		if in_play():
			rpc("rpc_pause", Global.game_paused, my_slot)


@rpc("any_peer", "call_remote", "reliable")
func rpc_pause(paused: bool, slot: int) -> void:
	if paused:
		remote_paused = true
		get_tree().paused = true
		show_pause_overlay(slot)
	elif remote_paused:
		remote_paused = false
		get_tree().paused = false
		if pause_overlay:
			pause_overlay.queue_free()
			pause_overlay = null


func show_pause_overlay(slot: int) -> void:
	if pause_overlay:
		pause_overlay.queue_free()
	pause_overlay = CanvasLayer.new()
	pause_overlay.layer = 100
	var bg := ColorRect.new()
	bg.color = Color(0, 0, 0, 0.5)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pause_overlay.add_child(bg)
	var label := Label.new()
	label.text = "PAUSED BY P%d" % (slot + 1)
	label.modulate = colour(slot)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	pause_overlay.add_child(label)
	get_tree().root.add_child(pause_overlay)
