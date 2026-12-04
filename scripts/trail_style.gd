class_name TrailStyle
extends Resource
## How a ball trail looks: everything a cosmetic would change, in one place.
## Later trail cosmetics (Casey, 2026-12-04: "customizable as a cosmetic
## unlock") can be saved .tres files of this, or presets made in code, handed
## to `BallTrail.style`. There is no unlock system yet; every ball uses
## `TrailStyle.default_style()` (other players' balls tinted to their colour).

## Colour at the head (alpha ignored; see head_alpha).
@export var color := Color(1.0, 0.92, 0.72)
## Seconds a point of the trail lives before it has faded out (its length).
@export var lifetime := 0.75
## Width in metres at the head (the ball is 42.7 mm across).
@export var width := 0.034
## How see-through the head is (0-1); it fades to nothing at the tail.
@export var head_alpha := 0.5
## Width left at the tail, as a share of the head's.
@export var tail_width := 0.25


static func default_style() -> TrailStyle:
	return TrailStyle.new()


## A copy in another colour (other players' balls).
func tinted(c: Color) -> TrailStyle:
	var s := duplicate() as TrailStyle
	s.color = c
	return s
