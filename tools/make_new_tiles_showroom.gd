extends SceneTree
## Writes holes/new_tiles_showroom.json: every tile added on 2026-12-03 in a
## playable loop (up the west lane, across, down the east lane to the cup),
## and beside it a yard of their small versions (SmallTiles) to look at.
##   godot --headless --path . -s res://tools/make_new_tiles_showroom.gd

const UP := ["camber", "crown", "hump", "rollers", "bowl", "room_dip", "crumble"]
const DOWN := ["half_gap", "side_pit", "doorway", "split", "chicane", "funnel"]
const SMALL := ["camber", "crown", "hump", "rollers", "bowl", "room_dip", "crumble", "half_gap",
		"side_pit", "doorway", "split", "chicane", "funnel", "diagonal", "curve", "corner",
		"ramp", "hill_e", "mound", "dip", "gap", "pit", "room_cup", "plaza"]


func _initialize() -> void:
	var h := HoleData.new()
	h.id = "new-tiles-showroom"
	h.hole_name = "New Tiles Showroom"
	h.author = "Casey"
	h.add_tile("tee", 0, 0, 0, 0)
	for i in UP.size():
		h.add_tile(UP[i], 0, 0, -1 - i, 0)
	var top := -1 - UP.size()
	h.add_tile("diagonal", 0, 0, top, 0)                                   # in from the south, out east
	h.add_tile("straight", 1, 0, top, 90)
	h.add_tile("corner", 2, 0, top, HoleGenerator.r_for_open("corner", ["w", "s"]))
	for i in DOWN.size():
		h.add_tile(DOWN[i], 2, 0, top + 1 + i, 0)
	h.add_tile("cup", 2, 0, top + 1 + DOWN.size(), 180)
	h.par = 5
	var ed := HoleEdit.new(h)
	# Small tiles yard east of the course: four across, 1.5 m apart.
	for i in SMALL.size():
		var at := Vector2i(24 + (i % 4) * 6, -48 + (i / 4) * 6 + (4 if SMALL[i] == "ramp" else 0))
		if not ed.place_small(SMALL[i], at, 0, 0.0):
			push_warning("could not place small %s" % SMALL[i])
	h.refresh()
	var report := HoleValidator.check(h)
	print("valid: %s %s %s" % [report.ok, report.errors, report.warnings])
	print("planner: %d putts" % HolePlanner.new(h).tee_shots())
	var f := FileAccess.open("res://holes/new_tiles_showroom.json", FileAccess.WRITE)
	f.store_string(h.to_json())
	f.close()
	quit()
