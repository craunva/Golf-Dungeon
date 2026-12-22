extends SceneTree
## Writes chapter 2's course scene, res://scenery/courses/sky_fleet.tscn (a
## `Course` in the "fleet" style, built by FleetCourse): seven longships of
## the living fleet in a staggered convoy climbing north above the cloud,
## then the sky-harbour's pier and the round Eagle's Field under Golfhalla's
## gate. Running it again overwrites edits made in the editor (move the
## markers there instead once Casey has a look).
##   godot --headless --path . -s res://tools/make_sky_fleet.gd
## Then tools/fit_course.gd -- --chapter=chapter_2 --save puts the holes on the decks.

const OUT := "res://scenery/courses/sky_fleet.tscn"

## [name, kind, x, y, z, forward (deg: 0 north, 90 east, 180 south, 270 west), size, extra]
## A ship's terrace is the part of its deck a hole may use: the hull is 3 m
## wider and 10 m longer. Keep x and z on even metres.
const SHAPES := [
	["Arrival", CourseShape.Kind.ARRIVAL, -10, 0, 84, 0, Vector2(6, 4), {"note": "Aboard at the stern, up out of the cloud"}],
	["Terrace10", CourseShape.Kind.TERRACE, -10, 0, 70, 0, Vector2(8, 22), {"hole": 10, "note": "the first deck: one gust", "dressing": "ship"}],
	["Terrace11", CourseShape.Kind.TERRACE, 10, 2, 50, 0, Vector2(8, 24), {"hole": 11, "note": "round the mast", "dressing": "ship"}],
	["Terrace12", CourseShape.Kind.TERRACE, -12, 4, 26, 0, Vector2(12, 18), {"hole": 12, "note": "the broad knarr: a room of a deck", "dressing": "ship"}],
	["Terrace13", CourseShape.Kind.TERRACE, 8, 6, 4, 0, Vector2(8, 24), {"hole": 13, "note": "a long run to the bow, wind across", "dressing": "ship"}],
	["Terrace14", CourseShape.Kind.TERRACE, 24, 6.5, 2, 180, Vector2(8, 22), {"hole": 14, "note": "lashed alongside: back down to the stern", "dressing": "ship_aft"}],
	["Terrace15", CourseShape.Kind.TERRACE, 42, 8, 6, 0, Vector2(8, 22), {"hole": 15, "note": "head wind up the deck", "dressing": "ship"}],
	["Terrace16", CourseShape.Kind.TERRACE, 38, 10, -36, 0, Vector2(10, 26), {"hole": 16, "note": "the flagship", "dressing": "ship"}],
	["Terrace17", CourseShape.Kind.TERRACE, 30, 12, -78, 0, Vector2(8, 26), {"hole": 17, "note": "up the middle pier through two crosswinds", "dressing": "pier"}],
	["Terrace18", CourseShape.Kind.TERRACE, 30, 12, -106, 0, Vector2(24, 24), {"hole": 18, "note": "the Eagle's Field", "dressing": "field"}],
]


func _init() -> void:
	var c := Course.new()
	c.name = "SkyFleet"
	c.style = "fleet"
	c.area = Rect2(-40, -156, 110, 256)
	c.seed_value = 52
	var shapes := Node3D.new()
	shapes.name = "Shapes"
	c.add_child(shapes)
	shapes.owner = c
	for s in SHAPES:
		var m := CourseShape.new()
		m.name = s[0]
		m.kind = s[1]
		m.position = Vector3(s[2], s[3], s[4])
		# Forward is -Z; a heading of h degrees (clockwise from north) is yaw -h.
		m.rotation.y = deg_to_rad(-float(s[5]))
		m.size = s[6]
		for k in s[7]:
			m.set(k, s[7][k])
		shapes.add_child(m)
		m.owner = c
	var ps := PackedScene.new()
	var err := ps.pack(c)
	print("pack ", error_string(err))
	print("save ", error_string(ResourceSaver.save(ps, OUT)))
	var built := Course.build(c.read_plan(), {"spots": true})
	print("fleet: %d triangles" % int(built.tris))
	for pl in built.planks:
		var a: Vector3 = pl[0]
		var b: Vector3 = pl[1]
		print("gangplank %.1f m long, climbs %.1f m (1 in %.1f)" % [Vector2(b.x - a.x, b.z - a.z).length(), b.y - a.y,
				Vector2(b.x - a.x, b.z - a.z).length() / maxf(absf(b.y - a.y), 0.01)])
	c.free()
	quit(0)
