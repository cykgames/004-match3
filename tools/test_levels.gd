extends Node

## Headless tests for the 500-level Candy-Crush system (LevelDefs +
## ScoreManager clear/fail judgement + grid move budget / spawn pool).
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
	# 1. All 500 levels well-formed.
	var seen := {}
	var bad := 0
	for n in range(1, LevelDefs.LEVEL_COUNT + 1):
		var d := LevelDefs.get_level(n)
		var ok: bool = int(d.get("moves", 0)) >= 18 and int(d.get("moves", 0)) <= 32 \
			and int(d.get("target_score", 0)) >= 200 \
			and int(d.get("target_score", 0)) % 10 == 0 \
			and int(d.get("type_count", 0)) in [3, 4, 5, 6] \
			and (d.get("stars", []) as Array).size() == 3 \
			and int(d["stars"][0]) == int(d["target_score"]) \
			and int(d["stars"][1]) > int(d["stars"][0]) \
			and int(d["stars"][2]) > int(d["stars"][1]) \
			and int(d.get("chapter", 0)) == LevelDefs.chapter_of(n) \
			and (d.get("pool", []) as Array).size() == int(d.get("type_count", 0))
		# Collect goals only reference types inside the spawn pool.
		var pool: Array = d.get("pool", [])
		for t in d.get("collect", {}):
			ok = ok and pool.has(int(t))
		# Uniqueness: no two levels share the full goal signature.
		var sig := "%s|%d|%d|%s" % [str(d["name"]), int(d["moves"]),
			int(d["target_score"]), str(d["collect"])]
		ok = ok and not seen.has(sig)
		seen[sig] = true
		if not ok:
			bad += 1
			print("  bad level %d: %s" % [n, str(d)])
	_check("all 500 levels well-formed + unique (bad=%d)" % bad, bad == 0)

	# 2. Determinism + clamps.
	_check("get_level deterministic",
		str(LevelDefs.get_level(250)) == str(LevelDefs.get_level(250)))
	_check("level 0 clamps to level 1",
		LevelDefs.get_level(0)["target_score"] == LevelDefs.get_level(1)["target_score"])
	_check("level 999 clamps to level 500",
		LevelDefs.get_level(999)["target_score"] == LevelDefs.get_level(500)["target_score"])

	# 3. Chapter structure: 10 chapters of 50, K progression, new
	#    shapes enter from chapter 8.
	_check("chapter_of boundaries",
		LevelDefs.chapter_of(1) == 1 and LevelDefs.chapter_of(50) == 1
		and LevelDefs.chapter_of(51) == 2 and LevelDefs.chapter_of(500) == 10)
	_check("chapter_range(10) == [451, 500]",
		LevelDefs.chapter_range(10) == [451, 500])
	_check("chapter 1 uses K=3", int(LevelDefs.get_level(1)["type_count"]) == 3)
	_check("chapter 10 uses K=6", int(LevelDefs.get_level(500)["type_count"]) == 6)
	_check("skull (7) enters pool by chapter 8",
		(LevelDefs.get_level(400)["pool"] as Array).has(7))
	_check("lightning (10) enters pool by chapter 10",
		(LevelDefs.get_level(500)["pool"] as Array).has(10))

	# 4. Goal / star logic, derived from the definition itself.
	var d2 := LevelDefs.get_level(2)
	var target2 := int(d2["target_score"])
	_check("goal: score only is not enough (collect missing)",
		not LevelDefs.is_goal_met(d2, target2, {}))
	var full_collect := {}
	for t in d2["collect"]:
		full_collect[t] = int(d2["collect"][t])
	_check("goal: score + collect met",
		LevelDefs.is_goal_met(d2, target2, full_collect))
	_check("goal: collect met but score short",
		not LevelDefs.is_goal_met(d2, target2 - 1, full_collect))
	_check("goal: score-only level (1) met at target",
		LevelDefs.is_goal_met(LevelDefs.get_level(1),
			int(LevelDefs.get_level(1)["target_score"]), {}))
	_check("stars: below target = 0",
		LevelDefs.star_count(d2, target2 - 1) == 0)
	_check("stars: target = 1", LevelDefs.star_count(d2, target2) == 1)
	_check("stars: mid threshold = 2",
		LevelDefs.star_count(d2, int(d2["stars"][1])) == 2)
	_check("stars: top threshold = 3",
		LevelDefs.star_count(d2, int(d2["stars"][2])) == 3)
	_check("goal_text mentions target + collect",
		str(target2) in LevelDefs.goal_text(d2) and "Ghost" in LevelDefs.goal_text(d2))

	# 5. Integration: sampled levels load with their move budget,
	#    difficulty and spawn pool; ScoreManager mirrors the HUD.
	for lvl in [1, 50, 250, 500]:
		await _check_level_loads(lvl)

	# 6. Clear judgement: fresh level, feed the full goal via the real
	#    signals; a resolution finish must emit level_cleared, 1 star.
	#    Wait for the opening cascade to settle first, or its score
	#    would inflate the star count.
	Events.current_level = 1
	var game = GamePrefab.instantiate()
	add_child(game)
	var grid6 = game.get_node("CanvasGroup/Grid")
	var frames6 := 0
	while frames6 < 600:
		await get_tree().process_frame
		frames6 += 1
		if frames6 > 10 and not grid6.action_locked:
			break
	var sm = game.get_node("ScoreManager")
	# Reset the score bookkeeping after the opening cascade settles.
	Events.level_changed.emit(1)
	var cleared := {"hit": false, "stars": -1, "score": -1}
	var cb_clear = func(l, stars, sc):
		cleared["hit"] = true
		cleared["stars"] = stars
		cleared["score"] = sc
	Events.level_cleared.connect(cb_clear)
	Events.piece_scored.emit(int(LevelDefs.get_level(1)["target_score"]))
	Events.match_resolution_finished.emit()
	_check("clear: score target met -> level_cleared(1 star)",
		cleared["hit"] and cleared["stars"] == 1
		and cleared["score"] == int(LevelDefs.get_level(1)["target_score"]))
	Events.level_cleared.disconnect(cb_clear)

	# 7. Fail judgement: fresh level, spend the whole budget without
	#    meeting the goal -> level_failed.
	Events.level_changed.emit(1)
	var failed := {"hit": false}
	var cb_fail = func(_lvl, _sc): failed["hit"] = true
	Events.level_failed.connect(cb_fail)
	Events.move_used.emit(0)
	Events.match_resolution_finished.emit()
	_check("fail: moves exhausted, goal unmet -> level_failed", failed["hit"])
	Events.level_failed.disconnect(cb_fail)

	# 8. No premature end: resolution finish before any move spent
	#    must not end the level.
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


func _check_level_loads(lvl: int) -> void:
	Events.current_level = lvl
	var game = GamePrefab.instantiate()
	add_child(game)
	var grid = game.get_node("CanvasGroup/Grid")
	var frames := 0
	while frames < 600:
		await get_tree().process_frame
		frames += 1
		if frames > 10 and not grid.action_locked:
			break
	var def := LevelDefs.get_level(lvl)
	_check("level %d: moves_left == def moves" % lvl,
		grid.moves_left == int(def["moves"]))
	_check("level %d: difficulty == type_count - 3" % lvl,
		grid.current_diffuculty == int(def["type_count"]) - 3)
	_check("level %d: spawn pool size == type_count" % lvl,
		grid._spawn_pool.size() == int(def["type_count"]))
	var sm = game.get_node("ScoreManager")
	_check("level %d: HUD moves label" % lvl,
		sm.moves_label != null and sm.moves_label.text == "Moves %d" % int(def["moves"]))
	_check("level %d: HUD goal label shows target" % lvl,
		sm.goal_label != null and str(int(def["target_score"])) in sm.goal_label.text)
	game.queue_free()
	await get_tree().process_frame
