# Pieces Art — Extended Themes (types 11–22)

Status: design only. No generator code or sprites yet.
Baseline read: `tools/gen_candy_art.py` (64×64 RGBA, 4× supersampling,
analytic SDF masks, `shade_piece`/`_candy_light`/`_apply_gloss`),
`tools/gen_new_pieces.py`, `tools/gen_bright_pieces.py`,
`resources/scripts/piece_res.gd` (`PieceType` 1–10),
`scripts/grid.gd` (`PIECE_FX_COLORS` 1–10, `SPRITE_SIZE = 32`,
6×8 board), `scripts/level_defs.gd` (10 chapters × 50 levels,
`pool` ordered — a level spawns the first `type_count` entries).

## 0. Design rules (apply to every new type)

- **One type per theme, ids 11–22.** 22 types total is the ceiling for
  hue separation (see §3); do not split a theme into two types without
  re-checking pool hue gates. "Nine planets" is one type (ringed planet);
  other planets are palette variants of the same silhouette, not new ids.
- **Brightness gate (same as candy pass):** base fill HSV
  `sat ≥ 0.85, val ≥ 0.95`; generated sprite must pass
  `sprite_stats`: `mean_sat ≥ 0.55`, `mean_val ≥ 0.70` (opaque pixels).
  All hex colors below are chosen at sat ≥ 0.85 / val ≥ 0.95.
- **Silhouette first, color second.** At 32 px on screen each type must
  read by outline alone (grayscale test). No two types in the same
  chapter pool may share both silhouette family and hue band.
- **SDF only.** Every shape is a signed-distance field or a union /
  difference / ring of SDF primitives (circle, ellipse, rounded-square,
  drop, diamond, hexagon, star, polygon, annulus). Detail marks
  (eyes, hands, sprinkles) are small SDF masks composited after shading.
- **Fill:** `FILL_PX = 54` inside the 64 px canvas, same as candy.
  Outline: dark rim from `_candy_light` (depth-based), gloss from
  `_apply_gloss` (top-left specular + glint). No new lighting model.

## 1. Extended PieceType enum (append after LIGHTNING; ids 1–10 unchanged)

```gdscript
# resources/scripts/piece_res.gd — append only, never renumber
enum PieceType {
    NONE, BAT, CANDLE, GHOST, HAT, PUMPKIN, SPIDE_WEB,
    SKULL, TOAD, CANDY, LIGHTNING,
    CAT, ROSE, BALLOON, CLOCK, MARBLE, CHOCOLATE,
    ICE_CREAM, DONUT, PLANET, BLACK_HOLE, SUN, SPINNING_TOP,
}
# ids: 11 CAT, 12 ROSE, 13 BALLOON, 14 CLOCK, 15 MARBLE, 16 CHOCOLATE,
#      17 ICE_CREAM, 18 DONUT, 19 PLANET, 20 BLACK_HOLE, 21 SUN,
#      22 SPINNING_TOP
```

