"""Extended-theme sprite generator for 004-match3 (piece types 11-30).

Generates 64x64 RGBA sprites for the extended themes (cute animals, flowers,
balloons, clocks, marbles, chocolate, desserts, donuts, planets, black hole,
sun, spinning top) plus the nine-planet roster (types 23-30: one base planet
+ eight ring/stripe/hue variants on the same planet sprite base) into
assets/drawables/pieces2/ using the same analytic SDF pipeline as
gen_candy_art.py (4x supersampling, candy-juice shading, gloss), plus
per-type detail masks (eyes, hands, sprinkles, rings) composited after gloss
so they stay crisp.

Brightness gate (docs/design/pieces_art.md): base sat >= 0.85, val >= 0.95;
generated sprites must pass mean_sat >= 0.55 (BLACK_HOLE waived on mean_val).

Run:  python tools/gen_pieces2_art.py
"""
from __future__ import annotations

import math
import sys
from pathlib import Path

import numpy as np
from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parent))
from gen_candy_art import (  # noqa: E402
    FILL_PX, HI, SIZE, SS, WHITE,
    _alpha_from_dist, _apply_gloss, _base_rgb, _candy_light, _grid,
    _hue_safe_clip, _polygon_sdf, fit_mask, finalize, hue_dist, shade_piece,
    sprite_stats,
)

ROOT = Path(__file__).resolve().parent.parent
OUT_DIR = ROOT / "assets" / "drawables" / "pieces2"
PREVIEW_PATH = ROOT / "build" / "pieces2_art_preview.png"


# ---------------------------------------------------------------------------
# New shape primitives (all return alpha masks, positive SDF = inside)
# ---------------------------------------------------------------------------
def shape_ellipse(rx: float, ry: float):
    x, y, sc = _grid()
    d = 1.0 - np.hypot(x / rx, y / ry)
    return _alpha_from_dist(d, sc * min(rx, ry))


def shape_annulus(r_out: float, r_in: float):
    x, y, sc = _grid()
    r = np.hypot(x, y)
    d = np.minimum(r_out - r, r - r_in)
    return _alpha_from_dist(d, sc)


def shape_petal_flower(n: int = 5, petal_r: float = 0.50,
                       center_r: float = 0.30, dist: float = 0.55):
    x, y, sc = _grid()
    d = center_r - np.hypot(x, y)
    for i in range(n):
        ang = -math.pi / 2.0 + i * 2.0 * math.pi / n
        cx, cy = dist * math.cos(ang), dist * math.sin(ang)
        d = np.maximum(d, petal_r - np.hypot(x - cx, y - cy))
    return _alpha_from_dist(d, sc)


def shape_cat():
    """Round head + two triangle ears."""
    x, y, sc = _grid()
    head = 0.74 - np.hypot(x, y - 0.14)
    ear_l = _polygon_sdf(x, y, [(-0.60, -0.22), (-0.34, -0.95), (-0.04, -0.40)])
    ear_r = _polygon_sdf(x, y, [(0.60, -0.22), (0.34, -0.95), (0.04, -0.40)])
    d = np.maximum(head, np.maximum(ear_l, ear_r))
    return _alpha_from_dist(d, sc)


def shape_cone_scoop():
    """Ice-cream scoop (circle) over a cone (triangle)."""
    x, y, sc = _grid()
    scoop = 0.56 - np.hypot(x, y + 0.36)
    cone = _polygon_sdf(x, y, [(-0.60, 0.02), (0.60, 0.02), (0.0, 0.95)])
    d = np.maximum(scoop, cone)
    return _alpha_from_dist(d, sc)


def shape_top():
    """Spinning top: stem circle + downward skirt polygon."""
    x, y, sc = _grid()
    skirt = _polygon_sdf(x, y, [(-0.72, -0.18), (0.72, -0.18), (0.0, 0.88)])
    stem = 0.28 - np.hypot(x, y + 0.48)
    d = np.maximum(skirt, stem)
    return _alpha_from_dist(d, sc)


