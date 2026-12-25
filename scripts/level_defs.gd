class_name LevelDefs
extends RefCounted

## Candy-Crush-style level definitions for 004-match3.
##
## Each level is a self-contained goal: a limited number of MOVES, a target
## SCORE, and (from level 2) COLLECT goals -- clear N pieces of specific
## types. Clearing requires the score target AND every collect goal within
## the move budget. Star rating is score-based: 1 star = clear (score >=
## target), 2/3 stars at higher score thresholds.
##
## Piece types follow PieceRes.PieceType: 1 BAT, 2 CANDLE, 3 GHOST,
## 4 HAT, 5 PUMPKIN. `type_count` is how many distinct types spawn on the
## board (the first `type_count` entries of the grid's pieces_resources,
## which are ordered bat/candle/ghost/hat/pumpkin); collect goals only
## reference types inside that pool.
##
## Levels beyond the authored 12 reuse the authored pattern of the same
## slot in the cycle, scaled up (+10% moves/target/stars per cycle), so
## endless progression stays defined without an unbounded table.

const LEVEL_COUNT := 12

## Authored levels 1..12. Keys: name, moves, target_score, collect
## (Dictionary piece_type -> count), type_count, stars (3 thresholds,
## stars[0] == target_score).
static func _authored() -> Array:
	return [
		{"name": "First Match", "moves": 20, "target_score": 300,
			"collect": {}, "type_count": 3, "stars": [300, 450, 600]},
		{"name": "Ghost Hunt", "moves": 20, "target_score": 400,
			"collect": {3: 8}, "type_count": 3, "stars": [400, 600, 800]},
		{"name": "Bat Cave", "moves": 22, "target_score": 500,
			"collect": {1: 8}, "type_count": 3, "stars": [500, 750, 1000]},
		{"name": "Candle Glow", "moves": 22, "target_score": 600,
			"collect": {2: 10}, "type_count": 4, "stars": [600, 900, 1200]},
		{"name": "Pumpkin Patch", "moves": 24, "target_score": 700,
			"collect": {5: 10}, "type_count": 5, "stars": [700, 1050, 1400]},
		{"name": "Double Trouble", "moves": 24, "target_score": 800,
			"collect": {1: 12, 3: 12}, "type_count": 5, "stars": [800, 1200, 1600]},
		{"name": "Hat Trick", "moves": 25, "target_score": 900,
			"collect": {4: 12}, "type_count": 5, "stars": [900, 1350, 1800]},
		{"name": "Sugar Rush", "moves": 25, "target_score": 1000,
			"collect": {2: 14, 5: 14}, "type_count": 5, "stars": [1000, 1500, 2000]},
		{"name": "Haunted Hollow", "moves": 26, "target_score": 1200,
			"collect": {3: 16}, "type_count": 5, "stars": [1200, 1800, 2400]},
		{"name": "Midnight Mix", "moves": 26, "target_score": 1400,
			"collect": {1: 16, 4: 16}, "type_count": 5, "stars": [1400, 2100, 2800]},
		{"name": "Harvest Moon", "moves": 28, "target_score": 1600,
			"collect": {5: 18, 2: 18}, "type_count": 5, "stars": [1600, 2400, 3200]},
		{"name": "Spooky Finale", "moves": 28, "target_score": 1800,
			"collect": {1: 18, 3: 18, 5: 18}, "type_count": 5, "stars": [1800, 2700, 3600]},
	]

## Definition for a 1-based level number. Levels < 1 clamp to 1; levels
## past LEVEL_COUNT cycle the authored pattern with +10% scaling per cycle.
static func get_level(level: int) -> Dictionary:
	var authored := _authored()
	var n := maxi(1, level)
	var cycle := (n - 1) / LEVEL_COUNT
	var base: Dictionary = authored[(n - 1) % LEVEL_COUNT]
	if cycle == 0:
		return base.duplicate(true)
	var scale := pow(1.1, cycle)
	var out := base.duplicate(true)
	out["moves"] = int(round(float(base["moves"]) * scale))
	out["target_score"] = int(round(float(base["target_score"]) * scale))
	var scaled_stars: Array = []
	for s in base["stars"]:
		scaled_stars.append(int(round(float(s) * scale)))
	out["stars"] = scaled_stars
	var collect := {}
	for t in base["collect"]:
		collect[t] = int(round(float(base["collect"][t]) * scale))
	out["collect"] = collect
	out["name"] = "%s +%d" % [str(base["name"]), cycle]
	return out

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
	var names := {1: "Bat", 2: "Candle", 3: "Ghost", 4: "Hat", 5: "Pumpkin"}
	for t in def.get("collect", {}):
		parts.append("%s x%d" % [str(names.get(t, "Piece %d" % t)), int(def["collect"][t])])
	return " + ".join(parts)
