# FX Upgrade Design — "Gorgeous Large-Scale Clears"

Status: DESIGN (not implemented). Target: Godot 4.7.2, `gl_compatibility`,
60 fps mid-range phone, viewport 216x384, board 6x8 @ 32 px (192x256).
All FX stay pooled/pre-allocated; **zero runtime node allocation**. Tweens
are allowed (existing code already creates one tween per primitive; tweens
are not nodes). All new visuals reuse `fx/glow.png` + the single shared
`CanvasItemMaterial` ADD blend so 2D batching keeps draw calls flat.

## 0. Verified inventory (what we build on)

`scripts/fx_pool.gd` (FxPool, child of Grid at origin → **grid-local px**):

| Pool | Size | Primitive | Lifetime |
|---|---|---|---|
| `_bursts` | 14 | GPUParticles2D, 22 pts, additive glow, velocity 40–120·strength, gravity 160 | 0.55 s |
| `_labels` | 6 | floating score/combo label | 0.35 s |
| `_halos` | 12 | additive halo 40 px, scale 0.55→1.3, fade | 0.32 s |
| `_shockwaves` | 6 | additive ring 32 px → radius/128 scale, quad-out | arg (0.2–0.36 s) |
| `_beams` | 6 | stretched glow bar from→to | arg (0.20–0.22 s) |
| `_sweeps` | 4 | travelling halo (rainbow sweep) | 0.45 s |
| `_sfx` | 8 | AudioStreamPlayer, bank: match_3/4/t/5, stripe_h/v, bomb, rainbow, chain, special_create, swap, invalid | — |
| `_audios` | 3 | legacy score blip | — |

Existing API (exact signatures):
`spawn_burst(pos, color, strength=1.0)`, `spawn_big_burst(pos, color, strength=1.6, with_ring=true)`
(= 2 bursts + optional 58 px ring), `spawn_halos(pos, color, strength=1.0)`,
`spawn_shockwave(pos, color, max_radius_px=72.0, duration=0.26)`,
`spawn_beam(from, to, color, thickness_px=10.0, duration=0.20)`,
`spawn_rainbow_sweep(from, to, duration=0.45)`, `spawn_label(text, at, combo=0)`,
`play_sfx(name, pitch=1.0, volume_db=0.0)`, `play_score_blip(combo)`,
`shake(strength=0.35, duration=0.16)` (grid offset, amp=3·clamp(strength,0,2),
headless no-op), `play_event_fx(kind, pos, color, combo=0)` with kinds
`m3|m4|mt|m5|stripe_h|stripe_v|bomb|rainbow|combo_big|swap|invalid`,
`reset()`. `st = 1 + 0.25*mini(combo,4)` inside the dispatcher.

`fx/VisualFx.gd` (autoload): `flash(color, strength, decay)` (decay ≈ 1/s;
visible ≈ strength/decay s), `configure({"vignette": x, ...})`, adaptive
`quality()` 2=full bloom / 1=lite / 0=off, steps down below 48 fps.
Headless = pure no-op.

Timing backbone (`piece_group_tweener.gd`): pop = 45 ms swell + 75 ms shrink,
then 200 ms timer → **one cascade wave ≈ 320 ms** + drop time. All FX below
are timed against that beat. `_combo_count` is 0 on the first wave; the UI
prints `COMBO x(combo+1)`, so "combo x3+" = `_combo_count >= 2`.

Colors: piece tiers use `grid.gd PIECE_FX_COLORS[type]` (dominant type of the
cleared group). Escalation accents: gold `Color(1.0, 0.85, 0.35)`, warm
`Color(1.0, 0.62, 0.25)`, white `Color.WHITE`.

---

## 1. Tiered FX escalation

`pos` = grid-local centroid of the cleared group unless stated. `col` =
dominant piece color. `st = 1 + 0.25*mini(combo,4)`. Calls are additive on
top of the existing per-piece `spawn_burst`+`spawn_halos` loop in
`_spawn_match_fx` (kept for all tiers — it is the "every gem pops" baseline).

