extends Node2D
class_name Piece

## Represents a piece. Mostly handle data, only.

const GlowFx = preload("res://fx/glow_fx.gd")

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
## VFX pass: lazy single selection halo (created on first select, reused
## after; hidden on deselect so nothing lingers).
var _sel_halo: Sprite2D = null
## VFX pass 2: soft drop shadow under the piece (lazy, pooled per piece).
var _drop_shadow: Sprite2D = null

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
    _ensure_drop_shadow()
    texture_rect.piece = self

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

func on_score(multiplier):
    var score = _piece_res.points * multiplier
    Events.piece_scored.emit(int(score))
    return score

func set_selected(on: bool) -> void:
    # Tap-tap selection affordance (fun-review H3): brighten tint + ~10%
    # scale so the picked piece is obvious. Cleared before any swap/score
    # animation, so it never fights the piece tweener.
    texture_rect.pivot_offset = texture_rect.size / 2.0
    var target_scale := Vector2(1.1, 1.1) if on else Vector2.ONE
    var target_mod := Color(1.3, 1.3, 1.35) if on else Color.WHITE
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
