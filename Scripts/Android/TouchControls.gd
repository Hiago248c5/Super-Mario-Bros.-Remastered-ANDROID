extends CanvasLayer
## Android port: NES-style on-screen gamepad (D-pad, B, A, SELECT, START).
##
## Every virtual button sends InputEventActions through Input.parse_input_event(),
## so the game sees exactly the same actions a keyboard or a real controller
## would produce (gameplay actions for player 1 + the ui_* menu actions).
## Settings live in Settings.file.touch: mode, opacity, size and haptics.

enum Btn { UP, DOWN, LEFT, RIGHT, A, B, SELECT, START }
enum Mode { AUTO, ALWAYS, OFF }

const ACTIONS := {
	Btn.UP: [&"move_up_0", &"ui_up"],
	Btn.DOWN: [&"move_down_0", &"ui_down"],
	Btn.LEFT: [&"move_left_0", &"ui_left"],
	Btn.RIGHT: [&"move_right_0", &"ui_right"],
	Btn.A: [&"jump_0", &"ui_accept"],
	Btn.B: [&"run_0", &"action_0", &"ui_back"],
	Btn.SELECT: [&"ui_cancel"],
	Btn.START: [&"pause"],
}

const SIZE_SCALES := [0.8, 1.0, 1.25]

# NES controller palette
const COL_BODY := Color("1c1c1c")
const COL_BODY_PRESSED := Color("5a5a5a")
const COL_OUTLINE := Color("b4b4b4")
const COL_RED := Color("c8102e")
const COL_RED_PRESSED := Color("ff5a5a")
const COL_PLATE := Color(0.12, 0.12, 0.12, 0.55)

var pad_viewport: SubViewport
var pad_view: TextureRect
var pad: Control
var blocker_root: Control
var blockers: Array[Control] = []

## touch index -> {"kind": "dpad" | "btn", "pos": Vector2}
var touches := {}
var pressed := {}

var gamepad_active := false
var is_shown := false
var last_settings := []

# Layout (viewport coordinates)
var u := 1.0
var dpad_center := Vector2.ZERO
var dpad_r := 30.0
var dpad_arm := 10.0
var btn_r := 12.0
var a_center := Vector2.ZERO
var b_center := Vector2.ZERO
var select_rect := Rect2()
var start_rect := Rect2()


func _ready() -> void:
	print("[SMB1R] TouchControls ready")
	layer = 110
	process_mode = Node.PROCESS_MODE_ALWAYS
	for b in Btn.values():
		pressed[b] = false

	# The pad is drawn opaque inside its own SubViewport and the result is shown
	# with the chosen opacity, so overlapping shapes don't show through each other.
	pad_viewport = SubViewport.new()
	pad_viewport.transparent_bg = true
	pad_viewport.disable_3d = true
	pad_viewport.gui_disable_input = true
	pad_viewport.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_NEAREST
	pad_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(pad_viewport)

	pad = Control.new()
	pad.name = "Pad"
	pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pad.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	pad.draw.connect(draw_pad)
	pad_viewport.add_child(pad)

	pad_view = TextureRect.new()
	pad_view.name = "PadView"
	pad_view.texture = pad_viewport.get_texture()
	pad_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pad_view.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	pad_view.stretch_mode = TextureRect.STRETCH_SCALE
	pad_view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(pad_view)

	# Invisible controls on top of each button: they swallow the mouse clicks
	# that Android emulates from touches, so the game UI under the pad isn't clicked.
	blocker_root = Control.new()
	blocker_root.name = "Blockers"
	blocker_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	blocker_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(blocker_root)
	for i in 4:
		var blocker := Control.new()
		blocker.mouse_filter = Control.MOUSE_FILTER_STOP
		blocker_root.add_child(blocker)
		blockers.append(blocker)

	blocker_root.resized.connect(update_layout)
	Input.joy_connection_changed.connect(on_joy_connection_changed)
	get_tree().root.size_changed.connect(update_layout)
	update_layout()
	set_shown(false)
	print("[SMB1R] TouchControls ok, touchscreen=", DisplayServer.is_touchscreen_available())


func get_setting(key: String, default: int) -> int:
	if Settings.file.has("touch"):
		return int(Settings.file.touch.get(key, default))
	return default


