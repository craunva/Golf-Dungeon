class_name RunDirector
extends Node
## Drives a RunState: makes the holes (the next one on a thread while the
## current one is played), records each finished hole, counts down to the
## next one, and moves the party there. Lives at /root/Run, beside the hole
## scenes rather than in them, so the run survives scene changes. Solo and
## the co-op host have one; co-op clients only get RunState copies (in
## NetSession.run).
##
## Moving to the next hole is one swappable step, `advance`. In a connected
## run (`walkable`, the default since 2026-12-02) the holes sit in one space
## (`chapter`, a ChapterLayout) and `advance` is walk_on: the first hole loads
## main.tscn, every later one is switched in place and the party walks from
## the cup to the next tee. With `walkable` off it is load_hole_scene: every
## hole is a fresh main.tscn (solo) or match (co-op reloads it everywhere).

const NODE_NAME := "Run"
const GAME_SCENE := "res://main.tscn"
## Seconds between finishing a hole and the next one starting (Enter skips).
static var next_delay := 5.0
## Connected runs: the run's holes in one walkable space (see above).
static var walkable := true

signal changed

var state: RunState
## Co-op host: the match connection. Null in solo.
var session: NetSession
## func(h: HoleData) -> void: takes the party to hole `h` (see above).
var advance: Callable
## func(i: int) -> HoleData: makes hole i. Default: RunState.make_hole on a
## thread. Tests swap in hand-made holes.
var hole_source: Callable
## Seconds left before the next hole starts (-1: not counting).
var next_in := -1.0
## True while a hole is being made and the party waits for it.
var busy := false
## The connected run's layout (null when not walkable). Holes are placed in
## it as they are made, in order, so the next one is always known (built and
## seen across the gap while the current one is played).
var chapter: ChapterLayout
## Scene to go back to when the run is left or over ("" = the hole menu);
## the chapter map's test play comes back to the map.
var return_scene := ""
var _thread: Thread
var _thread_index := -1
## A hole whose background make gave nothing (no hole, or no place for it).
var _failed := -1
## Generated scenery (ChapterLayout.scenery) is built on its own thread, one
## plan at a time, as soon as its holes are placed.
var _scenery_thread: Thread
var _scenery_id := ""
## Holes per mound in the scenery prototype (begin's `mound`).
const MOUND_HOLES := 3


## Start a new run (replacing any old one) and return its director. Call
## `start()` on it to make the first hole and go there.
## With `chapter_def` it is a campaign chapter: its random holes, then its
## handcrafted ones (`length` is ignored).
##
## `mound` (scenery prototype, 2026-12-11): 3 random holes in a generated
## burial mound, then a 4th outside on the surface (MoundPlan).
static func begin(tree: SceneTree, mode: String, entries: Array, net: NetSession = null,
		run_seed := -1, length := RunState.LENGTH, chapter_def: ChapterDef = null, mound := false) -> RunDirector:
	stop(tree)
	var d := RunDirector.new()
	d.name = NODE_NAME
	d.state = RunState.new()
	var s := run_seed if run_seed >= 0 else randi()
	if chapter_def:
		d.state.setup_chapter(chapter_def, mode, entries, s)
	elif mound:
		d.state.setup(mode, entries, s, MOUND_HOLES + 1)
		d.state.title = "Barrow mound (prototype)"
		d.state.difficulty_range = Vector2i(1, 3)   # GUESS: small holes so the room stays small
		d.state.progress_range = Vector2(0.0, 0.3)
	else:
		d.state.setup(mode, entries, s, length)
	d.session = net
	if walkable:
		d.chapter = layout_for(chapter_def, d.state.length) if chapter_def else ChapterLayout.new()
		if mound:
			var g: Array = []
			for k in MOUND_HOLES:
				g.append(k)
			d.chapter.mound_groups = [g]
	if net:
		net.run = d.state
		net.chapter = d.chapter
	tree.root.add_child(d)
	return d


## The empty layout of a chapter's run of `length` holes: its scenery, and its
## handcrafted holes' places.
static func layout_for(chapter_def: ChapterDef, length: int) -> ChapterLayout:
	var c := ChapterLayout.new()
	c.theme = chapter_def.theme
	# Handcrafted holes laid out in the chapter map go where Casey put them.
	var plan := chapter_def.arranged_plan()
	if not plan.is_empty():
		c.set_arranged(chapter_def.random_holes, plan)
		c.course = chapter_def.course
		c.block_theme = chapter_def.course_theme
	# The random half in barrows (Casey, 2026-12-13): mound, outdoor
	# hole, mound, outdoor hole, the chieftain's barrow.
	c.mound_groups = MoundPlan.chain_groups(chapter_def.random_holes)
	if chapter_def.scenery == "forest":
		# The Longest Night: no barrows, one snowy forest round every hole.
		c.mound_groups = []
		c.forest = true
		c.forest_last = length - 1
		if chapter_def.random_holes < length:
			c.village_from = chapter_def.random_holes   # the handcrafted half
	elif chapter_def.scenery == "open":
		# Holes under the open sky with nothing round them.
		c.mound_groups = []
	elif chapter_def.scenery == "reef":
		# Chapter 2: every hole on its own floating rock (ReefPlan).
		c.mound_groups = []
		c.reef = true
	elif chapter_def.scenery == "forge":
		# Chapter 5: every hole on a block of basalt in the molten lake.
		c.mound_groups = []
		c.reef = true
		c.forge = true
	return c


