class_name ForgeSteps
extends RefCounted
## The Club Forge's own steps in a hole plan (HolePlans; chapter 5,
## 2026-12-24): lanes with the dwarves' machines on them and rooms worked by
## belts. Everything is laid while the hole is walked, so the planner plays it
## like the rest: it aims off for belts, and a hammer or a puffing bellows is
## the player's to time.
##
##   ["machines", {"n": [1, 3], "kinds": ["hammer"], "gap": 1}]
##     `n` cells of lane with one machine each, `gap` plain cells between:
##       hammer   a trip hammer over the lane, each a beat behind the last
##       cross    a belt across the lane, every other one the other way
##       with     a belt along two cells, the way the hole goes
##       against  the same, running back (hit it firmly)
##       bellows  a pair of bellows puffing over the lane, no rail opposite
##   chamber decor:
##     "carousel"  four belts in a ring round the middle (4 x 4 cells or more)
##     "line"      one long belt from wall to wall across the room
##     "press"     a hammer standing in front of the cup
##     "anvils"    anvils to go round or bank off
## Every number is a GUESS until Casey has played them.

const CELL := TileCatalog.CELL


static func machines(w, cur: Dictionary, o: Dictionary) -> Dictionary:
	var n := HolePlans.roll(w, o.get("n", [1, 2]))
	var kinds: Array = o.get("kinds", ["hammer"])
	var kind := String(kinds[w.rng.randi() % kinds.size()])
	var gap := int(o.get("gap", 0 if kind == "hammer" or kind == "bellows" else 1))
	var hard: float = (w.difficulty - 1) / 4.0
	var side := 1.0 if w.rng.randf() < 0.5 else -1.0
	var period := snappedf(lerpf(3.6, 2.9, hard), 0.1)
	var total := 0
	for i in n:
		if i > 0:
			for k in gap:
				cur = HolePlans.straight(w, cur)
				if cur.is_empty():
					return {}
				total += 1
		var long := 2 if kind == "with" or kind == "against" else 1
		for k in long:
			cur = HolePlans.straight(w, cur)
			if cur.is_empty():
				return {}
			total += 1
			var c: Vector2i = cur.from
			w.no_decor[c] = true
			w.reserved[c] = true
			w.straights.pop_back()   # no wind or snow here
		var c: Vector2i = cur.from
		var h := String(cur.heading)
		var r := HoleGenerator.r_for(h)
		var mid := Vector2(c) * CELL
		var fwd := Vector2(TileCatalog.DIR_VEC[h])
		match kind:
			"hammer":
				HolePlans._obj(w, "hammer", mid, cur.level, r, {"size": [1.35, 0.3, 0.45], "span": 2.2, "period": period,
						"phase": snappedf(fposmod(-i * 0.22, 1.0), 0.01)})
			"cross":
				var way: String = HoleGenerator.TURN_LEFT[h] if side * (1 if i % 2 == 0 else -1) > 0 else HoleGenerator.TURN_RIGHT[h]
				HolePlans._obj(w, "belt", mid, cur.level, HoleGenerator.r_for(way), {"size": [_step(lerpf(0.75, 1.25, hard)), 1.8], "speed": _speed(w)})
			"with", "against":
				var way := h if kind == "with" else String(TileCatalog.OPPOSITE[h])
				HolePlans._obj(w, "belt", mid - fwd * CELL / 2.0, cur.level, HoleGenerator.r_for(way),
						{"size": [_step(w.rng.randf_range(0.9, 1.3)) if kind == "with" else 1.8, 3.25], "speed": _speed(w)})
			"bellows":
				var from: String = HoleGenerator.TURN_LEFT[h] if side > 0 else HoleGenerator.TURN_RIGHT[h]
				var to: String = TileCatalog.OPPOSITE[from]
				HolePlans._obj(w, WindField.TYPE, mid, cur.level, HoleGenerator.r_for(to), {"size": [1.5, CELL], "strength": 2.25,
						"bellows": true, "pulse": [3.6, 0.4, snappedf(fposmod(-0.24 * i, 1.0), 0.01)]})
				w.open_edges.append({"x": c.x, "y": cur.level, "z": c.y, "d": to})
	w.features.append("machines_" + kind)
	cur["cells"] = total
	return cur


## A room's belts, hammer and anvils. `way_in` and `goal` are its columns and
## rows; `at` gives hole metres for one.
static func furnish(w, decor: Array, wide: int, deep: int, way_in: Vector2i, goal: Vector2i, cup: bool, solid: Dictionary, at: Callable, fits: Callable, level: int, h: String) -> void:
	var left: String = HoleGenerator.TURN_LEFT[h]
	var right: String = HoleGenerator.TURN_RIGHT[h]
	var back: String = TileCatalog.OPPOSITE[h]
	var turn := 1 if w.rng.randf() < 0.5 else -1
	if decor.has("carousel") and wide >= 4 and deep >= 4:
		var mid := Vector2((wide - 1) / 2.0, (deep - 1) / 2.0)
		var reach := 1.0 if mini(wide, deep) < 5 else 1.3      # cells from the middle
		if not solid.is_empty():   # round the block, in the lanes beside it
			mid = Vector2.ZERO
			for k: Vector2i in solid:
				mid += Vector2(k) / solid.size()
			reach = 1.5
		var size := [0.9, minf(reach * 2.0 - 0.7, 1.9) * CELL]
		# Far side, right, near, left: each runs into the next.
		var ways := [right, back, left, h] if turn > 0 else [left, h, right, back]
		var spots := [Vector2(0, reach), Vector2(reach, 0), Vector2(0, -reach), Vector2(-reach, 0)]
		for k in 4:
			var q: Vector2 = mid + spots[k]
			HolePlans._obj(w, "belt", at.call(q.x, q.y), level, HoleGenerator.r_for(ways[k]), {"size": size.duplicate(), "speed": _speed(w)})
	if decor.has("line"):
		var row := clampf((way_in.y + goal.y) / 2.0, 1.0, deep - 2.0)
		var mid: Vector2 = at.call((wide - 1) / 2.0, row)
		HolePlans._obj(w, "belt", mid, level, HoleGenerator.r_for(left if turn > 0 else right), {"size": [1.25, wide * CELL - 0.2], "speed": _speed(w)})
	if decor.has("press") and cup:
		var q := Vector2(goal.x, goal.y - 0.62)
		if goal.y >= 1:
			HolePlans._obj(w, "hammer", at.call(q.x, q.y), level, HoleGenerator.r_for(h), {"size": [1.35, 0.3, 0.45], "span": 1.7, "period": 3.2, "phase": 0.0})
	if decor.has("anvils"):
		var stood: Array = [Vector2(way_in), Vector2(goal)]
		var want: int = clampi(wide * deep / 3, 2, 6)
		for tries in 40:
			if want <= 0:
				break
			var q := Vector2(w.rng.randf_range(0, wide - 1), w.rng.randf_range(0.6, deep - 1))
			if not fits.call(q) or stood.any(func(s: Vector2) -> bool: return s.distance_to(q) < 0.72):
				continue
			stood.append(q)
			want -= 1
			HolePlans._obj(w, "anvil", at.call(q.x, q.y), level, w.rng.randi_range(0, 23) * 15, {})


static func _speed(w) -> float:
	return snappedf(lerpf(0.6, 0.9, (w.difficulty - 1) / 4.0) + w.rng.randf_range(-0.08, 0.08), 0.05)


static func _step(x: float) -> float:
	return snappedf(x, 0.05)
