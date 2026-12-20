extends SceneTree
## Writes the nine handcrafted holes of the bonus chapter "The Drowned Hall"
## (holes 10-18) into res://holes/deep, and checks them. Same switches as
## tools/make_chapter1.gd, whose helpers and physics checks it borrows:
##   godot --headless --fixed-fps 90 --path . -s res://tools/make_bonus_deep.gd
##   ... -- --only=10,14    only these holes      ... -- --bot   the physics bot plays each
## Running it again overwrites hand edits to these holes.
##
## The story (Claude's bonus chapter experiment for Casey, 2026-12-20): on
## the way to Golfhalla the golfers' ship is caught in Ran's net and dragged
## to the sea floor, where her husband Aegir brews ale for the gods in a hall
## lit by gold instead of fire. The darkness has soured his brew. Golf down
## through the drowned barrows (the random half), across the sea floor past
## the wreck and the kelp, and up the side of Aegir's great kettle.
##
## The arc: 10 a net of floats to bank round (par 2), 11 two lanes through
## the kelp, slow and sure or fast and bumpy (3), 12 the Whale Road, a long
## banked U over three humps (3), 13 Undertow, currents (pipes) that carry
## you on or back (3), 14 the wreck's open deck (3), 15 Tide Gates, three
## sliding walls like waves and a gate (3), 16 down a ledge into Aegir's
## cellar among the barrels (3), 17 the drowned draugr (4, clear either),
## 18 up Aegir's kettle with his cook rolling barrels down the slope (4).

const DIR := "res://holes/deep"
const C1 := preload("res://tools/make_chapter1.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var only: PackedStringArray = []
	var flags := {}
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			only = a.trim_prefix("--only=").split(",", false)
		elif a.begins_with("--"):
			flags[a.trim_prefix("--")] = true
	var holes := make_all()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DIR))
	for n in holes:
		if not only.is_empty() and not str(n) in only:
			continue
		var h: HoleData = holes[n]
		var rep := HoleValidator.check(h, false)
		var strict := HoleValidator.check(h, true)
		var err := h.save_json(path_of(h))
		print("%d %s: par %d, saved %s, valid %s %s, strict notes %s %s" % [n, h.hole_name, h.par, error_string(err), rep.ok, rep.errors, strict.errors, strict.warnings])
	for n in holes:
		if not only.is_empty() and not str(n) in only:
			continue
		var h: HoleData = holes[n]
		if flags.has("bot"):
			var old := HoleBot.speed_up(8)
			var bot := HoleBot.new()
			root.add_child(bot)
			var res: Dictionary = await bot.play(h, h.par + 3)
			bot.queue_free()
			HoleBot.restore(old)
			var line := ""
			for s in res.shots:
				line += " (%.1f,%.1f)@%.1f%s" % [s.rest.x, s.rest.z, s.speed, " FELL" if s.fell else ""]
			print("  bot %d: %s in %d, par %d %s |%s" % [n, "holed" if res.ok else "FAILED", res.strokes, h.par, res.reason, line])
	quit(0)


static func path_of(h: HoleData) -> String:
	return "%s/%s.json" % [DIR, h.id.replace("-", "_")]


static func make_all() -> Dictionary:
	return {10: rans_net(), 11: kelp_lanes(), 12: whale_road(), 13: undertow(), 14: wreck(),
			15: tide_gates(), 16: aegirs_cellar(), 17: drowned_draugr(), 18: aegirs_kettle()}


# --- Helpers (chapter 1's, with the sea theme) ----------------------------------

static func _new(id: String, title: String, par: int) -> HoleEdit:
	var ed: HoleEdit = C1._new(id, title, par)
	ed.hole.theme = "deep"
	ed.hole.enclosure = "open_sky"   # the surface far above
	ed.hole.scenery = ""
	ed.hole.author = "Claude for Casey (bonus chapter)"
	return ed


