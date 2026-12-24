class_name CarvedText
extends RefCounted
## Words cut into wood or stone: capitals made of straight knife strokes, no
## curves, a little uneven, written into a PaletteMesher's own mesh (no font,
## no extra draw call). `xf`'s +x runs along the line, +y up, +z out of the
## face; the text is centred on its origin.

## Strokes of each letter on a grid 4 high: [width, polyline, polyline...].
const GLYPHS := {
	"A": [2.0, [0, 0, 1, 4, 2, 0], [0.45, 1.75, 1.6, 1.35]],
	"B": [1.9, [0, 0, 0, 4, 1.6, 3.1, 0, 2.15, 1.9, 1.05, 0, 0]],
	"C": [1.8, [1.8, 3.3, 0.95, 4, 0, 2.9, 0, 1.1, 0.95, 0, 1.8, 0.7]],
	"D": [1.9, [0, 0, 0, 4, 1.9, 2.7, 1.9, 1.3, 0, 0]],
	"E": [1.6, [1.6, 3.8, 0, 4, 0, 0, 1.6, 0.15], [0, 2.1, 1.25, 1.95]],
	"F": [1.6, [0, 0, 0, 4, 1.6, 3.75], [0, 2.3, 1.25, 2.1]],
	"G": [1.95, [1.8, 3.3, 0.95, 4, 0, 2.9, 0, 1.1, 0.95, 0, 1.95, 0.8, 1.95, 1.95, 1.1, 1.95]],
	"H": [1.9, [0, 0, 0, 4], [1.9, 0, 1.9, 4], [0, 2.4, 1.9, 1.75]],
	"I": [0.0, [0, 0, 0, 4]],
	"J": [1.3, [1.3, 4, 1.3, 1, 0.65, 0, 0, 0.7]],
	"K": [1.8, [0, 0, 0, 4], [1.7, 4, 0, 1.9, 1.8, 0]],
	"L": [1.5, [0, 4, 0, 0, 1.5, 0.2]],
	"M": [2.4, [0, 0, 0.1, 4, 1.2, 1.7, 2.3, 4, 2.4, 0]],
	"N": [1.9, [0, 0, 0, 4, 1.9, 0, 1.9, 4]],
	"O": [2.0, [1, 4, 0, 2.8, 0, 1.2, 1, 0, 2, 1.2, 2, 2.8, 1, 4]],
	"P": [1.7, [0, 0, 0, 4, 1.7, 2.95, 0, 1.85]],
	"Q": [2.0, [1, 4, 0, 2.8, 0, 1.2, 1, 0, 2, 1.2, 2, 2.8, 1, 4], [1.2, 1.1, 2.1, -0.3]],
	"R": [1.8, [0, 0, 0, 4, 1.7, 3, 0, 2, 1.8, 0]],
	"S": [1.7, [1.7, 3.3, 0.85, 4, 0, 3.05, 1.7, 1.15, 0.85, 0, 0, 0.75]],
	"T": [2.0, [0, 3.8, 2, 4], [1, 3.9, 1, 0]],
	"U": [1.9, [0, 4, 0, 1.1, 0.95, 0, 1.9, 1.1, 1.9, 4]],
	"V": [2.0, [0, 4, 1, 0, 2, 4]],
	"W": [2.7, [0, 4, 0.6, 0, 1.35, 2.7, 2.1, 0, 2.7, 4]],
	"X": [1.9, [0, 0, 1.9, 4], [0, 4, 1.9, 0]],
	"Y": [2.0, [0, 4, 1, 1.9, 2, 4], [1, 1.9, 1, 0]],
	"Z": [1.8, [0, 3.85, 1.8, 4, 0, 0, 1.8, 0.15]],
}
const GAP := 0.95      # between letters, grid units
const SPACE := 1.6
const THICK := 0.46    # stroke width, grid units


## How long `text` runs (m) at letter height `h`.
static func width(text: String, h: float) -> float:
	var w := 0.0
	for ch in text.to_upper():
		w += (SPACE if not GLYPHS.has(ch) else float(GLYPHS[ch][0])) + GAP
	return maxf(w - GAP, 0.0) * h / 4.0


static func write(pm: PaletteMesher, xf: Transform3D, text: String, h: float, key := "gold", tone := 0) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(text)
	var u := h / 4.0
	var x := -width(text, h) / 2.0 / u
	var n := xf.basis.z.normalized()
	for ch in text.to_upper():
		if not GLYPHS.has(ch):
			x += SPACE + GAP
			continue
		var g: Array = GLYPHS[ch]
		var lift := rng.randf_range(-0.12, 0.12)
		for s in range(1, g.size()):
			var line: Array = g[s]
			for i in range(0, line.size() - 2, 2):
				var a := Vector2(x + float(line[i]), float(line[i + 1]) - 2.0 + lift)
				var b := Vector2(x + float(line[i + 2]), float(line[i + 3]) - 2.0 + lift)
				var d := (b - a).normalized()
				var side := Vector2(-d.y, d.x) * THICK / 2.0
				a -= d * THICK * 0.3
				b += d * THICK * 0.3
				# A knife cut: wider where it starts than where it ends.
				var k := rng.randf_range(0.72, 0.95)
				# Each stroke a hair above the last, so crossings don't flicker.
				var z := 0.0015 + 0.0002 * (s + i)
				var pts := []
				for q: Vector2 in [a - side, b - side * k, b + side * k, a + side]:
					pts.append(xf * Vector3(q.x * u, q.y * u, z))
				pm.face(pts, n, key, tone)
		x += float(g[0]) + GAP
