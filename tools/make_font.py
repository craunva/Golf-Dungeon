"""Builds assets/ui/golfhalla.ttf (and golfhalla_cut.ttf, finer and with
chiselled ends, for the oak look): the game's own title lettering, the same
straight knife strokes as the carved signs (scripts/scenery/carved_text.gd),
heavier, with figures and punctuation. No font library needed.
  python -I tools/make_font.py
Small letters are the capitals at LOW size, so mixed text reads as small caps."""
import math, os, random, re, struct

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
EM, U = 1000, 172          # font units, and per grid unit (capitals are 4 high)
THICK, LOW, BEAR, WIDE = 0.76, 0.84, 0.46, 1.3    # WIDE: broader than the signs, to read small

EXTRA = {
    "0": [1.8, [.9, 4, 0, 2.9, 0, 1.1, .9, 0, 1.8, 1.1, 1.8, 2.9, .9, 4]],
    "1": [1.0, [0, 3.0, .8, 4, .8, 0]],
    "2": [1.8, [0, 3.1, .85, 4, 1.7, 2.9, 0, .1, 1.8, .2]],
    "3": [1.7, [0, 3.85, 1.6, 4, .6, 2.4, 1.7, 1.3, .8, 0, 0, .65]],
    "4": [2.0, [1.4, 0, 1.4, 4, 0, 1.25, 2.0, 1.15]],
    "5": [1.7, [1.6, 3.9, .15, 4, 0, 2.3, 1.0, 2.55, 1.7, 1.4, .9, 0, 0, .55]],
    "6": [1.75, [1.45, 4, .3, 2.6, 0, 1.1, .85, 0, 1.75, 1.1, .95, 2.25, .1, 1.5]],
    "7": [1.7, [0, 3.85, 1.7, 4, .6, 0]],
    "8": [1.75, [.88, 2.15, .1, 3.1, .88, 4, 1.65, 3.1, .88, 2.15, 0, 1.05, .88, 0, 1.75, 1.05, .88, 2.15]],
    "9": [1.75, [.3, 0, 1.45, 1.4, 1.75, 2.9, .9, 4, 0, 2.9, .8, 1.75, 1.65, 2.5]],
    ".": [.3, [0, .1, .3, .1]], ",": [.4, [.4, .3, .05, -.6]], ":": [.3, [0, .5, .3, .5], [0, 2.4, .3, 2.4]],
    ";": [.4, [.4, .4, .05, -.5], [.1, 2.4, .4, 2.4]], "!": [.4, [.25, 4, .15, 1.4], [.05, .1, .35, .1]],
    "?": [1.6, [0, 3.2, .8, 4, 1.6, 3.1, .75, 2.1, .75, 1.35], [.6, .1, .9, .1]],
    "'": [.3, [.2, 4, .05, 3.0]], '"': [.9, [.2, 4, .1, 3.0], [.9, 4, .8, 3.0]],
    "(": [.8, [.8, 4.3, 0, 3, 0, 1, .8, -.3]], ")": [.8, [0, 4.3, .8, 3, .8, 1, 0, -.3]],
    "-": [1.1, [0, 1.95, 1.1, 2.05]], "+": [1.6, [0, 2, 1.6, 2], [.8, 2.9, .8, 1.1]], "=": [1.5, [0, 2.6, 1.5, 2.6], [0, 1.4, 1.5, 1.4]],
    "/": [1.4, [0, -.2, 1.4, 4.2]], "%": [2.4, [.3, 0, 2.1, 4], [.1, 3.4, .5, 3.4], [1.9, .6, 2.3, .6]],
    "&": [2.1, [2.1, 0, .4, 3.1, .95, 4, 1.45, 3.1, 0, 1.1, .8, 0, 2.0, 1.6]],
    "<": [1.3, [1.3, 3.4, 0, 2, 1.3, .6]], ">": [1.3, [0, 3.4, 1.3, 2, 0, .6]],
    "\u00b7": [.3, [0, 2, .3, 2]], "\u00b0": [.8, [.4, 4, 0, 3.6, .4, 3.2, .8, 3.6, .4, 4]], "#": [1.9, [.5, .3, .8, 3.7], [1.2, .3, 1.5, 3.7], [0, 1.4, 1.8, 1.5], [.1, 2.6, 1.9, 2.7]],
    "\u25b6": [1.6, [.2, 3.4, 1.4, 2, .2, .6, .2, 3.4]], "\u25bc": [2.0, [.1, 3.0, 1.9, 3.0, 1.0, 1.2, .1, 3.0]],
}


