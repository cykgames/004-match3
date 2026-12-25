extends Node2D

## Candy-Crush level manager: owns the current LevelDefs definition,
## tracks score / collect progress / remaining moves / per-level goal
## stats, drives the HUD (progress bar = goal completion, Moves + Goal
## labels) and judges clear/fail when the grid reports
## match_resolution_finished.
##
## Goal stats (docs/design/variations.md): specials_created, cascade_moves
## (moves whose cascade reached depth >= 2), chain_specials (specials
## fired by chain expansion), best_move_score (highest single-move
## score), special_combos (special+special swaps).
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
var _stats: Dictionary = {}
var _move_score: int = 0
var _move_combo_max: int = 0


func _ready():
	Events.piece_scored.connect(self.on_piece_scored)
	Events.piece_type_matched.connect(self.on_piece_type_matched)
	Events.move_used.connect(self.on_move_used)
	Events.match_resolution_finished.connect(self.on_match_resolution_finished)
	if Events.has_signal("level_changed"):
		Events.level_changed.connect(self._start_level)
	if Events.has_signal("special_created"):
		Events.special_created.connect(self._on_special_created)
	if Events.has_signal("chain_reacted"):
		Events.chain_reacted.connect(self._on_chain_reacted)
	if Events.has_signal("special_combo"):
		Events.special_combo.connect(self._on_special_combo)
	if Events.has_signal("combo_changed"):
		Events.combo_changed.connect(self._on_combo_changed)
	if Events.has_signal("combo_ended"):
		Events.combo_ended.connect(self._on_combo_ended)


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
	_move_score = 0
	_move_combo_max = 0
	_stats = {
		"specials_created": 0,
		"cascade_moves": 0,
		"chain_specials": 0,
		"best_move_score": 0,
		"special_combos": 0,
		"type_counts": {},
		"pool": (_def.get("pool", []) as Array).duplicate(),
	}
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
	_move_score += amount
	Events.current_score = _level_score
	if score != null:
		score.add_score(amount)
	_update_progress()


func on_piece_type_matched(counts: Dictionary) -> void:
	for t in counts:
		_collected[t] = int(_collected.get(t, 0)) + int(counts[t])
		var tc: Dictionary = _stats.get("type_counts", {})
		tc[t] = int(tc.get(t, 0)) + int(counts[t])
		_stats["type_counts"] = tc
	_update_goal_label()


func on_move_used(remaining: int) -> void:
	_moves_left = remaining
	if _move_score > int(_stats.get("best_move_score", 0)):
		_stats["best_move_score"] = _move_score
	_move_score = 0
	_update_moves_label()
	if button != null:
		button.disabled = _moves_left <= 0


func _on_special_created(_kind: int, _piece_type: int) -> void:
	_stats["specials_created"] = int(_stats.get("specials_created", 0)) + 1
	_update_goal_label()


func _on_chain_reacted(count: int, _max_wave: int) -> void:
	_stats["chain_specials"] = int(_stats.get("chain_specials", 0)) + count
	_update_goal_label()


func _on_special_combo(_kind_a: int, _kind_b: int) -> void:
	_stats["special_combos"] = int(_stats.get("special_combos", 0)) + 1
	_update_goal_label()


## combo_changed carries the 0-based wave index; depth >= 2 means the
## value reached >= 1. combo_ended closes the move's cascade window.
func _on_combo_changed(value: int) -> void:
	_move_combo_max = maxi(_move_combo_max, int(value))


func _on_combo_ended(_amount: int) -> void:
	if _move_combo_max >= 1:
		_stats["cascade_moves"] = int(_stats.get("cascade_moves", 0)) + 1
	_move_combo_max = 0
	_update_goal_label()


## End-of-cascade judgement: clear when score + collect + special goals
## are met, fail when the move budget is spent without meeting them.
func on_match_resolution_finished() -> void:
	if not _level_active or _def.is_empty():
		return
	if LevelDefs.is_goal_met(_def, _level_score, _collected, _stats):
		_level_active = false
		Events.level_cleared.emit(Events.current_level,
			LevelDefs.star_count(_def, _level_score), _level_score)
	elif _moves_left <= 0:
		_level_active = false
		Events.level_failed.emit(Events.current_level, _level_score)


func _update_progress() -> void:
	if progress == null or _def.is_empty():
		return
	var frac := LevelDefs.goal_progress(_def, _level_score, _collected, _stats)
	progress.value = clampf(100.0 * frac, 0.0, 100.0)


func _update_moves_label() -> void:
	if moves_label != null:
		moves_label.text = "Moves %d" % _moves_left


func _update_goal_label() -> void:
	if goal_label == null or _def.is_empty():
		return
	goal_label.text = "Goal: " + LevelDefs.goal_text(_def, _stats)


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