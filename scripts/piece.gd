extends Node2D
class_name Piece

## Represents a piece. Mostly handle data, only.

const GlowFx = preload("res://fx/glow_fx.gd")

## Candy-Crush-style special piece kinds. 4-in-a-row -> striped (clears its
## row / column), T/L shape -> bomb (3x3 area blast, chain-triggers specials),
## 5-in-a-row -> rainbow (color bomb: clears every piece of one color).
enum Special { NONE = 0, STRIPED_H = 1, STRIPED_V = 2, BOMB = 3, RAINBOW = 4 }

const OVERLAY_TEXTURES := {
	Special.STRIPED_H: "res://assets/drawables/candy/candy_stripe_h.png",
	Special.STRIPED_V: "res://assets/drawables/candy/candy_stripe_v.png",
	Special.BOMB: "res://assets/drawables/candy/candy_bomb_frame.png",
}
const RAINBOW_TEXTURE := "res://assets/drawables/candy/candy_rainbow.png"
const OVERLAY_SHADER := "res://fx/special_overlay.gdshader"

## Hue-separation tints (2026-12-25): two pairs collided in hue inside the
## same chapter pools (sun/clock both gold, cat/donut both orange-pink).
## Programmatic modulate tint instead of new PNGs: clock -> cool silver-blue,
## donut -> vivid magenta-pink. Components > 1.0 are valid (brighten).
const TYPE_TINTS := {
	PieceRes.PieceType.CLOCK: Color(0.72, 0.88, 1.12),
	PieceRes.PieceType.DONUT: Color(1.12, 0.60, 0.98),
}

@export var _piece_res: PieceRes
@onready var label_index = $Debug_index
@onready var texture_rect = $TextureRect
signal piece_clicked(piece: Piece)
## dir = dominant swipe axis as a one-cell grid step (x column, y row).
signal piece_swiped(piece: Piece, dir: Vector2i)
signal action_animation_finished
var _interactable: bool = true
var _grid_size_x: int
var next_index = -1
var used = false
## Special kind (Piece.Special). NONE for a plain candy.
var special: int = Special.NONE
## For RAINBOW: the piece type it clears when triggered without a swap
## partner (-1 = fall back to its own _piece_res.type).
var rainbow_color: int = -1
## VFX pass: lazy single selection halo (created on first select, reused
## after; hidden on deselect so nothing lingers).
var _sel_halo: Sprite2D = null
## VFX pass 2: soft drop shadow under the piece (lazy, pooled per piece).
var _drop_shadow: Sprite2D = null
## Special marker overlay (stripes / bomb frame), lazily created and reused.
var _special_overlay: TextureRect = null
var _overlay_mask_material: ShaderMaterial = null
var _overlay_pulse: Tween = null
## Cached base (non-rainbow) texture so a rainbow conversion can be undone
## if ever needed and so the overlay mask always matches the candy body.
var _base_texture: Texture2D = null
## Per-type hue tint applied on top of the sprite (see TYPE_TINTS).
var _base_tint := Color.WHITE
## Slight token shrink so 27px candy bodies on a 32px cell keep a visible
## gap (candy-crush grid read) instead of touching their neighbours.
const PIECE_SCALE := 1.0

var index = -1:
	set(value):
		assert(_grid_size_x, "call init() first")
		index = value
		label_index.text = str(index)
		Events.piece_index_changed.emit(self)
		name = "piece_" + str(value)
		_interactable = index >= _grid_size_x


func init(piece_res: PieceRes, grid_size_x: int):
	self._piece_res = piece_res
	self._grid_size_x = grid_size_x

