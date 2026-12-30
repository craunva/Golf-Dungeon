class_name RollSound
extends Node3D
## The ball rolling (Casey, 2026-12-29): a soft low brushing over the felt, louder and
## higher the faster it goes, and the crunch of fresh snow where it ploughs
## through some. Two seamless loops made by tools/make_sounds.py.
##
## Add it to a ball: ours (GolfBall) or another golfer's (any node that is
## moved about). It goes by how far the ball it sees has moved, so it works the
## same for physics, a stream and a shove, and it stops when the ball does.

## Slower than this (m/s) is silent.
const QUIET := 0.06
## Volume (dB) of a ball barely moving, and of one at FAST m/s.
const SOFT_DB := -31.0
const LOUD_DB := -9.0
const FAST := 5.0
## Seconds the loudness takes to follow the ball.
const EASE := 0.05
## Further than this in one frame (m) is a ball put somewhere, not rolled.
const JUMP := 0.7

## How fast it hears the ball rolling (m/s), eased.
var speed := 0.0
var _ball: GolfBall
var _felt: AudioStreamPlayer3D
var _snow: AudioStreamPlayer3D
var _last := Vector3.INF
var _snowy := 0.0


static func make() -> RollSound:
	var r := RollSound.new()
	r.name = "RollSound"
	return r


## Volume (dB) at this rolling speed, -80 for silence.
static func roll_db(v: float) -> float:
	if v < QUIET:
		return -80.0
	return lerpf(SOFT_DB, LOUD_DB, sqrt(clampf(v / FAST, 0.0, 1.0)))


static func roll_pitch(v: float) -> float:
	return lerpf(0.78, 1.35, clampf(v / 6.0, 0.0, 1.0))


func _ready() -> void:
	GameSound.ensure_buses()
	_ball = get_parent() as GolfBall
	_felt = _player("roll_felt")
	_snow = _player("roll_snow")


func _player(which: String) -> AudioStreamPlayer3D:
	var p := AudioStreamPlayer3D.new()
	p.stream = GameSound.loop(which)
	p.unit_size = 3.0
	p.bus = "SFX"
	p.volume_db = -80.0
	add_child(p)
	return p


func is_sounding() -> bool:
	return _felt.playing


func _process(delta: float) -> void:
	var at := _ball.shown_position() if _ball else global_position
	var step := at - _last if _last != Vector3.INF else Vector3.ZERO
	_last = at
	var now := 0.0
	var flat := Vector2(step.x, step.z).length()
	if step.length() < JUMP and is_visible_in_tree() and delta > 0.0:
		# Someone else's ball: more down or up than along is a flight.
		if _ball.is_rolling() if _ball else absf(step.y) < flat:
			now = step.length() / delta
	speed = lerpf(speed, now, 1.0 - exp(-delta / EASE))
	if speed < QUIET:
		if _felt.playing and now == 0.0:
			_felt.stop()
			_snow.stop()
		return
	if not _felt.playing:
		# Never the same stretch of the loop twice running.
		_felt.play(randf() * _felt.stream.get_length())
	_snowy = lerpf(_snowy, _ball.snow_ahead() if _ball else 0.0, 1.0 - exp(-delta / EASE))
	var db := roll_db(speed)
	_felt.volume_db = db + lerpf(0.0, -8.0, _snowy)
	_felt.pitch_scale = roll_pitch(speed)
	if _snowy > 0.02:
		if not _snow.playing:
			_snow.play(randf() * _snow.stream.get_length())
		_snow.volume_db = db + 5.0 + linear_to_db(_snowy)
		_snow.pitch_scale = roll_pitch(speed)
	elif _snow.playing:
		_snow.stop()
