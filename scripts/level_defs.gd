class_name LevelDefs
extends RefCounted

## Candy-Crush-style level definitions for 004-match3: 800 levels in
## 16 chapters of 50. Levels 1..500 keep their authored/generated
## identity byte-identical to the 500-level build (chapters 1-10 are
## frozen); chapters 11-16 add the extended themes (types 11-22) and
## the new goal kinds (special smith / cascade / chain / burst / bingo /
## special combo) from docs/design/variations.md.
##
## Each level: a limited number of MOVES, a target SCORE, COLLECT goals
## (clear N pieces of specific types) and, from chapter 11 on, one
## SPECIAL goal tracked from per-level stats. Clearing requires the
## score target (when > 0), every collect goal and the special goal
## within the move budget. Star rating is score-based.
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
## 10 LIGHTNING, 11 CAT, 12 ROSE, 13 BALLOON, 14 CLOCK, 15 MARBLE,
## 16 CHOCOLATE, 17 DESSERT, 18 DONUT, 19 PLANET, 20 BLACK_HOLE,
## 21 SUN, 22 SPINNING_TOP, 23 MERCURY, 24 VENUS, 25 EARTH, 26 MARS,
## 27 JUPITER, 28 SATURN, 29 URANUS, 30 NEPTUNE. `pool` lists the type ids
## that spawn on the board (first `type_count` entries of the chapter pool);
## collect goals only reference types inside the pool.

const LEVEL_COUNT := 800
const AUTHORED_COUNT := 12
const CHAPTER_SIZE := 50
const CHAPTER_COUNT := 16

## Score/step rates by type_count (human-adjusted, see header).
const _RATE := {3: 45.0, 4: 24.0, 5: 9.5, 6: 5.5}
## Per-type collect/step P50 by type_count (simulation).
const _COLLECT_RATE := {3: 10.0, 4: 2.25, 5: 1.1, 6: 0.75}
## Collect count factor by number of simultaneous goals.
const _GOAL_FACTOR := {1: 0.45, 2: 0.35, 3: 0.28}

## Special-goal calibration (docs/design/variations.md G1-G6):
## per-move rates by type_count.
const _SPECIALS_PER_MOVE := {3: 1.2, 4: 0.8, 5: 0.5, 6: 0.25}
const _CASCADE_Q := {3: 0.90, 4: 0.75, 5: 0.55, 6: 0.40}
const _CHAIN_C := {3: 0.60, 4: 0.35, 5: 0.20, 6: 0.12}
const _BURST_F := {3: 2.0, 4: 2.2, 5: 2.5, 6: 2.5}
const _BINGO_F := {3: 0.28, 4: 0.25, 5: 0.22, 6: 0.20}

## Chapter table: name / k / pool. Chapters 1-10 frozen (byte-identical
## defs); 11-16 use the extended themes (types 11-22).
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
	{"name": "Sugar Garden", "k": 5, "pool": [12, 11, 17, 18, 13, 9]},
	{"name": "Clockwork Toys", "k": 5, "pool": [14, 22, 15, 11, 16, 13]},
	{"name": "Chocolate Factory", "k": 6, "pool": [16, 18, 17, 9, 15, 12]},
	{"name": "Playroom Parade", "k": 6, "pool": [13, 11, 18, 12, 15, 22]},
	{"name": "Cosmic Tour", "k": 6, "pool": [19, 25, 26, 20, 21, 30]},
	{"name": "Event Horizon", "k": 6, "pool": [20, 23, 24, 27, 28, 29]},
]

## Chapters whose first 10 levels ease in with k-1 types.
const _EASE_IN_CHAPTERS := [2, 4, 7, 11, 12, 13, 14, 15]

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

## 1-based chapter (1..16) for a level number.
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
		"special_goal": {},
	}