| id | Enum | Theme | Shape (SDF primitives) | Colors (bright) | Silhouette note @32 px |
|----|------|-------|------------------------|-----------------|-----------------------|
| 11 | CAT | cute animals | circle head + 2 triangle ears (polygon union) + 2 eye dots (detail) | `#FF5FA2` pink, `#FFD6E8` cheek, `#2B1B3D` eyes | Pointy ears on a round head — only type with ears; reads instantly. |
| 12 | ROSE | flowers | 5-petal union of 5 circles around a center circle + 2 leaf ellipses | `#FF2E63` red-pink, `#FFC93C` center, `#3DDC5A` leaves | 5-petal flower with yellow heart; no other type has petals. |
| 13 | BALLOON | balloons | ellipse body + small triangle knot below + string line (thin box) | `#00CFFF` cyan, `#FF5FA2` stripe, `#FFFFFF` gloss | Tall ellipse with a knot tail — the only vertical-with-tail shape. |
| 14 | CLOCK | clocks | circle face + 2 hand boxes (hour/min) + center dot | `#FF9F1C` orange face, `#FFF3B0` dial, `#2B1B3D` hands | Round face with two hands — only type with straight internal lines. |
| 15 | MARBLE | marbles | circle + swirl: 2 arc bands (annulus sectors) + white highlight dot | `#2E9BFF` blue, `#7CFF6B` swirl, `#FFFFFF` dot | Round gem with a green swirl — vs CAT (ears) and CLOCK (hands). |
| 16 | CHOCOLATE | chocolate | rounded-square bar + 3×2 bump grid (small rounded squares, detail) | `#B5651D`→ brighten `#E07B2A` caramel, `#FFD166` foil edge, `#7A3B12` bumps | Chunky square with a 6-bump grid — only square with internal grid. |
| 17 | ICE_CREAM | desserts | cone: triangle (polygon) + scoop: circle on top + drip blob | `#FF6FB5` pink scoop, `#FFC93C` cone, `#FFFFFF` cream | Triangle cone under a round scoop — only cone shape. |
| 18 | DONUT | donuts | annulus (ring) + frosting blob (offset circle, clipped) + sprinkle dots | `#FF4D8D` pink frosting, `#FFC93C` dough, `#FFFFFF` sprinkles | Ring with a hole — the only donut/annulus silhouette. |
| 19 | PLANET | nine planets | circle + tilted ring ellipse (annulus, rotated) | `#FFC93C` gold body, `#FF8C42` bands, `#FFF3B0` ring | Ringed planet — ring crosses the disc; unique diagonal ellipse. |
| 20 | BLACK_HOLE | black hole | dark disc (circle) + accretion ring (annulus, orange) + photon dot | `#1A1033` core, `#FF6B1A` accretion, `#FFD166` rim | Black disc with glowing orange ring — darkest type, unmistakable. |
| 21 | SUN | sun | circle + 8 triangular rays (polygon star, r_out 1.0 / r_in 0.72) | `#FFD60A` yellow, `#FF9F1C` rays, `#FFF3B0` face | Spiky sun — only type with 8 long rays (vs 5-point star type 6). |
| 22 | SPINNING_TOP | spinning top | polygon body (wide skirt + narrow neck) + stem circle on top | `#B388FF` violet, `#FF5FA2` skirt band, `#FFD60A` tip | Wide skirt + stem — only type with a stem on top and a skirt. |

Notes:

- CAT/ROSE/BALLOON/CLOCK/MARBLE/CHOCOLATE/ICE_CREAM/DONUT/PLANET/
  BLACK_HOLE/SUN/SPINNING_TOP are all single-mask SDF unions; detail
  marks (eyes, hands, bumps, sprinkles, swirl) are separate small
  masks drawn after `shade_piece`, never part of the alpha silhouette.
- BLACK_HOLE is the only intentionally dark type: its *ring* carries
  the brightness (sat 0.95, val 1.0), so the pool hue gate still passes
  on the ring pixels; verify with `sprite_stats` (mean_val gate is
  waived for id 20 only, mean_sat gate is not).
- CHOCOLATE base `#E07B2A` (not realistic brown) keeps val ≥ 0.88;
  the dark bump detail `#7A3B12` is detail-only, not the fill.

## 2. Chapter pools — 16 chapters, 6 types each

Assumption (decision needed): the current plan is 10 chapters × 50 =
500 levels (`level_defs.gd`). This proposal keeps 50 levels/chapter →
**16 × 50 = 800 levels** (`LEVEL_COUNT`, `CHAPTER_COUNT` change;
`_RATE`/`_COLLECT_RATE` per `type_count` unchanged, so targets stay
calibrated). If 500 levels must be kept, use 31–32 levels/chapter and
re-run `tools/test_levels.gd` expectations.

Pool order matters: a level spawns the first `type_count` entries, so
the chapter's theme type is always first (present even at k=3), then
the previous themes in reverse order (sliding window over the theme
cycle). `k` = dominant `type_count` for the chapter.

| Ch | Theme | k | Pool (ordered, first k spawn) |
|----|-------|---|-------------------------------|
| 1 | Candy | 3 | 1, 2, 3, 4, 5, 6 |
| 2 | Animals | 3 | 11, 1, 2, 3, 4, 5 |
| 3 | Flowers | 4 | 12, 11, 1, 2, 3, 4 |
| 4 | Balloons | 4 | 13, 12, 11, 1, 2, 3 |
| 5 | Clock | 4 | 14, 13, 12, 11, 1, 2 |
| 6 | Marble | 5 | 15, 14, 13, 12, 11, 1 |
| 7 | Chocolate | 5 | 16, 15, 14, 13, 12, 11 |
| 8 | Dessert | 5 | 17, 16, 15, 14, 13, 12 |
| 9 | Donut | 5 | 18, 17, 16, 15, 14, 13 |
| 10 | Planets | 6 | 19, 18, 17, 16, 15, 14 |
| 11 | Black Hole | 6 | 20, 19, 18, 17, 16, 15 |
| 12 | Sun | 6 | 21, 20, 19, 18, 17, 16 |
| 13 | Spinning Top | 6 | 22, 21, 20, 19, 18, 17 |
| 14 | Candy Returns | 6 | 1, 11, 12, 13, 14, 15 |
| 15 | Cosmos Mix | 6 | 19, 20, 21, 22, 18, 17 |
| 16 | Grand Finale | 6 | 22, 21, 20, 19, 18, 17 |

