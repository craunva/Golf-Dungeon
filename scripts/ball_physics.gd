class_name BallPhysics
extends RefCounted
## Every number that sets how the ball rolls and bounces, in one place.
## Used by the ball (ball.gd), the hole builder (floor, walls, cup) and the
## physics tests. Tune here, then run tests/test_physics.gd.
##
## How Godot's Jolt combines two touching materials (measured, Godot 4.7):
## bounce is the SUM of both (clamped to 1) and friction is the smaller of
## the two. So the ball's own material is bounce 0 and friction 1, and the
## surface it touches decides everything.

# --- Gravity -------------------------------------------------------------------
## The ball falls with GRAVITY_SCALE of real gravity (Casey, 2026-12-03: 0.8,
## for a slightly floaty, Walkabout-like feel: jumps hang longer, bounces go
## higher). Only the ball uses it (RigidBody gravity_scale); everything that
## does flight maths for the ball (cup skim, pipe exits, the planner's jump
## model) reads GRAVITY so they stay in step.
## Slopes keep real gravity's pull (SLOPE_GRAVITY; ball.gd adds the missing
## part along the slope): at 0.8 everywhere, hills and ramps went soft next
## to the felt drag (a 7 degree slope could hold a ball, a ramp roll-back took
## 30% longer). Rolling distance on flat felt does not depend on either.
## 2026-12-07: back to 1.0. Casey's Walkabout jump recording (fall time
## against the ball's own size) gives about real gravity, as expected from a
## Unity game on default settings; 0.8 was floatier than Walkabout.
const GRAVITY_SCALE := 1.0
const GRAVITY := 9.8 * GRAVITY_SCALE
const SLOPE_GRAVITY := 9.8

