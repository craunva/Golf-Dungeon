extends SceneTree
## Writes the bonus chapter's course scene, res://scenery/courses/aegir_reef.tscn
## (a `Course` in the "seabed" style): the sea floor under Aegir's hall, from
## the last sunken barrow down past the whale, the wreck and the kelp beds to
## his brewing kettle. Running it again overwrites edits made in the editor
## (move the markers there instead once Casey has a look).
##   godot --headless --path . -s res://tools/make_aegir_reef.gd
## Then tools/fit_course.gd -- --chapter=bonus_drowned_hall --save puts the holes on the terraces.

const OUT := "res://scenery/courses/aegir_reef.tscn"

## [name, kind, x, y, z, forward (deg: 0 north, 90 east, 180 south, 270 west), size, extra]
const SHAPES := [
	["Arrival", CourseShape.Kind.ARRIVAL, -30, 10.5, -60, 135, Vector2(10, 8), {"note": "Out of the last sunken barrow"}],
	["Terrace10", CourseShape.Kind.TERRACE, -16, 10.5, -46, 90, Vector2(12, 14), {"hole": 10, "note": "Ran's net", "dressing": "kelp_ring"}],
	["Terrace11", CourseShape.Kind.TERRACE, 2, 10, -40, 180, Vector2(10, 18), {"hole": 11, "note": "through the kelp beds"}],
	["Terrace12", CourseShape.Kind.TERRACE, -16, 9.5, -22, 180, Vector2(12, 14), {"hole": 12, "note": "under the whale's ribs", "dressing": "ribs"}],
	["Terrace13", CourseShape.Kind.TERRACE, 2, 9, -14, 90, Vector2(18, 18), {"hole": 13, "note": "the undertow"}],
	["Terrace14", CourseShape.Kind.TERRACE, 22, 8.5, 0, 180, Vector2(8, 16), {"hole": 14, "note": "the wreck of our ship", "dressing": "wreck,figurehead"}],
	["Terrace15", CourseShape.Kind.TERRACE, 6, 7.5, 14, 270, Vector2(10, 18), {"hole": 15, "note": "the tide gates", "dressing": "anchor"}],
	["Terrace16", CourseShape.Kind.TERRACE, -14, 7, 22, 180, Vector2(10, 14), {"hole": 16, "note": "down into Aegir's cellar"}],
	["Terrace17", CourseShape.Kind.TERRACE, 0, 6, 36, 90, Vector2(12, 14), {"hole": 17, "note": "Ran's drowned crew", "dressing": "kelp_ring"}],
	["Terrace18", CourseShape.Kind.TERRACE, 20, 5.5, 40, 90, Vector2(10, 24), {"hole": 18, "note": "up Aegir's kettle", "dressing": "kettle"}],
	["MoundWest", CourseShape.Kind.MOUND, -36, 9.5, -24, 90, Vector2(16, 16), {"height": 6.0}],
	["MoundEast", CourseShape.Kind.MOUND, 34, 8, -30, 270, Vector2(18, 18), {"height": 7.0}],
	["MoundSouth", CourseShape.Kind.MOUND, -30, 6, 46, 45, Vector2(14, 14), {"height": 5.0}],
]


func _init() -> void:
	var c := Course.new()
	c.name = "AegirReef"
	c.style = "seabed"
	c.area = Rect2(-50, -76, 100, 136)
	c.north_z = -70.0
	c.top_y = 11.5
	c.shore_z = 90.0
	c.shore_y = 3.0
	c.valley_x = 0.0
	c.half_width = 44.0
	c.side_rise = 0.12
	c.seed_value = 41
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
	c.free()
	quit(0)
