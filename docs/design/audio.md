# 004-match3 — Audio Upgrade Design (800 levels / 16 chapters)

Status: DESIGN ONLY (no generator or runtime code changed yet).
Scope: richer SFX for bigger clears, per-chapter BGM feel, mix/ducking,
all procedural (numpy + Godot), no external assets, small payload.

## 0. Current state (verified 2026-12-25)

| Item | Fact |
|---|---|
| SFX generator | `tools/gen_sfx.py` — numpy-only, 44100 Hz, 16-bit **stereo PCM WAV**, every file peak-normalized to **-3 dBFS**, helpers `t_axis/env_exp/sine_sweep/noise/fft_filter/resample_sweep/sat/mix_at/reverb_tail/pan_stereo/finalize/write_wav` |
| SFX bank | `VOICES` dict → 12 files, 5.05 s total ≈ **891 KB** (`match_3/4/t/5`, `stripe_h/v`, `bomb`, `rainbow`, `chain`, `special_create`, `swap`, `invalid`) in `assets/audio/sfx/` |
| SFX runtime | `scripts/fx_pool.gd`: `SFX_DIR`, `SFX_NAMES` (12), `MAX_SFX = 8` pooled `AudioStreamPlayer`s, `play_sfx(name, pitch, volume_db)` (absolute dB), `play_score_blip(combo)`, `play_event_fx(kind, pos, color, combo)`; no-op when `AudioServer.get_driver_name() == "Dummy"` (headless) |
| BGM runtime | `scripts/globals/music.gd` (autoload `Music`): `THEME_INTERVAL 3`, `THEME_TRACKS[3]`, A/B `AudioStreamPlayer` crossfade 0.8 s (`FADE_FLOOR_DB -36`), `menu.ogg`, `game_over.ogg` one-shot, **headless contract = load streams, create/play nothing** |
| BGM assets | 4 OGG, 45 s each, mono 32 kbps ≈ 160–192 KB each (`menu`, `theme0_spooky_night`, `theme1_candy_dawn`, `theme2_graveyard_mist`) + `game_over.ogg` 6 KB + legacy `score.mp3` 18 KB |
| Chapter/level model | `scripts/level_defs.gd`: currently **500 levels / 10 chapters × 50** (`CHAPTER_SIZE 50`); 16-chapter 800-level expansion is a separate pending change — audio keys off **chapter index 1..16** so it lands independently |
| Level flow signals | `Events.level_cleared(level, stars, score)`, `Events.level_failed(level, score)` → `main.gd.on_level_cleared / on_level_failed`; `Events.combo_changed(value)`; `Events.chapter` does not exist yet |
| No audio buses | Everything on `Master`; no `default_bus_layout.tres`; no buses created at runtime |
| Contract test | `tools/audio_assets_test.gd` pins the OLD 3-theme / 4-OGG contract (BGM_KEYS, `theme_for_level` 3-cycle, `track_for_theme`, OGG format, CREDITS) — must be updated in the same PR as the BGM change (§2.5) |
| Encoder availability | **No `ffmpeg` on the current machine** (`where ffmpeg` → none). Procedural BGM must ship as WAV (Godot import QOA compression) unless ffmpeg is added to the build pipeline |

Stale docstrings to fix during implementation: `gen_sfx.py` header says "12 sounds ... into assets/audio/sfx/" and 16-bit **stereo** stays true (new voices keep stereo); `fx_pool.gd` float/comment counts change with `MAX_SFX`.

---

## 1. New SFX list

All new voices are **stereo 44.1 kHz 16-bit WAV**, peak -3 dBFS (existing
`finalize()`), 2–8 ms attack, ≥ 20 ms fade-out (existing fade defaults are
fine). Pitch/tempo stays tunable at the call site through `play_sfx(pitch)`.

### 1.1 Core set (9 new files, ~1.33 MB WAV)

