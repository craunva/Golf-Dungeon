class_name RunDirector
extends Node
## Drives a RunState: makes the holes (the next one on a thread while the
## current one is played), records each finished hole, counts down to the
## next one, and moves the party there. Lives at /root/Run, beside the hole
## scenes rather than in them, so the run survives scene changes. Solo and
## the co-op host have one; co-op clients only get RunState copies (in
## NetSession.run).
##
## Moving to the next hole is one swappable step, `advance`. Today it loads
## the hole as a fresh main.tscn (solo) or starts the next match (co-op,
## which reloads main.tscn on every machine). When a chapter's holes become
## one walkable dungeon space, `advance` becomes "walk to the next tee" and
## nothing else here changes.

const NODE_NAME := "Run"
const GAME_SCENE := "res://main.tscn"
## Seconds between finishing a hole and the next one starting (Enter skips).
static var next_delay := 5.0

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
var _thread: Thread
var _thread_index := -1


## Start a new run (replacing any old one) and return its director. Call
## `start()` on it to make the first hole and go there.
static func begin(tree: SceneTree, mode: String, entries: Array, net: NetSession = null,
		run_seed := -1, length := RunState.LENGTH) -> RunDirector:
	stop(tree)
	var d := RunDirector.new()
	d.name = NODE_NAME
	d.state = RunState.new()
	d.state.setup(mode, entries, run_seed if run_seed >= 0 else randi(), length)
	d.session = net
	if net:
		net.run = d.state
	tree.root.add_child(d)
	return d


static func current(tree: SceneTree) -> RunDirector:
	var n := tree.root.get_node_or_null(NODE_NAME) as RunDirector
	return n if n and not n.is_queued_for_deletion() else null


## End the run (leaving it, or after the scoreboard).
static func stop(tree: SceneTree) -> void:
	var d := current(tree)
	if d:
		d._wait_thread()
		if d.session and d.session.run == d.state:
			d.session.run = null
		d.name = "RunEnded"
		d.queue_free()


func _ready() -> void:
	if not advance.is_valid():
		advance = load_hole_scene


## Make the first hole and go there.
func start() -> void:
	await _go_to(0)


## The current hole is finished (CombatPlay calls this on solo and the host).
func hole_finished(rules: CombatRules) -> void:
	if not state.record_hole(rules):
		return
	next_in = -1.0 if state.over else next_delay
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
	if state.holes[i] == null:
		state.holes[i] = await _make(i)
	busy = false
	if state.holes[i] == null:
		push_error("Run: could not make hole %d" % (i + 1))
		return
	advance.call(state.holes[i])
	_prefetch(i + 1)


## Today's `advance`: load main.tscn with the hole (it asks us for it in
## `_load_hole`), or in co-op start the next match with everyone's carried
## hearts.
func load_hole_scene(_h: HoleData) -> void:
	if session:
		var entries: Array = []
		for id in session.join_order:
			entries.append(state.entry(id, session.player_name(id)))
		session.start_match(state.current_hole(), true, entries)
	else:
		var tree := get_tree()
		VRFade.change(tree, func(): tree.change_scene_to_file.call_deferred(GAME_SCENE))   # black in VR


func _make(i: int) -> HoleData:
	if hole_source.is_valid():
		return hole_source.call(i)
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
	_start_thread(i)


func _start_thread(i: int) -> void:
	_wait_thread()
	var s := state.seed
	var d := state.difficulty_for(i)
	var p := state.progress_for(i)
	var n := state.length
	_thread = Thread.new()
	_thread_index = i
	_thread.start(func():
		var h := RunState.make_hole(s, i, d, p, n)
		if h:
			HoleBuilder.bake_floor(h)   # its floor too, off the main thread (load hitch)
		return h)


func _take_thread() -> HoleData:
	var h: HoleData = _thread.wait_to_finish()
	_thread = null
	_thread_index = -1
	if h:
		HoleBuilder.release_bake(h)
	return h


func _wait_thread() -> void:
	if _thread:
		var i := _thread_index
		var h := _take_thread()
		if state and i >= 0 and i < state.holes.size() and state.holes[i] == null:
			state.holes[i] = h


func _process(delta: float) -> void:
	if _thread and not _thread.is_alive() and _thread_index >= 0:
		_wait_thread()   # the prefetched hole is ready: keep it
	if next_in >= 0.0:
		next_in -= delta
		if next_in < 0.0:
			next_hole()


func _exit_tree() -> void:
	_wait_thread()
