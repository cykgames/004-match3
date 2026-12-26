"""Candy-style sprite generator for the 004-match3 Godot project.

Generates 64x64 RGBA candy piece sprites + special overlays into
assets/drawables/candy/ using analytic signed-distance shapes rendered at
256x256 (4x supersampling) and LANCZOS-downscaled to 64x64.

Run:  C:\\Python314\\python.exe tools/gen_candy_art.py
"""
from __future__ import annotations

import colorsys
import math
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

SIZE = 64
SS = 4
HI = SIZE * SS  # 256
FILL_PX = 54  # logical fill size inside the 64 px canvas

ROOT = Path(__file__).resolve().parent.parent
OUT_DIR = ROOT / "assets" / "drawables" / "candy"
PREVIEW_PATH = ROOT / "build" / "candy_art_preview.png"

WHITE = np.array([1.0, 1.0, 1.0], dtype=np.float32)


# ---------------------------------------------------------------------------
# Shape masks (analytic signed-distance fields, positive = inside, units =
# half-grid). Render at HI resolution with 1 px analytic anti-aliasing.
# ---------------------------------------------------------------------------
def _grid(extent: float = 1.6):
    step = 2.0 * extent / HI
    xs = np.linspace(-extent, extent, HI, endpoint=False) + step * 0.5
    yy, xx = np.meshgrid(xs, xs, indexing="ij")
    return xx, yy, HI / (2.0 * extent)


def _alpha_from_dist(d, scale: float):
    return np.clip(d * scale + 0.5, 0.0, 1.0).astype(np.float32)


def shape_circle():
    x, y, sc = _grid()
    return _alpha_from_dist(1.0 - np.hypot(x, y), sc)


def shape_rounded_square():
    x, y, sc = _grid()
    half, rad = 0.92, 0.30
    qx = np.abs(x) - (half - rad)
    qy = np.abs(y) - (half - rad)
    outside = np.hypot(np.maximum(qx, 0.0), np.maximum(qy, 0.0))
    inside = np.minimum(np.maximum(qx, qy), 0.0)
    return _alpha_from_dist(rad - (outside + inside), sc)


def shape_drop():
    x, y, sc = _grid()
    cy, rad = 0.28, 0.62
    d_circle = rad - np.hypot(x, y - cy)
    apex_y = -0.94
    dist = cy - apex_y
    sinphi = rad / dist
    cosphi = math.sqrt(1.0 - sinphi * sinphi)
    at = math.sqrt(dist * dist - rad * rad)  # apex -> tangent point length
    vy = y - apex_y
    vx = np.abs(x)
    d_wedge = sinphi * vy - cosphi * vx
    d_wedge = np.minimum(d_wedge, at - vy)
    d = np.maximum(d_circle, d_wedge)
    return _alpha_from_dist(d, sc)


def shape_diamond():
    x, y, sc = _grid()
    d = (1.34 - (np.abs(x) + np.abs(y))) / math.sqrt(2.0)
    return _alpha_from_dist(d, sc)


def shape_hexagon():
    x, y, sc = _grid()
    apothem = 0.80
    d = None
    for deg in (90.0, 30.0, 150.0, 270.0, 210.0, 330.0):
        nx, ny = math.cos(math.radians(deg)), math.sin(math.radians(deg))
        v = apothem - (x * nx + y * ny)
        d = v if d is None else np.minimum(d, v)
    return _alpha_from_dist(d, sc)


def _polygon_sdf(x, y, verts):
    px = x.ravel()
    py = y.ravel()
    n = len(verts)
    inside = np.zeros(px.shape, dtype=bool)
    dmin2 = np.full(px.shape, 1e9, dtype=np.float32)
    for i in range(n):
        ax, ay = verts[i]
        bx, by = verts[(i + 1) % n]
        ex, ey = bx - ax, by - ay
        t = np.clip(((px - ax) * ex + (py - ay) * ey) / (ex * ex + ey * ey), 0.0, 1.0)
        dx = px - (ax + t * ex)
        dy = py - (ay + t * ey)
        dmin2 = np.minimum(dmin2, dx * dx + dy * dy)
        if abs(ey) > 1e-12:
            cond = (ay > py) != (by > py)
            xint = ax + (py - ay) * ex / ey
            inside ^= cond & (px < xint)
    d = np.sqrt(dmin2)
    d = np.where(inside, d, -d)
    return d.reshape(x.shape)


