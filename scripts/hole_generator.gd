class_name HoleGenerator
extends RefCounted
## Random hole generator, version 1 (see the design doc linked in HANDOVER.md).
##
## A seeded guided random walk lays the fairway from the tee: straights,
## corners and curves, ramps up and down, small 2x2 rooms, and set pieces
## (designed features, never scattered objects): side-hill lanes, a mound or
## dip, a rock or brick (or a two-rock chicane), a jump over a gap, a jump
## over a low wall, a drop off a ledge. Then side branches, open edges on hard
## holes, and torches. Every attempt is checked with HoleValidator and HolePlanner: the
## planner must find a way to the cup using only desktop-strength putts, and
## par is its perfect-play shot count plus one. Attempts that fail, or whose
## par is outside the difficulty's range, are thrown away and the walk starts
## again with the next sub-seed.
##
## The result is plain HoleData, so it saves, loads and edits like any hole.
## The physics check (HoleBot) runs on top of this, in the menu and in tests.
## Seeds are internal (tests, future multiplayer sync); players never see them.

const MIN_DIFFICULTY := 1
const MAX_DIFFICULTY := 5
## Largest footprint in cells (x and z).
const MAX_SPAN := 12
const DEFAULT_ATTEMPTS := 400
## Wall jumps: room left between the low wall and each rail (m), so a ball
## that drops into the channel behind the kicker can get out.
const WALL_JUMP_GAP := 0.2

const TURN_LEFT := {"n": "w", "w": "s", "s": "e", "e": "n"}
const TURN_RIGHT := {"n": "e", "e": "s", "s": "w", "w": "n"}


## Difficulty knobs, 1 (gentle) to 5 (hard). Ranges are [min, max].
static func params(difficulty: int) -> Dictionary:
	var i := clampi(difficulty, MIN_DIFFICULTY, MAX_DIFFICULTY) - 1
	return {
		"par": [[2, 3], [3, 4], [3, 5], [4, 5], [4, 5]][i],
		# Fairway cells between tee and cup (a ramp is 2, a room 2 to 3).
		"length": [[2, 4], [4, 7], [5, 8], [6, 9], [6, 10]][i],
		"ramps": [[0, 0], [0, 1], [0, 1], [1, 1], [1, 2]][i],
		"max_level": [0, 1, 2, 2, 3][i],
		"rooms": [[0, 1], [1, 1], [1, 2], [1, 2], [1, 2]][i],
		# Room kinds (see _big_room) and how likely each is.
		# The last four (bank, curve, bobsled, bumpy) are off unless a chapter's
		# generator profile turns them on (see DEFAULT_PROFILE).
		"room_weights": [
			{"small": 1.0, "open": 2.0, "loop": 1.0, "bank": 0.8, "curve": 0.8, "bobsled": 1.0, "bumpy": 1.0},
			{"small": 0.3, "open": 2.0, "loop": 1.5, "pit": 1.0, "divider": 1.0, "bank": 1.0, "curve": 1.0, "bobsled": 1.0, "bumpy": 1.0},
			{"small": 0.2, "open": 1.5, "loop": 1.5, "pit": 2.0, "divider": 1.5, "bank": 1.2, "curve": 1.0, "bobsled": 1.0, "bumpy": 1.0},
			{"small": 0.2, "open": 1.0, "loop": 1.5, "pit": 2.0, "divider": 1.5, "bank": 1.2, "curve": 1.0, "bobsled": 1.0, "bumpy": 1.0},
			{"small": 0.2, "open": 1.0, "loop": 2.0, "pit": 2.5, "divider": 1.5, "bank": 1.2, "curve": 1.0, "bobsled": 1.0, "bumpy": 1.0},
		][i],
		# Chance the hole ends in a cup room (the V, or round a pit) rather
		# than a cup at the end of a lane.
		"cup_room": [0.4, 0.45, 0.5, 0.5, 0.5][i],
		# Set pieces per hole, which kinds and how likely, and how many must be
		# jumps (gap, wall, drop).
		"features": [[0, 1], [1, 2], [2, 3], [2, 3], [3, 4]][i],
		# The last three (bumpy, lane_walls, hazard) are off unless a chapter's
		# generator profile turns them on.
		"feature_weights": [
			{"hill": 1.0, "bump": 1.0, "rock": 1.0, "bumpy": 1.0, "lane_walls": 0.8},
			{"hill": 2.0, "bump": 2.0, "rock": 1.5, "chicane": 1.0, "gap": 0.7, "bumpy": 2.0, "lane_walls": 1.5, "hazard": 0.8},
			{"hill": 2.0, "bump": 1.5, "rock": 1.0, "chicane": 1.5, "gap": 1.5, "wall": 1.0, "drop": 1.5, "bumpy": 2.0, "lane_walls": 1.5, "hazard": 1.2},
			{"hill": 1.5, "bump": 1.0, "rock": 0.5, "chicane": 1.5, "gap": 2.0, "wall": 2.0, "drop": 2.0, "bumpy": 1.5, "lane_walls": 1.5, "hazard": 1.5},
			{"hill": 1.0, "bump": 1.0, "rock": 0.5, "chicane": 1.5, "gap": 2.5, "wall": 2.0, "drop": 2.0, "bumpy": 1.5, "lane_walls": 1.5, "hazard": 1.5},
		][i],
		"jumps_min": [0, 0, 0, 1, 1][i],
		# Casey's own set pieces (the library's "Random: yes" ones): weight
		# among the features above, at most this many per hole, and the chance
		# a hole ends in one that holds a cup. GUESSes to tune with Casey.
		"piece_weight": [2.0, 2.5, 3.0, 3.0, 3.0][i],
		"pieces_max": [1, 1, 2, 2, 2][i],
		"cup_piece": [0.3, 0.3, 0.35, 0.35, 0.35][i],
		"branch_chance": [0.0, 0.05, 0.12, 0.2, 0.3][i],
		# Share of side rails on plain fairway that are left off (ball can fall).
		"open_share": [0.0, 0.0, 0.0, 0.3, 0.7][i],
		"turn_weight": [1.5, 2.0, 2.5, 3.0, 3.0][i],
		# Forks (Casey, 2026-12-15: less hallway): the route splits into two
		# lanes round a solid block and they meet again; one lane is the
		# risky one (a jump or rocks), the other safe. Walk weight and the
		# most per hole. Chance a room leaves through a side wall rather
		# than straight ahead.
		"fork_weight": [1.0, 3.0, 3.5, 3.5, 4.0][i],
		"forks_max": [1, 1, 1, 2, 2][i],
		# Share of holes that must have a fork (decided per seed).
		"fork_share": [0.15, 0.35, 0.4, 0.45, 0.5][i],
		"side_exit": [0.3, 0.4, 0.5, 0.5, 0.5][i],
	}


## Holes the planner needs more lay-up putts than this for are too long.
const MAX_PLANNED_SHOTS := 6
## Spots tried for a hole's enemies before it goes without (see generate_attempt).
const ENEMY_TRIES := 3
## Wind lanes tried on a hole (each costs a planner run) before it keeps what it has.
const WIND_TRIES := 4


## Par from the planner's shot count. The planner only plays straight putts
## that stop on a waypoint (no banks, no rail grinds), so it needs more putts
## than a good player: 1 -> par 2, 2-3 -> 3, 4 -> 4, 5-6 -> 5. Matches the
## hand-made holes (test hole 1 shot, par 2; Crypt Sampler 5 shots, par 4-5).
static func par_for(shots: int) -> int:
	return clampi(roundi(shots * 0.75) + 1, 2, 5)


# --- Generator profiles (Casey, 2026-12-13) ----------------------------------

## Chapters feel different through a generator profile (ChapterDef
## `generator`): multipliers and weights over the walk's choices. Every key
## is optional; a profile names only what it changes, the rest stays as
## here. This default is the generator as it was before profiles (the hole
## menu, plain runs, tests), so the new kinds below start at 0:
##   moves       how often the walk picks each step (multipliers)
##   turns       corner tiles: weights of corner, curve and the diagonal
##               bank (a bank shot off one 45 degree rail)
##   features    multipliers on params().feature_weights. New kinds:
##               bumpy (2-3 cells of mounds, dips, humps, rollers, camber,
##               crown), lane_walls (doorway, split lane, chicane, funnel
##               tiles), hazard (crumbled floor, half gap, side pit)
##   rooms       multipliers on params().room_weights. New kinds: bank (a
##               rail across the middle, door to door corner-wise: go round
##               or bank), curve (a curved wall island), bobsled (a 2x2 turn
##               round one curved, often banked, wall), bumpy (an open room
##               with mounds, dips and bowls)
##   bumps       which shaped tiles a bumpy stretch uses (weights)
##   room_decor  the small room's one feature: mound, pillar, dip, bowl
##   rooms_extra more rooms allowed per hole (added to the maximum)
##   cup_room, branches, open_edges   multipliers
##   cup_v       share of cup rooms that are the V (the rest the pit)
##   bobsled_bank  chance a bobsled wall is banked
##   pieces      set pieces: weight (multiplier), cup_weight, only (names:
##               just these), never (names), weights ({name: multiplier})
##   combat      focus (multiplier on combat-hole chance), enemies
##               (multiplier on a plain hole having enemies), sealed (share
##               of combat holes whose cup is sealed until every enemy is
##               down, the rest clear on knocking them all over), kinds
##               ({kind: multiplier on its chance})
##   theme       the look the holes are saved with ("" = dungeon, indoors;
##               "yule" = The Longest Night, under the open sky)
##   snow        share of holes that get fresh snow (HoleData.snow), laid as
##               landing pads past jumps, over a fork's safe lane, round the
##               cup and in bands across straights (see _Walk._lay_snow)
##   lanterns    chance of a lantern beside the route, and of a second
##               (YulePlacer.lanterns)
##   enemy_set   "" = the campaign's enemies by progress (combat_plan);
##               "yule" = only The Longest Night's four, by its own ramp
##               (yule_plan), no heal spots or Mead Horn, and no combat set
##               pieces (they bring the dungeon's enemies)
##   wind        share of holes that get wind lanes (WindField, chapter 2):
##               cross bands and tail or head lanes on plain straights, each
##               kept only if the hole still plays within par (WindPlacer)
##   wind_strength, wind_off_edge   multipliers on the lanes' push and on
##               the chance a cross lane beside an open edge blows off it
##   open_min    least share of side rails left off, whatever the
##               difficulty (open_edges only scales the difficulty's own
##               share, which is none below difficulty 4)
##   plans       the chapter's own kinds of hole, one idea each (HolePlans):
##               a run deals them out so its nine holes all differ. [] =
##               every hole is a free walk, as before
##   openings    how holes start: weights of HolePlans.OPENINGS. A free walk
##               knows only pocket and deck
##   deck        HolePlans.chamber options for the wide floor of a "deck"
##   roster      the chapter's enemies in place of the campaign's
##               (_enemy_kind): {kind: [joins at, weight]}, `joins at` 0 to
##               1 through the nine random holes. {} = the campaign's
## All numbers are GUESSes to tune with Casey. Profiles in files live in
## PROFILE_DIR (a chapter names one, or writes its own inline).
const PROFILE_DIR := "res://chapters/profiles"
const DEFAULT_PROFILE := {
	"name": "classic",
	"moves": {"straight": 1.0, "turn": 1.0, "ramp": 1.0, "room": 1.0, "feature": 1.0, "fork": 1.0},
	"turns": {"curve": 1.0, "corner": 1.0, "diagonal": 0.0},
	"features": {"bumpy": 0.0, "lane_walls": 0.0, "hazard": 0.0},
	"rooms": {"bank": 0.0, "curve": 0.0, "bobsled": 0.0, "bumpy": 0.0},
	"bumps": {"mound": 1.0, "dip": 1.0, "hump": 1.0, "rollers": 1.0, "camber": 0.6, "crown": 0.6, "hill_both": 0.4},
	"room_decor": {"mound": 1.0, "pillar": 1.0, "dip": 0.0, "bowl": 0.0},
	"rooms_extra": 0,
	"cup_room": 1.0,
	"cup_v": 0.6,
	"branches": 1.0,
	"open_edges": 1.0,
	"bobsled_bank": 0.6,
	"pieces": {"weight": 1.0, "cup_weight": 1.0, "only": [], "never": [], "weights": {}},
	"combat": {"focus": 1.0, "enemies": 1.0, "sealed": 0.5, "kinds": {}},
	"theme": "",
	"snow": 0.0,
	"lanterns": 0.0,
	"enemy_set": "",
	"wind": 0.0,
	"wind_strength": 1.0,
	"wind_off_edge": 1.0,
	"open_min": 0.0,
	"plans": [],
	"openings": {"pocket": 1.0, "room": 1.5, "deck": 1.5, "perch": 0.0},
	"deck": {},
	"roster": {},
}
## Co-op (Casey, 2026-12-13: a hole made for one golfer can be far too easy
## for two). Each golfer past the first adds this much: to the combat-hole
## chance (times), enemies on a combat hole, the chance of a second enemy on
## a plain hole, and campaign progress when picking enemy kinds (tougher
## ones sooner). Some co-op holes get an extra room and more two-way rooms
## (loop, divider) so the party can split up. GUESSes.
const COOP_FOCUS := 0.3
const COOP_FOCUS_ENEMIES := 1.0
const COOP_SECOND := 0.3
const COOP_KIND_PROGRESS := 0.1
const COOP_ROOM_CHANCE := 0.5
const MAX_ENEMIES := 7


