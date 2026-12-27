class_name BossFight
extends CombatRules
## A boss hole's rules (Chapter 1 boss design doc, Casey 2026-12-18): the
## combat rounds of CombatRules with three phases on top. Plain data like its
## parent: the host runs it, everyone else gets `to_dict()` copies.
##
## Each phase has a sealed rune cup and its own guards. Knock that phase's
## guards over to break the seal, then hole out: every hole-out is a hit on
## the boss. A ball that sinks the rune cup stays there, safe from attacks,
## until every living golfer is in (golfers who are down don't block it and
## stay down into the next phase until a teammate revives them). Then the hit
## lands: every holed ball comes out on that cup's rune step and plays the
## next phase from there. Strokes carry through the whole fight; there is no
## par and no stroke limit. After the third hit the boss is `defeated`; if
## the hole has a lane cup (stage 4, the victory lane) the golfers play on to
## it with no attacks, else the hole is finished. A wipe (every golfer down,
## on the lane too) restarts the whole fight with the hearts the party had
## when the hole began; strokes start over (Casey, 2026-12-18).
##
## The boss's own attacks, marked in the players' turn and fired in the
## enemy phase on resting balls like every other zone:
##   phase 1  sword sweep: a red wedge from the throne, left and right in turn;
##   phase 2  grave-wind every other round: a purple (push + damage) zone over
##            the whole arena except the cover shadows behind blockers;
##   phase 3  ground slam every third round: red over the whole arena except a
##            gold gather ring that moves each slam; after `enrage_after`
##            rounds in phase 3 the ring stops appearing.
##
## In a hole file (format v6, clear "boss"):
##   "boss" object: the throne point, turned to face the field (params.arena:
##     how far its attacks reach, m);
##   cups (cup objects) with params.stage 1..3, and 4 for the lane cup;
##   "rune_step" objects with params.stage: where balls come out after that
##     phase's cup;
##   enemies with params.stage (their phase) and params.min_players (only
##     there with at least that many golfers: Casey's co-op extra guard);
##   any object with params.cover (true or a radius in m) is a blocker whose
##     shadow is safe from the grave-wind;
##   "gather_ring" objects: where the slam's gold ring goes, in turn;
##   items (brazier, mead horn) with params.stage are only there from that phase.

const STAGES := 3
## The lane after the boss falls (no attacks, plain hole out).
const LANE := 4
## Marks the boss makes carry this as their enemy id.
const BOSS_ID := -2
## How far the boss's attacks reach from the throne by default (m).
const ARENA := 16.0
## Sword sweep: half its angle, and how far either side of the facing its
## middle is. GUESSes: each covers about a third of the floor in front of
## the throne, leaving a narrow lane straight ahead and the far corners.
const WEDGE_HALF := 30.0
const WEDGE_AIM := 40
## No zone covers the tee (combat design doc): this much round it is left out.
const TEE_CLEAR := 1.0
## Grave-wind: how far behind a blocker its shadow reaches, a blocker's
## default cover radius, and how far the wind shoves a ball (away from the
## boss). GUESSes.
const SHADOW_LEN := 3.0
const COVER_RADIUS := 0.35
const GALE_PUSH := 1.0
## Ground slam: the gold ring's radius alone, how much smaller it gets for
## each golfer past the first (Casey: a full party has to gather tightly),
## and the smallest it gets. GUESSes.
const RING_RADIUS := 1.2
const RING_SHRINK := 0.15
const RING_MIN := 0.75
## Rounds in phase 3 before the ring stops appearing (Casey: 8, 6 on Hard).
const ENRAGE := 8
const ENRAGE_HARD := 6
## Phase 2 gale every this many rounds, phase 3 slam every this many.
const GALE_EVERY := 2
const SLAM_EVERY := 3

## 1..3 the boss phases, LANE after he falls.
var stage := 1
## Rounds played in this stage, counting the one under way (1 = first).
var stage_round := 1
## Hits landed (cups holed by the whole party): 0..3.
var hits_landed := 0
var defeated := false
## Times the fight started over after a wipe.
var restarts := 0
var enrage_after := ENRAGE
## The fight plan (see plan_from_hole): {at, r, arena, cups, lane_cup, steps,
## guards, need, blockers, rings, item_stage, warnings}
var plan := {}
## Slams so far in phase 3 (picks the next ring).
var slams := 0
var ring_radius := RING_RADIUS
var _wipe_pending := false
var _spot_charges := {}


