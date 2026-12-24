class_name MoundBuilder
extends PaletteMesher
## Builds generated scenery from a MoundPlan entry, in the palette low-poly
## look: a burial mound round a group of holes ("mound") or the surface
## outside it ("surface"). `build` is plain data in and out (thread-safe):
## mesh arrays, collision boxes, the room's real light spot. `make_node`
## turns that into nodes on the main thread.
##
## A mound, in world space: earth floor at `floor_y`, lumpy earth banks on a
## dry-stone footing along every room edge (2 m pieces whose lumps come from
## world position, so pieces join without seams), stone pillars at every
## corner, a plank ceiling with beams, stone plinths under holes that stand
## higher than the floor and causeways under walkways, an exit passage up to
## the surface, a sealed entrance portal behind the first tee, torch poles
## by every tee, themed set pieces against the walls and clutter along them
## (never in a hole's play area or a walkway), and outside a grassy dome
## with kerb stones.
##
## Budget (Quest 2): two draw calls per entry (swatch + glow), one real
## light per mound, `TRI_CAP` triangles (clutter stops there).

const LEAN := 0.5
const FOOT_H := 0.9
const TRI_CAP := 60000
## Later mounds of a chain (rank 1, 2: chapter-sized holes) may run over
## TRI_CAP, clutter still stopping by it: the finale's walls alone ran to
## ~45k and a rank 1 mound to 61k (2026-12-13). GUESS budget.
const RANK_TRI_CAP := [60000, 70000, 80000]
## Triangles kept back from the cap for the floor and dome when clutter is placed.
const CLUTTER_RESERVE := 12000
const MAX_SET_PIECES := 6
## Crypt wall niches with a sleeping skeleton (CryptProps), at most this many
## a mound, on straight wall runs; chance per theme.
const MAX_NICHES := 2
const NICHE_CHANCE := {"warrior": 0.5, "hoard": 0.3, "roots": 0.7}
## Room around a hole kept clear of props (m past the hole's cells).
const PLAY_PAD := 0.6
## And round a walkway cell.
const WALK_PAD := 0.1
const DIRS := [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]

var plan: Dictionary
var room := {}
var shell := {}
var hole_cells := {}      # cell -> bottom y of the hole's stone base
var walk_cells := {}      # cell -> walkway top y
var door := {}
var entrance := {}
## Cup height the exit walk leaves from (the passage roof clears it).
var exit_y := 0.0
## Place among the chapter's mounds (MoundPlan.RANK_*): later ones darker.
var rank := 0
var door_cells := {}
var floor_y := 0.0
var ceil_y := 3.0
var ground_y := 0.0
## Room floor height per cell: level with the green of the nearest hole or
## walkway, so holes sit in the floor rather than on it.
var fh := {}
## Hole cells whose green dips below the hole's level -> earth height there.
var hole_low := {}
## Floor shadows binned by cell: cell -> [[centre xz, half xz, strength, round]].
var occ := {}
## Collision: [kind ("floor" / "wall"), centre, size].
var boxes: Array = []
## Positions of props placed so far (no two set pieces close together).
var pieces: Array = []
var set_pieces := 0
var clutter := 0
var niches := 0
var niche_spots: Array = []   # [wall point on the floor, direction out of the room]
## Set pieces placed: [kind, floor point, direction into the room] (shots).
var piece_spots: Array = []
var niche_edges := {}     # [cell, dir] -> true
## A mound's outside (dome, kerb stones, door passages) as its own arrays, so
## ChapterStage can draw only the side of the barrow the player sees. While
## `_to_outer` runs a function its faces go here instead of the room's mesh.
var _outer_main := SurfaceTool.new()
var _outer_glow := SurfaceTool.new()
var _is_outer := false
var _outer_tris := 0
var _outer_glow_tris := 0


## Plan entry in, {main, glow, tris, glow_tris, boxes, kind, id, room, ceil_y,
## floor_y, light, mood} out. Thread-safe.
static func build(p: Dictionary) -> Dictionary:
	if p.kind == "course":
		# A chapter's course backdrop is a scene (Course), made by ChapterStage.
		return {"kind": "course", "id": p.id, "holes": p.holes, "entry": p}
	var b: MoundBuilder = ForestBuilder.new(int(p.seed)) if p.kind == "forest" else MoundBuilder.new(int(p.seed))
	if p.kind == "reef":
		b = ReefBuilder.new(int(p.seed))   # chapter 2's floating rocks and wrecks
	b.plan = p
	if p.get("sea", false):
		b.wash = SEA_WASH
	if p.kind == "mound":
		b._mound()
	elif p.kind == "forest":
		(b as ForestBuilder).grow()   # The Longest Night's snowy forest
	elif p.kind == "reef":
		(b as ReefBuilder).grow()
	else:
		b._surface()
	var out := b.commit()
	if p.kind == "mound":
		out.outer = b.commit_outer()
	if p.has("rev"):
		out.rev = int(p.rev)
	if p.kind == "forest":
		out.boards = (b as ForestBuilder).boards
		out.lid = (b as ForestBuilder).lid
		out.lid_own = (b as ForestBuilder).lid_own
		out.own_hole = int(p.index)
		out.next_hole = int(p.index) + 1
	out.boxes = b.boxes
	out.kind = p.kind
	out.id = p.id
	out.holes = p.holes
	out.set_pieces = b.set_pieces
	out.clutter = b.clutter
	out.niches = b.niches
	out.niche_spots = b.niche_spots
	out.piece_spots = b.piece_spots
	out.pieces = b.pieces
	if p.kind == "mound":
		out.room = b.room
		out.floor_y = b.floor_y
		out.fh = b.fh
		out.ceil_y = b.ceil_y
		out.mids = p.mids
		out.theme = p.theme
		out.rank = int(p.get("rank", 0))
		out.sea = bool(p.get("sea", false))
	return out


## Main thread: nodes for a `build` result (mesh made once and kept in it).
static func make_node(built: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = "Scenery_" + String(built.id)
	if not built.has("mesh"):
		built.mesh = make_mesh(built)
	var mi := MeshInstance3D.new()
	mi.name = "Mesh"
	mi.mesh = built.mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi)
	if built.has("outer"):
		if not built.has("outer_mesh"):
			built.outer_mesh = make_mesh(built.outer)
		var o := MeshInstance3D.new()
		o.name = "Outer"
		o.mesh = built.outer_mesh
		o.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(o)
	var floors := StaticBody3D.new()
	floors.name = "SceneryFloor"
	floors.collision_layer = ChapterStage.WALK_LAYER
	floors.collision_mask = 0
	var walls := StaticBody3D.new()
	walls.name = "SceneryWalls"
	walls.collision_layer = Scenery.WALL_LAYER
	walls.collision_mask = 0
	for bx in built.boxes:
		var shape := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = bx[2]
		shape.shape = bs
		shape.position = bx[1]
		(floors if bx[0] == "floor" else walls).add_child(shape)
	root.add_child(floors)
	root.add_child(walls)
	# A forest entry: its cardboard animals, and snow over the next hole's
	# spot until that hole is built (ChapterStage._sync_lids).
	for bd in built.get("boards", []):
		var board := YuleAnimals.board(String(bd.kind))
		board.transform = bd.xf
		root.add_child(board)
	for pair in [["lid", "Lid", "next_hole"], ["lid_own", "LidOwn", "own_hole"]]:
		if (built.get(pair[0], {}) as Dictionary).is_empty():
			continue
		var lid := MeshInstance3D.new()
		lid.name = pair[1]
		lid.mesh = PaletteMesher.make_mesh(built[pair[0]])
		lid.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		lid.set_meta("hole", int(built[pair[2]]))
		root.add_child(lid)
	if built.kind == "mound":
		# Two real lights: over the hole being played and over the next one.
		for name in ["MoundLight", "NextLight"]:
			var l := OmniLight3D.new()
			l.name = name
			var m := mood(built.theme)
			if built.get("sea", false):
				m.light = SEA_LIGHT
			l.light_color = m.light
			l.light_energy = (2.8 if name == "MoundLight" else 1.8) * float(MoundPlan.RANK_LIGHT[clampi(int(built.get("rank", 0)), 0, 2)])
			l.omni_range = 14.0
			l.omni_attenuation = 1.0
			l.shadow_enabled = false
			l.set_script(load("res://scripts/scenery/flicker_light.gd"))
			root.add_child(l)
	return root


## Sunken barrows (bonus chapter "The Drowned Hall"): every face washed
## toward the sea, and Aegir's gold light instead of torch orange.
const SEA_WASH := Color(0.72, 0.9, 0.98)
const SEA_LIGHT := Color("#FFD890")


## Room mood per mound theme ("" or "outdoor" = the surface at dusk).
static func mood(theme: String) -> Dictionary:
	match theme:
		"outdoor":
			return {"ambient_color": Color("#8f87b0"), "ambient_energy": 0.75, "background_color": Color("#3e3458"),
					"fog_color": Color("#3a3150"), "fog_density": 0.012, "moon_energy": 0.9, "light": Color("#c8c0ff")}
		"hoard":
			return {"ambient_color": Color("#7e6a5e"), "ambient_energy": 0.8, "background_color": Color("#0e0a08"),
					"fog_color": Color("#22180e"), "fog_density": 0.026, "moon_energy": 0.3, "light": Color("#ffc860")}
		"roots":
			return {"ambient_color": Color("#66786a"), "ambient_energy": 0.8, "background_color": Color("#080c0a"),
					"fog_color": Color("#14201a"), "fog_density": 0.032, "moon_energy": 0.25, "light": Color("#b8e888")}
	return {"ambient_color": Color("#7a6874"), "ambient_energy": 0.8, "background_color": Color("#0e0a0c"),
			"fog_color": Color("#1d1418"), "fog_density": 0.03, "moon_energy": 0.3, "light": Color("#ffa04a")}


# ============================================================ mound

func _mound() -> void:
	for c: Vector2i in plan.room:
		room[c] = true
	for c: Vector2i in plan.shell:
		shell[c] = true
	for e in plan.plinths:
		hole_cells[e[0]] = float(e[1]) + HoleBuilder.BASE_THICKNESS - MoundPlan.SINK
		if (e as Array).size() > 3 and float(e[3]) - MoundPlan.SINK < float(hole_cells[e[0]]) - 0.005:
			hole_low[e[0]] = float(e[3]) - MoundPlan.SINK
	for w in plan.walks:
		for i in (w.cells as Array).size():
			walk_cells[w.cells[i]] = float(w.ys[i])
	door = plan.door
	entrance = plan.entrance
	rank = clampi(int(plan.get("rank", 0)), 0, 2)
	exit_y = float(plan.get("exit_y", plan.floor_y))
	for c in door.get("cells", []):
		door_cells[c] = true
	if _open_entrance():
		for c in entrance.cells:
			door_cells[c] = true
	floor_y = float(plan.floor_y)
	ceil_y = float(plan.ceil_y)
	ground_y = float(plan.ground_y)
	_floor_heights()
	for c: Vector2i in hole_cells:
		_shadow_box(Vector3(c.x * 2.0, 0, c.y * 2.0), Vector2(1.05, 1.05), 0.5)
	ao = _ao_room
	_walls()
	_pillars()
	_ceiling()
	_terraces()
	_outer_main.begin(Mesh.PRIMITIVE_TRIANGLES)
	_outer_glow.begin(Mesh.PRIMITIVE_TRIANGLES)
	_to_outer(_door)
	if _open_entrance():
		_to_outer(func(): _as_passage(entrance, _door))
	else:
		_entrance()
	_tee_torches()
	_props()
	_floor()
	ao = Callable()
	_to_outer(_dome)
	_mound_colliders()


## Swap the mesh being written between the room and the mound's outside.
func _swap_part() -> void:
	var m := main_st
	var g := glow_st
	main_st = _outer_main
	glow_st = _outer_glow
	_outer_main = m
	_outer_glow = g
	_is_outer = not _is_outer


## Run `f` with its faces going to the mound's outside.
func _to_outer(f: Callable) -> void:
	var t := tris
	var g := glow_tris
	_swap_part()
	f.call()
	_swap_part()
	_outer_tris += tris - t
	_outer_glow_tris += glow_tris - g