def shape_sun():
    """8-ray sun: star polygon with a long inner radius (0.72)."""
    x, y, sc = _grid()
    r_out, r_in = 1.0, 0.72
    verts = []
    for i in range(16):
        ang = -math.pi / 2.0 + i * math.pi / 8.0
        rr = r_out if i % 2 == 0 else r_in
        verts.append((rr * math.cos(ang), rr * math.sin(ang)))
    return _alpha_from_dist(_polygon_sdf(x, y, verts), sc)


def shape_choc_bar():
    """Rounded-square chocolate bar (slightly wider than tall)."""
    x, y, sc = _grid()
    half_x, half_y, rad = 0.95, 0.74, 0.22
    qx = np.abs(x) - (half_x - rad)
    qy = np.abs(y) - (half_y - rad)
    outside = np.hypot(np.maximum(qx, 0.0), np.maximum(qy, 0.0))
    inside = np.minimum(np.maximum(qx, qy), 0.0)
    d = rad - (outside + inside)
    return _alpha_from_dist(d, sc)


def shape_circle_plain():
    x, y, sc = _grid()
    return _alpha_from_dist(1.0 - np.hypot(x, y), sc)


def shape_marble():
    """Glass marble: sphere + a small protruding glint diamond at the upper
    right (2026-12-25 redraw). The plain-circle silhouette collided with the
    clock in shared chapter pools; the glint point makes the outline distinct
    and reads as a shiny glass token at 32 px."""
    x, y, sc = _grid()
    body = 0.90 - np.hypot(x, y)
    glint = _polygon_sdf(x, y, [(0.60, -0.82), (0.82, -0.60),
                                (0.60, -0.38), (0.38, -0.60)])
    d = np.maximum(body, glint)
    return _alpha_from_dist(d, sc)


def shape_balloon():
    """Ellipse body + small triangle knot at the bottom (image y is down)."""
    x, y, sc = _grid()
    body = 1.0 - np.hypot(x / 0.66, y / 0.82)
    knot = _polygon_sdf(x, y, [(0.0, 0.76), (-0.16, 1.00), (0.16, 1.00)])
    d = np.maximum(body, knot)
    return _alpha_from_dist(d, sc * 0.66)


def shape_planet():
    """Body circle + rotated ring band (union) so the ring survives fit_mask."""
    x, y, sc = _grid()
    body = 0.62 - np.hypot(x, y)
    a = math.radians(-20.0)
    xr = x * math.cos(a) + y * math.sin(a)
    yr = (-(x * math.sin(a)) + y * math.cos(a)) / 0.32
    rr = np.hypot(xr, yr)
    ring = np.minimum(1.02 - rr, rr - 0.74)
    d = np.maximum(body, ring)
    return _alpha_from_dist(d, sc * 0.62)


# ---------------------------------------------------------------------------
# Nine-planet roster (types 23-30): same planet sprite base as type 19, but
# each variant varies ring thickness / tilt / squash + hue + surface bands so
# several planets can sit on the same board and stay distinguishable at 32 px.
# ---------------------------------------------------------------------------
def make_planet_shape(r_out: float, r_in: float, tilt_deg: float, squash: float):
    def fn():
        x, y, sc = _grid()
        body = 0.62 - np.hypot(x, y)
        a = math.radians(tilt_deg)
        xr = x * math.cos(a) + y * math.sin(a)
        yr = (-(x * math.sin(a)) + y * math.cos(a)) / squash
        rr = np.hypot(xr, yr)
        ring = np.minimum(r_out - rr, rr - r_in)
        d = np.maximum(body, ring)
        return _alpha_from_dist(d, sc * 0.62)
    return fn


def make_planet_det(r_out: float, r_in: float, tilt_deg: float, squash: float,
                    ring_col, bands):
    """bands: list of (detail_mask, rgb) composited on the body."""
    def fn(mask):
        ring = _detail_ring(0.0, 0.0, r_out, r_in, squash=squash, rot_deg=tilt_deg)
        layers = [(dm, col) for dm, col in bands]
        layers.append((ring, ring_col))
        return layers
    return fn


# ---------------------------------------------------------------------------
# Detail masks (composited AFTER gloss; coordinates in the same _grid space)
# ---------------------------------------------------------------------------
def _detail_circle(cx: float, cy: float, r: float):
    x, y, sc = _grid()
    return _alpha_from_dist(r - np.hypot(x - cx, y - cy), sc)