func _process(_delta: float) -> void:
	var current := [get_setting("mode", 0), get_setting("opacity", 5), get_setting("size", 1)]
	if current != last_settings:
		last_settings = current
		update_layout()
	pad_view.modulate.a = clampf(get_setting("opacity", 5) / 10.0, 0.0, 1.0)
	var should := should_show()
	if should != is_shown:
		set_shown(should)


func should_show() -> bool:
	var mode := get_setting("mode", Mode.AUTO)
	if mode == Mode.OFF:
		return false
	# Hide in menus that are driven by direct touch (e.g. the online mod browser).
	if Global.touch_pointer_menu:
		return false
	# Hide while editing in the level editor (it is a mouse/touch based tool).
	if Global.level_editor != null and is_instance_valid(Global.level_editor) and not LevelEditor.playing_level:
		return false
	if mode == Mode.ALWAYS:
		return true
	return DisplayServer.is_touchscreen_available() and not gamepad_active


func set_shown(value: bool) -> void:
	is_shown = value
	pad_view.visible = value
	blocker_root.visible = value
	pad_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS if value else SubViewport.UPDATE_DISABLED
	pad.queue_redraw()
	if not value:
		touches.clear()
		refresh_pressed()


func update_layout() -> void:
	if pad == null or blockers.size() < 4:
		return
	var vs := get_viewport().get_visible_rect().size
	pad_viewport.size = Vector2i(ceili(vs.x), ceili(vs.y))
	var size_idx := clampi(get_setting("size", 1), 0, SIZE_SCALES.size() - 1)
	u = (vs.y / 240.0) * SIZE_SCALES[size_idx]
	var margin := 10.0 * u

	dpad_r = 30.0 * u
	dpad_arm = 10.0 * u
	dpad_center = Vector2(margin + dpad_r + 2.0 * u, vs.y - margin - dpad_r - 2.0 * u)

	btn_r = 12.0 * u
	a_center = Vector2(vs.x - margin - btn_r - 2.0 * u, vs.y - margin - btn_r - 12.0 * u)
	b_center = a_center - Vector2(btn_r * 2.0 + 10.0 * u, 0)

	var pill := Vector2(20.0, 7.0) * u
	var pill_y := vs.y - margin - pill.y
	# Far enough apart for the "SELECT" / "START" labels drawn above them.
	select_rect = Rect2(Vector2(vs.x / 2.0 - 27.0 * u - pill.x / 2.0, pill_y), pill)
	start_rect = Rect2(Vector2(vs.x / 2.0 + 27.0 * u - pill.x / 2.0, pill_y), pill)

	# Blockers cover the hit areas.
	var dpad_hit := dpad_r * 1.5
	set_blocker(0, Rect2(dpad_center - Vector2.ONE * dpad_hit, Vector2.ONE * dpad_hit * 2.0))
	var btn_hit := btn_r * 1.6
	set_blocker(1, Rect2(b_center - Vector2(btn_hit, btn_hit), Vector2(a_center.x - b_center.x + btn_hit * 2.0, btn_hit * 2.0 + 10.0 * u)))
	set_blocker(2, select_rect.grow(4.0 * u))
	set_blocker(3, start_rect.grow(4.0 * u))
	pad.queue_redraw()


func set_blocker(idx: int, rect: Rect2) -> void:
	blockers[idx].position = rect.position
	blockers[idx].size = rect.size


# --- Input -------------------------------------------------------------------

func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed:
			gamepad_active = false
			if not is_shown:
				return
			var kind := get_touch_kind(event.position)
			if kind != "":
				touches[event.index] = {"kind": kind, "pos": event.position}
				refresh_pressed()
				get_viewport().set_input_as_handled()
		elif touches.has(event.index):
			touches.erase(event.index)
			refresh_pressed()
			get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag:
		if touches.has(event.index):
			touches[event.index].pos = event.position
			refresh_pressed()
			get_viewport().set_input_as_handled()
	elif event is InputEventJoypadButton and event.pressed:
		if is_p1_device(event.device):
			gamepad_active = true
	elif event is InputEventJoypadMotion and absf(event.axis_value) > 0.6:
		if is_p1_device(event.device):
			gamepad_active = true
	elif event is InputEventKey and event.pressed and not event.echo and event.device >= 0:
		# Physical keyboard / controllers exposed as keyboards.
		gamepad_active = true


## Local co-op: the controllers of P2-P4 must not hide P1's touch controls.
func is_p1_device(device: int) -> bool:
	if Coop.mode == Coop.Mode.LOCAL:
		var p1: Dictionary = Coop.slots[0]
		return p1.source == "joy" and int(p1.device) == device
	return true


