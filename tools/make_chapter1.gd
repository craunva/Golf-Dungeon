extends SceneTree
## Writes the nine handcrafted holes of Chapter 1, "The Barrow" (holes 10-18
## of the chapter), into res://holes/dungeon, and checks them.
##   godot --headless --fixed-fps 90 --path . -s res://tools/make_chapter1.gd
##       writes all nine and prints the validator's report
##   ... -- --only=10,14            only these holes (chapter numbers)
##   ... -- --bot                   also has the physics bot play each (par + 3 strokes)
##   ... -- --solve                 plays each hole's intended line (SOLVES) with real physics
##   ... -- --probe=12 --from=x,z [--aim=x,z] [--span=40] [--astep=2] [--speeds=1:8:0.5]
##       fans putts out from a spot and lists the best ones (holed first, then nearest the aim)
## Running it again overwrites hand edits to these holes.
##
## The arc (Casey, 2026-12-10: quality holes for the polished nine, Walkabout
## feel, no power-ups): 10 a banked U-turn (par 2), 11 up a ramp and off a
## ledge into a bowl (3), 12 two pipes, one good (3), 13 moving parts (3),
## 14 a troll on a bridge with open edges (3), 15 a free-shape S with banked
## bends and open drops (3), 16 a jump shortcut or a long lane (4), 17 a
## combat switchback (4, clear either), 18 the finale (5).

const DIR := "res://holes/dungeon"

## Intended lines, per chapter hole: shots in order. "aim" is a hole point
## to putt at (or "deg": compass heading, 0 = north, 90 = east), "v" the
## speed in m/s, "wait" seconds to wait before the putt (moving parts).
## No "v": the speed that rolls to the aim plus "past" metres (default 0.3).
## "cup": aim at the cup. "sync": [period, t]: putt when the moving-part
## clock is at t seconds into its period.
const SOLVES := {
	10: [{"deg": 6.0, "v": 7.0}, {"cup": true}],
	11: [{"aim": Vector2(0.5, -7.5), "v": 6.0}, {"cup": true, "v": 4.0}, {"cup": true}],
	12: [{"aim": Vector2(2.3, -2.3), "v": 3.05}, {"cup": true}, {"cup": true}],
	13: [{"sync": [4.0, 0.2], "aim": Vector2(-1.0, -6.2)}, {"sync": [4.0, 2.4], "cup": true, "v": 3.2}, {"cup": true}, {"cup": true}],
	14: [{"aim": Vector2(1.2, -9.0)}, {"cup": true}, {"cup": true}],
	15: [{"deg": -2.0, "v": 7.0}, {"cup": true}, {"cup": true}],
	16: [{"aim": Vector2(-2.0, -4.3)}, {"deg": 0.0, "v": 7.0}, {"cup": true}, {"cup": true}],
	18: [{"deg": 11.3, "v": 7.0}, {"deg": 85.0, "v": 6.5}, {"sync": [4.0, 0.7], "aim": Vector2(6.6, -15.3)}, {"cup": true}, {"cup": true}],
	17: [{"aim": Vector2(1.5, -6.0)}, {"aim": Vector2(-1.6, -9.6)}, {"cup": true}, {"cup": true}],
}

var _worlds: Array = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := {"only": "", "probe": "", "from": "", "aim": "", "span": "40", "astep": "2", "speeds": "1:8:0.5"}
	var flags := {}
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--") and a.contains("="):
			var kv := a.trim_prefix("--").split("=", true, 1)
			args[kv[0]] = kv[1]
		elif a.begins_with("--"):
			flags[a.trim_prefix("--")] = true
	var holes := make_all()
	var only: PackedStringArray = args.only.split(",", false)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DIR))
	for n in holes:
		if not only.is_empty() and not str(n) in only:
			continue
		var h: HoleData = holes[n]
		var rep := HoleValidator.check(h, false)
		var strict := HoleValidator.check(h, true)
		var err := h.save_json(path_of(n, h))
		print("%d %s: par %d, saved %s, valid %s %s, strict notes %s %s" % [n, h.hole_name, h.par, error_string(err), rep.ok, rep.errors, strict.errors, strict.warnings])
	if args.probe != "":
		var n := int(args.probe)
		await _probe(holes[n], args)
		quit(0)
		return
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
		if flags.has("solve") and SOLVES.has(n):
			await _solve(n, h)
	quit(0)


