extends Node2D
## Co-op: "P1".."P4" tag drawn above each player in their colour.

var label: Label


func _ready() -> void:
	z_index = 30
	label = Label.new()
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.size = Vector2(24, 10)
	label.position = Vector2(-12, 0)
	label.add_theme_color_override("font_shadow_color", Color.BLACK)
	label.add_theme_constant_override("shadow_offset_x", 1)
	label.add_theme_constant_override("shadow_offset_y", 1)
	add_child(label)


func _process(_delta: float) -> void:
	var player := get_parent() as Player
	if player == null:
		return
	visible = Coop.in_play() and player.visible and not player.get_meta("coop_hidden", false)
	label.text = "P%d" % (player.player_id + 1)
	label.modulate = Coop.colour(player.player_id)
	var height := 26.0 if player.power_state == null or player.power_state.state_name == "Small" else 42.0
	if Coop.is_bubbled(player):
		height = 36.0
	position = Vector2(0, -height - 10.0)
	rotation = -player.rotation
