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
## in a marked zone when it fires, falling into a trap (spikes; also +1 stroke
## as any fall), reaching the stroke limit (par + 3). A plain fall off the
## course costs only its stroke, and so does being shoved off it by an enemy
## (Casey, 2026-12-26: a shove is not an attack, just a delay in strokes). At 0 hearts a golfer is fallen: their
## ball becomes a cairn with a white revive ring. Another golfer whose ball
## stops inside the ring brings them back with 1 heart.

const PHASE_WAITING := "waiting"   # players still loading the hole
const PHASE_PLAYER := "player"     # everyone putts
const PHASE_ENEMY := "enemy"       # marked zones fire
const PHASE_FINISHED := "finished"

## How a hole is cleared (Casey: hole out, clear all enemies, both, or
## either). Built: HOLE_OUT, EITHER, and SEALED (Casey's "defeat all
## monsters" holes, 2026-12-13): a rune seal covers the cup, so no ball can
## drop in, until every enemy is knocked over; then everyone holes out as
## usual. The flag shows from the start so golfers can plan their order.
## BOSS: a boss hole (BossFight), three sealed rune cups in turn.
enum Clear { HOLE_OUT, EITHER, SEALED, BOSS }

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
## Combat phase 2 variety (Casey, 2026-12-01, from the design doc):
## the patroller slides along a set track (never turning), the shield wall
## blocks a lane and shoves balls in front of it, the troll bowler rolls a
## boulder down a straight lane every other round.
const PATROLLER := "patroller"
const SHIELD := "shield_wall"
const BOWLER := "troll_bowler"
## A boss guard (Chapter 1 boss, phase 3): a standing rune stone to knock
## over. It marks nothing.
const RUNE_STONE := "rune_stone"
## The Longest Night (Christmas bonus chapter, Casey 2026-12-20):
##   snowman:      lobs a snowball over walls at a spot SNOWBALL_MIN to
##                 SNOWBALL_MAX metres off, towards the nearest ball. A ball
##                 resting there loses a heart, and fresh snow lies where it
##                 lands either way (the mark's `snow`; CombatPlay lays it).
##   nutcracker:   has a front and a back. A ball bounces off his front and he
##                 stays up; only a hit from behind knocks him over (CombatPlay
##                 decides, like every knock). Marks a short cone in front.
##   door_slammer: a Yule Lad holding a door open (Door). The door slams on a
##                 rolling ball that comes close, in the middle of the stroke.
##                 He marks nothing: he costs position, not hearts.
##   present_lad:  a Yule Lad hiding in one of the hole's presents (Present).
##                 He marks nothing. Hitting his present knocks him over and
##                 pops every other present of his group; a wrong present
##                 (an item, PRESENT) pops alone.
const SNOWMAN := "snowman"
const NUTCRACKER := "nutcracker"
const DOOR_SLAMMER := "door_slammer"
const PRESENT_LAD := "present_lad"
## The Club Forge (chapter 5, Casey 2026-12-24): the bellows dwarf puffs a
## yellow cone of air along the floor in front of him every round. It never
## wounds: a ball resting in it rolls straight away from him, off its line,
## onto a belt or over an open edge.
const BELLOWS_DWARF := "bellows_dwarf"
## The combat test holes (Casey, 2026-12-24: clearing enemies was a chore, one
## a turn). The summoner wounds nobody: every second round he marks the fallen
## enemy nearest to him with a blue ring, and stands it up again in the enemy
## phase, unless he is toppled first or a ball rests in the ring.
const SUMMONER := "summoner"
const RAISE_RADIUS := 0.45
## Enemies with the hole param `topples` fall flat on their face or back,
## whichever way the ball was rolling (`fall_dir`), and take down any other
## such enemy they land on (`topple_chain`), like dominoes. Each link of
## the chain falls this much after the one before (seconds).
const TOPPLE_STEP := 0.22
## A caster with the hole param `ward` burns that same spot every round, in
## place of following a ball; this far round it unless the hole says.
const WARD_RADIUS := 0.7
const KINDS := [SLIME, CASTER, PATROLLER, SHIELD, BOWLER, RUNE_STONE, SNOWMAN, NUTCRACKER, DOOR_SLAMMER, PRESENT_LAD, BELLOWS_DWARF, SUMMONER]
## His cone: this far out, this many degrees either side of his facing, and
## how far it blows a ball. GUESSes.
const PUFF_RADIUS := 2.6
const PUFF_HALF := 24.0
const PUFF_PUSH := 1.5
const SNOWBALL_RADIUS := 0.5
const SNOWBALL_MIN := 3.0
const SNOWBALL_MAX := 5.0
## The snow patch a snowman leaves where it is knocked over.
const SNOWMAN_PATCH := 0.32
## The nutcracker's cone: this far out, this many degrees either side of his facing.
const NUT_RADIUS := 1.1
const NUT_HALF := 40.0
## Patroller: how far it slides each enemy phase, its default track length
## (centred on where it was placed, across its facing) and how wide the
## purple strip it marks is. A ball resting on that strip loses a heart and is
## nudged aside, out of its way. GUESSes.
const PATROL_STEP := 0.5
const PATROL_TRAVEL := 1.5
const PATROL_WIDTH := 0.55
## Shield wall: the yellow strip in front of it (no damage) and how far it
## shoves a resting ball, along its facing. GUESSes.
const SHIELD_WIDTH := 0.9
const SHIELD_DEPTH := 0.7
const PUSH_DIST := 1.0
## Troll bowler: the red lane it rolls its boulder down (it stops at the
## first rail, wall or drop). GUESSes.
const LANE_WIDTH := 0.5
const LANE_MAX := 6.0
## Green heal spot (Casey: heals everyone whose ball ends the round inside,
## limited): +1 heart, for this many enemy phases that heal someone.
const HEAL_RADIUS := 0.6
const HEAL_CHARGES := 2
## Recovery items (design doc): collected by a ball coming to rest this
## close. They only ever heal (Casey's hard rule: no upgrades).
const ITEM_RADIUS := 0.5
const MEAD := "mead_horn"     # refills the collector's hearts
const BRAZIER := "brazier"    # refills every living golfer (handcrafted holes only)
## Zone effects, with Casey's colours: red damages, yellow pushes, purple
## pushes and damages, green heals.
## A lantern (a heal spot that starts dark): a ball rolling this close lights
## it for the rest of the hole. Lit, its ring heals like a heal spot's, with no
## charges to run out unless the hole gives it some (Casey 2026-12-20: the
## chapter's only healing; healing is rarely used, so it is not rationed).
const LANTERN := "lantern"
const LANTERN_LIGHT_RADIUS := 0.5
## A decoy present (an item: `taken` once popped); see PRESENT_LAD.
const PRESENT := "present"

