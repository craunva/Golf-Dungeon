class_name HolePlans
extends RefCounted
## Hole plans (Casey, 2026-12-24: each chapter's random holes should be much
## more its own, and differ from one another). A plan is one idea for a whole
## hole: "a switchback climb to a summit", "graves in a round chamber". Each
## chapter's generator profile (chapters/profiles/*.json) lists its own under
## "plans", and a run deals them out so its nine random holes are nine
## different ideas (`deal`). HoleGenerator lays the plan's steps instead of
## its free walk; every check after that (validator, planner, par, enemies,
## wind) is the same. A profile without plans walks as before.
##
## A plan (plain JSON):
##   name     shown by tools/nine_sheet.gd, never in the game
##   at       [from, to]: where in the nine it may come (0 first, 1 last)
##   weight   how likely among those that may come (default 1)
##   start    the tee's height in steps (a hole that goes down needs some)
##   steps    what is laid from the tee on, in order. Each is a name, or
##            [name, {options}], or {"any": [steps]} for one of several
##   cup      how it ends: a step that holds the cup (default "lane", a cup
##            at the end of a straight)
##   guards   [from, to] enemies standing round the cup's room (or the last
##            room): a combat hole. More of them later in the nine
##   profile  keys of the profile this hole changes (wind, snow, combat ...)
##   par      [from, to] allowed (default: the difficulty's, one more at the top)
##   opening  how the hole starts (OPENINGS); a run deals these too
##            (`deal_opening`). Default "pocket"
##   openings the only ones it takes, where some make it too long to fit
## Ranges [from, to] lean to the top as the difficulty rises.
##
## Steps work in the walk's own frame: columns to the right of the heading,
## rows ahead. They use HoleGenerator._Walk's helpers and leave the walk
## where the next step starts: {cell, from, heading, level, cells}; the ones
## that hold the cup return {"done": true}; {} means it did not fit.

## How a hole starts (Casey, 2026-12-25: every hole began in "a little pocket"
## and then opened up, which "makes holes feel very samey"):
##   pocket  the tee tile, one lane wide with a wall on three sides
##   room    out on the floor of the hole's own first room
##   deck    on a wide floor that narrows to the lane
##   perch   on a wide ledge, putting down over its open edge
## A profile's "openings" weighs them, its "deck" sets the look of the deck.
const OPENINGS := ["pocket", "room", "deck", "perch"]
## Steps that go straight on, so they may leave a wide floor at once. Any
## other gets a cell of lane first: its cells may not touch the deck.
const STRAIGHT_ON := ["ramp", "climb", "slide", "cascade", "leap", "plank", "waves", "machines"]
## Decks: cells across and deep.
const DECKS := [[2, 2], [3, 2], [2, 3], [3, 3], [4, 2]]

## Round corners: the curve tile's turn for each corner of a room, seen
## heading north (far left, far right, near right, near left).
const CORNER_R := {"fl": 0, "fr": 270, "nr": 180, "nl": 90}   # f far, n near, l left, r right


## Which plan hole `i` of a run's `n` random holes gets: the chapter's plans
## in an order rolled from the run's seed, each used once before any comes
## again. {} when the profile has none.
static func deal(plans: Array, run_seed: int, i: int, n := 9) -> Dictionary:
	if plans.is_empty():
		return {}
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("plans:%d" % run_seed)
	for k in 5:
		rng.randf()
	var times := {}
	var last := -1
	for slot in mini(i, n - 1) + 1:
		var t := slot / float(maxi(1, n - 1))
		# The fewest times used so far, then those whose time is running out
		# (so a plan for the first holes is not left over), then by weight.
		var least := 1 << 20
		var fit: Array = []
		for k in plans.size():
			var at: Array = plans[k].get("at", [0.0, 1.0])
			if t < float(at[0]) - 0.001 or t > float(at[1]) + 0.001 or (k == last and plans.size() > 1):
				continue
			var used := int(times.get(k, 0))
			if used < least:
				least = used
				fit.clear()
			if used == least:
				fit.append(k)
		if fit.is_empty():
			fit = [slot % plans.size()]
		var total := 0.0
		var odds: Array = []
		for k in fit:
			var left := float((plans[k].get("at", [0.0, 1.0]) as Array)[1]) - t
			var w := maxf(0.01, float(plans[k].get("weight", 1.0))) * (3.0 if left < 0.13 else (1.5 if left < 0.3 else 1.0))
			odds.append(w)
			total += w
		var x := rng.randf() * total
		var pick: int = fit[-1]
		for q in fit.size():
			x -= odds[q]
			if x <= 0.0:
				pick = fit[q]
				break
		times[pick] = int(times.get(pick, 0)) + 1
		last = pick
	return (plans[last] as Dictionary).duplicate(true)


## The openings a plan can have.
static func openings_of(plan: Dictionary) -> Array:
	var first := first_step(plan)
	var out := ["pocket", "deck"]
	if first in ["chamber", "terraces"]:
		out.append("room")
	if not first in ["climb", "ramp"]:   # not down a ledge just to climb again
		out.append("perch")
	if plan.has("openings"):
		out = out.filter(func(k): return k in plan.openings)
	return out


## The name of the step after a plan's leading lane ("" when it is one of
## several).
static func first_step(plan: Dictionary) -> String:
	for spec in (plan.get("steps", []) as Array) + [plan.get("cup", "lane")]:
		var name := String(spec[0]) if spec is Array else ("" if spec is Dictionary else String(spec))
		if name != "lead":
			return name
	return ""


## How hole `i` of a run starts: the openings its plan can have, by the
## profile's `weights`, evened out over the run and seldom the same twice
## running.
static func deal_opening(plans: Array, weights: Dictionary, run_seed: int, i: int, n := 9) -> String:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("openings:%d" % run_seed)
	var times := {}
	var last := ""
	for slot in mini(i, n - 1) + 1:
		var can := openings_of(deal(plans, run_seed, slot, n))
		var best := ""
		var least := INF
		for k: String in OPENINGS:
			var x := rng.randf()   # always rolled, so a slot's luck never hangs on the plans before it
			var weight := float(weights.get(k, 0.0))
			if weight <= 0.0 or not k in can:
				continue
			var due := (int(times.get(k, 0)) + x) / weight + (0.7 if k == last else 0.0)
			if due < least:
				least = due
				best = k
		last = best if best != "" else "pocket"
		times[last] = int(times.get(last, 0)) + 1
	return last


## The generator options for hole `i` of a run: `opts` with the hole's plan
## and how far through the random nine it is. `again` counts the tries for
## this hole: a plan that has not worked by the third gives way to another of
## the chapter's, and in the end to a free walk (a run must never stop here).
## A chapter's handcrafted half starts at hole 10; a placeholder made there
## takes a plan as the last random hole would.
static func options(opts: Dictionary, run_seed: int, i: int, again := 0) -> Dictionary:
	var plans: Array = (opts.get("profile", {}) as Dictionary).get("plans", []) if opts.get("profile") is Dictionary else []
	if plans.is_empty() or OS.get_environment("GOLF_NO_PLANS") == "1":   # the free walk, to compare
		return opts
	var out := opts.duplicate()
	out["t"] = clampf(i / 8.0, 0.0, 1.0)
	if again < 2:
		out["plan"] = deal(plans, run_seed, i)
		if again == 0:   # the second try is the plain start
			var weights: Variant = opts.profile.get("openings", HoleGenerator.DEFAULT_PROFILE.openings)
			out.plan["opening"] = deal_opening(plans, weights, run_seed, i)
	elif again < 4:
		out["plan"] = deal(plans, run_seed + again, i)
	return out


## Attempts at a plan before it is given up: one that fits passes within a
## few, and a run has others to try.
const ATTEMPTS := 16
## Of those, the ones that keep to the opening dealt; then it is the pocket.
const OPENING_TRIES := 6


