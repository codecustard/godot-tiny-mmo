@tool
class_name ContinuumZone
extends Map
## A map built at load time from a Continuum world record (continuum.world/0).
## Places become floor areas, exits become walkable corridors (continuum.layout/0),
## things become the kit's closest props (by core noun, `like` as the fallback), and
## the world's doors become warpers. Runs the same on the world server and the client,
## so both build identical maps from the same baked file.
##
## Text in the record is other people's writing: shown escaped and capped, never run.

const TS := "res://source/common/gameplay/maps/tilesets/"
## The kit's own tilesets per ContinuumMeaning setting: floor tiles (picked at random by cell,
## same on server and client) and a wall tile that carries collision. Water: the kit has no
## water tileset, so it uses the forest ground with a blue tint. `unknown`/`sky`: the old default.
const SKINS := {
	"outdoor": {"floor": [TS + "forest_tileset.tres", 0, [Vector2i(1, 15), Vector2i(3, 15), Vector2i(1, 16), Vector2i(3, 16)]], "wall": [TS + "forest_tileset.tres", 0, Vector2i(11, 2)]},
	"indoor": {"floor": [TS + "buildings_inside_tileset.tres", 2, [Vector2i(7, 22)]], "wall": [TS + "castle.tres", 1, Vector2i(2, 0)]},
	"underground": {"floor": [TS + "mining_cave_tileset.tres", 0, [Vector2i(8, 15)]], "wall": [TS + "mining_cave_tileset.tres", 0, Vector2i(2, 0)]},
	"water": {"floor": [TS + "forest_tileset.tres", 0, [Vector2i(1, 15)]], "wall": [TS + "forest_tileset.tres", 0, Vector2i(11, 2)], "tint": Color(0.2, 0.45, 0.8, 0.45)},
	"unknown": {"floor": [TS + "dungeon_tileset.tres", 0, [Vector2i(7, 1)]], "wall": [TS + "dungeon_tileset.tres", 0, Vector2i(1, 0)]},
}
const WARPER := preload("res://source/common/gameplay/maps/components/interaction_areas/warper/warper.tscn")
const PROPS := preload("res://assets/sprites/environment/dungeon_prison/props.png")
const DPROPS := preload("res://assets/sprites/environment/dungeon_prison/dungeon_tiles.png")
const ROCKS := preload("res://assets/sprites/environment/props/rocks.png")
const CHEST := preload("res://assets/sprites/environment/environment_objects/chest.png")
const NPC_SHEET := preload("res://assets/sprites/characters/knight/knight_idle.png")
const PICKAXE_ITEM := "res://source/common/gameplay/items/weapons/tools/pickaxe.tres"

## One layout cell = one 16 px tile.
const CELL := 16
## Half-width of the corridor drawn along each layout path, in cells.
const CORRIDOR := 1

## The baked world record (a local copy; nothing is fetched at runtime).
@export_file("*.json") var world_path: String
## Where the way out leads, and which warper id there to land on.
@export var return_instance: InstanceResource
@export var return_target_id: int = 0
## The room shared with other games when the world server runs a ContinuumBridge.
@export var shared_room: String = "tunnel"

## Visitor figures from other games, at most this many at once.
const VISITOR_SLOTS := 8

var world: Dictionary
var world_layout: Dictionary
var load_error: String = ""


func _enter_tree() -> void:
	if Engine.is_editor_hint() or not world.is_empty():
		return
	var text := FileAccess.get_file_as_string(world_path)
	var v := ContinuumValidate.parse_world(text)
	if not v.ok:
		load_error = "%s: %s" % [v.errors[0].path, v.errors[0].message]
		push_error("ContinuumZone: %s is not a valid world (%s)" % [world_path, load_error])
		return
	world = v.record
	world_layout = ContinuumLayout.of(world)
	_build()
	_add_visitor_slots()


