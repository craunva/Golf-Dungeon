class_name GameSound
extends RefCounted
## Recorded sound effects and the audio buses (Casey, 2026-12-17: more and
## better sounds). The WAVs in res://audio/sfx are cut from the Sonniss GDC
## 2024 and 2026 bundles by tools/make_sfx.py (Casey picked them by ear from
## C:\Games\Sounds\Audition); audio/CREDITS.md lists every source.
##   putt_*: wooden chess pieces knocking (PuttSound blends soft and hard)
##   wall_*: stone knocks, for walls and rails
##   land_*: a wood drop and a small rock tick, landing after a hop
##   cup_*: Casey's own recordings of a ball dropping into a cup (tools/clean_recording.py --lp 3000); lip_*: quick rattles
##   fall: a short whoosh; stinger_par / _over: the hole is done (under par: only the cup)
## Every play gets a small random pitch change. Combat cues stay CombatSound's
## code-made sounds (on the SFX bus). No rolling sound yet: Casey will record one.

const DIR := "res://audio/sfx/"
## Variations per sound (files name_1.wav .. name_N.wav; 1 means name.wav).
const SOUNDS := {
	"putt": 3, "wall": 4, "land": 2, "cup": 3, "lip": 2, "fall": 1,
	"stinger_par": 1, "stinger_over": 1,
}
## Buses under Master. SFX: everything in the world; UI: menus and the
## hole-finished stinger; Ambience and Music are for later.
const BUSES := ["SFX", "UI", "Ambience", "Music"]
const SETTINGS_SECTION := "audio"

## Walls: quieter than this impact speed is silent; full volume from LOUD.
const WALL_QUIET := 0.15
const WALL_LOUD := 4.0
## No new wall knock within this long of the last one (s), so a ball
## rattling down a narrow lane or along a rail doesn't machine-gun.
const WALL_COOLDOWN := 0.09
const LAND_LOUD := 4.0
## Small random pitch change on every sound (either way).
const PITCH_JITTER := 0.05

static var _streams := {}
static var _volumes := {}
static var _loaded := false
## The last sound played and the recent ones (tests).
static var last_played := ""
static var played: Array[String] = []
static var settings_path := "user://settings.cfg"


static func stream(which: String, variant := 0) -> AudioStream:
	var n: int = SOUNDS.get(which, 0)
	if n == 0:
		return null
	var key := which if n == 1 else "%s_%d" % [which, posmod(variant, n) + 1]
	if not _streams.has(key):
		_streams[key] = load(DIR + key + ".wav")
	return _streams[key]


## Plays `which` (a random variation) at `pos` under `parent` on the SFX bus.
static func play(parent: Node, pos: Vector3, which: String, volume_db := 0.0, pitch := 1.0, variant := -1) -> AudioStreamPlayer3D:
	if parent == null or not parent.is_inside_tree() or volume_db < -60.0:
		return null
	ensure_buses()
	var p := AudioStreamPlayer3D.new()
	p.stream = stream(which, randi() if variant < 0 else variant)
	p.volume_db = volume_db
	p.pitch_scale = pitch * randf_range(1.0 - PITCH_JITTER, 1.0 + PITCH_JITTER)
	p.unit_size = 3.0
	p.bus = "SFX"
	parent.add_child(p)
	p.global_position = pos
	p.finished.connect(p.queue_free)
	p.play()
	_note(which)
	return p


## Plays `which` with no position (the stinger) on `bus`.
static func play_flat(parent: Node, which: String, volume_db := 0.0, bus := "UI") -> AudioStreamPlayer:
	if parent == null or not parent.is_inside_tree():
		return null
	ensure_buses()
	var p := AudioStreamPlayer.new()
	p.stream = stream(which, randi())
	p.volume_db = volume_db
	p.pitch_scale = randf_range(1.0 - PITCH_JITTER * 0.4, 1.0 + PITCH_JITTER * 0.4)
	p.bus = bus
	parent.add_child(p)
	p.finished.connect(p.queue_free)
	p.play()
	_note(which)
	return p