static func _tile(ed: HoleEdit, t: String, x: int, z: int, y := 0, r := 0) -> void:
	C1._tile(ed, t, x, z, y, r)


static func _room(ed: HoleEdit, x0: int, x1: int, z0: int, z1: int, y := 0) -> void:
	C1._room(ed, x0, x1, z0, z1, y)


static func _obj(ed: HoleEdit, type: String, xz: Vector2, r := 0.0, params := {}) -> int:
	return C1._obj(ed, type, xz, r, params)


static func _rail(ed: HoleEdit, a: Vector2, b: Vector2) -> void:
	C1._rail(ed, a, b)


static func _arc(centre: Vector2, r: float, a0: float, a1: float, n: int) -> PackedVector2Array:
	return C1._arc(centre, r, a0, a1, n)


static func _bank(ed: HoleEdit, points: PackedVector2Array, bank_h := 0.25, bank_w := 0.45, hint := NAN) -> int:
	return C1._bank(ed, points, bank_h, bank_w, hint)


static func _finish(ed: HoleEdit) -> HoleData:
	return C1._finish(ed)


# --- 10. Ran's Net (par 2): bank round the net's floats ------------------------
## A 3 x 3 hall behind a funnel. Four floats of Ran's net stand in a diamond
## between the tee and the cup in the far west corner: go round them off the
## east rail, or thread the gap.
static func rans_net() -> HoleData:
	var ed := _new("b1-10-rans-net", "Ran's Net", 2)
	_tile(ed, "tee", 0, 0)
	_tile(ed, "funnel", 0, -1)
	_room(ed, -1, 1, -2, -4)
	ed.erase_at(Vector2i(-1, -4))
	_tile(ed, "room_cup", -1, -4)
	for p in [Vector2(-0.9, -5.4), Vector2(0.0, -6.3), Vector2(-1.8, -6.3), Vector2(-0.9, -7.2)]:
		_obj(ed, "pillar", p, 0, {"radius": 0.14})
	_obj(ed, "rock", Vector2(1.4, -8.0), 0, {"radius": 0.2})
	_obj(ed, "torch", Vector2(-2.9, -3.1))
	_obj(ed, "torch", Vector2(2.9, -9.0))
	_obj(ed, "bones", Vector2(2.4, -3.6), 70)
	return _finish(ed)


# --- 11. Kelp Lanes (par 3): slow and sure, or fast and bumpy -------------------
## Two lanes through the kelp from one hall to the next: the west lane is a
## chicane, the east lane three rows of sand ripples (rollers and a hump).
static func kelp_lanes() -> HoleData:
	var ed := _new("b1-11-kelp-lanes", "Kelp Lanes", 3)
	_tile(ed, "tee", 0, 0)
	_room(ed, -1, 1, -1, -1)
	_tile(ed, "straight", -1, -2)
	_tile(ed, "chicane", -1, -3)
	_tile(ed, "straight", -1, -4)
	_tile(ed, "rollers", 1, -2)
	_tile(ed, "hump", 1, -3)
	_tile(ed, "rollers", 1, -4)
	_room(ed, -1, 1, -5, -6)
	ed.erase_at(Vector2i(0, -6))
	_tile(ed, "room_cup", 0, -6)
	_obj(ed, "rock", Vector2(0.0, -10.2), 0, {"radius": 0.22})
	_obj(ed, "torch", Vector2(-2.9, -1.1))
	_obj(ed, "torch", Vector2(2.9, -12.9))
	_obj(ed, "urn", Vector2(-2.7, -12.7))
	return _finish(ed)