func _ready():
	assert(_piece_res, "call init() before instantiate")
	assert(label_index, "missing child label_index")
	texture_rect.texture = _piece_res.sprite
	# VFX pass 2: shaded sprite variant when present (generated once by
	# tools/gen_vfx2_pieces.py; flat original stays the fallback).
	var shaded := _piece_res.sprite.resource_path.get_file().get_basename()
	var vfx2_path := "res://assets/drawables/vfx2/%s.png" % shaded
	if ResourceLoader.exists(vfx2_path):
		texture_rect.texture = load(vfx2_path)
	_base_texture = texture_rect.texture
	# Hue-separation tint (TYPE_TINTS): applied once here; set_selected
	# multiplies on top of it so the tint survives selection feedback.
	_base_tint = TYPE_TINTS.get(int(_piece_res.type), Color.WHITE)
	texture_rect.modulate = _base_tint
	# 64px candy art must fit the 32px cell: without EXPAND_IGNORE_SIZE the
	# Control clamps its minimum size to the texture (64px) and pieces
	# overlap their neighbours.
	texture_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	texture_rect.pivot_offset = texture_rect.size / 2.0
	texture_rect.scale = Vector2(PIECE_SCALE, PIECE_SCALE)
	_ensure_drop_shadow()
	texture_rect.piece = self
	if special != Special.NONE:
		_refresh_special_mark()
	_start_black_hole_fx()

## Black-hole ambience (2026-12-25): slow accretion-disk spin + a periodic
## "suction" nudge that pulls orthogonal neighbours 3 px toward the hole.
## Quality-gated via the VisualFx autoload: full quality -> spin + pull,
## lite -> spin only, off -> nothing (adaptive quality already stepped down
## for slow devices). Tweens die with the node; the pull checks the grid's
## action lock so it never fights swap/fall animations.
var _bh_spin: Tween
var _bh_pull: Tween

func _start_black_hole_fx() -> void:
	if int(_piece_res.type) != int(PieceRes.PieceType.BLACK_HOLE):
		return
	var vfx := get_node_or_null("/root/VisualFx")
	var q: int = 2
	if vfx != null:
		q = vfx.quality()
	if q >= 1:
		_bh_spin = create_tween().set_loops()
		_bh_spin.tween_property(texture_rect, "rotation_degrees", 360.0, 14.0) \
			.set_trans(Tween.TRANS_LINEAR)
	if q >= 2:
		_bh_pull = create_tween().set_loops()
		_bh_pull.tween_interval(2.2)
		_bh_pull.tween_callback(_bh_pull_neighbors)

func _bh_pull_neighbors() -> void:
	var grid := get_parent()
	if grid == null or not ("pieces" in grid) or grid.action_locked:
		return
	var gsize: int = grid.grid_size_x
	for dir in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		var col: int = (index % gsize) + dir.x
		var row: int = int(index / gsize) + dir.y
		if col < 0 or col >= gsize or row < 0:
			continue
		var ni: int = row * gsize + col
		if ni < 0 or ni >= grid.pieces.size():
			continue
		var nb = grid.pieces[ni]
		if nb == null or not is_instance_valid(nb):
			continue
		var toward: Vector2 = (position - nb.position).normalized() * 3.0
		var tw: Tween = nb.create_tween()
		# Track the nudge so grid.lock_actions() can cancel it before a
		# swap/fall moves the piece. The return step below targets the
		# position captured here; if the piece moves first, that step would
		# snap it back to this stale cell (the "candy lifted two rows" bug).
		nb.set_meta("bh_pull_tween", tw)
		nb.set_meta("bh_pull_home", nb.position)
		tw.tween_property(nb, "position", nb.position + toward, 0.18)
		tw.tween_property(nb, "position", nb.position, 0.22)

## VFX pass 2: lazy soft blob shadow so pieces read as 3D tokens sitting
## in their cell. Created on first use (never during _ready churn), shared
## shadow texture from the fx kit, z_index -2 keeps it under everything.
func _ensure_drop_shadow() -> void:
	if _drop_shadow != null and is_instance_valid(_drop_shadow):
		return
	_drop_shadow = GlowFx.blob_shadow_2d(26.0, 0.38)
	_drop_shadow.z_index = -2
	_drop_shadow.position = Vector2(0, 11.0)
	add_child(_drop_shadow)

func is_special() -> bool:
	return special != Special.NONE

