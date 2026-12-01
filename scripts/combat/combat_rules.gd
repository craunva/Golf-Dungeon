class_name CombatRules
extends RefCounted
## The rules of a combat hole (combat design doc), as plain data with no
## networking or nodes, so it is easy to test and the host can run it as the
## referee. Only the referee changes it; everyone else gets `to_dict()` copies.
##
## A round is a player phase, where every golfer still playing takes one
## stroke at the same time (Casey, 2026-11-29), then an enemy phase, where the
## zones the enemies marked fire on the balls resting inside them. Then the
## enemies mark their next attacks and the next player phase starts.
##
## Health: every golfer has hearts (3 on Normal). Damage only ever checks
## where a ball rests, never touches the golf itself. Lose a heart for: resting
## in a marked zone when it fires, falling off (also +1 stroke as always),
## reaching the stroke limit (par + 3). At 0 hearts a golfer is fallen: their
## ball becomes a cairn with a white revive ring. Another golfer whose ball
## stops inside the ring brings them back with 1 heart.

const PHASE_WAITING := "waiting"   # players still loading the hole
const PHASE_PLAYER := "player"     # everyone putts
const PHASE_ENEMY := "enemy"       # marked zones fire
const PHASE_FINISHED := "finished"

## How a hole is cleared (Casey: hole out, clear all enemies, both, or
## either). This slice does HOLE_OUT and EITHER; the other two need rules for
## a ball that drops in while enemies are left (see HANDOVER).
enum Clear { HOLE_OUT, EITHER }

const DEFAULT_HEARTS := 3
const PICK_UP_OVER_PAR := 3
## Zone sizes: Casey (2026-12-01) asked for every damage and revive zone at
## about 3/5 of the first sizes (revive 1 m, slime 1.2 m, caster 0.8 m).
## A ball resting this close to a fallen golfer's cairn revives them.
const REVIVE_RADIUS := 0.6
## The slime's zone round itself.
const SLIME_RADIUS := 0.72
## The rune caster's circle round the ball it targets.
const CASTER_RADIUS := 0.48
## A zone's shape: how far it reaches along this many directions from its
## centre (it stops at rails, walls and drops, see `reach_fn`).
const ZONE_SPOKES := 48
## Enemy kinds.
const SLIME := "slime"
const CASTER := "caster"

## One entry per golfer, join order:
## {id, name, strokes, pos (floor point under the ball), hearts, max_hearts,
##  start_hearts, lost (hearts lost this hole), holed, cleared, picked_up,
##  fallen, cairn, gone, shot (took this round's stroke)}
var players: Array[Dictionary] = []
## {id, kind, pos (floor point), alive}
var enemies: Array[Dictionary] = []
## The attacks marked for the next enemy phase:
## {enemy, kind ("circle"), color ("red"), center, radius, target (player id or 0)}
var marks: Array[Dictionary] = []
## What the last enemy phase did: {player, enemy, damage, fell}
var hits: Array[Dictionary] = []
## Short news lines for the HUD (newest last), e.g. "Bob revived Casey".
var news: Array[String] = []
var phase := PHASE_WAITING
var round := 1
## Goes up on every change, so copies can tell a new state from a repeat.
var version := 0
var cup := Vector3.ZERO
var par := 3
var clear := Clear.HOLE_OUT
## Every golfer fell (the party is wiped: the hole restarts, doc).
var wiped := false
## Whoever runs the rules with the hole's physics at hand (CombatPlay) sets
## this: func(center: Vector3, radius: float) -> Array of ZONE_SPOKES
## distances, how far a zone reaches each way before a rail, wall or drop.
## Marks and cairns store it, so damage and revives cover exactly the floor
## the zone is drawn on. Not set (tests, plain data): zones are full circles.
var reach_fn: Callable


