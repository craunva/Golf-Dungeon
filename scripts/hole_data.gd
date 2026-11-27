class_name HoleData
extends Resource
## Plain description of one hole. The builder turns this into geometry.
## Kept as data (not a hand-built scene) so the random hole generator and the
## map designer can produce the same format later.

@export var hole_name := "Test Hole"
@export var par := 2
## Ball start position (top surface of the floor is y = 0).
@export var tee := Vector3(0, 0, 0)
@export var cup := Vector3(0, 0, -5)
## Floor pieces as axis-aligned rectangles on the XZ plane: Rect2(x, z, width, depth).
@export var floor_rects: Array[Rect2] = []
## Solid blocks on the floor: AABB(position, size), position is the min corner.
@export var obstacles: Array[AABB] = []
@export var wall_height := 0.12


## The single test hole for the prototype: a straight lane with a dog-leg
## bumper so the shot is not completely trivial.
static func test_hole() -> HoleData:
	var h := HoleData.new()
	h.hole_name = "Test Hole"
	h.par = 2
	h.tee = Vector3(0, 0, 0)
	h.cup = Vector3(0, 0, -5)
	h.floor_rects = [Rect2(-0.6, -5.6, 1.2, 6.2)]
	h.obstacles = [
		AABB(Vector3(0.15, 0, -2.7), Vector3(0.45, 0.1, 0.3)),
		AABB(Vector3(-0.6, 0, -4.0), Vector3(0.35, 0.1, 0.2)),
	]
	return h
