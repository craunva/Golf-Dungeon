class_name ZonePatch
extends RefCounted
## Attacks drawn on the ground before they land (Casey, 2026-12-24: the old
## flat discs looked like work in progress): scorched turf inside a worn chalk
## line, runes chalked round the edge, arrows running the way a push goes.
## Each patch hugs the floor and is one mesh ("Fill") with one material
## (attack_zone.gdshader). `shown` (0 to 1) draws it in or burns it away,
## `strike` flares it when the blow lands. CombatPlay decides when.

const SHADER := preload("res://scripts/themes/attack_zone.gdshader")
const GLYPHS := preload("res://assets/combat/zone_glyphs.res")   # tools/make_zone_art.gd
const NOISE := preload("res://assets/combat/zone_noise.res")

const LIFT := 0.012
const GLYPH_LIFT := 0.004     # glyphs above the ground they lie on
const RUNES := 14             # glyphs 0 to 13 of the sheet
const ARROW := 14
const DOUBLE_ARROW := 15
const RUNE_BAND := 0.2       # metres in from the edge of the inner line
const RUNE_SIZE := 0.145
const RUNE_STEP := 0.21        # metres of edge per rune
const AREA_CELL := 0.35
const AREA_STEP := 1.15       # metres between the glyphs strewn over a boss's zone


static func material(color: Color, friendly := false) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = SHADER
	m.set_shader_parameter("tint", Color(color, 1.0))
	m.set_shader_parameter("glyphs", GLYPHS)
	m.set_shader_parameter("noise", NOISE)
	m.set_shader_parameter("scorch", 0.0 if friendly else 1.0)
	m.set_shader_parameter("shown", 1.0)
	m.set_shader_parameter("strike", 0.0)
	return m


## Every mesh of a patch (a boss's zone can hold a gold ring of its own).
static func parts(patch: Node) -> Array[Node]:
	return patch.find_children("*", "MeshInstance3D", true, false)


static func _begin() -> SurfaceTool:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	return st


static func _finish(root: Node3D, st: SurfaceTool, mat: ShaderMaterial) -> void:
	var fill := MeshInstance3D.new()
	fill.name = "Fill"
	fill.mesh = st.commit()
	fill.material_override = mat
	fill.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(fill)


## A point of the ground, `inward` metres in from the patch's edge.
static func _ground(st: SurfaceTool, p: Vector3, inward: float) -> void:
	st.set_uv(Vector2(inward, 0))
	st.set_uv2(Vector2.ZERO)
	st.add_vertex(p)


## Chalks glyph `g`, `size` metres tall, at `at` (from the patch's middle)
## with its top towards `up`. `height` gives the floor there (NAN: none).
## Left out where the floor ends or steps under it.
static func _stamp(st: SurfaceTool, g: int, at: Vector2, up: Vector2, size: float, moment: float, height: Callable) -> bool:
	var side := Vector2(-up.y, up.x)
	var pts: Array[Vector3] = []
	var lo := INF
	var hi := -INF
	for c: Vector2 in [Vector2(-1, 1), Vector2(1, 1), Vector2(1, -1), Vector2(-1, -1)]:   # screen left and right, up
		var p := at + (side * c.x + up * c.y) * size * 0.68   # a glyph fills some three quarters of its square
		var y: float = height.call(p.x, p.y)
		if is_nan(y):
			return false
		lo = minf(lo, y)
		hi = maxf(hi, y)
		pts.append(Vector3(p.x, y + LIFT + GLYPH_LIFT, p.y))
	if hi - lo > size:
		return false
	var o := Vector2(g % 4, g / 4) / 4.0
	var uvs := [o, o + Vector2(0.25, 0), o + Vector2(0.25, 0.25), o + Vector2(0, 0.25)]
	for i in [0, 1, 2, 0, 2, 3]:
		st.set_uv(uvs[i])
		st.set_uv2(Vector2(1.0, moment))
		st.add_vertex(pts[i])
	return true