## A full profile from `src`: a Dictionary (its keys over DEFAULT_PROFILE,
## one level deep), a profile name in PROFILE_DIR, or null / "" (default).
## Numbers are clamped (chapter files are data).
static func profile_from(src: Variant) -> Dictionary:
	var out: Dictionary = DEFAULT_PROFILE.duplicate(true)
	if src is String:
		if src == "" or src == "classic":
			return out
		var path: String = PROFILE_DIR + "/" + String(src).get_file().get_basename() + ".json"
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null
		if not (parsed is Dictionary):
			push_warning("Generator profile '%s' not found; using the default" % src)
			return out
		src = parsed
		if not (src as Dictionary).has("name"):
			(src as Dictionary)["name"] = path.get_file().get_basename()
	if not (src is Dictionary):
		return out
	for k in src:
		if not out.has(k):
			continue
		var v: Variant = src[k]
		if k in ["plans", "roster", "deck"]:
			if typeof(v) == typeof(out[k]):
				out[k] = v.duplicate(true)
			continue
		if out[k] is Dictionary and v is Dictionary:
			for kk in v:
				var base: Variant = (out[k] as Dictionary).get(kk, 0.0)
				(out[k] as Dictionary)[kk] = _clean(v[kk], base)
		elif not (out[k] is Dictionary):
			out[k] = _clean(v, out[k])
	return out


## `prof` with a plan's own changes over it, one level deep like profile_from.
static func profile_with(prof: Dictionary, over: Dictionary) -> Dictionary:
	var out := prof.duplicate(true)
	for k in over:
		if k == "plans" or not out.has(k):
			continue
		if out[k] is Dictionary and over[k] is Dictionary and not k in ["roster", "deck"]:
			for kk in over[k]:
				(out[k] as Dictionary)[kk] = _clean(over[k][kk], (out[k] as Dictionary).get(kk, 0.0))
		elif k in ["roster", "deck"]:
			out[k] = over[k].duplicate(true)
		else:
			out[k] = _clean(over[k], out[k])
	return out


static func _clean(v: Variant, like: Variant) -> Variant:
	if like is Array:
		return (v as Array).map(func(x): return String(x)) if v is Array else []
	if like is Dictionary:
		var d := {}
		if v is Dictionary:
			for k in v:
				if v[k] is float or v[k] is int:
					d[String(k)] = clampf(float(v[k]), 0.0, 20.0)
		return d
	if like is String:
		return String(v)
	if v is float or v is int:
		return clampf(float(v), 0.0, 20.0) if like is float else clampi(int(v), 0, 3)
	return like


## Rotation that turns a tile's north edge to face `d`.
static func r_for(d: String) -> int:
	return {"n": 0, "w": 90, "s": 180, "e": 270}[d]


## Rotation of `id` whose open edges are exactly `open` (or include it, for
## junctions). -1 if none.
static func r_for_open(id: String, open: Array) -> int:
	var def := TileCatalog.get_def(id)
	for r in [0, 90, 180, 270]:
		var got := []
		for s in def.sockets:
			if s.type == "open":
				got.append(TileCatalog.rotate_dir(s.d, r))
		var ok := got.size() == open.size()
		for d in open:
			ok = ok and d in got
		if ok:
			return r
	return -1


## A new hole, rule-checked (not yet physics-checked). Tries sub-seeds of
## `seed` until one passes; null if none of `attempts` does. `progress` is how
## far into the campaign the player is (0 = first hole, 1 = the end), which
## decides the enemies (see combat_plan); below 0 it follows the difficulty.
## `pool`: set pieces to use instead of the library's (prepare_piece
## results); `force`: lay one of them in every hole (the workshop's Try).
## `opts`: {profile (see profile_from; a chapter's), players (golfers in
## the party, 1 = solo), plan (one of the profile's plans, HolePlans.deal;
## none = a free walk), t (how far through the random holes, 0 to 1, for the
## roster)}.
static func generate(difficulty: int, seed: int, attempts := DEFAULT_ATTEMPTS, progress := -1.0, pool: Variant = null, force := false, opts := {}) -> HoleData:
	var prof := profile_from(opts.get("profile", null))
	var plan: Dictionary = opts.get("plan", {})
	if not plan.is_empty():
		prof = profile_with(prof, plan.get("profile", {}))
	var o2 := {"profile": prof, "players": int(opts.get("players", 1)), "ready": true, "plan": plan, "t": float(opts.get("t", -1.0))}
	if not plan.is_empty():
		attempts = mini(attempts, HolePlans.ATTEMPTS)
	for a in attempts:
		if a == HolePlans.OPENING_TRIES and String(plan.get("opening", "pocket")) != "pocket":
			o2["plan"] = plan.duplicate()
			o2.plan["opening"] = "pocket"
		var h := generate_attempt(difficulty, seed, a, progress, pool, force, o2)
		if h:
			return h
	return null


## Attempts that must lay a fork (in a seed that rolled one) before it is
## allowed to make a hole without.
const FORK_TRIES := 80
## Attempts a free walk that rolled a wide start keeps to it.
const DECK_TRIES := 60


## A well spread number in [0, 1) from an int (splitmix64 finaliser).
static func _unit_mix(v: int) -> float:
	var x := v + 0x1E3779B97F4A7C15
	x = (x ^ (x >> 30)) * 0x3F58476D1CE4E5B9
	x = (x ^ (x >> 27)) * 0x14D049BB133111EB
	x = x ^ (x >> 31)
	return float(posmod(x, 1000003)) / 1000003.0


## One try. Null when the walk boxes itself in or the checks fail.
static func generate_attempt(difficulty: int, seed: int, attempt := 0, progress := -1.0, pool: Variant = null, force := false, opts := {}) -> HoleData:
	if progress < 0.0:
		progress = (clampi(difficulty, MIN_DIFFICULTY, MAX_DIFFICULTY) - MIN_DIFFICULTY) / float(MAX_DIFFICULTY - MIN_DIFFICULTY)
	var prof: Dictionary = opts.profile if opts.get("ready", false) else profile_from(opts.get("profile", null))
	var players := maxi(1, int(opts.get("players", 1)))
	var g := _Walk.new(difficulty, hash([seed, attempt]), pool, progress, force, prof, players)
	var idea: Dictionary = opts.get("plan", {})
	g.plan = idea
	if not idea.is_empty():
		# A plan is one idea of its own size: a little more room in par, and
		# short ones are fine.
		g.p.par = idea.get("par", [2, mini(5, int(g.p.par[1]) + 1)])
	# Whether this hole has a fork is decided once per seed, not per attempt:
	# fork holes fail more attempts (they run longer), so left to chance per
	# attempt they would hardly ever win.
	var roll := _unit_mix(seed + 0x2545F491)   # hash() of nearby seeds was badly spread
	# Give up on the fork after FORK_TRIES attempts rather than return no hole.
	# Not at difficulty 1: a fork never fits its par of 2 or 3 (0 of 30 seeds,
	# 2026-12-20), so every seed that rolled one burned all FORK_TRIES
	# attempts first, 5 to 10 s for one hole in about one seed in six.
	g.need_fork = roll < g.p.fork_share * float(prof.moves.get("fork", 1.0)) and not force and attempt < FORK_TRIES \
			and difficulty > MIN_DIFFICULTY and idea.is_empty()
	if idea.is_empty() and not force and attempt < DECK_TRIES:
		var op: Dictionary = prof.openings
		var wide := float(op.get("deck", 0.0))
		g.wide_start = _unit_mix(seed + 0x5DEECE66) * (wide + float(op.get("pocket", 0.0))) < wide
	if not g.run():
		return null
	if g.need_fork and g.forks == 0:
		return null
	if force and g.placed_pieces.is_empty():
		return null
	var h := g.to_hole()
	var report := HoleValidator.check(h)
	if not report.ok:
		return null
	var planner := HolePlanner.new(h)
	if String(g.tiles[0].t) != "tee":
		# A tee out on a room's floor: nothing the room holds may crowd it.
		var at := Vector2(h.tee.x, h.tee.z)
		if planner.clearance(at) < 0.35 or planner.on_belt(at, 0.3):
			return null
	var shots := planner.tee_shots()
	var p: Dictionary = g.p
	var par := par_for(shots)
	# Fresh snow slows the ball, and on a short hole that alone can push par
	# past the difficulty's range (difficulty 1: 40 attempts a hole instead
	# of 20). Thin the snow before giving the hole up: half the patches,
	# then only the smallest. A snow hole always keeps one.
	while shots >= 1 and (shots > MAX_PLANNED_SHOTS or par > p.par[1]) and h.snow.size() > 1 and g.snow_rects.is_empty():
		var by_size: Array = h.snow.duplicate()
		by_size.sort_custom(func(x, y): return int(x.w) * int(x.d) < int(y.w) * int(y.d))
		h.snow.assign(by_size.slice(0, by_size.size() / 2))
		h.refresh()
		planner = HolePlanner.new(h)
		shots = planner.tee_shots()
		par = par_for(shots)
	if shots < 1 or shots > MAX_PLANNED_SHOTS or par < p.par[0] or par > p.par[1]:
		return null
	# Wind lanes (chapter 2): each stays only if the planner, which aims off
	# for the wind, still plays the hole within the difficulty's par.
	var winds := 0
	if float(prof.get("wind", 0.0)) > 0.0:
		var wrng := RandomNumberGenerator.new()
		wrng.seed = hash([seed, attempt, "wind"])
		if wrng.randf() < float(prof.wind):
			var wplan := WindPlacer.lanes(h, g.wind_spots(), wrng, difficulty, prof)
			if not g.wind_extra.is_empty():
				# A plan's own wind (across a whole room) goes first.
				wplan.lanes = g.wind_extra + wplan.lanes
				wplan.want = maxi(int(wplan.want), g.wind_extra.size())
			var tries := 0
			for o: Dictionary in wplan.lanes:
				if winds >= int(wplan.want) or tries >= WIND_TRIES:
					break
				tries += 1
				h.objects.append(o)
				var blown := HolePlanner.new(h)
				var after := blown.tee_shots()
				if after < 1 or after > MAX_PLANNED_SHOTS or par_for(after) < p.par[0] or par_for(after) > p.par[1]:
					h.objects.pop_back()
					continue
				planner = blown
				shots = after
				par = par_for(after)
				winds += 1
	h.par = par
	h.id = "gen-%08x-%d" % [seed & 0xffffffff, attempt]
	h.hole_name = "Random hole (difficulty %d)" % clampi(difficulty, MIN_DIFFICULTY, MAX_DIFFICULTY)
	h.author = "Generator"
	var crng := RandomNumberGenerator.new()
	crng.seed = hash([seed, attempt, "combat"])
	var yule := String(prof.get("enemy_set", "")) == "yule"
	var plan := yule_plan(progress, crng, prof.combat, players) if yule else combat_plan(progress, crng, prof.combat, players)
	var t := float(opts.get("t", -1.0))
	if t < 0.0:
		t = progress
	var roster: Dictionary = prof.get("roster", {})
	if not roster.is_empty():
		plan.kinds = plan.kinds.map(func(k): return k if k in [CombatRules.DOOR_SLAMMER, CombatRules.PRESENT_LAD] else roster_kind(roster, t, crng))
	var guards: Array = idea.get("guards", [])
	if guards.size() == 2:
		# A hole about its guards: this many of them, whatever the progress.
		var n := roundi(lerpf(float(guards[0]), float(guards[1]), clampf(t + crng.randf_range(-0.2, 0.2), 0.0, 1.0)))
		n = mini(MAX_ENEMIES, n + roundi(COOP_FOCUS_ENEMIES * (players - 1)))
		var own: Array = plan.kinds.filter(func(k): return k in [CombatRules.DOOR_SLAMMER, CombatRules.PRESENT_LAD])
		for i in n:
			own.append(roster_kind(roster, t, crng) if not roster.is_empty() else _enemy_kind(progress, crng, true, prof.combat.get("kinds", {})))
		plan.kinds = own
		plan.focus = n >= 2
	# The Door-Slammer and the Lad in the presents are placed by their own
	# rules, after the cutouts (YulePlacer).
	var special: Array = plan.kinds.filter(func(k): return k in [CombatRules.DOOR_SLAMMER, CombatRules.PRESENT_LAD])
	plan.kinds = plan.kinds.filter(func(k): return not (k in special))
	# Enemies a combat set piece brought count towards the hole's share.
	var brought := h.objects.filter(func(o): return o.type in HoleBuilder.ENEMY_TYPES).size()
	if brought > 0:
		plan.kinds = plan.kinds.slice(0, maxi(0, plan.kinds.size() - brought))
	var placed: Array[Dictionary] = []
	var with := shots
	var lads := 0
	var doors := 0
	var stood: Array = []   # hole metres (x, z) of what stands on the hole so far
	if special.has(CombatRules.DOOR_SLAMMER):
		# The door first: it needs a plain lane, the cutouts stand anywhere.
		special.erase(CombatRules.DOOR_SLAMMER)
		var mark := h.objects.size()
		var drng := RandomNumberGenerator.new()
		drng.seed = crng.randi()
		var objs: Array[Dictionary] = YulePlacer.door(h, drng)
		for o in objs:
			h.add_object(o.type, o.x, o.y, o.z, o.r, o.params)
		if not objs.is_empty():
			var behind := HolePlanner.new(h)
			var after := behind.tee_shots()
			if after < 1 or after > MAX_PLANNED_SHOTS or par_for(after) > p.par[1]:
				h.objects.resize(mark)
			else:
				planner = behind
				shots = after
				with = after
				lads += 1
				doors += 1
				for o in objs:
					stood.append(YulePlacer.at(o))
	# The cutouts are boards the planner goes round: par again with them. A
	# spot that blocks the line can push par past the difficulty's range (a
	# par 4 difficulty 1 hole, about 1 seed in 30), so try other spots and
	# leave the enemies out if none keeps par in range.
	var base := h.objects.size()
	for try_ in ENEMY_TRIES:
		if guards.size() == 2 and try_ < ENEMY_TRIES - 1:
			var grng := RandomNumberGenerator.new()
			grng.seed = crng.randi()
			placed = HolePlans.place_guards(g, h, plan.kinds, planner, grng)
		else:
			placed = CombatRules.place_enemies(h, crng.randi(), plan.kinds, planner)
		if placed.is_empty():
			break
		for e in placed:
			h.objects.append(CombatRules.enemy_object(e))
		with = HolePlanner.new(h).tee_shots()
		if with >= 1 and with <= MAX_PLANNED_SHOTS and par_for(with) <= p.par[1]:
			break
		h.objects.resize(base)   # only the ones just placed: a set piece's own stay
		placed.clear()
	if not placed.is_empty():
		shots = with
	# The Longest Night's two Lads: each stays only if the hole still plays
	# within par with him on it.
	for e in placed:
		stood.append(Vector2(e.pos.x, e.pos.z))
	for kind in special:
		var mark := h.objects.size()
		var srng := RandomNumberGenerator.new()
		srng.seed = crng.randi()
		var objs: Array[Dictionary] = YulePlacer.presents(h, srng, planner, stood)   # walls and floor only: any planner of this hole
		if objs.is_empty():
			continue
		for o in objs:
			h.add_object(o.type, o.x, o.y, o.z, o.r, o.params)
		var after := HolePlanner.new(h).tee_shots()
		if after < 1 or after > MAX_PLANNED_SHOTS or par_for(after) > p.par[1]:
			h.objects.resize(mark)
			continue
		shots = after
		lads += 1
		for o in objs:
			stood.append(YulePlacer.at(o))
	var enemy_count := placed.size() + lads
	if enemy_count > 0:
		h.par = par_for(shots)
		# The planner putts through the open doorway; a golfer has to knock
		# the Lad over first (or eat the slam), which is about a stroke.
		h.par = mini(5, h.par + doors)
		if plan.focus:
			# A combat hole (Casey, 2026-12-13): either the cup is sealed
			# until every enemy is down (then hole out), or knocking every
			# enemy over clears it. The planner never knocks enemies, so a
			# sealed hole's par gets a stroke for every two of them.
			if crng.randf() < float(prof.combat.get("sealed", 0.5)):
				h.clear = "sealed"
				h.par = mini(5, h.par + enemy_count / 2)
			else:
				h.clear = "either"
	# Healing: a green heal spot on some holes with enemies, a rare Mead Horn
	# off the ideal line (never the Brazier: handcrafted holes only, Casey).
	var extras: Array[String] = []
	if plan.heal and enemy_count > 0:
		extras.append("heal_spot")
	if plan.mead:
		extras.append(CombatRules.MEAD)
	var put := CombatRules.place_extras(h, crng.randi(), extras, placed, planner)
	for e in put:
		var o := CombatRules.enemy_object(e)
		if e.kind == "heal_spot":
			o.params["charges"] = float(CombatRules.HEAL_CHARGES)   # JSON reads numbers back as floats
		h.objects.append(o)
	# Lanterns (The Longest Night's only healing): beside the route, lit by
	# a ball rolling past. Not an obstacle, so par is untouched.
	var lamps := 0
	var lamp_chance := float(prof.get("lanterns", 0.0))
	if lamp_chance > 0.0:
		var want := (1 if crng.randf() < lamp_chance else 0) + (1 if crng.randf() < lamp_chance * 0.5 else 0)
		var lrng := RandomNumberGenerator.new()
		lrng.seed = crng.randi()
		for o in YulePlacer.lanterns(h, lrng, planner, want, stood):
			h.add_object(o.type, o.x, o.y, o.z, o.r, o.params)
			lamps += 1
	h.set_meta("generator", {"seed": seed, "attempt": attempt, "difficulty": difficulty,
			"planned_shots": shots, "ramps": g.ramps, "rooms": g.rooms, "features": g.features,
			"branches": g.branches, "length": g.length, "progress": progress,
			"pieces": g.placed_pieces.map(func(pp): return pp.name),
			"enemies": enemy_count, "combat_focus": plan.focus and enemy_count > 0,
			"profile": prof.get("name", ""), "plan": idea.get("name", ""), "players": players, "clear": h.clear,
			"extras": put.map(func(e): return e.kind), "lanterns": lamps, "snow": h.snow.size(), "wind": winds})
	return h