## Lay the whole plan on a fresh walk. False when something did not fit.
static func run(w, plan: Dictionary) -> bool:
	var level := roll(w, plan.get("start", 0))
	var opening := String(plan.get("opening", "pocket"))
	var steps: Array = (plan.get("steps", []) as Array).duplicate(true)
	var cup: Variant = plan.get("cup", "lane")
	cup = cup.duplicate(true) if cup is Array else cup
	var cur := {}
	if opening == "pocket" or not opening in openings_of(plan):
		var tee := Vector2i.ZERO
		w._add("tee", tee, level, 0, [tee])
		w.level_of[tee] = level
		w.no_decor[tee] = true
		w.reserved[tee] = true
		cur = {"cell": Vector2i(0, -1), "from": tee, "heading": "n", "level": level, "cells": 0}
	else:
		while not steps.is_empty() and steps[0] is Array and steps[0][0] == "lead":
			steps.pop_front()   # no lane before the floor it starts on
		if opening == "room":
			cur = _on_the_floor(level)
			var first: Variant = cup if steps.is_empty() else steps[0]
			if not first is Array:
				first = [first, {}]
			var o: Dictionary = first[1] if first.size() > 1 else {}
			o["tee"] = true
			if first[0] == "chamber" and not o.has("solid"):
				# A row deeper for the lane that is gone, five at most.
				var d: Variant = o.get("d", [3, 4])
				o["d"] = d.map(func(x): return mini(5, int(x) + 1)) if d is Array else mini(5, int(d) + 1)
			first = [first[0], o]
			if steps.is_empty():
				cup = first
			else:
				steps[0] = first
		else:
			cur = perch(w, level + 1) if opening == "perch" else deck(w, level)
			if cur.is_empty():
				return false
			w.length += int(cur.cells)
			if not first_step(plan) in STRAIGHT_ON:
				steps.push_front(["lead", {"n": 1}])
		w.features.append("start_" + opening)
	for spec in steps:
		cur = _step(w, cur, spec)
		if cur.is_empty():
			return false
		w.length += int(cur.cells)
	var end := _step(w, cur, cup, true)
	if not end.get("done", false):
		return false
	w._room_decor()
	w._open_edges()
	finish_open(w)
	_torches(w)
	return true


# --- How a hole starts --------------------------------------------------------------

## Where the walk stands when the first floor it lays holds the tee.
static func _on_the_floor(level: int) -> Dictionary:
	return {"cell": Vector2i.ZERO, "from": Vector2i(0, 1), "heading": "n", "level": level, "cells": 0}


## The tee out on the open floor of the hole's first cell, seldom dead centre.
static func _free_tee(w, level: int) -> void:
	_obj(w, "tee_spot", Vector2(w.rng.randf_range(-0.45, 0.45), w.rng.randf_range(-0.1, 0.3)), level, 0, {})


## A wide floor to start on, which narrows to the lane.
static func deck(w, level: int) -> Dictionary:
	var size: Array = DECKS[w.rng.randi() % DECKS.size()]
	var o := {"w": size[0], "d": size[1], "tee": true, "uneven": 0.4}
	o.merge(w.prof.get("deck", {}), true)
	if int(size[0]) < 3:
		o["round"] = false   # two rounded corners would leave no way out
	var out := chamber(w, _on_the_floor(level), o)
	w.guard_cells.clear()   # guards belong further on
	return out


## A wide ledge to start on, one height step over the floor before it.
static func perch(w, level: int) -> Dictionary:
	var out := terraces(w, _on_the_floor(level), {"n": 1, "w": 3, "up": false, "first": 1, "exit": "ahead", "tee": true})
	w.guard_cells.clear()
	return out


## A number from [from, to], leaning to the top as the difficulty rises.
static func roll(w, range_: Variant) -> int:
	if not (range_ is Array):
		return int(range_)
	var lo := float(range_[0])
	var hi := float(range_[1])
	var lean: float = (w.difficulty - 1) / 3.0
	return roundi(lerpf(lo, hi, clampf(lean + w.rng.randf_range(-0.45, 0.45), 0.0, 1.0)))


static func _step(w, cur: Dictionary, spec: Variant, cup := false) -> Dictionary:
	var name := ""
	var o := {}
	if spec is Dictionary and spec.has("any"):
		var any: Array = spec.any
		return _step(w, cur, any[w.rng.randi() % any.size()], cup)
	if spec is Array:
		name = String(spec[0])
		o = (spec[1] as Dictionary).duplicate(true) if spec.size() > 1 else {}
	else:
		name = String(spec)
	if cup:
		o["cup"] = o.get("cup", "far")
	match name:
		"lead": return lead(w, cur, o)
		"turn": return turn(w, cur, String(o.get("side", "")))
		"bend": return bend(w, cur, String(o.get("side", "")))
		"ramp": return ramp(w, cur, bool(o.get("up", true)), bool(o.get("gentle", false)))
		"climb": return climb(w, cur, o)
		"slide": return slide(w, cur, o)
		"cascade": return cascade(w, cur, o)
		"terraces": return terraces(w, cur, o)
		"leap": return leap(w, cur, o)
		"plank": return plank(w, cur, o)
		"waves": return waves(w, cur, o)
		"machines": return ForgeSteps.machines(w, cur, o)
		"chamber": return chamber(w, cur, o)
		"snail": return snail(w, cur, o)
		"piece": return piece(w, cur, o, cup)
		"lane": return cup_lane(w, cur)
		"feature":
			var kinds: Array = o.get("kinds", ["bump"])
			w.p.feature_weights = {String(kinds[w.rng.randi() % kinds.size()]): 1.0}
			w.p.pieces_max = 0
			return w._feature(cur.cell, cur.from, cur.heading, cur.level, false)
		"room":
			var kinds: Array = o.get("kinds", ["open"])
			w.p.room_weights = {String(kinds[w.rng.randi() % kinds.size()]): 1.0}
			return w._big_room(cur.cell, cur.from, cur.heading, cur.level)
		"fork": return w._fork(cur.cell, cur.from, cur.heading, cur.level)
	push_warning("Hole plan step '%s' is not known" % name)
	return {}


## The chapters' signature set pieces (tools/make_signature_pieces.gd).
const PIECE_DIR := "res://setpieces/signature"

## One of the signature pieces in `names`.
static func piece(w, cur: Dictionary, o: Dictionary, cup: bool) -> Dictionary:
	var names: Array = o.get("names", [])
	var pc := HoleGenerator.signature_piece(String(names[w.rng.randi() % names.size()]), w.rng.randf() < 0.5)
	if pc.is_empty():
		push_warning("No signature piece %s" % [names])
		return {}
	var pool: Array = w.pool
	w.pool = [pc]
	var out: Dictionary = w._piece(cur.cell, cur.from, cur.heading, cur.level, cup)
	w.pool = pool
	if cup and not out.is_empty():
		out["done"] = true
	return out


# --- Small steps ---------------------------------------------------------------

static func straight(w, cur: Dictionary) -> Dictionary:
	return w._straight(cur.cell, cur.from, cur.heading, cur.level)


## `n` cells of plain lane; `turn` is the chance that one of them is a corner.
static func lead(w, cur: Dictionary, o: Dictionary) -> Dictionary:
	var n := roll(w, o.get("n", [1, 2]))
	var bent: int = w.rng.randi_range(0, maxi(0, n - 1)) if w.rng.randf() < float(o.get("turn", 0.0)) else -1
	var total := 0
	for i in n:
		cur = turn(w, cur) if i == bent else straight(w, cur)
		if cur.is_empty():
			return {}
		total += 1
	cur["cells"] = total
	return cur


