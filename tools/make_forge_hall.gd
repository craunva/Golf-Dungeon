extends SceneTree
## Writes chapter 5's course scene, res://scenery/courses/forge_hall.tscn (a
## `Course` in the "forge" style, built by ForgeCourse), and puts the
## chapter's handcrafted holes on it (chapters/chapter_5.json arrangement).
##   godot --headless --path . -s res://tools/make_forge_hall.gd
## Run it after tools/make_club_forge.gd and make_forge_masters_floor.gd
## change a hole's size. Running it again overwrites edits made to the scene
## or the arrangement by hand.
##
## The way through the hall: in at the south end high over the lake, down
## the east side, west along the bellows, round the horseshoe, down the slag
## run on the west wall, back east past the two fires and the smithy floor,
## up the long pier and onto the Forge-Master's floor at the north end.

const OUT := "res://scenery/courses/forge_hall.tscn"
const CHAPTER := "res://chapters/chapter_5.json"
## Each hole: its tee's place on the course (x and z even; y the floor under
## its lowest green, on a half metre) and its quarter turns (0 the hole's -Z
## is north, 1 west, 2 south, 3 east).
const PLACES := {
	10: [Vector3(0, 9, 60), 0, "one hammer", "arrival"],
	11: [Vector3(16, 8.5, 50), 0, "three belts", ""],
	12: [Vector3(12, 8, 28), 1, "bellows along the open side", ""],
	13: [Vector3(-14, 7, 24), 0, "round the horseshoe, or over the gap", ""],
	14: [Vector3(-36, 5.5, 28), 0, "downhill to a hammer", ""],
	15: [Vector3(-30, 5, 2), 3, "two hammers or a belt", ""],
	16: [Vector3(-8, 4.5, 0), 3, "the smiths", ""],
	17: [Vector3(16, 4, 0), 0, "four hammers in cadence", ""],
	18: [Vector3(16, 3.5, -34), 0, "the Forge-Master", "master"],
}
const BOSS_SIZE := Vector2(24, 24)


func _init() -> void:
	var def := ChapterDef.load_file(CHAPTER)
	var holes := def.load_holes()
	var c := Course.new()
	c.name = "ForgeHall"
	c.style = "forge"
	c.seed_value = 41
	var shapes := Node3D.new()
	shapes.name = "Shapes"
	c.add_child(shapes)
	shapes.owner = c
	var entries: Array = []
	var area := Rect2(16, -34, 1, 1)
	for n in PLACES:
		var at: Vector3 = PLACES[n][0]
		var rot: int = PLACES[n][1]
		var h: HoleData = holes[n - 10]
		var entry := {"offset": Vector3i(roundi(at.x / 2.0), roundi(at.y / 0.5), roundi(at.z / 2.0)), "rot": rot}
		entries.append(entry)
		var box := Rect2(at.x, at.z, 0, 0)
		if h:
			for cell in ChapterLayout.footprint(ChapterLayout.placed(h, entry.offset, rot)):
				box = box.expand(Vector2(cell) * 2.0 - Vector2.ONE).expand(Vector2(cell) * 2.0 + Vector2.ONE)
		else:
			box = Rect2(at.x - BOSS_SIZE.x / 2.0, at.z - BOSS_SIZE.y, BOSS_SIZE.x, BOSS_SIZE.y)
		area = area.merge(box)
		var m := CourseShape.new()
		m.name = "Terrace%d" % n
		m.kind = CourseShape.Kind.TERRACE
		m.position = Vector3(box.get_center().x, at.y, box.get_center().y)
		m.rotation.y = rot * PI / 2.0
		m.size = box.size if rot % 2 == 0 else Vector2(box.size.y, box.size.x)
		m.hole = n
		m.note = PLACES[n][2]
		m.dressing = PLACES[n][3]
		shapes.add_child(m)
		m.owner = c
	var arr := CourseShape.new()
	arr.name = "Arrival"
	arr.kind = CourseShape.Kind.ARRIVAL
	arr.position = (PLACES[10][0] as Vector3) + Vector3(0, 0, 4)
	arr.size = Vector2(6, 4)
	arr.note = "In by the south door"
	shapes.add_child(arr)
	arr.owner = c
	c.area = area.grow(9.0)
	var ps := PackedScene.new()
	print("pack ", error_string(ps.pack(c)))
	print("save ", error_string(ResourceSaver.save(ps, OUT)), "  area ", c.area)
	if not holes.has(null):
		def.arrangement = ChapterArrangement.from_array(entries.map(func(e): return {"offset": [e.offset.x, e.offset.y, e.offset.z], "rot": e.rot}))
		var result := def.arrangement.plan(holes, 10)
		for p in result.problems:
			print("problem: ", p.text)
		print("arrangement: ", error_string(def.save_arrangement(def.arrangement)))
		var placed: Array = []
		for k in 9:
			placed.append(ChapterLayout.placed(holes[k], entries[k].offset, entries[k].rot))
		var t := Time.get_ticks_msec()
		var pads := Course.pads_from(placed)
		var t2 := Time.get_ticks_msec()
		var built := Course.build(c.read_plan(), {"pads": pads})
		print("forge hall: %d triangles, pads %d ms, built in %d ms, lake at %.2f" % [int(built.tris), t2 - t, Time.get_ticks_msec() - t2, float(built.lake.y)])
		for pl in built.planks:
			var a: Vector3 = pl[0]
			var b: Vector3 = pl[1]
			var long := Vector2(b.x - a.x, b.z - a.z).length()
			print("bridge %.1f m long, climbs %.1f m (1 in %.1f)" % [long, b.y - a.y, long / maxf(absf(b.y - a.y), 0.01)])
	c.free()
	quit(0)
