class_name StageView
extends RefCounted
## What of a chapter the player could see from where they stand (Casey,
## 2026-12-23: the nine random holes all stay standing), so ChapterStage draws
## only that. Plain sums on the layout's cells, no nodes:
## - barrow walls hide everything. From inside a barrow the world outside
##   shows only when a line reaches the far end of one of its passages, and
##   from outside its room only when a line comes in through one;
## - out of doors, holes that aren't near the party (the one played, its
##   neighbours) are drawn up to `far_view` metres off (Quest; no limit on PC).
## It errs toward seeing: walls count as thinner than they are, and each
## passage is tried at several points across.

## Project setting: how far off a kept hole is drawn (m, 0 = however far).
const FAR_SETTING := "golf/quality/kept_hole_view"
## Walls are this much thinner here than their cells (m).
const THIN := 0.35
const STEP := 0.4
## A room further off than this is never looked into (its passage is 2 m wide).
const INTO_ROOM := 60.0

var layout: ChapterLayout
var eye := Vector3.ZERO
## The mound the eye is in ("" out of doors).
var inside := ""
## Can anything out of doors be seen?
var outdoors := true
## Is the eye in a barrow's room proper (not out of doors or in a passage)?
var in_room := false
var far_view := 0.0
var _mounds := {}    # id -> {room, shell, ceil, holes, ways: [{inner, outer, dir}]}
var _solid := {}     # wall cells of every mound, passages left out
var _rooms_seen := {}
var _outer_seen := {}
var _bounds := {}    # hole index -> Rect2 (m)
var _cells_of := {}  # hole index -> its cells
var _mound_of := {}  # hole index -> mound id


static func far_setting() -> float:
	return float(ProjectSettings.get_setting(FAR_SETTING, 0.0))


func look(lay: ChapterLayout, at: Vector3) -> void:
	layout = lay
	eye = at
	far_view = far_setting()
	_read_mounds()
	inside = _mound_at(eye)
	_rooms_seen.clear()
	_outer_seen.clear()
	outdoors = inside == ""
	in_room = false
	if inside != "":
		var m: Dictionary = _mounds[inside]
		var in_way: bool = (m.passage as Dictionary).has(_cell(eye))
		in_room = not in_way
		outdoors = in_way or (m.ways as Array).any(func(w): return _any_clear(w.outer))
	for id in _mounds:
		var m: Dictionary = _mounds[id]
		var into: bool = id == inside
		for w in m.ways:
			if into:
				break
			var mouth: Vector3 = w.outer[2]
			if outdoors and eye.distance_to(mouth) < INTO_ROOM and _any_clear(w.inner):
				into = true
		_rooms_seen[id] = into
		_outer_seen[id] = outdoors or (id == inside and (m.ways as Array).any(func(w): return _any_clear(w.inner)))


func sees_room(id: String) -> bool:
	return _rooms_seen.get(id, true)


func sees_outside_of(id: String) -> bool:
	return _outer_seen.get(id, true)


## Hole `k`: `near` the party (no distance limit), `open`: may outdoor holes
## that aren't near be shown at all?
func sees_hole(k: int, near: bool, open: bool) -> bool:
	if _mound_of.has(k):
		var id: String = _mound_of[k]
		if not sees_room(id):
			return false
		if near or inside == id:
			return true
		# Through the doorway: a sliver of a dark room, only up close on Quest.
		return (far_view <= 0.0 or distance_to(k) <= far_view * 0.5) and _hole_in_line(k)
	if not outdoors:
		return false
	if near:
		return true
	return open and (far_view <= 0.0 or distance_to(k) <= far_view)


## From outside its barrow: does a line reach any part of hole `k`?
func _hole_in_line(k: int) -> bool:
	if not _cells_of.has(k):
		var h := layout.hole(k)
		_cells_of[k] = ChapterLayout.footprint(h) if h else []
	for c: Vector2i in _cells_of[k]:
		for o: Vector2 in [Vector2.ZERO, Vector2(0.8, 0.8), Vector2(-0.8, 0.8), Vector2(0.8, -0.8), Vector2(-0.8, -0.8)]:
			if _clear(Vector3(c.x * TileCatalog.CELL + o.x, 0, c.y * TileCatalog.CELL + o.y)):
				return true
	return false


## Metres (level) from the eye to hole `k`'s footprint box.
func distance_to(k: int) -> float:
	if not _bounds.has(k):
		var h := layout.hole(k)
		if h == null:
			return INF
		var lo := Vector2(INF, INF)
		var hi := -lo
		for c in ChapterLayout.footprint(h):
			lo = lo.min(Vector2(c) * TileCatalog.CELL)
			hi = hi.max(Vector2(c) * TileCatalog.CELL)
		_bounds[k] = Rect2(lo, hi - lo).grow(TileCatalog.CELL * 0.5)
	var b: Rect2 = _bounds[k]
	var p := Vector2(eye.x, eye.z)
	return p.distance_to(p.clamp(b.position, b.end))


func _read_mounds() -> void:
	for e in layout.scenery:
		if e.kind != "mound" or _mounds.has(e.id):
			continue
		var m := {"cells": {}, "passage": {}, "ceil": float(e.ceil_y), "ways": []}
		for c in e.room + e.shell:
			m.cells[c] = true
		for c in e.shell:
			_solid[c] = true
		for w in [e.door, e.entrance]:
			var cells: Array = (w as Dictionary).get("cells", [])
			if cells.is_empty():
				continue   # none, or the first mound's sealed way in
			var d := Vector3(w.dir.x, 0, w.dir.y)
			var side := Vector3(d.z, 0, -d.x)
			var edge := Vector3(w.cell.x * 2.0, float(e.floor_y) + 1.0, w.cell.y * 2.0) + d
			var inner: Array = []
			var outer: Array = []
			for s in [-0.95, -0.5, 0.0, 0.5, 0.95]:
				inner.append(edge - d * 0.4 + side * s)
				outer.append(edge + d * (2.0 * cells.size() + 0.3) + side * s)
			(m.ways as Array).append({"inner": inner, "outer": outer})
			for c in cells:
				m.passage[c] = true
		_mounds[e.id] = m
		for k in e.holes:
			_mound_of[int(k)] = e.id
	for id in _mounds:
		for c in _mounds[id].passage:
			_solid.erase(c)


func _cell(p: Vector3) -> Vector2i:
	return Vector2i(roundi(p.x / TileCatalog.CELL), roundi(p.z / TileCatalog.CELL))


func _mound_at(p: Vector3) -> String:
	var c := _cell(p)
	for id in _mounds:
		if (_mounds[id].cells as Dictionary).has(c) and p.y < float(_mounds[id].ceil) + 0.5:
			return id
	return ""


func _any_clear(points: Array) -> bool:
	return points.any(func(q: Vector3) -> bool: return _clear(q))


## Does a level line from the eye reach `q` without crossing a wall?
func _clear(q: Vector3) -> bool:
	var a := Vector2(eye.x, eye.z)
	var b := Vector2(q.x, q.z)
	var n := ceili(a.distance_to(b) / STEP)
	for i in range(1, n):
		var p := a.lerp(b, float(i) / n)
		if not _solid.has(Vector2i(roundi(p.x / 2.0), roundi(p.y / 2.0))):
			continue
		var deep := true
		for o: Vector2 in [Vector2(THIN, 0), Vector2(-THIN, 0), Vector2(0, THIN), Vector2(0, -THIN)]:
			var s := p + o
			deep = deep and _solid.has(Vector2i(roundi(s.x / 2.0), roundi(s.y / 2.0)))
		if deep:
			return false
	return true
