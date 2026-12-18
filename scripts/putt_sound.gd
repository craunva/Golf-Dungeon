class_name PuttSound
extends RefCounted
## The sound of the putter meeting the ball (design doc "Desktop putting feel",
## feel cues). A soft tick for gentle putts blends into a solid clack for hard
## ones, louder and a little lower the harder the hit. Woody, not metallic.
## Both are recorded wooden knocks (GameSound "putt", audio/CREDITS.md).
## Desktop and VR use the same one through main.take_putt, so it never tells
## the platforms apart.

## The tick plays the knock this much higher.
const TICK_PITCH := 1.25
## Ball speeds (m/s): all tick at or under SOFT, all clack from HARD.
const SOFT := 0.6
const HARD := 4.0

## Volumes (dB) and pitch for a putt at this ball speed:
## {tick_db, clack_db, pitch}. Pure, so tests can check it.
static func params(speed: float) -> Dictionary:
	var t := clampf((speed - SOFT) / (HARD - SOFT), 0.0, 1.0)
	# Overall loudness grows with speed, then the blend splits it.
	var loud := lerpf(-16.0, 0.0, sqrt(clampf(speed / BallPhysics.MAX_VR_PUTT_SPEED, 0.0, 1.0)))
	return {
		"tick_db": loud + linear_to_db(maxf(1.0 - t, 0.001)),
		"clack_db": loud + linear_to_db(maxf(t, 0.001)),
		"pitch": lerpf(1.08, 0.9, clampf(speed / 8.0, 0.0, 1.0)),
	}


## Plays the hit at `pos` under `parent`. Returns the params used.
static func play(parent: Node, pos: Vector3, speed: float) -> Dictionary:
	var p := params(speed)
	var jitter := randf_range(1.0 - GameSound.PITCH_JITTER, 1.0 + GameSound.PITCH_JITTER)   # no two hits sound exactly alike
	GameSound.ensure_buses()
	# Two different knocks so the blend never phases against itself.
	var knock := randi() % 3
	for which in ["tick", "clack"]:
		var db: float = p[which + "_db"]
		if db < -40.0:
			continue
		var player := AudioStreamPlayer3D.new()
		player.stream = tick_stream(knock) if which == "tick" else clack_stream(knock + 1)
		player.volume_db = db
		# The tick is the same wood knock, smaller: higher and shorter.
		player.pitch_scale = p.pitch * jitter * (TICK_PITCH if which == "tick" else 1.0)
		player.unit_size = 3.0
		player.bus = "SFX"
		parent.add_child(player)
		player.global_position = pos
		player.finished.connect(player.queue_free)
		player.play()
	return p


## The soft putt: a recorded wooden knock (GameSound "putt", played higher).
## (Casey, 2026-12-01: the first, code-made version was metallic and glassy;
## 2026-12-17 the code-made tick and clack gave way to recordings he picked.)
static func tick_stream(variant := 0) -> AudioStream:
	return GameSound.stream("putt", variant)


## The hard putt: a recorded wooden knock at its own pitch.
static func clack_stream(variant := 2) -> AudioStream:
	return GameSound.stream("putt", variant)