func _ready() -> void:
	super._ready()
	if Engine.is_editor_hint() or world.is_empty() or not GameMode.is_world_server():
		return
	var cfg := ContinuumBridge.from_cmdline()
	if cfg.is_empty():
		return
	var bridge := ContinuumBridge.new()
	bridge.name = "ContinuumBridge"
	add_child(bridge)
	if not bridge.setup(self, cfg, _visitor_slots):
		bridge.queue_free()


var _visitor_slots: Array = []


## Fixed visitor slots as static props of the kit's ReplicatedPropsContainer, so the
## kit's own prop sync carries them to clients (same ids on server and client).
func _add_visitor_slots() -> void:
	var c: ReplicatedPropsContainer = get_node_or_null("ReplicatedPropsContainer")
	if c == null:
		return
	var next_id := c.id_to_node.size()
	for i in VISITOR_SLOTS:
		var v := ContinuumVisitor.new()
		v.name = "Visitor%d" % i
		c.add_child(v)
		c.id_to_node[next_id + i] = v
		c.node_to_id[v] = next_id + i
		_visitor_slots.append(v)


func _px(c: Dictionary) -> Vector2:
	return Vector2(c.x * CELL + CELL / 2, c.y * CELL + CELL / 2)


func _build() -> void:
	var hints: Dictionary = world.body.get("hints", {})
	var palette: Array = hints.get("palette", [])
	if palette.size() > 0:
		map_background_color = Color.html(palette[0]).darkened(0.6)
	var warm := Color.html(palette[2]) if palette.size() > 2 else Color(0.95, 0.72, 0.29)

	# What each place says it is (shared reading: ContinuumMeaning), then the kit's closest look.
	var meaning := {}
	for p in world.body.places:
		meaning[p.id] = ContinuumMeaning.of(p, world)
	var rect := {}
	for r in world_layout.places:
		rect[r.place] = r

	# Floor: every place square plus a corridor along every path. Each cell takes the setting of
	# its place; corridor cells take the setting of the nearer end.
	var walk := {}
	for r in world_layout.places:
		for x in range(r.x, r.x + r.w):
			for y in range(r.y, r.y + r.h):
				walk[Vector2i(x, y)] = _skin_of(meaning[r.place])
	for p in world_layout.paths:
		var pts: Array = p.points
		for i in range(pts.size() - 1):
			var a := Vector2i(pts[i].x, pts[i].y)
			var b := Vector2i(pts[i + 1].x, pts[i + 1].y)
			var step := (b - a).sign()
			var c := a
			while true:
				var near: String = p.from if _dist(c, rect[p.from]) <= _dist(c, rect[p.to]) else p.to
				for ox in range(-CORRIDOR, CORRIDOR + 1):
					for oy in range(-CORRIDOR, CORRIDOR + 1):
						if not walk.has(c + Vector2i(ox, oy)):
							walk[c + Vector2i(ox, oy)] = _skin_of(meaning[near])
				if c == b:
					break
				c += step
	var floors := {}
	var walls := {}
	for cell in walk:
		var skin: String = walk[cell]
		var f: Array = SKINS[skin].floor
		_layer(floors, "Floor", f[0], -10).set_cell(cell, f[1], f[2][absi(hash(cell)) % f[2].size()])
		for d in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN, Vector2i(1, 1), Vector2i(-1, -1), Vector2i(1, -1), Vector2i(-1, 1)]:
			var n: Vector2i = cell + d
			if not walk.has(n):
				var w: Array = SKINS[skin].wall
				_layer(walls, "Walls", w[0], 0).set_cell(n, w[1], w[2])

	# Light: dark when the place says it isn't lit, night tint when it says night, water tint.
	for r in world_layout.places:
		var m: Dictionary = meaning[r.place]
		var tints: Array = []
		if SKINS[_skin_of(m)].has("tint"):
			tints.append(SKINS[_skin_of(m)].tint)
		if m.lit == false:
			tints.append(Color(0, 0, 0, 0.5))
		if m.night:
			tints.append(Color(0.1, 0.15, 0.4, 0.35))
		for t in tints:
			var shade := ColorRect.new()
			shade.color = t
			shade.position = Vector2(r.x * CELL, r.y * CELL)
			shade.size = Vector2(r.w * CELL, r.h * CELL)
			shade.z_index = -9
			shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
			add_child(shade)

	var things := Node2D.new()
	things.name = "ContinuumThings"
	things.y_sort_enabled = true
	add_child(things)

	# Place names, top-left of each square.
	var by_place := {}
	for p in world.body.places:
		by_place[p.id] = p
	for r in world_layout.places:
		var lbl := _label(ContinuumRecords.safe_text(by_place[r.place].get("name", r.place), 40), 8, Color(1, 0.93, 0.8))
		lbl.position = Vector2(r.x * CELL + 6, r.y * CELL + 4)
		things.add_child(lbl)

	# Things.
	var thing_by := {}
	for p in world.body.places:
		for t in p.get("things", []):
			thing_by[p.id + "/" + t.id] = t
	for placed in world_layout.things:
		if placed.kind == "door":
			continue
		var t: Dictionary = thing_by[placed.place + "/" + placed.id]
		for i in placed.cells.size():
			var node := _prop(placed, t, warm)
			node.position = _px(placed.cells[i])
			things.add_child(node)
			if i == 0:
				var lbl := _label(ContinuumRecords.safe_text(t.get("name", t.id), 28), 6, Color(1, 1, 1, 0.9))
				lbl.position = node.position + Vector2(-40, 8)
				lbl.size.x = 80
				lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
				things.add_child(lbl)

	# Doors: the first door is where visitors arrive (warper 0, the map's spawn).
	# A way back sits beside it. Doors that link to other worlds are shown, not followed.
	var first := true
	for placed in world_layout.things:
		if placed.kind != "door":
			continue
		var pos := _px(placed.cells[0])
		var door: Dictionary = {}
		for d in world.body.get("doors", []):
			if d.id == placed.id:
				door = d
		if first:
			first = false
			var spawn: Warper = WARPER.instantiate()
			spawn.name = "Arrival"
			spawn.warper_id = 0
			spawn.position = pos + Vector2(0, -2 * CELL)
			add_child(spawn)
			var back: Warper = WARPER.instantiate()
			back.name = "WayOut"
			back.warper_id = 1
			back.target_instance = return_instance
			back.target_id = return_target_id
			back.position = pos + Vector2(0, CELL)
			add_child(back)
			things.add_child(_glow(pos + Vector2(0, CELL), Color(0.6, 0.8, 1.0, 0.5), 12))
			var out_lbl := _label("Way out", 6, Color(0.8, 0.9, 1))
			out_lbl.position = pos + Vector2(-40, CELL + 8)
			out_lbl.size.x = 80
			out_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			things.add_child(out_lbl)
		elif door.has("link"):
			var lbl := _label(ContinuumRecords.safe_text(door.link.get("description", "Another world"), 32) + " (another world)", 6, Color(0.7, 0.9, 1))
			lbl.position = pos + Vector2(-50, 6)
			lbl.size.x = 100
			lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			things.add_child(lbl)
			things.add_child(_glow(pos, Color(0.6, 0.8, 1.0, 0.35), 8))

	var bnd: Dictionary = world_layout.bounds
	camera_limit_left = (bnd.x - 2) * CELL
	camera_limit_top = (bnd.y - 2) * CELL
	camera_limit_right = (bnd.x + bnd.w + 2) * CELL
	camera_limit_bottom = (bnd.y + bnd.h + 2) * CELL