const COLORS := {"damage": "red", "push": "yellow", "push_damage": "purple", "heal": "green", "raise": "blue"}
## Mark kinds: "circle" (center, radius, reach), "strip" (a, b, width), and
## the boss's "wedge" (center, radius, dir, half: degrees either side of dir)
## and "field" (everything within radius of center); both leave out their
## "cut" list of circles and strips (the tee, cover shadows, the gold ring).

## One entry per golfer, join order:
## {id, name, strokes, pos (floor point under the ball), hearts, max_hearts,
##  start_hearts, lost (hearts lost this hole), holed, cleared, picked_up,
##  fallen, cairn, gone, shot (took this round's stroke)}
var players: Array[Dictionary] = []
## {id, kind, pos (floor point), alive, r (facing, degrees), home, travel,
##  t (patroller: where on its track), dir, topples, raised (the round a
##  summoner stood it up in); a warding caster: ward, ward_radius}
var enemies: Array[Dictionary] = []
## Recovery items on the hole: {id, kind (MEAD / BRAZIER), pos, taken}
var items: Array[Dictionary] = []
## Green heal spots: {id, pos, charges (-1: no limit), reach, lantern, lit}
var spots: Array[Dictionary] = []
## The attacks marked for the next enemy phase:
## {enemy, kind ("circle" | "strip"), effect, color, center, radius, target
##  (player id or 0), reach; strips: a, b, width, push_dir; patroller: to,
##  to_t, to_dir; heal: spot; bowler: boulder}
var marks: Array[Dictionary] = []
## What the last enemy phase did: {player, enemy, damage, fell, safe, heal,
## to (where a push left the ball)}
var hits: Array[Dictionary] = []
## Short news lines for the HUD (newest last), e.g. "Bob revived Casey".
var news: Array[String] = []
var phase := PHASE_WAITING
var round := 1
## Goes up on every change, so copies can tell a new state from a repeat.
var version := 0
var cup := Vector3.ZERO
## Where every ball starts: no lane reaches it (design doc: no zone covers the tee).
var tee := Vector3.INF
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
## Set the same way: func(from: Vector3, dir: Vector3, dist: float) ->
## {pos, dist, fell, trap (it fell into one)}: where something sliding along the floor that way stops
## (short of a rail, at a ledge) or whether it goes off an edge. Pushes,
## the bowler's lane and the patroller's track use it. Not set: a straight
## free slide.
var slide_fn: Callable
## And this: func(pos: Vector3) -> {pos, fell, trap}: where a ball left at `pos`
## ends up when that is on a running conveyor belt. Not set: it stays.
var carry_fn: Callable


func setup(entries: Array, tee_pos: Vector3, cup_pos: Vector3, hole_par: int, enemy_list: Array,
		hearts := DEFAULT_HEARTS, clear_mode := Clear.HOLE_OUT, item_list: Array = [], spot_list: Array = []) -> void:
	players.clear()
	for e in entries:
		var h := int(e.get("hearts", hearts))
		players.append({"id": int(e.id), "name": String(e.name), "strokes": 0, "pos": tee_pos,
				"hearts": h, "max_hearts": int(e.get("max_hearts", hearts)), "start_hearts": h, "lost": 0,
				"holed": false, "cleared": false, "picked_up": false, "fallen": false,
				"cairn": Vector3.ZERO, "cairn_reach": [], "gone": false, "shot": false, "safe": false})
	enemies.clear()
	for i in enemy_list.size():
		var en: Dictionary = enemy_list[i]
		enemies.append({"id": int(en.get("id", i + 1)), "kind": String(en.kind), "pos": en.pos, "alive": true,
				"r": int(en.get("r", 0)), "home": en.pos, "travel": float(en.get("travel", PATROL_TRAVEL)), "t": 0.0, "dir": 1,
				"group": int(en.get("group", 0))})
		for k in ["topples", "ward", "ward_radius"]:
			if en.has(k):
				enemies[-1][k] = en[k]
	items.clear()
	for it in item_list:
		items.append({"id": int(it.id), "kind": String(it.kind), "pos": it.pos, "taken": false, "group": int(it.get("group", 0))})
	spots.clear()
	for sp in spot_list:
		var lantern := bool(sp.get("lantern", false))
		spots.append({"id": int(sp.id), "pos": sp.pos, "charges": int(sp.get("charges", -1 if lantern else HEAL_CHARGES)), "reach": [],
				"lantern": lantern, "lit": not lantern})
	cup = cup_pos
	tee = tee_pos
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
	return not (p.is_empty() or p.holed or p.cleared or p.picked_up or p.fallen or p.gone)   # empty: joining, not in yet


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


## A sealed hole with enemies still standing: the cup is closed.
func cup_sealed() -> bool:
	return clear == Clear.SEALED and alive_enemies() > 0


func alive_enemies() -> int:
	var n := 0
	for e in enemies:
		if e.alive:
			n += 1
	return n


## A golfer's stroke is over. `falls` = times the ball fell off (each costs a
## stroke), `trapped` = how many of those were into a trap (a heart, one at most),
## `knocked` = enemy ids the ball tipped over on the way.
## Returns false (and changes nothing) unless that golfer may shoot this
## round and `round_no` is this round.
func shot_done(id: int, round_no: int, pos: Vector3, holed: bool, falls := 0, knocked: Array = [], trapped := 0) -> bool:
	if not can_shoot(id) or round_no != round:
		return false
	var p := player(id)
	p.shot = true
	p.strokes += 1 + maxi(0, falls)
	p.pos = pos
	for k in knocked:
		touch(int(k), id)
	_light_near(pos, id)
	for i in clampi(trapped, 0, maxi(0, falls)):
		_hurt(p, 1)
	# A fall already cost a stroke and put the ball back, maybe inside a zone:
	# it is safe from this round's enemy phase (Casey, 2026-12-01: falling,
	# then losing a second heart where it respawned, felt too punishing).
	p.safe = falls > 0
	if not p.fallen:
		if holed and cup_sealed():
			holed = false   # cannot happen with the seal on (CombatPlay closes the cup); never trust it
		if holed:
			p.holed = true
			p.pos = cup
		elif p.strokes >= stroke_limit():
			_pick_up(p)
		else:
			_revive_near(p)
			_collect(p)
	version += 1
	_check_finish()
	return true