| Name | Dur (s) | Recipe sketch | Trigger |
|---|---|---|---|
| `big_clear` | 0.95 | C-major bell arpeggio C5-E5-G5-C6-E6-G6 (additive bell partials 1 / 2.01 / 3.03 / 4.72 / 5.41, tau 0.11 s, 75 ms stagger) + soft sustained C5/E5/G5 detuned sine pad (tau 0.35), sub thump 120→52 Hz `sat(1.6)` at t=0, HF noise shimmer (5–14 kHz, tau 0.16), reverb taps (0.029, 0.047, 0.071, decay 0.32) | `play_event_fx("combo_big")` (replaces bomb+chain stack); cascade depth ≥ 4 in `piece_group_tweener` / `grid` |
| `combo_riser` | 0.50 | Rising sine sweep 280→1250 Hz `curve=1.7` + octave 560→2500 (0.35 gain), amplitude ramp `(t/dur)^1.4`, filtered noise whoosh via `resample_sweep(rate 0.7→3.4)` 0.9–9 kHz, `sat(1.2)`, short reverb (decay 0.18) | `Events.combo_changed(value)` when `value >= 3`; pitch `1.0 + 0.06 * (combo-3)` clamped to 1.5 |
| `rainbow_charge` | 0.60 | 4-note ascending bell charge E5-A5-C6-E6 (0.11 s spacing, tau 0.075, bright 1.2) + noise sweep `resample_sweep(0.8→3.0)` 1.8–12 kHz with `(t/dur)^2` envelope, reverb decay 0.26, hard fade-out 20 ms so `rainbow` lands on top cleanly | When a rainbow special is armed / rainbow piece created: `rainbow_charge` first, `rainbow` blast 0.6 s later (or immediately on chained activation) |
| `star_ding_1` | 0.35 | Single bell C6 (1046.5 Hz), 5-param `_v_star_ding`: base bell tau 0.085, no extras, no shimmer, dry tail decay 0.10 | `level_result` 1-star resolve / first star pop |
| `star_ding_2` | 0.45 | Bell E6 + G6 (55 ms later, 0.45 gain), tau 0.095, 6 % shimmer, reverb decay 0.20 | 2-star resolve / second star pop |
| `star_ding_3` | 0.60 | Bell G6 + C6/E6/C7 sparkle stack (55 ms steps), tau 0.11, 12 % shimmer, reverb decay 0.32 | 3-star resolve / third star pop |
| `level_clear` | 1.60 | I–IV–V–I C-major jingle: bars at 0.00 (C5 E5 G5) / 0.34 (F5 A5 C6) / 0.68 (G5 B5 D6) / 1.02 (C6 E6 G6 C7), 45 ms arpeggio inside each bar, bell + low pad per bar, sub thump at the final I, 5.5–15 kHz noise sparkle, reverb decay 0.34 | `Events.level_cleared` in `main.gd` (plays at -1 dB, before star dings) |
| `level_fail` | 1.10 | Soft descending A-minor sigh A4→F4→D4→A3 (0.20/0.40/0.62 s starts), sine + quiet octave, low-passed at 1.8 kHz (never harsh), Am pad A3/C4/E4 under it, sub thud at 0.62 s, reverb decay 0.28 | `Events.level_failed` in `main.gd` (replaces `game_over.ogg` for level fail; `play_game_over()` kept for legacy/out-of-moves path) |
| `chapter_start` | 1.40 | Airy noise riser `resample_sweep(0.6→2.8)` 0.6–9 kHz over 0.42 s (`(t/0.42)^1.6`) → bell triad hit C5-G5-C6-E6 at 0.30 s (tau 0.30) + C4/G4/C5 pad + sub thump + glitter tail (6–15 kHz, tau 0.28), reverb decay 0.36. Caller transposes by chapter semitone (see §2.2) | First `start_level()` that enters a new chapter (`LevelDefs.chapter_of(level)` changes vs session/last cleared chapter), and chapter-unlock transition |

Design rules applied:

- **Escalation ladder** stays monotone in *frequency density × duration ×
  stereo width*: match_3 (0.18 s) < match_4 (0.35) < match_t (0.45) <
  match_5 (0.60) < big_clear (0.95) < level_clear (1.60).
- **Failure sounds never use bright partials** (`level_fail` LP 1.8 kHz,
  `invalid` already LP 600 Hz) so the player never hears a "punishment
  buzz".
- **Stingers are headless-safe**: they go through
  `FxPool.play_sfx()` which returns early on the Dummy driver, so
  `godot --headless` tests stay silent and allocate nothing.
- Every new voice reuses only helpers that already exist in `gen_sfx.py`
  (plus the two tiny local helpers `bell_tone` / `pad_chord` in §4.1).

### 1.2 Optional P2 (only if playtest asks)

| Name | Dur | Idea |
|---|---|---|
| `shuffle_fx` | 0.45 | riffle: 3 noise bursts `resample_sweep` 1.5→2.2 band 1–6 kHz (hooks `Events.shuffle_requested`) |
| `goal_tick` | 0.18 | tiny upward blip when a collect goal counter increments (`Events.piece_type_matched`) |

Not in the core deliverable; `SFX_NAMES` already has room for them.

---

## 2. BGM plan

### 2.1 Strategy: 5 shared procedural loops × chapter-keyed runtime variation

Shipping 16 unique loops costs 16× payload and 16× generator work for music
the player hears for ≤ 50 levels. Instead:

- **5 loops**, all rendered from one numpy generator (`tools/gen_bgm.py`,
  same style as `gen_sfx.py`): pad chords + arpeggio + percussive ticks,
  **exactly 8 bars** so looping is sample-exact (render 9 bars, fold the
  tail of bar 9 back onto bar 1 with a 30 ms crossfade — no click, no
  silence at the seam).
- **Chapter feel** = (loop id, semitone transpose, low-pass cutoff, gain
  trim) from a 16-row table resolved at runtime in `music.gd`. The
  transpose uses `AudioStreamPlayer.pitch_scale = 2^(semis/12)`; keep
  |semis| ≤ 2 so tempo only shifts 89–112 % (a pitch_scale also changes
  tempo; ±2 semitones is musically acceptable and avoids re-rendering).
  The low-pass is an `AudioEffectLowPassFilter` on the new `BGM` bus with
  the cutoff tweened per chapter (this is where "per-chapter feel"
  actually lives: dark chapters 400–900 Hz, bright chapters 8–18 kHz).

### 2.2 Chapter table (16 chapters × 50 levels = 800)

Chapter names 1–13 are from the expansion brief; 14–16 are placeholders to
be confirmed by level design. Audio keys only on the **1-based chapter
index**, so renaming needs no audio change.

