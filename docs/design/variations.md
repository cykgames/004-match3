# 004-match3 — Level Variation Design (800 levels / 16 chapters)

Status: design spec, 2026-12-25. Nothing here is implemented yet; every hook that is
required is listed in §4.

Companion doc: `docs/design/levels_800.md` owns the chapter table (names / pools /
k / new piece types 11-22) and the "levels 1-500 stay byte-identical" rule. This
doc owns the **goal-type vocabulary** and the **per-level goal schedule**; the
chapter rows in §2 are copied from `levels_800.md` so both stay in sync.

Engine baseline this spec is written against (verified by reading the source):

| Fact | Source |
|---|---|
| Board 6 x 8 cells, row 0 = hidden dispenser, 42 playable cells | `grid.gd` `grid_size_x/y`, `_blast_ok()` |
| Specials: `STRIPED_H/V` (4-line), `BOMB` (T/L), `RAINBOW` (5-line); created only from a player swap (`_specials_armed`), never in the opening cascade | `grid.gd:391-419`, `_kind_for_match()` |
| `multipliers = [1, 2, 5, 5]`, indexed `4 - MatchType` (MATCH_3=1x, MATCH_4=2x, MATCH_5/T=5x) | `scenes/game.tscn:322`, `grid.gd:428` |
| Score per cleared piece = `piece_res.points * (base_mult + _combo_count + _chain_bonus)`; points = 1 for types 1-10 | `piece.gd:166-169`, `grid.gd:429-430` |
| Cascade depth: `_combo_count` starts at -1, `+1` per `while require_update` wave; `combo_changed(v)` emitted 0-based, `combo_ended(last_v)` once per `try_next_match()` | `grid.gd:356-449` |
| Chain: `_expand_chain()` BFS, `_chain_origins = [[cell, special], ...]`, `_chain_bonus = min(max_wave, 4)` (clamped!) | `grid.gd:571-600` |
| `_special_created` is a running `int` counter, **no signal**, **never reset in `start_level()`** | `grid.gd:83, 417` |
| Opening cascade: `try_next_match()` fired before any move; `match_resolution_finished` is only emitted when `_moves_consumed > 0`; `piece_scored` still fires during it | `grid.gd:451-457`, `piece.gd:168` |
| `move_used` emitted in `_consume_move()` before `try_next_match()` (swap path and shuffle path) | `grid.gd:137-143, 217, 166` |
| Emitted today: `piece_scored(amount)`, `piece_type_matched(counts)`, `move_used(remaining)`, `combo_changed(v)`, `combo_started`, `combo_ended(v)`, `match_resolution_finished`, `level_cleared/failed` | `scripts/globals/events.gd` |
| `is_goal_met(def, score, collected)` = score >= target AND every collect count met, judged on `match_resolution_finished`; fail when moves hit 0 | `level_defs.gd:196-208`, `score_manager.gd:78-88` |
| Level table today: 500 levels, 10 chapters, `k` = 3/4/4/5/5/5/6/6/6/6; expansion ch11-16 = 5/5/6/6/6/6 with new piece types 11-22 | `level_defs.gd:16-58`, `levels_800.md §1, §3` |
| Calibration constants today: `_RATE` (score/step by k) `{3:45, 4:24, 5:9.5, 6:5.5}`; `_COLLECT_RATE` (collect of ONE type per step, P50) `{3:10.0, 4:2.25, 5:1.1, 6:0.75}`; raw MC P40 score/step `{3:278, 4:29, 5:11, 6:7}` | `level_defs.gd:16-25` header |

> **Calibration gap (flag):** `level_defs.gd` header cites `tools/match3_mc_sim.py`
> (greedy bot, 200 games/K), but that file is **not in the repo**
> (`tools/` has no `match3_mc_sim.py` — confirmed by listing `tools/`). Every
> number below is either taken directly from the `_RATE` / `_COLLECT_RATE`
> constants, or is a **derived estimate** marked `EST` and must be re-validated
> once the sim exists again. Until then calibrate with the existing recipe:
> target = `moves * rate * factor`, capped well under the P50 expectation, and
> check pass rate on a 200-game bot run per chapter (`tools/autoplay.gd`).

Derived per-move model used throughout (all `EST` except `S_k`, `C_k`, `M_k`):