## The mound's outside like `commit` (whose tris count both parts).
func commit_outer() -> Dictionary:
	var out := {"tris": _outer_tris, "glow_tris": _outer_glow_tris, "main": [], "glow": []}
	if _outer_tris > 0:
		out.main = _outer_main.commit_to_arrays()
	if _outer_glow_tris > 0:
		out.glow = _outer_glow.commit_to_arrays()
	return out


static func tri_cap(rank_of: int) -> int:
	return int(RANK_TRI_CAP[clampi(rank_of, 0, 2)])


func _cell_of(p: Vector3) -> Vector2i:
	return Vector2i(roundi(p.x / 2.0), roundi(p.z / 2.0))


## A dug mound's way in is a passage like the door (not a sealed portal).
func _open_entrance() -> bool:
	return bool(entrance.get("open", false)) and not (entrance.get("cells", []) as Array).is_empty()


## Run `f` (a door-passage function) for passage `p` instead of the door:
## the walk at its room end is the room floor there.
func _as_passage(p: Dictionary, f: Callable) -> Variant:
	var was_door := door
	var was_y := exit_y
	door = p
	exit_y = float(fh.get(p.cell, floor_y)) + MoundPlan.SINK
	var out: Variant = f.call()
	door = was_door
	exit_y = was_y
	return out


## Floor height at a point (the lowest floor outside the room).
func _fy(p: Vector3) -> float:
	return float(fh.get(_cell_of(p), floor_y))


## Each room cell takes the floor of the nearest hole or walkway cell (the
## lower on a tie): holes and walks sit level with the earth round them, and
## a raised hole stands on a terrace you can walk round.
func _floor_heights() -> void:
	var frontier: Array = []
	for c: Vector2i in hole_cells:
		fh[c] = float(hole_cells[c])
		frontier.append(c)
	for c: Vector2i in walk_cells:
		if not fh.has(c):
			fh[c] = float(walk_cells[c]) - MoundPlan.SINK
			frontier.append(c)
	while not frontier.is_empty():
		var next := {}
		for c: Vector2i in frontier:
			for d in DIRS:
				var q: Vector2i = c + d
				if not room.has(q) or fh.has(q):
					continue
				next[q] = minf(float(next.get(q, INF)), float(fh[c]))
		for q: Vector2i in next:
			fh[q] = next[q]
		frontier = next.keys()
	for c: Vector2i in room:
		if not fh.has(c):
			fh[c] = floor_y
	# Under a dip the earth drops with it (only under the hole itself).
	for c: Vector2i in hole_low:
		fh[c] = minf(float(fh[c]), float(hole_low[c]))


## Distance (m) from a point to the room's walls (0 outside the room).
func _wall_dist(p: Vector3) -> float:
	var c := _cell_of(p)
	if not room.has(c):
		return 0.0
	var l := Vector2(p.x - c.x * 2.0, p.z - c.y * 2.0)
	var best := 2.5
	for d in DIRS:
		if not room.has(c + d):
			best = minf(best, 1.0 - l.dot(Vector2(d)))
	for d in [Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)]:
		if not room.has(c + d):
			var q := Vector2(maxf(0.0, 1.0 - l.x * d.x), maxf(0.0, 1.0 - l.y * d.y))
			best = minf(best, q.length())
	return best


func _ao_room(p: Vector3, n: Vector3) -> float:
	var hy := p.y - _fy(p)
	var a := 1.0
	if n.y < 0.7:
		a *= lerpf(0.5, 1.0, smoothstep(0.0, 0.7, hy))
	a *= lerpf(0.55, 1.0, smoothstep(-0.2, 1.6, _wall_dist(p) + hy * 0.4))
	if hy < 1.2:
		var c := _cell_of(p)
		for dx in range(-1, 2):
			for dz in range(-1, 2):
				for o in occ.get(c + Vector2i(dx, dz), []):
					var oc: Vector2 = o[0]
					var h: Vector2 = o[1]
					var d: float
					if o[3]:
						d = Vector2(p.x - oc.x, p.z - oc.y).length() - h.x
					else:
						var q := Vector2(absf(p.x - oc.x), absf(p.z - oc.y)) - h
						d = Vector2(maxf(q.x, 0.0), maxf(q.y, 0.0)).length() + minf(maxf(q.x, q.y), 0.0)
					var soft := 0.35 + h.length() * 0.25
					a *= lerpf(1.0 - (o[2] as float), 1.0, smoothstep(-0.05, soft, d + hy * 0.6))
	if p.y > ceil_y - 0.8:
		a *= lerpf(1.0, 0.7, smoothstep(ceil_y - 0.8, ceil_y, p.y))
	return clampf(a, 0.0, 1.0)


func _shadow_box(c: Vector3, half: Vector2, strength := 0.5) -> void:
	_occ([Vector2(c.x, c.z), half, strength, false])


func _shadow_round(c: Vector3, r: float, strength := 0.45) -> void:
	_occ([Vector2(c.x, c.z), Vector2(r, r), strength, true])


func _occ(o: Array) -> void:
	var cell := Vector2i(roundi(o[0].x / 2.0), roundi(o[0].y / 2.0))
	if not occ.has(cell):
		occ[cell] = []
	(occ[cell] as Array).append(o)


## Height of the wall run (from the floor).
func _wall_h() -> float:
	return ceil_y - floor_y


func _lean(y: float) -> float:
	return LEAN * pow(clampf((y - FOOT_H) / maxf(_wall_h() - FOOT_H, 0.1), 0.0, 1.0), 1.6)


func _bump(w: Vector3, y: float) -> float:
	return noise.get_noise_3d(w.x * 0.8, y * 2.0, w.z * 0.8) * 0.35 + noise.get_noise_3d(w.x * 2.5 + 40.0, y * 5.0, w.z * 2.5) * 0.06


## Is edge (cell c, side d) the door's or the entrance's opening?
func _opening(c: Vector2i, d: Vector2i) -> float:
	if not door.is_empty() and door.cell == c and door.dir == d:
		return _door_roof(0.0) - floor_y + 0.15
	if not entrance.is_empty() and entrance.cell == c and entrance.dir == d:
		if _open_entrance():
			return float(_as_passage(entrance, func() -> float: return _door_roof(0.0))) - floor_y + 0.15
		return 2.75
	return 0.0


func _walls() -> void:
	var k := 0
	var chance: float = NICHE_CHANCE.get(plan.theme, 0.4)
	for c: Vector2i in plan.room:
		for d in DIRS:
			if room.has(c + d):
				continue
			var open_h := _opening(c, d)
			var niche := false
			if open_h <= 0.0:
				k += 1
				niche = k % 4 == 2 and niches < MAX_NICHES and _niche_ok(c, d) and rng.randf() < chance
			_wall_piece(c, d, open_h, niche)
			if niche:
				_niche(c, d)


## A niche needs a straight wall run (no pillar at either end), a free
## floor cell in front of it and nothing of play nearby.
func _niche_ok(c: Vector2i, d: Vector2i) -> bool:
	if hole_cells.has(c) or walk_cells.has(c) or door_cells.has(c) or tris > TRI_CAP - 20000:
		return false
	var along := Vector2i(d.y, -d.x)
	for s in [-1, 1]:
		var n: Vector2i = c + along * s
		if not room.has(n) or room.has(n + d) or _opening(n, d) > 0.0:
			return false
	var p := Vector3(c.x * 2.0, float(fh[c]), c.y * 2.0) + Vector3(d.x, 0, d.y) * 0.55
	return _free_spot(p, 0.25)


## A crypt wall niche set into the bank on edge (c, d), a skeleton asleep in it.
func _niche(c: Vector2i, d: Vector2i) -> void:
	var out := Vector3(d.x, 0, d.y)
	var along := Vector3(d.y, 0, -d.x)
	var e := Vector3(c.x * 2.0 + d.x, float(fh[c]), c.y * 2.0 + d.y)
	var xf := Transform3D(Basis(along, Vector3.UP, out), e + out * CryptProps._Z0)
	CryptProps.wall_niche(self, xf, true, true)
	niche_edges[[c, d]] = true
	niches += 1
	niche_spots.append([e, out])
	var size := CryptProps.NICHE_SIZE
	var w := Vector3(absf(along.x) * size.x + absf(out.x) * size.z, size.y, absf(along.z) * size.x + absf(out.z) * size.z)
	boxes.append(["wall", xf.origin + Vector3(0, size.y / 2.0, 0), w])
	pieces.append([e - out * 0.6, 1.1])
	_shadow_box(e - out * 0.45, Vector2(w.x, w.z) * 0.5, 0.35)


## One 2 m wall piece on the edge of cell `c` facing out `d`; `open_h` > 0
## leaves a doorway that high; `niche` pushes the bank back behind a crypt
## niche (its middle, below the niche's top) and leaves the footing and
## bank stones out.
func _wall_piece(c: Vector2i, d: Vector2i, open_h: float, niche := false) -> void:
	var out := Vector3(d.x, 0, d.y)
	var along := Vector3(d.y, 0, -d.x)
	var e := Vector3(c.x * 2.0 + d.x, floor_y, c.y * 2.0 + d.y)
	var hgt := _wall_h()
	var y0 := maxf(0.8, open_h)
	var rows := maxi(1, ceili((hgt - y0) / 0.4))
	var grid := []
	for i in 6:
		var u := -1.0 + i * 0.4
		var col := []
		for j in rows + 1:
			var y := minf(y0 + j * 0.4, hgt)
			var w := e + along * u
			var bump := _bump(w, y) * (0.4 if y < FOOT_H + 0.1 else 1.0)
			var back := 0.55 if niche and i > 0 and i < 5 and y <= CryptProps.NICHE_SIZE.y + 0.01 else 0.0
			col.append(w + out * (0.1 - _lean(y) + bump + back) + Vector3(0, y, 0))
		grid.append(col)
	for i in 5:
		for j in rows:
			var a: Vector3 = grid[i][j]
			var b: Vector3 = grid[i + 1][j]
			var cc: Vector3 = grid[i + 1][j + 1]
			var ee: Vector3 = grid[i][j + 1]
			var n1 := (cc - a).cross(b - a).normalized()
			if n1.dot(-out) < 0:
				n1 = -n1
			var n2 := (ee - a).cross(cc - a).normalized()
			if n2.dot(-out) < 0:
				n2 = -n2
			face([a, b, cc], n1, "earth", 1, 0.3)
			face([a, cc, ee], n2, "earth", 1, 0.3)
	if niche:
		return
	# Stones set in the bank.
	for k in 2:
		var u := rng.randf_range(-0.8, 0.8)
		var y := rng.randf_range(maxf(FOOT_H, y0) + 0.25, hgt - 0.35)
		if y >= hgt - 0.3:
			continue
		# A wide flat stone bedded face-out: its base deep in the earth, its
		# face a few cm proud of the bank (a nub poking out read as floating).
		var w := e + along * u
		var depth := rng.randf_range(0.22, 0.3)
		var surf := w + out * (0.1 - _lean(y) + _bump(w, y)) + Vector3(0, y, 0)
		var b := Basis(along, -out, along.cross(-out)).rotated(-out, rng.randf_range(0, TAU))
		dim = 0.62   # earthy, close to the bank's own tone: pale ones looked like bits floating in front of it
		rock(Transform3D(b, surf + out * (depth - 0.05)), depth, rng.randf_range(0.2, 0.32), "stone", 0.7, 0.85, 6, 1)
		dim = 1.0
	if open_h > 0.0:
		return
	# Dry-stone footing, faces flush with the wall line, with dark earth
	# behind its joints (the sky showed through them).
	var basis := Basis(along, Vector3.UP, out)
	var behind := e + out * 0.34
	var low := Vector3(0, minf(0.0, float(fh.get(c, floor_y)) - floor_y) - 0.1, 0)
	face([behind - along + low, behind + along + low, behind + along + Vector3(0, FOOT_H + 0.1, 0),
			behind - along + Vector3(0, FOOT_H + 0.1, 0)], -out, "dark", 1)
	# Over the wall's top too: the planks stop at the room's edge, the bank leans back.
	var top_y := Vector3(0, ceil_y - floor_y + 0.06, 0)
	face([e - out * 0.1 - along + top_y, e - out * 0.1 + along + top_y, e + out * 0.7 + along + top_y, e + out * 0.7 - along + top_y], Vector3.DOWN, "dark", 1)
	# And earth under the lowest stones, from just inside the floor's edge.
	var sill := low + Vector3(0, 0.09, 0)
	var front := e - out * 0.06
	face([front - along + sill, front + along + sill, behind + along + sill, behind - along + sill], Vector3.UP, "earth", 3)
	var y := 0.0
	while y < FOOT_H - 0.05:
		var h := minf(rng.randf_range(0.14, 0.24), FOOT_H - y)
		var u := -1.0
		while u < 0.99:
			var len := minf(rng.randf_range(0.35, 0.8), 1.0 - u)
			var mid := u + len / 2.0
			var inset := rng.randf_range(-0.05, 0.04)
			var p := e + out * (0.2 + inset) + along * mid + Vector3(0, y + h / 2.0, 0)
			box(Transform3D(basis.rotated(Vector3.UP, rng.randf_range(-0.04, 0.04)), p),
					Vector3(len - 0.03, h - 0.02, 0.4), "moss" if rng.randf() < 0.1 else "stone", rng.randi_range(0, 2), ["+z", "-y"])
			u += len
		y += h


