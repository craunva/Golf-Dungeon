class_name RunState
extends RefCounted
## A run of random holes (combat phase 2, step 1, Casey 2026-12-01): 9 holes
## in a row, hearts carried from hole to hole, holes getting harder as the run
## goes on, a wipe ends the run, a scoreboard at the end. Solo or LAN co-op.
##
## Plain data with no nodes or scenes, so it lives on while hole scenes come
## and go. Later the 9 random holes of a chapter will sit in one walkable
## dungeon space; this object does not care how the party gets from one hole
## to the next (RunDirector.advance does that).
##
## Who changes it: RunDirector (solo, or the co-op host). Clients get
## `to_dict()` copies inside the host's state broadcasts.

const LENGTH := 9
## Start choice: hearts for the whole run (Casey: Easy 5, Normal 3, Hard 1).
const MODES := {"easy": 5, "normal": 3, "hard": 1}
const MODE_NAMES := {"easy": "Easy", "normal": "Normal", "hard": "Hard"}

var mode := "normal"
var start_hearts := 3
var length := LENGTH
var seed := 0
## The hole being played (0-based).
var index := 0
## HoleData by index, made as the run needs them (host and solo only; not
## sent: clients get each hole from the match start).
var holes: Array = []
## One per golfer: {id, name, hearts, max_hearts, gone}
var players: Array[Dictionary] = []
## One per finished hole: {name, par, difficulty, enemies, wiped,
##  scores: {id: {strokes, hearts, holed, cleared, picked_up, fallen, gone}}}
var results: Array[Dictionary] = []
var over := false
var wiped := false
## Campaign chapter (ChapterDef, 2026-12-10): the first `random_count` holes
## are generated, the rest are the chapter's handcrafted holes (`polished`
## paths, "" = placeholder). A plain run has no chapter and all holes random.
var chapter_id := ""
var title := ""
var random_count := LENGTH
var polished: Array[String] = []
var difficulty_range := Vector2i(HoleGenerator.MIN_DIFFICULTY, HoleGenerator.MAX_DIFFICULTY)
var progress_range := Vector2(0.0, 1.0)
## The chapter's generator profile ({} = the default; HoleGenerator.profile_from).
var gen_profile := {}


func setup(mode_name: String, entries: Array, run_seed: int, run_length := LENGTH) -> void:
	mode = mode_name if MODES.has(mode_name) else "normal"
	start_hearts = MODES[mode]
	length = maxi(1, run_length)
	seed = run_seed
	index = 0
	holes.clear()
	holes.resize(length)
	results.clear()
	players.clear()
	for e in entries:
		players.append({"id": int(e.id), "name": String(e.name), "hearts": start_hearts,
				"max_hearts": start_hearts, "gone": false})
	over = false
	wiped = false
	random_count = length
	polished.clear()
	chapter_id = ""
	title = ""
	difficulty_range = Vector2i(HoleGenerator.MIN_DIFFICULTY, HoleGenerator.MAX_DIFFICULTY)
	progress_range = Vector2(0.0, 1.0)
	gen_profile = {}


## A chapter: its random holes, then its handcrafted ones (18 in all).
func setup_chapter(c: ChapterDef, mode_name: String, entries: Array, run_seed: int) -> void:
	setup(mode_name, entries, run_seed, c.random_holes + c.holes.size())
	random_count = c.random_holes
	polished = c.holes.duplicate()
	chapter_id = c.id
	title = c.title
	number_offset = c.number_offset
	difficulty_range = c.difficulty
	progress_range = c.progress
	gen_profile = c.generator.duplicate(true)


func is_chapter() -> bool:
	return chapter_id != ""


## A chapter's practice run (the back nine, its last hole): holes keep
## their chapter numbers (Casey 2026-12-18).
var number_offset := 0


func is_practice() -> bool:
	return number_offset > 0


## Hole `i`'s number as golfers know it (18 for hole 18 alone).
func hole_number(i: int) -> int:
	return i + 1 + number_offset


