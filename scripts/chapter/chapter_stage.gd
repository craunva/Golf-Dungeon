class_name ChapterStage
extends Node3D
## The part of a chapter (ChapterLayout) that is built: the hole being played,
## the next one (seen across the gap, and where the walkway leads), and the
## one just left until the party putts on the new hole. Everything else is
## not in the tree, so a 9-hole chapter costs about two holes of draw calls
## and nodes (Quest 2). main.gd owns one in a connected run.
##
## Holes are built by HoleBuilder exactly as single holes are, each under its
## own root; their data is already in world space (ChapterLayout.shifted).
## Walkways are plain stone paths with a gold guide line (build_walkway); the
## theme gives their materials, so a dungeon theme can dress them later.
## They are laid only between holes with no scenery round them (needs_walkway).

## Physics layer 4: walkway floors. Only the VR player's floor-follow looks
## at it; the ball, its floor probes and combat zones never touch it, so a
## ball falling off a hole cannot land on a walkway and zones never spill.
const WALK_LAYER := 8
## Walkway width (a lane is 2 m between its rails).
const WALK_WIDTH := 1.4
const WALK_THICKNESS := 0.3
## Torch lights only burn on the hole being played (Quest 2: few lights).
const LIGHT_ONLY_ACTIVE := true

var layout: ChapterLayout
var theme: HoleTheme
## Hole being played.
var active := -1
## index -> what HoleBuilder.build returned (root, cup_sensor, cups, enemies, pickups)
var built := {}
## index of the hole a walkway leads to -> its Node3D
var walks := {}
## Generated scenery in the tree (MoundBuilder nodes), by plan id.
var scenery_nodes := {}
## Inside (0) or outside (1) a mound, eased (the room mood blends).
var _outside := -1.0


## Make hole `i` the one being played: build it and the next one (and the
## walkway between) if missing, keep the hole just left and its walkway, free
## anything older. Returns hole i's build result.
func show_hole(i: int) -> Dictionary:
	active = i
	# A chapter in two places (ChapterLayout.block_theme): only the side
	# being played is shown, and no walkway joins the two.
	for k in built.keys():
		if k < i - 1 or k > i + 1 or not layout.same_side(k, i):
			_free_hole(k)
	for k in walks.keys():
		if k < i or k > i + 1 or not layout.same_side(k, i):
			_free_walk(k)
	for k in [i, i + 1]:
		if not layout.same_side(k, i):
			continue
		if not built.has(k) and layout.hole(k) != null:
			_build_hole(k)
		if not walks.has(k) and needs_walkway(k) and (k > i or built.has(k - 1)):
			var w := build_walkway(layout.connector_to(k), theme_for(k))
			w.name = "Walk%d" % k
			add_child(w)
			walks[k] = w
	_sync_scenery(i - 1)
	_sync_lids()
	_sync_shadows()
	_sync_glimpse()
	_set_lights()
	return built.get(i, {})


## Is a stone walkway laid to hole `k`? Only where nothing else is underfoot:
## when generated or hand-built scenery stands round both holes (mounds,
## the surface between them, the back nine's course), its own ground is the
## way over and no path is laid (Casey, 2026-12-19: the grey path looked bad
## and hid the scenery). Plain connected runs still get one, since the gap
## between their holes is empty.
func needs_walkway(k: int) -> bool:
	if layout.connector_to(k).is_empty() or not layout.same_side(k - 1, k):
		return false
	return not (_in_scenery(k - 1) and _in_scenery(k))


func _in_scenery(k: int) -> bool:
	for e in layout.scenery:
		if String(e.kind) == "reef":
			continue   # floating rocks: the walkway is the gangway between them
		if (e.holes as Array).any(func(h): return int(h) == k):
			return true
	return false


## The party has started the new hole: the one behind and its walkway go.
func drop_behind() -> void:
	for k in built.keys():
		if k < active:
			_free_hole(k)
	for k in walks.keys():
		if k <= active:
			_free_walk(k)
	_sync_scenery(active)
	_sync_lids()
	_sync_shadows()