func setup(entries: Array, tee: Vector3, cup_pos: Vector3, hole_par: int, enemy_list: Array,
		hearts := DEFAULT_HEARTS, clear_mode := Clear.HOLE_OUT) -> void:
	players.clear()
	for e in entries:
		var h := int(e.get("hearts", hearts))
		players.append({"id": int(e.id), "name": String(e.name), "strokes": 0, "pos": tee,
				"hearts": h, "max_hearts": int(e.get("max_hearts", hearts)), "start_hearts": h, "lost": 0,
				"holed": false, "cleared": false, "picked_up": false, "fallen": false,
				"cairn": Vector3.ZERO, "cairn_reach": [], "gone": false, "shot": false, "safe": false})
	enemies.clear()
	for i in enemy_list.size():
		var en: Dictionary = enemy_list[i]
		enemies.append({"id": int(en.get("id", i + 1)), "kind": String(en.kind), "pos": en.pos, "alive": true})
	cup = cup_pos
	par = hole_par
	clear = clear_mode
	phase = PHASE_WAITING
	round = 1
	version = 0
	marks.clear()
	hits.clear()
	news.clear()
	wiped = false


## Everyone has the hole loaded: enemies mark, the first player phase starts.
func start() -> void:
	phase = PHASE_PLAYER
	_mark()
	version += 1
	_check_finish()


func stroke_limit() -> int:
	return par + PICK_UP_OVER_PAR


func player(id: int) -> Dictionary:
	for p in players:
		if p.id == id:
			return p
	return {}


func enemy(id: int) -> Dictionary:
	for e in enemies:
		if e.id == id:
			return e
	return {}


## Still on the course: not holed, picked up, fallen or gone.
func is_playing(p: Dictionary) -> bool:
	return not (p.holed or p.cleared or p.picked_up or p.fallen or p.gone)


## True when this golfer may take this round's stroke now.
func can_shoot(id: int) -> bool:
	var p := player(id)
	return phase == PHASE_PLAYER and not p.is_empty() and is_playing(p) and not p.shot


## Golfers who still owe a stroke this player phase.
func waiting_on() -> Array[int]:
	var out: Array[int] = []
	if phase != PHASE_PLAYER:
		return out
	for p in players:
		if is_playing(p) and not p.shot:
			out.append(p.id)
	return out


func alive_enemies() -> int:
	var n := 0
	for e in enemies:
		if e.alive:
			n += 1
	return n


## A golfer's stroke is over. `falls` = times the ball fell off (each costs a
## stroke and a heart), `knocked` = enemy ids the ball tipped over on the way.
## Returns false (and changes nothing) unless that golfer may shoot this
## round and `round_no` is this round.
func shot_done(id: int, round_no: int, pos: Vector3, holed: bool, falls := 0, knocked: Array = []) -> bool:
	if not can_shoot(id) or round_no != round:
		return false
	var p := player(id)
	p.shot = true
	p.strokes += 1 + maxi(0, falls)
	p.pos = pos
	for k in knocked:
		knock(int(k), id)
	for i in maxi(0, falls):
		_hurt(p, 1)
	# A fall already cost a heart and put the ball back, maybe inside a zone:
	# it is safe from this round's enemy phase (Casey, 2026-12-01: falling,
	# then losing a second heart where it respawned, felt too punishing).
	p.safe = falls > 0
	if not p.fallen:
		if holed:
			p.holed = true
			p.pos = cup
		elif p.strokes >= stroke_limit():
			p.picked_up = true
			p.strokes = stroke_limit()
			news.append("%s reached the stroke limit" % p.name)
			_hurt(p, 1)
		else:
			_revive_near(p)
	version += 1
	_check_finish()
	return true


## The last golfer ran out of time: their stroke counts, the ball stays put.
func time_out(id: int) -> bool:
	var p := player(id)
	if not can_shoot(id):
		return false
	news.append("%s ran out of time" % p.name)
	return shot_done(id, round, p.pos, false)


## An enemy was tipped over (by `by`'s ball). Its marked attack is cancelled.
func knock(enemy_id: int, by := 0) -> bool:
	var e := enemy(enemy_id)
	if e.is_empty() or not e.alive:
		return false
	e.alive = false
	marks = marks.filter(func(m): return m.enemy != enemy_id)
	var who := player(by)
	news.append("%s knocked over a %s" % [who.get("name", "Someone"), _kind_name(e.kind)])
	version += 1
	return true


## True when every golfer still playing has taken this round's stroke (the
## referee then runs the enemy phase).
func all_shot() -> bool:
	return phase == PHASE_PLAYER and waiting_on().is_empty()


