#!/usr/bin/env python3
"""Makes every sound in RailCannon from arithmetic: no recordings.

    python3 tools/audio/make_sounds.py        writes assets/sfx/*.wav

Each sound is built from oscillators, filtered noise and decaying partials,
then given the echo of a large flooded hall (the reverb is baked in, because
the browser plays these as plain samples with no effects). Nothing loops:
see halves() for how the steady sounds are kept going.
"""
import os
import wave
import numpy as np

SR = 32000
OUT = os.path.join(os.path.dirname(__file__), '..', '..', 'assets', 'sfx')
rng = np.random.default_rng(7)


# ---------------------------------------------------------------- pieces

def tt(sec):
    return np.arange(int(round(sec * SR))) / SR


def noise(sec):
    return rng.uniform(-1.0, 1.0, int(round(sec * SR)))


def filt(x, lo=None, hi=None, order=2):
    """Zero-phase band filter done on the spectrum. lo and hi in Hz."""
    n = len(x)
    f = np.fft.rfftfreq(n, 1.0 / SR)
    h = np.ones_like(f)
    if hi is not None:
        h *= 1.0 / np.sqrt(1.0 + (f / hi) ** (2 * order))
    if lo is not None:
        h *= 1.0 - 1.0 / np.sqrt(1.0 + (f / lo) ** (2 * order))
    return np.fft.irfft(np.fft.rfft(x) * h, n)


def sweep(f0, f1, sec, curve=1.0):
    """Phase of a tone gliding from f0 to f1. curve > 1 falls fast then slow."""
    t = tt(sec) / sec
    k = t ** (1.0 / curve) if curve >= 1.0 else 1.0 - (1.0 - t) ** curve
    f = f0 * (f1 / f0) ** k
    return 2 * np.pi * np.cumsum(f) / SR


def saw(ph):
    return 2.0 * ((ph / (2 * np.pi)) % 1.0) - 1.0


def square(ph, duty=0.5):
    return np.where((ph / (2 * np.pi)) % 1.0 < duty, 1.0, -1.0)


def ad(sec, attack, decay, hold=0.0):
    """Attack, optional hold, then an exponential decay with time constant decay."""
    t = tt(sec)
    e = np.minimum(t / max(attack, 1e-5), 1.0)
    e *= np.exp(-np.maximum(t - attack - hold, 0.0) / decay)
    return e


def fade(x, a=0.003, b=0.01):
    n = len(x)
    na, nb = int(a * SR), int(b * SR)
    y = x.copy()
    if na > 0:
        y[:na] *= np.linspace(0, 1, na)
    if nb > 0:
        y[n - nb:] *= np.linspace(1, 0, nb)
    return y


def partials(sec, freqs, decays, amps=None):
    """A struck piece of metal: tones that do not line up, each dying away."""
    t = tt(sec)
    y = np.zeros_like(t)
    for i, f in enumerate(freqs):
        a = 1.0 if amps is None else amps[i]
        y += a * np.sin(2 * np.pi * f * t + rng.uniform(0, 6.28)) * np.exp(-t / decays[i % len(decays)])
    return y


def grains(sec, count, lo, length=0.004, seed_amp=1.0, bias=1.0):
    """Sparks and droplets: short clicks of bright noise scattered in time."""
    y = np.zeros(int(sec * SR))
    for _ in range(count):
        at = int((rng.uniform(0, 1) ** bias) * (len(y) - length * SR - 1))
        g = noise(length) * np.exp(-tt(length) / (length * 0.3))
        y[at:at + len(g)] += g * rng.uniform(0.3, 1.0) * seed_amp
    return filt(y, lo=lo)


def mix(*parts):
    n = max(len(p) for p in parts)
    y = np.zeros(n)
    for p in parts:
        y[:len(p)] += p
    return y


def at(x, sec):
    return np.concatenate([np.zeros(int(sec * SR)), x])


def drive(x, amount):
    return np.tanh(x * amount) / np.tanh(amount)


_ir_cache = {}


def hall(rt):
    """The echo of the hall: noise dying over rt seconds, duller as it goes."""
    if rt in _ir_cache:
        return _ir_cache[rt]
    r = np.random.default_rng(11)
    n = int(rt * 1.3 * SR)
    t = np.arange(n) / SR
    ir = r.normal(0, 1, n) * np.exp(-6.9 * t / rt)
    ir = filt(ir, lo=180, hi=3800, order=1)
    # a few early slaps off the nearest walls, then the wash
    pre = int(0.021 * SR)
    ir = np.concatenate([np.zeros(pre), ir])
    for d, a in [(0.013, 0.5), (0.029, 0.4), (0.047, 0.3)]:
        ir[int(d * SR)] += a * 12.0
    ir /= np.sqrt(np.sum(ir ** 2))
    _ir_cache[rt] = ir
    return ir