## A golfer's stroke does not count: their ball got stuck and went back where
## it was hit from (ball.gd STUCK_TIME). They may shoot again this round.
## Enemies `knocked` on the way stay down; each fall still costs a stroke, and
## one into a trap a heart. Returns false unless that golfer may shoot this round.
func shot_void(id: int, round_no: int, falls := 0, knocked: Array = [], trapped := 0) -> bool:
	if not can_shoot(id) or round_no != round:
		return false
	var p := player(id)
	for k in knocked:
		touch(int(k), id)
	if falls > 0:
		p.strokes += falls
		for i in clampi(trapped, 0, falls):
			_hurt(p, 1)
		if not p.fallen and p.strokes >= stroke_limit():
			p.shot = true
			_pick_up(p)
		elif p.fallen:
			p.shot = true
	news.append("%s's ball got stuck: stroke back" % p.name)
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


## `by`'s ball touched the hole's object `id` on its way (a stroke report's
## `knocked` list): a lantern lights, a decoy present pops, an enemy falls.
func touch(id: int, by := 0) -> bool:
	if light(id, by) or pop(id):
		return true
	for sp in spots:
		if int(sp.id) == id:
			return false   # a lantern already lit
	for it in items:
		if int(it.id) == id:
			return false
	return knock(id, by)


## A ball rolled past lantern `id`: it is lit for the rest of the hole. Its
## ring heals from this round's enemy phase on, if anyone is hurt.
func light(id: int, by := 0) -> bool:
	for sp in spots:
		if int(sp.id) != id or not sp.get("lantern", false) or sp.lit:
			continue
		sp.lit = true
		news.append("%s lit a lantern" % player(by).get("name", "Someone"))
		if phase == PHASE_PLAYER and _anyone_hurt():
			_mark_spot(sp)
		version += 1
		return true
	return false


## A ball that comes to rest beside a dark lantern lights it too (a stroke
## that timed out, or a report that left it out).
func _light_near(pos: Vector3, by: int) -> void:
	for sp in spots:
		if sp.get("lantern", false) and not sp.lit and _flat(sp.pos, pos) <= LANTERN_LIGHT_RADIUS \
				and absf(float(sp.pos.y) - pos.y) < 0.4:
			light(int(sp.id), by)


## A ball hit decoy present `id`: it pops open, empty, and is gone.
func pop(id: int) -> bool:
	for it in items:
		if int(it.id) == id and it.kind == PRESENT and not it.taken:
			it.taken = true
			news.append("An empty present")
			version += 1
			return true
	return false


## An enemy was tipped over (by `by`'s ball). Its marked attack is cancelled.
func knock(enemy_id: int, by := 0) -> bool:
	var e := enemy(enemy_id)
	if e.is_empty() or not e.alive:
		return false
	e.alive = false
	marks = marks.filter(func(m): return m.enemy != enemy_id)
	if e.kind == PRESENT_LAD:
		# Found: the other presents of his group pop open and show nothing.
		for it in items:
			if it.kind == PRESENT and int(it.get("group", 0)) == int(e.get("group", 0)):
				it.taken = true
	var who := player(by)
	news.append("%s knocked over a %s" % [who.get("name", "Someone"), _kind_name(e.kind)])
	if clear == Clear.SEALED and alive_enemies() == 0:
		news.append("Every enemy is down: the cup's seal breaks")
	version += 1
	return true


## True when every golfer still playing has taken this round's stroke (the
## referee then runs the enemy phase).
func all_shot() -> bool:
	return phase == PHASE_PLAYER and waiting_on().is_empty()


## Enemy phase: every marked zone fires on the balls resting inside it (where
## they rested when the phase began): red takes a heart, yellow pushes,
## purple does both, green heals. Then patrollers step along their tracks.
func enemy_phase() -> void:
	if phase != PHASE_PLAYER:
		return
	phase = PHASE_ENEMY
	hits.clear()
	var start := {}
	for p in players:
		start[p.id] = p.pos
	var healed := {}
	var shoved_off := {}   # one stroke a round, however many shoves
	for m in marks:
		var eff := String(m.get("effect", "damage"))
		if eff == "raise":
			continue   # once every ball lies still, below
		for p in players:
			if not is_playing(p):
				continue   # holed balls are safe, fallen golfers are out
			if not in_mark(m, start[p.id]):
				continue
			if eff == "heal":
				if p.hearts < p.max_hearts:
					p.hearts += 1
					healed[int(m.get("spot", -1))] = true
					hits.append({"player": p.id, "enemy": -1, "damage": 0, "fell": false, "heal": 1})
				continue
			if p.get("safe", false):
				hits.append({"player": p.id, "enemy": m.enemy, "damage": 0, "fell": false, "safe": true})
				continue
			var hit := {"player": p.id, "enemy": m.enemy, "damage": 0, "fell": false}
			var dmg := 1 if eff == "damage" or eff == "push_damage" else 0
			if eff == "push" or eff == "push_damage":
				var sl := _carried(_push(m, p.pos))
				if sl.fell:
					# Over an edge: a fall like any other, a stroke and the ball
					# put back where it lay; a heart only for a trap.
					if sl.get("trap", false):
						dmg = 1
					if not shoved_off.has(p.id):
						shoved_off[p.id] = true
						p.strokes += 1
						hit["off"] = true
						news.append("%s was shoved off: +1 stroke" % p.name)
				elif float(sl.dist) > 0.02:
					p.pos = sl.pos
					hit["to"] = sl.pos
					if sl.has("via"):
						hit["via"] = sl.via
			if dmg > 0:
				var had: int = p.hearts
				hit.fell = _hurt(p, dmg)
				hit.damage = had - int(p.hearts)   # 0 when they lost one already this round
			if hit.has("off") and not p.fallen and p.strokes >= stroke_limit():
				_pick_up(p)
			hits.append(hit)
	for sp in spots:
		if healed.has(int(sp.id)) and int(sp.charges) > 0:
			sp.charges = int(sp.charges) - 1
	for m in marks:
		if m.has("to"):
			var e := enemy(int(m.enemy))
			if not e.is_empty() and e.alive:
				e.pos = m.to
				e.t = float(m.to_t)
				e.dir = int(m.to_dir)
	for m in marks:
		if m.has("raise"):
			_raise(m)
	marks.clear()
	version += 1
	_check_finish()