## Turn this piece into a special of `kind`. Re-entrant: calling it on an
## existing special re-marks it (rainbow conversion in grid.gd).
func make_special(kind: int, color_type: int = -1) -> void:
	special = kind
	if kind == Special.RAINBOW:
		rainbow_color = color_type if color_type >= 0 else int(_piece_res.type)
	_refresh_special_mark()

## Apply the visual marker for the current `special` kind. At most one
## overlay node is created per piece and reused; rainbow swaps the texture.
func _refresh_special_mark() -> void:
	if texture_rect == null:
		return
	if special == Special.RAINBOW:
		_set_overlay_kind(Special.NONE)
		if ResourceLoader.exists(RAINBOW_TEXTURE):
			texture_rect.texture = load(RAINBOW_TEXTURE)
		return
	if _base_texture != null:
		texture_rect.texture = _base_texture
	_set_overlay_kind(special)

func _set_overlay_kind(kind: int) -> void:
	if _special_overlay == null or not is_instance_valid(_special_overlay):
		if not OVERLAY_TEXTURES.has(kind):
			return
		_special_overlay = TextureRect.new()
		_special_overlay.name = "SpecialMark"
		_special_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
		_special_overlay.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_special_overlay.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		_special_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_overlay_mask_material = ShaderMaterial.new()
		_overlay_mask_material.shader = load(OVERLAY_SHADER)
		_overlay_mask_material.set_shader_parameter("mask_tex", _base_texture)
		texture_rect.add_child(_special_overlay)
	# Stripes are clipped to the candy silhouette (the shader mask); the
	# bomb frame is a glow ring that is DESIGNED to sit around the candy, so
	# it renders unmasked (otherwise only a thin inner rim survives).
	_special_overlay.material = null if kind == Special.BOMB else _overlay_mask_material
	if not OVERLAY_TEXTURES.has(kind):
		_special_overlay.visible = false
		_stop_overlay_pulse()
		return
	var path: String = OVERLAY_TEXTURES[kind]
	if ResourceLoader.exists(path):
		_special_overlay.texture = load(path)
	_special_overlay.visible = true
	_start_overlay_pulse()

func _start_overlay_pulse() -> void:
	_stop_overlay_pulse()
	if not is_inside_tree():
		return
	_overlay_pulse = create_tween().set_loops()
	_overlay_pulse.tween_property(_special_overlay, "modulate:a", 0.72, 0.55)
	_overlay_pulse.tween_property(_special_overlay, "modulate:a", 1.0, 0.55)

func _stop_overlay_pulse() -> void:
	if _overlay_pulse != null and _overlay_pulse.is_valid():
		_overlay_pulse.kill()
	_overlay_pulse = null

func on_score(multiplier):
	var score = _piece_res.points * multiplier
	Events.piece_scored.emit(int(score))
	return score

func set_selected(on: bool) -> void:
	# Tap-tap selection affordance (fun-review H3): brighten tint + ~10%
	# scale so the picked piece is obvious. Cleared before any swap/score
	# animation, so it never fights the piece tweener.
	texture_rect.pivot_offset = texture_rect.size / 2.0
	var target_scale := Vector2(PIECE_SCALE * 1.1, PIECE_SCALE * 1.1) if on else Vector2(PIECE_SCALE, PIECE_SCALE)
	var target_mod := _base_tint * Color(1.3, 1.3, 1.35) if on else _base_tint
	var tw := create_tween().set_parallel(true)
	tw.tween_property(texture_rect, "scale", target_scale, 0.08)
	tw.tween_property(texture_rect, "modulate", target_mod, 0.08)
	# VFX pass: soft warm halo behind the sprite (rim glow). Lazy-created
	# once per piece; z_index -1 keeps it under the piece texture.
	if on:
		if _sel_halo == null or not is_instance_valid(_sel_halo):
			_sel_halo = GlowFx.halo2d(Color(1.0, 0.78, 0.42, 0.5), 46.0)
			_sel_halo.z_index = -1
			add_child(_sel_halo)
		_sel_halo.visible = true
		_ensure_drop_shadow()
	elif _sel_halo != null:
		_sel_halo.visible = false
