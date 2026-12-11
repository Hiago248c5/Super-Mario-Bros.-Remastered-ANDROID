class_name EditorSelectorScroller
extends Control

@export var selected_index := 0

var selectors: Array[Control] = []

var duped_selectors: Array[Control] = []

var expanded := false

func _ready() -> void:
	for i in get_children():
		if i is EditorTileSelector:
			selectors.append(i)
			i.get_node("Button").mouse_entered.connect(set_physics_process.bind(true))
			i.get_node("Button").mouse_exited.connect(set_physics_process.bind(false))
	_physics_process(0)
	set_physics_process(false)

func _physics_process(delta: float) -> void:
	handle_inputs()
	for i in selectors.size():
		selectors[i].visible = i == selected_index

func handle_inputs() -> void:
	var old_selected := selected_index
	if Global.multibind_action_just_pressed("scroll_up"):
		selected_index += 1
	if Global.multibind_action_just_pressed("scroll_down"):
		selected_index -= 1
	selected_index = clamp(selected_index, 0, selectors.size() - 1)
	if old_selected != selected_index:
		selectors[selected_index].get_node("Button").mouse_entered.emit.call_deferred()


# --- Android / touch -------------------------------------------------------
# Items with a "+" have variants (mushroom -> poison mushroom -> 1UP, ...).
# On PC you hover and use the mouse wheel; on a touchscreen you hold the item
# to cycle through its variants, then tap it to pick it.

const HOLD_FIRST := 0.4
const HOLD_REPEAT := 0.55

var _holding := false
var _hold_time := 0.0
var _hold_start := Vector2.ZERO
var _long_pressed := false


func _input(event: InputEvent) -> void:
	if selectors.size() < 2 or not is_visible_in_tree():
		return
	var is_press: bool = (event is InputEventScreenTouch and event.index == 0) \
		or (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT)
	if is_press:
		if event.pressed:
			var shown: Control = selectors[selected_index]
			var local = shown.make_input_local(event)
			_holding = Rect2(Vector2.ZERO, shown.size).has_point(local.position)
			_hold_time = 0.0
			_hold_start = event.position
			_long_pressed = false
		else:
			_holding = false
	elif _holding and (event is InputEventScreenDrag or event is InputEventMouseMotion):
		# The finger is scrolling the list, not holding the item.
		if event.position.distance_to(_hold_start) > 6.0:
			_holding = false


func _process(delta: float) -> void:
	if not _holding:
		return
	_hold_time += delta
	if _hold_time >= HOLD_FIRST:
		_hold_time = HOLD_FIRST - HOLD_REPEAT
		_long_pressed = true
		selected_index = (selected_index + 1) % selectors.size()
		for i in selectors.size():
			selectors[i].visible = i == selected_index
		selectors[selected_index].get_node("Button").mouse_entered.emit.call_deferred()
		if OS.has_feature("android"):
			Input.vibrate_handheld(20)


## Called by the selector's button: a release after a long press only changed
## the variant, it must not pick the item.
func consume_long_press() -> bool:
	var was := _long_pressed
	_long_pressed = false
	return was