# --- 12. The Whale Road (par 3): a long banked U over the whale's back -----------
## Free floor from the tee north, round a wide banked turn to the east and
## back south to the cup, with three humps like a whale surfacing.
static func whale_road() -> HoleData:
	var ed := _new("b1-12-whale-road", "The Whale Road", 3)
	_tile(ed, "tee", 0, 0)
	var half := 0.85
	var c := Vector2(2.5, -5.0)
	var r := 2.5
	var outer := PackedVector2Array([Vector2(-half, -1.0)])
	var inner := PackedVector2Array([Vector2(half, -1.0)])
	outer.append_array(_arc(c, r + half, PI, TAU, 24))
	inner.append_array(_arc(c, r - half, PI, TAU, 24))
	outer.append(Vector2(5.0 + half, -1.2))
	inner.append(Vector2(5.0 - half, -1.2))
	inner.reverse()
	var poly := outer.duplicate()
	poly.append_array(inner)
	ed.fill_shape(poly, 0.0, false, 0, true)
	# Three humps: up the first straight, on the top of the turn, and on the way back.
	var humps := [[Vector2(0.0, -2.8), 0.07], [Vector2(2.5, -5.0 - r), 0.05], [Vector2(5.0, -3.6), 0.06]]
	for q in ed.hole.sculpt:
		var cs := Sculpt.corners(Vector2i(q.x, q.z))
		var hh := []
		for k in 4:
			var p: Vector2 = cs[k]
			var y := 0.0
			for hp in humps:
				var d := p.distance_to(hp[0])
				if d < 0.9:
					y = maxf(y, float(hp[1]) * cos(d / 0.9 * PI * 0.5))
			hh.append(snappedf(maxf(y, 0.0), 0.001))
		q.h = hh
	ed._invalidate()
	_bank(ed, _arc(c, r + half - 0.06, PI - 0.05, TAU + 0.05, 20), 0.24, 0.45, 0.0)
	# Close the far end past the cup.
	ed.add_curve_wall(PackedVector2Array([Vector2(5.0 - half + 0.05, -2.6), Vector2(5.0 - half + 0.05, -1.25),
			Vector2(5.0 + half - 0.05, -1.25), Vector2(5.0 + half - 0.05, -2.6)]), false, 0.0)
	ed.hole.add_object("cup", 2, 0, -1, 0, {"offset": [1.0, -0.2]})
	_obj(ed, "torch", Vector2(-0.9, 0.9))
	_obj(ed, "torch", Vector2(2.5, -3.4))
	_obj(ed, "bones", Vector2(2.4, -1.6), 20)
	return _finish(ed)


# --- 13. Undertow (par 3): ride the right current -----------------------------
## Down a ramp from the tee terrace into a pool with two currents (pipes):
## the one by the gold candles carries you into the cup room, the one by the
## skull sweeps you back to the foot of the ramp. Or take the long corridor
## round to the east.
static func undertow() -> HoleData:
	var ed := _new("b1-13-undertow", "Undertow", 3)
	_room(ed, 0, 1, 0, -1, 1)
	_obj(ed, "tee_spot", Vector2(0.0, 0.4))
	_tile(ed, "ramp", 0, -3, 0, 180)
	_room(ed, -1, 1, -4, -5)
	_tile(ed, "straight", 2, -4, 0, 90)
	_tile(ed, "straight", 3, -4, 0, 90)
	_tile(ed, "curve", 4, -4, 0, 180)
	_tile(ed, "straight", 4, -5)
	_room(ed, 3, 4, -6, -7)
	ed.erase_at(Vector2i(3, -7))
	_tile(ed, "room_cup", 3, -7)
	var good := _obj(ed, "pipe", Vector2(1.6, -9.9))
	var why := ed.set_pipe_exit(good, Vector2(8.2, -12.0), 45)
	if why != "":
		push_error("good current exit: " + why)
	ed.hole.objects[good].params.speed = 1.6
	var bad := _obj(ed, "pipe", Vector2(-1.8, -9.6))
	why = ed.set_pipe_exit(bad, Vector2(0.0, -7.6), 0)
	if why != "":
		push_error("back current exit: " + why)
	_obj(ed, "candles", Vector2(2.4, -10.5))
	_obj(ed, "skull", Vector2(-2.5, -10.4), 200)
	_obj(ed, "torch", Vector2(-0.9, 0.9))
	_obj(ed, "torch", Vector2(8.9, -10.9))
	_obj(ed, "rock", Vector2(-2.4, -7.6), 0, {"radius": 0.2})
	return _finish(ed)


