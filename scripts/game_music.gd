class_name GameMusic
extends Node
## The music (Casey, 2026-12-23: mostly calm, to fit minigolf). One node at
## /root/Music that outlives scene changes, so a tune plays on from hole to
## hole and only changes with the place.
##
## A track is a few loops in res://audio/music, all exactly as long as each
## other. They start together and only their volumes move:
##   <track>_calm.ogg    always plays
##   <track>_combat.ogg  over it while there are enemies to fight on the hole
##   <track>_phase2.ogg, <track>_phase3.ogg   a boss's, one more with each
##                       stage of the fight (a wipe goes back to calm alone)
## Only the calm one is needed.
##
## To swap a tune, replace its files (same names), or point the place at
## another track in THEME_TRACKS / BOSS_TRACKS below. A new .ogg needs Loop
## on in its import settings (test_music checks).
##
## Nothing tells this node what to play: several times a second it looks at
## the scene that is on (`wanted`), which covers solo runs, co-op guests,
## holes switched in place and the hub without a call from each of them.
## main.gd and hole_menu.gd only make sure it exists (`ensure`).

const NODE_NAME := "Music"
const DIR := "res://audio/music/"
const HUB_TRACK := "mead_hall"
## By the theme of the hole being played (HoleTheme.id). Chapter 2 is two
## places with one tune.
const THEME_TRACKS := {
	"dungeon": "barrow", "reef": "ascent", "fleet": "ascent",
	"deep": "drowned_hall", "yule": "yulehaven",
	"forge": "barrow", "forge_hall": "barrow",   # borrowed until the forge has a tune of its own
}
const DEFAULT_TRACK := "barrow"
## The boss's own tune by the same themes, from reaching the tee. When the
## boss falls it goes back to its calm layer, and AFTER_BOSS seconds after the
## hole is done the chapter's tune takes over. While a boss's files are
## missing the chapter's tune plays on with the combat layer up. (The Drowned
## Hall has no boss.)
const BOSS_TRACKS := {
	"dungeon": "mound_king", "reef": "wind_eagle", "fleet": "wind_eagle", "yule": "prank_pile",
	"forge_hall": "mound_king",   # borrowed too
}
const AFTER_BOSS := 12.0
const LAYERS := ["_calm", "_combat", "_phase2", "_phase3"]

## Loudness under the effects (dB). GUESS until Casey has heard it in play.
const MUSIC_DB := -3.0
## The combat layer beside the calm one: a little back on ordinary combat
## holes, all the way up against a boss without a tune of its own. GUESS.
const COMBAT_DB := -3.0
const BOSS_DB := 0.0
## Seconds to fade a whole tune out or in, and the combat layer up or down.
const TRACK_OUT := 1.6
const TRACK_IN := 2.5
const COMBAT_IN := 3.0
const COMBAT_OUT := 5.0
## Seconds between looks at the scene.
const LOOK_EVERY := 0.2
const SILENT_DB := -80.0

## No music in headless runs (the test suites) unless a test asks for it.
static var headless_too := false

## The track playing now ("" = none yet) and what it should be.
var track := ""
var want := ""
## The volumes (0..1, linear) wanted for the layers over the calm one, and
## where their fades are.
var want_over: Array = []
var over: Array[float] = []
## 0..1: how far the whole tune is faded in.
var level := 0.0
var player: AudioStreamPlayer
var _sync: AudioStreamSynchronized
var _look := 0.0
var _loading: Array[String] = []
var _after := 0.0


## Makes the music node if there is none yet.
static func ensure(tree: SceneTree) -> GameMusic:
	if DisplayServer.get_name() == "headless" and not headless_too:
		return null
	var m := current(tree)
	if m == null:
		m = GameMusic.new()
		m.name = NODE_NAME
		tree.root.add_child.call_deferred(m)   # the root is busy while a scene loads
		tree.root.set_meta("music_node", m)
	return m


static func current(tree: SceneTree) -> GameMusic:
	var m: Variant = tree.root.get_meta("music_node") if tree.root.has_meta("music_node") else null
	return m if is_instance_valid(m) else null


## The files of a track, the calm one first; [] when it isn't there.
static func files(which: String) -> Array[String]:
	var out: Array[String] = []
	for layer in LAYERS:
		var path: String = DIR + which + layer + ".ogg"
		if which != "" and ResourceLoader.exists(path):
			out.append(path)
		elif layer == LAYERS[0]:
			break
	return out


