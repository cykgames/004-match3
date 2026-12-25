#!/usr/bin/env python3
"""Generate the 4 new piece sprites (skull/toad/candy/lightning) at 32x32.

Procedural bright-candy art matching the existing pieces: dark outline,
vivid fill, top-left highlight. Writes assets/drawables/<name>.png and
the shaded vfx2 variant (top-light gradient) that piece.gd prefers.

Run from the repo root:  python tools/gen_new_pieces.py
Requires Pillow. Idempotent.
"""
import os
import sys

from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUTLINE = (30, 20, 45, 255)


def _base():
    return Image.new("RGBA", (32, 32), (0, 0, 0, 0))


def _highlight(d, box, color=(255, 255, 255, 200)):
    d.ellipse(box, fill=color)


def draw_skull():
    img = _base()
    d = ImageDraw.Draw(img)
    bone = (245, 242, 225, 255)
    shade = (205, 200, 175, 255)
    # Cranium + jaw.
    d.ellipse([5, 3, 27, 22], fill=bone, outline=OUTLINE, width=2)
    d.rectangle([10, 19, 22, 28], fill=bone, outline=OUTLINE, width=2)
    # Eye sockets + nose.
    d.ellipse([8, 10, 14, 16], fill=OUTLINE)
    d.ellipse([18, 10, 24, 16], fill=OUTLINE)
    d.polygon([(16, 14), (14, 19), (18, 19)], fill=OUTLINE)
    # Teeth.
    for x in (13, 16, 19):
        d.line([(x, 23), (x, 27)], fill=shade, width=1)
    _highlight(d, [8, 5, 14, 9])
    return img


def draw_toad():
    img = _base()
    d = ImageDraw.Draw(img)
    green = (120, 230, 60, 255)
    dark = (70, 170, 40, 255)
    # Eye bumps.
    d.ellipse([6, 3, 14, 11], fill=green, outline=OUTLINE, width=2)
    d.ellipse([18, 3, 26, 11], fill=green, outline=OUTLINE, width=2)
    d.ellipse([9, 5, 12, 8], fill=(255, 255, 255, 255))
    d.ellipse([20, 5, 23, 8], fill=(255, 255, 255, 255))
    d.ellipse([10, 6, 12, 8], fill=OUTLINE)
    d.ellipse([21, 6, 23, 8], fill=OUTLINE)
    # Body.
    d.ellipse([4, 9, 28, 29], fill=green, outline=OUTLINE, width=2)
    # Warts + smile.
    for (x, y) in ((9, 16), (23, 15), (16, 22)):
        d.ellipse([x - 2, y - 2, x + 2, y + 2], fill=dark)
    d.arc([10, 20, 22, 27], start=20, end=160, fill=OUTLINE, width=2)
    _highlight(d, [7, 11, 13, 15])
    return img


def draw_candy():
    img = _base()
    d = ImageDraw.Draw(img)
    red = (255, 60, 95, 255)
    light = (255, 150, 175, 255)
    # Wrapper triangles.
    d.polygon([(2, 16), (10, 11), (10, 21)], fill=light, outline=OUTLINE)
    d.polygon([(30, 16), (22, 11), (22, 21)], fill=light, outline=OUTLINE)
    # Center disc.
    d.ellipse([9, 8, 23, 24], fill=red, outline=OUTLINE, width=2)
    # Stripes.
    for x in (13, 16, 19):
        d.line([(x, 10), (x, 22)], fill=light, width=2)
    _highlight(d, [12, 10, 17, 14])
    return img


def draw_lightning():
    img = _base()
    d = ImageDraw.Draw(img)
    yellow = (255, 230, 40, 255)
    d.polygon(
        [(20, 2), (10, 18), (16, 18), (12, 30), (24, 13), (17, 13), (24, 2)],
        fill=yellow, outline=OUTLINE,
    )
    _highlight(d, [17, 4, 21, 8])
    return img


def shaded_variant(img):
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


DRAWERS = {
    "skull": draw_skull,
    "toad": draw_toad,
    "candy": draw_candy,
    "lightning": draw_lightning,
}


def main():
    vfx2_dir = os.path.join(ROOT, "assets", "drawables", "vfx2")
    os.makedirs(vfx2_dir, exist_ok=True)
    for name, fn in DRAWERS.items():
        img = fn()
        img.save(os.path.join(ROOT, "assets", "drawables", name + ".png"))
        shaded_variant(img).save(os.path.join(vfx2_dir, name + ".png"))
        print("generated:", name)
    return 0


if __name__ == "__main__":
    sys.exit(main())
