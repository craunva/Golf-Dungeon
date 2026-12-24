class_name CombatSound
extends RefCounted
## Combat sound cues: recorded sounds from the Sonniss bundles (since
## 2026-12-24 all of them, Casey: the old code-made dings out), cut by
## tools/make_sfx.py, sources in audio/CREDITS.md:
##   mark:  a low rush of fire when enemies mark their zones
##   hit:   a body blow when a zone takes a heart
##   knock: a box thumping over when a cutout tips
##   heal:  two happy plucks, when a heal spot or item heals
##   turn:  a run of wooden xylophone notes: you are the last to putt (timer on)
##   hurry: a clock ticking: 10 s left on that timer
## The Mound-King (boss step 6, 2026-12-18), heavier and lower than the rest:
##   sweep:   his sword sweep fires
##   gale:    the grave-gale: a long breathy wind
##   slam:    the staff slam: a deep boom
##   crumble: he topples and falls apart: stone tumbling
##   lift:    the corruption lifts: a warm chord opening upward
##   grind:   the gate grinding up
##   catch:   the beacon catches fire
## The Longest Night (Christmas chapter):
##   bell:     a small metal bell: a lantern lights
##   snowball: a soft pat: a snowball lands
##   clack:    a wooden knock: a ball bounces off a nutcracker's front
##   door:     a wooden door slams: the Door-Slammer's
##   pop:      a christmas cracker: a present bursts open
## The Wind-Eagle (chapter 2's boss; his gale and the dark lifting off him
## reuse the Mound-King's `gale` and `lift`):
##   gust:     his gust fires: a rush of air
##   wingbeat: his wingbeat fires: a heavy beat of air
##   screech:  a hit lands and he reels: a red kite's call, slowed down
##   veer:     the wind turns: a soft swish
##   horn:     a great horn falls silent: a low note sinking away
## Each is loaded once and shared.

const BOSS := ["sweep", "gale", "slam", "crumble", "lift", "grind", "catch"]
const NAMES := ["mark", "hit", "knock", "heal", "turn", "hurry", "sweep", "gale", "slam", "crumble", "lift", "grind", "catch",
		"bell", "snowball", "clack", "door", "pop", "gust", "wingbeat", "screech", "veer", "horn"]

static var _streams := {}
## The last cue played, and every cue so far (tests).
static var last_played := ""
static var played: Array[String] = []


static func stream(which: String) -> AudioStream:
	if not _streams.has(which):
		_streams[which] = load("res://audio/sfx/%s_%s.wav" % ["boss" if which in BOSS else "combat", which])
	return _streams[which]


## Plays a cue at `pos` under `parent`.
static func play(parent: Node, pos: Vector3, which: String, volume_db := -4.0) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	var p := AudioStreamPlayer3D.new()
	p.stream = stream(which)
	p.volume_db = volume_db
	p.pitch_scale = randf_range(0.97, 1.03)
	p.unit_size = 4.0
	p.bus = "SFX"
	GameSound.ensure_buses()
	parent.add_child(p)
	p.global_position = pos
	p.finished.connect(p.queue_free)
	p.play()
	last_played = which
	played.append(which)
	if played.size() > 32:
		played.remove_at(0)


## Plays a cue without a place (the HUD's warnings), on the UI bus.
static func play_flat(parent: Node, which: String, volume_db := -2.0) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	GameSound.ensure_buses()
	var p := AudioStreamPlayer.new()
	p.stream = stream(which)
	p.volume_db = volume_db
	p.bus = "UI"
	parent.add_child(p)
	p.finished.connect(p.queue_free)
	p.play()
	last_played = which
	played.append(which)
	if played.size() > 32:
		played.remove_at(0)