## Rough stone pillars wherever the wall turns (covers the seams).
func _pillars() -> void:
	var at := {}   # corner vertex (in half cells) -> edge directions there
	for c: Vector2i in plan.room:
		for d in DIRS:
			if room.has(c + d):
				continue
			var along := Vector2i(d.y, -d.x)
			var mid: Vector2i = c * 2 + d
			for s: int in [-1, 1]:
				var v: Vector2i = mid + along * s
				if not at.has(v):
					at[v] = []
				(at[v] as Array).append(d)
	var hgt := _wall_h()
	var keys := at.keys()
	keys.sort()
	for v in keys:
		var ds: Array = at[v]
		if ds.size() == 2 and ds[0] == ds[1]:
			continue   # a straight run
		var p := Vector3(v.x, floor_y, v.y)
		rock(Transform3D(Basis(Vector3.UP, rng.randf_range(0, TAU)), p), hgt, 0.42, "stone", 1.0, 0.85, 7, 4)
		_shadow_round(p, 0.45, 0.4)
	_wall_torches()


## Torches on the walls every few metres (baked glow and floor pools only).
func _wall_torches() -> void:
	var n := 0
	for c in plan.room:
		for d in DIRS:
			if room.has(c + d) or _opening(c, d) > 0.0:
				continue
			n += 1
			if n % int(MoundPlan.RANK_TORCH_EVERY[rank]) != 0 or niche_edges.has([c, d]):
				continue
			var out := Vector3(d.x, 0, d.y)
			var fc := float(fh[c])
			var e := Vector3(c.x * 2.0 + d.x, floor_y, c.y * 2.0 + d.y)
			var y := minf(fc - floor_y + 1.95, _wall_h() - 0.5)
			var p := e + out * (0.05 - _lean(y) + _bump(e, y)) - out * 0.22 + Vector3(0, y, 0)
			var b := Basis.looking_at(out, Vector3.UP)
			box(Transform3D(b, p + out * 0.12 - Vector3(0, 0.2, 0)), Vector3(0.07, 0.07, 0.26), "iron", 1)
			lathe(Transform3D(Basis.IDENTITY, p - Vector3(0, 0.12, 0)), [Vector2(0.03, 0.0), Vector2(0.11, 0.12), Vector2(0.12, 0.14), Vector2(0.0, 0.14)], "iron", 6)
			flame(p, 0.4, 0.22, 0.8)
			pool(Vector3(p.x, fc, p.z) - out * 0.8, 3.0, Color(1.0, 0.5, 0.2, 0.28))


func _ceiling() -> void:
	var y := ceil_y
	for c: Vector2i in plan.room:
		var x0 := c.x * 2.0 - 1.0
		var z0 := c.y * 2.0 - 1.0
		var x := x0
		var k := 0
		# Dark earth over the planks: without it the sky (and the trees outside)
		# showed through the gaps between them.
		face([Vector3(x0, y + 0.12, z0), Vector3(x0 + 2.0, y + 0.12, z0), Vector3(x0 + 2.0, y + 0.12, z0 + 2.0), Vector3(x0, y + 0.12, z0 + 2.0)],
				Vector3.DOWN, "dark", 1)
		while x < x0 + 1.99:
			var w := minf(0.33 if (k + c.x + c.y) % 3 else 0.27, x0 + 2.0 - x)
			var yy := y + (0.02 if (k + c.y) % 2 else -0.02)
			face([Vector3(x, yy, z0), Vector3(x + w - 0.02, yy, z0), Vector3(x + w - 0.02, yy, z0 + 2.0), Vector3(x, yy, z0 + 2.0)],
					Vector3.DOWN, "wood", 1 + (k * 7 + c.x * 3 + c.y) % 3)
			x += w
			k += 1
		if posmod(c.y, 2) == 0:
			box(Transform3D(Basis.IDENTITY, Vector3(c.x * 2.0, y - 0.13, c.y * 2.0)), Vector3(2.0, 0.24, 0.3), "wood_dark", 1, ["+y"])
	# Roots through the planks near the walls (more in a root-choked mound).
	var n := int(plan.room.size() * (0.5 if plan.theme == "roots" else 0.15))
	for i in n:
		var c: Vector2i = plan.room[rng.randi() % plan.room.size()]
		var p := Vector3(c.x * 2.0 + rng.randf_range(-0.9, 0.9), y + 0.02, c.y * 2.0 + rng.randf_range(-0.9, 0.9))
		if _wall_dist(p) > 1.4 and plan.theme != "roots":
			continue
		var b := Basis(Vector3.RIGHT, PI + rng.randf_range(-0.35, 0.35)).rotated(Vector3.UP, rng.randf_range(0, TAU))
		rock(Transform3D(b, p), rng.randf_range(0.3, 1.1), rng.randf_range(0.025, 0.06), "root", 1.0, 0.15, 4, 2)


## Dry-stone retaining walls where the floor steps down between cells (a
## raised hole's terrace, the ramp of a walkway).
func _terraces() -> void:
	for c: Vector2i in plan.room:
		var top := float(fh[c])
		for d in DIRS:
			var n: Vector2i = c + d
			if not room.has(n) or door_cells.has(n) or hole_low.has(n):
				continue
			var low := float(fh[n])
			var h := top - low
			if h < 0.04:
				continue
			var out := Vector3(d.x, 0, d.y)
			var along := Vector3(d.y, 0, -d.x)
			var e := Vector3(c.x * 2.0 + d.x, low, c.y * 2.0 + d.y)
			var basis := Basis(along, Vector3.UP, out)
			var y := -0.05
			while y < h - 0.01:
				var ch := minf(rng.randf_range(0.18, 0.3), h - y)
				var u := -1.0
				while u < 0.99:
					var len := minf(rng.randf_range(0.45, 0.9), 1.0 - u)
					box(Transform3D(basis, e - out * 0.15 + along * (u + len / 2.0) + Vector3(0, y + ch / 2.0, 0)),
							Vector3(len - 0.02, ch - 0.02, 0.3), "stone", rng.randi_range(1, 2), ["-z", "-y"])
					u += len
				y += ch


## Earth causeways under walkway cells that stand above the floor below them.
func _causeways(walks: Array, below: Callable = Callable()) -> void:
	for w in walks:
		var cells: Array = w.cells
		for i in cells.size():
			var c: Vector2i = cells[i]
			var base := floor_y if not below.is_valid() else float(below.call(c))
			var top := float(w.ys[i]) - ChapterStage.WALK_THICKNESS + 0.02
			if i > 0:
				top = minf(top, float(w.ys[i - 1]) - ChapterStage.WALK_THICKNESS + 0.02)
			var h := top - base
			if h < 0.05:
				continue
			var p := Vector3(c.x * 2.0, base + h / 2.0, c.y * 2.0)
			box(Transform3D(Basis.IDENTITY, p), Vector3(1.5, h, 1.5), "stone", 2, ["-y", "+y"])
			for j in [i - 1, i + 1]:
				if j < 0 or j >= cells.size():
					continue
				var dd: Vector2i = cells[j] - c
				var q := p + Vector3(dd.x, 0, dd.y) * 0.75
				box(Transform3D(Basis.IDENTITY, q), Vector3(1.5 if dd.x == 0 else 0.5, h, 1.5 if dd.y == 0 else 0.5), "stone", 2, ["-y", "+y"])


## Floor and roof heights along the exit passage (t: 0 at the room edge, 1 outside).
func _door_floor(t: float) -> float:
	var start := float(fh.get(door.cell, floor_y)) if not door.is_empty() else floor_y
	return lerpf(start, ground_y, clampf(t, 0.0, 1.0))


func _door_roof(t: float) -> float:
	var walk_y := lerpf(exit_y, ground_y + MoundPlan.SINK, clampf(t, 0.0, 1.0))
	return maxf(_door_floor(t) + 2.5, walk_y + 2.3)


## The exit: portal stones at the room edge, a stone-lined passage with a
## sloping floor and lintel roof up to an outer portal, torches inside.
func _door() -> void:
	if door.is_empty():
		return
	var c: Vector2i = door.cell
	var d: Vector2i = door.dir
	var out := Vector3(d.x, 0, d.y)
	var along := Vector3(d.y, 0, -d.x)
	var e := Vector3(c.x * 2.0 + d.x, 0, c.y * 2.0 + d.y)
	var length := 2.0 * (door.cells as Array).size()
	var segs := int(length / 0.5)
	for k in segs:
		var t0 := float(k) / segs
		var t1 := float(k + 1) / segs
		var a := e + out * (length * t0)
		var b := e + out * (length * t1)
		var y0 := _door_floor(t0)
		var y1 := _door_floor(t1)
		face([a - along * 1.0 + Vector3(0, y0, 0), a + along * 1.0 + Vector3(0, y0, 0), b + along * 1.0 + Vector3(0, y1, 0),
				b - along * 1.0 + Vector3(0, y1, 0)], (out * (y0 - y1) / (length / segs) + Vector3.UP).normalized(), "earth", 2, 0.3)
		# Stone-lined sides, courses up to the roof.
		for s: float in [-1.0, 1.0]:
			var mid := (a + b) / 2.0 + along * s * 1.15
			var fy := minf(y0, y1)
			var top := _door_roof((t0 + t1) / 2.0)
			var y := fy - 0.1
			while y < top - 0.01:
				var h := minf(rng.randf_range(0.2, 0.32), top - y)
				box(Transform3D(Basis(along, Vector3.UP, out).rotated(Vector3.UP, rng.randf_range(-0.05, 0.05)), mid + Vector3(0, y + h / 2.0, 0)),
						Vector3(0.4, h - 0.02, length / segs + 0.04), "stone", rng.randi_range(0, 2))
				y += h
		# Lintels.
		if k % 2 == 0:
			var r := _door_roof((t0 + t1) / 2.0)
			box(Transform3D(Basis.IDENTITY.rotated(Vector3.UP, rng.randf_range(-0.04, 0.04)) * Basis(along, Vector3.UP, out),
					(a + b) / 2.0 + out * 0.25 + Vector3(0, r + 0.15, 0)), Vector3(2.9, 0.3, 0.95), "stone", rng.randi_range(0, 1))
	# Portals at both ends.
	for end in [[0.0, e], [1.0, e + out * length]]:
		var t: float = end[0]
		var p: Vector3 = end[1]
		var fy := _door_floor(t)
		var r := _door_roof(t)
		for s: float in [-1.0, 1.0]:
			rock(Transform3D(Basis(Vector3.UP, PI / 2.0 if d.x != 0 else 0.0), p + along * s * 1.25 + Vector3(0, fy - 0.1, 0)),
					r - fy + 0.25, 0.42, "stone", 0.7, 0.85, 6)
		box(Transform3D(Basis(along, Vector3.UP, out), p + Vector3(0, r + 0.25, 0)), Vector3(3.4, 0.45, 0.7), "stone", 1)
	# Dusk light spilling in on the floor, warm torches inside. No halo in the
	# doorway (2026-12-23): from outside it read as a glowing blue portal.
	# In the room itself: part of the room's mesh.
	var in_room := _is_outer
	var t_room := tris
	var g_room := glow_tris
	if in_room:
		_swap_part()
	var fd := _door_floor(0.0)
	pool(e - out * 0.9 + Vector3(0, fd, 0), 2.4, Color(0.85, 0.55, 0.5, 0.16))
	for s: float in [-1.0, 1.0]:
		_torch_pole(e - out * 0.7 + along * s * 1.65 + Vector3(0, fd, 0), 1.35)
	if in_room:
		_swap_part()
		_outer_tris -= tris - t_room
		_outer_glow_tris -= glow_tris - g_room