def capitals():
    src = open(os.path.join(ROOT, "scripts/scenery/carved_text.gd"), encoding="utf-8").read()
    out = {}
    for m in re.finditer(r'^\t"([A-Z])": (\[.*\]),$', src, re.M):
        out[m.group(1)] = eval(m.group(2), {"__builtins__": {}})
    assert len(out) == 26
    return out


def outline(g, scale, seed, cut):
    rng = random.Random(seed)
    contours = []
    for line in g[1:]:
        line = [v * WIDE if j % 2 == 0 else v for j, v in enumerate(line)]
        for i in range(0, len(line) - 2, 2):
            ax, ay, bx, by = line[i:i + 4]
            d = math.hypot(bx - ax, by - ay)
            dx, dy = (bx - ax) / d, (by - ay) / d
            t = (.5 if cut else THICK) / 2 / (scale ** .35)
            ext = min(t * .8, .34)
            ax, ay, bx, by = ax - dx * ext, ay - dy * ext, bx + dx * ext, by + dy * ext
            k = rng.uniform(.84, .98)    # a knife cut is wider where it starts
            sx, sy = -dy * t, dx * t
            if cut:     # a chisel's stroke: wide at both ends, narrow between
                ex, ey, w, n = dx * .13, dy * .13, 1.32, .82
                mx, my, qx, qy = ax + (bx - ax) * .3, ay + (by - ay) * .3, ax + (bx - ax) * .7, ay + (by - ay) * .7
                up = [(ax + sx * w - ex, ay + sy * w - ey), (mx + sx * n, my + sy * n), (qx + sx * n, qy + sy * n), (bx + sx * w + ex, by + sy * w + ey)]
                dn = [(bx - sx * w + ex, by - sy * w + ey), (qx - sx * n, qy - sy * n), (mx - sx * n, my - sy * n), (ax - sx * w - ex, ay - sy * w - ey)]
                contours.append([(round((x + BEAR) * U * scale), round(y * U * scale)) for x, y in up + dn])
                continue
            pts = [(ax + sx, ay + sy), (bx + sx * k, by + sy * k), (bx - sx * k, by - sy * k), (ax - sx, ay - sy)]
            contours.append([(round((x + BEAR) * U * scale), round(y * U * scale)) for x, y in pts])
    return contours, round((g[0] * WIDE + 2 * BEAR) * U * scale)