## One corner cell to a side ("l", "r" or "" for either), the tile by the
## profile's turn weights.
static func turn(w, cur: Dictionary, side := "") -> Dictionary:
	if not w._free([cur.cell], cur.from):
		return {}
	var h := String(cur.heading)
	if side == "":
		side = "l" if w.rng.randf() < 0.5 else "r"
	var h2: String = HoleGenerator.TURN_LEFT[h] if side == "l" else HoleGenerator.TURN_RIGHT[h]
	var id: String = w._pick_weighted(w.prof.turns)
	if id == "":
		id = "corner"
	w._add(id, cur.cell, cur.level, HoleGenerator.r_for_open(id, [TileCatalog.OPPOSITE[h], h2]), [cur.cell])
	w.level_of[cur.cell] = cur.level
	w.no_decor[cur.cell] = true
	return {"cell": cur.cell + TileCatalog.DIR_VEC[h2], "from": cur.cell, "heading": h2, "level": cur.level, "cells": 1}


## The wide 2 x 2 bend, often banked (the profile's bobsled_bank).
static func bend(w, cur: Dictionary, side := "") -> Dictionary:
	var h := String(cur.heading)
	if side == "":
		return w._bobsled(cur.cell, cur.from, h, cur.level)
	return w._bobsled_turn(cur.cell, cur.from, h, cur.level, HoleGenerator.TURN_LEFT[h] if side == "l" else HoleGenerator.TURN_RIGHT[h])


## One height step up or down over two cells; `gentle` spreads the slope
## over both.
static func ramp(w, cur: Dictionary, up: bool, gentle := false) -> Dictionary:
	var h := String(cur.heading)
	var dv: Vector2i = TileCatalog.DIR_VEC[h]
	var cells := [cur.cell, cur.cell + dv]
	if (not up and int(cur.level) <= 0) or not w._free(cells, cur.from):
		return {}
	var id := "ramp_gentle" if gentle else "ramp"
	if up:
		w._add(id, cur.cell, cur.level, HoleGenerator.r_for(h), cells)
	else:
		w._add(id, cur.cell + dv, cur.level - 1, HoleGenerator.r_for(TileCatalog.OPPOSITE[h]), cells)
	w.ramps += 1
	for c in cells:
		w.no_decor[c] = true
		w.reserved[c] = true
	return {"cell": cur.cell + dv * 2, "from": cur.cell + dv, "heading": h, "level": cur.level + (1 if up else -1), "cells": 2}


static func _flip(side: String) -> String:
	return "r" if side == "l" else "l"


# --- Height -----------------------------------------------------------------------

## Up `n` height steps. `style`: "stairs" straight on, "switchback" doubling
## back over itself (a landing between), "tower" round and round one way.
static func climb(w, cur: Dictionary, o: Dictionary) -> Dictionary:
	var n := roll(w, o.get("n", [2, 3]))
	var styles: Array = o.get("style", ["stairs", "switchback", "tower"]) if not (o.get("style", "") is String and o.has("style")) else [o.style]
	var style := String(styles[w.rng.randi() % styles.size()])
	var side: String = "l" if w.rng.randf() < 0.5 else "r"
	var total := 0
	for i in n:
		cur = ramp(w, cur, true, bool(o.get("gentle", false)))
		if cur.is_empty():
			return {}
		total += 2
		if i == n - 1:
			break
		match style:
			"switchback":
				for k in 3:
					cur = straight(w, cur) if k == 1 else turn(w, cur, side)
					if cur.is_empty():
						return {}
				total += 3
				side = _flip(side)
			"tower":
				cur = turn(w, cur, side)
				if cur.is_empty():
					return {}
				total += 1
	w.features.append("climb_" + style)
	cur["cells"] = total
	return cur


## Down `n` height steps on gentle slopes with sweeping bends between them:
## a toboggan run. One touch at the top carries a ball a long way.
static func slide(w, cur: Dictionary, o: Dictionary) -> Dictionary:
	var n := roll(w, o.get("n", [2, 3]))
	var bends := float(o.get("bends", 0.7))
	var side: String = "l" if w.rng.randf() < 0.5 else "r"
	var total := 0
	for i in n:
		cur = ramp(w, cur, false, bool(o.get("gentle", true)))
		if cur.is_empty():
			return {}
		total += 2
		if i < n - 1 and w.rng.randf() < bends:
			var next := bend(w, cur, side) if w.rng.randf() < float(o.get("wide", 0.7)) else turn(w, cur, side)
			if next.is_empty():
				return {}
			cur = next
			total += int(cur.cells)
			side = _flip(side)
	w.features.append("slide")
	cur["cells"] = total
	return cur


## Down a flight of `n` ledges, one after the other: no way back up.
static func cascade(w, cur: Dictionary, o: Dictionary) -> Dictionary:
	var n := roll(w, o.get("n", [2, 3]))
	var apart := roll(w, o.get("apart", 0))
	var total := 0
	for i in n:
		cur = w._drop(cur.cell, cur.from, cur.heading, cur.level)
		if cur.is_empty():
			return {}
		total += 1
		if i < n - 1:
			for k in apart:
				cur = straight(w, cur)
				if cur.is_empty():
					return {}
				total += 1
	w.features.append("cascade")
	cur["cells"] = total
	return cur


## A room three (or `w`) cells wide in `n` + 1 terraces, one height step
## between each two, joined by a ramp at one side and then the other. The
## rest of each step is an open edge: roll off it to drop down a terrace.
## `up` false goes down instead. With `cup`, the cup is on the last terrace.
static func terraces(w, cur: Dictionary, o: Dictionary) -> Dictionary:
	var n := roll(w, o.get("n", [1, 2]))
	var up := bool(o.get("up", true))
	if not up and int(cur.level) < n:
		return {}
	var wide := roll(w, o.get("w", 3))
	var first := int(o.get("first", 2))   # rows of level floor before the first step
	var rows := first + n * 3   # then two shared rows and one more per step
	var g := {}
	var entry := 0
	var order := _shuffled(w, range(wide))
	for e in order:
		g = w._grid(cur.cell, cur.from, cur.heading, wide, rows, e)
		if not g.is_empty():
			entry = e
			break
	if g.is_empty():
		return {}
	var h := String(cur.heading)
	var back: String = TileCatalog.OPPOSITE[h]
	var lvl := int(cur.level)
	var col := 0 if entry > (wide - 1) / 2.0 else wide - 1   # the first ramp is across from the way in
	if wide % 2 == 1 and entry == wide / 2:
		col = 0 if w.rng.randf() < 0.5 else wide - 1
	var special := {}   # cells laid by a ramp
	var row := 0
	var plain: Array = []
	for i in n + 1:
		var flat_rows := first if i == 0 else 1
		for k in flat_rows:
			for c in wide:
				plain.append([Vector2i(c, row), lvl])
			row += 1
		if i == n:
			break
		var a: Vector2i = g.cells[Vector2i(col, row)]
		var b: Vector2i = g.cells[Vector2i(col, row + 1)]
		if up:
			w._add("ramp", a, lvl, HoleGenerator.r_for(h), [a, b])
		else:
			w._add("ramp", b, lvl - 1, HoleGenerator.r_for(back), [a, b])
		w.ramps += 1
		special[Vector2i(col, row)] = true
		special[Vector2i(col, row + 1)] = true
		var next := lvl + (1 if up else -1)
		for c in wide:
			if c == col:
				continue
			plain.append([Vector2i(c, row), lvl])
			plain.append([Vector2i(c, row + 1), next])
			var near: Vector2i = g.cells[Vector2i(c, row)]
			var far: Vector2i = g.cells[Vector2i(c, row + 1)]
			w.open_edges.append({"x": near.x, "y": lvl, "z": near.y, "d": h})
			w.open_edges.append({"x": far.x, "y": next, "z": far.y, "d": back})
		lvl = next
		row += 2
		col = wide - 1 - col
	var cup_key := Vector2i(-1, -1)
	if o.has("cup"):
		cup_key = Vector2i(col if n > 0 else wide - 1, rows - 1)   # away from the last ramp
	for q in plain:
		var c: Vector2i = g.cells[q[0]]
		w._add("room_cup" if q[0] == cup_key else "plaza", c, int(q[1]), 0, [c])
		w.level_of[c] = int(q[1])
		w.no_decor[c] = true
		w.reserved[c] = true
		if int(q[1]) == lvl and q[0] != cup_key:
			w.guard_cells.append(c)
	for k in special:
		w.reserved[g.cells[k]] = true
		w.no_decor[g.cells[k]] = true
	if o.has("tee"):
		_free_tee(w, int(cur.level))
	w.features.append("terraces")
	w.rooms += 1
	if o.has("cup"):
		w.cup_cell = g.cells[cup_key]
		return {"done": true}
	var ex := _exit(w, g, h, String(o.get("exit", "any")), {}, rows - 1)
	if ex.is_empty():
		return {}
	ex["level"] = lvl
	ex["cells"] = rows - n
	return ex


