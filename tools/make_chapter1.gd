extends SceneTree
## Writes hole 18 of Chapter 1, "The Barrow" (the Mound-King boss fight,
## tools/make_golfhalla.gd), into res://holes/dungeon, and checks it; keeps
## the helpers and physics checks that tools/make_chapter1_back9.gd (holes
## 10-17, which extends this), make_bonus_deep.gd and make_longest_night.gd
## borrow.
##   godot --headless --fixed-fps 90 --path . -s res://tools/make_chapter1.gd
##       writes the hole and prints the validator's report
##   ... -- --only=10,14            only these holes (chapter numbers)
##   ... -- --bot                   also has the physics bot play each (par + 3 strokes)
##   ... -- --solve                 plays each hole's intended line (_solves()) with real physics
##   ... -- --probe=12 --from=x,z [--aim=x,z] [--span=40] [--astep=2] [--speeds=1:8:0.5]
##       fans putts out from a spot and lists the best ones (holed first, then nearest the aim)
## Running it again overwrites hand edits to these holes.
##
## Holes 10-17 were tile-kit stand-ins here until 2026-12-21 (Longship,
## Barrow Steps, Rune Pipes, Portcullis, Troll Bridge, Serpent's Back,
## Valkyrie Leap, Draugr Crypt; in git history), replaced by holes built round
## the barrow valley course.

const DIR := "res://holes/dungeon"

## Intended lines (_solves(), per chapter hole; tools/make_chapter1_back9.gd
## has holes 10-17): shots in order. "aim" is a hole point
## to putt at (or "deg": compass heading, 0 = north, 90 = east), "v" the
## speed in m/s, "wait" seconds to wait before the putt (moving parts).
## No "v": the speed that rolls to the aim plus "past" metres (default 0.3).
## "cup": aim at the cup. "sync": [period, t]: putt when the moving-part
## clock is at t seconds into its period.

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
	var holes := _make()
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
	_saved(holes, only)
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
		if flags.has("solve") and _solves().has(n):
			await _solve(n, h)
	quit(0)


static func path_of(n: int, h: HoleData) -> String:
	return "%s/%s.json" % [DIR, h.id.replace("-", "_")]


static func make_all() -> Dictionary:
	return {18: golfhalla()}


## The holes this tool writes, by chapter number (a tool that extends this
## one gives its own).
func _make() -> Dictionary:
	return make_all()


## Called once the holes are saved.
func _saved(_holes: Dictionary, _only: PackedStringArray) -> void:
	pass


## The intended lines this tool can --solve (see the note above).
func _solves() -> Dictionary:
	return {}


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


# --- 18. Gates of Golfhalla: the Mound-King boss fight ------------------------
## Built by tools/make_golfhalla.gd (boss design step 4, 2026-12-18): a 34 x
## 26 m field round the broken chamber, three sealed rune cups, no par.
static func golfhalla() -> HoleData:
	return (load("res://tools/make_golfhalla.gd") as GDScript).call("make")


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
	for seal in built.get("seals", []):
		(seal as Node).free()   # as HoleBot: the line to the cup, as if its guards were down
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
	for shot in _solves()[n]:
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