### T0 — match-3 (count == 3, no special)
Unchanged baseline. 3 bursts (66 pts) + 3 halos, `play_score_blip`.
No flash, no shake, no ring. Reads as "clean", so bigger tiers contrast.

### T1 — match-4 (count == 4 / MATCH_4)
Baseline + one centroid ring + tiny flash. New dispatcher kind `"clear4"`
(creation flourish `m4` already plays from `_spawn_special_create_fx`; do
**not** double-play `special_create`):
```gdscript
fx.play_event_fx("clear4", centroid, col, combo)
# inside FxPool:
spawn_shockwave(pos, col, 52.0, 0.22)
spawn_halos(pos, col.lerp(Color.WHITE, 0.3), st * 1.3)
_flash(col.lerp(Color.WHITE, 0.3), 0.14, 6.5)      # ~150 ms visible
play_sfx("match_4", 1.0 + 0.04 * mini(combo, 6), -2.0)
```
Timing: ring 0–220 ms, flash 0–150 ms. Budget: +1 ring, +1 halo, 0 bursts.

### T2 — match-5 / T / L (count >= 5 or MATCH_T / MATCH_5)
Baseline + **double ring** (second ring delayed 80 ms via one tween) +
shake + star pop (new, §2.2) + flash. Kinds `"clear5"` / `"clearT"`:
```gdscript
fx.play_event_fx("clear5", centroid, col, combo)   # or "clearT"
# inside FxPool:
spawn_shockwave(pos, col, 64.0, 0.26)
_defer_call(0.08, func(): spawn_shockwave(pos, col.lerp(Color.WHITE,0.4), 96.0, 0.30))
spawn_star_pop(pos, col.lerp(Color.WHITE, 0.5), 1.4)   # new pooled star
shake(0.22, 0.14)
_flash(col.lerp(Color.WHITE, 0.4), 0.20, 5.5)
play_sfx("match_5", 1.0, -1.0)   # "match_t" for clearT
```
Timing: ring1 0–260, ring2 80–380, star 0–320, shake 0–140, flash 0–180 ms.
Budget: +2 rings, +1 star, +1 halo; bursts unchanged (5×22 = 110 pts).

### T3 — combo x3+ (`_combo_count >= 2`)
Per-wave escalation already exists (strength ramp, rising `chain` blip,
warm flash at combo>=2, `COMBO xN` label). Add, **throttled** to waves that
actually deserve it (`count >= 5 or _chain_bonus > 0`) so back-to-back small
cascades don't strobe:
```gdscript
fx.play_event_fx("combo_big", centroid, Color(1.0, 0.9, 0.5), combo)  # existing kind
fx.vignette_pulse(0.12, 0.30)   # new VisualFx helper (§2.4), via FxPool wrapper
```
`combo_big` today = 3 big bursts (6 burst slots) + 110 px ring + shake 0.6 +
flash 0.55. Keep it, but gate: at most **one `combo_big` per 400 ms**
(FxPool stores `_last_combo_big_ms`, skips if sooner — ring overwrite would
otherwise eat the per-piece bursts). Label stays `COMBO xN` (existing).
Timing: everything 0–360 ms, inside the 320 ms wave beat + overlap.

### T4 — chain wave 2+ (specials fired inside a cascade)
Today `_spawn_chain_fx` fires **all origins simultaneously** and `bomb`
spawns 9 `spawn_big_burst` = 18 burst slots (pool is 14 → guaranteed
overwrite churn). Upgrade:
1. `_expand_chain` appends the BFS wave depth: `_chain_origins.append([i, p.special, wave])`.
2. `_spawn_chain_fx` staggers by depth: `delay = (wave-1) * 0.07` s, via
   `play_event_fx_deferred(kind, pos, col, combo, delay)` (§2.5). The chain
   then *visually propagates* instead of flashing once.
3. New bomb recipe (kind `"bomb"` replaced, same name): center big burst +
   4 corner mediums instead of 9 bigs:
