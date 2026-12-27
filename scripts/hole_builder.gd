class_name HoleBuilder
extends RefCounted
## Builds a playable hole from HoleData: the tile floors, rails on every walled
## edge, the cup, the tee, and placed objects. Collision is the same for every
## theme; the theme only supplies materials, decor and the environment.
##
## All tile floors go into one CSGCombiner3D, so the hole gets a single merged
## collision mesh (no seams for the ball to catch on between tiles) and the cup
## is a real hole cut through it.

const BALL_RADIUS := 0.02135   # regulation golf ball
## Cup (and pipe mouth) radius. 144 mm across, about 3.4 ball widths, as
## measured in Casey's Walkabout recordings (2026-12-07); a regulation cup is
## 108 mm (0.054), about 2.5 ball widths. Capture stays plain physics, so the
## bigger opening is what makes holing out more forgiving.
const CUP_RADIUS := 0.072
const CUP_DEPTH := 0.10
## How far down a pipe mouth's darkness sits. The ball falls freely past it
## and is only hidden once it is wholly below (Casey, 2026-12-09: it should
## visibly fall all the way in, not vanish at the rim).
const PIPE_DARK_DEPTH := 0.12
const BASE_THICKNESS := 0.35   # stone under the lowest tiles
const WALL_HEIGHT := 0.15      # low stone rail, about 15 cm as in the style guide
const WALL_THICKNESS := 0.2
const BANK_LEG := 0.75         # how far the corner bank block cuts in along each wall
const MAX_TORCH_LIGHTS := 3    # Quest 2 budget: at most 2 to 3 real-time lights
## Extra physics layer (bit value) only the walkable tile floor is on, besides
## layer 1. Lets VR raycast for "the floor" and ignore rails, blocks and the
## ball: the auto-length putter and the player's floor-follow use it.
const FLOOR_LAYER := 4         # layer 3


## The floor under (x, z), looking down from `from_y`. If the first floor hit
## is above `near_y` (a bridge deck overhead), it looks again from under that
## deck and takes the floor below when there is one, so walking or putting
## under a bridge does not jump up onto it. NAN when there is no floor.
## `mask` adds other floors (the VR player also walks on ChapterStage walkways).
static func floor_below(space: PhysicsDirectSpaceState3D, x: float, z: float, from_y: float, near_y: float, mask := FLOOR_LAYER) -> float:
	var q := PhysicsRayQueryParameters3D.create(Vector3(x, from_y, z), Vector3(x, from_y - 4.0, z), mask)
	var hit := space.intersect_ray(q)
	if hit.is_empty():
		return NAN
	var y: float = hit.position.y
	if y > near_y + 0.05:
		var under: float = y - Sculpt.DECK_THICKNESS - 0.02
		var q2 := PhysicsRayQueryParameters3D.create(Vector3(x, under, z), Vector3(x, under - 4.0, z), mask)
		var hit2 := space.intersect_ray(q2)
		if not hit2.is_empty() and hit2.position.y >= near_y - 0.6 and not _ground_under_hole(hit, hit2):
			return hit2.position.y
	return y


## Is `lower` scenery ground (walk layer only) under the hole floor `upper`?
## Then the walker steps up onto the hole instead of walking into its stone
## base (Casey, 2026-12-19: with no walkway, the course's grass runs on under
## a raised tee).
static func _ground_under_hole(upper: Dictionary, lower: Dictionary) -> bool:
	var a := upper.get("collider") as CollisionObject3D
	var b := lower.get("collider") as CollisionObject3D
	return a != null and b != null and (a.collision_layer & FLOOR_LAYER) != 0 and (b.collision_layer & FLOOR_LAYER) == 0


## The floor height an object stands on: its params.base when it was placed
## on small floor or a bridge, else its tile level.
static func object_base(o: Dictionary) -> float:
	var params: Dictionary = o.get("params", {})
	if params.has("base"):
		return float(params.base)
	return o.y * TileCatalog.STEP


## Make a built hole a model to look at: no collision, no torch lights.
static func look_only(root: Node) -> void:
	for n in root.find_children("*", "CollisionObject3D", true, false):
		(n as CollisionObject3D).collision_layer = 0
		(n as CollisionObject3D).collision_mask = 0
	for n in root.find_children("*", "CSGCombiner3D", true, false):
		(n as CSGCombiner3D).use_collision = false
	# Torch lights blow out at tabletop scale (and cost Quest lights).
	for n in root.find_children("*", "OmniLight3D", true, false):
		n.queue_free()