## After CombatRules.setup: the boss's plan. Guards that need a bigger party
## than this one are absent for the whole hole.
func setup_boss(fight_plan: Dictionary) -> void:
	plan = fight_plan.duplicate(true)
	clear = Clear.BOSS
	par = 0
	var team := players.filter(func(p): return not p.gone).size()
	ring_radius = maxf(RING_MIN, RING_RADIUS - RING_SHRINK * maxi(0, team - 1))
	var hard := not players.is_empty() and players.all(func(p): return int(p.max_hearts) <= 1)
	enrage_after = ENRAGE_HARD if hard else ENRAGE
	var need: Dictionary = plan.get("need", {})
	for e in enemies:
		e["absent"] = int(need.get(e.id, 0)) > team
		if e.absent:
			e.alive = false
	var item_stage: Dictionary = plan.get("item_stage", {})
	for it in items:
		it["stage"] = int(item_stage.get(it.id, 0))
	_spot_charges.clear()
	for sp in spots:
		_spot_charges[sp.id] = int(sp.charges)
	stage = 1
	stage_round = 1
	hits_landed = 0
	defeated = false
	restarts = 0
	slams = 0
	_wipe_pending = false
	cup = stage_cup(1)


## The plan of a boss hole's objects (ids are object indices, as for enemies).
static func plan_from_hole(h: HoleData) -> Dictionary:
	var p := {"at": h.cup, "r": 0, "arena": ARENA, "cups": {}, "lane_cup": Vector3.INF, "steps": {},
			"guards": {}, "need": {}, "blockers": [], "rings": [], "item_stage": {}, "warnings": []}
	for i in h.objects.size():
		var o: Dictionary = h.objects[i]
		var params: Dictionary = o.get("params", {})
		var at := HoleBuilder.object_point(o)
		var st := int(params.get("stage", 0))
		match String(o.type):
			"boss":
				p.at = at
				p.r = int(o.get("r", 0))
				p.arena = float(params.get("arena", ARENA))
			"cup":
				if st == LANE:
					p.lane_cup = at
				elif st >= 1 and st <= STAGES:
					p.cups[st] = at
			"rune_step":
				p.steps[st] = at
			"gather_ring":
				p.rings.append(at)
		if o.type in HoleBuilder.ENEMY_TYPES:
			p.guards[i] = clampi(st if st > 0 else 1, 1, STAGES)
			if params.has("min_players"):
				p.need[i] = int(params.min_players)
		if o.type == MEAD or o.type == BRAZIER:
			if st > 0:
				p.item_stage[i] = st
		if params.has("cover"):
			var cv: Variant = params.cover
			p.blockers.append({"id": i, "pos": at, "radius": float(cv) if (cv is float or cv is int) else COVER_RADIUS})
	for s in range(1, STAGES + 1):
		if not p.cups.has(s):
			p.warnings.append("No rune cup for phase %d" % s)
		if not p.steps.has(s):
			p.warnings.append("No rune step for phase %d" % s)
	if p.rings.is_empty():
		p.warnings.append("No gather ring spots: every slam hits everyone")
	return p


func stage_cup(s: int) -> Vector3:
	if s == LANE:
		return plan.get("lane_cup", Vector3.INF)
	return (plan.get("cups", {}) as Dictionary).get(s, cup)


func boss_pos() -> Vector3:
	return plan.get("at", cup)


func boss_facing() -> Vector3:
	return facing(int(plan.get("r", 0)))


## Is this enemy one of the guards of the phase under way (and here at all)?
func is_live(e: Dictionary) -> bool:
	if e.get("absent", false):
		return false
	return int((plan.get("guards", {}) as Dictionary).get(e.id, 1)) == stage


func live_guards() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for e in enemies:
		if is_live(e):
			out.append(e)
	return out


func alive_enemies() -> int:
	var n := 0
	for e in live_guards():
		if e.alive:
			n += 1
	return n


## The rune cup stays sealed while this phase's guards stand (the lane cup never is).
func cup_sealed() -> bool:
	return stage <= STAGES and alive_enemies() > 0


func stroke_limit() -> int:
	return 1 << 30   # no stroke limit on the boss hole (Casey)


## Only the guards of the phase under way can be knocked over.
func knock(enemy_id: int, by := 0) -> bool:
	var e := enemy(enemy_id)
	if e.is_empty() or not is_live(e):
		return false
	if not super.knock(enemy_id, by):
		return false
	if alive_enemies() == 0:
		_guards_down_news()
	return true


func _guards_down_news() -> void:
	news.append("The guards are down: the rune cup's seal breaks")


func _wipe_news() -> void:
	news.append("Everyone is down: the Mound-King laughs, and the fight starts over")


