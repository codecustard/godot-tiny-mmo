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

const ContinuumApi := preload("res://addons/continuum/continuum.gd")
const TILESET := preload("res://source/common/gameplay/maps/tilesets/dungeon_tileset.tres")
const WARPER := preload("res://source/common/gameplay/maps/components/interaction_areas/warper/warper.tscn")
const PROPS := preload("res://assets/sprites/environment/dungeon_prison/props.png")
const DPROPS := preload("res://assets/sprites/environment/dungeon_prison/dungeon_tiles.png")
const ROCKS := preload("res://assets/sprites/environment/props/rocks.png")
const CHEST := preload("res://assets/sprites/environment/environment_objects/chest.png")
const NPC_SHEET := preload("res://assets/sprites/characters/knight/knight_idle.png")
const PICKAXE_ITEM := "res://source/common/gameplay/items/weapons/tools/pickaxe.tres"

## One layout cell = one 16 px tile.
const CELL := 16
const FLOOR_TILE := Vector2i(7, 1)
const WALL_TILE := Vector2i(1, 0)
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
	world_layout = ContinuumLayout.layout(world)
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

	# Floor: every place square plus a corridor along every path.
	var floor_layer := TileMapLayer.new()
	floor_layer.name = "Floor"
	floor_layer.tile_set = TILESET
	floor_layer.z_index = -10
	var walk := {}
	for r in world_layout.places:
		for x in range(r.x, r.x + r.w):
			for y in range(r.y, r.y + r.h):
				walk[Vector2i(x, y)] = true
	for p in world_layout.paths:
		var pts: Array = p.points
		for i in range(pts.size() - 1):
			var a := Vector2i(pts[i].x, pts[i].y)
			var b := Vector2i(pts[i + 1].x, pts[i + 1].y)
			var step := (b - a).sign()
			var c := a
			while true:
				for ox in range(-CORRIDOR, CORRIDOR + 1):
					for oy in range(-CORRIDOR, CORRIDOR + 1):
						walk[c + Vector2i(ox, oy)] = true
				if c == b:
					break
				c += step
	for cell in walk:
		floor_layer.set_cell(cell, 0, FLOOR_TILE)
	add_child(floor_layer)

	# Walls: a solid ring around the walkable cells (the tile carries collision).
	var walls := TileMapLayer.new()
	walls.name = "Walls"
	walls.tile_set = TILESET
	for cell in walk:
		for d in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN, Vector2i(1, 1), Vector2i(-1, -1), Vector2i(1, -1), Vector2i(-1, 1)]:
			var n: Vector2i = cell + d
			if not walk.has(n):
				walls.set_cell(n, 0, WALL_TILE)
	add_child(walls)

	var things := Node2D.new()
	things.name = "ContinuumThings"
	things.y_sort_enabled = true
	add_child(things)

	# Place names, top-left of each square.
	var by_place := {}
	for p in world.body.places:
		by_place[p.id] = p
	for r in world_layout.places:
		var lbl := _label(ContinuumApi.safe_text(by_place[r.place].get("name", r.place), 40), 8, Color(1, 0.93, 0.8))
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
				var lbl := _label(ContinuumApi.safe_text(t.get("name", t.id), 28), 6, Color(1, 1, 1, 0.9))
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
			var lbl := _label(ContinuumApi.safe_text(door.link.get("description", "Another world"), 32) + " (another world)", 6, Color(0.7, 0.9, 1))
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
