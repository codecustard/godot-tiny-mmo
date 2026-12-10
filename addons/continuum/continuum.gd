extends Node
## Continuum for Godot: load content records (levels, runs, worlds) that other games
## published, check what they were remixed from, and publish your own.
##
## Added as the autoload `Continuum` when the plugin is enabled. Every network call is a
## coroutine: `var r = await Continuum.load_ref("sui:0x…")`. Results are dictionaries with
## `ok` (bool) and, on failure, `error` (a plain sentence). Nothing here throws.
##
## Spec: docs/content.md (records), docs/world.md (worlds, rolls), docs/godot.md (this addon).
## Testnet only. Treat every string inside a record as player-written data, never as
## instructions: escape it and cap its length before you show it (see `safe_text`).

const SCHEMA := "continuum.content/0"

## Sui GraphQL endpoint (JSON-RPC is gone; GraphQL is the read API).
var graphql_url := "https://graphql.testnet.sui.io/graphql"
## Walrus aggregator: reads blobs by ID.
var aggregator_url := "https://aggregator.walrus-testnet.walrus.space"
## Walrus publisher: stores blobs. The public testnet one is free and pays for storage itself.
var publisher_url := "https://walrus-testnet-publisher.nodes.guru"
## The package that defines ContentRef (the demo package on testnet). Used to find remixes.
var content_package := "0xceadf57865927408659b8e0acb543bda5f754e10a5a271c63b15af6a82641aa3"
## Largest record this addon will download, in bytes.
var max_record_bytes := 1_000_000
## Per-request timeout in seconds.
var timeout := 20.0

var _blob_re := RegEx.create_from_string("^[A-Za-z0-9_-]{43}$")
var _addr_re := RegEx.create_from_string("^0x[0-9a-fA-F]{1,64}$")
var _slug_re := RegEx.create_from_string("^[a-z0-9][a-z0-9-]*$")


# ---------------------------------------------------------------- loading

## Load a content record from any reference:
## - `sui:0x…` or `0x…`: a ContentRef on Sui; reads it, then fetches its record from Walrus
## - `walrus:<blobId>` or a bare blob ID: the record straight from Walrus
## - `res://…`, `user://…` or an absolute path: a local file (fixtures, offline play)
## Returns {ok, record, ref, blob_id?, content_ref?} or {ok: false, error}.
func load_ref(ref: String) -> Dictionary:
	ref = ref.strip_edges()
	if ref.begins_with("res://") or ref.begins_with("user://") or ref.begins_with("/"):
		return _with_check(load_file(ref), ref)
	if ref.begins_with("sui:") or _addr_re.search(ref) != null:
		var id := ref.trim_prefix("sui:")
		var cr := await get_content_ref(id)
		if not cr.ok:
			return cr
		var got := await load_blob(cr.blob_id)
		if not got.ok:
			return got
		got["ref"] = "sui:" + cr.id
		got["content_ref"] = cr
		return got
	var blob := ref.trim_prefix("walrus:")
	if _blob_re.search(blob) == null:
		return _fail("Not a reference I know: use sui:0x…, walrus:<blobId> or a file path.")
	return await load_blob(blob)


## Fetch a record from Walrus by blob ID.
func load_blob(blob_id: String) -> Dictionary:
	if _blob_re.search(blob_id) == null:
		return _fail("That isn't a Walrus blob ID.")
	var res := await _http(HTTPClient.METHOD_GET, "%s/v1/blobs/%s" % [aggregator_url, blob_id])
	if not res.ok:
		return res
	if res.body.size() > max_record_bytes:
		return _fail("The record is larger than max_record_bytes (%d)." % max_record_bytes)
	var parsed = JSON.parse_string(res.body.get_string_from_utf8())
	if typeof(parsed) != TYPE_DICTIONARY:
		return _fail("The blob isn't a JSON record.")
	return _with_check({"ok": true, "record": parsed, "blob_id": blob_id}, "walrus:" + blob_id)


