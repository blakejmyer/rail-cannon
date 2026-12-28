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

    # her suit and the cannon mount turning
    sec = 1.0
    t = tt(sec)
    whirr = square(2 * np.pi * 180.0 * t + 1.5 * np.sin(2 * np.pi * 37.0 * t), 0.3)
    grit = seamless(filt(noise(sec + 0.2), lo=1500, hi=4500), 0.2) * 0.25
    save('servo', halves(filt(whirr, lo=300, hi=2600) + grit), 0.6)


# -------------------------------------------------------------- the cannon

def make_cannon():
    # the shot is three sounds. First the crack: the round leaving, sharp
    # and dry, with a falling whip of tone behind it and a thump under it
    snap = noise(0.03) * ad(0.03, 0.0002, 0.005)
    whip = (np.sin(sweep(7200, 320, 0.11, 2.6)) + 0.4 * saw(sweep(3600, 160, 0.11, 2.6))) * ad(0.11, 0.0005, 0.03)
    thump = drive(np.sin(sweep(95, 34, 0.45)) * ad(0.45, 0.002, 0.13) * 2.2, 2.2)
    air = filt(noise(0.5), lo=2500, hi=9500) * ad(0.5, 0.004, 0.11) * 0.35
    save('rail_crack', reverb(drive(mix(snap * 1.6, filt(whip, hi=8000) * 0.8, thump, air), 1.5), 0.42, 2.8, 2.2), 0.98)
    # second, the machine taking the blow: the stock driven back on its stops
    slam = partials(0.3, [140, 330, 610, 1180, 1960], [0.09, 0.07, 0.05, 0.03, 0.02], [1, 0.8, 0.55, 0.35, 0.2])
    knock = np.sin(sweep(190, 70, 0.09)) * ad(0.09, 0.001, 0.03)
    grit = filt(noise(0.02), lo=900, hi=5000) * ad(0.02, 0.0005, 0.006)
    save('rail_thunk', reverb(mix(slam * 0.8, knock * 1.2, grit), 0.2, 1.4, 0.5), 0.85)
    # the hatch running back along its rail and forward again
    sec = 0.5
    t = tt(sec)
    run = filt(noise(sec), lo=1200, hi=5200) * (0.5 + 0.5 * square(2 * np.pi * 46.0 * t, 0.35)) * np.sin(np.pi * t / sec) ** 0.6
    rise = filt(saw(sweep(180, 420, sec)), hi=1900) * np.sin(np.pi * t / sec) * 0.35
    stop = partials(0.1, [420, 980, 1730], [0.03, 0.022, 0.015]) * 0.7
    save('rail_slide', reverb(mix(run * 0.6, rise, at(stop, 0.29)), 0.15, 1.2, 0.3), 0.55)
    # third, late: the round latched. Two hard notes close together
    click = filt(noise(0.006), lo=2200) * 0.9
    ring = partials(0.25, [660, 1320, 2110, 3370], [0.07, 0.05, 0.035, 0.02], [1, 0.7, 0.45, 0.3])
    ping = np.sin(2 * np.pi * 1975.5 * tt(0.14)) * ad(0.14, 0.002, 0.04) * 0.35
    save('rail_latch', reverb(mix(click, ring * 0.6, at(click * 0.7, 0.045), at(ping, 0.05)), 0.16, 1.2, 0.4), 0.7)

    # where a shot stops. On the room: a dull knock, grit falling
    thock = np.sin(sweep(170, 62, 0.16)) * ad(0.16, 0.001, 0.05)
    crunch = filt(noise(0.12), lo=300, hi=2400, order=1) * ad(0.12, 0.001, 0.03)
    chips = grains(0.6, 16, 1800, 0.006, 0.45, 1.6)
    save('impact', reverb(mix(thock * 1.2, crunch, chips), 0.32, 1.8, 0.7), 0.85)
    hiss = filt(noise(0.8), lo=1800, hi=9000, order=1) * ad(0.8, 0.03, 0.22)
    save('steam', reverb(hiss, 0.25, 1.8, 0.8), 0.6)
    # on a shield: a bright bell with a shimmer over it, nothing like the knock
    bell = partials(0.9, [1240, 1870, 2630, 3310, 4420, 5980], [0.3, 0.24, 0.18, 0.13, 0.09, 0.06], [1, 0.9, 0.7, 0.55, 0.4, 0.3])
    shimmer = filt(noise(0.6), lo=5000, hi=11000) * ad(0.6, 0.002, 0.14) * (0.6 + 0.4 * np.sin(2 * np.pi * 31.0 * tt(0.6))) * 0.5
    spang = filt(noise(0.008), lo=3000) * 1.2
    save('hit_shield', reverb(mix(spang, bell * 0.7, shimmer), 0.35, 2.2, 1.2), 0.9)
    # the shield giving way: the bell again, lower, breaking up into pieces
    low_bell = partials(0.8, [540, 830, 1290, 1910], [0.22, 0.18, 0.13, 0.09], [1, 0.8, 0.6, 0.4])
    shards = grains(0.9, 40, 3200, 0.004, 0.7, 1.3)
    boom = np.sin(sweep(150, 48, 0.3)) * ad(0.3, 0.002, 0.09) * 1.3
    save('shield_break', reverb(mix(spang, low_bell * 0.7, shards, boom), 0.4, 2.6, 1.8), 0.97)
    # on armour: a short hard tick, and that is all
    tink = partials(0.12, [2900, 4300, 6100], [0.03, 0.02, 0.012], [1, 0.6, 0.4])
    save('hit_armor', reverb(mix(filt(noise(0.004), lo=3500), tink * 0.7), 0.15, 1.2, 0.3), 0.6)

    # the trigger pressed when nothing can fire. Blocked by cover: two low buzzes
    t = tt(0.24)
    buzz = filt(square(2 * np.pi * 123.0 * t, 0.5), hi=1100) * (((t % 0.12) < 0.07).astype(float))
    save('blocked', reverb(buzz * 0.8, 0.1, 1.0, 0.2), 0.6)
    # not ready yet: one soft knock
    soft = np.sin(sweep(260, 150, 0.05)) * ad(0.05, 0.002, 0.014)
    save('unavailable', reverb(mix(soft, filt(noise(0.005), lo=1500, hi=4000) * 0.3), 0.08, 1.0, 0.15), 0.4)
    # empty: the hollow click of a mechanism with nothing in it
    hollow = partials(0.16, [410, 1130, 2480], [0.04, 0.03, 0.015], [1, 0.6, 0.4])
    save('dry', reverb(mix(filt(noise(0.005), lo=1800) * 0.9, hollow * 0.5, at(filt(noise(0.004), lo=2500) * 0.5, 0.06)), 0.12, 1.0, 0.25), 0.6)

    # a reload, in four parts: the hatch opens, the spent cassette comes out,
    # the fresh one seats, the hatch shuts
    slide = filt(noise(0.22), lo=1000, hi=4500) * (0.5 + 0.5 * square(2 * np.pi * 52.0 * tt(0.22), 0.35)) * ad(0.22, 0.01, 0.2, 0.15)
    clack = partials(0.14, [380, 900, 1650], [0.04, 0.03, 0.02]) * 0.8
    save('reload_open', reverb(mix(slide * 0.6, at(clack, 0.2)), 0.14, 1.2, 0.3), 0.6)
    scrape = filt(noise(0.2), lo=700, hi=3000) * ad(0.2, 0.03, 0.06) * 0.6
    pop = np.sin(sweep(300, 520, 0.06)) * ad(0.06, 0.002, 0.02) * 0.6
    save('reload_out', reverb(mix(scrape, at(pop, 0.15)), 0.14, 1.2, 0.3), 0.5)
    seat = mix(np.sin(sweep(210, 90, 0.09)) * ad(0.09, 0.001, 0.03) * 1.2, partials(0.2, [520, 1180, 2040], [0.05, 0.04, 0.025]) * 0.7,
        filt(noise(0.008), lo=2000) * 0.9)
    blip = np.sin(sweep(700, 1400, 0.1)) * ad(0.1, 0.004, 0.03, 0.03) * 0.35
    save('reload_in', reverb(mix(seat, at(blip, 0.07)), 0.16, 1.2, 0.4), 0.75)
    save('reload_done', reverb(mix(slide[::-1] * 0.6, at(clack * 1.1, 0.21)), 0.14, 1.2, 0.3), 0.6)
    # the suit has made rounds: three notes going up
    notes = mix(*[at(np.sin(2 * np.pi * f * tt(0.22)) * ad(0.22, 0.003, 0.07), i * 0.09) for i, f in enumerate((784.0, 987.8, 1318.5))])
    save('resupply', reverb(notes, 0.25, 1.6, 0.7), 0.6)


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
    # the cannon brought up to ready, and let down again
    for name, f0, f1 in (('ready_up', 150, 330), ('ready_down', 300, 140)):
        sec = 0.16
        servo = filt(square(sweep(f0, f1, sec) + 1.2 * np.sin(2 * np.pi * 41.0 * tt(sec)), 0.3), lo=250, hi=2400) * ad(sec, 0.01, 0.2, 0.1)
        cloth = filt(noise(sec), lo=500, hi=2600) * ad(sec, 0.02, 0.05) * 0.5
        stop = partials(0.08, [600, 1400], [0.02, 0.015]) * 0.5
        save(name, reverb(mix(servo * 0.5, cloth, at(stop, sec - 0.03)), 0.1, 1.0, 0.2), 0.4)
    # the sight narrowing for precision
    lens = mix(filt(noise(0.004), lo=3000) * 0.8, at(np.sin(2 * np.pi * 2350.0 * tt(0.05)) * ad(0.05, 0.001, 0.015) * 0.5, 0.02))
    save('precision', reverb(lens, 0.08, 1.0, 0.15), 0.4)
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