## opts (all optional), for the workshop's quick model:
##   preview: true = visual only. Floors are plain meshes instead of one CSG
##     union (the union is most of the build time), and cups are not cut.
##   cells: {Vector2i: true} = build only what lies in these tile cells (the
##     workshop rebuilds just the 2 m pieces an edit touched).
##   layout, sculpt, bottom: a HoleLayout, Sculpt.all() and the base depth
##     to reuse between pieces.
static func build(data: HoleData, parent: Node3D, theme: HoleTheme = null, opts := {}) -> Dictionary:
	if theme == null:
		theme = HoleTheme.get_theme(data.theme)
	if theme.tile_kit:
		TileKit.use(theme)
	var layout: HoleLayout = opts.get("layout", null)
	if layout == null:
		layout = HoleLayout.new(data)
	var preview: bool = opts.get("preview", false)
	var only: Dictionary = opts.get("cells", {})
	var inc := func(c: Vector2i) -> bool: return only.is_empty() or only.has(c)
	var cell_of := func(p: Vector2) -> Vector2i: return Vector2i(roundi(p.x / TileCatalog.CELL), roundi(p.y / TileCatalog.CELL))
	var root := Node3D.new()
	root.name = "Hole"
	parent.add_child(root)

	var wall_phys := BallPhysics.wall_material()
	var floor_phys := BallPhysics.floor_material()

	# --- Floors ----------------------------------------------------------
	# Visible floor: one slab mesh per cell (felt on top, stone on the sides
	# and below) and one per sculpted region, merged with the other static
	# meshes. Collision: the CSG union of the same pieces and the cup cuts,
	# baked to one trimesh (_bake_faces), so seams and the cup edge are what
	# the live CSG floor had. (2026-12-02: the live union cost 20-45 ms on the
	# first frame of every hole; see HANDOVER Performance.)
	var floor_node: Node3D
	if preview:
		floor_node = Node3D.new()
	else:
		var body := StaticBody3D.new()
		body.collision_layer = 1 | FLOOR_LAYER
		floor_node = body
	floor_node.name = "Floor"
	root.add_child(floor_node)
	var bottom: float = opts.get("bottom", data.min_floor_y() - BASE_THICKNESS)
	var sculpt_layers: Array[Sculpt] = []
	if not data.sculpt.is_empty():
		sculpt_layers.assign(opts.get("sculpt", Sculpt.all(data)))
	# A run bakes the next hole's floor on its thread (bake_floor): use that.
	var baked: Dictionary = {} if preview or not only.is_empty() or opts.has("bottom") else data.get_meta(FLOOR_META, {})
	if not baked.is_empty() and (baked.get("key", 0) != floor_key(data) or baked.has("csg")):
		baked = {}   # changed since (an edit), or not released yet
	var pieces: Array[Mesh] = []
	if baked.is_empty():
		pieces = _floor_meshes(data, bottom, sculpt_layers, felt_material(theme), theme.base_material(), only, layout)
	else:
		# Made without materials: felt on top, stone on the sides and below.
		pieces.assign(baked.meshes)
		for m in pieces:
			m.surface_set_material(0, felt_material(theme))
			if m.get_surface_count() > 1:
				m.surface_set_material(1, theme.base_material())
	if theme.tile_kit:   # bridge decks have no foundation stones to show between
		for m in pieces:
			if m.resource_name == "Deck" and m.get_surface_count() > 1:
				m.surface_set_material(1, theme.material("stone_light", 1))
	var piece_nodes: Array[MeshInstance3D] = []
	for m in pieces:
		var mi := MeshInstance3D.new()
		mi.name = m.resource_name
		mi.mesh = m
		floor_node.add_child(mi)
		piece_nodes.append(mi)
	for tile in data.tiles:
		var def := TileCatalog.get_def(tile.t)
		if def.is_empty():
			continue
		for c in def.cells:
			var wc := HoleLayout.world_cell(tile, c)
			if not inc.call(Vector2i(wc.x, wc.z)):
				continue
			if def.get("mesh", 1) > 1:
				root.add_child(_felt_overlay(tile, wc, def.mesh, theme))
			else:
				var corners := _cell_corners(wc)
				var heights: Array[float] = []
				for p in corners:
					heights.append(HoleLayout.floor_height(tile, p))
				var slope := _slope_overlay(corners, heights, theme)
				if slope:
					root.add_child(slope)

	# Small sculpted floor squares (workshop): their meshes are floor pieces
	# above, so tiles and squares make one seamless floor; here the dressing.
	for sculpt in sculpt_layers:
		var shape := sculpt.felt_overlay(theme.palette.felt, layout.cup_objects(), only)
		if shape:
			root.add_child(shape)
		# Visual dressing: stone trim on open edges, posts under bridges.
		var trim := sculpt.trim_mesh(theme.rail_material(2), only, layout)
		if trim:
			root.add_child(trim)
		if theme.tile_kit and sculpt.layer == 0:
			var stones := TileKit.edge_base(sculpt.open_edges(only, layout), bottom)
			if stones:
				root.add_child(stones)
		var posts_under := sculpt.support_mesh(layout, bottom, theme.material("stone_dark"), only)
		if posts_under:
			root.add_child(posts_under)

	# --- Cups --------------------------------------------------------------
	var sensor: Area3D = null
	var sensors: Array[Area3D] = []
	var cups: Array[Vector3] = []
	var flags: Array[Node3D] = []
	for cup_pos in _cup_spots(data, layout):
		if not inc.call(cell_of.call(Vector2(cup_pos.x, cup_pos.z))):
			continue
		cups.append(cup_pos)
		if preview:
			# No cut in the quick model: a dark disc for the hole.
			var disc := MeshInstance3D.new()
			var dm := CylinderMesh.new()
			dm.top_radius = CUP_RADIUS
			dm.bottom_radius = CUP_RADIUS
			dm.height = 0.004
			disc.mesh = dm
			disc.position = cup_pos + Vector3(0, 0.002, 0)
			disc.material_override = theme.material("stone_dark", 1)
			root.add_child(disc)
			_build_cup(root, cup_pos, theme, floor_phys, data.tee)
			continue
		var s := _build_cup(root, cup_pos, theme, floor_phys, data.tee)
		sensors.append(s)
		if data.clear == "boss":
			# A boss hole shows only the flag of the phase under way (Casey
			# 2026-12-21: the other phases' flags made the fight hard to
			# read): its flag stays its own node, merged in itself, so
			# CombatPlay can hide it.
			var fl := s.get_meta("flag") as Node3D
			fl.set_meta("no_merge", true)
			merge_static(fl)
			flags.append(fl)
		if sensor == null:
			sensor = s
	# Sealed holes (clear "sealed"): a rune seal lies over each cup until every
	# enemy is down (CombatPlay opens it). Its collider is flush with the floor.
	var seals: Array[Node3D] = []
	if (data.clear == "sealed" or data.clear == "boss") and not preview:
		for cup_pos in cups:
			seals.append(_build_seal(root, cup_pos, theme, floor_phys, PrankFight.is_prank(data)))
	# Hidden pipe mouths: holes cut like the cup's, with no bottom.
	var pipes: Array[Dictionary] = []
	var cuts: Array[Vector3] = cups.duplicate()
	for pp in layout.pipes():
		if not inc.call(cell_of.call(Vector2(pp.mouth.x, pp.mouth.z))):
			continue
		pipes.append(pp)
		cuts.append(pp.mouth)
		_build_pipe_mouth(root, pp.mouth, theme, preview)
	if not preview:
		# The holes in the visible floor: only the pieces round a cup go
		# through a small CSG cut (visual only, no collision).
		if not cuts.is_empty():
			var cut_comb := CSGCombiner3D.new()
			cut_comb.name = "CupCut"
			floor_node.add_child(cut_comb)
			for mi in piece_nodes:
				if _near_cup(mi.mesh, cuts):
					var piece := CSGMesh3D.new()
					piece.name = "Slab"
					piece.mesh = CpuMesh.from_mesh(mi.mesh)
					cut_comb.add_child(piece)
					floor_node.remove_child(mi)
					mi.free()
			for cup_pos in cuts:
				cut_comb.add_child(_cup_cutter(cup_pos, theme.material("stone_dark", 1)))
		var shape := ConcavePolygonShape3D.new()
		shape.set_faces(baked.faces if not baked.is_empty() else _bake_faces(pieces, _cut_spots(data, layout) if only.is_empty() else cuts))
		var cs := CollisionShape3D.new()
		cs.name = "FloorShape"
		cs.shape = shape
		floor_node.add_child(cs)

	# --- Rails, banks, posts ---------------------------------------------------
	var walls := StaticBody3D.new()
	walls.name = "Walls"
	walls.physics_material_override = wall_phys
	root.add_child(walls)
	var posts := {}
	var t := WALL_THICKNESS
	var banks := bank_cuts(data, layout)
	var railed := {}   # [cell, side] -> tile, for posts shared between two tiles (tile kit)
	if theme.tile_kit:
		for s in layout.sockets:
			var rt: Dictionary = data.tiles[s.tile]
			if s.wall and not TileCatalog.curve_side(TileCatalog.get_def(rt.t), TileCatalog.rotate_dir(s.d, -int(rt.r))):
				railed[[Vector2i(s.cell.x, s.cell.z), s.d]] = s.tile
	for s in layout.sockets:
		if not inc.call(Vector2i(s.cell.x, s.cell.z)):
			continue
		if theme.tile_kit and not s.wall and data.sculpt.is_empty() \
				and not layout.cells2.has(Vector2i(s.cell.x, s.cell.z) + TileCatalog.DIR_VEC[s.d]):
			_add_edge_base(root, data.tiles[s.tile], s, bottom)   # an open drop
		elif theme.tile_kit and not s.wall and data.sculpt.is_empty():
			_add_step_face(root, data, layout, s)
		if not s.wall:
			# Partly joined to small floor squares: rail only where they are missing.
			for seg in HoleLayout.side_rails(s):
				_add_wall(walls, data.tiles[s.tile], seg[0], seg[1], theme)
			continue
		var tile: Dictionary = data.tiles[s.tile]
		var tdef := TileCatalog.get_def(tile.t)
		var beyond := layout.cells2.has(Vector2i(s.cell.x, s.cell.z) + TileCatalog.DIR_VEC[s.d])
		# A curved tile's outer sides behind its arc: no straight rail unless
		# floor carries on beyond (then the rail keeps it off the cut corner).
		if TileCatalog.curve_side(tdef, TileCatalog.rotate_dir(s.d, -int(tile.r))) and not beyond:
			continue
		var center := Vector2(s.cell.x, s.cell.z) * TileCatalog.CELL
		var dv: Vector2i = TileCatalog.DIR_VEC[s.d]
		var n := Vector2(dv)
		var tan := Vector2(-n.y, n.x)
		var half := TileCatalog.CELL / 2
		var mid := center + n * (half - t / 2)
		var a := mid + tan * half
		var b := mid - tan * half
		var ends := [a - tan * (t / 2), b + tan * (t / 2)]
		# Behind a banked curved wall: no rail (nor its posts).
		if not beyond and rail_behind_bank(Vector2i(s.cell.x, s.cell.z), a, b, int(tile.get("y", 0)), banks):
			continue
		# A tile whose floor is cut off by a straight bank (corner, diagonal):
		# its rails stop where they meet the cut, none behind it.
		var cut := floor_cut(tdef)
		if not cut.is_empty() and not beyond:
			var origin := Vector2(tile.x, tile.z) * TileCatalog.CELL
			var ca: Vector2 = origin + TileCatalog.rotate_point(cut.a, tile.r)
			var cb: Vector2 = origin + TileCatalog.rotate_point(cut.b, tile.r)
			var keep: Vector2 = origin + TileCatalog.rotate_point(cut.keep, tile.r)
			var cn := (cb - ca).orthogonal().normalized()
			if cn.dot(keep - ca) < 0.0:
				cn = -cn
			var fa := cn.dot(a - ca)
			var fb := cn.dot(b - ca)
			if fa <= 0.001 and fb <= 0.001:
				continue
			if fa < 0.0:
				a = a.lerp(b, fa / (fa - fb))
				ends = [ends[1]]
			elif fb < 0.0:
				b = b.lerp(a, fb / (fb - fa))
				ends = [ends[0]]
		_add_wall(walls, tile, a, b, theme)
		if theme.tile_kit and not beyond:
			root.add_child(TileKit.base(_floor_point(tile, a + n * (t / 2)), _floor_point(tile, b + n * (t / 2)), Vector3(n.x, 0, n.y), bottom))
		for p in ends:
			if theme.tile_kit:
				# Two tiles' rails in one line share a post on the join (the
				# grey-box puts one on either side of it).
				var out_dir: Vector2 = (p - (a + b) / 2).normalized()
				var next: Variant = railed.get([Vector2i(s.cell.x, s.cell.z) + Vector2i(out_dir.round()), s.d])
				var join: Vector2 = p + out_dir * (t / 2)
				if next != null and absf(HoleLayout.floor_height(data.tiles[next], join) - HoleLayout.floor_height(tile, join)) < 0.02:
					p = join
			var key := Vector2i(roundi(p.x * 100), roundi(p.y * 100))
			if not posts.has(key):
				posts[key] = true
				_add_post(root, p, HoleLayout.floor_height(tile, p), theme, tan)
	for tile in data.tiles:
		var bank: String = TileCatalog.get_def(tile.t).get("bank", "")
		if bank.is_empty() or not inc.call(Vector2i(tile.x, tile.z)):
			continue
		# Local corner, e.g. "nw" = (-1, -1); the bank runs across it at 45 degrees.
		var sx := -1.0 if bank.contains("w") else 1.0
		var sz := -1.0 if bank.contains("n") else 1.0
		var half := TileCatalog.CELL / 2
		var la := Vector2(sx * (half - BANK_LEG - t / 2), sz * (half - t))
		var lb := Vector2(sx * (half - t), sz * (half - BANK_LEG - t / 2))
		var origin := Vector2(tile.x, tile.z) * TileCatalog.CELL
		_add_wall(walls, tile, origin + TileCatalog.rotate_point(la, tile.r), origin + TileCatalog.rotate_point(lb, tile.r), theme, 1)

	# Rails inside tiles (def `walls`), with a post at each end that stands
	# clear of the tile's edge, just inside it: the ball hits what you see.
	for tile in data.tiles:
		var tw: Array = TileCatalog.get_def(tile.t).get("walls", [])
		if tw.is_empty() or not inc.call(Vector2i(tile.x, tile.z)):
			continue
		var origin := Vector2(tile.x, tile.z) * TileCatalog.CELL
		for w in tw:
			_add_wall(walls, tile, origin + TileCatalog.rotate_point(w[0], tile.r), origin + TileCatalog.rotate_point(w[1], tile.r), theme, 1)
			for e in wall_posts(w):
				var pp := origin + TileCatalog.rotate_point(e, tile.r)
				var along := (origin + TileCatalog.rotate_point(w[1] if e == w[0] else w[0], tile.r) - pp).normalized()
				pp += along * t / 2
				_add_post(root, pp, HoleLayout.floor_height(tile, pp), theme, along)

	for sculpt in sculpt_layers:
		for r in (sculpt.rails(layout) if only.is_empty() else sculpt.rails_in(layout, only)):
			_add_thin_rail(walls, r.a, r.b, r.inward, theme)

	for tile in data.tiles:
		var curve: String = TileCatalog.get_def(tile.t).get("curve", "")
		if not curve.is_empty() and inc.call(Vector2i(tile.x, tile.z)):
			_add_curved_rail(walls, tile, curve, theme, bottom)

	# --- Spike pits (spikes down in the hole, a red warning rim) -------------
	# `traps`: the floor openings that cost a heart to fall into (GolfBall.traps).
	var traps: Array[Dictionary] = []
	for tile in data.tiles:
		var pdef := TileCatalog.get_def(tile.t)
		if pdef.get("spikes", false) and inc.call(Vector2i(tile.x, tile.z)):
			for hr in pdef.get("holes", []):
				_add_pit_dressing(root, tile, hr, theme)
				var pit: Rect2 = hr
				var mid := pit.get_center()
				var turn := deg_to_rad(tile.r)
				traps.append({"pos": HoleData.cell_center(tile.x, tile.y, tile.z) + Vector3(mid.x, 0, mid.y).rotated(Vector3.UP, turn),
						"turn": turn, "half": Vector3(pit.size.x, 0, pit.size.y) / 2})

	# --- Tee -------------------------------------------------------------
	for tile in data.tiles:
		if TileCatalog.get_def(tile.t).get("feature", "") == "tee" and inc.call(Vector2i(tile.x, tile.z)):
			if theme.tile_kit:
				root.add_child(TileKit.tee(HoleData.cell_center(tile.x, tile.y, tile.z)))
				continue
			var plate := MeshInstance3D.new()
			plate.name = "TeePlate"
			var pm := CylinderMesh.new()
			pm.top_radius = 0.13
			pm.bottom_radius = 0.13
			pm.height = 0.004
			plate.mesh = pm
			plate.position = HoleData.cell_center(tile.x, tile.y, tile.z) + Vector3(0, 0.0005, 0)
			plate.material_override = theme.material("gold")
			root.add_child(plate)

	# --- Pipe exits ---------------------------------------------------------
	for pp in layout.pipes():
		if inc.call(cell_of.call(Vector2(pp.exit.x, pp.exit.z))):
			_build_pipe_exit(walls, root, pp, theme)

	# --- Objects -----------------------------------------------------------
	var lights := 0
	var enemies := {}   # object index -> Cutout
	var pickups := {}   # object index -> Pickup
	var presents := {}  # object index -> Present
	var doors := {}     # object index -> Door
	# The Longest Night's boss (PrankFight): the heap, and the floor over each pit.
	var is_prank := PrankFight.is_prank(data)
	var prank := {"pile": null, "lids": {}}
	var boss: MoundKing = null
	var eagle: WindEagle = null
	var forge: ForgeMaster = null
	var wind := WindField.from_hole(data)   # the hole's wind lanes (`wind` objects), or null
	var covers := BossFight.cover_stands(data)   # {object index: {width, way}}
	var held: Array = []      # gates shut until the boss falls (MovingPart.is_held)
	var beacons: Array = []   # Beacon
	for oi in data.objects.size():
		var o: Dictionary = data.objects[oi]
		var params: Dictionary = o.get("params", {})
		var off: Array = params.get("offset", [0, 0])
		var local := Vector2(float(off[0]), float(off[1])) if off.size() >= 2 else Vector2.ZERO
		var xz := Vector2(o.x, o.z) * TileCatalog.CELL + TileCatalog.rotate_point(local, o.r)
		if not inc.call(cell_of.call(xz)):
			continue
		var base_y: float = object_base(o)
		match o.type:
			"block", "low_wall":
				# low_wall: a low stone wall across the lane, only cleared by a jump.
				var sz: Array = params.get("size", [0.4, 0.12, 0.3] if o.type == "block" else [1.6, 0.08, 0.15])
				var size := Vector3(float(sz[0]), float(sz[1]), float(sz[2]))
				var xf := Transform3D(Basis(Vector3.UP, deg_to_rad(o.r)), Vector3(xz.x, base_y + size.y / 2, xz.y))
				_add_box(walls, size, xf, theme.material("stone_dark"), TileKit.block(size, xf.translated_local(Vector3(0, -size.y / 2, 0))) if theme.tile_kit else null)
				var rune := MeshInstance3D.new()
				var rm := BoxMesh.new()
				rm.size = Vector3(size.x * 0.6, 0.004, 0.025)
				rune.mesh = rm
				rune.transform = xf.translated_local(Vector3(0, size.y / 2 + 0.002, 0))
				rune.material_override = theme.material("accent")
				walls.add_child(rune)
			"kicker":
				# Jump ramp: a wedge climbing towards local -Z (north at r = 0),
				# with a sheer back so the ball leaves it in the air.
				var ks: Array = params.get("size", [0.8, 0.15, 0.45])   # width, height, run
				# Its own body: on the rails' body it bounced balls back like a
				# wall. No bounce and no friction: the felt drag is applied by
				# ball.gd, and contact friction at the foot of the wedge took a
				# third of the ball's speed.
				var kb := StaticBody3D.new()
				kb.name = "Kicker"
				var kphys := PhysicsMaterial.new()
				kphys.friction = 0.0
				kphys.bounce = 0.0
				kb.physics_material_override = kphys
				root.add_child(kb)
				_add_kicker(kb, Vector3(xz.x, base_y, xz.y), o.r, float(ks[0]), float(ks[1]), float(ks[2]), theme)
				# The sheer back and the sides are rail (70% bounce): on the
				# kicker's own zero-bounce body a ball hitting the back stuck
				# to it (Casey, 2026-12-01).
				_add_kicker_skins(walls, Vector3(xz.x, base_y, xz.y), o.r, float(ks[0]), float(ks[1]), float(ks[2]))
			"rock":
				# A low lumpy boulder. Collision is a short cylinder so the ball
				# bounces off it sideways rather than riding up a sphere.
				# params.height: a tall standing stone instead (boss field, 2026-12-18).
				_add_rock(walls, Vector3(xz.x, base_y, xz.y), float(params.get("radius", 0.18)), o.r, theme, float(params.get("height", 0.0)), covers.get(oi, {}))
			"pillar":
				# Round post to bounce off or roll round.
				_add_pillar(walls, Vector3(xz.x, base_y, xz.y), float(params.get("radius", 0.15)), float(params.get("height", WALL_HEIGHT + 0.05)), theme)
			"rail":
				# A freestanding rail inside a room, from params.a to params.b
				# (metres from the cell centre, not rotated).
				var pa: Array = params.get("a", [-0.5, 0.0])
				var pb: Array = params.get("b", [0.5, 0.0])
				var cc := xz   # cell centre plus any offset (small tiles put rails between cells)
				var ra := cc + Vector2(float(pa[0]), float(pa[1]))
				var rb := cc + Vector2(float(pb[0]), float(pb[1]))
				var flat_tile := {"t": "plaza", "x": o.x, "y": o.y, "z": o.z, "r": 0}
				# Thin rails (small tiles) go at their `base` height with no posts.
				var thick := float(params.get("thickness", WALL_THICKNESS))
				_add_wall(walls, flat_tile, ra, rb, theme, 0, thick, base_y - o.y * TileCatalog.STEP)
				if thick >= WALL_THICKNESS:
					var run := rb - ra
					var inset := run.normalized() * minf(WALL_THICKNESS, run.length()) / 2
					for end: Vector2 in [ra + inset, rb - inset]:
						_add_post(root, end, base_y, theme, run)
			"curve_wall":
				# A freely drawn curved wall (CurveWall): one smooth trimesh
				# on the rails' body, following the floor.
				CurveWall.build(walls, o, layout, sculpt_layers, theme)
			"gate", "sliding_wall", "piston", "hammer":
				# Moving parts: their own animated bodies (MovingPart).
				var mxf := Transform3D(Basis(Vector3.UP, deg_to_rad(o.r)), Vector3(xz.x, base_y, xz.y))
				var part := MovingPart.create(o.type, params, mxf, theme)
				root.add_child(part)
				if part.is_held():
					held.append(part)
				if o.type == "piston":
					# The housing the ram slides out of, fixed behind it.
					var hs := MovingPart.piston_housing_size(part.params)
					var ram_z := float((part.params.size as Array)[2])
					var hxf := mxf.translated_local(Vector3(0, hs.y / 2, ram_z / 2 + hs.z / 2))
					_add_box(walls, hs, hxf, theme.material("stone_dark", 1), TileKit.block(hs, hxf.translated_local(Vector3(0, -hs.y / 2, 0)), true) if theme.tile_kit else null)
					# A brass band round the mouth so the housing reads apart from the rails.
					var band := MeshInstance3D.new()
					var bm := BoxMesh.new()
					bm.size = Vector3(hs.x + 0.01, hs.y + 0.01, 0.03)
					band.mesh = bm
					band.transform = hxf.translated_local(Vector3(0, 0, -hs.z / 2 + 0.015))
					band.material_override = theme.material("gold")
					walls.add_child(band)
				elif o.type == "hammer":
					# The frame it hangs in: two posts beside the lane (solid) and
					# a beam over it, high above any ball.
					var feet: Array[float] = []
					for q in ForgeProps.post_places(part.params):
						var foot := mxf * Vector3(q.x, 0, q.y)
						var under := layout.floor_at(Vector2(foot.x, foot.z))
						feet.append(BASE_THICKNESS if is_nan(under) else base_y - under)
						var post := CollisionShape3D.new()
						var post_box := BoxShape3D.new()
						post_box.size = Vector3(ForgeProps.POST.x, 1.0, ForgeProps.POST.z)
						post.shape = post_box
						post.transform = mxf.translated_local(Vector3(q.x, 0.5 - feet[-1], q.y))
						walls.add_child(post)
					walls.add_child(ForgeProps.gantry(part.params, mxf, feet, theme))
				elif o.type == "gate" and not part.is_held():   # a held gate stands in the course's doorway
					# Stone posts at each side of the portcullis.
					var gw := float(part.params.get("width", 1.6))
					for sx in [-1.0, 1.0]:
						var ps := Vector3(0.1, MovingPart.GATE_HEIGHT + float(part.params.get("lift", 0.35)) + 0.05, 0.12)
						var pxf := mxf.translated_local(Vector3(sx * (gw / 2 + 0.05), ps.y / 2, 0))
						_add_box(walls, ps, pxf, theme.material("stone_light"), TileKit.block(ps, pxf.translated_local(Vector3(0, -ps.y / 2, 0)), true) if theme.tile_kit else null)
			"cup":
				pass   # built with the cups above
			"tee_spot":
				# A free tee (no tile): the tee tile's plate, where it stands.
				if theme.tile_kit:
					root.add_child(TileKit.tee(Vector3(xz.x, base_y, xz.y)))
					continue
				var tplate := MeshInstance3D.new()
				tplate.name = "TeePlate"
				var tpm := CylinderMesh.new()
				tpm.top_radius = 0.13
				tpm.bottom_radius = 0.13
				tpm.height = 0.004
				tplate.mesh = tpm
				tplate.position = Vector3(xz.x, base_y + 0.0005, xz.y)
				tplate.material_override = theme.material("gold")
				root.add_child(tplate)
			"floor_edge":
				pass   # a round floor edge: it cuts the small floor (Sculpt)
			"pipe":
				pass   # mouth built with the cups, exit hood below
			"boss":
				# The Mound-King on his throne (MoundKing), facing the field; or
				# the Wind-Eagle on his gate (WindEagle; params.gate false
				# when the hole's scenery has the gate).
				var bp: Dictionary = o.get("params", {})
				if String(bp.get("kind", "")) == EagleFight.KIND:
					eagle = WindEagle.make(bool(bp.get("gate", true)))
					eagle.transform = Transform3D(Basis(Vector3.UP, deg_to_rad(o.r)), Vector3(xz.x, base_y, xz.y))
					eagle.set_meta("no_merge", true)
					root.add_child(eagle)
				elif String(bp.get("kind", "")) == ForgeFight.KIND:
					forge = ForgeMaster.make()
					forge.transform = Transform3D(Basis(Vector3.UP, deg_to_rad(o.r)), Vector3(xz.x, base_y, xz.y))
					forge.set_meta("no_merge", true)
					root.add_child(forge)
				else:
					var king := MoundKing.make()
					king.transform = Transform3D(Basis(Vector3.UP, deg_to_rad(o.r)), Vector3(xz.x, base_y, xz.y))
					king.set_meta("no_merge", true)
					root.add_child(king)
					boss = king
			"rune_step", "gather_ring":
				pass   # boss hole markers (BossFight)
			"prank_pile":
				# The heap of presents the Yule Lads sit on, the great tree
				# behind it and the strings of lights (PrankPile).
				var pxf := Transform3D(Basis(Vector3.UP, deg_to_rad(o.r)), Vector3(xz.x, base_y, xz.y))
				var poles: Array = []
				for q in params.get("strings", []):
					poles.append(Vector3(float(q[0]), 0.0, float(q[1])))   # in the pile's own frame: they turn with it
				var pile := PrankPile.make(float(params.get("tree", 0.0)), data.min_floor_y() - MoundPlan.SINK - base_y, poles)
				pile.transform = pxf
				root.add_child(pile)
				prank.pile = pile
			"prank_present":
				pass   # the box is made below, as for a wrapped enemy or lantern
			"beacon":
				# Lit when the boss hole's final cup is sunk (Beacon).
				var bc := Beacon.make(theme, bool(params.get("pole", true)), float(params.get("height", 2.75)))
				bc.position = Vector3(xz.x, base_y, xz.y)
				bc.set_meta("no_merge", true)
				root.add_child(bc)
				beacons.append(bc)
			"door_slammer":
				# A Yule Lad and the door he slams (Door): the object stands in
				# the doorway, he stands beside the open leaf.
				var door := Door.make(theme)
				door.transform = Transform3D(Basis(Vector3.UP, deg_to_rad(o.r)), Vector3(xz.x, base_y, xz.y))
				root.add_child(door)
				var lad := Cutout.make(oi, o.type)
				lad.transform = door.transform * Transform3D(Basis.IDENTITY, Vector3(Door.LAD_AT.x, 0, Door.LAD_AT.y))
				root.add_child(lad)
				door.lad = lad
				enemies[oi] = lad
				doors[oi] = door
			"present", "present_lad":
				# Presents: solid boxes; the Lad hides in the "present_lad" one.
				var pr := Present.make(oi, o.type == "present_lad")
				pr.transform = Transform3D(Basis(Vector3.UP, deg_to_rad(o.r)), Vector3(xz.x, base_y, xz.y))
				root.add_child(pr)
				presents[oi] = pr
			"lantern":
				# A lamp post beside the green and its ring on it: no collision.
				var lamp := Pickup.make(oi, o.type)
				lamp.post = float(params.get("post", lamp.post))
				lamp.transform = Transform3D(Basis(Vector3.UP, deg_to_rad(o.r)), Vector3(xz.x, base_y, xz.y))
				root.add_child(lamp)
				pickups[oi] = lamp
			"slime", "caster", "patroller", "shield_wall", "troll_bowler", "rune_stone", "snowman", "nutcracker", "bellows_dwarf", "summoner":
				# Cardboard cutout enemies: fixed where they stand, facing the
				# way they were turned (the picture faces local +Z).
				var c := Cutout.make(oi, o.type, String(theme.enemy_looks.get(o.type, "")))
				c.transform = Transform3D(Basis(Vector3.UP, deg_to_rad(o.r)), Vector3(xz.x, base_y, xz.y))
				root.add_child(c)
				enemies[oi] = c
				if o.type == "patroller":
					# A dark groove along its track (across its facing), so
					# players can see where it will slide.
					var travel := float(params.get("travel", CombatRules.PATROL_TRAVEL))
					var groove := MeshInstance3D.new()
					groove.name = "PatrolTrack"
					var gm := BoxMesh.new()
					gm.size = Vector3(travel + Cutout.body_width("patroller"), 0.003, 0.06)
					groove.mesh = gm
					groove.material_override = theme.material("stone_dark", 1)
					groove.transform = Transform3D(Basis(Vector3.UP, deg_to_rad(o.r)), Vector3(xz.x, base_y + 0.0015, xz.y))
					groove.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					groove.set_meta("no_merge", true)   # tests look it up by name
					root.add_child(groove)
			WindField.TYPE:
				# A wind lane: looks only here, the push is in GolfBall (WindField).
				for lane in wind.lanes:
					if int(lane.index) == oi:
						root.add_child(WindLane.make(lane, wind, layout, theme))
			WindField.BELT:
				# A conveyor belt: looks only, GolfBall carries the ball (WindField).
				for b in wind.belts:
					if int(b.index) == oi:
						root.add_child(BeltLane.make(b, wind, layout, theme, data.objects.filter(CurveWall.is_edge).map(CurveWall.outline)))
			"mead_horn", "brazier", "heal_spot":
				# Recovery items and heal spots: no collision, the ball rolls through.
				var pk := Pickup.make(oi, o.type)
				pk.position = Vector3(xz.x, base_y, xz.y)
				root.add_child(pk)
				pickups[oi] = pk
			"plank", "barrel", "crate", "anvil", "urn", "coffin", "candles", "skull", "bones", "skeleton", "crypt_niche", "bridge":
				_add_prop(o.type, walls, root, Vector3(xz.x, base_y, xz.y), o.r, params, theme, floor_phys, covers.get(oi, {}))
			"torch":
				var lit: bool = params.get("light", true) and lights < MAX_TORCH_LIGHTS
				if lit:
					lights += 1
				var torch := theme.make_torch(lit)
				torch.position = Vector3(xz.x, base_y, xz.y)
				root.add_child(torch)
			_:
				push_warning("Unknown object type '%s' skipped" % o.type)
		# A prank fight's presents: a box over the object, which is put away
		# until the box pops (CombatPlay). A pit's has a lid for the gap in
		# the floor under it.
		var holds := PrankFight.holds_of(o) if is_prank and not preview else ""
		if holds != "":
			var box_xf := Transform3D(Basis(Vector3.UP, deg_to_rad(o.r)), Vector3(xz.x, base_y, xz.y))
			var pp := PrankPresent.make_prank(PrankFight.PRESENT_BASE + oi, holds, maxi(1, int(params.get("wave", 1))))
			pp.transform = box_xf
			root.add_child(pp)
			presents[pp.item_id] = pp
			if holds == PrankFight.PIT:
				var lid := PrankPresent.make_pit_lid(felt_material(theme), floor_phys)
				lid.transform = box_xf
				root.add_child(lid)
				prank.lids[pp.item_id] = lid
				traps.append({"pos": box_xf.origin, "turn": deg_to_rad(o.r), "half": Vector3(PrankFight.PIT_SIZE, 0, PrankFight.PIT_SIZE) / 2})
				var shaft := PrankPresent.make_pit_shaft(0.7)
				shaft.transform = box_xf * shaft.transform   # it hangs below the floor
				root.add_child(shaft)
			if enemies.has(oi):
				(enemies[oi] as Cutout).set_dormant(true)
			if doors.has(oi):
				(doors[oi] as Door).set_dormant(true)
			if pickups.has(oi):
				(pickups[oi] as Pickup).visible = false
		elif preview and String(o.type) == PrankFight.PRESENT_TYPE:
			# The workshop shows the box itself (a wrapped enemy or lantern shows as what it is).
			var shown := PrankPresent.make_prank(PrankFight.PRESENT_BASE + oi, String(params.get("holds", PrankFight.EMPTY)), 1)
			shown.transform = Transform3D(Basis(Vector3.UP, deg_to_rad(o.r)), Vector3(xz.x, base_y, xz.y))
			shown.set_state(PrankPresent.State.LANDED)
			root.add_child(shown)
	if is_prank and not preview and not cups.is_empty():
		# The cup's own present, in the last wave.
		var cp := PrankPresent.make_prank(PrankFight.PRESENT_BASE + data.objects.size(), PrankFight.CUP, PrankFight.last_wave(data))
		cp.position = cups[0]
		root.add_child(cp)
		presents[cp.item_id] = cp

	# --- Fresh snow (HoleData.snow) -------------------------------------------
	# The field is what the ball reads and ploughs; the sheet draws it. Cups
	# and pipe mouths are kept clear. Not in the workshop's per-cell pieces.
	var snow: SnowField = null
	if only.is_empty():
		# A snowman lays snow during play, anywhere on the hole: the field
		# then covers every floor, even with no snow laid at the start.
		var lays_snow := data.objects.any(func(ob): return ob.get("type", "") in SNOW_MAKERS)
		snow = SnowField.from_hole(data, lays_snow, _floor_area(data, sculpt_layers) if lays_snow else Rect2())
		if snow:
			for cut_pos in cuts:
				snow.clear_disc(Vector2(cut_pos.x, cut_pos.z), CUP_RADIUS + 0.04)
			var sheet := SnowLayer.make(snow, data, layout, sculpt_layers, theme.palette.felt)
			if sheet:
				root.add_child(sheet)

	if not preview and opts.get("merge", true):
		merge_static(root)
	return {"snow": snow, "wind": wind, "eagle": eagle, "forge": forge, "root": root, "cup_sensor": sensor, "cup_sensors": sensors, "cups": cups, "pipes": pipes, "traps": traps, "layout": layout, "enemies": enemies, "pickups": pickups, "presents": presents, "doors": doors, "prank": prank, "seals": seals, "flags": flags, "boss": boss, "held_gates": held, "beacons": beacons}


