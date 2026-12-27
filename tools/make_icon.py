#!/usr/bin/env python3
"""Draws the app icon: the cannon's hazard-striped muzzle, seen end on.

    python3 tools/make_icon.py   ->  icon.png, web/icon-180.png, web/icon-512.png
"""
import math
import os

from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def draw(size):
    s = size * 4
    im = Image.new("RGB", (s, s), (18, 14, 10))
    d = ImageDraw.Draw(im)
    c = s / 2
    # haze
    for i in range(40, 0, -1):
        r = s * 0.75 * i / 40
        v = int(26 + 30 * (1 - i / 40))
        d.ellipse([c - r, c - r, c + r, c + r], fill=(v + 14, v + 4, v - 6))
    # muzzle ring with hazard stripes
    ro, ri = s * 0.40, s * 0.27
    n = 16
    for k in range(n):
        a0 = 2 * math.pi * k / n
        a1 = 2 * math.pi * (k + 1) / n
        col = (242, 182, 50) if k % 2 == 0 else (28, 24, 20)
        pts = [(c + ro * math.cos(a0), c + ro * math.sin(a0)), (c + ro * math.cos(a1), c + ro * math.sin(a1)),
               (c + ri * math.cos(a1 + 0.25), c + ri * math.sin(a1 + 0.25)), (c + ri * math.cos(a0 + 0.25), c + ri * math.sin(a0 + 0.25))]
        d.polygon(pts, fill=col)
    d.ellipse([c - ro, c - ro, c + ro, c + ro], outline=(70, 60, 48), width=int(s * 0.012))
    d.ellipse([c - ri, c - ri, c + ri, c + ri], fill=(12, 10, 9), outline=(90, 80, 66), width=int(s * 0.016))
    # the charge inside the barrel
    for i in range(30, 0, -1):
        r = ri * 0.82 * i / 30
        k = 1 - i / 30
        d.ellipse([c - r, c - r, c + r, c + r], fill=(int(120 + 135 * k), int(40 + 200 * k), int(20 + 210 * k * k)))
    return im.resize((size, size), Image.LANCZOS)


def main():
    draw(512).save(os.path.join(ROOT, "web", "icon-512.png"))
    draw(180).save(os.path.join(ROOT, "web", "icon-180.png"))
    draw(128).save(os.path.join(ROOT, "icon.png"))
    print("icons written")


if __name__ == "__main__":
    main()