## Runes along the inside of a closed outline, standing on the edge and never
## quite in line. Left out where the band is too narrow or turns a corner.
static func _runes(st: SurfaceTool, line: PackedVector2Array, height: Callable, rng: RandomNumberGenerator) -> int:
	var total := 0.0
	for i in line.size():
		total += line[i].distance_to(line[(i + 1) % line.size()])
	var count := roundi(total / RUNE_STEP)
	if count < 3:
		return 0
	var inset := (RUNE_BAND + 0.03) * 0.5
	var made := 0
	var i := 0
	var walked := 0.0
	var seg := line[0].distance_to(line[1])
	for k in count:
		var want := total * (k + rng.randf_range(0.4, 0.6)) / count
		while walked + seg < want and i < line.size() - 1:
			walked += seg
			i += 1
			seg = line[i].distance_to(line[(i + 1) % line.size()])
		if seg < 1e-5:
			continue
		var a := line[i]
		var u := (line[(i + 1) % line.size()] - a) / seg
		var inward := Vector2(-u.y, u.x)   # outlines run with x turning towards z
		var at := a + u * (want - walked) + inward * inset
		if not Geometry2D.is_point_in_polygon(at, line) or edge_distance(line, at) < inset * 0.85:
			continue
		var tall := RUNE_SIZE * rng.randf_range(0.88, 1.08)
		if _stamp(st, rng.randi() % RUNES, at, -inward.rotated(rng.randf_range(-0.16, 0.16)), tall, float(k) / count, height):
			made += 1
	return made


static func edge_distance(line: PackedVector2Array, p: Vector2) -> float:
	var best := INF
	for i in line.size():
		best = minf(best, p.distance_squared_to(Geometry2D.get_closest_point_to_segment(p, line[i], line[(i + 1) % line.size()])))
	return sqrt(best)


static func _rng(at: Vector3) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector3i(at * 100.0))   # the same zone looks the same on every machine
	return rng


## A round zone: a fan of rings and spokes out to the zone's reach (rails,
## walls and drops cut it short), each point on the floor. `aimed`: it follows
## a golfer, so four arrows close in on them. `friendly`: heal, revive, safe.
## `blows`: it pushes, so arrows fan out from the middle in place of runes.
static func make_zone(center: Vector3, radius: float, color: Color, aimed := false, reach: Array = [],
		space: PhysicsDirectSpaceState3D = null, friendly := false, blows := false) -> Node3D:
	var n := CombatRules.ZONE_SPOKES
	var rings := 6
	var root := Node3D.new()
	root.name = "Zone"
	root.position = center
	var height := func(x: float, z: float) -> float:
		if space:
			var f := CombatPlay.floor_at(space, center.x + x, center.z + z, center.y)
			if not is_nan(f):
				return f - center.y
		return 0.0
	var cut := reach.size() == n
	var far: Array[float] = []
	var line := PackedVector2Array()
	for i in n:
		far.append(float(reach[i]) if cut else radius)
		line.append(Vector2.from_angle(TAU * i / n) * far[i])
	var whole: bool = not cut or far.min() > radius - 0.001
	# Metres in from the edge. Cut short, the nearest edge can lie on a
	# neighbouring spoke; past ten spokes it is never the nearest that counts.
	var inward := func(i: int, p: Vector2, r: float) -> float:
		if whole:
			return radius - r
		var best := INF
		for k in range(-10, 10):
			var a := line[posmod(i + k, n)]
			var b := line[posmod(i + k + 1, n)]
			best = minf(best, p.distance_squared_to(Geometry2D.get_closest_point_to_segment(p, a, b)))
		return sqrt(best)
	var st := _begin()
	var grid := []
	var ins := []
	for i in n:
		var col: Array[Vector3] = []
		var d: Array[float] = []
		for k in range(1, rings + 1):
			var r := far[i] * k / rings
			var p := Vector2.from_angle(TAU * i / n) * r
			col.append(Vector3(p.x, float(height.call(p.x, p.y)) + LIFT, p.y))
			d.append(0.0 if k == rings else float(inward.call(i, p, r)))
		grid.append(col)
		ins.append(d)
	var mid := Vector3(0, float(height.call(0.0, 0.0)) + LIFT, 0)
	var mid_in := radius if whole else edge_distance(line, Vector2.ZERO)
	for i in n:
		var j := (i + 1) % n
		if far[i] < 0.001 and far[j] < 0.001:
			continue   # outside a cone
		_ground(st, mid, mid_in)
		_ground(st, grid[j][0], ins[j][0])
		_ground(st, grid[i][0], ins[i][0])
		for k in range(rings - 1):
			for v in [[i, k], [j, k], [j, k + 1], [i, k], [j, k + 1], [i, k + 1]]:
				_ground(st, grid[v[0]][v[1]], ins[v[0]][v[1]])
	var mat := material(color, friendly)
	var rng := _rng(center)
	if blows:
		var step := 0.42
		for k in range(1, int(radius / step) + 1):
			var r := step * k
			var files := maxi(1, floori(TAU * r / 0.36))
			for f in files:
				var out := Vector2.from_angle(TAU * f / files + rng.randf_range(-0.03, 0.03))
				# Its whole width inside: also a little to either side.
				if [-0.16, 0.0, 0.16].all(func(s): return CombatRules.reach_at(far, (out * r + out.orthogonal() * s).angle()) > r + 0.14):
					_stamp(st, ARROW, out * r, out.rotated(rng.randf_range(-0.07, 0.07)), 0.24, k * 0.18, height)
	elif _runes(st, line, height, rng) > 0:
		mat.set_shader_parameter("inner_line", RUNE_BAND + 0.02)
	if aimed:
		for k in 4:
			var out := Vector2.from_angle(TAU * (k + 0.5) / 4)
			var r := CombatRules.reach_at(far, out.angle())
			if r > radius * 0.8:
				_stamp(st, DOUBLE_ARROW, out * (r - RUNE_BAND - 0.1), -out, 0.16, 0.0, height)
	_finish(root, st, mat)
	return root