## Enemy phase: every marked zone fires on the balls resting inside it.
func enemy_phase() -> void:
	if phase != PHASE_PLAYER:
		return
	phase = PHASE_ENEMY
	hits.clear()
	for m in marks:
		for p in players:
			if not is_playing(p):
				continue   # holed balls are safe, fallen golfers are out
			if inside(m.center, m.radius, m.get("reach", []), p.pos):
				if p.get("safe", false):
					hits.append({"player": p.id, "enemy": m.enemy, "damage": 0, "fell": false, "safe": true})
					continue
				var fell := _hurt(p, 1)
				hits.append({"player": p.id, "enemy": m.enemy, "damage": 1, "fell": fell})
	marks.clear()
	version += 1
	_check_finish()


## After the enemy phase: enemies mark again, the next player phase starts.
func next_round() -> void:
	if phase != PHASE_ENEMY:
		return
	round += 1
	for p in players:
		p.shot = false
		p.safe = false
	phase = PHASE_PLAYER
	hits.clear()
	_mark()
	version += 1
	_check_finish()


## A golfer left the match.
func remove_player(id: int) -> bool:
	var p := player(id)
	if p.is_empty() or p.gone:
		return false
	p.gone = true
	news.append("%s left" % p.name)
	version += 1
	_check_finish()
	return true


func is_finished() -> bool:
	return phase == PHASE_FINISHED


func _hurt(p: Dictionary, damage: int) -> bool:
	if p.fallen:
		return false
	var before: int = p.hearts
	p.hearts = maxi(0, p.hearts - damage)
	p.lost += before - p.hearts
	if p.hearts == 0:
		p.fallen = true
		p.cairn = p.pos
		p.cairn_reach = _reach(p.pos, REVIVE_RADIUS)
		news.append("%s fell" % p.name)
		return true
	return false


## `p`'s ball came to rest: bring back any fallen golfer whose cairn it is near.
func _revive_near(p: Dictionary) -> void:
	for f in players:
		if f.fallen and not f.gone and inside(f.cairn, REVIVE_RADIUS, f.get("cairn_reach", []), p.pos):
			f.fallen = false
			f.hearts = 1
			f.pos = f.cairn
			f.shot = true   # back in play from the next player phase
			news.append("%s revived %s" % [p.name, f.name])


func _mark() -> void:
	marks.clear()
	for e in enemies:
		if not e.alive:
			continue
		match e.kind:
			SLIME:
				marks.append({"enemy": e.id, "kind": "circle", "color": "red", "center": e.pos,
						"radius": SLIME_RADIUS, "target": 0, "reach": _reach(e.pos, SLIME_RADIUS)})
			CASTER:
				var t := _caster_target(e.pos)
				if not t.is_empty():
					marks.append({"enemy": e.id, "kind": "circle", "color": "red", "center": t.pos,
							"radius": CASTER_RADIUS, "target": t.id, "reach": _reach(t.pos, CASTER_RADIUS)})


## The rune caster aims at the healthiest golfer still playing, the nearest
## one to it on a tie (Casey's idea).
func _caster_target(from: Vector3) -> Dictionary:
	var best := {}
	for p in players:
		if not is_playing(p):
			continue
		if best.is_empty() or p.hearts > best.hearts \
				or (p.hearts == best.hearts and _flat(p.pos, from) < _flat(best.pos, from) - 0.001):
			best = p
	return best


func _check_finish() -> void:
	if phase == PHASE_FINISHED or phase == PHASE_WAITING:
		return
	if clear == Clear.EITHER and not enemies.is_empty() and alive_enemies() == 0:
		# Clearing every enemy counts as holing out at your current strokes (Casey).
		for p in players:
			if is_playing(p):
				p.cleared = true
		news.append("Every enemy is down: hole cleared")
		_finish()
		return
	for p in players:
		if is_playing(p):
			return
	_finish()


func _finish() -> void:
	phase = PHASE_FINISHED
	marks.clear()
	var alive := 0
	for p in players:
		if p.fallen:
			p.strokes = stroke_limit()   # a fallen golfer scores the stroke limit (doc)
		elif not p.gone:
			alive += 1
		# Glory: under par gives back a heart (Casey: +1, not a full refill).
		if (p.holed or p.cleared) and p.strokes < par:
			p.hearts = mini(p.max_hearts, p.hearts + 1)
	wiped = alive == 0
	version += 1


