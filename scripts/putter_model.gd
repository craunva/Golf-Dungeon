class_name PutterModel
extends RefCounted
## Builds the putter mesh. The player's only visible "body" is the club, in VR
## and on desktop, so cosmetic putters later only need to swap this.
## Origin is the grip; the shaft runs along -Z; the child "Head" (its origin is
## the middle of the blade) sits at the end.
## Head axes: X heel to toe, Y the swing direction, Z sole to top.

const LENGTH := 0.85
## A mini golf blade: long toe to heel, thin front to back. Toe to heel was
## 0.12; Casey asked for a slightly longer, more mini golf looking head
## (2026-12-09). The VR hit box uses this size too.
const HEAD_SIZE := Vector3(0.135, 0.022, 0.03)   # toe-heel, front-back, height

## The shaft comes out of the head at an angle, so the sole lies flat when the
## club is held leaning the way the game holds it (Casey's drawing,
## 2026-12-15). Degrees between the shaft and the head's upright; the toe
## points away from the golfer. GUESS from a headset screenshot.
const LIE_DEG := 22.0
## How far the shaft joins from the middle of the blade, toward the heel (m).
const SHAFT_TO_HEEL := 0.028
## How see-through your own club is while you can't putt (another golfer
## still putting, the enemy phase, already putted this round), so you can
## tell at a glance when it's your go again (Casey, 2026-12-20). 0 = solid.
## GUESS: "slightly translucent".
const WAIT_TRANSPARENCY := 0.55
## How fast a club fades between solid and see-through (transparency per s).
const FADE_RATE := 5.0


## The head's fixed rotation on the shaft.
static func head_basis() -> Basis:
	return Basis(Vector3.UP, deg_to_rad(LIE_DEG))


## The middle of the blade, in the putter's own space, at a given shaft length.
static func head_position(length := LENGTH) -> Vector3:
	return Vector3(0, 0, -length) + head_basis().x * SHAFT_TO_HEEL


## The shaft length (grip to where it joins the head) a putter is set to.
static func length_of(p: Node3D) -> float:
	return ((p.get_node("Shaft") as MeshInstance3D).mesh as CylinderMesh).height


static func build() -> Node3D:
	var p := Node3D.new()
	p.name = "Putter"
	var metal := StandardMaterial3D.new()
	metal.albedo_color = Color(0.75, 0.75, 0.8)
	metal.metallic = 0.8
	metal.roughness = 0.3

	var shaft := MeshInstance3D.new()
	shaft.name = "Shaft"
	var sm := CylinderMesh.new()
	sm.top_radius = 0.007
	sm.bottom_radius = 0.005
	sm.height = LENGTH
	shaft.mesh = sm
	shaft.rotation_degrees = Vector3(90, 0, 0)   # cylinder is Y-up; lay it along -Z
	shaft.position = Vector3(0, 0, -LENGTH / 2)
	shaft.material_override = metal
	p.add_child(shaft)

	var grip := MeshInstance3D.new()
	var gm := CylinderMesh.new()
	gm.top_radius = 0.014
	gm.bottom_radius = 0.012
	gm.height = 0.25
	grip.mesh = gm
	grip.rotation_degrees = Vector3(90, 0, 0)
	grip.position = Vector3(0, 0, -0.05)
	var gmat := StandardMaterial3D.new()
	gmat.albedo_color = Color(0.1, 0.1, 0.1)
	grip.material_override = gmat
	p.add_child(grip)

	var head := Node3D.new()
	head.name = "Head"
	head.transform = Transform3D(head_basis(), head_position())
	p.add_child(head)
	var hm := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = HEAD_SIZE
	hm.mesh = bm
	hm.material_override = metal
	head.add_child(hm)
	return p


## Change the club's length (grip to where the shaft joins the head), stretching the shaft. Used by VR to
## keep the head on the floor whatever height the hand is at.
static func set_length(p: Node3D, length: float) -> void:
	var shaft := p.get_node("Shaft") as MeshInstance3D
	(shaft.mesh as CylinderMesh).height = length
	shaft.position = Vector3(0, 0, -length / 2)
	var head := p.get_node("Head") as Node3D
	head.position = head_position(length)


## Make the club's meshes see-through by `t` (0 solid, 1 invisible). Labels
## on it (VR hearts) stay solid. At 0 the meshes draw in the opaque pass again
## (SeeThrough: through the materials, as the Mobile renderer needs).
static func set_transparency(p: Node3D, t: float) -> void:
	SeeThrough.apply(p, t)


static func transparency_of(p: Node3D) -> float:
	return SeeThrough.amount(p)


## Move the club's see-through amount toward `target`; returns the new amount.
static func fade_toward(p: Node3D, target: float, delta: float) -> float:
	var t := transparency_of(p)
	if t != target:
		set_transparency(p, move_toward(t, target, FADE_RATE * delta))
	return transparency_of(p)