# --- Rolling on felt ------------------------------------------------------
## Felt drag (m/s^2), felt_decel(): ROLL_DECEL + ROLL_DRAG * v up to
## ROLL_DRAG_KNEE m/s, then only ROLL_DRAG_FAST more per extra 1 m/s.
## The slow part was measured from Casey's Walkabout recordings (2026-12-06,
## three flat putts tracked frame by frame): a slow ball coasts and creeps.
## The fast part is softer than the recordings suggested: with the measured
## drag (plus a v^2 term) a full swing at Crypt Hall / Crypt Sampler could
## not bank off the corner and climb the ramp (Casey, 2026-12-08); now an
## 8 m/s ball does, the same swing as with the old felt. Roll-out
## (roll_distance()): 1 m/s 0.75 m, 2 m/s 2 m, 3 m/s 3.6 m, 4 m/s 5.6 m,
## 6 m/s 10.7 m, 8 m/s 16.9 m.
## History: constant 0.5 felt like ice; 0.75, then 0.8 + 0.15 v, then
## 0.8 + 0.2 v (2026-11-28 to 12-04) stopped soft putts too soon;
## 0.3 + 0.6 v + 0.06 v^2 (2026-12-06) braked fast balls too hard.
const ROLL_DECEL := 0.3
const ROLL_DRAG := 0.6
const ROLL_DRAG_KNEE := 2.0
const ROLL_DRAG_FAST := 0.15
## Hardest putt (m/s) the planner and the default cap allow: about 9.3 m of
## roll (5.0, 8 m, was too short for the Tile Showroom's gap jump; 6.0 let the
## generator's par drop at high difficulty). 4.8 under the 0.8 + 0.2 v felt,
## 8.0 under the 2026-12-06 one.
const MAX_PUTT_SPEED := 5.5
## Hardest putt in VR and with the desktop mouse swing (about 11 m of roll).
## Was "a real swing can go much harder than the desktop bar"; 9 -> 12 m/s
## (Casey, 2026-11-28).
const MAX_VR_PUTT_SPEED := 12.0
## Swing power curve shared by the VR putter and the desktop mouse swing (VR
## multiplies it by vr_player.VR_POWER_SCALE; see vr_player.gd for the
## tuning history): ball speed = HIT_GAIN * head_speed ^ HIT_CURVE up to
## HIT_CURVE_END m/s of head speed, then HIT_SLAM_GAIN per extra 1 m/s.
## Re-fitted with the Walkabout felt (2026-12-06): now a straight line, the
## ball leaves at the head's speed up to a 2 m/s swing, then +0.95 m/s per
## extra 1 m/s (a 12.6 m/s slam still reaches the 12 m/s cap). With the
## 2026-12-08 felt a swing rolls about as far as it did before the Walkabout
## change at every strength (1 m/s 0.75 m, 2 m/s 2 m, 4 m/s 5.4 m, was 5.6),
## soft ones just creep longer at the end. Was 1.15 * h^0.72:
## that curve made up for roll-out growing with the square of speed. The
## ball never leaves slower than the head (Casey, 2026-12-04: the club slid
## through it).
const HIT_GAIN := 1.0
const HIT_CURVE := 1.0
const HIT_CURVE_END := 2.0
const HIT_SLAM_GAIN := 0.95
## Climb assist: share of gravity's downhill pull a ball feels while rolling
## UP a slope (rolling back down always gets all of it). 1 = real physics.
## Was 0.7 (2026-11-28) because the old felt made ramps need a near full
## putt. With the Walkabout felt it is off (2026-12-07, Casey): the softest
## putt up the sampler ramp from its foot went 4.1 -> 4.5 m/s, about a 10%
## firmer swing, and ramps now behave like real slopes.
const RAMP_CLIMB_GRAVITY := 1.0
## The ball only counts as stopped where the floor is flatter than this, so it
## never parks on a slope.
const MAX_REST_SLOPE_DEG := 2.0
## Below SLOW_SPEED the felt drag eases up towards SLOW_DECEL (m/s^2) as the
## ball slows (a smoothstep), so it settles instead of creeping. It used to
## jump straight from 0.8 to 2.4 at 0.12 m/s, which looked like hitting glue;
## the eased version stops in the same distance.
## 0.3 / 1.6 until 2026-12-06; the Walkabout recordings creep at about
## 0.3-0.6 m/s^2 for the last half metre, so the final brake is gentler now.
const SLOW_SPEED := 0.2
const SLOW_DECEL := 0.9
## Below this downhill pull (m/s^2, about a 6 degree tilt) a ball that has
## stayed nearly still for REST_TIME counts as stopped. Was tied to the felt's
## constant drag (0.72 at 0.8); with the slicker 0.3 felt a ball balanced in
## a facetted bowl never counted as stopped.
const REST_HOLD_ACCEL := 0.7
## How long the ball must stay nearly still (s) before it counts as stopped and
## can be hit again. Was 0.35.
const REST_TIME := 0.15
## Stuck ball (Casey, 2026-12-13: a ball wedged between a crater's slope and
## its rail crept forever and never counted as stopped). A moving ball that
## stays within STUCK_RADIUS (m) of one spot for STUCK_TIME (s) without coming
## to rest goes back where it was hit from and the stroke is refunded. GUESSes.
const STUCK_TIME := 3.0
const STUCK_RADIUS := 0.15
## Over a crest (the top of a ramp, kicker or mound) ball.gd can fold up to
## CREST_HOLD_SPEED (m/s) of the take-off speed back along the new floor,
## like a rounded crest. 1.2 kept even a full desktop putt on the felt; Casey
## (2026-12-03) wants hard shots to leave the ground, a little or a lot with
## speed and steepness, so it is 0 now: plain physics. Off the sampler ramp a
## full desktop putt lifts about 2 cm, an 8 m/s VR hit about 16 cm; a medium
## putt stays down. CREST_PROBE is how far below the ball (m) it looks for
## the floor that tilted away.
const CREST_HOLD_SPEED := 0.0
const CREST_PROBE := 0.05
## Landing bounce. The felt has no bounce in the engine (it cannot take a
## material, and it keeps putts and cup drops clean), so ball.gd adds one: a
## ball coming down onto the floor faster than LANDING_MIN_SPEED (m/s) goes
## back up with LANDING_BOUNCE of that speed. Rolling never comes down that
## fast, and drops into the cup are left alone.
## 2026-12-03 (Casey, aiming for a Walkabout-like feel): 0.4 -> 0.55 and
## 0.3 -> 0.2 m/s, so drops visibly bounce. Off a 0.5 m ledge the ball comes
## back up about 15 cm (was 7), enough to hop a low wall, then about 4 cm and
## 1 cm. A 15 cm kicker drop bounces about 4 cm.
## 2026-12-06: 0.55 -> 0.7, measured from Casey's Walkabout jump recording
## (fall and rebound times: a landing gives back about 70% of its speed).
const LANDING_BOUNCE := 0.7
const LANDING_MIN_SPEED := 0.2
## The ball counts as on the ground when the floor is within this gap.
const GROUND_PROBE := 0.004
## If the ball sinks into the felt more than this (m), it is lifted back out.
const MAX_SINK := 0.000005
## Small air drag on top (Jolt linear damping, per second).
const LINEAR_DAMP := 0.02
## Zero on purpose: ball.gd keeps the spin matched to the roll, and any spin
## damping turns into floor friction that brakes fast putts much harder than
## slow ones (0.2 cost a 4 m/s putt a quarter of its roll).
const ANGULAR_DAMP := 0.0