## Marks for each golfer at the end (doc's Scoring and rewards):
## [{id, name, strokes, over_par, hearts, survived, par, glory, all_alive, untouched, ...}]
func scoreboard() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var everyone_alive := true
	var team := 0
	for p in players:
		if not p.gone:
			team += 1
			everyone_alive = everyone_alive and not p.fallen
	for p in players:
		var done: bool = p.holed or p.cleared
		out.append({"id": p.id, "name": p.name, "strokes": p.strokes, "over_par": p.strokes - par,
				"hearts": p.hearts, "max_hearts": p.max_hearts, "holed": p.holed, "cleared": p.cleared,
				"picked_up": p.picked_up, "fallen": p.fallen, "gone": p.gone,
				"survived": not wiped, "par": done and p.strokes <= par, "glory": done and p.strokes < par,
				"all_alive": team > 1 and everyone_alive and not wiped,
				"untouched": team == 1 and p.lost == 0 and not p.fallen})
	return out


func to_dict() -> Dictionary:
	return {"mode": "combat", "players": players.duplicate(true), "enemies": enemies.duplicate(true),
			"marks": marks.duplicate(true), "hits": hits.duplicate(true), "news": news.slice(-6),
			"phase": phase, "round": round, "version": version, "cup": cup, "par": par,
			"clear": clear, "wiped": wiped}


static func from_dict(d: Dictionary) -> CombatRules:
	var r := CombatRules.new()
	for p in d.get("players", []):
		r.players.append((p as Dictionary).duplicate(true))
	for e in d.get("enemies", []):
		r.enemies.append((e as Dictionary).duplicate(true))
	for m in d.get("marks", []):
		r.marks.append((m as Dictionary).duplicate(true))
	for h in d.get("hits", []):
		r.hits.append((h as Dictionary).duplicate(true))
	for n in d.get("news", []):
		r.news.append(String(n))
	r.phase = String(d.get("phase", PHASE_WAITING))
	r.round = int(d.get("round", 1))
	r.version = int(d.get("version", 0))
	r.cup = d.get("cup", Vector3.ZERO)
	r.par = int(d.get("par", 3))
	r.clear = int(d.get("clear", Clear.HOLE_OUT)) as Clear
	r.wiped = bool(d.get("wiped", false))
	return r


func _reach(center: Vector3, radius: float) -> Array:
	return reach_fn.call(center, radius) if reach_fn.is_valid() else []


## Is `pos` inside the zone at `center`? `reach` (ZONE_SPOKES distances, see
## reach_fn) trims the circle where rails, walls and drops cut it off; empty
## means the full circle.
static func inside(center: Vector3, radius: float, reach: Array, pos: Vector3) -> bool:
	var d := _flat(pos, center)
	if d > radius:
		return false
	if reach.is_empty() or d < 1e-4:
		return true
	return d <= reach_at(reach, atan2(pos.z - center.z, pos.x - center.x))


## A zone's reach in direction `angle` (radians, atan2(z, x)), between spokes.
static func reach_at(reach: Array, angle: float) -> float:
	var n := reach.size()
	var f := fposmod(angle / TAU * n, float(n))
	var i := int(f) % n
	return lerpf(float(reach[i]), float(reach[(i + 1) % n]), f - floorf(f))


static func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


static func _kind_name(kind: String) -> String:
	return {SLIME: "slime", CASTER: "rune caster"}.get(kind, kind)


# ---------------------------------------------------------------- enemies in holes

## The enemies a hole holds: its "slime" and "caster" objects (Casey,
## 2026-12-01: enemies are part of the hole, placed in the builder or by the
## generator). Each one's id is its index in `h.objects`, the same on every
## machine since the host sends the hole: [{id, kind, pos (floor point), r}]
static func enemies_from_hole(h: HoleData) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for i in h.objects.size():
		var o: Dictionary = h.objects[i]
		if o.type in HoleBuilder.ENEMY_TYPES:
			out.append({"id": i, "kind": String(o.type), "pos": HoleBuilder.object_point(o), "r": int(o.r)})
	return out


static func clear_from_hole(h: HoleData) -> Clear:
	return Clear.EITHER if h.clear == "either" else Clear.HOLE_OUT