| Ch | Theme (brief) | Loop | Semis | LPF (Hz) | Mood note |
|---|---|---|---|---|---|
| 1 | candy | `loop_a_sparkle` | 0 | 16000 | bright bell arps, C major, 118 BPM |
| 2 | animals | `loop_b_pluck` | 0 | 11000 | plucked pentatonic, F major, 126 BPM |
| 3 | flowers | `loop_b_pluck` | +2 | 14000 | airy, G major feel |
| 4 | balloons | `loop_a_sparkle` | +2 | 15000 | bouncy |
| 5 | clock | `loop_c_clock` | 0 | 12000 | tick-percussion, A minor, 120 BPM |
| 6 | marble | `loop_c_clock` | -1 | 15000 | glassy stabs |
| 7 | chocolate | `loop_b_pluck` | -2 | 6000 | warm, muffled |
| 8 | dessert | `loop_a_sparkle` | -1 | 13000 | sweet chimes |
| 9 | donut | `loop_a_sparkle` | +1 | 14000 | playful |
| 10 | planets | `loop_d_cosmic` | 0 | 9000 | slow wide pads, D minor, 100 BPM |
| 11 | black hole | `loop_e_drone` | 0 | 500 | dark sub drone, C minor, 92 BPM |
| 12 | sun | `loop_a_sparkle` | -2 | 18000 | bright, D major feel |
| 13 | top (spinning top) | `loop_c_clock` | +2 | 14000 | whirling, B minor |
| 14 | moon | `loop_d_cosmic` | -2 | 4000 | distant, soft |
| 15 | ocean | `loop_d_cosmic` | +1 | 7000 | flowing |
| 16 | galaxy | `loop_e_drone` | +2 | 8000 | finale hybrid, wide |

`menu` keeps `assets/audio/bgm/menu.ogg` (unchanged) — or, if the external
attribution in `CREDITS.md` is dropped, `loop_a_sparkle` at LPF 12 kHz is a
drop-in replacement.

### 2.3 Loop generator contract (`tools/gen_bgm.py`, new)

- Format: **mono, 22050 Hz, 16-bit WAV** (BGM is pads/arps: 22.05 kHz keeps
  the ceiling at 11 kHz which is fine under a phone speaker, and halves
  the size). 8 bars @ 24 s (80 BPM) to 16 s (120 BPM) → **~0.7–1.06 MB raw
  WAV each**.
- Voices: `pad` (2–3 detuned sines per chord note, slow attack, no
  reverb tail past the seam), `arp` (bell/pluck 8th or 16th notes from a
  per-chapter scale), `bass` (sine root per bar), `perc` (`loop_c_clock`
  only: filtered noise ticks + sine click), `drone` (`loop_e_drone` only:
  sub + slowly beating fifth).
- Seamless loop: bar length computed from a **constant** BPM, total length
  = exact sample count of 8 bars, tail folded into head, final `finalize()`
  to **-6 dBFS** (BGM sits under SFX; see §3).
- Deterministic seed per loop → byte-identical re-renders.

### 2.4 File size budget

| Asset | Count | Unit | Total |
|---|---|---|---|
| Existing SFX WAV | 12 | 0.89 MB (5.05 s) | 0.89 MB |
| New SFX WAV | 9 | 0.15 MB avg (7.55 s) | 1.33 MB |
| BGM loops WAV (raw) | 5 | 0.70–1.06 MB | ~4.5 MB |
| BGM loops, Godot QOA import (`compress/mode=2`) | 5 | ~0.25–0.33 MB | **~1.5 MB** |
| BGM loops, OGG if ffmpeg is added to the pipeline | 5 | ~90 KB (32 kbps mono) | ~0.45 MB |
| `menu.ogg` + `game_over.ogg` + `score.mp3` | 3 | — | 0.19 MB |
| **Shipped audio payload target** | — | — | **≤ 4.0 MB (QOA) / ≤ 2.5 MB (OGG)** |

Current audio payload is ~0.9 MB (SFX) + 0.7 MB (BGM) = ~1.6 MB, so the
expansion adds ≈ 2 MB worst case. If the budget must stay flat: drop
`star_ding_2` and `rainbow_charge` to mono (halves those files) and use
QOA on SFX import too.

**Encoder decision**: the current machine has no ffmpeg (verified). Plan A
is QOA (`assets/audio/bgm/*.wav` + `.import` with `compress/mode=2`),
Plan B is OGG if ffmpeg lands in CI/pipeline. `audio_assets_test.gd` must
accept whichever ships (`AudioStreamWAV` **or** `AudioStreamOggVorbis`).

### 2.5 `music.gd` integration

Keep every existing public function so old callers/tests keep compiling,
add the chapter layer on top:

```gdscript
# --- new constants ---
const CHAPTER_COUNT := 16
const BGM_LOOPS: Array[String] = [
	"loop_a_sparkle", "loop_b_pluck", "loop_c_clock", "loop_d_cosmic", "loop_e_drone",
]
const BGM_EXTS: Array[String] = [".ogg", ".wav"]   # first existing wins
const BGM_BASE_DB := -12.0
# {loop, semis, lpf, gain} — §2.2 table, index 0 = chapter 1
const CHAPTER_TABLE: Array[Dictionary] = [ ... ]
```