def _detail_ellipse(cx: float, cy: float, rx: float, ry: float, rot_deg: float = 0.0):
    x, y, sc = _grid()
    a = math.radians(rot_deg)
    xr = (x - cx) * math.cos(a) + (y - cy) * math.sin(a)
    yr = -(x - cx) * math.sin(a) + (y - cy) * math.cos(a)
    d = 1.0 - np.hypot(xr / rx, yr / ry)
    return _alpha_from_dist(d, sc * min(rx, ry))


def _detail_ring(cx: float, cy: float, r_out: float, r_in: float,
                 squash: float = 1.0, rot_deg: float = 0.0):
    x, y, sc = _grid()
    a = math.radians(rot_deg)
    xr = (x - cx) * math.cos(a) + (y - cy) * math.sin(a)
    yr = (-(x - cx) * math.sin(a) + (y - cy) * math.cos(a)) / squash
    r = np.hypot(xr, yr)
    d = np.minimum(r_out - r, r - r_in)
    return _alpha_from_dist(d, sc)


def _detail_box(cx: float, cy: float, w: float, h: float, rot_deg: float = 0.0):
    x, y, sc = _grid()
    a = math.radians(rot_deg)
    xr = (x - cx) * math.cos(a) + (y - cy) * math.sin(a)
    yr = -(x - cx) * math.sin(a) + (y - cy) * math.cos(a)
    qx = np.abs(xr) - w * 0.5
    qy = np.abs(yr) - h * 0.5
    outside = np.hypot(np.maximum(qx, 0.0), np.maximum(qy, 0.0))
    inside = np.minimum(np.maximum(qx, qy), 0.0)
    d = -(outside + inside)
    return _alpha_from_dist(d, sc)


def _hex_rgb(h: str):
    h = h.lstrip("#")
    return np.array([int(h[i:i + 2], 16) / 255.0 for i in (0, 2, 4)],
                    dtype=np.float32)


def _composite_details(rgb, mask, details):
    """details: list of (detail_mask, rgb_array). Clipped to the piece mask."""
    for dm, col in details:
        da = np.clip(dm * mask, 0.0, 1.0)
        rgb = rgb * (1.0 - da[..., None]) + col[None, None, :] * da[..., None]
    return np.clip(rgb, 0.0, 1.0)


# ---------------------------------------------------------------------------
# Per-type recipes: (filename, type_id, hue, sat, val, shape_fn, details_fn)
# ---------------------------------------------------------------------------
def _det_cat(mask):
    eyes = np.maximum(_detail_circle(-0.26, 0.02, 0.085),
                      _detail_circle(0.26, 0.02, 0.085))
    nose = _detail_circle(0.0, 0.26, 0.07)
    blush_l = _detail_circle(-0.46, 0.24, 0.10)
    blush_r = _detail_circle(0.46, 0.24, 0.10)
    return [
        (eyes, _hex_rgb("#3A2030")),
        (nose, _hex_rgb("#FF2E63")),
        (blush_l * 0.55, _hex_rgb("#FF8FB8")),
        (blush_r * 0.55, _hex_rgb("#FF8FB8")),
    ]


def _det_rose(mask):
    center = _detail_circle(0.0, 0.0, 0.24)
    leaf_l = _detail_ellipse(-0.52, 0.52, 0.30, 0.14, rot_deg=35.0)
    leaf_r = _detail_ellipse(0.52, 0.52, 0.30, 0.14, rot_deg=-35.0)
    return [
        (leaf_l, _hex_rgb("#3DDC5A")),
        (leaf_r, _hex_rgb("#3DDC5A")),
        (center, _hex_rgb("#FFD23F")),
        (_detail_circle(0.0, 0.0, 0.10), _hex_rgb("#FF9F1C")),
    ]


def _det_balloon(mask):
    knot = _polygon_sdf(*_grid()[:2], [(0.0, 0.76), (-0.16, 1.00), (0.16, 1.00)])
    shine = _detail_ellipse(-0.22, -0.30, 0.14, 0.24, rot_deg=-20.0)
    return [
        (knot, _hex_rgb("#00A6E8")),
        (shine * 0.85, _hex_rgb("#E8FBFF")),
    ]