static func _note(which: String) -> void:
	last_played = which
	played.append(which)
	if played.size() > 32:
		played.remove_at(0)


## Volume (dB) for a wall knock at this impact speed, or -80 for silence.
static func wall_db(speed: float) -> float:
	if speed < WALL_QUIET:
		return -80.0
	return lerpf(-24.0, -2.0, sqrt(clampf((speed - WALL_QUIET) / (WALL_LOUD - WALL_QUIET), 0.0, 1.0)))


## Volume (dB) for a landing at this speed (landings start at 1 m/s).
static func land_db(speed: float) -> float:
	return lerpf(-16.0, -2.0, clampf((speed - BallPhysics.LANDING_MIN_SPEED) / (LAND_LOUD - BallPhysics.LANDING_MIN_SPEED), 0.0, 1.0))


## Which stinger a finished hole gets, or "" for none: under par the sound
## of the cup is enough (Casey, 2026-12-29).
static func stinger_for(strokes: int, par: int) -> String:
	if strokes < par:
		return ""
	return "stinger_par" if strokes == par else "stinger_over"


# --- Buses and volume -----------------------------------------------------------

## Adds the buses if the project has none of its own (made in code so there
## is no bus layout file to keep in step).
static func ensure_buses() -> void:
	for name in BUSES:
		if AudioServer.get_bus_index(name) == -1:
			var i := AudioServer.bus_count
			AudioServer.add_bus(i)
			AudioServer.set_bus_name(i, name)
			AudioServer.set_bus_send(i, "Master")
	if not _loaded:
		_loaded = true
		load_settings()


## 0..1 (linear) for "Master" or a bus in BUSES.
static func volume(bus: String) -> float:
	return _volumes.get(bus, 1.0)


static func set_volume(bus: String, v: float, save := true) -> void:
	ensure_buses()
	v = clampf(v, 0.0, 1.0)
	_volumes[bus] = v
	var i := AudioServer.get_bus_index(bus)
	if i != -1:
		AudioServer.set_bus_volume_db(i, linear_to_db(maxf(v, 0.0001)))
		AudioServer.set_bus_mute(i, v <= 0.0)
	if save:
		var cfg := ConfigFile.new()
		cfg.load(settings_path)   # keep the other settings
		cfg.set_value(SETTINGS_SECTION, bus.to_lower(), v)
		cfg.save(settings_path)


static func load_settings() -> void:
	var cfg := ConfigFile.new()
	var ok := cfg.load(settings_path) == OK
	for bus in ["Master"] + BUSES:
		set_volume(bus, float(cfg.get_value(SETTINGS_SECTION, bus.to_lower(), 1.0)) if ok else 1.0, false)


## Steps a volume down by a quarter, wrapping from silent to full (VR menu).
static func step_volume(bus: String) -> float:
	var v := volume(bus) - 0.25
	if v < -0.01:
		v = 1.0
	set_volume(bus, snappedf(maxf(v, 0.0), 0.25))
	return volume(bus)


# --- Hooking a ball up -----------------------------------------------------------

## Plays the ball's bounce, landing, lip-out and fall sounds. `game` hosts
## the players. Only for a ball this machine simulates (puppets emit nothing).
static func attach(ball: GolfBall, game: Node) -> void:
	var last_wall := [-1.0]
	ball.bounced.connect(func(speed: float):
		# Game time (physics steps), so it also holds at test speeds.
		var now := Engine.get_physics_frames() / float(Engine.physics_ticks_per_second)
		var db := wall_db(speed)
		if db < -60.0 or now - last_wall[0] < WALL_COOLDOWN:
			return
		last_wall[0] = now
		play(game, ball.global_position, "wall", db, lerpf(1.15, 0.95, clampf(speed / WALL_LOUD, 0.0, 1.0))))
	ball.landed.connect(func(speed: float):
		play(game, ball.global_position, "land", land_db(speed)))
	ball.lipped_out.connect(func(): play(game, ball.global_position, "lip", -4.0))
	ball.fell_out.connect(func(): play_flat(game, "fall", -6.0, "SFX"))
