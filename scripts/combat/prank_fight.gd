class_name PrankFight
extends BossFight
## The Longest Night's boss: the Pile of Prank Presents (Casey, 2026-12-20:
## "clearing out the Pile of Prank Presents where the player needs to bump
## into a bunch of present-boxes on the field and when they burst open there
## are various pranks inside such as enemies or just holes in the floor that
## the gift was covering, after clearing out a couple waves of gifts that
## appeared, one can appear with the hole covered up inside allowing them to
## win").
##
## There is no monster. The Yule Lads sit on a heap of presents under the
## great tree and throw them onto the village square in waves. A ball that
## touches a present pops it, and what was inside appears on that spot:
##   an enemy    (a "snowman", "nutcracker" or "door_slammer" object with
##               params.wave) stands up there; it marks its first attack at
##               the start of the next round
##   "pit"       the present covered a hole in the floor, open for the rest of
##               the fight (a fall costs a heart and a stroke, as any fall)
##   "snow"      a burst of fresh snow BURST_RADIUS round the spot
##   a lantern   (a "lantern" object with params.wave), lit, with its healing
##               ring: the only healing in the fight
##   "empty"     nothing
##   "cup"       the hole's cup, in the last wave: popping it opens the cup at
##               once and the other presents of that wave can be left alone
## What each present holds is saved with the hole, the same every attempt.
##
## A wave is cleared when its presents are popped; what came out of them
## carries over (Casey: "Popped presents only, it could become very fun for
## the fight to snowball out of control"). The next wave's presents are then
## marked on the floor for a whole round and land at the start of the round
## after, so nobody is surprised; a ball resting on a landing spot is moved
## aside, unhurt. A wave that drags past DRAG_ROUNDS rounds has the Lads lob
## a snowball at a golfer's ball every round until it is cleared.
##
## The rest is BossFight's (Casey's boss rules): no par, no stroke limit,
## strokes on the card; the hole is won when every living golfer has holed
## out, and a holed ball waits safely; if everyone is down the whole fight
## starts again from the first wave with the pits covered, hearts as when the
## hole began and strokes at zero.
##
## The hole (HoleData, clear "boss") is a prank fight when it has a
## "prank_pile" object (where the Lads sit). Its presents:
##   "prank_present" objects, params {wave, holds: "pit" | "snow" | "empty"}
##   enemy and lantern objects with params.wave (wrapped until popped)
##   params.min_players on any of them: only with that many golfers
##   (each extra golfer adds one enemy present to every wave)
##   the cup's present is made for the hole's cup, in the last wave
## A present's id is PRESENT_BASE + its object's index, so a present and the
## enemy inside it never share an id; the cup's is PRESENT_BASE + the number
## of objects.

const PILE := "prank_pile"
const PRESENT_TYPE := "prank_present"
const PRESENT_BASE := 10000
const PIT := "pit"
const SNOW := "snow"
const EMPTY := "empty"
const CUP := "cup"
## Present states.
const WAIT := "wait"       # not thrown yet
const MARKED := "marked"   # its landing spot shows; it lands at round `land`
const LANDED := "landed"
const POPPED := "popped"
const ABSENT := "absent"   # needs a bigger party than this one
## Half a present's side (m): it is a solid box this big for the ball.
const HALF := 0.3
## A snow burst covers this far round its present (m).
const BURST_RADIUS := 1.0
## A pit is this wide (m, square, under the middle of its present).
const PIT_SIZE := 0.5
## Rounds a wave may take before the Lads start throwing.
const DRAG_ROUNDS := 8
## A ball this close to a landing present's middle is moved this far off.
const NUDGE_WITHIN := 0.47
const NUDGE_TO := 0.8

## The wave on the field (the latest to land), 1..waves.
var wave := 1
var waves := 1
var cup_open := false
## [{id, obj (object index, -1 for the cup's), wave, holds, pos, state, land}]
var presents: Array[Dictionary] = []


static func is_prank(h: HoleData) -> bool:
	return h != null and h.clear == "boss" and h.objects.any(func(o): return String(o.type) == PILE)


## What the present over object `o` holds: an enemy's or a lantern's type, or
## a "prank_present"'s params.holds; "" for an object that is not wrapped.
static func holds_of(o: Dictionary) -> String:
	var params: Dictionary = o.get("params", {})
	var type := String(o.get("type", ""))
	if type == PRESENT_TYPE:
		return String(params.get("holds", EMPTY))
	if int(params.get("wave", 0)) > 0 and (type in HoleBuilder.ENEMY_TYPES or type == LANTERN):
		return type
	return ""


