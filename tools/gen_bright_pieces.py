#!/usr/bin/env python3
"""Regenerate the 6 piece sprites in bright, saturated Candy-Crush colors.

The original sprites are dark/muted (bat/hat avg luminance ~90, ghost and
spider_web are grey). This script keeps each sprite's alpha mask and shading
(luminance) but remaps mid-tones to a vivid per-type candy color, keeps
near-black pixels as outlines and near-white pixels as highlights. The same
bright result is written to assets/drawables/<name>.png and to the shaded
vfx2 variant (assets/drawables/vfx2/<name>.png, with a top-light gradient),
which piece.gd prefers when present.

Run from the repo root:  python tools/gen_bright_pieces.py
Requires Pillow. Idempotent: re-running re-derives from the current files,
so run it once from the original art (git can restore the originals).
"""
import os
import sys

from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

# Piece file -> vivid candy color (RGB). Distinct hues, all bright.
TARGETS = {
    "bat": (255, 64, 190),        # hot pink
    "candle": (255, 200, 40),     # golden yellow
    "ghost": (90, 220, 255),      # bright cyan
    "hat": (150, 70, 255),        # vivid violet
    "pumpkin": (255, 110, 20),    # vivid orange
    "spider_web": (60, 230, 140), # bright green-teal
}


def _lum(r, g, b):
    return (0.2126 * r + 0.7152 * g + 0.0722 * b) / 255.0


def brighten(img, target):
    """Remap one RGBA image to the target candy color, keeping shading."""
    out = Image.new("RGBA", img.size)
    px_in = img.load()
    px_out = out.load()
    for y in range(img.height):
        for x in range(img.width):
            r, g, b, a = px_in[x, y]
            if a == 0:
                px_out[x, y] = (0, 0, 0, 0)
                continue
            lum = _lum(r, g, b)
            if lum < 0.10:
                # Outline: keep dark, slightly tinted toward the target.
                px_out[x, y] = (
                    int(0.35 * target[0] + 0.65 * r * 0.5),
                    int(0.35 * target[1] + 0.65 * g * 0.5),
                    int(0.35 * target[2] + 0.65 * b * 0.5),
                    a,
                )
            elif lum > 0.80:
                # Highlight: near-white with a hint of the target color.
                px_out[x, y] = (
                    min(255, int(235 + 0.2 * target[0])),
                    min(255, int(235 + 0.2 * target[1])),
                    min(255, int(235 + 0.2 * target[2])),
                    a,
                )
            else:
                # Mid-tones: target color scaled by shading (0.68..1.0).
                # The lift is deliberately strong: the original bat/hat
                # art is mostly dark pixels, and a gentle curve leaves
                # them muted. Shading survives as a 0.68..1.0 gradient.
                t = (lum - 0.10) / 0.70
                scale = 0.68 + 0.32 * t
                px_out[x, y] = (
                    min(255, int(target[0] * scale)),
                    min(255, int(target[1] * scale)),
                    min(255, int(target[2] * scale)),
                    a,
                )
    return out


def shaded_variant(img):
    """vfx2 variant: bright sprite with a top-light gradient."""
    out = Image.new("RGBA", img.size)
    px_in = img.load()
    px_out = out.load()
    for y in range(img.height):
        factor = 1.10 - 0.18 * (y / max(1, img.height - 1))
        for x in range(img.width):
            r, g, b, a = px_in[x, y]
            px_out[x, y] = (
                min(255, int(r * factor)),
                min(255, int(g * factor)),
                min(255, int(b * factor)),
                a,
            )
    return out


def main():
    for name, target in TARGETS.items():
        src = os.path.join(ROOT, "assets", "drawables", name + ".png")
        if not os.path.exists(src):
            print("SKIP (missing):", src)
            continue
        bright = brighten(Image.open(src).convert("RGBA"), target)
        bright.save(src)
        vfx2_dir = os.path.join(ROOT, "assets", "drawables", "vfx2")
        os.makedirs(vfx2_dir, exist_ok=True)
        shaded_variant(bright).save(os.path.join(vfx2_dir, name + ".png"))
        print("brightened:", name)
    return 0


if __name__ == "__main__":
    sys.exit(main())
