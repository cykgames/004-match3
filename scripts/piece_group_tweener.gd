extends Node
class_name PieceGroupTweener

## Handle tween animations for a group of pieces.
## Can only handle 1 animations per time. Calling it
## twice will generates and assertion errors.
## Insted, it should be await for animations to finish.

signal animate_score_finished
signal animate_position_finished
const ScoreSound = preload("res://assets/audio/score.mp3")
const SCORE_DURATION_SEC = 0.1
const MAX_COMBO_PITCH = 5
const POSITION_DURATION_SEC = 0.1
var _active_count = 0

func any_animation_playing():
    return _active_count > 0

func animate_score(pieces: Array, multiplier, combo):
    assert(not pieces.is_empty(), "At least one piece is required.")
    assert(_active_count == 0, "Other animation is playing.")
    # One pop sound per cleared group (was one per piece: 20 pieces of a
    # special blast used to spam the same blip on top of itself).
    _play_score_sound(combo)
    for p in pieces:
        var t = get_tree().create_tween()
        # Candy-pop beat: tiny swell then shrink to nothing.
        t.tween_property(p, "scale", Vector2(1.18, 1.18), 0.045)
        t.tween_property(p, "scale", Vector2(0, 0), 0.075)
        _active_count += 1
        t.connect("finished", func():
            p.on_score(multiplier)
            await get_tree().create_timer(0.2).timeout
            _active_count -= 1
            if _active_count == 0: animate_score_finished.emit()
        )

## Score blip via the pooled FxPool (no per-score AudioStreamPlayer
## allocation). Headless runs use the Dummy audio driver; the pool skips
## audio there. The old per-piece numeric popup stays removed: it lingered
## over cleared cells mid-cascade and read as a broken gray tile.
func _play_score_sound(combo: int) -> void:
    var fx = get_tree().get_first_node_in_group("fx_pool")
    if fx != null and fx.has_method("play_score_blip"):
        fx.play_score_blip(combo)

func animate_position(pieces: Array, len_x: int, spacement: int, sprite_size: int):
    if _active_count != 0: return
    assert(not pieces.is_empty(), "At least one piece is required.")
    assert(_active_count == 0, "Other animation is playing.")
    for p in pieces:
        var t = get_tree().create_tween()
        var p_row = int(p.next_index / len_x)
        var p_col = p.next_index % len_x
        var p_pos = Vector2(p_col * (sprite_size + spacement), p_row * (sprite_size + spacement))
        t.tween_property(p, "position", p_pos, POSITION_DURATION_SEC)
        _active_count += 1
        t.connect("finished", func():
            _active_count -= 1
            p.index = p.next_index
            p.next_index = -1
            if _active_count == 0: animate_position_finished.emit()
        )
