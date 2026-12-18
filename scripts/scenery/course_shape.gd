@tool
class_name CourseShape
extends Marker3D
## One piece of a course backdrop's layout (`Course`, 2026-12-14): drag it,
## turn it and size it in the editor and the course rebuilds round it.
##
## The marker stands at the middle of the piece, on its floor: its y is the
## floor height (snapped to the 0.5 m hole steps when read; not a jetty,
## whose boards sit just under the felt of a lane laid on it), its -Z is the
## piece's "forward" (the way play runs over a terrace, the way a mound's
## door or the arrival faces, the open end of the boss chamber).
##
## Kinds:
## - TERRACE: flat ground a hole sits on. `hole` (10-18, 0 = none) says which
##   hole of the chapter it is meant for; tools/fit_course.gd puts that hole on it.
## - MOUND: a closed burial mound for the view (size.x across); a dark
##   door with a stone frame on its -Z side.
## - CHAMBER: an open-air walled chamber (the boss hole): flat floor, a dry
##   stone wall round it with a wide gap at -Z (the way down) and a narrow
##   one at +Z (the way in), a high seat at the +Z end.
## - JETTY: a timber deck on piles over the water, at the marker's height.
## - SPOT: a note where the land offers something to build a hole round
##   (a stream crossing, a drop, a passage); a post and sign, shown only
##   while designing (editor, chapter map, hole builder), never in play.
## - ARRIVAL: where the players step out of the chieftain's barrow after
##   hole 9 (a stand-in barrow with its door, behind the marker).

enum Kind {TERRACE, MOUND, CHAMBER, JETTY, SPOT, ARRIVAL}

const KIND_NAMES := ["terrace", "mound", "chamber", "jetty", "spot", "arrival"]

@export var kind: Kind = Kind.TERRACE
## Metres: x across, y along forward (-Z). A mound uses x as its diameter.
@export var size := Vector2(12, 12)
## Mounds: dome height (m).
@export var height := 4.5
## Which hole of the chapter goes here (10-18), 0 = none.
@export var hole := 0
## Shown on the spot sign (and on a terrace's label while designing).
@export var note := ""
## Extra blockout dressing round a terrace: "", "ship_stones", "palisade",
## "cairn_ring"; on a mound, "loop" makes it a hollow mound with one wide doorway a hole goes in and out of.
@export var dressing := ""
## Chamber only (2026-12-18, the boss field): the walled room inside the
## marker's field, its size (zero: the old ring of walls round the whole
## marker) and middle (shape-local x, z). The marker's size is the field the
## ground is levelled for.
@export var room := Vector2.ZERO
@export var room_offset := Vector2.ZERO
## Chamber: the room's sides left broken open, of "n", "e", "s", "w"
## (shape-local, n = forward), comma separated: no wall there, the hole's own
## rubble stands on the line.
@export var open_sides := ""
## Chamber: one doorway in a wall, "side:along:width" (along = local x on n/s
## sides, local z on e/w sides, from the room's middle).
@export var door := ""
## Chamber: stubs of the old building's walls standing on the field, as
## "x1,z1,x2,z2" runs (shape-local metres) separated by ";". The hole leaves
## those cells out (railed off), so they only keep the old building's shape
## (Casey 2026-12-18).
@export var ruins := ""


## Plain data for Course.build (course-local metres).
func to_plain(course: Node3D) -> Dictionary:
	var xf := course.global_transform.affine_inverse() * global_transform if is_inside_tree() and course.is_inside_tree() \
			else _local_to(course)
	var f := -xf.basis.z
	var y := xf.origin.y if kind == Kind.JETTY else snappedf(xf.origin.y, TileCatalog.STEP)
	return {"kind": KIND_NAMES[kind], "pos": Vector3(xf.origin.x, y, xf.origin.z),
			"yaw": atan2(-f.x, -f.z), "size": size, "height": height, "hole": hole, "note": note, "dressing": dressing,
			"room": room, "room_offset": room_offset, "open_sides": open_sides, "door": door, "ruins": ruins,
			"name": String(name)}


## Transform relative to `course` without the tree (instanced, not added yet).
func _local_to(course: Node3D) -> Transform3D:
	var xf := transform
	var p := get_parent() as Node3D
	while p != null and p != course:
		xf = p.transform * xf
		p = p.get_parent() as Node3D
	return xf
