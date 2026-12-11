extends CanvasLayer
## Touch toolbar for the level editor on Android.
## The desktop editor relies on the keyboard (E for the items menu, right click to
## erase, Shift/Ctrl modifiers, ...). This bar exposes the same features as buttons
## and turns a single finger into whatever tool is selected.

enum Tool { DRAW, ERASE, FILL, MOVE, EDIT, PICK }

const BTN_W := 44
const BTN_H := 20
const GAP := 2

var editor: Node = null
var tool: int = Tool.DRAW

var root: GridContainer
var buttons := {}
var tool_buttons := {}
var group := ButtonGroup.new()

var pointer_down := false
var press_locked := false   # the current press started on UI or outside IDLE
var last_pointer := Vector2.ZERO
var erase_held := false
var pick_pending := false


static func is_wanted() -> bool:
	if OS.has_feature("android") or DisplayServer.is_touchscreen_available():
		return true
	# Desktop testing: follow "touch controls: always".
	var tc = Engine.get_main_loop().root.get_node_or_null("TouchControls")
	return tc != null and int(tc.get_setting("mode", 0)) == 1


func _init() -> void:
	layer = 50
	process_physics_priority = -100   # run before the editor reads the input
	process_mode = Node.PROCESS_MODE_ALWAYS


func _ready() -> void:
	editor = get_parent()
	root = GridContainer.new()
	root.columns = 2
	root.add_theme_constant_override("h_separation", GAP)
	root.add_theme_constant_override("v_separation", GAP)
	root.anchor_left = 1.0
	root.anchor_right = 1.0
	root.offset_left = -(BTN_W * 2 + GAP) - 2
	root.offset_right = -2
	root.offset_top = 2
	root.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	_add_action("menu", "ITEMS", _on_menu)
	_add_action("play", "PLAY", _on_play)
	_add_tool(Tool.DRAW, "DRAW")
	_add_tool(Tool.ERASE, "ERASE")
	_add_tool(Tool.FILL, "FILL")
	_add_tool(Tool.MOVE, "MOVE")
	_add_tool(Tool.EDIT, "EDIT")
	_add_tool(Tool.PICK, "PICK")
	_add_action("undo", "UNDO", func(): editor.undo())
	_add_action("redo", "REDO", func(): editor.redo())
	_add_action("layer", "LAYER", _on_layer)
	tool_buttons[Tool.DRAW].button_pressed = true

	# "Press E for the items menu" makes no sense on a phone.
	var info = editor.get_node_or_null("Info/Label")
	if info:
		info.hide()