# --- Lanes ------------------------------------------------------------------------

## `n` gap jumps, each with a deck to land on and run up from.
static func leap(w, cur: Dictionary, o: Dictionary) -> Dictionary:
	var n := roll(w, o.get("n", 1))
	var total := 0
	for i in n:
		cur = w._gap_jump(cur.cell, cur.from, cur.heading, cur.level)
		if cur.is_empty():
			return {}
		total += 2
		if i < n - 1:
			for k in 2:
				cur = straight(w, cur)
				if cur.is_empty():
					return {}
				total += 1
	w.features.append("leap")
	cur["cells"] = total
	return cur


## `n` cells of lane with no rails on either side (one side with `one`).
static func plank(w, cur: Dictionary, o: Dictionary) -> Dictionary:
	var n := roll(w, o.get("n", [2, 3]))
	var h := String(cur.heading)
	var sides: Array = [HoleGenerator.TURN_LEFT[h], HoleGenerator.TURN_RIGHT[h]]
	if bool(o.get("one", false)):
		sides = [sides[w.rng.randi() % 2]]
	for i in n:
		cur = straight(w, cur)
		if cur.is_empty():
			return {}
		var c: Vector2i = cur.from
		w.reserved[c] = true
		for d in sides:
			w.open_edges.append({"x": c.x, "y": cur.level, "z": c.y, "d": d})
	w.features.append("plank")
	cur["cells"] = n
	return cur


## `n` cells of lane with something moving across each: "wall" (a block
## sliding from rail to rail, each out of step with the last), "gate" (a
## portcullis) or "ram" (a piston out of the rail). The planner aims
## through walls and gates marked `timed`; when to putt is up to the player.
static func waves(w, cur: Dictionary, o: Dictionary) -> Dictionary:
	var n := roll(w, o.get("n", [2, 3]))
	var kinds: Array = o.get("kinds", ["wall"])
	var kind := String(kinds[w.rng.randi() % kinds.size()])
	var gate: bool = w.rng.randf() < float(o.get("gate", 0.0))
	var period := snappedf(lerpf(3.8, 2.8, (w.difficulty - 1) / 3.0), 0.1)
	var step := 0.33 if w.rng.randf() < 0.5 else 0.5   # a rolling wave, or turn about
	for i in n + (1 if gate else 0):
		cur = straight(w, cur)
		if cur.is_empty():
			return {}
		var c: Vector2i = cur.from
		w.no_decor[c] = true
		w.reserved[c] = true
		w.straights.pop_back()   # no wind or snow bands here
		var r := HoleGenerator.r_for(cur.heading)
		var what := "gate" if i == n else kind
		match what:
			"gate":
				_obj(w, "gate", Vector2(c) * TileCatalog.CELL, cur.level, r, {"width": 1.6, "lift": 0.35, "period": 4.0, "phase": 0.0})
			"wall":
				var travel := 1.0
				var at := Vector2(c) * TileCatalog.CELL + TileCatalog.rotate_point(Vector2(-travel / 2, 0), r)
				_obj(w, "sliding_wall", at, cur.level, r, {"size": [0.6, 0.15, 0.2], "travel": travel, "period": period,
						"phase": snappedf(fposmod(i * step, 1.0), 0.01), "timed": true})
	w.features.append("waves_" + kind)
	cur["cells"] = n + (1 if gate else 0)
	return cur


## A straight and the cup tile.
static func cup_lane(w, cur: Dictionary) -> Dictionary:
	if String(w.tiles[w.used[cur.from]].t) != "straight" or w.no_decor.has(cur.from):
		cur = straight(w, cur)
		if cur.is_empty():
			return {}
		w.length += 1
	if not w._free([cur.cell], cur.from):
		return {}
	w._add("cup", cur.cell, cur.level, HoleGenerator.r_for(cur.heading), [cur.cell])
	w.level_of[cur.cell] = cur.level
	w.cup_cell = cur.cell
	w.snow_hints.append({"k": "cup_end", "cell": cur.from, "h": cur.heading})
	for c in [cur.cell, cur.from]:
		w.no_decor[c] = true
		w.reserved[c] = true
	return {"done": true}


# --- Rooms ------------------------------------------------------------------------

