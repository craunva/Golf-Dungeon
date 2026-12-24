"""Builds assets/felt/grain.png, the faint texture of the playing green
(felt_grain.gdshader; Casey, 2026-12-24: "just a tiny bit of texture").
  python -I tools/make_felt_grain.py
256 x 256, tiles on every side. Red: short blades of turf, all ways but mostly
along one. Green: soft patches. Both average to middle grey, so the green keeps
its colour from afar. No picture library needed."""
import math, os, random, struct, zlib

N = 256
rng = random.Random(8)


def blades():
    a = [0.0] * (N * N)
    for _ in range(5200):
        x, y, ang = rng.random() * N, rng.random() * N, rng.gauss(math.pi / 2, 0.75)
        n, c = rng.randint(4, 11), rng.gauss(0, 1)
        dx, dy = math.cos(ang), math.sin(ang)
        bend = rng.uniform(-.08, .08)
        for i in range(n * 2):
            u, v = int(x) % N, int(y) % N
            fx = x - math.floor(x)
            w = c * math.sin(math.pi * (i + 1) / (n * 2 + 1)) * .5     # tapers at both ends
            a[v * N + u] += w * (1 - fx); a[v * N + (u + 1) % N] += w * fx
            x += dx * .5; y += dy * .5; ang += bend; dx, dy = math.cos(ang), math.sin(ang)
    return a


def patches():
    a = [0.0] * (N * N)
    for cells, amp in ((3, 1.0), (7, .6), (15, .35), (31, .2)):
        g = [[rng.uniform(-1, 1) for _ in range(cells)] for _ in range(cells)]
        for y in range(N):
            fy = y * cells / N; j = int(fy); ty = fy - j; ty = ty * ty * (3 - 2 * ty)
            for x in range(N):
                fx = x * cells / N; i = int(fx); tx = fx - i; tx = tx * tx * (3 - 2 * tx)
                p, q = g[j], g[(j + 1) % cells]
                a[y * N + x] += amp * ((p[i] * (1 - tx) + p[(i + 1) % cells] * tx) * (1 - ty) + (q[i] * (1 - tx) + q[(i + 1) % cells] * tx) * ty)
    return a


def even(a):
    m = sum(a) / len(a); s = math.sqrt(sum((v - m) ** 2 for v in a) / len(a))
    return [min(255, max(0, round(127.5 + (v - m) / s * 45))) for v in a]


r, g = even(blades()), even(patches())
raw = b"".join(b"\0" + bytes(b for x in range(N) for b in (r[y * N + x], g[y * N + x], 128)) for y in range(N))
def chunk(t, d): return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d))
out = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "assets/felt/grain.png")
open(out, "wb").write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", N, N, 8, 2, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b""))
print(out, sum(r) / len(r), sum(g) / len(g))