## A strip zone (patroller path, shield push, bowler lane) from floor point
## `a` to `b`, `width` across, with arrows running along `arrow` when it
## pushes or slides.
static func make_strip(a: Vector3, b: Vector3, width: float, color: Color, arrow := Vector3.ZERO,
		space: PhysicsDirectSpaceState3D = null) -> Node3D:
	var root := Node3D.new()
	root.name = "Zone"
	root.position = a
	var u := Vector2(b.x - a.x, b.z - a.z)
	var length := u.length()
	u = u.normalized() if length > 1e-4 else Vector2.UP
	var n := Vector2(-u.y, u.x)
	var height := func(x: float, z: float) -> float:
		if space:
			var f := CombatPlay.floor_at(space, a.x + x, a.z + z, a.y)
			if not is_nan(f):
				return f - a.y
		return 0.0
	var segs := maxi(1, ceili(length / 0.1))
	var cols := 6
	var grid := []
	for i in segs + 1:
		var row := []
		for k in cols + 1:
			var along := length * i / segs
			var across := -width / 2 + width * k / cols
			var p := u * along + n * across
			row.append([Vector3(p.x, float(height.call(p.x, p.y)) + LIFT, p.y),
					minf(minf(along, length - along), width / 2 - absf(across))])
		grid.append(row)
	var st := _begin()
	for i in segs:
		for k in cols:
			for v in [grid[i][k], grid[i + 1][k], grid[i + 1][k + 1], grid[i][k], grid[i + 1][k + 1], grid[i][k + 1]]:
				_ground(st, v[0], v[1])
	var mat := material(color)
	var rng := _rng(a)
	var way := Vector2(arrow.x, arrow.z)
	if way.length() > 1e-4:
		way = way.normalized()
		var run := absf(way.dot(u)) * length + absf(way.dot(n)) * width   # how far the arrows have to go
		var room := absf(way.dot(n)) * length + absf(way.dot(u)) * width
		var rows := maxi(1, floori(run / 0.32))
		var files := maxi(1, floori(room / 0.34))
		var size := minf(0.26, minf(run / rows, room / files) * 0.85)
		var mid := u * length / 2
		var side := Vector2(-way.y, way.x)
		for r in rows:
			for f in files:
				var p := mid + way * run * ((r + 0.5) / rows - 0.5) + side * room * ((f + 0.5) / files - 0.5)
				p += Vector2(rng.randf_range(-0.012, 0.012), rng.randf_range(-0.012, 0.012))
				_stamp(st, ARROW, p, way.rotated(rng.randf_range(-0.07, 0.07)), size, r * 0.18, height)
	else:
		var w := n * width / 2
		var line := PackedVector2Array([-w, u * length - w, u * length + w, w])
		if minf(length, width) > RUNE_BAND * 2.5 and _runes(st, line, height, rng) > 0:
			mat.set_shader_parameter("inner_line", RUNE_BAND + 0.02)
	_finish(root, st, mat)
	return root