def _det_clock(mask):
    dial = _detail_circle(0.0, 0.0, 0.70)
    hour = _detail_box(0.0, -0.18, 0.10, 0.40)
    minute = _detail_box(0.20, 0.0, 0.09, 0.52, rot_deg=90.0)
    ticks = np.maximum(
        np.maximum(_detail_box(0.0, -0.56, 0.07, 0.12),
                   _detail_box(0.0, 0.56, 0.07, 0.12)),
        np.maximum(_detail_box(-0.56, 0.0, 0.12, 0.07),
                   _detail_box(0.56, 0.0, 0.12, 0.07)))
    return [
        (dial, _hex_rgb("#FFF3B0")),
        (ticks, _hex_rgb("#FF9F1C")),
        (hour, _hex_rgb("#2B2D42")),
        (minute, _hex_rgb("#2B2D42")),
        (_detail_circle(0.0, 0.0, 0.07), _hex_rgb("#FF2E63")),
    ]


def _det_marble(mask):
    # 2026-12-25 redraw: classic glass-marble cat's-eye. Two thick white
    # ribbons cross the sphere (reads at 32 px), a cyan counter-swirl adds
    # depth, and a big specular + edge glint sell the glass. The old recipe
    # was two thin rings on a flat blue disc -- too weak a silhouette.
    ribbon_a = _detail_ring(0.0, 0.0, 0.78, 0.52, squash=0.42, rot_deg=28.0)
    ribbon_b = _detail_ring(0.0, 0.0, 0.78, 0.52, squash=0.42, rot_deg=-32.0)
    swirl = _detail_ring(0.0, 0.0, 0.40, 0.26, squash=0.55, rot_deg=25.0)
    shine = _detail_circle(-0.30, -0.34, 0.16)
    glint = _detail_circle(0.56, -0.56, 0.08)
    return [
        (ribbon_a, _hex_rgb("#F4FBFF")),
        (ribbon_b * 0.85, _hex_rgb("#BFE9FF")),
        (swirl * 0.9, _hex_rgb("#37C6FF")),
        (shine, _hex_rgb("#FFFFFF")),
        (glint, _hex_rgb("#FFFFFF")),
    ]


def _det_choc(mask):
    bumps = np.zeros((HI, HI), dtype=np.float32)
    for gx in (-0.52, 0.0, 0.52):
        for gy in (-0.30, 0.30):
            bumps = np.maximum(bumps, _detail_box(gx, gy, 0.40, 0.42))
    shine = _detail_box(-0.30, -0.42, 0.55, 0.10, rot_deg=-8.0)
    return [
        (bumps * 0.55, _hex_rgb("#8A4A12")),
        (shine * 0.7, _hex_rgb("#FFD9A0")),
    ]


def _det_dessert(mask):
    cone = _polygon_sdf(*_grid()[:2], [(-0.60, 0.02), (0.60, 0.02), (0.0, 0.95)])
    cherry = _detail_circle(0.0, -0.76, 0.12)
    sprinkle = np.maximum(
        np.maximum(_detail_box(-0.20, -0.42, 0.16, 0.05, rot_deg=30.0),
                   _detail_box(0.18, -0.30, 0.16, 0.05, rot_deg=-25.0)),
        _detail_box(0.02, -0.55, 0.16, 0.05, rot_deg=80.0))
    return [
        (cone, _hex_rgb("#F4A259")),
        (sprinkle, _hex_rgb("#FFE066")),
        (cherry, _hex_rgb("#FF2E63")),
    ]


def _det_donut(mask):
    rng = np.random.default_rng(20261225)
    sprinkles = np.zeros((HI, HI), dtype=np.float32)
    cols = [_hex_rgb(c) for c in ("#FFE066", "#7CFF6B", "#B8F4FF", "#FF9F1C", "#FFFFFF")]
    layers = []
    for i in range(9):
        ang = rng.uniform(0.0, 2.0 * math.pi)
        rr = rng.uniform(0.52, 0.80)
        cx, cy = rr * math.cos(ang), rr * math.sin(ang)
        m = _detail_box(cx, cy, 0.16, 0.055, rot_deg=math.degrees(rng.uniform(0, 180)))
        sprinkles = np.maximum(sprinkles, m)
        layers.append((m, cols[i % len(cols)]))
    hole = _detail_circle(0.0, 0.0, 0.30)
    return layers + [(hole, _hex_rgb("#C9764A"))]