| k (type_count) | `S_k` score/move (`_RATE`) | `C_k` per-type pieces/move (`_COLLECT_RATE`) | `M_k = k*C_k` total pieces cleared/move | `W_k ~ M_k/3` cascade waves/move | `r_k` specials created/move | `q_k` P(one move cascades, depth >= 2) | `c_k` specials detonated/move | `p_k` special-pair swaps/move |
|---|---|---|---|---|---|---|---|---|
| 3 | 45 | 10.0 | 30.0 | ~10 | 1.20 | 0.90 | 0.60 | 0.05 |
| 4 | 24 | 2.25 | 9.0 | ~3.0 | 0.70 | 0.75 | 0.35 | 0.04 |
| 5 | 9.5 | 1.1 | 5.5 | ~1.8 | 0.40 | 0.55 | 0.20 | 0.03 |
| 6 | 5.5 | 0.75 | 4.5 | ~1.5 | 0.25 | 0.40 | 0.12 | 0.02 |

Consistency check for `W_k`: the header's own numbers give raw score/step 278 at
k=3 (with ~30 pieces cleared/move that requires an average multiplier around 9,
i.e. ~8-10 cascade waves) and 7 at k=6 (1.5 waves). So k=3 is cascade-dominated
and k=6 is mostly single-wave: **cascade goals must be scaled per k, never flat.**

Move budget convention (unchanged, `levels_800.md §4`): `moves = 20 + min(6, chapter-1)
+ boss(+4) - breather(-2) + jitter(+-1)`, clamped 18..32. Note it saturates at
chapter 7 (26 + boss/breather), so chapters 8-16 have the same move counts.

---

## 1. Goal types beyond score / collect

All six are **data-only** given the counters in §4; none needs a new board
mechanic. Every level still has a move budget; **score becomes an optional gate**
(`target_score <= 0` -> skip the score check in `is_goal_met`), which is what
stops the campaign from feeling like "score + collect N" everywhere.

Per-goal count factor convention (mirrors the existing `_GOAL_FACTOR`):
single goal `0.55`, two goals `0.40`, three goals `0.30`, multiplied by the
chapter ramp `(0.85 + 0.04*(chapter-1))` for generated levels.

### G1 — SPECIAL_SMITH ("Special x N")

- **Condition:** `stats.specials_created >= N`, where the counter is the sum of
  the `Events.special_created(kind, piece_type)` hook (§4 H1) over the level
  (equivalently `grid._special_created`, already incremented at `grid.gd:417`).
  Optional kind filter for later chapters: `def["special_kinds"] = [STRIPED, BOMB,
  RAINBOW]` subset; count only events whose `kind` is in the list. Rainbow-only
  bosses use `[RAINBOW]`.
- **HUD:** goal line `Specials x2/5` plus a small 3-slot icon row
  (stripe / bomb / rainbow) filled as kinds appear; bar segment = `min(1, n/N)`.
  Float a `+1` chip at the created cell (`_spawn_special_create_fx` is the
  visual anchor).
- **Chapters:** introduced ch3 (idx 21-50), primary in ch4, ch9, ch12; appears as
  a secondary goal from ch4 onward. Never in ch1-2 (specials are still being
  taught implicitly by the board).
- **Calibration:** `N = round(moves * r_k * factor)`, clamped `>= 2`.
  `r_k = {3: 1.20, 4: 0.70, 5: 0.40, 6: 0.25}` (EST, from `W_k * p_k` with
  `p_k = P(the most-valuable match of a wave is 4/T/5)` = 0.12 / 0.22 / 0.22 /
  0.17). Examples at `moves = 24`, single goal (factor 0.55):
  k=3 -> 16, k=4 -> 9, k=5 -> 5, k=6 -> 3.
  Boss (factor 0.75): k=6 -> 5.
  Note: k=6 levels with this goal run at `k-1` ("economy rule", §3) so the
  realistic k=6 value is `r_5 * moves * 0.55` ~ 5.

### G2 — CASCADE ("Cascade x N" / deep variant)

- **Condition:** `stats.cascade_moves >= N`, where a *cascade move* is a move
  whose cascade reached depth >= 2. Zero engine hook: `Events.combo_changed(v)`
  is emitted 0-based per wave and `Events.combo_ended(last)` fires once per
  settled `try_next_match()`, so depth of that resolution = `last + 1` and
  `last >= 1` marks a cascade move. Deep variant (`def["cascade_min_depth"] = D`,
  default 2): count moves with `depth >= D`; a boss variant is "reach depth >= 5
  once" (one-shot flag `max_cascade_depth >= 5`).
  **Guard:** only commit a cascade move when `_moves_spent > 0`, because the
  opening cascade (`grid.gd:451`, `_moves_consumed == 0`) also emits
  `combo_ended` and could otherwise hand out a free cascade before move 1.
- **HUD:** `Cascade x7/10` with a pip per counted cascade move; when a move hits
  depth >= 3, show `Chain x{depth}` burst on the combo counter (reuse existing
  `combo_changed` label).
