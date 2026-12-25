extends ProgressBar

## The progress bar showed in the game UI.

signal reached_zero

func change_value_to(new_value):
    value = new_value
    
func add_value(amount):
    value += amount

# No timer decay anymore: ScoreManager drives this bar as goal progress
# (score toward the level target). The reached_zero signal is kept for
# compatibility but is no longer emitted by gameplay.

func _on_value_changed(v):
    if v <= 1:
        reached_zero.emit()