## A forest chapter shows three greens at once under the open sky, and every
## shadow caster is drawn again in each shadow pass: only the green being
## played casts shadows (measured 2026-12-20: up to 180 draws a view with
## all three casting). The others' shadows are too far off to miss.
func _sync_shadows() -> void:
	if not layout.forest:
		return
	for k in built:
		var holder := built[k].holder as Node
		if not is_instance_valid(holder):
			continue
		var on: bool = k == active
		if bool(holder.get_meta("shadows", true)) == on:
			continue
		holder.set_meta("shadows", on)
		for g in holder.find_children("*", "GeometryInstance3D", true, false):
			var gi := g as GeometryInstance3D
			if not gi.has_meta("cast0"):
				gi.set_meta("cast0", gi.cast_shadow)
			gi.cast_shadow = (int(gi.get_meta("cast0")) if on else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF) as GeometryInstance3D.ShadowCastingSetting


## A forest entry lays snow over the spot of the hole after its own; it
## shows only while that hole is not built (its green has cups and pits the
## ground would show in).
## Cells from a green within which an earlier hole's snow stays standing
## (the clearing and its ridge of pines).
const FOREST_KEEP := 8
var _near_cache := {}


func _forest_near(e: Dictionary, i: int, reach := FOREST_KEEP) -> bool:
	var key := "%s:%d:%d" % [e.id, i, reach]
	if not _near_cache.has(key):
		var cells: Array = layout.placements[i].get("cells", []) if i < layout.placements.size() else []
		_near_cache[key] = ForestPlan.near(e, cells, reach)
	return _near_cache[key]


## Further back than FOREST_KEEP an earlier hole's forest goes, but flat snow
## stays in its place (ForestBuilder.far_snow, one small mesh an entry) out
## to FOREST_FAR cells, so no dark pit shows behind the golfers.
const FOREST_FAR := 24
var far_nodes := {}   # entry id -> MeshInstance3D


func _sync_far(want: Dictionary) -> void:
	if not layout.forest:
		return
	for e in layout.scenery:
		if String(e.kind) != "forest":
			continue
		var show: bool = not want.has(e.id) and int(e.index) < active and _forest_near(e, active, FOREST_FAR)
		if show and not far_nodes.has(e.id):
			var mi := MeshInstance3D.new()
			mi.name = "Far_%s" % e.id
			mi.mesh = PaletteMesher.make_mesh(ForestBuilder.far_snow(e))
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(mi)
			far_nodes[e.id] = mi
		if far_nodes.has(e.id):
			(far_nodes[e.id] as Node3D).visible = show


func _sync_lids() -> void:
	for id in scenery_nodes:
		for lid_name in ["Lid", "LidOwn"]:
			var lid := (scenery_nodes[id] as Node).get_node_or_null(lid_name) as Node3D
			if lid:
				lid.visible = not built.has(int(lid.get_meta("hole", -1)))


## Holly Haven far off through the trees, from the sixth hole of a forest
## chapter on (ForestBuilder.village_glimpse): to the north, under the
## aurora, nearer at every hole, pushed further off if a hole stands there.
const GLIMPSE_FROM := 5
const GLIMPSE_FAR := 84.0
const GLIMPSE_NEAR := 48.0
var _glimpse: Node3D


## Wreck Reef (chapter 2): the far rocks all round, drawn about the hole being played.
var _reef_far: ReefFar

func _sync_reef_far() -> void:
	var h := layout.hole(active)
	if not layout.reef or h == null:
		return
	if layout.theme_of(active) != layout.theme:
		if _reef_far:
			_reef_far.visible = false   # up on the fleet: the reef is under the cloud
		return
	if _reef_far == null:
		var first := layout.hole(0)
		_reef_far = ReefFar.make(hash([layout.sources.get(0, ""), "far"]), first.min_floor_y() if first else h.min_floor_y())
		add_child(_reef_far)
	_reef_far.visible = true
	_reef_far.show_round(h.tee)


func _sync_glimpse() -> void:
	_sync_reef_far()
	var h := layout.hole(active)
	if not layout.forest or active < GLIMPSE_FROM or h == null:
		if _glimpse:
			_glimpse.visible = false
		return
	# On the boss's square the great tree is right there: only the far houses then.
	var tree := not PrankFight.is_prank(h)
	if _glimpse and bool(_glimpse.get_meta("tree", true)) != tree:
		_glimpse.queue_free()
		_glimpse = null
	if _glimpse == null:
		_glimpse = ForestBuilder.village_glimpse(tree)
		_glimpse.set_meta("tree", tree)
		add_child(_glimpse)
	_glimpse.visible = true
	var p := glimpse_spot(layout, active)
	_glimpse.position = p