## Draw calls (Quest 2 optimisation pass, 2026-12-02): every static, opaque
## mesh of a built hole (rails, posts, bank blocks, felt and slope overlays,
## pit dressing, torch stone, tee plate, cup and flag) is merged into one mesh
## per material and shadow setting, so a busy hole draws in a few dozen calls
## instead of about 150. Looks are unchanged: same materials, vertices moved
## into the hole's space (the felt overlays are already built there, which
## the slope-line shader relies on). Collision shapes stay where they are.
## A moving part's pieces are merged in its own space (they move as one).
## Left alone: anything that animates or is looked up later (cutouts,
## pickups, areas, the CSG floor, nodes with meta "no_merge"),
## hidden nodes, and transparent materials (they need sorting).
## What casts a shadow and what doesn't share the drawn mesh; the shadows of
## all of it come from one mesh more, "Shadow", that only lights see
## (2026-12-26, the forge's caverns on Quest: a hole drew 5 to 8 meshes and 4
## or 5 again in every shadow split).
## Returns how many mesh nodes were merged away.
static func merge_static(root: Node3D) -> int:
	var groups := {}   # "material id" or "material id:shadow" -> {mat, shadow, parts: [[mesh, surface, xf, of the flag, plain material]]}
	var taken: Array[MeshInstance3D] = []
	_collect_static(root, Transform3D.IDENTITY, groups, taken)
	if taken.size() < 2:
		return 0
	var keys := groups.keys()
	keys.sort()
	var off := GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# A mesh of its own for the shadows, unless one draw makes them already.
	var drawn := {}      # material id -> the groups of it that are drawn
	var casting := []    # the groups that cast
	for k in keys:
		var g: Dictionary = groups[k]
		if g.shadow != off:
			casting.append(k)
		if g.shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY:
			var id: int = g.mat.get_instance_id() if g.mat else 0
			if not drawn.has(id):
				drawn[id] = []
			drawn[id].append(k)
	if casting.size() > 1 or (casting.size() == 1 and drawn.values().any(func(l): return l.size() > 1)):
		var shade: Array = []
		for k in casting:
			if _casts_plainly(groups[k].mat):
				shade.append_array(groups[k].parts)
		if not shade.is_empty():
			var sh := _shadow_mesh(shade)
			sh.name = "Shadow"
			root.add_child(sh)
			for id in drawn:
				if (drawn[id] as Array).is_empty() or not _casts_plainly(groups[drawn[id][0]].mat):
					continue
				var all: Dictionary = groups[drawn[id][0]]
				all.shadow = off
				for k in (drawn[id] as Array).slice(1):
					(all.parts as Array).append_array(groups[k].parts)
					groups.erase(k)
			for k in casting:
				if groups.has(k) and groups[k].shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY and _casts_plainly(groups[k].mat):
					groups.erase(k)
	var n := 0
	for k in keys:
		if not groups.has(k):
			continue
		var g: Dictionary = groups[k]
		var mi := MeshInstance3D.new()
		mi.name = "Merged%d" % n
		n += 1
		mi.mesh = _merge_parts(g.parts)
		_note_flag(mi, g.parts)
		mi.material_override = g.mat
		mi.cast_shadow = g.shadow
		root.add_child(mi)
	for m in taken:
		m.get_parent().remove_child(m)
		m.free()
	return taken.size()


## Is this material's shadow just its triangles' (nothing cut out or moved by
## a shader), so that any opaque material can cast it?
static func _casts_plainly(mat: Material) -> bool:
	if mat == null:
		return true
	if mat is BaseMaterial3D:
		var b := mat as BaseMaterial3D
		return b.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED and b.billboard_mode == BaseMaterial3D.BILLBOARD_DISABLED and not b.grow
	var sh := (mat as ShaderMaterial).shader if mat is ShaderMaterial else null
	if sh == null:
		return false
	if not _plain_casters.has(sh):
		var moves := RegEx.create_from_string("\\b(discard|ALPHA\\w*|(VERTEX|POSITION)(\\.\\w+)?\\s*[-+*/]?=[^=])")
		_plain_casters[sh] = moves.search(sh.code) == null
	return _plain_casters[sh]

static var _plain_casters := {}   # Shader -> bool


## The shadows of `parts` as one mesh that is never drawn: points and
## triangles only. Sheets that cast from both sides (the flag's cloth) go in
## with both.
static func _shadow_mesh(parts: Array) -> MeshInstance3D:
	var verts := PackedVector3Array()
	var idx := PackedInt32Array()
	var standing := PackedInt32Array()   # without the flag
	var has_flag := false
	for p in parts:
		var a := _surface_arrays(p[0], p[1])
		var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var base := verts.size()
		verts.append_array((p[2] as Transform3D) * v)
		var ix := PackedInt32Array()
		if a[Mesh.ARRAY_INDEX] != null and (a[Mesh.ARRAY_INDEX] as PackedInt32Array).size() > 0:
			ix.append_array(a[Mesh.ARRAY_INDEX])
		else:
			ix = PackedInt32Array(range(v.size()))
		for k in ix.size():
			ix[k] += base
		if p[5]:
			var other := ix.duplicate()
			other.reverse()
			ix.append_array(other)
		idx.append_array(ix)
		if p[3]:
			has_flag = true
		else:
			standing.append_array(ix)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.material_override = _shadow_material()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	if has_flag:
		var rest := arrays.duplicate()
		rest[Mesh.ARRAY_INDEX] = standing
		mi.set_meta(FLAG_META, rest)
	return mi


static var _shadow_mat: StandardMaterial3D

static func _shadow_material() -> StandardMaterial3D:
	if _shadow_mat == null:
		_shadow_mat = StandardMaterial3D.new()
		_shadow_mat.resource_name = "shadow only"
	return _shadow_mat


## Meta on a merged mesh node holding (part of) a hole's flag: its arrays
## and where the flag's indices are, so `lower_flag` can take it out.
const FLAG_META := &"flag_part"