def reverb(x, wet=0.3, rt=2.2, tail=None):
    ir = hall(rt)
    tail = rt * 0.8 if tail is None else tail
    n = len(x) + int(tail * SR)
    m = n + len(ir)
    w = np.fft.irfft(np.fft.rfft(x, m) * np.fft.rfft(ir, m), m)[:n]
    y = np.zeros(n)
    y[:len(x)] = x
    y = y + wet * w
    return fade(y, 0.0, min(0.25, tail * 0.5))


def reverb_loop(x, wet=0.3, rt=2.2):
    """Reverb that wraps round the end of a loop, so the loop has no seam."""
    ir = hall(rt)
    n = len(x)
    reps = int(np.ceil(len(ir) / n)) + 1
    w = np.zeros(n)
    full = np.convolve(x, ir) if n * len(ir) < 4e9 and n < 20000 else None
    if full is None:
        m = n * reps + len(ir)
        full = np.fft.irfft(np.fft.rfft(x, m) * np.fft.rfft(ir, m), m)[:n + len(ir)]
    for k in range(0, len(full), n):
        seg = full[k:k + n]
        w[:len(seg)] += seg
    return x + wet * w


def seamless(x, cross=0.25):
    """Makes noise repeat without a click by folding its tail into its head."""
    n = int(cross * SR)
    body = x[:len(x) - n].copy()
    k = np.linspace(0, 1, n)
    body[:n] = body[:n] * np.sqrt(k) + x[len(x) - n:] * np.sqrt(1 - k)
    return body


def halves(x):
    """Shapes a steady sound to be kept going by overlapping copies of itself.

    The browser restarts a looping sample a few milliseconds late, which
    would tick once a loop. So nothing here loops. A steady sound swells from
    nothing and back, and the game starts a fresh copy every half length:
    while one copy fades the next rises, and the level holds.
    """
    return x * np.sin(np.pi * np.arange(len(x)) / len(x))


def save(name, x, peak=0.9):
    x = x - np.mean(x)
    m = np.max(np.abs(x))
    if m > 0:
        x = x * (peak / m)
    data = (np.clip(x, -1, 1) * 32767).astype('<i2')
    with wave.open(os.path.join(OUT, name + '.wav'), 'wb') as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(data.tobytes())
    rms = np.sqrt(np.mean(x ** 2))
    print('%-14s %5.2f s  rms %.3f' % (name, len(x) / SR, rms))


# ----------------------------------------------------------------- loops