## A hit has landed (hits_landed, and stage already the next phase's; or
## `defeated`): what the golfers are told.
func _hit_news() -> void:
	if defeated:
		news.append("The Mound-King falls!")
		return
	news.append("A hit! The Mound-King's crown cracks (%d of %d)" % [hits_landed, STAGES])
	if stage == STAGES:
		news.append("He rises from the throne")


## The boss's name on the fight's status line.
func boss_title() -> String:
	return "Mound-King"


## Golfers alive (not down) and still in the match.
func living() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for p in players:
		if not (p.fallen or p.gone):
			out.append(p)
	return out


func next_round() -> void:
	if phase != PHASE_ENEMY:
		return
	if _wipe_pending:
		_restart_fight()
		return
	stage_round += 1
	super.next_round()


func _check_finish() -> void:
	if phase == PHASE_FINISHED or phase == PHASE_WAITING:
		return
	var alive := living()
	if alive.is_empty():
		if players.all(func(p): return p.gone):
			_finish()
		elif not _wipe_pending:
			# Also on the victory lane: falling there counts as losing (Casey, 2026-12-18).
			_wipe_pending = true
			_wipe_news()
		return
	for p in alive:
		if is_playing(p):
			return
	_land_hit()


## Every living golfer is in the cup.
func _land_hit() -> void:
	if stage == LANE:
		_finish()
		return
	hits_landed = stage
	var step: Vector3 = (plan.get("steps", {}) as Dictionary).get(stage, cup)
	if stage == STAGES:
		defeated = true
		_hit_news()
		if stage_cup(LANE) == Vector3.INF:
			_finish()
			return
		stage = LANE
	else:
		stage += 1
		_hit_news()
	cup = stage_cup(stage)
	for p in players:
		if p.holed and not p.gone:
			p.holed = false
			p.pos = step
			p.shot = true   # out on the rune step; the next round is theirs
			p.safe = false
	marks.clear()
	stage_round = 0   # next_round makes it 1
	version += 1


## The whole fight again, with the hearts the party had when the hole began.
func _restart_fight() -> void:
	_wipe_pending = false
	restarts += 1
	round += 1   # reports from before the wipe no longer count
	stage = 1
	stage_round = 1
	slams = 0
	hits_landed = 0
	defeated = false
	cup = stage_cup(1)
	for p in players:
		if p.gone:
			continue
		p.hearts = maxi(1, int(p.start_hearts))
		p.fallen = false
		p.holed = false
		p.picked_up = false
		p.cairn = Vector3.ZERO
		p.cairn_reach = []
		p.pos = tee
		p.shot = false
		p.safe = false
		p.strokes = 0   # a fresh attempt starts its count again (Casey)
		p.lost = 0
	for e in enemies:
		if not e.get("absent", false):
			e.alive = true
			e.pos = e.home
			e.t = 0.0
			e.dir = 1
	for it in items:
		it.taken = false
	for sp in spots:
		sp.charges = int(_spot_charges.get(sp.id, sp.charges))
	phase = PHASE_PLAYER
	hits.clear()
	_mark()
	version += 1


func _finish() -> void:
	phase = PHASE_FINISHED
	marks.clear()
	wiped = false   # a boss wipe restarts the fight instead
	version += 1


## No par: strokes are on the scorecard but not scored against par.
func scoreboard() -> Array[Dictionary]:
	var out := super.scoreboard()
	for s in out:
		s.over_par = 0
		s.par = false
		s.glory = false
		s["no_par"] = true
	return out


## An item with a later stage (the phase 3 brazier) isn't there yet.
func _collect(p: Dictionary) -> void:
	var held: Array[Dictionary] = []
	for it in items:
		if int(it.get("stage", 0)) > stage and not it.taken:
			it.taken = true
			held.append(it)
	super._collect(p)
	for it in held:
		it.taken = false


func item_ready(it: Dictionary) -> bool:
	return int(it.get("stage", 0)) <= stage


# ---------------------------------------------------------------- attacks

func _mark() -> void:
	# The guards of this phase mark as usual (shield pushes, caster circles).
	var all := enemies
	enemies = live_guards()
	super._mark()
	enemies = all
	if phase != PHASE_PLAYER:
		return
	var m := boss_mark()
	if not m.is_empty():
		marks.append(m)


