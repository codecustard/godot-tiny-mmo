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
static func safe_text(s, max_len := 80) -> String:
	var t := String(s) if s != null else ""
	var clean := ""
	for c in t:
		if c.unicode_at(0) >= 32:
			clean += c
	clean = clean.replace("[", "[lb]").strip_edges()
	if clean.length() > max_len:
		clean = clean.substr(0, max_len - 1) + "…"
	return clean
