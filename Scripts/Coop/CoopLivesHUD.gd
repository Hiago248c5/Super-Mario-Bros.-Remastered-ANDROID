extends Control
## Co-op: lives of every player, for both the classic and the modern HUD.
## Classic: a row of "P1*03" counters under the main HUD line.
## Modern: one character icon + "*03" per player, where the life counter was.

var hud: Node = null
var classic_row: HBoxContainer
var classic_labels: Array[Label] = []
var modern_box: VBoxContainer
var modern_rows: Array = []
var shown_characters := [-1, -1, -1, -1]
## Same list as GameHUD.character_icons (not referenced directly to avoid a cyclic load).
const CHARACTER_ICONS := ["res://Assets/Sprites/Players/Mario/LifeIcon.json", "res://Assets/Sprites/Players/Luigi/LifeIcon.json", "res://Assets/Sprites/Players/Toad/LifeIcon.json", "res://Assets/Sprites/Players/Toadette/LifeIcon.json"]


func _ready() -> void:
	hud = get_parent()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	classic_row = HBoxContainer.new()
	classic_row.alignment = BoxContainer.ALIGNMENT_CENTER
	classic_row.add_theme_constant_override("separation", 12)
	# Full width row, centred, under the "MARIO / WORLD / TIME" lines.
	classic_row.anchor_left = 0.0
	classic_row.anchor_right = 1.0
	classic_row.offset_left = 0.0
	classic_row.offset_right = 0.0
	classic_row.offset_top = 34.0
	classic_row.offset_bottom = 44.0
	classic_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(classic_row)
	for i in Coop.MAX_PLAYERS:
		var label := make_label()
		classic_row.add_child(label)
		classic_labels.append(label)

	modern_box = VBoxContainer.new()
	modern_box.add_theme_constant_override("separation", -2)
	modern_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var top_left: Node = hud.get_node_or_null("ModernHUD/TopLeft")
	if top_left:
		top_left.add_child(modern_box)
		modern_box.position = Vector2(20, 44)
	else:
		add_child(modern_box)
	for i in Coop.MAX_PLAYERS:
		modern_rows.append(make_modern_row())


func make_label() -> Label:
	var label := Label.new()
	label.add_theme_color_override("font_shadow_color", Color.BLACK)
	label.add_theme_constant_override("shadow_offset_x", 1)
	label.add_theme_constant_override("shadow_offset_y", 1)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


func make_modern_row() -> Dictionary:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 0)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	modern_box.add_child(row)
	var icon: TextureRect = null
	var template: Node = hud.get_node_or_null("%CharacterIcon")
	if template:
		icon = template.duplicate()
		icon.unique_name_in_owner = false
		icon.visible = true
		row.add_child(icon)
	var tag := make_label()
	row.add_child(tag)
	var count := make_label()
	row.add_child(count)
	return {"row": row, "icon": icon, "tag": tag, "count": count}


func lives_text(slot: int) -> String:
	if Coop.infinite_lives():
		return "*∞"
	return "*" + str(Coop.get_lives(slot)).pad_zeros(2)


func _process(_delta: float) -> void:
	var playing: bool = Coop.in_play() and Global.current_game_mode != Global.GameMode.CUSTOM_LEVEL
	var modern: bool = Settings.file.visuals.modern_hud
	classic_row.visible = playing and not modern
	modern_box.visible = playing and modern
	if not playing:
		return
	for i in Coop.MAX_PLAYERS:
		var active: bool = Coop.slots[i].active
		var p: Player = Coop.get_player(i)
		var dimmed := p == null or not Coop.is_player_active(p)
		var alpha := 0.5 if dimmed else 1.0
		var col: Color = Coop.colour(i)
		# Classic
		var label: Label = classic_labels[i]
		label.visible = active
		label.text = "P%d%s" % [i + 1, lives_text(i)]
		label.modulate = Color(col.r, col.g, col.b, alpha)
		# Modern
		var row: Dictionary = modern_rows[i]
		row.row.visible = active
		row.row.modulate.a = alpha
		row.tag.text = "P%d" % (i + 1)
		row.tag.modulate = col
		row.count.text = lives_text(i)
		var icon: TextureRect = row.icon
		if icon:
			var character := int(Global.player_characters[i])
			if shown_characters[i] != character:
				shown_characters[i] = character
				var setter: Node = icon.get_node_or_null("ResourceSetterNew")
				if setter and character >= 0 and character < CHARACTER_ICONS.size():
					setter.json_path = CHARACTER_ICONS[character]
			var shadow: TextureRect = icon.get_node_or_null("Shadow")
			if shadow:
				shadow.texture = icon.texture