## The boss's big zones ("wedge", "field", CombatRules.in_mark): a grid of
## floor-hugging cells over the arena, kept where the mark covers them and
## there is floor (cells across a ledge are left out, a cell over the floor's
## edge is cut along it, `_to_edge`). The shader trims them
## to the wedge and round each cut-out (cover shadows, the tee). Runes lie
## strewn over it, or arrows where it pushes; a gold gather ring is drawn as
## its own gold patch.
static func make_area(m: Dictionary, color: Color, space: PhysicsDirectSpaceState3D = null) -> Node3D:
	var center: Vector3 = m.center
	var radius := float(m.radius)
	var root := Node3D.new()
	root.name = "Zone"
	root.position = center
	var n := ceili(radius / AREA_CELL)
	var ys := {}
	for i in range(-n, n + 2):
		for k in range(-n, n + 2):
			var p := Vector2(i - 0.5, k - 0.5) * AREA_CELL
			if p.length() <= radius + AREA_CELL * 1.5:
				ys[Vector2i(i, k)] = (_floor_wide(space, center.x + p.x, center.z + p.y, center.y) - center.y) if space else 0.0
	# A cell is drawn when it or a neighbour has its middle or a corner in the
	# mark, so none is missing along an edge that only clips it.
	var hit := {}
	for i in range(-n, n + 1):
		for k in range(-n, n + 1):
			var mid := center + Vector3(i, 0, k) * AREA_CELL
			for o: Vector2 in [Vector2.ZERO, Vector2(-0.5, -0.5), Vector2(0.5, -0.5), Vector2(0.5, 0.5), Vector2(-0.5, 0.5)]:
				if CombatRules.in_mark(m, mid + Vector3(o.x, 0, o.y) * AREA_CELL):
					hit[Vector2i(i, k)] = true
					break
	var draw := {}
	for c: Vector2i in hit:
		for dx in range(-1, 2):
			for dz in range(-1, 2):
				draw[c + Vector2i(dx, dz)] = true
	var st := _begin()
	var cells := 0
	var cuts_at := {}
	for c: Vector2i in draw:
		var q: Array[Vector3] = []
		var lo := INF
		var hi := -INF
		for o in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(1, 1), Vector2i(0, 1)]:
			var y: float = ys.get(c + o, NAN)
			if not is_nan(y):
				lo = minf(lo, y)
				hi = maxf(hi, y)
			q.append(Vector3((c.x + o.x - 0.5) * AREA_CELL, y + LIFT, (c.y + o.y - 0.5) * AREA_CELL))
		if hi == -INF or hi - lo > 0.2:
			continue
		if q.any(func(v: Vector3) -> bool: return is_nan(v.y)):
			if space == null:
				continue
			q = _to_edge(q, c, center, space, cuts_at)
		for k in range(1, q.size() - 1):
			for v in [q[0], q[k + 1], q[k]]:
				_ground(st, v, 1.0)
		if hit.has(c):
			cells += 1
	# The floor under a glyph, from the cells' own corners: no more rays.
	var height := func(x: float, z: float) -> float:
		var f := Vector2(x, z) / AREA_CELL + Vector2(0.5, 0.5)
		var c := Vector2i(floori(f.x), floori(f.y))
		var t := f - Vector2(c)
		var top := lerpf(ys.get(c, NAN), ys.get(c + Vector2i(1, 0), NAN), t.x)
		return lerpf(top, lerpf(ys.get(c + Vector2i(0, 1), NAN), ys.get(c + Vector2i(1, 1), NAN), t.x), t.y)
	var rng := _rng(center)
	var steps := ceili(radius / AREA_STEP)
	for i in range(-steps, steps + 1):
		for k in range(-steps, steps + 1):
			# Every other row half a step along, each a little out of place.
			var p := Vector2(i + (0.5 if k % 2 else 0.0), k) * AREA_STEP
			p += Vector2(rng.randf_range(-0.24, 0.24), rng.randf_range(-0.24, 0.24))
			var turn := rng.randf_range(-0.5, 0.5)
			var g := rng.randi() % RUNES
			var size := rng.randf_range(0.34, 0.48)
			var way := _push_way(m, center, p)
			var clear := true
			for o: Vector2 in [Vector2.ZERO, Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
				var c := p + o * size * 0.75
				clear = clear and CombatRules.in_mark(m, center + Vector3(c.x, 0, c.y))
			if not clear:
				continue
			if way == Vector2.ZERO:
				_stamp(st, g, p, Vector2.UP.rotated(turn), size, rng.randf(), height)
			else:
				_stamp(st, DOUBLE_ARROW, p, way.rotated(turn * 0.15), size * 1.2, p.dot(way) * 0.12, height)
	var mat := material(color)
	mat.set_shader_parameter("area", true)
	mat.set_shader_parameter("line_width", 0.035)
	if String(m.kind) == "wedge":
		var dir := Vector2(m.dir.x, m.dir.z).normalized()
		mat.set_shader_parameter("wedge", Vector4(dir.x, dir.y, deg_to_rad(float(m.half)), radius))
	var cuts := PackedVector4Array()
	var halves := PackedFloat32Array()
	for c in m.get("cut", []):
		if cuts.size() == 16:
			push_warning("attack zone: more than 16 cut-outs, the rest are not drawn")
			break
		if String(c.kind) == "strip":
			cuts.append(Vector4(c.a.x - center.x, c.a.z - center.z, c.b.x - center.x, c.b.z - center.z))
			halves.append(float(c.width) / 2)
		else:
			cuts.append(Vector4(c.center.x - center.x, c.center.z - center.z, 1.0 if String(c.get("color", "")) == "gold" else 0.0, 0))
			halves.append(-float(c.radius))
	mat.set_shader_parameter("cut_count", cuts.size())
	cuts.resize(16)
	halves.resize(16)
	mat.set_shader_parameter("cuts", cuts)
	mat.set_shader_parameter("cut_half", halves)
	_finish(root, st, mat)
	for c in m.get("cut", []):
		if String(c.get("color", "")) == "gold":
			var ring := make_zone(c.center, float(c.radius), CombatPlay.zone_color("gold"), false, [], space, true)
			ring.name = "GatherRing"
			ring.position = (c.center as Vector3) - center
			root.add_child(ring)
	root.set_meta("cells", cells)
	return root


## A cell of a boss's zone some of whose corners have no floor under them (y
## NAN): its outline up to the floor's edge, found along each side by halving.
## `known`: the edges found so far, shared with the cell next door.
static func _to_edge(q: Array[Vector3], c: Vector2i, center: Vector3, space: PhysicsDirectSpaceState3D, known: Dictionary) -> Array[Vector3]:
	const OF: Array[Vector2i] = [Vector2i(0, 0), Vector2i(1, 0), Vector2i(1, 1), Vector2i(0, 1)]
	var out: Array[Vector3] = []
	for i in 4:
		var j := (i + 1) % 4
		if not is_nan(q[i].y):
			out.append(q[i])
		if is_nan(q[i].y) == is_nan(q[j].y):
			continue
		var on := q[i] if is_nan(q[j].y) else q[j]
		var off := q[j] if is_nan(q[j].y) else q[i]
		var key := [mini(c.x + OF[i].x, c.x + OF[j].x), mini(c.y + OF[i].y, c.y + OF[j].y), OF[i].x != OF[j].x]
		if not known.has(key):
			var way := Vector3(off.x - on.x, 0, off.z - on.z)
			var last := on
			var a := 0.0
			var b := 1.0
			for step in 5:
				var mid := (a + b) / 2.0
				var p := on + way * mid
				var y := _floor_wide(space, center.x + p.x, center.z + p.z, center.y)
				if is_nan(y) or absf(y - center.y + LIFT - on.y) > 0.2:
					b = mid
				else:
					a = mid
					last = Vector3(p.x, y - center.y + LIFT, p.z)
			known[key] = last
		out.append(known[key])
	return out


## The way a boss's zone shoves a ball at `p` (from its middle); zero for one
## that only wounds.
static func _push_way(m: Dictionary, center: Vector3, p: Vector2) -> Vector2:
	if m.has("push_dir"):
		return Vector2(m.push_dir.x, m.push_dir.z).normalized()
	if m.has("push_from"):
		return (p + Vector2(center.x - m.push_from.x, center.z - m.push_from.z)).normalized()
	if m.has("eye"):   # the eagle's ring wind
		var r := p + Vector2(center.x - m.eye.x, center.z - m.eye.z)
		return Vector2(-r.y, r.x).normalized() * float(m.turn)
	return Vector2.ZERO


## The floor under (x, z) within 1.5 m of `near_y` (boss arenas have steps
## and slopes), NAN when there is none.
static func _floor_wide(space: PhysicsDirectSpaceState3D, x: float, z: float, near_y: float) -> float:
	var q := PhysicsRayQueryParameters3D.create(Vector3(x, near_y + 1.5, z), Vector3(x, near_y - 1.5, z), HoleBuilder.FLOOR_LAYER)
	var hit := space.intersect_ray(q)
	return NAN if hit.is_empty() else float(hit.position.y)