## The summoner's ring fires: its enemy stands again, unless a ball lies there.
func _raise(m: Dictionary) -> void:
	var e := enemy(int(m.raise))
	if e.is_empty() or e.alive:
		return
	for p in players:
		if is_playing(p) and in_mark(m, p.pos):
			news.append("%s's ball kept a %s down" % [p.name, _kind_name(e.kind)])
			return
	e.alive = true
	e["raised"] = round
	news.append("The summoner raised a %s" % _kind_name(e.kind))


## Which enemies go down when `first` falls towards `dir` (flat): each falls
## flat on the floor, as wide as its foot and as long as it is tall, and any
## enemy standing where it lands falls on, away from it.
## [{id, dir, after (seconds after the first)}], without `first` itself.
static func topple_chain(list: Array, first: int, dir: Vector3) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var up := {}
	for e in list:
		if e.alive and e.get("topples", false):
			up[int(e.id)] = e
	if not up.has(first):
		return out
	var queue: Array[Dictionary] = [{"e": up[first], "dir": fall_dir(int(up[first].get("r", 0)), dir), "after": 0.0}]
	up.erase(first)
	while not queue.is_empty():
		var f: Dictionary = queue.pop_front()
		var from: Vector3 = f.e.pos
		var lies := _fall_area(f.e, f.dir)
		for id in up.keys():
			var e: Dictionary = up[id]
			var at: Vector3 = e.pos
			if absf(at.y - from.y) > 0.3 or Geometry2D.intersect_polygons(lies, _foot_area(e)).is_empty():
				continue
			var on := Vector3(at.x - from.x, 0, at.z - from.z)
			var link := {"id": id, "dir": fall_dir(int(e.get("r", 0)), f.dir, on), "after": float(f.after) + TOPPLE_STEP}
			out.append(link)
			queue.append({"e": e, "dir": link.dir, "after": link.after})
			up.erase(id)
	return out


## The way a cutout turned `r` degrees goes over when pushed towards `push`:
## flat on its face or on its back, never sideways (Casey, 2026-12-26). Pushed
## square on its edge, `or_else` says which; else it is its back.
static func fall_dir(r: int, push: Vector3, or_else := Vector3.ZERO) -> Vector3:
	return snap_fall(facing(r), push, or_else)


static func snap_fall(front: Vector3, push: Vector3, or_else := Vector3.ZERO) -> Vector3:
	var along := front.dot(Vector3(push.x, 0, push.z).normalized())
	if absf(along) < 0.05 and or_else != Vector3.ZERO:
		along = front.dot(or_else)
	return front if along > 0.0 else -front


static func _fall_area(e: Dictionary, dir: Vector3) -> PackedVector2Array:
	var at := Vector2(e.pos.x, e.pos.z)
	var d := Vector2(dir.x, dir.z).normalized()
	var far := d * Cutout.height_of(e.kind)
	var side := d.orthogonal() * Cutout.body_width(e.kind) / 2
	return PackedVector2Array([at - side, at + side, at + side + far, at - side + far])


static func _foot_area(e: Dictionary) -> PackedVector2Array:
	var at := Vector2(e.pos.x, e.pos.z)
	var s := side_of(int(e.get("r", 0)))
	var f := facing(int(e.get("r", 0)))
	var side := Vector2(s.x, s.z) * Cutout.body_width(e.kind) / 2
	var deep := Vector2(f.x, f.z) * Cutout.THICKNESS / 2
	return PackedVector2Array([at - side - deep, at + side - deep, at + side + deep, at - side + deep])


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


## A golfer joined during the match (late join): their ball starts at the
## tee. They sit out a player phase already under way (it would wait on
## them while they load), and play from the next round.
func add_player(e: Dictionary) -> bool:
	if not player(int(e.id)).is_empty():
		return false
	var h := int(e.get("hearts", DEFAULT_HEARTS))
	players.append({"id": int(e.id), "name": String(e.name), "strokes": 0, "pos": tee if tee != Vector3.INF else cup,
			"hearts": h, "max_hearts": int(e.get("max_hearts", h)), "start_hearts": h, "lost": 0,
			"holed": false, "cleared": false, "picked_up": false, "fallen": false,
			"cairn": Vector3.ZERO, "cairn_reach": [], "gone": false, "shot": phase == PHASE_PLAYER, "safe": false})
	news.append("%s joined" % String(e.name))
	version += 1
	return true


## A golfer who left came back under a new peer id (rejoin): same strokes,
## hearts and ball. Like a late joiner they sit out a phase under way.
func rejoin_player(old_id: int, new_id: int) -> bool:
	var p := player(old_id)
	if p.is_empty() or not player(new_id).is_empty():
		return false
	p.id = new_id
	p.gone = false
	if phase == PHASE_PLAYER:
		p.shot = true
	for m in marks:
		if int(m.get("target", 0)) == old_id:
			m.target = new_id
	news.append("%s is back" % p.name)
	version += 1
	return true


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


## `p` reached the stroke limit: out of this hole, for a heart.
func _pick_up(p: Dictionary) -> void:
	p.picked_up = true
	p.strokes = stroke_limit()
	news.append("%s reached the stroke limit" % p.name)
	_hurt(p, 1)