## A room up to `w` cells wide and `d` deep. Options:
##   shape    one of "rect", "clover" (its corners bitten out), "ell",
##            "zig" (two halves out of line), "neck" (narrow in the middle),
##            or a list to pick from. All but rect want 4 x 4 or more
##   round    rounded corners wherever two walls meet (default true)
##   solid    [w, d] of a solid block in its middle: a ring to go round
##   exit     "ahead", "side" or "any"
##   cup      "far", "centre" or "side": the cup stands in it (ends the hole)
##   decor    any of: "rolling" (mounds, dips and bowls; `shapes` weights),
##            "knoll" / "basin" (one great mound or hollow, 4 m across),
##            "graves" (rows of spike pits), "stones" (a stone circle round
##            the middle), "posts" (rows of posts, out of step), "v" (rails
##            in a V round the cup, open away from the way in), "arc" (a
##            curved wall in front of the cup), "gale" (wind across the
##            whole floor), "field" (deep snow with one swept path),
##            "drifts" (patches of snow), "whirl" (a whirlpool: a hollow
##            whose current carries the ball on), "undertow" (a current that
##            takes it back), "carousel", "line", "press", "anvils" (the
##            Club Forge's: see ForgeSteps). A list inside the list is one of
##            several
##   open     chance each of its outer sides has no rail
##   tee      the hole starts in it, where the way in would be
##   uneven   chance each rounded corner is square after all
static func chamber(w, cur: Dictionary, o: Dictionary) -> Dictionary:
	var wide := roll(w, o.get("w", [3, 4]))
	var deep := roll(w, o.get("d", [3, 4]))
	var round_ := bool(o.get("round", true))
	var decor: Array = (o.get("decor", []) as Array).map(func(x): return _one(w, x)).filter(func(x): return x != "")
	var shape := String(_one(w, o.get("shape", "rect")))
	var h := String(cur.heading)
	var solid := {}
	if o.has("solid"):
		var sw := mini(roll(w, o.solid[0]), wide - 2)
		var sd := mini(roll(w, o.solid[1]), deep - 2)
		for x in sw:
			for y in sd:
				solid[Vector2i((wide - sw) / 2 + x, (deep - sd) / 2 + y)] = true
	var gone := _bites(w, shape, wide, deep)
	var g := {}
	var entry := 0
	for e in _shuffled(w, range(wide)):
		if gone.has(Vector2i(e, 0)) or (round_ and wide >= 3 and (e == 0 or e == wide - 1) and not o.has("tee")):
			continue
		g = w._grid(cur.cell, cur.from, h, wide, deep, e, solid.keys() + gone.keys())
		if not g.is_empty():
			entry = e
			break
	if g.is_empty():
		return {}
	# The block in the middle: never built on.
	for k in solid:
		var c: Vector2i = cur.cell + g.fv * k.y + g.sv * (k.x - entry)
		if w.used.has(c) or w.void_cells.has(c):
			return {}
		w.void_cells[c] = true
	var way_in := Vector2i(entry, 0)
	var corners := _corners(g.cells, way_in) if round_ else {}
	for k in corners.keys():
		if o.has("uneven") and w.rng.randf() < float(o.uneven):
			corners.erase(k)   # some corners square
	# The way out, or the cup.
	var ex := {}
	var goal := Vector2i(-1, -1)
	if o.has("cup"):
		goal = _cup_spot(w, String(o.cup), g.cells, corners, way_in)
		if goal.x < 0:
			return {}
	else:
		ex = _exit(w, g, h, String(o.get("exit", "any")), corners)
		if ex.is_empty():
			return {}
		goal = ex.key
	var keep := {way_in: true, goal: true}   # cells that stay plain
	# What each cell is.
	var special := {}
	var base := HoleGenerator.r_for(h)
	for k in corners:
		special[k] = ["curve", posmod(int(CORNER_R[corners[k]]) + base, 360)]
	if o.has("cup"):
		special[goal] = ["room_cup", 0]
	var inside: Array = g.cells.keys().filter(func(k): return not special.has(k) and not keep.has(k))
	inside.sort()
	var big := ""   # one great landform, 2 x 2 cells
	for kind in ["knoll", "basin"]:
		if decor.has(kind):
			big = kind
	if decor.has("whirl") and big == "":
		big = "basin"
	var big_at := Vector2i(-1, -1)
	if big != "":
		var fits: Array = inside.filter(func(k): return [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)].all(func(d): return inside.has(k + d)))
		if fits.is_empty():
			return {}
		# Nearest the line from the way in to the goal: it has to be played.
		var mid := (Vector2(way_in) + Vector2(goal)) / 2 - Vector2(0.5, 0.5)
		fits.sort_custom(func(a, b): return Vector2(a).distance_squared_to(mid) < Vector2(b).distance_squared_to(mid))
		big_at = fits[0 if w.rng.randf() < 0.7 else w.rng.randi() % fits.size()]
		for d in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)]:
			special[big_at + d] = ["", 0]
			inside.erase(big_at + d)
	if decor.has("rolling"):
		var shapes: Dictionary = o.get("shapes", {"room_mound": 1.0, "room_dip": 1.0, "bowl": 0.6})
		for k in _shuffled(w, inside).slice(0, maxi(2, roundi(inside.size() * w.rng.randf_range(0.35, 0.55)))):
			special[k] = [w._pick_weighted(shapes), 0]
	if decor.has("graves"):
		for k in _graves(w, inside, wide, special):
			special[k] = ["pit", 0]
	var o0: Vector2 = Vector2(cur.cell) * TileCatalog.CELL
	var fvf := Vector2(g.fv)
	var svf := Vector2(g.sv)
	var at := func(x: float, y: float) -> Vector2: return o0 + (fvf * y + svf * (x - entry)) * TileCatalog.CELL
	var level := int(cur.level)
	if decor.has("whirl"):
		w.currents.append({"at": at.call(big_at.x + 0.5, big_at.y + 0.5), "level": level, "on": true})
	if decor.has("undertow"):
		# In the way of the straight line, so it has to be steered past.
		var free := inside.filter(func(k): return not special.has(k))
		if free.is_empty():
			return {}
		var mid := (Vector2(way_in) + Vector2(goal)) / 2
		free.sort_custom(func(a, b): return Vector2(a).distance_squared_to(mid) < Vector2(b).distance_squared_to(mid))
		w.currents.append({"at": at.call(free[0].x, free[0].y), "level": level, "on": false})
		keep[free[0]] = true
	if big != "":
		var c: Vector2i = g.cells[big_at]
		w._add(big, c, level, base, [c, c + g.sv, c + g.fv, c + g.sv + g.fv])
	for k in g.cells:
		var c: Vector2i = g.cells[k]
		var t: Array = special.get(k, ["plaza", 0])
		if String(t[0]) != "":
			w._add(String(t[0]), c, level, int(t[1]), [c])
		w.level_of[c] = level
		w.no_decor[c] = true
		w.reserved[c] = true
		if String(t[0]) == "plaza" and not keep.has(k):
			w.guard_cells.append(c)
	_open_sides(w, g, corners, way_in, float(o.get("open", 0.0)), level, h)
	if o.has("tee"):
		_free_tee(w, level)
	# What stands in it.
	var fits_in := func(q: Vector2) -> bool: return _on_floor(q, g.cells, corners, special)
	if decor.has("stones"):
		_stone_circle(w, Vector2(goal) if o.has("cup") else Vector2((wide - 1) / 2.0, (deep - 1) / 2.0), level, at, fits_in)
	if decor.has("posts"):
		_posts(w, wide, deep, [way_in, goal], level, at, fits_in)
	if o.has("cup"):
		var cup: Vector2 = Vector2(g.cells[goal]) * TileCatalog.CELL
		if decor.has("v"):
			var apex: Vector2 = cup - fvf * w.rng.randf_range(0.45, 0.55)
			var arm: float = w.rng.randf_range(1.0, 1.3)
			for sgn in [-1.0, 1.0]:
				_rail(w, apex, apex + fvf * arm + svf * arm * sgn, level)
		if decor.has("arc"):
			_arc_wall(w, cup, fvf, svf, level)
	ForgeSteps.furnish(w, decor, wide, deep, way_in, goal, o.has("cup"), solid, at, fits_in, level, h)
	if decor.has("gale"):
		_gale(w, at, wide, deep, level, h)
	if decor.has("field"):
		_snow_field(w, wide, deep, way_in, goal, at, g.cells, corners, special)
	if decor.has("drifts"):
		_drifts(w, wide, deep, [way_in, goal], at, g.cells, corners, special)
	w.features.append("chamber" + ("" if decor.is_empty() else "_" + "_".join(decor)))
	w.rooms += 1
	if o.has("cup"):
		w.cup_cell = g.cells[goal]
		return {"done": true}
	ex["level"] = level
	ex["cells"] = deep
	return ex


const SIDES := {"f": Vector2i(0, 1), "n": Vector2i(0, -1), "l": Vector2i(-1, 0), "r": Vector2i(1, 0)}


## Cells left out of a room's rectangle for its shape.
static func _bites(w, shape: String, wide: int, deep: int) -> Dictionary:
	var gone := {}
	if wide < 4 or deep < 4:
		return gone
	var left: bool = w.rng.randf() < 0.5
	match shape:
		"clover":
			for k in [Vector2i(0, 0), Vector2i(wide - 1, 0), Vector2i(0, deep - 1), Vector2i(wide - 1, deep - 1)]:
				gone[k] = true
		"ell":
			for x in wide / 2:
				for y in deep / 2:
					gone[Vector2i(x if left else wide - 1 - x, deep - 1 - y)] = true
		"zig":
			for y in deep:
				var near := y < deep / 2
				gone[Vector2i(0 if near == left else wide - 1, y)] = true
		"neck":
			for y in range(deep / 2, deep / 2 + (1 if deep % 2 == 1 else 0) + (1 if deep % 2 == 0 and deep > 4 else 0)):
				gone[Vector2i(0, y)] = true
				gone[Vector2i(wide - 1, y)] = true
	return gone


## The cells where two outer walls meet, and which corner of the cell that is
## (CORNER_R): they get a rounded wall.
static func _corners(cells: Dictionary, way_in: Vector2i) -> Dictionary:
	var out := {}
	for k in cells:
		var bare := {}
		for d in SIDES:
			if not cells.has(k + SIDES[d]) and not (k == way_in and d == "n"):
				bare[d] = true
		if bare.size() != 2:
			continue
		for c in CORNER_R:
			if bare.has(String(c)[0]) and bare.has(String(c)[1]):
				out[k] = c
	return out