- **Chapters:** introduced ch2 (idx 31-50), primary ch3 and ch5, secondary most
  chapters from ch4; deep variant from ch6 onward; heavy again in ch13.
- **Calibration:** `N = round(moves * q_k * 0.55)` with
  `q_k = {3: 0.90, 4: 0.75, 5: 0.55, 6: 0.40}` (EST; k=3 cascades ~10 waves/move
  so nearly every move counts, k=6 ~40%). Examples at `moves = 24`:
  k=3 -> 12, k=4 -> 10, k=5 -> 7, k=6 -> 5.
  Deep variant D=3: `N = round(moves * q_k^2 * 0.5)` -> k=5 ~4, k=6 ~3.

### G3 — CHAIN ("Chain x N" / special detonations)

- **Condition:** `stats.chain_specials >= N`, where `chain_specials` is the sum
  of `_chain_origins.size()` per wave, i.e. every special piece that fired
  during `_expand_chain()` (seed or blast-caught). Requires hook **H2**
  (`Events.chain_reacted(count, max_wave_raw)`): today `_chain_origins` is a
  private var reset at the top of `_expand_chain` and only consumed for FX.
  Note `_chain_bonus` is **capped at MAX_CHAIN_BONUS = 4**, so a depth goal must
  use the raw `max_wave`, not `_chain_bonus`.
- **HUD:** `Chain x2/4` with a chain-link pip row; `max_wave_raw >= 2` levels get
  a "Chain!" banner (already driven by `_chain_bonus` for score).
- **Chapters:** introduced ch5 (idx 31-50), primary ch7 and ch14; secondary in
  ch9-10 and ch15-16. Only k<=5 or k-1 economy levels (k=6 natural rate is
  0.12/move -> too few).
- **Calibration:** `N = round(moves * c_k * 0.75)` with
  `c_k = {3: 0.60, 4: 0.35, 5: 0.20, 6: 0.12}` (EST; ~50% of created specials
  are later detonated). Examples at `moves = 24`: k=3 -> 11, k=4 -> 6, k=5 -> 4,
  k=6 -> 2 (not used). Boss (factor 1.1): k=5 -> 5.

### G4 — BURST ("Burst N in one move")

- **Condition:** `stats.best_move_score >= B`, where a move's score is the sum of
  `Events.piece_scored(amount)` between `move_used` and `match_resolution_finished`.
  Zero engine hook — `ScoreManager` already connects `piece_scored` and
  `move_used`; it only needs a per-move accumulator + running max and must skip
  the opening cascade (the one `try_next_match()` fired from `game_ui` before any
  `move_used`). Second variant for bosses: 2 separate moves >= B
  (`def["burst_hits"] = 2`).
- **HUD:** `Burst 20 (best 15)` — the parenthesised live value is the current
  best move; flash the counter when a move exceeds B.
- **Chapters:** introduced ch6, primary ch8, ch13; secondary ch10, ch15-16.
- **Calibration:** `B = round5(S_k * F_k * 0.8)` with `F_k = {3: 2.0, 4: 2.2,
  5: 2.5, 6: 2.5}` (EST; headroom ~2.5x the mean per-move score, since a single
  MATCH_5/T is already 5x base and a special blast adds `_chain_bonus`).
  Values: k=3 -> 70, k=4 -> 40, k=5 -> 20, k=6 -> 10.
  Rationale at k=6: mean move = 5.5, one T-match of 5 pieces = 25, so 10 means
  "find one 4+/T match or fire one special" — a real but cheap ask.

### G5 — BINGO ("Full Spread")

- **Condition:** for every type `t` in the level pool, `_collected[t] >= N`
  (all-k BINGO) or, with `def["bingo_k"] = m`, at least `m` of the `k` pool types
  reach N. Pure `Events.piece_type_matched(counts)` — **no engine hook**; it is
  the collect dictionary already tracked in `ScoreManager._collected`. Works for
  pools containing the new piece types 11-22 from `levels_800.md` (the counter
  keys on `piece_res.type`, no hard-coded type list).
- **HUD:** one row of k type chips, each `chip: 4/3` with a checkmark when it
  reaches N; the goal bar = fraction of types done (`done / m`).
- **Chapters:** introduced ch7 (idx 21-50), primary ch11 (Sugar Garden harvest
  theme), secondary ch4-10 and ch15-16. Requires k >= 4 (ch2+).
- **Calibration:** `N = round(moves * C_k * f_k)` with
  `f_k = {3: 0.28, 4: 0.25, 5: 0.22, 6: 0.20}` (EST: `C_k` is the P50 for ONE
  type; demanding all `k` types at once means drawing from the mean, so the
  factor shrinks as k grows). Examples at `moves = 24`:
  k=3 -> 67/type, k=4 -> 14/type, k=5 -> 6/type, k=6 -> 4/type.
  Bingo with `m < k` uses the next higher factor step (0.25/0.22/0.20/0.18).