- `_ready()`: build `BGM` + `SFX` buses (§3.1) before loading streams;
  load `_streams[key]` for `menu` **and** `BGM_LOOPS` (try `.ogg` then
  `.wav`), loop-mode forward as today; keep the headless early-return
  **after** stream loading and bus creation (bus creation is silent and
  keeps the headless contract: no players, nothing played).
- `_on_level_changed(level)`: `play_for_chapter(LevelDefs.chapter_of(level))`.
  `LevelDefs` is a `class_name RefCounted`, callable statically from the
  autoload; chapters > 16 clamp.
- `play_for_chapter(chapter: int)`: look up `CHAPTER_TABLE[chapter-1]`,
  `key = BGM_LOOPS[row.loop]`; if same key **and** same transpose is
  already current → only retune the LPF (cheap, no crossfade). Otherwise
  A/B crossfade as today, then set `incoming.pitch_scale = 2^(semis/12.0)`
  and tween the `BGM` bus low-pass cutoff to `row.lpf`.
- `play_chapter_intro(chapter: int)`: duck BGM to `-30 dB`, let the
  `chapter_start` stinger play (caller = `main.gd`), then bring BGM up to
  base over 1.0 s (`duck()` with `hold = 1.3`).
- `duck(amount_db := -12.0, hold := 1.0, release := 0.6)`: see §3.2.
- Legacy shims: `theme_for_level(level)` keeps returning
  `(chapter-1) % 3` for old tests, `track_for_theme(i)` maps 0/1/2 to
  `BGM_LOOPS[i]`, `play_for_theme(i)` forwards to the same path.
- `audio_assets_test.gd` update in the same PR: `BGM_KEYS` → `menu` +
  `BGM_LOOPS`; `BGM_FORMAT` accepts OGG **or** WAV; `BGM_TRIM ≤ 50 s`
  stays; `THEME_LEVEL_MAP` → `CHAPTER_MAP` (chapter_of(1)=1,
  chapter_of(50)=1, chapter_of(51)=2, chapter_of(800)=16, loop lookup
  returns a loaded stream for all 16 rows); `THEME_COVERAGE` becomes
  "16 chapters resolve to ≥ 3 distinct loops and all 5 loops are used".

---

## 3. Mix levels and ducking

### 3.1 Bus layout (created at runtime in `Music._ready()`, no
`default_bus_layout.tres` needed)

```
Master (AudioEffectLimiter, ceiling -0.5 dB, threshold -3 dB)
 ├─ BGM   (AudioEffectLowPassFilter, cutoff tweened per chapter)
 └─ SFX   (raw synthesized WAVs + score blip + all stingers)
```

Helper `static func ensure_buses() -> void` in `music.gd`:
`AudioServer.add_bus()` + `set_bus_name` + `set_bus_send("Master")` if the
bus is missing; `FxPool._ready()` calls it defensively (autoload order is
Events, Music, VisualFx, so Music normally creates them first) and assigns
`p.bus = "SFX" if AudioServer.get_bus_index("SFX") >= 0 else "Master"` to
the `_sfx` pool **and** the legacy `_audios` pool. Headless: bus creation is
silent and safe; no players are created.

### 3.2 Gain table (dB, relative to the -3 dBFS peak-normalized files)

| Bus / voice | Level | Notes |
|---|---|---|
| `BGM` bus base | **-12.0 dB** (files already at -6 dBFS) | menu -10.0 dB |
| `BGM` during stinger duck | -24.0 dB (i.e. -12 dB duck) | `level_clear`, `level_fail`, `chapter_start` |
| `BGM` during heavy SFX duck | -15.0 dB (-3 dB duck) | `big_clear`, `combo_big`, `rainbow` |
| `match_3` / score blip | -6.0 | `play_score_blip` currently -3.0 → -6.0 |
| `match_4` / `match_t` / `match_5` | -4 / -3 / -2 | unchanged ladder |
| `stripe_h/v`, `bomb`, `rainbow` | -3 / -2 / -2 | unchanged |
| `chain`, `special_create`, `swap`, `invalid` | -4 / -9 / -7 / -6 | unchanged |
| `big_clear` | -1.0 | new |
| `combo_riser` | -4.0 | new |
| `rainbow_charge` | -3.0 | new |
| `star_ding_1/2/3` | -3 / -3 / -2 | new, ascending |
| `level_clear` / `level_fail` | -1.0 / -2.0 | new |
| `chapter_start` | -2.0 | new |

Sum check: worst simultaneous case (`level_clear` -1 + `star_ding_3` -2 +
`match_3` -6 + `big_clear` -1) peaks around -1 dBFS pre-limiter → the
Master limiter (`ceiling -0.5 dB`) is the safety net; no voice ever needs
to be louder than -1 dB.

### 3.3 Ducking rules

1. **Stinger duck** (`level_clear`, `level_fail`, `chapter_start`):
   `Music.duck(-12.0, hold, 0.6)` with `hold = 1.6 s` (clear/fail, covers
   the whole jingle + star dings) or `1.4 s` (chapter_start). Fade time
   0.12 s in, 0.6 s release. Implemented as a tween on
   `AudioServer.set_bus_volume_db(BGM_IDX, v)` so it composes with the A/B
   player crossfade and never fights the player's own `volume_db` tween.