## Is q (a room's columns and rows) on its level floor, clear of the walls?
static func _on_floor(q: Vector2, cells: Dictionary, corners: Dictionary, special: Dictionary) -> bool:
	const IN := 0.24   # of a cell
	for d in [Vector2.ZERO, Vector2(IN, 0), Vector2(-IN, 0), Vector2(0, IN), Vector2(0, -IN)]:
		var p: Vector2 = q + d
		var k := Vector2i(roundi(p.x), roundi(p.y))
		if not cells.has(k):
			return false
		if corners.has(k):
			if p.distance_to(_arc_centre(k, corners[k])) > 0.86:
				return false
		elif special.has(k) and not String(special[k][0]) in ["plaza", "room_cup"]:
			return false
	return true


## Where a rounded corner's arc is centred: the cell's inner corner.
static func _arc_centre(k: Vector2i, corner: String) -> Vector2:
	return Vector2(k) + Vector2(0.5 if corner[1] == "l" else -0.5, -0.5 if corner[0] == "f" else 0.5)


## A lane that winds in on itself like a snail shell and ends at the cup in
## the middle: 3 x 3 cells with rails between the turns, every corner round.
static func snail(w, cur: Dictionary, o: Dictionary) -> Dictionary:
	var h := String(cur.heading)
	var left: bool = w.rng.randf() < 0.5
	var g: Dictionary = w._grid(cur.cell, cur.from, h, 3, 3, 2 if left else 0)
	if g.is_empty():
		return {}
	# Up one side, across the far end, down the other and in (mirrored for
	# `left`); each entry is [cell, heading in, heading out].
	var fwd := h
	var back: String = TileCatalog.OPPOSITE[h]
	var over: String = HoleGenerator.TURN_LEFT[h] if left else HoleGenerator.TURN_RIGHT[h]
	var home: String = TileCatalog.OPPOSITE[over]
	var x := func(c: int) -> int: return 2 - c if left else c
	var path := [[Vector2i(0, 0), fwd, fwd], [Vector2i(0, 1), fwd, fwd], [Vector2i(0, 2), fwd, over], [Vector2i(1, 2), over, over],
			[Vector2i(2, 2), over, back], [Vector2i(2, 1), back, back], [Vector2i(2, 0), back, home], [Vector2i(1, 0), home, fwd]]
	for q in path:
		var c: Vector2i = g.cells[Vector2i(x.call(q[0].x), q[0].y)]
		if q[1] == q[2]:
			w._add("straight", c, cur.level, w._axis_r(q[1]), [c])
		else:
			w._add("curve", c, cur.level, HoleGenerator.r_for_open("curve", [TileCatalog.OPPOSITE[q[1]], q[2]]), [c])
	var mid: Vector2i = g.cells[Vector2i(1, 1)]
	w._add("cup", mid, cur.level, HoleGenerator.r_for(fwd), [mid])
	for k in g.cells:
		w.level_of[g.cells[k]] = cur.level
		w.no_decor[g.cells[k]] = true
		w.reserved[g.cells[k]] = true
	w.cup_cell = mid
	w.length += 8
	w.features.append("snail")
	return {"done": true}


# --- What stands in a room -----------------------------------------------------------

## Cells for a room's graves: every other cell of every other row, so there is
## always a path between.
static func _graves(w, inside: Array, wide: int, special: Dictionary) -> Array:
	var shift: int = w.rng.randi_range(0, 1)
	var free: Array = inside.filter(func(k): return not special.has(k))
	var out: Array = free.filter(func(k): return k.y % 2 == 1 and (k.x + shift) % 2 == 1)
	if out.is_empty() and not free.is_empty():
		out = [free[free.size() / 2]]
	return _shuffled(w, out).slice(0, 5)


## A ring of standing stones round `middle` (columns and rows), gaps wide
## enough to putt through.
static func _stone_circle(w, middle: Vector2, level: int, at: Callable, fits_in: Callable) -> void:
	var n: int = w.rng.randi_range(5, 7)
	var radius: float = w.rng.randf_range(0.62, 0.8)
	var turn_: float = w.rng.randf() * TAU
	for i in n:
		var q: Vector2 = middle + Vector2.from_angle(turn_ + TAU * i / n + w.rng.randf_range(-0.12, 0.12)) * (radius + w.rng.randf_range(-0.04, 0.06))
		if fits_in.call(q):
			_obj(w, "pillar", at.call(q.x, q.y), level, 0, {"radius": snappedf(w.rng.randf_range(0.13, 0.2), 0.01), "height": snappedf(w.rng.randf_range(0.3, 0.55), 0.01)})


## Rows of posts across a room, every other row shifted half a gap.
static func _posts(w, wide: int, deep: int, clear: Array, level: int, at: Callable, fits_in: Callable) -> void:
	var radius := snappedf(w.rng.randf_range(0.1, 0.14), 0.01)
	for row in range(1, deep):
		for col in wide + 1:
			var q := Vector2(col - 0.5 + (0.5 if row % 2 == 0 else 0.0), row - 0.5)
			if fits_in.call(q) and not clear.any(func(k): return q.distance_to(Vector2(k)) < 0.5):
				_obj(w, "pillar", at.call(q.x, q.y), level, 0, {"radius": radius, "height": 0.35})


## A curved wall between the way in and the cup, its round side to the door.
static func _arc_wall(w, cup: Vector2, fvf: Vector2, svf: Vector2, level: int) -> void:
	var c := Vector2i(roundi(cup.x / TileCatalog.CELL), roundi(cup.y / TileCatalog.CELL))
	var radius: float = w.rng.randf_range(0.75, 0.95)
	var span: float = w.rng.randf_range(0.42, 0.6) * PI
	var pts := []
	for k in 9:
		var ang := lerpf(-span, span, k / 8.0)
		var d := (-fvf * cos(ang) + svf * sin(ang)) * radius
		pts.append([snappedf(d.x, 0.01), snappedf(d.y, 0.01)])
	w.objects.append({"type": CurveWall.TYPE, "x": c.x, "y": level, "z": c.y, "r": 0,
			"params": {"points": pts, "closed": false, "height": CurveWall.DEFAULT_HEIGHT, "thickness": CurveWall.DEFAULT_THICKNESS}})


## Wind across the whole room: one lane as long as the room is wide.
## Offered to the generator, which keeps it if the hole still plays.
static func _gale(w, at: Callable, wide: int, deep: int, level: int, h: String) -> void:
	var to: String = HoleGenerator.TURN_LEFT[h] if w.rng.randf() < 0.5 else HoleGenerator.TURN_RIGHT[h]
	var row: float = w.rng.randi_range(1, maxi(1, deep - 2))
	var mid: Vector2 = at.call((wide - 1) / 2.0, row)
	var r := HoleGenerator.r_for(to)
	var c := Vector2i(roundi(mid.x / TileCatalog.CELL), roundi(mid.y / TileCatalog.CELL))
	var off := TileCatalog.unrotate_point(mid - Vector2(c) * TileCatalog.CELL, r)
	var strength := clampf(snappedf(lerpf(0.5, 0.9, (w.difficulty - 1) / 3.0) * float(w.prof.get("wind_strength", 1.0)), 0.05),
			WindField.MIN_STRENGTH, WindField.MAX_STRENGTH)
	w.wind_extra.append({"type": WindField.TYPE, "x": c.x, "y": level, "z": c.y, "r": r,
			"params": {"size": [snappedf(w.rng.randf_range(1.5, 2.0), 0.25), wide * TileCatalog.CELL], "strength": strength,
			"offset": [snappedf(off.x, 0.01), snappedf(off.y, 0.01)]}})


