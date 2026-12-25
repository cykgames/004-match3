# 800-Level Expansion Design — 16 Chapters × 50

Status: design spec (2026-12-25). Target: `scripts/level_defs.gd` +
`resources/scripts/piece_res.gd` + new piece art. Godot 4.7.2, GDScript.

Sources of truth read before writing this doc:
`scripts/level_defs.gd` (current generator + calibration header),
`resources/scripts/piece_res.gd` (PieceType enum), `scripts/main.gd`
(save format), `docs/CHECKPOINT.md`. Note: `tools/match3_mc_sim.py` is
referenced in the level_defs header but is **not present in the repo**;
all calibration numbers below are taken verbatim from the level_defs.gd
header, which is the surviving record of that simulation.

---

## 0. Design constraints (hard)

1. **No new uncalibrated rates.** The Monte-Carlo calibration only covers
   `type_count` K ∈ {3,4,5,6}. K=7+ has never been simulated, so chapters
   11–16 stay within K ∈ {5,6}. Difficulty beyond K=6 is scaled through
   the three already-calibrated levers: goal count, chapter coefficient,
   and pool ordering (which of the 6 types are live).
2. **Levels 1–500 must be bit-identical.** Existing saves store
   `unlocked_level` + `stars{level:int}` only (no level content), so any
   change to a 1–500 definition would silently invalidate earned stars.
   The expansion adds a new code path; it never rewrites the legacy one.
3. **PieceType ids are append-only.** Existing `.tres` resources and the
   candy art pipeline reference types 1–10 by value. New types are 11–22.

---

## 1. New piece types (11–22)

Append to `PieceRes.PieceType` after `LIGHTNING` (never renumber):

| id | enum | name | theme |
|----|------|------|-------|
| 11 | `ANIMAL` | Bunny | cute animals |
| 12 | `FLOWER` | Flower | flowers |
| 13 | `BALLOON` | Balloon | balloons |
| 14 | `CLOCK` | Clock | clocks |
| 15 | `MARBLE` | Marble | marbles |
| 16 | `CHOCOLATE` | Chocolate | chocolate |
| 17 | `DESSERT` | Pudding | desserts |
| 18 | `DONUT` | Donut | donuts |
| 19 | `PLANET` | Planet | nine planets |
| 20 | `BLACK_HOLE` | Black Hole | black hole |
| 21 | `SUN` | Sun | sun |
| 22 | `TOP` | Spinning Top | spinning top |

Types 1–10 (BAT, CANDLE, GHOST, HAT, PUMPKIN, SPIDE_WEB, SKULL, TOAD,
CANDY, LIGHTNING) stay as-is; CANDY (9) and LIGHTNING (10) act as
"universal" pieces that reappear in late chapters to tie the whole 800
run together.