## A golfer loses at most one heart a round, however many zones, traps and
## limits catch them (Casey, 2026-12-26: a ball stuck in the middle of a
## cluster lost most of its hearts at once). True when it felled them.
func _hurt(p: Dictionary, damage: int) -> bool:
	if p.fallen or int(p.get("hurt", 0)) == round:
		return false
	p["hurt"] = round
	damage = mini(damage, 1)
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
		var f := facing(int(e.get("r", 0)))
		match e.kind:
			SLIME:
				marks.append({"enemy": e.id, "kind": "circle", "effect": "damage", "color": "red", "center": e.pos,
						"radius": SLIME_RADIUS, "target": 0, "reach": _reach(e.pos, SLIME_RADIUS)})
			SUMMONER:
				var down := _nearest_down(e) if round % 2 == 0 else {}
				if not down.is_empty():
					marks.append({"enemy": e.id, "kind": "circle", "effect": "raise", "color": "blue", "center": down.pos,
							"radius": RAISE_RADIUS, "target": 0, "reach": _reach(down.pos, RAISE_RADIUS), "raise": down.id})
			CASTER when e.has("ward"):
				var wide := float(e.get("ward_radius", WARD_RADIUS))
				marks.append({"enemy": e.id, "kind": "circle", "effect": "damage", "color": "red", "center": e.ward,
						"radius": wide, "target": 0, "reach": _reach(e.ward, wide)})
			CASTER:
				var t := _caster_target(e.pos)
				if not t.is_empty():
					marks.append({"enemy": e.id, "kind": "circle", "effect": "damage", "color": "red", "center": t.pos,
							"radius": CASTER_RADIUS, "target": t.id, "reach": _reach(t.pos, CASTER_RADIUS)})
			PATROLLER:
				var nx := _patrol_next(e)
				if not nx.is_empty():
					var d: Vector3 = ((nx.pos as Vector3) - (e.pos as Vector3)).normalized()
					var m := _strip(e.id, "push_damage", e.pos, (nx.pos as Vector3) + d * Cutout.body_width(PATROLLER) / 2, PATROL_WIDTH)
					m.merge({"to": nx.pos, "to_t": nx.t, "to_dir": nx.dir})
					marks.append(m)
			SHIELD:
				var a: Vector3 = (e.pos as Vector3) + f * 0.05
				var m := _strip(e.id, "push", a, a + f * _clip(a, f, SHIELD_DEPTH), SHIELD_WIDTH)
				m["push_dir"] = f
				marks.append(m)
			BOWLER:
				# Every other round: a round to mark the lane, a round to fetch a new boulder.
				if round % 2 == 1:
					var a: Vector3 = (e.pos as Vector3) + f * 0.15
					var length := _clip(a, f, LANE_MAX)
					if tee != Vector3.INF and in_strip(a, a + f * length, LANE_WIDTH + 0.3, tee):
						length = maxf(0.3, Vector2(tee.x - a.x, tee.z - a.z).dot(Vector2(f.x, f.z)) - 0.4)
					var m := _strip(e.id, "damage", a, a + f * length, LANE_WIDTH)
					m["boulder"] = true
					marks.append(m)
			SNOWMAN:
				var m := _snowball(e)
				if not m.is_empty():
					marks.append(m)
			NUTCRACKER:
				marks.append({"enemy": e.id, "kind": "circle", "effect": "damage", "color": "red", "center": e.pos,
						"radius": NUT_RADIUS, "target": 0, "reach": cone_reach(_reach(e.pos, NUT_RADIUS), NUT_RADIUS, f, NUT_HALF)})
			BELLOWS_DWARF:
				var far := PUFF_RADIUS
				if tee != Vector3.INF and in_wedge(e.pos, PUFF_RADIUS + 0.4, f, PUFF_HALF + 8.0, tee):
					far = maxf(0.3, _flat(tee, e.pos) - 0.4)   # never over the tee
				marks.append({"enemy": e.id, "kind": "circle", "effect": "push", "color": "yellow", "center": e.pos,
						"radius": far, "target": 0, "reach": cone_reach(_reach(e.pos, far), far, f, PUFF_HALF),
						"push_from": e.pos, "push_dist": PUFF_PUSH, "puff": f})
	# A heal spot only lights up while someone playing could use it, and a
	# lantern's ring only once the lantern is lit.
	if _anyone_hurt():
		for sp in spots:
			if int(sp.charges) != 0 and sp.get("lit", true):
				_mark_spot(sp)


## The fallen enemy nearest to summoner `s` that no other summoner has marked,
## or {}. Summoners stay down.
func _nearest_down(s: Dictionary) -> Dictionary:
	var best := {}
	for e in enemies:
		if e.alive or e.kind == SUMMONER or marks.any(func(m): return int(m.get("raise", -1)) == int(e.id)):
			continue
		if best.is_empty() or _flat(e.pos, s.pos) < _flat(best.pos, s.pos) - 0.001:
			best = e
	return best


func _anyone_hurt() -> bool:
	return players.any(func(p): return is_playing(p) and p.hearts < p.max_hearts)


func _mark_spot(sp: Dictionary) -> void:
	for m in marks:
		if int(m.get("spot", -1)) == int(sp.id):
			return
	if (sp.reach as Array).is_empty():
		sp.reach = _reach(sp.pos, HEAL_RADIUS)
	marks.append({"enemy": -1, "spot": sp.id, "kind": "circle", "effect": "heal", "color": "green",
			"center": sp.pos, "radius": HEAL_RADIUS, "target": 0, "reach": sp.reach})


## The snowman's throw for this round: a circle SNOWBALL_MIN to SNOWBALL_MAX
## metres away, towards the nearest ball. It lands on the ball when the ball is
## that far off, beyond a nearer ball and short of a farther one. Rails and
## walls do not stop a lob; a spot with no floor under it is not thrown at.
func _snowball(e: Dictionary) -> Dictionary:
	var from: Vector3 = e.pos
	var best := {}
	for p in players:
		if is_playing(p) and (best.is_empty() or _flat(p.pos, from) < _flat(best.pos, from) - 0.001):
			best = p
	if best.is_empty():
		return {}
	var to: Vector3 = best.pos
	var d := _flat(to, from)
	if d < 0.05:
		return {}
	var dir := Vector3(to.x - from.x, 0, to.z - from.z) / d
	var at := from + dir * clampf(d, SNOWBALL_MIN, SNOWBALL_MAX)
	for y in [to.y, from.y]:
		at.y = y
		var reach := _reach(at, SNOWBALL_RADIUS)
		if reach_fn.is_valid() and (reach.is_empty() or float(reach.max()) < 0.1):
			continue   # nothing to land on at that height
		return {"enemy": e.id, "kind": "circle", "effect": "damage", "color": "red", "center": at,
				"radius": SNOWBALL_RADIUS, "target": 0, "reach": reach, "snow": true, "from": from}
	return {}