def shape_star():
    x, y, sc = _grid()
    r_out, r_in = 1.0, 0.47
    verts = []
    for i in range(10):
        ang = -math.pi / 2.0 + i * math.pi / 5.0
        rr = r_out if i % 2 == 0 else r_in
        verts.append((rr * math.cos(ang), rr * math.sin(ang)))
    return _alpha_from_dist(_polygon_sdf(x, y, verts), sc)


def fit_mask(mask_hi, fill_px: float = FILL_PX):
    """Crop to the opaque bbox and rescale to fill_px*SS, centered in HI."""
    ys, xs = np.nonzero(mask_hi > 0.5)
    if len(ys) == 0:
        raise ValueError("empty shape mask")
    crop = mask_hi[ys.min(): ys.max() + 1, xs.min(): xs.max() + 1]
    im = Image.fromarray(np.clip(crop * 255.0 + 0.5, 0, 255).astype(np.uint8), "L")
    w, h = im.size
    target = int(round(fill_px * SS))
    scale = target / float(max(w, h))
    nw = max(1, int(round(w * scale)))
    nh = max(1, int(round(h * scale)))
    im = im.resize((nw, nh), Image.LANCZOS)
    canvas = Image.new("L", (HI, HI), 0)
    canvas.paste(im, ((HI - nw) // 2, (HI - nh) // 2))
    return np.asarray(canvas).astype(np.float32) / 255.0


# ---------------------------------------------------------------------------
# Glossy candy shading
# ---------------------------------------------------------------------------
def _blur(arr, sigma: float):
    im = Image.fromarray(np.clip(arr * 255.0 + 0.5, 0, 255).astype(np.uint8), "L")
    im = im.filter(ImageFilter.GaussianBlur(radius=float(sigma)))
    return np.asarray(im).astype(np.float32) / 255.0


def _shape_geometry(mask):
    ys, xs = np.nonzero(mask > 0.5)
    cy = 0.5 * (ys.min() + ys.max())
    cx = 0.5 * (xs.min() + xs.max())
    rad = 0.5 * max(ys.max() - ys.min(), xs.max() - xs.min())
    yy, xx = np.mgrid[0:HI, 0:HI].astype(np.float32)
    u = (xx - cx) / rad
    v = (yy - cy) / rad
    return u, v, rad


def _candy_light(mask):
    """Returns (k, depth, u, v): pure multiplicative brightness factor."""
    u, v, rad = _shape_geometry(mask)
    b = _blur(mask, 0.16 * rad)
    depth = np.clip((b - 0.5) / 0.48, 0.0, 1.0)
    depth = depth * depth * (3.0 - 2.0 * depth)
    rim = np.clip(depth / 0.62, 0.0, 1.0)
    rim = rim * rim * (3.0 - 2.0 * rim)
    outline = np.clip(1.0 - depth / 0.14, 0.0, 1.0)
    hl = np.exp(-0.5 * (((u + 0.34) / 0.62) ** 2 + ((v + 0.40) / 0.60) ** 2))
    # Brightness pass (2026-12-26): raise the diffuse floor and soften the
    # rim/outline darkening so the candy body reads light and vivid instead of
    # shading down to ~25% at the bottom edge. Cap at 1.0 so the base hue is
    # never channel-clipped (clipping would wash the saturation out).
    k = 0.66 + 0.46 * hl
    k = k * (0.80 + 0.22 * rim)
    k = k * (1.0 - 0.26 * outline)
    k = np.clip(k, 0.0, 1.0)
    return k.astype(np.float32), depth, u, v


def _apply_gloss(rgb, mask, depth, u, v):
    ang = math.radians(-30.0)
    dx = u + 0.36
    dy = v + 0.44
    ex = (dx * math.cos(ang) + dy * math.sin(ang)) / 0.34
    ey = (-dx * math.sin(ang) + dy * math.cos(ang)) / 0.16
    spec = np.clip(np.exp(-0.5 * (ex * ex + ey * ey)) * 1.25, 0.0, 1.0)
    glint = np.exp(-0.5 * (((u - 0.08) / 0.085) ** 2 + ((v + 0.68) / 0.085) ** 2))
    bot = np.exp(-0.5 * (((u - 0.08) / 0.50) ** 2 + ((v - 0.74) / 0.20) ** 2))
    bot = bot * (1.0 - 0.8 * depth) * 0.28
    a = np.clip(0.94 * spec + 0.80 * glint + bot, 0.0, 1.0)
    rgb = rgb * (1.0 - a[..., None]) + WHITE * a[..., None]
    return np.clip(rgb, 0.0, 1.0)


def _base_rgb(hue: float, sat: float = 0.88, val: float = 0.99):
    r, g, b = colorsys.hsv_to_rgb((hue % 360.0) / 360.0, sat, val)
    return np.array([r, g, b], dtype=np.float32)


def _hue_safe_clip(rgb):
    """Clamp brightness by scaling all channels together (keeps hue/sat)."""
    mx = rgb.max(axis=-1, keepdims=True)
    scale = np.where(mx > 1.0, 1.0 / np.maximum(mx, 1e-6), 1.0)
    return np.clip(rgb * scale, 0.0, 1.0)


def shade_piece(mask, hue: float, sat: float = 0.94, val: float = 1.0):
    k, depth, u, v = _candy_light(mask)
    base = _base_rgb(hue, sat, val)
    rgb = base[None, None, :] * k[..., None]
    rgb = _hue_safe_clip(rgb)
    rgb = _apply_gloss(rgb, mask, depth, u, v)
    return rgb, mask


def _hsv_to_rgb_array(h, s, v):
    hh = (h % 1.0) * 6.0
    i = np.floor(hh).astype(np.int32) % 6
    f = hh - np.floor(hh)
    p = v * (1.0 - s)
    q = v * (1.0 - s * f)
    t = v * (1.0 - s * (1.0 - f))
    r = np.choose(i, [v, q, p, p, t, v])
    g = np.choose(i, [t, v, v, q, p, p])
    b = np.choose(i, [p, p, t, v, v, q])
    return np.dstack([r, g, b]).astype(np.float32)


# ---------------------------------------------------------------------------
# Output (premultiplied LANCZOS downsample -> straight-alpha RGBA PNG)
# ---------------------------------------------------------------------------
def finalize(rgb, alpha, path: Path, size: int = SIZE):
    al = np.clip(alpha, 0.0, 1.0)
    prem = np.dstack([np.clip(rgb, 0.0, 1.0) * al[..., None], al])
    arr = np.clip(prem * 255.0 + 0.5, 0, 255).astype(np.uint8)
    im = Image.fromarray(arr, "RGBA").resize((size, size), Image.LANCZOS)
    a = np.asarray(im).astype(np.float32)
    alpha_o = a[..., 3:4]
    rgb_o = np.where(alpha_o > 1.0, a[..., :3] * 255.0 / np.maximum(alpha_o, 1e-6), 0.0)
    out = np.dstack([np.clip(rgb_o + 0.5, 0, 255), alpha_o]).astype(np.uint8)
    out[out[..., 3] < 2] = 0
    Image.fromarray(out, "RGBA").save(path, optimize=True)


# ---------------------------------------------------------------------------
# Overlays
# ---------------------------------------------------------------------------
def make_stripe_overlay(vertical: bool = False):
    yy, xx = np.mgrid[0:HI, 0:HI].astype(np.float32)
    cx = xx + 0.5 - HI * 0.5
    cy = yy + 0.5 - HI * 0.5
    r = np.hypot(cx, cy)
    disc_r = FILL_PX * SS * 0.5
    disc = np.clip((disc_r - r) / 3.0, 0.0, 1.0)
    axis = cx if vertical else cy
    period = 14.0 * SS
    thick = 6.0 * SS
    phase = ((axis + period * 0.5) % period) - period * 0.5
    inside = np.clip((thick * 0.5 - np.abs(phase)) / 2.0 + 0.5, 0.0, 1.0)
    alpha = disc * inside * 0.86
    rgb = np.ones((HI, HI, 3), dtype=np.float32) * np.array([1.0, 0.985, 0.955], dtype=np.float32)
    return rgb, alpha


def make_bomb_frame():
    yy, xx = np.mgrid[0:HI, 0:HI].astype(np.float32)
    cx = xx + 0.5 - HI * 0.5
    cy = yy + 0.5 - HI * 0.5
    r = np.hypot(cx, cy)
    ring_r = 25.0 * SS
    dr = r - ring_r
    core = np.exp(-0.5 * (dr / 3.0) ** 2)
    mid = np.exp(-0.5 * (dr / 8.5) ** 2)
    glow = np.exp(-0.5 * (dr / 17.0) ** 2)
    alpha = np.clip(0.42 * glow + 0.55 * mid + 0.85 * core, 0.0, 1.0)
    for i in range(6):
        a0 = math.radians(15.0 + 60.0 * i)
        sx = ring_r * math.cos(a0)
        sy = ring_r * math.sin(a0)
        d2 = (cx - sx) ** 2 + (cy - sy) ** 2
        sp = np.exp(-0.5 * d2 / (5.0 ** 2))
        alpha = np.clip(alpha + 0.9 * sp, 0.0, 1.0)
    t = np.clip(core + 0.55 * mid, 0.0, 1.0)
    glow_col = np.array([1.0, 0.55, 0.08], dtype=np.float32)
    core_col = np.array([1.0, 0.97, 0.78], dtype=np.float32)
    rgb = glow_col[None, None, :] * (1.0 - t[..., None]) + core_col[None, None, :] * t[..., None]
    return rgb, alpha


def _sprinkle_layer():
    from PIL import Image as _Image  # local alias keeps import surface small

    rng = np.random.default_rng(20261224)
    hues = [0.0, 52.0, 120.0, 190.0, 270.0, 330.0, 40.0, 210.0, 300.0, 80.0]
    layer = Image.new("RGBA", (HI, HI), (0, 0, 0, 0))
    half = HI / 2.0
    rad = FILL_PX * SS * 0.5
    hl_x = half - 0.36 * rad
    hl_y = half - 0.44 * rad
    positions: list[tuple[float, float]] = []
    attempts = 0
    while len(positions) < 11 and attempts < 600:
        attempts += 1
        a = rng.uniform(0.0, 2.0 * math.pi)
        rr = rad * (0.30 + 0.50 * math.sqrt(rng.uniform(0.0, 1.0)))
        px = half + rr * math.cos(a)
        py = half + rr * math.sin(a)
        if math.hypot(px - hl_x, py - hl_y) < 0.52 * rad:
            continue
        if any(math.hypot(px - qx, py - qy) < 0.30 * rad for qx, qy in positions):
            continue
        positions.append((px, py))
        hue = hues[len(positions) % len(hues)]
        rr_, gg_, bb_ = colorsys.hsv_to_rgb(hue / 360.0, 0.85, 0.98)
        col = (int(rr_ * 255), int(gg_ * 255), int(bb_ * 255), 255)
        dark = (int(rr_ * 140), int(gg_ * 140), int(bb_ * 140), 255)
        spr = Image.new("RGBA", (56, 56), (0, 0, 0, 0))
        d = ImageDraw.Draw(spr)
        d.rounded_rectangle((13, 21, 43, 35), radius=7, fill=dark)
        d.rounded_rectangle((16, 24, 40, 32), radius=4, fill=col)
        ang = rng.uniform(0.0, 180.0)
        spr = spr.rotate(ang, resample=Image.BICUBIC, center=(28, 28))
        layer.alpha_composite(spr, dest=(int(round(px - 28)), int(round(py - 28))))
    arr = np.asarray(layer).astype(np.float32) / 255.0
    return arr[..., :3], arr[..., 3]


def make_rainbow_token():
    yy, xx = np.mgrid[0:HI, 0:HI].astype(np.float32)
    cx = xx + 0.5 - HI * 0.5
    cy = yy + 0.5 - HI * 0.5
    r = np.hypot(cx, cy)
    rad = FILL_PX * SS * 0.5
    mask = np.clip((rad - r) / 1.6 + 0.5, 0.0, 1.0)
    ang = np.arctan2(cy, cx)
    rr = np.clip(r / rad, 0.0, 1.2)
    hue = (np.degrees(ang) + 120.0 + 65.0 * rr) % 360.0
    rgb = _hsv_to_rgb_array(hue / 360.0, 0.86, 1.0)
    k, depth, u, v = _candy_light(mask)
    rgb = _hue_safe_clip(rgb * k[..., None])
    spr_rgb, spr_a = _sprinkle_layer()
    spr_a = np.clip(spr_a * 0.95 * mask, 0.0, 1.0)
    spr_rgb = spr_rgb * (0.55 + 0.45 * k[..., None])
    rgb = rgb * (1.0 - spr_a[..., None]) + spr_rgb * spr_a[..., None]
    rgb = _apply_gloss(rgb, mask, depth, u, v)
    return rgb, mask


# ---------------------------------------------------------------------------
# Stats / verification
# ---------------------------------------------------------------------------
def sprite_stats(path: Path):
    arr = np.asarray(Image.open(path).convert("RGBA")).astype(np.float32) / 255.0
    rgb = arr[..., :3]
    al = arr[..., 3]
    mx = rgb.max(-1)
    mn = rgb.min(-1)
    d = mx - mn
    m = d > 1e-6
    dm = np.where(m, d, 1.0)
    r, g, b = rgb[..., 0], rgb[..., 1], rgb[..., 2]
    h6 = np.where(mx == r, (g - b) / dm,
                  np.where(mx == g, 2.0 + (b - r) / dm, 4.0 + (r - g) / dm))
    hue = np.where(m, (h6 / 6.0) % 1.0, 0.0)
    sat = np.where(mx > 1e-6, d / np.maximum(mx, 1e-6), 0.0)
    val = mx
    opaque = al > 0.15
    wgt = (al * sat)[opaque]
    ang = hue[opaque] * 2.0 * math.pi
    mean_hue = (math.degrees(math.atan2(float((wgt * np.sin(ang)).sum()),
                                        float((wgt * np.cos(ang)).sum()))) + 360.0) % 360.0
    plain_hue = (math.degrees(math.atan2(float(np.sin(ang).sum()),
                                         float(np.cos(ang).sum()))) + 360.0) % 360.0
    mean_sat = float(sat[opaque].mean())
    wsat = float((sat[opaque] * al[opaque]).sum() / al[opaque].sum())
    mean_val = float(val[opaque].mean())
    ys, xs = np.nonzero(opaque)
    bbox = (int(xs.max() - xs.min() + 1), int(ys.max() - ys.min() + 1))
    return {
        "mean_hue": mean_hue,
        "plain_hue": plain_hue,
        "mean_sat": mean_sat,
        "w_sat": wsat,
        "mean_val": mean_val,
        "bbox": bbox,
        "opaque": int(opaque.sum()),
    }


def hue_dist(a: float, b: float) -> float:
    d = abs(a - b) % 360.0
    return min(d, 360.0 - d)


# ---------------------------------------------------------------------------
# Preview sheet (4x upscale)
# ---------------------------------------------------------------------------
def build_preview(piece_paths, overlay_paths):
    cell = SIZE * 4
    cols, rows = 6, 2
    bg = (26, 24, 38, 255)
    sheet = Image.new("RGBA", (cols * cell, rows * cell), bg)

    def up(im):
        return im.resize((cell, cell), Image.NEAREST)

    for i, p in enumerate(piece_paths[:cols]):
        sheet.alpha_composite(up(Image.open(p).convert("RGBA")), (i * cell, 0))

    blue = Image.open(piece_paths[4]).convert("RGBA")
    red = Image.open(piece_paths[0]).convert("RGBA")
    sh = Image.open(overlay_paths["h"]).convert("RGBA")
    sv = Image.open(overlay_paths["v"]).convert("RGBA")
    fb = Image.open(overlay_paths["frame"]).convert("RGBA")
    rb = Image.open(overlay_paths["rainbow"]).convert("RGBA")

    def stack(base, *layers):
        out = base.copy()
        for lay in layers:
            out.alpha_composite(lay)
        return out

    row2 = [
        stack(blue, sh),
        stack(blue, sv),
        stack(red, fb),
        stack(blue, fb),
        rb,
        stack(red, sh, fb),
    ]
    for i, im in enumerate(row2):
        sheet.alpha_composite(up(im), (i * cell, cell))
    return sheet


# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------
PIECES = [
    ("candy_1_red_jelly.png", 1, "bat", 350.0, shape_circle, "red round jelly gem"),
    ("candy_2_orange_square.png", 2, "candle", 33.0, shape_rounded_square, "orange square candy"),
    ("candy_3_yellow_drop.png", 3, "ghost", 76.0, shape_drop, "yellow lemon drop"),
    ("candy_4_green_diamond.png", 4, "hat", 148.0, shape_diamond, "green leaf diamond"),
    ("candy_5_blue_hexagon.png", 5, "pumpkin", 222.0, shape_hexagon, "blue gumdrop hexagon"),
    ("candy_6_purple_star.png", 6, "spider_web", 296.0, shape_star, "purple star"),
]


def main():
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    piece_paths = []
    for fname, ptype, legacy, hue, shape_fn, label in PIECES:
        mask = fit_mask(shape_fn())
        rgb, alpha = shade_piece(mask, hue)
        path = OUT_DIR / fname
        finalize(rgb, alpha, path)
        piece_paths.append(path)
        print(f"[piece] type={ptype} ({legacy}) -> {fname}  [{label}] target hue {hue:.0f}")

    overlay_paths = {}
    ov_specs = [
        ("h", "candy_stripe_h.png", lambda: make_stripe_overlay(False)),
        ("v", "candy_stripe_v.png", lambda: make_stripe_overlay(True)),
        ("frame", "candy_bomb_frame.png", make_bomb_frame),
        ("rainbow", "candy_rainbow.png", make_rainbow_token),
    ]
    for key, fname, fn in ov_specs:
        rgb, alpha = fn()
        path = OUT_DIR / fname
        finalize(rgb, alpha, path)
        overlay_paths[key] = path
        print(f"[overlay] {fname}")

    print("\n=== HSV stats (opaque pixels, alpha > 0.15) ===")
    stats = []
    ok = True
    for (fname, ptype, legacy, target_hue, _, _), path in zip(PIECES, piece_paths):
        st = sprite_stats(path)
        st["file"] = fname
        st["target_hue"] = target_hue
        st["type"] = ptype
        stats.append(st)
        sat_ok = st["mean_sat"] >= 0.55
        print(f"{fname:<28} type={ptype} legacy={legacy:<10} "
              f"hue={st['mean_hue']:6.2f} (plain {st['plain_hue']:6.2f}, target {target_hue:5.1f}) "
              f"sat={st['mean_sat']:.3f} wsat={st['w_sat']:.3f} val={st['mean_val']:.3f} "
              f"bbox={st['bbox'][0]}x{st['bbox'][1]} opaque={st['opaque']} "
              f"{'OK' if sat_ok else 'FAIL-SAT'}")

    print("\n=== Pairwise hue separation (deg) ===")
    min_pair = (999.0, "", "")
    for i in range(len(stats)):
        for j in range(i + 1, len(stats)):
            dh = hue_dist(stats[i]["mean_hue"], stats[j]["mean_hue"])
            flag = "OK" if dh >= 40.0 else "FAIL"
            if dh < 40.0:
                ok = False
            if dh < min_pair[0]:
                min_pair = (dh, stats[i]["file"], stats[j]["file"])
            print(f"  {stats[i]['file']:<28} vs {stats[j]['file']:<28} dHue={dh:6.2f} {flag}")
    print(f"min pairwise hue separation = {min_pair[0]:.2f} deg "
          f"({min_pair[1]} vs {min_pair[2]})")

    min_sat = min(s["mean_sat"] for s in stats)
    if min_sat < 0.55:
        ok = False
    if min_pair[0] < 40.0:
        ok = False
    print(f"min mean saturation = {min_sat:.3f}")
    print("VERIFY:", "PASS" if ok else "FAIL")

    PREVIEW_PATH.parent.mkdir(parents=True, exist_ok=True)
    build_preview(piece_paths, overlay_paths).save(PREVIEW_PATH)
    print(f"\nPreview sheet: {PREVIEW_PATH}")
    print("Files written:")
    for p in piece_paths + [overlay_paths[k] for k in ("h", "v", "frame", "rainbow")]:
        with Image.open(p) as im:
            print(f"  {p}  {im.size[0]}x{im.size[1]} {im.mode}")
    if not ok:
        raise SystemExit(1)


if __name__ == "__main__":
    main()