def build(path, name, cut=False):
    caps = capitals()
    glyphs, cmap = [([], 500)], {}
    def add(ch, g, scale=1.0):
        cmap[ord(ch)] = len(glyphs)
        glyphs.append(outline(g, scale, ch, cut))
    cmap[32] = len(glyphs); glyphs.append(([], round(1.35 * U)))
    for ch, g in caps.items():
        add(ch, g); add(ch.lower(), g, LOW)
    for ch, g in EXTRA.items():
        add(ch, g)
    glyf, loca, hmtx = b"", [0], b""
    box = [0, 0, 0, 0]; most = 0; mostc = 0
    for cs, adv in glyphs:
        xs = [x for c in cs for x, _ in c]; ys = [y for c in cs for _, y in c]
        hmtx += struct.pack(">Hh", adv, min(xs) if xs else 0)
        if cs:
            b = (min(xs), min(ys), max(xs), max(ys))
            box = [min(box[0], b[0]), min(box[1], b[1]), max(box[2], b[2]), max(box[3], b[3])]
            n = sum(map(len, cs)); most = max(most, n); mostc = max(mostc, len(cs))
            d = struct.pack(">h4h", len(cs), *b); e = -1
            for c in cs:
                e += len(c); d += struct.pack(">H", e)
            d += struct.pack(">H", 0) + b"\x01" * n
            for vals in (xs, ys):
                last = 0
                for v in vals:
                    d += struct.pack(">h", v - last); last = v
            glyf += d + b"\0" * (-len(d) % 4)
        loca.append(len(glyf))
    n = len(glyphs)
    codes = sorted(cmap)
    segs = [(c, c, (cmap[c] - c) & 0xffff) for c in codes] + [(0xffff, 0xffff, 1)]
    sc = len(segs); p = 2 ** int(math.log2(sc))
    sub = struct.pack(">4H", sc * 2, p * 2, int(math.log2(p)), sc * 2 - p * 2)
    sub += b"".join(struct.pack(">H", s[1]) for s in segs) + b"\0\0" + b"".join(struct.pack(">H", s[0]) for s in segs)
    sub += b"".join(struct.pack(">H", s[2]) for s in segs) + b"\0\0" * sc
    sub = struct.pack(">3H", 4, len(sub) + 6, 0) + sub
    names = b""; rec = b""
    for nid, txt in ((1, name), (2, "Regular"), (3, name + " 1"), (4, name), (5, "Version 1.0"), (6, name.replace(" ", "") + "-Regular")):
        e = txt.encode("utf-16-be"); rec += struct.pack(">6H", 3, 1, 0x409, nid, len(e), len(names)); names += e
    asc, desc = 850, -200
    tables = {
        b"OS/2": struct.pack(">HhHHH10hh10sI I I I4sHHHhhhHHIIhhHHH".replace(" ", ""), 4, 600, 700, 5, 0, 650, 600, 0, 75, 650, 600, 0, 350, 50, 250, 0, b"\0" * 10, 1, 0, 0, 0, b"GHLA", 0x40, 32, codes[-1], asc, desc, 0, asc, -desc, 1, 0, round(4 * U * LOW), 4 * U, 0, 32, 1),
        b"cmap": struct.pack(">HHHHI", 0, 1, 3, 1, 12) + sub,
        b"glyf": glyf,
        b"head": struct.pack(">IIIIHHqqhhhhHHhhh", 0x10000, 0x10000, 0, 0x5F0F3CF5, 3, EM, 0, 0, *box, 0, 8, 2, 1, 0),
        b"hhea": struct.pack(">IhhhHhhhhhh4hhH", 0x10000, asc, desc, 0, max(a for _, a in glyphs), 0, 0, box[2], 1, 0, 0, 0, 0, 0, 0, 0, n),
        b"hmtx": hmtx, b"loca": b"".join(struct.pack(">I", v) for v in loca),
        b"maxp": struct.pack(">IHHH11H", 0x10000, n, most, mostc, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0),
        b"name": struct.pack(">HHH", 0, len(rec) // 12, 6 + len(rec)) + rec + names,
        b"post": struct.pack(">IIhhIIIII", 0x30000, 0, -100, 50, 0, 0, 0, 0, 0),
    }
    def csum(b):
        b += b"\0" * (-len(b) % 4)
        return sum(struct.unpack(">%dI" % (len(b) // 4), b)) & 0xffffffff
    k = len(tables); p = 2 ** int(math.log2(k))
    out = struct.pack(">IHHHH", 0x10000, k, p * 16, int(math.log2(p)), k * 16 - p * 16); off = 12 + 16 * k; body = b""
    for tag in sorted(tables):
        d = tables[tag]
        out += tag + struct.pack(">III", csum(d), off + len(body), len(d))
        if tag == b"head": head = off + len(body)
        body += d + b"\0" * (-len(d) % 4)
    f = bytearray(out + body)
    struct.pack_into(">I", f, head + 8, (0xB1B0AFBA - csum(bytes(f))) & 0xffffffff)
    open(path, "wb").write(f)
    print("%s: %d glyphs, %d bytes" % (path, n, len(f)))


build(os.path.join(ROOT, "assets/ui/golfhalla.ttf"), "Golfhalla")
build(os.path.join(ROOT, "assets/ui/golfhalla_cut.ttf"), "Golfhalla Cut", True)