## A zone's reach cut down to a cone: spokes more than `half` degrees off
## `dir` reach nothing. `reach` empty (no physics at hand) is the full circle.
static func cone_reach(reach: Array, radius: float, dir: Vector3, half: float) -> Array:
	var out := []
	var mid := atan2(dir.z, dir.x)
	for i in ZONE_SPOKES:
		var a := TAU * i / ZONE_SPOKES
		var off := absf(rad_to_deg(angle_difference(mid, a)))
		out.append((float(reach[i]) if reach.size() == ZONE_SPOKES else radius) if off <= half else 0.0)
	return out


## A strip zone from `a` to `b` (floor points), `width` across.
func _strip(enemy_id: int, effect: String, a: Vector3, b: Vector3, width: float) -> Dictionary:
	return {"enemy": enemy_id, "kind": "strip", "effect": effect, "color": COLORS[effect], "a": a, "b": b,
			"width": width, "center": (a + b) / 2, "radius": 0.0, "target": 0, "reach": []}


## Is `pos` inside mark `m` (circle or strip)?
static func in_mark(m: Dictionary, pos: Vector3) -> bool:
	match String(m.get("kind", "circle")):
		"strip":
			return in_strip(m.a, m.b, float(m.width), pos)
		"wedge", "field":
			if _flat(pos, m.center) > float(m.radius):
				return false
			if m.kind == "wedge" and not in_wedge(m.center, float(m.radius), m.dir, float(m.half), pos):
				return false
			for c in m.get("cut", []):
				if in_mark(c, pos):
					return false
			return true
	return inside(m.center, m.radius, m.get("reach", []), pos)


## Within `radius` of `center` and at most `half` degrees off `dir`.
static func in_wedge(center: Vector3, radius: float, dir: Vector3, half: float, pos: Vector3) -> bool:
	var d := Vector2(pos.x - center.x, pos.z - center.z)
	if d.length() > radius:
		return false
	if d.length() < 1e-4:
		return true
	return absf(rad_to_deg(Vector2(dir.x, dir.z).angle_to(d))) <= half


static func in_strip(a: Vector3, b: Vector3, width: float, pos: Vector3) -> bool:
	var ab := Vector2(b.x - a.x, b.z - a.z)
	var ap := Vector2(pos.x - a.x, pos.z - a.z)
	var length := ab.length()
	if length < 1e-4:
		return ap.length() <= width / 2
	var u := ab / length
	var along := ap.dot(u)
	return along >= 0.0 and along <= length and absf(ap.cross(u)) <= width / 2


## Which way a picture turned by `r` degrees faces (flat, world).
static func facing(r: int) -> Vector3:
	return Vector3(sin(deg_to_rad(r)), 0, cos(deg_to_rad(r)))


## Its right-hand side (local +X): the patroller's track runs this way.
static func side_of(r: int) -> Vector3:
	return Vector3(cos(deg_to_rad(r)), 0, -sin(deg_to_rad(r)))


## The patroller's next stop: one step along its track, turning back at the
## track's ends or where a rail, wall or drop is in the way; {} when it
## cannot move at all. {pos, t, dir}
func _patrol_next(e: Dictionary) -> Dictionary:
	var side := side_of(int(e.get("r", 0)))
	var half := float(e.get("travel", PATROL_TRAVEL)) / 2
	for k in 2:
		var dir := int(e.get("dir", 1)) * (1 if k == 0 else -1)
		var t := float(e.get("t", 0.0)) + dir * PATROL_STEP
		if absf(t) > half + 0.001:
			continue
		if slide_fn.is_valid():
			var room := PATROL_STEP + Cutout.body_width(PATROLLER) / 2
			var sl: Dictionary = slide_fn.call(e.pos, side * dir, room)
			if sl.fell or float(sl.dist) < room - 0.02:
				continue
		return {"pos": (e.home as Vector3) + side * t, "t": t, "dir": dir}
	return {}


## How far along `dir` from `a` a zone may reach before a rail, wall or drop.
func _clip(a: Vector3, dir: Vector3, most: float) -> float:
	if not slide_fn.is_valid():
		return most
	return float(slide_fn.call(a, dir, most).dist)


func _slide(from: Vector3, dir: Vector3, dist: float) -> Dictionary:
	if slide_fn.is_valid():
		return slide_fn.call(from, dir, dist)
	return {"pos": from + dir * dist, "dist": dist, "fell": false}


## Where a pushed ball comes to rest: a belt it was pushed onto carries it on.
func _carried(sl: Dictionary) -> Dictionary:
	if sl.fell or not carry_fn.is_valid():
		return sl
	var c: Dictionary = carry_fn.call(sl.pos)
	if c.fell:
		return {"pos": sl.pos, "dist": sl.dist, "fell": true, "trap": c.get("trap", false)}
	var more := _flat(c.pos, sl.pos)
	if more < 0.02:
		return sl
	return {"pos": c.pos, "dist": float(sl.dist) + more, "fell": false, "via": sl.pos}


## Where push mark `m` sends a ball resting at `pos`: the shield shoves it
## straight on; the bellows dwarf blows it straight away from him; the patroller nudges it sideways off its path (the nearer
## side, else the other one if a rail is in the way).
func _push(m: Dictionary, pos: Vector3) -> Dictionary:
	if m.has("push_dir"):
		return _slide(pos, m.push_dir, PUSH_DIST)
	if m.has("push_from"):
		var out := Vector3(pos.x - m.push_from.x, 0, pos.z - m.push_from.z)
		return _slide(pos, out.normalized() if out.length() > 0.01 else m.puff, float(m.push_dist))
	var u: Vector3 = (m.b as Vector3) - (m.a as Vector3)
	u.y = 0
	u = u.normalized()
	var nrm := Vector3(u.z, 0, -u.x)
	var lateral := (pos - (m.a as Vector3)).dot(nrm)
	if lateral < 0.0:
		nrm = -nrm
		lateral = -lateral
	var near := float(m.width) / 2 - lateral + 0.12
	var s1 := _slide(pos, nrm, near)
	if not s1.fell and float(s1.dist) >= near - 0.03:
		return s1
	var far := float(m.width) / 2 + lateral + 0.12
	var s2 := _slide(pos, -nrm, far)
	if not s2.fell and float(s2.dist) >= far - 0.03:
		return s2
	return s1