static func _note_flag(mi: MeshInstance3D, parts: Array) -> void:
	if not parts.any(func(p): return p[3]):
		return
	var keep := PackedInt32Array()
	var idx: PackedInt32Array = PackedInt32Array()
	var arrays: Array = mi.mesh.get_meta(ARRAYS_META)
	idx = arrays[0][Mesh.ARRAY_INDEX]
	var at := 0
	for p in parts:
		var a := _surface_arrays(p[0], p[1])
		var ix = a[Mesh.ARRAY_INDEX]
		var n: int = (ix as PackedInt32Array).size() if ix != null and (ix as PackedInt32Array).size() > 0 else (a[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
		if not p[3]:
			keep.append_array(idx.slice(at, at + n))
		at += n
	var rest: Array = (arrays[0] as Array).duplicate()
	rest[Mesh.ARRAY_INDEX] = keep
	mi.set_meta(FLAG_META, rest)


## A finished hole that stays standing (ChapterStage): its flag comes out of
## the cup and lies on the green beside it. The flag is merged into the
## hole's meshes, so those are drawn without it from now on.
static func lower_flag(root: Node3D, data: HoleData, theme: HoleTheme) -> void:
	for n in root.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if not mi.has_meta(FLAG_META):
			continue
		var rest: Array = mi.get_meta(FLAG_META)
		mi.remove_meta(FLAG_META)
		if (rest[Mesh.ARRAY_INDEX] as PackedInt32Array).is_empty():
			mi.visible = false
			continue
		var m := ArrayMesh.new()
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, rest)
		mi.mesh = m
	var layout := HoleLayout.new(data)
	for cup in _cup_spots(data, layout):
		var spot: Variant = _flag_rest(layout, cup)
		if spot == null:
			continue   # no level floor beside the cup: it is just gone
		var flag := build_flag(Vector3.ZERO, theme)
		flag.name = "FlagDown"
		for c in flag.get_children():
			(c as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		merge_static(flag)
		flag.transform = spot
		root.add_child(flag)


## How a flag lies beside `cup`: along the first direction with level floor
## under all of it, or null.
static func _flag_rest(layout: HoleLayout, cup: Vector3) -> Variant:
	const FROM := 0.16   # clear of the rim
	for i in 16:
		var d := Vector3.FORWARD.rotated(Vector3.UP, TAU * i / 16.0)
		var side := d.cross(Vector3.UP)
		var ok := true
		for s in 8:
			for w in [-0.06, 0.34]:
				var p: Vector3 = cup + d * (FROM - 0.05 + s * (FLAG_POLE_HEIGHT + 0.25) / 7.0) + side * w
				var y := layout.floor_at(Vector2(p.x, p.z))
				if is_nan(y) or absf(y - cup.y) > 0.005:
					ok = false
			if not ok:
				break
		if ok:
			return Transform3D(Basis(side, d, Vector3.UP), cup + d * (FROM + CUP_DEPTH) + Vector3(0, 0.026, 0))
	return null


static func _collect_static(n: Node, xf: Transform3D, groups: Dictionary, taken: Array[MeshInstance3D], in_flag := false) -> void:
	for c in n.get_children():
		var flag_part: bool = in_flag or c.has_meta("flag")
		if c is AnimatableBody3D:
			merge_static(c)   # a moving part's own pieces move together: merge them in its space
			continue
		if not (c is Node3D) or c is Cutout or c is Pickup or c is Area3D 				or c is CSGShape3D or c.has_meta("no_merge") or not (c as Node3D).visible or (c as Node3D).top_level:
			continue
		var cxf: Transform3D = xf * (c as Node3D).transform
		if c is MeshInstance3D and _mergeable(c) and _rigid(cxf):
			var mi := c as MeshInstance3D
			for i in mi.mesh.get_surface_count():
				var mat := mi.get_active_material(i)
				var plain := _plain_colour(mat)
				var key := "plain:%d" % mi.cast_shadow if plain else "%d:%d" % [mat.get_instance_id() if mat else 0, mi.cast_shadow]
				if not groups.has(key):
					groups[key] = {"mat": plain_material() if plain else mat, "shadow": mi.cast_shadow, "parts": []}
				var both_sides: bool = mi.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED or _two_sided(mat)
				(groups[key].parts as Array).append([mi.mesh, i, cxf, flag_part, mat if plain else null, both_sides])
			taken.append(mi)
		_collect_static(c, cxf, groups, taken, flag_part)


static func _two_sided(mat: Material) -> bool:
	if mat is ShaderMaterial:
		return (mat as ShaderMaterial).shader != null and (mat as ShaderMaterial).shader.code.contains("cull_disabled")
	return mat is BaseMaterial3D and (mat as BaseMaterial3D).cull_mode != BaseMaterial3D.CULL_BACK


## A material that is nothing but a colour, dull, shiny or glowing in that
## colour: every such part of a hole goes into one mesh, what the material
## said in its corners (2026-12-24; the timber holes of chapter 2 had ten of
## them, so ten draws, and ten more in every shadow pass).
static func _plain_colour(mat: Material) -> bool:
	var m := mat as StandardMaterial3D
	return m != null and m.albedo_texture == null and not m.vertex_color_use_as_albedo \
			and (not m.emission_enabled or (m.emission_texture == null and m.emission.is_equal_approx(Color(m.albedo_color, m.emission.a)))) \
			and is_equal_approx(m.metallic_specular, 0.5) and m.cull_mode == BaseMaterial3D.CULL_BACK \
			and m.shading_mode == BaseMaterial3D.SHADING_MODE_PER_PIXEL and m.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED \
			and not m.normal_enabled and not m.rim_enabled and not m.clearcoat_enabled and m.next_pass == null and not m.no_depth_test


const PLAIN_SHADER := preload("res://scripts/themes/plain.gdshader")
static var _plain_mat: ShaderMaterial


static func plain_material() -> ShaderMaterial:
	if _plain_mat == null:
		_plain_mat = ShaderMaterial.new()
		_plain_mat.shader = PLAIN_SHADER
	return _plain_mat


## No mirroring (it would turn the faces inside out). Squashed parts, like
## the cup's rim, are fine: `_merge_parts` leans their normals to match.
static func _rigid(xf: Transform3D) -> bool:
	return xf.basis.determinant() > 1e-6


static func _unscaled(b: Basis) -> bool:
	return absf(b.x.length() - 1.0) < 1e-4 and absf(b.y.length() - 1.0) < 1e-4 and absf(b.z.length() - 1.0) < 1e-4


static func _mergeable(mi: MeshInstance3D) -> bool:
	if mi.mesh == null or mi.get_child_count() > 0 or mi.material_overlay != null or mi.transparency > 0.0 or mi.skin != null:
		return false
	for i in mi.mesh.get_surface_count():
		if mi.mesh is ArrayMesh and (mi.mesh as ArrayMesh).surface_get_primitive_type(i) != Mesh.PRIMITIVE_TRIANGLES:
			return false
		var mat := mi.get_active_material(i)
		if mat is BaseMaterial3D and (mat as BaseMaterial3D).transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
			return false
	return true


## Meta on meshes the builder makes: their surface arrays, kept on the CPU.
const ARRAYS_META := &"surface_arrays"


## st.commit(), keeping a CPU copy of the arrays for merge_static: reading
## a mesh back with surface_get_arrays waits on the GPU (about 100 ms a hole
## with a window open; free in headless tests, which hid it).
static func kept_mesh(st: SurfaceTool) -> ArrayMesh:
	var arrays := st.commit_to_arrays()
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	m.set_meta(ARRAYS_META, [arrays])
	return m


## st.commit(mesh) with a material, keeping a CPU copy of the arrays like
## kept_mesh (surfaces in order).
static func add_kept_surface(mesh: ArrayMesh, st: SurfaceTool, mat: Material) -> void:
	var arrays := st.commit_to_arrays()
	if arrays.is_empty() or arrays[Mesh.ARRAY_VERTEX] == null or (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).is_empty():
		return   # nothing to draw (an empty surface errors in the renderer, the CSG and the merge)
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(mesh.get_surface_count() - 1, mat)
	var kept: Array = mesh.get_meta(ARRAYS_META, [])
	kept.append(arrays)
	mesh.set_meta(ARRAYS_META, kept)


## A surface's arrays without touching the GPU where possible.
static func _surface_arrays(mesh: Mesh, surface: int) -> Array:
	if mesh.has_meta(ARRAYS_META):
		return mesh.get_meta(ARRAYS_META)[surface]
	if mesh is BoxMesh and (mesh as BoxMesh).subdivide_width == 0 and (mesh as BoxMesh).subdivide_height == 0 			and (mesh as BoxMesh).subdivide_depth == 0:
		return _box_arrays((mesh as BoxMesh).size)
	if mesh is PrimitiveMesh:
		# get_mesh_arrays reads back from the GPU too, so read each distinct
		# shape (box size, post radius...) once; a hole has a few dozen.
		var key := _primitive_key(mesh as PrimitiveMesh)
		if not _primitive_arrays.has(key):
			if _primitive_arrays.size() > 512:
				_primitive_arrays.clear()
			_primitive_arrays[key] = (mesh as PrimitiveMesh).get_mesh_arrays()
		return _primitive_arrays[key]
	return mesh.surface_get_arrays(surface)   # slow: reads back from the GPU


static var _primitive_arrays := {}


## A plain box's arrays made here (rails and blocks come in many sizes, so
## caching read-backs did not help): 6 flat faces, outward normals, wound
## like Godot's own meshes (clockwise seen from the front).
static func _box_arrays(size: Vector3) -> Array:
	var h := size / 2.0
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	for n: Vector3 in [Vector3.RIGHT, Vector3.LEFT, Vector3.UP, Vector3.DOWN, Vector3.BACK, Vector3.FORWARD]:
		# Two axes across the face, chosen so (u x v) points along n.
		var u := Vector3(n.y, n.z, n.x) if n.x == 0.0 else Vector3(0, 0, -n.x)
		var v := n.cross(u)
		var base := verts.size()
		for c: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
			verts.append((n + u * c.x + v * c.y) * h)
			normals.append(n)
			uvs.append((c + Vector2.ONE) / 2.0)
		# (u x v) = n, so corners go counter-clockwise seen from outside:
		# reverse them for Godot's clockwise front faces.
		indices.append_array([base, base + 2, base + 1, base, base + 3, base + 2])
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = verts
	a[Mesh.ARRAY_NORMAL] = normals
	a[Mesh.ARRAY_TEX_UV] = uvs
	a[Mesh.ARRAY_INDEX] = indices
	return a


## Everything that shapes a primitive mesh (its stored properties).
static func _primitive_key(m: PrimitiveMesh) -> String:
	var parts: PackedStringArray = [m.get_class()]
	for prop in m.get_property_list():
		if prop.usage & PROPERTY_USAGE_STORAGE and prop.name != "material" and prop.name != "resource_name" 				and prop.name != "resource_local_to_scene" and prop.name != "resource_path":
			parts.append(var_to_str(m.get(prop.name)))
	return "|".join(parts)


## The material a plain-coloured part's corners get (PLAIN_SHADER), or null.
static func _part_plain(p: Array) -> StandardMaterial3D:
	return p[4] if p.size() > 4 else null


## One surface from many (mesh, surface, transform) parts: positions and
## normals moved by each (rigid) transform with packed-array maths, UVs and
## colours kept, indices offset.
static func _merge_parts(parts: Array) -> ArrayMesh:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var colors := PackedColorArray()
	var uv2s := PackedVector2Array()
	var indices := PackedInt32Array()
	var all_arrays := []
	var any_color := false
	var any_uv2 := false   # palette props carry painted-atlas UV2 (CryptProps)
	for p in parts:
		var a := _surface_arrays(p[0], p[1])
		all_arrays.append(a)
		any_color = any_color or _part_plain(p) != null or (a[Mesh.ARRAY_COLOR] != null and (a[Mesh.ARRAY_COLOR] as PackedColorArray).size() > 0)
		any_uv2 = any_uv2 or _part_plain(p) != null or (a[Mesh.ARRAY_TEX_UV2] != null and (a[Mesh.ARRAY_TEX_UV2] as PackedVector2Array).size() > 0)
	for i in parts.size():
		var a: Array = all_arrays[i]
		var xf: Transform3D = parts[i][2]
		var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var n := v.size()
		var base := verts.size()
		verts.append_array(xf * v)
		var nr = a[Mesh.ARRAY_NORMAL]
		if nr != null and (nr as PackedVector3Array).size() == n:
			if _unscaled(xf.basis):
				normals.append_array(Transform3D(xf.basis, Vector3.ZERO) * (nr as PackedVector3Array))
			else:
				var lean := xf.basis.inverse().transposed()
				for q in (nr as PackedVector3Array):
					normals.append((lean * q).normalized())
		else:
			var up := PackedVector3Array()
			up.resize(n)
			up.fill(Vector3.UP)
			normals.append_array(up)
		var one := _part_plain(parts[i])
		var uv = a[Mesh.ARRAY_TEX_UV]
		if one:
			var glow := PackedVector2Array()
			glow.resize(n)
			glow.fill(Vector2(one.emission_energy_multiplier if one.emission_enabled else 0.0, 0.0))
			uvs.append_array(glow)
		elif uv != null and (uv as PackedVector2Array).size() == n:
			uvs.append_array(uv)
		else:
			uvs.resize(base + n)   # zeros
		if any_color:
			var col = a[Mesh.ARRAY_COLOR]
			if one:
				var flat := PackedColorArray()
				flat.resize(n)
				flat.fill(one.albedo_color)
				colors.append_array(flat)
			elif col != null and (col as PackedColorArray).size() == n:
				colors.append_array(col)
			else:
				var white := PackedColorArray()
				white.resize(n)
				white.fill(Color.WHITE)
				colors.append_array(white)
		if any_uv2:
			var uv2 = a[Mesh.ARRAY_TEX_UV2]
			if one:
				var surface := PackedVector2Array()
				surface.resize(n)
				surface.fill(Vector2(one.metallic, one.roughness))
				uv2s.append_array(surface)
			elif uv2 != null and (uv2 as PackedVector2Array).size() == n:
				uv2s.append_array(uv2)
			else:
				uv2s.resize(base + n)
		var idx = a[Mesh.ARRAY_INDEX]
		if idx != null and (idx as PackedInt32Array).size() > 0:
			if base == 0:
				indices.append_array(idx)
			else:
				var from := indices.size()
				indices.append_array(idx)
				for k in range(from, indices.size()):
					indices[k] += base
		else:
			var from := indices.size()
			indices.resize(from + n)
			for k in n:
				indices[from + k] = base + k
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	if any_color:
		arrays[Mesh.ARRAY_COLOR] = colors
	if any_uv2:
		arrays[Mesh.ARRAY_TEX_UV2] = uv2s
	arrays[Mesh.ARRAY_INDEX] = indices
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	if parts.any(func(p): return p.size() > 3 and p[3]):
		m.set_meta(ARRAYS_META, [arrays])   # the flag comes out later (lower_flag)
	return m


## Enemy object types (CombatRules kinds): cardboard cutouts, and the Lad
## hiding in a present (Present).
const ENEMY_TYPES := ["slime", "caster", "patroller", "shield_wall", "troll_bowler", "rune_stone",
		"snowman", "nutcracker", "door_slammer", "present_lad", "bellows_dwarf", "summoner"]
## Recovery items, heal spots and lanterns (Pickup): no collision.
const PICKUP_TYPES := ["mead_horn", "brazier", "heal_spot", "lantern"]
## Presents (Present): "present_lad" is also an enemy, "present" a decoy.
const PRESENT_TYPES := ["present", "present_lad"]
## Objects that lay fresh snow during play (the snow field covers the whole hole).
const SNOW_MAKERS := ["snowman", "prank_present"]


## The floors of a hole as one rectangle (hole metres, x and z).
static func _floor_area(data: HoleData, sculpt_layers: Array[Sculpt]) -> Rect2:
	var rects: Array[Rect2] = []
	var half := Vector2.ONE * TileCatalog.CELL / 2
	for tile in data.tiles:
		var def := TileCatalog.get_def(tile.t)
		for c in def.get("cells", []):
			var wc := HoleLayout.world_cell(tile, c)
			rects.append(Rect2(Vector2(wc.x, wc.z) * TileCatalog.CELL - half, half * 2.0))
	for sc in sculpt_layers:
		for c in sc.index:
			rects.append(Rect2(Sculpt.corners(c)[0], Vector2(Sculpt.Q, Sculpt.Q)))
	var box := Rect2()
	for r in rects:
		box = r if box.size == Vector2.ZERO else box.merge(r)
	return box


## Where an object stands: its floor point in hole space.
static func object_point(o: Dictionary) -> Vector3:
	var params: Dictionary = o.get("params", {})
	var off: Array = params.get("offset", [0, 0])
	var local := Vector2(float(off[0]), float(off[1])) if off.size() >= 2 else Vector2.ZERO
	var xz := Vector2(o.x, o.z) * TileCatalog.CELL + TileCatalog.rotate_point(local, o.r)
	return Vector3(xz.x, object_base(o), xz.y)


## Meta on a HoleData set by bake_floor: {key, meshes, faces, csg}.
const FLOOR_META := &"floor_baked"


## What the floor depends on: the whole hole (tiles, small floor, cups
## placed as objects), so any edit invalidates a baked floor.
static func floor_key(data: HoleData) -> int:
	return hash(data.to_json())


## Bake the floor ahead into the hole's meta (FLOOR_META): its slab meshes
## (no materials yet) and its collision faces (the same CSG union build makes:
## every slab and sculpted region minus the cup cuts). RunDirector runs this
## on its thread with the next hole, so build skips about 20-35 ms of
## floor work on the main thread. Call release_bake(data) on the main
## thread afterwards: the CSG nodes it made must be freed there (freeing
## them on the thread crashed the renderer).
static func bake_floor(data: HoleData) -> void:
	var layout := HoleLayout.new(data)
	var sculpt_layers: Array[Sculpt] = []
	if not data.sculpt.is_empty():
		sculpt_layers.assign(Sculpt.all(data))
	var meshes := _floor_meshes(data, data.min_floor_y() - BASE_THICKNESS, sculpt_layers, null, null, {}, layout)
	var comb := _union(meshes, _cut_spots(data, layout))
	var shape := comb.bake_collision_shape()
	data.set_meta(FLOOR_META, {"key": floor_key(data), "meshes": meshes, "csg": comb,
			"faces": shape.get_faces() if shape else PackedVector3Array()})


## Main thread, after bake_floor: free its CSG nodes.
static func release_bake(data: HoleData) -> void:
	var baked: Dictionary = data.get_meta(FLOOR_META, {})
	if baked.has("csg"):
		(baked.csg as Node).free()
		baked.erase("csg")


## Every floor piece: one slab per tile cell, one closed mesh per sculpted region.
static func _floor_meshes(data: HoleData, bottom: float, sculpt_layers: Array[Sculpt], top_mat: Material, side_mat: Material, only: Dictionary, layout: HoleLayout = null) -> Array[Mesh]:
	var out: Array[Mesh] = []
	var banks := bank_cuts(data, layout)
	for tile in data.tiles:
		var def := TileCatalog.get_def(tile.t)
		if def.is_empty():
			continue
		for c in def.cells:
			var wc := HoleLayout.world_cell(tile, c)
			if not only.is_empty() and not only.has(Vector2i(wc.x, wc.z)):
				continue
			if def.get("mesh", 1) > 1:
				out.append(_shaped_slab_mesh(tile, wc, def.mesh, bottom, top_mat, side_mat))
				out[-1].resource_name = "Slab"
			elif def.has("curve") or not floor_cut(def).is_empty():
				var cm := _curve_slab_mesh(tile, wc, bottom, top_mat, side_mat)
				if cm:
					cm.resource_name = "Slab"
					out.append(cm)
			else:
				var corners := _cell_corners(wc)
				var heights: Array[float] = []
				for p in corners:
					heights.append(HoleLayout.floor_height(tile, p))
				var kept := _cut_behind_banks(Vector2i(wc.x, wc.z), corners, heights, int(tile.get("y", 0)), banks)
				if kept.is_empty():
					out.append(_slab_mesh(corners, heights, bottom, top_mat, side_mat))
					out[-1].resource_name = "Slab"
				else:
					for poly in kept:
						var pm := _prism_mesh(poly, heights[0], bottom, top_mat, side_mat)
						if pm:
							pm.resource_name = "Slab"
							out.append(pm)
	for sculpt in sculpt_layers:
		for m in sculpt.floor_meshes(bottom, top_mat, side_mat, only, layout):
			m.resource_name = "Sculpt" if sculpt.layer == 0 else "Deck"
			out.append(m)
	return out


## Cup centres: cup tiles and cups placed freely as objects (workshop).
static func _cup_spots(data: HoleData, layout: HoleLayout) -> Array[Vector3]:
	var out: Array[Vector3] = []
	for tile in data.tiles:
		if TileCatalog.get_def(tile.t).get("feature", "") == "cup":
			out.append(HoleData.cell_center(tile.x, tile.y, tile.z))
	out.append_array(layout.cup_objects())
	return out


## Every hole cut through the floor: cups and pipe mouths.
static func _cut_spots(data: HoleData, layout: HoleLayout) -> Array[Vector3]:
	var out := _cup_spots(data, layout)
	for pp in layout.pipes():
		out.append(pp.mouth)
	return out


## A pipe mouth's dressing: a dark stone rim (not the cup's brass, so it
## never reads as the cup) and darkness a little way down.
static func _build_pipe_mouth(root: Node3D, mouth: Vector3, theme: HoleTheme, preview: bool) -> void:
	var rim := MeshInstance3D.new()
	rim.name = "PipeMouth"
	var tm := TorusMesh.new()
	tm.inner_radius = CUP_RADIUS
	tm.outer_radius = CUP_RADIUS + 0.02
	tm.rings = 32
	rim.mesh = tm
	rim.scale = Vector3(1, 0.3, 1)
	rim.position = mouth + Vector3(0, 0.001, 0)
	rim.material_override = theme.material("stone_dark")
	root.add_child(rim)
	var dark := MeshInstance3D.new()
	var dm := CylinderMesh.new()
	dm.top_radius = CUP_RADIUS
	dm.bottom_radius = CUP_RADIUS
	dm.height = 0.004
	dark.mesh = dm
	dark.position = mouth + Vector3(0, 0.002 if preview else -PIPE_DARK_DEPTH, 0)
	dark.material_override = theme.material("stone_dark", 1)
	root.add_child(dark)


## Where a pipe lets the ball out: a low stone hood with a dark opening,
## standing just behind the exit point and facing the way the ball rolls
## out. The hood bounces balls like a rail.
const PIPE_HOOD := Vector3(0.24, 0.12, 0.14)
static func _build_pipe_exit(walls: StaticBody3D, root: Node3D, pp: Dictionary, theme: HoleTheme) -> void:
	var dir: Vector3 = pp.dir
	var basis := Basis.looking_at(-dir, Vector3.UP)   # local -Z = back, +Z = out
	var centre: Vector3 = pp.exit - dir * (PIPE_HOOD.z / 2) + Vector3(0, PIPE_HOOD.y / 2, 0)
	_add_box(walls, PIPE_HOOD, Transform3D(basis, centre), theme.material("stone_light", 2),
			TileKit.block(PIPE_HOOD, Transform3D(basis, centre - Vector3(0, PIPE_HOOD.y / 2, 0)), true) if theme.tile_kit else null)
	var hole := MeshInstance3D.new()
	hole.name = "PipeExit"
	var cm := CylinderMesh.new()
	cm.top_radius = BALL_RADIUS * 1.6
	cm.bottom_radius = BALL_RADIUS * 1.6
	cm.height = 0.004
	hole.mesh = cm
	hole.transform = Transform3D(basis * Basis(Vector3.RIGHT, PI / 2), pp.exit + Vector3(0, BALL_RADIUS * 1.6 + 0.004, 0.0) + dir * 0.002)
	hole.material_override = theme.material("stone_dark", 1)
	root.add_child(hole)


## Where the ball comes out of a pipe (its centre).
static func pipe_exit_point(pp: Dictionary) -> Vector3:
	return pp.exit + (pp.dir as Vector3) * (BALL_RADIUS + 0.02) + Vector3(0, BALL_RADIUS + 0.002, 0)


static func _cup_cutter(cup_pos: Vector3, mat: Material) -> CSGCylinder3D:
	var cut := CSGCylinder3D.new()
	cut.operation = CSGShape3D.OPERATION_SUBTRACTION
	cut.radius = CUP_RADIUS
	cut.height = 2.0
	cut.sides = 32
	cut.position = cup_pos
	cut.material = mat
	return cut


## The CSG union of the floor pieces minus the cups, baked off the tree
## (exactly what the live CSG floor's collision was), fed from memory.
static func _bake_faces(meshes: Array[Mesh], cup_spots: Array[Vector3]) -> PackedVector3Array:
	var comb := _union(meshes, cup_spots)
	var shape := comb.bake_collision_shape()
	comb.free()
	return shape.get_faces() if shape else PackedVector3Array()


## The floor union as CSG nodes off the tree (bake its collision, then free).
static func _union(meshes: Array[Mesh], cup_spots: Array[Vector3]) -> CSGCombiner3D:
	var comb := CSGCombiner3D.new()
	for m in meshes:
		var piece := CSGMesh3D.new()
		piece.mesh = CpuMesh.from_mesh(m)   # from memory: no GPU read-back
		comb.add_child(piece)
	for c in cup_spots:
		comb.add_child(_cup_cutter(c, null))
	return comb


## Whether a floor piece reaches into a cup's cut (by its bounds).
static func _near_cup(m: Mesh, cup_spots: Array[Vector3]) -> bool:
	var box := m.get_aabb().grow(0.01)
	for c in cup_spots:
		if c.x + CUP_RADIUS >= box.position.x and c.x - CUP_RADIUS <= box.end.x \
				and c.z + CUP_RADIUS >= box.position.z and c.z - CUP_RADIUS <= box.end.z:
			return true
	return false


static func _cell_corners(wc: Vector3i) -> Array[Vector2]:
	var c := Vector2(wc.x, wc.z) * TileCatalog.CELL
	var h := TileCatalog.CELL / 2
	# Clockwise seen from above (-Y looks down): nw, ne, se, sw.
	return [c + Vector2(-h, -h), c + Vector2(h, -h), c + Vector2(h, h), c + Vector2(-h, h)]


## A curved tile's cell, its floor ending at the arc: the cell square cut to
## the disc round the tile's inner corner (out to the rail's outer face), as
## a flat prism. Null if nothing of the cell is inside.
const CURVE_FLOOR_SEGMENTS := 96

static func _curve_slab_mesh(tile: Dictionary, wc: Vector3i, bottom_y: float, top_mat: Material, side_mat: Material) -> ArrayMesh:
	var def := TileCatalog.get_def(tile.t)
	var origin := Vector2(tile.x, tile.z) * TileCatalog.CELL
	var disc := PackedVector2Array()
	var arc := TileCatalog.curve_arc(def)
	if not arc.is_empty():
		var centre: Vector2 = origin + TileCatalog.rotate_point(arc.centre, tile.r)
		var radius: float = float(arc.radius) / cos(PI / CURVE_FLOOR_SEGMENTS)   # chords reach the true circle
		for i in CURVE_FLOOR_SEGMENTS:
			var a := TAU * i / CURVE_FLOOR_SEGMENTS
			disc.append(centre + Vector2(cos(a), sin(a)) * radius)
	else:
		# A straight cut: the big square on the keep side of the line.
		var cut := floor_cut(def)
		var ca: Vector2 = origin + TileCatalog.rotate_point(cut.a, tile.r)
		var cb: Vector2 = origin + TileCatalog.rotate_point(cut.b, tile.r)
		var keep: Vector2 = origin + TileCatalog.rotate_point(cut.keep, tile.r)
		var along := (cb - ca).normalized()
		var cn := along.orthogonal()
		if cn.dot(keep - ca) < 0.0:
			cn = -cn
		var big := TileCatalog.CELL * 4
		disc = PackedVector2Array([ca - along * big, ca + along * big, ca + along * big + cn * big, ca - along * big + cn * big])
	var square := PackedVector2Array(_cell_corners(wc))
	var cut := Geometry2D.intersect_polygons(square, disc)
	if cut.is_empty():
		return null
	return _prism_mesh(cut[0], tile.y * TileCatalog.STEP, bottom_y, top_mat, side_mat)


## A flat slab over a polygon (hole metres): felt top at y, stone sides and
## bottom down to bottom_y. Null if the polygon won't triangulate.
static func _prism_mesh(poly: PackedVector2Array, y: float, bottom_y: float, top_mat: Material, side_mat: Material) -> ArrayMesh:
	# Points a few mm apart (where clipping met a sample) upset the CSG union.
	var clean := PackedVector2Array()
	for p in poly:
		if clean.is_empty() or clean[clean.size() - 1].distance_to(p) > 0.005:
			clean.append(p)
	while clean.size() > 3 and clean[0].distance_to(clean[clean.size() - 1]) <= 0.005:
		clean.remove_at(clean.size() - 1)
	poly = clean
	if poly.size() < 3:
		return null
	if Geometry2D.is_polygon_clockwise(poly):
		poly.reverse()
	var tris := Sculpt._triangulate(poly)
	if tris.is_empty():
		return null
	var mid := Vector3.ZERO
	for p in poly:
		mid += Vector3(p.x, (y + bottom_y) / 2, p.y) / poly.size()
	var mesh := ArrayMesh.new()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(0, tris.size(), 3):
		_tri(st, Vector3(poly[tris[i]].x, y, poly[tris[i]].y), Vector3(poly[tris[i + 1]].x, y, poly[tris[i + 1]].y),
				Vector3(poly[tris[i + 2]].x, y, poly[tris[i + 2]].y), mid, true)
	add_kept_surface(mesh, st, top_mat)
	st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(0, tris.size(), 3):
		_tri(st, Vector3(poly[tris[i]].x, bottom_y, poly[tris[i]].y), Vector3(poly[tris[i + 1]].x, bottom_y, poly[tris[i + 1]].y),
				Vector3(poly[tris[i + 2]].x, bottom_y, poly[tris[i + 2]].y), mid, false)
	for i in poly.size():
		var a := poly[i]
		var b := poly[(i + 1) % poly.size()]
		# Outward by the outline's winding, not away from the middle: where the
		# outline turns inwards (the notch by a banked wall's end) that is the
		# other way, and the CSG union leaves out a slab with one side inside
		# out: the ball fell through Bobsled Bend and Hairpin (2026-12-24).
		var into := Vector2(b.y - a.y, a.x - b.x) * (-1.0 if _area(poly) > 0.0 else 1.0)
		var m := (a + b) / 2.0 + into
		_quad(st, Vector3(a.x, y, a.y), Vector3(a.x, bottom_y, a.y), Vector3(b.x, bottom_y, b.y), Vector3(b.x, y, b.y), Vector3(m.x, mid.y, m.y))
	add_kept_surface(mesh, st, side_mat)
	return mesh


## Floor behind a banked curved wall (Casey, 2026-12-17: the Longship's
## banked turn still showed the room's square corners and rails behind it).
## A banked open wall with its bank towards the inside of its turn and both
## ends against a rail or the hole's edge (so the ball can't get round them)
## closes, with the straight line between its ends, round the track; floor in
## the cells it passes through that lies beyond that line and outside the
## wall's back face is behind it. A banked wall standing free in a room cuts
## nothing. One entry per wall: {y (level), cells, polys (the parts behind
## it), near (the same grown by BANK_RAIL_REACH, for rails)}.
const BANK_CUT_MARGIN := 0.6     # how far past the wall's own extent the cut reaches (m)
const BANK_RAIL_REACH := 0.15    # a rail this close to the space behind is behind too
const BANK_END_GAP := 0.04       # an end this close to a rail's face is shut (under a ball's width)

static func bank_cuts(data: HoleData, layout: HoleLayout = null) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var edges: Array = []   # [a, b, level]: rail faces and edges with nothing beyond
	for o in data.objects:
		if not CurveWall.is_wall(o) or CurveWall.is_closed(o) or CurveWall.bank_side(o) == 0:
			continue
		var s := CurveWall.samples(o, 0.1)
		if s.size() < 5:
			continue
		var a := s[0]
		var b := s[s.size() - 1]
		if a.distance_to(b) < 0.3:
			continue
		if edges.is_empty():
			if layout == null:
				layout = HoleLayout.new(data)
			edges = _shut_edges(layout)
		var level := int(o.get("y", 0))
		var reach := CurveWall.thickness_of(o) / 2.0 + BANK_END_GAP
		if not _end_shut(a, level, reach, edges) or not _end_shut(b, level, reach, edges):
			continue
		var m := s.size() / 2
		var t := (s[m + 1] - s[m - 1]).normalized()
		var towards_track := Vector2(-t.y, t.x) * CurveWall.bank_side(o)
		if not Geometry2D.is_point_in_polygon(s[m] + towards_track * 0.05, s):
			continue   # banked on the outside of its turn: nothing is behind
		var back := Geometry2D.offset_polygon(s, CurveWall.thickness_of(o) / 2.0 + 0.005)
		if back.is_empty():
			continue
		# The side of the end-to-end line the wall bulges to.
		var along := (b - a).normalized()
		var n := along.orthogonal()
		if n.dot(s[m] - a) < 0.0:
			n = -n
		var big := 1000.0
		var half := PackedVector2Array([a - along * big, b + along * big, b + along * big + n * big, a - along * big + n * big])
		var box := Rect2(s[0], Vector2.ZERO)
		for p in s:
			box = box.expand(p)
		box = box.grow(BANK_CUT_MARGIN)
		var rect := PackedVector2Array([box.position, Vector2(box.end.x, box.position.y), box.end, Vector2(box.position.x, box.end.y)])
		var region := Geometry2D.intersect_polygons(rect, half)
		if region.is_empty():
			continue
		var polys: Array[PackedVector2Array] = []
		for part in Geometry2D.clip_polygons(region[0], back[0]):
			if absf(_area(part)) > 1e-3:
				polys.append(part)
		if polys.is_empty():
			continue
		var near: Array[PackedVector2Array] = []
		for p in polys:
			for g in Geometry2D.offset_polygon(p, BANK_RAIL_REACH):
				near.append(g)
		var cells := {}
		for c in CurveWall.cells(o):
			cells[c] = true
		out.append({"y": level, "cells": cells, "polys": polys, "near": near})
	return out


## Whether point `p` of `cell` lies behind a banked wall (an entry of
## bank_cuts), where the floor is cut away.
static func behind_bank(bank: Dictionary, cell: Vector2i, p: Vector2) -> bool:
	return bank.cells.has(cell) and (bank.polys as Array).any(func(g: PackedVector2Array) -> bool: return Geometry2D.is_point_in_polygon(p, g))


## Where a ball can't pass: each tile side with a rail (its inner face) or
## with no floor beyond (its edge), as [a, b, level] in hole metres.
static func _shut_edges(layout: HoleLayout) -> Array:
	var out := []
	var half := TileCatalog.CELL / 2
	for s in layout.sockets:
		var beyond := layout.cells2.has(Vector2i(s.cell.x, s.cell.z) + TileCatalog.DIR_VEC[s.d])
		if not s.wall and beyond:
			continue
		var n := Vector2(TileCatalog.DIR_VEC[s.d])
		var tan := Vector2(-n.y, n.x)
		var mid := Vector2(s.cell.x, s.cell.z) * TileCatalog.CELL + n * (half - (WALL_THICKNESS if s.wall else 0.0))
		out.append([mid + tan * half, mid - tan * half, int(s.cell.y)])
	return [[Vector2.INF, Vector2.INF, -999]] if out.is_empty() else out


static func _end_shut(p: Vector2, level: int, reach: float, edges: Array) -> bool:
	for e in edges:
		if e[2] == level and Geometry2D.get_closest_point_to_segment(p, e[0], e[1]).distance_to(p) <= reach:
			return true
	return false


static func _area(poly: PackedVector2Array) -> float:
	var sum := 0.0
	for i in poly.size():
		sum += poly[i].cross(poly[(i + 1) % poly.size()])
	return sum / 2.0


## A flat cell's square with the floor behind banked walls on its level cut
## away: the polygons left, or [] if nothing is cut (or the cell is uneven).
static func _cut_behind_banks(cell: Vector2i, corners: Array[Vector2], heights: Array[float], level: int, banks: Array[Dictionary]) -> Array[PackedVector2Array]:
	var none: Array[PackedVector2Array] = []
	if banks.is_empty() or heights.max() - heights.min() > 1e-4:
		return none
	var square := PackedVector2Array(corners)
	var box := Rect2(corners[0], Vector2.ZERO).expand(corners[2])
	var pieces: Array[PackedVector2Array] = [square]
	var cut_any := false
	for bc in banks:
		if bc.y != level or not bc.cells.has(cell):
			continue
		for cut: PackedVector2Array in bc.polys:
			var cb := Rect2(cut[0], Vector2.ZERO)
			for p in cut:
				cb = cb.expand(p)
			if not cb.intersects(box):
				continue
			var next: Array[PackedVector2Array] = []
			for piece in pieces:
				var left := Geometry2D.clip_polygons(piece, cut)
				# A cut wholly inside the piece comes back as a hole: keep the piece.
				var holes := false
				for r in left:
					if Geometry2D.is_polygon_clockwise(r) != Geometry2D.is_polygon_clockwise(piece):
						holes = left.size() > 1
				if holes:
					next.append(piece)
					continue
				if left.size() != 1 or absf(absf(_area(left[0])) - absf(_area(piece))) > 1e-4:
					cut_any = true
				for r in left:
					if absf(_area(r)) > 1e-4:
						next.append(r)
			pieces = next
	if not cut_any:
		return none
	if pieces.is_empty():
		pieces.append(PackedVector2Array())   # all of it is behind: an empty piece builds nothing
	return pieces


## Whether a tile rail from a to b (hole metres) stands behind a banked wall.
static func rail_behind_bank(cell: Vector2i, a: Vector2, b: Vector2, level: int, banks: Array[Dictionary]) -> bool:
	for bc in banks:
		if bc.y != level or not bc.cells.has(cell):
			continue
		var all_in := true
		for p in [a, (a + b) / 2.0, b]:
			var inside := false
			for g: PackedVector2Array in bc.near:
				inside = inside or Geometry2D.is_point_in_polygon(p, g)
			all_in = all_in and inside
		if all_in:
			return true
	return false


## Tiles whose floor ends at a straight bank rail: the line of the rail's
## back face, local metres, and a point on the floor side. {} for others.
## The corner tile's bank block (def `bank`) and the diagonal bank (def
## `cut`: which of its `walls`; `keep`) (Casey, 2026-12-13: no floor or
## corner left behind a bank).
static func floor_cut(def: Dictionary) -> Dictionary:
	var a := Vector2.ZERO
	var b := Vector2.ZERO
	var keep := Vector2.ZERO
	var bank: String = def.get("bank", "")
	if bank != "":
		var sx := -1.0 if bank.contains("w") else 1.0
		var sz := -1.0 if bank.contains("n") else 1.0
		var half := TileCatalog.CELL / 2
		var t := WALL_THICKNESS
		a = Vector2(sx * (half - BANK_LEG - t / 2), sz * (half - t))
		b = Vector2(sx * (half - t), sz * (half - BANK_LEG - t / 2))
	elif def.has("cut"):
		var w: Array = def.walls[int(def.cut)]
		a = w[0]
		b = w[1]
		keep = def.get("keep", Vector2.ZERO)
	else:
		return {}
	var n := (b - a).orthogonal().normalized()
	if n.dot(keep - a) > 0.0:
		n = -n   # away from the floor
	return {"a": a + n * WALL_THICKNESS / 2, "b": b + n * WALL_THICKNESS / 2, "keep": keep}


## One triangle facing up (`up`) or down, whatever order its points come in.
static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, _mid: Vector3, up: bool) -> void:
	# Same winding as _quad: the cross product points into the solid, the
	# normal out of it.
	var n := (b - a).cross(c - a)
	if (n.y < 0.0) != up:
		var t := b
		b = c
		c = t
	st.set_normal(Vector3.UP if up else Vector3.DOWN)
	for v in [a, b, c]:
		st.add_vertex(v)


## Closed slab with a free top (one height per corner) and a flat bottom at
## bottom_y. Two surfaces, so CSG keeps felt on top and stone elsewhere.
static func _slab_mesh(corners: Array[Vector2], top_h: Array[float], bottom_y: float, top_mat: Material, side_mat: Material) -> ArrayMesh:
	var top: Array[Vector3] = []
	var bot: Array[Vector3] = []
	for i in 4:
		top.append(Vector3(corners[i].x, top_h[i], corners[i].y))
		bot.append(Vector3(corners[i].x, bottom_y, corners[i].y))
	var centre := Vector3.ZERO
	for p in top + bot:
		centre += p / 8.0
	var mesh := ArrayMesh.new()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_quad(st, top[0], top[1], top[2], top[3], centre)
	add_kept_surface(mesh, st, top_mat)
	st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_quad(st, bot[3], bot[2], bot[1], bot[0], centre)
	for i in 4:
		var j := (i + 1) % 4
		_quad(st, top[i], bot[i], bot[j], top[j], centre)
	add_kept_surface(mesh, st, side_mat)
	return mesh


## Slab for a shaped floor (hills, mounds, dips, gaps): the top sampled on an
## n x n grid, a column per grid square down to bottom_y, sides only where a
## square meets the cell edge or a hole (NAN floor), so the union is closed.
static func _shaped_slab_mesh(tile: Dictionary, wc: Vector3i, n: int, bottom_y: float, top_mat: Material, side_mat: Material) -> ArrayMesh:
	var c := Vector2(wc.x, wc.z) * TileCatalog.CELL
	var half := TileCatalog.CELL / 2
	var step := TileCatalog.CELL / n
	var pts := []      # (n+1) x (n+1) top points, null where there is no floor
	for iz in n + 1:
		for ix in n + 1:
			var p := c + Vector2(-half + ix * step, -half + iz * step)
			var h := HoleLayout.floor_height(tile, p)
			pts.append(null if is_nan(h) else Vector3(p.x, h, p.y))
	var solid := func(ix: int, iz: int) -> bool:
		if ix < 0 or iz < 0 or ix >= n or iz >= n:
			return false
		for k in [iz * (n + 1) + ix, iz * (n + 1) + ix + 1, (iz + 1) * (n + 1) + ix, (iz + 1) * (n + 1) + ix + 1]:
			if pts[k] == null:
				return false
		# A square whose middle has no floor is part of a hole too.
		return not is_nan(HoleLayout.floor_height(tile, c + Vector2(-half + (ix + 0.5) * step, -half + (iz + 0.5) * step)))
	var mesh := ArrayMesh.new()
	var top := SurfaceTool.new()
	top.begin(Mesh.PRIMITIVE_TRIANGLES)
	var sides := SurfaceTool.new()
	sides.begin(Mesh.PRIMITIVE_TRIANGLES)
	for iz in n:
		for ix in n:
			if not solid.call(ix, iz):
				continue
			var a: Vector3 = pts[iz * (n + 1) + ix]
			var b: Vector3 = pts[iz * (n + 1) + ix + 1]
			var d: Vector3 = pts[(iz + 1) * (n + 1) + ix]
			var e: Vector3 = pts[(iz + 1) * (n + 1) + ix + 1]
			var mid := (a + b + d + e) / 4.0
			var below := Vector3(mid.x, bottom_y - 1.0, mid.z)
			_quad(top, a, b, e, d, below)
			var down := func(p: Vector3) -> Vector3: return Vector3(p.x, bottom_y, p.z)
			_quad(sides, down.call(a), down.call(b), down.call(e), down.call(d), mid + Vector3.UP)
			var inside := Vector3(mid.x, (mid.y + bottom_y) / 2, mid.z)
			if not solid.call(ix, iz - 1):
				_quad(sides, a, b, down.call(b), down.call(a), inside)
			if not solid.call(ix, iz + 1):
				_quad(sides, d, e, down.call(e), down.call(d), inside)
			if not solid.call(ix - 1, iz):
				_quad(sides, a, d, down.call(d), down.call(a), inside)
			if not solid.call(ix + 1, iz):
				_quad(sides, b, e, down.call(e), down.call(b), inside)
	add_kept_surface(mesh, top, top_mat)
	add_kept_surface(mesh, sides, side_mat)
	return mesh


## Visual only, for shaped floors: a smooth-shaded copy of the felt 2 mm above
## it with the slope line shader (stripes across the slope with teeth pointing
## downhill), so hills, mounds and dips read from the tee. Before 2026-12-01
## these were tinted lighter on rises and darker in dips; Casey chose lines.
const GRAIN_SHADER := preload("res://scripts/themes/felt_grain.gdshader")
static var _grain_mats := {}
## The green's faint turf texture and its strengths (Casey, 2026-12-24: a tiny
## bit). GUESSes; 0 is the old flat colour.
const FELT_GRAIN := preload("res://assets/felt/grain.png")
const FELT_BLADES := 0.22
const FELT_PATCHES := 0.16


## The shared slope grain material for a felt colour.
static func grain_material(felt: Color) -> ShaderMaterial:
	var key := felt.to_html()
	if _grain_mats.has(key):
		return _grain_mats[key]
	var m := ShaderMaterial.new()
	m.shader = GRAIN_SHADER
	m.set_shader_parameter("felt_color", felt)
	m.set_shader_parameter("line_color", felt.lightened(0.45))
	m.set_shader_parameter("grain", FELT_GRAIN)
	m.set_shader_parameter("blades", FELT_BLADES)
	m.set_shader_parameter("patches", FELT_PATCHES)
	_grain_mats[key] = m
	return m


## The one material for every felt surface of a hole: flat slabs, slope
## overlays, small floor and curved banks all share it, so tiles never differ
## in colour (Casey, 2026-12-12). A theme with a felt texture (style test B)
## keeps its textured material.
static func felt_material(theme: HoleTheme) -> Material:
	if theme.textures.has("felt"):
		return theme.material("felt")
	return grain_material(theme.palette.felt)


static func _felt_overlay(tile: Dictionary, wc: Vector3i, n: int, theme: HoleTheme) -> MeshInstance3D:
	var c := Vector2(wc.x, wc.z) * TileCatalog.CELL
	var half := TileCatalog.CELL / 2
	var step := TileCatalog.CELL / n
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(0)
	var vert := func(ix: int, iz: int) -> Variant:
		var p := c + Vector2(-half + ix * step, -half + iz * step)
		var h := HoleLayout.floor_height(tile, p)
		if is_nan(h):
			return null
		return Vector3(p.x, h + 0.002, p.y)
	for iz in n:
		for ix in n:
			var mid_h := HoleLayout.floor_height(tile, c + Vector2(-half + (ix + 0.5) * step, -half + (iz + 0.5) * step))
			var q: Array = [vert.call(ix, iz), vert.call(ix + 1, iz), vert.call(ix + 1, iz + 1), vert.call(ix, iz + 1)]
			if is_nan(mid_h) or q.has(null):
				continue
			for k in [0, 1, 2, 0, 2, 3]:
				st.add_vertex(q[k])
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.name = "FeltShape"
	mi.mesh = kept_mesh(st)
	mi.material_override = felt_material(theme)
	# 2 mm over the slab, which casts the same shadow: no extra shadow pass.
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


## Visual only: the grain overlay for a flat-topped but sloped cell (a ramp),
## 2 mm above it. null when the cell is level.
static func _slope_overlay(corners: Array, heights: Array[float], theme: HoleTheme) -> MeshInstance3D:
	var lo := INF
	var hi := -INF
	for h in heights:
		if is_nan(h):
			return null
		lo = minf(lo, h)
		hi = maxf(hi, h)
	if hi - lo < 1e-3:
		return null
	var v: Array[Vector3] = []
	for i in 4:
		v.append(Vector3(corners[i].x, heights[i] + 0.002, corners[i].y))
	# Front faces wind clockwise seen from above.
	if (v[1] - v[0]).cross(v[2] - v[0]).y > 0.0:
		v.reverse()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in [0, 1, 2, 0, 2, 3]:
		st.add_vertex(v[k])
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.name = "FeltSlope"
	mi.mesh = kept_mesh(st)
	mi.material_override = felt_material(theme)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


## Adds a quad wound so it faces away from `centre` (Godot front faces are clockwise).
static func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, centre: Vector3) -> void:
	var n := (b - a).cross(c - a)
	var out := (a + b + c + d) / 4.0 - centre
	if n.dot(out) > 0.0:
		var tmp := b
		b = d
		d = tmp
		n = -n
	st.set_normal(-n.normalized())
	for p in [a, b, c, a, c, d]:
		st.add_vertex(p)