### G6 — SPECIAL_COMBO ("Combo x N" — swap two specials together)

- **Condition:** `stats.special_combos >= N`, incremented once per accepted swap
  where **both** swapped pieces carry a special (`a.special != NONE and
  b.special != NONE`). Requires hook **H3**: `on_swap_requested()` already calls
  `_plan_special_swap(a, b)` (line 210) and `plan` is non-empty for rainbow+normal
  too, so test the two `special` fields, not `plan.is_empty()`, and emit
  `Events.special_combo(sa, sb)` when both are special (place next to
  `_specials_armed = true`, line 218). Rainbow+striped/bomb and the 4
  special-pair shapes (cross, 3x3 stripe/bomb, 5x5 bomb, whole board) all count.
- **HUD:** `Combo x1/2` with the two special glyphs shown (stripe+stripe, etc.);
  no bar, count only.
- **Chapters:** introduced ch8 (idx 31-50), primary ch9 and ch14, secondary
  ch10, ch15-16. Only on `k-1` economy levels (§3).
- **Calibration:** `N = 1` standard, `N = 2` boss, `N = 3` ch14+ boss.
  EST availability `p_k = {3: 0.05, 4: 0.04, 5: 0.03, 6: 0.02}` pair-swaps per
  move -> a 24-move level at k=5 expects ~0.7, which is tight; that is why the
  goal is capped at 1-2 and always paired with the economy rule. If sim shows
  pass rate < 40%, raise `r_k` via the economy rule instead of lowering N (N<1
  is meaningless).

---

## 2. Per-chapter variation schedule (16 chapters x 50 = 800 levels)

Chapter rows copied from `levels_800.md §3` (names / pools / k). `chapter_of(level)`
uses `CHAPTER_SIZE = 50`, `LEVEL_COUNT = 800`, `CHAPTER_COUNT = 16`.
Ease-in chapters (first 10 levels run at k-1): 2, 4, 7 (legacy) + 11, 12, 13,
14, 15 (`levels_800.md` `EASE_IN_CHAPTERS`).

| # | levels | name | k (pool) | goal mix (weights, primary first) | new unlock | signature / notes |
|---|---|---|---|---|---|---|
| 1 | 1-50 | Whispering Hollow | 3 (1,2,3,4,5,6) | SCORE+COLLECT 100% | — (authored 1-12) | tutorial; no special goals (specials already happen naturally at k=3) |
| 2 | 51-100 | Candlelit Path | 4, ease-in 3 (1,2,3,4,5,6) | COLLECT 75%, CASCADE 25% (idx>=31) | **CASCADE** | cascade taught only on the back half; single-goal breathers at idx%10==0 |
| 3 | 101-150 | Ghostlight Marsh | 4 (3,1,2,4,5,6) | CASCADE 50%, SPECIAL_SMITH 30% (idx>=21), COLLECT 20% | **SPECIAL_SMITH** | half cascade-primary, half specials-primary |
| 4 | 151-200 | Pumpkin Fields | 5, ease-in 4 (5,2,1,3,4,6) | SPECIAL_SMITH 45%, CASCADE 25%, COLLECT 15%, BINGO 15% | **BINGO (soft)** | specials economy chapter #1; `special_kinds` all |
| 5 | 201-250 | Witch's Kitchen | 5 (2,5,3,1,4,6) | CASCADE 35%, SPECIAL_SMITH 30%, CHAIN 20% (idx>=31), COLLECT 15% | **CHAIN** | chain only on k=4/5 economy levels |
| 6 | 251-300 | Haunted Library | 5 (4,3,1,2,5,6) | BURST 35%, CASCADE 30%, BINGO 20%, SPECIAL_SMITH 15% | **BURST** | burst targets B_k small at k=5 (20); deep variant D=3 from idx>=31 |
| 7 | 301-350 | Spider's Web | 6, ease-in 5 (6,3,1,2,5,4) | CHAIN 40%, SPECIAL_SMITH 25%, BINGO 20%, BURST 15% | **BINGO (hard, all-k)** | chain-heavy; every chain/smith level forced to economy k=5 |
| 8 | 351-400 | Skull Graveyard | 6 (7,6,3,1,2,5) | BURST 30%, SPECIAL_SMITH 25%, BINGO 20%, SPECIAL_COMBO 15% (idx>=31), CASCADE 10% | **SPECIAL_COMBO** | combo only on idx>=31 and only at economy k=5 |
| 9 | 401-450 | Candy Crypt | 6 (9,7,6,3,1,2) | SPECIAL_SMITH 35%, SPECIAL_COMBO 25%, BINGO 20%, CHAIN 20% | — | specials + combo gauntlet; rainbow-only `special_kinds=[RAINBOW]` bosses |
| 10 | 451-500 | Midnight Finale | 6 (10,9,7,8,6,3) | all six: CASCADE 20 / SMITH 20 / CHAIN 20 / BURST 15 / BINGO 15 / COMBO 10 | — | legacy finale; bosses carry 2 new-goal types |
| 11 | 501-550 | Sugar Garden | 5, ease-in 4 (12,11,17,18,13,9) | BINGO 35%, COLLECT 25%, SPECIAL_SMITH 20%, CASCADE 20% | — | harvest theme: collect/bingo counts are the ramp, not score (k=5 so specials need no economy drop) |
| 12 | 551-600 | Clockwork Toys | 5, ease-in 4 (14,22,15,11,16,13) | SPECIAL_SMITH 45%, SPECIAL_COMBO 25%, BURST 15%, BINGO 15% | — | specials economy chapter #2 (k=5 native); rainbow bosses |
| 13 | 601-650 | Chocolate Factory | 6, ease-in 5 (16,18,17,9,15,12) | CASCADE 35%, BURST 35%, SPECIAL_SMITH 15%, CHAIN 15% | — | cascade+burst; deep variant (`cascade_min_depth=3`) on bosses; smith/chain levels at economy k=5 |
| 14 | 651-700 | Playroom Parade | 6, ease-in 5 (13,11,18,12,15,22) | CHAIN 35%, SPECIAL_COMBO 30%, CASCADE 20%, BURST 15% | — | chain+combo chapter; all chain/combo levels at economy k=5 |
| 15 | 701-750 | Cosmic Tour | 6, ease-in 5 (19,21,20,14,15,10) | all six, counts x1.15 | — | mastery mix, tighter counts; specials-family at economy k=5 |
| 16 | 751-800 | Event Horizon | 6 (20,19,21,7,10,9) | all six, counts x1.25, bosses 3-goal | — | finale: bosses combine 3 new-goal types (factor ladder renormalised to 0.55 each) |

