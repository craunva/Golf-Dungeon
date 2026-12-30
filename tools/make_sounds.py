"""The game's knocks, rolls and crashes, made from noise and struck shapes (no samples).

    C:\\Games\\Blender\\5.3\\python\\bin\\python.exe -I tools/make_sounds.py [--out DIR] [--only putt,wall]

Casey (2026-12-29) liked the snowman game's sounds and wanted these made the
same way (Snowball/tools/sounds.py: `band`, `crunch`, `boom`, a knock of a few
quick sines and noise), sounding neither AI made nor bought. So:
  - A thing that is hit rings the way its size and stuff would (`board`,
    `block`: the bending modes of a real plank or stone), each strike on
    another spot, so takes differ as real knocks do, not only in pitch.
  - How hard it is hit is how long the two things touch (`strike`): a soft
    touch is long and dull, a hard one short and bright.
  - Dry, low and woody. Nothing glassy, no chimes, no big cinema booms.
  - The knock starts at once: no silence before it.
Every sound has its own random seed (its name), so remaking one never changes
another. `TAKES` in game_sound.gd and combat_sound.gd says how many there are.
Needs numpy: Blender's Python has it.
"""
import os, sys, wave, zlib
import numpy as np

SR = 48000
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
args = sys.argv[1:]
OUT = args[args.index("--out") + 1] if "--out" in args else os.path.join(ROOT, "audio", "sfx")
ONLY = args[args.index("--only") + 1].split(",") if "--only" in args else None
rng = np.random.default_rng(1)


# --- Noise and time ---------------------------------------------------------

def t(s): return np.arange(int(s * SR)) / SR
def white(s): return rng.normal(0, 1, int(s * SR))
def near(x, by): return x * rng.uniform(1 - by, 1 + by)


