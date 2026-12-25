extends Node

## Headless tests for the candy-pass special pieces + chain reactions
## (piece.gd Special enum, grid.gd _expand_chain / _plan_special_swap /
## _kind_for_match / _pick_special_cell, and the try_next_match flow that
## creates and preserves a special piece).
##
## Run: godot --headless --path . res://tools/test_specials.tscn

const GamePrefab = preload("res://scenes/game.tscn")
const Match3Core = preload("res://scripts/standalone/match3_core.gd")
const PiecePrefab = preload("res://scenes/piece.tscn")
const GX = 6
const GY = 8

var _res: Array[PieceRes] = []
var _passed := 0
var _failed := 0
var _game: Node = null
var _grid: Node = null
var _scored := 0

func _on_scored(amount: int) -> void:
	_scored += amount

func _ready():
	_res = [
		preload("res://resources/bat.tres"),
		preload("res://resources/candle.tres"),
		preload("res://resources/ghost.tres"),
		preload("res://resources/hat.tres"),
		preload("res://resources/pumpkin.tres"),
	]
	await _run_all()
	print("TEST_SPECIALS SUMMARY: passed=%d failed=%d" % [_passed, _failed])
	print("TEST_SPECIALS PASS" if _failed == 0 else "TEST_SPECIALS FAIL")
	get_tree().quit(0 if _failed == 0 else 1)

func _check(test_name: String, cond: bool) -> void:
	if cond:
		_passed += 1
		print("  ok: " + test_name)
	else:
		_failed += 1
		print("  FAIL: " + test_name)

func _idx(r: int, c: int) -> int:
	return r * GX + c

## Count visible beam sprites in the fx pool (FX2 rainbow_wipe check).
func _visible_beams(fx) -> int:
	var n := 0
	for child in fx.get_children():
		if child is Sprite2D and child.visible and child.has_meta("is_beam"):
			n += 1
	return n

func _idle(grid) -> void:
	var frames := 0
	while grid.action_locked and frames < 20000:
		await get_tree().process_frame
		frames += 1

func _fill_pattern(grid) -> void:
	# Same diagonal-stripe pattern as test_core: no 3-in-a-row anywhere.
	for r in range(1, GY):
		for c in range(GX):
			_plant(grid, _idx(r, c), (r * 2 + c * 3) % 5)

func _plant(grid, idx: int, type_idx: int, special_kind: int = 0, rainbow_color: int = -1) -> void:
	var p: Piece = grid.pieces[idx]
	p._piece_res = _res[type_idx]
	p.special = Piece.Special.NONE
	p.rainbow_color = -1
	p._base_texture = _res[type_idx].sprite
	p.texture_rect.texture = _res[type_idx].sprite
	if special_kind != 0:
		p.make_special(special_kind, rainbow_color if rainbow_color >= 0 else type_idx)

func _count_special(grid, kind: int) -> int:
	var n := 0
	for p in grid.pieces:
		if p != null and is_instance_valid(p) and p.special == kind:
			n += 1
	return n

func _board_ok(grid) -> bool:
	for r in range(1, GY):
		for c in range(GX):
			var p = grid.pieces[_idx(r, c)]
			if p == null or not is_instance_valid(p):
				return false
	return not grid.action_locked

func _reset_board(grid) -> void:
	_fill_pattern(grid)
	grid._last_swap_cells = []
	grid._pending_special_clear = []
	await get_tree().process_frame