## The floor point of a tile at (x, z) in hole metres.
static func _floor_point(tile: Dictionary, p: Vector2) -> Vector3:
	return Vector3(p.x, HoleLayout.floor_height(tile, p), p.y)


## Foundation stones (TileKit) under a tile side with no rail and nothing beyond.
static func _add_edge_base(root: Node3D, tile: Dictionary, s: Dictionary, bottom: float) -> void:
	var n := Vector2(TileCatalog.DIR_VEC[s.d])
	var half := TileCatalog.CELL / 2
	var mid := Vector2(s.cell.x, s.cell.z) * TileCatalog.CELL + n * half
	var tan := Vector2(-n.y, n.x) * half
	var a := _floor_point(tile, mid + tan)
	var b := _floor_point(tile, mid - tan)
	if not is_nan(a.y) and not is_nan(b.y):
		root.add_child(TileKit.base(a, b, Vector3(n.x, 0, n.y), bottom))


## Stones on the face of a step down onto the next tile (a ledge, the edge of
## a terrace), which was a bare dark slab.
static func _add_step_face(root: Node3D, data: HoleData, layout: HoleLayout, s: Dictionary) -> void:
	var n := Vector2(TileCatalog.DIR_VEC[s.d])
	var half := TileCatalog.CELL / 2
	var mid := Vector2(s.cell.x, s.cell.z) * TileCatalog.CELL + n * half
	var below := layout.tile_at_point(mid + n * 0.05)
	if below < 0 or below == s.tile:
		return
	var tan := Vector2(-n.y, n.x) * half
	var a := _floor_point(data.tiles[s.tile], mid + tan)
	var b := _floor_point(data.tiles[s.tile], mid - tan)
	var foot := HoleLayout.floor_height(data.tiles[below], mid + n * 0.05)
	if is_nan(a.y) or is_nan(b.y) or is_nan(foot) or minf(a.y, b.y) - foot < 0.2:
		return
	root.add_child(TileKit.base(a, b, Vector3(n.x, 0, n.y), foot))


