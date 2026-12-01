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


## Holes ramp from difficulty 1 to 5 across the run (GUESS: 1 1 2 2 3 3 4 4 5).
func difficulty_for(i: int) -> int:
	var span := HoleGenerator.MAX_DIFFICULTY - HoleGenerator.MIN_DIFFICULTY
	return HoleGenerator.MIN_DIFFICULTY + (i * span) / maxi(1, length - 1)


## How far through the run, standing in for campaign progress (the generator
## uses it to decide the enemies: few at the start, more at the end).
func progress_for(i: int) -> float:
	return float(i) / maxi(1, length - 1)


## Hole `i` of a run, rule-checked by the generator (not bot-checked: the
## lobby's random holes skip the bot too). Only reads values, so it can run
## on a thread.
static func make_hole(run_seed: int, i: int, difficulty: int, progress: float, run_length: int) -> HoleData:
	for k in 4:
		var h := HoleGenerator.generate(difficulty, hash([run_seed, i, k]), HoleGenerator.DEFAULT_ATTEMPTS, progress)
		if h:
			h.hole_name = "Hole %d of %d" % [i + 1, run_length]
			return h
	return null


func current_hole() -> HoleData:
	return holes[index] if index < holes.size() else null


func player(id: int) -> Dictionary:
	for p in players:
		if p.id == id:
			return p
	return {}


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
			"enemies": rules.enemies.size(), "wiped": rules.wiped, "scores": scores})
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


func is_last() -> bool:
	return index >= length - 1


## {strokes, par, holes} over the finished holes for golfer `id`.
func totals(id: int) -> Dictionary:
	var t := {"strokes": 0, "par": 0, "holes": 0}
	for r in results:
		var s: Dictionary = r.scores.get(id, {})
		if s.is_empty() or s.gone:
			continue
		t.strokes += int(s.strokes)
		t.par += int(r.par)
		t.holes += 1
	return t


static func over_par_text(d: int) -> String:
	return "even" if d == 0 else ("%+d" % d)


## One line for the HUD: mode and the hole count.
func header() -> String:
	return "%s run  ·  hole %d of %d" % [MODE_NAMES[mode], mini(index + 1, length), length]


## The whole run as text (VR, the help panel, tests): result, a line per
## hole, totals.
func scoreboard_text() -> String:
	var lines: Array[String] = []
	if over:
		lines.append("Wiped out on hole %d of %d" % [results.size(), length] if wiped
				else "Run complete!  %d holes on %s" % [length, MODE_NAMES[mode]])
	else:
		lines.append("%s run: %d of %d holes played" % [MODE_NAMES[mode], results.size(), length])
	for i in results.size():
		var r: Dictionary = results[i]
		var cells: Array[String] = []
		for p in players:
			var s: Dictionary = r.scores.get(p.id, {})
			cells.append("%s %s" % [p.name, _cell(s)])
		lines.append("Hole %d (par %d):  %s" % [i + 1, r.par, ",  ".join(cells)])
	for p in players:
		var t := totals(p.id)
		lines.append("%s: %d strokes over %d holes (%s)  %s" % [p.name, t.strokes, t.holes,
				over_par_text(t.strokes - t.par), "left" if p.gone else CombatPlay.hearts_text(p.hearts, p.max_hearts)])
	return "\n".join(lines)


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
			"players": players.duplicate(true), "results": results.duplicate(true), "over": over, "wiped": wiped}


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
	return r
