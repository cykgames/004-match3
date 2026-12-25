class_name LevelDefs
extends RefCounted

## Candy-Crush-style level definitions for 004-match3: 500 levels in
## 10 chapters of 50. Levels 1..12 keep their authored identity
## (name / moves / type_count / collect) with targets recalibrated
## against a Monte-Carlo play simulation; levels 13..500 are generated
## deterministically from the level number (seeded RNG), so the same
## level always produces the same definition.
##
## Each level: a limited number of MOVES, a target SCORE, and COLLECT
## goals -- clear N pieces of specific types. Clearing requires the
## score target AND every collect goal within the move budget. Star
## rating is score-based: 1 star = clear (score >= target), 2/3 stars
## at higher score thresholds.
##
## Calibration (tools/match3_mc_sim.py, greedy bot, 200 games/K):
## score/step P40 was K=3: 278 (cascade-dominated, unstable), K=4:
## 29, K=5: 11, K=6: 7. Targets use human-adjusted rates below
## (K=3 is collect-driven, so its score rate is deliberately low).
## Collect counts use per-type collect/step P50 (K=3: 10.0, K=4:
## 2.25, K=5: 1.1, K=6: 0.75) with a goal-count factor, capped at
## 90% of the P50 expectation so goals stay reachable.
##
## Piece types follow PieceRes.PieceType: 1 BAT, 2 CANDLE, 3 GHOST,
## 4 HAT, 5 PUMPKIN, 6 SPIDE_WEB, 7 SKULL, 8 TOAD, 9 CANDY,
## 10 LIGHTNING. `pool` lists the type ids that spawn on the board
## (first `type_count` entries of the chapter pool); collect goals
## only reference types inside the pool.

const LEVEL_COUNT := 500
const AUTHORED_COUNT := 12
const CHAPTER_SIZE := 50
const CHAPTER_COUNT := 10

## Score/step rates by type_count (human-adjusted, see header).
const _RATE := {3: 45.0, 4: 24.0, 5: 9.5, 6: 5.5}
## Per-type collect/step P50 by type_count (simulation).
const _COLLECT_RATE := {3: 10.0, 4: 2.25, 5: 1.1, 6: 0.75}
## Collect count factor by number of simultaneous goals.
const _GOAL_FACTOR := {1: 0.45, 2: 0.35, 3: 0.28}

## Chapter table: name, dominant type_count, spawn pool (ordered;
## a level spawns the first `type_count` entries).
const _CHAPTERS := [
	{"name": "Whispering Hollow", "k": 3, "pool": [1, 2, 3, 4, 5, 6]},
	{"name": "Candlelit Path", "k": 4, "pool": [1, 2, 3, 4, 5, 6]},
	{"name": "Ghostlight Marsh", "k": 4, "pool": [3, 1, 2, 4, 5, 6]},
	{"name": "Pumpkin Fields", "k": 5, "pool": [5, 2, 1, 3, 4, 6]},
	{"name": "Witch's Kitchen", "k": 5, "pool": [2, 5, 3, 1, 4, 6]},
	{"name": "Haunted Library", "k": 5, "pool": [4, 3, 1, 2, 5, 6]},
	{"name": "Spider's Web", "k": 6, "pool": [6, 3, 1, 2, 5, 4]},
	{"name": "Skull Graveyard", "k": 6, "pool": [7, 6, 3, 1, 2, 5]},
	{"name": "Candy Crypt", "k": 6, "pool": [9, 7, 6, 3, 1, 2]},
	{"name": "Midnight Finale", "k": 6, "pool": [10, 9, 7, 8, 6, 3]},
]

## Authored levels 1..12: identity only (name / moves / type_count /
## collect). Targets and stars are derived by the same formula as
## generated levels so the whole table stays calibrated.
static func _authored() -> Array:
	return [
		{"name": "First Match", "moves": 20, "type_count": 3, "collect": {}},
		{"name": "Ghost Hunt", "moves": 20, "type_count": 3, "collect": {3: 8}},
		{"name": "Bat Cave", "moves": 22, "type_count": 3, "collect": {1: 8}},
		{"name": "Candle Glow", "moves": 22, "type_count": 4, "collect": {2: 10}},
		{"name": "Pumpkin Patch", "moves": 24, "type_count": 5, "collect": {5: 10}},
		{"name": "Double Trouble", "moves": 24, "type_count": 5, "collect": {1: 12, 3: 12}},
		{"name": "Hat Trick", "moves": 25, "type_count": 5, "collect": {4: 12}},
		{"name": "Sugar Rush", "moves": 25, "type_count": 5, "collect": {2: 14, 5: 14}},
		{"name": "Haunted Hollow", "moves": 26, "type_count": 5, "collect": {3: 16}},
		{"name": "Midnight Mix", "moves": 26, "type_count": 5, "collect": {1: 16, 4: 16}},
		{"name": "Harvest Moon", "moves": 28, "type_count": 5, "collect": {5: 18, 2: 18}},
		{"name": "Spooky Finale", "moves": 28, "type_count": 5, "collect": {1: 18, 3: 18, 5: 18}},
	]

## 1-based chapter (1..10) for a level number.
static func chapter_of(level: int) -> int:
	return clampi((maxi(1, level) - 1) / CHAPTER_SIZE + 1, 1, CHAPTER_COUNT)

## Display name of the chapter containing `level`.
static func chapter_name(level: int) -> String:
	return str(_CHAPTERS[chapter_of(level) - 1]["name"])