```gdscript
spawn_big_burst(pos, col, 1.9, true)                      # 2 bursts + ring
for k in [Vector2(-26,-26), Vector2(26,-26), Vector2(-26,26), Vector2(26,26)]:
    spawn_burst(pos + k, col.lerp(Color.WHITE, 0.25), 1.2) # 4 bursts
spawn_shockwave(pos, Color(1.0, 0.82, 0.45), 84.0, 0.30)
shake(0.5, 0.24); play_sfx("bomb", 1.0, 0.0)
_flash(Color(1.0, 0.72, 0.35), 0.42, 5.0)
```
   6 burst slots instead of 18; two staggered bombs still fit the 14 pool.
4. Stripes get a **double beam** (thin echo 60 ms later, 0.6× thickness) —
   2 beam slots per stripe, pool 6 still covers a 3-stripe wave.
Aggregate shake stays `min(0.35 + 0.12*origins, 0.9)` (existing).

### T5 — special fired by swap (special+special combos)
`_plan_special_swap` already computes cross / 5x5 / 3-row+3-col / rainbow
plans but they render as generic per-origin FX. Add one dedicated kind per
plan, fired **once at `b.position`** (the plan center), and suppress the
per-origin duplicate for the two swapped specials:

| Plan | New kind | Recipe (all existing pools) |
|---|---|---|
| striped+striped | `"cross"` | `spawn_beam(Vector2(0,pos.y), Vector2(192,pos.y), WHITE, 14, 0.24)` + `spawn_beam(Vector2(pos.x,0), Vector2(pos.x,256), WHITE, 14, 0.24)`; 4 hue bursts along the axes (`Color.from_hsv(k/4.0,0.8,1)`, strength 1.4); `spawn_shockwave(pos, WHITE, 100, 0.30)`; `shake(0.5,0.20)`; `_flash(WHITE,0.35,6.0)`; sfx stripe_h + stripe_v |
| bomb+bomb | `"mega_bomb"` | 3 rings staggered 0/70/140 ms, radii 78/112/148 px, dur 0.30/0.34/0.38; `spawn_big_burst` center 2.2 + 4 corner bigs 1.5 (10 burst slots, ring-safe); `shake(0.8,0.30)`; `_flash(warm,0.50,4.5)`; sfx bomb pitch 0.8 + bomb pitch 1.1 delayed 90 ms |
| striped+bomb | `"storm"` | 2 H-beams (rows pos.y±32) + 2 V-beams (cols pos.x±32), staggered 50 ms each, thickness 12, dur 0.24; 3 rings 60/90/120 px; `shake(0.6,0.26)`; `_flash(warm,0.40,5.0)`; sfx stripe_h + bomb |
| rainbow+X | `"rainbow"` (existing) | add a 2nd `spawn_rainbow_sweep` to the opposite corner (sweeps pool 4) + `spawn_star_pop(pos, WHITE, 1.6)` |

Timing: beams 0–240 ms, rings 0–520 ms (mega), shake ≤ 300 ms — all inside
one wave beat; the staggered rings are what sells "huge".

### T6 — level clear (+ 3-star)
New `FxPool.celebrate_level_clear(stars: int, star_row_y: float)` (§2.1/2.2),
called from `main.on_level_cleared`. Screen-space (CanvasLayer), sequence:

| t (ms) | Action |
|---|---|
| 0 | `_flash(Color.WHITE, 0.35, 4.0)`; `play_sfx("rainbow", 1.0, 0.0)` |
| 120 | confetti emitter `emitting = true` (64 pts, 2.4 s life, auto-stop at 2600 ms) |
| 200 | gold ring at board center screen pos: `spawn_shockwave` is grid-local → use the screen-space star pool instead: `spawn_star_pop(center, gold, 2.0)` |
| 300 / 550 / 800 | one `spawn_star_pop` per earned star at the result panel's star row (x = 78/108/138, y = `star_row_y`), gold, strength 1.5; `play_sfx("special_create", 1.0+0.15*k, -2.0)` each |
| 300 | `vignette_pulse(0.25, 0.60)`; `play_sfx("chain", 1.2, -2.0)` |
| 900 (3-star only) | `spawn_label("PERFECT!", Vector2(108, star_row_y - 26), 4)` + 3 extra hue bursts around the panel top |