## A rail from a to b (world XZ on its centre line), sitting on the tile's floor.
static func _add_wall(body: StaticBody3D, tile: Dictionary, a: Vector2, b: Vector2, theme: HoleTheme, shade := 0, thickness := WALL_THICKNESS, y_off := 0.0) -> void:
	var p0 := Vector3(a.x, HoleLayout.floor_height(tile, a) + y_off, a.y)
	var p1 := Vector3(b.x, HoleLayout.floor_height(tile, b) + y_off, b.y)
	var sink := 0.05   # reaches a little below the floor so no gap shows on slopes
	var h := WALL_HEIGHT + sink
	var lift := 0.0
	if TileCatalog.get_def(tile.t).get("mesh", 1) > 1:
		# Shaped floor (hill against this rail, or a gap under it): a level
		# rail from below the lowest floor to WALL_HEIGHT above the highest.
		var lo := INF
		var hi := -INF
		for i in 21:
			var fh := HoleLayout.floor_height(tile, a.lerp(b, i / 20.0))
			if not is_nan(fh):
				lo = minf(lo, fh)
				hi = maxf(hi, fh)
		if lo == INF:
			lo = 0.0
			hi = 0.0
		p0.y = lo + y_off
		p1.y = lo + y_off
		h = hi - lo + WALL_HEIGHT + sink
		lift = hi - lo
	var x := (p1 - p0).normalized()
	var y := (Vector3.UP - x * x.dot(Vector3.UP)).normalized()
	var z := x.cross(y)
	var length := p0.distance_to(p1)
	var basis := Basis(x, y, z)
	var mid := (p0 + p1) / 2 + y * (WALL_HEIGHT + lift - sink) / 2
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(length, h, thickness)
	cs.shape = shape
	cs.transform = Transform3D(basis, mid)
	body.add_child(cs)
	if theme.tile_kit:
		body.add_child(TileKit.rail(Transform3D(basis, (p0 + p1) / 2), length, thickness, lift))
		body.add_child(TileKit.shadow_box(Vector3(length, h, thickness), cs.transform))
		return
	# Visual: two or three chunky stone blocks per rail, with small gaps and a
	# little height wobble so it looks hand-laid.
	var blocks := maxi(1, roundi(length / 0.7))
	var gap := 0.025
	var seg := length / blocks
	for i in blocks:
		var seed_v := absi(hash(Vector3i(roundi(p0.x * 10 + i), roundi(p0.y * 10), roundi(p0.z * 10))))
		var wobble := (seed_v % 7) * 0.004
		var mi := MeshInstance3D.new()
		mi.set_meta("piece", "RailBlock")
		var bm := BoxMesh.new()
		bm.size = Vector3(seg - gap, h + wobble, thickness)
		mi.mesh = bm
		var along := -length / 2 + seg * (i + 0.5)
		mi.transform = Transform3D(basis, mid + x * along + y * wobble / 2)
		mi.material_override = theme.rail_material((seed_v % 3) if shade == 0 else shade)
		body.add_child(mi)


## A thin rail along a sculpted square edge, from a to b (floor points on the
## edge line), set inside the square by its thickness and following the slope.
static func _add_thin_rail(body: StaticBody3D, a: Vector3, b: Vector3, inward: Vector2, theme: HoleTheme) -> void:
	var t := Sculpt.RAIL_THICKNESS
	var inn := Vector3(inward.x, 0, inward.y) * t
	var sink := 0.03
	var pts := PackedVector3Array()
	for p in [a, b]:
		for off in [Vector3.ZERO, inn]:
			pts.append(p + off + Vector3(0, -sink, 0))
			pts.append(p + off + Vector3(0, WALL_HEIGHT, 0))
	var cs := CollisionShape3D.new()
	var shape := ConvexPolygonShape3D.new()
	shape.points = pts
	cs.shape = shape
	body.add_child(cs)
	if theme.tile_kit:
		var half_in := inn / 2.0
		var line := TileKit.Line.new(PackedVector2Array([Vector2(a.x + half_in.x, a.z + half_in.z), Vector2(b.x + half_in.x, b.z + half_in.z)]), PackedFloat32Array([a.y, b.y]))
		for stones in TileKit.path_rail(line, t, WALL_HEIGHT):
			body.add_child(stones)
		return
	# Visual: the same eight corners as a box.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var centre := Vector3.ZERO
	for p in pts:
		centre += p / pts.size()
	# pts: a-out-bottom 0, a-out-top 1, a-in-bottom 2, a-in-top 3, b-out-bottom 4, b-out-top 5, b-in-bottom 6, b-in-top 7
	for f in [[0, 1, 5, 4], [2, 3, 7, 6], [1, 3, 7, 5], [0, 2, 6, 4], [0, 1, 3, 2], [4, 5, 7, 6]]:
		_quad(st, pts[f[0]], pts[f[1]], pts[f[2]], pts[f[3]], centre)
	var mi := MeshInstance3D.new()
	mi.mesh = kept_mesh(st)
	mi.material_override = theme.rail_material(2)
	body.add_child(mi)


## Square stone post where rails end or meet, turned `along` its rail. Visual
## only: the rails carry the collision, so it is as wide as the rail (a hair
## more, to cover its stones) and only stands a little higher (Casey,
## 2026-12-24: a wider one hid where the ball hits).
const POST_PROUD := 0.003

static func _add_post(parent: Node3D, p: Vector2, floor_y: float, theme: HoleTheme, along := Vector2.RIGHT) -> void:
	var turn := Basis(Vector3.UP, -along.angle())
	if theme.tile_kit:
		parent.add_child(TileKit.post(Vector3(p.x, floor_y, p.y), turn))
		parent.add_child(TileKit.shadow_box(Vector3(WALL_THICKNESS, 0.23, WALL_THICKNESS), Transform3D(turn, Vector3(p.x, floor_y + 0.075, p.y))))
		return
	var mi := MeshInstance3D.new()
	mi.set_meta("piece", "Post")
	var bm := BoxMesh.new()
	var s := WALL_THICKNESS + POST_PROUD
	bm.size = Vector3(s, WALL_HEIGHT + 0.07, s)
	mi.mesh = bm
	mi.transform = Transform3D(turn, Vector3(p.x, floor_y + (WALL_HEIGHT + 0.07) / 2 - 0.03, p.y))
	mi.material_override = theme.post_material()
	parent.add_child(mi)


static func _build_cup(root: Node3D, cup: Vector3, theme: HoleTheme, floor_phys: PhysicsMaterial, tee := Vector3.INF) -> Area3D:
	# Cup bottom.
	var cup_body := StaticBody3D.new()
	cup_body.name = "Cup"
	cup_body.physics_material_override = floor_phys
	cup_body.position = cup + Vector3(0, -CUP_DEPTH, 0)
	root.add_child(cup_body)
	_add_box(cup_body, Vector3(CUP_RADIUS * 3, 0.02, CUP_RADIUS * 3), Transform3D(Basis.IDENTITY, Vector3(0, -0.01, 0)), theme.material("stone_dark", 1))

	# Area that decides "holed": the ball centre has to be below the lip.
	var sensor := Area3D.new()
	sensor.name = "CupSensor"
	sensor.monitoring = true
	sensor.collision_layer = 0
	sensor.collision_mask = 2   # the ball
	var sshape := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = CUP_RADIUS
	cyl.height = CUP_DEPTH - BALL_RADIUS * 1.5
	sshape.shape = cyl
	sensor.add_child(sshape)
	sensor.position = cup + Vector3(0, -CUP_DEPTH + cyl.height / 2, 0)
	root.add_child(sensor)

	# Brass rim so the cup reads from the tee (visual only).
	var rim := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = CUP_RADIUS
	tm.outer_radius = CUP_RADIUS + 0.014
	tm.rings = 32
	rim.mesh = tm
	rim.scale = Vector3(1, 0.25, 1)
	rim.position = cup + Vector3(0, 0.001, 0)
	rim.material_override = theme.material("gold")
	root.add_child(rim)

	var flag := build_flag(cup, theme, tee)
	flag.set_meta("flag", true)
	root.add_child(flag)
	sensor.set_meta("flag", flag)
	return sensor


## The flag (Casey, 2026-12-20: a slight viking theme, still plainly a
## mini-golf flag): the usual tall stick from the cup with a pennant near the
## top, but the stick is dark wood with gold bands and a gold spearhead, and
## the pennant is a swallow-tailed crimson banner (like the mead hall's) with
## a gold hoist band, gold edges and a gold sun cross, rippled as if in wind.
const FLAG_POLE_HEIGHT := 1.2
const FLAG_POLE_RADIUS := 0.0065
const FLAG_HOIST := 0.17      # pennant height at the pole
const FLAG_LENGTH := 0.30     # pole to tail tips
const FLAG_NOTCH := 0.085     # depth of the swallow tail
const FLAG_TOP := 1.11        # top edge of the pennant above the cup floor line
const FLAG_RED := Color("#B32A2A")
const FLAG_ASH := Color("#EDE3CF")


## `tee`: the pennant turns its face that way, so it reads from the tee.
static func build_flag(cup: Vector3, theme: HoleTheme, tee := Vector3.INF) -> Node3D:
	var flag := Node3D.new()
	flag.name = "Flag"
	flag.position = cup
	var d := (tee - cup) * Vector3(1, 0, 1) if tee != Vector3.INF else Vector3.ZERO
	if d.length() > 0.01:
		flag.rotation.y = atan2(d.x, d.z)
	var base := -CUP_DEPTH
	var gold := theme.material("gold")
	# Pale ash, so the stick still reads from the tee as the old gold one did.
	var wood := StandardMaterial3D.new()
	wood.albedo_color = FLAG_ASH
	wood.roughness = 0.7
	var pole := MeshInstance3D.new()
	pole.name = "Pole"
	var pm := CylinderMesh.new()
	pm.top_radius = FLAG_POLE_RADIUS
	pm.bottom_radius = FLAG_POLE_RADIUS
	pm.height = FLAG_POLE_HEIGHT
	pm.radial_segments = 10
	pm.rings = 1
	pole.mesh = pm
	pole.position = Vector3(0, base + FLAG_POLE_HEIGHT / 2.0, 0)
	pole.material_override = wood
	flag.add_child(pole)
	# Gold bands up the stick (one just above the floor, so it reads at the cup).
	var bm := CylinderMesh.new()
	bm.top_radius = FLAG_POLE_RADIUS + 0.003
	bm.bottom_radius = FLAG_POLE_RADIUS + 0.003
	bm.height = 0.014
	bm.radial_segments = 10
	bm.rings = 1
	for y in [CUP_DEPTH + 0.03, 0.42, 0.74, FLAG_TOP - FLAG_HOIST - 0.02]:
		var band := MeshInstance3D.new()
		band.name = "Band"
		band.mesh = bm
		band.position = Vector3(0, base + y, 0)
		band.material_override = gold
		flag.add_child(band)
	# Spearhead finial: a collar and a leaf-shaped point.
	var tip := MeshInstance3D.new()
	tip.name = "Spearhead"
	var tm := CylinderMesh.new()
	tm.top_radius = 0.0
	tm.bottom_radius = 0.013
	tm.height = 0.05
	tm.radial_segments = 4   # a flat-sided blade, low poly like the props
	tm.rings = 1
	tip.mesh = tm
	tip.position = Vector3(0, base + FLAG_POLE_HEIGHT + 0.033, 0)
	tip.material_override = gold
	flag.add_child(tip)
	var collar := MeshInstance3D.new()
	collar.name = "Collar"
	var colm := CylinderMesh.new()
	colm.top_radius = 0.013
	colm.bottom_radius = FLAG_POLE_RADIUS + 0.002
	colm.height = 0.016
	colm.radial_segments = 4
	colm.rings = 1
	collar.mesh = colm
	collar.position = Vector3(0, base + FLAG_POLE_HEIGHT, 0)
	collar.material_override = gold
	flag.add_child(collar)
	var cloth := MeshInstance3D.new()
	cloth.name = "Pennant"
	cloth.mesh = _pennant_mesh()
	cloth.position = Vector3(FLAG_POLE_RADIUS, base + FLAG_TOP - FLAG_HOIST / 2.0, 0)
	cloth.material_override = _pennant_material(theme)
	cloth.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
	flag.add_child(cloth)
	return flag


## Where a point (x along the fly from the hoist, y from the middle) of the
## pennant sits once rippled: a wave that grows toward the tails and a little
## droop at the far end.
static func pennant_point(x: float, y: float) -> Vector3:
	var u := x / FLAG_LENGTH
	var z := 0.022 * sin(u * TAU * 0.85 + 0.6) * u
	return Vector3(x, y - 0.018 * u * u, z)