# --- Casey's set pieces in the random pool -----------------------------------

## Set pieces from the library (SetPiece.list_all) marked "Random: yes" are
## laid into random holes like the built-in features (Casey, 2026-12-03: build
## set pieces in the workshop and feed them to the generator). A piece joins
## the walk through the open sides of its tiles that face out of it (its
## "ports"): the walk comes in through one and carries on out of another, at
## the right height, turned to fit. Pieces with a cup (a cup tile, room cup
## or cup object) and at least one port can end a hole instead. Pieces with
## the tee, or with no way in and out, are left out (piece_check says why).
## Every hole is still checked by the validator, the planner and in the menu
## the physics bot, so a piece the planner cannot get through never shows up.
##
## The pool is read once and kept; the workshop calls reload_pieces() when a
## piece is saved, deleted or switched. Tests set `pool_override`.
static var pool_override: Variant = null
## The theme random holes are made for: pieces from the neutral folder and
## this theme's folder go in (only "dungeon" exists so far).
static var theme := "dungeon"
## Combat set pieces wait until this far into the campaign (like the
## generator's own combat-focused holes).
const COMBAT_PIECE_FROM := 0.15
## How likely each size of piece is per difficulty (small ones early, big
## ones late). GUESSes to tune with Casey.
const SIZE_WEIGHTS := {
	"small": [1.5, 1.2, 1.0, 0.8, 0.7],
	"medium": [1.0, 1.0, 1.0, 1.0, 1.0],
	"large": [0.3, 0.6, 1.0, 1.2, 1.4],
}
## Pieces of a kind (with or without a cup) before they get their full
## weight; fewer show up proportionally less often.
const POOL_FULL := 4
static var _pool: Array = []
static var _pool_loaded := false
static var _pool_mutex := Mutex.new()


static func piece_pool() -> Array:
	_pool_mutex.lock()
	if not _pool_loaded:
		var src: Array = []
		if pool_override != null:
			src = pool_override
		elif OS.get_environment("GOLF_TEST_NO_LIBRARY") != "1":   # test runs leave the library out
			src = SetPiece.list_all().filter(func(sp): return sp.random_ok)
		_pool = []
		for sp in src:
			var prep := prepare_piece(sp)
			if not prep.is_empty():
				_pool.append(prep)
		_pool_loaded = true
	var out := _pool
	_pool_mutex.unlock()
	return out


## A chapter's signature piece by its name, ready for the walk ({} if there is
## none); `mirror` gives its mirror image. Entered by its first lane tile only.
static var _signature := {}
static func signature_piece(name: String, mirror := false) -> Dictionary:
	var key := name + ("/m" if mirror else "")
	_pool_mutex.lock()
	if not _signature.has(key):
		var sp := SetPiece.load_file("%s/%s.json" % [HolePlans.PIECE_DIR, SetPiece._slug(name)])
		var prep := prepare_piece(sp, mirror)
		if not prep.is_empty():
			prep["one_way"] = true
		_signature[key] = prep
	var out: Dictionary = _signature[key]
	_pool_mutex.unlock()
	return out


static func reload_pieces() -> void:
	_pool_mutex.lock()
	_pool_loaded = false
	_pool_mutex.unlock()


## Pin the pool to these pieces (null = the library again).
static func set_pool(pieces: Variant) -> void:
	pool_override = pieces
	reload_pieces()


## A set piece ready for the walk: per turn (0-3) its clip, the cells it
## covers, its tiles' cells and its ports. {} if the walk cannot use it.
static func prepare_piece(sp: SetPiece, mirror := false) -> Dictionary:
	if sp == null or sp.is_empty():
		return {}
	var base := sp.to_clip()
	if base.tiles.is_empty():
		return {}
	if mirror:
		base = HoleEdit.mirror_clip(base)
	var has_cup := false
	for t in base.tiles:
		var feat: String = TileCatalog.get_def(t.t).get("feature", "")
		if feat == "tee":
			return {}
		has_cup = has_cup or feat == "cup"
	for item in base.objects:
		has_cup = has_cup or item.o.type == "cup"
	var rots := []
	for k in 4:
		var clip := HoleEdit.rotate_clip(base, k)
		var tile_cells := {}
		var cells := {}
		for t in clip.tiles:
			for c in HoleEdit.footprint(t.t, t.x, t.z, t.r):
				tile_cells[c] = true
				cells[c] = true
		for q in clip.squares:
			cells[Sculpt.cell_of_fine(Vector2i(q.x, q.z))] = true
		var closed := {}
		for e in clip.edges:
			closed["%d,%d,%s" % [e.x, e.z, e.d]] = true   # rails and open drops: not a way in
		var ports := []
		for t in clip.tiles:
			var def := TileCatalog.get_def(t.t)
			for so in def.sockets:
				if so.type != "open":
					continue
				var c := Vector2i(t.x, t.z) + TileCatalog.rotate_cell(so.cell, t.r)
				var d := TileCatalog.rotate_dir(so.d, t.r)
				if cells.has(c + TileCatalog.DIR_VEC[d]) or closed.has("%d,%d,%s" % [c.x, c.y, d]):
					continue
				ports.append({"cell": c, "d": d, "level": int(t.y) + int(so.h)})
		var lo := 1 << 20
		var hi := -(1 << 20)
		for t in clip.tiles:
			lo = mini(lo, int(t.y))
			hi = maxi(hi, int(t.y) + int(TileCatalog.get_def(t.t).get("rise", 0)))
		var rest: Dictionary = clip.duplicate(true)
		rest.tiles = []
		rots.append({"clip": clip, "rest": rest, "cells": cells.keys(), "tile_cells": tile_cells, "ports": ports, "lo": lo, "hi": hi})
	var need := 1 if has_cup else 2
	if (rots[0].ports as Array).size() < need:
		return {}
	return {"name": sp.name, "cup": has_cup, "rots": rots, "difficulty": sp.difficulty,
			"combat": sp.combat, "theme": sp.theme, "size": sp.size_class()}


## Lay a piece into `count` random holes across its difficulty range (the
## workshop's Try in generator). [{hole: HoleData or null, difficulty}].
## Runs off the main thread fine.
static func try_piece(sp: SetPiece, count := 3, seed := 0) -> Array:
	var out := []
	var prep := prepare_piece(sp)
	for i in count:
		var d := sp.difficulty.x
		if count > 1:
			d = roundi(lerpf(sp.difficulty.x, sp.difficulty.y, i / float(count - 1)))
		var h: HoleData = null
		if not prep.is_empty():
			h = generate(d, hash([seed, sp.name, i]), 150, -1.0, [prep], true)
		out.append({"hole": h, "difficulty": d})
	return out


## Why the generator cannot use a piece ("" = it can): checked by laying it
## between a tee lane and a cup lane and asking the planner to get through.
static func piece_check(sp: SetPiece) -> String:
	if sp == null or sp.is_empty():
		return "Empty piece."
	for t in sp.hole.tiles:
		if TileCatalog.get_def(t.t).get("feature", "") == "tee":
			return "A piece can't hold the tee."
	var prep := prepare_piece(sp)
	if prep.is_empty():
		return "Needs two open tile sides facing out (a way in and out)." if not sp.hole.tiles.is_empty() else "Needs at least one tile."
	# Try every turn and pair of ports on a fresh walk until one plans.
	for seed in 8:
		var g := _Walk.new(3, hash(["piece_check", sp.name, seed]), [prep])
		var h := g.piece_test_hole()
		if h == null:
			continue
		var report := HoleValidator.check(h)
		if report.ok and HolePlanner.new(h).tee_shots() > 0:
			return ""
	return "The planner can't find a way through it (too tight or blocked?)."


## How many enemies a random hole gets and which (Casey, 2026-12-01: the
## generator decides per hole, by how far into the campaign the player is;
## some holes have an enemy, some are built around combat). Early on most
## holes have none and the rest a single slime; later most have one or two,
## rune casters join from about a third of the way in, and some holes are
## combat holes with 3-5 enemies that can also be cleared by knocking every
## enemy over. Phase 2 variety (Casey, 2026-12-01): shield walls from about
## 15% in, patrollers from 30%, troll bowlers from half way; some holes with
## enemies get a green heal spot, and a few holes a Mead Horn. All the
## chances are GUESSes to tune with Casey.
## Returns {kinds: [enemy kinds], focus: bool, heal: bool, mead: bool}.
## `prof` is a generator profile's "combat" part; `players` the party size
## (co-op holes get more and tougher enemies, see COOP_*).
static func combat_plan(progress: float, rng: RandomNumberGenerator, prof := {}, players := 1) -> Dictionary:
	progress = clampf(progress, 0.0, 1.0)
	var extra := maxi(0, players - 1)
	var focus_chance := 0.0 if progress < 0.2 else 0.08 + 0.25 * progress
	focus_chance = minf(0.9, focus_chance * float(prof.get("focus", 1.0)) * (1.0 + COOP_FOCUS * extra))
	var kind_progress := clampf(progress + COOP_KIND_PROGRESS * extra, 0.0, 1.0)
	var kind_mult: Dictionary = prof.get("kinds", {})
	var kinds: Array[String] = []
	var focus := false
	if rng.randf() < focus_chance:
		focus = true
		var n := 3 + (1 if progress > 0.6 else 0) + rng.randi_range(0, 1)
		n = mini(MAX_ENEMIES, n + roundi(COOP_FOCUS_ENEMIES * extra))
		for i in n:
			kinds.append(_enemy_kind(kind_progress, rng, true, kind_mult))
	elif rng.randf() >= 1.0 - minf(0.95, (0.35 + 0.55 * progress) * float(prof.get("enemies", 1.0))):
		var count := 1 + (1 if rng.randf() < progress * 0.7 + COOP_SECOND * extra else 0)
		if extra >= 2 and rng.randf() < 0.5:
			count += 1
		for i in count:
			kinds.append(_enemy_kind(kind_progress, rng, false, kind_mult))
	var heal := not kinds.is_empty() and rng.randf() < (0.35 if focus else 0.08 + 0.12 * progress)
	var mead := rng.randf() < 0.04 + 0.08 * progress
	return {"kinds": kinds, "focus": focus, "heal": heal, "mead": mead}


