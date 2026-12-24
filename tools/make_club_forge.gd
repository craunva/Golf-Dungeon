extends SceneTree
## Writes the first drafts of chapter 5's handcrafted holes ("The Club
## Forge", 10-17; hole 18, the Forge-Master, is tools/make_forge_masters_floor.gd)
## into res://holes/forge, and checks them.
##   godot --headless --fixed-fps 90 --path . -s res://tools/make_club_forge.gd
##   ... -- --only=10,14    only these holes      ... -- --bot   the physics bot plays each
## Running it again overwrites hand edits to these holes.
##
## Free floors with round edges and stretches of open rim over the molten
## lake, as Casey likes them (2026-12-21), and each hole turns on one of the
## forge's three machines before the last puts them together: trip hammers to
## time (or go round), conveyor belts to ride or cross, bellows that puff on
## a beat. The iron's way through the forge, from ore to club:
## 10 First Blow, one hammer in a wide lane (par 3); 11 The Ore Line, three
## belts across a green, each running off an open lip (3); 12 Bellows Row,
## three bellows puffing in turn along an open side (3); 13 The Horseshoe,
## round the bend on two belts, or over the gap between its heels (4);
## 14 The Slag Run, downhill in banked bends to a hammer at the foot (3);
## 15 Two Fires, a short lane under two hammers or a long one against a belt
## (4); 16 The Smithy Floor, the smiths at their anvils in a round shop (5,
## sealed); 17 The Long Beat, a pier under four hammers in cadence (5).

const LN := preload("res://tools/make_longest_night.gd")
const DIR := "res://holes/forge"
const OPEN := LN.OPEN
const WALL := LN.WALL
const BANK := LN.BANK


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
	var holes := make_all(only)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DIR))
	for n in holes:
		var h: HoleData = holes[n]
		var rep := HoleValidator.check(h, false)
		var strict := HoleValidator.check(h, true)
		var err := h.save_json(path_of(h))
		var lo := Vector2i(999, 999)
		var hi := -lo
		for c in ChapterLayout.footprint(h):
			lo = lo.min(c)
			hi = hi.max(c)
		print("%d %s: par %d, %d squares, cells %s to %s, saved %s, valid %s %s, strict notes %s %s" % [n, h.hole_name, h.par,
				h.sculpt.size(), lo, hi, error_string(err), rep.ok, rep.errors, strict.errors, strict.warnings])
	if flags.has("bot"):
		var old := HoleBot.speed_up(8)
		for n in holes:
			var h: HoleData = holes[n]
			var bot := HoleBot.new()
			root.add_child(bot)
			var res: Dictionary = await bot.play(h, h.par + 3)
			bot.queue_free()
			var line := ""
			for s in res.shots:
				line += " (%.1f,%.1f)@%.1f%s" % [s.rest.x, s.rest.z, s.speed, " FELL" if s.fell else ""]
			print("  bot %d: %s in %d, par %d %s |%s" % [n, "holed" if res.ok else "FAILED", res.strokes, h.par, res.reason, line])
		HoleBot.restore(old)
	quit(0)


static func path_of(h: HoleData) -> String:
	return "%s/%s.json" % [DIR, h.id.replace("-", "_")]


static func make_all(only: PackedStringArray = []) -> Dictionary:
	var makers := {10: first_blow, 11: ore_line, 12: bellows_row, 13: horseshoe, 14: slag_run, 15: two_fires,
			16: smithy_floor, 17: long_beat}
	var out := {}
	for n in makers:
		if only.is_empty() or str(n) in only:
			out[n] = (makers[n] as Callable).call()
	return out


# --- Helpers ---------------------------------------------------------------------

static func _new(id: String, title: String, par: int) -> HoleEdit:
	var ed := LN._new(id, title, par)
	ed.hole.theme = "forge_hall"
	ed.hole.author = "Claude for Casey (first draft)"
	return ed


static func _obj(ed: HoleEdit, type: String, xz: Vector2, r := 0.0, params := {}, hint := NAN) -> int:
	return LN._obj(ed, type, xz, r, params, hint)


## A trip hammer over the lane at `xz`, the lane running along `dir`.
static func _hammer(ed: HoleEdit, xz: Vector2, dir: Vector2, wide: float, period: float, phase: float, more := {}, hint := NAN) -> void:
	var p := {"size": [wide, 0.3, 0.45], "period": period, "phase": phase}
	p.merge(more, true)
	_obj(ed, "hammer", xz, LN._fwd(dir), p, hint)