static func _generated_level(n: int) -> Dictionary:
	var chapter := chapter_of(n)
	var idx := (n - 1) % CHAPTER_SIZE + 1  # 1..50 within the chapter
	var ch: Dictionary = _CHAPTERS[chapter - 1]
	var rng := RandomNumberGenerator.new()
	rng.seed = 1000003 * n + 17
	# type_count: ease-in chapters use k-1 for the first 10 levels.
	var k := int(ch["k"])
	if idx <= 10 and chapter in _EASE_IN_CHAPTERS:
		k -= 1
	# Economy rule (variations.md): special-goal chapters drop k to 5
	# when the goal is smith / chain / combo at k=6.
	var special_kind := _special_kind(chapter, idx)
	if k == 6 and special_kind in ["smith", "chain", "combo"]:
		k = 5
	var pool: Array = (ch["pool"] as Array).slice(0, k)
	# Moves: chapter base, chapter-end boss +4, breather -2, jitter +-1.
	# Ch11+ (cross-review V1): breather moves to idx%10==7 (17/27/37/47)
	# so it never lands on a special-goal transition (15/20/25/35/40),
	# and the back half of the chapter gets +1 move so the curve does
	# not bottom out before the boss. idx 7 stays a normal level (it is
	# inside the k-1 ease-in window; a breather there would double-ease).
	var moves := 20 + mini(6, chapter - 1)
	if idx == CHAPTER_SIZE:
		moves += 4
	elif chapter >= 11:
		if idx % 10 == 7 and idx > 10:
			moves -= 2
	elif idx % 10 == 0:
		moves -= 2
	if chapter >= 11 and idx > 25:
		moves += 1
	moves += rng.randi_range(-1, 1)
	moves = clampi(moves, 18, 32)
	var stars := _targets(moves, k, chapter)
	# Chapters 13-16 are score-free: stars come from a nominal score so
	# the special goals carry the level (variations.md G7). Cross-review
	# C1: 0.5/0.85 made 3-star near-automatic (nominal is already
	# ~1.0-1.06x greedy P40); 0.65/1.10 puts 3-star at ~1.13x P40 --
	# a real stretch but still reachable.
	var target := int(stars[0])
	if chapter >= 13:
		var coeff := 0.85 + 0.03 * float(chapter - 1)
		var nominal := int(round(float(moves) * float(_RATE[k]) * coeff / 10.0)) * 10
		stars = [0, int(round(float(nominal) * 0.65 / 10.0)) * 10,
			int(round(float(nominal) * 1.10 / 10.0)) * 10]
		target = 0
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
	var special_goal := _special_goal_def(special_kind, moves, k, idx)
	return {
		"name": "%s %d" % [str(ch["name"]), idx],
		"moves": moves,
		"target_score": target,
		"collect": collect,
		"type_count": k,
		"pool": pool,
		"stars": stars,
		"chapter": chapter,
		"special_goal": special_goal,
	}

## Which special goal (if any) a chapter-11+ level carries.
static func _special_kind(chapter: int, idx: int) -> String:
	match chapter:
		11:
			# Cross-review G1: staircase cascade -> smith -> bingo so the
			# hardest special goal (bingo) is introduced last, not first.
			if idx >= 40:
				return "bingo"
			if idx >= 30:
				return "smith"
			return "cascade" if idx >= 15 else ""
		12:
			# Cross-review G2: ch12 becomes the specials chapter --
			# smith main, combo secondary (cascade moved to ch11).
			if idx >= 35:
				return "combo"
			return "smith" if idx >= 15 else ""
		13:
			if idx >= 35:
				return "chain"
			return "smith" if idx >= 15 else ""
		14:
			if idx >= 35:
				return "combo"
			return "burst" if idx >= 15 else ""
		15:
			if idx >= 45:
				return "bingo"
			if idx >= 35:
				return "smith"
			return "cascade" if idx >= 15 else ""
		16:
			if idx == 50:
				return "bingo"
			if idx >= 40:
				return "combo"
			if idx >= 25:
				return "burst"
			return "chain" if idx >= 10 else ""
	return ""

## Count for a special goal, calibrated per variations.md G1-G6.
static func _special_goal_def(kind: String, moves: int, k: int, idx: int) -> Dictionary:
	if kind == "":
		return {}
	var count := 0
	match kind:
		"smith":
			count = int(round(float(moves) * float(_SPECIALS_PER_MOVE[k]) * 0.55))
			count = maxi(2, count)
		"cascade":
			count = int(round(float(moves) * float(_CASCADE_Q[k]) * 0.55))
			count = maxi(2, count)
		"chain":
			count = int(round(float(moves) * float(_CHAIN_C[k]) * 0.75))
			count = maxi(2, count)
		"burst":
			count = int(round(float(_RATE[k]) * float(_BURST_F[k]) * 0.8 / 5.0)) * 5
			count = maxi(10, count)
		"bingo":
			count = int(round(float(moves) * float(_COLLECT_RATE[k]) * float(_BINGO_F[k])))
			count = maxi(2, count)
		"combo":
			count = 2 if idx >= 40 else 1
	return {"kind": kind, "count": count}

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
	if chapter <= 10:
		return 3 if idx >= 15 else 2
	if chapter == 11:
		return 2 if idx >= 20 else 1
	if chapter == 12:
		return 2
	if chapter <= 14:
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

## True when the score target (when > 0), every collect goal and the
## special goal are met. `collected` maps piece_type -> count cleared
## this level; `stats` carries the per-level goal stats (specials
## created, cascade moves, chain specials, best move score, special
## combos) -- empty stats simply skip special-goal checks.
static func is_goal_met(def: Dictionary, score: int, collected: Dictionary,
		stats: Dictionary = {}) -> bool:
	if int(def.get("target_score", 0)) > 0 and score < int(def["target_score"]):
		return false
	for t in def.get("collect", {}):
		if int(collected.get(t, 0)) < int(def["collect"][t]):
			return false
	var sg: Dictionary = def.get("special_goal", {})
	if not sg.is_empty():
		if not _special_goal_met(sg, stats):
			return false
	return true