## The Longest Night's enemies for a random hole (Casey's design doc, "How
## the pressure ramps"), by how far through the nine the hole is (`progress`
## 0 to 1): the first three holes have a snowman or two at most; the middle
## three add nutcrackers, a Lad in the presents and the first combat holes;
## the last three mix up to four with a Door-Slammer. Only these four kinds,
## and no healing but lanterns. The same result shape as combat_plan. GUESSes.
static func yule_plan(progress: float, rng: RandomNumberGenerator, prof := {}, players := 1) -> Dictionary:
	var t := clampf(progress, 0.0, 1.0)
	var extra := maxi(0, players - 1)
	var kinds: Array[String] = []
	var focus := false
	var focus_mult := float(prof.get("focus", 1.0)) * (1.0 + COOP_FOCUS * extra)
	if t < 0.3:
		if rng.randf() < 0.4 + t * 2.0:
			kinds.append(CombatRules.SNOWMAN)
			if rng.randf() < 0.25 + t:
				kinds.append(CombatRules.SNOWMAN)
	else:
		var late := t >= 0.7
		focus = rng.randf() < minf(0.9, (0.65 if late else 0.45) * focus_mult)
		var n := rng.randi_range(2, 4 if late else 3) if focus else rng.randi_range(1, 3 if late else 2)
		if focus:
			n = mini(MAX_ENEMIES, n + roundi(COOP_FOCUS_ENEMIES * extra))
		elif extra > 0 and rng.randf() < COOP_SECOND * extra:
			n += 1
		if late and rng.randf() < 0.7:
			kinds.append(CombatRules.DOOR_SLAMMER)
		if rng.randf() < (0.35 if late else 0.45) and kinds.size() < n:
			kinds.append(CombatRules.PRESENT_LAD)
		var nut := 0.45 if late else 0.35
		while kinds.size() < n:
			kinds.append(CombatRules.NUTCRACKER if rng.randf() < nut else CombatRules.SNOWMAN)
	return {"kinds": kinds, "focus": focus, "heal": false, "mead": false}


## One enemy kind for a hole at campaign `progress`: each later kind has a
## chance that grows from the point it joins; the slime is the default.
static func _enemy_kind(progress: float, rng: RandomNumberGenerator, focus: bool, mult := {}) -> String:
	var caster := clampf((progress - 0.3) * 0.8, 0.0, 0.45)
	if focus:
		caster = maxf(caster, 0.25)
	var later := [[CombatRules.BOWLER, clampf((progress - 0.5) * 0.4, 0.0, 0.15)],
			[CombatRules.PATROLLER, clampf((progress - 0.3) * 0.4, 0.0, 0.2)],
			[CombatRules.SHIELD, clampf((progress - 0.15) * 0.3, 0.0, 0.22)],
			[CombatRules.CASTER, caster]]
	for k in later:
		if rng.randf() < float(k[1]) * float(mult.get(k[0], 1.0)):
			return k[0]
	return CombatRules.SLIME


## One enemy kind from a chapter's own roster ({kind: [joins at, weight]}) at
## `t` through its random holes. A kind that has only just joined is likelier,
## so each is met soon after it appears.
static func roster_kind(roster: Dictionary, t: float, rng: RandomNumberGenerator) -> String:
	var live := {}
	var total := 0.0
	for k in roster:
		var e: Array = roster[k]
		if t >= float(e[0]) - 0.001:
			live[k] = maxf(0.0, float(e[1])) * (1.6 if float(e[0]) > 0.0 and t - float(e[0]) < 0.2 else 1.0)
			total += live[k]
	var x := rng.randf() * total
	for k in live:
		x -= live[k]
		if x <= 0.0:
			return String(k)
	return CombatRules.SLIME


