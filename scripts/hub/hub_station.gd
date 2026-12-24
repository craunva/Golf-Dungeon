@tool
extends Node3D
## One station of the hub (scripts/hub/hub.gd): a place in the mead hall that
## will open one part of the game (the Continue stone, the map table, the
## practice green...). In the grey-box it is a blockout prop with a sign.
##
## Stations are nodes under World/Stations in hub.tscn, so they are moved by
## dragging them in the Godot editor (a tool script, so the sign shows there
## too); the hub reads where they are when it loads, and its report (walk
## times, sight lines) follows. The station's origin is on the floor and its
## front faces +z.

## Short name the code knows it by ("continue", "map", "green"...).
@export var id := ""
## What the sign says (it may run over two lines).
@export_multiline var title := ""
## One or two lines under the title once a visitor is at the station: what it
## will do.
@export_multiline var blurb := ""
## Where a visitor stands to use it, in this node's space. Walk times are
## measured to this point and the desktop glide ends here.
@export var stand := Vector3(0, 0, 1.1)
## How close (m, flat) to the stand point counts as being at the station.
@export var reach := 1.2
## A station you stand round rather than in front of (the hearth's ready
## ring): its radius in metres. Being inside it counts as being there.
@export var ring := 0.0
## Not used since the names are cut into boards (BOARDS); kept so hub.tscn loads.
@export var sign_height := 2.1
## Where a station without a place in BOARDS puts its signpost (floor point).
@export var sign_at := Vector3.ZERO
## The station's number on the desktop (keys 1-9 glide to it); set by the hub.
var number := 0
var active := false
## Show the blurb over the station once a visitor is at it (VR; the desktop
## HUD carries it instead).
var show_blurb := true
## What using the station does ("A: open the map"), under the blurb (VR).
var prompt := "":
	set(v):
		prompt = v
		if is_node_ready():
			_refresh()
var sign_board: MeshInstance3D
var _blurb: Label3D

const DIM := Color(0.86, 0.84, 0.8)
## The station's name is cut into boards (Casey, 2026-12-24: no floating text
## all over the hall). Where they hang, in the station's space, per station:
## [the boards' middle, turn about y (rad), on a post?, letter height (m)].
## Any other station gets a post beside it.
const BOARDS := {
	"continue": [Vector3(0.0, 1.38, -0.25), 0.0, true, 0.085],
	"hearth": [Vector3(-1.95, 1.3, 1.45), 0.18, true, 0.11],
	"map": [Vector3(0.0, 0.6, 0.1), 0.0, false, 0.075],
	"green": [Vector3(1.3, 1.3, -2.4), -0.6, true, 0.11],
	"challenges": [Vector3(0.0, 2.42, 0.1), 0.0, false, 0.12],
	"cosmetics": [Vector3(0.0, 2.05, 0.25), 0.0, false, 0.1],
	"guests": [Vector3(0.78, 1.1, 0.0), -0.15, true, 0.085],
	"options": [Vector3(0.0, 1.62, 0.12), 0.0, false, 0.08],
}
const BOARD_H := 0.22      # sign_board_a's height at scale 1, for letters 0.11 m high


func _ready() -> void:
	_build_sign()
	_blurb = Label3D.new()
	_blurb.name = "Blurb"
	_blurb.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_blurb.font_size = 40
	_blurb.pixel_size = 0.0018
	_blurb.outline_size = 10
	_blurb.modulate = DIM
	_blurb.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_blurb.visible = false
	add_child(_blurb)
	_refresh()


func _board() -> Array:
	return BOARDS.get(id, [sign_at + Vector3(-0.75, 1.1, 0.1), 0.1, true, 0.09])


## One board per line of the title, hung a little crooked, on a post or on
## the station's own woodwork, all one mesh.
func _build_sign() -> void:
	var b := _board()
	var h: float = b[3]
	var lines := title.to_upper().split("\n")
	var pm := PaletteMesher.new(hash(id) & 0xffff)
	var k := h / 0.11
	var step := BOARD_H * k + 0.012
	for i in lines.size():
		var tilt: float = [0.018, -0.026][i % 2] * (1.0 if hash(id) % 2 else -1.0)
		var xf := Transform3D(Basis(Vector3.BACK, tilt), Vector3(0.02 * (i % 2), ((lines.size() - 1) / 2.0 - i) * step, 0.0))
		var w := CarvedText.width(lines[i], h) + h * 1.9
		pm.model(xf * Transform3D(Basis.from_scale(Vector3(w, k, 1.0)), Vector3.ZERO), "sign_board_a" if i % 2 == 0 else "sign_board_b")
		CarvedText.write(pm, xf, lines[i], h, "paint_cream", 1)
	if b[2]:
		var top: float = (b[0] as Vector3).y + lines.size() * step / 2.0 + 0.06
		pm.model(Transform3D(Basis.from_scale(Vector3(1.0, top, 1.0)), Vector3(0, -(b[0] as Vector3).y, -0.075)), "sign_post")
	sign_board = MeshInstance3D.new()
	sign_board.name = "Sign"
	sign_board.mesh = PaletteMesher.make_mesh(pm.commit())
	sign_board.transform = Transform3D(Basis(Vector3.UP, float(b[1])), b[0])
	add_child(sign_board)


func _refresh() -> void:
	if _blurb == null:
		return
	_blurb.text = blurb + ("\n" + prompt if prompt != "" else "")
	_blurb.visible = active and show_blurb and not _blurb.text.is_empty()


## Half the sign's width and height (m).
func sign_half_size() -> Vector2:
	var h: float = _board()[3]
	var lines := title.split("\n")
	var w := 0.0
	for l in lines:
		w = maxf(w, CarvedText.width(l, h) + h * 1.9)
	return Vector2(w, lines.size() * (BOARD_H * h / 0.11 + 0.012)) * 0.5


## The title on one line (HUD text, reports).
func plain_title() -> String:
	return title.replace("\n", " ")


## Keep the words a visitor at the station reads (VR) under its sign, a
## little toward eyes at `eye` (world space).
func face(eye: Vector3) -> void:
	if _blurb == null or not _blurb.visible:
		return
	var home: Vector3 = _board()[0]
	var to_eye := to_local(eye) - home
	to_eye.y = 0.0
	_blurb.position = home + to_eye.normalized() * minf(0.3, to_eye.length() * 0.35) - Vector3(0, sign_half_size().y + 0.05, 0)


## Where a visitor stands (world space, on the floor).
func stand_point() -> Vector3:
	return global_transform * stand


## The middle of the sign (world space): what you look for from across the hall.
func sign_point() -> Vector3:
	return global_transform * (_board()[0] as Vector3)


## Is a visitor at floor point `p` at this station?
func at(p: Vector3) -> bool:
	var s := stand_point()
	if Vector2(p.x - s.x, p.z - s.z).length() <= reach:
		return true
	var o := global_position
	return ring > 0.0 and Vector2(p.x - o.x, p.z - o.z).length() <= ring + 0.3


func set_active(on: bool) -> void:
	if active == on:
		return
	active = on
	_refresh()