## The swallow-tailed pennant as a grid, UVs over its bounding box (x across
## the length, y across the height), for the painted texture.
static func _pennant_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var cols := 12
	var h := FLAG_HOIST / 2.0
	var notch_from := FLAG_LENGTH - FLAG_NOTCH
	# Two halves (top, bottom), each a strip of columns between its outer edge
	# and the middle, or the notch line where the tails part.
	for side in [1.0, -1.0]:
		for i in cols:
			var xs := [FLAG_LENGTH * i / cols, FLAG_LENGTH * (i + 1) / cols]
			var quad := []
			for x in xs:
				var inner := maxf(0.0, (x - notch_from) / FLAG_NOTCH) * h
				quad.append([x, side * inner])
				quad.append([x, side * h])
			# quad: a_in, a_out, b_in, b_out
			var tris := [[0, 1, 3], [0, 3, 2]] if side > 0 else [[0, 3, 1], [0, 2, 3]]
			for t in tris:
				for k in t:
					var x: float = quad[k][0]
					var y: float = quad[k][1]
					st.set_uv(Vector2(x / FLAG_LENGTH, 0.5 - y / FLAG_HOIST))
					st.add_vertex(pennant_point(x, y))
	st.generate_normals()
	return st.commit()


## The pennant's paint: crimson, a gold band at the hoist, gold edges along
## the top and bottom, and a gold sun cross (a ring with a cross, an old
## Norse sign) in the middle of the field. Made once per theme.
static func _pennant_material(theme: HoleTheme) -> StandardMaterial3D:
	var key := "_pennant"
	if theme.has_meta(key):
		return theme.get_meta(key)
	var w := 192
	var hh := 108
	var img := Image.create(w, hh, false, Image.FORMAT_RGBA8)
	var red := FLAG_RED
	var gold: Color = theme.palette.get("gold", Color("#E8B83C"))
	img.fill(red)
	img.fill_rect(Rect2i(0, 0, 22, hh), gold)               # hoist band
	img.fill_rect(Rect2i(22, 0, 3, hh), red.darkened(0.35))  # its stitched seam
	img.fill_rect(Rect2i(0, 0, w, 6), gold)                  # top edge
	img.fill_rect(Rect2i(0, hh - 6, w, 6), gold)             # bottom edge
	var c := Vector2(78, hh / 2.0)
	for y in hh:
		for x in range(26, w):
			var d := Vector2(x + 0.5, y + 0.5).distance_to(c)
			var ring := d > 21.0 and d < 28.0
			var cross := d < 28.0 and (absf(x + 0.5 - c.x) < 3.5 or absf(y + 0.5 - c.y) < 3.5)
			if ring or cross:
				img.set_pixel(x, y, gold)
	img.generate_mipmaps()
	var m := StandardMaterial3D.new()
	m.albedo_texture = ImageTexture.create_from_image(img)
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.roughness = 0.85
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	theme.set_meta(key, m)
	return m


## The rune seal over a sealed hole's cup: a StaticBody3D on the floor
## layer whose thin disc collider tops out exactly at the floor, so the ball
## rolls over the cup as if it were floor, and a stone lid with a glowing
## purple rune ring (corruption colour: the enemies hold it shut). Kept out
## of merge_static so CombatPlay can open it (SEAL_OPEN_TIME).
const SEAL_RADIUS := CUP_RADIUS + 0.03
const SEAL_COLOR := Color(0.62, 0.3, 1.0)


## `plain`: felt and nothing else (the prank fight's cup, which is not to be
## seen until its present pops).
static func _build_seal(root: Node3D, cup: Vector3, theme: HoleTheme, floor_phys: PhysicsMaterial, plain := false) -> Node3D:
	var body := StaticBody3D.new()
	body.name = "CupSeal"
	body.collision_layer = 1 | FLOOR_LAYER
	body.physics_material_override = floor_phys
	body.position = cup
	body.set_meta("no_merge", true)
	root.add_child(body)
	var cs := CollisionShape3D.new()
	cs.name = "Shape"
	var shape := CylinderShape3D.new()
	shape.radius = SEAL_RADIUS
	shape.height = 0.04
	cs.shape = shape
	cs.position = Vector3(0, -shape.height / 2, 0)
	body.add_child(cs)
	var lid := MeshInstance3D.new()
	lid.name = "Lid"
	var lm := CylinderMesh.new()
	lm.top_radius = SEAL_RADIUS
	lm.bottom_radius = SEAL_RADIUS
	lm.height = 0.006
	lm.radial_segments = 24
	lm.rings = 1
	lid.mesh = lm
	lid.position = Vector3(0, 0.0005, 0)   # a hair over the felt so it never flickers
	lid.material_override = felt_material(theme) if plain else theme.material("stone_light", 1)
	lid.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF   # flat on the felt
	body.add_child(lid)
	if plain:
		return body
	var glow := StandardMaterial3D.new()
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow.albedo_color = SEAL_COLOR
	var ring := MeshInstance3D.new()
	ring.name = "Ring"
	var tm := TorusMesh.new()
	tm.inner_radius = SEAL_RADIUS * 0.55
	tm.outer_radius = SEAL_RADIUS * 0.72
	tm.rings = 24
	tm.ring_segments = 6
	ring.mesh = tm
	ring.scale = Vector3(1, 0.05, 1)
	ring.position = Vector3(0, 0.0045, 0)
	ring.material_override = glow
	var rune := Node3D.new()
	rune.add_child(ring)
	# A cross of rune strokes inside the ring.
	for k in 2:
		var bar := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(SEAL_RADIUS * 1.1, 0.001, 0.008)
		bar.mesh = bm
		bar.position = Vector3(0, 0.0042, 0)
		bar.rotation.y = PI / 4 + k * PI / 2
		bar.material_override = glow
		rune.add_child(bar)
	# One mesh, one draw.
	merge_static(rune)
	var drawn := rune.get_child(0) as MeshInstance3D
	rune.remove_child(drawn)
	rune.free()
	drawn.name = "Rune"
	drawn.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	body.add_child(drawn)
	return body


## A solid box. `looks` is drawn in place of the plain box (tile kit).
static func _add_box(body: Node3D, size: Vector3, xf: Transform3D, mat: Material, looks: MeshInstance3D = null) -> void:
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	cs.shape = shape
	cs.transform = xf
	body.add_child(cs)
	if looks:
		body.add_child(looks)
		return
	var mi := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	mi.mesh = mesh
	mi.transform = xf
	mi.material_override = mat
	body.add_child(mi)


## Quarter-circle rail across a corner of a curve tile. `corner` names the outer
## corner (e.g. "nw"); the arc is centred on the opposite (inner) corner, and
## its face meets the inner faces of the straight rails on the two walled
## edges, so a ball runs off a straight rail onto the curve without a step.
## Collision is one smooth trimesh strip (many short facets, no box joints to
## snag on).
const CURVE_SEGMENTS := 32

static func _add_curved_rail(body: StaticBody3D, tile: Dictionary, corner: String, theme: HoleTheme, bottom := INF) -> void:
	var sx := -1.0 if corner.contains("w") else 1.0
	var sz := -1.0 if corner.contains("n") else 1.0
	var arc := TileCatalog.curve_arc(TileCatalog.get_def(tile.t))
	var centre: Vector2 = arc.centre   # inner corner, local
	var r_out: float = arc.radius
	var r_in := r_out - WALL_THICKNESS
	var segments := CURVE_SEGMENTS * maxi(1, roundi(r_out / TileCatalog.CELL))
	var origin := Vector2(tile.x, tile.z) * TileCatalog.CELL
	var floor_y := HoleLayout.floor_height(tile, origin)
	var sink := 0.05
	var y0 := floor_y - sink
	var y1 := floor_y + WALL_HEIGHT
	# The arc sweeps from the outer corner's x side to its z side.
	var a0 := atan2(0.0, sx)          # pointing along +-x from the centre
	var a1 := atan2(sz, 0.0)          # pointing along +-z from the centre
	if absf(a1 - a0) > PI:
		a1 += TAU if a1 < a0 else -TAU
	var inner: Array[Vector3] = []
	var outer: Array[Vector3] = []
	for i in segments + 1:
		var a := lerpf(a0, a1, float(i) / segments)
		var dir := Vector2(cos(a), sin(a))
		var pi_ := origin + TileCatalog.rotate_point(centre + dir * r_in, tile.r)
		var po := origin + TileCatalog.rotate_point(centre + dir * r_out, tile.r)
		inner.append(Vector3(pi_.x, 0, pi_.y))
		outer.append(Vector3(po.x, 0, po.y))
	var faces := PackedVector3Array()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in segments:
		var i0 := inner[i]
		var i1 := inner[i + 1]
		var o0 := outer[i]
		var o1 := outer[i + 1]
		var quads := [
			[i0 + Vector3.UP * y0, i1 + Vector3.UP * y0, i1 + Vector3.UP * y1, i0 + Vector3.UP * y1],   # inner face
			[i0 + Vector3.UP * y1, i1 + Vector3.UP * y1, o1 + Vector3.UP * y1, o0 + Vector3.UP * y1],   # top
			[o0 + Vector3.UP * y1, o1 + Vector3.UP * y1, o1 + Vector3.UP * y0, o0 + Vector3.UP * y0],   # outer face
		]
		for q in quads:
			for tri in [[q[0], q[1], q[2]], [q[0], q[2], q[3]]]:
				faces.append_array(PackedVector3Array(tri))
				for v in tri:
					st.add_vertex(v)
	var cs := CollisionShape3D.new()
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true   # winding differs by rotation; collide from both sides
	shape.set_faces(faces)
	cs.shape = shape
	body.add_child(cs)
	if theme.tile_kit:
		# The same arc in the hole's own frame (the tile's turn taken in).
		var wc := origin + TileCatalog.rotate_point(centre, tile.r)
		var from := Vector2(outer[0].x, outer[0].z) - wc
		var w0 := from.angle()
		var w1 := w0 + from.angle_to(Vector2(outer[segments].x, outer[segments].z) - wc)
		body.add_child(TileKit.arc_rail(wc, (r_in + r_out) / 2, w0, w1, floor_y))
		for i in 8:
			var am := w0 + (w1 - w0) * (i + 0.5) / 8.0
			var chord := absf(w1 - w0) / 8.0 * r_out
			var ad := Vector2(cos(am), sin(am))
			var ap := wc + ad * (r_in + r_out) / 2
			body.add_child(TileKit.shadow_box(Vector3(chord, WALL_HEIGHT + sink, WALL_THICKNESS - 0.03),
					Transform3D(Basis(Vector3(-ad.y, 0, ad.x), Vector3.UP, Vector3(-ad.x, 0, -ad.y)), Vector3(ap.x, (y0 + y1) / 2, ap.y))))
		if bottom != INF:
			body.add_child(TileKit.arc_base(wc, r_out, w0, w1, floor_y, bottom))
		return
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.set_meta("piece", "RailBlock")
	mi.mesh = kept_mesh(st)
	# Triangle winding flips with the tile's rotation, so draw both sides.
	var rail := theme.rail_material(1)
	if rail is BaseMaterial3D:
		rail = rail.duplicate()
		(rail as BaseMaterial3D).cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = rail   # (a themed rail shader draws both sides itself)
	body.add_child(mi)


## Wedge jump ramp. `pos` is the middle of its footprint on the floor; it
## climbs `height` over `run` towards local -Z, `width` across.
static func _add_kicker(body: StaticBody3D, pos: Vector3, r: int, width: float, height: float, run: float, theme: HoleTheme) -> void:
	var w := width / 2
	var l := run / 2
	# The slope runs on below the floor so its front edge is buried. An edge
	# at floor level is what the ball meets first, and Jolt's contact
	# prediction treated it as a wall: a 2.75 m/s ball lost over half its speed.
	var sink := 0.03
	var front := l + sink * run / height
	var pts := PackedVector3Array([
		Vector3(-w, -sink, front), Vector3(w, -sink, front),  # buried front edge
		Vector3(-w, -sink, -l), Vector3(w, -sink, -l),        # back, under the floor
		Vector3(-w, height, -l), Vector3(w, height, -l),      # high back edge
	])
	var xf := Transform3D(Basis(Vector3.UP, deg_to_rad(r)), pos)
	var cs := CollisionShape3D.new()
	var shape := ConvexPolygonShape3D.new()
	shape.points = pts
	cs.shape = shape
	cs.transform = xf
	body.add_child(cs)
	if theme.tile_kit:
		body.add_child(TileKit.kicker(pts, xf))
		_add_kicker_lip(body, xf, width, height, l, theme)
		return
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var tris := [
		[0, 4, 1], [1, 4, 5],     # slope
		[2, 3, 4], [3, 5, 4],     # back
		[0, 2, 4], [1, 5, 3],     # sides
	]
	for t in tris:
		for i in t:
			st.add_vertex(pts[i])
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.mesh = kept_mesh(st)
	mi.transform = xf
	var kmat: BaseMaterial3D = theme.material("stone_dark").duplicate()
	kmat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = kmat
	body.add_child(mi)
	_add_kicker_lip(body, xf, width, height, l, theme)


## A bright stripe along the lip so the kicker reads from the tee.
static func _add_kicker_lip(body: StaticBody3D, xf: Transform3D, width: float, height: float, l: float, theme: HoleTheme) -> void:
	var lip := MeshInstance3D.new()
	var lm := BoxMesh.new()
	lm.size = Vector3(width, 0.01, 0.03)
	lip.mesh = lm
	lip.transform = xf.translated_local(Vector3(0, height - 0.002, -l + 0.015))
	lip.material_override = theme.material("accent")
	body.add_child(lip)


## Thin rail-material shells just outside a kicker's back and sides (on the
## rails' body), so only the slope keeps the kicker's no-bounce material. They
## stop KICKER_SKIN_DROP below the lip and the slope, so a ball rolling up or
## off the lip never touches them.
const KICKER_SKIN := 0.01
const KICKER_SKIN_DROP := 0.01

static func _add_kicker_skins(body: StaticBody3D, pos: Vector3, r: int, width: float, height: float, run: float) -> void:
	var w := width / 2
	var l := run / 2
	var sink := 0.03
	var front := l + sink * run / height
	var top := height - KICKER_SKIN_DROP
	var xf := Transform3D(Basis(Vector3.UP, deg_to_rad(r)), pos)
	# Back. Its top slopes steeply down away from the lip (3 in 1), so the
	# ball's crest probe (ball.gd) never takes it for floor just past the lip
	# and folds a jump flat.
	var back := CollisionShape3D.new()
	var bs := ConvexPolygonShape3D.new()
	var bpts := PackedVector3Array()
	for x in [-w - KICKER_SKIN, w + KICKER_SKIN]:
		bpts.append(Vector3(x, -sink, -l))
		bpts.append(Vector3(x, -sink, -l - KICKER_SKIN))
		bpts.append(Vector3(x, top, -l))
		bpts.append(Vector3(x, top - 3 * KICKER_SKIN, -l - KICKER_SKIN))
	bs.points = bpts
	back.shape = bs
	back.transform = xf
	back.name = "KickerBack"
	body.add_child(back, true)
	# Sides: the wedge's profile, lowered KICKER_SKIN_DROP under the slope.
	var foot := front - KICKER_SKIN_DROP * (front + l) / (height + sink)
	for sx in [-1.0, 1.0]:
		var pts := PackedVector3Array()
		for x in [sx * w, sx * (w + KICKER_SKIN)]:
			pts.append(Vector3(x, -sink, foot))
			pts.append(Vector3(x, -sink, -l))
			pts.append(Vector3(x, top, -l))
		var side := CollisionShape3D.new()
		var ss := ConvexPolygonShape3D.new()
		ss.points = pts
		side.shape = ss
		side.transform = xf
		side.name = "KickerSide"
		body.add_child(side, true)


## Ends of a tile wall [a, b] (local) that stand clear of the tile's edge,
## where they get a post; ends against the outside rails need none.
static func wall_posts(w: Array) -> Array[Vector2]:
	var out: Array[Vector2] = []
	var lim := TileCatalog.CELL / 2 - WALL_THICKNESS
	for e in w:
		var v: Vector2 = e
		if absf(v.x) < lim - 0.05 and absf(v.y) < lim - 0.05:
			out.append(v)
	return out


## Spike pit dressing for one hole rect (local metres) of a tile: a red rim
## flush with the felt so it reads from the tee, and spikes 40 cm down.
static func _add_pit_dressing(root: Node3D, tile: Dictionary, rect: Rect2, theme: HoleTheme) -> void:
	var c := HoleData.cell_center(tile.x, tile.y, tile.z)
	var turn := deg_to_rad(tile.r)
	var at := func(local: Vector3) -> Vector3: return c + local.rotated(Vector3.UP, turn)
	if theme.tile_kit:
		root.add_child(TileKit.pit(rect, at))
		return
	var mid := rect.get_center()
	var hx := rect.size.x / 2
	var hz := rect.size.y / 2
	for i in 4:
		var rim := MeshInstance3D.new()
		var bm := BoxMesh.new()
		var along_x := i % 2 == 0
		bm.size = Vector3((rect.size.x if along_x else rect.size.y) + 0.08, 0.006, 0.04)
		rim.mesh = bm
		var side := Vector3(0, 0, hz + 0.02) if i == 0 else Vector3(hx + 0.02, 0, 0) if i == 1 else Vector3(0, 0, -hz - 0.02) if i == 2 else Vector3(-hx - 0.02, 0, 0)
		rim.position = at.call(Vector3(mid.x, 0.001, mid.y) + side)
		rim.rotation.y = turn + (0.0 if along_x else PI / 2)
		rim.material_override = theme.material("danger")
		root.add_child(rim)
	# A bed of spikes 40 cm down, about one every 20 cm.
	var spike := CylinderMesh.new()
	spike.top_radius = 0.0
	spike.bottom_radius = 0.05
	spike.height = 0.22
	spike.radial_segments = 5
	var nx := maxi(1, roundi(rect.size.x / 0.2))
	var nz := maxi(1, roundi(rect.size.y / 0.2))
	for ix in nx:
		for iz in nz:
			var mi := MeshInstance3D.new()
			mi.mesh = spike
			var jitter := Vector3(((ix * 7 + iz * 3) % 5 - 2) * 0.01, 0, ((ix * 3 + iz * 5) % 5 - 2) * 0.01)
			mi.position = at.call(Vector3(rect.position.x + (ix + 0.5) * rect.size.x / nx, -0.4, rect.position.y + (iz + 0.5) * rect.size.y / nz) + jitter)
			mi.material_override = theme.material("stone_dark")
			root.add_child(mi)
	var bed := MeshInstance3D.new()
	var bb := BoxMesh.new()
	bb.size = Vector3(rect.size.x, 0.02, rect.size.y)
	bed.mesh = bb
	bed.position = at.call(Vector3(mid.x, -0.52, mid.y))
	bed.rotation.y = turn
	bed.material_override = theme.material("danger", 1)
	root.add_child(bed)