## A belt with its middle at `xz`, `size` [across, along], running along `dir`.
static func _belt(ed: HoleEdit, xz: Vector2, dir: Vector2, size: Array, speed := 0.8, hint := NAN) -> void:
	_obj(ed, "belt", xz, LN._fwd(dir), {"size": size, "speed": speed}, hint)


## Bellows puffing along `dir` over a [across, along] stretch.
static func _bellows(ed: HoleEdit, xz: Vector2, dir: Vector2, size: Array, phase: float, more := {}, hint := NAN) -> void:
	var p := {"size": size, "strength": 2.5, "bellows": true, "pulse": [3.6, 0.4, phase]}
	p.merge(more, true)
	_obj(ed, WindField.TYPE, xz, LN._fwd(dir), p, hint)


# --- 10. First Blow (par 3): one hammer -------------------------------------------
## A broad lane bending right to a round green. One great hammer falls on the
## middle of it, on the straight line to the bend: go under it on the beat, or
## squeeze by on either side. The outside of the bend has no rail.
static func first_blow() -> HoleData:
	var ed := _new("c5-10-first-blow", "First Blow", 3)
	var line := LN._line([Vector2(0, 0.65), Vector2(0, -2.6), Vector2(0.2, -5.4), Vector2(1.7, -8.0), Vector2(4.2, -9.6)])
	var cup := Vector2(5.0, -10.1)
	var outline := LN._fill(ed, LN._union([LN._ribbon(line, func(t: float) -> float: return 1.0 + 0.55 * exp(-pow((t - 0.42) / 0.2, 2.0))),
			LN._circle(cup, 1.9)]))
	LN._rim(ed, outline, func(p: Vector2) -> int:
		return OPEN if p.y < -6.6 and p.x < 2.9 and LN._beside(line, p).y > 0.0 else WALL)
	_obj(ed, "tee_spot", Vector2.ZERO)
	LN._cup(ed, cup + Vector2(0.5, -0.4))
	_hammer(ed, Vector2(0.05, -4.3), Vector2(0, -1), 1.5, 3.2, 0.0, {"span": 3.5})
	_obj(ed, "anvil", cup + Vector2(-0.6, 0.9), 200)
	_obj(ed, "torch", Vector2(0.75, 0.45))
	_obj(ed, "torch", cup + Vector2(0.9, 1.35))
	return LN._finish(ed)


# --- 11. The Ore Line (par 3): three belts across the green -------------------------
## A long kidney of a green with three belts running across it, left, right
## and left again, each off an open lip into the melt. Hit hard and the belt
## hardly moves the ball; die on one and it goes the way of the ore. The bare
## strips between them are for laying up.
static func ore_line() -> HoleData:
	var ed := _new("c5-11-ore-line", "The Ore Line", 3)
	var outline := LN._fill(ed, LN._blob([Vector2(-0.95, 0.6), Vector2(0.95, 0.6), Vector2(1.7, -1.6), Vector2(2.3, -4.6), Vector2(2.0, -8.0),
			Vector2(1.1, -10.6), Vector2(1.2, -12.6), Vector2(-0.4, -13.7), Vector2(-2.1, -12.8), Vector2(-2.5, -10.2), Vector2(-1.9, -7.2), Vector2(-2.2, -4.0), Vector2(-1.7, -1.5)]))
	var rows := [[-3.0, -1.0, 0.8], [-6.4, 1.0, 1.0], [-9.7, -1.0, 1.1]]
	LN._rim(ed, outline, func(p: Vector2) -> int:
		for r in rows:
			if absf(p.y - float(r[0])) < 0.72 and p.x * float(r[1]) > 0.5:
				return OPEN
		return WALL)
	for r in rows:
		_belt(ed, Vector2(-0.1, r[0]), Vector2(r[1], 0), [1.2, 4.6], r[2])
	_obj(ed, "tee_spot", Vector2.ZERO)
	LN._cup(ed, Vector2(-0.7, -12.2))
	_obj(ed, "anvil", Vector2(0.9, -4.75), 15)
	_obj(ed, "anvil", Vector2(-1.3, -8.05), 190)
	_obj(ed, "torch", Vector2(0.8, 0.45))
	_obj(ed, "torch", Vector2(0.75, -12.75))
	return LN._finish(ed)