static func _special_goal_met(sg: Dictionary, stats: Dictionary) -> bool:
	var need := int(sg.get("count", 0))
	match str(sg.get("kind", "")):
		"smith":
			return int(stats.get("specials_created", 0)) >= need
		"cascade":
			return int(stats.get("cascade_moves", 0)) >= need
		"chain":
			return int(stats.get("chain_specials", 0)) >= need
		"burst":
			return int(stats.get("best_move_score", 0)) >= need
		"bingo":
			var counts: Dictionary = stats.get("type_counts", {})
			var pool: Array = stats.get("pool", [])
			for t in pool:
				if int(counts.get(t, 0)) < need:
					return false
			return true
		"combo":
			return int(stats.get("special_combos", 0)) >= need
	return true

## Human-readable goal line, e.g. "Score 400 + Ghost x8 + Smith x6".
static func goal_text(def: Dictionary, stats: Dictionary = {}) -> String:
	var parts := []
	if int(def.get("target_score", 0)) > 0:
		parts.append("Score %d" % int(def["target_score"]))
	var names := _type_names()
	for t in def.get("collect", {}):
		parts.append("%s x%d" % [str(names.get(t, "Piece %d" % t)), int(def["collect"][t])])
	var sg: Dictionary = def.get("special_goal", {})
	if not sg.is_empty():
		parts.append(_special_goal_text(sg, stats))
	if parts.is_empty():
		parts.append("Clear!")
	return " + ".join(parts)

static func _special_goal_text(sg: Dictionary, stats: Dictionary) -> String:
	var need := int(sg.get("count", 0))
	match str(sg.get("kind", "")):
		"smith":
			return "Smith %d/%d" % [int(stats.get("specials_created", 0)), need]
		"cascade":
			return "Cascade %d/%d" % [int(stats.get("cascade_moves", 0)), need]
		"chain":
			return "Chain %d/%d" % [int(stats.get("chain_specials", 0)), need]
		"burst":
			return "Burst %d/%d" % [int(stats.get("best_move_score", 0)), need]
		"bingo":
			var counts: Dictionary = stats.get("type_counts", {})
			var pool: Array = stats.get("pool", [])
			var min_c := 999999
			for t in pool:
				min_c = mini(min_c, int(counts.get(t, 0)))
			return "Bingo %d/%d" % [mini(min_c, need), need]
		"combo":
			return "Combo %d/%d" % [int(stats.get("special_combos", 0)), need]
	return "Goal"

## 0..1 completion fraction for the HUD progress bar: score target
## (when > 0) plus collect goals plus the special goal, averaged.
static func goal_progress(def: Dictionary, score: int, collected: Dictionary,
		stats: Dictionary = {}) -> float:
	var fracs: Array = []
	var target := int(def.get("target_score", 0))
	if target > 0:
		fracs.append(clampf(float(score) / float(target), 0.0, 1.0))
	for t in def.get("collect", {}):
		fracs.append(clampf(float(int(collected.get(t, 0))) / float(maxi(1, int(def["collect"][t]))), 0.0, 1.0))
	var sg: Dictionary = def.get("special_goal", {})
	if not sg.is_empty():
		fracs.append(_special_goal_progress(sg, stats))
	if fracs.is_empty():
		return 0.0
	var sum := 0.0
	for f in fracs:
		sum += float(f)
	return sum / float(fracs.size())

static func _special_goal_progress(sg: Dictionary, stats: Dictionary) -> float:
	var need := maxi(1, int(sg.get("count", 0)))
	match str(sg.get("kind", "")):
		"smith":
			return clampf(float(int(stats.get("specials_created", 0))) / float(need), 0.0, 1.0)
		"cascade":
			return clampf(float(int(stats.get("cascade_moves", 0))) / float(need), 0.0, 1.0)
		"chain":
			return clampf(float(int(stats.get("chain_specials", 0))) / float(need), 0.0, 1.0)
		"burst":
			return clampf(float(int(stats.get("best_move_score", 0))) / float(need), 0.0, 1.0)
		"bingo":
			var counts: Dictionary = stats.get("type_counts", {})
			var pool: Array = stats.get("pool", [])
			var min_c := 999999
			for t in pool:
				min_c = mini(min_c, int(counts.get(t, 0)))
			return clampf(float(mini(min_c, need)) / float(need), 0.0, 1.0)
		"combo":
			return clampf(float(int(stats.get("special_combos", 0))) / float(need), 0.0, 1.0)
	return 0.0

static func _type_names() -> Dictionary:
	return {1: "Bat", 2: "Candle", 3: "Ghost", 4: "Hat", 5: "Pumpkin",
		6: "Spider Web", 7: "Skull", 8: "Toad", 9: "Candy", 10: "Lightning",
		11: "Cat", 12: "Rose", 13: "Balloon", 14: "Clock", 15: "Marble",
		16: "Chocolate", 17: "Dessert", 18: "Donut", 19: "Planet",
		20: "Black Hole", 21: "Sun", 22: "Top",
		23: "Mercury", 24: "Venus", 25: "Earth", 26: "Mars",
		27: "Jupiter", 28: "Saturn", 29: "Uranus", 30: "Neptune"}