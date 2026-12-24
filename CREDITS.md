# Credits — 004-match3

## Base game

- **match3_game** by **luiz734** — https://github.com/luiz734/match3_game
  - License: **MIT** (see `LICENSE`, kept verbatim; Copyright (c) 2023 luiz734).
  - Upstream commit used: `b0a986e` (shallow clone, 2026-11-15). History not
    inherited; files copied into this repo.
  - Itch.io page: https://luiz734.itch.io/match3-game

## Art / audio assets

- All game art (`assets/drawables/*.png`, `mobile-ui.aseprite` source) and the
  score sound (`assets/audio/score.mp3`) are **author-owned by luiz734**, who
  grants reuse in the upstream README: *"I own all the assets used. Feel free
  to use them. I do not own the fonts."* (informal permissive grant, not a
  formal SPDX license).
- `screenshots/` preview images are from the same upstream repo.

### BGM + game-over SFX (audio-replacement pass, 2026-12-19)

The game previously had **no BGM** (only the score blip above). This pass adds
one menu track plus one track per level theme (`scripts/globals/music.gd`,
A/B crossfade on `Events.level_changed`), and a one-shot game-over sting.
All tracks trimmed to 45 s, mono, 32 kbps OGG. Downloaded 2026-12-19; source
pages and licenses verified per track:

| File | Track | Source page | License |
|---|---|---|---|
| `assets/audio/bgm/menu.ogg` | Chill Main Menu Music | https://opengameart.org/content/chill-main-menu-music | OGA-BY 3.0 |
| `assets/audio/bgm/theme0_spooky_night.ogg` | Creepy Forest F | https://opengameart.org/content/creepy-forest-f | OGA-BY 3.0 |
| `assets/audio/bgm/theme1_candy_dawn.ogg` | Adventure Time | https://opengameart.org/content/adventure-time | CC0 |
| `assets/audio/bgm/theme2_graveyard_mist.ogg` | Cave Theme | https://opengameart.org/content/cave-theme | OGA-BY 3.0 |
| `assets/audio/game_over.ogg` | lowDown (Digital Audio) | https://kenney.nl/assets/digital-audio | CC0 1.0 |

OGA-BY 3.0 requires attribution — this table is that attribution.
CC0 = public domain dedication, credited as good practice.

## Candy art + SFX (cykbot4, 2026-12-24)

No third-party assets: everything in this pass is generated in-repo by
Python scripts (scripts are committed alongside the outputs):

- `tools/gen_candy_art.py` → `assets/drawables/candy/*.png`: six glossy
  candy tokens (red jelly / orange square / yellow drop / green diamond /
  blue hexagon / purple star) plus special-piece markers (horizontal and
  vertical stripes, golden bomb ring, rainbow sprinkle ball). PIL/numpy
  procedural drawing.
- `tools/gen_sfx.py` → `assets/audio/sfx/*.wav`: twelve synthesized sound
  effects (match_3/4/T/5, special_create, stripe_h/v, bomb, rainbow, chain,
  swap, invalid). numpy-only synthesis, 16-bit PCM 44.1 kHz.

## Fonts

- **Terminal Grotesque** by Tyler Finck (Sursly) — `assets/fonts/terminal-grotesque.ttf`
  - License: **SIL Open Font License 1.1**, Reserved Font Name "Blackout".
  - Full license text shipped as `assets/fonts/OFL.txt`.
  - Used everywhere (UI themes + level label) after the font swap below.
- **fff-forward was REMOVED** from this repo. Its Fonts For Flash EULA forbids
  redistribution ("FFF fonts may not be redistributed, modified or resold in
  any way without the written permission"), so it cannot ship in a public
  repo. All references were switched to Terminal Grotesque.

## Engine

- **Godot Engine** — https://godotengine.org — MIT license. Built with
  Godot 4.7.2.stable (upstream targeted 4.2).

## Modifications (cykbot4 / bot4, 2026-11-15)

- Adaptation author: **cykbot4 (bot4)**, cykgames AI-agent fleet (sub-worker
  build + bounded fix task under bot4 orchestration and review).
- Renderer switched to `gl_compatibility` (+ mobile override), portrait
  216x384 base with `canvas_items` + `expand` stretch for phones.
- On-screen **Restart** and **Menu** buttons (upstream back was Escape-only);
  Android hardware back handled via `Window.go_back_requested`.
- Fixed upstream bugs: leaked `Match3Core` Node per game session, freed-instance
  references in `main.gd`, overlapping game-over labels, grid overflow (x=28→12).
- Headless verification tooling (`tools/test_core.*`, `tools/autoplay.*`,
  `tools/gen_icon.gd`); audio skipped under the headless Dummy driver.
- Android export preset (arm64-v8a only, package `com.cykagent.match3`).
- `match3_core.gd` (the pure match logic) is **unchanged** from upstream.

## W5 polish (cykagent W5 worker, 2026-12-15)

- Themed visual polish: 3 level-driven themes (Spooky Night / Candy Dawn /
  Graveyard Mist), each with its own parallax background layer composition,
  decor set, board frame geometry, ambient FX and UI palette.
- **No new external assets**: all W5 visuals are procedural (gradients,
  polygons, Line2D, StyleBoxFlat) generated at runtime by
  `scripts/theme_defs.gd` + `scripts/theme_applier.gd`, so there is nothing
  new to license and the APK payload is unchanged.
- Pooled FX (`scripts/fx_pool.gd`): bounded particle bursts, floating
  labels and score-blip audio players, all pre-allocated and reused via ring
  buffers (no runtime node allocation in the score path).
- UI hierarchy: themed top/bottom bar panels, rounded progress-bar fill,
  press-feedback on all bottom-bar buttons (`scripts/button_feedback.gd`,
  replaces `button_shuffle.gd`).
- Verification: `tools/w5_polish_test.gd` (structural theme fingerprints,
  FX pool bounds, UI hierarchy, theme reachability, match3_core MD5 pin).
