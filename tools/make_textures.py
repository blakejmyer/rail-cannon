"""Paints every texture in RailCannon and writes them to assets/tex.

    python3 tools/make_textures.py

All of them are small (128 or 256 px), tile, and are meant to be drawn with
smooth filtering and tinted by vertex colour, as a PS2-era game would.
The astronaut's skin is the kit's body atlas repainted as her suit.
"""
import math
import os

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "assets", "tex")
KIT_ATLAS = os.path.join(ROOT, "addons", "ps1_kit", "body", "base", "base.png")
rng = np.random.default_rng(7)


def fractal(n, beta=1.8, seed=0):
    """Tileable fractal noise, 0 to 1: white noise shaped as 1/f^beta."""
    r = np.random.default_rng(seed)
    f = np.fft.fft2(r.standard_normal((n, n)))
    fx = np.fft.fftfreq(n)[:, None]
    fy = np.fft.fftfreq(n)[None, :]
    k = np.sqrt(fx * fx + fy * fy)
    k[0, 0] = 1.0
    out = np.real(np.fft.ifft2(f / k ** beta))
    out -= out.min()
    return out / out.max()


def wrap_blur(a, r):
    """Gaussian blur that wraps round the edges, so the result still tiles."""
    n = a.shape[0]
    t = np.tile(a, (3, 3))
    im = Image.fromarray((np.clip(t, 0, 1) * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(r))
    return np.asarray(im, dtype=np.float32)[n:2 * n, n:2 * n] / 255.0


def save(name, rgb, alpha=None):
    a = np.clip(rgb, 0, 1)
    if alpha is not None:
        a = np.dstack([a, np.clip(alpha, 0, 1)])
    Image.fromarray((a * 255).astype(np.uint8)).save(os.path.join(OUT, name))


def ramp(v, stops):
    """Maps 0..1 through colour stops [(pos, (r, g, b)), ...]."""
    out = np.zeros(v.shape + (3,), dtype=np.float32)
    for i in range(len(stops) - 1):
        p0, c0 = stops[i]
        p1, c1 = stops[i + 1]
        m = (v >= p0) & (v <= p1)
        t = ((v - p0) / max(p1 - p0, 1e-6))[m][:, None]
        out[m] = np.array(c0) * (1 - t) + np.array(c1) * t
    return out


# --------------------------------------------------------------- surfaces

def rust(n=256):
    big = fractal(n, 2.2, 1)
    mid = fractal(n, 1.6, 2)
    fine = fractal(n, 0.9, 3)
    v = np.clip(big * 0.55 + mid * 0.35 + fine * 0.2 - 0.05, 0, 1)
    c = ramp(v, [(0.0, (0.16, 0.09, 0.05)), (0.35, (0.36, 0.19, 0.09)), (0.6, (0.55, 0.31, 0.14)),
                 (0.8, (0.62, 0.40, 0.20)), (1.0, (0.70, 0.52, 0.30))])
    # long dark runs where water has come down the metal
    drips = fractal(n, 1.4, 4)
    drips = wrap_blur(np.roll(drips, 3, axis=0) * 0.0 + drips, 0.6)
    col = np.zeros((n, n), dtype=np.float32)
    for x in rng.integers(0, n, 34):
        w = rng.integers(1, 4)
        y0 = rng.integers(0, n)
        length = rng.integers(40, 200)
        for k in range(length):
            col[(y0 + k) % n, (x + np.arange(w)) % n] += (1.0 - k / length) * rng.uniform(0.25, 0.6)
    col = wrap_blur(np.clip(col, 0, 1), 1.1)
    c *= (1.0 - 0.55 * col)[:, :, None]
    # flakes of the old dark paint still holding on
    paint = (fractal(n, 1.9, 5) > 0.66).astype(np.float32)
    paint = wrap_blur(paint, 0.8)
    c = c * (1 - paint[:, :, None] * 0.55) + np.array([0.13, 0.15, 0.12]) * paint[:, :, None] * 0.55
    # plate seams and a row of bolts
    for y in (0, n // 2):
        c[y:y + 2, :, :] *= 0.45
        c[y + 2:y + 3, :, :] *= 1.25
        for x in range(8, n, 32):
            yy, xx = np.ogrid[-3:4, -3:4]
            m = (xx * xx + yy * yy) <= 7
            sl = c[(y + 9 - 3):(y + 9 + 4), x - 3:x + 4]
            sl[m] *= 0.55
            c[y + 7, x - 1:x + 1] *= 2.2
    save("rust.png", c * (0.9 + 0.2 * fine[:, :, None]))


def concrete(n=256):
    big = fractal(n, 2.4, 11)
    fine = fractal(n, 0.7, 12)
    mid = fractal(n, 1.5, 13)
    v = 0.42 + (big - 0.5) * 0.3 + (mid - 0.5) * 0.18 + (fine - 0.5) * 0.14
    c = np.dstack([v * 1.02, v * 0.96, v * 0.86])
    # damp stains, darker and a little green
    stain = np.clip((fractal(n, 2.6, 14) - 0.5) * 3.0, 0, 1)
    c = c * (1 - stain[:, :, None] * 0.45) + np.array([0.10, 0.12, 0.08]) * stain[:, :, None] * 0.45
    # pour lines from the formwork, and pits
    for y in (0, 85, 170):
        c[y:y + 2] *= 0.6
        c[y + 2:y + 3] *= 1.12
    c[:, 0:2] *= 0.7
    pits = (fractal(n, 0.3, 15) > 0.93)
    c[pits] *= 0.55
    # streaks running down from the pour lines
    run = np.zeros((n, n), dtype=np.float32)
    for x in rng.integers(0, n, 26):
        y0 = int(rng.choice([2, 87, 172]))
        length = int(rng.integers(20, 80))
        for k in range(length):
            run[(y0 + k) % n, x % n] += (1 - k / length) * 0.5
    c *= (1 - wrap_blur(np.clip(run, 0, 1), 1.3) * 0.5)[:, :, None]
    save("concrete.png", c)


def plate(n=256):
    fine = fractal(n, 0.8, 21)
    big = fractal(n, 2.2, 22)
    v = 0.62 + (big - 0.5) * 0.16 + (fine - 0.5) * 0.12
    c = np.dstack([v, v, v]).astype(np.float32)
    im = Image.fromarray((np.clip(c, 0, 1) * 255).astype(np.uint8))
    d = ImageDraw.Draw(im)
    # panel lines: two by two panels, each with a dark groove and a lit edge
    for p in (0, n // 2):
        d.line([(p, 0), (p, n)], fill=(40, 40, 40), width=2)
        d.line([(0, p), (n, p)], fill=(40, 40, 40), width=2)
        d.line([(p + 2, 0), (p + 2, n)], fill=(205, 205, 205), width=1)
        d.line([(0, p + 2), (n, p + 2)], fill=(205, 205, 205), width=1)
    for px in (0, n // 2):
        for py in (0, n // 2):
            for dx, dy in ((10, 10), (n // 2 - 10, 10), (10, n // 2 - 10), (n // 2 - 10, n // 2 - 10)):
                x, y = px + dx, py + dy
                d.ellipse([x - 3, y - 3, x + 3, y + 3], fill=(70, 70, 70))
                d.ellipse([x - 2, y - 3, x + 1, y], fill=(200, 200, 200))
    # an access hatch and a vent grille, so big surfaces are not blank
    d.rectangle([150, 22, 228, 62], outline=(55, 55, 55), width=2)
    d.rectangle([152, 24, 228, 62], outline=(190, 190, 190), width=1)
    for y in range(160, 232, 9):
        d.rectangle([24, y, 100, y + 4], fill=(48, 48, 48))
        d.line([(24, y + 5), (100, y + 5)], fill=(195, 195, 195), width=1)
    c = np.asarray(im, dtype=np.float32) / 255.0
    # scratches and worn edges
    scr = np.zeros((n, n), dtype=np.float32)
    im2 = Image.fromarray(np.zeros((n, n), dtype=np.uint8))
    d2 = ImageDraw.Draw(im2)
    for _ in range(70):
        x, y = rng.integers(0, n, 2)
        a = rng.uniform(0, math.pi)
        length = rng.uniform(6, 40)
        d2.line([(x, y), (x + math.cos(a) * length, y + math.sin(a) * length)], fill=int(rng.integers(90, 255)), width=1)
    scr = np.asarray(im2, dtype=np.float32) / 255.0
    c = c + scr[:, :, None] * 0.22
    grime = np.clip((fractal(n, 2.4, 23) - 0.45) * 2.4, 0, 1)
    c *= (1 - grime * 0.4)[:, :, None]
    save("plate.png", c)


def suit(n=128):
    fine = fractal(n, 0.6, 31)
    big = fractal(n, 2.3, 32)
    v = 0.82 + (big - 0.5) * 0.14 + (fine - 0.5) * 0.08
    c = np.dstack([v, v, v]).astype(np.float32)
    # quilted seams and scuffs
    for p in range(0, n, 32):
        c[p:p + 1, :] *= 0.62
        c[p + 1:p + 2, :] *= 1.1
    c[:, 0:1] *= 0.62
    c[:, n // 2:n // 2 + 1] *= 0.7
    scuff = np.clip((fractal(n, 1.7, 33) - 0.62) * 5.0, 0, 1)
    c *= (1 - scuff * 0.17)[:, :, None]
    save("suit.png", c)


def noise(n=128):
    v = fractal(n, 1.7, 41)
    save("noise.png", np.dstack([v, fractal(n, 1.2, 42), fractal(n, 2.4, 43)]))


# ------------------------------------------------------------------ effects

def fx(cell=64, cells=4):
    n = cell * cells
    rgb = np.zeros((n, n, 3), dtype=np.float32)
    alpha = np.zeros((n, n), dtype=np.float32)
    y, x = np.mgrid[0:cell, 0:cell].astype(np.float32)
    u = (x + 0.5) / cell * 2 - 1
    v = (y + 0.5) / cell * 2 - 1
    r = np.sqrt(u * u + v * v)
    ang = np.arctan2(v, u)
    edge = np.clip((1.0 - r) * 6.0, 0, 1)          # everything dies before the cell's border

    def put(i, shape, shade=None):
        cx, cy = (i % cells) * cell, (i // cells) * cell
        s = np.clip(shape, 0, 1) * edge
        col = np.ones((cell, cell), dtype=np.float32) if shade is None else np.clip(shade, 0, 1)
        rgb[cy:cy + cell, cx:cx + cell] = (col * (s if shade is None else 1.0))[:, :, None]
        alpha[cy:cy + cell, cx:cx + cell] = s

    def blob(seed, soft=1.6):
        w = fractal(cell, 1.9, seed)
        return np.clip((1.0 - r * 1.15) * soft + (w - 0.5) * 1.3, 0, 1)

    put(0, np.exp(-r * r * 5.0))                                               # soft glow
    put(1, np.exp(-r * r * 26.0) + 0.6 * np.exp(-np.abs(u) * 14) * np.exp(-np.abs(v) * 3)
        + 0.6 * np.exp(-np.abs(v) * 14) * np.exp(-np.abs(u) * 3))              # spark with a cross flare
    b = blob(51)
    put(2, b, 0.55 + 0.45 * (1 - (v + 1) * 0.5) * b)                           # smoke puff
    b = blob(52, 1.3)
    put(3, b, 0.6 + 0.4 * fractal(cell, 1.5, 53))                              # steam puff
    put(4, np.exp(-((r - 0.78) ** 2) * 160.0) * (0.75 + 0.25 * np.sin(ang * 3 + 1)))   # ripple ring
    w = fractal(cell, 1.6, 54)
    put(5, np.exp(-r * r * 3.2) * (0.6 + 0.8 * w) - 0.08)                      # scorch
    put(6, np.exp(-np.abs(v) * 16.0) * np.clip(1.0 - np.abs(u), 0, 1) ** 0.6)  # streak
    rays = (0.5 + 0.5 * np.cos(ang * 6.0)) ** 6 + (0.5 + 0.5 * np.cos(ang * 10.0 + 0.7)) ** 10 * 0.6
    put(7, np.exp(-r * r * 9.0) * 1.4 + rays * np.exp(-r * 3.2) * 0.9)         # muzzle flare
    w = fractal(cell, 2.0, 55)
    wisp = np.exp(-((u - (w - 0.5) * 0.9) ** 2) * 9.0) * np.clip(1 - np.abs(v), 0, 1)
    put(8, wisp * 0.9, 0.75 + 0.25 * w)                                        # steam wisp
    put(9, np.clip(1 - np.abs(u), 0, 1) ** 1.5 * np.clip((1 - v) * 0.5, 0, 1) ** 0.8)   # light shaft
    drops = np.zeros((cell, cell), dtype=np.float32)
    for _ in range(16):
        a = rng.uniform(0, math.tau)
        d = rng.uniform(0.15, 0.8)
        drops += np.exp(-(((u - math.cos(a) * d) ** 2) + ((v - math.sin(a) * d) ** 2)) * rng.uniform(120, 400))
    put(10, drops)                                                             # splash drops
    shard = np.clip(1.0 - (np.abs(u * 1.3 + v * 0.5) + np.abs(v * 1.6 - u * 0.4)), 0, 1) * 3.0
    put(11, shard, 0.6 + 0.4 * fractal(cell, 1.0, 56))                         # debris chip
    put(12, np.exp(-((r - 0.6) ** 2) * 60.0) * 0.6 + np.exp(-r * r * 12.0))    # halo
    put(13, np.exp(-r * r * 1.6) * (0.35 + 0.65 * fractal(cell, 1.3, 57)))     # wide haze
    arc = np.exp(-((r - 0.7) ** 2) * 220.0) * np.clip(np.cos(ang - 1.57) * 2.0, 0, 1)
    put(14, arc)                                                               # arc
    put(15, np.clip((1 - np.maximum(np.abs(u), np.abs(v))) * 8.0, 0, 1))       # solid square
    save("fx.png", rgb, alpha)


# ---------------------------------------------------------------- astronaut

RECTS = {
    "face": (0, 0, 96, 64), "haircap": (96, 0, 64, 32), "lock": (160, 0, 32, 64), "black": (192, 0, 32, 32),
    "skin": (224, 0, 32, 32), "strap": (192, 32, 32, 32), "pack": (224, 32, 32, 32), "collar": (96, 32, 64, 32),
    "torso": (0, 64, 64, 64), "jacket": (64, 64, 128, 64), "belt": (192, 64, 64, 16), "holster": (192, 80, 32, 48),
    "sole": (224, 80, 32, 48), "sleeve": (0, 128, 64, 48), "glove": (64, 128, 64, 48), "boot": (128, 128, 64, 48),
    "pants": (0, 176, 96, 80), "hips": (96, 176, 96, 48),
}


def astronaut():
    """The kit's body atlas, repainted: her own face kept and made tired, brown
    hair, and the clothes turned into the suit's dark under-layer (the armour
    over it is separate geometry)."""
    src = np.asarray(Image.open(KIT_ATLAS).convert("RGB"), dtype=np.float32) / 255.0
    out = src.copy()

    def fill(name, colour, keep=0.35):
        x, y, w, h = RECTS[name]
        part = src[y:y + h, x:x + w]
        lum = part.mean(axis=2, keepdims=True)
        lum = lum / max(float(lum.mean()), 1e-4)
        out[y:y + h, x:x + w] = np.array(colour) * (1 - keep + keep * lum)

    under = (0.17, 0.15, 0.13)
    for name in ("torso", "jacket", "sleeve", "pants", "hips", "collar", "pack", "holster"):
        fill(name, under, 0.5)
    for name in ("belt", "strap", "black", "sole"):
        fill(name, (0.09, 0.08, 0.08), 0.4)
    fill("glove", (0.80, 0.36, 0.10), 0.45)
    fill("boot", (0.20, 0.17, 0.14), 0.5)
    for name in ("haircap", "lock"):
        fill(name, (0.30, 0.18, 0.10), 0.8)
    # the face: keep the kit's painting, recolour its hair brown, shadow the eyes
    x, y, w, h = RECTS["face"]
    face = out[y:y + h, x:x + w].copy()
    lum = face.mean(axis=2)
    dark = (lum < 0.3) & (face[:, :, 0] < 0.4)
    hair = np.array([0.30, 0.18, 0.10])
    face[dark] = hair * (0.55 + 1.6 * lum[dark][:, None])
    yy, xx = np.mgrid[0:h, 0:w]
    for ex in (w * 0.38, w * 0.62):
        m = np.exp(-(((xx - ex) / 7.5) ** 2 + ((yy - h * 0.60) / 4.0) ** 2))
        skin_only = (~dark).astype(np.float32)
        face *= (1 - 0.13 * m * skin_only)[:, :, None]
    out[y:y + h, x:x + w] = face
    save("astronaut.png", out)


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    rust()
    concrete()
    plate()
    suit()
    noise()
    fx()
    astronaut()
    print("wrote", sorted(os.listdir(OUT)))
