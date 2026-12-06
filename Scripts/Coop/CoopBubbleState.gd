extends PlayerState
## Co-op: the player floats inside a bubble towards the nearest living player.
## Touching that player, or pressing jump next to them, pops the bubble.

const FLOAT_SPEED := 70.0
const POP_TOUCH_DISTANCE := 18.0
const POP_PRESS_DISTANCE := 56.0
const MIN_BUBBLE_TIME := 1.0
const BUBBLE_RADIUS := 13.0

var saved_layer := 0
var saved_mask := 0
var time_in_bubble := 0.0
var bob_time := 0.0
var bubble: Node2D = null


func _ready() -> void:
	# Added at runtime, so "owner" (used by PlayerState) isn't set.
	player = get_parent().get_parent()


func enter(msg := {}) -> void:
	time_in_bubble = 0.0
	player.set_physics_process(false)
	player.stop_all_timers()
	player.velocity = Vector2.ZERO
	player.is_dead = false
	player.has_star = false
	saved_layer = player.collision_layer
	saved_mask = player.collision_mask
	player.collision_layer = 0
	player.collision_mask = 0
	player.get_node("Hitbox/Shape").set_deferred("disabled", true)
	player.can_hurt = false
	player.z_index = 20
	player.show()
	player.sprite.show()
	if msg.get("pit", false) or not is_on_screen(player.global_position):
		var cam := player.get_viewport().get_camera_2d()
		if cam:
			player.global_position = cam.get_screen_center_position() + Vector2(0, -40)
	player.reset_physics_interpolation()
	AudioManager.play_sfx("damage", player.global_position)
	bubble = Node2D.new()
	bubble.name = "CoopBubbleVisual"
	bubble.z_index = 1
	var visual := bubble
	visual.draw.connect(func(): draw_bubble(visual))
	player.add_child(bubble)


func exit() -> void:
	player.remove_meta("coop_bubble")
	player.collision_layer = saved_layer
	player.collision_mask = saved_mask
	player.get_node("Hitbox/Shape").set_deferred("disabled", false)
	player.can_hurt = true
	player.z_index = 0
	player.set_physics_process(true)
	if is_instance_valid(bubble):
		bubble.queue_free()
	bubble = null


func physics_update(delta: float) -> void:
	time_in_bubble += delta
	bob_time += delta
	var target_player: Player = Coop.nearest_active_player(player)
	var target := player.global_position
	if target_player != null:
		target = target_player.global_position + Vector2(0, -28)
	else:
		var cam := player.get_viewport().get_camera_2d()
		if cam:
			target = cam.get_screen_center_position()
	var offset := Vector2(0, sin(bob_time * 3.0) * 6.0)
	player.global_position = player.global_position.move_toward(target + offset, FLOAT_SPEED * delta)
	player.play_animation("Idle")
	if is_instance_valid(bubble):
		bubble.queue_redraw()
	if target_player == null or time_in_bubble < MIN_BUBBLE_TIME:
		return
	if not Coop.is_local_player(player):
		return
	var dist := player.global_position.distance_to(target_player.global_position + Vector2(0, -8))
	if dist <= POP_TOUCH_DISTANCE or (dist <= POP_PRESS_DISTANCE and Global.player_action_just_pressed("jump", player.player_id)):
		Coop.pop_bubble(player)


func is_on_screen(pos: Vector2) -> bool:
	var cam := player.get_viewport().get_camera_2d()
	if cam == null:
		return true
	var half := player.get_viewport_rect().size / 2.0
	var c := cam.get_screen_center_position()
	return absf(pos.x - c.x) < half.x and absf(pos.y - c.y) < half.y


func draw_bubble(visual: Node2D) -> void:
	if not is_instance_valid(visual) or not visual.is_inside_tree():
		return
	var centre := Vector2(0, -8)
	var r := BUBBLE_RADIUS + sin(bob_time * 6.0) * 0.6
	var tint: Color = Coop.colour(player.player_id)
	visual.draw_circle(centre, r, Color(tint.r, tint.g, tint.b, 0.22))
	visual.draw_arc(centre, r, 0, TAU, 32, Color(1, 1, 1, 0.85), 1.0)
	visual.draw_arc(centre, r - 1.0, deg_to_rad(200), deg_to_rad(250), 6, Color(1, 1, 1, 0.9), 1.5)
	visual.draw_circle(centre + Vector2(-r * 0.45, -r * 0.5), 1.5, Color(1, 1, 1, 0.9))