def make_loops():
    # the hall itself: a low throb, moving air, drips far off, old metal settling
    sec = 8.0
    t = tt(sec)
    low = np.sin(2 * np.pi * 55.0 * t) * 0.5 + np.sin(2 * np.pi * 55.25 * t) * 0.5 + 0.3 * np.sin(2 * np.pi * 82.5 * t)
    low += 0.25 * np.sin(2 * np.pi * 110.5 * t) * (0.5 + 0.5 * np.sin(2 * np.pi * t / 8.0))
    rumble = seamless(filt(noise(sec + 0.5), hi=120, order=2), 0.5) * (1.0 + 0.4 * np.sin(2 * np.pi * t / 4.0)) * 3.0
    air = seamless(filt(noise(sec + 0.5), lo=300, hi=1400, order=1), 0.5) * (0.6 + 0.4 * np.sin(2 * np.pi * t / 8.0 + 1.0)) * 0.22
    drips = np.zeros_like(t)
    for when, f in [(0.9, 2300), (2.75, 1850), (3.1, 2600), (5.4, 2050), (6.8, 2450)]:
        d = np.sin(sweep(f, f * 1.25, 0.09)) * ad(0.09, 0.002, 0.02) * 0.1
        i = int(when * SR)
        drips[i:i + len(d)] += d
    groan = np.sin(sweep(92, 71, 1.6) + 2.0 * np.sin(2 * np.pi * 7.0 * tt(1.6))) * ad(1.6, 0.5, 0.5, 0.2) * 0.3
    g = np.zeros_like(t)
    g[int(4.2 * SR):int(4.2 * SR) + len(groan)] += filt(groan, hi=500)
    dry = low * 0.5 + rumble + air + drips + g
    save('drone', halves(reverb_loop(dry, 0.5, 3.0)), 0.55)

    # the charge, three layers that come in one above the other. Each is one
    # long steady note, longer than any charge can last; the game bends its
    # pitch and loudness as the charge builds
    sec = 6.0
    t = tt(sec)
    hum = sum(np.sin(2 * np.pi * 60.0 * k * t + k) / k for k in range(1, 10))
    hum *= 1.0 + 0.25 * np.sin(2 * np.pi * 8.0 * t)
    save('charge_lo', fade(filt(hum, lo=40, hi=900), 0.006, 0.08), 0.8)
    vib = 0.006 * np.sin(2 * np.pi * 6.0 * t)
    whine = np.sin(2 * np.pi * 520.0 * t + 520 * vib * 6) + 0.5 * np.sin(2 * np.pi * 1040.0 * t + 1040 * vib * 6)
    whine += 0.3 * np.sin(2 * np.pi * 1562.5 * t)
    fizz = filt(noise(sec), lo=3000, hi=6500) * (0.5 + 0.5 * square(2 * np.pi * 30.0 * t)) * 0.5
    save('charge_mid', fade(whine + fizz, 0.006, 0.08), 0.8)
    sec = 5.0
    t = tt(sec)
    high = np.sin(2 * np.pi * 1760.0 * t) + 0.6 * np.sin(2 * np.pi * 2637.0 * t) + 0.3 * saw(2 * np.pi * 880.0 * t)
    high *= 0.55 + 0.45 * np.sin(2 * np.pi * 16.0 * t)
    air2 = filt(noise(sec), lo=5000, hi=9000) * 0.6
    save('charge_hi', fade(filt(high, hi=7000) + air2, 0.006, 0.08), 0.8)

    # steam leaving the vents
    sec = 2.0
    hiss = seamless(filt(noise(sec + 0.3), lo=900, hi=7500, order=1), 0.3)
    body = seamless(filt(noise(sec + 0.3), lo=120, hi=420), 0.3) * 1.6
    t = tt(sec)
    save('vent', halves((hiss + body) * (1.0 + 0.12 * np.sin(2 * np.pi * 9.0 * t))), 0.8)

    # the overheat alarm: two harsh beeps a second
    sec = 0.8
    t = tt(sec)
    beep = square(2 * np.pi * 880.0 * t, 0.35) * 0.6 + square(2 * np.pi * 1320.0 * t, 0.5) * 0.4
    gate = ((t % 0.4) < 0.17).astype(float)
    gate = np.convolve(gate, np.ones(64) / 64, mode='same')
    save('alarm', reverb_loop(filt(beep * gate, hi=4200), 0.2, 1.2), 0.7)

    # the beam while it is held on a target: longer than the longest beam
    sec = 1.7
    t = tt(sec)
    buzz = saw(2 * np.pi * 110.0 * t) + 0.6 * saw(2 * np.pi * 165.0 * t) + 0.5 * square(2 * np.pi * 55.0 * t)
    buzz = buzz * (0.7 + 0.3 * np.sin(2 * np.pi * 1480.0 * t))
    crackle = filt(noise(sec), lo=2200, hi=8500) * (0.6 + 0.4 * np.sin(2 * np.pi * 47.0 * t))
    save('beam', fade(drive(filt(buzz, lo=60, hi=5200) * 0.6 + crackle * 0.7, 2.0), 0.004, 0.08), 0.8)

    # her suit and the cannon mount turning
    sec = 1.0
    t = tt(sec)
    whirr = square(2 * np.pi * 180.0 * t + 1.5 * np.sin(2 * np.pi * 37.0 * t), 0.3)
    grit = seamless(filt(noise(sec + 0.2), lo=1500, hi=4500), 0.2) * 0.25
    save('servo', halves(filt(whirr, lo=300, hi=2600) + grit), 0.6)


# -------------------------------------------------------------- the cannon

