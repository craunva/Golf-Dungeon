class_name WristCard
extends Node3D
## VR: the hole card (HoleCard: hole number, par, strokes, hearts, what clears
## the hole) on the off hand's wrist like a watch, shown while you look at it
## (Casey, 2026-12-20: nothing hovering over the flag). VRPlayer moves it with
## the off hand every frame and calls `follow`.

## Where the face sits from the grip pose, for the LEFT hand (x mirrored for
## the right): behind the fist toward the wrist, out on the back of the hand
## (OpenXR grip +X is out the back of the left hand, into the right palm). GUESS.
const OFFSET := Vector3(0.035, 0.0, 0.095)
const WIDTH_M := 0.17
const SIZE := Vector2(380, 230)
## Shown while the face turns toward the eyes at least this much (cosine of
## the angle between its normal and the way to the eyes), the face is within
## LOOK_CONE_DEG of where the headset looks and closer than MAX_DISTANCE.
const FACING_MIN := 0.55
const LOOK_CONE_DEG := 38.0
const MAX_DISTANCE := 0.75
## Fade in and out (1/s).
const FADE_RATE := 9.0

var panel: VRPanel
var card: HoleCard
## 0 hidden .. 1 fully shown.
var shown := 0.0
var _mat: StandardMaterial3D


func _init() -> void:
	name = "WristCard"
	panel = VRPanel.create(SIZE, WIDTH_M)
	panel.body.collision_layer = 0   # nothing to click: the pointer passes through
	add_child(panel)
	var holder := MarginContainer.new()
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.set_ui(holder)
	card = HoleCard.new()
	card.custom_minimum_size = Vector2(SIZE.x, 0)
	card.size_flags_horizontal = Control.SIZE_FILL
	card.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	holder.add_child(card)
	_mat = panel.mesh.material_override
	panel.mesh.add_to_group(CaptureKit.GROUP_HUD3D)   # bare capture mode hides the face
	_apply(0.0)


## The face's place on `hand` (its global transform); `left_hand` mirrors it.
static func wrist_transform(hand: Transform3D, left_hand: bool) -> Transform3D:
	var side := 1.0 if left_hand else -1.0
	# Face out the back of the hand, its top toward the thumb, text running
	# toward the fingers on the left wrist (toward the elbow on the right),
	# so it reads like a watch with the forearm across the body.
	var normal := Vector3(side, 0, 0)
	var up := Vector3.UP
	var right := up.cross(normal)
	var local := Transform3D(Basis(right, up, normal), Vector3(OFFSET.x * side, OFFSET.y, OFFSET.z))
	return hand * local


## True when a face at `face` is turned to eyes at `eyes` and in view.
static func is_looked_at(face: Transform3D, eyes: Transform3D) -> bool:
	var to_eyes := eyes.origin - face.origin
	var dist := to_eyes.length()
	if dist > MAX_DISTANCE or dist < 0.05:
		return false
	var normal := face.basis.z.normalized()
	if normal.dot(to_eyes / dist) < FACING_MIN:
		return false
	var look := -eyes.basis.z.normalized()
	return look.dot(-to_eyes / dist) > cos(deg_to_rad(LOOK_CONE_DEG))


## Each frame: put the face on the hand and fade it toward shown or hidden.
## `hidden` forces it away (the menu is open).
func follow(hand: Transform3D, left_hand: bool, eyes: Transform3D, delta: float, hidden := false) -> void:
	global_transform = wrist_transform(hand, left_hand)
	var want := 0.0 if hidden or not is_looked_at(global_transform, eyes) else 1.0
	_apply(move_toward(shown, want, delta * FADE_RATE))


func show_info(info: Dictionary) -> void:
	card.show_info(info)


func _apply(t: float) -> void:
	shown = t
	visible = t > 0.0
	_mat.albedo_color = Color(1, 1, 1, t)
	# Draw the card only while it shows (Quest 2 budget).
	panel.viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS if visible else SubViewport.UPDATE_DISABLED