Art: extend `tools/gen_candy_art.py` (or a new `gen_theme_art.py`) with
12 more 64×64 glossy tokens using the same recipe (vivid well-separated
hues, min pairwise hue gap ≥ 43° within each chapter's live pool), plus
one `.tres` per type in `resources/` following the existing pattern.

---

## 2. Chapter table (16 rows)

Chapters 1–10 are **frozen** (names, k, pools exactly as shipped).
Chapters 11–16 are new. "k curve" = `type_count` per level within the
chapter; "ease-in" means the first 10 levels of the chapter run at k−1
(same mechanism as legacy chapters 2/4/7). Boss = level 50 of chapter
(+4 moves); breather = every 10th level (−2 moves).

| # | Levels | Theme (EN) | Pool (6 type ids) | Base moves | k curve | Goal-count curve | Boss / breather |
|---|--------|------------|-------------------|-----------|---------|------------------|-----------------|
| 1 | 1–50 | Whispering Hollow | 1,2,3,4,5,6 | 20 | 3 | 1 | boss 50; breather 10/20/30/40 |
| 2 | 51–100 | Candlelit Path | 1,2,3,4,5,6 | 21 | 4 (ease-in 3 for idx≤10) | 1 | same |
| 3 | 101–150 | Ghostlight Marsh | 3,1,2,4,5,6 | 22 | 4 | 1 → 2 @idx≥20 | same |
| 4 | 151–200 | Pumpkin Fields | 5,2,1,3,4,6 | 23 | 5 (ease-in 4) | 2 | same |
| 5 | 201–250 | Witch's Kitchen | 2,5,3,1,4,6 | 24 | 5 | 2 → 3 @idx≥30 | same |
| 6 | 251–300 | Haunted Library | 4,3,1,2,5,6 | 25 | 5 | 2 → 3 @idx≥30 | same |
| 7 | 301–350 | Spider's Web | 6,3,1,2,5,4 | 26 | 6 (ease-in 5) | 2 → 3 @idx≥30 | same |
| 8 | 351–400 | Skull Graveyard | 7,6,3,1,2,5 | 26 | 6 | 2 → 3 @idx≥15 | same |
| 9 | 401–450 | Candy Crypt | 9,7,6,3,1,2 | 26 | 6 | 2 → 3 @idx≥15 | same |
| 10 | 451–500 | Midnight Finale | 10,9,7,8,6,3 | 26 | 6 | 2 → 3 @idx≥15 | same |
| 11 | 501–550 | Sugar Garden | 12,11,17,18,13,9 | 26 | 5 (ease-in 4) | 1 → 2 @idx≥20 | same |
| 12 | 551–600 | Clockwork Toys | 14,22,15,11,16,13 | 26 | 5 (ease-in 4) | 2 | same |
| 13 | 601–650 | Chocolate Factory | 16,18,17,9,15,12 | 26 | 6 (ease-in 5) | 2 → 3 @idx≥30 | same |
| 14 | 651–700 | Playroom Parade | 13,11,18,12,15,22 | 26 | 6 (ease-in 5) | 2 → 3 @idx≥30 | same |
| 15 | 701–750 | Cosmic Tour | 19,21,20,14,15,10 | 26 | 6 (ease-in 5) | 2 → 3 @idx≥15 | same |
| 16 | 751–800 | Event Horizon | 20,19,21,7,10,9 | 26 | 6 (no ease-in) | 3 | same |

Pool ordering rule (same as legacy): the first `k` entries of the pool
are the live spawn types; collect goals only reference live types. The
first entry is the chapter's signature piece (used for boss-level goals
and UI theming).

GDScript shape:

```gdscript
const LEVEL_COUNT := 800
const CHAPTER_SIZE := 50
const CHAPTER_COUNT := 16
const LEGACY_COUNT := 500          # levels 1..500 frozen
const EASE_IN_CHAPTERS := [2, 4, 7, 11, 12, 13, 14, 15]

# _CHAPTERS grows from 10 to 16 entries; entries 0..9 are copied
# verbatim from the current file (do not touch).
{"name": "Sugar Garden",    "k": 5, "pool": [12, 11, 17, 18, 13, 9]},
{"name": "Clockwork Toys",  "k": 5, "pool": [14, 22, 15, 11, 16, 13]},
{"name": "Chocolate Factory","k": 6, "pool": [16, 18, 17, 9, 15, 12]},
{"name": "Playroom Parade", "k": 6, "pool": [13, 11, 18, 12, 15, 22]},
{"name": "Cosmic Tour",     "k": 6, "pool": [19, 21, 20, 14, 15, 10]},
{"name": "Event Horizon",   "k": 6, "pool": [20, 19, 21, 7, 10, 9]},
```

---

## 3. Difficulty pacing across 800 levels

Difficulty is a function of four calibrated levers: K (piece variety),
simultaneous goal count, chapter coefficient (score pressure), and move
budget. Pacing plan:

- **Ch 1–4 (1–200) — friendly onboarding.** K=3→5, ≤2 goals, low
  coefficient (0.85–0.94). Unchanged from today.
- **Ch 5–10 (201–500) — spooky ramp.** K=5→6, goals up to 3, coefficient
  0.97–1.12. Unchanged from today. Chapter 10 is the original finale.
- **Ch 11–12 (501–600) — breather "sweet vacation".** After the K=6
  finale, drop back to K=5 (ease-in K=4 for the first 10 levels of each),
  goals 1–2. This mirrors the legacy ch2/ch4/ch7 ease-in pattern and
  gives players a win streak + new-theme dopamine right at the 500 wall.
- **Ch 13–14 (601–700) — re-ramp.** K=6 with ease-in, goals 2→3.
  Coefficient 1.21–1.24 keeps score pressure rising without new rates.
