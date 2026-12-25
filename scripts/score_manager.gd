extends Node2D

## Candy-Crush level manager: owns the current LevelDefs definition,
## tracks score / collect progress / remaining moves, drives the HUD
## (progress bar = score toward target, Moves + Goal labels) and judges
## clear/fail when the grid reports match_resolution_finished.
##
## lose_level() is kept verbatim as a legacy path (pinned by
## tools/test_core.gd #11); gameplay no longer calls it -- levels end
## via Events.level_cleared / level_failed instead.

@export var progress: ProgressBar
@export var level: Label
@export var button: Button
@export var score: Label
@export var moves_label: Label
@export var goal_label: Label

var _def: Dictionary = {}
var _level_score: int = 0
var _collected: Dictionary = {}
var _moves_left: int = 0
var _level_active: bool = false

const _TYPE_NAMES := {1: "Bat", 2: "Candle", 3: "Ghost", 4: "Hat", 5: "Pumpkin",
	6: "Spider Web", 7: "Skull", 8: "Toad", 9: "Candy", 10: "Lightning"}


func _ready():
	Events.piece_scored.connect(self.on_piece_scored)
	Events.piece_type_matched.connect(self.on_piece_type_matched)
	Events.move_used.connect(self.on_move_used)
	Events.match_resolution_finished.connect(self.on_match_resolution_finished)
	if Events.has_signal("level_changed"):
		Events.level_changed.connect(self._start_level)


## Begin a level from its definition. Ignores level < 1 (legacy
## lose_level() emits level_changed(-1) for the game-over path).
func _start_level(lvl: int) -> void:
	if lvl < 1:
		return
	_def = LevelDefs.get_level(lvl)
	_level_score = 0
	_collected = {}
	_moves_left = int(_def.get("moves", 20))
	_level_active = true
	Events.current_score = 0
	if score != null:
		score.text = "0"
	if level != null:
		level.set_level(lvl)
	_update_moves_label()
	_update_goal_label()
	_update_progress()
	if button != null:
		button.disabled = _moves_left <= 0


func on_piece_scored(amount):
	_level_score += amount
	Events.current_score = _level_score
	if score != null:
		score.add_score(amount)
	_update_progress()


func on_piece_type_matched(counts: Dictionary) -> void:
	for t in counts:
		_collected[t] = int(_collected.get(t, 0)) + int(counts[t])
	_update_goal_label()


func on_move_used(remaining: int) -> void:
	_moves_left = remaining
	_update_moves_label()
	if button != null:
		button.disabled = _moves_left <= 0


## End-of-cascade judgement: clear when score + collect goals are met,
## fail when the move budget is spent without meeting them.
func on_match_resolution_finished() -> void:
	if not _level_active or _def.is_empty():
		return
	if LevelDefs.is_goal_met(_def, _level_score, _collected):
		_level_active = false
		Events.level_cleared.emit(Events.current_level,
			LevelDefs.star_count(_def, _level_score), _level_score)
	elif _moves_left <= 0:
		_level_active = false
		Events.level_failed.emit(Events.current_level, _level_score)


func _update_progress() -> void:
	if progress == null or _def.is_empty():
		return
	var target := int(_def.get("target_score", 1))
	progress.value = clampf(100.0 * float(_level_score) / float(maxi(1, target)), 0.0, 100.0)


func _update_moves_label() -> void:
	if moves_label != null:
		moves_label.text = "Moves %d" % _moves_left


func _update_goal_label() -> void:
	if goal_label == null or _def.is_empty():
		return
	var parts := ["Score %d/%d" % [_level_score, int(_def.get("target_score", 0))]]
	for t in _def.get("collect", {}):
		parts.append("%s %d/%d" % [str(_TYPE_NAMES.get(t, "Piece %d" % t)),
			int(_collected.get(t, 0)), int(_def["collect"][t])])
	goal_label.text = "Goal: " + "  +  ".join(parts)


## Legacy path (test_core #11): decrement the level counter and end the
## game at -1. Not used by level play anymore.
func lose_level():
	Events.current_level -= 1
	if Events.current_level == -1:
		print("Game Over")
		Events.game_over.emit(int(score.text))
	level.set_level(Events.current_level)
	Events.level_changed.emit(Events.current_level)
	button.disabled = Events.current_level <= 0


func _on_btn_shuffle_pressed():
	if Events.input_locket:
		return
	# Shuffle costs one move; the grid consumes it and re-resolves.
	Events.shuffle_requested.emit()