## `p`'s ball came to rest: a recovery item close by heals (and is used up)
## if it would heal someone. The first ball to stop gets it.
func _collect(p: Dictionary) -> void:
	for it in items:
		if it.kind == PRESENT or it.taken or _flat(it.pos, p.pos) > ITEM_RADIUS or absf(float(it.pos.y) - float(p.pos.y)) > 0.3:
			continue
		if it.kind == BRAZIER:
			var any := false
			for q in players:
				if not (q.fallen or q.gone) and q.hearts < q.max_hearts:
					q.hearts = q.max_hearts
					any = true
			if any:
				it.taken = true
				news.append("%s lit the brazier: everyone healed" % p.name)
		elif p.hearts < p.max_hearts:
			p.hearts = p.max_hearts
			it.taken = true
			news.append("%s drank from the mead horn" % p.name)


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
			"items": items.duplicate(true), "spots": spots.duplicate(true), "marks": marks.duplicate(true), "hits": hits.duplicate(true), "news": news.slice(-6),
			"phase": phase, "round": round, "version": version, "cup": cup, "par": par,
			"clear": clear, "wiped": wiped}


static func from_dict(d: Dictionary) -> CombatRules:
	var r: CombatRules = CombatRules.new()
	if d.has("boss"):
		if (d.boss as Dictionary).has("prank"):
			r = PrankFight.new()
		elif (d.boss as Dictionary).has("forge"):
			r = ForgeFight.new()
		else:
			r = EagleFight.new() if (d.boss as Dictionary).has("eagle") else BossFight.new()
	r._fill(d)
	return r


func _fill(d: Dictionary) -> void:
	var r := self
	for p in d.get("players", []):
		r.players.append((p as Dictionary).duplicate(true))
	for e in d.get("enemies", []):
		r.enemies.append((e as Dictionary).duplicate(true))
	for it in d.get("items", []):
		r.items.append((it as Dictionary).duplicate(true))
	for sp in d.get("spots", []):
		r.spots.append((sp as Dictionary).duplicate(true))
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


## The flat way from `a` to `b`.
static func flat_dir(a: Vector3, b: Vector3) -> Vector3:
	return Vector3(b.x - a.x, 0, b.z - a.z).normalized()


static func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


static func _kind_name(kind: String) -> String:
	return {SLIME: "slime", CASTER: "rune caster", PATROLLER: "patroller", SHIELD: "shield wall",
			BOWLER: "troll bowler", RUNE_STONE: "rune stone", SNOWMAN: "snowman", NUTCRACKER: "nutcracker",
			DOOR_SLAMMER: "Door-Slammer", BELLOWS_DWARF: "bellows dwarf", PRESENT_LAD: "Lad in the presents",
			SUMMONER: "summoner"}.get(kind, kind)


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
			var params: Dictionary = o.get("params", {})
			var pos := HoleBuilder.object_point(o)
			if o.type == DOOR_SLAMMER:
				pos += Door.lad_offset(int(o.r))   # the object is the doorway; he stands beside it
			out.append({"id": i, "kind": String(o.type), "pos": pos, "r": int(o.r),
					"travel": float(params.get("travel", PATROL_TRAVEL)), "group": int(params.get("group", 0))})
			if params.get("topples", false):
				out[-1]["topples"] = true
			var ward: Variant = params.get("ward")   # metres from the caster, turned with it (as a pipe's `to`)
			if o.type == CASTER and ward is Array and (ward as Array).size() == 2:
				var w := TileCatalog.rotate_point(Vector2(float(ward[0]), float(ward[1])), int(o.r))
				out[-1]["ward"] = pos + Vector3(w.x, 0, w.y)
				out[-1]["ward_radius"] = clampf(float(params.get("ward_radius", WARD_RADIUS)), 0.2, 2.0)
	return out


## The hole's recovery items: [{id (object index), kind, pos}]
static func items_from_hole(h: HoleData) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for i in h.objects.size():
		var o: Dictionary = h.objects[i]
		if o.type == MEAD or o.type == BRAZIER or o.type == PRESENT:
			out.append({"id": i, "kind": String(o.type), "pos": HoleBuilder.object_point(o),
					"group": int((o.get("params", {}) as Dictionary).get("group", 0))})
	return out


## The hole's green heal spots and its lanterns: [{id (object index), pos, charges, lantern}]
static func spots_from_hole(h: HoleData) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for i in h.objects.size():
		var o: Dictionary = h.objects[i]
		if o.type == "heal_spot":
			out.append({"id": i, "pos": HoleBuilder.object_point(o),
					"charges": int((o.get("params", {}) as Dictionary).get("charges", HEAL_CHARGES))})
		elif o.type == LANTERN:
			out.append({"id": i, "pos": HoleBuilder.object_point(o), "lantern": true,
					"charges": int((o.get("params", {}) as Dictionary).get("charges", -1))})
	return out