2. **Heavy-SFX duck** (`big_clear`, `rainbow`, `combo_big`): 
   `Music.duck(-3.0, 0.25, 0.35)` — shallow and short, never more than
   -6 dB total duck depth at any moment (stinger duck wins if active;
   keep a `_duck_depth` var and only let the deepest current request set
   the floor).
3. **No duck** for `match_*`, `swap`, `invalid`, `chain`, `special_create`,
   `combo_riser`, `star_ding_*` — those are short and already sit 3–9 dB
   under the BGM.
4. **Anti-stacking**: `duck()` calls within the same 0.15 s window merge
   (keep the max hold, min depth) so a 6-cascade `big_clear` chain does
   not pump the BGM.
5. **BGM never plays under the level-result panel**: on `level_cleared` /
   `level_failed` the BGM stays ducked at -24 dB for the whole stinger and
   the result screen calls `Music.play_for_chapter(next)` (or
   `play_menu`) on Next/Retry/Menu, which releases the duck.
6. **Headless**: `duck()` and bus tweening return immediately when
   `_headless`, so no `AudioServer` state is touched in tests.

### 3.4 Concurrency

- `MAX_SFX` 8 → **12** (9 new voices are longer; a level-clear jingle can
  overlap the last cascade SFX). Ring buffer + idle-pick logic already
  exists (`_pick_idle_from`), no per-spawn allocation.
- Stinger player reservation: `level_clear`/`level_fail`/`chapter_start`
  are each ≤ 1.6 s and only fire when the board is idle, so no reservation
  is needed.
- `play_score_blip` keeps routing to `match_3` at -6 dB.

---

## 4. Exact code changes

### 4.1 `tools/gen_sfx.py`

**A. Insert after `v_invalid()` (line ~363), before `VOICES`:**