## The boss's attack for the round under way, or {}.
func boss_mark() -> Dictionary:
	var at := boss_pos()
	var arena := float(plan.get("arena", ARENA))
	match stage:
		1:
			# Sword sweep, left then right.
			var side := 1 if stage_round % 2 == 1 else -1
			var dir := facing(int(plan.get("r", 0)) + side * WEDGE_AIM)
			return {"enemy": BOSS_ID, "kind": "wedge", "effect": "damage", "color": "red", "center": at,
					"radius": arena, "dir": dir, "half": WEDGE_HALF, "cut": _tee_cut(), "target": 0, "reach": []}
		2:
			if stage_round % GALE_EVERY != 0:
				return {}
			return {"enemy": BOSS_ID, "kind": "field", "effect": "push_damage", "color": "purple", "center": at,
					"radius": arena, "cut": cover_shadows() + _tee_cut(), "push_from": at, "target": 0, "reach": []}
		3:
			if stage_round % SLAM_EVERY != 0:
				return {}
			var cut := _tee_cut()
			var rings: Array = plan.get("rings", [])
			if stage_round <= enrage_after and not rings.is_empty():
				cut.append({"kind": "circle", "center": rings[slams % rings.size()], "radius": ring_radius,
						"reach": [], "color": "gold"})
			slams += 1
			return {"enemy": BOSS_ID, "kind": "field", "effect": "damage", "color": "red", "center": at,
					"radius": arena, "cut": cut, "target": 0, "reach": []}
	return {}


func _tee_cut() -> Array:
	if tee == Vector3.INF:
		return []
	return [{"kind": "circle", "center": tee, "radius": TEE_CLEAR, "reach": []}]


## The safe shadows behind each blocker, seen from the throne: strips from
## the blocker's middle SHADOW_LEN on away from the boss, as wide as it.
func cover_shadows() -> Array:
	var out := []
	var at := boss_pos()
	for b in plan.get("blockers", []):
		var pos: Vector3 = b.pos
		var u := Vector3(pos.x - at.x, 0, pos.z - at.z)
		if u.length() < 0.01:
			continue
		u = u.normalized()
		var w := float(b.radius) * 2
		out.append({"kind": "strip", "a": pos, "b": pos + u * SHADOW_LEN, "width": w, "center": pos + u * SHADOW_LEN / 2})
	return out


## How each `cover` object of a boss hole stands: {object index: {width: its
## safe strip's width (m), way: Vector3, the way the attack blows past it}}.
## HoleBuilder makes the stone or anvil that wide, across that way (Casey,
## 2026-12-26: cover as big as the shelter it casts).
static func cover_stands(h: HoleData) -> Dictionary:
	var out := {}
	if h == null or h.clear != "boss":
		return out
	var eagle := EagleFight.is_eagle(h)
	var p := EagleFight.eagle_plan(h) if eagle else plan_from_hole(h)
	var from: Vector3 = p.at
	if eagle:   # his gale blows round the eye, not away from him
		var eye: Vector2 = p.eagle.eye
		from = Vector3(eye.x, 0, eye.y)
	for b in p.blockers:
		var u := Vector3(b.pos.x - from.x, 0, b.pos.z - from.z)
		if u.length() < 0.01:
			continue
		u = u.normalized()
		out[int(b.id)] = {"width": float(b.radius) * 2, "way": Vector3(-u.z, 0, u.x) if eagle else u}
	return out


## The grave-wind shoves a ball straight away from the boss.
func _push(m: Dictionary, pos: Vector3) -> Dictionary:
	if m.has("push_from") and not m.has("puff"):   # a bellows dwarf on his floor puffs as ever
		var from: Vector3 = m.push_from
		var d := Vector3(pos.x - from.x, 0, pos.z - from.z)
		return _slide(pos, d.normalized() if d.length() > 0.01 else boss_facing(), GALE_PUSH)
	return super._push(m, pos)


# ---------------------------------------------------------------- copies

func to_dict() -> Dictionary:
	var d := super.to_dict()
	d["boss"] = {"stage": stage, "stage_round": stage_round, "hits": hits_landed, "defeated": defeated,
			"restarts": restarts, "enrage_after": enrage_after, "slams": slams, "ring_radius": ring_radius,
			"wipe_pending": _wipe_pending, "spot_charges": _spot_charges.duplicate(), "plan": plan.duplicate(true)}
	return d


func _fill(d: Dictionary) -> void:
	super._fill(d)
	var b: Dictionary = d.get("boss", {})
	stage = int(b.get("stage", 1))
	stage_round = int(b.get("stage_round", 1))
	hits_landed = int(b.get("hits", 0))
	defeated = bool(b.get("defeated", false))
	restarts = int(b.get("restarts", 0))
	enrage_after = int(b.get("enrage_after", ENRAGE))
	slams = int(b.get("slams", 0))
	ring_radius = float(b.get("ring_radius", RING_RADIUS))
	_wipe_pending = bool(b.get("wipe_pending", false))
	_spot_charges = (b.get("spot_charges", {}) as Dictionary).duplicate()
	plan = (b.get("plan", {}) as Dictionary).duplicate(true)
