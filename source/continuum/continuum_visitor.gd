class_name ContinuumVisitor
extends Node2D
## A player from another game standing in the shared room. Light and non-interactive:
## no body, no collision, not a Character, never saved. The world server drives it
## through the zone's ReplicatedPropsContainer (:position, :display_name, :flipped)
## and `rp_act`; clients only draw it. Empty display_name = slot unused (hidden).

const FRAMES := preload("res://source/common/gameplay/characters/sprite_frames/rogue.tres")
const TINT := Color(0.75, 0.88, 1.0, 0.9)

var display_name: String = "":
	set(v):
		display_name = v
		visible = not v.is_empty()
		if _label:
			_label.text = v
		_snap = true
var flipped: bool = false:
	set(v):
		flipped = v
		if _sprite:
			_sprite.flip_h = v

var _target: Vector2
var _snap := true
var _sprite: AnimatedSprite2D
var _label: Label


func _init() -> void:
	visible = false
	_sprite = AnimatedSprite2D.new()
	_sprite.sprite_frames = FRAMES
	_sprite.modulate = TINT
	_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_child(_sprite)
	_label = Label.new()
	_label.add_theme_font_size_override("font_size", 7)
	_label.add_theme_color_override("font_color", Color(0.78, 0.9, 1))
	_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	_label.add_theme_constant_override("outline_size", 3)
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.position = Vector2(-60, 8)
	_label.size = Vector2(120, 12)
	_label.z_index = 20
	add_child(_label)
	_play(&"idle")


## Client: positions arrive here (ReplicatedPropsContainer's smoothing hook).
func net_apply_position(p: Vector2) -> void:
	_target = p
	if _snap or not visible:
		position = p
		_snap = false


func _process(delta: float) -> void:
	if multiplayer.has_multiplayer_peer() and multiplayer.is_server():
		return
	var moving := position.distance_to(_target) > 0.5
	if moving:
		position = position.lerp(_target, 1.0 - exp(-8.0 * delta))
	_play(&"run" if moving else &"idle")


## Client-visual op from the server: a visitor waved or jumped.
func rp_act(verb: String) -> void:
	var t := create_tween()
	t.tween_property(_sprite, "position:y", -10.0, 0.15).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	t.tween_property(_sprite, "position:y", 0.0, 0.2).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
	var pop := Label.new()
	pop.text = {"wave": "waves", "jump": "jumps"}.get(verb, verb)
	pop.add_theme_font_size_override("font_size", 7)
	pop.add_theme_color_override("font_outline_color", Color.BLACK)
	pop.add_theme_constant_override("outline_size", 3)
	pop.position = Vector2(-20, -34)
	pop.z_index = 21
	add_child(pop)
	var p := create_tween()
	p.tween_property(pop, "position:y", -48.0, 1.0)
	p.parallel().tween_property(pop, "modulate:a", 0.0, 1.0)
	p.tween_callback(pop.queue_free)


func _play(anim: StringName) -> void:
	if _sprite.sprite_frames.has_animation(anim) and _sprite.animation != anim:
		_sprite.play(anim)