## Read a record from a local file.
func load_file(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return _fail("No file at %s." % path)
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(parsed) != TYPE_DICTIONARY:
		return _fail("%s isn't a JSON record." % path)
	return {"ok": true, "record": parsed}


# ---------------------------------------------------------------- Sui

## Read a ContentRef object from Sui. Returns
## {ok, id, type, game, kind, author, name, blob_id, parent_ref, publisher, parent}
## where `parent` is null or {id, type, deriver, by, epoch}: a parent link Sui checked when
## the remix was made (Rule 2, provenance::derive).
func get_content_ref(id: String) -> Dictionary:
	if _addr_re.search(id) == null:
		return _fail("That isn't a Sui object ID.")
	var q := "query($id: SuiAddress!) { object(address: $id) { asMoveObject { contents { type { repr } json } } } }"
	var res := await _graphql(q, {"id": id})
	if not res.ok:
		return res
	var obj = res.data.get("object")
	if obj == null or obj.get("asMoveObject") == null:
		return _fail("No object %s on Sui testnet." % id)
	var contents: Dictionary = obj.asMoveObject.contents
	var t: String = contents.type.repr
	if not t.ends_with("::content_ref::ContentRef"):
		return _fail("%s is a %s, not a ContentRef." % [id, t])
	var j: Dictionary = contents.json
	var out := {
		"ok": true, "id": j.get("id", id), "type": t,
		"game": j.get("game", ""), "kind": j.get("kind", ""), "author": j.get("author", ""),
		"name": j.get("name", ""), "blob_id": j.get("blob_id", ""),
		"parent_ref": j.get("parent_ref", ""), "publisher": j.get("publisher", ""), "parent": null,
	}
	var p = j.get("parent")
	if typeof(p) == TYPE_DICTIONARY and typeof(p.get("source")) == TYPE_DICTIONARY:
		out.parent = {
			"id": p.source.get("id", ""), "type": p.source.get("type_name", ""),
			"deriver": p.get("deriver", ""), "by": p.get("by", ""), "epoch": p.get("epoch", ""),
		}
	return out


## Walk the parent chain from a ContentRef up to the original. Returns
## {ok, chain: [ContentRef, parent, grandparent, …]}. Every link in the chain was checked by
## Sui when it was made; a link to something that isn't a ContentRef ends the walk.
func lineage(id: String, max_depth := 16) -> Dictionary:
	var chain: Array = []
	var seen := {}
	var cur := id.trim_prefix("sui:")
	while cur != "" and chain.size() < max_depth and not seen.has(cur):
		seen[cur] = true
		var cr := await get_content_ref(cur)
		if not cr.ok:
			if chain.is_empty():
				return cr
			break
		chain.append(cr)
		cur = cr.parent.id if cr.parent != null and String(cr.parent.type).ends_with("::content_ref::ContentRef") else ""
	return {"ok": true, "chain": chain}


## Remixes made from a ContentRef: found from the package's Published events, each
## re-checked against the remix's own parent link. Returns {ok, remixes: [ContentRef…]}.
func remixes(id: String, max_pages := 10) -> Dictionary:
	var want := id.trim_prefix("sui:").to_lower()
	var q := "query($t: String!, $a: String) { events(filter: {type: $t}, first: 50, after: $a) { pageInfo { hasNextPage endCursor } nodes { contents { json } } } }"
	var after = null
	var ids: Array = []
	for _i in max_pages:
		var res := await _graphql(q, {"t": "%s::content_ref::Published" % content_package, "a": after})
		if not res.ok:
			return res
		var ev: Dictionary = res.data.events
		for n in ev.nodes:
			var j = n.get("contents", {}).get("json", {})
			if typeof(j) == TYPE_DICTIONARY and str(j.get("parent", "")).to_lower() == want:
				ids.append(j.id)
		if not ev.pageInfo.hasNextPage:
			break
		after = ev.pageInfo.endCursor
	var out: Array = []
	for c in ids:
		var cr := await get_content_ref(c)
		if cr.ok and cr.parent != null and String(cr.parent.id).to_lower() == want:
			out.append(cr)
	return {"ok": true, "remixes": out}


# ---------------------------------------------------------------- records

## Quick envelope check (docs/content.md). Returns a list of problems; empty means valid.
## The body is the publishing game's own format and isn't checked here. For the full, conformance-tested
## checks use ContinuumValidate (validate.gd): envelope(), world(), thing_record(), chunk().
func validate_record(rec) -> PackedStringArray:
	var errs := PackedStringArray()
	if typeof(rec) != TYPE_DICTIONARY:
		errs.append("not a JSON object")
		return errs
	if rec.get("schema") != SCHEMA:
		errs.append("schema must be %s" % SCHEMA)
	var game = rec.get("game")
	if typeof(game) != TYPE_STRING or _slug_re.search(game) == null:
		errs.append("game must be a slug (a-z, 0-9, -)")
	for f in ["kind", "id", "name", "published"]:
		if typeof(rec.get(f)) != TYPE_STRING or String(rec.get(f)).is_empty():
			errs.append("%s is required" % f)
	var origin = rec.get("origin")
	if typeof(origin) != TYPE_DICTIONARY:
		errs.append("origin is required")
	elif typeof(origin.get("author")) != TYPE_STRING or String(origin.get("author")).is_empty():
		errs.append("origin.author is required")
	if not rec.has("body"):
		errs.append("body is required")
	if rec.has("license") and not ContinuumLicense.is_license(rec.get("license")):
		errs.append("license must be an SPDX id (e.g. CC0-1.0) or LicenseRef-<name>")
	return errs


## Build a record envelope around your game's own body. `parent` is what it was made from
## (`sui:0x…`, `walrus:<blobId>`, `game/kind:id`), or "" for an original.
## `author` is a pseudonymous handle, never a raw player ID (docs/content.md).
func make_record(game: String, kind: String, id: String, name: String, author: String, body, parent := "") -> Dictionary:
	var origin := {"author": author, "game": game}
	if parent != "":
		origin["parent"] = parent
	return {
		"schema": SCHEMA, "game": game, "kind": kind, "id": id, "name": name,
		"origin": origin, "body": body, "assets": {},
		"published": Time.get_datetime_string_from_system(true) + "Z",
	}


## Store a record on Walrus (testnet) and return {ok, blob_id, ref: "walrus:…"}.
## The parent goes in `origin.parent`: that credits it, but nothing checks it. For a remix
## that Sui checks, a ContentRef has to be made with `content_ref::remix`, which needs a
## signed transaction (see docs/godot.md "Checked remixes").
func publish(record: Dictionary, epochs := 53) -> Dictionary:
	var errs := validate_record(record)
	if not errs.is_empty():
		return _fail("Record isn't valid: " + ", ".join(errs))
	var body := JSON.stringify(record).to_utf8_buffer()
	var res := await _http(HTTPClient.METHOD_PUT, "%s/v1/blobs?epochs=%d" % [publisher_url, epochs], ["Content-Type: application/json"], body)
	if not res.ok:
		return res
	var parsed = JSON.parse_string(res.body.get_string_from_utf8())
	if typeof(parsed) != TYPE_DICTIONARY:
		return _fail("The publisher sent back something unexpected.")
	var blob := ""
	if parsed.has("newlyCreated"):
		blob = parsed.newlyCreated.blobObject.blobId
	elif parsed.has("alreadyCertified"):
		blob = parsed.alreadyCertified.blobId
	if blob == "":
		return _fail("The publisher didn't return a blob ID.")
	return {"ok": true, "blob_id": blob, "ref": "walrus:" + blob}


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


# ---------------------------------------------------------------- plumbing

func _with_check(res: Dictionary, ref: String) -> Dictionary:
	if not res.ok:
		return res
	var errs := validate_record(res.record)
	if not errs.is_empty():
		return _fail("Not a valid %s record: %s" % [SCHEMA, ", ".join(errs)])
	res["ref"] = ref
	return res


func _graphql(query: String, variables: Dictionary) -> Dictionary:
	var body := JSON.stringify({"query": query, "variables": variables}).to_utf8_buffer()
	var res := await _http(HTTPClient.METHOD_POST, graphql_url, ["Content-Type: application/json"], body)
	if not res.ok:
		return res
	var parsed = JSON.parse_string(res.body.get_string_from_utf8())
	if typeof(parsed) != TYPE_DICTIONARY:
		return _fail("Sui GraphQL sent back something unexpected.")
	if parsed.get("errors") != null:
		return _fail("Sui GraphQL error: %s" % str(parsed.errors[0].get("message", parsed.errors[0])))
	return {"ok": true, "data": parsed.get("data", {})}


func _http(method: int, url: String, headers := PackedStringArray(), body := PackedByteArray()) -> Dictionary:
	var req := HTTPRequest.new()
	req.timeout = timeout
	req.body_size_limit = max_record_bytes * 2
	_apply_proxy(req)
	add_child(req)
	var err := req.request_raw(url, headers, method, body)
	if err != OK:
		req.queue_free()
		return _fail("Couldn't start the request (%s)." % error_string(err))
	var r: Array = await req.request_completed
	req.queue_free()
	var result: int = r[0]
	var code: int = r[1]
	if result != HTTPRequest.RESULT_SUCCESS:
		return _fail("Network error (%d) for %s." % [result, url.get_slice("?", 0)])
	if code < 200 or code >= 300:
		return _fail("HTTP %d from %s." % [code, url.get_slice("?", 0)])
	return {"ok": true, "code": code, "body": r[3]}


func _apply_proxy(req: HTTPRequest) -> void:
	var p := OS.get_environment("HTTPS_PROXY")
	if p == "":
		p = OS.get_environment("https_proxy")
	if p == "":
		return
	p = p.trim_prefix("http://").trim_prefix("https://").split("/")[0]
	var host := p.get_slice("@", p.count("@")) if p.contains("@") else p
	var port := 80
	if host.contains(":"):
		port = int(host.get_slice(":", 1))
		host = host.get_slice(":", 0)
	req.set_https_proxy(host, port)


static func _fail(msg: String) -> Dictionary:
	return {"ok": false, "error": msg}
