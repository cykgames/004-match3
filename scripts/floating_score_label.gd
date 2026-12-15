extends Node2D

## Pooled floating score/combo popup. Reused via show_text(); never frees
## itself (the old self-freeing version allocated a node per popup). Rises
## and fades quickly so it never lingers over cleared cells. Audio blips
## are owned by FxPool (one per match event, not per popup).

const RISE_PX = 20.0
const FADE_SEC = 0.35

@onready var score_label: Label = $ScoreLabel
var _tween: Tween = null
var _busy := false
var _end_msec := 0

func show_text(text: String, at: Vector2, _combo: int = 0) -> void:
	# Always (re)start: the pool decides which slot to reuse (explicit
	# replace policy), so this node never drops a request on its own.
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_busy = true
	_end_msec = Time.get_ticks_msec() + int(FADE_SEC * 1000.0)
	score_label.text = text
	position = at
	modulate = Color(1, 1, 1, 0.9)
	visible = true
	_tween = create_tween().set_parallel(true)
	_tween.tween_property(self, "position", at + Vector2(0.0, -RISE_PX), FADE_SEC)
	_tween.tween_property(self, "modulate:a", 0.0, FADE_SEC)
	_tween.finished.connect(_on_finished)

func is_busy() -> bool:
	return _busy

## Milliseconds left in the current rise+fade (0 when idle). Used by the
## pool to pick the best slot to replace under overflow.
func remaining_ms() -> int:
	if not _busy:
		return 0
	return maxi(0, _end_msec - Time.get_ticks_msec())

## Hard reset (pool teardown): kill the tween, hide, mark idle.
func reset() -> void:
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_busy = false
	visible = false

func _on_finished() -> void:
	_busy = false
	visible = false
