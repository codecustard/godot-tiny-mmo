class_name ContinuumLayout
extends RefCounted
## continuum.layout/0 in GDScript: where each place, path, thing and door of a
## Continuum world goes on a grid of cells (x right, y down). Port of
## packages/world/src/layout.ts in codecustard/continuum; spec docs/layout.md.
## Checked against conformance/cases/layout.json (tests/test_layout.gd).

const SIZE := {"small": 12, "medium": 20, "large": 32}
const GAP := 6
const DIR := {"n": Vector2i(0, -1), "s": Vector2i(0, 1), "e": Vector2i(1, 0), "w": Vector2i(-1, 0),
	"up": Vector2i(0, -1), "down": Vector2i(0, 1), "in": Vector2i(1, 0), "out": Vector2i(-1, 0)}
const AREA := ["water", "ground"]
const MAX_TRIES := 64


static func _core(n) -> bool:
	return n is String and ContinuumValidate.NOUNS.has(n)


static func _rect(place: String, x: int, y: int, s: int) -> Dictionary:
	return {"place": place, "x": x, "y": y, "w": s, "h": s}


static func _overlaps(a: Dictionary, b: Dictionary) -> bool:
	return a.x < b.x + b.w + GAP and b.x < a.x + a.w + GAP and a.y < b.y + b.h + GAP and b.y < a.y + a.h + GAP


static func _center(r: Dictionary) -> Dictionary:
	return {"x": r.x + r.w / 2, "y": r.y + r.h / 2}


static func _at(r: Dictionary, a: Dictionary) -> Dictionary:
	return {
		"x": r.x + int(floor(clampf(float(a.x), 0.0, 1.0) * (r.w - 1) + 0.5)),
		"y": r.y + int(floor(clampf(float(a.y), 0.0, 1.0) * (r.h - 1) + 0.5)),
	}


## Lay out a validated world record. Returns the continuum.layout/0 dictionary.
static func layout(record: Dictionary) -> Dictionary:
	var b: Dictionary = record.body
	var places: Array = b.places
	var by_id := {}
	for p in places:
		by_id[p.id] = p
	var side := func(id: String) -> int: return SIZE.get(by_id[id].get("size", ""), SIZE.medium)
	var rects := {}
	var order: Array[String] = []
	var free := func(r: Dictionary) -> bool:
		for o in rects.values():
			if _overlaps(r, o):
				return false
		return true

	# 1. Breadth-first from start, along exits in the order written.
	var start: String = b.start if by_id.has(b.get("start", "")) else places[0].id
	rects[start] = _rect(start, 0, 0, side.call(start))
	order.append(start)
	var edges: Array = []
	var i := 0
	while i < order.size():
		var from: Dictionary = rects[order[i]]
		for ex in by_id[order[i]].get("exits", []):
			if not by_id.has(ex.to):
				continue
			edges.append([order[i], ex.to])
			if rects.has(ex.to):
				continue
			var d: Vector2i = DIR.get(ex.get("dir", ""), DIR.e)
			var s: int = side.call(ex.to)
			var c := _center(from)
			var x: int = from.x + from.w + GAP if d.x > 0 else (from.x - GAP - s if d.x < 0 else c.x - s / 2)
			var y: int = from.y + from.h + GAP if d.y > 0 else (from.y - GAP - s if d.y < 0 else c.y - s / 2)
			var r := _rect(ex.to, x, y, s)
			var t := 0
			while t < MAX_TRIES and not free.call(r):
				r = _rect(ex.to, r.x + d.x * (s + GAP), r.y + d.y * (s + GAP), s)
				t += 1
			rects[ex.to] = r
			order.append(ex.to)
		i += 1

	# 2. Places no exit reaches: a row below everything, in the order written.
	var unplaced := places.filter(func(p): return not rects.has(p.id))
	if not unplaced.is_empty():
		var x := 1 << 62
		var y := -(1 << 62)
		for r in rects.values():
			x = mini(x, r.x)
			y = maxi(y, r.y + r.h)
		y += GAP
		for p in unplaced:
			var s: int = side.call(p.id)
			rects[p.id] = _rect(p.id, x, y, s)
			order.append(p.id)
			x += s + GAP

	# 3. Paths: once per pair joined by an exit, center to center, horizontal leg first.
	var seen := {}
	var paths: Array = []
	for e in edges:
		var k: String = e[0] + "|" + e[1] if e[0] < e[1] else e[1] + "|" + e[0]
		if seen.has(k):
			continue
		seen[k] = true
		var p := _center(rects[e[0]])
		var q := _center(rects[e[1]])
		var pts: Array = [p, q] if p.x == q.x or p.y == q.y else [p, {"x": q.x, "y": p.y}, q]
		paths.append({"from": e[0], "to": e[1], "points": pts})

	# 4. Things, then doors.
	var things: Array = []
	for p in places:
		var r: Dictionary = rects[p.id]
		var loose := 0
		for t in p.get("things", []):
			var as_: String = t.is if _core(t.get("is")) else (t.like if _core(t.get("like")) else "marker")
			var base: Dictionary
			if t.has("at"):
				base = _at(r, t.at)
			else:
				base = {"x": r.x + 2 + (loose * 3) % (r.w - 4), "y": r.y + 2 + (loose * 3) / (r.w - 4) * 3}
				loose += 1
			var n := clampi(int(t.get("count", 1)), 1, 64)
			var cells: Array = []
			for j in n:
				cells.append({"x": mini(r.x + r.w - 1, base.x + 2 * (j % 4)), "y": mini(r.y + r.h - 1, base.y + 2 * (j / 4))})
			var out := {"place": p.id, "id": t.id, "kind": "thing", "as": as_, "cells": cells}
			if t.has("is"):
				out["is"] = t.is
			if AREA.has(as_):
				out["radius"] = mini(r.w, r.h) / 3
			things.append(out)
	for d in b.get("doors", []):
		if not rects.has(d.place):
			continue
		var r: Dictionary = rects[d.place]
		things.append({"place": d.place, "id": d.id, "kind": "door", "as": "door", "cells": [_at(r, d.at) if d.has("at") else _center(r)]})

	var min_x := 1 << 62
	var min_y := 1 << 62
	var max_x := -(1 << 62)
	var max_y := -(1 << 62)
	for r in rects.values():
		min_x = mini(min_x, r.x)
		min_y = mini(min_y, r.y)
		max_x = maxi(max_x, r.x + r.w)
		max_y = maxi(max_y, r.y + r.h)
	var out_places: Array = []
	for id in order:
		out_places.append(rects[id])
	return {
		"layout": "continuum.layout/0",
		"places": out_places,
		"paths": paths,
		"things": things,
		"bounds": {"x": min_x, "y": min_y, "w": max_x - min_x, "h": max_y - min_y},
	}