Within-chapter slot grammar (applies to every chapter, extends the existing
breather/boss rules in `_generated_level`):

| idx | rule |
|---|---|
| `% 10 == 0` (10,20,30,40) | **breather**: moves -2 (existing), exactly ONE goal type, and it is the chapter's easiest type (COLLECT for ch1-4, primary-goal-at-0.8x for ch5+); no CHAIN/COMBO/BURST |
| `25` | **mid-boss**: two goal types, counts x1.0, moves unchanged |
| `50` | **boss**: moves +4 (existing), two signature goal types at x1.2, or three at x1.0 in ch16 |
| others | weighted draw from the chapter mix using `RandomNumberGenerator` seeded `1000003 * n + 17` (same seed convention as today, so levels stay deterministic) |

Ramp order (teaching order):
`COLLECT` (ch1) -> `CASCADE` (ch2) -> `SPECIAL_SMITH` (ch3) -> `CHAIN` (ch5) ->
`BURST` (ch6) -> `BINGO` (ch7) -> `SPECIAL_COMBO` (ch8) -> full mix (ch10) ->
theme mastery (ch11-16).

Score-gate policy by chapter: ch1-3 keep the score gate on every level; ch4+
every level whose primary goal is a new type uses `target_score = 0` (score still
drives stars, not the clear condition) so the campaign reads as "goal first,
score for stars". Keep the existing `_targets()` math to compute the nominal
score and derive the score-free star thresholds `[0, 0.5x, 0.85x]` of it.

Backward compatibility: levels 1-500 keep their legacy definitions byte-identical
(`levels_800.md §6`). The slot grammar above applies only to levels 501-800
(`n > 500`); for 13-500 the existing collect-goal generator is untouched. The
goal-variation work therefore starts at ch11 for generated levels, but the
goal-type rendering/hook layer works for any level number, so a later "variation
retrofit" pass on 1-500 can opt in chapter by chapter behind the golden-snapshot
test.

---

## 3. Special-piece economy tuning

Specials in this engine exist **only** as 4-in-a-row (striped), T/L (bomb) and
5-in-a-row (rainbow) created by the most-valuable-match selection each cascade
wave (`grid.gd:391-419`). There is no spawn-weight knob today, so the economy is
driven by three data levers only:

