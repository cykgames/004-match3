extends Node

## Headless tests for the Candy-Crush level system (LevelDefs +
## ScoreManager clear/fail judgement + grid move budget).
##
## Run: godot --headless --path . res://tools/test_levels.tscn

const GamePrefab = preload("res://scenes/game.tscn")

var _passed := 0
var _failed := 0


func _ready() -> void:
	await _run_all()
	print("TEST_LEVELS SUMMARY: passed=%d failed=%d" % [_passed, _failed])
	if _failed == 0:
		print("TEST_LEVELS PASS")
	else:
		print("TEST_LEVELS FAIL")
	get_tree().quit(0 if _failed == 0 else 1)


func _check(test_name: String, cond: bool) -> void:
	if cond:
		_passed += 1
		print("  ok: " + test_name)
	else:
		_failed += 1
		print("  FAIL: " + test_name)


func _run_all() -> void:
	# 1. Authored table: 12 levels, well-formed and monotonic.
	var prev_target := 0
	var prev_moves := 0
	for n in range(1, LevelDefs.LEVEL_COUNT + 1):
		var d := LevelDefs.get_level(n)
		var ok: bool = d.get("moves", 0) > 0 and d.get("target_score", 0) > 0 \
			and d.get("type_count", 0) in [3, 4, 5] \
			and (d.get("stars", []) as Array).size() == 3 \
			and int(d["stars"][0]) == int(d["target_score"]) \
			and int(d["stars"][1]) > int(d["stars"][0]) \
			and int(d["stars"][2]) > int(d["stars"][1])
		# Collect goals only reference types inside the spawn pool.
		for t in d.get("collect", {}):
			ok = ok and int(t) >= 1 and int(t) <= int(d["type_count"])
		_check("level %d well-formed" % n, ok)
		_check("level %d target/moves non-decreasing" % n,
			int(d["target_score"]) >= prev_target and int(d["moves"]) >= prev_moves)
		prev_target = int(d["target_score"])
		prev_moves = int(d["moves"])

	# 2. Beyond the authored table: cycle + scale, still well-formed.
	var d13 := LevelDefs.get_level(13)
	_check("level 13 cycles level 1 pattern, scaled",
		int(d13["target_score"]) > int(LevelDefs.get_level(1)["target_score"])
		and int(d13["moves"]) >= int(LevelDefs.get_level(1)["moves"])
		and int(d13["type_count"]) == int(LevelDefs.get_level(1)["type_count"]))
	_check("level 0 clamps to level 1",
		LevelDefs.get_level(0)["target_score"] == LevelDefs.get_level(1)["target_score"])

	# 3. Goal / star logic.
	var d2 := LevelDefs.get_level(2)  # target 400, collect ghost x8
	_check("goal: score only is not enough (collect missing)",
		not LevelDefs.is_goal_met(d2, 400, {}))
	_check("goal: score + collect met",
		LevelDefs.is_goal_met(d2, 400, {3: 8}))
	_check("goal: collect met but score short",
		not LevelDefs.is_goal_met(d2, 399, {3: 8}))
	_check("goal: score-only level (1) met at target",
		LevelDefs.is_goal_met(LevelDefs.get_level(1), 300, {}))
	_check("stars: below target = 0", LevelDefs.star_count(d2, 399) == 0)
	_check("stars: target = 1", LevelDefs.star_count(d2, 400) == 1)
	_check("stars: mid threshold = 2", LevelDefs.star_count(d2, 600) == 2)
	_check("stars: top threshold = 3", LevelDefs.star_count(d2, 800) == 3)
	_check("goal_text mentions target + collect",
		"400" in LevelDefs.goal_text(d2) and "Ghost" in LevelDefs.goal_text(d2))

	# 4. Integration: real game scene loads level 1 with its move budget
	#    and difficulty; ScoreManager mirrors the HUD state.
	Events.current_level = 1
	var game = GamePrefab.instantiate()
	add_child(game)
	var grid = game.get_node("CanvasGroup/Grid")
	var frames := 0
	while frames < 600:
		await get_tree().process_frame
		frames += 1
		if frames > 10 and not grid.action_locked:
			break
	_check("grid.start_level(1): moves_left == def moves",
		grid.moves_left == int(LevelDefs.get_level(1)["moves"]))
	_check("grid.start_level(1): difficulty == type_count - 3",
		grid.current_diffuculty == int(LevelDefs.get_level(1)["type_count"]) - 3)
	var sm = game.get_node("ScoreManager")
	_check("ScoreManager HUD: moves label shows budget",
		sm.moves_label != null and sm.moves_label.text == "Moves %d" % int(LevelDefs.get_level(1)["moves"]))
	_check("ScoreManager HUD: goal label shows target",
		sm.goal_label != null and "300" in sm.goal_label.text)
	# The opening cascade may already have scored, so only assert the
	# bar stays in range here; the exact 0 reset is checked after a
	# fresh level_changed below.
	_check("ScoreManager HUD: progress in range",
		sm.progress != null and float(sm.progress.value) >= 0.0 and float(sm.progress.value) <= 100.0)

	# 5. Clear judgement: reset the level first (progress back to 0),
	#    then feed a full goal via the real signals; a resolution finish
	#    must emit level_cleared with exactly 1 star.
	Events.level_changed.emit(1)
	_check("ScoreManager HUD: progress resets to 0 on level start",
		float(sm.progress.value) == 0.0)
	var cleared := {"hit": false, "stars": -1, "score": -1}
	var cb_clear = func(lvl, stars, sc):
		cleared["hit"] = true
		cleared["stars"] = stars
		cleared["score"] = sc
	Events.level_cleared.connect(cb_clear)
	Events.piece_scored.emit(300)
	Events.match_resolution_finished.emit()
	_check("clear: score target met -> level_cleared(1 star)",
		cleared["hit"] and cleared["stars"] == 1 and cleared["score"] == 300)
	Events.level_cleared.disconnect(cb_clear)

	# 6. Fail judgement: fresh level, spend the whole budget without
	#    meeting the goal -> level_failed.
	Events.level_changed.emit(1)
	var failed := {"hit": false}
	var cb_fail = func(_lvl, _sc): failed["hit"] = true
	Events.level_failed.connect(cb_fail)
	Events.move_used.emit(0)
	Events.match_resolution_finished.emit()
	_check("fail: moves exhausted, goal unmet -> level_failed", failed["hit"])
	Events.level_failed.disconnect(cb_fail)

	# 7. No premature end: resolution finish before any move spent must
	#    not end the level (opening cascade guard lives in grid; here
	#    ScoreManager must stay active after a fresh start).
	Events.level_changed.emit(1)
	var ended := {"hit": false}
	var cb_end = func(_a, _b, _c): ended["hit"] = true
	var cb_end2 = func(_a, _b): ended["hit"] = true
	Events.level_cleared.connect(cb_end)
	Events.level_failed.connect(cb_end2)
	Events.match_resolution_finished.emit()
	_check("no end on resolution finish while moves remain", not ended["hit"])
	Events.level_cleared.disconnect(cb_end)
	Events.level_failed.disconnect(cb_end2)

	game.queue_free()
	await get_tree().process_frame
	print("TEST_LEVELS END")
