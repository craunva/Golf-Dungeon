class_name CombatSound
extends RefCounted
## Combat sound cues, made in code like PuttSound (no audio files), soft and
## low so they sit in the cozy crypt (Casey disliked a glassy putt sound):
##   mark:  a low hum swelling up when enemies mark their zones
##   hit:   a dull thud with a falling tone when a zone takes a heart
##   knock: a cardboard flap and slap when a cutout tips over
##   heal:  two soft tones stepping up, when a heal spot or item heals
##   turn:  two bright tones stepping up: you are the last to putt (timer on)
##   hurry: three quick higher pings: 10 s left on that timer
## Each is made once and shared.

const MIX_RATE := 44100
const NAMES := ["mark", "hit", "knock", "heal", "turn", "hurry"]

static var _streams := {}
## The last cue played, and every cue so far (tests).
static var last_played := ""
static var played: Array[String] = []


static func stream(which: String) -> AudioStreamWAV:
	if not _streams.has(which):
		match which:
			"mark":
				# Two soft low tones a fifth apart, swelling in and fading.
				_streams[which] = _make(0.45, [[196.0, 196.0, 0.6, 0.18, 0.06], [294.0, 290.0, 0.3, 0.14, 0.08]], 0.15, 500.0, 0.05, [0.0])
			"hit":
				# A thump and a tone sliding down a little.
				_streams[which] = _make(0.32, [[110.0, 80.0, 0.9, 0.09, 0.002], [330.0, 220.0, 0.35, 0.12, 0.004]], 0.7, 900.0, 0.02, [0.0])
			"knock":
				# Cardboard: two short muffled noise slaps over a low thump.
				_streams[which] = _make(0.3, [[140.0, 120.0, 0.6, 0.05, 0.002]], 0.8, 950.0, 0.025, [0.0, 0.11])
			"heal":
				# A soft fourth stepping up, like a warm breath.
				_streams[which] = _make(0.42, [[330.0, 330.0, 0.5, 0.16, 0.02], [440.0, 446.0, 0.45, 0.2, 0.12]], 0.05, 600.0, 0.03, [0.0])
			"turn":
				# A clear fifth stepping up, brighter than the others so it
				# cuts through: your stroke, and the clock is running.
				_streams[which] = _make(0.48, [[523.0, 523.0, 0.55, 0.14, 0.01], [784.0, 784.0, 0.55, 0.18, 0.01, 0.14]], 0.0, 2000.0, 0.03, [0.0])
			"hurry":
				# Three quick high pings.
				_streams[which] = _make(0.48, [[880.0, 880.0, 0.5, 0.06, 0.004], [880.0, 880.0, 0.5, 0.06, 0.004, 0.15], [1047.0, 1047.0, 0.6, 0.07, 0.004, 0.3]], 0.0, 2500.0, 0.03, [0.0])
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


## Partials [[hz from, hz to, gain, decay s, attack s, (start s)]] (the pitch slides over
## the sound) under low-passed noise bursts starting at `bursts` (s), each
## `noise` gain with `noise_tau` decay through a two-pole low-pass at
## `cutoff`. Normalised, 16-bit mono.
static func _make(length: float, partials: Array, noise: float, cutoff: float, noise_tau: float, bursts: Array) -> AudioStreamWAV:
	var n := int(length * MIX_RATE)
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var k := 1.0 - exp(-TAU * cutoff / MIX_RATE)
	var lp1 := 0.0
	var lp2 := 0.0
	var phases := []
	phases.resize(partials.size())
	phases.fill(0.0)
	var samples := PackedFloat32Array()
	samples.resize(n)
	var peak := 1e-6
	for i in n:
		var t := float(i) / MIX_RATE
		var v := 0.0
		for j in partials.size():
			var pr: Array = partials[j]
			var hz := lerpf(pr[0], pr[1], t / length)
			phases[j] += TAU * hz / MIX_RATE
			var tl := t - (float(pr[5]) if pr.size() > 5 else 0.0)   # optional late start
			var env := 0.0 if tl < 0.0 else minf(1.0, tl / maxf(pr[4], 1e-4)) * exp(-maxf(0.0, tl - pr[4]) / pr[3])
			v += sin(phases[j]) * pr[2] * env
		lp1 += (rng.randf_range(-1.0, 1.0) - lp1) * k
		lp2 += (lp1 - lp2) * k
		var nenv := 0.0
		for b in bursts:
			if t >= b:
				nenv += exp(-(t - b) / noise_tau)
		v += lp2 * noise * 3.0 * nenv
		v *= minf(1.0, t / 0.001) * minf(1.0, (length - t) / 0.02)   # no clicks
		samples[i] = v
		peak = maxf(peak, absf(v))
	var data := PackedByteArray()
	data.resize(n * 2)
	for i in n:
		data.encode_s16(i * 2, int(clampf(samples[i] / peak * 0.8, -1.0, 1.0) * 32767.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = MIX_RATE
	w.stereo = false
	w.data = data
	return w