func _make_button(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(BTN_W, BTN_H)
	b.focus_mode = Control.FOCUS_NONE
	b.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	for st in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
		var sb = b.get_theme_stylebox(st)
		if sb:
			sb = sb.duplicate()
			sb.content_margin_left = 2
			sb.content_margin_right = 2
			sb.content_margin_top = 2
			sb.content_margin_bottom = 2
			b.add_theme_stylebox_override(st, sb)
	root.add_child(b)
	return b


func _add_action(id: String, text: String, cb: Callable) -> void:
	var b := _make_button(text)
	b.pressed.connect(cb)
	buttons[id] = b


func _add_tool(t: int, text: String) -> void:
	var b := _make_button(text)
	b.toggle_mode = true
	b.button_group = group
	b.toggled.connect(func(on: bool):
		if on:
			_set_tool(t))
	buttons["tool_%d" % t] = b
	tool_buttons[t] = b


func _set_tool(t: int) -> void:
	tool = t
	_release_held()


func _state() -> int:
	return int(editor.current_state)


func _is(state_name: String) -> bool:
	return _state() == int(editor.EditorState[state_name])


# --- buttons -----------------------------------------------------------------

func _on_menu() -> void:
	if _is("IDLE"):
		editor.open_tile_menu()
	elif _is("TILE_MENU"):
		editor.close_tile_menu()
	elif _is("MODIFYING_TILE"):
		# Properties panel (EDIT tool): there is no E / Esc key on a phone.
		var m = editor.get_node("%TileModifierMenu")
		if m.active and m.can_exit:
			m.close()
	elif _is("SELECTING_TILE_SCENE"):
		editor.close_tile_menu()
		editor.current_state = editor.EditorState.MODIFYING_TILE
		Input.flush_buffered_events()
		editor.get_node("%TileModifierMenu").can_exit = true


func _on_play() -> void:
	if Global.current_game_mode != Global.GameMode.LEVEL_EDITOR:
		return
	if _is("PLAYTESTING"):
		editor.stop_testing()
	elif _is("IDLE"):
		_release_held()
		editor.play_level()


func _on_layer() -> void:
	var count: int = editor.entity_layer_nodes.size()
	if count > 0:
		editor.current_layer = (editor.current_layer + 1) % count


# --- per frame -----------------------------------------------------------------

func _input(event: InputEvent) -> void:
	if (event is InputEventScreenTouch and event.index == 0) \
			or (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT):
		if event.pressed and not pointer_down:
			pointer_down = true
			last_pointer = event.position
			press_locked = _over_ui(event.position) or not _is("IDLE")
		elif not event.pressed and pointer_down:
			pointer_down = false
			press_locked = false


func _physics_process(_delta: float) -> void:
	if not is_instance_valid(editor):
		return
	_update_visibility()

	var idle := _is("IDLE")
	var mouse := get_viewport().get_mouse_position()

	# Taps on our bar (or the editor's own panels) must never paint the level.
	if pointer_down and press_locked:
		editor.cursor_in_toolbar = true
		editor.can_place = false
	elif idle or _is("CONNECTING"):
		editor.cursor_in_toolbar = _over_ui(mouse)

	if not idle or not root.visible:
		_release_held()
		return

	# Modifier keys that the selected tool keeps "held".
	_hold("editor_select", tool == Tool.FILL)
	_hold("editor_inspect", tool == Tool.EDIT)

	if pick_pending:
		# The editor updated cursor_tile_position for the touched spot last frame.
		pick_pending = false
		editor.pick_tile(editor.cursor_tile_position)
		tool_buttons[Tool.DRAW].button_pressed = true

	var active := pointer_down and not press_locked
	match tool:
		Tool.ERASE:
			if active:
				Input.action_release("mb_left")
				if not erase_held:
					Input.action_press("mb_right")
					erase_held = true
			elif erase_held:
				Input.action_release("mb_right")
				erase_held = false
		Tool.MOVE:
			if active:
				Input.action_release("mb_left")
				var cam: Camera2D = editor.get_node("%Camera")
				cam.global_position -= (mouse - last_pointer) / cam.zoom
		Tool.PICK:
			if active:
				Input.action_release("mb_left")
				press_locked = true
				pick_pending = true
	last_pointer = mouse


func _hold(action: StringName, on: bool) -> void:
	if on and not Input.is_action_pressed(action):
		Input.action_press(action)
	elif not on and Input.is_action_pressed(action) and _held_by_us.has(action):
		Input.action_release(action)
	if on:
		_held_by_us[action] = true
	else:
		_held_by_us.erase(action)

var _held_by_us := {}


func _release_held() -> void:
	for a in _held_by_us.keys():
		Input.action_release(a)
	_held_by_us.clear()
	if erase_held:
		Input.action_release("mb_right")
		erase_held = false


func _update_visibility() -> void:
	var playtesting := _is("PLAYTESTING")
	var menu_state := _is("TILE_MENU") or _is("SELECTING_TILE_SCENE") or _is("MODIFYING_TILE")
	var full := _is("IDLE") or _is("CONNECTING")
	root.visible = full or playtesting or menu_state
	for id in buttons:
		var b: Button = buttons[id]
		if playtesting:
			b.visible = id == "play"
		elif menu_state:
			b.visible = id == "menu"
		else:
			b.visible = true
	buttons["play"].text = "STOP" if playtesting else "PLAY"
	# Keep STOP below the game HUD while playtesting.
	root.offset_top = 30 if playtesting else 2
	buttons["menu"].text = "CLOSE" if menu_state else "ITEMS"


func _over_ui(p: Vector2) -> bool:
	if root.visible:
		for b in root.get_children():
			if b is Control and b.visible and b.get_global_rect().grow(1).has_point(p):
				return true
	for path in ["CanvasLayer/Tools"]:
		var c = editor.get_node_or_null(path)
		if c is Control and c.is_visible_in_tree() and c.get_global_rect().has_point(p):
			return true
	return false


func _exit_tree() -> void:
	_release_held()