1. **`type_count` k is the dominant lever.** Fewer types -> longer runs -> more
   4/T/5 matches; it also multiplies cascade waves (`M_k = k*C_k`). Measured
   shape from the header constants: k=3 clears 30 pieces/move vs k=6 4.5, and
   EST specials/move `r_k = 1.20 / 0.70 / 0.40 / 0.25`.
2. **The chapter's `pool` order has no frequency effect** (it only changes which
   types appear; all live types spawn uniformly) — do not use pool reordering as
   an economy knob.
3. **Moves**: `r_k * moves` is the level's expected special supply; boss +4
   moves is a ~+17% supply.

**Economy rule (recommended, data-only):** any level whose goal set contains
SPECIAL_SMITH, CHAIN or SPECIAL_COMBO and whose chapter k is 6 runs at **k-1
(=5)** for that level. That raises the expected supply from 0.25 to 0.40
specials/move (+60%) and is one line in the goal generator (same mechanism as
the existing ch2/4/7 first-10-levels rule). It also keeps the BINGO/COLLECT
levels at full k=6 so the two families do not collide. Chapters 11-12 are natively
k=5 (ch12 is the "specials economy chapter #2") so they need no drop; ch13-16
(k=6) must apply the rule.

Goal-side scaling so the economy feels consistent across chapters:

| goal | scales with | k=3 | k=4 | k=5 | k=6 (econ k=5) |
|---|---|---|---|---|---|
| SPECIAL_SMITH N (24 moves, single goal) | `r_k` | 16 | 9 | 5 | 5 |
| CHAIN N (24 moves, single goal) | `c_k` | 11 | 6 | 4 | 4 |
| SPECIAL_COMBO N | fixed | — | 1 | 1-2 | 1-2 |
| BURST B | `S_k * F_k` | 70 | 40 | 20 | 10 |
| CASCADE N | `q_k` | 12 | 10 | 7 | 5 |
| BINGO N/type | `C_k * f_k` | 67 | 14 | 6 | 4 |

Explicit chapter economy policy:
- **Chapters with specials-family primary goals** (4, 7, 9, 12, 14): the
  specials-family levels use economy k-1; the remainder use full k. Ch4 already
  has k-1 on levels 151-160 by the existing ease-in rule; the new rule applies
  per-goal on top of it.
- **Rainbow goals** (ch9/ch12 bosses, `special_kinds=[RAINBOW]`): k-1 and N=1;
  rainbow needs a 5-in-a-row, the rarest creation, ~EST 0.1 * r_k per move.
- **Chapters 13-16 (k=6)**: economy rule is mandatory for the specials family;
  skipping it would silently make G1/G3/G6 unreachable (0.25/move * 24 * 0.55 ~ 3
  specials expected -> pass rate collapses).
- **New piece types 11-22 (`levels_800.md §1`) add zero mechanics**: special
  creation depends only on match shape, not on type, so `r_k` stays a pure
  function of k. No retuning per type id.
- **No starting specials, no spawn weights, no boosted 4-match probability** in
  this pass (see §4 H7 for the deferred knob if the sim says even k-1 is too
  dry).

---

## 4. Engine hooks required (explicit list)

All hooks are small and additive; nothing changes existing scoring/specials.

**H1 — `Events.special_created(kind: int, piece_type: int)`** (required for G1)
- `scripts/globals/events.gd`: add `signal special_created(kind: int, piece_type: int)`.
- `scripts/grid.gd:417` inside `if spawn_cell >= 0 and not (spawn_cell in cleared):`
  right after `_special_created += 1`:
  `Events.special_created.emit(spawn_kind, int(sp._piece_res.type))`.
- `scripts/grid.gd` `start_level()`: add `_special_created = 0` and
  `_chain_max_wave = 0` (both are currently reset only at scene construction;
  the scene is re-created per level today by `main.gd`, but the reset removes
  the hidden coupling and makes `grid.start_level()` tests safe).

**H2 — `Events.chain_reacted(count: int, max_wave: int)`** (required for G3)
- `grid.gd` `_expand_chain()`: capture the raw depth before the cap, e.g.
  `var _chain_max_wave := 0` set to `max_wave` before `_chain_bonus = mini(...)`.
- `grid.gd` right next to `_spawn_chain_fx(_chain_origins, _combo_count)` (~line
  437): `if not _chain_origins.is_empty(): Events.chain_reacted.emit(_chain_origins.size(), _chain_max_wave)`.
- Do **not** reuse `_chain_bonus` for depth goals: it is clamped to
  `MAX_CHAIN_BONUS = 4`.

**H3 — `Events.special_combo(kind_a: int, kind_b: int)`** (required for G6)
- `grid.gd` `on_swap_requested()` in the accepted-swap branch (`grid.gd:219`,
  next to `_pending_special_clear = plan`):
  `if a.special != Piece.Special.NONE and b.special != Piece.Special.NONE:
   Events.special_combo.emit(a.special, b.special)`.