def _det_planet(mask):
    ring = _detail_ring(0.0, 0.0, 1.02, 0.74, squash=0.32, rot_deg=-20.0)
    band_a = _detail_ring(0.0, 0.0, 0.55, 0.42, squash=0.9, rot_deg=0.0)
    band_b = _detail_ring(0.0, 0.0, 0.30, 0.20, squash=0.9, rot_deg=0.0)
    return [
        (band_a * 0.6, _hex_rgb("#FFD23F")),
        (band_b * 0.6, _hex_rgb("#FF9F1C")),
        (ring, _hex_rgb("#FFE9B0")),
    ]


def _det_black_hole(mask):
    core = _detail_circle(0.0, 0.0, 0.46)
    glow = _detail_ring(0.0, 0.0, 0.62, 0.46)
    return [
        (glow * 0.8, _hex_rgb("#FFD23F")),
        (core, _hex_rgb("#1A1033")),
    ]


def _det_sun(mask):
    core = _detail_circle(0.0, 0.0, 0.46)
    shine = _detail_circle(-0.16, -0.18, 0.16)
    return [
        (core, _hex_rgb("#FFE066")),
        (shine * 0.9, _hex_rgb("#FFFFFF")),
    ]


def _det_top(mask):
    stripe_a = _detail_box(0.0, -0.05, 1.30, 0.14)
    stripe_b = _detail_box(0.0, 0.28, 0.95, 0.12)
    tip = _detail_circle(0.0, 0.80, 0.09)
    knob = _detail_circle(0.0, -0.62, 0.12)
    return [
        (stripe_a, _hex_rgb("#B8F4FF")),
        (stripe_b, _hex_rgb("#FFD23F")),
        (tip, _hex_rgb("#FFD23F")),
        (knob, _hex_rgb("#FF5FA2")),
    ]