static func path_of(n: int, h: HoleData) -> String:
	return "%s/%s.json" % [DIR, h.id.replace("-", "_")]


static func make_all() -> Dictionary:
	return {10: longship(), 11: barrow_steps(), 12: rune_pipes(), 13: portcullis(), 14: troll_bridge(),
			15: serpent(), 16: valkyrie_leap(), 17: draugr_crypt(), 18: golfhalla()}


# --- Helpers -----------------------------------------------------------------

static func _new(id: String, title: String, par: int) -> HoleEdit:
	var ed := HoleEdit.new(HoleData.new())
	ed.hole.id = id
	ed.hole.hole_name = title
	ed.hole.author = "Claude for Casey"
	ed.hole.par = par
	ed.hole.scenery = "barrow"
	ed.hole.tiles.clear()
	ed.hole.objects.clear()
	return ed


static func _tile(ed: HoleEdit, t: String, x: int, z: int, y := 0, r := 0) -> void:
	if not ed.place_tile(t, x, y, z, r):
		push_error("could not place %s at %d,%d" % [t, x, z])


static func _room(ed: HoleEdit, x0: int, x1: int, z0: int, z1: int, y := 0) -> void:
	for x in range(x0, x1 + 1):
		for z in range(mini(z0, z1), maxi(z0, z1) + 1):
			_tile(ed, "plaza", x, z, y)


## An object at hole point xz (no snapping), turned r degrees, with params.
static func _obj(ed: HoleEdit, type: String, xz: Vector2, r := 0.0, params := {}) -> int:
	var i := ed.place_object(type, xz, r, false)
	if i < 0:
		push_error("could not place %s at %s" % [type, xz])
		return i
	for k in params:
		ed.hole.objects[i].params[k] = params[k]
	return i


## A freestanding rail from a to b (hole metres).
static func _rail(ed: HoleEdit, a: Vector2, b: Vector2) -> void:
	var mid := (a + b) / 2
	var c := Vector2i(roundi(mid.x / TileCatalog.CELL), roundi(mid.y / TileCatalog.CELL))
	var o := Vector2(c) * TileCatalog.CELL
	ed.hole.add_object("rail", c.x, ed.level_at(mid), c.y, 0,
			{"a": [snappedf(a.x - o.x, 0.001), snappedf(a.y - o.y, 0.001)], "b": [snappedf(b.x - o.x, 0.001), snappedf(b.y - o.y, 0.001)]})