- Must be the special-vs-special check, not `plan.is_empty()` (rainbow + normal
  piece also produces a plan but is not a "combo x" event).

**H4 — `ScoreManager` per-level stats dictionary** (no new signal, new state)
- New field `_stats := {}` reset in `_start_level()`; signals connected: the
  existing set plus the new `special_created`, `chain_reacted`, `special_combo`,
  and (new connections) `combo_changed`, `combo_ended`.
- Keys and how they are filled:
  - `specials_created` (int) — `+1` on `Events.special_created` (only if kind is
    in `def["special_kinds"]` when present).
  - `specials_by_kind` (Dictionary kind->count) — HUD icons.
  - `_combo_max` (per resolution, from `combo_changed(v)` max), committed at
    `combo_ended` **only when `_moves_spent > 0`** (skips the opening cascade) ->
    `cascade_moves += 1` if `_combo_max >= (cascade_min_depth-1)`,
    `max_cascade_depth = max(_combo_max+1)`, deep_cascade_once flag.
  - `chain_specials += count`, `max_chain_wave = max(..., max_wave)` from H2.
  - `special_combos += 1` from H3.
  - `_move_score` accumulator: reset on `move_used`; `+= amount` on
    `piece_scored`; at `match_resolution_finished` commit
    `best_move_score = max(best_move_score, _move_score)` and
    `burst_hits += 1` if `_move_score >= burst`. Guard the opening cascade: only
    accumulate when at least one `move_used` has been seen this level
    (`_moves_spent > 0`). This ordering is safe: `move_used` is emitted in
    `_consume_move()` before `try_next_match()` in both the swap path and the
    shuffle path, and `match_resolution_finished` comes after the cascade
    settles (`grid.gd:451-457`).

**H5 — `LevelDefs` extension**
- `CHAPTER_COUNT := 16`, `LEVEL_COUNT := 800`, append the 6 chapter rows from
  `levels_800.md §3` (Sugar Garden k=5, Clockwork Toys k=5, Chocolate Factory
  k=6, Playroom Parade k=6, Cosmic Tour k=6, Event Horizon k=6; pools use new
  type ids 11-22 — owned by `levels_800.md`, not redefined here).
- `goal_text()` `_TYPE_NAMES` map gains names for types 11-22 (fallback
  `"Piece %d"` already exists).
- `get_level()` gains goal fields for n > 500: `goals` (Array of `{type, count}`)
  or a flat set of keys `special_goal`, `cascade_goal`, `chain_goal`, `burst`,
  `bingo`, `combo_goal`; plus `special_kinds`, `cascade_min_depth`, `bingo_k`,
  `burst_hits`, and `target_score = 0` for score-free levels.
- `_goal_plan(chapter, idx, rng)` — deterministic selector implementing the §2
  table + slot grammar; draws goal types by weight and computes counts with the
  §1 formulas. Reuse the `_GOAL_FACTOR`-style factor ladder (0.55 / 0.40 / 0.30
  x chapter ramp). Applies the §3 economy rule (k -= 1 for specials-family goals
  when chapter k == 6).
- `is_goal_met(def, score, collected, stats := {})`:
  - score check skipped when `int(def.get("target_score", 0)) <= 0`;
  - existing collect loop unchanged;
  - new checks per §1 (all read from `stats` / `collected`).
  Signature must stay backward-compatible (default `stats = {}`) because
  `tools/test_levels.gd` and `ScoreManager` call it with 3 args today.
- `goal_text(def, stats := {})` — extend for HUD lines (`Specials x2/5`,
  `Cascade x7/10`, `Chain x2/4`, `Burst 20 (best 15)`, `Spread 4/6`).
- `goal_progress(def, score, collected, stats) -> float 0..1` — primary-goal
  fraction for the HUD progress bar; when `target_score > 0` keep the existing
  `score / target_score` behaviour (test-compatible), else use the primary goal.
- `star_count()` unchanged (score thresholds); for score-free levels the def
  stores `stars = [0, round(0.5*nominal), round(0.85*nominal)]`.

**H6 — HUD (`score_manager.gd` / `scenes/game.tscn`)**
- `goal_label`: multi-line (`Goal: ` + lines from `goal_text(def, _stats)`),
  re-rendered on the new events (same place `_update_goal_label()` is called
  today plus `combo_ended` / H1-H3 handlers).
- `progress.value`: from `LevelDefs.goal_progress(...)` instead of hard-coded
  score ratio.