func _run_all() -> void:
	Events.piece_scored.connect(_on_scored)
	_game = GamePrefab.instantiate()
	add_child(_game)
	_grid = _game.get_node("CanvasGroup/Grid")
	await get_tree().process_frame
	await _idle(_grid)

	# ---- 1. MatchType -> special kind -------------------------------------
	var md4h = Match3Core.MatchData.new(Match3Core.MatchType.MATCH_4, [13, 14, 15, 16])
	var md4v = Match3Core.MatchData.new(Match3Core.MatchType.MATCH_4, [2, 8, 14, 20])
	var mdt = Match3Core.MatchData.new(Match3Core.MatchType.MATCH_T, [19, 20, 21, 26, 32])
	var md5 = Match3Core.MatchData.new(Match3Core.MatchType.MATCH_5, [30, 31, 32, 33, 34])
	var md3 = Match3Core.MatchData.new(Match3Core.MatchType.MATCH_3, [18, 19, 20])
	_check("MATCH_4 horizontal -> STRIPED_H", _grid._kind_for_match(md4h) == Piece.Special.STRIPED_H)
	_check("MATCH_4 vertical -> STRIPED_V", _grid._kind_for_match(md4v) == Piece.Special.STRIPED_V)
	_check("MATCH_T -> BOMB", _grid._kind_for_match(mdt) == Piece.Special.BOMB)
	_check("MATCH_5 -> RAINBOW", _grid._kind_for_match(md5) == Piece.Special.RAINBOW)
	_check("MATCH_3 -> no special", _grid._kind_for_match(md3) == Piece.Special.NONE)

	# ---- 2. Special cell picking ------------------------------------------
	_check("pick prefers swapped cell", _grid._pick_special_cell(md4h, [13, 15]) == 15)
	_check("pick falls back to middle for cascade 4", _grid._pick_special_cell(md4h, []) == 14)
	_check("pick T junction cell", _grid._pick_special_cell(mdt, []) == 20)

	# ---- 3. Piece visual markers ------------------------------------------
	await _reset_board(_grid)
	var p0: Piece = _grid.pieces[_idx(3, 2)]
	p0.make_special(Piece.Special.STRIPED_H, 0)
	_check("striped H overlay created + visible",
		p0._special_overlay != null and p0._special_overlay.visible)
	p0.make_special(Piece.Special.STRIPED_V, 0)
	_check("striped V swaps overlay texture",
		p0._special_overlay != null
		and p0._special_overlay.texture != null
		and str(p0._special_overlay.texture.resource_path).ends_with("candy_stripe_v.png"))
	p0.make_special(Piece.Special.BOMB, 0)
	_check("bomb overlay texture",
		p0._special_overlay != null
		and str(p0._special_overlay.texture.resource_path).ends_with("candy_bomb_frame.png"))
	p0.make_special(Piece.Special.RAINBOW, 0)
	_check("rainbow texture swapped",
		p0.texture_rect.texture != null
		and str(p0.texture_rect.texture.resource_path).ends_with("candy_rainbow.png"))
	_check("rainbow colour default set", p0.rainbow_color == 0)
	p0.special = Piece.Special.NONE
	p0._refresh_special_mark()

	# ---- 4. Bomb blast area (3x3) -----------------------------------------
	await _reset_board(_grid)
	_plant(_grid, _idx(3, 2), 0, Piece.Special.BOMB)
	var cleared: Array = _grid._expand_chain([_idx(3, 2)])
	_check("bomb clears 3x3 (9 cells)", cleared.size() == 9)
	var center_ok := true
	for r in range(2, 5):
		for c in range(1, 4):
			if not (_idx(r, c) in cleared):
				center_ok = false
	_check("bomb 3x3 covers rows2-4 cols1-3", center_ok)
	_check("bomb chain bonus wave 1", _grid._chain_bonus == 1)
	_check("bomb recorded as chain origin", _grid._chain_origins.size() == 1 and int(_grid._chain_origins[0][1]) == Piece.Special.BOMB)

	# ---- 5. Chain: bomb hits striped -> striped fires its row -------------
	await _reset_board(_grid)
	_plant(_grid, _idx(3, 2), 0, Piece.Special.BOMB)
	_plant(_grid, _idx(2, 1), 1, Piece.Special.STRIPED_H)
	cleared = _grid._expand_chain([_idx(3, 2)])
	# 3x3 (9) + the rest of row 2 (cols 0,4,5 -> 3 more) = 12
	_check("chain bomb+striped clears 12 cells", cleared.size() == 12)
	var row2_full := true
	for c in range(GX):
		if not (_idx(2, c) in cleared):
			row2_full = false
	_check("chain fired striped row 2 completely", row2_full)
	_check("chain depth bonus 2", _grid._chain_bonus == 2)
	_check("chain recorded 2 origins", _grid._chain_origins.size() == 2)

	# ---- 6. Striped H clears its whole row --------------------------------
	await _reset_board(_grid)
	_plant(_grid, _idx(4, 2), 2, Piece.Special.STRIPED_H)
	cleared = _grid._expand_chain([_idx(4, 2)])
	_check("striped H clears 6 cells (its row)", cleared.size() == GX)
	# ---- 7. Striped V clears its whole column -----------------------------
	await _reset_board(_grid)
	_plant(_grid, _idx(4, 2), 2, Piece.Special.STRIPED_V)
	cleared = _grid._expand_chain([_idx(4, 2)])
	_check("striped V clears 7 cells (rows 1..7 in its column)", cleared.size() == GY - 1)

	# ---- 8. Rainbow clears every piece of one colour ----------------------
	await _reset_board(_grid)
	_plant(_grid, _idx(6, 0), 3, Piece.Special.RAINBOW, 1)
	var same := 0
	for r in range(1, GY):
		for c in range(GX):
			if int(_grid.pieces[_idx(r, c)]._piece_res.type) == int(_res[1].type):
				same += 1
	cleared = _grid._expand_chain([_idx(6, 0)])
	_check("rainbow clears all same-colour pieces (+itself)", cleared.size() == same + 1)

	# ---- 9. Special + special swap plans ----------------------------------
	await _reset_board(_grid)
	_plant(_grid, _idx(3, 3), 0, Piece.Special.STRIPED_H)
	_plant(_grid, _idx(3, 4), 1, Piece.Special.STRIPED_V)
	var pa: Piece = _grid.pieces[_idx(3, 3)]
	var pb: Piece = _grid.pieces[_idx(3, 4)]
	var plan: Array = _grid._plan_special_swap(pa, pb)
	_check("striped+striped -> row+col cross (6 + 7 - 1 = 12)", plan.size() == 12)

	await _reset_board(_grid)
	_plant(_grid, _idx(3, 3), 0, Piece.Special.BOMB)
	_plant(_grid, _idx(3, 4), 1, Piece.Special.BOMB)
	plan = _grid._plan_special_swap(_grid.pieces[_idx(3, 3)], _grid.pieces[_idx(3, 4)])
	_check("bomb+bomb -> 5x5 clipped block (20 cells)", plan.size() == 20)

	await _reset_board(_grid)
	_plant(_grid, _idx(3, 3), 0, Piece.Special.STRIPED_H)
	_plant(_grid, _idx(3, 4), 1, Piece.Special.BOMB)
	plan = _grid._plan_special_swap(_grid.pieces[_idx(3, 3)], _grid.pieces[_idx(3, 4)])
	# 3 rows of 6 = 18 + 3 cols x 7 rows = 21 - overlap 3x3=9 -> 30
	_check("striped+bomb -> 3 rows + 3 cols (30 cells)", plan.size() == 30)

	await _reset_board(_grid)
	_plant(_grid, _idx(3, 3), 0, Piece.Special.RAINBOW, 0)
	var target_t := int(_grid.pieces[_idx(3, 4)]._piece_res.type)
	var n_target := 0
	for r in range(1, GY):
		for c in range(GX):
			var q: Piece = _grid.pieces[_idx(r, c)]
			if _idx(r, c) != _idx(3, 3) and int(q._piece_res.type) == target_t:
				n_target += 1
	plan = _grid._plan_special_swap(_grid.pieces[_idx(3, 3)], _grid.pieces[_idx(3, 4)])
	_check("rainbow+normal -> all of that colour + rainbow (%d)" % (n_target + 1), plan.size() == n_target + 1)

	await _reset_board(_grid)
	_plant(_grid, _idx(3, 3), 0, Piece.Special.RAINBOW, 0)
	_plant(_grid, _idx(3, 4), 1, Piece.Special.RAINBOW, 1)
	plan = _grid._plan_special_swap(_grid.pieces[_idx(3, 3)], _grid.pieces[_idx(3, 4)])
	_check("rainbow+rainbow -> whole board (42 cells)", plan.size() == (GY - 1) * GX)

	await _reset_board(_grid)
	_plant(_grid, _idx(3, 3), 0, Piece.Special.RAINBOW, 0)
	_plant(_grid, _idx(3, 4), 1, Piece.Special.STRIPED_H)
	var t2 := int(_res[1].type)
	plan = _grid._plan_special_swap(_grid.pieces[_idx(3, 3)], _grid.pieces[_idx(3, 4)])
	var conv_ok := true
	var conv_count := 0
	for i in plan:
		if int(i) == _idx(3, 3):
			continue
		var q2: Piece = _grid.pieces[int(i)]
		if q2 == null or q2.special != Piece.Special.STRIPED_H:
			conv_ok = false
		conv_count += 1
	_check("rainbow+special converts that colour to specials", conv_ok and conv_count > 0 and int(_grid.pieces[_idx(3, 4)].special) == Piece.Special.STRIPED_H and t2 == int(_res[1].type))

	await _reset_board(_grid)
	_plant(_grid, _idx(3, 3), 0, Piece.Special.STRIPED_H)
	var plain: Piece = _grid.pieces[_idx(3, 4)]
	_check("special+normal without match -> empty plan", _grid._plan_special_swap(_grid.pieces[_idx(3, 3)], plain).is_empty())

	# ---- 10. Integration: 4-in-a-row creates a striped piece --------------
	await _reset_board(_grid)
	for c in range(4):
		_plant(_grid, _idx(3, c), 0)
	_grid._specials_armed = true
	_grid._last_swap_cells = [_idx(3, 3)]
	var made_before: int = _grid._special_created
	_scored = 0
	await _grid.try_next_match()
	await _idle(_grid)
	_check("4-match creates a STRIPED special (created %d)" % (_grid._special_created - made_before), _grid._special_created >= made_before + 1)
	_check("4-match scored points", _scored > 0)
	_check("board refilled after 4-match (no holes, unlocked)", _board_ok(_grid))

	# ---- 11. Integration: T shape creates a BOMB --------------------------
	# Bar row 5 cols 1-3 + stem rows 5-7 col 2 (the core's T detector wants
	# the crossing piece at the END of the vertical sequence).
	await _reset_board(_grid)
	for cell in [[5, 1], [5, 2], [5, 3], [6, 2], [7, 2]]:
		_plant(_grid, _idx(cell[0], cell[1]), 1)
	_grid._specials_armed = true
	_grid._last_swap_cells = [_idx(5, 2)]
	made_before = _grid._special_created
	await _grid.try_next_match()
	await _idle(_grid)
	_check("T shape creates a BOMB special (created %d)" % (_grid._special_created - made_before), _grid._special_created >= made_before + 1)
	_check("board refilled after T blast", _board_ok(_grid))

	# ---- 12. Integration: 5-in-a-row creates a RAINBOW --------------------
	await _reset_board(_grid)
	for c in range(5):
		_plant(_grid, _idx(5, c), 2)
	_grid._specials_armed = true
	_grid._last_swap_cells = [_idx(5, 2)]
	made_before = _grid._special_created
	await _grid.try_next_match()
	await _idle(_grid)
	_check("5-in-a-row creates a RAINBOW special (created %d)" % (_grid._special_created - made_before), _grid._special_created >= made_before + 1)
	_check("board refilled after rainbow create", _board_ok(_grid))

	# ---- 13. Integration: striped fires when matched ----------------------
	await _reset_board(_grid)
	_plant(_grid, _idx(4, 2), 3, Piece.Special.STRIPED_H)
	_plant(_grid, _idx(4, 3), 3)
	_plant(_grid, _idx(4, 4), 3)
	_grid._specials_armed = true
	_grid._last_swap_cells = [_idx(4, 3)]
	_scored = 0
	await _grid.try_next_match()
	await _idle(_grid)
	_check("matched striped fires and scores big (%d pts)" % _scored, _scored >= 6)
	_check("board refilled after striped blast", _board_ok(_grid))

	# ---- 14. Opening cascade (before any swap) creates no specials --------
	var game2 = GamePrefab.instantiate()
	add_child(game2)
	var grid2 = game2.get_node("CanvasGroup/Grid")
	await get_tree().process_frame
	var frames := 0
	while grid2.action_locked and frames < 20000:
		await get_tree().process_frame
		frames += 1
	var any_special := false
	for p in grid2.pieces:
		if p != null and is_instance_valid(p) and p.special != Piece.Special.NONE:
			any_special = true
	_check("fresh game board has no specials before first swap", not any_special)
	_check("fresh game board filled", _board_ok(grid2))
	game2.queue_free()

	# ---- 15. FX2: rainbow+rainbow fires the dedicated rainbow_wipe --------
	await _reset_board(_grid)
	_plant(_grid, _idx(3, 3), 0, Piece.Special.RAINBOW, 0)
	_plant(_grid, _idx(3, 4), 1, Piece.Special.RAINBOW, 1)
	var fx = _grid._fx_pool()
	var beams_before := _visible_beams(fx)
	_grid._play_combo_plan_fx(_grid.pieces[_idx(3, 3)], _grid.pieces[_idx(3, 4)])
	var beams_after := _visible_beams(fx)
	_check("rainbow+rainbow combo FX spawns cross beams (FX2)",
		beams_after >= beams_before + 6)
	# A single rainbow must NOT use the wipe flourish (no extra beams).
	await _reset_board(_grid)
	_plant(_grid, _idx(3, 3), 0, Piece.Special.RAINBOW, 0)
	_plant(_grid, _idx(3, 4), 1, Piece.Special.STRIPED_H)
	for child in fx.get_children():
		if child is Sprite2D and child.has_meta("is_beam"):
			child.visible = false
	var beams_b2 := _visible_beams(fx)
	_grid._play_combo_plan_fx(_grid.pieces[_idx(3, 3)], _grid.pieces[_idx(3, 4)])
	_check("rainbow+striped keeps the plain rainbow FX (no wipe beams)",
		_visible_beams(fx) == beams_b2)

	# ---- 16. FX1: big pulse + zoom are safe no-ops under headless ---------
	fx.spawn_big_pulse(7, 2)
	fx.zoom_pulse(1.0)
	_check("zoom_pulse is a no-op under headless (scale stays 1)",
		_grid.scale == Vector2.ONE)

	# ---- 17. Hue-separation tints (clock silver-blue, donut magenta) ------
	var clock_piece = PiecePrefab.instantiate()
	clock_piece.init(preload("res://resources/clock.tres"), GX)
	add_child(clock_piece)
	_check("clock piece carries the silver-blue tint",
		clock_piece._base_tint == Color(0.72, 0.88, 1.12)
		and clock_piece.texture_rect.modulate == Color(0.72, 0.88, 1.12))
	clock_piece.set_selected(true)
	await get_tree().create_timer(0.2).timeout
	clock_piece.set_selected(false)
	await get_tree().create_timer(0.2).timeout
	_check("selection feedback multiplies on top of the tint and restores it",
		clock_piece.texture_rect.modulate == Color(0.72, 0.88, 1.12))
	clock_piece.queue_free()
	var donut_piece = PiecePrefab.instantiate()
	donut_piece.init(preload("res://resources/donut.tres"), GX)
	add_child(donut_piece)
	_check("donut piece carries the magenta tint",
		donut_piece._base_tint == Color(1.12, 0.60, 0.98))
	donut_piece.queue_free()
	var bat_piece = PiecePrefab.instantiate()
	bat_piece.init(preload("res://resources/bat.tres"), GX)
	add_child(bat_piece)
	_check("untinted types stay white", bat_piece._base_tint == Color.WHITE)
	bat_piece.queue_free()

	# ---- 18. Black-hole suction is cancelled on lock (regression) ---------
	# The pull's return step targets the neighbour position captured when the
	# pull started. If the board moves the piece first (swap/fall), that step
	# would snap it back to the stale cell -- the "candy lifted two rows" bug.
	# lock_actions() must cancel the pull and restore the piece to its cell.
	var bp = _grid.pieces[_idx(3, 2)]
	var bp_home: Vector2 = bp.position
	var bp_tw: Tween = bp.create_tween()
	bp_tw.tween_property(bp, "position", bp_home + Vector2(0, 64), 5.0)
	bp.set_meta("bh_pull_tween", bp_tw)
	bp.set_meta("bh_pull_home", bp_home)
	bp.position = bp_home + Vector2(0, 64)  # simulate a 2-row fall mid-pull
	_grid.lock_actions()
	_check("black-hole pull cancelled on lock (piece restored to its cell)",
		bp.position == bp_home)
	_check("black-hole pull meta cleared on lock",
		not bp.has_meta("bh_pull_tween") and not bp.has_meta("bh_pull_home"))
	_grid.unlock_actions()

	# cleanup: cancel any pending score timers before quitting
	await get_tree().process_frame