static func clear_from_hole(h: HoleData) -> Clear:
	match h.clear:
		"either":
			return Clear.EITHER
		"sealed":
			# A sealed hole with no enemies would never open: play it as hole out.
			return Clear.SEALED if not enemies_from_hole(h).is_empty() else Clear.HOLE_OUT
		"boss":
			return Clear.BOSS
	return Clear.HOLE_OUT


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
		var kind := String(kinds[k])
		var to_tee := Vector2(h.tee.x - p.x, h.tee.z - p.z)
		var r := snappedi(int(rad_to_deg(atan2(to_tee.x, to_tee.y))), 15)
		var e := {"kind": kind, "pos": p, "r": 0}
		var centre := Vector3(roundf(p.x / TileCatalog.CELL) * TileCatalog.CELL, p.y, roundf(p.z / TileCatalog.CELL) * TileCatalog.CELL)
		match kind:
			SHIELD:
				# Square on down the lane, a little in from the rail so its
				# wide board does not poke into it.
				p = centre + (p - centre) * 0.9
			BOWLER:
				pass   # square on: its lane runs straight back towards the tee
			PATROLLER:
				# It slides across the lane: from the middle when there is room.
				if planner.clearance(Vector2(centre.x, centre.z)) >= 0.75 and absf(planner.floor_y(Vector2(centre.x, centre.z)) - p.y) < 0.01:
					p = centre
					e["travel"] = 1.0
				else:
					e["travel"] = 0.5
			_:
				r += rng.randi_range(-2, 2) * 15
		e.pos = p
		e.r = posmod(r, 360)
		out.append(e)
	return out


## Where the generator puts healing on a hole: [{kind, pos}] for each of
## `kinds` ("heal_spot", MEAD) that finds a spot. Spots are the planner's
## cell-centre stopping points away from tee, cup and `enemies`. The Mead
## Horn goes off the ideal line (design doc: grabbing it costs position):
## as far as it can from the planned putts from the tee. A heal spot goes
## near that line, so it is worth a short detour.
static func place_extras(h: HoleData, seed: int, kinds: Array, enemies: Array, planner: HolePlanner = null) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if kinds.is_empty():
		return out
	if planner == null:
		planner = HolePlanner.new(h)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	# The ideal line: the planned putts from the tee to the cup.
	var route: Array[Vector3] = [h.tee]
	for i in 10:
		var shot := planner.next_shot(route[-1])
		if shot.is_empty():
			break
		route.append(shot.target)
		if CombatRules._flat(shot.target, h.cup) < 0.05:
			break
	var off_line := func(w: Vector3) -> float:
		var best := INF
		for i in route.size() - 1:
			var a := Vector2(route[i].x, route[i].z)
			var b := Vector2(route[i + 1].x, route[i + 1].z)
			var q := Vector2(w.x, w.z)
			var t := clampf((q - a).dot(b - a) / maxf((b - a).length_squared(), 1e-6), 0.0, 1.0)
			best = minf(best, q.distance_to(a + (b - a) * t))
		return best
	var taken: Array[Vector3] = []
	for e in enemies:
		taken.append(e.pos)
	for kind in kinds:
		var cands := []
		for i in planner.waypoints.size():
			var w: Vector3 = planner.waypoints[i]
			if not planner.is_centre[i] or planner.shots_to_cup[i] < 0:
				continue
			if _flat(w, h.tee) < 1.8 or _flat(w, h.cup) < 1.8 or planner.is_ramp_at(Vector2(w.x, w.z)):
				continue
			var ok := true
			for t in taken:
				ok = ok and _flat(w, t) >= 1.5
			if not ok:
				continue
			var off: float = off_line.call(w)
			if kind == MEAD and off < 0.8:
				continue
			cands.append([off if kind == MEAD else -absf(off - 0.6), rng.randf(), w])
		if cands.is_empty():
			continue
		cands.sort()
		var pick: Vector3 = cands[-1][2]
		taken.append(pick)
		out.append({"kind": String(kind), "pos": pick, "r": 0})
	return out


## A placed enemy as a hole object (tile level, offset from the cell centre).
static func enemy_object(e: Dictionary) -> Dictionary:
	var p: Vector3 = e.pos
	var cell := Vector2i(roundi(p.x / TileCatalog.CELL), roundi(p.z / TileCatalog.CELL))
	var r := int(e.get("r", 0))
	var local := TileCatalog.unrotate_point(Vector2(p.x, p.z) - Vector2(cell) * TileCatalog.CELL, r)
	var params := {"offset": [snappedf(local.x, 0.001), snappedf(local.y, 0.001)]}
	if e.has("travel"):
		params["travel"] = float(e.travel)
	return {"type": String(e.kind), "x": cell.x, "y": roundi(p.y / TileCatalog.STEP), "z": cell.y, "r": r, "params": params}


## Where in the cell round centre point `c` an enemy may stand, or INF. In a
## lane it stands half a metre towards one rail, so the other side stays an
## open line past it; in an open room it may stand in the middle. Never on or
## next to a ramp (a ball bouncing off it would roll all the way back down).
## Only on level floor at the tile's own height: an enemy is saved at a whole
## height step, so over a dip or a bowl it hovered and the ball rolled under
## it (Casey, 2026-12-20: snowmen "hovering above little dips"). A room with
## a dip or a mound in the middle has it stand in a corner instead.
static func _spot_in_cell(planner: HolePlanner, c: Vector3, rng: RandomNumberGenerator) -> Vector3:
	var c2 := Vector2(c.x, c.z)
	var level := roundf(c.y / TileCatalog.STEP) * TileCatalog.STEP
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
		if planner.clearance(p) < 0.32 or not level_floor(planner, p, level):
			continue
		sides.append(Vector3(p.x, level, p.y))
	if not sides.is_empty():
		return sides[rng.randi_range(0, sides.size() - 1)]
	if planner.clearance(c2) >= 0.6:   # open floor all round
		if level_floor(planner, c2, level):
			return Vector3(c.x, level, c.z)
		var corners: Array[Vector3] = []
		for d in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
			var p: Vector2 = c2 + d * 0.7
			if planner.clearance(p) >= 0.32 and level_floor(planner, p, level):
				corners.append(Vector3(p.x, level, p.y))
		if not corners.is_empty():
			return corners[rng.randi_range(0, corners.size() - 1)]
	return Vector3.INF


## Is the floor at `p` and a foot's width round it level at height `level`?
## (Not on a conveyor belt: that floor moves.)
static func level_floor(planner: HolePlanner, p: Vector2, level: float) -> bool:
	if planner.on_belt(p, 0.2):
		return false
	for o in [Vector2.ZERO, Vector2(0.18, 0), Vector2(-0.18, 0), Vector2(0, 0.18), Vector2(0, -0.18)]:
		if not (absf(planner.floor_y(p + o) - level) <= 0.012):   # NAN (no floor) fails too
			return false
	return true