Result overlay still appears immediately (no test/timing regression); the
celebration CanvasLayer (layer 3) renders **above** it.

---

## 2. New pooled FX (all pre-allocated in `_ready`)

### 2.1 Confetti rain — `MAX_CONFETTI := 1`
One GPUParticles2D on a dedicated `CanvasLayer` (layer 3, above the result
overlay, below nothing else we own). Screen-space, so no grid-offset math.
Only one celebration can run at a time → pool of 1 is correct, not a limit.
```gdscript
# _ready() additions (one-time):
_confetti_layer = CanvasLayer.new()
_confetti_layer.layer = 3
add_child(_confetti_layer)
_confetti = GPUParticles2D.new()
_confetti.one_shot = false
_confetti.emitting = false
_confetti.amount = 64
_confetti.lifetime = 2.4
_confetti.texture = _burst_tex            # shared glow.png
_confetti.material = _add_mat            # shared ADD material
_confetti.position = Vector2(108, -8)    # top-center of 216x384
var cm := ParticleProcessMaterial.new()
cm.direction = Vector3(0, 1, 0)
cm.spread = 55.0
cm.initial_velocity_min = 40.0
cm.initial_velocity_max = 110.0
cm.gravity = Vector3(0, 220, 0)
cm.scale_min = 0.05
cm.scale_max = 0.12                      # 6-15 px soft rects
cm.hue_variation_min = -0.12
cm.hue_variation_max = 0.12
cm.angular_velocity_min = -180.0
cm.angular_velocity_max = 180.0
var ramp := Gradient.new()               # alpha fade at end of life
ramp.set_color(0, Color(1, 1, 1, 1))
ramp.set_color(1, Color(1, 1, 1, 0))
cm.color_ramp = ramp
_confetti.process_material = cm
_confetti_layer.add_child(_confetti)

# runtime (no allocation):
func start_confetti(duration: float = 2.6) -> void:
    if DisplayServer.get_name() == "headless":
        return
    _confetti.emitting = true
    if _confetti_stop != null and _confetti_stop.is_valid():
        _confetti_stop.kill()
    _confetti_stop = create_tween()
    _confetti_stop.tween_interval(duration)
    _confetti_stop.tween_callback(func(): _confetti.emitting = false)
```
`reset()` adds `_confetti.emitting = false` + kill `_confetti_stop`.

### 2.2 Star pop — `MAX_STARS := 6`
Procedural 4-point star texture generated **once** in `_ready` (same pattern
as `_make_dot_texture`, 32x32 Image loop, `ImageTexture.create_from_image`).
Six additive Sprite2D slots, ring buffer, self-hiding tween:
```gdscript
func spawn_star_pop(pos: Vector2, color: Color, strength: float = 1.0) -> void:
    if _stars.is_empty():
        return
    var s: Sprite2D = _stars[_star_idx]
    _star_idx = (_star_idx + 1) % _stars.size()
    var tw: Tween = s.get_meta("tween") if s.has_meta("tween") else null
    if tw != null and tw.is_valid():
        tw.kill()
    s.position = pos
    s.modulate = Color(color.r, color.g, color.b, 0.95)
    s.rotation = randf_range(-0.4, 0.4)
    s.scale = Vector2.ONE * 0.15
    s.visible = true
    var peak := 0.9 * clampf(strength, 0.5, 2.2)   # 32px tex -> ~29-63 px
    tw = s.create_tween().set_parallel(true)
    tw.tween_property(s, "scale", Vector2.ONE * peak, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
    tw.tween_property(s, "rotation", s.rotation + 0.6, 0.32)
    tw.tween_property(s, "modulate:a", 0.0, 0.32).set_delay(0.06)
    tw.finished.connect(_on_halo_finished.bind(s))
    s.set_meta("tween", tw)
```
Used by T2, rainbow, and the 3-star row. 6 slots ≥ 3 stars + 2 board pops.

### 2.3 Combo dispatcher kinds — no new nodes
`clear4`, `clearT`, `clear5`, `cross`, `mega_bomb`, `storm` are new `match`
arms in `play_event_fx` composed purely from §0 primitives (§1 recipes).
`mega_bomb`'s 10 burst slots intentionally ride the ring buffer: if a chain
is mid-flight the oldest burst is recycled — that is the existing policy
and it is budget-safe (hard cap 14×22 = 308 pts).