# --- Cup lip -----------------------------------------------------------------
## What a ball does crossing the cup is decided when its centre first passes
## over the rim, from its speed and how far off centre its path is. Rather
## than leaving it to how the engine happens to clip the sharp cut edge (which
## threw balls sideways at random), ball.gd plays out one of four outcomes.
## Capture is plain physics (Casey, 2026-12-07: "only balls that fall in"):
## crossing the opening along a chord, the ball falls freely; it is caught
## if it has dropped at least CUP_CATCH_DROP (m, its own radius: then it meets
## the far wall below its centre) before reaching the far rim. So the capture
## speed is chord / sqrt(2 * CUP_CATCH_DROP / GRAVITY): about 2.2 m/s straight
## through the centre of the Walkabout-size cup (1.6 for a regulation one),
## shrinking with the chord off centre (cup_capture_speed).
## Was a friendlier made-up curve (2.0 m/s at the centre, falloff 0.3), which
## caught balls a real cup would let roll across.
const CUP_CATCH_DROP := 0.02135
## Below this share of the capture speed the ball drops cleanly. Between it
## and the capture speed it hits the back of the cup, pops up and drops.
const CUP_RATTLE_FROM := 0.7
## How much speed comes back off the back wall of the cup in a rattle.
const CUP_RIM_BOUNCE := 0.3
## Up to this many times the capture speed the ball lips out: it catches the
## rim, swings round it and leaves at an angle, slower. Faster than that it
## skims straight over.
const CUP_LIP_OUT_RATIO := 1.8
## Lip-out turn (degrees): biggest for a ball only just too fast.
const CUP_LIP_MAX_DEG := 70.0
const CUP_LIP_MIN_DEG := 12.0
## Share of the speed a ball keeps after lipping out, and after skimming over.
const CUP_LIP_KEEP := 0.6
const CUP_SKIM_KEEP := 0.9
## A skimming ball clips the far rim (2026-12-20): it keeps CUP_SKIM_KEEP
## less CUP_SKIM_RIM_LOSS x how far it sank (share of its radius) and hops up
## at CUP_SKIM_HOP x its speed x that share. At the Walkabout-size cup a
## 4 m/s ball through the centre sinks 0.3 of its radius: keeps 75% and
## hops about 1 cm; at 8 m/s it barely notices the cup.
const CUP_SKIM_RIM_LOSS := 0.5
const CUP_SKIM_HOP := 0.25
## A ball over the hole slower than this always falls in.
const CUP_ALWAYS_DROP_SPEED := 0.15

## Hidden pipes (2026-12-03, Casey): a ball that drops into a pipe mouth
## (a hole in the floor with the cup's lip rules) is carried, out of sight,
## to the pipe's exit and rolls out. Exit speed comes from the drop: the
## speed a free fall of the height would give, times PIPE_KEEP (a pipe loses
## most of it to its bends), plus a little of the speed it went in with,
## kept between PIPE_MIN_EXIT and PIPE_MAX_EXIT. GUESSes to tune with Casey.
const PIPE_KEEP := 0.35
const PIPE_CARRY := 0.3
const PIPE_MIN_EXIT := 0.6
const PIPE_MAX_EXIT := 3.5
## How fast the hidden ball travels along the pipe (m/s, for the timing only).
const PIPE_TRAVEL_SPEED := 2.5