## The last wave of a prank hole (the cup's present comes with it).
static func last_wave(h: HoleData) -> int:
	var last := 1
	for o in h.objects:
		if holds_of(o) != "":
			last = maxi(last, int((o.get("params", {}) as Dictionary).get("wave", 1)))
	return last


## The fight plan of a prank hole's objects.
static func prank_plan(h: HoleData) -> Dictionary:
	var p := {"at": h.cup, "r": 0, "need": {}, "presents": [], "waves": 1, "warnings": []}
	var last := 1
	for i in h.objects.size():
		var o: Dictionary = h.objects[i]
		var params: Dictionary = o.get("params", {})
		var type := String(o.type)
		if type == PILE:
			p.at = HoleBuilder.object_point(o)
			p.r = int(o.get("r", 0))
			continue
		var holds := holds_of(o)
		if holds == "":
			continue
		var w := maxi(1, int(params.get("wave", 0)))
		var need := int(params.get("min_players", 0))
		if type in HoleBuilder.ENEMY_TYPES and need > 0:
			p.need[i] = need
		p.presents.append({"id": PRESENT_BASE + i, "obj": i, "wave": w, "holds": holds,
				"pos": HoleBuilder.object_point(o), "need": need})
		last = maxi(last, w)
	p.presents.append({"id": PRESENT_BASE + h.objects.size(), "obj": -1, "wave": last, "holds": CUP, "pos": h.cup, "need": 0})
	p.waves = last
	for w in range(1, last + 1):
		if not (p.presents as Array).any(func(pr): return int(pr.wave) == w and int(pr.need) <= 1):
			p.warnings.append("No presents in wave %d" % w)
	return p


func setup_boss(fight_plan: Dictionary) -> void:
	super.setup_boss(fight_plan)
	var team := players.filter(func(p): return not p.gone).size()
	waves = int(plan.get("waves", 1))
	presents.clear()
	for pr in plan.get("presents", []):
		presents.append({"id": int(pr.id), "obj": int(pr.obj), "wave": int(pr.wave), "holds": String(pr.holds),
				"pos": pr.pos, "state": ABSENT if int(pr.get("need", 0)) > team else WAIT, "land": 0})
	(plan as Dictionary).erase("presents")   # kept once, in `presents`
	_reset_prank()


## The first wave on the square, everything else still wrapped on the pile.
func _reset_prank() -> void:
	wave = 1
	stage_round = 1
	cup_open = false
	for pr in presents:
		if pr.state == ABSENT:
			continue
		pr.state = LANDED if int(pr.wave) == 1 else WAIT
		pr.land = 0
		if int(pr.obj) < 0:
			continue
		var e := enemy(int(pr.obj))
		if not e.is_empty() and not e.get("absent", false):
			e["wrapped"] = true
			e.alive = false
		for sp in spots:
			if int(sp.id) == int(pr.obj):
				sp["wrapped"] = true
				sp.lit = false


func present(id: int) -> Dictionary:
	for pr in presents:
		if int(pr.id) == id:
			return pr
	return {}


## Presents of wave `w` still to pop (landed or on their way).
func presents_left(w := -1) -> int:
	var n := 0
	for pr in presents:
		if int(pr.wave) == (wave if w < 0 else w) and pr.state != POPPED and pr.state != ABSENT:
			n += 1
	return n


## The next wave is marked and on its way.
func wave_coming() -> bool:
	return presents.any(func(pr): return pr.state == MARKED)


func is_live(e: Dictionary) -> bool:
	return not e.get("absent", false) and not e.get("wrapped", false)


## The cup is under its present until that is popped.
func cup_sealed() -> bool:
	return not cup_open


func _guards_down_news() -> void:
	pass


func _wipe_news() -> void:
	news.append("Everyone is down: the Lads cheer, and the pile is wrapped up again")


func touch(id: int, by := 0) -> bool:
	if id >= PRESENT_BASE:
		return pop_present(id, by)
	return super.touch(id, by)


## A lantern still in its present cannot be lit.
func light(id: int, by := 0) -> bool:
	for sp in spots:
		if int(sp.id) == id and sp.get("wrapped", false):
			return false
	return super.light(id, by)