def make_carrier():
    # its gun winding up: a whine that climbs for as long as the wind-up lasts
    sec = 1.4
    t = tt(sec)
    whine = (np.sin(sweep(220, 1500, sec, 0.7)) + 0.4 * saw(sweep(110, 750, sec, 0.7))) * (t / sec) ** 1.5
    tickle = filt(noise(sec), lo=3000, hi=8000) * (t / sec) ** 3 * 0.4
    save('carrier_charge', reverb(fade(filt(whine, hi=5000) * 0.7 + tickle, 0.01, 0.01), 0.2, 1.6, 0.3), 0.75)
    # the bolt leaving, and landing
    zap = (saw(sweep(1900, 140, 0.22, 1.8)) * 0.6 + np.sin(sweep(950, 70, 0.22, 1.8))) * ad(0.22, 0.001, 0.07)
    kick = np.sin(sweep(130, 45, 0.25)) * ad(0.25, 0.002, 0.08) * 1.2
    save('bolt', reverb(mix(filt(zap, hi=6000), kick, filt(noise(0.02), lo=1500) * ad(0.02, 0.0003, 0.005)), 0.3, 2.0, 1.0), 0.9)
    burst = filt(noise(0.25), lo=600, hi=5000, order=1) * ad(0.25, 0.001, 0.05)
    save('bolt_hit', reverb(mix(burst, np.sin(sweep(240, 80, 0.15)) * ad(0.15, 0.001, 0.04), grains(0.4, 12, 3000, 0.004, 0.5, 1.6)), 0.3, 1.8, 0.7), 0.8)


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
    make_carrier()
    make_ui()
    total = sum(os.path.getsize(os.path.join(OUT, f)) for f in os.listdir(OUT) if f.endswith('.wav'))
    print('total %.2f MB' % (total / 1e6))