## What scene `scene` calls for: {track, over: volumes (0..1) of the layers
## over the calm one, missing = 0, then: the track to go on to a while after
## (a beaten boss)}. {} = no change yet (the hole's rules are still on their way).
static func wanted(scene: Node) -> Dictionary:
	if scene == null:
		return {}
	if not scene.has_method("take_putt"):
		return {"track": HUB_TRACK, "over": []}   # menus, lobby, workshop
	if scene.practice:
		return {"track": HUB_TRACK, "over": []}   # the hall and its green
	var theme: HoleTheme = scene.theme
	var play: CombatPlay = scene.combat
	if theme == null or play == null or play.rules == null:
		return {}
	var tune: String = THEME_TRACKS.get(theme.id, DEFAULT_TRACK)
	var rules := play.rules
	# Nothing starts while the golfer is still walking over from the last hole.
	if not play.arrived_sent:
		return {"track": tune, "over": []}
	if rules is BossFight:
		var fight := rules as BossFight
		var own: String = BOSS_TRACKS.get(theme.id, "")
		var beaten := fight.defeated or fight.is_finished()
		if files(own).is_empty():
			return {"track": tune, "over": [] if beaten else [db_to_linear(BOSS_DB)]}
		if fight.is_finished():
			return {"track": own, "over": [], "then": tune}
		if beaten:
			return {"track": own, "over": []}   # the last putt is played in peace
		var stage := boss_stage(fight)
		return {"track": own, "over": [1.0 if stage >= 2 else 0.0, 1.0 if stage >= 3 else 0.0]}
	if rules.is_finished() or rules.alive_enemies() == 0:
		return {"track": tune, "over": []}
	return {"track": tune, "over": [db_to_linear(COMBAT_DB)]}


## How far a boss fight has got, 1..3 (the Pile of Prank Presents counts
## waves, however many the hole has).
static func boss_stage(fight: BossFight) -> int:
	if fight is PrankFight:
		var p := fight as PrankFight
		return 1 + roundi(2.0 * (p.wave - 1) / maxf(p.waves - 1, 1.0))
	return fight.stage


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS   # plays on while the game is paused
	GameSound.ensure_buses()
	player = AudioStreamPlayer.new()
	player.bus = "Music"
	player.volume_db = SILENT_DB
	add_child(player)


func _process(delta: float) -> void:
	_look -= delta
	if _look <= 0.0:
		_look = LOOK_EVERY
		var w := wanted(get_tree().current_scene)
		if not w.is_empty():
			_after = _after + LOOK_EVERY if w.has("then") else 0.0
			_ask(w.then if _after > AFTER_BOSS else w.track, w.over)
	advance(delta)


## Wants `which` from now on. Its files load in the background while the old
## tune fades out.
func _ask(which: String, volumes: Array) -> void:
	want_over = volumes
	if which == want:
		return
	want = which
	if want == track:
		return   # back before the old tune was gone: it just fades up again
	for path in files(want):
		if not path in _loading:
			ResourceLoader.load_threaded_request(path)
			_loading.append(path)


## Moves the fades on by `delta` seconds.
func advance(delta: float) -> void:
	if want == track:
		level = move_toward(level, 1.0, delta / TRACK_IN)
	else:
		level = move_toward(level, 0.0, delta / TRACK_OUT)
		if level <= 0.0 or track == "":
			_start_wanted()
	for i in over.size():
		var to: float = want_over[i] if want == track and i < want_over.size() else 0.0
		over[i] = move_toward(over[i], to, delta / (COMBAT_IN if to > over[i] else COMBAT_OUT))
	_set_volumes()


func _start_wanted() -> void:
	var paths := files(want)
	for path in paths:
		if path in _loading and ResourceLoader.load_threaded_get_status(path) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			return
	player.stop()
	player.stream = null
	_sync = null
	track = want
	level = 0.0
	over.clear()
	if paths.is_empty():
		return
	var layers: Array[AudioStream] = []
	for path in paths:
		# Collected even when the file is cached, or the request would stay open.
		var st := (ResourceLoader.load_threaded_get(path) if path in _loading else load(path)) as AudioStream
		_loading.erase(path)
		if st:
			layers.append(st)
	if layers.is_empty():
		return
	_sync = make_stream(layers)
	over.resize(layers.size() - 1)
	over.fill(0.0)
	player.stream = _sync
	_set_volumes()
	player.play()


## The layers as one stream, so they can't drift apart.
static func make_stream(layers: Array[AudioStream]) -> AudioStreamSynchronized:
	var s := AudioStreamSynchronized.new()
	s.stream_count = layers.size()
	for i in layers.size():
		s.set_sync_stream(i, layers[i])
	return s


func _set_volumes() -> void:
	if player == null:
		return
	# Squared: an even fade by ear, near enough.
	player.volume_db = MUSIC_DB + _db(level * level)
	for i in over.size():
		_sync.set_sync_stream_volume(i + 1, _db(over[i]))


static func _db(v: float) -> float:
	return maxf(linear_to_db(maxf(v, 0.00001)), SILENT_DB)
