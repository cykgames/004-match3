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

func show_text(text: String, at: Vector2, _combo: int = 0) -> void:
	if _busy:
		return
	_busy = true
	score_label.text = text
	position = at
	modulate = Color(1, 1, 1, 0.9)
	visible = true
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween = create_tween().set_parallel(true)
	_tween.tween_property(self, "position", at + Vector2(0.0, -RISE_PX), FADE_SEC)
	_tween.tween_property(self, "modulate:a", 0.0, FADE_SEC)
	_tween.finished.connect(_on_finished)

func _on_finished() -> void:
	_busy = false
	visible = false
