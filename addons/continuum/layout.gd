class_name ContinuumLayout
extends RefCounted
## Lay a world out on a grid (continuum.layout/0, docs/layout.md): squares for places, paths between them,
## cells for every thing and door. Same result as packages/world layoutWorld and the C++/C# ports
## (conformance section layout). Validate the world first. Build from `as` (a core noun, "door" or "marker").
##   var map := ContinuumLayout.of(world)
##   for t in map.things: for c in t.cells: build(t.as, c.x, c.y, t.radius)

const GAP := 6
const TRIES := 64
const NOUNS := ["ground", "water", "path", "structure", "plant", "rock", "item", "creature", "npc", "container", "seat", "light", "sign"]


## {layout, places: [{place, x, y, w, h}], paths: [{from, to, points: [{x, y}]}],
##  things: [{place, id, kind, as, is?, cells: [{x, y}], radius?}], bounds: {x, y, w, h}}. Empty if no places.
static func of(world: Dictionary) -> Dictionary:
	var b: Dictionary = world.get("body", {})
	var places: Array = b.get("places", [])
	if places.is_empty():
		return {}
	var by_id := {}
	for p in places:
		by_id[str(p.get("id", ""))] = p
	var rects := {}
	var order := []
	var start := str(b.get("start", ""))
	if not by_id.has(start):
		start = str(places[0].get("id", ""))
	var s0 := _side(by_id[start])
	rects[start] = {"place": start, "x": 0, "y": 0, "w": s0, "h": s0}
	order.append(start)
	var edges := []
	var i := 0
	while i < order.size():
		var from: Dictionary = rects[order[i]]
		for ex in by_id[order[i]].get("exits", []):
			var to := str(ex.get("to", ""))
			if not by_id.has(to):
				continue
			edges.append([order[i], to])
			if rects.has(to):
				continue
			var d := _dir(str(ex.get("dir", "")))
			var s := _side(by_id[to])
			var c := _center(from)
			var r := {"place": to, "w": s, "h": s,
				"x": from.x + from.w + GAP if d.x > 0 else (from.x - GAP - s if d.x < 0 else c.x - _div(s, 2)),
				"y": from.y + from.h + GAP if d.y > 0 else (from.y - GAP - s if d.y < 0 else c.y - _div(s, 2))}
			var t := 0
			while t < TRIES and not _free(r, rects):
				r.x += d.x * (s + GAP)
				r.y += d.y * (s + GAP)
				t += 1
			rects[to] = r
			order.append(to)
		i += 1
	var unplaced := []
	for p in places:
		if not rects.has(str(p.get("id", ""))):
			unplaced.append(str(p.get("id", "")))
	if not unplaced.is_empty():
		var x := 9223372036854775807
		var y := -9223372036854775807
		for k in rects:
			x = mini(x, rects[k].x)
			y = maxi(y, rects[k].y + rects[k].h)
		y += GAP
		for id in unplaced:
			var s := _side(by_id[id])
			rects[id] = {"place": id, "x": x, "y": y, "w": s, "h": s}
			order.append(id)
			x += s + GAP
	var out := {"layout": "continuum.layout/0", "places": [], "paths": [], "things": []}
	var seen := {}
	for e in edges:
		var key: String = e[0] + "\n" + e[1] if e[0] < e[1] else e[1] + "\n" + e[0]
		if seen.has(key):
			continue
		seen[key] = true
		var p := _center(rects[e[0]])
		var q := _center(rects[e[1]])
		var pts := [p, q] if p.x == q.x or p.y == q.y else [p, {"x": q.x, "y": p.y}, q]
		out.paths.append({"from": e[0], "to": e[1], "points": pts})
	for p in places:
		var r: Dictionary = rects[str(p.get("id", ""))]
		var loose := 0
		for t in p.get("things", []):
			var is_w := str(t.get("is", ""))
			var like := str(t.get("like", ""))
			var as_w := is_w if NOUNS.has(is_w) else (like if NOUNS.has(like) else "marker")
			var base: Dictionary
			if t.has("at"):
				base = _at(r, t.at)
			else:
				base = {"x": r.x + 2 + ((loose * 3) % (r.w - 4)), "y": r.y + 2 + _div(loose * 3, r.w - 4) * 3}
				loose += 1
			var n := maxi(1, mini(int(t.get("count", 1)), 64))
			var cells := []
			for k in n:
				cells.append({"x": mini(r.x + r.w - 1, base.x + 2 * (k % 4)), "y": mini(r.y + r.h - 1, base.y + 2 * _div(k, 4))})
			var placed := {"place": str(p.get("id", "")), "id": str(t.get("id", "")), "kind": "thing", "as": as_w, "is": is_w, "cells": cells}
			if as_w == "water" or as_w == "ground":
				placed["radius"] = _div(mini(r.w, r.h), 3)
			out.things.append(placed)
	for d in b.get("doors", []):
		var place := str(d.get("place", ""))
		if not rects.has(place):
			continue
		var r: Dictionary = rects[place]
		out.things.append({"place": place, "id": str(d.get("id", "")), "kind": "door", "as": "door", "cells": [_at(r, d.at) if d.has("at") else _center(r)]})
	var x0 := 9223372036854775807
	var y0 := 9223372036854775807
	var x1 := -9223372036854775807
	var y1 := -9223372036854775807
	for id in order:
		var r: Dictionary = rects[id]
		out.places.append(r)
		x0 = mini(x0, r.x)
		y0 = mini(y0, r.y)
		x1 = maxi(x1, r.x + r.w)
		y1 = maxi(y1, r.y + r.h)
	out["bounds"] = {"x": x0, "y": y0, "w": x1 - x0, "h": y1 - y0}
	return out


static func _side(p: Dictionary) -> int:
	var s := str(p.get("size", ""))
	return 12 if s == "small" else (32 if s == "large" else 20)


static func _dir(d: String) -> Dictionary:
	if d == "n" or d == "up":
		return {"x": 0, "y": -1}
	if d == "s" or d == "down":
		return {"x": 0, "y": 1}
	if d == "w" or d == "out":
		return {"x": -1, "y": 0}
	return {"x": 1, "y": 0}


static func _center(r: Dictionary) -> Dictionary:
	return {"x": r.x + _div(r.w, 2), "y": r.y + _div(r.h, 2)}


static func _at(r: Dictionary, a) -> Dictionary:
	var ax := clampf(float(a.get("x", 0)) if typeof(a) == TYPE_DICTIONARY else 0.0, 0.0, 1.0)
	var ay := clampf(float(a.get("y", 0)) if typeof(a) == TYPE_DICTIONARY else 0.0, 0.0, 1.0)
	return {"x": r.x + int(floor(ax * (r.w - 1) + 0.5)), "y": r.y + int(floor(ay * (r.h - 1) + 0.5))}


static func _free(r: Dictionary, rects: Dictionary) -> bool:
	for k in rects:
		var c: Dictionary = rects[k]
		if r.x < c.x + c.w + GAP and c.x < r.x + r.w + GAP and r.y < c.y + c.h + GAP and c.y < r.y + r.h + GAP:
			return false
	return true


static func _div(a: int, b: int) -> int:  # Math.floor(a / b) for the non-negative values used here
	return int(a / b) if (a >= 0) == (b > 0) else -int(absi(a) / absi(b))
