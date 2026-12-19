class_name GameBananaAPI
extends Node
## Minimal client for GameBanana's public apiv11, scoped to Super Mario Bros.
## Remastered (game id 22798). Used by the in-app mod browser to list, search
## and download resource packs and custom characters without leaving the game.
##
## The game-scoped "Subfeed" is the only endpoint that reliably returns mods for
## one game, and it only paginates by date. Category filtering and search are
## therefore done on the client from the paged feed (see OnlineMods.gd); every
## record already carries its category name and submitter.

const GAME_ID = 22798
const DEFAULT_BASE = "https://gamebanana.com/apiv11"
const PER_PAGE = 15   # the Subfeed's fixed page size
const USER_AGENT = "SMB1R-Android-ModBrowser/1.0"

## Display name -> the _aRootCategory._sName used on GameBanana.
const CATEGORY_NAMES = {
	"RESOURCE PACKS": "Resources",
	"CUSTOM CHARACTERS": "Custom Characters",
	"CUSTOM LEVELS": "Custom Levels",
}


static func base_url() -> String:
	# A test/dev override; never set on a real device.
	var override = OS.get_environment("SMB1R_GB_BASE")
	return override if override != "" else DEFAULT_BASE


func _make_request() -> HTTPRequest:
	var http = HTTPRequest.new()
	http.use_threads = true
	http.timeout = 20.0
	add_child(http)
	return http


## GET a JSON url. cb(ok: bool, data: Variant).
func request_json(url: String, cb: Callable) -> void:
	var http = _make_request()
	http.request_completed.connect(func(result, code, _headers, body):
		var ok = result == HTTPRequest.RESULT_SUCCESS and code == 200
		var data = null
		if ok:
			data = JSON.parse_string(body.get_string_from_utf8())
			ok = data != null
		http.queue_free()
		cb.call(ok, data))
	var err = http.request(url, ["User-Agent: " + USER_AGENT, "Accept: application/json"], HTTPClient.METHOD_GET)
	if err != OK:
		http.queue_free()
		cb.call(false, null)


## Fetch one page of the game's feed. cb(ok, Array[Dictionary of normalized records]).
func get_feed_page(page: int, cb: Callable) -> void:
	var url = "%s/Game/%d/Subfeed?_nPage=%d&_sSort=new" % [base_url(), GAME_ID, page]
	request_json(url, func(ok, data):
		if not ok or typeof(data) != TYPE_DICTIONARY:
			cb.call(false, [])
			return
		var records: Array = data.get("_aRecords", [])
		var out: Array = []
		for r in records:
			if typeof(r) == TYPE_DICTIONARY:
				out.append(_normalize(r))
		var meta: Dictionary = data.get("_aMetadata", {})
		var complete = bool(meta.get("_bIsComplete", true))
		cb.call(true, {"records": out, "complete": complete}))


## Turn a raw GameBanana record into the compact form the UI needs.
func _normalize(r: Dictionary) -> Dictionary:
	var cat = ""
	var root = r.get("_aRootCategory", null)
	if typeof(root) == TYPE_DICTIONARY:
		cat = str(root.get("_sName", ""))
	var author = ""
	var sub = r.get("_aSubmitter", null)
	if typeof(sub) == TYPE_DICTIONARY:
		author = str(sub.get("_sName", ""))
	return {
		"id": int(r.get("_idRow", 0)),
		"model": str(r.get("_sModelName", "")),
		"name": str(r.get("_sName", "")),
		"category": cat,
		"author": author,
		"has_files": bool(r.get("_bHasFiles", false)),
		"thumb": _thumb_url(r),
		"likes": int(r.get("_nLikeCount", 0)),
		"views": int(r.get("_nViewCount", 0)),
	}


func _thumb_url(r: Dictionary) -> String:
	var media = r.get("_aPreviewMedia", null)
	if typeof(media) != TYPE_DICTIONARY:
		return ""
	var images = media.get("_aImages", null)
	if typeof(images) != TYPE_ARRAY or images.is_empty():
		return ""
	var img = images[0]
	if typeof(img) != TYPE_DICTIONARY:
		return ""
	var base = str(img.get("_sBaseUrl", ""))
	if base == "":
		return ""
	# Prefer a small thumbnail variant; fall back to the full file.
	var file = ""
	for key in ["_sFile220", "_sFile100", "_sFile530", "_sFile"]:
		if img.has(key) and str(img[key]) != "":
			file = str(img[key])
			break
	if file == "":
		return ""
	return base + "/" + file


## Fetch an image url into an ImageTexture. cb(ok, Texture2D).
func get_image(url: String, cb: Callable) -> void:
	if url == "":
		cb.call(false, null)
		return
	var http = _make_request()
	http.request_completed.connect(func(result, code, _headers, body):
		http.queue_free()
		if result != HTTPRequest.RESULT_SUCCESS or code != 200:
			cb.call(false, null)
			return
		var img = Image.new()
		var err = img.load_png_from_buffer(body)
		if err != OK:
			err = img.load_jpg_from_buffer(body)
		if err != OK:
			err = img.load_webp_from_buffer(body)
		if err != OK:
			cb.call(false, null)
			return
		cb.call(true, ImageTexture.create_from_image(img)))
	var err = http.request(url, ["User-Agent: " + USER_AGENT], HTTPClient.METHOD_GET)
	if err != OK:
		http.queue_free()
		cb.call(false, null)


## Look up a mod's downloadable files. cb(ok, Array of {id, file, size, url, md5}).
func get_download_files(mod_id: int, cb: Callable) -> void:
	var url = "%s/Mod/%d/DownloadPage" % [base_url(), mod_id]
	request_json(url, func(ok, data):
		if not ok or typeof(data) != TYPE_DICTIONARY:
			cb.call(false, [])
			return
		var files: Array = data.get("_aFiles", [])
		var out: Array = []
		for f in files:
			if typeof(f) != TYPE_DICTIONARY:
				continue
			out.append({
				"id": int(f.get("_idRow", 0)),
				"file": str(f.get("_sFile", "")),
				"size": int(f.get("_nFilesize", 0)),
				"url": str(f.get("_sDownloadUrl", "")),
				"md5": str(f.get("_sMd5Checksum", "")),
			})
		cb.call(true, out))


## Download a file to dest_path (follows redirects). cb(ok). progress optional.
func download_to(url: String, dest_path: String, cb: Callable) -> HTTPRequest:
	var http = _make_request()
	http.download_file = dest_path
	http.max_redirects = 8
	http.request_completed.connect(func(result, code, _headers, _body):
		http.queue_free()
		cb.call(result == HTTPRequest.RESULT_SUCCESS and (code == 200 or code == 0)))
	var err = http.request(url, ["User-Agent: " + USER_AGENT], HTTPClient.METHOD_GET)
	if err != OK:
		http.queue_free()
		cb.call(false)
		return null
	return http