## Where the generator puts enemies of `kinds` on a hole: [{kind, pos, r}],
## spread evenly along the way from tee to cup. Spots are the planner's
## cell-centre stopping points with room round them, away from the tee and
## cup (no zone ever covers either) and 2.5 m apart. Each faces back towards
## the tee, turned up to 30 degrees either way in 15 degree steps, so its
## board sends a ball off at an angle. Same seed, same spots. Short holes may
## get fewer than asked.
static func place_enemies(h: HoleData, seed: int, kinds: Array, planner: HolePlanner = null) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if kinds.is_empty():
		return out
	if planner == null:
		planner = HolePlanner.new(h)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var spots: Array[Vector3] = []
	for min_gap in [3.0, 2.2, 1.8]:
		spots.clear()
		for i in planner.waypoints.size():
			var w: Vector3 = planner.waypoints[i]
			if not planner.is_centre[i]:
				continue
			if _flat(w, h.tee) < min_gap or _flat(w, h.cup) < min_gap:
				continue
			var s := _spot_in_cell(planner, w, rng)
			if s != Vector3.INF and _flat(s, h.tee) >= 1.8 and _flat(s, h.cup) >= 1.8:
				spots.append(s)
		if spots.size() >= mini(kinds.size(), 2):
			break
	spots.sort_custom(func(a, b): return _flat(a, h.tee) < _flat(b, h.tee))
	for k in kinds.size():
		var free: Array[Vector3] = []
		for s in spots:
			var ok := true
			for e in out:
				ok = ok and _flat(s, e.pos) >= 2.5
			if ok:
				free.append(s)
		if free.is_empty():
			break
		var share := (k + 1.0) / (kinds.size() + 1.0)
		var want := clampi(roundi(share * (free.size() - 1)) + rng.randi_range(-1, 1), 0, free.size() - 1)
		var p := free[want]
		var to_tee := Vector2(h.tee.x - p.x, h.tee.z - p.z)
		var r := snappedi(int(rad_to_deg(atan2(to_tee.x, to_tee.y))), 15) + rng.randi_range(-2, 2) * 15
		out.append({"kind": String(kinds[k]), "pos": p, "r": posmod(r, 360)})
	return out


## A placed enemy as a hole object (tile level, offset from the cell centre).
static func enemy_object(e: Dictionary) -> Dictionary:
	var p: Vector3 = e.pos
	var cell := Vector2i(roundi(p.x / TileCatalog.CELL), roundi(p.z / TileCatalog.CELL))
	var r := int(e.get("r", 0))
	var local := TileCatalog.unrotate_point(Vector2(p.x, p.z) - Vector2(cell) * TileCatalog.CELL, r)
	return {"type": String(e.kind), "x": cell.x, "y": roundi(p.y / TileCatalog.STEP), "z": cell.y, "r": r,
			"params": {"offset": [snappedf(local.x, 0.001), snappedf(local.y, 0.001)]}}


## Where in the cell round centre point `c` an enemy may stand, or INF. In a
## lane it stands half a metre towards one rail, so the other side stays an
## open line past it; in an open room it may stand in the middle. Never on or
## next to a ramp (a ball bouncing off it would roll all the way back down).
static func _spot_in_cell(planner: HolePlanner, c: Vector3, rng: RandomNumberGenerator) -> Vector3:
	var c2 := Vector2(c.x, c.z)
	var dirs := [Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1)]
	for d in dirs:
		if planner.is_ramp_at(c2) or planner.is_ramp_at(c2 + d * TileCatalog.CELL):
			return Vector3.INF
	var sides: Array[Vector3] = []
	for d in dirs:
		var p: Vector2 = c2 + d * 0.5
		var beyond: Vector2 = c2 + d * 0.9
		if planner.clearance(beyond) > 0.25:
			continue   # no rail that way: this is along the lane
		if planner.clearance(p) < 0.32 or absf(planner.floor_y(p) - c.y) > 0.01:
			continue
		sides.append(Vector3(p.x, c.y, p.y))
	if not sides.is_empty():
		return sides[rng.randi_range(0, sides.size() - 1)]
	if planner.clearance(c2) >= 0.6:
		return c   # open floor all round
	return Vector3.INF