def make_cannon():
    # each stage of charge locks in with a clunk, higher each time
    for i, k in enumerate([1.0, 1.19, 1.5]):
        clack = filt(noise(0.012), lo=1500) * ad(0.012, 0.0005, 0.003)
        ring = partials(0.3, [310 * k, 730 * k, 1190 * k, 1870 * k, 2950 * k], [0.09, 0.07, 0.05, 0.035, 0.02], [1, 0.8, 0.6, 0.45, 0.3])
        thump = np.sin(sweep(120, 70, 0.08)) * ad(0.08, 0.002, 0.03)
        blip = np.sin(sweep(420 * k, 880 * k, 0.09)) * ad(0.09, 0.005, 0.03, 0.03) * 0.5
        dry = mix(clack * 1.2, ring * 0.5, thump * 1.0, at(blip, 0.015))
        save('clunk%d' % (i + 1), reverb(dry, 0.18, 1.2, 0.5), 0.85)

    # stage 1, the pulse: a quick zap with a kick under it
    zap = (np.sin(sweep(2600, 190, 0.14, 2.2)) + 0.5 * saw(sweep(1300, 95, 0.14, 2.2))) * ad(0.14, 0.001, 0.045)
    kick = np.sin(sweep(150, 48, 0.2)) * ad(0.2, 0.002, 0.06)
    crack = filt(noise(0.02), lo=1800) * ad(0.02, 0.0003, 0.004)
    save('fire1', reverb(mix(zap * 0.7, kick * 1.0, crack * 0.9), 0.22, 1.6, 0.9), 0.9)

    # stage 2, the lance: a crack, a falling scream and a sizzle after
    scream = (saw(sweep(3400, 130, 0.3, 2.0)) * 0.6 + np.sin(sweep(1700, 65, 0.3, 2.0))) * ad(0.3, 0.001, 0.11)
    body = drive(np.sin(sweep(105, 40, 0.4)) * ad(0.4, 0.002, 0.13) * 1.6, 1.8)
    crack = filt(noise(0.03), lo=1500) * ad(0.03, 0.0003, 0.007)
    sizzle = filt(noise(0.7), lo=3200, hi=9500) * ad(0.7, 0.01, 0.2) * 0.35
    save('fire2', reverb(mix(filt(scream, hi=7000) * 0.7, body, crack * 1.2, at(sizzle, 0.05)), 0.32, 2.2, 1.5), 0.95)

    # stage 3, the rail: a second of tearing roar on top of a great thump
    sec = 1.25
    thump = drive(np.sin(sweep(78, 27, 0.8)) * ad(0.8, 0.002, 0.28) * 2.5, 2.5)
    crack = noise(0.045) * ad(0.045, 0.0003, 0.011)
    tear = saw(sweep(1900, 58, sec, 1.6)) * (0.6 + 0.4 * np.sin(sweep(900, 140, sec))) * ad(sec, 0.002, 0.5, 0.5)
    roar = filt(noise(sec), lo=160, hi=3400, order=1) * ad(sec, 0.004, 0.22, 0.95)
    hissy = filt(noise(sec), lo=3500, hi=10000) * ad(sec, 0.004, 0.2, 0.95) * 0.5
    growl = square(sweep(44, 36, sec), 0.3) * ad(sec, 0.01, 0.25, 0.95) * 0.5
    dry = mix(thump * 1.1, crack * 1.5, filt(tear, hi=6000) * 0.55, roar * 0.9, hissy, filt(growl, hi=900))
    save('fire3', reverb(drive(dry, 1.6), 0.45, 3.0, 2.6), 0.98)

    # let go too soon, or called off
    puff = filt(noise(0.25), lo=900, hi=4200) * ad(0.25, 0.004, 0.06) * 0.6
    sag = np.sin(sweep(900, 180, 0.22)) * ad(0.22, 0.003, 0.07) * 0.5
    save('fizzle', reverb(mix(puff, sag), 0.15, 1.2, 0.4), 0.6)
    down = filt(saw(sweep(720, 70, 0.4, 0.7)), hi=2200) * ad(0.4, 0.004, 0.2, 0.1)
    puff2 = filt(noise(0.3), lo=1200, hi=6000) * ad(0.3, 0.01, 0.09) * 0.5
    save('cancel', reverb(mix(down * 0.7, at(puff2, 0.12)), 0.18, 1.4, 0.6), 0.7)

    # hot metal ticking as it cools
    tick = partials(0.09, [2140, 3420, 5310, 7150], [0.022, 0.016, 0.01, 0.006], [1, 0.7, 0.5, 0.3]) * ad(0.09, 0.0003, 0.05)
    click = filt(noise(0.004), lo=2500) * 0.8
    save('tick', reverb(mix(tick, click), 0.12, 1.0, 0.12), 0.6)

    # the warning before an overcharged rail fires itself
    t = tt(0.48)
    beeps = square(2 * np.pi * 1568.0 * t, 0.4) * ((t % 0.16) < 0.085)
    save('warn', reverb(filt(beeps, hi=5000) * 0.8, 0.12, 1.0, 0.3), 0.75)

    # the bright band opens: two notes going up
    a = np.sin(2 * np.pi * 1318.5 * tt(0.2)) * ad(0.2, 0.002, 0.07)
    b = (np.sin(2 * np.pi * 1975.5 * tt(0.35)) + 0.3 * np.sin(2 * np.pi * 3951 * tt(0.35))) * ad(0.35, 0.002, 0.11)
    save('vent_band', reverb(mix(a, at(b, 0.085)), 0.2, 1.4, 0.6), 0.7)
    # tapped inside it: a blast of steam, a deep whoomp and a clear chord over the top
    blast = filt(noise(1.0), lo=420, hi=9000, order=1) * ad(1.0, 0.006, 0.26, 0.05)
    whoomp = drive(np.sin(sweep(125, 46, 0.5)) * ad(0.5, 0.004, 0.16) * 1.6, 1.5)
    chord = sum(np.sin(2 * np.pi * f * tt(0.9)) for f in (1975.5, 2637.0, 3951.0)) * ad(0.9, 0.003, 0.25) * 0.28
    save('vent_perfect', reverb(mix(blast * 0.9, whoomp, at(chord, 0.02)), 0.38, 2.4, 1.6), 0.95)
    # tapped outside it: a dull refusal
    buzz = filt(square(2 * np.pi * 110.0 * tt(0.22), 0.5), hi=950) * ad(0.22, 0.003, 0.3, 0.2)
    clank = partials(0.2, [260, 610, 990], [0.05, 0.04, 0.03]) * 0.5
    save('vent_miss', reverb(mix(buzz * 0.8, clank), 0.15, 1.2, 0.4), 0.75)
    # vented all the way: the valves shut
    hiss = filt(noise(0.35), lo=2000, hi=8000) * ad(0.35, 0.002, 0.1) * 0.5
    latch = partials(0.15, [520, 1250, 2100], [0.03, 0.025, 0.02]) * 0.8
    save('vent_done', reverb(mix(hiss, at(latch, 0.16)), 0.15, 1.2, 0.4), 0.6)

    # overheated: a bang, a falling tone and a long sizzle
    bang = mix(noise(0.05) * ad(0.05, 0.0003, 0.012) * 1.3, np.sin(sweep(170, 55, 0.3)) * ad(0.3, 0.002, 0.09) * 1.2)
    fall = filt(square(sweep(640, 140, 0.6, 0.8), 0.4), hi=2600) * ad(0.6, 0.003, 0.25, 0.2) * 0.45
    siz = filt(noise(1.1), lo=4200, hi=10500) * ad(1.1, 0.02, 0.35) * 0.4
    save('overheat', reverb(mix(bang, fall, siz), 0.3, 2.0, 1.2), 0.95)
    # cool enough to use again
    r1 = np.sin(2 * np.pi * 659.3 * tt(0.09)) * ad(0.09, 0.003, 0.04, 0.03)
    r2 = np.sin(2 * np.pi * 987.8 * tt(0.16)) * ad(0.16, 0.003, 0.06, 0.03)
    save('overheat_end', reverb(mix(r1, at(r2, 0.09)), 0.18, 1.2, 0.5), 0.6)

    # the beam on a wall, and on the water
    sear = filt(noise(0.4), lo=2800) * ad(0.4, 0.001, 0.07)
    thock = np.sin(sweep(210, 80, 0.12)) * ad(0.12, 0.001, 0.035)
    chips = grains(0.5, 14, 2500, 0.005, 0.5, 1.6)
    save('impact', reverb(mix(sear * 0.8, thock, chips), 0.3, 1.8, 0.6), 0.8)
    hiss = filt(noise(0.8), lo=1800, hi=9000, order=1) * ad(0.8, 0.03, 0.22)
    save('steam', reverb(hiss, 0.25, 1.8, 0.8), 0.6)


