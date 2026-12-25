extends Node

## Holds global signals. Mainly used as a global event bus.

signal new_match_found(m)
signal piece_index_changed(piece: Piece)
signal piece_removed_from_poll(index: int)
signal swap_requested(a, b)
signal piece_scored(pontuation: int)
signal combo_started()
signal combo_changed(value)
signal combo_ended(amount)
signal medium_dificulty_reached
signal hard_dificulty_reached
signal shuffle_requested
signal game_over(score)
signal level_changed(level: int)
## Candy-Crush level flow: a successful swap (or a shuffle) consumes one
## move; move_used carries the remaining budget. piece_type_matched
## carries {piece_type: count} cleared in one match batch.
## match_resolution_finished fires at the end of grid.try_next_match()
## (after cascades settle) so ScoreManager can judge clear/fail.
## level_cleared / level_failed end the level; main.gd shows the result.
signal move_used(remaining: int)
signal piece_type_matched(counts: Dictionary)
signal match_resolution_finished()
signal level_cleared(level: int, stars: int, score: int)
signal level_failed(level: int, score: int)

# todo: remove all of them and work with signals.
## Gobal variables.
var current_level = 1
var current_score: int = 0
var input_locket = false
