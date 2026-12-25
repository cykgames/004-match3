extends Control

## Candy-Crush level result overlay: shown by main.gd on
## Events.level_cleared / level_failed. Shows star rating (clear only),
## the level score, and Next (clear only) / Retry / Menu actions.
## main.gd owns scene switching; this overlay only delegates.

@onready var title_label: Label = $Background/MarginContainer/VBoxContainer/TitleLabel
@onready var stars_label: Label = $Background/MarginContainer/VBoxContainer/StarsLabel
@onready var score_label: Label = $Background/MarginContainer/VBoxContainer/ScoreLabel
@onready var next_button: Button = $Background/MarginContainer/VBoxContainer/Next

var _cleared := false
var _level := 1
var _stars := 0
var _score_value := 0


func init(cleared: bool, level: int, stars: int, score: int) -> void:
	_cleared = cleared
	_level = level
	_stars = stars
	_score_value = score


func _ready() -> void:
	title_label.text = "Level Clear!" if _cleared else "Out of Moves"
	stars_label.text = ("★".repeat(_stars) + "☆".repeat(maxi(0, 3 - _stars))) if _cleared else "☆☆☆"
	score_label.text = "Level %d  Score %d" % [_level, _score_value]
	next_button.visible = _cleared


func _on_next_pressed() -> void:
	var m = get_parent()
	if m != null and m.has_method("start_level"):
		m.start_level(_level + 1)


func _on_retry_pressed() -> void:
	var m = get_parent()
	if m != null and m.has_method("start_level"):
		m.start_level(_level)


func _on_menu_pressed() -> void:
	var m = get_parent()
	if m != null and m.has_method("back_to_menu"):
		m.back_to_menu()
	else:
		queue_free()