# -------------------------------------------------------------- astronaut

def make_astronaut():
    # two footsteps in ankle-deep water: a thud, a slosh, drops falling back
    for i, k in enumerate([1.0, 0.9]):
        thud = np.sin(sweep(110 * k, 58 * k, 0.12)) * ad(0.12, 0.003, 0.04)
        plunge = filt(noise(0.3), lo=180, hi=950 * k, order=1) * ad(0.3, 0.008, 0.09)
        slosh = filt(noise(0.4), lo=600 * k, hi=4800, order=1) * ad(0.4, 0.02, 0.12)
        drops = grains(0.42, 9, 1800, 0.006, 0.35, 0.7)
        clank = partials(0.12, [880 * k, 1430 * k], [0.03, 0.02]) * 0.1
        save('step%d' % (i + 1), reverb(mix(thud * 0.8, plunge * 1.3, slosh * 0.8, at(drops, 0.08), clank), 0.22, 1.4, 0.3), 0.8)
    # the thruster dash, and the cough when it has no heat to burn
    jet = filt(noise(0.7), lo=280, hi=5200, order=1) * ad(0.7, 0.008, 0.17, 0.08)
    tone = filt(saw(sweep(330, 85, 0.6)), hi=1800) * ad(0.6, 0.006, 0.16, 0.05) * 0.5
    rush = filt(noise(0.7), lo=900, hi=6000) * ad(0.7, 0.12, 0.2) * 0.3
    save('dash', reverb(mix(jet, tone, rush), 0.28, 2.0, 1.0), 0.9)
    c1 = filt(noise(0.05), hi=1500) * ad(0.05, 0.002, 0.012)
    save('dash_cough', reverb(mix(c1, at(c1 * 0.7, 0.09)), 0.15, 1.2, 0.4), 0.6)
    # struck: the suit takes it, glass creaks, an alarm chirps
    hit = mix(np.sin(sweep(160, 55, 0.2)) * ad(0.2, 0.001, 0.06) * 1.3, filt(noise(0.06), hi=2500) * ad(0.06, 0.0005, 0.015))
    crackle = grains(0.3, 16, 3500, 0.003, 0.6, 2.0)
    chirp = square(2 * np.pi * 1245.0 * tt(0.07), 0.5) * ad(0.07, 0.002, 0.2, 0.05) * 0.3
    save('hurt', reverb(mix(hit, crackle, at(filt(chirp, hi=4500), 0.1)), 0.25, 1.8, 0.8), 0.9)
    # down: everything winds to a stop
    wind = filt(saw(sweep(310, 38, 1.4, 0.6)), hi=1500) * ad(1.4, 0.01, 0.6, 0.5)
    tone = np.sin(2 * np.pi * 440.0 * tt(1.5)) * ad(1.5, 0.01, 0.5, 0.6) * 0.25
    static = filt(noise(1.2), lo=2500, hi=7000) * ad(1.2, 0.3, 0.3) * 0.12
    save('dead', reverb(mix(wind * 0.8, tone, static), 0.4, 2.8, 2.0), 0.85)
    # the world slows: a breath drawn down
    t = tt(0.9)
    whoosh = filt(noise(0.9), lo=200, hi=2600, order=1) * np.sin(np.pi * t / 0.9) ** 2
    drop = np.sin(sweep(420, 95, 0.9, 0.8)) * ad(0.9, 0.05, 0.4, 0.2) * 0.6
    save('reflex', reverb(mix(whoosh, drop), 0.3, 2.0, 1.0), 0.75)
    save('swap', reverb(filt(noise(0.012), lo=900, hi=5000) * ad(0.012, 0.0005, 0.004), 0.08, 1.0, 0.2), 0.4)