## The kit's skin for a meaning: its setting if the kit has a look for it, else the default.
static func _skin_of(m: Dictionary) -> String:
	return m.setting if SKINS.has(m.setting) else "unknown"


func _dist(c: Vector2i, r: Dictionary) -> float:
	return Vector2(c).distance_to(Vector2(r.x + r.w / 2.0, r.y + r.h / 2.0))


func _layer(cache: Dictionary, base: String, ts_path: String, z: int) -> TileMapLayer:
	if not cache.has(ts_path):
		var l := TileMapLayer.new()
		l.name = "%s_%s" % [base, ts_path.get_file().get_basename()]
		l.tile_set = load(ts_path)
		l.z_index = z
		add_child(l)
		cache[ts_path] = l
	return cache[ts_path]


## What this zone understood about each place, as a meaning note (evals/meaning/check.ts).
func meaning_notes() -> Array:
	var out: Array = []
	for p in world.body.places:
		out.append({"name": p.id, "note": note_of(ContinuumMeaning.of(p, world))})
	return out


## A meaning note: the fields the zone acts on, from the shared reading.
static func note_of(m: Dictionary) -> Dictionary:
	var n := {"setting": m.setting, "lit": m.lit, "night": m.night, "props": m.props, "like": m.like, "size_class": m.size_class}
	if m.has("suggests"):
		n["suggests"] = m.suggests
	return n


