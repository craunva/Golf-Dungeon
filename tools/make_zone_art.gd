extends SceneTree
## Bakes the two pictures the attack warnings are drawn with (ZonePatch):
##   assets/combat/zone_glyphs.res  4 x 4 hand-chalked glyphs: 14 runes, 2 arrows
##   assets/combat/zone_noise.res   seamless noise for worn edges and smoke
## godot --headless --path . -s res://tools/make_zone_art.gd
## Baked so no hole pays for painting them the first time an enemy attacks.

const CELL := 128
## Strokes on a 4 wide, 6 tall grid, y down.
const RUNES := [
	[[1, 0, 1, 6], [1, 0, 3, 2], [1, 2, 3, 4]],
	[[1, 0, 1, 6], [1, 1, 3, 3], [3, 3, 1, 5]],
	[[1, 0, 1, 6], [3, 0, 3, 6], [1, 2, 3, 4]],
	[[2, 0, 2, 6], [2, 0, 0, 2], [2, 0, 4, 2]],
	[[1, 0, 1, 6], [1, 0, 3, 1], [3, 1, 1, 3], [1, 3, 3, 6]],
	[[0, 1, 4, 5], [4, 1, 0, 5]],
	[[3, 0, 1, 2], [1, 2, 3, 4], [3, 4, 1, 6]],
	[[2, 0, 2, 6], [0, 2, 2, 4], [4, 2, 2, 4]],
	[[2, 0, 2, 6], [1, 2, 3, 4]],
	[[0, 0, 0, 6], [4, 0, 4, 6], [0, 0, 4, 3], [4, 0, 0, 3]],
	[[2, 0, 4, 2], [4, 2, 2, 4], [2, 4, 0, 2], [0, 2, 2, 0], [2, 4, 0, 6], [2, 4, 4, 6]],
	[[1, 0, 1, 6], [1, 0, 3, 2]],
	[[0, 0, 0, 6], [4, 0, 4, 6], [0, 0, 4, 6], [4, 0, 0, 6]],
	[[2, 0, 2, 6], [2, 3, 4, 1], [2, 3, 0, 1]],
	[[2, 0.6, 0.1, 3.4], [2, 0.6, 3.9, 3.4]],
	[[2, 0.4, 0.2, 2.6], [2, 0.4, 3.8, 2.6], [2, 2.9, 0.5, 4.9], [2, 2.9, 3.5, 4.9]],
]


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://assets/combat"))
	var bend := FastNoiseLite.new()
	bend.seed = 11
	bend.frequency = 0.018
	var grit := FastNoiseLite.new()
	grit.seed = 5
	grit.frequency = 0.11
	var img := Image.create(CELL * 4, CELL * 4, false, Image.FORMAT_R8)
	for i in RUNES.size():
		var o := Vector2i(i % 4, i / 4) * CELL
		for y in CELL:
			for x in CELL:
				var g := Vector2(o.x + x, o.y + y)
				# Not one straight stroke: the hand sways.
				var q := Vector2(x, y) + Vector2(bend.get_noise_2dv(g), bend.get_noise_2dv(g + Vector2(900, 300))) * 7.0
				var p := (q - Vector2(CELL, CELL) * 0.5) / 15.0 + Vector2(2, 3)
				var ink := 0.0
				for s: Array in RUNES[i]:
					var a := Vector2(s[0], s[1])
					var b := Vector2(s[2], s[3])
					var t := clampf((p - a).dot(b - a) / (b - a).length_squared(), 0.0, 1.0)
					var half := lerpf(0.62, 0.38, t)   # heavy where the chalk lands, thin where it leaves
					ink = maxf(ink, smoothstep(half, half - 0.16, p.distance_to(a.lerp(b, t))))
				ink *= lerpf(0.45, 1.0, smoothstep(-0.35, 0.05, grit.get_noise_2dv(g)))
				img.set_pixel(o.x + x, o.y + y, Color(ink, 0, 0))
	img.generate_mipmaps()
	print("glyphs ", error_string(ResourceSaver.save(ImageTexture.create_from_image(img), "res://assets/combat/zone_glyphs.res", ResourceSaver.FLAG_COMPRESS)))
	var n := FastNoiseLite.new()
	n.seed = 3
	n.frequency = 0.022
	n.fractal_octaves = 4
	var ni := n.get_seamless_image(256, 256)
	ni.convert(Image.FORMAT_R8)
	ni.generate_mipmaps()
	print("noise ", error_string(ResourceSaver.save(ImageTexture.create_from_image(ni), "res://assets/combat/zone_noise.res", ResourceSaver.FLAG_COMPRESS)))
	quit(0)