static func glimpse_spot(lay: ChapterLayout, i: int) -> Vector3:
	var h := lay.hole(i)
	var dist := lerpf(GLIMPSE_FAR, GLIMPSE_NEAR, clampf((i - GLIMPSE_FROM) / 3.0, 0.0, 1.0))
	var p := Vector3(h.tee.x, ChapterLayout.level_y(lay.forest_level) - 0.6, h.tee.z - dist)
	for tries in 8:
		var hit := false
		for pl in lay.placements:
			for c in pl.get("cells", []):
				if absf(c.x * TileCatalog.CELL - p.x) < 34.0 and absf(c.y * TileCatalog.CELL - p.z) < 14.0:
					hit = true
		if not hit:
			break
		p.z -= 10.0
	return p


## The theme hole `k` is built in: the stage's own, or the arranged holes'
## when the chapter gives them another (ChapterLayout.block_theme).
var _themes := {}

func theme_for(k: int) -> HoleTheme:
	var id := layout.theme_of(k)
	if theme and theme.id == id:
		return theme
	if not _themes.has(id):
		_themes[id] = HoleTheme.get_theme(id)
	return _themes[id]


func _build_hole(k: int) -> void:
	var holder := Node3D.new()
	holder.name = "Hole%d" % k
	add_child(holder)
	built[k] = HoleBuilder.build(layout.hole(k), holder, theme_for(k))
	built[k]["holder"] = holder


func _free_hole(k: int) -> void:
	var b: Dictionary = built[k]
	if is_instance_valid(b.holder):
		(b.holder as Node).queue_free()
	built.erase(k)


func _free_walk(k: int) -> void:
	if is_instance_valid(walks[k]):
		(walks[k] as Node).queue_free()
	walks.erase(k)


func _set_lights() -> void:
	for k in built:
		for l in (built[k].holder as Node).find_children("*", "OmniLight3D", true, false):
			(l as Light3D).visible = k == active or not LIGHT_ONLY_ACTIVE
	# A mound's two real lights hang over the hole being played and the next.
	for id in scenery_nodes:
		var b: Dictionary = layout.scenery_built.get(id, {})
		var mids: Dictionary = b.get("mids", {})
		for pair in [["MoundLight", active], ["NextLight", active + 1]]:
			var l := (scenery_nodes[id] as Node).get_node_or_null(pair[0]) as OmniLight3D
			if l == null:
				continue
			l.visible = mids.has(pair[1])
			if l.visible:
				var m: Vector3 = mids[pair[1]]
				l.position = Vector3(m.x, float(b.ceil_y) - 0.9, m.z)


## Generated scenery (ChapterLayout.scenery): build what holes `from`..active
## + 1 need (once a run: the build is kept in layout.scenery_built), free the rest.
func _sync_scenery(from: int) -> void:
	var want := {}
	for e in layout.scenery:
		for k in e.holes:
			if int(k) >= from and int(k) <= active + 1 and layout.same_side(int(k), active):
				want[e.id] = e
				break
	# A forest: ground laid for an earlier hole often reaches to beside this
	# green, and must not vanish with that hole.
	if layout.forest:
		for e in layout.scenery:
			if not want.has(e.id) and String(e.kind) == "forest" and int(e.index) < active and _forest_near(e, active):
				want[e.id] = e
	_sync_far(want)
	for id in scenery_nodes.keys():
		if not want.has(id):
			if is_instance_valid(scenery_nodes[id]):
				(scenery_nodes[id] as Node).queue_free()
			scenery_nodes.erase(id)
	for id in want:
		if scenery_nodes.has(id):
			continue
		if not layout.scenery_built.has(id):
			layout.scenery_built[id] = MoundBuilder.build(want[id])   # not built ahead (co-op guest, tests)
		var n: Node3D
		if String(want[id].kind) == "course":
			n = make_course(want[id], layout)
			if n == null:
				continue
		else:
			n = MoundBuilder.make_node(layout.scenery_built[id])
		add_child(n)
		scenery_nodes[id] = n
	if _outside < 0.0 and not scenery_nodes.is_empty():
		_outside = 1.0 if _camera_outside() else 0.0
		_apply_mood()