## The way in: a sealed portal (the party starts inside).
func _entrance() -> void:
	if entrance.is_empty():
		return
	var c: Vector2i = entrance.cell
	var d: Vector2i = entrance.dir
	var out := Vector3(d.x, 0, d.y)
	var along := Vector3(d.y, 0, -d.x)
	var e := Vector3(c.x * 2.0 + d.x, float(fh[c]), c.y * 2.0 + d.y)
	for s: float in [-1.0, 1.0]:
		rock(Transform3D(Basis(Vector3.UP, PI / 2.0 if d.x != 0 else 0.0), e + along * s * 1.25), 2.45, 0.42, "stone", 0.7, 0.85, 6)
	box(Transform3D(Basis(along, Vector3.UP, out), e + Vector3(0, 2.6, 0)), Vector3(3.4, 0.45, 0.7), "stone", 1)
	face([e + out * 0.35 - along * 1.0, e + out * 0.35 + along * 1.0, e + out * 0.35 + along * 1.0 + Vector3(0, 2.4, 0),
			e + out * 0.35 - along * 1.0 + Vector3(0, 2.4, 0)], -out, "dark", 2)
	# Rubble and fallen stones seal it.
	for i in 5:
		rock(Transform3D(Basis(Vector3.UP, rng.randf_range(0, TAU)), e + out * 0.2 + along * rng.randf_range(-0.8, 0.8)),
				rng.randf_range(0.3, 0.7), rng.randf_range(0.25, 0.45), "stone", 1.0, 0.6, 6, 2)
	for s: float in [-1.0, 1.0]:
		var p := e - out * 0.8 + along * s * 1.65
		if _free_spot(p, 0.25):
			_torch_pole(p, 1.35)


## A standing torch: stone foot, pole, iron cup, flame, glow on the floor.
func _torch_pole(base: Vector3, height: float) -> void:
	rock(Transform3D(Basis.IDENTITY, base), 0.12, 0.22, "stone", 1.0, 0.7, 6, 1)
	lathe(Transform3D(Basis.IDENTITY, base), [Vector2(0.05, 0.0), Vector2(0.04, height), Vector2(0.0, height + 0.01)], "wood_dark", 5, [], false)
	lathe(Transform3D(Basis.IDENTITY, base + Vector3(0, height - 0.05, 0)), [Vector2(0.04, 0.0), Vector2(0.13, 0.22), Vector2(0.15, 0.27), Vector2(0.0, 0.27)], "iron", 6)
	flame(base + Vector3(0, height + 0.2, 0), 0.42, 0.24, 0.85)
	pool(base, 2.6, Color(1.0, 0.5, 0.2, 0.32))
	_shadow_round(base, 0.25, 0.3)
	pieces.append([base, 0.4])


## A torch pair beside every tee (the next tee is the brightest thing in view).
func _tee_torches() -> void:
	for t in plan.tees:
		var pos: Vector3 = t.pos
		var dir: Vector3 = t.dir
		var side := Vector3(-dir.z, 0, dir.x)
		for s: float in [-1.0, 1.0]:
			var p := pos + side * s * 1.5 - dir * 0.4
			p.y = _fy(p)
			if _free_spot(p, 0.25):
				_torch_pole(p, maxf(1.35, pos.y - p.y + 1.0))


## A prop of radius `r` at `p` keeps off holes (PLAY_PAD), walkways
## (WALK_PAD), the door and other props, and stays in the room.
func _free_spot(p: Vector3, r: float) -> bool:
	var c := _cell_of(p)
	if not room.has(c) or door_cells.has(c):
		return false
	for w in [door, entrance]:
		if not (w as Dictionary).is_empty() and c == w.cell and _dist_to_cell(p, c) < 0.01:
			var e := Vector3(c.x * 2.0 + w.dir.x, 0, c.y * 2.0 + w.dir.y)
			if Vector2(p.x - e.x, p.z - e.z).length() < 1.6 + r:
				return false
	for dx in range(-2, 3):
		for dz in range(-2, 3):
			var q := c + Vector2i(dx, dz)
			if hole_cells.has(q) and _dist_to_cell(p, q) < r + PLAY_PAD:
				return false
			if walk_cells.has(q) and _dist_to_cell(p, q) < r + WALK_PAD:
				return false
			if door_cells.has(q) and _dist_to_cell(p, q) < r + 0.3:
				return false
	for o in pieces:
		var op: Vector3 = o[0]
		if Vector2(p.x - op.x, p.z - op.z).length() < r + float(o[1]):
			return false
	return true


## Distance (m, xz) from a point to cell `c`'s square (0 inside).
func _dist_to_cell(p: Vector3, c: Vector2i) -> float:
	var q := Vector2(absf(p.x - c.x * 2.0), absf(p.z - c.y * 2.0)) - Vector2(1, 1)
	return Vector2(maxf(q.x, 0.0), maxf(q.y, 0.0)).length()


## Is a whole footprint (centre, half size along `along` and `out`) free?
func _free_rect(p: Vector3, along: Vector3, out: Vector3, half: Vector2) -> bool:
	var r := minf(half.x, half.y)
	var n := maxi(1, ceili(half.x / maxf(r, 0.2)))
	for i in range(-n, n + 1):
		var q := p + along * (half.x - r) * (float(i) / n)
		if not _free_spot(q, r):
			return false
	return true


# ============================================================ props

const SETS := {
	"warrior": [["ship", Vector2(2.4, 0.95)], ["rack", Vector2(0.9, 0.35)], ["shields", Vector2(1.1, 0.25)],
			["grave", Vector2(0.85, 0.8)], ["runestone", Vector2(0.55, 0.35)], ["ship", Vector2(2.4, 0.95)]],
	"hoard": [["gold", Vector2(0.95, 0.9)], ["chest", Vector2(0.55, 0.4)], ["seat", Vector2(0.75, 0.55)],
			["urns", Vector2(0.7, 0.6)], ["gold", Vector2(0.95, 0.9)], ["runestone", Vector2(0.55, 0.35)]],
	"roots": [["fallen", Vector2(1.3, 0.55)], ["mushrooms", Vector2(0.8, 0.8)], ["runestone", Vector2(0.55, 0.35)],
			["mushrooms", Vector2(0.8, 0.8)], ["grave", Vector2(0.85, 0.8)], ["fallen", Vector2(1.3, 0.55)]],
}
const CLUTTER := {
	"warrior": ["barrel", "sacks", "crate", "spears", "rocks"],
	"hoard": ["urn", "coins", "candles", "crate", "urn"],
	"roots": ["mushroom", "skull", "rocks", "bones", "mushroom"],
}