def band(x, lo, hi, steep=4, loop=False):
    """x between lo and hi Hz, with soft shoulders. loop: its end runs into its start."""
    n = len(x) if loop else 1 << (len(x) + SR // 10).bit_length()
    f = np.fft.rfft(x, n)
    q = np.fft.rfftfreq(n, 1 / SR)
    f *= 1 / (1 + (lo / np.maximum(q, 1)) ** steep) / (1 + (q / hi) ** steep)
    return np.fft.irfft(f, n)[:len(x)]


def fall(s, tau, rise=.0004):
    """An envelope: up at once, away with `tau`."""
    q = t(s)
    return np.minimum(q / rise, 1) * np.exp(-q / tau) * np.minimum((s - q) / (s * .15), 1)


def conv(a, b):
    n = 1 << (len(a) + len(b)).bit_length()   # (quick lengths only)
    return np.fft.irfft(np.fft.rfft(a, n) * np.fft.rfft(b, n), n)[:len(a) + len(b)]


def unit(x): return x / (np.max(np.abs(x)) + 1e-12)


def mix(s, *things):
    """[(seconds in, sound, how loud)] on a strip s seconds long."""
    out = np.zeros(int(s * SR))
    for at, x, a in things:
        k = int(at * SR)
        n = min(len(x), len(out) - k)
        if n > 0:
            out[k:k + n] += x[:n] * a
    return out


# --- Struck things ----------------------------------------------------------

def board(a, b, thick, stiff=(10e9, .6e9), heavy=450., loss=.03, held=8., top=7000.):
    """The ways a plank a x b x thick metres bends: [(Hz, seconds to die, m, n)].
    stiff: along and across the grain (Pa). held: how fast its stand soaks it up (1/s)."""
    dx, dy = (e * thick ** 3 / 12 for e in stiff)
    h = np.sqrt(dx * dy) * .7
    out = []
    for m in range(1, 16):
        for n in range(1, 16):
            f = np.pi / 2 * np.sqrt((dx * (m / a) ** 4 + 2 * h * (m * n / (a * b)) ** 2 + dy * (n / b) ** 4) / (heavy * thick))
            # Thick boards shear as well as bend: the high ways sit lower.
            f /= np.sqrt(1 + (f / 5200.) ** 1.2)
            if f < top:
                out.append((near(f, .015), 1 / (np.pi * f * loss + held), m, n))
    return out


def ring(modes, s, spot=None, soft=1.):
    """What those ways sound like, struck at `spot` (0..1 along, 0..1 across)."""
    q = t(s)
    u, v = spot if spot else (rng.uniform(.15, .85), rng.uniform(.15, .85))
    x = np.zeros(len(q))
    for f, tau, m, n in modes:
        g = np.sin(m * np.pi * u) * np.sin(n * np.pi * v)
        g *= f ** .5 / (1 + (f / 1500.) ** soft) / (1 + (90. / f) ** 3)   # low ones hardly move the air
        x += g * np.sin(2 * np.pi * f * q + rng.uniform(-.3, .3)) * np.exp(-q / tau)
    return unit(x)


def lump(s, *parts, spread=.02, each=3):
    """A small solid thing: [(Hz, loud, seconds to die)], each a few close
    ways rather than one pure note."""
    q = t(s)
    x = np.zeros(len(q))
    for f, a, tau in parts:
        for _ in range(each):
            x += a / each ** .5 * rng.uniform(.5, 1.2) * np.sin(2 * np.pi * near(f, spread) * q + rng.uniform(0, .8)) * np.exp(-q / near(tau, .2))
    return x


def strike(x, touch):
    """x struck by something that stays on it for `touch` seconds: long
    touches cannot wake the high ways."""
    n = max(4, int(touch * SR))
    push = np.sin(np.linspace(0, np.pi, n)) ** 1.5
    push *= 1 + .25 * band(rng.normal(0, 1, n + 64), 200, 9000)[:n]
    return conv(x, push / push.sum())[:len(x)]


def scuff(s, lo, hi, tau, rise=.0004):
    """The touch itself: a short breath of noise."""
    return unit(band(white(s), lo, hi) * fall(s, tau, rise))


def thump(s, f0, f1, tau):
    """Weight: a low note that drops as it lands."""
    q = t(s)
    ph = np.cumsum(f1 + (f0 - f1) * np.exp(-q / .02)) / SR * 2 * np.pi
    return np.sin(ph) * fall(s, tau, .0015)


def crunch(s, grains, lo=500, hi=4200, floor=.1, shape=None):
    """The snowman game's snow: a bed of noise with grains breaking in it."""
    x = white(s) * floor
    n = len(x)
    for _ in range(grains):
        a = int(rng.uniform(0, n * .85))
        ln = min(int(rng.uniform(50, 620)), n - a)
        x[a:a + ln] += rng.normal(0, 1, ln) * np.exp(-np.arange(ln) / (ln * .3)) * rng.uniform(.2, 1.2) ** 1.5
    env = np.sin(np.linspace(0, np.pi, n)) ** .6 if shape is None else shape
    return unit(band(x, lo, hi) * env)


def chips(s, count, lo=700, hi=3200, tau=.006, thin=.35, big=1.):
    """Splinters and pebbles pattering down, fewer and fewer."""
    out = np.zeros(int(s * SR))
    for _ in range(count):
        at = min(rng.exponential(thin * s), s * .92)
        f = np.exp(rng.uniform(np.log(lo), np.log(hi)))
        c = strike(lump(.05, (f, 1, tau), (f * 1.83, .5, tau * .6), (f * 2.9, .25, tau * .4), spread=.05), near(.0006, .4))
        c = c + .5 * scuff(.05, f * .6, f * 3, .0015)
        k = int(at * SR)
        n = min(len(c), len(out) - k)
        out[k:k + n] += c[:n] * rng.uniform(.15, 1) ** 2 * big * np.exp(-at / (s * .5))
    return out


def creak(s, r0, r1, modes, rough=.3):
    """Wood giving way: it sticks and slips, r0 to r1 times a second, and the
    board it is part of sounds each slip."""
    q = np.zeros(int(s * SR))
    at = .004
    while at < s * .97:
        u = at / s
        q[int(at * SR)] = rng.uniform(.25, 1) ** 1.6 * np.sin(np.pi * min(1, u * 1.1 + .06)) ** .7
        at += 1 / near(r0 * (r1 / r0) ** u, rough)
    body = ring(modes, .12, soft=.6) * fall(.12, .012)
    return unit(band(conv(q, body)[:len(q)], 180, 3200))


def swish(s, path, wide=.55, loud=None):
    """Air pushed aside: noise whose colour follows `path` (u 0..1 -> Hz)."""
    n = int(s * SR)
    out = np.zeros(n + 4096)
    w = np.hanning(2048)
    f = np.maximum(np.fft.rfftfreq(2048, 1 / SR), 1)
    for k in range(0, n, 512):
        u = k / n
        g = np.exp(-.5 * (np.log(f / path(u)) / wide) ** 2) / np.sqrt(path(u))
        out[k:k + 2048] += np.fft.irfft(np.fft.rfft(rng.normal(0, 1, 2048) * w) * g, 2048) * w * (loud(u) if loud else np.sin(np.pi * u) ** 2)
    # Air is never smooth: slow gusts through it.
    return unit(out[:n] * (1 + .35 * unit(band(white(s), 3, 22, 2))))


def around(x, wet=.1, tau=.05, hi=2600):
    """The place it happens in: stone walls some way off, never a hall."""
    s = min(.35, tau * 5)
    tail = band(white(s), 220, hi) * np.exp(-t(s) / tau)
    tail[:int(.006 * SR)] = 0
    for _ in range(5):
        tail[int(rng.uniform(.005, .03) * SR)] += rng.uniform(-1, 1) * 6
    tail /= np.sqrt(np.sum(tail ** 2))
    y = band(conv(x, tail), 120, hi)
    y *= np.max(np.abs(x)) / (np.max(np.abs(y)) + 1e-12)
    return np.concatenate([x, np.zeros(len(y) - len(x))]) + wet * y


# --- Finishing --------------------------------------------------------------

def loudness(x):
    """Loudest 50 ms, as the ear weighs it (dB): what takes are matched by."""
    n = max(len(x), SR // 4)
    f2 = np.maximum(np.fft.rfftfreq(n, 1 / SR), 1) ** 2
    a = 1.2589 * (12194 ** 2 * f2 ** 2) / ((f2 + 20.6 ** 2) * np.sqrt((f2 + 107.7 ** 2) * (f2 + 737.9 ** 2)) * (f2 + 12194 ** 2))
    y = np.fft.irfft(np.fft.rfft(x, n) * a, n) ** 2
    return 10 * np.log10(np.max(np.convolve(y, np.ones(2400) / 2400)) + 1e-12)


def write(name, x):
    os.makedirs(OUT, exist_ok=True)
    with wave.open(os.path.join(OUT, name + ".wav"), "wb") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR)
        w.writeframes((np.clip(x, -1, 1) * 32767).astype("<i2").tobytes())


def save(name, x, loud, top=8000, low=45, tail=True):
    """To `loud` (loudness), softly limited under -1 dB, its ends trimmed."""
    x = band(x, low, top)
    if tail:   # stop where it can no longer be heard
        e = np.sqrt(np.convolve(x ** 2, np.ones(480) / 480, "same"))
        x = x[:min(len(x), np.nonzero(e > e.max() * .0012)[0][-1] + 480)]
        k = min(len(x), int(.02 * SR))
        x[-k:] *= np.cos(np.linspace(0, np.pi / 2, k)) ** 2
    x[:24] *= np.linspace(0, 1, 24)
    for _ in range(6):   # the limit takes a little loudness: go round until it is right
        x = x * 10 ** ((loud - loudness(x)) / 20)
        x = np.where(np.abs(x) > .6, np.sign(x) * (.6 + .29 * np.tanh((np.abs(x) - .6) / .29)), x)
    write(name, x)
    print("%-20s %.2f s  loudness %.1f  peak %.2f" % (name, len(x) / SR, loudness(x), np.max(np.abs(x))))


def takes(name, n, make, loud, **how):
    """name_1 .. name_n (or just name), each its own throw of the dice."""
    global rng
    if ONLY and not any(name.startswith(o) for o in ONLY):
        return
    for i in range(n):
        rng = np.random.default_rng(zlib.crc32(("%s %d" % (name, i)).encode()))
        save("%s_%d" % (name, i + 1) if n > 1 else name, make(i), loud, **how)


# --- The ball ---------------------------------------------------------------

def putt(hard):
    """A wooden club head on a ball lying on turf: a dry low tock."""
    def make(i):
        head = lump(.16, (near(355, .05), .8, .013), (near(610, .05), .75, .010), (near(1010, .05), .5, .007), (near(1720, .06), .34 if hard else .16, .0045), (near(2900, .06), .2 if hard else .05, .0025), spread=.035)
        x = strike(head, .00035 if hard else .00065)
        return around(mix(.3,
            (0, unit(x), 1),
            (0, scuff(.03, 500, 3800 if hard else 2000, .0022), .5 if hard else .22),
            (.0005, thump(.12, 190, 105, .020), .26 if hard else .2),
            # the sole brushes the turf on its way through
            (.004, scuff(.14, 500, 2200, .032, .012), .035 if hard else .05)), .05, .03)
    return make


def wall_stone(i):
    """Ball on a dressed stone: short, hard but not sharp, and the stone's own dull weight."""
    x = strike(lump(.12, (near(480, .1), .6, .009), (near(905, .08), 1, .0075), (near(1460, .08), .8, .0055), (near(2350, .08), .42, .0036), (near(3600, .1), .16, .0022), spread=.045), near(.000275, .2))
    return around(mix(.25, (0, unit(x), 1), (0, scuff(.02, 900, 4600, .0016), .38), (0, thump(.08, 230, 150, .012), .2),
        # grit off the face
        (.006, chips(.09, 4, 1800, 4200, .0025), .10)), .13, .045)


def wall_wood(i):
    """Ball on a ship's rail or a timber sleeper: rounder, with the beam behind it."""
    beam = board(1.3, .16, .11, heavy=560., loss=.045, held=22.)
    x = strike(ring(beam, .3), near(.0004, .2))
    return around(mix(.35, (0, x, 1), (0, strike(lump(.1, (near(420, .08), 1, .013), (near(880, .08), .6, .008)), .00045), .55), (0, scuff(.02, 600, 3000, .002), .3), (0, thump(.1, 170, 110, .018), .2)), .07, .04)


def land(i):
    """Down on felt: a dull pat with no note in it (the snowball's thud, a size smaller)."""
    pat = lambda s, lo, hi, tau, rise: unit(band(white(s), lo, hi) * fall(s, tau, rise))
    return mix(.26, (0, pat(.2, 80, 480, near(.017, .1), .0022), 1), (0, thump(.14, 150, 85, .022), .5), (.002, pat(.1, 400, 1300, .012, .004), .12))


CUP = ((750, 1, .017), (690, .55, .014), (817, .38, .012), (2130, .95, .011), (2495, .5, .008), (2623, .5, .007))


def lip(i):
    """Round the rim and out: quick taps on the cup. The cup's notes are those
    measured in Casey's own recordings of a ball dropping into one."""
    out, at, n = [], 0., (5, 6, 4)[i]
    for k in range(n):
        a = (.75, 1, .8, .6, .42, .3)[k] * rng.uniform(.8, 1.1)
        tap = strike(lump(.09, *[(f, g * rng.uniform(.4, 1.1), d) for f, g, d in CUP], spread=.004, each=2), near(.0003, .3))
        out += [(at, unit(tap), a), (at, scuff(.02, 700, 3400, .002), a * .25), (at, thump(.05, 200, 140, .01), a * .3)]
        at += near(.036 + .011 * k, .2)
    out.append((.0, unit(band(white(at + .05), 250, 1400) * np.sin(np.linspace(0, np.pi, int((at + .05) * SR)))), .05))   # the ball running on the rim
    return around(mix(at + .15, *out), .06, .035)


def roll_loop(name, seconds, turns, make, loud):
    """A loop without a seam: everything in it wraps round."""
    global rng
    if ONLY and not any(name.startswith(o) for o in ONLY):
        return
    rng = np.random.default_rng(zlib.crc32(name.encode()))
    x = make(int(seconds * SR), turns)
    # Loops are matched by their average, not their loudest moment.
    f = band(x, 200, 6000, loop=True)
    x = x * 10 ** (loud / 20) / np.sqrt(np.mean(f ** 2))
    write(name, .9 * np.tanh(x / .9))
    print("%-20s %.2f s loop, peak %.2f" % (name, len(x) / SR, np.max(np.abs(x))))


def grains(n, count, short, long, lo, hi):
    """Tiny touches scattered over a loop; a few much louder than the rest."""
    x = np.zeros(n)
    for _ in range(count):
        ln = int(rng.uniform(short, long) * SR)
        g = rng.normal(0, 1, ln) * np.exp(-np.arange(ln) / (ln * .25)) * min(rng.pareto(2.2) + .15, 4)
        x[(int(rng.integers(n)) + np.arange(ln)) % n] += g
    return band(x, lo, hi, loop=True)


# Felt has no notes of its own: Casey heard a ball on wood as soon as anything
# rang, so rolling is long soft touches and brushed fibres.

def rms(x): return x / np.sqrt(np.mean(x ** 2))


def press(n, rate, short, long, lo=90, hi=2500):
    """The ball sinking into felt again and again: `rate` smooth pushes a
    second, each `short` to `long` seconds, so soft that nothing rings."""
    x = np.zeros(n)
    for _ in range(int(n / SR * rate)):
        ln = int(np.exp(rng.uniform(np.log(short), np.log(long))) * SR)
        x[(int(rng.integers(n)) + np.arange(ln)) % n] += np.hanning(ln) * rng.normal() * rng.uniform(.4, 1)
    return rms(band(x, lo, hi, loop=True))


def brush(n, rate, lo, hi):
    """Fibres bending under it and springing up: breaths, no clicks."""
    x = np.zeros(n)
    for _ in range(int(n / SR * rate)):
        ln = int(rng.uniform(.006, .028) * SR)
        x[(int(rng.integers(n)) + np.arange(ln)) % n] += rng.normal(0, 1, ln) * np.hanning(ln) * rng.uniform(.3, 1)
    return rms(band(x, lo, hi, 3, True))


def nap(n, deep):
    """Felt is never even: a slow wander, on no beat."""
    w = band(rng.normal(0, 1, n), .8, 7, 2, True)
    return np.maximum(1 + deep * w / np.std(w), .25)


def roll_felt(n, turns):
    """The ball sinking softly into short felt as it goes."""
    return (press(n, 520, .0022, .0075) + .30 * brush(n, 240, 420, 1300)) * nap(n, .16)


def roll_snow(n, turns):
    """The snowman game's own rolling (its `crunch`, low and close), a size smaller."""
    q = np.arange(n) / n
    x = np.zeros(n)
    for _ in range(int(n / SR * 230)):
        ln = int(rng.uniform(.0012, .013) * SR)
        x[(int(rng.integers(n)) + np.arange(ln)) % n] += rng.normal(0, 1, ln) * np.exp(-np.arange(ln) / (ln * .3)) * rng.uniform(.2, 1.2) ** 1.5
    x = rms(band(x, 150, 1900, loop=True)) + .28 * rms(band(rng.normal(0, 1, n), 120, 900, loop=True))
    return x * (1 + .14 * np.sin(2 * np.pi * 2 * q) + .1 * np.sin(2 * np.pi * 5 * q + 1))


# --- Carved boards ----------------------------------------------------------

def enemy(): return board(near(.66, .06), near(.5, .06), .036, heavy=470., loss=.034, held=14.)


def knock(i):
    """The ball smacks a carved board and it starts to go: a flat wooden
    clop, then its foot creaks."""
    b = enemy()
    x = strike(ring(b, .4), .0004)
    return around(mix(.5, (0, x, 1), (0, strike(lump(.1, (near(520, .1), 1, .009), (near(1150, .1), .6, .006)), .0003), .5), (0, scuff(.02, 700, 3600, .002), .38), (0, thump(.14, 150, 92, .026), .3),
        (.06, creak(near(.24, .15), 34, 62, b), .13)), .08, .045)


def topple(i):
    """The board falls flat on the stone: one broad slap, a clatter as its
    ends settle, and the chips it breaks into."""
    b = enemy()
    out = [(0, strike(ring(b, .4), .0008), 1), (0, strike(ring(b, .4), .00055), .6), (0, scuff(.12, 130, 1300, .016, .001), .75), (0, thump(.2, 135, 70, .034), .6)]
    at, a = 0., .55
    gap = near(.085, .2)
    for k in range(4 if i % 2 else 3):   # rocking to rest, end to end
        at += gap
        gap *= near(.66, .1)
        side = .08 if k % 2 else .92
        out += [(at, strike(ring(b, .3, (side, rng.uniform(.2, .8))), .0005), a), (at, scuff(.03, 400, 2600, .003), a * .4), (at, thump(.08, 140, 95, .014), a * .4)]
        a *= near(.6, .15)
    out += [(.02, chips(.55, 26), .34), (.03, crunch(.4, 34, 500, 2800, .03, fall(.4, .1, .01)), .14)]
    return around(mix(.8, *out), .09, .055)


def clack(i):
    """A nutcracker takes it on the chest: thick hard wood, and his jaw clacks."""
    b = board(.7, .26, .07, heavy=640., loss=.028, held=20.)
    jaw = lambda: strike(lump(.08, (near(840, .05), 1, .008), (near(1530, .05), .6, .005), (near(2480, .05), .25, .003)), .00025)
    a1 = near(.075, .15)
    return around(mix(.45, (0, strike(ring(b, .3), .00035), 1), (0, scuff(.02, 800, 3600, .0018), .35), (0, thump(.1, 180, 120, .018), .25),
        (a1, unit(jaw()), .5), (a1 + near(.062, .15), unit(jaw()), .32), (a1 + near(.14, .1), unit(jaw()), .14)), .07, .04)


def turn(i):
    """Two knuckles on an oak door: your putt."""
    d = board(1.9, .85, .05, heavy=680., loss=.04, held=16.)
    k = lambda: mix(.4, (0, strike(ring(d, .4, (near(.6, .03), near(.45, .05))), .00105), 1), (0, thump(.16, 150, 98, .03), .35), (0, scuff(.03, 300, 1700, .004), .3))
    return around(mix(.75, (0, k(), 1), (near(.21, .03), k(), .8)), .1, .06)


def door(i):
    """The Door-Slammer: hinges, the leaf's rush of air, and at .3 s the bang
    against the jamb with the latch jumping in its keep."""
    d = board(1.1, 1.0, .055, heavy=620., loss=.05, held=18.)
    latch = lambda: strike(lump(.12, (near(1240, .06), 1, .013), (near(2110, .06), .6, .009), (near(3180, .06), .3, .005)), .0003)
    return around(mix(1.1, (0, creak(.2, 70, 150, d), .12), (.05, swish(.27, lambda u: 260 + 500 * u, .6, lambda u: u ** 2), .22),
        (.3, strike(ring(d, .5), .0012), 1), (.3, strike(ring(d, .5), .0007), .6), (.3, scuff(.15, 110, 1500, .02, .001), .8), (.3, thump(.3, 120, 62, .05), .7),
        (.318, unit(latch()), .28), (.372, strike(ring(d, .3), .00075), .3), (.40, unit(latch()), .17), (.452, unit(latch()), .08)), .12, .08)


def pop(i):
    """A present bursts: the lid jumps, paper tears, and small wooden things spill."""
    box = board(.34, .3, .006, stiff=(3e9, 1.5e9), heavy=600., loss=.09, held=45., top=4000.)
    q = t(.15)
    f = 150 + 170 * (1 - np.exp(-q / .016))   # the snowman game's own low pop
    low = np.sin(2 * np.pi * np.cumsum(f) / SR) * np.minimum(q / .0025, 1) * np.exp(-q / .03)
    tear = crunch(.26, 90, 900, 5200, .12, fall(.26, .07, .012))
    return around(mix(.95, (0, low, .9), (0, strike(ring(box, .2), .00075), .8), (0, scuff(.1, 200, 1700, .016, .001), .5), (.012, tear, .34),
        (.10, chips(.7, 15, 600, 2300, .009, .4), .42), (.13, strike(ring(box, .2), .001), .22)), .07, .05)


def snowball(i):
    """Snow on felt: the snowman game's thud and crunch, a size smaller."""
    return mix(.42, (0, scuff(.3, 60, 520, .045, .002), 1), (0, thump(.16, 125, 70, .028), .4), (.002, crunch(.3, 46, 500, 3600, .08, fall(.3, .07, .004)), .5), (.09, crunch(.26, 16, 900, 4200, .01, fall(.26, .09, .02)), .13))


# --- The Mound-King ---------------------------------------------------------

def slam(i):
    """His staff on the flagstones: weight, a crack running through the
    stone, dust and grit coming down."""
    slab = lump(.5, (118, 1, .07), (171, .8, .06), (263, .7, .045), (402, .5, .03), (690, .35, .018), (1180, .25, .010), spread=.05, each=4)
    cracks = [(a, scuff(.05, 350, 3200, .006), g) for a, g in ((.018, .5), (.047, .38), (.06, .22), (.115, .28), (.19, .14))]
    return around(mix(1.7, (0, unit(strike(slab, .0015)), 1), (0, thump(.7, 105, 42, .15), 1.1), (0, scuff(.5, 70, 700, .08, .002), .7), (0, scuff(.04, 600, 3800, .004), .4), *cracks,
        (.12, chips(1.3, 42, 500, 2400, .007, .3), .36), (.05, scuff(1.4, 200, 900, .3, .05), .09)), .16, .13, 1800)


def crumble(i):
    """The great board groans over (.9 s, MoundKing.topple), comes down flat
    and breaks up across the floor."""
    b = board(3.2, 2.2, .09, heavy=520., loss=.045, held=7., top=3500.)
    plank = lambda: board(near(1.1, .3), near(.25, .3), .05, loss=.04, held=16.)
    out = [(0, creak(.55, 26, 40, b), .3), (.4, creak(.48, 40, 95, b), .42), (.45, swish(.45, lambda u: 120 + 260 * u, .6, lambda u: u ** 2), .3),
        (.9, strike(ring(b, .9), .002), 1), (.9, strike(ring(b, .9), .001), .6), (.9, scuff(.5, 60, 900, .06, .002), 1), (.9, thump(.7, 95, 40, .14), 1.2)]
    at, a = .9, .62
    for k in range(9):
        at += near(.055 + .022 * k, .35)
        p = plank()
        out += [(at, strike(ring(p, .3), .0007), a), (at, scuff(.05, 200, 2000, .005), a * .4), (at, thump(.1, 130, 85, .02), a * .4)]
        a *= near(.8, .12)
    out += [(.93, chips(1.7, 70, 500, 2600, .008, .3), .36), (.92, crunch(1.2, 110, 350, 2300, .04, fall(1.2, .3, .02)), .16)]
    return around(mix(2.9, *out), .14, .12, 2000)


def grind(i):
    """The portcullis going up (2.5 s, MovingPart.OPEN_TIME): iron bars in
    stone grooves, the ratchet of the winch, and a stop."""
    s = 2.45
    q = t(s)
    grit = grains(len(q), 2600, .001, .009, 160, 1500)
    haul = .62 + .38 * np.abs(np.sin(np.pi * q / .35)) ** .7   # pull by pull
    scrape = unit(grit * haul * (1 + .4 * unit(band(white(s), 14, 38, 2))) * np.minimum(q / .1, 1) * np.minimum((s - q) / .05, 1))
    low = unit(band(white(s), 55, 210) * haul)
    pawl = [(near(.05 + k * .175, .02), unit(strike(lump(.12, (near(640, .03), 1, .012), (near(1370, .03), .6, .008), (near(2280, .04), .22, .004)), .00045)), rng.uniform(.3, .45)) for k in range(14)]
    end = lump(.4, (168, 1, .05), (317, .7, .04), (545, .4, .03), (1130, .2, .014), spread=.03)
    return around(mix(3.0, (0, scrape, .75), (0, low, .5), *pawl, (s, unit(strike(end, .001)), .9), (s, thump(.3, 110, 60, .05), .7), (s + .085, unit(strike(end, .001)), .3)), .14, .1, 2000)


# --- The Club Forge ---------------------------------------------------------

def iron(s, f, tau, soft=0.):
    """Thick iron: pairs of ways a hair apart, so it shivers and does not beep."""
    parts = [(1, 1, 1), (1.58, .8, .8), (2.24, .62, .62), (2.92, .5, .5), (3.77, .36, .36), (4.9, .24, .26), (6.3, .14, .18)]
    return lump(s, *[(f * m, a * m ** -soft, tau * d) for m, a, d in parts], spread=.006, each=3)


def anvil(i):
    """The Forge-Master's blow: a great anvil on an oak block. More clank than bell."""
    a = iron(1.4, near(372, .02), .17)
    return around(mix(1.5, (0, unit(strike(a, .00045)), .85), (0, thump(.4, 105, 58, .07), 1), (0, scuff(.06, 500, 4200, .005), .5), (0, scuff(.2, 80, 600, .03, .001), .5),
        (near(.128, .06), unit(strike(iron(.6, near(380, .02), .09), .0004)), .2), (near(.21, .05), unit(strike(iron(.5, near(376, .02), .07), .0004)), .08)), .14, .12)


def hammer(i):
    """A trip hammer lands: iron on iron on a bed of timber, dull and short, heard often."""
    frame = board(1.4, .3, .14, heavy=650., loss=.06, held=26.)
    return around(mix(.6, (0, unit(strike(iron(.3, near(236, .03), .045, .5), .0008)), .8), (0, strike(ring(frame, .3), .0015), .5), (0, thump(.25, 105, 60, .045), .6), (0, scuff(.08, 150, 1800, .009), .45),
        (near(.07, .1), strike(ring(frame, .2), .001), .16)), .1, .07, 1800)


def plate(i):
    """A plate knocked off his mask rings on the floor and lies down."""
    out, at, gap, a = [], 0., near(.2, .06), 1.
    for k in range(7):
        out += [(at, unit(strike(iron(.5, near(415, .03), .06 - .004 * k, .3), .00045 + .00005 * k)), a * .8), (at, scuff(.03, 500, 3000, .003), a * .3), (at, thump(.1, 140, 90, .018), a * .5)]
        at += gap
        gap *= near(.7, .1)
        a *= near(.68, .12)
    return around(mix(1.3, *out), .12, .09)


# --- All of them ------------------------------------------------------------
# name, how many takes, how it is made, how loud (`loudness`). The levels
# follow the sounds these replace, so the mix in the scripts still holds.

takes("putt_soft", 4, putt(False), -17.5, top=5000)
takes("putt_hard", 4, putt(True), -16.5, top=6500)
takes("wall_stone", 5, wall_stone, -17, top=6500)
takes("wall_wood", 5, wall_wood, -17, top=5500)
takes("land", 4, land, -20, top=2600)
takes("lip", 3, lip, -16.5, top=5500)
roll_loop("roll_felt", 5.6, 48, roll_felt, -24)
roll_loop("roll_snow", 4.2, 30, roll_snow, -22)

takes("combat_knock", 4, knock, -16.5, top=6000)
takes("combat_topple", 4, topple, -16.5, top=6000)
takes("combat_clack", 3, clack, -16, top=6000)
takes("combat_turn", 1, turn, -13.5, top=4500)
takes("combat_door", 2, door, -15.5, top=5500)
takes("combat_pop", 3, pop, -16.5, top=6500)
takes("combat_snowball", 3, snowball, -18, top=5500)

takes("boss_slam", 1, slam, -13.5, top=5000, low=35)
takes("boss_crumble", 1, crumble, -13, top=5000, low=35)
takes("boss_grind", 1, grind, -18, top=4500)

takes("combat_anvil", 2, anvil, -15.5, top=5500)
takes("combat_hammer", 3, hammer, -18, top=4500)
takes("combat_plate", 2, plate, -17, top=5500)
