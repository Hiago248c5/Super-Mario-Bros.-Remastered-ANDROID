extends RefCounted
## Update check for the Android port.
## Instead of the original game's version file, the title screen checks the
## releases of the Android repository. The newest release of the same edition
## (normal or co-op) is compared with RELEASE_TAG.
##
## When publishing a new APK, set RELEASE_TAG to the tag of the new GitHub
## release (the co-op edition uses a tag that contains "coop").

const RELEASE_TAG := "v1-coop-updatechecker"
const COOP := true

const REPO := "Hiago248c5/Super-Mario-Bros.-Remastered-ANDROID"
const RELEASES_API := "https://api.github.com/repos/" + REPO + "/releases?per_page=50"
const RELEASES_PAGE := "https://github.com/" + REPO + "/releases"

enum State { CHECKING = -1, LATEST = 1, OUTDATED = 2, ERROR = 3 }


## Returns a State from the GitHub API answer.
static func evaluate(response_code: int, body: PackedByteArray) -> int:
	if response_code != 200:
		return State.ERROR
	var data = JSON.parse_string(body.get_string_from_utf8())
	if not data is Array:
		return State.ERROR
	var newest := ""
	var own_published := false
	# The API lists releases from newest to oldest.
	for r in data:
		if not r is Dictionary or r.get("draft", false):
			continue
		var tag := str(r.get("tag_name", "")).strip_edges().to_lower()
		if tag == "" or tag.contains("coop") != COOP:
			continue
		if newest == "":
			newest = tag
		if tag == RELEASE_TAG.to_lower():
			own_published = true
	# No release of this edition yet, or this build is newer than anything
	# published (its release does not exist yet): nothing to update to.
	if newest == "" or not own_published or newest == RELEASE_TAG.to_lower():
		return State.LATEST
	return State.OUTDATED