## True for a chapter's handcrafted holes (the second half).
func is_polished(i: int) -> bool:
	return i >= random_count and i - random_count < polished.size()


## The file of handcrafted hole `i` ("" for a placeholder or a random hole).
func polished_path(i: int) -> String:
	return polished[i - random_count] if is_polished(i) else ""


## Random holes ramp from difficulty 1 to 5 across the run (GUESS: 1 1 2 2
## 3 3 4 4 5; a chapter uses its own range). A chapter's handcrafted holes
## (and their placeholders) count as the top of the range.
func difficulty_for(i: int) -> int:
	var span := difficulty_range.y - difficulty_range.x
	var k := clampi(i, 0, maxi(0, random_count - 1))
	return difficulty_range.x + (k * span) / maxi(1, random_count - 1)


## How far through the run, standing in for campaign progress (the generator
## uses it to decide the enemies: few at the start, more at the end).
func progress_for(i: int) -> float:
	var t := float(clampi(i, 0, maxi(0, random_count - 1))) / maxi(1, random_count - 1)
	return lerpf(progress_range.x, progress_range.y, t)


## Hole `i` of a run, rule-checked by the generator (not bot-checked: the
## lobby's random holes skip the bot too). Only reads values, so it can run
## on a thread. `opts` goes to the generator ({profile, players}). `again`
## makes another hole for the same place (the first did not fit there). When
## nothing comes of it, an easier one: a run must never stop here.
static func make_hole(run_seed: int, i: int, difficulty: int, progress: float, run_length: int, opts := {}, again := 0) -> HoleData:
	for k in 4 + difficulty:
		var easier := maxi(HoleGenerator.MIN_DIFFICULTY, difficulty - maxi(0, k - 3))
		var h := HoleGenerator.generate(easier, hash([run_seed, i, k + again * 100]), HoleGenerator.DEFAULT_ATTEMPTS, progress, null, false,
				HolePlans.options(opts, run_seed, i, k + again))
		if h:
			h.hole_name = "Hole %d of %d" % [i + 1, run_length]
			return h
	return null


## Handcrafted hole `i` of a chapter from its file, keeping its own name and
## the par saved in it. A missing or broken file (or an empty slot) gives a
## generated placeholder, named so, so the chapter still plays. Thread-safe.
static func make_polished(path: String, run_seed: int, i: int, difficulty: int, progress: float, run_length: int, opts := {}) -> HoleData:
	if path != "" and FileAccess.file_exists(path):
		var h := HoleData.load_json(path)
		if h and HoleValidator.check(h, false).ok:
			return h
	var p := make_hole(run_seed, i, difficulty, progress, run_length, opts)
	if p:
		p.hole_name = "Placeholder (hole %d of %d)" % [i + 1, run_length]
	return p


## What the generator needs to know about this run: the chapter's profile
## and how many golfers play (co-op holes are made tougher).
func gen_options() -> Dictionary:
	return {"profile": gen_profile, "players": maxi(1, players.size())}


func current_hole() -> HoleData:
	return holes[index] if index < holes.size() else null


func player(id: int) -> Dictionary:
	for p in players:
		if p.id == id:
			return p
	return {}


## Late join: a golfer the run does not know yet starts with full hearts.
func add_player(id: int, name: String) -> void:
	if player(id).is_empty():
		players.append({"id": id, "name": name, "hearts": start_hearts, "max_hearts": start_hearts, "gone": false})


## Rejoin: golfer `old_id` is back as `new_id`; their hearts and scores so far follow them.
func rename_player(old_id: int, new_id: int) -> void:
	var p := player(old_id)
	if p.is_empty() or not player(new_id).is_empty():
		return
	p.id = new_id
	p.gone = false
	for r in results:
		if (r.scores as Dictionary).has(old_id):
			r.scores[new_id] = r.scores[old_id]
			r.scores.erase(old_id)


## What a golfer starts the current hole with, for CombatRules.setup:
## {id, name, hearts, max_hearts}. Someone the run does not know starts fresh.
func entry(id: int, name: String) -> Dictionary:
	var p := player(id)
	return {"id": id, "name": name, "hearts": int(p.get("hearts", start_hearts)),
			"max_hearts": int(p.get("max_hearts", start_hearts))}