## The random walk and decoration for one attempt.
class _Walk:
	var p: Dictionary
	var rng := RandomNumberGenerator.new()
	var tiles: Array[Dictionary] = []
	var objects: Array[Dictionary] = []
	var open_edges: Array[Dictionary] = []
	var used := {}        # Vector2i -> tile index
	var level_of := {}    # Vector2i -> floor level (flat cells only)
	## Plain straights on the fairway: {cell, heading, tile}
	var straights: Array[Dictionary] = []
	var room_cells: Array[Vector2i] = []
	var small_rooms: Array = []   # 2x2 rooms (each an Array of 4 cells) for _room_decor
	var rock_cells: Array[Vector2i] = []   # may lose a rail on hard holes too
	var no_decor := {}    # cells kept clear of objects (tee, cup, before the cup, used ones)
	var reserved := {}    # cells that always keep their rails
	var void_cells := {}  # the solid block inside a fork: never built on
	var _jump_end := Vector2i(1 << 20, 0)   # last cell of the latest gap or wall jump
	var need_fork := false
	var forks := 0
	var ramps := 0
	var rooms := 0
	var branches := 0
	## Set pieces placed, in order ("hill", "gap", ...).
	var features: Array[String] = []
	var length := 0
	var lo := Vector2i.ZERO
	var hi := Vector2i.ZERO
	var difficulty := 1
	## Casey's set pieces this walk may use (HoleGenerator.piece_pool) and
	## the ones laid: {rest (the clip without its tiles), at, dy, name}.
	var pool: Array = []
	var placed_pieces: Array[Dictionary] = []
	## Where a snow profile lays snow (see _lay_snow): {k: "landing" |
	## "landing_wall" | "lane" | "cup_room" | "cup_end", cell or cells, h}.
	var snow_hints: Array[Dictionary] = []

	## A chapter's hole plan (HolePlans; {} = a free walk) and what its steps
	## leave for later: level cells of its rooms (guards stand there), rails
	## to leave off if the route did not go on that way, wind lanes across
	## rooms, snow of its own (hole metres), hidden currents, the cup's cell.
	var plan := {}
	var guard_cells: Array[Vector2i] = []
	var maybe_open: Array[Dictionary] = []
	var wind_extra: Array = []
	var snow_rects: Array[Rect2] = []
	var currents: Array[Dictionary] = []
	var cup_cell := Vector2i.ZERO

	var wide_start := false   # a free walk that starts on a deck (HolePlans.deck)
	var force := false   # the workshop's Try: a piece in every hole
	## The chapter's generator profile (HoleGenerator.profile_from) and the
	## party size.
	var prof: Dictionary
	var players := 1

	func _init(d: int, s: int, pool_in: Variant = null, progress := 0.5, force_in := false, prof_in: Variant = null, players_in := 1) -> void:
		difficulty = clampi(d, MIN_DIFFICULTY, MAX_DIFFICULTY)
		p = HoleGenerator.params(difficulty)
		rng.seed = s
		force = force_in
		prof = prof_in if prof_in is Dictionary and (prof_in as Dictionary).has("moves") else HoleGenerator.profile_from(prof_in)
		players = maxi(1, players_in)
		_apply_profile()
		if pool_in != null:
			pool = pool_in   # given pieces (tests, piece_check, Try) skip the tag filter
		else:
			# Library pieces by their tags: difficulty range, theme folder, and
			# combat pieces only once enemies are about.
			pool = HoleGenerator.piece_pool().filter(func(pc):
				var dr: Vector2i = pc.get("difficulty", Vector2i(1, 5))
				return difficulty >= dr.x and difficulty <= dr.y 						and pc.get("theme", "dungeon") in ["neutral", HoleGenerator.theme] 						and (not pc.get("combat", false) or (progress >= HoleGenerator.COMBAT_PIECE_FROM and String(prof.get("enemy_set", "")) == "")))
		var pc_prof: Dictionary = prof.pieces
		if not (pc_prof.only as Array).is_empty():
			pool = pool.filter(func(pc): return pc.name in pc_prof.only)
		if not (pc_prof.never as Array).is_empty():
			pool = pool.filter(func(pc): return not pc.name in pc_prof.never)
		if force:
			p.pieces_max = maxi(1, p.pieces_max)

	## The profile's multipliers over this difficulty's knobs. Zero weights are
	## dropped, so the default profile picks exactly as before profiles.
	func _apply_profile() -> void:
		p.feature_weights = _scaled(p.feature_weights, prof.features)
		p.room_weights = _scaled(p.room_weights, prof.rooms)
		p.cup_room = clampf(p.cup_room * float(prof.cup_room), 0.0, 1.0)
		p.branch_chance = clampf(p.branch_chance * float(prof.branches), 0.0, 1.0)
		p.open_share = clampf(maxf(p.open_share * float(prof.open_edges), float(prof.get("open_min", 0.0))), 0.0, 0.9)
		p.piece_weight *= float(prof.pieces.get("weight", 1.0))
		p.cup_piece = clampf(p.cup_piece * float(prof.pieces.get("cup_weight", 1.0)), 0.0, 1.0)
		p.rooms = [p.rooms[0], p.rooms[1] + int(prof.rooms_extra)]
		if players > 1 and rng.randf() < HoleGenerator.COOP_ROOM_CHANCE:
			# A co-op hole with room to split up: one more room, more two-way ones.
			p.rooms = [p.rooms[0] + 1, p.rooms[1] + 1]
			for k in ["loop", "divider"]:
				if p.room_weights.has(k):
					p.room_weights[k] *= 1.5

	static func _scaled(w: Dictionary, mult: Dictionary) -> Dictionary:
		var out := {}
		for k in w:
			var v: float = float(w[k]) * float(mult.get(k, 1.0))
			if v > 0.0:
				out[k] = v
		return out

	## A weighted pick from `w` with zero weights left out ("" if none).
	func _pick_weighted(w: Dictionary) -> String:
		var live := {}
		for k in w:
			if float(w[k]) > 0.0:
				live[k] = float(w[k])
		return "" if live.is_empty() else _pick(live)

	func _roll(range_: Array) -> int:
		return rng.randi_range(range_[0], range_[1])

	func _add(t: String, c: Vector2i, y: int, r: int, cells: Array) -> int:
		tiles.append({"t": t, "x": c.x, "y": y, "z": c.y, "r": r})
		for cc in cells:
			used[cc] = tiles.size() - 1
			lo = Vector2i(mini(lo.x, cc.x), mini(lo.y, cc.y))
			hi = Vector2i(maxi(hi.x, cc.x), maxi(hi.y, cc.y))
		return tiles.size() - 1

	## Cells are free, keep the hole inside MAX_SPAN, and touch nothing on the
	## fairway except `from` (so separate parts never join or sit side by side).
	func _free(cells: Array, from: Vector2i) -> bool:
		var nlo := lo
		var nhi := hi
		for c in cells:
			if used.has(c) or void_cells.has(c):
				return false
			nlo = Vector2i(mini(nlo.x, c.x), mini(nlo.y, c.y))
			nhi = Vector2i(maxi(nhi.x, c.x), maxi(nhi.y, c.y))
			for d in TileCatalog.DIRS:
				var nb: Vector2i = c + TileCatalog.DIR_VEC[d]
				if used.has(nb) and nb != from and not nb in cells:
					return false
		return nhi.x - nlo.x < MAX_SPAN and nhi.y - nlo.y < MAX_SPAN

	func run() -> bool:
		if not plan.is_empty():
			return HolePlans.run(self, plan)
		var cell := Vector2i.ZERO
		var heading := "n"
		var level := 0
		var from := cell
		if wide_start:
			var on := HolePlans.deck(self, 0)
			if on.is_empty():
				return false
			# A cell of lane first: a turn right off the deck runs into it.
			on = _straight(on.cell, on.from, on.heading, on.level)
			if on.is_empty():
				return false
			cell = on.cell
			from = on.from
			heading = on.heading
		else:
			_add("tee", cell, 0, HoleGenerator.r_for(heading), [cell])
			no_decor[cell] = true
			cell += TileCatalog.DIR_VEC[heading]
		var target := _roll(p.length)
		var ramps_left := _roll(p.ramps)
		var rooms_left := _roll(p.rooms)
		var features_left := maxi(_roll(p.features), p.jumps_min)
		if force and pool.any(func(pc): return not pc.cup):
			features_left = maxi(features_left, 1)
		var since_ramp := 9
		while length < target or features_left > 0 or (need_fork and forks == 0 and length < target + 4):
			var left := target - length
			var mv: Dictionary = prof.moves
			var moves := {"straight": maxf(0.05, 3.0 * float(mv.get("straight", 1.0))), "turn": p.turn_weight * float(mv.get("turn", 1.0))}
			if ramps_left > 0 and length >= 1 and since_ramp >= 1 and left >= 2:
				moves["ramp"] = 5.0 * float(mv.get("ramp", 1.0))
			if rooms_left > 0 and length >= 1 and left >= 2:
				moves["room"] = 5.0 * float(mv.get("room", 1.0))
			# Forks only in holes whose seed rolled one (fork_share): other holes
			# walk exactly as before forks existed, so profiles and set pieces
			# keep their balance.
			if need_fork and forks < p.forks_max and length >= 1 and (left >= 3 or forks == 0):
				moves["fork"] = (12.0 if forks == 0 else p.fork_weight) * float(mv.get("fork", 1.0))
			if features_left > 0 and length >= 1:
				moves["feature"] = (4.0 if left <= features_left * 2 else 2.5) * float(mv.get("feature", 1.0))
			for k in moves.keys():
				if moves[k] <= 0.0:
					moves.erase(k)
			var placed := false
			while not moves.is_empty() and not placed:
				var m := _pick(moves)
				moves.erase(m)
				var res := {}
				match m:
					"straight":
						res = _straight(cell, from, heading, level)
					"turn":
						res = _turn(cell, from, heading, level)
					"ramp":
						res = _ramp(cell, from, heading, level)
					"room":
						res = _big_room(cell, from, heading, level)
					"fork":
						res = _fork(cell, from, heading, level)
						if not res.is_empty():
							forks += 1   # a fork or a shortcut
							# A fork takes three or so putts by itself: the rest
							# of the hole is shorter for it.
							target -= 2
							features_left = mini(maxi(0, features_left - 1), 1)
					"feature":
						var jumps_needed: bool = _jump_count() < p.jumps_min and features_left <= p.jumps_min - _jump_count()
						res = _feature(cell, from, heading, level, jumps_needed)
				if not res.is_empty():
					placed = true
					cell = res.cell
					from = res.from
					heading = res.heading
					level = res.level
					length += res.cells
					since_ramp = 0 if m == "ramp" else since_ramp + 1
					if m == "ramp":
						ramps_left -= 1
						ramps += 1
					elif m == "room":
						rooms_left -= 1
						rooms += 1
					elif m == "feature":
						features_left -= 1
			if not placed:
				return false
			if length > target + 6:
				return false
		if _jump_count() < p.jumps_min:
			return false
		reserved[Vector2i.ZERO] = true
		if _has_cup_pieces() and (force or rng.randf() < p.cup_piece * _pool_share(true)) and not _piece(cell, from, heading, level, true).is_empty():
			_branches()
			_room_decor()
			_open_edges()
			_torches()
			return true
		if rng.randf() < p.cup_room and _cup_room(cell, from, heading, level):
			_branches()
			_room_decor()
			_open_edges()
			_torches()
			return true
		# The last fairway tile before the cup is a plain straight so the final
		# putt has a clean run in.
		if used.get(from, -1) < 0 or tiles[used[from]].t != "straight":
			var res := _straight(cell, from, heading, level)
			if res.is_empty():
				return false
			cell = res.cell
			from = res.from
			length += 1
		if not _free([cell], from):
			return false
		_add("cup", cell, level, HoleGenerator.r_for(heading), [cell])
		snow_hints.append({"k": "cup_end", "cell": cell, "h": heading})
		no_decor[cell] = true
		no_decor[from] = true
		reserved[Vector2i.ZERO] = true
		reserved[cell] = true
		reserved[from] = true
		_branches()
		_room_decor()
		_open_edges()
		_torches()
		return true

	func _pick(moves: Dictionary) -> String:
		var total := 0.0
		for k in moves:
			total += moves[k]
		var x := rng.randf() * total
		for k in moves:
			x -= moves[k]
			if x <= 0.0:
				return k
		return moves.keys()[0]

	func _straight(cell: Vector2i, from: Vector2i, h: String, level: int) -> Dictionary:
		if not _free([cell], from):
			return {}
		var i := _add("straight", cell, level, 0 if h in ["n", "s"] else 90, [cell])
		straights.append({"cell": cell, "heading": h, "tile": i})
		level_of[cell] = level
		return {"cell": cell + TileCatalog.DIR_VEC[h], "from": cell, "heading": h, "level": level, "cells": 1}

	func _turn(cell: Vector2i, from: Vector2i, h: String, level: int) -> Dictionary:
		if not _free([cell], from):
			return {}
		var h2: String = HoleGenerator.TURN_LEFT[h] if rng.randf() < 0.5 else HoleGenerator.TURN_RIGHT[h]
		# Corner tile by the profile's turn weights (curve first, so the
		# default 1:1 picks as the old coin flip did).
		var tw: Dictionary = prof.turns
		var wc := float(tw.get("curve", 1.0))
		var wk := float(tw.get("corner", 1.0))
		var wd := float(tw.get("diagonal", 0.0))
		if wc + wk + wd <= 0.0:
			wk = 1.0
		var x := rng.randf() * (wc + wk + wd)
		var id := "curve" if x < wc else ("corner" if x < wc + wk else "diagonal")
		var r := HoleGenerator.r_for_open(id, [TileCatalog.OPPOSITE[h], h2])
		_add(id, cell, level, r, [cell])
		level_of[cell] = level
		return {"cell": cell + TileCatalog.DIR_VEC[h2], "from": cell, "heading": h2, "level": level, "cells": 1}

	func _ramp(cell: Vector2i, from: Vector2i, h: String, level: int) -> Dictionary:
		var dv: Vector2i = TileCatalog.DIR_VEC[h]
		var cells := [cell, cell + dv]
		if not _free(cells, from):
			return {}
		var up: bool = level < p.max_level and (level == 0 or rng.randf() < 0.6)
		if not up and level <= 0:
			return {}
		if up:
			# Climbs towards its local north: base level at the entry cell.
			_add("ramp", cell, level, HoleGenerator.r_for(h), cells)
			level_of[cell + dv] = level + 1
			level += 1
		else:
			# Turned to climb back the way we came, from the far (low) cell.
			_add("ramp", cell + dv, level - 1, HoleGenerator.r_for(TileCatalog.OPPOSITE[h]), cells)
			level_of[cell] = level
			level -= 1
		return {"cell": cell + dv * 2, "from": cell + dv, "heading": h, "level": level, "cells": 2}

	## A 2x2 room of plaza tiles, entered at `cell`, leaving ahead or to the side.
	func _room(cell: Vector2i, from: Vector2i, h: String, level: int) -> Dictionary:
		var side: String = HoleGenerator.TURN_LEFT[h] if rng.randf() < 0.5 else HoleGenerator.TURN_RIGHT[h]
		var fv: Vector2i = TileCatalog.DIR_VEC[h]
		var sv: Vector2i = TileCatalog.DIR_VEC[side]
		var cells := [cell, cell + fv, cell + sv, cell + fv + sv]
		if not _free(cells, from):
			return {}
		small_rooms.append(cells)
		for c in cells:
			_add("plaza", c, level, 0, [c])
			room_cells.append(c)
			level_of[c] = level
		# Leave ahead (from either far cell) or out to the side.
		var exits := [
			{"cell": cell + fv * 2, "from": cell + fv, "heading": h},
			{"cell": cell + fv * 2 + sv, "from": cell + fv + sv, "heading": h},
			{"cell": cell + fv + sv * 2, "from": cell + fv + sv, "heading": side},
		]
		var e: Dictionary = exits[rng.randi() % exits.size()]
		return {"cell": e.cell, "from": e.from, "heading": e.heading, "level": level, "cells": 2}

	## A room grid entered at `cell` (row 0, column `entry`), `w` columns
	## across and `d` rows deep in direction h. {cells: {Vector2i(col,row):
	## cell}, side: across direction} or {} if it does not fit.
	func _grid(cell: Vector2i, from: Vector2i, h: String, w: int, d: int, entry: int, skip := []) -> Dictionary:
		var side: String = HoleGenerator.TURN_RIGHT[h]
		var fv: Vector2i = TileCatalog.DIR_VEC[h]
		var sv: Vector2i = TileCatalog.DIR_VEC[side]
		var cells := {}
		for row in d:
			for col in w:
				if Vector2i(col, row) in skip:
					continue
				cells[Vector2i(col, row)] = cell + fv * row + sv * (col - entry)
		if not _free(cells.values(), from):
			return {}
		return {"cells": cells, "fv": fv, "sv": sv}

	func _lay_room(g: Dictionary, level: int, special := {}) -> void:
		for k in g.cells:
			var c: Vector2i = g.cells[k]
			_add(special.get(k, "plaza"), c, level, 0, [c])
			room_cells.append(c)
			level_of[c] = level
			no_decor[c] = true

	## Rooms that open the hole up:
	##   small:   the old 2x2.
	##   open:    3 wide, 2-3 deep, maybe a pillar in it.
	##   loop:    a ring of 8 cells round a solid block: two ways round.
	##   pit:     3x3 with a spike pit in the middle: go left or right of it.
	##   divider: 3x3 with a rail down the middle: two lanes that meet again.
	func _big_room(cell: Vector2i, from: Vector2i, h: String, level: int) -> Dictionary:
		var w: Dictionary = p.room_weights.duplicate()
		while not w.is_empty():
			var kind := _pick(w)
			w.erase(kind)
			var res := {}
			match kind:
				"small":
					res = _room(cell, from, h, level)
				"open":
					var d := rng.randi_range(2, 3)
					var g := _grid(cell, from, h, 3, d, rng.randi_range(0, 2))
					if not g.is_empty():
						_lay_room(g, level)
						if rng.randf() < 0.5:
							var c: Vector2i = g.cells[Vector2i(1, d - 1 if d == 2 else 1)]
							var off := Vector2(rng.randf_range(-0.3, 0.3), rng.randf_range(-0.3, 0.3))
							objects.append({"type": "pillar", "x": c.x, "y": level, "z": c.y, "r": 0,
									"params": {"offset": [snappedf(off.x, 0.01), snappedf(off.y, 0.01)], "radius": snappedf(rng.randf_range(0.15, 0.25), 0.01)}})
						res = _room_exit(g, d, h, level)
				"loop":
					var g := _grid(cell, from, h, 3, 3, 1, [Vector2i(1, 1)])
					if not g.is_empty():
						# Sometimes one side of the ring is a pit room: the short
						# way round is risky.
						var special := {}
						if difficulty >= 3 and rng.randf() < 0.5:
							special[Vector2i([0, 2][rng.randi() % 2], 1)] = "pit"
						_lay_room(g, level, special)
						res = _far_exit(g, h, level)
				"pit":
					var g := _grid(cell, from, h, 3, 3, 1)
					if not g.is_empty():
						_lay_room(g, level, {Vector2i(1, 1): "pit"})
						res = _room_exit(g, 3, h, level)
				"divider":
					var g := _grid(cell, from, h, 3, 3, 1)
					if not g.is_empty():
						_lay_room(g, level)
						# A rail down the middle from just inside the entry row to
						# just short of the far row: two lanes either side.
						var mid: Vector2i = g.cells[Vector2i(1, 1)]
						var fvf := Vector2(g.fv)
						var a := -fvf * 1.0
						var b := fvf * 1.2
						objects.append({"type": "rail", "x": mid.x, "y": level, "z": mid.y, "r": 0,
								"params": {"a": [a.x, a.y], "b": [b.x, b.y]}})
						res = _far_exit(g, h, level)
				"bank":
					res = _bank_room(cell, from, h, level)
				"curve":
					res = _curve_room(cell, from, h, level)
				"bobsled":
					res = _bobsled(cell, from, h, level)
				"bumpy":
					res = _bumpy_room(cell, from, h, level)
			if not res.is_empty():
				features.append("room_" + kind)
				return res
		return {}

	## Leave a 3x3 loop or divider room from the middle of its far row, or
	## (side_exit) out of a far corner through the side wall.
	func _far_exit(g: Dictionary, h: String, level: int) -> Dictionary:
		if rng.randf() < p.side_exit:
			var right := rng.randf() < 0.5
			var last: Vector2i = g.cells[Vector2i(2 if right else 0, 2)]
			var out: Vector2i = g.sv if right else -g.sv
			if not used.has(last + out) and not void_cells.has(last + out):
				features.append("side_exit")
				return {"cell": last + out, "from": last, "heading": HoleGenerator.TURN_RIGHT[h] if right else HoleGenerator.TURN_LEFT[h], "level": level, "cells": 3}
		return {"cell": g.cells[Vector2i(1, 2)] + g.fv, "from": g.cells[Vector2i(1, 2)], "heading": h, "level": level, "cells": 3}

	## Leave a room grid ahead from one of its far-row cells, or (side_exit)
	## through a side wall from a row past the entry row, turning the route.
	func _room_exit(g: Dictionary, d: int, h: String, level: int) -> Dictionary:
		if d >= 2 and rng.randf() < p.side_exit:
			var row := rng.randi_range(1, d - 1)
			var right := rng.randf() < 0.5
			var col_s := 2 if right else 0
			var last_s: Vector2i = g.cells[Vector2i(col_s, row)]
			var out: Vector2i = g.sv if right else -g.sv
			var h2: String = HoleGenerator.TURN_RIGHT[h] if right else HoleGenerator.TURN_LEFT[h]
			if not used.has(last_s + out) and not void_cells.has(last_s + out):
				features.append("side_exit")
				return {"cell": last_s + out, "from": last_s, "heading": h2, "level": level, "cells": d}
		var col := rng.randi_range(0, 2)
		var last: Vector2i = g.cells[Vector2i(col, d - 1)]
		return {"cell": last + g.fv, "from": last, "heading": h, "level": level, "cells": d}

	## End the hole in a room with the cup out on its floor:
	##   v:   Casey's drawing. The cup sits in a V of rails that opens away
	##        from the entrance, so you go round an arm and come back down.
	##   pit: the cup beyond a spike pit, go round either side.
	func _cup_room(cell: Vector2i, from: Vector2i, h: String, level: int) -> bool:
		var g := _grid(cell, from, h, 3, 3, 1)
		if g.is_empty():
			return false
		var fvf := Vector2(g.fv)
		var svf := Vector2(g.sv)
		if rng.randf() < float(prof.cup_v):
			_lay_room(g, level, {Vector2i(1, 1): "room_cup"})
			var cup: Vector2i = g.cells[Vector2i(1, 1)]
			snow_hints.append({"k": "cup_room", "cell": cup, "h": h})
			var apex := -fvf * rng.randf_range(0.45, 0.55)
			var arm := rng.randf_range(1.1, 1.4)
			for sgn in [-1.0, 1.0]:
				var end: Vector2 = apex + fvf * arm + svf * arm * sgn
				objects.append({"type": "rail", "x": cup.x, "y": level, "z": cup.y, "r": 0,
						"params": {"a": [snappedf(apex.x, 0.01), snappedf(apex.y, 0.01)], "b": [snappedf(end.x, 0.01), snappedf(end.y, 0.01)]}})
			features.append("cup_v")
		else:
			_lay_room(g, level, {Vector2i(1, 1): "pit", Vector2i(1, 2): "room_cup"})
			snow_hints.append({"k": "cup_room", "cell": g.cells[Vector2i(1, 2)], "h": h})
			features.append("cup_pit")
		for c in g.cells.values():
			reserved[c] = true
		return true

	## The route forks: an open row splits it left and right, two lanes run
	## ahead either side of a solid block, and a second open row joins them
	## again. One lane is the risky one (a gap jump, or rocks to thread),
	## the other the safe one (plain, a side hill or a bump). Both are the
	## same length, so the choice is risk against a sure line.
	func _fork(cell: Vector2i, from: Vector2i, h: String, level: int) -> Dictionary:
		var lane_len := rng.randi_range(1, 2 if difficulty <= 3 else 3)
		var fv: Vector2i = TileCatalog.DIR_VEC[h]
		var lv: Vector2i = TileCatalog.DIR_VEC[HoleGenerator.TURN_LEFT[h]]
		var rv: Vector2i = TileCatalog.DIR_VEC[HoleGenerator.TURN_RIGHT[h]]
		var split := cell
		var join := cell + fv * (lane_len + 1)
		# Shortcut (difficulty 2+): the straight line through the middle is
		# the risky lane (jump a trench), one side lane is the safe way round
		# and the other side is solid. Otherwise both sides are lanes round a
		# solid middle, one risky and one safe.
		var shortcut := difficulty >= 2 and rng.randf() < SHORTCUT_SHARE
		var lanes := {}
		var solid := []
		var cols := {"l": lv, "m": Vector2i.ZERO, "r": rv}
		var used_cols: Array = ["l", "r"]
		if shortcut:
			used_cols = ["m", "l" if rng.randf() < 0.5 else "r"]
		for col in cols:
			var cells := []
			for k in lane_len + 2:
				cells.append(cell + cols[col] + fv * k)
			if col in used_cols:
				lanes[col] = cells
			else:
				solid.append_array(cells if col != "m" else cells.slice(1, cells.size() - 1))
		var all: Array = [split, join]
		for col in lanes:
			for c in lanes[col]:
				if not c in all:
					all.append(c)
		for m in solid:
			if used.has(m) or void_cells.has(m):
				return {}
		if not _free(all, from):
			return {}
		# The solid part must not touch earlier fairway either.
		for m in solid:
			for d in TileCatalog.DIRS:
				var nb: Vector2i = m + TileCatalog.DIR_VEC[d]
				if used.has(nb) and not nb in all:
					return {}
		for m in solid:
			void_cells[m] = true
		# The split and join rows are open floor, so a putt can angle into
		# either lane instead of stopping at a corner.
		for col in cols:
			for c in [cell + cols[col], join + cols[col]]:
				if c in all:
					_add("plaza", c, level, 0, [c])
					room_cells.append(c)
		var risky: String = "m" if shortcut else ("l" if rng.randf() < 0.5 else "r")
		for col in lanes:
			var cells: Array = lanes[col]
			var kind := _lane_kind(true, maxi(lane_len, 2)) if col == "m" else _lane_kind(col == risky, lane_len)
			_lay_lane(cells.slice(1, cells.size() - 1), h, level, kind)
			if col != "m" and col != risky:
				snow_hints.append({"k": "lane", "cells": cells.slice(1, cells.size() - 1), "h": h})   # the safe lane is the slow one
			features.append("lane_" + kind)
		for c in all:
			level_of[c] = level
			no_decor[c] = true
			reserved[c] = true
		features.append("shortcut" if shortcut else "fork")
		return {"cell": join + fv, "from": join, "heading": h, "level": level, "cells": lane_len + 2}

	## Share of forks (difficulty 2+) that are a straight risky shortcut
	## with one safe lane round it.
	const SHORTCUT_SHARE := 0.45
	var _last_corner := "corner"
	## Corner or curve for a fork's lane ends, by the profile's turn weights
	## (no diagonals: their cut wall would block a lane end).
	func _corner_id() -> String:
		var tw: Dictionary = prof.turns
		var wc := float(tw.get("curve", 1.0))
		var wk := float(tw.get("corner", 1.0))
		_last_corner = "curve" if rng.randf() * maxf(wc + wk, 0.001) < wc else "corner"
		return _last_corner

	func _lane_kind(risky: bool, n: int) -> String:
		var w := {}
		if risky:
			# Jumps are the most exciting risky lane but also the one the test
			# bot misses most, so they share it with rocks and side pits.
			if n >= 2 and difficulty >= 2:
				w["gap"] = 1.0
			w["rocks"] = 1.5
			if difficulty >= 2:
				w["pit"] = 1.2
		else:
			w = {"plain": 2.0, "hill": 1.0, "bump": 1.0}
		return _pick(w)

	## Fill a fork lane's middle cells (heading h, entered from the split end).
	func _lay_lane(cells: Array, h: String, level: int, kind: String) -> void:
		var fwd := Vector2(TileCatalog.DIR_VEC[h])
		var across := Vector2(-fwd.y, fwd.x)
		var side := 1.0 if rng.randf() < 0.5 else -1.0
		for i in cells.size():
			var c: Vector2i = cells[i]
			var id := "straight"
			match kind:
				"gap":
					if i == 0:
						id = "gap"
						objects.append({"type": "kicker", "x": c.x, "y": level, "z": c.y, "r": HoleGenerator.r_for(h),
								"params": {"offset": [0.0, 0.45], "size": [1.6, 0.12, 0.4]}})
						snow_hints.append({"k": "landing", "cell": c + TileCatalog.DIR_VEC[h], "h": h})
				"hill":
					id = ["hill_e", "hill_w"][rng.randi() % 2]
				"bump":
					if i == 0:
						id = "mound" if rng.randf() < 0.5 else "dip"
				"rocks":
					var off: Vector2 = across * side * rng.randf_range(0.3, 0.42) + fwd * rng.randf_range(-0.3, 0.3)
					objects.append({"type": "rock", "x": c.x, "y": level, "z": c.y, "r": rng.randi_range(0, 3) * 90,
							"params": {"offset": [snappedf(off.x, 0.01), snappedf(off.y, 0.01)], "radius": snappedf(rng.randf_range(0.16, 0.22), 0.01)}})
					side = -side
				"pit":
					# A side pit: the lane narrows to a ledge past it.
					if i == 0 and TileCatalog.has("side_pit"):
						id = "side_pit"
			var r := _axis_r(h)
			if id == "side_pit":
				r = _axis_r(h) + (180 if rng.randf() < 0.5 else 0)   # as _hazard lays it
			_add(id, c, level, r, [c])

	## Turn some straights into T-junctions with a short dead-end spur.
	func _branches() -> void:
		for s in straights.duplicate():
			if branches >= 2 or no_decor.has(s.cell) or rng.randf() >= p.branch_chance:
				continue
			var side: String = HoleGenerator.TURN_LEFT[s.heading] if rng.randf() < 0.5 else HoleGenerator.TURN_RIGHT[s.heading]
			var spur: Vector2i = s.cell + TileCatalog.DIR_VEC[side]
			if not _free([spur], s.cell):
				continue
			var r := HoleGenerator.r_for_open("t_junction", [s.heading, TileCatalog.OPPOSITE[s.heading], side])
			if r < 0:
				continue
			var lvl: int = level_of[s.cell]
			tiles[s.tile] = {"t": "t_junction", "x": s.cell.x, "y": lvl, "z": s.cell.y, "r": r}
			_add("dead_end", spur, lvl, HoleGenerator.r_for(side), [spur])
			no_decor[s.cell] = true
			reserved[s.cell] = true
			straights.erase(s)
			branches += 1

	func _jump_count() -> int:
		return features.filter(func(f): return f in ["gap", "wall", "drop"]).size()

	## Place one set piece at `cell`. With `jump`, only gap, wall or drop.
	func _feature(cell: Vector2i, from: Vector2i, h: String, level: int, jump: bool) -> Dictionary:
		var w: Dictionary = p.feature_weights.duplicate()
		if jump:
			for k in w.keys():
				if not k in ["gap", "wall", "drop"]:
					w.erase(k)
		if from == _jump_end and not jump:
			# Not a second jump straight after the landing: the ball comes off
			# the first one still running and hit the next kicker too fast or
			# too slow to plan (2026-12-15, the bot fell in over and over).
			w.erase("gap")
			w.erase("wall")
		if level <= 0:
			w.erase("drop")
		elif w.has("drop"):
			w["drop"] *= 2.0   # up a ramp: a ledge is a good way back down
		if not jump and placed_pieces.size() < p.pieces_max and pool.any(func(pc): return not pc.cup):
			w["piece"] = 1000.0 if force and placed_pieces.is_empty() else p.piece_weight * _pool_share(false)
		while not w.is_empty():
			var kind := _pick(w)
			w.erase(kind)
			var res := {}
			match kind:
				"hill": res = _hill_lane(cell, from, h, level)
				"bump": res = _bump(cell, from, h, level)
				"rock": res = _rocks(cell, from, h, level, 1)
				"chicane": res = _rocks(cell, from, h, level, 2)
				"gap": res = _gap_jump(cell, from, h, level)
				"wall": res = _wall_jump(cell, from, h, level)
				"drop": res = _drop(cell, from, h, level)
				"piece": res = _piece(cell, from, h, level, false)
				"bumpy": res = _bumpy(cell, from, h, level)
				"lane_walls": res = _lane_walls(cell, from, h, level)
				"hazard": res = _hazard(cell, from, h, level)
			if not res.is_empty():
				features.append(kind)
				if kind in ["gap", "wall"]:
					_jump_end = res.from
				return res
		return {}

	func _has_cup_pieces() -> bool:
		return pool.any(func(pc): return pc.cup)

	## A small pool shows up less often (one cup piece should not end a third
	## of all holes): full weight from POOL_FULL pieces of that kind.
	func _pool_share(cup: bool) -> float:
		return minf(1.0, pool.filter(func(pc): return pc.cup == cup).size() / float(HoleGenerator.POOL_FULL))

	## Lay one of Casey's set pieces with a port at `cell` facing back the way
	## the walk came. With `cup`, only pieces holding a cup (they end the
	## hole); otherwise only pieces without one, leaving by another port.
	func _piece(cell: Vector2i, from: Vector2i, h: String, level: int, cup: bool) -> Dictionary:
		var picks := pool.filter(func(pc): return pc.cup == cup)
		# Weighted order by size for this difficulty (A-Res: key = u^(1/w)).
		var keyed := []
		for pc in picks:
			var wgt: float = HoleGenerator.SIZE_WEIGHTS.get(pc.get("size", "medium"), [1.0, 1.0, 1.0, 1.0, 1.0])[difficulty - 1]
			wgt *= float((prof.pieces.weights as Dictionary).get(pc.name, 1.0))
			keyed.append([pow(rng.randf(), 1.0 / maxf(wgt, 0.01)), pc])
		keyed.sort_custom(func(a, b): return a[0] > b[0])
		picks = keyed.map(func(k): return k[1])
		for pc in picks:
			# A signature piece is asked for by a plan, which may climb higher.
			var top: int = 4 if pc.get("one_way", false) else int(p.max_level)
			var turns := [0, 1, 2, 3]
			_shuffle(turns)
			for k in turns:
				var rot: Dictionary = pc.rots[k]
				var ports: Array = (rot.ports as Array).duplicate()
				_shuffle(ports)
				for port in ports:
					if port.d != TileCatalog.OPPOSITE[h] or (pc.get("one_way", false) and port != rot.ports[0]):
						continue
					var at: Vector2i = cell - port.cell
					var dy: int = level - int(port.level)
					if int(rot.lo) + dy < 0 or int(rot.hi) + dy > top + 1:
						continue
					var cells := []
					for c in rot.cells:
						cells.append(c + at)
					if not _free(cells, from):
						continue
					var out := {}
					if not cup:
						var exits := (rot.ports as Array).filter(func(q): return q != port)
						_shuffle(exits)
						for q in exits:
							var ql: int = int(q.level) + dy
							var nxt: Vector2i = q.cell + at + TileCatalog.DIR_VEC[q.d]
							if ql < 0 or ql > top or used.has(nxt):
								continue
							out = {"cell": nxt, "from": q.cell + at, "heading": q.d, "level": ql, "cells": cells.size()}
							break
						if out.is_empty():
							continue
					for t in rot.clip.tiles:
						var tx: int = int(t.x) + at.x
						var tz: int = int(t.z) + at.y
						_add(t.t, Vector2i(tx, tz), int(t.y) + dy, int(t.r), HoleEdit.footprint(t.t, tx, tz, int(t.r)))
					for c in cells:
						if not used.has(c):
							used[c] = -1   # small floor only: taken, no tile
						no_decor[c] = true
						reserved[c] = true
					placed_pieces.append({"rest": rot.rest, "at": at, "dy": dy, "name": pc.name})
					features.append("piece:" + pc.name)
					return out if not cup else {"cell": cell, "from": from, "heading": h, "level": level, "cells": cells.size()}
		return {}

	## For piece_check: tee, a straight, the pool's piece, a straight and a
	## cup (or the piece's own cup). Null if it does not fit.
	func piece_test_hole() -> HoleData:
		var cell := Vector2i.ZERO
		_add("tee", cell, 0, 0, [cell])
		var res := _straight(cell + Vector2i(0, -1), cell, "n", 0)
		var pc: Dictionary = pool[0]
		var got := _piece(res.cell, res.from, "n", 0, pc.cup)
		if got.is_empty():
			return null
		if not pc.cup:
			var s2 := _straight(got.cell, got.from, got.heading, got.level)
			if s2.is_empty() or not _free([s2.cell], s2.from):
				return null
			_add("cup", s2.cell, s2.level, HoleGenerator.r_for(s2.heading), [s2.cell])
		return to_hole()

	func _axis_r(h: String) -> int:
		return 0 if h in ["n", "s"] else 90

	## Cells straight ahead from `cell`, or [] if they are not free.
	func _run(cell: Vector2i, from: Vector2i, h: String, n: int) -> Array:
		var cells := []
		for i in n:
			cells.append(cell + TileCatalog.DIR_VEC[h] * i)
		return cells if _free(cells, from) else []

	func _ahead(cells: Array, h: String, level: int) -> Dictionary:
		var last: Vector2i = cells[cells.size() - 1]
		return {"cell": last + TileCatalog.DIR_VEC[h], "from": last, "heading": h, "level": level, "cells": cells.size()}

	## 1-3 cells banked against the rail: all one side, alternating, or both.
	func _hill_lane(cell: Vector2i, from: Vector2i, h: String, level: int) -> Dictionary:
		var n := rng.randi_range(1, 3)
		var cells := _run(cell, from, h, n)
		if cells.is_empty():
			return {}
		var style := rng.randi() % 3
		var first: String = ["hill_e", "hill_w"][rng.randi() % 2]
		for i in n:
			var id := first
			if style == 1 and i % 2 == 1:
				id = "hill_w" if first == "hill_e" else "hill_e"
			elif style == 2:
				id = "hill_both"
			_add(id, cells[i], level, _axis_r(h), [cells[i]])
			level_of[cells[i]] = level
			no_decor[cells[i]] = true
		return _ahead(cells, h, level)

	## A mound or a dip in the middle of the lane.
	func _bump(cell: Vector2i, from: Vector2i, h: String, level: int) -> Dictionary:
		var cells := _run(cell, from, h, 1)
		if cells.is_empty():
			return {}
		_add("mound" if rng.randf() < 0.55 else "dip", cell, level, _axis_r(h), cells)
		level_of[cell] = level
		no_decor[cell] = true
		return _ahead(cells, h, level)

	## One rock or brick off to one side, or two on alternate sides (a
	## chicane). Always leaves a clear line past each one.
	func _rocks(cell: Vector2i, from: Vector2i, h: String, level: int, n: int) -> Dictionary:
		var cells := _run(cell, from, h, n)
		if cells.is_empty():
			return {}
		var fwd := Vector2(TileCatalog.DIR_VEC[h])
		var across := Vector2(-fwd.y, fwd.x)
		var side := 1.0 if rng.randf() < 0.5 else -1.0
		for c in cells:
			_add("straight", c, level, _axis_r(h), [c])
			level_of[c] = level
			no_decor[c] = true
			rock_cells.append(c)
			var off: Vector2 = across * side * rng.randf_range(0.3, 0.45) + fwd * rng.randf_range(-0.3, 0.3)
			if rng.randf() < 0.65:
				objects.append({"type": "rock", "x": c.x, "y": level, "z": c.y, "r": rng.randi_range(0, 3) * 90,
						"params": {"offset": [snappedf(off.x, 0.01), snappedf(off.y, 0.01)], "radius": snappedf(rng.randf_range(0.14, 0.22), 0.01)}})
			else:
				var r: int = [0, 30, 60, 90][rng.randi() % 4]
				var lo_off := TileCatalog.unrotate_point(off, r)
				objects.append({"type": "block", "x": c.x, "y": level, "z": c.y, "r": r,
						"params": {"offset": [snappedf(lo_off.x, 0.01), snappedf(lo_off.y, 0.01)], "size": [0.36, 0.12, 0.24]}})
			side = -side
		return _ahead(cells, h, level)

	## A trench across the lane with a full-width kicker in front of it, then
	## a plain cell to land on.
	func _gap_jump(cell: Vector2i, from: Vector2i, h: String, level: int) -> Dictionary:
		var cells := _run(cell, from, h, 2)
		if cells.is_empty():
			return {}
		_add("gap", cells[0], level, _axis_r(h), [cells[0]])
		objects.append({"type": "kicker", "x": cells[0].x, "y": level, "z": cells[0].y, "r": HoleGenerator.r_for(h),
				"params": {"offset": [0.0, 0.45], "size": [1.6, 0.12, 0.4]}})
		_add("straight", cells[1], level, _axis_r(h), [cells[1]])
		snow_hints.append({"k": "landing", "cell": cells[1], "h": h})
		for c in cells:
			level_of[c] = level
			no_decor[c] = true
			reserved[c] = true
		return _ahead(cells, h, level)

	## A full-width kicker and, just past its lip, a low wall to jump. The wall
	## stops WALL_JUMP_GAP short of each rail: a ball that lands in the
	## channel between kicker and wall can putt out round an end (it was
	## shut in on all four sides, a soft lock, Casey 2026-12-01).
	func _wall_jump(cell: Vector2i, from: Vector2i, h: String, level: int) -> Dictionary:
		var cells := _run(cell, from, h, 1)
		if cells.is_empty():
			return {}
		_add("straight", cell, level, _axis_r(h), cells)
		var r := HoleGenerator.r_for(h)
		objects.append({"type": "kicker", "x": cell.x, "y": level, "z": cell.y, "r": r,
				"params": {"offset": [0.0, 0.45], "size": [1.6, 0.12, 0.4]}})
		objects.append({"type": "low_wall", "x": cell.x, "y": level, "z": cell.y, "r": r,
				"params": {"offset": [0.0, -0.05], "size": [1.6 - 2 * HoleGenerator.WALL_JUMP_GAP, 0.06, 0.12]}})
		snow_hints.append({"k": "landing_wall", "cell": cell, "h": h})
		level_of[cell] = level
		no_decor[cell] = true
		reserved[cell] = true
		return _ahead(cells, h, level)

	## Roll off a ledge down one height step.
	func _drop(cell: Vector2i, from: Vector2i, h: String, level: int) -> Dictionary:
		if level <= 0:
			return {}
		var cells := _run(cell, from, h, 1)
		if cells.is_empty():
			return {}
		_add("ledge", cell, level - 1, HoleGenerator.r_for(h), cells)
		snow_hints.append({"k": "landing", "cell": cell + TileCatalog.DIR_VEC[h], "h": h})
		level_of[cell] = level - 1
		no_decor[cell] = true
		reserved[cell] = true
		return _ahead(cells, h, level - 1)

	# --- Kinds a profile turns on (2026-12-13) -------------------------------

	## A bumpy green: 2-3 cells of shaped lane (mounds, dips, speed humps,
	## rollers, camber, crown, side hills), by the profile's bumps weights.
	func _bumpy(cell: Vector2i, from: Vector2i, h: String, level: int) -> Dictionary:
		var n := rng.randi_range(2, 3)
		var cells := _run(cell, from, h, n)
		if cells.is_empty():
			return {}
		for c in cells:
			var id := _pick_weighted(prof.bumps)
			if id == "" or not TileCatalog.has(id):
				id = "mound"
			# Turned either way along the lane (camber leans left or right).
			_add(id, c, level, _axis_r(h) + (180 if rng.randf() < 0.5 else 0), [c])
			level_of[c] = level
			no_decor[c] = true
		return _ahead(cells, h, level)

	## One lane cell with rails inside it: a narrow doorway, a split lane, a
	## chicane or a funnel (wide end towards the tee). Angled and lined-up shots.
	func _lane_walls(cell: Vector2i, from: Vector2i, h: String, level: int) -> Dictionary:
		var cells := _run(cell, from, h, 1)
		if cells.is_empty():
			return {}
		var id := _pick_weighted({"doorway": 1.0, "split": 1.0, "chicane": 1.0, "funnel": 0.7})
		var r := HoleGenerator.r_for(h) if id == "funnel" else _axis_r(h)
		_add(id, cell, level, r, cells)
		level_of[cell] = level
		no_decor[cell] = true
		reserved[cell] = true
		return _ahead(cells, h, level)

	## One lane cell with holes in the floor to go round: crumbled floor, a
	## half gap or a side pit (on either side). Falling in costs a stroke.
	func _hazard(cell: Vector2i, from: Vector2i, h: String, level: int) -> Dictionary:
		if difficulty < 2:
			return {}
		var cells := _run(cell, from, h, 1)
		if cells.is_empty():
			return {}
		var id := _pick_weighted({"crumble": 1.0, "half_gap": 1.0, "side_pit": 1.0})
		_add(id, cell, level, _axis_r(h) + (180 if rng.randf() < 0.5 else 0), cells)
		level_of[cell] = level
		no_decor[cell] = true
		reserved[cell] = true
		return _ahead(cells, h, level)

	## 3x3, in at one front corner and out at the far opposite corner, with a
	## rail across the middle that blocks the straight line between the two
	## doors: go round an end, or bank off a side wall.
	func _bank_room(cell: Vector2i, from: Vector2i, h: String, level: int) -> Dictionary:
		var e: int = [0, 2][rng.randi() % 2]
		var g := _grid(cell, from, h, 3, 3, e)
		if g.is_empty():   # try entering from the other side
			e = 2 - e
			g = _grid(cell, from, h, 3, 3, e)
		if g.is_empty():
			return {}
		_lay_room(g, level)
		var x := 2 - e
		var mid: Vector2i = g.cells[Vector2i(1, 1)]
		var diag := (Vector2(g.fv) + Vector2(g.sv) * (1.0 if x > e else -1.0)).normalized()
		var perp := Vector2(-diag.y, diag.x) * rng.randf_range(1.7, 2.1)
		objects.append({"type": "rail", "x": mid.x, "y": level, "z": mid.y, "r": 0,
				"params": {"a": [snappedf(perp.x, 0.01), snappedf(perp.y, 0.01)], "b": [snappedf(-perp.x, 0.01), snappedf(-perp.y, 0.01)]}})
		var last: Vector2i = g.cells[Vector2i(x, 2)]
		return {"cell": last + g.fv, "from": last, "heading": h, "level": level, "cells": 3}

	## 3x3 with a curved wall in the middle, its round side to the door: ride
	## round it either way. Entered in the middle if it fits, else from a side
	## column (it was middle only and often did not fit, so curved rooms were
	## rare even when weighted up).
	func _curve_room(cell: Vector2i, from: Vector2i, h: String, level: int) -> Dictionary:
		var g := {}
		var entries := [1, 0, 2] if rng.randf() < 0.5 else [1, 2, 0]
		for e in entries:
			g = _grid(cell, from, h, 3, 3, e)
			if not g.is_empty():
				break
		if g.is_empty():
			return {}
		_lay_room(g, level)
		var mid: Vector2i = g.cells[Vector2i(1, 1)]
		var fvf := Vector2(g.fv)
		var svf := Vector2(g.sv)
		var radius := rng.randf_range(0.8, 1.15)
		var span := rng.randf_range(0.42, 0.6) * PI
		var shift := svf * rng.randf_range(-0.35, 0.35) + fvf * rng.randf_range(0.0, 0.4)
		var pts := []
		for k in 7:
			var ang := lerpf(-span, span, k / 6.0)
			var d := (-fvf * cos(ang) + svf * sin(ang)) * radius + shift
			pts.append([snappedf(d.x, 0.01), snappedf(d.y, 0.01)])
		objects.append({"type": CurveWall.TYPE, "x": mid.x, "y": level, "z": mid.y, "r": 0,
				"params": {"points": pts, "closed": false, "height": CurveWall.DEFAULT_HEIGHT, "thickness": CurveWall.DEFAULT_THICKNESS}})
		return _room_exit(g, 3, h, level)

	## A 2x2 turn on the wide bend tile (its floor ends at its curved rail;
	## Casey, 2026-12-13), often banked like a bobsled run: a banked curved
	## wall laid over the tile's rail. In ahead, out to the side.
	func _bobsled(cell: Vector2i, from: Vector2i, h: String, level: int) -> Dictionary:
		var sides := [HoleGenerator.TURN_LEFT[h], HoleGenerator.TURN_RIGHT[h]]
		if rng.randf() < 0.5:
			sides.reverse()
		for side in sides:   # the picked turn, else the other way
			var res := _bobsled_turn(cell, from, h, level, side)
			if not res.is_empty():
				return res
		return {}

	func _bobsled_turn(cell: Vector2i, from: Vector2i, h: String, level: int, side: String) -> Dictionary:
		var def := TileCatalog.get_def("bend")
		for r in [0, 90, 180, 270]:
			var entry := {}
			var exit := {}
			for so in def.sockets:
				if so.type != "open":
					continue
				var d := TileCatalog.rotate_dir(so.d, r)
				if d == TileCatalog.OPPOSITE[h]:
					entry = so
				elif d == side:
					exit = so
			if entry.is_empty() or exit.is_empty():
				continue
			var origin: Vector2i = cell - TileCatalog.rotate_cell(entry.cell, r)
			var cells := HoleEdit.footprint("bend", origin.x, origin.y, r)
			if not _free(cells, from):
				return {}
			_add("bend", origin, level, r, cells)
			for c in cells:
				level_of[c] = level
				no_decor[c] = true
				reserved[c] = true
			if rng.randf() < float(prof.bobsled_bank):
				var arc := TileCatalog.curve_arc(def)
				var thick := 0.1
				var rad: float = float(arc.radius) + 0.005 - thick / 2   # covers the tile's rail
				var at := Vector2(origin) * TileCatalog.CELL
				var pts := []
				for k in 13:
					var ang := lerpf(PI, PI * 1.5, k / 12.0)   # from local -x round to local -z
					var lp: Vector2 = arc.centre + Vector2(cos(ang), sin(ang)) * rad
					var wp := TileCatalog.rotate_point(lp, r)
					pts.append([snappedf(wp.x, 0.001), snappedf(wp.y, 0.001)])
				var o := {"type": CurveWall.TYPE, "x": origin.x, "y": level, "z": origin.y, "r": 0,
						"params": {"points": pts, "closed": false, "height": CurveWall.DEFAULT_HEIGHT, "thickness": thick}}
				o.params["bank"] = CurveWall.auto_bank_side(o)
				objects.append(o)
				features.append("bobsled_bank")
			var out: Vector2i = origin + TileCatalog.rotate_cell(exit.cell, r)
			return {"cell": out + TileCatalog.DIR_VEC[side], "from": out, "heading": side, "level": level, "cells": 2}
		return {}

	## An open room (3 wide, 2-3 deep) with 2-3 of its cells bumpy: mounds,
	## dips and bowls. Never the cell you come in on.
	func _bumpy_room(cell: Vector2i, from: Vector2i, h: String, level: int) -> Dictionary:
		var d := rng.randi_range(2, 3)
		var first := rng.randi_range(0, 2)
		var entry := first
		var g := {}
		for i in 3:   # the picked entry column, then the others
			entry = (first + i) % 3
			g = _grid(cell, from, h, 3, d, entry)
			if not g.is_empty():
				break
		if g.is_empty():
			return {}
		var keys: Array = g.cells.keys().filter(func(k): return k != Vector2i(entry, 0))
		_shuffle(keys)
		var special := {}
		for k in keys.slice(0, rng.randi_range(2, 3)):
			special[k] = _pick_weighted({"room_mound": 1.0, "room_dip": 1.0, "bowl": 0.6})
		_lay_room(g, level, special)
		return _room_exit(g, d, h, level)

	## Rooms get one feature at most: a mound in one corner cell, or a pillar.
	func _room_decor() -> void:
		for room in small_rooms:
			var c: Vector2i = room[rng.randi_range(0, 3)]
			var roll := rng.randf()
			# Chances per the profile's room_decor weights (default: mound 40%,
			# pillar 35%, as before profiles).
			var rd: Dictionary = prof.room_decor
			var wm := 0.4 * float(rd.get("mound", 1.0))
			var wp := 0.35 * float(rd.get("pillar", 1.0))
			var wdip := 0.4 * float(rd.get("dip", 0.0))
			var wb := 0.4 * float(rd.get("bowl", 0.0))
			if difficulty >= 2 and (roll < wm or (roll >= wm + wp and roll < wm + wp + wdip + wb)):
				var t: int = used[c]
				var shape := "room_mound" if roll < wm else ("room_dip" if roll < wm + wp + wdip else "bowl")
				tiles[t] = {"t": shape, "x": c.x, "y": tiles[t].y, "z": c.y, "r": 0}
				features.append(shape)
			elif difficulty >= 2 and roll < wm + wp:
				var off := Vector2(rng.randf_range(-0.4, 0.4), rng.randf_range(-0.4, 0.4))
				objects.append({"type": "pillar", "x": c.x, "y": level_of[c], "z": c.y, "r": 0,
						"params": {"offset": [snappedf(off.x, 0.01), snappedf(off.y, 0.01)], "radius": snappedf(rng.randf_range(0.12, 0.2), 0.01)}})
				features.append("room_pillar")

	## Fisher-Yates with our own RNG, so the same seed always gives the same hole.
	func _shuffle(a: Array) -> void:
		for i in range(a.size() - 1, 0, -1):
			var j := rng.randi_range(0, i)
			var t = a[i]
			a[i] = a[j]
			a[j] = t

	## Plain, level straights a wind lane may lie on (WindPlacer): {cell,
	## heading, y}. Never the tee's cell.
	func wind_spots() -> Array[Dictionary]:
		var out: Array[Dictionary] = []
		for st in straights:
			if String(tiles[st.tile].t) == "straight" and st.cell != Vector2i.ZERO and level_of.has(st.cell):
				out.append({"cell": st.cell, "heading": st.heading, "y": int(level_of[st.cell])})
		return out

	## Hard holes: leave some side rails off along plain fairway and rooms
	## (never at the tee, the cup, the cell before it or a junction).
	func _open_edges() -> void:
		if p.open_share <= 0.0:
			return
		var cells := []
		for s in straights:
			if not reserved.has(s.cell):
				cells.append(s.cell)
		cells.append_array(room_cells)
		cells.append_array(rock_cells)
		for c in cells:
			if reserved.has(c):
				continue
			for d in TileCatalog.DIRS:
				if not used.has(c + TileCatalog.DIR_VEC[d]) and rng.randf() < p.open_share:
					open_edges.append({"x": c.x, "y": level_of[c], "z": c.y, "d": d})

	## Three torches (the Quest light budget): tee, middle of the fairway, cup.
	func _torches() -> void:
		var picks := [tiles[0], tiles[tiles.size() / 2], tiles[tiles.size() - 1]]
		for t in picks:
			if t.t == "ramp":
				t = tiles[0]
			var c := Vector2i(t.x, t.z)
			var corner := Vector2(-0.9, 0.9)
			for d in [Vector2(-0.9, 0.9), Vector2(0.9, 0.9), Vector2(0.9, -0.9), Vector2(-0.9, -0.9)]:
				if _corner_walled(c, d):
					corner = d
					break
			objects.append({"type": "torch", "x": c.x, "y": t.y, "z": c.y, "r": 0, "params": {"offset": [corner.x, corner.y]}})

	## Both sides meeting at this cell corner lead off the fairway (so a torch
	## there stands on a rail corner, not in the ball's way).
	func _corner_walled(c: Vector2i, d: Vector2) -> bool:
		var dx := "e" if d.x > 0 else "w"
		var dz := "s" if d.y > 0 else "n"
		for side in [dx, dz]:
			if used.has(c + TileCatalog.DIR_VEC[side]):
				return false
		return true

	func to_hole() -> HoleData:
		var h := HoleData.new()
		h.theme = "dungeon"
		h.enclosure = "indoor"
		if String(prof.get("theme", "")) != "":
			h.theme = String(prof.theme)
			h.enclosure = "open_sky"   # a chapter's own look is out of doors so far (yule)
		for t in tiles:
			h.add_tile(t.t, t.x, t.y, t.z, t.r)
		for o in objects:
			h.add_object(o.type, o.x, o.y, o.z, o.r, o.params)
		for e in open_edges:
			h.add_open_edge(e.x, e.y, e.z, e.d)
		if not placed_pieces.is_empty():
			# The pieces' small floor, rails, edge toggles and objects.
			var ed := HoleEdit.new(h)
			for pp in placed_pieces:
				ed._put_clip(pp.rest, pp.at, pp.dy)
		if not plan.is_empty():
			HolePlans.lay_currents(self, h)
		if not snow_rects.is_empty():
			for q in snow_rects:
				h.add_snow_rect(q)
		elif float(prof.get("snow", 0.0)) > 0.0 and rng.randf() < float(prof.snow):
			_lay_snow(h)
		h.refresh()
		return h

	## Square, flat tiles fresh snow may lie on (it is drawn over the whole
	## floor cell, so never on curved or cut-corner tiles).
	const SNOW_TILES := ["straight", "plaza", "room_cup", "cup", "t_junction"]

	## Fresh snow, the four ways the design doc lists: a pad on the landing
	## side of every jump, the safe lane of a fork (the safe way is the slow
	## one), a dusting round the cup, and a band or two across plain
	## straights, some with a bare lane left along one rail. Never one long
	## unbroken stretch: a putt at the planner's top speed only gets about
	## 2.7 m through fresh snow. Every hole gets some.
	func _lay_snow(h: HoleData) -> void:
		var safe := {}
		for t in tiles:
			if String(t.t) in SNOW_TILES:
				safe[Vector2i(t.x, t.z)] = true
		var near := {}   # cells that already have snow or sit beside some
		var mark := func(c: Vector2i) -> void:
			for d in [Vector2i.ZERO, Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				near[c + d] = true
		for hint in snow_hints:
			match String(hint.k):
				"landing":
					if _snow_lane(h, safe, hint.cell, hint.h, -1.0, 0.6, -1.0, 1.0):
						mark.call(hint.cell)
				"landing_wall":
					var c: Vector2i = hint.cell
					var f := Vector2(TileCatalog.DIR_VEC[hint.h])
					var s := Vector2(-f.y, f.x)
					var a: Vector2 = Vector2(c) * TileCatalog.CELL + f * 0.15 - s
					var b: Vector2 = Vector2(c) * TileCatalog.CELL + f * 1.8 + s
					if _snow_world(h, safe, Rect2(a.min(b), (b - a).abs())) > 0:
						mark.call(c)
						mark.call(c + TileCatalog.DIR_VEC[hint.h])
				"lane":
					var cells: Array = hint.cells
					if cells.is_empty():
						continue
					var f := Vector2(TileCatalog.DIR_VEC[hint.h])
					var s := Vector2(-f.y, f.x)
					var mid: Vector2 = (Vector2(cells[0]) + Vector2(cells[-1])) / 2.0 * TileCatalog.CELL
					var half := minf(cells.size() * TileCatalog.CELL / 2.0, 1.5)
					var a: Vector2 = mid - f * half - s
					var b: Vector2 = mid + f * half + s
					if _snow_world(h, safe, Rect2(a.min(b), (b - a).abs())) > 0:
						for c in cells:
							mark.call(c)
				"cup_room":
					if rng.randf() < 0.6:
						var mid: Vector2 = Vector2(hint.cell) * TileCatalog.CELL
						if _snow_world(h, safe, Rect2(mid - Vector2.ONE * 1.6, Vector2.ONE * 3.2)) > 0:
							mark.call(hint.cell)
				"cup_end":
					if rng.randf() < 0.5 and _snow_lane(h, safe, hint.cell, hint.h, -1.0, 0.5, -1.0, 1.0):
						mark.call(hint.cell)
		# Bands across plain straights, away from the snow already down.
		var plain: Array = straights.filter(func(st): return String(tiles[st.tile].t) == "straight" and st.cell != Vector2i.ZERO)
		_shuffle(plain)
		var bands := 1 + (1 if rng.randf() < 0.45 else 0)
		if h.snow.size() >= 3:
			bands -= 1
		for st in plain:
			if bands <= 0:
				break
			if near.has(st.cell):
				continue
			var done := false
			if rng.randf() < 0.4:
				# The whole cell, with a bare lane 0.6 m wide along one rail.
				var side := 1.0 if rng.randf() < 0.5 else -1.0
				done = _snow_lane(h, safe, st.cell, st.heading, -1.0, 1.0, -1.0 * side, 0.2 * side)
			else:
				var deep := rng.randf_range(1.0, 1.4)
				var at := rng.randf_range(-1.0, 1.0 - deep)
				done = _snow_lane(h, safe, st.cell, st.heading, at, at + deep, -1.0, 1.0)
			if done:
				mark.call(st.cell)
				bands -= 1
		if h.snow.is_empty():
			# Nothing fitted (a hole of rooms and curves): a band on any straight.
			for st in straights:
				if st.cell != Vector2i.ZERO and _snow_lane(h, safe, st.cell, st.heading, -0.6, 0.6, -1.0, 1.0):
					break
		if h.snow.is_empty():
			var any: Array = safe.keys()
			any.sort()
			for c: Vector2i in any:
				if c != Vector2i.ZERO and _snow_world(h, safe, Rect2(Vector2(c) * TileCatalog.CELL - Vector2.ONE * 0.7, Vector2.ONE * 1.4)) > 0:
					break

	## Snow on cell `c` of a lane heading `hd`: from `a0` to `a1` along it and
	## `s0` to `s1` across (metres from the cell's middle). False when the
	## cell's tile cannot take snow.
	func _snow_lane(h: HoleData, safe: Dictionary, c: Vector2i, hd: String, a0: float, a1: float, s0: float, s1: float) -> bool:
		if not safe.has(c):
			return false
		var f := Vector2(TileCatalog.DIR_VEC[hd])
		var s := Vector2(-f.y, f.x)
		var a: Vector2 = Vector2(c) * TileCatalog.CELL + f * a0 + s * s0
		var b: Vector2 = Vector2(c) * TileCatalog.CELL + f * a1 + s * s1
		return _snow_world(h, safe, Rect2(a.min(b), (b - a).abs())) > 0

	## Snow over `rect` (hole metres), cut to the cells that can take it.
	## Returns how many patches were laid.
	func _snow_world(h: HoleData, safe: Dictionary, rect: Rect2) -> int:
		var n := 0
		var half := TileCatalog.CELL / 2.0
		for cx in range(floori((rect.position.x + half) / TileCatalog.CELL), floori((rect.end.x + half) / TileCatalog.CELL) + 1):
			for cz in range(floori((rect.position.y + half) / TileCatalog.CELL), floori((rect.end.y + half) / TileCatalog.CELL) + 1):
				var c := Vector2i(cx, cz)
				if not safe.has(c):
					continue
				var part := rect.intersection(Rect2(Vector2(c) * TileCatalog.CELL - Vector2.ONE * half, Vector2.ONE * TileCatalog.CELL))
				if part.size.x >= 0.2 and part.size.y >= 0.2:
					h.add_snow_rect(part)
					n += 1
		return n
