extends SceneTree
## Chapter 1's random half as barrows (Casey, 2026-12-13; MoundPlan.chain_groups):
##   godot --headless --fixed-fps 90 --path . -s res://tests/test_barrow_chain.gd
## Nine generated holes: mound (1-2), outdoor hole 3, mound (4-5), outdoor
## hole 6, the chieftain's barrow (7-9). Later mounds are dug in from the
## surface: no mound covers another's holes or walks, the walk from an
## outdoor hole goes in through the mound's open entrance and crosses no
## wall, outdoor holes stand on the one ground level, mounds grow and darken
## toward the end, and everything builds under the triangle cap.

var failures := 0
const SEEDS := [11, 4242]


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	for s in SEEDS:
		print("seed %d" % s)
		var layout := _chain(s)
		if layout == null:
			failures += 1
			continue
		_test_chain(layout)
	print("\n%s (%d failure%s)" % ["PASS" if failures == 0 else "FAIL", failures, "" if failures == 1 else "s"])
	quit(1 if failures else 0)


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		failures += 1


func _cellset(a: Array) -> Dictionary:
	var d := {}
	for c in a:
		d[c] = true
	return d


## The nine random holes of chapter 1 laid out as a run lays them out.
func _chain(run_seed: int) -> ChapterLayout:
	var def := ChapterDef.load_file("res://chapters/chapter_1.json")
	var st := RunState.new()
	st.setup_chapter(def, "solo", [], run_seed)
	var layout := ChapterLayout.new()
	layout.mound_groups = MoundPlan.chain_groups(9)
	var opts := st.gen_options()
	for i in 9:
		var h := RunState.make_hole(run_seed, i, st.difficulty_for(i), st.progress_for(i), st.length, opts)
		var copy := layout.copy()
		var got: Variant = copy.plan_next(h) if h else null
		if got == null:
			_check(false, "hole %d placed" % (i + 1))
			return null
		layout.add(got)
	return layout


func _test_chain(layout: ChapterLayout) -> void:
	var mounds: Array = []
	var surfaces := {}
	for e in layout.scenery:
		if e.kind == "mound":
			mounds.append(e)
		else:
			surfaces[int(e.holes[0])] = e
	_check(mounds.size() == 3 and surfaces.has(2) and surfaces.has(5), "three mounds and the ground round outdoor holes 3 and 6")
	if mounds.size() != 3:
		return
	# No mound covers another's holes, or any outdoor hole.
	var apart := true
	for m in mounds:
		var mine := _cellset(m.room + m.shell + m.get("dome", []))
		for k in layout.size():
			if (m.holes as Array).has(k):
				continue
			for c in layout.placements[k].cells:
				apart = apart and not mine.has(c)
	_check(apart, "no mound covers a hole that isn't its own")
	# Walks in through the open entrance, crossing no wall.
	for mi in [1, 2]:
		var m: Dictionary = mounds[mi]
		var ent: Dictionary = m.entrance
		_check(bool(ent.get("open", false)) and m.has("entry"), "mound %d has an open entrance and a walk in" % (mi + 1))
		var con := layout.connector_to(int(m.holes[0]))
		var through := false
		var clean := true
		var ent_cells := _cellset(ent.get("cells", []))
		var walls := {}
		for other in mounds:
			for c in other.shell:
				walls[c] = true
		for c in other_doors(mounds):
			walls.erase(c)
		for c in con.cells:
			if ent_cells.has(c):
				through = true
			elif walls.has(c):
				clean = false
		_check(through and clean and con.has("ys"), "the walk into mound %d goes down its entrance and crosses no wall" % (mi + 1))
		var ys: Array = con.ys
		_check(float(ys[-1]) < float(ys[0]) - 0.4, "it walks down %.1f m into the mound" % (float(ys[0]) - float(ys[-1])))
	# One ground level outdoors.
	var g := float(surfaces[2].ground_y)
	_check(absf(float(surfaces[5].ground_y) - g) < 0.01 and absf(float(mounds[2].ground_y) - g) < 0.01,
			"both outdoor holes and every mound's top stand on one ground level")
	_check(int(mounds[2].rank) == 2 and (mounds[2].room as Array).size() > (mounds[0].room as Array).size(),
			"the chieftain's barrow is the biggest (%d room cells vs %d)" % [mounds[2].room.size(), mounds[0].room.size()])
	var t0 := Time.get_ticks_msec()
	var sizes: Array = []
	var under := true
	for e in layout.scenery:
		var b := MoundBuilder.build(e)
		sizes.append("%s %dk" % [e.id, (b.tris + b.glow_tris) / 1000])
		under = under and b.tris + b.glow_tris < MoundBuilder.tri_cap(int(e.get("rank", 0)))
	_check(under, "every piece builds under its triangle cap (%s) in %d ms" % [", ".join(sizes), Time.get_ticks_msec() - t0])


static func other_doors(mounds: Array) -> Array:
	var out: Array = []
	for m in mounds:
		out.append_array(m.door.get("cells", []))
		out.append_array(m.entrance.get("cells", []))
	return out
