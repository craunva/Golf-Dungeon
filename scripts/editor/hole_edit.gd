class_name HoleEdit
extends RefCounted
## The workshop's edit command layer: every change to a hole goes through
## here, so undo/redo, autosave and (later) the desktop editor share one path.
## Works on plain HoleData; nothing here knows about VR.
##
## Tiles always sit on the 2 m grid. Objects are placed freely (metres), with
## optional snapping to SNAP_STEP and SNAP_DEG. Undo keeps whole-hole
## snapshots (holes are small, and it can never get out of step).
##
## Edges: a tile edge gets a rail when it is a wall side, or an open side with
## no matching neighbour, so cells placed next to each other join on their own
## and outside edges are railed. toggle_edge flips one edge either way: an
## outside edge opens (the ball can fall off), a joined edge gets a rail.

signal changed

const SNAP_STEP := 0.25
const SNAP_DEG := 15.0
const MAX_UNDO := 200
## Objects the palette offers, with their default params.
const OBJECTS := {
	"block": {},
	"pillar": {"radius": 0.15},
	"rock": {"radius": 0.18},
	"kicker": {"size": [0.8, 0.15, 0.45]},
	"low_wall": {"size": [1.6, 0.08, 0.15]},
	"torch": {},
	"cup": {},
	"tee_spot": {},   # a free tee: replaces the hole's tee (tile or object)
	# Crypt props (2026-12-03, Casey: a wooden plank and other theme items).
	# Plank: a board lying on the floor (roll over it; with free height it
	# can bridge a gap). Barrel, crate, urn, coffin: bumpers that bounce like
	# rails. Candles, skull, bones: decoration, nothing to hit.
	"plank": {"size": [1.2, 0.04, 0.22]},
	"barrel": {"radius": 0.15},
	"crate": {"size": [0.3, 0.3, 0.3]},
	"urn": {"radius": 0.1},
	"coffin": {"size": [0.6, 0.14, 0.26]},
	"candles": {},
	"skull": {},
	"bones": {},
	# Palette low-poly crypt pieces (2026-12-12): a skeleton asleep in a
	# nightcap (decoration), and the crypt wall niche it sleeps in (a solid
	# stone block 1.94 m wide, its opening facing the way it is turned).
	"skeleton": {},
	"crypt_niche": {},
	# A timber footbridge (Blender, course_bridge_*; 2026-12-21) under a bridge
	# deck: decoration only, the deck itself is small floor on layer 1. It runs
	# along its z, `length` by `width` metres, its top at the deck's ends
	# (params.base); `arch` > 0 is the arched one, its +x railing broken
	# mid-span. Posts under the deck are left out where it stands.
	"bridge": {"length": 10.0, "width": 1.5, "arch": 0.0},
	# Hidden pipe: a mouth in the floor here, the ball comes out at `to`
	# (metres from the mouth) facing r. Placed in two steps in the workshop.
	"pipe": {"to": [0.0, -2.0], "speed": 1.0, "spread": 0.0},   # speed: x exit speed; spread: +- degrees of random aim
	# Moving parts (phase 3): see MovingPart for what each param does.
	"gate": {"width": 1.6, "lift": 0.35, "period": 4.0, "phase": 0.0},
	"sliding_wall": {"size": [0.6, 0.15, 0.2], "travel": 1.0, "period": 3.0, "phase": 0.0},
	"piston": {"size": [0.4, 0.15, 0.3], "travel": 0.6, "period": 3.0, "phase": 0.0},
	# The Club Forge (chapter 5): a trip hammer over the lane (`span` is the
	# clear width between its frame's posts) and a conveyor belt running the
	# way it is turned (towards -Z at r = 0) at `speed` m/s (WindField).
	"hammer": {"size": [1.0, 0.3, 0.4], "lift": 0.5, "down": 0.45, "period": 3.0, "phase": 0.0},
	"belt": {"size": [1.0, 2.0], "speed": BallPhysics.BELT_SPEED},
	"anvil": {"size": [0.42, 0.45, 0.36]},   # a bumper, like a crate
	# Cardboard cutout enemies (combat): fixed, facing the way they are turned.
	"slime": {},
	"caster": {},
	"patroller": {"travel": 1.5},   # slides along its track (across its facing), never turns
	"shield_wall": {},
	"troll_bowler": {},
	"bellows_dwarf": {},   # the Club Forge: puffs a cone of air that rolls a resting ball away
	# Healing only (Casey: no upgrades). The brazier heals everyone: handcrafted holes only.
	"heal_spot": {"charges": 2},
	"mead_horn": {},
	"brazier": {},
	# The Longest Night (Christmas bonus chapter, 2026-12-20). The snowman
	# lobs snowballs; the nutcracker only falls from behind; the Door-Slammer
	# is a door (the doorway is where it is placed) with a Lad beside it; the
	# Lad in the presents is one "present_lad" among plain "present" decoys.
	"snowman": {},
	"nutcracker": {},
	"door_slammer": {},
	"present_lad": {},
	"present": {},
	# The boss of The Longest Night (PrankFight): the heap the Lads sit on, and
	# a present of a wave holding a pit, a snow burst or nothing. Enemies and
	# lanterns with params.wave are presents of that wave too.
	"prank_pile": {},
	"prank_present": {"wave": 1, "holds": "empty"},
	# Lights when a ball rolls past; its ring then heals (Pickup).
	"lantern": {},
	# A wind lane (chapter 2, WindField): placed at its middle, it blows the
	# way it is turned (towards -Z at r = 0) over `size` [across, along]
	# metres and pushes the ball `strength` m/s^2. A carved horn stands at its
	# upwind end (`horn` false leaves it out; `horn_x` moves it across).
	# `pulse` [period, share, phase] makes it puff, `bellows` true stands a
	# pair of forge bellows there (chapter 5).
	"wind": {"size": [1.5, 2.0], "strength": BallPhysics.WIND_ACCEL},
}
## Where a cup object may go (design doc suggestions, not yet confirmed by
## Casey; set CUP_RULES false to allow anywhere with floor): flat floor only,
## and the rim at least CUP_CLEARANCE from any rail or open edge.
const CUP_RULES := true
const CUP_CLEARANCE := 0.10

var hole: HoleData
## Where save() writes when no path is given ("" = pick one from the id).
var path := ""
var dirty := false
## Undo/redo snapshots: the whole hole as zstd-compressed JSON (a few KB even
## for big sculpted holes, where a Dictionary copy was hundreds of KB each).
var _undo: Array[PackedByteArray] = []
var _redo: Array[PackedByteArray] = []
## While a tile is lifted (held in a hand) the snapshot from before the lift.
var _lift_before := PackedByteArray()
## Read-only views of the hole (its layout, small floor per layer, squares by
## cell), worked out once per change instead of on every call: the tools ask
## for them every frame. `_invalidate()` runs on every change.
var _cache := {}


func get_layout() -> HoleLayout:
	if not _cache.has("layout"):
		_cache.layout = HoleLayout.new(hole)
	return _cache.layout


func get_sculpt(layer := 0) -> Sculpt:
	var key := "sc%d" % layer
	if not _cache.has(key):
		_cache[key] = Sculpt.new(hole, layer)
	return _cache[key]


func get_layers() -> Array[Sculpt]:
	var out: Array[Sculpt] = []
	for l in Sculpt.layers_in(hole):
		out.append(get_sculpt(l))
	return out


## Square index per Vector3i(x, z, layer), for square_index and layers_at.
func _square_map() -> Dictionary:
	if not _cache.has("squares"):
		var m := {}
		for i in hole.sculpt.size():
			var q: Dictionary = hole.sculpt[i]
			m[Vector3i(q.x, q.z, int(q.get("layer", 0)))] = i
		_cache.squares = m
	return _cache.squares


func _invalidate() -> void:
	_cache.clear()


## Inside begin_stroke/end_stroke every change joins one undo step.
var _in_stroke := false
var _stroke_saved := false


func _init(h: HoleData = null) -> void:
	hole = h if h != null else blank()


## A new hole: a tee, one straight and a cup, so it is playable from the start.
static func blank() -> HoleData:
	var h := HoleData.new()
	h.id = HoleData._new_id()
	h.hole_name = "New hole"
	h.author = "Casey"
	h.par = 2
	h.add_tile("tee", 0, 0, 1).add_tile("straight", 0, 0, 0).add_tile("cup", 0, 0, -1)
	h.refresh()
	return h


# --- Undo --------------------------------------------------------------------

## The hole as compressed JSON: 4-byte length, then the zstd bytes.
func _snapshot() -> PackedByteArray:
	var raw := hole.to_json().to_utf8_buffer()
	var out := PackedByteArray()
	out.resize(4)
	out.encode_u32(0, raw.size())
	out.append_array(raw.compress(FileAccess.COMPRESSION_ZSTD))
	return out


func _restore(snap: PackedByteArray) -> void:
	var size := snap.decode_u32(0)
	var raw := snap.slice(4).decompress(size, FileAccess.COMPRESSION_ZSTD)
	var h := HoleData.from_json(raw.get_string_from_utf8())
	if h != null:
		hole = h


## Group the changes of one trigger drag into a single undo step.
func begin_stroke() -> void:
	_in_stroke = true
	_stroke_saved = false


func end_stroke() -> void:
	_in_stroke = false
	_stroke_saved = false


## Call before a change: records the undo step.
func _begin() -> void:
	if _in_stroke:
		if _stroke_saved:
			return
		_stroke_saved = true
	_undo.append(_snapshot())
	if _undo.size() > MAX_UNDO:
		_undo.pop_front()
	_redo.clear()


func _done() -> void:
	_invalidate()
	hole.refresh()
	dirty = true
	changed.emit()


func can_undo() -> bool:
	return not _undo.is_empty()


func can_redo() -> bool:
	return not _redo.is_empty()


func undo() -> bool:
	if _undo.is_empty() or not _lift_before.is_empty():
		return false
	_redo.append(_snapshot())
	_restore(_undo.pop_back())
	_done()
	return true


func redo() -> bool:
	if _redo.is_empty() or not _lift_before.is_empty():
		return false
	_undo.append(_snapshot())
	_restore(_redo.pop_back())
	_done()
	return true


# --- Tiles -------------------------------------------------------------------