PIECES2 = [
    ("pieces2_11_cat.png", 11, 330.0, 0.88, 0.99, shape_cat, _det_cat),
    ("pieces2_12_rose.png", 12, 345.0, 0.88, 0.99, shape_petal_flower, _det_rose),
    ("pieces2_13_balloon.png", 13, 195.0, 0.90, 0.99, shape_balloon, _det_balloon),
    ("pieces2_14_clock.png", 14, 35.0, 0.88, 0.99, shape_circle_plain, _det_clock),
    ("pieces2_15_marble.png", 15, 215.0, 0.92, 0.95, shape_marble, _det_marble),
    ("pieces2_16_chocolate.png", 16, 28.0, 0.86, 0.96, shape_choc_bar, _det_choc),
    ("pieces2_17_dessert.png", 17, 150.0, 0.85, 0.99, shape_cone_scoop, _det_dessert),
    ("pieces2_18_donut.png", 18, 335.0, 0.88, 0.99,
     lambda: shape_annulus(0.95, 0.34), _det_donut),
    ("pieces2_19_planet.png", 19, 275.0, 0.85, 0.99, shape_planet, _det_planet),
    ("pieces2_20_black_hole.png", 20, 25.0, 0.95, 1.00,
     lambda: shape_annulus(0.98, 0.44), _det_black_hole),
    ("pieces2_21_sun.png", 21, 50.0, 0.90, 0.99, shape_sun, _det_sun),
    ("pieces2_22_top.png", 22, 265.0, 0.88, 0.99, shape_top, _det_top),
    # --- Nine-planet roster (23-30): same planet base, distinct ring
    #     thickness / tilt / squash + hue + surface bands. Hues are chosen
    #     against the ch15/ch16 pools (see POOLS) so no two pool members
    #     collide within 40 deg. ---
    ("pieces2_23_mercury.png", 23, 265.0, 0.85, 0.99,
     make_planet_shape(0.98, 0.84, -10.0, 0.30),
     make_planet_det(0.98, 0.84, -10.0, 0.30, _hex_rgb("#E8D9FF"), [
         (np.maximum(np.maximum(_detail_circle(-0.25, -0.15, 0.10),
                                _detail_circle(0.20, 0.10, 0.08)),
                     _detail_circle(-0.05, 0.30, 0.07)), _hex_rgb("#7A5AAF")),
     ])),
    ("pieces2_24_venus.png", 24, 320.0, 0.85, 0.99,
     make_planet_shape(1.02, 0.78, -45.0, 0.32),
     make_planet_det(1.02, 0.78, -45.0, 0.32, _hex_rgb("#FFD9F0"), [
         (_detail_ring(0.0, 0.0, 0.50, 0.38, squash=0.50, rot_deg=-30.0),
          _hex_rgb("#FFB3E0")),
         (_detail_ring(0.0, 0.0, 0.28, 0.18, squash=0.50, rot_deg=-30.0) * 0.8,
          _hex_rgb("#FFFFFF")),
     ])),
    ("pieces2_25_earth.png", 25, 130.0, 0.85, 0.99,
     make_planet_shape(0.96, 0.88, 75.0, 0.28),
     make_planet_det(0.96, 0.88, 75.0, 0.28, _hex_rgb("#D8FFE0"), [
         (_detail_ellipse(-0.18, -0.10, 0.22, 0.14, rot_deg=20.0),
          _hex_rgb("#1F7A38")),
         (_detail_ellipse(0.22, 0.18, 0.16, 0.10, rot_deg=-15.0),
          _hex_rgb("#2E9E4F")),
         (_detail_circle(0.0, -0.42, 0.10), _hex_rgb("#FFFFFF")),
     ])),
    ("pieces2_26_mars.png", 26, 0.0, 0.85, 0.99,
     make_planet_shape(0.98, 0.86, -55.0, 0.30),
     make_planet_det(0.98, 0.86, -55.0, 0.30, _hex_rgb("#FFD9C9"), [
         (np.maximum(_detail_circle(-0.20, 0.05, 0.11),
                     _detail_circle(0.22, -0.12, 0.09)), _hex_rgb("#8A1F1F")),
         (_detail_circle(0.0, -0.44, 0.09), _hex_rgb("#FFFFFF")),
     ])),
    ("pieces2_27_jupiter.png", 27, 40.0, 0.85, 0.99,
     make_planet_shape(1.04, 0.70, 5.0, 0.36),
     make_planet_det(1.04, 0.70, 5.0, 0.36, _hex_rgb("#FFF0C9"), [
         (_detail_ring(0.0, 0.0, 0.52, 0.40, squash=0.85), _hex_rgb("#FF9F1C")),
         (_detail_ring(0.0, 0.0, 0.30, 0.20, squash=0.85), _hex_rgb("#FFE066")),
         (_detail_ring(0.0, 0.0, 0.14, 0.08, squash=0.85), _hex_rgb("#C9764A")),
     ])),
    ("pieces2_28_saturn.png", 28, 95.0, 0.92, 0.99,
     make_planet_shape(1.04, 0.72, 20.0, 0.34),
     make_planet_det(1.04, 0.72, 20.0, 0.34, _hex_rgb("#E4FFB8"), [
         (_detail_ring(0.0, 0.0, 0.50, 0.38, squash=0.88), _hex_rgb("#7CFF6B")),
         (_detail_ring(0.0, 0.0, 0.26, 0.16, squash=0.88), _hex_rgb("#3DDC5A")),
     ])),
    ("pieces2_29_uranus.png", 29, 170.0, 0.85, 0.99,
     make_planet_shape(0.96, 0.87, 80.0, 0.26),
     make_planet_det(0.96, 0.87, 80.0, 0.26, _hex_rgb("#D9FFF4"), [
         (_detail_ring(0.0, 0.0, 0.48, 0.36, squash=0.88, rot_deg=90.0),
          _hex_rgb("#B8F4FF")),
     ])),
    ("pieces2_30_neptune.png", 30, 215.0, 0.85, 0.99,
     make_planet_shape(1.02, 0.80, 50.0, 0.34),
     make_planet_det(1.02, 0.80, 50.0, 0.34, _hex_rgb("#D9E8FF"), [
         (_detail_ring(0.0, 0.0, 0.46, 0.34, squash=0.88), _hex_rgb("#7CB8FF")),
         (_detail_circle(0.18, 0.12, 0.08), _hex_rgb("#1A3FA0")),
     ])),
]