```python
NOTE = {
    "A3": 220.00, "C4": 261.63, "D4": 293.66, "E4": 329.63, "F4": 349.23,
    "G4": 392.00, "A4": 440.00, "B4": 493.88, "C5": 523.25, "D5": 587.33,
    "E5": 659.25, "F5": 698.46, "G5": 783.99, "A5": 880.00, "B5": 987.77,
    "C6": 1046.50, "D6": 1174.66, "E6": 1318.51, "G6": 1567.98,
    "B6": 1975.53, "C7": 2093.00,
}


def bell_tone(freq: float, dur: float, amp: float = 1.0, tau: float = 0.12,
              bright: float = 1.0) -> np.ndarray:
    """Additive bell: fundamental + inharmonic partials, exp decay."""
    out = np.zeros(int(round(dur * SR)))
    partials = ((1.0, 1.00, tau), (2.01, 0.36 * bright, tau * 0.62),
                (3.03, 0.18 * bright, tau * 0.42), (4.72, 0.12 * bright, tau * 0.28),
                (5.41, 0.07 * bright, tau * 0.20))
    for mult, g, t in partials:
        d = min(dur, t * 6.0 + 0.02)
        mix_at(out, sine_sweep(d, freq * mult, freq * mult) * env_exp(d, t, 0.002) * g, 0.0, amp)
    return out


def pad_chord(freqs, dur: float, amp: float = 0.2, tau: float = 0.5) -> np.ndarray:
    """Sustained detuned-sine chord pad (stereo-neutral mono sum)."""
    out = np.zeros(int(round(dur * SR)))
    for f in freqs:
        for det in (-0.004, 0.004):
            out += sine_sweep(dur, f * (1.0 + det), f * (1.0 + det)) * env_exp(dur, tau, 0.02) * amp
    return out


def v_big_clear(rng: np.random.Generator) -> np.ndarray:
    """0.95 s C-major bell fanfare for 4+ cascades and combo_big."""
    dur = 0.95
    out = np.zeros(int(round(dur * SR)))
    arp = (NOTE["C5"], NOTE["E5"], NOTE["G5"], NOTE["C6"], NOTE["E6"], NOTE["G6"])
    for i, f in enumerate(arp):
        mix_at(out, bell_tone(f, 0.42, 1.0, 0.11, 1.15), i * 0.075, 0.60 + 0.05 * i)
    mix_at(out, pad_chord((NOTE["C5"], NOTE["E5"], NOTE["G5"]), 0.55, 0.09, 0.35), 0.30, 1.0)
    sub = sat(sine_sweep(0.30, 120.0, 52.0, curve=0.6) * env_exp(0.30, 0.09, 0.004), 1.6)
    mix_at(out, sub, 0.0, 0.8)
    out += fft_filter(noise(dur, rng), lo=5000.0, hi=14000.0) * env_exp(dur, 0.16, 0.05) * 0.16
    return pan_stereo(reverb_tail(out, dur, taps=(0.029, 0.047, 0.071), decay=0.32), 0.0)


def v_combo_riser(rng: np.random.Generator) -> np.ndarray:
    """0.50 s rising riser for combo >= 3 (caller pitch-scales it)."""
    dur = 0.50
    t = t_axis(dur)
    ramp = (t / dur) ** 1.4
    lead = (sine_sweep(dur, 280.0, 1250.0, curve=1.7)
            + sine_sweep(dur, 560.0, 2500.0, curve=1.7) * 0.35) * ramp
    wsh = resample_sweep(rng.standard_normal(int(SR * dur * 3.0)), 0.7, 3.4, t.size)
    wsh = fft_filter(wsh, lo=900.0, hi=9000.0) * ramp * 0.45
    sig = sat(lead * 0.7 + wsh, 1.2)
    return pan_stereo(reverb_tail(sig, dur, decay=0.18), 0.0)


def v_rainbow_charge(rng: np.random.Generator) -> np.ndarray:
    """0.60 s ascending 4-blip charge that hands off to `rainbow`."""
    dur = 0.60
    out = np.zeros(int(round(dur * SR)))
    for i, f in enumerate((NOTE["E5"], NOTE["A5"], NOTE["C6"], NOTE["E6"])):
        mix_at(out, bell_tone(f, 0.22, 1.0, 0.075, 1.2), i * 0.11, 0.55 + 0.12 * i)
    t = t_axis(dur)
    wsh = resample_sweep(rng.standard_normal(int(SR * dur * 2.6)), 0.8, 3.0, int(round(dur * SR)))
    out += fft_filter(wsh, lo=1800.0, hi=12000.0) * (t / dur) ** 2.0 * 0.40
    return pan_stereo(reverb_tail(out, dur, taps=(0.033, 0.055, 0.079), decay=0.26), 0.0)


def _v_star_ding(rng, base: float, extra: tuple, dur: float, tau: float,
                 sparkle: float, tail: float) -> np.ndarray:
    out = np.zeros(int(round(dur * SR)))
    mix_at(out, bell_tone(base, dur, 1.0, tau, 1.1), 0.0, 0.85)
    for i, f in enumerate(extra):
        mix_at(out, bell_tone(f, dur * 0.85, 1.0, tau * 0.85, 1.0), 0.055 + 0.055 * i, 0.45)
    if sparkle > 0.0:
        out += fft_filter(noise(dur, rng), lo=6500.0, hi=15000.0) * env_exp(dur, 0.06, 0.004) * sparkle
    return pan_stereo(reverb_tail(out, dur, taps=(0.027, 0.043, 0.067), decay=tail), 0.0)


def v_star_ding_1(rng: np.random.Generator) -> np.ndarray:
    """0.35 s single-star chime (one bell, dry)."""
    return _v_star_ding(rng, NOTE["C6"], (), 0.35, 0.085, 0.0, 0.10)


def v_star_ding_2(rng: np.random.Generator) -> np.ndarray:
    """0.45 s two-star chime (bell + fifth, light shimmer)."""
    return _v_star_ding(rng, NOTE["E6"], (NOTE["G6"],), 0.45, 0.095, 0.06, 0.20)


def v_star_ding_3(rng: np.random.Generator) -> np.ndarray:
    """0.60 s three-star chime (triad + octave, full shimmer tail)."""
    return _v_star_ding(rng, NOTE["G6"], (NOTE["C6"], NOTE["E6"], NOTE["C7"]),
                        0.60, 0.11, 0.12, 0.32)


def v_level_clear(rng: np.random.Generator) -> np.ndarray:
    """1.60 s I-IV-V-I C-major level-clear jingle."""
    dur = 1.60
    out = np.zeros(int(round(dur * SR)))
    bars = (
        (0.00, (NOTE["C5"], NOTE["E5"], NOTE["G5"])),
        (0.34, (NOTE["F5"], NOTE["A5"], NOTE["C6"])),
        (0.68, (NOTE["G5"], NOTE["B5"], NOTE["D6"])),
        (1.02, (NOTE["C6"], NOTE["E6"], NOTE["G6"], NOTE["C7"])),
    )
    for start, notes in bars:
        for i, f in enumerate(notes):
            mix_at(out, bell_tone(f, min(0.55, dur - start), 1.0, 0.13, 1.1),
                   start + 0.045 * i, 0.42 if start < 1.0 else 0.50)
        mix_at(out, pad_chord(notes[:3], min(0.42, dur - start), 0.07, 0.22), start, 1.0)
    mix_at(out, sat(sine_sweep(0.35, 110.0, 55.0, curve=0.6) * env_exp(0.35, 0.12, 0.005), 1.5), 1.02, 0.7)
    out += fft_filter(noise(dur, rng), lo=5500.0, hi=15000.0) * env_exp(dur, 0.30, 0.25) * 0.12
    return pan_stereo(reverb_tail(out, dur, taps=(0.031, 0.053, 0.079), decay=0.34), 0.0)


def v_level_fail(rng: np.random.Generator) -> np.ndarray:
    """1.10 s soft descending A-minor sigh (never harsh)."""
    dur = 1.10
    out = np.zeros(int(round(dur * SR)))
    for start, f in ((0.00, NOTE["A4"]), (0.20, NOTE["F4"]), (0.40, NOTE["D4"]), (0.62, NOTE["A3"])):
        d = min(0.55, dur - start)
        tone = (sine_sweep(d, f, f * 0.985) * env_exp(d, 0.16, 0.012)
                + sine_sweep(d, f * 2.0, f * 1.97) * env_exp(d, 0.07, 0.008) * 0.22)
        mix_at(out, fft_filter(tone, hi=1800.0, width_oct=1.2), start, 0.75)
    mix_at(out, pad_chord((NOTE["A3"], NOTE["C4"], NOTE["E4"]), 0.9, 0.05, 0.55), 0.30, 1.0)
    mix_at(out, sat(sine_sweep(0.35, 150.0, 70.0, curve=0.6) * env_exp(0.35, 0.10, 0.006), 1.3), 0.62, 0.55)
    return pan_stereo(reverb_tail(out, dur, taps=(0.037, 0.061, 0.089), decay=0.28), 0.0)


def v_chapter_start(rng: np.random.Generator) -> np.ndarray:
    """1.40 s chapter stinger: airy riser then bell triad hit."""
    dur = 1.40
    out = np.zeros(int(round(dur * SR)))
    t = t_axis(0.42)
    wsh = resample_sweep(rng.standard_normal(int(SR * dur * 2.5)), 0.6, 2.8, t.size)
    wsh = fft_filter(wsh, lo=600.0, hi=9000.0) * (t / 0.42) ** 1.6
    mix_at(out, wsh, 0.0, 0.32)
    hit = 0.30
    for i, f in enumerate((NOTE["C5"], NOTE["G5"], NOTE["C6"], NOTE["E6"])):
        mix_at(out, bell_tone(f, dur - hit, 1.0, 0.30, 1.0), hit + 0.03 * i, 0.55)
    mix_at(out, pad_chord((NOTE["C4"], NOTE["G4"], NOTE["C5"]), dur - hit, 0.06, 0.55), hit, 1.0)
    mix_at(out, sat(sine_sweep(0.32, 108.0, 54.0, curve=0.6) * env_exp(0.32, 0.11, 0.006), 1.4), hit, 0.6)
    out += fft_filter(noise(dur, rng), lo=6000.0, hi=15000.0) * env_exp(dur, 0.28, 0.30) * 0.10
    return pan_stereo(reverb_tail(out, dur, taps=(0.033, 0.057, 0.083), decay=0.36), 0.0)
```