# --- 14. The Wreck (par 3): the open deck of a sunken longship -----------------
## A deck two cells wide with no rails along its sides (over the deep), a
## stove-in plank row, sea chests and barrels to bounce off, the cup at the bow.
static func wreck() -> HoleData:
	var ed := _new("b1-14-wreck", "Wreck of the Sea-Stallion", 3)
	_tile(ed, "tee", 0, 0)
	_room(ed, 0, 1, -1, -5)
	ed.erase_at(Vector2i(1, -3))
	_tile(ed, "crumble", 1, -3)
	ed.erase_at(Vector2i(0, -5))
	_tile(ed, "room_cup", 0, -5)
	for z in range(-1, -6, -1):
		ed.toggle_edge(0, z, "w")
		ed.toggle_edge(1, z, "e")
	_obj(ed, "barrel", Vector2(1.3, -2.6), 0, {"radius": 0.15})
	_obj(ed, "barrel", Vector2(-0.3, -4.9), 0, {"radius": 0.15})
	_obj(ed, "coffin", Vector2(2.2, -7.6), 90)
	_obj(ed, "pillar", Vector2(1.0, -6.2), 0, {"radius": 0.18})   # the mast
	_obj(ed, "crate", Vector2(2.4, -9.0))
	_obj(ed, "torch", Vector2(2.6, -10.7))
	_obj(ed, "torch", Vector2(-0.6, 0.8))
	return _finish(ed)


# --- 15. Tide Gates (par 3): three waves and a gate -----------------------------
## A long lane with three sliding walls rolling across it out of step, like
## waves, round a curve and through a gate into the cup's pool.
static func tide_gates() -> HoleData:
	var ed := _new("b1-15-tide-gates", "Tide Gates", 3)
	_tile(ed, "tee", 0, 0)
	for z in [-1, -2, -3, -4]:
		_tile(ed, "straight", 0, z)
	_tile(ed, "curve", 0, -5)
	_tile(ed, "straight", 1, -5, 0, 90)
	_room(ed, 2, 3, -5, -6)
	ed.erase_at(Vector2i(3, -6))
	_tile(ed, "room_cup", 3, -6)
	for k in 3:
		_obj(ed, "sliding_wall", Vector2(-0.55, -2.6 - 2.0 * k), 0,
				{"travel": 1.1, "period": 3.0, "phase": 0.33 * k, "size": [0.6, 0.15, 0.2]})
	_obj(ed, "gate", Vector2(3.0, -10.0), 90, {"period": 4.0, "width": 1.6})
	_obj(ed, "torch", Vector2(-0.9, 0.9))
	_obj(ed, "torch", Vector2(7.0, -12.9))
	_obj(ed, "rock", Vector2(7.2, -9.0), 0, {"radius": 0.18})
	return _finish(ed)


# --- 16. Aegir's Cellar (par 3): down among the barrels -----------------------
## Off a ledge into the brewer's cellar, a 4 x 3 hall stacked with barrels;
## the cup waits in a bowl in the far corner.
static func aegirs_cellar() -> HoleData:
	var ed := _new("b1-16-aegirs-cellar", "Aegir's Cellar", 3)
	_tile(ed, "tee", 0, 0, 1)
	_tile(ed, "straight", 0, -1, 1)
	_tile(ed, "ledge", 0, -2)
	_room(ed, -1, 2, -3, -5)
	ed.erase_at(Vector2i(2, -5))
	_tile(ed, "bowl", 2, -5)
	ed.hole.add_object("cup", 2, 0, -5, 0, {})
	for p in [Vector2(-1.2, -6.4), Vector2(1.0, -6.0), Vector2(2.8, -6.6), Vector2(0.0, -8.2),
			Vector2(2.2, -8.4), Vector2(-1.6, -9.4), Vector2(1.2, -10.0)]:
		_obj(ed, "barrel", p, 0, {"radius": 0.15})
	_obj(ed, "crate", Vector2(-2.5, -7.8))
	_obj(ed, "crate", Vector2(-2.5, -8.2))
	_obj(ed, "mead_horn", Vector2(4.6, -6.0))
	_obj(ed, "torch", Vector2(-2.9, -5.1))
	_obj(ed, "torch", Vector2(4.9, -6.9))
	return _finish(ed)


