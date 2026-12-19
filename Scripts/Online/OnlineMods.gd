extends Control
## In-app browser for Super Mario Bros. Remastered mods on GameBanana.
## Lists resource packs and custom characters, lets the player search and filter,
## and downloads + installs them straight into the game's folders.
##
## GameBanana's game feed only paginates by date, so the category filter and the
## search both run on the client over the pages that have been fetched. Browsing
## loads more pages as you scroll; searching pulls up to SEARCH_PAGE_CAP pages.

const TITLE_SCREEN = "res://Scenes/Levels/TitleScreen.tscn"
const GB_API = preload("res://Scripts/Online/GameBananaAPI.gd")
const MOD_INSTALLER = preload("res://Scripts/Online/ModInstaller.gd")
const PAGE_CAP = 25          # safety cap for browse/category auto-loading
const SEARCH_PAGE_CAP = 20   # how deep a search reads (newest ~300 mods)
const DISPLAY_STEP = 12      # cards added per "load more"

var api

var feed: Array = []          # all normalized records fetched so far
var seen_ids = {}            # dedup
var next_page = 1
var feed_complete = false
var loading = false
var pages_loaded = 0

var category = ""            # "" = all, else a GameBanana root-category name
var query = ""
var display_count = DISPLAY_STEP
var want_pages = 1           # how many pages we currently intend to have

var thumb_cache = {}         # url -> Texture2D

# UI nodes
var list: VBoxContainer
var status: Label
var scroll: ScrollContainer
var search_edit: LineEdit
var cat_buttons = {}


func _ready() -> void:
	Global.touch_pointer_menu = true
	api = GB_API.new()
	add_child(api)
	_build_ui()
	_reset_and_load()


# ---------------------------------------------------------------- UI building

func _build_ui() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var bg = ColorRect.new()
	bg.color = Color(0.04, 0.05, 0.10)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var root = VBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", 2)
	add_child(root)

	# --- header: title + back ---
	var header = HBoxContainer.new()
	header.add_theme_constant_override("separation", 4)
	root.add_child(header)
	var title = Label.new()
	title.text = "ONLINE MODS"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_size_override("font_size", 16)
	header.add_child(title)
	var back = _mk_button("BACK", header)
	back.pressed.connect(_go_back)

	# --- category row ---
	var cats = HBoxContainer.new()
	cats.add_theme_constant_override("separation", 2)
	root.add_child(cats)
	_mk_cat(cats, "ALL", "")
	_mk_cat(cats, "PACKS", "Resources")
	_mk_cat(cats, "CHARS", "Custom Characters")
	_mk_cat(cats, "LEVELS", "Custom Levels")

	# --- search row ---
	var srow = HBoxContainer.new()
	srow.add_theme_constant_override("separation", 2)
	root.add_child(srow)
	search_edit = LineEdit.new()
	search_edit.placeholder_text = "SEARCH..."
	search_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	search_edit.clear_button_enabled = true
	search_edit.text_submitted.connect(func(_t): _do_search())
	srow.add_child(search_edit)
	_mk_button("GO", srow).pressed.connect(_do_search)

	status = Label.new()
	status.add_theme_font_size_override("font_size", 8)
	status.modulate = Color(0.8, 0.85, 1.0)
	root.add_child(status)

	# --- scrolling list ---
	scroll = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root.add_child(scroll)
	list = VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 2)
	scroll.add_child(list)
	scroll.get_v_scroll_bar().value_changed.connect(_on_scroll)


func _mk_button(text: String, parent: Node) -> Button:
	var b = Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	parent.add_child(b)
	return b


func _mk_cat(parent: Node, label: String, cat: String) -> void:
	var b = _mk_button(label, parent)
	b.toggle_mode = true
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.button_pressed = (cat == category)
	b.pressed.connect(func(): _set_category(cat))
	cat_buttons[cat] = b


# ---------------------------------------------------------------- loading

func _reset_and_load() -> void:
	feed.clear()
	seen_ids.clear()
	next_page = 1
	pages_loaded = 0
	feed_complete = false
	display_count = DISPLAY_STEP
	want_pages = 1
	_rebuild()
	_pump()


## Fetch pages until we have `want_pages` (or hit the cap / end), then rebuild.
func _pump() -> void:
	if loading or feed_complete:
		return
	if pages_loaded >= want_pages:
		return
	var cap = SEARCH_PAGE_CAP if query != "" else PAGE_CAP
	if pages_loaded >= cap:
		return
	loading = true
	_update_status()
	api.get_feed_page(next_page, func(ok, result):
		loading = false
		if ok:
			for rec in result.get("records", []):
				if not seen_ids.has(rec.id):
					seen_ids[rec.id] = true
					feed.append(rec)
			next_page += 1
			pages_loaded += 1
			feed_complete = result.get("complete", false)
		else:
			# Network error: stop trying this round, let the user retry.
			feed_complete = feed_complete
		_rebuild()
		# Keep going if we still want more and still can.
		if not feed_complete and pages_loaded < want_pages:
			_pump()
		else:
			_update_status())


func _do_search() -> void:
	query = search_edit.text.strip_edges()
	display_count = DISPLAY_STEP
	want_pages = SEARCH_PAGE_CAP if query != "" else max(1, pages_loaded)
	_rebuild()
	_pump()


func _set_category(cat: String) -> void:
	category = cat
	for c in cat_buttons:
		cat_buttons[c].button_pressed = (c == cat)
	display_count = DISPLAY_STEP
	# A specific category is sparse in the feed, so read a few pages ahead.
	want_pages = max(want_pages, 4 if cat != "" else 1)
	_rebuild()
	_pump()