**B. Extend `VOICES` (line ~350) — append these 9 entries:**

```python
    "big_clear": (v_big_clear, 0.95),
    "combo_riser": (v_combo_riser, 0.50),
    "rainbow_charge": (v_rainbow_charge, 0.60),
    "star_ding_1": (v_star_ding_1, 0.35),
    "star_ding_2": (v_star_ding_2, 0.45),
    "star_ding_3": (v_star_ding_3, 0.60),
    "level_clear": (v_level_clear, 1.60),
    "level_fail": (v_level_fail, 1.10),
    "chapter_start": (v_chapter_start, 1.40),
```

**C. Docstring + CLI**: header "twelve" → "twenty-one"; no CLI change
(`--only` still filters; `main()` iterates `VOICES` and prints
dur/peak/rms/clipped). Determinism unchanged (one shared `rng` seeded
`20261224`; new voices draw the same way as existing ones).

### 4.2 `scripts/fx_pool.gd`

**A. Constants (line ~14–24):**

```gdscript
const MAX_SFX := 12   # was 8: 9 longer voices (stingers, star dings) may overlap cascades
const SFX_NAMES: Array[String] = [
	"match_3", "match_4", "match_t", "match_5", "stripe_h", "stripe_v",
	"bomb", "rainbow", "chain", "special_create", "swap", "invalid",
	"big_clear", "combo_riser", "rainbow_charge", "star_ding_1",
	"star_ding_2", "star_ding_3", "level_clear", "level_fail",
	"chapter_start",
]
## Chapter -> semitone transpose for `chapter_start` / music loop (§2.2).
const CHAPTER_SEMIS: Array[float] = [0.0, 0.0, 2.0, 2.0, 0.0, -1.0, -2.0, -1.0,
	1.0, 0.0, 0.0, -2.0, 2.0, -2.0, 1.0, 2.0]
```

**B. `_ready()` audio setup (line ~108–118):**

```gdscript
	# Bus routing: created by the Music autoload; fall back to Master.
	var sfx_bus := "SFX" if AudioServer.get_bus_index("SFX") >= 0 else "Master"
	for i in range(MAX_SFX):
		var p2 := AudioStreamPlayer.new()
		p2.bus = sfx_bus
		add_child(p2)
		_sfx.append(p2)
```

(and set `p.bus = sfx_bus` on the legacy `_audios` score players at line ~71
for consistency).

**C. `play_event_fx` `"combo_big"` branch (line ~450–456):**

```gdscript
		"combo_big":
			spawn_big_burst(pos, Color(1.0, 0.9, 0.5), 2.0, true)
			spawn_big_burst(pos + Vector2(-10, -8), Color(1.0, 0.55, 0.2), 1.8, false)
			spawn_big_burst(pos + Vector2(10, 8), Color(1.0, 0.35, 0.5), 1.8, false)
			spawn_shockwave(pos, Color(1.0, 0.95, 0.7), 110.0, 0.36)
			shake(0.6, 0.28)
			play_sfx("big_clear", 1.0, -1.0)
			play_sfx("chain", 1.15, -6.0)
			_flash(Color(1.0, 0.82, 0.5), 0.55, 4.0)
			_duck_bgm(-3.0, 0.25, 0.35)
```

**D. New helpers (after `play_score_blip`):**