## The course backdrop (Course) for a "course" scenery entry, placed at the
## arranged block's origin, its ground under every placed green, dropping
## away where the barrow chain stands (the stand-in barrow only shows when
## there is no chain). Null if the course scene is missing.
static func make_course(e: Dictionary, lay: ChapterLayout) -> Course:
	var c := Course.instance(String(e.course))
	if c == null:
		return null
	c.name = "Course"
	c.show_spots = false
	c.show_arrival = bool(e.get("arrival", false))
	var origin: Vector3 = e.origin
	var placed: Array = []
	for k in e.holes:
		if lay.arranged.has(int(k)):
			placed.append(lay.arranged[int(k)].hole)   # arrangement space = course space
			continue
		var h := lay.hole(int(k))   # co-op guest: only the holes made so far
		if h:
			placed.append(ChapterLayout.shifted(h, Vector3i(-roundi(origin.x / TileCatalog.CELL), -roundi(origin.y / TileCatalog.STEP), -roundi(origin.z / TileCatalog.CELL))))
	c.pads = Course.pads_from(placed)
	c.keep_out = e.get("keep", [])
	c.keep_y = float(e.get("keep_y", 0.0))
	c.position = origin
	return c


## How low the ball may fall at hole `i` when generated scenery stands round
## it, else NAN. The earth is level with the green (the ball, which never
## touches scenery, drops through it), so this is the bottom of the hole's
## stone base, hidden under the floor.
func scenery_floor_y(i: int) -> float:
	for e in layout.scenery:
		if (e.holes as Array).any(func(k): return int(k) == i):
			return layout.hole(i).min_floor_y() - HoleBuilder.BASE_THICKNESS
	return NAN


func _process(delta: float) -> void:
	if scenery_nodes.is_empty() or _outside < 0.0:
		return
	var target := 1.0 if _camera_outside() else 0.0
	if absf(target - _outside) < 0.001:
		return
	_outside = move_toward(_outside, target, delta * 0.8)
	_apply_mood()


## Is the viewer outside every built mound?
func _camera_outside() -> bool:
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	var p := cam.global_position if cam else (layout.hole(active).tee if layout.hole(active) else Vector3.ZERO)
	var c := Vector2i(roundi(p.x / TileCatalog.CELL), roundi(p.z / TileCatalog.CELL))
	var any_surface := false
	for id in scenery_nodes:
		var b: Dictionary = layout.scenery_built.get(id, {})
		if b.get("kind", "") in ["surface", "course", "forest"]:
			any_surface = true
		elif (b.get("room", {}) as Dictionary).has(c) and p.y < float(b.ceil_y) + 0.5:
			return false
	return any_surface


## Blend the inside mood (the nearest mound's theme) and the dusk outside
## onto main's environment (Scenery.apply_mood's keys).
func _apply_mood() -> void:
	# The mound round the hole being played, else any built one.
	var theme_id := ""
	var dark := 1.0
	for id in scenery_nodes:
		var b: Dictionary = layout.scenery_built.get(id, {})
		if b.get("kind", "") != "mound":
			continue
		var here := (b.holes as Array).any(func(k): return int(k) == active)
		if theme_id == "" or here:
			theme_id = b.theme
			dark = float(MoundPlan.RANK_LIGHT[clampi(int(b.get("rank", 0)), 0, 2)])
		if here:
			break
	var a := MoundBuilder.mood(theme_id)
	var o := MoundBuilder.mood("outdoor")
	var lit := theme_for(active) if layout else theme
	if lit:
		a.merge(lit.mood("inside"), true)   # under the sea (bonus chapter)
		o.merge(lit.mood("outdoor"), true)
	a.ambient_energy = float(a.ambient_energy) * dark
	var t := clampf(_outside, 0.0, 1.0)
	var parent := get_parent()
	if parent == null:
		return
	var we := parent.get_node_or_null("Environment") as WorldEnvironment
	if we and we.environment:
		var e := we.environment
		e.ambient_light_color = (a.ambient_color as Color).lerp(o.ambient_color, t)
		e.ambient_light_energy = lerpf(a.ambient_energy, o.ambient_energy, t)
		if e.background_mode == Environment.BG_COLOR:
			e.background_color = (a.background_color as Color).lerp(o.background_color, t)
		e.fog_light_color = (a.fog_color as Color).lerp(o.fog_color, t)
		e.fog_density = lerpf(a.fog_density, o.fog_density, t)
	var moon := parent.get_node_or_null("Moonlight") as DirectionalLight3D
	if moon:
		moon.light_energy = lerpf(a.moon_energy, o.moon_energy, t)


