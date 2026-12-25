extends Node

## Headless tests for the 500-level Candy-Crush system (LevelDefs +
## ScoreManager clear/fail judgement + grid move budget / spawn pool).
##
## Run: godot --headless --path . res://tools/test_levels.tscn

const GamePrefab = preload("res://scenes/game.tscn")

## Golden digest of levels 1..500 (chapters 1-10, frozen). Computed from
## the 500-level build; any drift in a frozen chapter fails this check.
const FROZEN_DIGEST := "5669f2dadad29d5e7f25ef6572595537fc4ed6ab1288f8955fa123801a77a281"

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
	# 1. All 800 levels well-formed.
	var seen := {}
	var bad := 0
	for n in range(1, LevelDefs.LEVEL_COUNT + 1):
		var d := LevelDefs.get_level(n)
		var tgt := int(d.get("target_score", 0))
		var ok: bool = int(d.get("moves", 0)) >= 18 and int(d.get("moves", 0)) <= 32 \
			and (tgt >= 200 or tgt == 0) \
			and tgt % 10 == 0 \
			and int(d.get("type_count", 0)) in [3, 4, 5, 6] \
			and (d.get("stars", []) as Array).size() == 3 \
			and int(d["stars"][0]) == tgt \
			and int(d["stars"][1]) > int(d["stars"][0]) \
			and int(d["stars"][2]) > int(d["stars"][1]) \
			and int(d.get("chapter", 0)) == LevelDefs.chapter_of(n) \
			and (d.get("pool", []) as Array).size() == int(d.get("type_count", 0))
		# Collect goals only reference types inside the spawn pool.
		var pool: Array = d.get("pool", [])
		for t in d.get("collect", {}):
			ok = ok and pool.has(int(t))
		# Uniqueness: no two levels share the full goal signature.
		var sg: Dictionary = d.get("special_goal", {})
		var sig := "%s|%d|%d|%s|%s" % [str(d["name"]), int(d["moves"]),
			tgt, str(d["collect"]), str(sg.get("kind", ""))]
		ok = ok and not seen.has(sig)
		seen[sig] = true
		if not ok:
			bad += 1
			print("  bad level %d: %s" % [n, str(d)])
	_check("all 800 levels well-formed + unique (bad=%d)" % bad, bad == 0)

	# 2. Determinism + clamps.
	_check("get_level deterministic",
		str(LevelDefs.get_level(250)) == str(LevelDefs.get_level(250)))
	# 2b. Frozen chapters 1-10: byte-identical golden digest. The freeze
	#     is enforced by chapter-gating in level_defs.gd; this catches
	#     accidental drift that the structural checks above would miss.
	var digest_lines: PackedStringArray = []
	for n in range(1, 501):
		digest_lines.append(str(LevelDefs.get_level(n)))
	_check("chapters 1-10 frozen (golden digest 1..500)",
		"\n".join(digest_lines).sha256_text() == FROZEN_DIGEST)
	_check("level 0 clamps to level 1",
		LevelDefs.get_level(0)["target_score"] == LevelDefs.get_level(1)["target_score"])
	_check("level 999 clamps to level 800",
		LevelDefs.get_level(999)["target_score"] == LevelDefs.get_level(800)["target_score"])

	# 3. Chapter structure: 16 chapters of 50, K progression, new
	#    shapes enter from chapter 8 / 11.
	_check("chapter_of boundaries",
		LevelDefs.chapter_of(1) == 1 and LevelDefs.chapter_of(50) == 1
		and LevelDefs.chapter_of(51) == 2 and LevelDefs.chapter_of(500) == 10
		and LevelDefs.chapter_of(501) == 11 and LevelDefs.chapter_of(800) == 16)
	_check("chapter_range(16) == [751, 800]",
		LevelDefs.chapter_range(16) == [751, 800])
	_check("chapter 1 uses K=3", int(LevelDefs.get_level(1)["type_count"]) == 3)
	_check("chapter 10 uses K=6", int(LevelDefs.get_level(500)["type_count"]) == 6)
	_check("skull (7) enters pool by chapter 8",
		(LevelDefs.get_level(400)["pool"] as Array).has(7))
	_check("lightning (10) enters pool by chapter 10",
		(LevelDefs.get_level(500)["pool"] as Array).has(10))
	_check("cat (11) enters pool by chapter 11",
		(LevelDefs.get_level(520)["pool"] as Array).has(11))
	_check("black hole (20) enters pool by chapter 15",
		(LevelDefs.get_level(720)["pool"] as Array).has(20))
	# 3a. Nine-planet roster (types 19, 23-30): ch15/16 pools carry >= 3
	#     distinct planet variants so several planets share a board and stay
	#     distinguishable; the black hole stays in both pools.
	var planet_ids := [19, 23, 24, 25, 26, 27, 28, 29, 30]
	for lvl in [720, 780]:
		var pv := 0
		for t in (LevelDefs.get_level(lvl)["pool"] as Array):
			if planet_ids.has(int(t)):
				pv += 1
		_check("ch%d pool has >= 3 planet variants (level %d)" % [
			LevelDefs.chapter_of(lvl), lvl], pv >= 3)
	_check("black hole still in ch15/16 pools",
		(LevelDefs.get_level(720)["pool"] as Array).has(20)
		and (LevelDefs.get_level(780)["pool"] as Array).has(20))
	# 3b. All nine planet types have a registered PieceRes in the scene.
	var game3 = GamePrefab.instantiate()
	add_child(game3)
	var grid3 = game3.get_node("CanvasGroup/Grid")
	var res_types := {}
	for r in grid3.pieces_resources:
		res_types[int(r.type)] = true
	var missing := []
	for t in planet_ids:
		if not res_types.has(t):
			missing.append(t)
	_check("all 9 planet types registered in pieces_resources",
		missing.is_empty())
	game3.queue_free()
	await get_tree().process_frame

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

	# 4b. Special goals (ch11-16): schedule + judgement per kind.
	#     Cross-review G1/G2: ch11 staircase cascade->smith->bingo,
	#     ch12 smith-main/combo-secondary.
	var sched := {520: "cascade", 530: "smith", 540: "bingo",
		565: "smith", 585: "combo", 615: "smith", 635: "chain",
		665: "burst", 685: "combo", 750: "bingo"}
	for lvl in sched:
		var dl := LevelDefs.get_level(int(lvl))
		var sg: Dictionary = dl.get("special_goal", {})
		_check("special goal schedule: level %d is %s" % [int(lvl), sched[int(lvl)]],
			str(sg.get("kind", "")) == str(sched[int(lvl)]) and int(sg.get("count", 0)) >= 1)
		# Unmet with empty stats.
		_check("special goal unmet at start: level %d" % int(lvl),
			not LevelDefs.is_goal_met(dl, 10 ** 9, {}, {}))
		# Met when collect + stats satisfy the goal.
		var fc := {}
		for t in dl["collect"]:
			fc[t] = int(dl["collect"][t])
		var st := {"specials_created": 99, "cascade_moves": 99, "chain_specials": 99,
			"best_move_score": 10 ** 9, "special_combos": 99,
			"type_counts": {}, "pool": dl["pool"]}
		for t in dl["pool"]:
			st["type_counts"][t] = 99
		_check("special goal met with full stats: level %d" % int(lvl),
			LevelDefs.is_goal_met(dl, 10 ** 9, fc, st))
	# Score-free chapters: target 0, stars start at 0.
	var d700 := LevelDefs.get_level(700)
	_check("ch14+ score-free: target 0 and stars[0] 0",
		int(d700["target_score"]) == 0 and int(d700["stars"][0]) == 0)
	_check("goal_text omits score when target 0",
		not ("Score" in LevelDefs.goal_text(d700)))
	# 4c. Cross-review C1: ch13-16 star thresholds 0.65/1.10 of nominal
	#     -> stars[2]/stars[1] ~= 1.69 (rounding tolerance +-10).
	var star_ok := true
	for lvl in [650, 660, 700, 750, 780, 800]:
		var ds := LevelDefs.get_level(lvl)
		var s1 := int(ds["stars"][1])
		var s2 := int(ds["stars"][2])
		star_ok = star_ok and s1 > 0 and s2 > s1 \
			and absi(s2 * 65 - s1 * 110) <= 1000
	_check("ch13-16 star ratio ~0.65/1.10 of nominal", star_ok)
	# 4d. Cross-review V1: ch11+ breather at idx%10==7 (17/27/37/47),
	#     back half +1 move, boss 31+-1.
	_check("V1: ch11 boss (550) moves >= 30",
		int(LevelDefs.get_level(550)["moves"]) >= 30)
	_check("V1: ch11 breather (517) moves <= 25",
		int(LevelDefs.get_level(517)["moves"]) <= 25)
	_check("V1: ch11 pre-breather (516) moves >= 25",
		int(LevelDefs.get_level(516)["moves"]) >= 25)
	_check("V1: ch11 breather (527) moves <= 26",
		int(LevelDefs.get_level(527)["moves"]) <= 26)
	_check("V1: ch11 pre-breather (526) moves >= 26",
		int(LevelDefs.get_level(526)["moves"]) >= 26)
	# 4e. ch16 chain block (idx 10-24) stays a valid special goal after
	#     the V1 move shift (count 3..5 at k=5).
	var chain_ok := true
	for lvl in range(760, 775):
		var sg16: Dictionary = LevelDefs.get_level(lvl).get("special_goal", {})
		chain_ok = chain_ok and str(sg16.get("kind", "")) == "chain" \
			and int(sg16.get("count", 0)) >= 3 and int(sg16.get("count", 0)) <= 5
	_check("ch16 chain block counts 3..5", chain_ok)

	# 5. Integration: sampled levels load with their move budget,
	#    difficulty and spawn pool; ScoreManager mirrors the HUD.
	for lvl in [1, 50, 250, 500, 520, 700, 720, 780]:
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
	var tgt := int(def["target_score"])
	if tgt > 0:
		_check("level %d: HUD goal label shows target" % lvl,
			sm.goal_label != null and str(tgt) in sm.goal_label.text)
	else:
		_check("level %d: HUD goal label shows Goal:" % lvl,
			sm.goal_label != null and "Goal:" in sm.goal_label.text)
	game.queue_free()
	await get_tree().process_frame