- **Ch 15 (701–750) — cosmic mid-finale.** K=6, goals 2→3 @15, first
  appearance of BLACK_HOLE/SUN/PLANET as live types; coefficient 1.27.
- **Ch 16 (751–800) — final chapter.** K=6, no ease-in, 3 goals
  everywhere, coefficient 1.30 (the linear ramp's natural end), and the
  pool deliberately reuses SKULL/LIGHTNING/CANDY from chapter 10 so the
  800 run ends as a callback. Level 800 is the boss (+4 moves).

Within every chapter the micro-pacing is unchanged: idx 10/20/30/40 are
breathers (−2 moves), idx 50 is the boss (+4 moves), jitter ±1.

Net effect: the difficulty curve over 800 levels is
`ramp(1–10) → dip(11–12) → ramp(13–16)` with the same per-chapter
internal shape as today. No level ever exceeds calibrated K=6.

---

## 4. Exact formulas (all reuse existing calibrated rates)

Constants (unchanged, from `level_defs.gd`):

```gdscript
const _RATE := {3: 45.0, 4: 24.0, 5: 9.5, 6: 5.5}          # score/step
const _COLLECT_RATE := {3: 10.0, 4: 2.25, 5: 1.1, 6: 0.75} # collect/step P50
const _GOAL_FACTOR := {1: 0.45, 2: 0.35, 3: 0.28}
```

For level `n` (1-based), `c = chapter_of(n)`, `i = (n-1) % 50 + 1`:

**RNG seed** (identical scheme, deterministic):
```gdscript
var rng := RandomNumberGenerator.new()
rng.seed = 1000003 * n + 17
```

**type_count k:**
```gdscript
var k := int(ch["k"])
if i <= 10 and c in EASE_IN_CHAPTERS:   # [2,4,7] legacy + [11,12,13,14,15]
    k -= 1
```

**Moves:**
```gdscript
var moves := 20 + mini(6, c - 1)        # 20..26, saturates at ch7
if i == 50: moves += 4                  # boss
elif i % 10 == 0: moves -= 2            # breather
moves += rng.randi_range(-1, 1)
moves = clampi(moves, 18, 32)
```

**Score target + stars** (chapter coefficient continues its linear ramp;
at c=16 it reaches 1.30 — still the same calibrated line, no new rate):
```gdscript
var coeff := 0.85 + 0.03 * float(c - 1)             # 0.85 .. 1.30
var target := int(round(float(moves) * float(_RATE[k]) * coeff / 10.0)) * 10
target = maxi(200, target)
var stars := [target,
    int(round(float(target) * 1.35 / 10.0)) * 10,   # 2-star
    int(round(float(target) * 1.7  / 10.0)) * 10]   # 3-star
```

**Collect goals** (count capped at 90% of P50 expectation — the cap is
what keeps late chapters calibrated even though the goal factor ramp
`0.85 + 0.04*(c-1)` reaches 1.45 at c=16; from ~ch13 the cap binds and
goals sit at exactly 0.9 × P50):
```gdscript
var n_goals := _goal_count(c, i)
var factor := float(_GOAL_FACTOR[n_goals]) * (0.85 + 0.04 * float(c - 1))
var cap := int(round(float(moves) * float(_COLLECT_RATE[k]) * 0.9))
# types: seeded Fisher-Yates shuffle of pool, take first n_goals
var count := int(round(float(moves) * float(_COLLECT_RATE[k]) * factor))
collect[t] = clampi(count, 3, maxi(3, cap))
```

**Goal-count curve** (extend `_goal_count`; legacy branches for c≤10
stay verbatim):
```gdscript
static func _goal_count(chapter: int, idx: int) -> int:
    if chapter <= 2:  return 1
    if chapter == 3:  return 2 if idx >= 20 else 1
    if chapter == 4:  return 2
    if chapter <= 7:  return 3 if idx >= 30 else 2
    if chapter <= 10: return 3 if idx >= 15 else 2
    # --- expansion ---
    if chapter == 11: return 2 if idx >= 20 else 1
    if chapter == 12: return 2
    if chapter <= 14: return 3 if idx >= 30 else 2
    return 3 if idx >= 15 else 2   # ch15, ch16
```

**Why no new K:** K=7 would need a fresh MC run (score/step and
collect/step at 7 types are unmeasured; the K=3→6 series drops steeply
278/29/11/7 score-per-step, so extrapolation is unsafe). Everything the
expansion needs — more chapters, more themes, harder late game — is
reachable with K≤6 by rotating pools and goal counts. If a future
difficulty pass wants K=7, re-create `tools/match3_mc_sim.py`, run 200
games/K, and add `_RATE[7]` / `_COLLECT_RATE[7]` from measured P40/P50
only.

---

## 5. Level naming scheme

- **Authored 1–12:** unchanged names ("First Match" … "Spooky Finale").
- **Generated:** `"%s %d" % [chapter_name, idx]` — same as today, e.g.
  `"Sugar Garden 1"`, `"Event Horizon 50"`. No new scheme needed; the
  chapter name carries the theme.
- Optional polish (non-breaking, UI-only): boss levels (idx 50) may
  display a `"★ %s Finale" % chapter_name` label in the level-select
  grid; the stored `name` field stays `"<Chapter> 50"` so nothing in
  saves or tests depends on it.

---

## 6. Backward compatibility (levels 1–500 + saves)

Save format (`scripts/main.gd`): `user://spooky_swap_progress.cfg`
(ConfigFile) stores `unlocked_level:int` + `stars` dict `{level:int}`.
No level *content* is persisted, so compatibility reduces to: **the
definition of every level 1–500 must be byte-identical after the
change.** Rules:

1. **Freeze the legacy path.** `_CHAPTERS[0..9]` copied verbatim;
   `_authored()` untouched; `_targets()` formula untouched (it is a
   pure function of moves/k/chapter and already yields identical values
   for c≤10). The only shared-code edits are additive:
   - `LEVEL_COUNT` 500→800, `CHAPTER_COUNT` 10→16 (clamp bounds only).
   - `EASE_IN_CHAPTERS` adds 11–15; the `c in [...]` test is false for
     all legacy chapters, so legacy k is unchanged.
   - `_goal_count()` gains branches after the legacy ones; legacy
     branches return before reaching them.
   - If any of these makes you nervous, keep `_generated_level()` for
     n≤500 and add `_generated_level_expansion()` for n>500 — the two
     formula sets are identical today, so this is a pure safety copy.
2. **Seed unchanged** (`1000003*n + 17`) for all n, so generated
   13–500 produce the same moves/collect as before.
3. **Saves need no migration.** A player at `unlocked_level=500` simply
   continues into chapter 11; stars for 1–500 remain valid because the
   definitions are identical. `chapter_of()`/`chapter_range()` already
   work for 11–16 once `CHAPTER_COUNT=16`.
4. **PieceType append-only.** Add 11–22 after `LIGHTNING`; existing
   `resources/*.tres` and candy art keep working untouched. `goal_text()`
   name map gains 12 entries (fallback `"Piece %d"` already exists).
5. **Regression gate:** extend `tools/test_levels.gd` with a golden
   check — for n in 1..500 assert `get_level(n)` equals a committed
   snapshot (or at minimum: moves, target_score, collect dict, pool for
   a seeded sample of ~50 levels incl. all 12 authored + every boss +
   every breather). Run headless before/after the change.
6. **UI/side effects:** level-select and chapter map must render 16
   chapters; music (`scripts/globals/music.gd`, 3 level-theme tracks)
   can map ch11–16 onto existing tracks initially — swapping in new
   theme BGM is optional and out of scope for the level data change.

---

## 7. Implementation checklist

1. `piece_res.gd`: append 12 enum values.
2. `tools/gen_theme_art.py` (new): 12 tokens → `assets/drawables/candy/`
   + `resources/{animal,flower,...}.tres`.
3. `level_defs.gd`: constants, 6 new `_CHAPTERS` rows, `EASE_IN_CHAPTERS`,
   `_goal_count()` branches, `goal_text()` names.
4. `tools/test_levels.gd`: golden snapshot test for 1–500 + smoke tests
   for 501/550/800 (boss), 510 (breather), 505 (ease-in k=4).
5. Headless verify: `TEST_CORE`, `TEST_LEVELS`, `AUTOPLAY` pass.