Rules enforced by this table:

- Every pool has 6 distinct ids; every new type debuts at pool
  position 1 of its theme chapter and stays in the next 5 pools
  (gradual introduction, no type appears from nowhere).
- No pool contains two types with the same silhouette family
  (e.g. chapters 14–16 re-mix only after all 12 themes exist).
- Collect goals in `level_defs.gd` must only reference pool members
  (existing invariant); chapters 14–16 collect goals should favor
  the theme types (11–22) over candy 1–6.
- Hue separation is checked **per pool** (≥ 40° between pool members),
  not globally across all 22 types — 22 hues cannot all be 40° apart.
  Known tight pairs to watch: 11 CAT pink vs 12 ROSE red-pink
  (separated by silhouette: ears vs petals); 21 SUN yellow vs
  17 ICE_CREAM cone yellow (separated by rays vs cone).

## 3. Art pipeline — extend `gen_candy_art.py`

Do **not** edit `gen_candy_art.py` in place. Copy it to
`tools/gen_pieces2_art.py` and extend the copy; candy output stays
byte-identical and reproducible.

### 3.1 New shape functions (all return alpha masks like existing ones)

Reuse: `shape_circle`, `shape_rounded_square`, `shape_drop`,
`shape_diamond`, `shape_hexagon`, `shape_star`, `_polygon_sdf`,
`_grid`, `_alpha_from_dist`, `fit_mask`.

Add (each ~10–25 lines, same `_grid`/`_alpha_from_dist` pattern):

- `shape_ellipse(rx, ry)` — BALLOON body, ROSE leaves.
- `shape_annulus(r_out, r_in)` — DONUT, BLACK_HOLE ring, PLANET ring
  (rotate the ellipse ring by −20° for PLANET).
- `shape_heart()` — optional BALLOON variant; not required for v1.
- `shape_petal_flower(n=5)` — union of `n` offset circles + center
  circle (ROSE).