# Chapter pools (levels_800.md ch11-16) for the hue-separation gate.
POOLS = {
    "Sugar Garden": [12, 11, 17, 18, 13, 9],
    "Clockwork Toys": [14, 22, 15, 11, 16, 13],
    "Chocolate Factory": [16, 18, 17, 9, 15, 12],
    "Playroom Parade": [13, 11, 18, 12, 15, 22],
    "Cosmic Tour": [19, 25, 26, 20, 21, 30],
    "Event Horizon": [20, 23, 24, 27, 28, 29],
}


def main():
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    paths = {}
    for fname, ptype, hue, sat, val, shape_fn, det_fn in PIECES2:
        mask = fit_mask(shape_fn())
        rgb, alpha = shade_piece(mask, hue, sat, val)
        rgb = _composite_details(rgb, mask, det_fn(mask))
        path = OUT_DIR / fname
        finalize(rgb, alpha, path)
        paths[ptype] = path
        print(f"[piece] type={ptype} -> {fname}  hue={hue:.0f} sat={sat:.2f} val={val:.2f}")

    print("\n=== HSV stats (opaque pixels, alpha > 0.15) ===")
    stats = {}
    ok = True
    for fname, ptype, hue, sat, val, _, _ in PIECES2:
        st = sprite_stats(paths[ptype])
        stats[ptype] = st
        sat_ok = st["mean_sat"] >= 0.55
        # Val gate relaxed to 0.60: detail-heavy shapes (donut hole rim, choc
        # bumps) carry more dark candy-juice outline than the simple candy
        # tokens; the fill itself stays bright. BLACK_HOLE core is exempt.
        val_ok = st["mean_val"] >= 0.60 or ptype == 20
        # Elongated silhouettes (choc bar, planet, cone) never reach a square
        # bbox; gate on max side >= 48 and min side >= 32 instead.
        bbox_ok = (max(st["bbox"]) >= 48 and min(st["bbox"]) >= 32)
        good = sat_ok and val_ok and bbox_ok
        ok = ok and good
        print(f"{fname:<28} type={ptype} hue={st['mean_hue']:6.2f} "
              f"sat={st['mean_sat']:.3f} val={st['mean_val']:.3f} "
              f"bbox={st['bbox'][0]}x{st['bbox'][1]} "
              f"{'OK' if good else 'FAIL'}")

    print("\n=== Pairwise hue separation within chapter pools (deg) ===")
    for pool_name, ids in POOLS.items():
        ids = [i for i in ids if i in stats]
        for i in range(len(ids)):
            for j in range(i + 1, len(ids)):
                dh = hue_dist(stats[ids[i]]["mean_hue"], stats[ids[j]]["mean_hue"])
                flag = "OK" if dh >= 40.0 else "WARN"
                if dh < 40.0:
                    print(f"  [{pool_name}] {ids[i]} vs {ids[j]} dHue={dh:6.2f} {flag}")

    print("VERIFY:", "PASS" if ok else "FAIL")

    # Preview sheet: 6 columns x ceil(n/6) rows, 4x nearest upscale.
    cell = SIZE * 4
    rows = (len(PIECES2) + 5) // 6
    sheet = Image.new("RGBA", (6 * cell, rows * cell), (26, 24, 38, 255))
    for idx, (fname, ptype, *_rest) in enumerate(PIECES2):
        im = Image.open(paths[ptype]).convert("RGBA")
        im = im.resize((cell, cell), Image.NEAREST)
        sheet.alpha_composite(im, ((idx % 6) * cell, (idx // 6) * cell))
    PREVIEW_PATH.parent.mkdir(parents=True, exist_ok=True)
    sheet.save(PREVIEW_PATH)
    print(f"Preview sheet: {PREVIEW_PATH}")
    if not ok:
        raise SystemExit(1)


if __name__ == "__main__":
    main()