## Holes in the tree now (tests, perf probe).
func built_indices() -> Array:
	var out := built.keys()
	out.sort()
	return out


## A walkway as nodes: a stone slab path through its cells (from the edge of
## the hole cell it leaves to the edge of the tee cell it reaches) with a
## gold guide line down the middle. Flat, or an even ramp when its ends are
## at different heights (arranged holes, ChapterArrangement). Collision is on
## WALK_LAYER only.
static func build_walkway(con: Dictionary, theme: HoleTheme) -> Node3D:
	var root := Node3D.new()
	var body := StaticBody3D.new()
	body.name = "WalkFloor"
	body.collision_layer = WALK_LAYER
	body.collision_mask = 0
	root.add_child(body)
	var stone := theme.material("stone_light", 2)
	var gold := theme.material("gold")
	var cells: Array = con.cells
	if cells.is_empty():
		return root
	var y0 := ChapterLayout.level_y(int(con.level))
	var y1 := ChapterLayout.level_y(int(con.get("level_to", con.level)))
	# Points along the middle: the edge it leaves, each cell's middle, the
	# edge of the tee cell.
	var pts: Array[Vector3] = []
	var first := ChapterLayout.cell_centre(cells[0], 0)
	var last := ChapterLayout.cell_centre(cells[-1], 0)
	var e0 := (ChapterLayout.cell_centre(con.enter, 0) + first) * 0.5
	var e1 := (ChapterLayout.cell_centre(con.exit, 0) + last) * 0.5
	pts.append(Vector3(e0.x, y0, e0.z))
	for k in cells.size():
		var p := ChapterLayout.cell_centre(cells[k], 0)
		p.y = ChapterLayout.walk_height(con, k)
		pts.append(p)
	pts.append(Vector3(e1.x, y1, e1.z))
	for k in pts.size() - 1:
		var a := pts[k]
		var b := pts[k + 1]
		var along := b - a
		if along.length() < 0.001:
			continue
		var z := along.normalized()
		var x := Vector3.UP.cross(z).normalized()
		var y := z.cross(x)
		var basis := Basis(x, y, z)
		var mid := (a + b) * 0.5
		_slab_at(root, body, Transform3D(basis, mid - y * WALK_THICKNESS * 0.5), Vector3(WALK_WIDTH, WALK_THICKNESS, along.length()), stone)
		_box_at(root, Transform3D(basis, mid + y * 0.003), Vector3(0.05, 0.006, along.length()), gold)
		# A level square where the walkway turns, so the corner has no gap.
		if k > 0:
			var before := a - pts[k - 1]
			if absf(before.normalized().dot(z)) < 0.99:
				_slab(root, body, a, Vector3(WALK_WIDTH, WALK_THICKNESS, WALK_WIDTH), stone)
	HoleBuilder.merge_static(root)
	return root


static func _slab_at(root: Node3D, body: StaticBody3D, xf: Transform3D, size: Vector3, mat: Material) -> void:
	_box_at(root, xf, size, mat)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	shape.transform = xf
	body.add_child(shape)


static func _box_at(root: Node3D, xf: Transform3D, size: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	var m := BoxMesh.new()
	m.size = size
	mi.mesh = m
	mi.material_override = mat
	mi.transform = xf
	root.add_child(mi)


static func _slab(root: Node3D, body: StaticBody3D, top_centre: Vector3, size: Vector3, mat: Material) -> void:
	var c := top_centre - Vector3(0, size.y * 0.5, 0)
	_box(root, c, size, mat)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	shape.position = c
	body.add_child(shape)


static func _box(root: Node3D, centre: Vector3, size: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	var m := BoxMesh.new()
	m.size = size
	mi.mesh = m
	mi.material_override = mat
	mi.position = centre
	root.add_child(mi)
