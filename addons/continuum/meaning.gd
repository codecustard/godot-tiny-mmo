class_name ContinuumMeaning
extends RefCounted
## What a place or thing says it is, read the same way as packages/world `meaning()` and the C++/C# ports
## (conformance section `meaning`). Use it before you draw: a tunnel gets rock, a room gets walls.
##   var m := ContinuumMeaning.of(place, world)   # world is optional (adds night words from its name)
##   match m.setting: "underground", "indoor", "outdoor", "water", "sky", "unknown" (draw your default)
## Returns {setting, lit (true/false/null), night, props: [sorted words], like (or null), size_class (or null), suggests: [behavior words]}.
## Rules: docs/world.md#what-a-place-or-thing-is. Word lists: meaning_data.gd (generated). Presentation only.

const _MD := preload("meaning_data.gd")


## Lowercase ASCII; anything but a-z and 0-9 separates words. At most `cap` words.
static func words(text, cap: int) -> Array:
	var out := []
	if typeof(text) != TYPE_STRING:
		return out
	var cur := ""
	for i in text.length():
		if out.size() >= cap:
			break
		var c: int = text.unicode_at(i)
		if c >= 65 and c <= 90:
			c += 32
		if (c >= 97 and c <= 122) or (c >= 48 and c <= 57):
			cur += char(c)
		elif cur != "":
			out.append(cur)
			cur = ""
	if cur != "" and out.size() < cap:
		out.append(cur)
	return out


static func _index(lists: Dictionary) -> Dictionary:
	var m := {}
	for k in lists:
		for w in lists[k]:
			if not m.has(w):
				m[w] = k
	return m


static var _setting_of := {}
static var _adj_of := {}
static var _size_of := {}
static var _noun_size := {}


static func _ready_maps() -> void:
	if _setting_of.is_empty():
		_setting_of = _index(_MD.DATA.settings)
		_adj_of = _index(_MD.DATA.adjectives)
		_size_of = _index(_MD.DATA.sizes)
		_noun_size = _index(_MD.DATA.get("size_by_noun", {}))


## The usual size of the first noun we know ("golem" large, "rat" small), singular or plural.
static func _noun_size_of(ws: Array):
	for w in ws:
		if _noun_size.has(w):
			return _noun_size[w]
		if w.ends_with("s") and _noun_size.has(w.left(-1)):
			return _noun_size[w.left(-1)]
	return null


static func _container(ws: Array):
	var D: Dictionary = _MD.DATA
	for i in ws.size():
		if not D.containers.has(ws[i]):
			continue
		var j := i + 1
		if j < ws.size() and D.articles.has(ws[j]):
			j += 1
		var target = null
		if j < ws.size() and _setting_of.has(ws[j]):
			target = _setting_of[ws[j]]
		elif j + 1 < ws.size() and _setting_of.has(ws[j + 1]):
			target = _setting_of[ws[j + 1]]
		if target != null and D.enclosure.has(target):
			return target
	return null


static func _size_from_component(c):
	if typeof(c) != TYPE_DICTIONARY:
		return null
	var v = c.get("value")
	var u = c.get("unit")
	if (typeof(v) != TYPE_FLOAT and typeof(v) != TYPE_INT) or is_nan(float(v)) or is_inf(float(v)) or v < 0:
		return null
	var per := {"mm": 0.001, "cm": 0.01, "m": 1.0, "km": 1000.0}
	if typeof(u) != TYPE_STRING or not per.has(u):
		return null
	var m: float = float(v) * per[u]
	return "tiny" if m < 0.1 else "small" if m < 0.5 else "medium" if m < 2 else "large" if m < 10 else "huge"


static func _any(ws: Array, list: Array) -> bool:
	for w in ws:
		if list.has(w):
			return true
	return false