```gdscript
## Forward a duck request to the Music autoload (no-op when absent/headless).
func _duck_bgm(amount_db: float, hold: float, release: float) -> void:
	var mm := get_node_or_null("/root/Music")
	if mm != null and mm.has_method("duck"):
		mm.call("duck", amount_db, hold, release)


## Combo riser: pitch climbs with the combo counter (capped at 1.5x).
func play_combo_riser(combo: int) -> void:
	if combo < 3:
		return
	play_sfx("combo_riser", clampf(1.0 + 0.06 * float(combo - 3), 1.0, 1.5), -4.0)


## Rainbow charge lead-in; schedule `rainbow` 0.45 s later at the call site.
func play_rainbow_charge() -> void:
	play_sfx("rainbow_charge", 1.0, -3.0)


## Chapter stinger transposed to the chapter key (0-based or 1-based index).
func play_chapter_start(chapter: int) -> void:
	var i: int = (clampi(chapter, 1, CHAPTER_SEMIS.size()) - 1) % CHAPTER_SEMIS.size()
	play_sfx("chapter_start", pow(2.0, CHAPTER_SEMIS[i] / 12.0), -2.0)
	_duck_bgm(-12.0, 1.4, 0.6)


## Level-result stingers: jingle + ascending per-star dings.
func play_level_clear(stars: int) -> void:
	play_sfx("level_clear", 1.0, -1.0)
	_duck_bgm(-12.0, 1.6, 0.6)
	var n: int = clampi(stars, 1, 3)
	for i in range(n):
		get_tree().create_timer(0.95 + 0.22 * float(i)).timeout.connect(
			func() -> void: play_sfx("star_ding_%d" % (i + 1), 1.0, -3.0 if i < 2 else -2.0))


func play_level_fail() -> void:
	play_sfx("level_fail", 1.0, -2.0)
	_duck_bgm(-12.0, 1.2, 0.6)
```

Headless note: `play_sfx` already returns early on the Dummy driver; the
`create_timer` callbacks are harmless (they call the same no-op). No new
nodes are created at spawn time.

**E. Call sites (outside fx_pool.gd, listed for the implementer):**

- `scripts/grid.gd` (or `piece_group_tweener.gd`): on
  `Events.combo_changed(value)` → `fx.play_combo_riser(value)`.
- cascade loop end: when chain depth ≥ 4 → `fx.play_sfx("big_clear", 1.0, -1.0)`.
- rainbow arming: call `fx.play_rainbow_charge()` before the blast; on
  blast use `play_sfx("rainbow", 1.0, -2.0)` (volume already -2 in the table).
- `scripts/main.gd`:
  - `on_level_cleared`: `fx.play_level_clear(stars)` (via
    `get_tree().get_first_node_in_group("fx_pool")`, null-safe — FxPool
    already `add_to_group("fx_pool")`).
  - `on_level_failed`: `fx.play_level_fail()`.
  - `start_level(level)`: if `LevelDefs.chapter_of(level) != _last_chapter`
    → `fx.play_chapter_start(ch); Music.play_for_chapter(ch)` and store
    `_last_chapter = ch` (session var, reset on menu → `Music.play_menu()`).
- `scripts/globals/music.gd`: implement `ensure_buses()`, `duck()`,
  `play_for_chapter()`, `play_chapter_intro()`, `CHAPTER_TABLE`,
  `BGM_LOOPS`, `BGM_BASE_DB` per §2.5/§3; keep legacy shims.

### 4.3 New files

- `tools/gen_bgm.py` — 5 loop generator (§2.3), writes
  `assets/audio/bgm/loop_{a_sparkle,b_pluck,c_clock,d_cosmic,e_drone}.wav`
  (+ optional `.ogg` via ffmpeg if available).
- `.import` sidecars for the 5 BGM WAVs with `compress/mode=2` (QOA).
- `CREDITS.md`: new section "Procedural SFX + BGM (cykagent, 2026-12-25)",
  list the 9 new SFX and 5 loops as in-repo generated (no third-party
  attribution), note the existing OGA-BY tracks remain until replaced (or
  are removed if `menu.ogg` is also swapped to `loop_a_sparkle`).

---

## 5. Verification checklist (for the implementer)

1. `python tools/gen_sfx.py` → 21 files, no clipping, all peaks -3.00 dBFS,
   total `assets/audio/sfx/` ≈ 2.2 MB.
2. `python tools/gen_sfx.py --only big_clear,level_clear,star_ding_3` →
   quick spot check of the new voices.
3. `python tools/gen_bgm.py` → 5 loops, exact 8-bar lengths, loop seam RMS
   delta < 1 dB, -6 dBFS peak; re-run yields identical bytes.
4. `godot --headless --path . res://tools/audio_assets_test.tscn` → pass
   after §2.5 test migration (BGM_FORMAT accepts WAV/Ogg, CHAPTER_MAP
   16 rows, headless no-op API incl. `duck`/`play_for_chapter`).
5. `godot --headless --path . res://tools/w5_polish_test.tscn` → still
   passes (checked 2026-12-25: `w5_polish_test.gd` has no `SFX_NAMES` /
   `MAX_SFX` assertions, so the 12→21 / 8→12 change needs no test edit).
6. Manual on-device: 3-star clear on chapter 1 vs chapter 11 (BGM should
   darken via LPF 16 kHz → 500 Hz and transpose ±0 semitones, stinger
   pitch-shifted), combo ≥ 3 riser, rainbow charge → blast handoff.
