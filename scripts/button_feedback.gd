extends Button

## Press feedback for bottom-bar buttons: release focus (touch) and play a
## quick scale pop so presses feel acknowledged. Replaces button_shuffle.gd
## (which only handled focus release on the Shuffle button).

var _base_scale := Vector2.ONE

func _ready() -> void:
	_base_scale = scale
	pressed.connect(_on_pressed)

func _on_pressed() -> void:
	release_focus()
	pivot_offset = size / 2.0
	var tw := create_tween()
	tw.tween_property(self, "scale", _base_scale * 0.94, 0.05)
	tw.tween_property(self, "scale", _base_scale, 0.09).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