### 2.4 Vignette pulse — VisualFx helper, no new nodes
`configure()` sets the shader param instantly; a pulse needs one tween.
Add to `fx/VisualFx.gd`:
```gdscript
var _vig_tween: Tween = null
func vignette_pulse(strength: float = 0.15, duration: float = 0.4) -> void:
    if _mat == null or _quality <= 0:
        return
    if _vig_tween != null and _vig_tween.is_valid():
        _vig_tween.kill()
    var base := float(_params["vignette"])
    _vig_tween = create_tween()
    _vig_tween.tween_method(_set_vignette, base, base + strength, duration * 0.35)
    _vig_tween.tween_method(_set_vignette, base + strength, base, duration * 0.65)
func _set_vignette(v: float) -> void:
    _mat.set_shader_parameter("vignette", v)
```
FxPool wrapper `vignette_pulse()` forwards to `/root/VisualFx` (same guard
pattern as `_flash`). Lite shader already supports vignette → works at
quality 1; skipped at quality 0.

### 2.5 Deferred dispatch — for chain stagger, no new nodes
```gdscript
func play_event_fx_deferred(kind: String, pos: Vector2, color: Color,
        combo: int = 0, delay: float = 0.0) -> void:
    if delay <= 0.0:
        play_event_fx(kind, pos, color, combo)
        return
    var tw := create_tween()
    tw.tween_interval(delay)
    tw.tween_callback(play_event_fx.bind(kind, pos, color, combo))
```
One tween per deferred origin (≤ 12 origins, MAX_CHAIN_WAVES bound). Same
allocation class as the tweens every spawn already creates.

---

## 3. Performance budget

Hard caps (pool sizes): **308 burst particles** (14×22) + **64 confetti** +
34 additive sprites (12 halos + 6 rings + 6 beams + 4 sweeps + 6 stars) +
6 labels. All sprites share one texture + one ADD material → batched; the
confetti emitter is one draw call. No new `_process` work anywhere; motion
is Tween/GPUParticles only.

Worst-case simultaneous load per tier (design targets, enforced by recipes):

| Tier | Burst slots | Pts | Rings | Beams | Stars | Flash/shake |
|---|---|---|---|---|---|---|
| T0 m3 | 3 | 66 | 0 | 0 | 0 | none |
| T1 m4 | 4 | 88 | 1 | 0 | 0 | flash 0.14 |
| T2 m5/T | 5 | 110 | 2 | 0 | 1 | flash 0.20 + shake 0.22 |
| T3 combo x3+ | ≤10/wave | ≤220 | 1–2 | 0 | 0 | flash ≤0.55 + shake 0.6, ≤1 combo_big/400 ms |
| T4 chain (2 bombs staggered) | ≤12 | ≤264 | ≤4 | ≤4 | 0 | shake ≤0.9 |
| T5 mega_bomb | 10 | 220 | 3 | 0 | 0 | flash 0.50 + shake 0.8 |
| T5 cross / storm | 4 / 0 | 88 / 0 | 1 / 3 | 2 / 4 | 0 | flash ≤0.40 |
| T6 clear + 3★ | 3 | 66 + 64 confetti | 0 | 0 | 4 | flash 0.35 + vignette |

Absolute worst frame (mega_bomb overlapping a cascade): 308 pts + 34
sprites ≈ 342 quads — trivial for GLES3 at 216x384; the real cost is
overdraw from additive blending, bounded by the small viewport.

**Low-end cuts** — drive off `VisualFx.quality()` (already auto-degrades
below 48 fps) plus a new `quality_changed` signal; FxPool reacts **once**
per step (never per spawn):
- quality 1: `b.amount = 12` on all 14 bursts (one-time buffer realloc,
  168 pts cap); confetti amount 24; `spawn_big_burst` skips its 2nd burst;
  star pops limited to the first per event; shake strength ×0.5; skip
  vignette pulse and the delayed echo ring/beam.