# --- 12. Bellows Row (par 3): puffs along an open side --------------------------------
## A long gentle curve with a wall and three pairs of bellows on the left and
## nothing on the right. They puff one after the other, so a putt that starts
## on the beat runs between the puffs all the way up.
static func bellows_row() -> HoleData:
	var ed := _new("c5-12-bellows-row", "Bellows Row", 3)
	var line := LN._line([Vector2(0, 0.65), Vector2(0.0, -2.4), Vector2(-0.5, -6.0), Vector2(-1.7, -9.6), Vector2(-3.7, -12.4)])
	var cup := Vector2(-4.5, -13.3)
	var outline := LN._fill(ed, LN._union([LN._ribbon(line, 1.35), LN._circle(cup, 1.8)]))
	LN._rim(ed, outline, func(p: Vector2) -> int:
		var b := LN._beside(line, p)
		return OPEN if b.y < 0.0 and b.x > 0.17 and b.x < 0.83 and not LN._near(p, cup, 1.9) else WALL)
	_obj(ed, "tee_spot", Vector2.ZERO)
	LN._cup(ed, cup + Vector2(-0.35, -0.35))
	for k in 3:
		var t: float = [0.29, 0.52, 0.75][k]
		var at := LN._at(line, t)
		var on := LN._at(line, t + 0.02) - LN._at(line, t - 0.02)
		_bellows(ed, at, Vector2(-on.y, on.x), [1.5, 2.5], -0.24 * k)
	_obj(ed, "anvil", LN._at(line, 0.4, 0.75), LN._fwd(Vector2(0, -1)))
	_obj(ed, "torch", Vector2(0.95, 0.4))
	_obj(ed, "torch", cup + Vector2(-1.3, 0.7))
	return LN._finish(ed)


# --- 13. The Horseshoe (par 4): round on the belts, or over the gap --------------------
## A great shoe of felt: the tee on one heel, the cup on the other. Two belts
## carry the ball round the outside of the toe; the inner rim is open over the
## melt. Between the heels there is a gap and, by the tee, a kicker aimed
## across it, for anyone who would sooner fly.
static func horseshoe() -> HoleData:
	var ed := _new("c5-13-horseshoe", "The Horseshoe", 4)
	var line := LN._line([Vector2(0, 0.7), Vector2(0.1, -1.6), Vector2(0.9, -4.6), Vector2(0.5, -8.0), Vector2(-2.0, -10.6), Vector2(-5.2, -10.6),
			Vector2(-7.7, -8.0), Vector2(-8.1, -4.6), Vector2(-7.0, -1.8), Vector2(-6.3, -0.2)])
	var half := func(t: float) -> float: return 1.0 + 0.5 * sin(PI * t)
	var cup := LN._at(line, 0.965)
	var pad := LN._circle(Vector2(-6.2, -1.1), 1.45)
	var outline := LN._fill(ed, LN._union([LN._ribbon(line, half), pad]))
	LN._rim(ed, outline, func(p: Vector2) -> int:
		var b := LN._beside(line, p)
		if p.y > -2.9 and p.y < -0.2 and p.x > -5.5 and p.x < -0.2:
			return OPEN   # the heels face each other
		return OPEN if b.y > 0.0 and b.x > 0.16 and b.x < 0.86 else WALL)
	_obj(ed, "tee_spot", Vector2.ZERO)
	LN._cup(ed, cup)
	for t: float in [0.36, 0.64]:
		var on := LN._at(line, t + 0.02) - LN._at(line, t - 0.02)
		_belt(ed, LN._at(line, t, -0.6), on, [1.1, 2.8], 1.2)
	# The leap: a kicker at the lip, aimed at the far heel.
	var lip := Vector2(-0.72, -1.5)
	_obj(ed, "kicker", lip, LN._fwd(Vector2(-1, 0.05)), {"size": [1.0, 0.16, 0.42]})
	_obj(ed, "anvil", LN._at(line, 0.5, -0.9), 90)
	_obj(ed, "torch", Vector2(0.8, 0.5))
	_obj(ed, "torch", LN._at(line, 0.93, -1.0))
	return LN._finish(ed)