static func pipe_exit_speed(speed_in: float, drop: float) -> float:
	return clampf(sqrt(2.0 * GRAVITY * maxf(drop, 0.0)) * PIPE_KEEP + speed_in * PIPE_CARRY, PIPE_MIN_EXIT, PIPE_MAX_EXIT)

# --- Fresh snow (bonus chapter "The Longest Night", 2026-12-20) -------------
## Snow lying on the green (HoleData.snow, SnowField) only ever adds drag,
## and only until a ball has ploughed it: felt, bounces and the cup are as
## above. Fresh snow slows the ball SNOW_DRAG times as hard as felt, so a
## putt through it rolls about 45% as far; a ball leaves a track of packed
## snow SNOW_TRACK_RADIUS to each side, which rolls exactly like felt.
## GUESSes to tune with Casey on holes/snow_test.json.
const SNOW_DRAG := 2.5
const SNOW_TRACK_RADIUS := 0.05


# --- Wind lanes (chapter 2 "The Ascent", 2026-12-21) ---------------------------
## Inside a wind lane (a `wind` object, see WindField) the ball is pushed
## with a steady acceleration along the wind, on the felt and in the air
## above it, like a slope that is not there. Felt, bounces and the cup are as
## above, and outside a lane nothing changes. WIND_ACCEL (m/s^2) is a lane's
## push unless its params.strength says otherwise: about what an 8 degree
## slope pulls. What it does, from the felt's own numbers (the planner's
## sums, a lane 1.5 m deep that starts 2 m from the ball):
##   - across a putt, pace decides: at 5 m/s the ball leaves the lane 7 cm
##     downwind and turned 6 degrees (it comes to rest 0.5 m off its line,
##     8 m out); at 4 m/s 16 cm and 13 degrees (0.7 m off, 5.6 m out); a
##     3 m/s putt is dying as it crosses, is turned 66 degrees and comes to
##     rest 1.5 m downwind. Twice as deep a lane bends two to three times as
##     far; half the push about half as far.
##   - with or against a putt: in the lane the ball rolls on at up to the
##     speed where the felt's drag equals the push (1.2 m/s at 1.0), so a
##     tail wind carries a soft putt to the lane's end and a head wind sends
##     one back that is too soft to get through.
##   - a moving ball does not stop in a lane: it drifts downwind until it
##     leaves the lane or lies against a rail, or goes off an open edge.
##     Only a breeze no stronger than the felt's hold (SLOW_DECEL, 0.9) lets
##     a ball that has stopped stay stopped. In a stronger wind the felt's
##     slow-speed brake is left off, as on a ramp (the ball cannot settle
##     there anyway): with it a ball turning round against a 1.0 wind hung
##     at zero long enough to be frozen there. One held against a rail by
##     the wind comes to rest as usual.
##   - a ball at rest is never moved (it is frozen until hit), so one lying
##     against the downwind rail stays there for the next putt.
## GUESS to tune with Casey on holes/wind_lab.json (first tried at 1.2: a
## firm putt could not be aimed far enough upwind to cross a 2.5 m lane
## inside a 2 m fairway).
const WIND_ACCEL := 1.0

## Conveyor belts (the Club Forge, chapter 5): how fast a belt runs unless it
## says otherwise (m/s), and how hard it draws the ball to its own speed
## (m/s^2: enough to carry a ball up a ramp, whose pull is about 1.7). GUESSes.
const BELT_SPEED := 0.8
const BELT_GRIP := 4.0
## A trip hammer coming down on a ball bats it out from under the head at
## this speed (m/s). GUESS.
const HAMMER_KICK := 2.2


# --- Ball material (leave the surface to decide, see above) ---------------
const BALL_FRICTION := 1.0
const BALL_BOUNCE := 0.0

# --- Felt floor and cup bottom -------------------------------------------
## The tile floor is one CSG mesh, and CSG cannot take a physics material, so
## it always has Godot's default (friction 1, bounce 0). The cup bottom uses
## the same numbers so a ball behaves the same on both. Roll-out is set by
## ROLL_DECEL above, not by this friction.
const FLOOR_FRICTION := 1.0
## No bounce, so drops into the cup or off a ledge land dead.
const FLOOR_BOUNCE := 0.0