## World cells (x, z) a tile of type `t` covers with its origin at x, z turned r.
static func footprint(t: String, x: int, z: int, r: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for c in TileCatalog.get_def(t).get("cells", []):
		var rc := TileCatalog.rotate_cell(c, r)
		out.append(Vector2i(x + rc.x, z + rc.y))
	return out


## Index of the tile covering cell (x, z), or -1.
func tile_at(cell: Vector2i) -> int:
	for i in hole.tiles.size():
		var tile: Dictionary = hole.tiles[i]
		if cell in footprint(tile.t, tile.x, tile.z, tile.r):
			return i
	return -1


## True when a tile could go here without covering another one. Tiles never
## share a cell column (their stone bases would cut through each other).
func fits(t: String, x: int, z: int, r: int, ignore := -1) -> bool:
	if not TileCatalog.has(t):
		return false
	for c in footprint(t, x, z, r):
		if absi(c.x) > HoleData.MAX_SIZE.x or absi(c.y) > HoleData.MAX_SIZE.z:
			return false
		var i := tile_at(c)
		if i >= 0 and i != ignore:
			return false
	return true


## Only one tee per hole: placing a new one moves it (the old tee is removed).
func place_tile(t: String, x: int, y: int, z: int, r := 0) -> bool:
	if not fits(t, x, z, r) or absi(y) > HoleData.MAX_SIZE.y:
		return false
	_begin()
	if TileCatalog.get_def(t).get("feature", "") == "tee":
		for i in range(hole.tiles.size() - 1, -1, -1):
			if TileCatalog.get_def(hole.tiles[i].t).get("feature", "") == "tee":
				_take_tile(i)
		_drop_tee_objects()
	hole.add_tile(t, x, y, z, r)
	_done()
	return true


## A hole has one tee. A new tee object takes over: other tee objects go,
## and a tee tile becomes the same floor without the tee (a dead end facing
## the same way), so no floor disappears.
func _clear_tees_for_object() -> void:
	_drop_tee_objects()
	for t in hole.tiles:
		if TileCatalog.get_def(t.t).get("feature", "") == "tee":
			t.t = "dead_end"
			t.r = posmod(int(t.r) + 180, 360)


func _drop_tee_objects() -> void:
	for i in range(hole.objects.size() - 1, -1, -1):
		if hole.objects[i].get("type", "") == "tee_spot":
			hole.objects.remove_at(i)


## Remove the tile covering `cell`. Its neighbours keep their floors; the
## edges that faced it get rails again (or stay open if toggled open).
func erase_at(cell: Vector2i) -> bool:
	var i := tile_at(cell)
	if i < 0:
		return false
	_begin()
	_take_tile(i)
	_done()
	return true


## Lift a tile out of the hole to carry it: it is removed (with the edge
## toggles and objects on it) and handed back in its own local form. Finish
## with drop_lifted or cancel_lift; the whole move is one undo step.
func lift_tile(i: int) -> Dictionary:
	if i < 0 or i >= hole.tiles.size() or not _lift_before.is_empty():
		return {}
	_lift_before = _snapshot()
	var carried := _take_tile(i)
	hole.refresh()
	_invalidate()
	changed.emit()
	return carried


## Put a lifted tile down at x, y, z turned r. Returns false (and leaves it
## held) when it does not fit there.
func drop_lifted(carried: Dictionary, x: int, y: int, z: int, r: int) -> bool:
	if _lift_before.is_empty() or not fits(carried.tile.t, x, z, r):
		return false
	_put_tile(carried, x, y, z, r)
	_undo.append(_lift_before)
	_redo.clear()
	_lift_before = PackedByteArray()
	_done()
	return true


## Give up carrying: the tile goes back where it was.
func cancel_lift() -> void:
	if _lift_before.is_empty():
		return
	_restore(_lift_before)
	_lift_before = PackedByteArray()
	hole.refresh()
	_invalidate()
	changed.emit()


## Pull tile i out with everything that belongs to it, in tile-local form:
## {tile, edges: [{list, local: Vector2i, d}], objects: [{o, local: Vector2, dr}]}
func _take_tile(i: int) -> Dictionary:
	var tile: Dictionary = hole.tiles[i]
	var cells := footprint(tile.t, tile.x, tile.z, tile.r)
	var origin := Vector2i(tile.x, tile.z)
	var carried := {"tile": tile.duplicate(), "edges": [], "objects": []}
	for list_name in ["open_edges", "rails"]:
		var list: Array[Dictionary] = hole.get(list_name)
		for k in range(list.size() - 1, -1, -1):
			var e: Dictionary = list[k]
			var c := Vector2i(e.x, e.z)
			if c in cells:
				carried.edges.append({"list": list_name,
						"local": TileCatalog.rotate_cell(c - origin, -tile.r),
						"d": TileCatalog.rotate_dir(e.d, -tile.r)})
				list.remove_at(k)
	for k in range(hole.objects.size() - 1, -1, -1):
		var o: Dictionary = hole.objects[k]
		var xz := object_xz(o)
		if Vector2i(roundi(xz.x / TileCatalog.CELL), roundi(xz.y / TileCatalog.CELL)) in cells:
			var rel := TileCatalog.unrotate_point(xz - Vector2(origin) * TileCatalog.CELL, tile.r)
			carried.objects.append({"o": o.duplicate(true), "local": rel, "dr": int(o.r) - int(tile.r)})
			hole.objects.remove_at(k)
	hole.tiles.remove_at(i)
	return carried


func _put_tile(carried: Dictionary, x: int, y: int, z: int, r: int) -> void:
	var t: Dictionary = carried.tile
	hole.add_tile(t.t, x, y, z, r)
	var origin := Vector2i(x, z)
	for e in carried.edges:
		var c: Vector2i = origin + TileCatalog.rotate_cell(e.local, r)
		var d := TileCatalog.rotate_dir(e.d, r)
		if e.list == "rails":
			hole.add_rail(c.x, y, c.y, d)
		else:
			hole.add_open_edge(c.x, y, c.y, d)
	var dy: int = y - int(t.y)
	for item in carried.objects:
		var o: Dictionary = item.o
		var xz: Vector2 = Vector2(origin) * TileCatalog.CELL + TileCatalog.rotate_point(item.local, r)
		o.y = int(o.y) + dy
		if (o.get("params", {}) as Dictionary).has("base"):
			o.params.base = float(o.params.base) + dy * TileCatalog.STEP
		_set_object_xz(o, xz, posmod(int(item.dr) + r, 360))
		hole.objects.append(o)


# --- Selections (box select: move, copy, delete) ----------------------------

## Everything inside the cells from a to b (corners, inclusive): tiles with
## any cell inside, small floor squares and objects standing inside.
## {tiles, squares, objects: index lists, lo, hi: Vector2i cells}
func select_box(a: Vector2i, b: Vector2i) -> Dictionary:
	var lo := Vector2i(mini(a.x, b.x), mini(a.y, b.y))
	var hi := Vector2i(maxi(a.x, b.x), maxi(a.y, b.y))
	var inside := func(c: Vector2i) -> bool: return c.x >= lo.x and c.x <= hi.x and c.y >= lo.y and c.y <= hi.y
	var sel := {"tiles": [], "squares": [], "objects": [], "lo": lo, "hi": hi}
	for i in hole.tiles.size():
		var t: Dictionary = hole.tiles[i]
		for c in footprint(t.t, t.x, t.z, t.r):
			if inside.call(c):
				sel.tiles.append(i)
				break
	for i in hole.sculpt.size():
		if inside.call(Sculpt.cell_of_fine(Vector2i(hole.sculpt[i].x, hole.sculpt[i].z))):
			sel.squares.append(i)
	for i in hole.objects.size():
		var xz := object_xz(hole.objects[i])
		if inside.call(Vector2i(roundi(xz.x / TileCatalog.CELL), roundi(xz.y / TileCatalog.CELL))):
			sel.objects.append(i)
	return sel


static func selection_empty(sel: Dictionary) -> bool:
	return sel.is_empty() or (sel.tiles.is_empty() and sel.squares.is_empty() and sel.objects.is_empty())


## A copy of the selection with positions relative to `anchor` (a cell), so
## it can be put down anywhere in whole cells. Leaves the hole alone.
## `skip_tee`: leave the tee out (copies; a hole has one tee).
func clip_from(sel: Dictionary, anchor: Vector2i, skip_tee := false) -> Dictionary:
	var clip := {"tiles": [], "edges": [], "squares": [], "square_rails": [], "objects": []}
	var cells := {}
	for i in sel.tiles:
		var t: Dictionary = (hole.tiles[i] as Dictionary).duplicate()
		if skip_tee and TileCatalog.get_def(t.t).get("feature", "") == "tee":
			continue
		for c in footprint(t.t, t.x, t.z, t.r):
			cells[c] = true
		t.x -= anchor.x
		t.z -= anchor.y
		clip.tiles.append(t)
	for list_name in ["open_edges", "rails"]:
		for e in hole.get(list_name):
			if cells.has(Vector2i(e.x, e.z)):
				clip.edges.append({"list": list_name, "x": e.x - anchor.x, "y": e.y, "z": e.z - anchor.y, "d": e.d})
	var fine := anchor * Sculpt.PER_CELL
	var squares := {}
	for i in sel.squares:
		var q: Dictionary = (hole.sculpt[i] as Dictionary).duplicate(true)
		squares[Vector3i(q.x, q.z, int(q.get("layer", 0)))] = true
		q.x -= fine.x
		q.z -= fine.y
		clip.squares.append(q)
	for e in hole.sculpt_rails:
		if squares.has(Vector3i(e.x, e.z, int(e.get("layer", 0)))):
			var ce := (e as Dictionary).duplicate()
			ce.x = e.x - fine.x
			ce.z = e.z - fine.y
			clip.square_rails.append(ce)
	for i in sel.objects:
		var o: Dictionary = (hole.objects[i] as Dictionary).duplicate(true)
		if skip_tee and o.get("type", "") == "tee_spot":
			continue
		clip.objects.append({"o": o, "xz": object_xz(o) - Vector2(anchor) * TileCatalog.CELL})
	return clip


## The clip turned by steps x 90 degrees about its anchor cell (positive =
## the same way a tile's r turns: north to west). Tiles, edge toggles, small
## floor (with corner heights, cuts and rails) and objects all turn.
static func rotate_clip(clip: Dictionary, steps: int) -> Dictionary:
	var out: Dictionary = clip.duplicate(true)
	for k in posmod(steps, 4):
		out = _rotate_clip_once(out)
	return out


static func _rotate_clip_once(clip: Dictionary) -> Dictionary:
	var out := {"tiles": [], "edges": [], "squares": [], "square_rails": [], "objects": []}
	for t in clip.tiles:
		var nt: Dictionary = (t as Dictionary).duplicate()
		var c := TileCatalog.rotate_cell(Vector2i(t.x, t.z), 90)
		nt.x = c.x
		nt.z = c.y
		nt.r = posmod(int(t.r) + 90, 360)
		out.tiles.append(nt)
	for e in clip.edges:
		var ne: Dictionary = (e as Dictionary).duplicate()
		var c := TileCatalog.rotate_cell(Vector2i(e.x, e.z), 90)
		ne.x = c.x
		ne.z = c.y
		ne.d = TileCatalog.rotate_dir(e.d, 90)
		out.edges.append(ne)
	# A square (x, z) covers x..x+1: turning its middle (x+0.5, z+0.5) by 90
	# lands on square (z, -x-1). Corners move NW->SW, NE->NW, SE->NE, SW->SE.
	var corner_to := [Sculpt.SW, Sculpt.NW, Sculpt.NE, Sculpt.SE]
	for q in clip.squares:
		var nq: Dictionary = (q as Dictionary).duplicate(true)
		nq.x = int(q.z)
		nq.z = -int(q.x) - 1
		var h: Array = q.h
		var nh := [0.0, 0.0, 0.0, 0.0]
		for i in 4:
			nh[corner_to[i]] = float(h[i])
		nq.h = nh
		if q.has("cut"):
			nq.cut = Sculpt.CUTS[corner_to[Sculpt.CUTS.find(q.cut)]]
		out.squares.append(nq)
	for e in clip.square_rails:
		var ne: Dictionary = (e as Dictionary).duplicate()
		ne.x = int(e.z)
		ne.z = -int(e.x) - 1
		if e.d != "x":
			ne.d = TileCatalog.rotate_dir(e.d, 90)
		out.square_rails.append(ne)
	for item in clip.objects:
		var o: Dictionary = (item.o as Dictionary).duplicate(true)
		o.r = posmod(int(o.r) + 90, 360)
		if o.type == "pipe" and o.get("params") is Dictionary:
			var tv: Array = o.params.get("to", [0.0, -2.0])
			var tr := TileCatalog.rotate_point(Vector2(float(tv[0]), float(tv[1])), 90)
			o.params.to = [snappedf(tr.x, 0.001), snappedf(tr.y, 0.001)]
		if CurveWall.is_curve(o) and o.get("params") is Dictionary:
			o.params.points = _turned_points(o.params.get("points", []), 90)
		if o.type == "rail" and o.get("params") is Dictionary:
			# A freestanding rail's ends are unrotated metres from its centre.
			for k in ["a", "b"]:
				var e: Array = o.params.get(k, [0.5 if k == "b" else -0.5, 0.0])
				var v := TileCatalog.rotate_point(Vector2(float(e[0]), float(e[1])), 90)
				o.params[k] = [snappedf(v.x, 0.001), snappedf(v.y, 0.001)]
		out.objects.append({"o": o, "xz": TileCatalog.rotate_point(item.xz, 90)})
	return out


# --- Mirror (Casey, 2026-12-03: mirroring doubles set piece variety) ---------

## The clip flipped left-right about its anchor cell's x = 0 line (cell x ->
## -x). Tiles turn into their mirror image (mirror_tile: the same tile turned,
## or its twin such as east/west side hills), edge toggles, small floor
## (corner heights, cuts, rails) and objects (positions, facings, rail ends,
## pipe exits) all flip.
static func mirror_clip(clip: Dictionary) -> Dictionary:
	var out := {"tiles": [], "edges": [], "squares": [], "square_rails": [], "objects": []}
	var swap_d := {"e": "w", "w": "e", "n": "n", "s": "s", "x": "x"}
	for t in clip.tiles:
		var nt: Dictionary = (t as Dictionary).duplicate()
		var m := mirror_tile(t.t, int(t.r))
		nt.t = m[0]
		nt.r = m[1]
		nt.x = -int(t.x)
		out.tiles.append(nt)
	for e in clip.edges:
		var ne: Dictionary = (e as Dictionary).duplicate()
		ne.x = -int(e.x)
		ne.d = swap_d[e.d]
		out.edges.append(ne)
	for q in clip.squares:
		var nq: Dictionary = (q as Dictionary).duplicate(true)
		nq.x = -int(q.x) - 1
		var h: Array = q.h
		nq.h = [h[Sculpt.NE], h[Sculpt.NW], h[Sculpt.SW], h[Sculpt.SE]]
		if q.has("cut"):
			nq.cut = {"nw": "ne", "ne": "nw", "se": "sw", "sw": "se"}[q.cut]
		out.squares.append(nq)
	for e in clip.square_rails:
		var ne: Dictionary = (e as Dictionary).duplicate()
		ne.x = -int(e.x) - 1
		ne.d = swap_d[e.d]
		out.square_rails.append(ne)
	for item in clip.objects:
		var o: Dictionary = (item.o as Dictionary).duplicate(true)
		o.r = posmod(-int(o.r), 360)
		if o.get("params") is Dictionary:
			for k in ["a", "b", "to"]:
				if o.params.has(k) and o.params[k] is Array and (o.params[k] as Array).size() == 2:
					o.params[k] = [-float(o.params[k][0]), float(o.params[k][1])]
			if o.params.has("horn_x"):
				o.params.horn_x = -float(o.params.horn_x)   # a wind lane's horn changes sides
			if CurveWall.is_curve(o):
				var mp := []
				for q in o.params.get("points", []):
					mp.append([-float(q[0]), float(q[1])])
				o.params.points = mp
		out.objects.append({"o": o, "xz": Vector2(-item.xz.x, item.xz.y)})
	return out


static var _mirror_cache := {}

## [tile, r] that is the mirror image (x -> -x) of tile t turned r. Found
## by comparing shapes (sockets, floor heights, rails, banks, holes) over
## every catalog tile and turn, so new tiles mirror with no table to keep.
static func mirror_tile(t: String, r: int) -> Array:
	var key := "%s:%d" % [t, posmod(r, 360)]
	if _mirror_cache.has(key):
		return _mirror_cache[key]
	var want := _tile_sig(t, r, true)
	var found := [t, posmod(-r, 360)]
	var order := [t] + TileCatalog.ids().filter(func(i): return i != t)
	var done := false
	for cand in order:
		for r2 in [0, 90, 180, 270]:
			if _tile_sig(cand, r2, false) == want:
				found = [cand, r2]
				done = true
				break
		if done:
			break
	_mirror_cache[key] = found
	return found


## A tile's shape turned r (and flipped x -> -x when `mirror`), as text.
static func _tile_sig(t: String, r: int, mirror: bool) -> String:
	var def := TileCatalog.get_def(t)
	var parts: Array[String] = []
	var mp := func(v: Vector2) -> Vector2: return Vector2(-v.x, v.y) if mirror else v
	var md := func(d: String) -> String: return ({"e": "w", "w": "e"} as Dictionary).get(d, d) if mirror else d
	var fmt := func(v: Vector2) -> String: return "%d,%d" % [roundi(v.x * 100), roundi(v.y * 100)]
	for so in def.get("sockets", []):
		var c: Vector2 = mp.call(Vector2(TileCatalog.rotate_cell(so.cell, r)))
		parts.append("s%s,%s,%s,%d" % [fmt.call(c), md.call(TileCatalog.rotate_dir(so.d, r)), so.type, int(so.h)])
	for c in def.get("cells", []):
		for i in 4:
			for j in 4:
				var lp := Vector2(c) * TileCatalog.CELL + Vector2(-0.75 + 0.5 * i, -0.75 + 0.5 * j)
				var h := TileCatalog.local_floor_height(def, lp)
				parts.append("h%s=%s" % [fmt.call(mp.call(TileCatalog.rotate_point(lp, r))), "n" if is_nan(h) else str(roundi(h * 1000))])
	for w in def.get("walls", []):
		var a: String = fmt.call(mp.call(TileCatalog.rotate_point(w[0], r)))
		var b: String = fmt.call(mp.call(TileCatalog.rotate_point(w[1], r)))
		parts.append("w" + (a + "|" + b if a < b else b + "|" + a))
	for hr in def.get("holes", []):
		var rc: Rect2 = hr
		var lo := Vector2(INF, INF)
		var hi := -lo
		for v in [rc.position, rc.end, Vector2(rc.position.x, rc.end.y), Vector2(rc.end.x, rc.position.y)]:
			var wv: Vector2 = mp.call(TileCatalog.rotate_point(v, r))
			lo = lo.min(wv)
			hi = hi.max(wv)
		parts.append("o%s|%s" % [fmt.call(lo), fmt.call(hi)])
	if def.get("floor", "") == "gap":
		parts.append("gap%d" % (posmod(r, 180) / 90))   # the trench runs across x or z (samples miss it)
	for k in ["bank", "curve"]:
		var corner: String = def.get(k, "")
		if corner != "":
			var v := Vector2(-1.0 if corner.contains("w") else 1.0, -1.0 if corner.contains("n") else 1.0)
			parts.append(k + fmt.call(mp.call(TileCatalog.rotate_point(v, r))))
	for k in ["feature", "spikes", "floor"]:
		if def.has(k):
			parts.append("%s=%s" % [k, def[k]])
	parts.sort()
	return ";".join(parts)


## Cells the clip covers, relative to its anchor: [lo, hi] (inclusive), or
## [] when it is empty.
static func clip_bounds(clip: Dictionary) -> Array:
	var cells: Array[Vector2i] = []
	for t in clip.tiles:
		cells.append_array(footprint(t.t, t.x, t.z, t.r))
	for q in clip.squares:
		cells.append(Sculpt.cell_of_fine(Vector2i(q.x, q.z)))
	for item in clip.objects:
		cells.append(Vector2i(roundi(item.xz.x / TileCatalog.CELL), roundi(item.xz.y / TileCatalog.CELL)))
	if cells.is_empty():
		return []
	var lo := cells[0]
	var hi := cells[0]
	for c in cells:
		lo = Vector2i(mini(lo.x, c.x), mini(lo.y, c.y))
		hi = Vector2i(maxi(hi.x, c.x), maxi(hi.y, c.y))
	return [lo, hi]


## Can the clip go down anywhere on the small floor grid? True when it has
## no tiles (tiles and their edge toggles stay on the 2 m grid); small floor
## and objects then move in 0.25 m steps (Casey, 2026-12-09: draw half a
## shape, copy, mirror and put it right next to the other half).
static func is_fine_clip(clip: Dictionary) -> bool:
	return (clip.tiles as Array).is_empty() and (clip.edges as Array).is_empty()


## The clip moved by `fine` small floor squares (0.25 m each).
static func shift_clip(clip: Dictionary, fine: Vector2i) -> Dictionary:
	var out: Dictionary = clip.duplicate(true)
	for q in out.squares:
		q.x = int(q.x) + fine.x
		q.z = int(q.z) + fine.y
	for e in out.square_rails:
		e.x = int(e.x) + fine.x
		e.z = int(e.z) + fine.y
	for item in out.objects:
		item.xz = (item.xz as Vector2) + Vector2(fine) * Sculpt.Q
	return out


## The clip as a hole of its own at the origin (for the see-through ghost).
static func clip_hole(clip: Dictionary) -> HoleData:
	var h := HoleData.new()
	for t in clip.tiles:
		h.add_tile(t.t, t.x, t.y, t.z, t.r)
	for e in clip.edges:
		if e.list == "rails":
			h.add_rail(e.x, e.y, e.z, e.d)
		else:
			h.add_open_edge(e.x, e.y, e.z, e.d)
	for q in clip.squares:
		h.add_square(q.x, q.z, q.h, str(q.get("cut", "")), int(q.get("layer", 0)))
	for e in clip.square_rails:
		h.sculpt_rails.append(e.duplicate())
	for item in clip.objects:
		var o: Dictionary = (item.o as Dictionary).duplicate(true)
		_set_object_xz(o, item.xz, o.r)
		h.objects.append(o)
	return h


## Can the clip go down with its anchor at `at`? (Its tiles must land on
## free cells; small floor and objects can go anywhere.)
func fits_clip(clip: Dictionary, at: Vector2i) -> bool:
	for t in clip.tiles:
		if not fits(t.t, t.x + at.x, t.z + at.y, t.r):
			return false
	return true


func _remove_selection(sel: Dictionary) -> void:
	var cells := {}
	for i in sel.tiles:
		var t: Dictionary = hole.tiles[i]
		for c in footprint(t.t, t.x, t.z, t.r):
			cells[c] = true
	for list_name in ["open_edges", "rails"]:
		var list: Array[Dictionary] = hole.get(list_name)
		for k in range(list.size() - 1, -1, -1):
			if cells.has(Vector2i(list[k].x, list[k].z)):
				list.remove_at(k)
	var squares := {}
	for i in sel.squares:
		squares[Vector3i(hole.sculpt[i].x, hole.sculpt[i].z, int(hole.sculpt[i].get("layer", 0)))] = true
	for k in range(hole.sculpt_rails.size() - 1, -1, -1):
		var re: Dictionary = hole.sculpt_rails[k]
		if squares.has(Vector3i(re.x, re.z, int(re.get("layer", 0)))):
			hole.sculpt_rails.remove_at(k)
	for pair in [["tiles", hole.tiles], ["squares", hole.sculpt], ["objects", hole.objects]]:
		var idx: Array = (sel[pair[0]] as Array).duplicate()
		idx.sort()
		var list: Array = pair[1]
		for k in range(idx.size() - 1, -1, -1):
			list.remove_at(idx[k])
	# The square map is stale now: mirroring put the flipped copy back by
	# looking squares up in it, and wrote heights into the wrong squares or
	# off the end of the list (the builder stopped on that error: Casey,
	# 2026-12-09, "the game froze when I ... tried to mirror free drawn floor").
	_invalidate()


func _put_clip(clip: Dictionary, at: Vector2i, dy: int) -> void:
	for t in clip.tiles:
		if TileCatalog.get_def(t.t).get("feature", "") == "tee":
			for i in range(hole.tiles.size() - 1, -1, -1):
				if TileCatalog.get_def(hole.tiles[i].t).get("feature", "") == "tee":
					_take_tile(i)
			_drop_tee_objects()
		hole.add_tile(t.t, t.x + at.x, int(t.y) + dy, t.z + at.y, t.r)
	for e in clip.edges:
		if e.list == "rails":
			hole.add_rail(e.x + at.x, int(e.y) + dy, e.z + at.y, e.d)
		else:
			hole.add_open_edge(e.x + at.x, int(e.y) + dy, e.z + at.y, e.d)
	var fine := at * Sculpt.PER_CELL
	var lift := dy * TileCatalog.STEP
	for q in clip.squares:
		var c := Vector2i(q.x + fine.x, q.z + fine.y)
		var ql := int(q.get("layer", 0))
		var h: Array = []
		for v in q.h:
			h.append(float(v) + lift)
		var i := square_index(c, ql)
		if i >= 0:
			hole.sculpt[i].h = h
			if q.has("cut"):
				hole.sculpt[i].cut = q.cut
			else:
				hole.sculpt[i].erase("cut")
		else:
			hole.add_square(c.x, c.y, h, str(q.get("cut", "")), ql)
	for e in clip.square_rails:
		var c := Vector2i(e.x + fine.x, e.z + fine.y)
		var el := int(e.get("layer", 0))
		if not hole.is_sculpt_railed(c.x, c.y, e.d, el):
			var ne := {"x": c.x, "z": c.y, "d": e.d}
			if el > 0:
				ne.layer = el
			hole.sculpt_rails.append(ne)
	for item in clip.objects:
		var o: Dictionary = (item.o as Dictionary).duplicate(true)
		if o.get("type", "") == "tee_spot":
			_clear_tees_for_object()
		o.y = int(o.y) + dy
		if (o.get("params", {}) as Dictionary).has("base"):
			o.params.base = float(o.params.base) + dy * TileCatalog.STEP
		_set_object_xz(o, item.xz + Vector2(at) * TileCatalog.CELL, o.r)
		hole.objects.append(o)


## Flip the selection left-right where it stands (one undo step).
func mirror_selection(sel: Dictionary) -> bool:
	if selection_empty(sel):
		return false
	var lo: Vector2i = sel.lo
	var hi: Vector2i = sel.hi
	var clip := mirror_clip(clip_from(sel, lo))
	_begin()
	_remove_selection(sel)
	_put_clip(clip, lo + Vector2i(hi.x - lo.x, 0), 0)
	_done()
	return true


func delete_selection(sel: Dictionary) -> bool:
	if selection_empty(sel):
		return false
	_begin()
	_remove_selection(sel)
	_done()
	return true


## Put down a copy (one undo step). False if its tiles would cover others.
func paste_clip(clip: Dictionary, at: Vector2i, dy := 0) -> bool:
	if not fits_clip(clip, at):
		return false
	_begin()
	_put_clip(clip, at, dy)
	_done()
	return true


## Lift a selection to carry it (like lift_tile): finish with drop_clip or
## cancel_lift; the whole move is one undo step.
func lift_selection(sel: Dictionary, anchor: Vector2i) -> Dictionary:
	if selection_empty(sel) or not _lift_before.is_empty():
		return {}
	_lift_before = _snapshot()
	var clip := clip_from(sel, anchor)
	_remove_selection(sel)
	hole.refresh()
	_invalidate()
	changed.emit()
	return clip


func drop_clip(clip: Dictionary, at: Vector2i, dy := 0) -> bool:
	if _lift_before.is_empty() or not fits_clip(clip, at):
		return false
	_put_clip(clip, at, dy)
	_undo.append(_lift_before)
	_redo.clear()
	_lift_before = PackedByteArray()
	_done()
	return true


# --- Edges -------------------------------------------------------------------

## Sockets on the edge between cell (x, z) and its neighbour in direction d
## (from both sides), with their current state.
func edge_sockets(x: int, z: int, d: String, fresh := false) -> Array[Dictionary]:
	var layout := HoleLayout.new(hole) if fresh else get_layout()
	var dv: Vector2i = TileCatalog.DIR_VEC[d]
	var out: Array[Dictionary] = []
	for s in layout.sockets:
		if (s.cell.x == x and s.cell.z == z and s.d == d) \
				or (s.cell.x == x + dv.x and s.cell.z == z + dv.y and s.d == TileCatalog.OPPOSITE[d]):
			out.append(s)
	return out


## Does this edge have a rail now? null when no tile touches it.
func edge_railed(x: int, z: int, d: String) -> Variant:
	var socks := edge_sockets(x, z, d)
	if socks.is_empty():
		return null
	for s in socks:
		if s.wall:
			return true
	return false


## Flip one edge: railed -> open, open -> railed. Returns false if no tile
## touches it.
func toggle_edge(x: int, z: int, d: String) -> bool:
	var socks := edge_sockets(x, z, d)
	if socks.is_empty():
		return false
	var railed: bool = edge_railed(x, z, d)
	_begin()
	for s in socks:
		var cx: int = s.cell.x
		var cy: int = s.cell.y
		var cz: int = s.cell.z
		_remove_edge(hole.rails, cx, cy, cz, s.d)
		_remove_edge(hole.open_edges, cx, cy, cz, s.d)
	if railed:
		# Open it: every side that would still get a rail by default is opened.
		var after := edge_sockets(x, z, d, true)
		for s in after:
			if s.wall:
				hole.add_open_edge(s.cell.x, s.cell.y, s.cell.z, s.d)
	elif not edge_sockets(x, z, d, true).any(func(s): return s.wall):
		# Rail it: clearing an "open" toggle may already be enough; otherwise
		# it is a joined edge and gets a rail on both sides.
		for s in socks:
			hole.add_rail(s.cell.x, s.cell.y, s.cell.z, s.d)
	_done()
	return true


static func _remove_edge(list: Array[Dictionary], x: int, y: int, z: int, d: String) -> void:
	var i := HoleData._edge_index(list, x, y, z, d)
	while i >= 0:
		list.remove_at(i)
		i = HoleData._edge_index(list, x, y, z, d)


## The edge of cell (x, z) nearest a point inside it (metres, hole space).
static func nearest_edge(p: Vector2) -> Dictionary:
	var cell := Vector2i(roundi(p.x / TileCatalog.CELL), roundi(p.y / TileCatalog.CELL))
	var rel := p - Vector2(cell) * TileCatalog.CELL
	var d := ""
	if absf(rel.x) > absf(rel.y):
		d = "e" if rel.x > 0 else "w"
	else:
		d = "s" if rel.y > 0 else "n"
	return {"cell": cell, "d": d}


# --- Sculpted floor (small squares on the 0.25 m grid) ------------------------

func square_index(c: Vector2i, layer := 0) -> int:
	return _square_map().get(Vector3i(c.x, c.y, layer), -1)


## Layers that have a square at c.
func layers_at(c: Vector2i) -> Array[int]:
	var out: Array[int] = []
	var m := _square_map()
	for l in HoleData.MAX_LAYER + 1:
		if m.has(Vector3i(c.x, c.y, l)):
			out.append(l)
	return out


## Would a square at c with top heights h_lo..h_hi on `layer` keep the
## headroom bridges need from the other floors at c? (A deck's underside must
## be Sculpt.HEADROOM above anything below it, including tile floor; floor
## painted under a deck must stay that far below the deck.)
func headroom_ok(c: Vector2i, h_lo: float, h_hi: float, layer: int) -> bool:
	var tile_h := NAN
	var t := tile_at(Sculpt.cell_of_fine(c))
	if t >= 0:
		tile_h = HoleLayout.floor_height(hole.tiles[t], Sculpt.centre(c))
	if layer > 0 and not is_nan(tile_h) and h_lo - Sculpt.DECK_THICKNESS - tile_h < Sculpt.HEADROOM - 1e-4:
		return false
	for ql in layers_at(c):
		if ql == layer:
			continue
		var q: Dictionary = hole.sculpt[square_index(c, ql)]
		var lo := float((q.h as Array).min())
		var hi := float((q.h as Array).max())
		if ql > layer:
			# The other square is a deck above this one.
			if lo - Sculpt.DECK_THICKNESS - h_hi < Sculpt.HEADROOM - 1e-4:
				return false
		elif h_lo - Sculpt.DECK_THICKNESS - hi < Sculpt.HEADROOM - 1e-4:
			return false
	return true


## Paint flat squares at height h (metres) on a layer (0 = solid floor,
## 1+ = bridge deck). Existing squares there on that layer are set to that
## height. Squares that would break a bridge's headroom are skipped. Returns
## false when nothing changed.
func paint_squares(cells: Array[Vector2i], h: float, layer := 0) -> bool:
	var todo: Array[Vector2i] = []
	for c in cells:
		var i := square_index(c, layer)
		if (i < 0 or hole.sculpt[i].h != [h, h, h, h] or hole.sculpt[i].has("cut")) and headroom_ok(c, h, h, layer):
			todo.append(c)
	if todo.is_empty() or hole.sculpt.size() + todo.size() > HoleData.MAX_SCULPT:
		return false
	_begin()
	for c in todo:
		var i := square_index(c, layer)
		if i >= 0:
			hole.sculpt[i].h = [h, h, h, h]
			hole.sculpt[i].erase("cut")   # painting makes it whole again
		else:
			hole.add_square(c.x, c.y, [h, h, h, h], "", layer)
	_done()
	return true


## Put down the small version of tile `id` (SmallTiles) turned by r, its
## centre on fine grid point `at` (metres = at * Sculpt.Q), its floor at
## height h (metres) on `layer`. Small floor already under it on that layer is
## replaced (holes in it cut through). One undo step; false if it has no
## small version, would break a bridge's headroom or the square cap.
func place_small(id: String, at: Vector2i, r: int, h: float, layer := 0) -> bool:
	var clip := SmallTiles.clip(id, r)
	if clip.is_empty():
		return false
	for q in clip.squares:
		var hh: Array = q.h
		if not headroom_ok(Vector2i(q.x, q.z) + at, float(hh.min()) + h, float(hh.max()) + h, layer):
			return false
	if hole.sculpt.size() + clip.squares.size() > HoleData.MAX_SCULPT:
		return false
	_begin()
	# Clear the footprint on this layer, with its rails.
	var clear := {}
	for f in SmallTiles.footprint(id, r):
		clear[Vector3i(f.x + at.x, f.y + at.y, layer)] = true
	for k in range(hole.sculpt.size() - 1, -1, -1):
		var q: Dictionary = hole.sculpt[k]
		if clear.has(Vector3i(q.x, q.z, int(q.get("layer", 0)))):
			hole.sculpt.remove_at(k)
	for k in range(hole.sculpt_rails.size() - 1, -1, -1):
		var e: Dictionary = hole.sculpt_rails[k]
		if clear.has(Vector3i(e.x, e.z, int(e.get("layer", 0)))):
			hole.sculpt_rails.remove_at(k)
	for q in clip.squares:
		var hh: Array = []
		for v in q.h:
			hh.append(snappedf(float(v) + h, 0.001))
		hole.add_square(int(q.x) + at.x, int(q.z) + at.y, hh, str(q.get("cut", "")), layer)
	for e in clip.square_rails:
		var ne := {"x": int(e.x) + at.x, "z": int(e.z) + at.y, "d": e.d}
		if layer > 0:
			ne.layer = layer
		hole.sculpt_rails.append(ne)
	var origin := Vector2(at) * Sculpt.Q
	for item in clip.objects:
		var o: Dictionary = (item.o as Dictionary).duplicate(true)
		var xz: Vector2 = item.xz + origin
		o.params.base = snappedf(float(o.params.get("base", 0.0)) + h, 0.001)
		o.y = floori(h / TileCatalog.STEP + 1e-4)
		if o.type == "cup":
			o.params.erase("base")   # a cup sits on whatever floor is there
			o.y = level_at(xz)
		_set_object_xz(o, xz, o.r)
		hole.objects.append(o)
	_done()
	return true


# --- Fresh snow (HoleData.snow) ------------------------------------------------
# Kept in the hole as rectangles; edited here as fine squares.

## Every fine square with fresh snow on it: {Vector2i: true}.
func snow_cells() -> Dictionary:
	if not _cache.has("snow"):
		var cells := {}
		for e in hole.snow:
			for z in int(e.d):
				for x in int(e.w):
					cells[Vector2i(int(e.x) + x, int(e.z) + z)] = true
		_cache.snow = cells
	return _cache.snow


func snow_at(c: Vector2i) -> bool:
	return snow_cells().has(c)


## Lay fresh snow on these fine squares (on = false: clear it). Snow only
## goes where there is floor. One undo step; false if nothing changed.
func paint_snow(cells: Array[Vector2i], on := true) -> bool:
	var now := snow_cells().duplicate()
	var layout := get_layout()
	var changed_any := false
	for c in cells:
		if on == now.has(c):
			continue
		if on and is_nan(layout.floor_at(Sculpt.centre(c))):
			continue
		if on:
			now[c] = true
		else:
			now.erase(c)
		changed_any = true
	if not changed_any:
		return false
	var packed := pack_snow(now)
	if packed.size() > HoleData.MAX_SNOW:
		return false
	_begin()
	hole.snow = packed
	_done()
	return true


## Fine squares as the fewest rows of rectangles: runs along x, joined down z
## where the next row has the same run.
static func pack_snow(cells: Dictionary) -> Array[Dictionary]:
	var rows := {}
	for c in cells:
		if not rows.has(c.y):
			rows[c.y] = []
		(rows[c.y] as Array).append(c.x)
	var zs := rows.keys()
	zs.sort()
	var out: Array[Dictionary] = []
	var open := {}   # Vector2i(x, w) -> index in out, runs of the row above
	var last_z := -(1 << 30)
	for z in zs:
		var xs: Array = rows[z]
		xs.sort()
		var runs: Array[Vector2i] = []
		for x in xs:
			if not runs.is_empty() and runs[-1].x + runs[-1].y == x:
				runs[-1].y += 1
			else:
				runs.append(Vector2i(x, 1))
		var next_open := {}
		for run in runs:
			if z == last_z + 1 and open.has(run):
				out[open[run]].d += 1
				next_open[run] = open[run]
			else:
				out.append({"x": run.x, "z": z, "w": run.y, "d": 1})
				next_open[run] = out.size() - 1
		open = next_open
		last_z = z
	return out


## Remove squares at cells on one layer, or on every layer (-1).
func erase_squares(cells: Array[Vector2i], layer := -1) -> bool:
	var hit: Array[int] = []
	var where := {}
	for c in cells:
		for l in layers_at(c):
			if layer >= 0 and l != layer:
				continue
			hit.append(square_index(c, l))
			where[Vector3i(c.x, c.y, l)] = true
	if hit.is_empty():
		return false
	_begin()
	hit.sort()
	for k in range(hit.size() - 1, -1, -1):
		hole.sculpt.remove_at(hit[k])
	for k in where:
		for d in TileCatalog.DIRS + ["x"]:
			_remove_fine_rail(Vector2i(k.x, k.y), d, k.z)
	_done()
	return true


## Slopes: the squares' corners a pull at fine vertex `v` (corner grid
## coordinates, metres = v * Q) moves, and by how much (weight 0..1).
## Starts from the squares touching v whose corner there is at the height of
## the square the point `from` is in (so a raised block beside the floor is
## left alone), then spreads through joined squares that have a corner within
## `radius` metres. Weight falls off smoothly (cosine) to 0 at the radius;
## radius 0 moves just that point. Returns [[square index, corner, weight]].
func slope_region(v: Vector2i, radius: float, from: Vector2, layer := 0) -> Array:
	var sc := get_sculpt(layer)
	var layout := get_layout()
	var vp := Vector2(v) * Sculpt.Q
	var start := Sculpt.fine_of(from)
	var h0 := NAN
	if sc.has(start):
		var cs := Sculpt.corners(start)
		for k in 4:
			if cs[k].distance_to(vp) < 1e-4:
				h0 = float(sc.heights(start)[k])
	var seeds: Array[Vector2i] = []
	for c in [v, v - Vector2i(1, 0), v - Vector2i(0, 1), v - Vector2i(1, 1)]:
		if not sc.has(c):
			continue
		var cs := Sculpt.corners(c)
		for k in 4:
			if cs[k].distance_to(vp) < 1e-4 and (is_nan(h0) or absf(float(sc.heights(c)[k]) - h0) <= Sculpt.JOIN_TOLERANCE):
				seeds.append(c)
	var seen := {}
	var queue := seeds.duplicate()
	for c in seeds:
		seen[c] = true
	var out: Array = []
	while not queue.is_empty():
		var c: Vector2i = queue.pop_front()
		var cs := Sculpt.corners(c)
		var any := false
		for k in 4:
			var d := cs[k].distance_to(vp)
			var w := 0.0
			if radius <= 0.0:
				w = 1.0 if d < 1e-4 else 0.0
			elif d < radius:
				w = 0.5 * (1.0 + cos(PI * d / radius))
			if w > 0.0:
				out.append([sc.index[c], k, w])
				any = true
		if not any or radius <= 0.0:
			continue
		for d in TileCatalog.DIRS:
			var n: Vector2i = c + TileCatalog.DIR_VEC[d]
			if not seen.has(n) and sc.has(n) and sc.edge_kind(c, d, layout) == "square":
				seen[n] = true
				queue.append(n)
	return out


# --- Freehand shapes (draw an outline, then pull it up or fill it) ----------

## Clean up a drawn outline: drop points closer than `min_gap` metres.
## Returns an empty array when it is too small to be a shape.
static func tidy_shape(points: PackedVector2Array, min_gap := 0.08) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p in points:
		if out.is_empty() or out[out.size() - 1].distance_to(p) >= min_gap:
			out.append(p)
	if out.size() >= 2 and out[0].distance_to(out[out.size() - 1]) < min_gap:
		out.remove_at(out.size() - 1)
	if out.size() < 3 or absf(_area(out)) < Sculpt.Q * Sculpt.Q:
		return PackedVector2Array()
	return out


static func _area(poly: PackedVector2Array) -> float:
	var a := 0.0
	for i in poly.size():
		var p := poly[i]
		var q := poly[(i + 1) % poly.size()]
		a += p.x * q.y - q.x * p.y
	return a * 0.5


## Distance from a point to the outline: negative inside, positive outside.
static func shape_distance(poly: PackedVector2Array, p: Vector2) -> float:
	var best := INF
	for i in poly.size():
		var c := Geometry2D.get_closest_point_to_segment(p, poly[i], poly[(i + 1) % poly.size()])
		best = minf(best, c.distance_to(p))
	return -best if Geometry2D.is_point_in_polygon(p, poly) else best


## How much a pull on the shape moves a point: 1 inside a flat top, falling
## smoothly to 0 over `radius` metres outside it. A dome rises from 0 at the
## outline to 1 at the middle (depth = how far in the deepest point is).
static func shape_weight(dist: float, radius: float, dome: bool, depth: float) -> float:
	if dome:
		if dist >= 0.0:
			return 0.0
		var t := clampf(-dist / maxf(depth, 0.01), 0.0, 1.0)
		return 1.0 - (1.0 - t) * (1.0 - t)
	if dist <= 0.0:
		return 1.0
	if dist >= radius:
		return 0.0
	return 0.5 * (1.0 + cos(PI * dist / radius))


## Corners a pull on the shape moves: [[square index, corner, weight]]. Only
## small floor connected (through joins) to the squares inside the outline,
## so a separate raised block next to it stays put.
func shape_region(poly: PackedVector2Array, radius: float, dome: bool, layer := 0) -> Array:
	var sc := get_sculpt(layer)
	var layout := get_layout()
	var depth := 0.0
	var seeds: Array[Vector2i] = []
	for c in sc.index:
		var d := shape_distance(poly, Sculpt.centre(c))
		if d < 0.0:
			seeds.append(c)
		for p in Sculpt.corners(c):
			depth = maxf(depth, -shape_distance(poly, p))
	var seen := {}
	for c in seeds:
		seen[c] = true
	var queue := seeds.duplicate()
	var out: Array = []
	var dist_cache := {}
	while not queue.is_empty():
		var c: Vector2i = queue.pop_front()
		var cs := Sculpt.corners(c)
		var any := false
		for k in 4:
			var key := Vector2i(roundi(cs[k].x / Sculpt.Q), roundi(cs[k].y / Sculpt.Q))
			if not dist_cache.has(key):
				dist_cache[key] = shape_distance(poly, cs[k])
			var w := shape_weight(dist_cache[key], radius, dome, depth)
			if w > 0.0:
				out.append([sc.index[c], k, w])
				any = true
		if not any:
			continue
		for d in TileCatalog.DIRS:
			var n: Vector2i = c + TileCatalog.DIR_VEC[d]
			if not seen.has(n) and sc.has(n) and sc.edge_kind(c, d, layout) == "square":
				seen[n] = true
				queue.append(n)
	return out


## Fill the outline with small floor: every free square whose middle is
## inside, and squares with three corners inside become half squares cut
## along the diagonal, so the edge follows the outline at 45 degrees instead
## of in 25 cm steps. `follow`: drape it over what is there (corners shared
## with small floor take its height, else the tile floor under them, else h);
## otherwise flat at h. Existing squares are left as they are. Returns squares
## added (half squares count).
## round: whole squares over everything the shape touches, plus a round
## floor edge along the outline that cuts them to the curve (one undo
## step). Falls back to the stepped fill (half squares) where the outline
## would cut floor that was already there, and says so in `last_fill_note`.
var last_fill_note := ""
func fill_shape(poly: PackedVector2Array, h: float, follow := false, layer := 0, round := false) -> int:
	last_fill_note = ""
	var lo := Vector2(INF, INF)
	var hi := -lo
	for p in poly:
		lo = lo.min(p)
		hi = hi.max(p)
	var sc := get_sculpt(layer)
	var layout := get_layout()
	var todo := []
	for z in range(floori(lo.y / Sculpt.Q), ceili(hi.y / Sculpt.Q) + 1):
		for x in range(floori(lo.x / Sculpt.Q), ceili(hi.x / Sculpt.Q) + 1):
			var c := Vector2i(x, z)
			if sc.has(c):
				continue
			var cs0 := Sculpt.corners(c)
			var inside: Array[bool] = []
			for k in 4:
				inside.append(Geometry2D.is_point_in_polygon(cs0[k], poly))
			var n_in := inside.count(true)
			var centre_in := Geometry2D.is_point_in_polygon(Sculpt.centre(c), poly)
			var cut := ""
			if round:
				if n_in < 4 and Geometry2D.intersect_polygons(PackedVector2Array(cs0), poly).is_empty():
					continue
			elif n_in == 3:
				cut = Sculpt.CUTS[inside.find(false)]
			elif n_in < 4 and not centre_in:
				continue
			var hs := [h, h, h, h]
			if follow:
				var cs := Sculpt.corners(c)
				for k in 4:
					hs[k] = _ground_at(sc, layout, cs[k], h)
			if not headroom_ok(c, float(hs.min()), float(hs.max()), layer):
				continue
			todo.append([c, hs, cut])
	if round:
		# Would the edge cut floor that was there before? Then fill stepped.
		var simple := CurveWall.simplify(poly, CurveWall.SIMPLIFY)
		if simple.size() > 3 and simple[simple.size() - 1].distance_to(simple[0]) < CurveWall.MIN_GAP:
			simple.remove_at(simple.size() - 1)
		simple = CurveWall.keep_straight(simple, true, CurveWall.STRAIGHT_SPAN, poly)
		if simple.size() > CurveWall.MAX_POINTS:
			simple = CurveWall.simplify(poly, CurveWall.SIMPLIFY * 3)
		var probe := {"type": CurveWall.EDGE_TYPE, "x": 0, "y": 0, "z": 0, "r": 0, "params": {"offset": [0.0, 0.0], "points": CurveWall.relative(simple, Vector2.ZERO)}}
		var outline := CurveWall.outline(probe)
		for c in sc.index:
			var cs1 := Sculpt.corners(c)
			var n1 := 0
			for k in 4:
				if Geometry2D.is_point_in_polygon(cs1[k], outline):
					n1 += 1
			if n1 > 0 and n1 < 4 and not Geometry2D.intersect_polygons(sc.base_polygon(c), outline).is_empty():
				var stepped := fill_shape(poly, h, follow, layer, false)
				last_fill_note = "Filled with stepped edges: a round edge would cut the floor that is already there."
				return stepped
		if todo.is_empty() or hole.sculpt.size() + todo.size() > HoleData.MAX_SCULPT:
			return 0
		_begin()
		for item in todo:
			hole.add_square(item[0].x, item[0].y, item[1], item[2], layer)
		var o := {"type": CurveWall.EDGE_TYPE, "x": 0, "y": level_at(simple[0]), "z": 0, "r": 0, "params": {"layer": layer}}
		_set_object_xz(o, CurveWall.middle(simple), 0)
		o.params.points = CurveWall.relative(simple, CurveWall.centre(o))
		hole.objects.append(o)
		_done()
		return todo.size()
	if todo.is_empty() or hole.sculpt.size() + todo.size() > HoleData.MAX_SCULPT:
		return 0
	_begin()
	for item in todo:
		hole.add_square(item[0].x, item[0].y, item[1], item[2], layer)
	_done()
	return todo.size()


## Height of the ground at a corner point: a small floor corner there, else
## the tile floor, else `fallback`.
func _ground_at(sc: Sculpt, layout: HoleLayout, p: Vector2, fallback: float) -> float:
	var v := Vector2i(roundi(p.x / Sculpt.Q), roundi(p.y / Sculpt.Q))
	for c in [v, v - Vector2i(1, 0), v - Vector2i(0, 1), v - Vector2i(1, 1)]:
		if sc.has(c):
			var cs := Sculpt.corners(c)
			for k in 4:
				if cs[k].distance_to(p) < 1e-4:
					return float(sc.heights(c)[k])
	var t := sc.tile_floor(p, layout)
	return fallback if is_nan(t) else t


# --- Smooth and Flatten brushes -----------------------------------------------

## The grid points of small floor within `radius` of `centre` on one layer,
## each with the square corners that sit on it: {Vector2i vertex: [[i, k]]}.
## Spreads from the square under `centre` through joined squares, so a ledge
## or a separate block next to it is not part of it.
## free = true: every square on the layer within the radius, joined or not
## (so steps and ledges are part of it), and starting off small floor is fine.
func vertex_map(centre: Vector2, radius: float, layer := 0, free := false) -> Dictionary:
	var sc := get_sculpt(layer)
	var layout := get_layout()
	var start := Sculpt.fine_of(centre)
	var r := maxf(radius, Sculpt.Q * 0.75)
	var out := {}
	if free:
		var reach := ceili(r / Sculpt.Q) + 1
		for dz in range(-reach, reach + 1):
			for dx in range(-reach, reach + 1):
				var c: Vector2i = start + Vector2i(dx, dz)
				if not sc.has(c):
					continue
				var cs := Sculpt.corners(c)
				for k in sc.floor_corners(c):
					if cs[k].distance_to(centre) <= r:
						var v := Vector2i(roundi(cs[k].x / Sculpt.Q), roundi(cs[k].y / Sculpt.Q))
						(out.get_or_add(v, []) as Array).append([sc.index[c], k])
		return out
	if not sc.has(start):
		return {}
	var seen := {start: true}
	var queue: Array[Vector2i] = [start]
	while not queue.is_empty():
		var c: Vector2i = queue.pop_front()
		var cs := Sculpt.corners(c)
		var inside := false
		for k in sc.floor_corners(c):
			if cs[k].distance_to(centre) <= r:
				inside = true
				var v := Vector2i(roundi(cs[k].x / Sculpt.Q), roundi(cs[k].y / Sculpt.Q))
				(out.get_or_add(v, []) as Array).append([sc.index[c], k])
		if not inside and c != start:
			continue
		for d in TileCatalog.DIRS:
			var n: Vector2i = c + TileCatalog.DIR_VEC[d]
			if not seen.has(n) and sc.has(n) and sc.edge_kind(c, d, layout) == "square":
				seen[n] = true
				queue.append(n)
	return out


func _vertex_height(v: Array) -> float:
	var t := 0.0
	for ik in v:
		t += float(hole.sculpt[ik[0]].h[ik[1]])
	return t / v.size()


## Flatten: every point within the radius goes to `target` (metres). Points
## shared by joined squares move together, so no steps are opened.
func flatten_step(centre: Vector2, radius: float, target: float, layer := 0) -> bool:
	var vm := vertex_map(centre, radius, layer)
	var changes := []
	for v in vm:
		for ik in vm[v]:
			if absf(float(hole.sculpt[ik[0]].h[ik[1]]) - target) > 1e-5:
				changes.append([ik[0], ik[1], target])
	return set_corner_heights(changes)


## Smooth: each point within the radius moves `strength` (0..1) of the way
## towards the average of its neighbours (more in the middle of the brush).
## free = true (the Smooth brush now): steps and ledges inside the brush are
## smoothed too: corners that meet at a point are brought to one height (a
## step melts into a slope over a few sweeps) and the brush crosses unjoined
## edges. Points on an edge that joins tile floor stay put, so small floor
## stays joined to the tiles it meets.
func smooth_step(centre: Vector2, radius: float, strength := 0.3, layer := 0, free := false) -> bool:
	var r := maxf(radius, Sculpt.Q * 0.75)
	var vm := vertex_map(centre, r, layer, free)
	var h := {}
	for v in vm:
		h[v] = _vertex_height(vm[v])
	var pinned := {}
	if free:
		var sc := get_sculpt(layer)
		var layout := get_layout()
		for v in vm:
			for ik in vm[v]:
				var q: Dictionary = hole.sculpt[ik[0]]
				var c := Vector2i(q.x, q.z)
				for d in TileCatalog.DIRS:
					if Sculpt.EDGE_CORNERS[d].has(ik[1]) and sc.edge_kind(c, d, layout) == "tile":
						pinned[v] = true
	var changes := []
	for v in vm:
		var sum := 0.0
		var n := 0
		for dv in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			if h.has(v + dv):
				sum += h[v + dv]
				n += 1
		if n == 0 or pinned.has(v):
			continue
		var d := (Vector2(v) * Sculpt.Q).distance_to(centre)
		var w := strength * 0.5 * (1.0 + cos(PI * clampf(d / r, 0.0, 1.0)))
		var nh: float = lerpf(h[v], sum / n, w)
		var welded := true
		for ik in vm[v]:
			welded = welded and absf(float(hole.sculpt[ik[0]].h[ik[1]]) - nh) < 1e-5
		if welded:
			continue
		for ik in vm[v]:
			changes.append([ik[0], ik[1], nh])
	return set_corner_heights(changes)


## Smooth edges: rounds the outline of small floor inside the brush. A square
## sticking out at a corner (two open sides that meet, with floor on its other
## two sides) has that corner cut off into a half square, and a notch (an
## empty spot with floor on two sides that meet) gets a half square filling
## it. Stair-step edges become diagonals. Tiles are not touched.
func smooth_edges_step(centre: Vector2, radius: float, layer := 0) -> bool:
	var sc := get_sculpt(layer)
	var layout := get_layout()
	var r := maxf(radius, Sculpt.Q * 0.75)
	var start := Sculpt.fine_of(centre)
	var reach := ceili(r / Sculpt.Q) + 1
	# Corner k is between these two sides (NW, NE, SE, SW).
	var sides_of := [["n", "w"], ["n", "e"], ["s", "e"], ["s", "w"]]
	var cuts := []        # [square index, corner name]
	var fills := []       # [cell, heights, cut]
	var floor_at := func(c: Vector2i) -> bool:
		return sc.has(c) or layout.tile_at_point(Sculpt.centre(c)) >= 0
	for dz in range(-reach, reach + 1):
		for dx in range(-reach, reach + 1):
			var c: Vector2i = start + Vector2i(dx, dz)
			if Sculpt.centre(c).distance_to(centre) > r:
				continue
			if sc.has(c):
				if sc.cut_corner(c) >= 0:
					continue
				for k in 4:
					var a: String = sides_of[k][0]
					var b: String = sides_of[k][1]
					var oa: String = TileCatalog.OPPOSITE[a]
					var ob: String = TileCatalog.OPPOSITE[b]
					if not floor_at.call(c + TileCatalog.DIR_VEC[a]) and not floor_at.call(c + TileCatalog.DIR_VEC[b]) \
							and sc.has(c + TileCatalog.DIR_VEC[oa]) and sc.has(c + TileCatalog.DIR_VEC[ob]):
						cuts.append([sc.index[c], Sculpt.CUTS[k]])
						break
			elif not floor_at.call(c):
				for k in 4:
					# Floor on the two sides away from corner k: fill the half
					# towards them, cutting corner k.
					var a: String = sides_of[k][0]
					var b: String = sides_of[k][1]
					var oa: String = TileCatalog.OPPOSITE[a]
					var ob: String = TileCatalog.OPPOSITE[b]
					var na: Vector2i = c + TileCatalog.DIR_VEC[oa]
					var nb: Vector2i = c + TileCatalog.DIR_VEC[ob]
					if sc.has(na) and sc.has(nb) and not sc.has(c + TileCatalog.DIR_VEC[a]) and not sc.has(c + TileCatalog.DIR_VEC[b]) \
							and sc.has_edge(na, TileCatalog.OPPOSITE[oa]) and sc.has_edge(nb, TileCatalog.OPPOSITE[ob]):
						var cs := Sculpt.corners(c)
						var hs := [0.0, 0.0, 0.0, 0.0]
						var got := []
						for i in 4:
							hs[i] = _ground_at(sc, layout, cs[i], NAN)
							if not is_nan(hs[i]):
								got.append(hs[i])
						if got.is_empty():
							continue
						var avg := 0.0
						for v in got:
							avg += float(v)
						avg /= got.size()
						for i in 4:
							if is_nan(hs[i]):
								hs[i] = avg
						fills.append([c, hs, Sculpt.CUTS[k]])
						break
	if cuts.is_empty() and fills.is_empty():
		return false
	_begin()
	for item in cuts:
		var q: Dictionary = hole.sculpt[item[0]]
		q.cut = item[1]
		# The two sides at the cut corner are gone, and so are their rails.
		var k := Sculpt.CUTS.find(item[1])
		for d in sides_of[k]:
			_remove_fine_rail(Vector2i(q.x, q.z), d, layer)
	for item in fills:
		hole.add_square(item[0].x, item[0].y, item[1], item[2], layer)
	_done()
	return true


## Set corner heights: [[square index, corner, height]] (one undo step, or
## part of the current stroke).
func set_corner_heights(changes: Array) -> bool:
	if changes.is_empty():
		return false
	_begin()
	for ch in changes:
		var h: Array = (hole.sculpt[ch[0]].h as Array).duplicate()
		h[ch[1]] = float(ch[2])
		hole.sculpt[ch[0]].h = h
	_done()
	return true


# --- Raise/lower brush and ramp (2026-12-08, free-shaping step 3) -----------

## Lowest and highest a raised or lowered corner may go (m).
const SHAPE_MIN := -2.0
const SHAPE_MAX := 3.0


## Small floor squares laid over the tile floor under a circle (layer 0),
## each corner at the tile's own height there, so a brush can shape a tile
## (Casey's pick from the design check: brushing a tile turns it into
## sculptable floor). Skips squares already there, over holes in the floor
## and near cups and pipe mouths. Returns how many were added.
func cover_tiles(centre: Vector2, radius: float) -> int:
	var sc := get_sculpt(0)
	var layout := get_layout()
	var spots := HoleBuilder._cut_spots(hole, layout)
	var reach := ceili(radius / Sculpt.Q) + 1
	var start := Sculpt.fine_of(centre)
	var todo := []
	for dz in range(-reach, reach + 1):
		for dx in range(-reach, reach + 1):
			var c: Vector2i = start + Vector2i(dx, dz)
			if sc.has(c) or Sculpt.centre(c).distance_to(centre) > radius:
				continue
			var t := layout.tile_at_point(Sculpt.centre(c))
			if t < 0:
				continue
			var near_cut := false
			for sp in spots:
				near_cut = near_cut or Sculpt.centre(c).distance_to(Vector2(sp.x, sp.z)) < HoleBuilder.CUP_RADIUS + Sculpt.Q
			if near_cut:
				continue
			var hs := []
			for q in Sculpt.corners(c):
				var fh := HoleLayout.floor_height(hole.tiles[t], q)
				if is_nan(fh):
					break
				hs.append(fh)
			if hs.size() == 4:
				todo.append([c, hs])
	if todo.is_empty() or hole.sculpt.size() + todo.size() > HoleData.MAX_SCULPT:
		return 0
	_begin()
	for item in todo:
		hole.add_square(item[0].x, item[0].y, item[1], "", 0)
	_done()
	return todo.size()


## Raise (amount > 0) or lower every small floor corner within `radius`,
## most in the middle (cosine falloff), keeping steps inside the brush. On
## layer 0 tile floor under the brush is covered with squares first
## (cover_tiles), and nothing goes below the tile floor it stands on (small
## floor can only raise a tile, never dig into it).
func raise_step(centre: Vector2, radius: float, amount: float, layer := 0, cover := true) -> bool:
	var r := maxf(radius, Sculpt.Q * 0.75)
	var added := cover_tiles(centre, r + Sculpt.Q) > 0 if cover and layer == 0 else false
	var vm := vertex_map(centre, r, layer, true)
	var layout := get_layout()
	var changes := []
	for v in vm:
		var p := Vector2(v) * Sculpt.Q
		var w := 0.5 * (1.0 + cos(PI * minf(p.distance_to(centre) / r, 1.0)))
		if w < 1e-3:
			continue
		var floor_min := SHAPE_MIN
		if layer == 0:
			var t := layout.tile_at_point(p)
			if t >= 0:
				var fh := HoleLayout.floor_height(hole.tiles[t], p)
				if not is_nan(fh):
					floor_min = fh
		for ik in vm[v]:
			var cur := float(hole.sculpt[ik[0]].h[ik[1]])
			var nh := clampf(cur + amount * w, minf(floor_min, cur), SHAPE_MAX)
			if absf(nh - cur) > 1e-5:
				changes.append([ik[0], ik[1], snappedf(nh, 0.0001)])
	return set_corner_heights(changes) or added


## Ramp: an even slope from a (height ha) to b (height hb), `width` wide.
## Small floor is laid where the strip has none (over tiles at their height,
## elsewhere at the slope), then every corner inside the strip takes the
## slope's height there. One undo step when called inside a stroke.
func ramp(a: Vector2, b: Vector2, ha: float, hb: float, width: float, layer := 0) -> bool:
	if a.distance_to(b) < Sculpt.Q:
		return false
	var half := maxf(width, Sculpt.Q * 2) / 2
	var along := (b - a).normalized()
	var sc := get_sculpt(layer)
	var lo := a.min(b) - Vector2.ONE * half
	var hi := a.max(b) + Vector2.ONE * half
	var slope_at := func(q: Vector2) -> float:
		return lerpf(ha, hb, clampf((q - a).dot(along) / a.distance_to(b), 0.0, 1.0))
	var in_strip := func(q: Vector2) -> bool:
		var t := (q - a).dot(along)
		var off := absf((q - a).dot(Vector2(-along.y, along.x)))
		return t >= -1e-4 and t <= a.distance_to(b) + 1e-4 and off <= half + 1e-4
	var todo := []
	for z in range(floori(lo.y / Sculpt.Q), ceili(hi.y / Sculpt.Q)):
		for x in range(floori(lo.x / Sculpt.Q), ceili(hi.x / Sculpt.Q)):
			var c := Vector2i(x, z)
			if sc.has(c) or not in_strip.call(Sculpt.centre(c)):
				continue
			var hs := []
			for q in Sculpt.corners(c):
				hs.append(slope_at.call(q))
			if not headroom_ok(c, float(hs.min()), float(hs.max()), layer):
				continue
			todo.append([c, hs])
	if hole.sculpt.size() + todo.size() > HoleData.MAX_SCULPT:
		return false
	_begin()
	for item in todo:
		hole.add_square(item[0].x, item[0].y, item[1], "", layer)
	_invalidate()
	sc = get_sculpt(layer)
	for z in range(floori(lo.y / Sculpt.Q) - 1, ceili(hi.y / Sculpt.Q) + 1):
		for x in range(floori(lo.x / Sculpt.Q) - 1, ceili(hi.x / Sculpt.Q) + 1):
			var c := Vector2i(x, z)
			if not sc.has(c):
				continue
			var cs := Sculpt.corners(c)
			var hh: Array = (hole.sculpt[sc.index[c]].h as Array).duplicate()
			for k in 4:
				if in_strip.call(cs[k]):
					hh[k] = snappedf(slope_at.call(cs[k]), 0.0001)
			hole.sculpt[sc.index[c]].h = hh
	_done()
	return true


## Steepest slope of any square (degrees), measured along its edges.
func steepest_slope() -> float:
	var worst := 0.0
	for q in hole.sculpt:
		var h: Array = q.h
		for e in [[0, 1], [1, 2], [2, 3], [3, 0]]:
			worst = maxf(worst, rad_to_deg(atan(absf(float(h[e[0]]) - float(h[e[1]])) / Sculpt.Q)))
	return worst


## The edge of the fine square under a point that the point is nearest
## (on a half square, its missing sides mean the diagonal "x").
func nearest_fine_edge(p: Vector2, layer := 0) -> Dictionary:
	var c := Sculpt.fine_of(p)
	var rel := p - Sculpt.centre(c)
	var d := ""
	if absf(rel.x) > absf(rel.y):
		d = "e" if rel.x > 0 else "w"
	else:
		d = "s" if rel.y > 0 else "n"
	var i := square_index(c, layer)
	if i >= 0 and hole.sculpt[i].has("cut") and not get_sculpt(layer).has_edge(c, d):
		d = "x"
	return {"cell": c, "d": d}


## Does a square's edge have a rail? null when there is no square there.
## Squares have no rails until placed by hand.
func fine_edge_railed(c: Vector2i, d: String, layer := 0) -> Variant:
	if square_index(c, layer) < 0:
		return null
	var sc := get_sculpt(layer)
	if not sc.has_edge(c, d):
		return null
	return sc.railed(c, d)


## Place (on = true) or remove a thin rail on a square's edge, anywhere: an
## outside edge, a step, or between two joined squares (which splits them).
## Returns false when nothing changed.
func set_fine_rail(c: Vector2i, d: String, on: bool, layer := 0) -> bool:
	var state: Variant = fine_edge_railed(c, d, layer)
	if state == null or state == on:
		return false
	_begin()
	if on:
		var e := {"x": c.x, "z": c.y, "d": d}
		if layer > 0:
			e.layer = layer
		hole.sculpt_rails.append(e)
	else:
		_remove_fine_rail(c, d, layer)
		if d != "x":
			_remove_fine_rail(c + TileCatalog.DIR_VEC[d], TileCatalog.OPPOSITE[d], layer)
	_done()
	return true


func toggle_fine_edge(c: Vector2i, d: String, layer := 0) -> bool:
	var state: Variant = fine_edge_railed(c, d, layer)
	return state != null and set_fine_rail(c, d, not state, layer)


## Rail every outside edge of these squares (edges with no square or tile
## floor beyond them). Returns how many rails were placed.
func rail_outline(cells: Array[Vector2i], layer := 0) -> int:
	var sc := get_sculpt(layer)
	var layout := get_layout()
	var todo: Array[Dictionary] = []
	for c in cells:
		if not sc.has(c):
			continue
		for d in TileCatalog.DIRS + ["x"]:
			if sc.edge_kind(c, d, layout) == "open" and (d == "x" or not sc.has(c + TileCatalog.DIR_VEC[d])):
				var e := {"x": c.x, "z": c.y, "d": d}
				if layer > 0:
					e.layer = layer
				todo.append(e)
	if todo.is_empty():
		return 0
	_begin()
	hole.sculpt_rails.append_array(todo)
	_done()
	return todo.size()


func _remove_fine_rail(c: Vector2i, d: String, layer := 0) -> void:
	for k in range(hole.sculpt_rails.size() - 1, -1, -1):
		var e: Dictionary = hole.sculpt_rails[k]
		if e.x == c.x and e.z == c.y and e.d == d and int(e.get("layer", 0)) == layer:
			hole.sculpt_rails.remove_at(k)


# --- Objects -----------------------------------------------------------------

## Where an object stands, in metres on the hole's floor plane.
static func object_xz(o: Dictionary) -> Vector2:
	var params: Dictionary = o.get("params", {})
	var off: Array = params.get("offset", [0, 0])
	var local := Vector2(float(off[0]), float(off[1])) if off.size() >= 2 else Vector2.ZERO
	return Vector2(o.x, o.z) * TileCatalog.CELL + TileCatalog.rotate_point(local, o.r)


static func _set_object_xz(o: Dictionary, xz: Vector2, r: int) -> void:
	var cell := Vector2i(roundi(xz.x / TileCatalog.CELL), roundi(xz.y / TileCatalog.CELL))
	o.x = cell.x
	o.z = cell.y
	o.r = posmod(r, 360)
	var local := TileCatalog.unrotate_point(xz - Vector2(cell) * TileCatalog.CELL, o.r)
	if not o.has("params") or not (o.params is Dictionary):
		o.params = {}
	o.params.offset = [snappedf(local.x, 0.001), snappedf(local.y, 0.001)]


static func snap_xz(xz: Vector2) -> Vector2:
	return xz.snappedf(SNAP_STEP)


static func snap_deg(r: float) -> int:
	return posmod(roundi(snappedf(r, SNAP_DEG)), 360)


## Set where pipe i lets the ball out (hole metres) and which way it rolls
## out (degrees, 0 = towards -Z). "" when done, else why not: the exit needs
## floor no higher than the mouth, room in front of the hood, and no rail
## or edge right there.
func set_pipe_exit(i: int, xz: Vector2, r: int) -> String:
	if i < 0 or i >= hole.objects.size() or hole.objects[i].type != "pipe":
		return "No pipe."
	var o: Dictionary = hole.objects[i]
	var mouth := object_xz(o)
	var why := pipe_exit_problem(mouth, xz, r)
	if why != "":
		return why
	var to := xz - mouth
	_begin()
	o.params.to = [snappedf(to.x, 0.001), snappedf(to.y, 0.001)]
	var off := TileCatalog.unrotate_point(mouth - Vector2(o.x, o.z) * TileCatalog.CELL, posmod(r, 360))
	o.r = posmod(r, 360)
	o.params.offset = [snappedf(off.x, 0.001), snappedf(off.y, 0.001)]
	_done()
	return ""


func pipe_exit_problem(mouth: Vector2, xz: Vector2, r: int) -> String:
	if xz.distance_to(mouth) < 0.4:
		return "Put the exit further from the mouth."
	var layout := get_layout()
	var my := layout.floor_at(mouth)
	if is_nan(my):
		return "The mouth needs floor."
	var dir := TileCatalog.rotate_point(Vector2(0, -1), r)
	var ey := layout.floor_below(xz, my + 0.01)
	if is_nan(ey):
		return "The exit needs floor no higher than the mouth."
	# The hood behind the exit and a ball's run out in front of it.
	for k in [-0.12, 0.0, 0.1, 0.25]:
		var q: Vector2 = xz + dir * k
		var qy := layout.floor_below(q, ey + 0.02)
		if is_nan(qy) or absf(qy - ey) > 0.03 or _in_rail(layout, q):
			return "No room at the exit: it needs open, level floor in front."
	return ""


## Height step of the floor under a point (the tile there, else 0).
func level_at(xz: Vector2) -> int:
	var i := tile_at(Vector2i(roundi(xz.x / TileCatalog.CELL), roundi(xz.y / TileCatalog.CELL)))
	return int(hole.tiles[i].y) if i >= 0 else 0


## Why a cup can't go at xz ("" = it can). Checks a ring of points out to the
## rim plus CUP_CLEARANCE: each must have floor level with the middle (so no
## slopes, holes or open edges nearby) and must not be inside a rail.
func cup_spot_problem(xz: Vector2) -> String:
	var layout := get_layout()
	var h0 := layout.floor_at(xz)
	if is_nan(h0):
		return "No floor there."
	if not CUP_RULES:
		return ""
	var t := layout.tile_at_point(xz)
	if t >= 0 and is_equal_approx(HoleLayout.floor_height(hole.tiles[t], xz), h0) \
			and TileCatalog.get_def(hole.tiles[t].t).get("floor", "flat") != "flat":
		return "Cups go on flat floor (not ramps, hills or mounds)."
	var reach := HoleBuilder.CUP_RADIUS + CUP_CLEARANCE
	for ring in [0.5, 1.0]:
		for i in 16:
			var p: Vector2 = xz + Vector2.from_angle(TAU * i / 16.0) * reach * ring
			var fh := layout.floor_at(p)
			if is_nan(fh) or absf(fh - h0) > 0.003:
				return "Cups go on flat floor at least %d cm from an edge or slope." % roundi(CUP_CLEARANCE * 100)
			if _in_rail(layout, p):
				return "The cup rim must be at least %d cm from a rail." % roundi(CUP_CLEARANCE * 100)
	return ""


## Is a point inside a rail (tile rails, small-floor rails, bank blocks)?
func _in_rail(layout: HoleLayout, p: Vector2) -> bool:
	for s in layout.sockets:
		for seg in HoleLayout.side_rails(s):
			var q := Geometry2D.get_closest_point_to_segment(p, seg[0], seg[1])
			if q.distance_to(p) <= HoleBuilder.WALL_THICKNESS / 2 + 0.001:
				return true
	if not hole.sculpt_rails.is_empty():
		var rails: Array[Dictionary] = []
		for sc in get_layers():
			rails.append_array(sc.rails(layout))
		for r in rails:
			var a := Vector2(r.a.x, r.a.z)
			var b := Vector2(r.b.x, r.b.z)
			var inward: Vector2 = r.inward
			var q := Geometry2D.get_closest_point_to_segment(p, a, b)
			var off := (p - q).dot(inward)
			if (p - q).length() <= Sculpt.RAIL_THICKNESS + 0.001 and off >= -0.001:
				return true
	return false


## The small floor (or bridge) an object at xz would stand on, nearest the
## height `hint` (the tool tip): its height, or NAN when the tile floor is
## nearer or there is no small floor there.
func floor_for_object(xz: Vector2, hint := NAN) -> float:
	var best := NAN
	for sc in get_layers():
		var h := sc.height_at(xz)
		if is_nan(h):
			continue
		if is_nan(best) or (not is_nan(hint) and absf(h - hint) < absf(best - hint)) or (is_nan(hint) and h > best):
			best = h
	if is_nan(best):
		return NAN
	var t := tile_at(Vector2i(roundi(xz.x / TileCatalog.CELL), roundi(xz.y / TileCatalog.CELL)))
	if t >= 0 and not is_nan(hint):
		var th := HoleLayout.floor_height(hole.tiles[t], xz)
		if absf(th - hint) < absf(best - hint) and best - th > 0.01:
			return NAN
	return best


## Set an object's height: tile level y, plus params.base on small floor.
func _seat_object(o: Dictionary, xz: Vector2, hint := NAN, free_y := NAN) -> void:
	o.y = level_at(xz)
	if not is_nan(free_y):
		o.params.base = snappedf(free_y, 0.0001)   # free height: anywhere, even in the air
		return
	var f := floor_for_object(xz, hint)
	if is_nan(f) or absf(f - o.y * TileCatalog.STEP) < 1e-4:
		(o.params as Dictionary).erase("base")
	else:
		o.params.base = snappedf(f, 0.0001)


## free_y: put it at exactly this height (metres) instead of on the floor.
func place_object(type: String, xz: Vector2, r: float, snap := true, hint := NAN, free_y := NAN) -> int:
	if not OBJECTS.has(type):
		return -1
	if snap:
		xz = snap_xz(xz)
	var deg := snap_deg(r) if snap else posmod(roundi(r), 360)
	_begin()
	if type == "tee_spot":
		_clear_tees_for_object()
	var o := {"type": type, "x": 0, "y": level_at(xz), "z": 0, "r": 0, "params": (OBJECTS[type] as Dictionary).duplicate(true)}
	_seat_object(o, xz, hint, free_y)
	_set_object_xz(o, xz, deg)
	hole.objects.append(o)
	_done()
	return hole.objects.size() - 1


func move_object(i: int, xz: Vector2, r: float, snap := true, hint := NAN, free_y := NAN) -> bool:
	if i < 0 or i >= hole.objects.size():
		return false
	if snap:
		xz = snap_xz(xz)
	_begin()
	var o: Dictionary = hole.objects[i]
	if not o.has("params") or not (o.params is Dictionary):
		o.params = {}
	var deg := snap_deg(r) if snap else roundi(r)
	if CurveWall.is_curve(o):
		# Its points are not turned by r, so turn them here.
		o.params.points = _turned_points(o.params.get("points", []), deg - int(o.r))
	_seat_object(o, xz, hint, free_y)
	_set_object_xz(o, xz, deg)
	_done()
	return true


func remove_object(i: int) -> bool:
	if i < 0 or i >= hole.objects.size():
		return false
	_begin()
	hole.objects.remove_at(i)
	_done()
	return true


# --- Curved walls (CurveWall; Casey, 2026-12-08) ------------------------------

static func _turned_points(points: Array, deg: int) -> Array:
	var out := []
	for q in points:
		var v := TileCatalog.rotate_point(Vector2(float(q[0]), float(q[1])), deg)
		out.append([snappedf(v.x, 0.001), snappedf(v.y, 0.001)])
	return out


## A curved wall through `points` (hole metres), standing on the floor
## nearest `hint` (the height it was drawn at). Returns its object index.
func add_curve_wall(points: PackedVector2Array, closed := false, hint := NAN, height := CurveWall.DEFAULT_HEIGHT, thickness := CurveWall.DEFAULT_THICKNESS) -> int:
	if points.size() < 2:
		return -1
	var c := CurveWall.middle(points)
	_begin()
	var o := {"type": CurveWall.TYPE, "x": 0, "y": level_at(points[0]), "z": 0, "r": 0,
			"params": {"closed": closed and points.size() >= 3, "height": height, "thickness": thickness}}
	# Base: the floor under its first point nearest where it was drawn.
	var f := floor_for_object(points[0], hint)
	if is_nan(f):
		f = get_layout().floor_at(points[0])
	if not is_nan(f) and absf(f - o.y * TileCatalog.STEP) > 1e-4:
		o.params.base = snappedf(f, 0.0001)
	_set_object_xz(o, c, 0)
	o.params.points = CurveWall.relative(points, CurveWall.centre(o))
	hole.objects.append(o)
	_done()
	return hole.objects.size() - 1


## Move control point k of curved wall i to xz (hole metres).
func set_curve_point(i: int, k: int, xz: Vector2) -> bool:
	if i < 0 or i >= hole.objects.size() or not CurveWall.is_curve(hole.objects[i]):
		return false
	var o: Dictionary = hole.objects[i]
	var pts: Array = o.params.get("points", [])
	if k < 0 or k >= pts.size():
		return false
	var rel := xz - CurveWall.centre(o)
	var v := [snappedf(rel.x, 0.001), snappedf(rel.y, 0.001)]
	if pts[k] == v:
		return false
	_begin()
	pts[k] = v
	_done()
	return true


## Remove control point k (a wall keeps at least two, a loop three).
func remove_curve_point(i: int, k: int) -> bool:
	if i < 0 or i >= hole.objects.size() or not CurveWall.is_curve(hole.objects[i]):
		return false
	var o: Dictionary = hole.objects[i]
	var pts: Array = o.params.get("points", [])
	if k < 0 or k >= pts.size() or pts.size() <= (3 if CurveWall.is_closed(o) else 2):
		return false
	_begin()
	pts.remove_at(k)
	_done()
	return true


## Add a control point on curved wall i where it passes nearest xz.
## Returns the new point's number, or -1.
func insert_curve_point(i: int, xz: Vector2) -> int:
	if i < 0 or i >= hole.objects.size() or not CurveWall.is_curve(hole.objects[i]):
		return -1
	var o: Dictionary = hole.objects[i]
	var cp := CurveWall.control_points(o)
	var closed := CurveWall.is_closed(o)
	var best := -1
	var best_d := INF
	for k in (cp.size() if closed else cp.size() - 1):
		var a := cp[k]
		var b := cp[(k + 1) % cp.size()]
		var d := Geometry2D.get_closest_point_to_segment(xz, a, b).distance_to(xz)
		if d < best_d:
			best_d = d
			best = k
	if best < 0 or cp.size() >= CurveWall.MAX_POINTS:
		return -1
	_begin()
	var rel := xz - CurveWall.centre(o)
	(o.params.points as Array).insert(best + 1, [snappedf(rel.x, 0.001), snappedf(rel.y, 0.001)])
	_done()
	return best + 1


## The control point of any curved wall nearest xz within `radius`:
## {wall, point} or {}.
func curve_point_near(xz: Vector2, radius: float) -> Dictionary:
	var out := {}
	var best := radius
	for i in hole.objects.size():
		var o: Dictionary = hole.objects[i]
		if not CurveWall.is_curve(o):
			continue
		var cp := CurveWall.control_points(o)
		for k in cp.size():
			var d := cp[k].distance_to(xz)
			if d <= best:
				best = d
				out = {"wall": i, "point": k}
	return out


## The object nearest a point, within `radius` metres, or -1. Round floor
## edges are left out unless `edges` (only the Wall tool edits them, so
## erasing or carrying near a round edge never takes it by surprise).
func object_near(xz: Vector2, radius := 0.4, edges := false) -> int:
	var best := -1
	var best_d := radius
	for i in hole.objects.size():
		var o: Dictionary = hole.objects[i]
		if CurveWall.is_edge(o) and not edges:
			continue
		var d := CurveWall.distance_to(o, xz) if CurveWall.is_curve(o) else object_xz(o).distance_to(xz)
		if d <= best_d:
			best_d = d
			best = i
	return best


# --- Hole settings and saving --------------------------------------------------

func set_hole_name(n: String) -> void:
	if n == "" or n == hole.hole_name:
		return
	_begin()
	hole.hole_name = n.substr(0, 60)
	_done()


## Pick the backdrop room around the hole (`Scenery` id, "" = none). Undoable.
func set_scenery(id: String) -> void:
	if id == hole.scenery or (id != "" and not Scenery.valid_id(id)):
		return
	_begin()
	hole.scenery = id
	_done()


## Change one setting of an object (a moving part's period, travel...).
func set_object_param(i: int, key: String, value: Variant) -> bool:
	if i < 0 or i >= hole.objects.size():
		return false
	var o: Dictionary = hole.objects[i]
	if not o.has("params") or not (o.params is Dictionary):
		o.params = {}
	if o.params.get(key) == value:
		return false
	_begin()
	o.params[key] = value
	_done()
	return true


## How the hole is cleared: "hole_out" or "either" (hole out, or knock over
## every enemy). Undoable.
func set_clear(mode: String) -> void:
	if not mode in HoleData.CLEAR_MODES or mode == hole.clear:
		return
	_begin()
	hole.clear = mode
	_done()


func set_par(p: int) -> void:
	p = clampi(p, 1, 10)
	if p == hole.par:
		return
	_begin()
	hole.par = p
	_done()


## Folder holes are saved to: the project's holes/ when running from the
## editor (so they ship with the game), else the player's user://holes.
## Where new holes go: res://holes from the editor (they ship), else
## user://holes; with a folder ("dungeon" / "neutral", Casey's polished
## holes), that subfolder.
static func save_dir(folder := "") -> String:
	var base := "res://holes" if OS.has_feature("editor") else "user://holes"
	return base if folder == "" else base + "/" + folder


## The theme folder a hole file is in ("" = the top holes folder).
static func folder_of(p: String) -> String:
	return SetPiece._folder_of(p)


## Validate and write the hole. Returns {ok, errors, warnings, path, moved}.
## Holes with errors (no tee, no path to the cup...) are not written. With
## `folder`, a new hole goes in that folder, and a hole already saved in the
## other theme folder moves there (its old file is removed); a hole saved
## anywhere else stays where it is.
func save(to := "", folder := "") -> Dictionary:
	var report := HoleValidator.check(hole, false)
	var out := {"ok": false, "errors": report.errors, "warnings": report.warnings, "path": "", "moved": false}
	if not report.ok:
		return out
	var old := ""
	# Only between the two theme folders: a hole elsewhere (the samplers in
	# holes/) is saved where it is.
	if to == "" and folder != "" and path != "" and folder_of(path) != "" and folder_of(path) != folder:
		old = path
		path = ""
	if to == "":
		to = path
	if to == "":
		DirAccess.make_dir_recursive_absolute(save_dir(folder))
		to = "%s/ws_%s.json" % [save_dir(folder), hole.id]
	var err := hole.save_json(to)
	if err != OK:
		out.errors = PackedStringArray(["Could not write %s (error %d)" % [to, err]])
		return out
	if old != "" and old != to:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(old))
		ChapterDef.repoint(old, to)
		out.moved = true
	path = to
	dirty = false
	out.ok = true
	out.path = to
	return out


## Suggested par from the planner's lay-up putts (same rule as the generator).
## Slow on big holes (up to a second); the workshop runs it on a thread.
static func suggest_par(h: HoleData) -> int:
	if not HoleValidator.check(h).ok:
		return -1
	var shots := HolePlanner.new(h).tee_shots()
	return HoleGenerator.par_for(shots) if shots > 0 else -1