- `shape_cat()` — circle ∪ 2 triangle polygons (ears).
- `shape_cone_scoop()` — triangle ∪ circle (ICE_CREAM).
- `shape_top()` — polygon skirt ∪ stem circle (SPINNING_TOP).
- `shape_sun()` — `shape_star`-style polygon with 8 rays,
  `r_in = 0.72` (longer inner radius than type 6's 0.47).
- `shape_clock()` — circle only; hands are detail masks.
- `shape_choc_bar()` — rounded-square + 3×2 bump detail masks.
- `shape_marble()` — circle only; swirl is a detail mask.

Composite helper: `union(*masks)` / `subtract(mask, cut)` on alpha
arrays (max / min), so every new shape is a composition of the above.

### 3.2 Palette constants

```python
# tools/gen_pieces2_art.py — one entry per type: (hue, sat, val, detail colors)
PIECES2 = [
    ("pieces2_11_cat.png",        11, 330.0, 0.88, 0.99, shape_cat,        "pink cat"),
    ("pieces2_12_rose.png",       12, 345.0, 0.88, 0.99, shape_petal_flower, "red-pink rose"),
    ("pieces2_13_balloon.png",    13, 195.0, 0.90, 0.99, shape_ellipse,    "cyan balloon"),
    ("pieces2_14_clock.png",      14,  35.0, 0.88, 0.99, shape_circle,    "orange clock"),
    ("pieces2_15_marble.png",     15, 210.0, 0.88, 0.99, shape_circle,     "blue marble"),
    ("pieces2_16_chocolate.png",  16,  28.0, 0.85, 0.95, shape_choc_bar,  "caramel choc bar"),
    ("pieces2_17_ice_cream.png",  17, 330.0, 0.88, 0.99, shape_cone_scoop, "pink ice cream"),
    ("pieces2_18_donut.png",      18, 335.0, 0.88, 0.99, shape_annulus,   "pink donut"),
    ("pieces2_19_planet.png",     19,  45.0, 0.88, 0.99, shape_planet,     "gold ringed planet"),
    ("pieces2_20_black_hole.png", 20,  25.0, 0.95, 1.00, shape_black_hole,"black hole + orange ring"),
    ("pieces2_21_sun.png",        21,  50.0, 0.90, 0.99, shape_sun,        "yellow sun"),
    ("pieces2_22_top.png",        22, 265.0, 0.88, 0.99, shape_top,        "violet spinning top"),
]
```

Brightness/saturation targets: base `sat ≥ 0.85, val ≥ 0.95` (above
defaults); detail colors from §1 hex table. Hue values are starting
points — final check is `sprite_stats` on the generated PNG, not the
constant.

### 3.3 Shading / outline / gloss

- Keep `_candy_light` + `_apply_gloss` unchanged: dark rim from
  depth, top-left specular, small glint. This is the "candy-juice"
  look; do not add a second lighting pass.
- Add `shade_piece_multi(mask, base_hue, details)` where `details`
  is a list of `(detail_mask, rgb)` composited **after** gloss, so
  eyes/hands/sprinkles stay crisp and un-glossed. Detail masks are
  SDF alpha arrays at HI resolution, same as shape masks.
- BLACK_HOLE: shade the ring with `shade_piece` (hue 25, sat 0.95),
  then paint the core disc near-black `#1A1033` as a detail mask.
- Reuse `finalize()` (premultiplied LANCZOS downsample → straight
  alpha) and `sprite_stats()` / `hue_dist()` verification verbatim.

### 3.4 Output paths and verification

- Output: `assets/drawables/pieces2/pieces2_<id>_<name>.png`
  (64×64 RGBA). Overlays (stripe/bomb/rainbow) are type-agnostic —
  reuse `assets/drawables/candy/` overlays, do not regenerate.
- Preview: `build/pieces2_art_preview.png` (reuse `build_preview`,
  6×2 grid, 4× nearest upscale).
- Verification gates (fail the run, exit 1, like candy):
  1. every sprite `mean_sat ≥ 0.55` (BLACK_HOLE included);
  2. every sprite `mean_val ≥ 0.70` (BLACK_HOLE waived);
  3. pairwise hue separation ≥ 40° **within each chapter pool** (§2),
     not across all 22 types;
  4. bbox ≥ 48×48 px (fill check) for every sprite.
- Run: `python tools/gen_pieces2_art.py` (PIL + numpy only, same as
  candy). Then import in Godot, create one `PieceRes` `.tres` per new
  type pointing at `res://assets/drawables/pieces2/...`, and add the
  types to `pieces_resources` in the scene.

## 4. FX color table — `scripts/grid.gd` `PIECE_FX_COLORS`

Append (do not renumber 1–10). Values are the primary fill hue at
full saturation, matching §1:

```gdscript
# Types 11-22: extended themes (pieces_art.md §1).
11: Color(1.00, 0.37, 0.64),  # CAT pink
12: Color(1.00, 0.18, 0.38),  # ROSE red-pink
13: Color(0.00, 0.81, 1.00),  # BALLOON cyan
14: Color(1.00, 0.62, 0.11),  # CLOCK orange
15: Color(0.18, 0.61, 1.00),  # MARBLE blue
16: Color(0.88, 0.48, 0.16),  # CHOCOLATE caramel
17: Color(1.00, 0.44, 0.71),  # ICE_CREAM pink
18: Color(1.00, 0.30, 0.55),  # DONUT pink
19: Color(1.00, 0.79, 0.24),  # PLANET gold
20: Color(1.00, 0.42, 0.10),  # BLACK_HOLE accretion orange
21: Color(1.00, 0.84, 0.04),  # SUN yellow
22: Color(0.70, 0.53, 1.00),  # SPINNING_TOP violet
```

BLACK_HOLE uses the accretion-ring orange (not the black core) so
match bursts stay visible. `PIECE_FX_COLORS.get(type, Color.WHITE)`
fallback in `grid.gd` already covers missing ids, but all 22 must be
present before chapters 2+ ship.

## 5. Integration checklist (after this doc)

1. `piece_res.gd`: append enum values (§1). No other change.
2. `tools/gen_pieces2_art.py`: copy + extend (§3); generate + verify.
3. `grid.gd`: append `PIECE_FX_COLORS` 11–22 (§4).
4. `level_defs.gd`: replace `_CHAPTERS` with the 16-chapter table
   (§2); set `CHAPTER_COUNT = 16`, `LEVEL_COUNT = 800` (or keep 500
   with 31–32/chapter — decision in §2); update header comment.
5. `tools/test_levels.gd`: update chapter-boundary / pool expectations
   (currently asserts 10 chapters, skull by ch 8, lightning by ch 10).
6. Create 12 `PieceRes` `.tres` resources; add to `pieces_resources`.
7. Playtest chapters 2, 6, 11, 16 at 32 px: grayscale silhouette
   check + pool hue check on the actual board.