## The current hole is finished (CombatRules in PHASE_FINISHED): keep the
## scores and carry the hearts. A golfer who fell while the others carried on
## comes back for the next hole with 1 heart (GUESS, like a revive). A wipe
## ends the run, and so does the last hole. False if already recorded.
func record_hole(rules: CombatRules, difficulty := 0) -> bool:
	if over or results.size() != index or not rules.is_finished():
		return false
	var scores := {}
	for rp in rules.players:
		var p := player(int(rp.id))
		scores[int(rp.id)] = {"strokes": int(rp.strokes), "hearts": int(rp.hearts), "holed": bool(rp.holed),
				"cleared": bool(rp.cleared), "picked_up": bool(rp.picked_up), "fallen": bool(rp.fallen),
				"gone": bool(rp.gone)}
		if p.is_empty():
			continue
		if rp.gone:
			p.gone = true
		else:
			p.hearts = 1 if rp.fallen and not rules.wiped else int(rp.hearts)
			p.max_hearts = int(rp.max_hearts)
	var h := current_hole()
	results.append({"name": h.hole_name if h else "Hole %d" % (index + 1), "par": rules.par,
			"difficulty": difficulty if difficulty > 0 else difficulty_for(index),
			"enemies": rules.enemies.size(), "wiped": rules.wiped, "scores": scores, "no_par": rules is BossFight,
			"polished": is_polished(index)})
	if rules.wiped:
		over = true
		wiped = true
	elif index >= length - 1:
		over = true
	return true


## Move on to the next hole (after record_hole).
func next() -> bool:
	if over or results.size() <= index:
		return false
	index += 1
	return true


## {strokes, par, holes} over the finished holes for golfer `id`.
func totals(id: int) -> Dictionary:
	var t := {"strokes": 0, "par": 0, "holes": 0}
	for r in results:
		var s: Dictionary = r.scores.get(id, {})
		if s.is_empty() or s.gone or r.get("no_par", false):
			continue   # a boss hole's strokes are on the card, not scored against par
		t.strokes += int(s.strokes)
		t.par += int(r.par)
		t.holes += 1
	return t


## A hole's par on the card: "-" for a boss hole (no par, Casey 2026-12-18).
static func par_cell(r: Dictionary) -> String:
	return "-" if r.get("no_par", false) else str(r.par)


static func over_par_text(d: int) -> String:
	return "even" if d == 0 else ("%+d" % d)


## One line for the HUD: mode (or chapter) and the hole count.
func header() -> String:
	if is_practice():
		var n := hole_number(mini(index, length - 1))
		return "%s  ·  hole %d" % [title, n] if length == 1 else \
				"%s  ·  hole %d (%d of %d)" % [title, n, mini(index + 1, length), length]
	if is_chapter():
		return "%s  ·  hole %d of %d" % [title, mini(index + 1, length), length]
	return "%s run  ·  hole %d of %d" % [MODE_NAMES[mode], mini(index + 1, length), length]


## The big line at the end: wiped, run complete or chapter cleansed.
func result_title() -> String:
	if wiped:
		return "Wiped out on hole %d" % results.size()
	if over and is_chapter():
		return "%s cleansed!" % title
	return "Run complete!" if over else "%d of %d holes played" % [results.size(), length]


## Strokes and par over holes `from` to `to` (exclusive) for golfer `id`:
## the scorecard's Out (1-9) and In (10-18).
func totals_between(id: int, from: int, to: int) -> Dictionary:
	var t := {"strokes": 0, "par": 0, "holes": 0}
	for i in range(from, mini(to, results.size())):
		var s: Dictionary = results[i].scores.get(id, {})
		if s.is_empty() or s.gone or results[i].get("no_par", false):
			continue
		t.strokes += int(s.strokes)
		t.par += int(results[i].par)
		t.holes += 1
	return t


