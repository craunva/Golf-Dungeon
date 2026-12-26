class_name CombatSound
extends RefCounted
## Combat sound cues, all WAVs in audio/sfx. Library recordings
## (tools/make_sfx.py, audio/CREDITS.md), picked by Casey's ear (2026-12-25)
## but for the Mound-King's and the Forge-Master's. Still code-made: `horn`
## (Casey's choice). `turn` and `gust` reuse the knock and the turning wind:
##   mark:  a low rush of fire when enemies mark their zones
##   hit:   a body blow when a zone takes a heart
##   knock: a wooden thump when a cutout tips over
##   heal:  a cork out of a bottle and a slosh, when a heal spot or item heals
##   turn:  two wooden knocks, as on a door: you are the last to putt (timer on)
## The Mound-King (boss step 6, 2026-12-18), heavier and lower than the rest:
##   sweep:   his sword sweep fires
##   gale:    the grave-gale: a long breathy wind
##   slam:    the staff slam: a deep boom
##   crumble: he topples and falls apart: stone tumbling
##   lift:    the corruption lifts: a warm chord opening upward
##   grind:   the gate grinding up
##   catch:   the beacon catches fire
## The Longest Night (Christmas chapter):
##   bell:     fire crackling up: a lantern lights
##   snowball: a soft thump: a snowball lands
##   clack:    a deep latch thunk: a ball bounces off a nutcracker's front
##   door:     a wooden door slams: the Door-Slammer's
##   pop:      a present bursts open, with debris
## The Wind-Eagle (chapter 2's boss; his gale and the dark lifting off him
## reuse the Mound-King's `gale` and `lift`):
##   gust:     his gust fires: a short strong burst of whistling wind
##   wingbeat: his wingbeat fires: a slow heavy flap
##   screech:  a death whistle: a hit lands and he reels
##   veer:     the wind turns: it whistles
##   horn:     a great horn falls silent: a low note sinking away
## The Forge-Master (chapter 5's boss):
##   anvil:    his blow lands: iron on the great anvil, ringing away
##   pour:     molten metal is poured: a low roar and a hiss
##   hammer:   a trip hammer lands: a dull thump of iron (the forge's holes)
##   puff:     a bellows dwarf's puff: a short breath of air
## Each is loaded once and shared.

const BOSS := ["sweep", "gale", "slam", "crumble", "lift", "grind", "catch"]
const NAMES := ["mark", "hit", "knock", "heal", "turn", "sweep", "gale", "slam", "crumble", "lift", "grind", "catch",
		"bell", "snowball", "clack", "door", "pop", "gust", "wingbeat", "screech", "veer", "horn", "anvil", "pour", "hammer", "puff"]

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