# --- Rails, banks, bumpers --------------------------------------------------
## Fraction of the speed into the wall that comes back out (coefficient of
## restitution). Felt mini golf rails are about 0.6 to 0.75. Flat, the same
## at every speed (Casey rejected speed-dependent rails, 2026-11-28).
## 2026-12-03: 0.7 -> 0.6, Casey found walls a little too lively, then 0.65.
const WALL_BOUNCE := 0.65
## Low on purpose: a rolling ball's spin rubs on the rail and friction there
## turns into a hop. With 0.1 the ball keeps its speed along the rail.
const WALL_FRICTION := 0.0
## Steep floor faces (ledge steps, trench walls) bounce in script like a rail
## (`GolfBall._bounce_off_floor_faces`): speeds into the face below this are
## left alone, and the face is looked for this far past the ball's surface.
const FACE_BOUNCE_MIN_SPEED := 0.05
const FACE_PROBE := 0.004

# --- Jolt engine settings (set in project.godot, checked by the tests) ----
## Jolt ignores bounce below this impact speed. Its default of 1 m/s made the
## ball slide along any rail it hit slower than that, which is most of them.
const JOLT_BOUNCE_THRESHOLD := 0.05
## Jolt predicts contacts this far ahead (m); its default 0.02 is as big as
## the ball. Passing over a sharp edge (a kicker lip, a cup rim) the linear
## prediction thinks the ball will hit the edge and pushes it away: 4-6 m/s
## balls were kicked almost straight up off kicker lips (Casey, 2026-12-03).
## 0.002 stops that; the ball still uses continuous collision against walls.
const JOLT_SPECULATIVE_DISTANCE := 0.002


static func ball_material() -> PhysicsMaterial:
	return _material(BALL_FRICTION, BALL_BOUNCE)


static func floor_material() -> PhysicsMaterial:
	return _material(FLOOR_FRICTION, FLOOR_BOUNCE)


static func wall_material() -> PhysicsMaterial:
	return _material(WALL_FRICTION, WALL_BOUNCE)


## Expected roll-out on flat felt from a given speed (constant plus speed
## drag), ignoring the slow-speed brake and damping (both make it a little shorter).
static func roll_distance(speed: float) -> float:
	# dv/dt = -felt_decel(v)  =>  distance = integral of v / felt_decel(v) dv.
	var n := 200
	var dv := speed / n
	var d := 0.0
	for i in n:
		var v := (i + 0.5) * dv
		d += v / felt_decel(v) * dv
	return d


## Putt speed (m/s) that rolls d metres on flat felt (inverse of roll_distance).
static func speed_for_distance(d: float) -> float:
	var lo := 0.0
	var hi := 40.0
	for i in 30:
		var mid := (lo + hi) / 2
		if roll_distance(mid) < d:
			lo = mid
		else:
			hi = mid
	return (lo + hi) / 2


## Fastest a ball can cross the cup and still be caught (m/s), for a path
## `offset` metres from the cup centre (see CUP_CATCH_DROP).
static func cup_capture_speed(offset: float, cup_radius := -1.0) -> float:
	if cup_radius < 0.0:
		cup_radius = HoleBuilder.CUP_RADIUS
	var half := sqrt(maxf(0.0, cup_radius * cup_radius - offset * offset))
	return 2.0 * half / sqrt(2.0 * CUP_CATCH_DROP / GRAVITY)


## Felt drag (m/s^2) on a ball rolling at v m/s, before the slow-speed brake.
static func felt_decel(v: float) -> float:
	var s := absf(v)
	if s <= ROLL_DRAG_KNEE:
		return ROLL_DECEL + ROLL_DRAG * s
	return ROLL_DECEL + ROLL_DRAG * ROLL_DRAG_KNEE + ROLL_DRAG_FAST * (s - ROLL_DRAG_KNEE)


static func _material(friction: float, bounce: float) -> PhysicsMaterial:
	var pm := PhysicsMaterial.new()
	pm.friction = friction
	pm.bounce = bounce
	return pm


## Ball speed (m/s) from putter head speed, before any speed cap.
static func swing_ball_speed(head_speed: float) -> float:
	var h := maxf(head_speed, 0.0)
	if h <= HIT_CURVE_END:
		return HIT_GAIN * pow(h, HIT_CURVE)
	return HIT_GAIN * pow(HIT_CURVE_END, HIT_CURVE) + HIT_SLAM_GAIN * (h - HIT_CURVE_END)