static func current(tree: SceneTree) -> RunDirector:
	var n := tree.root.get_node_or_null(NODE_NAME) as RunDirector
	return n if n and not n.is_queued_for_deletion() else null


## End the run (leaving it, or after the scoreboard).
static func stop(tree: SceneTree) -> void:
	var d := current(tree)
	if d:
		d._wait_thread()
		d._wait_scenery()
		if d.session and d.session.run == d.state:
			d.session.run = null
			d.session.chapter = null
		d.name = "RunEnded"
		d.queue_free()


func _ready() -> void:
	if not advance.is_valid():
		advance = walk_on if chapter else load_hole_scene


## Make the first hole and go there.
func start() -> void:
	await _go_to(0)


## The current hole is finished (CombatPlay calls this on solo and the host).
func hole_finished(rules: CombatRules) -> void:
	if not state.record_hole(rules):
		return
	next_in = -1.0 if state.over else next_delay
	if state.over and not state.wiped and state.is_chapter():
		ChapterDef.mark_cleared(state.chapter_id)   # cleansed: open for quick play
	changed.emit()
	if session:
		session.broadcast_state()


## Go to the next hole now (Enter, or the countdown ran out).
func next_hole() -> void:
	if busy or state.over or not state.next():
		return
	next_in = -1.0
	await _go_to(state.index)


func _go_to(i: int) -> void:
	busy = true
	changed.emit()
	# A connected run also needs the next hole: it is built beside this one,
	# and a mound needs every hole of its group before it can stand.
	for k in _needed(i):
		if k < state.length and state.holes[k] == null:
			state.holes[k] = await _make(k)
	if chapter:
		await _scenery_ready(i)
	busy = false
	if state.holes[i] == null:
		push_error("Run: could not make hole %d" % (i + 1))
		return
	advance.call(state.holes[i])
	# The next hole not made yet (a mound's group may have made several).
	var nxt := i + 1
	while nxt < state.length and state.holes[nxt] != null:
		nxt += 1
	_prefetch(nxt)


## Connected run's `advance`: the first hole loads main.tscn (in co-op the
## first match start), later holes are switched in place (main.move_to_hole;
## co-op: start_match with the chapter, which tells every machine) and the
## party walks over.
func walk_on(_h: HoleData) -> void:
	var i := state.index
	if session:
		var entries: Array = []
		for id in session.join_order:
			entries.append(state.entry(id, session.player_name(id)))
		session.start_match(state.current_hole(), entries, i)
		return
	var tree := get_tree()
	var game := tree.current_scene
	if i > 0 and game and game.has_method("move_to_hole") and game.get("chapter") == chapter:
		game.move_to_hole(i)
	else:
		VRFade.change(tree, func(): tree.change_scene_to_file.call_deferred(GAME_SCENE))


## Today's `advance`: load main.tscn with the hole (it asks us for it in
## `_load_hole`), or in co-op start the next match with everyone's carried
## hearts.
func load_hole_scene(_h: HoleData) -> void:
	if session:
		var entries: Array = []
		for id in session.join_order:
			entries.append(state.entry(id, session.player_name(id)))
		session.start_match(state.current_hole(), entries)
	else:
		var tree := get_tree()
		VRFade.change(tree, func(): tree.change_scene_to_file.call_deferred(GAME_SCENE))   # black in VR


## Holes that must be made (in order) before hole `i` is played.
func _needed(i: int) -> Array:
	if not chapter:
		return [i]
	var last := i + 1
	if chapter.forest:
		# The ground round a hole waits for the hole after it (where the
		# path goes), and the next hole's ground is in view from this one.
		last = mini(i + 2, state.length - 1)
	for g in chapter.mound_groups:
		# An outdoor hole's ground waits for the barrow dug in beside it.
		if g.has(i) or g.has(i + 1) or int(g[0]) == i + 2:
			last = maxi(last, int(g[-1]))
	return range(i, last + 1)


## Waits until the scenery round holes i - 1 .. i + 1 is built (normally it
## was built on its thread while an earlier hole was played).
func _scenery_ready(i: int) -> void:
	while true:
		var missing := false
		for e in chapter.scenery_near(i):
			if not chapter.scenery_built.has(e.id):
				missing = true
		if not missing:
			return
		_pump_scenery()
		await get_tree().process_frame


## Collects a finished scenery build and starts the next one needed.
func _pump_scenery() -> void:
	if _scenery_thread and not _scenery_thread.is_alive():
		_wait_scenery()
	if _scenery_thread or chapter == null:
		return
	for e in chapter.scenery:
		if not chapter.scenery_fresh(e):
			_scenery_id = e.id
			_scenery_thread = Thread.new()
			_scenery_thread.start(MoundBuilder.build.bind(chapter.build_input(e)))
			return


