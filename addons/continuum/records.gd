class_name ContinuumRecords
extends RefCounted
## Static helpers that work without enabling the plugin (no autoload needed): build a record, make
## other people's text safe to show. The Continuum autoload calls these too.

const SCHEMA := "continuum.content/0"


## Build a record envelope around your game's own body. `parent` is what it was made from
## (`walrus:<blobId>`, `sui:0x…`, `game/kind:id`), or "" for an original (written as null, as the
## spec requires). `author` is a pseudonymous handle, never a raw player ID. `license`: an SPDX id
## such as "CC-BY-4.0" (others may reuse it with credit), or "" to leave it out (others must ask).
## `supersedes`: the ref of the version this one replaces, or "". `credit` (draft 0011): who or what else
## to credit, e.g. [{"name": "Ana", "role": "made the model", "game": "kit-mmo"}] for something exported from a kit.
static func make_record(game: String, kind: String, id: String, name: String, author: String, body, parent := "", license := "", supersedes := "", credit: Array = []) -> Dictionary:
	var origin := {"author": author, "parent": null if parent == "" else parent}
	if not credit.is_empty():
		origin["credit"] = credit
	if supersedes != "":
		origin["supersedes"] = supersedes
	origin["game"] = game
	var rec := {
		"schema": SCHEMA, "game": game, "kind": kind, "id": id, "name": name,
		"origin": origin, "published": Time.get_datetime_string_from_system(true) + "Z",
	}
	if license != "":
		rec["license"] = license
	rec["body"] = body
	return rec


## Player-written text, made safe to show: control characters removed, BBCode brackets
## escaped, length capped. Use it for names, blurbs and tips from other people's records.
## bbcode: escape "[" for RichTextLabel (default). For a plain Label or Label3D pass false: nothing to escape there.
static func safe_text(s, max_len := 80, bbcode := true) -> String:
	var t := String(s) if s != null else ""
	var clean := ""
	for c in t:
		if c.unicode_at(0) >= 32:
			clean += c
	clean = (clean.replace("[", "[lb]") if bbcode else clean).strip_edges()
	if clean.length() > max_len:
		clean = clean.substr(0, max_len - 1) + "…"
	return clean


## Write a feed (continuum.feed/0) for a folder of your records: every continuum.content/0 .json file under it,
## by relative path, with the sha256 of its bytes. Host the folder anywhere (https), then register the feed's URL
## once in the catalog (docs/catalog.md#get-listed). Returns {ok, path, records, skipped: [why]}.
##   ContinuumRecords.write_feed("res://published", "Your name", "your-game")
static func write_feed(folder: String, publisher: String, game: String, out := "") -> Dictionary:
	if out == "":
		out = folder.path_join("feed.json")
	var files: Array = []
	_json_files(folder, "", files)
	files.sort()
	var records: Array = []
	var skipped: Array = []
	for rel in files:
		var path: String = folder.path_join(rel)
		if path == out:
			continue
		var bytes := FileAccess.get_file_as_bytes(path)
		var r = JSON.parse_string(bytes.get_string_from_utf8())
		if typeof(r) != TYPE_DICTIONARY or r.get("schema") != SCHEMA:
			continue  # not a record
		if bytes.size() > 512 * 1024:
			skipped.append("%s: over 512 KB" % rel)
			continue
		if r.get("game") != game:
			skipped.append("%s: game is %s, not %s" % [rel, r.get("game"), game])
			continue
		var h := HashingContext.new()
		h.start(HashingContext.HASH_SHA256)
		h.update(bytes)
		records.append({"url": rel, "hash": "sha256-" + Marshalls.raw_to_base64(h.finish()).replace("+", "-").replace("/", "_").replace("=", "")})
	if records.size() > 500:
		return {"ok": false, "error": "%d records; a feed lists at most 500 (split it in two)" % records.size()}
	var f := FileAccess.open(out, FileAccess.WRITE)
	if f == null:
		return {"ok": false, "error": "can't write %s" % out}
	f.store_string(JSON.stringify({"feed": "continuum.feed/0", "publisher": publisher, "game": game, "records": records}, "", false) + "\n")  # compact, key order kept: same bytes as the TS, C++ and C# writers
	return {"ok": true, "path": out, "records": records.size(), "skipped": skipped}


static func _json_files(root: String, rel: String, out: Array) -> void:
	var d := DirAccess.open(root.path_join(rel))
	if d == null:
		return
	for name in d.get_files():
		if name.ends_with(".json"):
			out.append(rel.path_join(name) if rel != "" else name)
	for sub in d.get_directories():
		_json_files(root, rel.path_join(sub) if rel != "" else sub, out)