# ------------------------------------------------------------------ robots

def make_robots():
    # a heavy foot coming down in the water
    thud = drive(np.sin(sweep(66, 33, 0.28)) * ad(0.28, 0.003, 0.09) * 1.8, 1.6)
    clang = partials(0.4, [220, 517, 843, 1310, 2080], [0.12, 0.09, 0.06, 0.04, 0.025], [1, 0.8, 0.5, 0.35, 0.2]) * 0.35
    slosh = filt(noise(0.45), lo=450, hi=4200, order=1) * ad(0.45, 0.015, 0.11) * 0.5
    servo = filt(saw(sweep(160, 240, 0.22)), lo=200, hi=1800) * ad(0.22, 0.03, 0.2, 0.12) * 0.18
    # the thud lands on the first sample, so it meets the ripple on screen; the leg's motor follows
    save('robot_step', reverb(mix(thud, clang, slosh, at(servo, 0.3)), 0.33, 1.8, 0.6), 0.9)
    # the wind-up: a motor straining upward, a ratchet quickening, a harsh rising note
    sec = 1.15
    t = tt(sec)
    strain = filt(saw(sweep(115, 540, sec, 0.7) + 1.2 * np.sin(2 * np.pi * 31.0 * t)), lo=90, hi=3000) * (0.3 + 0.7 * t / sec)
    clicks = np.zeros_like(t)
    when = 0.05
    gap = 0.16
    while when < sec - 0.05:
        c = partials(0.03, [1900, 3100], [0.006, 0.004]) + filt(noise(0.03), lo=2000) * ad(0.03, 0.0003, 0.003)
        i = int(when * SR)
        clicks[i:i + len(c)] += c[:len(clicks) - i]
        when += gap
        gap = max(gap * 0.86, 0.035)
    cry = filt(square(sweep(690, 1480, 0.42, 0.8), 0.35), hi=4500) * ad(0.42, 0.05, 0.5, 0.3) * 0.5
    save('robot_windup', reverb(mix(strain * 0.6, clicks * 0.6, at(cry, sec - 0.44)), 0.25, 2.0, 0.6), 0.9)
    # the slam
    boom = drive(np.sin(sweep(60, 24, 0.6)) * ad(0.6, 0.002, 0.2) * 2.5, 2.2)
    crash = filt(noise(0.7), hi=3200, order=1) * ad(0.7, 0.002, 0.16)
    clang = partials(0.6, [170, 395, 640, 1020, 1630], [0.2, 0.15, 0.1, 0.07, 0.04]) * 0.4
    spray = filt(noise(0.9), lo=900, hi=6500, order=1) * ad(0.9, 0.05, 0.25) * 0.35
    save('robot_slam', reverb(mix(boom * 1.1, crash * 0.9, clang, at(spray, 0.04)), 0.42, 2.8, 2.0), 0.98)
    # armless, it lowers its head and runs
    sec = 1.0
    roar = filt(saw(sweep(64, 150, sec, 0.8)) + 0.6 * square(sweep(32, 75, sec, 0.8), 0.3), lo=50, hi=2400)
    roar *= ad(sec, 0.08, 0.5, 0.6) * (1.0 + 0.3 * np.sin(2 * np.pi * 23.0 * tt(sec)))
    grit = filt(noise(sec), lo=500, hi=3500) * ad(sec, 0.1, 0.4, 0.5) * 0.3
    save('robot_ram', reverb(drive(mix(roar, grit), 1.8), 0.3, 2.2, 1.0), 0.9)
    # the beam biting into armour
    clang = partials(0.4, [430, 1012, 1660, 2530, 3900], [0.11, 0.08, 0.06, 0.04, 0.02], [1, 0.9, 0.7, 0.5, 0.3])
    spit = filt(noise(0.08), lo=3800) * ad(0.08, 0.0005, 0.02) * 0.9
    sparks = grains(0.3, 12, 4000, 0.003, 0.5, 2.0)
    save('robot_hit', reverb(mix(clang * 0.6, spit, sparks), 0.25, 1.6, 0.5), 0.85)
    # a limb coming away: a shriek of metal, a clang, sparks
    sec = 0.38
    shriek = np.sin(sweep(1150, 420, sec) + 9.0 * filt(noise(sec), hi=260)) * ad(sec, 0.004, 0.12, 0.12)
    clang = partials(0.6, [290, 760, 1240, 2050], [0.16, 0.11, 0.08, 0.05]) * 0.6
    sparks = grains(0.9, 40, 3800, 0.003, 0.7, 1.5)
    save('robot_limb', reverb(mix(filt(shriek, lo=300, hi=6000) * 0.8, at(clang, 0.1), sparks), 0.3, 2.2, 1.1), 0.95)
    # destroyed: a blast, then the machine running down
    boom = drive(np.sin(sweep(88, 28, 0.7)) * ad(0.7, 0.002, 0.24) * 2.5, 2.2)
    crack = noise(0.05) * ad(0.05, 0.0003, 0.012)
    burn = filt(noise(1.3), lo=120, hi=4200, order=1) * ad(1.3, 0.004, 0.33)
    rundown = filt(saw(sweep(520, 48, 1.3, 0.6)), hi=1800) * ad(1.3, 0.02, 0.5, 0.5) * 0.4
    bits = grains(1.4, 22, 2200, 0.006, 0.45, 0.8)
    save('robot_dead', reverb(mix(boom * 1.1, crack * 1.4, burn * 0.8, at(rundown, 0.12), at(bits, 0.25)), 0.45, 3.0, 2.4), 0.98)
    # knocked off its feet into the water
    thud = drive(np.sin(sweep(74, 30, 0.4)) * ad(0.4, 0.002, 0.13) * 2.0, 1.8)
    splash = filt(noise(0.9), lo=420, hi=6000, order=1) * ad(0.9, 0.02, 0.24)
    clang = partials(0.5, [205, 480, 790, 1290], [0.14, 0.1, 0.07, 0.04]) * 0.4
    save('robot_down', reverb(mix(thud, splash * 0.7, clang), 0.38, 2.6, 1.6), 0.95)
    # staggered by a pulse: a motor stuttering
    st = np.zeros(int(0.4 * SR))
    for j, f in enumerate([420, 330, 250]):
        b = filt(saw(sweep(f, f * 0.8, 0.08)), hi=2500) * ad(0.08, 0.004, 0.03, 0.02)
        i = int(j * 0.11 * SR)
        st[i:i + len(b)] += b
    save('robot_stagger', reverb(st, 0.22, 1.8, 0.6), 0.7)
    # something waking far down a pipe
    sec = 1.5
    moan = np.sin(sweep(86, 128, sec, 0.9) + 3.0 * np.sin(2 * np.pi * 5.0 * tt(sec))) + 0.5 * saw(sweep(43, 64, sec, 0.9))
    moan = filt(moan, hi=620) * ad(sec, 0.35, 0.5, 0.5)
    clank = partials(0.5, [240, 560, 910], [0.12, 0.09, 0.06]) * 0.5
    save('robot_spawn', reverb(mix(moan, at(clank, 0.9)), 0.8, 3.0, 2.4), 0.85)