## The kit's closest prop for a thing: its core noun (`as`), then its name for variety.
func _prop(placed: Dictionary, t: Dictionary, warm: Color) -> Node2D:
	var root := Node2D.new()
	var name_l := String(t.get("name", "")).to_lower()
	match placed.as:
		"light":
			root.add_child(_glow(Vector2.ZERO, Color(warm, 0.35), 22))
			root.add_child(_sprite(PROPS, Rect2(84, 216, 8, 16)))
		"seat":
			root.add_child(_sprite(PROPS, Rect2(98, 10, 44, 14)))
		"sign":
			root.add_child(_sprite(DPROPS, Rect2(39, 128, 18, 64), 0.5))
		"container":
			root.add_child(_sprite(CHEST, Rect2(0, 0, 32, 32)))
		"rock":
			if t.has("table"):
				root.add_child(_sprite(ROCKS, Rect2(1, 115, 30, 42)))
			elif name_l.contains("crystal"):
				root.add_child(_sprite(ROCKS, Rect2(146, 278, 14, 26)))
			else:
				root.add_child(_sprite(ROCKS, Rect2(96, 16, 32, 48), 0.6))
		"item":
			var tex: Texture2D = null
			if name_l.contains("pick") and ResourceLoader.exists(PICKAXE_ITEM):
				var it = load(PICKAXE_ITEM)
				if it != null and "item_icon" in it:
					tex = it.item_icon
			if tex == null:
				tex = preload("res://assets/sprites/items/icons/Icon271.png")
			var s := Sprite2D.new()
			s.texture = tex
			root.add_child(s)
		"npc", "creature":
			root.add_child(_sprite(NPC_SHEET, Rect2(0, 0, 64, 64)))
		"water":
			root.add_child(_glow(Vector2.ZERO, Color(0.25, 0.45, 0.65, 0.85), min(int(placed.get("radius", 2)), 3) * CELL))
		"path":
			var rails := Line2D.new()
			rails.points = PackedVector2Array([Vector2(-40, -3), Vector2(40, -3)])
			rails.width = 2
			rails.default_color = Color(0.62, 0.7, 0.78)
			root.add_child(rails)
			var r2 := rails.duplicate()
			r2.position.y = 6
			root.add_child(r2)
		_:
			root.add_child(_glow(Vector2.ZERO, Color(1, 1, 1, 0.4), 5))
	return root


func _sprite(tex: Texture2D, region: Rect2, s := 1.0) -> Sprite2D:
	var a := AtlasTexture.new()
	a.atlas = tex
	a.region = region
	var sp := Sprite2D.new()
	sp.texture = a
	sp.scale = Vector2(s, s)
	sp.offset = Vector2(0, -region.size.y / 2 + 4)
	return sp


func _glow(pos: Vector2, color: Color, radius: float) -> Polygon2D:
	var poly := Polygon2D.new()
	var pts := PackedVector2Array()
	for i in 24:
		pts.append(Vector2.from_angle(TAU * i / 24.0) * radius)
	poly.polygon = pts
	poly.color = color
	poly.position = pos
	poly.z_index = -5
	return poly


func _label(text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	l.add_theme_constant_override("outline_size", 3)
	l.z_index = 20
	return l