## Snow over the room's flat floor but for one swept path from the way in to
## `goal`, which bends on the way: stay on it, or plough straight through.
static func _snow_field(w, wide: int, deep: int, way_in: Vector2i, goal: Vector2i, at: Callable, cells: Dictionary, corners: Dictionary, special: Dictionary) -> void:
	var swing: float = w.rng.randf_range(0.8, 1.4) * (1.0 if way_in.x < (wide - 1) / 2.0 or (way_in.x * 2 == wide - 1 and w.rng.randf() < 0.5) else -1.0)
	var a := Vector2(way_in) + Vector2(0, -0.5)
	var b := Vector2(goal)
	var mid := (a + b) / 2 + Vector2(swing, 0)
	mid.x = clampf(mid.x, 0.1, wide - 1.1)
	var line: Array[Vector2] = []
	for k in 13:
		var t := k / 12.0
		line.append(a.lerp(mid, t).lerp(mid.lerp(b, t), t))   # a smooth bend
	_snow_where(w, wide, deep, at, cells, corners, special, func(q: Vector2) -> bool:
		for n in line.size() - 1:
			if Geometry2D.get_closest_point_to_segment(q, line[n], line[n + 1]).distance_to(q) < 0.3:   # a path 1.2 m wide
				return false
		return true)


## A few round patches of snow, clear of the way in and the goal.
static func _drifts(w, wide: int, deep: int, clear: Array, at: Callable, cells: Dictionary, corners: Dictionary, special: Dictionary) -> void:
	var blobs: Array = []
	for k in _shuffled(w, cells.keys().filter(func(k): return not clear.has(k))).slice(0, w.rng.randi_range(2, 3)):
		blobs.append([Vector2(k) + Vector2(w.rng.randf_range(-0.3, 0.3), w.rng.randf_range(-0.3, 0.3)), w.rng.randf_range(0.42, 0.66)])
	_snow_where(w, wide, deep, at, cells, corners, special, func(q: Vector2) -> bool:
		return blobs.any(func(e): return q.distance_to(e[0]) < e[1]))


## Snow on every half metre square of a room's flat floor that `wanted`
## says, joined into as few rectangles as rows allow.
static func _snow_where(w, wide: int, deep: int, at: Callable, cells: Dictionary, corners: Dictionary, special: Dictionary, wanted: Callable) -> void:
	const Q := 4   # squares per cell side
	var snowy := {}
	for k in cells:
		var corner := String(corners.get(k, ""))
		if corner == "" and not String((special.get(k, ["plaza"]) as Array)[0]) in ["plaza", "room_cup"]:
			continue
		for i in Q:
			for j in Q:
				var q := Vector2(k) + Vector2((i + 0.5) / Q - 0.5, (j + 0.5) / Q - 0.5)
				if corner != "" and q.distance_to(_arc_centre(k, corner)) > 0.8:
					continue   # past a rounded wall
				if wanted.call(q):
					snowy[Vector2i(k.x * Q + i, k.y * Q + j)] = true
	var open := {}   # [x0, x1] -> [first row, last row]
	var done: Array = []
	for y in range(0, deep * Q + 1):
		var runs := {}
		var x := 0
		while x < wide * Q:
			if snowy.has(Vector2i(x, y)):
				var x0 := x
				while snowy.has(Vector2i(x, y)):
					x += 1
				runs[Vector2i(x0, x)] = true
			else:
				x += 1
		for key in open.keys():
			if not runs.has(key):
				done.append([key, open[key]])
				open.erase(key)
		for key in runs:
			if open.has(key):
				open[key][1] = y
			else:
				open[key] = [y, y]
	for e in done:
		var p0: Vector2 = at.call(e[0].x / float(Q) - 0.5, e[1][0] / float(Q) - 0.5)
		var p1: Vector2 = at.call(e[0].y / float(Q) - 0.5, (e[1][1] + 1) / float(Q) - 0.5)
		w.snow_rects.append(Rect2(p0, Vector2.ZERO).expand(p1))


# --- Shared ------------------------------------------------------------------------

## An object at `xz` (hole metres), whatever its turn.
static func _obj(w, type: String, xz: Vector2, level: int, r: int, params: Dictionary) -> void:
	var c := Vector2i(roundi(xz.x / TileCatalog.CELL), roundi(xz.y / TileCatalog.CELL))
	var off := TileCatalog.unrotate_point(xz - Vector2(c) * TileCatalog.CELL, r)
	params["offset"] = [snappedf(off.x, 0.01), snappedf(off.y, 0.01)]
	w.objects.append({"type": type, "x": c.x, "y": level, "z": c.y, "r": r, "params": params})


static func _rail(w, a: Vector2, b: Vector2, level: int) -> void:
	var c := Vector2i(roundi(a.x / TileCatalog.CELL), roundi(a.y / TileCatalog.CELL))
	var o := Vector2(c) * TileCatalog.CELL
	w.objects.append({"type": "rail", "x": c.x, "y": level, "z": c.y, "r": 0, "params": {
			"a": [snappedf(a.x - o.x, 0.01), snappedf(a.y - o.y, 0.01)], "b": [snappedf(b.x - o.x, 0.01), snappedf(b.y - o.y, 0.01)]}})


static func _one(w, x: Variant) -> Variant:
	return x[w.rng.randi() % x.size()] if x is Array else x


static func _shuffled(w, a: Variant) -> Array:
	var out: Array = Array(a)
	w._shuffle(out)
	return out


## A way out of a room: {cell, from, heading, key} (key = its cell in the
## room's columns and rows), through the far side or a side wall, where
## there is room to go on. Never from a rounded corner. `row` >= 0 holds
## side exits to that row on.
static func _exit(w, g: Dictionary, h: String, want: String, corners := {}, row := 1) -> Dictionary:
	var ways: Array = []
	var dirs := {"f": [g.fv, h], "l": [-g.sv, HoleGenerator.TURN_LEFT[h]], "r": [g.sv, HoleGenerator.TURN_RIGHT[h]]}
	for k: Vector2i in g.cells:
		if corners.has(k) or k.y < row:
			continue
		for d in dirs:
			if (want == "side" and d == "f") or (want == "ahead" and d != "f") or g.cells.has(k + SIDES[d]):
				continue
			ways.append([k, dirs[d][0], dirs[d][1]])
	ways.sort()
	for q in _shuffled(w, ways):
		var last: Vector2i = g.cells[q[0]]
		var out: Vector2i = q[1]
		var side := Vector2i(-out.y, out.x)
		var ok := true
		for c: Vector2i in [last + out, last + out * 2, last + out + side, last + out - side]:
			ok = ok and not w.used.has(c) and not w.void_cells.has(c) and not g.cells.values().has(c)
		if ok:
			return {"cell": last + out, "from": last, "heading": q[2], "key": q[0]}
	return {}


## The room's cell for the cup, or (-1, -1).
static func _cup_spot(w, want: String, cells: Dictionary, corners: Dictionary, way_in: Vector2i) -> Vector2i:
	var free: Array = cells.keys().filter(func(k): return not corners.has(k) and k != way_in and k.y >= 1)
	if free.is_empty():
		return Vector2i(-1, -1)
	free.sort()
	var mid := Vector2.ZERO
	var far := 0
	for k in cells:
		mid += Vector2(k) / cells.size()
	for k in free:
		far = maxi(far, k.y)
	match want:
		"centre":
			free.sort_custom(func(a, b): return Vector2(a).distance_squared_to(mid) < Vector2(b).distance_squared_to(mid))
			return free[0]
		"side":
			var walled: Array = free.filter(func(k): return k.y >= 1 and (not cells.has(k + SIDES.l) or not cells.has(k + SIDES.r)))
			return walled[w.rng.randi() % walled.size()] if not walled.is_empty() else free[-1]
	var row: Array = free.filter(func(k): return k.y == far)
	return row[w.rng.randi() % row.size()]