# --------------------------------------------------------------- the rest

def make_ui():
    save('ui_move', filt(square(2 * np.pi * 990.0 * tt(0.035), 0.5), hi=4000) * ad(0.035, 0.001, 0.012), 0.35)
    a = np.sin(2 * np.pi * 784.0 * tt(0.06)) * ad(0.06, 0.002, 0.03)
    b = np.sin(2 * np.pi * 1174.7 * tt(0.12)) * ad(0.12, 0.002, 0.05)
    save('ui_ok', reverb(mix(a, at(b, 0.055)), 0.12, 1.0, 0.3), 0.5)
    save('ui_back', reverb(mix(b[:int(0.06 * SR)], at(a, 0.055)), 0.12, 1.0, 0.3), 0.45)
    # a wave begins: a low horn in the dark
    sec = 1.3
    horn = (saw(2 * np.pi * 73.4 * tt(sec)) + 0.7 * saw(2 * np.pi * 110.0 * tt(sec)) + 0.4 * saw(2 * np.pi * 146.8 * tt(sec)))
    horn = filt(horn, hi=900) * ad(sec, 0.25, 0.35, 0.45)
    hit = partials(0.8, [147, 367, 587, 880], [0.3, 0.2, 0.14, 0.1]) * 0.4
    save('wave', reverb(mix(horn, hit), 0.45, 3.0, 2.0), 0.8)
    # the room is clear: a chord opening out
    sec = 2.4
    t = tt(sec)
    chord = sum(np.sin(2 * np.pi * f * t) + 0.3 * saw(2 * np.pi * f * t) for f in (146.8, 220.0, 293.7, 440.0, 587.3))
    chord = filt(chord, hi=1800) * ad(sec, 0.5, 0.7, 0.9)
    bell = partials(1.5, [880, 1760, 2637], [0.5, 0.35, 0.25], [1, 0.5, 0.3]) * 0.3
    save('clear', reverb(mix(chord, at(bell, 0.4)), 0.5, 3.0, 2.2), 0.8)
    # the cannon powering up as the fight starts
    up = filt(saw(sweep(90, 640, 0.6, 0.7)), hi=2400) * ad(0.6, 0.1, 0.12, 0.42)
    latch = partials(0.25, [330, 790, 1300, 2100], [0.08, 0.06, 0.04, 0.03])
    save('start', reverb(mix(up * 0.7, at(latch, 0.56)), 0.25, 2.0, 0.9), 0.75)


if __name__ == '__main__':
    os.makedirs(OUT, exist_ok=True)
    make_loops()
    make_cannon()
    make_astronaut()
    make_robots()
    make_ui()
    total = sum(os.path.getsize(os.path.join(OUT, f)) for f in os.listdir(OUT) if f.endswith('.wav'))
    print('total %.2f MB' % (total / 1e6))