# --- 14. The Slag Run (par 3): downhill to a hammer ----------------------------------
## Down off the furnace floor in two banked bends, a metre and a half in all.
## At the foot the ball rolls out onto a round green through a neck with a
## hammer in it. The high shelf between the bends is a place to stop and time it.
static func slag_run() -> HoleData:
	var ed := _new("c5-14-slag-run", "The Slag Run", 3)
	var high := 1.5
	var line := LN._line([Vector2(0, 0.65), Vector2(0, -1.8), Vector2(1.4, -4.6), Vector2(3.4, -6.6), Vector2(3.6, -9.4), Vector2(1.8, -11.6),
			Vector2(0.4, -13.6), Vector2(0.2, -16.0)])
	var cup := Vector2(-0.3, -17.9)
	var outline := LN._fill(ed, LN._union([LN._ribbon(line, func(t: float) -> float: return 1.0 + 0.4 * exp(-pow((t - 0.52) / 0.12, 2.0))),
			LN._circle(cup, 1.0, 56, Vector2(2.4, 2.0))]))
	LN._heights(ed, func(p: Vector2) -> float:
		if p.y < -14.6:
			return 0.0
		var t := LN._beside(line, p).x
		return high - 0.8 * LN._smooth((t - 0.14) / 0.28) - 0.7 * LN._smooth((t - 0.56) / 0.26))
	LN._rim(ed, outline, func(p: Vector2) -> int:
		var b := LN._beside(line, p)
		if b.x > 0.26 and b.x < 0.7:
			return BANK if b.y < 0.0 else OPEN
		return WALL, high, 0.34)
	_obj(ed, "tee_spot", Vector2.ZERO, 0.0, {}, high)
	LN._cup(ed, cup + Vector2(-0.9, -0.5), 0.0)
	_hammer(ed, Vector2(0.25, -15.3), Vector2(0, -1), 1.3, 3.0, 0.3, {"span": 2.2}, 0.0)
	_obj(ed, "anvil", cup + Vector2(0.8, -0.9), 150, {}, 0.0)
	_obj(ed, "torch", Vector2(0.75, 0.45), 0.0, {}, high)
	_obj(ed, "torch", cup + Vector2(1.7, 0.8), 0.0, {}, 0.0)
	return LN._finish(ed)


# --- 15. Two Fires (par 4): the short way or the long way ------------------------------
## Two lanes round a pool of melt. The left one is straight at the cup and
## has a hammer at each end, striking turn about; the right one bends wide
## and safe behind its rail, against a slow belt. Neither has a rail on the pool's side.
static func two_fires() -> HoleData:
	var ed := _new("c5-15-two-fires", "Two Fires", 4)
	var start := LN._circle(Vector2(0, -1.7), 1.0, 56, Vector2(2.5, 1.9))
	var neck := LN._ribbon(PackedVector2Array([Vector2(0, 0.65), Vector2(0, 0.0), Vector2(0, -1.2)]), 0.95)
	var west := LN._line([Vector2(-1.4, -2.0), Vector2(-1.9, -4.4), Vector2(-1.9, -7.4), Vector2(-1.3, -10.0)])
	var east := LN._line([Vector2(1.4, -2.0), Vector2(3.2, -3.9), Vector2(3.9, -6.5), Vector2(3.0, -9.0), Vector2(0.9, -10.6)])
	var green := LN._circle(Vector2(-0.5, -11.0), 1.0, 56, Vector2(2.6, 1.9))
	# Two shapes with an edge each, or the pool between them would be floor.
	var left := LN._fill(ed, LN._union([neck, start, LN._ribbon(west, 0.95), green]))
	var right := LN._fill(ed, LN._ribbon(east, 1.05))
	var inside := func(shape: PackedVector2Array, p: Vector2) -> bool:
		for g in Geometry2D.offset_polygon(shape, 0.12):
			if Geometry2D.is_point_in_polygon(p, g):
				return true
		return false
	LN._rim(ed, left, func(p: Vector2) -> int:
		if inside.call(right, p):
			return OPEN
		return OPEN if p.y < -3.0 and p.y > -9.6 and p.x > -1.6 else WALL)
	LN._rim(ed, right, func(p: Vector2) -> int:
		if inside.call(left, p):
			return OPEN
		return OPEN if LN._beside(east, p).y > 0.0 else WALL)
	_obj(ed, "tee_spot", Vector2.ZERO)
	LN._cup(ed, Vector2(-1.3, -11.6))
	_hammer(ed, LN._at(west, 0.32), LN._at(west, 0.4) - LN._at(west, 0.25), 1.3, 2.8, 0.0, {"span": 2.1})
	_hammer(ed, LN._at(west, 0.76), LN._at(west, 0.82) - LN._at(west, 0.68), 1.3, 2.8, 0.5, {"span": 2.1})
	_belt(ed, LN._at(east, 0.55), LN._at(east, 0.45) - LN._at(east, 0.62), [1.5, 2.6], 0.6)
	_obj(ed, "anvil", Vector2(1.0, -11.5), 160)
	_obj(ed, "torch", Vector2(0.75, 0.5))
	_obj(ed, "torch", Vector2(-2.5, -11.8))
	return LN._finish(ed)