static func _add_rock(body: StaticBody3D, pos: Vector3, radius: float, r: int, theme: HoleTheme, height := 0.0, stand := {}) -> void:
	var cs := CollisionShape3D.new()
	var shape := CylinderShape3D.new()
	shape.radius = radius * 0.9
	shape.height = 0.16
	cs.shape = shape
	cs.position = pos + Vector3.UP * 0.08
	body.add_child(cs)
	if theme.tile_kit and not stand.is_empty():
		# A boss fight's cover: as wide as its shelter, on the same foot.
		var wide := float(stand.width)
		body.add_child(TileKit.cover(height <= 0.0, wide, height if height > 0.0 else wide * 0.62, shape.radius,
				Basis.looking_at(stand.way), pos))
		return
	if theme.tile_kit:
		var foot := Transform3D(Basis(Vector3.UP, deg_to_rad(r) + float(absi(hash(Vector3i((pos * 100.0).round()))) % 7)), pos)
		if height > 0.0:
			body.add_child(TileKit.scaled("tile_menhir", Vector3(radius, height, radius), foot))
		else:
			body.add_child(TileKit.scaled("tile_rock_a" if absi(hash(Vector3i((pos * 100.0).round()))) % 2 else "tile_rock_b", Vector3(radius, radius * 1.05, radius), foot))
		return
	# Visual: a squashed low-poly sphere with its top vertices nudged, so
	# every rock looks a little different.
	# A standing stone (`height`) is a rough block as wide at its foot as in
	# its middle (Casey 2026-12-18), its top rounded off.
	var arrays: Array
	if height > 0.0:
		var cm := CylinderMesh.new()
		cm.bottom_radius = radius
		cm.top_radius = radius * 0.8
		cm.height = height
		cm.radial_segments = 6
		cm.rings = 3
		arrays = cm.get_mesh_arrays()
	else:
		var sm := SphereMesh.new()
		sm.radius = radius
		sm.height = radius * 1.2
		sm.radial_segments = 7
		sm.rings = 4
		arrays = sm.get_mesh_arrays()
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var seed_v := absi(hash(Vector3i(roundi(pos.x * 100), roundi(pos.y * 100), roundi(pos.z * 100))))
	for i in verts.size():
		var v := verts[i]
		var k := float((seed_v / (i + 1) + i * 7) % 11) / 11.0
		if height > 0.0:
			# Rough sides; the foot stays on the floor, the top is domed.
			var top := v.y > height * 0.49
			v.x *= 0.9 + 0.2 * k
			v.z *= 0.9 + 0.2 * k
			if top:
				v.y += height * 0.06 * k
				v.x *= 0.85
				v.z *= 0.85
			verts[i] = v
		else:
			verts[i] = v * (0.85 + 0.3 * k)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = null
	var st := SurfaceTool.new()
	st.create_from_arrays(arrays)
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.mesh = kept_mesh(st)
	mi.position = pos + Vector3.UP * (height * 0.5 - 0.02 if height > 0.0 else radius * 0.35)
	mi.rotation.y = deg_to_rad(r)
	mi.material_override = theme.material("stone_dark" if height > 0.0 else "stone_light", 2)
	body.add_child(mi)


## Crypt props (2026-12-03). Bumpers go on the rails' body, so they bounce
## like rails (70%); the plank is its own solid body with the felt's
## friction, so the ball rolls up over its edge and along it; candles, skull, bones and
## the sleeping skeleton are decoration only; the crypt niche is a solid wall block.
const PLANK_SINK := 0.025   # a plank on the floor sits this far into it (1.5 cm proud)
static func _add_prop(type: String, walls: StaticBody3D, root: Node3D, pos: Vector3, r: int, params: Dictionary, theme: HoleTheme, floor_phys: PhysicsMaterial, stand := {}) -> void:
	var turn := Basis(Vector3.UP, deg_to_rad(r))
	var mesh_at := func(parent: Node3D, mesh: Mesh, xf: Transform3D, role: String, shade := 0) -> void:
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.transform = xf
		mi.material_override = theme.material(role, shade)
		parent.add_child(mi)
	var box := func(size: Vector3) -> BoxMesh:
		var bm := BoxMesh.new()
		bm.size = size
		return bm
	var cyl := func(rad: float, h: float, top := -1.0, sides := 16) -> CylinderMesh:
		var cm := CylinderMesh.new()
		cm.top_radius = rad if top < 0.0 else top
		cm.bottom_radius = rad
		cm.height = h
		cm.radial_segments = sides
		return cm
	match type:
		"plank":
			var sz: Array = params.get("size", [1.2, 0.04, 0.22])
			var size := Vector3(float(sz[0]), float(sz[1]), float(sz[2]))
			var body := StaticBody3D.new()
			body.name = "Plank"
			# Solid (layer 1) only: on the floor layer the ball's floor-face
			# bounce took its 1.5 cm edge for a wall and sent the ball back.
			body.collision_layer = 1
			body.physics_material_override = floor_phys
			root.add_child(body)
			var centre := pos + Vector3(0, size.y / 2 - (PLANK_SINK if not params.has("base") else 0.0), 0)
			# Its long sides are bevelled (1 in 3) so a ball crossing it rolls
			# up and over; a square 1.5 cm edge stopped it dead (no-bounce felt).
			var hx := size.x / 2
			var hz := size.z / 2
			var hy := size.y / 2
			var flare := size.y * 3.0
			var pts := PackedVector3Array([
				Vector3(-hx, hy, -hz), Vector3(hx, hy, -hz), Vector3(hx, hy, hz), Vector3(-hx, hy, hz),
				Vector3(-hx, -hy, -hz - flare), Vector3(hx, -hy, -hz - flare), Vector3(hx, -hy, hz + flare), Vector3(-hx, -hy, hz + flare)])
			var cs := CollisionShape3D.new()
			var shape := ConvexPolygonShape3D.new()
			shape.points = pts
			cs.shape = shape
			cs.transform = Transform3D(turn, centre)
			body.add_child(cs)
			if theme.tile_kit:
				body.add_child(TileKit.plank(pts, cs.transform))
				return
			var st := SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			for f in [[0, 1, 2, 3], [3, 2, 6, 7], [1, 0, 4, 5], [0, 3, 7, 4], [2, 1, 5, 6]]:
				for tri in [[f[0], f[1], f[2]], [f[0], f[2], f[3]]]:
					for k in tri:
						st.add_vertex(pts[k])
			st.generate_normals()
			mesh_at.call(body, kept_mesh(st), Transform3D(turn, centre), "wood")
			# Two darker boards' seam and a nail at each end.
			mesh_at.call(body, box.call(Vector3(size.x, 0.002, 0.01)), Transform3D(turn, centre + turn * Vector3(0, size.y / 2, 0)), "wood_dark")
			for sx in [-1.0, 1.0]:
				mesh_at.call(body, box.call(Vector3(0.02, 0.003, 0.02)), Transform3D(turn, centre + turn * Vector3(sx * (size.x / 2 - 0.06), size.y / 2, size.z * 0.25)), "iron")
		"barrel":
			var rad := float(params.get("radius", 0.15))
			var h := rad * 2.0
			var cs := CollisionShape3D.new()
			var shape := CylinderShape3D.new()
			shape.radius = rad
			shape.height = h
			cs.shape = shape
			cs.position = pos + Vector3.UP * h / 2
			walls.add_child(cs)
			if theme.tile_kit:
				walls.add_child(TileKit.scaled("tile_barrel", Vector3.ONE * rad, Transform3D(turn, pos)))
				return
			mesh_at.call(walls, cyl.call(rad * 0.92, h, rad * 0.92), Transform3D(Basis.IDENTITY, cs.position), "wood")
			mesh_at.call(walls, cyl.call(rad, h * 0.5), Transform3D(Basis.IDENTITY, cs.position), "wood", 2)   # the bulge
			for y in [0.2, 0.8]:
				mesh_at.call(walls, cyl.call(rad * 0.96, 0.02), Transform3D(Basis.IDENTITY, pos + Vector3.UP * h * y), "iron")
			mesh_at.call(walls, cyl.call(rad * 0.8, 0.005), Transform3D(Basis.IDENTITY, pos + Vector3.UP * (h + 0.002)), "wood_dark")
		"anvil":
			# The Club Forge's bumper: an anvil on its block, its horn to local +X.
			var asz: Array = params.get("size", [0.42, 0.45, 0.36])
			var asize := Vector3(float(asz[0]), float(asz[1]), float(asz[2]))
			var acs := CollisionShape3D.new()
			var abs_ := BoxShape3D.new()
			abs_.size = asize
			acs.shape = abs_
			acs.transform = Transform3D(turn, pos + Vector3.UP * asize.y / 2)
			walls.add_child(acs)
			TileKit.use(theme)
			if not stand.is_empty():
				# A boss fight's cover: a broad anvil across the attack, as wide
				# as its shelter, on a block that is the box a ball hits.
				const PLINTH := 0.09
				walls.add_child(TileKit.block(Vector3(asize.x, PLINTH, asize.z), Transform3D(turn, pos)))
				var k := float(stand.width)
				walls.add_child(TileKit.scaled("cover_anvil", Vector3(k, 1.0, 1.0), Transform3D(Basis.looking_at(stand.way), pos + Vector3.UP * (PLINTH - 0.01))))
				return
			walls.add_child(TileKit.scaled("forge_anvil", asize / Vector3(0.62, 0.767, 0.56), Transform3D(turn, pos)))
		"crate":
			var sz: Array = params.get("size", [0.3, 0.3, 0.3])
			var size := Vector3(float(sz[0]), float(sz[1]), float(sz[2]))
			var xf := Transform3D(turn, pos + Vector3.UP * size.y / 2)
			var cs := CollisionShape3D.new()
			var bs := BoxShape3D.new()
			bs.size = size
			cs.shape = bs
			cs.transform = xf
			walls.add_child(cs)
			if theme.tile_kit:
				walls.add_child(TileKit.fitted("tile_crate", Vector3(0.3, 0.3, 0.3), size, Transform3D(turn, pos)))
				return
			mesh_at.call(walls, box.call(size), xf, "wood")
			# Darker edge battens and a diagonal brace on the two big faces.
			for sx in [-1.0, 1.0]:
				for sz2 in [-1.0, 1.0]:
					mesh_at.call(walls, box.call(Vector3(0.03, size.y + 0.004, 0.03)), xf.translated_local(Vector3(sx * (size.x / 2 - 0.013), 0, sz2 * (size.z / 2 - 0.013))), "wood_dark")
			for sz2 in [-1.0, 1.0]:
				var brace := Transform3D(Basis(Vector3.BACK, atan2(size.y, size.x)), Vector3(0, 0, sz2 * (size.z / 2 + 0.002)))
				mesh_at.call(walls, box.call(Vector3(Vector2(size.x, size.y).length() * 0.9, 0.025, 0.004)), xf * brace, "wood_dark")
		"urn":
			var rad := float(params.get("radius", 0.1))
			var cs := CollisionShape3D.new()
			var shape := CylinderShape3D.new()
			shape.radius = rad
			shape.height = rad * 2.4
			cs.shape = shape
			cs.position = pos + Vector3.UP * rad * 1.2
			walls.add_child(cs)
			if theme.tile_kit:
				walls.add_child(TileKit.scaled("tile_urn", Vector3.ONE * rad, Transform3D(turn, pos)))
				return
			var belly := SphereMesh.new()
			belly.radius = rad
			belly.height = rad * 1.8
			belly.radial_segments = 16
			belly.rings = 8
			mesh_at.call(walls, belly, Transform3D(Basis.IDENTITY, pos + Vector3.UP * rad * 0.95), "clay")
			mesh_at.call(walls, cyl.call(rad * 0.45, rad * 0.6, rad * 0.6), Transform3D(Basis.IDENTITY, pos + Vector3.UP * rad * 2.0), "clay", 1)
			mesh_at.call(walls, cyl.call(rad * 0.55, rad * 0.25), Transform3D(Basis.IDENTITY, pos + Vector3.UP * rad * 0.12), "clay", 1)
		"coffin":
			var sz: Array = params.get("size", [0.6, 0.14, 0.26])
			var size := Vector3(float(sz[0]), float(sz[1]), float(sz[2]))
			var xf := Transform3D(turn, pos + Vector3.UP * size.y / 2)
			var cs := CollisionShape3D.new()
			var bs := BoxShape3D.new()
			bs.size = size
			cs.shape = bs
			cs.transform = xf
			walls.add_child(cs)
			if theme.tile_kit:
				walls.add_child(TileKit.fitted("tile_coffin", Vector3(0.6, 0.14, 0.26), size, Transform3D(turn, pos)))
				return
			mesh_at.call(walls, box.call(size), xf, "wood_dark")
			mesh_at.call(walls, box.call(Vector3(size.x * 0.96, 0.02, size.z * 0.9)), xf.translated_local(Vector3(0, size.y / 2 + 0.01, 0)), "wood_dark", 2)
			# A gold cross on the lid.
			mesh_at.call(walls, box.call(Vector3(size.x * 0.45, 0.006, 0.025)), xf.translated_local(Vector3(0, size.y / 2 + 0.022, 0)), "gold")
			mesh_at.call(walls, box.call(Vector3(0.025, 0.006, size.z * 0.5)), xf.translated_local(Vector3(-size.x * 0.08, size.y / 2 + 0.022, 0)), "gold")
		"candles":
			# Three church candles of different heights, flames unshaded (no light).
			if theme.tile_kit:
				var wax := TileKit.scaled("tile_candles", Vector3.ONE, Transform3D(turn, pos))
				wax.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				root.add_child(wax)
				return
			for c in [[Vector3(0, 0, 0), 0.12], [Vector3(0.06, 0, 0.04), 0.08], [Vector3(-0.05, 0, 0.05), 0.06]]:
				var at: Vector3 = pos + turn * (c[0] as Vector3)
				var hh: float = c[1]
				mesh_at.call(root, cyl.call(0.02, hh, -1.0, 10), Transform3D(Basis.IDENTITY, at + Vector3.UP * hh / 2), "wax")
				var flame := SphereMesh.new()
				flame.radius = 0.012
				flame.height = 0.035
				flame.radial_segments = 8
				flame.rings = 4
				mesh_at.call(root, flame, Transform3D(Basis.IDENTITY, at + Vector3.UP * (hh + 0.018)), "torch")
		"skull", "bones", "skeleton", "crypt_niche", "bridge":
			# Palette low-poly bone props (CryptProps, 2026-12-12) and the
			# Blender bridge: one palette mesh each, folded into the hole's
			# palette surface by merge_static.
			var pm := PaletteMesher.new(hash(Vector3i((pos * 100.0).round())))
			var at := Transform3D.IDENTITY
			match type:
				"skull":
					CryptProps.floor_skull(pm, at, 0.15)
				"bones":
					for b in [[Vector3(0, 0, 0), 30.0, 0.22], [Vector3(0.03, 0, 0.05), -50.0, 0.16], [Vector3(-0.06, 0.02, -0.03), 100.0, 0.12]]:
						CryptProps.floor_bone(pm, Transform3D(Basis(Vector3.UP, deg_to_rad(b[1])), b[0]), b[2])
				"skeleton":
					CryptProps.sleeping_skeleton(pm, at)
				"bridge":
					# Made 10 x 1.5 m (tools/blender/course_props.py), stretched to fit.
					var s := Vector3(float(params.get("width", 1.5)) / 1.5, 1.0, float(params.get("length", 10.0)) / 10.0)
					if not pm.model(Transform3D(Basis.from_scale(s), Vector3.ZERO), "course_bridge_arch" if float(params.get("arch", 0.0)) > 0.0 else "course_bridge_flat"):
						return
				"crypt_niche":
					# Faces +z at r = 0 (towards a tee south of it); solid like a wall.
					at = Transform3D(Basis(Vector3.UP, PI), Vector3.ZERO)
					CryptProps.wall_niche(pm, at, true)
					var cs := CollisionShape3D.new()
					var bs := BoxShape3D.new()
					bs.size = CryptProps.NICHE_SIZE
					cs.shape = bs
					cs.transform = Transform3D(turn, pos + Vector3.UP * CryptProps.NICHE_SIZE.y / 2)
					walls.add_child(cs)
			var arrays := pm.commit()
			var mesh := ArrayMesh.new()
			var kept := []
			for surf in [["main", PaletteMesher.MAT_PATH], ["glow", PaletteMesher.GLOW_PATH]]:
				if (arrays[surf[0]] as Array).is_empty():
					continue
				mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays[surf[0]])
				mesh.surface_set_material(mesh.get_surface_count() - 1, load(surf[1]))
				kept.append(arrays[surf[0]])
			mesh.set_meta(ARRAYS_META, kept)
			var mi := MeshInstance3D.new()
			mi.name = type.capitalize().replace(" ", "")
			mi.mesh = mesh
			mi.transform = Transform3D(turn, pos)
			(walls if type == "crypt_niche" else root).add_child(mi)


static func _add_pillar(body: StaticBody3D, pos: Vector3, radius: float, height: float, theme: HoleTheme) -> void:
	var cs := CollisionShape3D.new()
	var shape := CylinderShape3D.new()
	shape.radius = radius
	shape.height = height
	cs.shape = shape
	cs.position = pos + Vector3.UP * height / 2
	body.add_child(cs)
	if theme.tile_kit:
		body.add_child(TileKit.scaled("tile_pillar", Vector3(radius, height, radius), Transform3D(Basis.IDENTITY, pos)))
		return
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = radius
	cm.bottom_radius = radius
	cm.height = height
	cm.radial_segments = 32
	mi.mesh = cm
	mi.position = cs.position
	mi.material_override = theme.material("stone_dark")
	body.add_child(mi)