## [first_level, last_level] of a 1-based chapter.
static func chapter_range(chapter: int) -> Array:
	var c := clampi(chapter, 1, CHAPTER_COUNT)
	return [(c - 1) * CHAPTER_SIZE + 1, c * CHAPTER_SIZE]

## Score target + star thresholds for a level with the given moves /
## type_count in the given chapter (1-based).
static func _targets(moves: int, type_count: int, chapter: int) -> Array:
	var coeff := 0.85 + 0.03 * float(chapter - 1)
	var target := int(round(float(moves) * float(_RATE[type_count]) * coeff / 10.0)) * 10
	target = maxi(200, target)
	return [target,
		int(round(float(target) * 1.35 / 10.0)) * 10,
		int(round(float(target) * 1.7 / 10.0)) * 10]

## Definition for a 1-based level number. Levels < 1 clamp to 1;
## levels > LEVEL_COUNT clamp to LEVEL_COUNT.
static func get_level(level: int) -> Dictionary:
	var n := clampi(level, 1, LEVEL_COUNT)
	if n <= AUTHORED_COUNT:
		return _authored_level(n)
	return _generated_level(n)

static func _authored_level(n: int) -> Dictionary:
	var base: Dictionary = _authored()[n - 1]
	var stars := _targets(int(base["moves"]), int(base["type_count"]), 1)
	var pool: Array = _CHAPTERS[0]["pool"].slice(0, int(base["type_count"]))
	return {
		"name": str(base["name"]),
		"moves": int(base["moves"]),
		"target_score": int(stars[0]),
		"collect": (base["collect"] as Dictionary).duplicate(true),
		"type_count": int(base["type_count"]),
		"pool": pool,
		"stars": stars,
		"chapter": 1,
	}

static func _generated_level(n: int) -> Dictionary:
	var chapter := chapter_of(n)
	var idx := (n - 1) % CHAPTER_SIZE + 1  # 1..50 within the chapter
	var ch: Dictionary = _CHAPTERS[chapter - 1]
	var rng := RandomNumberGenerator.new()
	rng.seed = 1000003 * n + 17
	# type_count: chapters 2/4/7 ease in with the previous K for the
	# first 10 levels; every other level uses the chapter K.
	var k := int(ch["k"])
	if idx <= 10 and chapter in [2, 4, 7]:
		k -= 1
	var pool: Array = (ch["pool"] as Array).slice(0, k)
	# Moves: chapter base, chapter-end boss +4, breather -2, jitter +-1.
	var moves := 20 + mini(6, chapter - 1)
	if idx == CHAPTER_SIZE:
		moves += 4
	elif idx % 10 == 0:
		moves -= 2
	moves += rng.randi_range(-1, 1)
	moves = clampi(moves, 18, 32)
	var stars := _targets(moves, k, chapter)
	# Collect goals: count grows with chapter; types seeded from pool.
	var n_goals := _goal_count(chapter, idx)
	var collect := {}
	if n_goals > 0:
		var shuffled: Array = pool.duplicate()
		for i in range(shuffled.size() - 1, 0, -1):
			var j := rng.randi_range(0, i)
			var tmp = shuffled[i]
			shuffled[i] = shuffled[j]
			shuffled[j] = tmp
		var factor := float(_GOAL_FACTOR[n_goals]) * (0.85 + 0.04 * float(chapter - 1))
		var cap := int(round(float(moves) * float(_COLLECT_RATE[k]) * 0.9))
		for t in shuffled.slice(0, n_goals):
			var count := int(round(float(moves) * float(_COLLECT_RATE[k]) * factor))
			collect[int(t)] = clampi(count, 3, maxi(3, cap))
	return {
		"name": "%s %d" % [str(ch["name"]), idx],
		"moves": moves,
		"target_score": int(stars[0]),
		"collect": collect,
		"type_count": k,
		"pool": pool,
		"stars": stars,
		"chapter": chapter,
	}

## How many simultaneous collect goals a generated level carries.
static func _goal_count(chapter: int, idx: int) -> int:
	if chapter <= 2:
		return 1
	if chapter == 3:
		return 2 if idx >= 20 else 1
	if chapter == 4:
		return 2
	if chapter <= 7:
		return 3 if idx >= 30 else 2
	return 3 if idx >= 15 else 2

## Star rating (0..3) for a finished level at the given score.
static func star_count(def: Dictionary, score: int) -> int:
	var stars: Array = def.get("stars", [])
	var count := 0
	for threshold in stars:
		if score >= int(threshold):
			count += 1
	return count

## True when the score target and every collect goal are met.
## `collected` maps piece_type -> count cleared this level.
static func is_goal_met(def: Dictionary, score: int, collected: Dictionary) -> bool:
	if score < int(def.get("target_score", 0)):
		return false
	for t in def.get("collect", {}):
		if int(collected.get(t, 0)) < int(def["collect"][t]):
			return false
	return true

## Human-readable goal line, e.g. "Score 400 + Ghost x8".
static func goal_text(def: Dictionary) -> String:
	var parts := ["Score %d" % int(def.get("target_score", 0))]
	var names := {1: "Bat", 2: "Candle", 3: "Ghost", 4: "Hat", 5: "Pumpkin",
		6: "Spider Web", 7: "Skull", 8: "Toad", 9: "Candy", 10: "Lightning"}
	for t in def.get("collect", {}):
		parts.append("%s x%d" % [str(names.get(t, "Piece %d" % t)), int(def["collect"][t])])
	return " + ".join(parts)