## A place, or a thing (anything with a string `is`).
static func of(item, world = null) -> Dictionary:
	_ready_maps()
	var D: Dictionary = _MD.DATA
	var it: Dictionary = item if typeof(item) == TYPE_DICTIONARY else {}
	var thing := typeof(it.get("is")) == TYPE_STRING
	var caps: Dictionary = D.caps
	var N := words(it.get("name"), int(caps.name_words))
	var Dw := words(it.get("description"), int(caps.description_words))
	var extra := []
	if not thing and typeof(it.get("things")) == TYPE_ARRAY:
		var ts: Array = it.things
		for k in mini(ts.size(), int(caps.things)):
			var t = ts[k]
			if typeof(t) != TYPE_DICTIONARY:
				continue
			extra.append_array(words(t.get("name"), int(caps.thing_words)))
			extra.append_array(words(t.get("description"), int(caps.thing_words)))

	var like = null
	var l = it.get("like")
	if not thing:
		if typeof(l) == TYPE_STRING and D.places.has(l):
			like = l
	elif typeof(l) == TYPE_STRING and D.nouns.has(l):
		like = l
	elif D.nouns.has(it["is"]):
		like = it["is"]

	var setting := "unknown"
	var adj = null
	for w in N + Dw:
		if _adj_of.has(w):
			adj = w
			break
	if not thing and like != null:
		setting = D.places[like]
	elif adj != null:
		setting = _adj_of[adj]
	else:
		var head = null
		for w in N:
			if _setting_of.has(w):
				head = _setting_of[w]
		var box = _container(N)
		if box == null:
			box = _container(Dw)
		if head != null:
			setting = box if box != null and int(D.enclosure[box]) > int(D.enclosure.get(head, 0)) else head
		elif box != null:
			setting = box
		else:
			var count := {}
			for w in Dw:
				var s = _setting_of.get(w)
				if s == "sky":
					s = "outdoor"
				if s != null:
					count[s] = count.get(s, 0) + 1
			var best := 0
			for s in count:
				best = maxi(best, count[s])
			if best > 0:
				for s in D.tie_order:
					if count.get(s, 0) == best:
						setting = s
						break

	var all := N + Dw + extra
	if like != null:
		all.append(like)
	var props := []
	var keys: Array = D.props.keys()
	keys.sort()
	for p in keys:
		if _any(all, D.props[p]):
			props.append(p)
	var night := _any(all, D.night) or _any(words(world.get("name") if typeof(world) == TYPE_DICTIONARY else null, int(caps.name_words)), D.night)
	var lit = null
	if _any(all, D.light):
		lit = true
	elif _any(all, D.dark) or night:
		lit = false
	elif setting == "underground":
		lit = false
	elif setting != "unknown":
		lit = true

	var size_class = null
	var sz = it.get("size")
	var comp = it.get("components")
	if typeof(sz) == TYPE_STRING and D.sizes.has(sz):
		size_class = sz
	elif thing and typeof(comp) == TYPE_DICTIONARY and _size_from_component(comp.get("size")) != null:
		size_class = _size_from_component(comp.get("size"))
	else:
		# the usual size: of a noun we know ("golem" large, "rat" small), else of its like. A size word before
		# another word is an adjective ("giant rat"): its size, kept within one step of the usual size; as the last
		# word ("a giant") it is the size itself. Name first, then description.
		var base = _noun_size_of(N)
		if base == null:
			base = _noun_size_of(Dw)
		if base == null:
			base = D.size_by_like[like] if like != null and D.size_by_like.has(like) else null
		var order: Array = D.size_order
		for L in [N, Dw]:
			var i := -1
			for k in L.size():
				if _size_of.has(L[k]):
					i = k
					break
			if i < 0:
				continue
			var own: String = _size_of[L[i]]
			if i == L.size() - 1:
				size_class = own
			else:
				var b := order.find(base if base != null else "medium")
				size_class = order[clampi(order.find(own), b - 1, b + 1)]
			break
		if size_class == null:
			size_class = base
	# behavior words (behaviors.json): a word's `from` matches a word, or like:/size:/setting:/prop: of this note
	var bkeys := {}
	for w in all:
		bkeys[w] = true
	if like != null:
		bkeys["like:" + like] = true
	if size_class != null:
		bkeys["size:" + size_class] = true
	bkeys["setting:" + setting] = true
	for p in props:
		bkeys["prop:" + p] = true
	var suggests := []
	var names: Array = D.behaviors.keys()
	names.sort()
	for b in names:
		for f in D.behaviors[b]:
			if bkeys.has(f):
				suggests.append(b)
				break
	return {"setting": setting, "lit": lit, "night": night, "props": props, "like": like, "size_class": size_class, "suggests": suggests}
