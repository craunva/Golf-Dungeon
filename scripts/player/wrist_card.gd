class_name WristCard
extends Node3D
## VR: the hole card (HoleCard: hole number, par, strokes, hearts, what clears
## the hole) on the off hand's wrist like a watch, shown while you look at it
## (Casey, 2026-12-20: nothing hovering over the flag). VRPlayer moves it with
## the off hand every frame and calls `follow`.

## Where the card sits from the grip pose: a little above the hand and back
## toward the wrist (the same side the workshop's wrist palette uses). GUESS.
##
## Casey could not make the first version show on the Quest (2026-12-21): it
## needed the face of a watch on one side of the wrist turned to the eyes,
## and the side was a guess from the OpenXR axes. Now the card turns to face
## you on its own and shows whenever the raised off hand is looked at.
const OFFSET := Vector3(0.0, 0.07, 0.06)
const WIDTH_M := 0.17
const SIZE := Vector2(380, 230)
## Shown while the card is within LOOK_CONE_DEG of where the headset looks,
## closer than MAX_DISTANCE and the hand no more than MAX_BELOW_EYES under
## the eyes (so a hand hanging by the hip while putting never shows it),
## after SHOW_DELAY seconds of that.
const LOOK_CONE_DEG := 30.0
const MAX_DISTANCE := 0.65
const MAX_BELOW_EYES := 0.6
const SHOW_DELAY := 0.12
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


var _looked := 0.0


## The card's place for `hand` (its global transform) and the eyes: OFFSET
## from the hand, turned to face the eyes and upright.
static func wrist_transform(hand: Transform3D, eyes: Transform3D) -> Transform3D:
	var at := hand.origin + hand.basis * OFFSET
	var to_eyes := eyes.origin - at
	if to_eyes.length() < 0.01:
		return Transform3D(Basis(), at)
	var up := eyes.basis.y if absf(to_eyes.normalized().dot(eyes.basis.y)) < 0.95 else Vector3.UP
	# looking_at points -Z at the target: point it away from the eyes so +Z,
	# the readable side, faces them.
	return Transform3D(Basis.looking_at(-to_eyes, up), at)


## True when a card at `at` is in view, near and the hand is raised.
static func is_looked_at(at: Vector3, eyes: Transform3D) -> bool:
	var to_card := at - eyes.origin
	var dist := to_card.length()
	if dist > MAX_DISTANCE or dist < 0.05:
		return false
	if eyes.origin.y - at.y > MAX_BELOW_EYES:
		return false
	var look := -eyes.basis.z.normalized()
	return look.dot(to_card / dist) > cos(deg_to_rad(LOOK_CONE_DEG))


## Each frame: put the card by the hand and fade it toward shown or hidden.
## `hidden` forces it away (the menu is open).
func follow(hand: Transform3D, eyes: Transform3D, delta: float, hidden := false) -> void:
	follow_hands([hand], eyes, delta, hidden)


## Which of `hands` the card is by (index), for tests.
var hand_index := 0


## The card by whichever hand is raised and looked at (Casey, 2026-12-21:
## also at the club's grip when you hold the putter up). It stays on the
## hand it is showing by while that one is still looked at.
func follow_hands(hands: Array, eyes: Transform3D, delta: float, hidden := false) -> void:
	var pick := hand_index if hand_index < hands.size() else 0
	if not is_looked_at(wrist_transform(hands[pick], eyes).origin, eyes):
		for i in hands.size():
			if is_looked_at(wrist_transform(hands[i], eyes).origin, eyes):
				pick = i
				break
	if pick != hand_index and shown > 0.0:
		pick = hand_index if hand_index < hands.size() else pick   # fade out where it is first
	hand_index = pick
	global_transform = wrist_transform(hands[pick], eyes)
	var seen := not hidden and is_looked_at(global_position, eyes)
	_looked = _looked + delta if seen else 0.0
	var want := 1.0 if seen and (_looked >= SHOW_DELAY or shown > 0.0) else 0.0
	_apply(move_toward(shown, want, delta * FADE_RATE))


func show_info(info: Dictionary) -> void:
	card.show_info(info)


func _apply(t: float) -> void:
	shown = t
	visible = t > 0.0
	_mat.albedo_color = Color(1, 1, 1, t)
	# Draw the card only while it shows (Quest 2 budget).
	panel.viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS if visible else SubViewport.UPDATE_DISABLED