func on_joy_connection_changed(_device: int, connected: bool) -> void:
	if Coop.mode == Coop.Mode.LOCAL:
		return
	if connected:
		gamepad_active = true
	elif Input.get_connected_joypads().is_empty():
		gamepad_active = false


func get_touch_kind(pos: Vector2) -> String:
	if pos.distance_to(dpad_center) <= dpad_r * 1.5:
		return "dpad"
	if not get_buttons_at(pos).is_empty():
		return "btn"
	return ""


func get_buttons_at(pos: Vector2) -> Array:
	var result := []
	var hit := btn_r * 1.6
	# The hit circles of A and B overlap in the middle: touching there presses both.
	if pos.distance_to(a_center) <= hit:
		result.append(Btn.A)
	if pos.distance_to(b_center) <= hit:
		result.append(Btn.B)
	if select_rect.grow(4.0 * u).has_point(pos):
		result.append(Btn.SELECT)
	if start_rect.grow(4.0 * u).has_point(pos):
		result.append(Btn.START)
	return result


func get_dpad_dirs(pos: Vector2) -> Array:
	var d := pos - dpad_center
	if d.length() < dpad_r * 0.2:
		return []
	var result := []
	# Cardinal directions get wider sectors than diagonals.
	if absf(d.x) >= absf(d.y) * 0.6:
		result.append(Btn.RIGHT if d.x > 0 else Btn.LEFT)
	if absf(d.y) >= absf(d.x) * 0.6:
		result.append(Btn.DOWN if d.y > 0 else Btn.UP)
	return result


func refresh_pressed() -> void:
	var new_state := {}
	for b in Btn.values():
		new_state[b] = false
	for t in touches.values():
		var list: Array = get_dpad_dirs(t.pos) if t.kind == "dpad" else get_buttons_at(t.pos)
		for b in list:
			new_state[b] = true
	var any_new_press := false
	for b in Btn.values():
		if new_state[b] != pressed[b]:
			pressed[b] = new_state[b]
			send_actions(b, new_state[b])
			if new_state[b]:
				any_new_press = true
	if any_new_press and get_setting("haptics", 1) == 1:
		Input.vibrate_handheld(12)
	pad.queue_redraw()


func send_actions(button: int, is_pressed: bool) -> void:
	for action in ACTIONS[button]:
		send_action(action, is_pressed)


func send_action(action: StringName, is_pressed: bool) -> void:
	if not InputMap.has_action(action):
		return
	var ev := InputEventAction.new()
	ev.action = action
	ev.pressed = is_pressed
	ev.strength = 1.0 if is_pressed else 0.0
	Input.parse_input_event(ev)


## Short press + release, used by the Android back button.
func tap_action(action: StringName) -> void:
	send_action(action, true)
	await get_tree().process_frame
	await get_tree().process_frame
	send_action(action, false)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		# Back button: pause during gameplay, "back" in menus.
		var in_game := get_tree().get_first_node_in_group("Players") != null and not get_tree().paused
		tap_action(&"pause" if in_game else &"ui_back")
	elif what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_PAUSED:
		touches.clear()
		refresh_pressed()


# --- Drawing -----------------------------------------------------------------

func draw_pad() -> void:
	var font := pad.get_theme_default_font()
	var font_size := pad.get_theme_default_font_size()
	var line := maxf(1.0, roundf(u))

	# D-pad
	draw_dpad(line)

	# B / A plate
	var plate := Rect2(b_center - Vector2(btn_r + 4.0 * u, btn_r + 4.0 * u), Vector2(a_center.x - b_center.x + (btn_r + 4.0 * u) * 2.0, (btn_r + 4.0 * u) * 2.0))
	pad.draw_rect(plate, COL_PLATE)
	draw_round_button(b_center, pressed[Btn.B], line)
	draw_round_button(a_center, pressed[Btn.A], line)
	if font:
		draw_centered_text(font, font_size, "B", b_center + Vector2(0, btn_r + 4.0 * u), COL_RED)
		draw_centered_text(font, font_size, "A", a_center + Vector2(0, btn_r + 4.0 * u), COL_RED)

	# SELECT / START
	draw_pill(select_rect, pressed[Btn.SELECT], line)
	draw_pill(start_rect, pressed[Btn.START], line)
	if font:
		draw_centered_text(font, font_size, "SELECT", select_rect.get_center() - Vector2(0, select_rect.size.y + 2.0 * u + font_size), COL_RED)
		draw_centered_text(font, font_size, "START", start_rect.get_center() - Vector2(0, start_rect.size.y + 2.0 * u + font_size), COL_RED)