# --- 16. The Smithy Floor (par 5, sealed): the smiths at work ----------------------------
## A round shop with the smiths still at it: one behind a shield, a
## spark-thrower on the far side, a slag-roller on the right, and a bellows
## dwarf by the middle who blows a resting ball towards the open tapping side. Anvils stand
## about to bank off and hide behind. The cup is sealed until they are down.
static func smithy_floor() -> HoleData:
	var ed := _new("c5-16-smithy-floor", "The Smithy Floor", 5)
	ed.hole.clear = "sealed"
	var mid := Vector2(0, -8.0)
	var neck := LN._ribbon(LN._line([Vector2(0, 0.65), Vector2(0, -1.4), Vector2(0, -3.4)]), 1.0)
	var outline := LN._fill(ed, LN._union([neck, LN._blob([Vector2(-1.5, -2.8), Vector2(1.5, -2.8), Vector2(4.4, -4.6), Vector2(5.2, -8.0), Vector2(4.0, -11.4),
			Vector2(0.4, -13.0), Vector2(-3.6, -12.0), Vector2(-5.2, -8.6), Vector2(-4.5, -4.8)])]))
	LN._rim(ed, outline, func(p: Vector2) -> int:
		if p.x < -3.9 and p.y < -6.4 and p.y > -10.6:
			return OPEN   # the tapping side
		return WALL)
	_obj(ed, "tee_spot", Vector2.ZERO)
	LN._cup(ed, Vector2(0.4, -11.2))
	_obj(ed, "shield_wall", Vector2(-1.7, -7.0), LN._face(Vector2(0.25, 1)))
	_obj(ed, "bellows_dwarf", Vector2(1.5, -8.0), LN._face(Vector2(-0.85, 1)))
	_obj(ed, "caster", Vector2(-2.6, -11.0), LN._face(Vector2(0.5, 1)))
	_obj(ed, "troll_bowler", Vector2(4.0, -9.6), LN._face(Vector2(-1, 0.35)))
	for a in [[Vector2(0.0, -5.4), 20], [Vector2(-3.3, -5.6), 100], [Vector2(3.2, -5.4), -60], [Vector2(-0.4, -9.3), 170], [Vector2(2.4, -10.6), 40]]:
		_obj(ed, "anvil", a[0], a[1])
	_obj(ed, "heal_spot", Vector2(-3.4, -8.0))
	_obj(ed, "torch", Vector2(0.8, 0.45))
	_obj(ed, "torch", mid + Vector2(-2.6, -4.0))
	_obj(ed, "torch", mid + Vector2(4.3, 1.4))
	return LN._finish(ed)


# --- 17. The Long Beat (par 5): four hammers in cadence ---------------------------------
## A long pier, open on both sides, with four hammers falling one after the
## other from the tee to the cup: a putt that goes on the beat runs up under all of
## them. A belt crosses the middle, and the last stretch has the bellows on it.
static func long_beat() -> HoleData:
	var ed := _new("c5-17-long-beat", "The Long Beat", 5)
	var line := LN._line([Vector2(0, 0.65), Vector2(0, -3.0), Vector2(-0.5, -7.0), Vector2(0.3, -11.0), Vector2(0.8, -15.0), Vector2(0.2, -19.0), Vector2(0, -21.2)])
	var rests := [0.34, 0.66]
	var cup := Vector2(0, -22.3)
	var outline := LN._fill(ed, LN._union([LN._ribbon(line, func(t: float) -> float:
		var w := 1.0
		for r: float in rests:
			w += 0.75 * exp(-pow((t - r) / 0.055, 2.0))
		return w), LN._circle(cup, 1.9)]))
	LN._rim(ed, outline, func(p: Vector2) -> int:
		var t := LN._beside(line, p).x
		if t < 0.08 or p.y < -20.9:
			return WALL
		for r: float in rests:
			if absf(t - r) < 0.06:
				return WALL
		return OPEN)
	_obj(ed, "tee_spot", Vector2.ZERO)
	LN._cup(ed, cup + Vector2(0.4, -0.5))
	var spots := [0.17, 0.46, 0.56, 0.86]
	for k in 4:
		var t: float = spots[k]
		_hammer(ed, LN._at(line, t), LN._at(line, t + 0.02) - LN._at(line, t - 0.02), 1.2, 3.4, -0.2 * k, {"span": 2.3})
	var b := LN._at(line, 0.75)
	_belt(ed, b, Vector2(1, 0), [1.2, 2.2], 0.7)
	_obj(ed, "anvil", LN._at(line, 0.34, 1.05), 90)
	_obj(ed, "anvil", LN._at(line, 0.66, -1.05), 90)
	_obj(ed, "torch", Vector2(0.75, 0.45))
	_obj(ed, "torch", cup + Vector2(1.3, 0.8))
	return LN._finish(ed)