- Optional `_spawn_special_create_fx` already gives the visual anchor for a
  `+1 Special` chip; no new node required.

**H7 — deferred / not in this pass**
- `def["starting_specials"] = [{kind, count}]`: needs a post-fill arming pass
  (in `_ready()` the board is filled by the first `try_next_match()`, which
  would immediately consume/score them; would need a `fill_only` path or arming
  after the opening cascade settles at `match_resolution_finished` with
  `_moves_consumed == 0`). Only add if the sim shows k-1 economy is still too
  dry for CHAIN/COMBO at k=6.
- Anything that raises the probability of a 4/T/5 match (board generation bias,
  dispenser weighting) touches `match3_core`/spawn and is **out of scope** per
  the no-new-mechanics constraint.

**Verification checklist once the hooks land (headless):**
1. `tools/test_levels.gd` — extend: every level 501..800 in ch11-16 has a
   non-empty goal set, all counts >= 2, score-free levels judge correctly with
   score 0; levels 1..500 unchanged (golden snapshot, `levels_800.md §6`).
2. `tools/test_specials.gd` — assert `special_created` fires once per 4/T/5
   match, `chain_reacted` count matches `_chain_origins.size()`, and
   `special_combo` does NOT fire for rainbow+normal.
3. `tools/autoplay.gd` — replay a spot-check chapter (e.g. ch3, ch7, ch12) and
   assert pass rate within +-15% of the calibration table.
4. Restore `tools/match3_mc_sim.py` (missing) and regenerate `r_k`, `q_k`,
   `c_k`, `p_k`, `B_k` instead of relying on the EST columns.

## 2026-12-25 multi-model cross-review (radllm / radllm-code / alibaba ds flash)

Wave 1: 6 workers (goals / variations / art / FX / audio / curve). Wave 2: 3 cross-reviewers adjudicated. Adopted into level_defs.gd (ch11-16 only, ch1-10 golden-digest frozen):
- V1: ch11+ breather moved idx%10==0 -> idx%10==7 (17/27/37/47, idx 7 excluded: ease-in window); back half (idx>25) +1 move; boss 31+-1.
- G1: ch11 staircase cascade(15-29) -> smith(30-39) -> bingo(40+); bingo (hardest special goal) no longer introduced first.
- G2: ch12 smith-main(15-34) / combo-secondary(35+); cascade identity moved to ch11.
- C1: ch13-16 score-free star multipliers 0.5/0.85 -> 0.65/1.10 of nominal (3-star was ~0.85-0.91x greedy P40 = near-automatic; now ~1.13x P40).
- Safety: test_levels golden digest of levels 1..500 (sha256) added; freeze previously enforced by gating only.

Rejected: C2 ch16 chain restructure (2/3 reviewers; count=4 is the shared 0.75xP50 calibration, no sim evidence); S1 cascade pitch ladder + S2 invalid whoosh (already implemented: runtime pitch ladder grid.gd play_sfx(chain, 1.0+0.08*min(combo,6)), v_invalid SFX wired); weighted-random goal mixing (breaks deterministic teaching order); seed/rng-order changes (reshuffles 501-800 calibration); per-chapter hue overrides (doubles PNG count); removing black-hole (ch16 identity); bloom/custom fragment shaders (gl_compatibility perf); looping music (APK size + battery); slow-motion time_scale (cascade timer risk).
Deferred (adopted, not yet implemented): A1 marble(15) silhouette redraw (weakest piece, in 4/6 ch11-16 pools); A2 hue fixes sun(21)/clock(14) + cat(11)/donut(18); FX1 5+ match color pulse + shake; FX2 rainbow+rainbow cross beams.

Implemented 2026-12-25 (v0.2.1): A1 marble redrawn as glass marble (sphere + glint diamond silhouette, cat's-eye ribbons, gen_pieces2_art.py shape_marble/_det_marble); A2 via programmatic tints only (no new PNGs): piece.gd TYPE_TINTS clock -> Color(0.72,0.88,1.12) silver-blue, donut -> Color(1.12,0.60,0.98) magenta, applied in Piece.init and multiplied by set_selected; FX1 post_fx.gdshader pulse/pulse_color uniforms + VisualFx.pulse() + fx_pool.spawn_big_pulse() (400ms throttle, warm-gold->hot-pink by combo) + zoom_pulse() board scale punch (grid.reset_fx_state cancels it); FX2 fx_pool "rainbow_wipe" kind (white cross + 4 hue beams + rainbow sweep + 3 shockwaves) dispatched from grid._play_combo_plan_fx on rainbow+rainbow. Bench: tools/bench_fx.tscn, 60fps sustained 6s stress on Intel UHD 770 (Compatibility).