static func _arc(centre: Vector2, r: float, a0: float, a1: float, n: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in n + 1:
		var a := lerpf(a0, a1, float(i) / n)
		out.append(centre + Vector2(cos(a), sin(a)) * r)
	return out


## A banked curved wall through `points`; the bank goes on the inside of the turn.
static func _bank(ed: HoleEdit, points: PackedVector2Array, bank_h := 0.25, bank_w := 0.45, hint := NAN) -> int:
	var i := ed.add_curve_wall(points, false, hint)
	var o: Dictionary = ed.hole.objects[i]
	o.params.bank = CurveWall.auto_bank_side(o)
	o.params.bank_height = bank_h
	o.params.bank_width = bank_w
	return i


static func _finish(ed: HoleEdit) -> HoleData:
	ed.hole.refresh()
	return ed.hole


# --- 10. The Longship (par 2): a banked U-turn -----------------------------------
## A 3x3 hall split up the middle by a rail. Up the left side, round the
## hull-shaped bank at the far end and back down the right side to the cup.
static func longship() -> HoleData:
	var ed := _new("c1-10-longship", "The Longship", 2)
	_tile(ed, "tee", -1, 0)
	_room(ed, -1, 1, -1, -3)
	ed.erase_at(Vector2i(1, -1))
	_tile(ed, "room_cup", 1, -1)
	_rail(ed, Vector2(0, -1), Vector2(0, -5.0))
	var u := PackedVector2Array([Vector2(-2.75, -3.0)])
	u.append_array(_arc(Vector2(0, -4.2), 2.75, PI, TAU, 12))
	u.append(Vector2(2.75, -3.0))
	_bank(ed, u, 0.25, 0.5)
	_obj(ed, "torch", Vector2(-2.9, -6.9))
	_obj(ed, "torch", Vector2(2.9, -6.9))
	_obj(ed, "candles", Vector2(0.25, -1.3))
	_obj(ed, "skull", Vector2(-0.3, -1.25), 30)
	return _finish(ed)


# --- 11. Barrow Steps (par 3): up the ramp, off the ledge into a bowl --------
static func barrow_steps() -> HoleData:
	var ed := _new("c1-11-barrow-steps", "Barrow Steps", 3)
	_tile(ed, "tee", 0, 0)
	_tile(ed, "straight", 0, -1)
	_tile(ed, "ramp", 0, -2)
	_tile(ed, "plaza", 0, -4, 1)
	_tile(ed, "plaza", 1, -4, 1)
	ed.toggle_edge(1, -4, "n")
	_tile(ed, "ledge", 2, -4, 0, 270)
	_room(ed, 3, 4, -3, -5)
	ed.erase_at(Vector2i(4, -4))
	_tile(ed, "bowl", 4, -4)
	ed.hole.add_object("cup", 4, 0, -4, 0, {})
	_obj(ed, "rock", Vector2(6.3, -8.0), 0, {"radius": 0.2})
	_obj(ed, "torch", Vector2(-0.9, -8.9))
	_obj(ed, "torch", Vector2(8.9, -5.1))
	_obj(ed, "urn", Vector2(8.65, -10.65))
	_obj(ed, "urn", Vector2(5.35, -10.65))
	_obj(ed, "bones", Vector2(0.6, -1.5), 40)
	return _finish(ed)


# --- 12. Rune Pipes (par 3): two mouths on the terrace, one good ---------------
## The long way: down the ramp, round the bend and up into the cup room.
## The candle-lit pipe drops you beside the cup; the one with the skull
## sends you back to the foot of the ramp.
static func rune_pipes() -> HoleData:
	var ed := _new("c1-12-rune-pipes", "Rune Pipes", 3)
	_room(ed, 0, 1, 0, -1, 1)
	_obj(ed, "tee_spot", Vector2(0.0, 0.4))
	_tile(ed, "ramp", 0, -3, 0, 180)
	_tile(ed, "curve", 0, -4)
	_tile(ed, "straight", 1, -4, 0, 90)
	_tile(ed, "straight", 2, -4, 0, 90)
	_tile(ed, "curve", 3, -4, 0, 270)
	_tile(ed, "straight", 3, -3)
	_room(ed, 2, 3, -1, -2)
	ed.erase_at(Vector2i(2, -1))
	_tile(ed, "room_cup", 2, -1)
	var good := _obj(ed, "pipe", Vector2(2.3, -2.3))
	var why := ed.set_pipe_exit(good, Vector2(6.2, -4.2), 135)
	if why != "":
		push_error("good pipe exit: " + why)
	ed.hole.objects[good].params.speed = 1.8
	var bad := _obj(ed, "pipe", Vector2(-0.4, -2.6))
	why = ed.set_pipe_exit(bad, Vector2(-0.4, -8.0), 270)
	if why != "":
		push_error("decoy pipe exit: " + why)
	_obj(ed, "candles", Vector2(2.75, -1.45))
	_obj(ed, "skull", Vector2(-0.85, -2.95), 200)
	_obj(ed, "torch", Vector2(-0.9, 0.9))
	_obj(ed, "torch", Vector2(6.9, -1.1))
	_obj(ed, "urn", Vector2(2.7, 0.7))
	return _finish(ed)


# --- 13. The Portcullis (par 3): two gates out of step and a sweeping wall ------
## Time the first gate into the hall, dodge the sliding wall, then time the
## second gate into the cup's pocket. The gates are half a cycle apart.
static func portcullis() -> HoleData:
	var ed := _new("c1-13-portcullis", "The Portcullis", 3)
	_tile(ed, "tee", 0, 0)
	_tile(ed, "straight", 0, -1)
	_room(ed, -1, 1, -2, -3)
	ed.erase_at(Vector2i(1, -3))
	_tile(ed, "room_cup", 1, -3)
	_obj(ed, "gate", Vector2(0, -2), 0, {"period": 4.0})
	# The cup's pocket: walled on the south, a gate on the west.
	_rail(ed, Vector2(0.8, -5.0), Vector2(3.0, -5.0))
	_rail(ed, Vector2(0.8, -5.0), Vector2(0.8, -5.4))
	_obj(ed, "gate", Vector2(0.8, -6.2), 90, {"period": 4.0, "phase": 0.5, "width": 1.4})
	_obj(ed, "sliding_wall", Vector2(-1.6, -4.6), 0, {"travel": 2.0, "period": 3.5})
	_obj(ed, "torch", Vector2(-2.9, -3.1))
	_obj(ed, "torch", Vector2(2.9, -3.1))
	_obj(ed, "candles", Vector2(2.7, -6.75))
	_obj(ed, "skull", Vector2(-2.6, -6.7), 120)
	_obj(ed, "barrel", Vector2(-2.7, -3.3))
	return _finish(ed)


# --- 14. Troll Bridge (par 3): a narrow bridge with open edges -----------------
## The troll stands at the far end looking down the bridge and bowls along
## it every other round. Cross in one, or knock him over square on.
static func troll_bridge() -> HoleData:
	var ed := _new("c1-14-troll-bridge", "Troll Bridge", 3)
	_tile(ed, "tee", 0, 0)
	for z in [-1, -2, -3]:
		_tile(ed, "straight", 0, z)
		ed.toggle_edge(0, z, "e")
		ed.toggle_edge(0, z, "w")
	_room(ed, -1, 1, -4, -5)
	ed.erase_at(Vector2i(-1, -5))
	_tile(ed, "room_cup", -1, -5)
	_obj(ed, "troll_bowler", Vector2(0, -7.7), 0)
	_obj(ed, "slime", Vector2(-1.25, -8.9), 30)
	_obj(ed, "mead_horn", Vector2(2.2, -9.8))
	_obj(ed, "torch", Vector2(-2.9, -7.1))
	_obj(ed, "torch", Vector2(2.9, -7.1))
	_obj(ed, "bones", Vector2(1.6, -7.6), 120)
	return _finish(ed)


# --- 15. Serpent's Back (par 3): an S of free floor, banked outside, open inside --
static func serpent() -> HoleData:
	var ed := _new("c1-15-serpent", "Serpent's Back", 3)
	_tile(ed, "tee", 0, 0)
	var half := 0.85
	var c1 := Vector2(2, -3)
	var c2 := Vector2(2, -7)
	var left := PackedVector2Array([Vector2(-half, -1.0)])
	var right := PackedVector2Array([Vector2(half, -1.0)])
	# Bend 1 turns right (east) round c1: left side is the outside.
	left.append_array(_arc(c1, 2.0 + half, PI, PI * 1.5, 16))
	right.append_array(_arc(c1, 2.0 - half, PI, PI * 1.5, 16))
	# Bend 2 turns left (north) round c2: right side is the outside.
	left.append_array(_arc(c2, 2.0 - half, PI * 0.5, 0.0, 16))
	right.append_array(_arc(c2, 2.0 + half, PI * 0.5, 0.0, 16))
	left.append(Vector2(4.0 - half, -10.6))
	right.append(Vector2(4.0 + half, -10.6))
	right.reverse()
	var poly := left.duplicate()
	poly.append_array(right)
	ed.fill_shape(poly, 0.0, false, 0, true)
	# Two humps on the straights: the serpent's back.
	for q in ed.hole.sculpt:
		var cs := Sculpt.corners(Vector2i(q.x, q.z))
		var hh := []
		for k in 4:
			var p: Vector2 = cs[k]
			var y := 0.0
			if p.x < 1.0 and p.y > -2.8 and p.y < -1.2:
				y = 0.07 * sin(PI * (p.y + 2.8) / 1.6)
			elif p.x > 3.0 and p.y > -8.8 and p.y < -7.4:
				y = 0.06 * sin(PI * (p.y + 8.8) / 1.4)
			hh.append(snappedf(maxf(y, 0.0), 0.001))
		q.h = hh
	ed._invalidate()
	_bank(ed, _arc(c1, 2.0 + half - 0.06, PI - 0.1, PI * 1.5 + 0.1, 12), 0.22, 0.4, 0.0)
	_bank(ed, _arc(c2, 2.0 + half - 0.06, PI * 0.5 + 0.1, -0.1, 12), 0.22, 0.4, 0.0)
	# Rails round the last straight so a firm putt is not lost past the cup.
	ed.add_curve_wall(PackedVector2Array([Vector2(4.0 - half + 0.05, -8.2), Vector2(4.0 - half + 0.05, -10.55),
			Vector2(4.0 + half - 0.05, -10.55), Vector2(4.0 + half - 0.05, -8.2)]), false, 0.0)
	ed.hole.add_object("cup", 2, 0, -5, 0, {"offset": [0.0, 0.15]})
	_obj(ed, "torch", Vector2(-0.9, 0.9))
	_obj(ed, "torch", Vector2(3.45, -10.3))
	return _finish(ed)


# --- 16. Valkyrie Leap (par 4): the jump shortcut or the long lane --------------
static func valkyrie_leap() -> HoleData:
	var ed := _new("c1-16-valkyrie-leap", "Valkyrie Leap", 4)
	_tile(ed, "tee", 0, 0)
	_room(ed, -1, 1, -1, -2)
	# Left: a jump over a trench.
	_tile(ed, "straight", -1, -3)
	_tile(ed, "gap", -1, -4)
	ed.hole.add_object("kicker", -1, 0, -4, 0, {"offset": [0.0, 0.45], "size": [1.6, 0.12, 0.4]})
	_tile(ed, "straight", -1, -5)
	# Right: the long, fussy way.
	_tile(ed, "chicane", 1, -3)
	_tile(ed, "side_pit", 1, -4, 0, 180)
	_tile(ed, "hill_w", 1, -5)
	_room(ed, -1, 1, -6, -7)
	ed.erase_at(Vector2i(0, -7))
	_tile(ed, "room_cup", 0, -7)
	_obj(ed, "pillar", Vector2(-1.1, -13.0), 0, {"radius": 0.2})
	_obj(ed, "pillar", Vector2(1.1, -13.0), 0, {"radius": 0.2})
	_obj(ed, "coffin", Vector2(0, -11.6), 90)
	_obj(ed, "torch", Vector2(-2.9, -14.9))
	_obj(ed, "torch", Vector2(2.9, -14.9))
	_obj(ed, "torch", Vector2(0.0, -4.85))
	_obj(ed, "candles", Vector2(-2.7, -11.3))
	return _finish(ed)


# --- 17. Draugr Crypt (par 4, clear either): a switchback full of the dead ------
static func draugr_crypt() -> HoleData:
	var ed := _new("c1-17-draugr-crypt", "Draugr Crypt", 4)
	ed.hole.clear = "either"
	_tile(ed, "tee", 0, 0)
	_tile(ed, "straight", 0, -1)
	_room(ed, -1, 1, -2, -5)
	ed.erase_at(Vector2i(1, -5))
	_tile(ed, "room_cup", 1, -5)
	_rail(ed, Vector2(-3.0, -5.5), Vector2(0.2, -5.5))
	_rail(ed, Vector2(3.0, -8.5), Vector2(-0.2, -8.5))
	_obj(ed, "patroller", Vector2(0, -7.0), 0, {"travel": 3.0})
	_obj(ed, "caster", Vector2(-2.0, -10.2), 30)
	_obj(ed, "slime", Vector2(0.7, -9.35), -20)
	_obj(ed, "heal_spot", Vector2(2.3, -4.0))
	_obj(ed, "coffin", Vector2(-2.6, -3.8), 90)
	_obj(ed, "coffin", Vector2(2.6, -7.0), 90)
	_obj(ed, "torch", Vector2(-2.9, -10.9))
	_obj(ed, "torch", Vector2(2.9, -3.1))
	_obj(ed, "candles", Vector2(-2.7, -6.0))
	_obj(ed, "skull", Vector2(2.6, -6.2), 250)
	return _finish(ed)


# --- 18. Gates of Golfhalla (par 5): the finale ---------------------------------
## Jump the trench, round the bend, up the ramp, through the portcullis into
## the hall, where a shield wall guards the cup and a troll bowls across
## the front. The brazier by the gate tops everyone up for the last fight.
static func golfhalla() -> HoleData:
	var ed := _new("c1-18-golfhalla", "Gates of Golfhalla", 5)
	_tile(ed, "tee", 0, 0)
	_tile(ed, "straight", 0, -1)
	_tile(ed, "straight", 0, -2)
	_tile(ed, "gap", 0, -3)
	ed.hole.add_object("kicker", 0, 0, -3, 0, {"offset": [0.0, 0.45], "size": [1.6, 0.12, 0.4]})
	_tile(ed, "straight", 0, -4)
	_tile(ed, "curve", 0, -5)
	_tile(ed, "straight", 1, -5, 0, 90)
	_tile(ed, "ramp", 2, -5, 0, 270)
	_tile(ed, "curve", 4, -5, 1, 180)
	_tile(ed, "straight", 4, -6, 1)
	_room(ed, 3, 5, -7, -9, 1)
	ed.erase_at(Vector2i(4, -9))
	_tile(ed, "room_cup", 4, -9, 1)
	_obj(ed, "gate", Vector2(8, -12), 0, {"period": 4.0})
	_obj(ed, "brazier", Vector2(8.6, -9.6))
	_obj(ed, "shield_wall", Vector2(8, -16.3), 0)
	_obj(ed, "troll_bowler", Vector2(10.5, -14.0), -90)
	_obj(ed, "caster", Vector2(6.0, -18.2), 30)
	_obj(ed, "slime", Vector2(2.4, -10.5), -90)
	_bank(ed, _arc(Vector2(7.6, -16.6), 2.3, PI, PI * 1.5, 8), 0.25, 0.45, 0.5)
	_bank(ed, _arc(Vector2(8.4, -16.6), 2.3, PI * 1.5, TAU, 8), 0.25, 0.45, 0.5)
	_obj(ed, "torch", Vector2(-0.9, 0.9))
	_obj(ed, "torch", Vector2(5.1, -18.9))
	_obj(ed, "torch", Vector2(10.9, -18.9))
	_obj(ed, "candles", Vector2(6.8, -12.5))
	_obj(ed, "candles", Vector2(9.2, -12.5))
	_obj(ed, "urn", Vector2(5.4, -13.4))
	_obj(ed, "urn", Vector2(10.6, -18.6))
	return _finish(ed)


# --- Physics checks ----------------------------------------------------------

## A private world with the hole and a ball (like HoleBot's).
func _sim(h: HoleData) -> Dictionary:
	var vp := SubViewport.new()
	vp.own_world_3d = true
	vp.size = Vector2i(4, 4)
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	root.add_child(vp)
	var world := Node3D.new()
	vp.add_child(world)
	var built := HoleBuilder.build(h, world, HoleTheme.get_theme(h.theme))
	var ball := GolfBall.new()
	world.add_child(ball)
	ball.out_of_bounds_y = h.min_floor_y() - 2.0
	ball.cups = built.cups
	ball.pipes = built.pipes
	ball.place(h.tee)
	var s := {"vp": vp, "ball": ball, "holed": false, "falls": 0}
	(built.cup_sensor as Area3D).body_entered.connect(func(b): if b == ball: s.holed = true)
	ball.fell_out.connect(func(): s.falls += 1)
	return s


func _floor_point(s: Dictionary) -> Vector3:
	return (s.ball as GolfBall).global_position - Vector3(0, GolfBall.RADIUS, 0)


## Putts every (from, dir, speed) at once in parallel worlds; returns results.
func _batch(h: HoleData, from: Vector3, shots: Array, min_t := 0.0) -> Array:
	while _worlds.size() < shots.size():
		_worlds.append(_sim(h))
	for i in 6:
		await physics_frame
	for i in shots.size():
		var s: Dictionary = _worlds[i]
		s.holed = false
		s.falls = 0
		(s.ball as GolfBall).place(from + Vector3(0, 0.01, 0))
	for i in 4:
		await physics_frame
	for i in shots.size():
		(_worlds[i].ball as GolfBall).putt(shots[i].dir, shots[i].v, 12.0)
	var t := 0.0
	while t < 25.0:
		await physics_frame
		t += 1.0 / Engine.physics_ticks_per_second * Engine.time_scale
		var busy := false
		for i in shots.size():
			var s: Dictionary = _worlds[i]
			if not s.holed and (not (s.ball as GolfBall).at_rest or (s.ball as GolfBall).in_pipe()):
				busy = true
		if not busy and t >= min_t:
			break
	var out := []
	for i in shots.size():
		var s: Dictionary = _worlds[i]
		out.append({"dir": shots[i].dir, "v": shots[i].v, "deg": shots[i].get("deg", 0.0), "holed": s.holed, "fell": s.falls > 0, "rest": _floor_point(s)})
	return out


static func _heading(deg: float) -> Vector3:
	return Vector3(sin(deg_to_rad(deg)), 0, -cos(deg_to_rad(deg)))


static func _v2(s: String) -> Vector2:
	var p := s.split(",")
	return Vector2(float(p[0]), float(p[1]))


func _probe(h: HoleData, args: Dictionary) -> void:
	var from2 := _v2(args.from) if args.from != "" else Vector2(h.tee.x, h.tee.z)
	var aim2 := _v2(args.aim) if args.aim != "" else Vector2(h.cup.x, h.cup.z)
	var layout := HoleLayout.new(h)
	var fy := layout.floor_at(from2)
	var from := Vector3(from2.x, fy, from2.y)
	var base := rad_to_deg(atan2(aim2.x - from2.x, -(aim2.y - from2.y)))
	var span := float(args.span)
	var astep := float(args.astep)
	var sp: PackedStringArray = args.speeds.split(":")
	var shots := []
	var deg := base - span
	while deg <= base + span + 0.001:
		var v := float(sp[0])
		while v <= float(sp[1]) + 0.001:
			shots.append({"dir": _heading(deg), "v": v, "deg": deg})
			v += float(sp[2])
		deg += astep
	print("probe from %s towards %s (heading %.0f): %d putts" % [from2, aim2, base, shots.size()])
	var old := HoleBot.speed_up(8)
	var res := []
	var chunk := 48
	for i in range(0, shots.size(), chunk):
		res.append_array(await _batch(h, from, shots.slice(i, i + chunk), float(args.get("min", "0"))))
	HoleBot.restore(old)
	res.sort_custom(func(a, b):
		if a.holed != b.holed:
			return a.holed
		var da := Vector2(a.rest.x, a.rest.z).distance_to(aim2) + (100.0 if a.fell else 0.0)
		var db := Vector2(b.rest.x, b.rest.z).distance_to(aim2) + (100.0 if b.fell else 0.0)
		return da < db)
	var holed := res.filter(func(r): return r.holed)
	print("holed by %d of %d, fell %d" % [holed.size(), res.size(), res.filter(func(r): return r.fell).size()])
	for r in res.slice(0, 25):
		print("  heading %.1f  v %.2f  -> %s rest (%.2f, %.2f, %.2f)%s" % [r.deg, r.v, "HOLED" if r.holed else "", r.rest.x, r.rest.y, r.rest.z, " fell" if r.fell else ""])


## Plays the intended line with real physics, one shot after another.
func _solve(n: int, h: HoleData) -> void:
	var s := _sim(h)
	MovingPart.restart_clock()
	for i in 6:
		await physics_frame
	var strokes := 0
	var line := ""
	for shot in SOLVES[n]:
		if s.holed:
			break
		if shot.has("sync"):
			var per: float = shot.sync[0]
			var w := 0
			while absf(fposmod(MovingPart.now(), per) - float(shot.sync[1])) > 0.02 and w < 2000:
				await physics_frame
				w += 1
		var at := _floor_point(s)
		var dir: Vector3
		var v := float(shot.get("v", 0.0))
		if shot.has("aim") or shot.has("cup"):
			var a: Vector2 = Vector2(h.cup.x, h.cup.z) if shot.has("cup") else shot.aim
			dir = Vector3(a.x - at.x, 0, a.y - at.z).normalized()
			if v <= 0.0:
				v = BallPhysics.speed_for_distance(Vector2(at.x, at.z).distance_to(a) + float(shot.get("past", 0.3)))
		else:
			dir = _heading(float(shot.deg))
		var falls: int = s.falls
		(s.ball as GolfBall).putt(dir, v, 12.0)
		strokes += 1
		var t := 0.0
		while not s.holed and (t < 0.2 or not (s.ball as GolfBall).at_rest or (s.ball as GolfBall).in_pipe()) and t < 25.0:
			await physics_frame
			t += 1.0 / 90.0
		if s.falls > falls:
			strokes += 1
		var p := _floor_point(s)
		line += " %.1f->(%.2f,%.2f)%s" % [v, p.x, p.z, " FELL" if s.falls > falls else ""]
	print("  solve %d: %s in %d (par %d) |%s" % [n, "HOLED" if s.holed else "not holed", strokes, h.par, line])
	(s.vp as Node).queue_free()
