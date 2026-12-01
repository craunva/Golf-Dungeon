class_name PuttSound
extends RefCounted
## The sound of the putter meeting the ball (design doc "Desktop putting feel",
## feel cues). A soft tick for gentle putts blends into a solid clack for hard
## ones, louder and a little lower the harder the hit. Both sounds are made in
## code (no audio files), once, and shared. Desktop and VR use the same one
## through main.take_putt, so it never tells the platforms apart.

const MIX_RATE := 44100
## Ball speeds (m/s): all tick at or under SOFT, all clack from HARD.
const SOFT := 0.6
const HARD := 4.0

static var _tick: AudioStreamWAV
static var _clack: AudioStreamWAV


## Volumes (dB) and pitch for a putt at this ball speed:
## {tick_db, clack_db, pitch}. Pure, so tests can check it.
static func params(speed: float) -> Dictionary:
	var t := clampf((speed - SOFT) / (HARD - SOFT), 0.0, 1.0)
	# Overall loudness grows with speed, then the blend splits it.
	var loud := lerpf(-16.0, 0.0, sqrt(clampf(speed / BallPhysics.MAX_VR_PUTT_SPEED, 0.0, 1.0)))
	return {
		"tick_db": loud + linear_to_db(maxf(1.0 - t, 0.001)),
		"clack_db": loud + linear_to_db(maxf(t, 0.001)),
		"pitch": lerpf(1.12, 0.9, clampf(speed / 8.0, 0.0, 1.0)),
	}


## Plays the hit at `pos` under `parent`. Returns the params used.
static func play(parent: Node, pos: Vector3, speed: float) -> Dictionary:
	var p := params(speed)
	var jitter := randf_range(0.97, 1.03)   # no two hits sound exactly alike
	for which in ["tick", "clack"]:
		var db: float = p[which + "_db"]
		if db < -40.0:
			continue
		var player := AudioStreamPlayer3D.new()
		player.stream = tick_stream() if which == "tick" else clack_stream()
		player.volume_db = db
		player.pitch_scale = p.pitch * jitter
		player.unit_size = 3.0
		parent.add_child(player)
		player.global_position = pos
		player.finished.connect(player.queue_free)
		player.play()
	return p


## A short bright tick: a high ping and a touch of noise, gone in ~40 ms.
static func tick_stream() -> AudioStreamWAV:
	if _tick == null:
		_tick = _make(0.045, [[2600.0, 1.0], [5200.0, 0.3]], 0.006, 0.25)
	return _tick


## A fuller clack: lower partials and a sharper knock, ringing ~100 ms.
static func clack_stream() -> AudioStreamWAV:
	if _clack == null:
		_clack = _make(0.11, [[950.0, 1.0], [1780.0, 0.6], [3100.0, 0.25]], 0.02, 0.5)
	return _clack


## Sine partials [[hz, gain]] with an exponential decay `tau` (s), plus a noise
## transient of `knock` strength in the first few milliseconds. 16-bit mono.
static func _make(length: float, partials: Array, tau: float, knock: float) -> AudioStreamWAV:
	var n := int(length * MIX_RATE)
	var data := PackedByteArray()
	data.resize(n * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var total := 0.0
	for pr in partials:
		total += pr[1]
	for i in n:
		var t := float(i) / MIX_RATE
		var v := 0.0
		for pr in partials:
			v += sin(TAU * pr[0] * t) * pr[1]
		v = v / total * exp(-t / tau)
		v += rng.randf_range(-1.0, 1.0) * knock * exp(-t / 0.0015)
		# Tiny fade-in so the start does not pop.
		v *= minf(1.0, t / 0.0004)
		data.encode_s16(i * 2, int(clampf(v * 0.8, -1.0, 1.0) * 32767.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = MIX_RATE
	w.stereo = false
	w.data = data
	return w
