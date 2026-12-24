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
## Height of the sign over the floor (m).
@export var sign_height := 2.1
## Where the sign hangs, as a floor point in this node's space: over the
## station itself unless set (the practice green's hangs over its middle).
@export var sign_at := Vector3.ZERO
## The station's number on the desktop (keys 1-9 glide to it); set by the hub.
var number := 0:
	set(v):
		number = v
		_refresh()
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
var label: Label3D
var _blurb: Label3D

const GOLD := Color("#E8C55A")
const DIM := Color(0.86, 0.84, 0.8)
## Signs are sized for this distance (m) and grow or shrink with the viewer's,
## between the two limits, so one across the hall is still read and one at
## arm's length does not fill the view.
const SIGN_REF := 6.0
const SIGN_NEAR := 1.2
const SIGN_FAR := 10.0
const SIGN_FONT := 72
const SIGN_CLEAR := 0.75     # how far (m) the words come toward the viewer
const SIGN_PIXEL := 0.0028
## A letter's width as a share of the font size, near enough for sight lines.
const SIGN_LETTER := 0.5


func _ready() -> void:
	label = Label3D.new()
	label.name = "Sign"
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.font_size = SIGN_FONT
	label.pixel_size = SIGN_PIXEL
	label.outline_size = 16
	label.modulate = GOLD
	label.position = sign_at + Vector3(0, sign_height, 0)
	add_child(label)
	_blurb = Label3D.new()
	_blurb.name = "Blurb"
	_blurb.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_blurb.font_size = 40
	_blurb.pixel_size = 0.0022
	_blurb.outline_size = 10
	_blurb.modulate = DIM
	_blurb.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_blurb.position = sign_at + Vector3(0, sign_height - 0.16, 0)
	_blurb.visible = false
	add_child(_blurb)
	_refresh()


func _refresh() -> void:
	if label == null:
		return
	label.text = title if number <= 0 else "%s  [%d]" % [title, number]
	_blurb.text = blurb + ("\n" + prompt if prompt != "" else "")
	_blurb.visible = active and show_blurb and not _blurb.text.is_empty()


## How much the sign is scaled for a viewer whose eyes are at `eye`.
func sign_scale(eye: Vector3) -> float:
	return clampf(sign_point().distance_to(eye), SIGN_NEAR, SIGN_FAR) / SIGN_REF


## Half the sign's width and height (m) as that viewer sees it.
func sign_half_size(eye: Vector3) -> Vector2:
	var em := SIGN_FONT * SIGN_PIXEL * sign_scale(eye)
	var lines := title.split("\n")
	var longest := 0
	for l in lines:
		longest = maxi(longest, l.length())
	return Vector2(longest * SIGN_LETTER * em * 0.5, lines.size() * em * 0.5)


## The title on one line (HUD text, reports).
func plain_title() -> String:
	return title.replace("\n", " ")


## Size the sign for a viewer whose eyes are at `eye` (world space).
func face(eye: Vector3) -> void:
	if label == null:
		return
	var k := sign_scale(eye)
	label.scale = Vector3.ONE * k
	# The words stand a little toward the viewer: they turn to face you, and
	# one half used to sink into the shelf or board they hang over.
	var home := sign_at + Vector3(0, sign_height, 0)
	var to_eye := to_local(eye) - home
	to_eye.y = 0.0
	var lift := to_eye.normalized() * minf(SIGN_CLEAR, to_eye.length() * 0.35)
	label.position = home + lift
	_blurb.scale = Vector3.ONE * minf(k, 1.0)
	_blurb.position = sign_at + Vector3(0, sign_height - (0.06 + 0.1 * title.split("\n").size()) * k, 0) + lift


## Where a visitor stands (world space, on the floor).
func stand_point() -> Vector3:
	return global_transform * stand


## The middle of the sign (world space): what you look for from across the hall.
func sign_point() -> Vector3:
	return global_transform * (sign_at + Vector3(0, sign_height, 0))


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