func draw_dpad(line: float) -> void:
	var c := dpad_center
	var horiz := Rect2(c - Vector2(dpad_r, dpad_arm), Vector2(dpad_r * 2.0, dpad_arm * 2.0))
	var vert := Rect2(c - Vector2(dpad_arm, dpad_r), Vector2(dpad_arm * 2.0, dpad_r * 2.0))
	# Outline
	pad.draw_rect(horiz.grow(line), COL_OUTLINE)
	pad.draw_rect(vert.grow(line), COL_OUTLINE)
	pad.draw_rect(horiz, COL_BODY)
	pad.draw_rect(vert, COL_BODY)
	# Pressed arms
	var arm_len := dpad_r - dpad_arm
	if pressed[Btn.LEFT]:
		pad.draw_rect(Rect2(c + Vector2(-dpad_r, -dpad_arm), Vector2(arm_len, dpad_arm * 2.0)), COL_BODY_PRESSED)
	if pressed[Btn.RIGHT]:
		pad.draw_rect(Rect2(c + Vector2(dpad_arm, -dpad_arm), Vector2(arm_len, dpad_arm * 2.0)), COL_BODY_PRESSED)
	if pressed[Btn.UP]:
		pad.draw_rect(Rect2(c + Vector2(-dpad_arm, -dpad_r), Vector2(dpad_arm * 2.0, arm_len)), COL_BODY_PRESSED)
	if pressed[Btn.DOWN]:
		pad.draw_rect(Rect2(c + Vector2(-dpad_arm, dpad_arm), Vector2(dpad_arm * 2.0, arm_len)), COL_BODY_PRESSED)
	# Centre dimple and arrows
	pad.draw_circle(c, dpad_arm * 0.55, Color("0c0c0c"), true, -1.0, false)
	var t := dpad_arm * 0.5
	var o := dpad_r - dpad_arm * 0.9
	draw_triangle(c + Vector2(0, -o), Vector2.UP, t)
	draw_triangle(c + Vector2(0, o), Vector2.DOWN, t)
	draw_triangle(c + Vector2(-o, 0), Vector2.LEFT, t)
	draw_triangle(c + Vector2(o, 0), Vector2.RIGHT, t)


func draw_triangle(tip_center: Vector2, dir: Vector2, s: float) -> void:
	var side := Vector2(-dir.y, dir.x)
	var pts := PackedVector2Array([tip_center + dir * s * 0.6, tip_center - dir * s * 0.4 + side * s * 0.6, tip_center - dir * s * 0.4 - side * s * 0.6])
	pad.draw_colored_polygon(pts, Color("6e6e6e"))


func draw_round_button(center: Vector2, is_pressed: bool, line: float) -> void:
	pad.draw_circle(center, btn_r + line, Color.BLACK, true, -1.0, false)
	pad.draw_circle(center, btn_r, COL_RED_PRESSED if is_pressed else COL_RED, true, -1.0, false)
	# Small highlight like the real concave buttons.
	if not is_pressed:
		pad.draw_circle(center + Vector2(-btn_r * 0.35, -btn_r * 0.35), btn_r * 0.22, Color(1, 1, 1, 0.35), true, -1.0, false)


func draw_pill(rect: Rect2, is_pressed: bool, line: float) -> void:
	var r := rect.size.y / 2.0
	var col := COL_BODY_PRESSED if is_pressed else COL_BODY
	for pass_idx in 2:
		var g := line if pass_idx == 0 else 0.0
		var c := COL_OUTLINE if pass_idx == 0 else col
		pad.draw_rect(Rect2(rect.position + Vector2(r, -g), Vector2(rect.size.x - r * 2.0, rect.size.y + g * 2.0)), c)
		pad.draw_circle(rect.position + Vector2(r, r), r + g, c, true, -1.0, false)
		pad.draw_circle(rect.position + Vector2(rect.size.x - r, r), r + g, c, true, -1.0, false)


func draw_centered_text(font: Font, font_size: int, text: String, top_center: Vector2, color: Color) -> void:
	var text_size := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
	var pos := Vector2(roundf(top_center.x - text_size.x / 2.0), roundf(top_center.y + font.get_ascent(font_size)))
	pad.draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)