# --- 17. The Drowned Draugr (par 4, clear either) --------------------------------
## A wide hall of Ran's drowned crew: a shield wall in front of the cup, a
## caster behind it, a patroller sweeping the middle. Hole out past them or
## knock them all down; a healing spring by the door.
static func drowned_draugr() -> HoleData:
	var ed := _new("b1-17-drowned-draugr", "The Drowned Draugr", 4)
	ed.hole.clear = "either"
	_tile(ed, "tee", 0, 0)
	_tile(ed, "straight", 0, -1)
	_room(ed, -1, 2, -2, -5)
	ed.erase_at(Vector2i(2, -5))
	_tile(ed, "room_cup", 2, -5)
	_rail(ed, Vector2(-3.0, -6.6), Vector2(1.0, -6.6))
	_obj(ed, "patroller", Vector2(1.0, -8.0), 0, {"travel": 2.5})
	_obj(ed, "shield_wall", Vector2(3.0, -8.4), 0)
	_obj(ed, "caster", Vector2(-1.8, -10.0), 20)
	_obj(ed, "slime", Vector2(-1.5, -4.6), 0)
	_obj(ed, "heal_spot", Vector2(1.8, -3.6))
	_obj(ed, "coffin", Vector2(4.4, -4.0), 90)
	_obj(ed, "torch", Vector2(-2.9, -3.1))
	_obj(ed, "torch", Vector2(4.9, -10.9))
	_obj(ed, "skull", Vector2(-2.6, -10.6), 140)
	return _finish(ed)


# --- 18. Aegir's Kettle (par 4): up the side of the great brew -------------------
## Up two gentle slopes and over the bubbling rollers to the kettle's rim,
## a ring round a bowl with the cup in the brew. Aegir's cook stands at the
## back of the rim and rolls barrels down the slope at you every other round.
static func aegirs_kettle() -> HoleData:
	var ed := _new("b1-18-aegirs-kettle", "Aegir's Kettle", 4)
	_tile(ed, "tee", 0, 0)
	_tile(ed, "straight", 0, -1)
	_tile(ed, "ramp_gentle", 0, -2)
	_tile(ed, "rollers", 0, -4, 1)
	_tile(ed, "ramp_gentle", 0, -5, 1)
	_room(ed, -1, 1, -7, -9, 2)
	ed.erase_at(Vector2i(0, -8))
	_tile(ed, "bowl", 0, -8, 2)
	ed.hole.add_object("cup", 0, 2, -8, 0, {})
	_obj(ed, "troll_bowler", Vector2(0.0, -18.6), 0)
	_obj(ed, "brazier", Vector2(-2.4, -14.2))
	_obj(ed, "mead_horn", Vector2(2.4, -14.2))
	_obj(ed, "pillar", Vector2(-2.3, -16.0), 0, {"radius": 0.2})
	_obj(ed, "pillar", Vector2(2.3, -16.0), 0, {"radius": 0.2})
	_obj(ed, "torch", Vector2(-2.9, -18.9))
	_obj(ed, "torch", Vector2(2.9, -18.9))
	_obj(ed, "torch", Vector2(0.9, 0.9))
	return _finish(ed)