func _on_scroll(value: float) -> void:
	var bar = scroll.get_v_scroll_bar()
	if value >= bar.max_value - scroll.size.y - 8:
		# Near the bottom: show more, and fetch another page if needed.
		var matches = _filtered().size()
		if display_count < matches:
			display_count += DISPLAY_STEP
			_rebuild()
		elif not feed_complete:
			want_pages = pages_loaded + 1
			_pump()


# ---------------------------------------------------------------- filtering

func _filtered() -> Array:
	var q = query.to_lower()
	var out: Array = []
	for rec in feed:
		if rec.model != "Mod" or not rec.has_files:
			continue
		if category != "" and rec.category != category:
			continue
		if q != "" and not (rec.name.to_lower().contains(q) or rec.author.to_lower().contains(q)):
			continue
		out.append(rec)
	return out


func _rebuild() -> void:
	for c in list.get_children():
		c.queue_free()
	var matches = _filtered()
	var shown = min(display_count, matches.size())
	for i in shown:
		list.add_child(_make_card(matches[i]))
	if matches.size() > shown:
		var more = _mk_button("LOAD MORE", list)
		more.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		more.pressed.connect(func():
			display_count += DISPLAY_STEP
			_rebuild())
	_update_status()


func _update_status() -> void:
	if status == null:
		return
	var matches = _filtered().size()
	if loading:
		status.text = "LOADING... (%d MODS)" % feed.size()
	elif feed.is_empty():
		status.text = "COULD NOT REACH GAMEBANANA - CHECK YOUR CONNECTION"
	elif matches == 0:
		if query != "":
			status.text = "NO MATCHES IN THE NEWEST %d MODS" % feed.size()
		else:
			status.text = "NOTHING HERE YET"
	else:
		var scope = " (NEWEST %d)" % feed.size() if (query != "" or category != "") else ""
		status.text = "%d MODS%s" % [matches, scope]


# ---------------------------------------------------------------- cards

func _make_card(rec: Dictionary) -> Control:
	var card = PanelContainer.new()
	var row = HBoxContainer.new()
	row.add_theme_constant_override("separation", 3)
	card.add_child(row)

	# thumbnail
	var thumb = TextureRect.new()
	thumb.custom_minimum_size = Vector2(48, 36)
	thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	var ph = ColorRect.new()
	ph.color = Color(0.12, 0.14, 0.22)
	ph.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	thumb.add_child(ph)
	row.add_child(thumb)
	_load_thumb(rec.thumb, thumb, ph)

	# text
	var info = VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(info)
	var name_lbl = Label.new()
	name_lbl.text = rec.name.to_upper()
	name_lbl.clip_text = true
	name_lbl.add_theme_font_size_override("font_size", 8)
	info.add_child(name_lbl)
	var meta = Label.new()
	meta.text = "%s - %s" % [rec.category.to_upper(), rec.author.to_upper()]
	meta.clip_text = true
	meta.add_theme_font_size_override("font_size", 8)
	meta.modulate = Color(0.7, 0.75, 0.9)
	info.add_child(meta)

	# action
	var action = VBoxContainer.new()
	row.add_child(action)
	var dl = _mk_button("GET", action)
	var st = Label.new()
	st.add_theme_font_size_override("font_size", 8)
	st.custom_minimum_size = Vector2(44, 0)
	st.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	action.add_child(st)
	dl.pressed.connect(func(): _download(rec, dl, st))

	return card


func _load_thumb(url: String, rect: TextureRect, ph: ColorRect) -> void:
	if url == "":
		return
	if thumb_cache.has(url):
		rect.texture = thumb_cache[url]
		ph.hide()
		return
	api.get_image(url, func(ok, tex):
		if ok and is_instance_valid(rect):
			thumb_cache[url] = tex
			rect.texture = tex
			if is_instance_valid(ph):
				ph.hide())


# ---------------------------------------------------------------- download

func _download(rec: Dictionary, button: Button, st: Label) -> void:
	button.disabled = true
	st.text = "..."
	api.get_download_files(rec.id, func(ok, files):
		if not ok or files.is_empty():
			st.text = "FAILED"
			button.disabled = false
			return
		var file = _pick_file(files)
		if file.url == "":
			st.text = "FAILED"
			button.disabled = false
			return
		if not str(file.file).to_lower().ends_with(".zip"):
			# Godot can only unpack zips; send the rest to the browser.
			st.text = "USE SITE"
			button.disabled = false
			return
		var tmp = "user://gb_download.zip"
		api.download_to(file.url, tmp, func(dok):
			if not dok:
				st.text = "FAILED"
				button.disabled = false
				return
			var abs = ProjectSettings.globalize_path(tmp)
			var res = MOD_INSTALLER.install(abs, rec.category, rec.name)
			DirAccess.remove_absolute(abs)
			if res.ok:
				st.text = "INSTALLED"
				Global.online_mod_installed = true
			else:
				st.text = "BAD ZIP" if res.reason == "not_zip" else "FAILED"
				button.disabled = false))


func _pick_file(files: Array) -> Dictionary:
	for f in files:
		if str(f.file).to_lower().ends_with(".zip"):
			return f
	return files[0]


# ---------------------------------------------------------------- input

func _process(_delta: float) -> void:
	if Global.multibind_action_just_pressed("ui_back") and not search_edit.has_focus():
		_go_back()


func _go_back() -> void:
	Global.touch_pointer_menu = false
	Global.transition_to_scene(TITLE_SCREEN)


func _exit_tree() -> void:
	Global.touch_pointer_menu = false
