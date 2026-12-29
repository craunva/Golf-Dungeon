"""Makes the Club Forge's own sound effects (chapter 5) in code.

    python -I tools/make_forge_sfx.py

combat_pour   molten metal poured: a low roar with a hiss over it
combat_puff   the bellows dwarf: a short wheezy breath of air
The anvil and the hammer moved to tools/make_sounds.py (2026-12-29).
Plain Python; rerunning overwrites those two WAVs in audio/sfx.
"""
import array, math, os, random, struct

RATE = 48000
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "audio", "sfx")
rng = random.Random(5)


def noise(n, low, high):
    """White noise through one-pole filters: between `low` and `high` Hz."""
    a, b = 1 - math.exp(-2 * math.pi * high / RATE), 1 - math.exp(-2 * math.pi * low / RATE)
    x = y = 0.0
    out = []
    for _ in range(n):
        x += a * (rng.uniform(-1, 1) - x)
        y += b * (x - y)
        out.append(x - y)
    pk = max(abs(v) for v in out)
    return [v / pk for v in out]


def thump(n, hz, life):
    return [math.sin(2 * math.pi * hz * (i / RATE) * (1 + 0.6 * math.exp(-i / RATE / 0.02))) * math.exp(-i / RATE / life) for i in range(n)]


def save(name, s, peak):
    n = len(s)
    fade = int(0.08 * RATE)
    for i in range(48):
        s[i] *= i / 48
    for i in range(fade):
        s[n - fade + i] *= 0.5 + 0.5 * math.cos(math.pi * i / fade)
    g = 10 ** (peak / 20) / max(abs(v) for v in s)
    data = array.array("h", (int(v * g * 32767) for v in s)).tobytes()
    with open(os.path.join(OUT, name + ".wav"), "wb") as f:
        f.write(b"RIFF" + struct.pack("<I", 36 + len(data)) + b"WAVEfmt " + struct.pack("<IHHIIHH", 16, 1, 1, RATE, RATE * 2, 2, 16))
        f.write(b"data" + struct.pack("<I", len(data)) + data)
    print(name, "%.2f s" % (n / RATE))


n = int(1.8 * RATE)
low, hiss = noise(n, 50, 260), noise(n, 1800, 5200)
env = [min(1.0, i / RATE / 0.25) * math.exp(-max(0.0, i / RATE - 0.6) / 0.45) for i in range(n)]
save("combat_pour", [(low[i] + hiss[i] * 0.22 * (0.7 + 0.3 * math.sin(i / RATE * 31))) * env[i] for i in range(n)], -4.0)

n = int(0.75 * RATE)
low, air = noise(n, 90, 420), noise(n, 500, 2600)
env = [min(1.0, i / RATE / 0.07) * math.exp(-max(0.0, i / RATE - 0.16) / 0.13) for i in range(n)]
t = thump(n, 95, 0.03)
save("combat_puff", [(low[i] * 0.8 + air[i] * 0.6) * env[i] + t[i] * 0.25 for i in range(n)], -5.0)