func _wait_scenery() -> void:
	if _scenery_thread:
		var got: Variant = ThreadJoin.wait(_scenery_thread)
		_scenery_thread = null
		if got is Dictionary and chapter:
			chapter.scenery_built[_scenery_id] = got
		_scenery_id = ""


func _make(i: int) -> HoleData:
	if hole_source.is_valid():
		var h: HoleData = hole_source.call(i)
		return chapter.place_next(h) if chapter and h else h
	if _thread_index != i:
		_start_thread(i)
	# _process may collect the finished thread into state.holes meanwhile.
	while _thread and _thread_index == i and _thread.is_alive():
		await get_tree().process_frame
	if _thread and _thread_index == i:
		return _take_thread()
	return state.holes[i]


func _prefetch(i: int) -> void:
	if i >= state.length or state.holes[i] != null or hole_source.is_valid():
		return
	if chapter and chapter.size() != i:
		return   # holes are placed in order
	if _thread and _thread_index == i:
		# Already being made (the background thread keeps making holes ahead, and the
		# step to the next hole asks for the first one missing: often this very one).
		# Starting it again first collected the running thread and then made the hole
		# a second time, so it stood in the run twice and every later hole was one
		# place out (found 2026-12-21).
		return
	_start_thread(i)


func _start_thread(i: int) -> void:
	_wait_thread()
	var s := state.seed
	var d := state.difficulty_for(i)
	var p := state.progress_for(i)
	var n := state.length
	var polished := state.is_polished(i)
	var path := state.polished_path(i)
	var plan := chapter.copy() if chapter else null   # the thread places it on a copy
	var opts := state.gen_options()
	_thread = Thread.new()
	_thread_index = i
	_thread.start(func() -> Variant:
		var h := RunState.make_polished(path, s, i, d, p, n, opts) if polished else RunState.make_hole(s, i, d, p, n, opts)
		if h == null:
			return null
		var placed: Variant = null
		if plan:
			placed = place(plan, h, polished, func(again: int) -> HoleData: return RunState.make_hole(s, i, d, p, n, opts, again))
			if placed == null:
				return null
			h = placed.hole
		HoleBuilder.bake_floor(h)   # its floor too, off the main thread (load hitch)
		var kinds := []
		var looks: Dictionary = HoleTheme.get_theme(h.theme).enemy_looks
		for o in h.objects:
			var wears := String(looks.get(o.type, o.type))   # the picture it will wear in this theme
			if HoleBuilder.ENEMY_TYPES.has(o.type) and not kinds.has(wears):
				kinds.append(wears)
		Cutout.prepare(kinds)   # and its enemies' pictures
		return placed if placed != null else h)


## ChapterLayout.plan_next for a run, which must go on: when `h` fits nowhere,
## other holes are tried (`another`: func(again: int) -> HoleData), and at last
## it goes past everything, without a walk. A handcrafted hole is not swapped.
static func place(plan: ChapterLayout, h: HoleData, polished: bool, another: Callable) -> Variant:
	var placed: Variant = plan.plan_next(h)
	for again in range(1, 1 if polished else 4):
		if placed != null:
			break
		var other: HoleData = another.call(again)
		if other:
			placed = plan.plan_next(other)
	if placed == null:
		push_warning("Run: no room for hole %d by a walk, the party is set down on its tee" % (plan.size() + 1))
		placed = plan.plan_next(h, true)
	return placed


func _take_thread() -> HoleData:
	var got: Variant = ThreadJoin.wait(_thread)
	_thread = null
	_thread_index = -1
	var h: HoleData = null
	if got is Dictionary:
		chapter.add(got)   # a connected run: keep where it was placed
		h = got.hole
	else:
		h = got
	if h:
		HoleBuilder.release_bake(h)
	return h


func _wait_thread() -> void:
	if _thread:
		var i := _thread_index
		var h := _take_thread()
		if state and i >= 0 and i < state.holes.size() and state.holes[i] == null:
			state.holes[i] = h
			if h == null:
				_failed = i   # never made again in the background (it would loop)


func _process(delta: float) -> void:
	if _thread and not _thread.is_alive() and _thread_index >= 0:
		_wait_thread()   # the prefetched hole is ready: keep it
		# A barrow needs its whole group before the next walk: keep going
		# in the background rather than at the walk (a 3 s wait, 2026-12-13).
		# Not only the holes the next walk needs: a chapter's later random
		# holes take 1 to 4 s each and the walk to the finale's barrow needs
		# four of them, more than a quick hole gives (2026-12-21), so the
		# thread keeps making holes in order until the chapter has them all.
		if chapter and state and not busy and chapter.size() != _failed:
			_prefetch(chapter.size())
	if chapter and not chapter.scenery.is_empty():
		_pump_scenery()
	if next_in >= 0.0:
		next_in -= delta
		if next_in < 0.0:
			next_hole()


func _exit_tree() -> void:
	_wait_thread()
	_wait_scenery()