## Leave the rail off some of a room's outer sides, a whole side at a time
## (a broken deck, not a comb). Never beside the way in.
static func _open_sides(w, g: Dictionary, corners: Dictionary, way_in: Vector2i, share: float, level: int, h: String) -> void:
	if share <= 0.0:
		return
	var way := {"f": h, "l": HoleGenerator.TURN_LEFT[h], "r": HoleGenerator.TURN_RIGHT[h]}
	for d in way:
		if w.rng.randf() >= share:
			continue
		for k: Vector2i in g.cells:
			if corners.has(k) or g.cells.has(k + SIDES[d]) or (d != "f" and k.y == way_in.y):
				continue
			var c: Vector2i = g.cells[k]
			if not w.void_cells.has(c + TileCatalog.DIR_VEC[way[d]]):
				w.maybe_open.append({"x": c.x, "y": level, "z": c.y, "d": way[d]})


## Three torches on rail corners spread along the hole. Only on square,
## walled corners: a torch beside a curve or an open edge stood on nothing.
static func _torches(w) -> void:
	var spots: Array = []
	var open := {}
	for e in w.open_edges:
		open[[Vector2i(e.x, e.z), String(e.d)]] = true
	for t in w.tiles:
		if not String(t.t) in ["tee", "straight", "plaza", "cup", "room_cup", "dead_end", "room_mound", "room_dip"]:
			continue
		var c := Vector2i(t.x, t.z)
		for d in [Vector2(-0.9, 0.9), Vector2(0.9, 0.9), Vector2(0.9, -0.9), Vector2(-0.9, -0.9)]:
			var a := [c, "e" if d.x > 0 else "w"]
			var b := [c, "s" if d.y > 0 else "n"]
			if w._corner_walled(c, d) and not open.has(a) and not open.has(b):
				spots.append([c, int(t.y), d])
				break
	if spots.is_empty():
		return
	var picks: Array = [spots[0]]
	while picks.size() < 3:
		var best: Variant = null
		var far := 3.0
		for s in spots:
			var near := INF
			for q in picks:
				near = minf(near, Vector2(s[0]).distance_to(Vector2(q[0])))
			if near > far:
				far = near
				best = s
		if best == null:
			break
		picks.append(best)
	for s in picks:
		w.objects.append({"type": "torch", "x": s[0].x, "y": s[1], "z": s[0].y, "r": 0, "params": {"offset": [s[2].x, s[2].y]}})


# --- After the walk -----------------------------------------------------------------

## Open sides asked for by rooms, once every cell is known: not where the
## route went on.
static func finish_open(w) -> void:
	for e in w.maybe_open:
		if not w.used.has(Vector2i(e.x, e.z) + TileCatalog.DIR_VEC[e.d]):
			w.open_edges.append(e)


## The hole's currents (hidden pipes): a whirlpool lets the ball out on
## level floor further on, rolling towards the cup; an undertow lets it out
## back near the tee. Each needs a clear cell to come up in, no higher than
## where it goes down; one without is left out (its bowl stays).
static func lay_currents(w, h: HoleData) -> int:
	if w.currents.is_empty():
		return 0
	var cells: Array = []
	for st in w.straights:
		if String(w.tiles[st.tile].t) == "straight":
			cells.append(st.cell)
	for c in w.guard_cells:
		cells.append(c)
	var busy := {}
	for o in h.objects:
		if String(o.type) != "torch":
			busy[Vector2i(o.x, o.z)] = true
	var cup := Vector2(w.cup_cell) * TileCatalog.CELL
	var n := 0
	for cu in w.currents:
		var best: Variant = null
		var score := INF
		for c: Vector2i in cells:
			var p := Vector2(c) * TileCatalog.CELL
			if busy.has(c) or c == w.cup_cell or int(w.level_of.get(c, 99)) > int(cu.level) or p.distance_to(cu.at) < 3.5:
				continue
			var s: float
			if cu.on:
				s = absf(p.distance_to(cup) - 3.0)
				if p.distance_to(cup) > (cu.at as Vector2).distance_to(cup) - 1.0:
					continue   # a whirlpool that gains nothing
			else:
				s = p.length()
				if p.distance_to(cup) < (cu.at as Vector2).distance_to(cup):
					continue
			if s < score:
				score = s
				best = c
		if best == null:
			continue
		var out := Vector2(best) * TileCatalog.CELL
		# Out along the lane or room towards where the ball should go next.
		var aim: Vector2 = (cup - out) if cu.on else Vector2(0, -1)
		var r := 0
		var fit := -INF
		for d in TileCatalog.DIRS:
			var dv := Vector2(TileCatalog.DIR_VEC[d])
			if not w.used.has(best + TileCatalog.DIR_VEC[d]):
				continue
			if dv.dot(aim) > fit:
				fit = dv.dot(aim)
				r = HoleGenerator.r_for(d)
		var c0 := Vector2i(roundi(cu.at.x / TileCatalog.CELL), roundi(cu.at.y / TileCatalog.CELL))
		var off := TileCatalog.unrotate_point(cu.at - Vector2(c0) * TileCatalog.CELL, r)
		var to: Vector2 = out - cu.at
		h.add_object("pipe", c0.x, int(cu.level), c0.y, r, {"to": [snappedf(to.x, 0.01), snappedf(to.y, 0.01)],
				"speed": 1.4 if cu.on else 1.0, "spread": 0.0, "offset": [snappedf(off.x, 0.01), snappedf(off.y, 0.01)]})
		busy[best] = true
		# Marked as in the chapter's own Undertow (hole 13): gold candles by a
		# current that carries you on, a skull by one that takes you back.
		if cu.on:
			for sgn in [-1.0, 1.0]:
				_mark(h, "candles", cu.at + Vector2(1.55, 1.55 * sgn) * sgn, int(cu.level))
		else:
			_mark(h, "skull", cu.at + Vector2(0.4, 0.4), int(cu.level))
		n += 1
	return n


static func _mark(h: HoleData, type: String, xz: Vector2, level: int) -> void:
	var c := Vector2i(roundi(xz.x / TileCatalog.CELL), roundi(xz.y / TileCatalog.CELL))
	var off := xz - Vector2(c) * TileCatalog.CELL
	h.add_object(type, c.x, level, c.y, 0, {"offset": [snappedf(off.x, 0.01), snappedf(off.y, 0.01)]})


## Guards round the cup (or in the last room): [{kind, pos, r}] like
## CombatRules.place_enemies, on clear level cells of the plan's rooms,
## nearest the cup first, facing the way in.
static func place_guards(w, h: HoleData, kinds: Array, planner: HolePlanner, rng: RandomNumberGenerator) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var spots: Array = []
	for c: Vector2i in w.guard_cells:
		var y := int(w.level_of.get(c, 0)) * TileCatalog.STEP
		var base := Vector2(c) * TileCatalog.CELL
		for t in 4:
			var p := base + Vector2(rng.randf_range(-0.45, 0.45), rng.randf_range(-0.45, 0.45)) * (1.0 if t < 3 else 0.0)
			if planner.clearance(p) >= 0.45 and not planner.on_belt(p, 0.3) and p.distance_to(Vector2(h.cup.x, h.cup.z)) >= 1.5 and p.distance_to(Vector2(h.tee.x, h.tee.z)) >= 3.0:
				spots.append(Vector3(p.x, y, p.y))
				break
	spots.sort_custom(func(a, b): return a.distance_to(h.cup) < b.distance_to(h.cup))
	for kind in kinds:
		for s: Vector3 in spots:
			if out.any(func(e): return Vector2(e.pos.x - s.x, e.pos.z - s.z).length() < 2.1):
				continue
			var to_tee := Vector2(h.tee.x - s.x, h.tee.z - s.z)
			var r := snappedi(int(rad_to_deg(atan2(to_tee.x, to_tee.y))), 15)
			var e := {"kind": String(kind), "pos": s, "r": posmod(r, 360)}
			if String(kind) == CombatRules.PATROLLER:
				e["travel"] = 0.5
			out.append(e)
			break
	return out