## Wall spots: [centre on the floor near the wall, out, along] for every
## free room edge, shuffled.
func _wall_spots() -> Array:
	var out: Array = []
	for c: Vector2i in plan.room:
		if hole_cells.has(c) or walk_cells.has(c):
			continue
		for d in DIRS:
			if room.has(c + d) or _opening(c, d) > 0.0:
				continue
			out.append([c, d])
	for i in range(out.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var t = out[i]
		out[i] = out[j]
		out[j] = t
	return out


func _props() -> void:
	var theme: String = plan.theme
	var spots := _wall_spots()
	var list: Array = SETS.get(theme, SETS.warrior)
	var used := {}
	# Set pieces keep the same room for the floor and dome as clutter: a
	# roots mound's six pieces (mushroom rings and fallen stones, ~15k) took
	# the test mound to 59.75k of its 60k cap with clutter already stopped
	# (2026-12-21). A piece that would not fit is left out, smaller ones
	# after it may still go in.
	var piece_room := tri_cap(rank) - CLUTTER_RESERVE
	for piece in list:
		if set_pieces >= MAX_SET_PIECES:
			break
		if tris + piece_tris(piece[0]) > piece_room:
			continue
		var half: Vector2 = piece[1]
		for s in spots:
			var c: Vector2i = s[0]
			var d: Vector2i = s[1]
			if used.has(c):
				continue
			var out := Vector3(d.x, 0, d.y)
			var along := Vector3(d.y, 0, -d.x)
			var p := Vector3(c.x * 2.0, float(fh[c]), c.y * 2.0) + out * (1.0 - half.y - 0.35)
			p += along * rng.randf_range(-0.3, 0.3)
			if not _free_rect(p, along, out, half):
				continue
			_set_piece(piece[0], p, along, out)
			pieces.append([p, maxf(half.x, half.y) + 1.2])
			used[c] = true
			set_pieces += 1
			break
	# Clutter along the walls, then a few bits on open floor.
	var kinds: Array = CLUTTER.get(theme, CLUTTER.warrior)
	for s in spots:
		# Stop short enough to leave room for the floor and the outside dome,
		# built after this (about 2k and 7k triangles; at 8k short a roots
		# mound ran to 61.6k, 2026-12-18).
		if tris > TRI_CAP - CLUTTER_RESERVE:
			break
		var c: Vector2i = s[0]
		var d: Vector2i = s[1]
		if rng.randf() < 0.35:
			continue
		var out := Vector3(d.x, 0, d.y)
		var along := Vector3(d.y, 0, -d.x)
		for k in rng.randi_range(1, 2):
			var p := Vector3(c.x * 2.0, float(fh[c]), c.y * 2.0) + out * rng.randf_range(0.35, 0.6) + along * rng.randf_range(-0.75, 0.75)
			if not _free_spot(p, 0.35):
				continue
			# Each item must fit too: a roots mound's bone piles are 2.5k
			# apiece, so a last pair placed just under the line ran the test
			# mound to 59.75k (2026-12-21).
			var kind: String = kinds[rng.randi() % kinds.size()]
			if tris + clutter_tris(kind) > TRI_CAP - CLUTTER_RESERVE:
				continue
			_clutter(kind, p, out)
			pieces.append([p, 0.35])
			clutter += 1


static var _cost := {}
static var _cost_lock := Mutex.new()


## Triangles (main and glow) one set piece of `kind` adds, measured once on
## a scratch builder. Mounds are built on worker threads, hence the lock.
static func piece_tris(kind: String) -> int:
	return _measured("piece:" + kind)


## The most triangles one clutter item of `kind` adds (its size and parts
## are random: the most of a few seeds).
static func clutter_tris(kind: String) -> int:
	return _measured("clutter:" + kind)


static func _measured(key: String) -> int:
	_cost_lock.lock()
	var cost: int = _cost.get(key, -1)
	_cost_lock.unlock()
	if cost >= 0:
		return cost
	var clutter_kind := key.begins_with("clutter:")
	var kind := key.get_slice(":", 1)
	cost = 0
	for sd in (4 if clutter_kind else 1):
		var s := MoundBuilder.new(sd + 1)
		if clutter_kind:
			s._clutter(kind, Vector3.ZERO, Vector3.BACK)
		else:
			s._set_piece(kind, Vector3.ZERO, Vector3.RIGHT, Vector3.BACK)
		cost = maxi(cost, s.tris + s.glow_tris)
	_cost_lock.lock()
	_cost[key] = cost
	_cost_lock.unlock()
	return cost


func _set_piece(kind: String, p: Vector3, along: Vector3, out: Vector3) -> void:
	var b := Basis(along, Vector3.UP, out)   # +z faces the wall, -z the room
	var xf := Transform3D(b, p)
	piece_spots.append([kind, p, -out])
	match kind:
		"ship":
			_ship(xf)
		"rack":
			_rack(xf)
		"shields":
			_shield_wall(xf)
		"grave":
			_grave(xf)
		"runestone":
			_runestone(xf)
		"gold":
			_gold_heap(xf)
		"chest":
			_chest(xf)
		"seat":
			_seat(xf)
		"urns":
			for i in 3:
				_urn(xf * Transform3D(Basis.IDENTITY, Vector3(-0.35 + i * 0.35, 0, rng.randf_range(-0.15, 0.15))), rng.randf_range(0.8, 1.2))
		"fallen":
			_fallen_stone(xf)
		"mushrooms":
			for i in 7:
				var a := rng.randf_range(0, TAU)
				_mushroom(xf * Vector3(cos(a) * rng.randf_range(0, 0.6), 0, sin(a) * rng.randf_range(0, 0.6)), rng.randf_range(0.7, 1.6))
			halo(xf * Vector3(0, 0.4, 0), 1.4, Color(0.6, 1.0, 0.4, 0.35))
	_box_col(xf, kind)


## Walk collision for the bigger set pieces.
func _box_col(xf: Transform3D, kind: String) -> void:
	var size := {"ship": Vector3(4.6, 1.2, 1.8), "rack": Vector3(1.7, 1.6, 0.6), "grave": Vector3(1.6, 0.8, 1.5),
			"runestone": Vector3(1.0, 1.8, 0.6), "gold": Vector3(1.8, 0.8, 1.6), "chest": Vector3(1.0, 0.7, 0.7),
			"seat": Vector3(1.3, 1.5, 1.0), "fallen": Vector3(2.4, 0.8, 1.0)}.get(kind, Vector3.ZERO) as Vector3
	if size == Vector3.ZERO:
		return
	var w := Vector3(absf((xf.basis.x * size.x).x) + absf((xf.basis.z * size.z).x), size.y,
			absf((xf.basis.x * size.x).z) + absf((xf.basis.z * size.z).z))
	boxes.append(["wall", xf.origin + Vector3(0, size.y / 2.0, 0), w])
	_shadow_box(xf.origin, Vector2(w.x, w.z) * 0.5, 0.45)


func _ship(xf: Transform3D) -> void:
	# A clinker hull along x, on chocks, shields on the gunwale.
	var n := 9
	var length := 4.4
	var rings := []
	for i in n + 1:
		var t := float(i) / n
		var x := -length / 2.0 + length * t
		var w := sin(PI * t) * 0.8 + 0.05
		var depth := 0.35 + sin(PI * t) * 0.35
		var rise := pow(absf(t - 0.5) * 2.0, 3.0) * 0.5
		rings.append([Vector3(x, 0.75 + rise, -w), Vector3(x, 0.75 + rise - depth * 0.6, -w * 0.75), Vector3(x, 0.75 + rise - depth, 0),
				Vector3(x, 0.75 + rise - depth * 0.6, w * 0.75), Vector3(x, 0.75 + rise, w)])
	for i in n:
		for k in 4:
			var a: Vector3 = rings[i][k]
			var b: Vector3 = rings[i + 1][k]
			var c: Vector3 = rings[i + 1][k + 1]
			var d: Vector3 = rings[i][k + 1]
			var nn := (c - a).cross(b - a).normalized()
			var mid := (a + c) / 2.0
			if nn.dot(Vector3(0, mid.y - 1.0, mid.z).normalized()) < 0:
				nn = -nn
			face([xf * a, xf * b, xf * c, xf * d], (xf.basis * nn).normalized(), "wood", 1 + (k % 2))
			face([xf * a, xf * b, xf * c, xf * d], (xf.basis * -nn).normalized(), "wood_dark", 2)
	# Stem and stern posts.
	for s: float in [-1.0, 1.0]:
		var p := Vector3(s * length / 2.0, 1.25, 0)
		box(xf * Transform3D(Basis(Vector3.BACK, -s * 0.5), p), Vector3(0.12, 1.0, 0.1), "wood_dark", 1)
	# Shields along the side facing the room.
	var cols := [["paint_red", "paint_cream"], ["paint_blue", "paint_cream"], ["paint_black", "paint_red"], ["paint_cream", "paint_blue"]]
	for i in 5:
		var x := -1.4 + i * 0.7
		var ks: Array = cols[i % cols.size()]
		var sxf := xf * Transform3D(Basis(Vector3.RIGHT, PI / 2.0), Vector3(x, 0.78, -0.75))
		lathe(sxf, [Vector2(0.0, 0.0), Vector2(0.28, 0.0), Vector2(0.28, 0.03), Vector2(0.0, 0.05)], ks[0], 8, ["", ks[1], ""])
	for x in [-1.2, 0.0, 1.2]:
		box(xf * Transform3D(Basis.IDENTITY, Vector3(x, 0.15, 0)), Vector3(0.25, 0.3, 1.0), "wood_dark", 2)
	halo(xf * Vector3(0, 1.3, 0), 1.2, Color(0.7, 0.35, 1.0, 0.25))


func _rack(xf: Transform3D) -> void:
	for dx in [-0.7, 0.7]:
		box(xf * Transform3D(Basis.IDENTITY, Vector3(dx, 0.8, 0.1)), Vector3(0.1, 1.6, 0.1), "wood_dark", 1)
	for y in [0.4, 1.45]:
		box(xf * Transform3D(Basis.IDENTITY, Vector3(0, y, 0.1)), Vector3(1.6, 0.08, 0.1), "wood_dark", 1)
	for i in 4:
		var sxf := xf * Transform3D(Basis(Vector3.RIGHT, 0.12), Vector3(-0.5 + i * 0.33, 1.0, -0.12))
		box(sxf, Vector3(0.04, 2.0, 0.04), "wood", 1)
		rock(sxf * Transform3D(Basis.IDENTITY, Vector3(0, 0.98, 0)), 0.26, 0.05, "iron", 0.3, 0.05, 4, 1)


func _shield(xf: Transform3D, r: float, a: String, b: String) -> void:
	lathe(xf, [Vector2(0.0, 0.0), Vector2(r, 0.0), Vector2(r, 0.03), Vector2(r * 0.25, 0.05), Vector2(0.0, 0.07)], a, 10, ["", b, a])
	blob(xf * Transform3D(Basis.IDENTITY, Vector3(0, 0.07, 0)), r * 0.18, "iron", 0.6, 6)


func _shield_wall(xf: Transform3D) -> void:
	box(xf * Transform3D(Basis.IDENTITY, Vector3(0, 1.9, 0.05)), Vector3(2.0, 0.1, 0.1), "wood_dark", 1)
	var cols := [["paint_blue", "paint_cream"], ["paint_red", "paint_black"], ["paint_cream", "paint_red"]]
	for i in 3:
		var ks: Array = cols[i]
		_shield(xf * Transform3D(Basis(Vector3.RIGHT, -PI / 2.0 + 0.12), Vector3(-0.65 + i * 0.65, 1.55, -0.05)), 0.32, ks[0], ks[1])
	box(xf * Transform3D(Basis(Vector3.FORWARD, 0.3), Vector3(0.8, 0.6, -0.1)), Vector3(0.05, 1.3, 0.05), "wood", 0)


func _grave(xf: Transform3D) -> void:
	rock(xf * Transform3D(Basis(Vector3.UP, 0.4), Vector3.ZERO), 0.4, 0.8, "earth", 0.75, 0.5, 8, 2)
	var sw := xf * Transform3D(Basis(Vector3.FORWARD, 0.08), Vector3(0.1, 0.6, 0))
	box(sw, Vector3(0.07, 0.9, 0.015), "iron", 0)
	box(sw * Transform3D(Basis.IDENTITY, Vector3(0, 0.5, 0)), Vector3(0.3, 0.05, 0.05), "gold", 1)
	box(sw * Transform3D(Basis.IDENTITY, Vector3(0, 0.63, 0)), Vector3(0.04, 0.22, 0.04), "wood_dark", 1)
	for i in 6:
		var a := TAU * i / 6.0
		rock(xf * Transform3D(Basis.IDENTITY, Vector3(cos(a) * 0.85, 0, sin(a) * 0.7)), 0.18, 0.14, "stone", 1.0, 0.6, 5, 1)


## The Blender-made runestone (tools/blender/runestone.py) when its model is
## there, else the old procedural rock (`blender` false: the old one, for
## comparison shots).
func _runestone(xf: Transform3D, blender := true) -> void:
	if blender and model(xf * Transform3D(Basis(Vector3.UP, rng.randf_range(-0.15, 0.15)), Vector3.ZERO), "runestone"):
		return
	rock(xf, 1.7, 0.42, "rune", 0.45, 0.7, 6, 3)
	# Glowing rune marks on the face to the room.
	for i in 4:
		var y := 0.45 + i * 0.3
		var p := xf * Vector3(rng.randf_range(-0.12, 0.12), y, -0.22)
		var n := -(xf.basis.z).normalized()
		var a := xf.basis.x.normalized() * 0.07
		face([p - a, p + a, p + a + Vector3(0, 0.16, 0), p - a + Vector3(0, 0.16, 0)], n, "rune_glow", 0)
	halo(xf * Vector3(0, 1.0, -0.3), 1.0, Color(0.5, 1.0, 0.45, 0.3))


func _gold_heap(xf: Transform3D) -> void:
	blob(xf * Transform3D(Basis.IDENTITY, Vector3(0, 0.0, 0)), 0.8, "gold", 0.45, 9)
	for i in 14:
		var a := rng.randf_range(0, TAU)
		var r := rng.randf_range(0.5, 1.1)
		lathe(xf * Transform3D(Basis(Vector3(rng.randf(), 1, rng.randf()).normalized(), rng.randf()), Vector3(cos(a) * r, 0.02, sin(a) * r * 0.8)),
				[Vector2(0.06, 0.0), Vector2(0.06, 0.015), Vector2(0.0, 0.016)], "gold", 6)
	_chest(xf * Transform3D(Basis(Vector3.UP, 0.4), Vector3(0.6, 0, 0.3)))
	halo(xf * Vector3(0, 0.4, 0), 1.5, Color(1.0, 0.8, 0.35, 0.3))


func _chest(xf: Transform3D) -> void:
	box(xf * Transform3D(Basis.IDENTITY, Vector3(0, 0.22, 0)), Vector3(0.8, 0.44, 0.5), "wood", 1)
	lathe(xf * Transform3D(Basis(Vector3.FORWARD, PI / 2.0), Vector3(0.4, 0.44, 0)), [Vector2(0.25, 0.0), Vector2(0.25, 0.8), Vector2(0.0, 0.8)], "wood_dark", 6, [], false)
	for x in [-0.3, 0.3]:
		box(xf * Transform3D(Basis.IDENTITY, Vector3(x, 0.3, 0)), Vector3(0.06, 0.62, 0.53), "iron", 1)
	blob(xf * Transform3D(Basis.IDENTITY, Vector3(0, 0.5, -0.05)), 0.2, "gold", 0.5, 6)


func _seat(xf: Transform3D) -> void:
	box(xf * Transform3D(Basis.IDENTITY, Vector3(0, 0.12, 0)), Vector3(1.2, 0.24, 0.9), "stone", 1)
	box(xf * Transform3D(Basis.IDENTITY, Vector3(0, 0.45, 0.05)), Vector3(0.8, 0.12, 0.6), "wood", 1)
	box(xf * Transform3D(Basis.IDENTITY, Vector3(0, 1.0, 0.33)), Vector3(0.8, 1.2, 0.1), "wood_dark", 1)
	for x in [-0.42, 0.42]:
		box(xf * Transform3D(Basis.IDENTITY, Vector3(x, 0.7, 0.05)), Vector3(0.1, 0.5, 0.6), "wood_dark", 1)
		blob(xf * Transform3D(Basis.IDENTITY, Vector3(x, 1.65, 0.33)), 0.08, "gold", 1.0, 5)
	box(xf * Transform3D(Basis(Vector3.RIGHT, -0.2), Vector3(0, 0.55, -0.1)), Vector3(0.7, 0.05, 0.7), "fur", 1)


func _urn(xf: Transform3D, s := 1.0) -> void:
	lathe(xf, [Vector2(0.12 * s, 0.0), Vector2(0.22 * s, 0.18 * s), Vector2(0.2 * s, 0.36 * s), Vector2(0.1 * s, 0.46 * s),
			Vector2(0.13 * s, 0.52 * s), Vector2(0.0, 0.52 * s)], "clay", 7, ["", "paint_black", "", ""])
	_shadow_round(xf.origin, 0.25 * s, 0.4)


func _fallen_stone(xf: Transform3D) -> void:
	rock(xf * Transform3D(Basis(Vector3.BACK, PI / 2.0 - 0.12).rotated(Vector3.UP, 0.1), Vector3(-1.0, 0.25, 0)), 2.0, 0.42, "rune", 0.5, 0.75, 6, 3)
	for i in 3:
		var p := xf * Vector3(-0.4 + i * 0.5, 0.55, -0.15)
		halo(p, 0.45, Color(0.5, 1.0, 0.4, 0.35))
	for i in 8:
		var a := rng.randf_range(0, TAU)
		_mushroom(xf * Vector3(cos(a) * 1.1, 0, sin(a) * 0.5), rng.randf_range(0.6, 1.1))


func _mushroom(p: Vector3, s: float) -> void:
	lathe(Transform3D(Basis.IDENTITY, p), [Vector2(0.025 * s, 0.0), Vector2(0.02 * s, 0.12 * s), Vector2(0.0, 0.13 * s)], "stem", 5, [], false)
	blob(Transform3D(Basis.IDENTITY, p + Vector3(0, 0.13 * s, 0)), 0.06 * s, "cap_glow", 0.45, 6)


func _clutter(kind: String, p: Vector3, out: Vector3) -> void:
	var b := Basis(Vector3.UP, rng.randf_range(0, TAU))
	match kind:
		"barrel":
			lathe(Transform3D(b, p), [Vector2(0.27, 0.0), Vector2(0.32, 0.2), Vector2(0.34, 0.42), Vector2(0.32, 0.64), Vector2(0.27, 0.84)],
					"wood", 8, ["iron", "wood", "wood", "iron"])
			_shadow_round(p, 0.36, 0.5)
		"sacks":
			for i in rng.randi_range(1, 3):
				var q := p + Vector3(rng.randf_range(-0.3, 0.3), 0, rng.randf_range(-0.2, 0.2))
				lathe(Transform3D(Basis(Vector3.UP, rng.randf_range(0, TAU)), q), [Vector2(0.24, 0.0), Vector2(0.3, 0.12), Vector2(0.27, 0.36),
						Vector2(0.12, 0.5), Vector2(0.06, 0.56), Vector2(0.1, 0.62)], "sack", 7)
			_shadow_round(p, 0.4, 0.45)
		"crate":
			var s := rng.randf_range(0.45, 0.6)
			box(Transform3D(b, p + Vector3(0, s / 2.0, 0)), Vector3(s, s, s), "wood", 1)
			box(Transform3D(b, p + Vector3(0, s / 2.0, 0)), Vector3(s + 0.02, 0.06, s + 0.02), "wood_dark", 1)
			_shadow_box(p, Vector2(s, s) * 0.55, 0.5)
		"spears":
			for i in 3:
				var sxf := Transform3D(Basis(Vector3.RIGHT, -0.15).rotated(Vector3.UP, rng.randf_range(0, TAU)), p + Vector3(rng.randf_range(-0.1, 0.1), 0.9, 0))
				box(sxf, Vector3(0.04, 1.8, 0.04), "wood", 1)
				rock(sxf * Transform3D(Basis.IDENTITY, Vector3(0, 0.88, 0)), 0.22, 0.04, "iron", 0.3, 0.05, 4, 1)
		"rocks":
			for i in 3:
				rock(Transform3D(Basis(Vector3.UP, rng.randf_range(0, TAU)), p + Vector3(rng.randf_range(-0.3, 0.3), -0.02, rng.randf_range(-0.3, 0.3))),
						rng.randf_range(0.1, 0.3), rng.randf_range(0.12, 0.3), "stone", 1.0, 0.6, 5, 1)
		"urn":
			_urn(Transform3D(b, p), rng.randf_range(0.8, 1.3))
		"coins":
			for i in 8:
				lathe(Transform3D(Basis(Vector3(rng.randf(), 1, rng.randf()).normalized(), rng.randf()), p + Vector3(rng.randf_range(-0.3, 0.3), 0.01, rng.randf_range(-0.3, 0.3))),
						[Vector2(0.05, 0.0), Vector2(0.05, 0.012), Vector2(0.0, 0.013)], "gold", 6)
			blob(Transform3D(b, p), 0.22, "gold", 0.5, 6)
		"candles":
			for i in rng.randi_range(3, 5):
				var q := p + Vector3(rng.randf_range(-0.2, 0.2), 0, rng.randf_range(-0.2, 0.2))
				var h := rng.randf_range(0.1, 0.28)
				lathe(Transform3D(Basis.IDENTITY, q), [Vector2(0.03, 0.0), Vector2(0.03, h), Vector2(0.0, h + 0.005)], "wax", 5)
				flame(q + Vector3(0, h, 0), 0.06, 0.03)
			halo(p + Vector3(0, 0.25, 0), 0.7, Color(1.0, 0.6, 0.25, 0.4))
		"mushroom":
			for i in rng.randi_range(3, 6):
				_mushroom(p + Vector3(rng.randf_range(-0.3, 0.3), 0, rng.randf_range(-0.3, 0.3)), rng.randf_range(0.6, 1.3))
		"skull":
			CryptProps.floor_skull(self, Transform3D(b, p), rng.randf_range(0.17, 0.21))
			CryptProps.floor_bone(self, Transform3D(b.rotated(Vector3.UP, rng.randf_range(1.0, 2.0)), p + b * Vector3(0.22, 0, 0.05)), rng.randf_range(0.3, 0.4))
			_shadow_round(p, 0.2, 0.35)
		"bones":
			CryptProps.bone_pile(self, Transform3D(b, p), rng.randf_range(0.45, 0.65), rng.randi_range(0, 1))
			_shadow_round(p, 0.3, 0.35)


## Earth floor on a 0.5 m grid (not under holes), moss along the walls.
func _floor() -> void:
	for c: Vector2i in plan.room:
		var y := float(fh[c])
		var x0 := c.x * 2.0 - 1.0
		var z0 := c.y * 2.0 - 1.0
		if hole_cells.has(c):
			# Under the green: one quad, it only shows round the tiles' edges
			# and down the cups, so it leaves the cups open (Casey, 2026-12-15).
			for q in cut_quad([Vector3(x0, y, z0), Vector3(x0 + 2.0, y, z0), Vector3(x0 + 2.0, y, z0 + 2.0), Vector3(x0, y, z0 + 2.0)],
					plan.get("cuts", [])):
				face(q, Vector3.UP, "earth", 2, 0.35)
			continue
		for i in 4:
			for j in 4:
				var x := x0 + i * 0.5
				var z := z0 + j * 0.5
				face([Vector3(x, y, z), Vector3(x + 0.5, y, z), Vector3(x + 0.5, y, z + 0.5), Vector3(x, y, z + 0.5)],
						Vector3.UP, "earth", 1, 0.35)
	for i in plan.room.size() / 3:
		var c: Vector2i = plan.room[rng.randi() % plan.room.size()]
		var p := Vector3(c.x * 2.0 + rng.randf_range(-0.9, 0.9), float(fh[c]), c.y * 2.0 + rng.randf_range(-0.9, 0.9))
		if _wall_dist(p) < 1.2 and not hole_cells.has(c) and not walk_cells.has(c):
			_moss(p, rng.randf_range(0.35, 0.7))
		elif _free_spot(p, 0.15) and tris < TRI_CAP - 2000:
			rock(Transform3D(Basis(Vector3.UP, rng.randf_range(0, TAU)), p - Vector3(0, 0.02, 0)), rng.randf_range(0.04, 0.1),
					rng.randf_range(0.05, 0.12), "stone", 1.0, 0.6, 5, 1)


## Grass faces for a ground quad (two triangles). One grass swatch
## everywhere; the colour drifts smoothly per vertex (`_grass_tint`) and
## only really steep faces turn to bare earth, so there is no patchwork of
## squares.
## `turf`: grass however steep (a mound's sides beside its door were bare
## red-brown slabs, 2026-12-23).
func _grass_tris(pts: Array, turf := false) -> void:
	var was := tint
	tint = _grass_tint
	for tri in [[pts[0], pts[1], pts[2]], [pts[0], pts[2], pts[3]]]:
		var nn: Vector3 = ((tri[2] as Vector3) - (tri[0] as Vector3)).cross((tri[1] as Vector3) - (tri[0] as Vector3)).normalized()
		if nn.y < 0:
			nn = -nn
		face(tri, nn, "earth" if nn.y < 0.55 and not turf else "moss", 1)
	tint = was


## Grass colour at a point: a slow warm / cool drift, lighter on rises and
## darker in hollows, and a brown wash fading in on slopes (so the earth on
## steep faces doesn't start at a hard edge).
func _grass_tint(p: Vector3, n: Vector3) -> Color:
	var drift := noise.get_noise_2d(p.x * 0.05 + 300.0, p.z * 0.05) * 0.5 + 0.5
	var c := Color(1.04, 1.02, 0.9).lerp(Color(0.92, 1.0, 1.02), drift)
	var lift := clampf((p.y - ground_y) / 3.0, 0.0, 1.0)
	var k := lerpf(0.9, 1.08, lift) + noise.get_noise_2d(p.x * 0.11, p.z * 0.11 + 90.0) * 0.05
	var bare := smoothstep(0.92, 0.6, n.y) if n.y >= 0.55 else 0.0
	c = c.lerp(Color(1.12, 0.92, 0.72), bare * 0.7)
	return Color(c.r * k, c.g * k, c.b * k)


## A little flower: five petals round a gold eye on a short stem.
func _flower(p: Vector3, key: String) -> void:
	var r := rng.randf_range(0.035, 0.055)
	var rot := rng.randf_range(0, TAU)
	var top := p + Vector3(0, 0.07, 0)
	box(Transform3D(Basis.IDENTITY, p + Vector3(0, 0.035, 0)), Vector3(0.012, 0.07, 0.012), "moss", 2)
	for k in 5:
		var a := rot + TAU * k / 5.0
		var o := Vector3(cos(a), 0, sin(a))
		var side := Vector3(-sin(a), 0, cos(a)) * r * 0.55
		face([top, top + o * r * 2.0 + side, top + o * r * 2.4, top + o * r * 2.0 - side], Vector3.UP, key, 0)
	face([top + Vector3(-r * 0.5, 0.004, -r * 0.5), top + Vector3(r * 0.5, 0.004, -r * 0.5),
			top + Vector3(r * 0.5, 0.004, r * 0.5), top + Vector3(-r * 0.5, 0.004, r * 0.5)], Vector3.UP, "gold", 0)


## Worn earth beside a walkway: an irregular patch of bare ground.
func _worn(c: Vector3, r: float) -> void:
	var n := 9
	var ring := []
	for k in n:
		var a := TAU * k / n + rng.randf_range(-0.2, 0.2)
		ring.append(c + Vector3(cos(a) * r * rng.randf_range(0.6, 1.2), 0.012, sin(a) * r * rng.randf_range(0.6, 1.2)))
	var mid := c + Vector3(0, 0.012, 0)
	if String(plan.get("kind", "")) == "surface":
		# On grass: trodden brown in the middle, fading out to the grass's own
		# colour at the rim (flat red-brown shapes with hard edges before).
		var was := tint
		tint = func(p: Vector3, nn: Vector3) -> Color:
			var bare := 1.0 - smoothstep(0.0, r * 0.6, Vector2(p.x - c.x, p.z - c.z).length())
			return _grass_tint(p, nn).lerp(Color(1.05, 0.72, 0.5), bare * 0.7)
		for k in n:
			face([mid, ring[k], ring[(k + 1) % n]], Vector3.UP, "moss", 1)
		tint = was
		return
	for k in n:
		face([mid, ring[k], ring[(k + 1) % n]], Vector3.UP, "earth", 1, 0.15)


func _moss(c: Vector3, r: float) -> void:
	var n := 8
	var ring := []
	for k in n:
		var a := TAU * k / n + rng.randf_range(-0.2, 0.2)
		ring.append(c + Vector3(cos(a) * r * rng.randf_range(0.7, 1.15), 0.012, sin(a) * r * rng.randf_range(0.7, 1.15)))
	var mid := c + Vector3(0, 0.012, 0)
	for k in n:
		face([mid, ring[k], ring[(k + 1) % n]], Vector3.UP, "moss", 1, 0.2)


## Outside: a grassy dome over the room and shell, the door passage cut into
## it, kerb stones round its foot.
func _dome() -> void:
	var region := {}
	for c: Vector2i in plan.room:
		region[c] = true
	for c: Vector2i in plan.shell:
		region[c] = true
	# Pockets and an apron beyond the shell (planned clear of play), so the
	# slope can run out gently. Visual only: the walls stay on the shell.
	var apron := {}
	for c: Vector2i in plan.get("dome", []):
		apron[c] = true
	region.merge(apron)
	var dist := _distance_in(region)
	# Continuous profile: a vertex's distance in is the mean of its four
	# cells' distances (0 on the outer edge, so the foot sits on the ground);
	# the height rises steeply at the foot and flattens over the room.
	var rise := maxf(ceil_y + 0.7, ground_y + 3.4) - ground_y
	var cheek := {}   # cell -> minimum height beside the door passage
	var cheeks := func() -> void:
		if door.is_empty():
			return
		for i in (door.cells as Array).size():
			var dc: Vector2i = door.cells[i]
			var t := float(i + 1) / (door.cells as Array).size()
			for s: int in [-1, 1]:
				var side := Vector2i(door.dir.y, -door.dir.x) * s
				if region.has(dc + side):
					cheek[dc + side] = maxf(cheek.get(dc + side, -INF), _door_roof(t) + 0.35)
	cheeks.call()
	if _open_entrance():
		_as_passage(entrance, cheeks)
	var h := func(v: Vector2) -> float:
		var s := 0.0
		var top := -INF
		for o: Vector2 in [Vector2(-0.5, -0.5), Vector2(0.5, -0.5), Vector2(-0.5, 0.5), Vector2(0.5, 0.5)]:
			var q := v + o
			var cc := Vector2i(roundi(q.x), roundi(q.y))
			if not region.has(cc):
				return ground_y - 0.08
			s += float(dist[cc])
			top = maxf(top, cheek.get(cc, -INF))
		var dv := s / 4.0 - 0.5
		var t := clampf(dv / 3.0, 0.0, 1.0)
		var y := ground_y + rise * t * t * (3.0 - 2.0 * t) + minf(0.3 * maxf(dv - 3.0, 0.0), 2.0)
		return maxf(y, top)
	# Heights on the vertex grid (keys: vertex position x 2), then smoothed
	# so the profile rounds into one dome instead of following the room's
	# outline in terraces. The foot stays on the ground; the earth stays over
	# the ceiling and the passage roof.
	var hv := {}
	var floor_min := {}
	for c: Vector2i in region:
		for i in 3:
			for j in 3:
				var k := Vector2i(c.x * 2 - 1 + i, c.y * 2 - 1 + j)
				if hv.has(k):
					continue
				var v := Vector2(k) / 2.0
				hv[k] = h.call(v)
				var need := -INF
				for o: Vector2 in [Vector2(-0.5, -0.5), Vector2(0.5, -0.5), Vector2(-0.5, 0.5), Vector2(0.5, 0.5)]:
					var cc := Vector2i(roundi(v.x + o.x), roundi(v.y + o.y))
					if room.has(cc):
						need = maxf(need, ceil_y + 0.4)
					need = maxf(need, cheek.get(cc, -INF))
				floor_min[k] = need
	var foot_y := ground_y - 0.08
	for pass_i in 4:
		var next := {}
		for k: Vector2i in hv:
			if float(hv[k]) <= foot_y + 0.001:
				next[k] = hv[k]
				continue
			var sum := 0.0
			for dx in range(-1, 2):
				for dz in range(-1, 2):
					sum += float(hv.get(k + Vector2i(dx, dz), foot_y))
			next[k] = maxf(sum / 9.0, float(floor_min[k]))
		hv = next
	var hs := func(v: Vector2) -> float:
		return float(hv.get(Vector2i(roundi(v.x * 2.0), roundi(v.y * 2.0)), foot_y))
	for c: Vector2i in region:
		if door_cells.has(c):
			continue
		for i in 2:
			for j in 2:
				var x0 := c.x - 0.5 + i * 0.5
				var z0 := c.y - 0.5 + j * 0.5
				var pts := []
				for v in [Vector2(x0, z0), Vector2(x0 + 0.5, z0), Vector2(x0 + 0.5, z0 + 0.5), Vector2(x0, z0 + 0.5)]:
					var y: float = hs.call(v)
					var lump := 0.0
					if y > ground_y + 0.05:
						lump = noise.get_noise_2d(v.x * 3.0, v.y * 3.0) * 0.25
					pts.append(Vector3(v.x * 2.0, y + lump, v.y * 2.0))
				_grass_tris(pts, true)
	# Kerb stones round the foot: never against another hole's rails, nor two
	# in one place where the foot turns a corner.
	var beside := {}
	for c in plan.get("beside", []):
		beside[c] = true
	var kerbs: Array[Vector2] = []
	for c: Vector2i in region:
		for d in DIRS:
			if region.has(c + d) or door_cells.has(c) or beside.has(c + d):
				continue
			var p := Vector3(c.x * 2.0 + d.x * 1.05, ground_y - 0.05, c.y * 2.0 + d.y * 1.05)
			for k in 2:
				var q := p + Vector3(d.y, 0, -d.x) * (-0.5 + k)
				var flat_q := Vector2(q.x, q.z)
				if kerbs.any(func(o: Vector2) -> bool: return o.distance_squared_to(flat_q) < 0.64):
					continue
				kerbs.append(flat_q)
				rock(Transform3D(Basis(Vector3.UP, rng.randf_range(0, TAU)), q), rng.randf_range(0.35, 0.65), rng.randf_range(0.3, 0.45),
						"stone", 0.8, 0.7, 6, 2)
	var foot := apron.keys().filter(func(c: Vector2i) -> bool: return dist.get(c, 0) == 1)
	for k in mini(10, foot.size()):
		var c: Vector2i = foot[rng.randi() % foot.size()]
		if true:
			tuft(Vector3(c.x * 2.0, hs.call(Vector2(c)) + 0.02, c.y * 2.0))


## Floor boxes for a set of cells at height `y`, one per run along x.
func _row_boxes(cells: Array, y: float) -> void:
	var rows := {}
	for c in cells:
		if not rows.has(c.y):
			rows[c.y] = []
		(rows[c.y] as Array).append(c.x)
	for z in rows:
		var xs: Array = rows[z]
		xs.sort()
		var a: int = xs[0]
		var prev: int = xs[0]
		for x in xs.slice(1) + [1 << 20]:
			if x != prev + 1:
				boxes.append(["floor", Vector3((a + prev) * 1.0, y - 0.1, z * 2.0), Vector3((prev - a + 1) * 2.0, 0.2, 2.0)])
				a = x
			prev = x


## Steps (8-way) from each cell of `region` to the nearest cell outside it.
func _distance_in(region: Dictionary) -> Dictionary:
	var dist := {}
	var frontier: Array = []
	for c: Vector2i in region:
		for dx in range(-1, 2):
			for dz in range(-1, 2):
				if not region.has(c + Vector2i(dx, dz)):
					dist[c] = 1
		if dist.has(c):
			frontier.append(c)
	while not frontier.is_empty():
		var next: Array = []
		for c in frontier:
			for dx in range(-1, 2):
				for dz in range(-1, 2):
					var q: Vector2i = c + Vector2i(dx, dz)
					if region.has(q) and not dist.has(q):
						dist[q] = int(dist[c]) + 1
						next.append(q)
		frontier = next
	return dist


## Walk collision: the room floor, the shell as walls (the door left open),
## the passage floor.
func _mound_colliders() -> void:
	var levels := {}   # floor height (cm) -> cells
	for c: Vector2i in plan.room:
		var k := roundi(float(fh[c]) * 100.0)
		if not levels.has(k):
			levels[k] = []
		(levels[k] as Array).append(c)
	for k: int in levels:
		_row_boxes(levels[k], k / 100.0)
	var wh := maxf(3.0, ceil_y - floor_y)
	for c: Vector2i in plan.shell:
		if not door_cells.has(c):
			boxes.append(["wall", Vector3(c.x * 2.0, floor_y + wh / 2.0, c.y * 2.0), Vector3(2.0, wh, 2.0)])
	var passage_floor := func() -> void:
		if door.is_empty():
			return
		for i in (door.cells as Array).size():
			var c: Vector2i = door.cells[i]
			var y := _door_floor((i + 0.5) / (door.cells as Array).size())
			boxes.append(["floor", Vector3(c.x * 2.0, y - 0.1, c.y * 2.0), Vector3(2.0, 0.2, 2.0)])
	passage_floor.call()
	if _open_entrance():
		_as_passage(entrance, passage_floor)
	elif not entrance.is_empty():
		var e := Vector3(entrance.cell.x * 2.0 + entrance.dir.x * 0.8, float(fh[entrance.cell]) + 1.2, entrance.cell.y * 2.0 + entrance.dir.y * 0.8)
		boxes.append(["wall", e, Vector3(2.4, 2.4, 2.4)])


# ============================================================ surface

var _hole3 := {}
var _mcells := {}
var _flat_dist := {}
## The whole chain's ground (plan.land, ChapterLayout.build_input): the cells
## this entry draws when every outdoor stretch stands at once. Empty: all.
var _owned := {}
var _land_play := {}


func _surface() -> void:
	ground_y = float(plan.ground_y)
	floor_y = ground_y
	for c: Vector2i in plan.hole_cells:
		_hole3[c] = true
	for c: Vector2i in plan.mound_cells:
		_mcells[c] = true
	for w in plan.walks:
		for i in (w.cells as Array).size():
			walk_cells[w.cells[i]] = float(w.ys[i])
	for c: Vector2i in plan.door_cells:
		door_cells[c] = true
	if plan.has("land"):
		_share_land()
	var mroom := {}
	for c: Vector2i in plan.mound_room:
		mroom[c] = true
	ao = _ao_surface
	# Causeways under the walk out: on the mound floor inside, the passage
	# floor in the door, the ground outside.
	var mfloor := float(plan.mound_floor_y)
	var below := func(c: Vector2i) -> float:
		if mroom.has(c) or door_cells.has(c):
			return INF   # the mound's own floor / passage reaches the walk there
		return ground_y
	_causeways(plan.walks, below)
	_ground()
	_trees_and_stones()
	ao = Callable()
	if String(plan.get("next_mound", "")) == "":
		_far_barrow()   # a hint of the next barrow (a real one stands there otherwise)


## All of a chain's outdoor ground stands together (Casey, 2026-12-23): each
## entry draws the cells nearest its own hole and walks, and all of them take
## their heights from every hole, walk and mound with one noise, so they
## meet without a seam.
func _share_land() -> void:
	var land: Dictionary = plan.land
	noise.seed = int(land.seed)
	var lo := Vector2i(1 << 20, 1 << 20)
	var hi := -lo
	for p in land.parts:
		lo = Vector2i(mini(lo.x, p.lo.x), mini(lo.y, p.lo.y))
		hi = Vector2i(maxi(hi.x, p.hi.x), maxi(hi.y, p.hi.y))
	lo -= Vector2i(14, 14)
	hi += Vector2i(14, 14)
	var dists: Array = []
	var mine := -1
	for i in (land.parts as Array).size():
		var p: Dictionary = land.parts[i]
		var own := {}
		for c: Vector2i in p.play:
			own[c] = true
			_land_play[c] = true
		dists.append(_distance_out(own, lo, hi))
		if String(p.id) == String(plan.id):
			mine = i
		for c: Vector2i in p.hole_cells:
			_hole3[c] = true
	for c: Vector2i in land.mounds:
		_mcells[c] = true
		_land_play[c] = true
	var box := func(p: Dictionary, c: Vector2i) -> bool:
		return c.x >= p.lo.x - 14 and c.y >= p.lo.y - 14 and c.x <= p.hi.x + 14 and c.y <= p.hi.y + 14
	var me: Dictionary = land.parts[mine]
	for x in range(me.lo.x - 14, me.hi.x + 15):
		for z in range(me.lo.y - 14, me.hi.y + 15):
			var c := Vector2i(x, z)
			var d := int(dists[mine].get(c, 999))
			var ok := true
			for i in dists.size():
				if i == mine or not box.call(land.parts[i], c):
					continue
				var o := int(dists[i].get(c, 999))
				if o < d or (o == d and i < mine):
					ok = false
			if ok:
				_owned[c] = true
	_flat_dist = _distance_out(_land_play, lo, hi)


func _my_cell(c: Vector2i) -> bool:
	return _owned.is_empty() or _owned.has(c)


func _ao_surface(p: Vector3, n: Vector3) -> float:
	var c := _cell_of(p)
	var a := 1.0
	if absf(p.y - ground_y) < 0.6:
		for dx in range(-1, 2):
			for dz in range(-1, 2):
				var q := c + Vector2i(dx, dz)
				if _hole3.has(q) or _mcells.has(q):
					var d := _dist_to_cell(p, q)
					a = minf(a, lerpf(0.55, 1.0, smoothstep(0.0, 1.2, d)))
	return a


## Ground cells round the play area, flat near it, rolling hills further out.
func _ground() -> void:
	var lo: Vector2i = plan.lo - Vector2i(14, 14)
	var hi: Vector2i = plan.hi + Vector2i(14, 14)
	var play := {}
	for c: Vector2i in plan.hole_cells + plan.mound_cells:
		play[c] = true
	for c: Vector2i in walk_cells:
		play[c] = true
	if _owned.is_empty():
		_flat_dist = _distance_out(play, lo, hi)
	var flat: Array = []
	var vh := func(v: Vector2) -> float:
		var d := 0.0
		for o: Vector2 in [Vector2(-0.5, -0.5), Vector2(0.5, -0.5), Vector2(-0.5, 0.5), Vector2(0.5, 0.5)]:
			var q := v + o
			d += float(_flat_dist.get(Vector2i(roundi(q.x), roundi(q.y)), 30))
		d /= 4.0
		var lift := maxf(0.0, d - 3.5)
		if lift <= 0.0:
			return ground_y
		return ground_y + pow(lift, 1.35) * 0.22 * (0.7 + 0.6 * (noise.get_noise_2d(v.x * 0.35, v.y * 0.35) + 0.5)) \
				+ noise.get_noise_2d(v.x * 1.3 + 20.0, v.y * 1.3) * 0.25 * minf(lift, 2.0)
	for x in range(lo.x, hi.x + 1):
		for z in range(lo.y, hi.y + 1):
			var c := Vector2i(x, z)
			if _mcells.has(c) or _hole3.has(c) or not _my_cell(c):
				continue
			var pts := []
			for v in [Vector2(x - 0.5, z - 0.5), Vector2(x + 0.5, z - 0.5), Vector2(x + 0.5, z + 0.5), Vector2(x - 0.5, z + 0.5)]:
				pts.append(Vector3(v.x * 2.0, vh.call(v), v.y * 2.0))
			_grass_tris(pts)
			if int(_flat_dist.get(c, 30)) <= 3:
				flat.append(c)
			if int(_flat_dist.get(c, 30)) <= 5 and rng.randf() < 0.35:
				tuft(Vector3(x * 2.0 + rng.randf_range(-0.9, 0.9), vh.call(Vector2(x, z)) + 0.01, z * 2.0 + rng.randf_range(-0.9, 0.9)))
	# The green's own cells that it only half covers (curves, cut corners):
	# level grass, so no hole in the ground shows beside a curved rail.
	for c: Vector2i in plan.get("fill", []):
		var pts := []
		for v in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
			pts.append(Vector3(c.x * 2.0 + v.x, ground_y, c.y * 2.0 + v.y))
		_grass_tris(pts)
	_row_boxes(flat, ground_y)
	# Near the course: worn earth along the walk, flowers and more tufts
	# (detail where the eye is; the far hills stay plain).
	for c: Vector2i in walk_cells:
		if _mcells.has(c):
			continue
		for k in 2:
			_worn(Vector3(c.x * 2.0 + rng.randf_range(-1.0, 1.0), ground_y, c.y * 2.0 + rng.randf_range(-1.0, 1.0)), rng.randf_range(0.35, 0.7))
	var petals := ["paint_cream", "paint_cream", "paint_blue", "gold", "paint_red"]
	for x in range(lo.x, hi.x + 1):
		for z in range(lo.y, hi.y + 1):
			var c := Vector2i(x, z)
			var d := int(_flat_dist.get(c, 30))
			if d < 1 or d > 4 or _mcells.has(c) or _hole3.has(c) or walk_cells.has(c) or not _my_cell(c):
				continue
			var near := 1.0 - (d - 1) / 4.0
			if rng.randf() < 0.45 * near:
				var key: String = petals[rng.randi() % petals.size()]
				var mid := Vector3(x * 2.0 + rng.randf_range(-0.8, 0.8), 0, z * 2.0 + rng.randf_range(-0.8, 0.8))
				for k in rng.randi_range(2, 5):
					var q := mid + Vector3(rng.randf_range(-0.35, 0.35), 0, rng.randf_range(-0.35, 0.35))
					q.y = vh.call(Vector2(q.x, q.z) / 2.0)
					_flower(q, key)
			if rng.randf() < 0.5 * near:
				var q := Vector3(x * 2.0 + rng.randf_range(-0.9, 0.9), 0, z * 2.0 + rng.randf_range(-0.9, 0.9))
				q.y = vh.call(Vector2(q.x, q.z) / 2.0) + 0.01
				tuft(q)
	# Pebbles near the walk.
	for c: Vector2i in walk_cells:
		if _mcells.has(c):
			continue
		for k in 2:
			rock(Transform3D(Basis(Vector3.UP, rng.randf_range(0, TAU)), Vector3(c.x * 2.0 + rng.randf_range(-1, 1), ground_y - 0.02, c.y * 2.0 + rng.randf_range(-1, 1))),
					rng.randf_range(0.05, 0.12), rng.randf_range(0.06, 0.14), "stone", 1.0, 0.6, 5, 1)


## Steps (8-way) from every cell in the box to the nearest `play` cell.
func _distance_out(play: Dictionary, lo: Vector2i, hi: Vector2i) -> Dictionary:
	var dist := {}
	var frontier: Array = []
	for c in play:
		dist[c] = 0
		frontier.append(c)
	while not frontier.is_empty():
		var next: Array = []
		for c in frontier:
			for dx in range(-1, 2):
				for dz in range(-1, 2):
					var q: Vector2i = c + Vector2i(dx, dz)
					if q.x < lo.x - 1 or q.y < lo.y - 1 or q.x > hi.x + 1 or q.y > hi.y + 1 or dist.has(q):
						continue
					dist[q] = int(dist[c]) + 1
					next.append(q)
		frontier = next
	return dist


func _ground_at(x: float, z: float) -> float:
	var d := float(_flat_dist.get(Vector2i(roundi(x / 2.0), roundi(z / 2.0)), 30))
	var lift := maxf(0.0, d - 3.5)
	return ground_y + pow(lift, 1.35) * 0.22 * (0.7 + 0.6 * (noise.get_noise_2d(x / 2.0 * 0.35, z / 2.0 * 0.35) + 0.5)) - 0.1


## Trees, boulders and a ring of standing stones beyond the play area.
func _trees_and_stones() -> void:
	var lo: Vector2i = plan.lo - Vector2i(12, 12)
	var hi: Vector2i = plan.hi + Vector2i(12, 12)
	for i in 70:
		var c := Vector2i(rng.randi_range(lo.x, hi.x), rng.randi_range(lo.y, hi.y))
		var d := int(_flat_dist.get(c, 30))
		if d < 5 or not _my_cell(c):
			continue
		var p := Vector3(c.x * 2.0 + rng.randf_range(-0.8, 0.8), 0, c.y * 2.0 + rng.randf_range(-0.8, 0.8))
		p.y = _ground_at(p.x, p.z)
		if rng.randf() < 0.65:
			_tree(p, rng.randf_range(0.8, 1.4))
		else:
			rock(Transform3D(Basis(Vector3.UP, rng.randf_range(0, TAU)), p), rng.randf_range(0.5, 1.4), rng.randf_range(0.5, 1.1), "stone", 1.0, 0.6, 7, 2)
	# A ring of standing stones on open ground.
	for tries in 30:
		var c := Vector2i(rng.randi_range(lo.x + 4, hi.x - 4), rng.randi_range(lo.y + 4, hi.y - 4))
		if int(_flat_dist.get(c, 0)) < 6 or not _my_cell(c):
			continue
		var centre := Vector3(c.x * 2.0, 0, c.y * 2.0)
		for k in 7:
			var a := TAU * k / 7.0
			var p := centre + Vector3(cos(a), 0, sin(a)) * 4.0
			p.y = _ground_at(p.x, p.z)
			rock(Transform3D(Basis(Vector3.UP, a), p), rng.randf_range(1.6, 2.4), 0.42, "stone", 0.55, 0.8, 6, 3)
		break


func _tree(p: Vector3, s: float) -> void:
	if plan.get("sea", false):
		for k in 3:   # under the sea: a clump of kelp instead
			kelp(p + Vector3(rng.randf_range(-0.7, 0.7), 0, rng.randf_range(-0.7, 0.7)), s * rng.randf_range(0.7, 1.2))
		return
	lathe(Transform3D(Basis.IDENTITY, p), [Vector2(0.16 * s, 0.0), Vector2(0.12 * s, 1.4 * s), Vector2(0.0, 1.5 * s)], "wood_dark", 5, [], false)
	for k in 3:
		var y := (1.0 + k * 0.9) * s
		var r := (1.3 - k * 0.32) * s
		lathe(Transform3D(Basis(Vector3.UP, rng.randf_range(0, TAU)), p + Vector3(0, y, 0)), [Vector2(r, 0.0), Vector2(0.0, 1.4 * s)],
				"leaf" if k % 2 == 0 else "moss", 7, [], true)


## A second barrow on the skyline: the next mound.
func _far_barrow() -> void:
	var hole_mid := Vector2.ZERO
	for c: Vector2i in plan.hole_cells:
		hole_mid += Vector2(c)
	hole_mid /= maxf(1.0, plan.hole_cells.size())
	var mound_mid := Vector2.ZERO
	for c: Vector2i in plan.mound_cells:
		mound_mid += Vector2(c)
	mound_mid /= maxf(1.0, plan.mound_cells.size())
	var away := (hole_mid - mound_mid).normalized()
	if away == Vector2.ZERO:
		away = Vector2(0, -1)
	var c := hole_mid + away * 16.0
	var centre := Vector3(c.x * 2.0, _ground_at(c.x * 2.0, c.y * 2.0), c.y * 2.0)
	var rings := 5
	var sides := 14
	var radius := 9.0
	var prev := []
	for r in rings + 1:
		var t := float(r) / rings
		var ring := []
		for s in sides:
			var a := TAU * s / sides
			var rr := radius * (1.0 - t * t) + 0.01
			ring.append(centre + Vector3(cos(a) * rr, sin(t * PI / 2.0) * 4.5 + noise.get_noise_2d(s * 3.0, r * 3.0) * 0.3, sin(a) * rr))
		if r > 0:
			for s in sides:
				var a: Vector3 = prev[s]
				var b: Vector3 = prev[(s + 1) % sides]
				var cc: Vector3 = ring[(s + 1) % sides]
				var d: Vector3 = ring[s]
				var nn := (cc - a).cross(b - a).normalized()
				if nn.dot(((a + cc) / 2.0 - centre).normalized()) < 0:
					nn = -nn
				face([a, b, cc, d], nn, "moss" if r % 2 else "leaf", 1)
		prev = ring
	# Its doorway faces us, with a torch either side.
	var f := (Vector3(hole_mid.x * 2.0, 0, hole_mid.y * 2.0) - centre)
	f.y = 0
	f = f.normalized()
	var side := Vector3(-f.z, 0, f.x)
	var door_p := centre + f * (radius - 0.4)
	door_p.y = centre.y
	face([door_p - side + f * 0.3, door_p + side + f * 0.3, door_p + side + f * 0.3 + Vector3(0, 2.2, 0), door_p - side + f * 0.3 + Vector3(0, 2.2, 0)], f, "dark", 2)
	for s: float in [-1.0, 1.0]:
		rock(Transform3D(Basis.IDENTITY, door_p + side * s * 1.25 + f * 0.3), 2.4, 0.4, "stone", 0.7, 0.85, 6)
		flame(door_p + side * s * 1.9 + f * 0.8 + Vector3(0, 1.4, 0), 0.4, 0.22, 1.2)
	box(Transform3D(Basis(side, Vector3.UP, f), door_p + f * 0.3 + Vector3(0, 2.5, 0)), Vector3(3.4, 0.45, 0.7), "stone", 1)