## The whole run as text (VR, the help panel, tests): result, a line per
## hole, totals.
func scoreboard_text() -> String:
	var lines: Array[String] = []
	if over:
		lines.append("Wiped out on hole %d of %d" % [results.size(), length] if wiped
				else "%s  %d holes on %s" % [result_title(), length, MODE_NAMES[mode]])
	else:
		lines.append("%s: %d of %d holes played" % [title if is_chapter() else MODE_NAMES[mode] + " run",
				results.size(), length])
	if length > LENGTH:
		return "\n".join(lines + _compact_lines())
	for i in results.size():
		var r: Dictionary = results[i]
		var cells: Array[String] = []
		for p in players:
			var s: Dictionary = r.scores.get(p.id, {})
			cells.append("%s %s" % [p.name, _cell(s)])
		lines.append("Hole %d (par %s):  %s" % [hole_number(i), par_cell(r), ",  ".join(cells)])
	for p in players:
		var t := totals(p.id)
		lines.append("%s: %d strokes over %d holes (%s)  %s" % [p.name, t.strokes, t.holes,
				over_par_text(t.strokes - t.par), "left" if p.gone else CombatPlay.hearts_text(p.hearts, p.max_hearts)])
	return "\n".join(lines)


## An 18-hole card is too long for a line per hole (the VR label over the
## cup): one line of pars and one per golfer, split into Out and In.
func _compact_lines() -> Array[String]:
	var lines: Array[String] = []
	var halves := [[0, random_count], [random_count, length]]
	var pars: Array[String] = []
	for half in halves:
		var row: Array[String] = []
		for i in range(half[0], half[1]):
			row.append(par_cell(results[i]) if i < results.size() else "-")
		pars.append(" ".join(row))
	lines.append("Par:  %s  |  %s" % pars)
	for p in players:
		var cells: Array[String] = []
		for half in halves:
			var row: Array[String] = []
			for i in range(half[0], half[1]):
				row.append(_short(results[i].scores.get(p.id, {})) if i < results.size() else "-")
			var t := totals_between(p.id, half[0], half[1])
			cells.append("%s (%d)" % [" ".join(row), t.strokes])
		var all := totals(p.id)
		lines.append("%s:  %s  |  %s   = %d (%s)  %s" % [p.name, cells[0], cells[1], all.strokes,
				over_par_text(all.strokes - all.par), "left" if p.gone else CombatPlay.hearts_text(p.hearts, p.max_hearts)])
	return lines


## A short score cell for the scorecard: strokes, x when fell or left.
static func _short(s: Dictionary) -> String:
	if s.is_empty():
		return "-"
	if s.gone or s.fallen:
		return "x"
	return str(s.strokes)


## A score cell: strokes, with a mark for how the hole ended.
static func _cell(s: Dictionary) -> String:
	if s.is_empty():
		return "-"
	if s.gone:
		return "left"
	var mark := ""
	if s.fallen:
		mark = " (fell)"
	elif s.picked_up:
		mark = " (picked up)"
	elif s.cleared:
		mark = " (cleared)"
	return "%d%s" % [s.strokes, mark]


func to_dict() -> Dictionary:
	return {"mode": mode, "start_hearts": start_hearts, "length": length, "index": index,
			"players": players.duplicate(true), "results": results.duplicate(true), "over": over, "wiped": wiped,
			"chapter_id": chapter_id, "title": title, "random_count": random_count}


static func from_dict(d: Dictionary) -> RunState:
	var r := RunState.new()
	r.mode = String(d.get("mode", "normal"))
	r.start_hearts = int(d.get("start_hearts", 3))
	r.length = int(d.get("length", LENGTH))
	r.index = int(d.get("index", 0))
	for p in d.get("players", []):
		r.players.append((p as Dictionary).duplicate(true))
	for x in d.get("results", []):
		r.results.append((x as Dictionary).duplicate(true))
	r.over = bool(d.get("over", false))
	r.wiped = bool(d.get("wiped", false))
	r.chapter_id = String(d.get("chapter_id", ""))
	r.title = String(d.get("title", ""))
	r.random_count = int(d.get("random_count", r.length))
	return r
