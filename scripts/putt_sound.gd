class_name PuttSound
extends RefCounted
## The sound of the putter meeting the ball (design doc "Desktop putting feel",
## feel cues). A soft tick for gentle putts blends into a solid clack for hard
## ones, louder and a little lower the harder the hit. Woody, not metallic. Both sounds are made in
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
		"pitch": lerpf(1.08, 0.9, clampf(speed / 8.0, 0.0, 1.0)),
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


## A soft tick: a muffled knock, mostly filtered noise with a low body, ~40 ms.
## (Casey, 2026-12-01: the first version was metallic and glassy; pure high
## sine partials ring like glass, so these are low, short and noise-led.)
static func tick_stream() -> AudioStreamWAV:
	if _tick == null:
		_tick = _make(0.05, [[650.0, 0.5, 0.004], [1050.0, 0.2, 0.003], [260.0, 0.4, 0.008]], 0.9, 1600.0, 0.004)
	return _tick


## A solid clack: a woody knock with a deeper thump under it, ~90 ms.
static func clack_stream() -> AudioStreamWAV:
	if _clack == null:
		_clack = _make(0.09, [[520.0, 0.7, 0.007], [930.0, 0.35, 0.005], [170.0, 0.6, 0.016]], 1.0, 1700.0, 0.006)
	return _clack


## Damped sine partials [[hz, gain, decay s]] under a burst of low-passed noise
## (`noise` gain, `cutoff` Hz, `noise_tau` s decay): the noise is the knock,
## the partials give it a wooden body. Normalised, 16-bit mono.
static func _make(length: float, partials: Array, noise: float, cutoff: float, noise_tau: float) -> AudioStreamWAV:
	var n := int(length * MIX_RATE)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var k := 1.0 - exp(-TAU * cutoff / MIX_RATE)   # one-pole low-pass
	var lp1 := 0.0
	var lp2 := 0.0
	var samples := PackedFloat32Array()
	samples.resize(n)
	var peak := 1e-6
	for i in n:
		var t := float(i) / MIX_RATE
		var v := 0.0
		for pr in partials:
			v += sin(TAU * pr[0] * t) * pr[1] * exp(-t / pr[2])
		# Two poles, so the noise is soft rather than hissy.
		lp1 += (rng.randf_range(-1.0, 1.0) - lp1) * k
		lp2 += (lp1 - lp2) * k
		v += lp2 * noise * 3.0 * exp(-t / noise_tau)
		v *= minf(1.0, t / 0.0005)   # no click at the very start
		samples[i] = v
		peak = maxf(peak, absf(v))
	var data := PackedByteArray()
	data.resize(n * 2)
	for i in n:
		data.encode_s16(i * 2, int(clampf(samples[i] / peak * 0.85, -1.0, 1.0) * 32767.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = MIX_RATE
	w.stereo = false
	w.data = data
	return w