## A ball touched present `id`: it pops and what it held is on the square.
func pop_present(id: int, by := 0) -> bool:
	var pr := present(id)
	if pr.is_empty() or pr.state != LANDED:
		return false
	pr.state = POPPED
	var who := String(player(by).get("name", "Someone"))
	match String(pr.holds):
		PIT:
			news.append("%s's present was hiding a pit" % who)
		SNOW:
			news.append("%s's present burst into snow" % who)
		EMPTY:
			news.append("An empty present")
		CUP:
			cup_open = true
			news.append("%s found the cup!" % who)
		LANTERN:
			for sp in spots:
				if int(sp.id) == int(pr.obj):
					sp["wrapped"] = false
					sp.lit = true
					if phase == PHASE_PLAYER and _anyone_hurt():
						_mark_spot(sp)
			news.append("%s unwrapped a lantern" % who)
		_:
			var e := enemy(int(pr.obj))
			if not e.is_empty() and not e.get("absent", false):
				e["wrapped"] = false
				e.alive = true
				news.append("A %s was in %s's present" % [_kind_name(e.kind), who])
	_wave_check()
	version += 1
	return true


## The wave on the field is popped: the next one is marked, to land a full
## round from now.
func _wave_check() -> void:
	if cup_open or wave >= waves or wave_coming() or presents_left(wave) > 0:
		return
	var any := false
	for pr in presents:
		if int(pr.wave) == wave + 1 and pr.state == WAIT:
			pr.state = MARKED
			pr.land = round + 2
			any = true
	if any:
		news.append("The Lads wind up: more presents next round")
	else:
		wave += 1   # an empty wave (every present absent): on to the one after
		_wave_check()


func next_round() -> void:
	if phase != PHASE_ENEMY:
		return
	if not _wipe_pending:
		_land_due(round + 1)
	super.next_round()


## Marked presents whose round has come land. A ball resting where one comes
## down is moved aside, unhurt.
func _land_due(now: int) -> void:
	var landed := false
	for pr in presents:
		if pr.state != MARKED or int(pr.land) > now:
			continue
		pr.state = LANDED
		wave = maxi(wave, int(pr.wave))
		landed = true
		for p in players:
			if is_playing(p) and _flat(p.pos, pr.pos) < NUDGE_WITHIN and absf(float(p.pos.y) - float(pr.pos.y)) < 0.5:
				p.pos = _aside(p.pos, pr.pos)
	if landed:
		stage_round = 0   # BossFight.next_round makes it 1
		news.append("Wave %d of %d lands" % [wave, waves])


## A resting spot NUDGE_TO from `from`, straight away from it if there is
## floor that way, else the first way round that has.
func _aside(pos: Vector3, from: Vector3) -> Vector3:
	var d := Vector3(pos.x - from.x, 0, pos.z - from.z)
	d = d.normalized() if d.length() > 0.01 else Vector3(0, 0, 1)
	var at := Vector3(from.x, pos.y, from.z)
	for k in 8:
		var turn := (k + 1) / 2 * (1 if k % 2 == 1 else -1) * PI / 4
		var sl := _slide(at, d.rotated(Vector3.UP, turn), NUDGE_TO)
		if not sl.fell and float(sl.dist) > NUDGE_TO - 0.05:
			return sl.pos
	return pos


## A wave that drags: the Lads lob a snowball at one golfer's ball, in turn.
func boss_mark() -> Dictionary:
	if cup_open or stage_round <= DRAG_ROUNDS:
		return {}
	var targets: Array[Dictionary] = []
	for p in players:
		if is_playing(p):
			targets.append(p)
	if targets.is_empty():
		return {}
	var at: Vector3 = targets[stage_round % targets.size()].pos
	return {"enemy": BOSS_ID, "kind": "circle", "effect": "damage", "color": "red", "center": at,
			"radius": SNOWBALL_RADIUS, "target": 0, "reach": _reach(at, SNOWBALL_RADIUS), "snow": true,
			"from": boss_pos() + Vector3(0, 0.8, 0)}


## Every living golfer is in the cup: the pranks are over.
func _land_hit() -> void:
	defeated = true
	hits_landed = STAGES
	news.append("The last prank is sprung: Holly Haven is free!")
	_finish()


func _restart_fight() -> void:
	super._restart_fight()
	_reset_prank()
	_mark()


func to_dict() -> Dictionary:
	var d := super.to_dict()
	d.boss["prank"] = {"wave": wave, "waves": waves, "cup_open": cup_open, "presents": presents.duplicate(true)}
	return d


func _fill(d: Dictionary) -> void:
	super._fill(d)
	var k: Dictionary = (d.get("boss", {}) as Dictionary).get("prank", {})
	wave = int(k.get("wave", 1))
	waves = int(k.get("waves", 1))
	cup_open = bool(k.get("cup_open", false))
	presents.clear()
	for pr in k.get("presents", []):
		presents.append((pr as Dictionary).duplicate(true))