- quality 0: bursts + labels + sfx only; no flash/shake/confetti/stars
  (VisualFx already no-ops flash at 0; FxPool guards the rest).
- Headless: every new path guards `DisplayServer.get_name() == "headless"`
  exactly like `shake`/`_flash` today (layout tests stay exact).

---

## 4. Integration points

| File / function | Change |
|---|---|
| `fx_pool.gd` `_ready` | + confetti layer/emitter (§2.1), + 6 star sprites + one-time star texture (§2.2), + `_last_combo_big_ms`, `_confetti_stop`, `_star_idx` |
| `fx_pool.gd` `play_event_fx` | new arms `clear4/clearT/clear5/cross/mega_bomb/storm`; replace `bomb` recipe (§1 T4); `combo_big` gains the 400 ms throttle |
| `fx_pool.gd` | new `spawn_star_pop`, `start_confetti`, `celebrate_level_clear(stars, star_row_y)`, `play_event_fx_deferred`, `vignette_pulse` wrapper, `set_quality(q)` |
| `fx_pool.gd` `reset()` | + confetti stop, kill celebrate/stop tweens, hide stars, `_last_combo_big_ms = 0` |
| `grid.gd` `_expand_chain` (l.~590) | `_chain_origins.append([i, p.special, wave])` (add depth) |
| `grid.gd` `_spawn_chain_fx` (l.702) | read `entry[2]` (default 0 if absent), stagger `(wave-1)*0.07` s via `play_event_fx_deferred`; if `_pending_combo_fx` set → fire its kind once at stored pos and skip the two combo origins |
| `grid.gd` `_plan_special_swap` (l.615) / swap gate (l.218) | when a special+special plan is accepted, store `_pending_combo_fx = {"kind": "cross"/"mega_bomb"/"storm", "pos": b.position}`; cleared after first iteration (same lifecycle as `_pending_special_clear`) |
| `grid.gd` `_spawn_match_fx` (l.730) | after the per-piece loop: `count>=5 or _last_match_type==MATCH_5` → `play_event_fx("clear5", centroid, col, combo)`; `MATCH_T` → `"clearT"`; `count==4` → `"clear4"`; `combo>=2 and (count>=5 or _chain_bonus>0)` → `"combo_big"` + `vignette_pulse(0.12, 0.30)` (throttled in FxPool) |
| `grid.gd` `_spawn_special_create_fx` (l.688) | unchanged; optional `spawn_star_pop(p.position, col, 1.2)` for RAINBOW creation |
| `score_manager.gd` | **no required change** (clear judgement already emits `Events.level_cleared`). Optional juice: in `_update_progress`, first crossing of 100% → `fx.play_sfx("special_create", 1.3, -4.0)` + tiny gold flash 0.10 |
| `main.gd` `on_level_cleared` (l.82) | before `_show_level_result`: `var fx = get_tree().get_first_node_in_group("fx_pool"); if fx: fx.celebrate_level_clear(stars, star_row_y)`; `star_row_y` from the result panel's StarsLabel global rect after `_fit_ui` (fallback 150.0) |
| `level_result.gd` | no change (overlay stays immediate; celebration renders above it on layer 3). Keep main.gd as the single FX caller |
| `VisualFx.gd` | + `vignette_pulse`/`_set_vignette` (§2.4), + `signal quality_changed(q)` emitted in `_process` on step-down |

### Risks / test notes
- New FxPool children change the node tree: headless tests that assert tree
  shape (`tools/test_core.gd`) may need their counts updated; gameplay logic
  and positions are untouched (all new FX headless-no-op except the pooled
  nodes themselves, which stay hidden).
- Ring-buffer overwrite is the existing degradation policy; the 400 ms
  `combo_big` throttle and the bomb recipe cut are what keep per-piece
  bursts visible during heavy chains.
- `b.amount` changes reallocate the particle buffer — only ever inside
  `set_quality`, never in a spawn path.
- Confetti CanvasLayer (3) must stay below any future HUD layer; VisualFx
  post is layer 1, so bloom still applies to the board but not the confetti
  (acceptable; confetti is already additive-bright).
