class_name ChapterStage
extends Node3D
## The part of a chapter (ChapterLayout) that is built. Near the party: the
## hole being played, the next one (seen across the gap, and where the
## walkway leads), and the one just left until the party putts on the new
## hole (`_near`). The random half's other holes stand too (Casey,
## 2026-12-23): ones further on are built between holes as they are made,
## finished ones stay with their flag laid down. They are only drawn when
## the player could see them (StageView: barrow walls hide most of them, and
## on Quest a distance does), so the nine cost little more than two. They
## don't move, cast shadows or touch the ball. The handcrafted half keeps only
## the holes near the party. main.gd owns one stage in a connected run.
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
## How bright the dusk sky shows through a barrow's door from inside (GUESS).
const SKY_FROM_INSIDE := 0.6
## Density of the fog floor under an indoor hole (HoleTheme.build_environment).
const FOG_FLOOR := 0.6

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
## Keep the random half standing (false: only the holes near the party, as
## before 2026-12-23; the perf probe's --window compares the two).
static var keep_all := true
## func() -> bool: may a hole further on be built now? (main: between holes)
var quiet: Callable
## The hole just left still counts as near (until the first putt).
var _behind := true
var _view := StageView.new()
var _asleep := {}   # index -> nodes whose processing is paused
var _lowered := {}  # index -> true: its flag lies on the green
var _next_job := 0.0
var _next_look := 0.0
## A co-op guest builds scenery further on itself (the host's RunDirector does it there).
## Set by main: the next hole's scenery then waits for the thread instead of
## stopping the game (11 s at The Longest Night's village on a busy PC, and the
## host dropped the guest; 2026-12-24).
var guest := false
var _thread: Thread
var _thread_entry := ""
var _thread_hole := -1   # or the hole whose floor it bakes
## Inside (0) or outside (1) a mound, eased (the room mood blends).
var _outside := -1.0


## Make hole `i` the one being played: build it and the next one (and the
## walkway between) if missing, keep the hole just left and its walkway, free
## anything older. Returns hole i's build result.
func show_hole(i: int) -> Dictionary:
	active = i
	_behind = true
	# A chapter in two places (ChapterLayout.block_theme): only the side
	# being played is shown, and no walkway joins the two.
	for k in built.keys():
		if not _near(k) and not keeps(k):
			_free_hole(k)
	for k in walks.keys():
		if (k < i or k > i + 1 or not layout.same_side(k, i)) and not keeps(k):
			_free_walk(k)
	for k in [i, i + 1]:
		if not layout.same_side(k, i):
			continue
		if guest and keep_all and k > i and quiet.is_valid():
			continue   # _pump_next, on the way over
		if not built.has(k) and layout.hole(k) != null:
			_build_hole(k)
		_build_walk(k)
	_sync_scenery(i - 1)
	_settle()
	_sync_glimpse()
	_set_lights()
	look()
	return built.get(i, {})


## The holes round the one being played, whatever else is kept.
func _near(k: int) -> bool:
	return k >= (active - 1 if _behind else active) and k <= active + 1 and layout.same_side(k, active)


## Does hole `k` stay standing the whole random half through?
func keeps(k: int) -> bool:
	return keep_all and k < layout.random_count() and layout.same_side(k, active)


func _build_walk(k: int) -> void:
	if walks.has(k) or not needs_walkway(k) or not (k > active or built.has(k - 1)):
		return
	var w := build_walkway(layout.connector_to(k), theme_for(k))
	w.name = "Walk%d" % k
	add_child(w)
	walks[k] = w


# ------------------------------------------------------- the holes kept

## Holes that are only kept: out of the ball's way (it goes through them, as
## when they were not there), no shadows, finished ones with the flag down.
func _settle() -> void:
	for k in built:
		var near := _near(k)
		_solid_to_ball(k, near)
		if k < active and not near and not _lowered.has(k):
			_lowered[k] = true
			HoleBuilder.lower_flag(built[k].root, layout.hole(k), theme_for(k))
		_small_parts(k, near)
	_sync_shadows()


## On Quest (StageView.far_view) a kept hole's small parts, the cup's rim, the
## flag, trims and gusts, are only drawn close by: each costs a draw call.
const SMALL_TRIS := 400

func _small_parts(k: int, near: bool) -> void:
	var holder := built[k].holder as Node
	if not is_instance_valid(holder) or bool(holder.get_meta("small", true)) == near:
		return
	holder.set_meta("small", near)
	var reach := 0.0 if near else StageView.far_setting() * 0.5
	for n in holder.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		var tris := 0
		if mi.mesh is ArrayMesh:
			for s in mi.mesh.get_surface_count():
				tris += (mi.mesh as ArrayMesh).surface_get_array_index_len(s) / 3
		if tris < SMALL_TRIS:
			mi.visibility_range_end = reach


func _solid_to_ball(k: int, on: bool) -> void:
	var holder := built[k].holder as Node
	if not is_instance_valid(holder) or bool(holder.get_meta("solid", true)) == on:
		return
	holder.set_meta("solid", on)
	for n in holder.find_children("*", "CollisionObject3D", true, false):
		var c := n as CollisionObject3D
		if not on:
			c.set_meta("layer0", c.collision_layer)
			c.collision_layer &= ~GolfBall.SOLID_MASK | HoleBuilder.FLOOR_LAYER   # feet still find the floor
		elif c.has_meta("layer0"):
			c.collision_layer = int(c.get_meta("layer0"))


## Show what the player could see from where they stand and hide the rest
## (StageView). The hole being played is never hidden.
func look() -> void:
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	var h := layout.hole(active)
	var eye := cam.global_position if cam else (h.tee + Vector3.UP if h else Vector3.ZERO)
	_view.look(layout, eye)
	_swap_land()
	var course_near := layout.random_count() <= active + 1 and layout.block_from >= 0
	# Far outdoor holes need the joined ground; the course has its own.
	var open := not course_near and _land_joined()
	var alone := "" if open or course_near else _stretch_by()
	var shown := {}
	for k in built:
		var on: bool = k == active or _view.sees_hole(k, _near(k), open)
		if alone != "" and k != active and not _view._mound_of.has(k):
			on = _view.outdoors and (scenery_nodes[alone].get_meta("entry").holes as Array).any(func(q): return int(q) == k)
		shown[k] = on
		(built[k].holder as Node3D).visible = on
		_sleep(k, not on and not _near(k))
	for k in walks:
		(walks[k] as Node3D).visible = shown.get(k, false) or shown.get(k - 1, false)
	var shows := {}
	for id in scenery_nodes:
		var n := scenery_nodes[id] as Node3D
		var e: Dictionary = n.get_meta("entry")
		var near := _entry_near(e)
		match String(e.kind):
			"mound":
				(n.get_node("Mesh") as Node3D).visible = _view.sees_room(id)
				(n.get_node("Outer") as Node3D).visible = _view.sees_outside_of(id) and (near or not course_near or _last_mound(id))
				continue
			"surface":
				var stands: bool = open or (id == alone if alone != "" else near)
				n.visible = _view.outdoors and stands
				_solid_ground(n, stands)
			"course":
				n.visible = _view.outdoors
			_:
				n.visible = near or (e.holes as Array).any(func(q): return shown.get(int(q), false)) \
						or (layout.forest and int(e.index) < active and _forest_near(e, active))
		if n.visible:
			shows[id] = true
	_sync_far(shows)
	_sync_lids()


## A barrow chain's ground is only there to walk on while it can be seen from
## outdoors: put away, it still lay a metre over the course's nearest greens
## (2026-12-24).
func _solid_ground(n: Node, on: bool) -> void:
	for pair in [["SceneryFloor", WALK_LAYER], ["SceneryWalls", Scenery.WALL_LAYER]]:
		var body := n.get_node_or_null(pair[0]) as StaticBody3D
		if body:
			body.collision_layer = pair[1] if on else 0


## Until the land is joined only one outdoor stretch can stand at a time: the
## one the player is out on (walked back to a finished hole, say), or from
## inside a barrow the next one to play. "" when there is no such ground.
func _stretch_by() -> String:
	var best := ""
	var least := INF
	for id in scenery_nodes:
		var e: Dictionary = scenery_nodes[id].get_meta("entry")
		if String(e.kind) != "surface":
			continue
		var d := INF
		for k in e.holes:
			d = minf(d, _view.distance_to(int(k)))
		if _view.in_room and _entry_near(e):
			d -= 10000.0
		if d < least:
			least = d
			best = id
	return best


## The barrow the party came out of last stays in view from the course.
func _last_mound(id: String) -> bool:
	var last := ""
	for e in layout.scenery:
		if e.kind == "mound":
			last = e.id
	return id == last


func _entry_near(e: Dictionary) -> bool:
	return (e.holes as Array).any(func(k): return _near(int(k)))


## Pause (or wake) what moves by itself on a hole nobody sees.
func _sleep(k: int, on: bool) -> void:
	if on == _asleep.has(k):
		return
	if on:
		var list: Array = []
		for n in (built[k].holder as Node).find_children("*", "", true, false):
			if n.is_processing() or n.is_physics_processing():
				list.append([n, n.is_processing(), n.is_physics_processing()])
				n.set_process(false)
				n.set_physics_process(false)
		_asleep[k] = list
		return
	for s in _asleep[k]:
		if is_instance_valid(s[0]):
			(s[0] as Node).set_process(s[1])
			(s[0] as Node).set_physics_process(s[2])
	_asleep.erase(k)


## Has every outdoor stretch been built to stand with the others? (True when
## the chapter has no barrow chain.)
func _land_joined() -> bool:
	for e in layout.scenery:
		if _kept_ground(e):
			if int(e.get("rev", 0)) < 1 or not scenery_nodes.has(e.id) or int(scenery_nodes[e.id].get_meta("rev")) < 1:
				return false
	return layout.mound_groups.size() < 2 or layout.scenery.any(_kept_ground)


## An outdoor stretch of the random half (not the one round the first
## handcrafted hole, which the course takes over).
func _kept_ground(e: Dictionary) -> bool:
	return e.kind == "surface" and keeps(int(e.holes[0]))


## The joined ground replaces the stretch built alone, all of it at once and
## only while the player is inside a barrow and sees none of it.
func _swap_land() -> void:
	if _view.outdoors or not keep_all:
		return
	var todo: Array = []
	for e in layout.scenery:
		if _kept_ground(e):
			if int(e.get("rev", 0)) < 1 or not layout.scenery_fresh(e):
				return
			if not scenery_nodes.has(e.id) or int(scenery_nodes[e.id].get_meta("rev")) < 1:
				todo.append(e)
	for e in todo:
		if scenery_nodes.has(e.id):
			(scenery_nodes[e.id] as Node).queue_free()
			scenery_nodes.erase(e.id)
		_add_scenery(e)


## Build one thing further on (a hole, its walkway or a barrow), the nearest
## first. True if there was one.
func _build_ahead() -> bool:
	for k in range(mini(layout.random_count(), layout.size())):
		if not keeps(k) or layout.hole(k) == null:
			continue
		if not built.has(k):
			_build_hole(k)
			_build_walk(k)
			_settle()
			_set_lights()
			return true
	for e in layout.scenery:
		if String(e.kind) in ["course", "surface"] or scenery_nodes.has(e.id) or not layout.scenery_fresh(e):
			continue   # surfaces: _swap_land
		if (e.holes as Array).any(func(k): return keeps(int(k)) and built.has(int(k))):
			_add_scenery(e)
			_set_lights()
			return true
	return false


## A co-op guest has no RunDirector building scenery ahead: do it here.
func _pump_scenery() -> void:
	if _thread:
		if not _thread.is_alive():
			_take_thread()
			if guest:
				_sync_scenery(active - 1 if _behind else active)   # what waited for it
				look()
		return
	if RunDirector.current(get_tree()) or _pump_next():
		return
	var next: Dictionary = {}
	var least := 1 << 20
	for e in layout.scenery:
		if e.kind == "course" or layout.scenery_fresh(e):
			continue
		var last := int(e.holes[-1])
		# From here on first, then the random half behind.
		var far := last - active if last >= active else (1000 + active - last if keeps(int(e.holes[0])) and layout.hole(last) else least)
		if far < least and (guest or keeps(int(e.holes[0]))):
			least = far
			next = e
	if not next.is_empty():
		_thread_entry = next.id
		_thread_hole = -1
		_thread = Thread.new()
		_thread.start(MoundBuilder.build.bind(layout.build_input(next)))


## A co-op guest's next hole: its floor baked on the thread, then built while
## nobody is putting. (At once with the hole being stepped onto, it stopped the
## game: The Longest Night's village square, 2026-12-24.) True: thread started.
func _pump_next() -> bool:
	var k := active + 1
	var h := layout.hole(k)
	if not guest or h == null or built.has(k) or not layout.same_side(k, active):
		return false
	if not h.has_meta(HoleBuilder.FLOOR_META):
		_thread_entry = ""
		_thread_hole = k
		_thread = Thread.new()
		var copy := h.duplicate_hole()
		_thread.start(func() -> HoleData:
			HoleBuilder.bake_floor(copy)
			return copy)
		return true
	if quiet.is_valid() and quiet.call():
		_build_hole(k)
		_build_walk(k)
		_settle()
		_set_lights()
		look()
	return false


func _take_thread() -> void:
	if _thread == null:
		return
	var got: Variant = ThreadJoin.wait(_thread)
	_thread = null
	if _thread_hole < 0:
		layout.scenery_built[_thread_entry] = got
		return
	HoleBuilder.release_bake(got)
	if layout.hole(_thread_hole):
		layout.hole(_thread_hole).set_meta(HoleBuilder.FLOOR_META, (got as HoleData).get_meta(HoleBuilder.FLOOR_META))
	_thread_hole = -1


func _exit_tree() -> void:
	_take_thread()
	if _land_task >= 0:
		ThreadJoin.wait_task(_land_task)
		_land_task = -1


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


## The party has started the new hole: the one behind is done with (kept in
## the random half, its flag down; else it and its walkway go).
func drop_behind() -> void:
	if not _behind:
		return   # called for every putt
	_behind = false
	for k in built.keys():
		if k < active and not keeps(k):
			_free_hole(k)
	for k in walks.keys():
		if k <= active and not keeps(k):
			_free_walk(k)
	_sync_scenery(active)
	_settle()
	look()


## A forest chapter shows three greens at once under the open sky, and every
## shadow caster is drawn again in each shadow pass: only the green being
## played casts shadows (measured 2026-12-20: up to 180 draws a view with
## all three casting). The others' shadows are too far off to miss.
## Holes that are only kept never cast any.
func _sync_shadows() -> void:
	for k in built:
		var holder := built[k].holder as Node
		if not is_instance_valid(holder):
			continue
		var on: bool = k == active if layout.forest else _near(k)
		if bool(holder.get_meta("shadows", true)) == on:
			continue
		holder.set_meta("shadows", on)
		for g in holder.find_children("*", "GeometryInstance3D", true, false):
			var gi := g as GeometryInstance3D
			# A box that is only a shadow (TileKit.shadow_box) is hidden instead:
			# with its casting off it would be drawn, in palette stripes.
			if gi.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY:
				gi.visible = on
				continue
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
				var k := int(lid.get_meta("hole", -1))
				lid.visible = not built.has(k) or not (built[k].holder as Node3D).visible


## Holly Haven far off through the trees, from the sixth hole of a forest
## chapter on (ForestBuilder.village_glimpse): to the north, under the
## aurora, nearer at every hole, pushed further off if a hole stands there.
const GLIMPSE_FROM := 5
const GLIMPSE_FAR := 84.0
const GLIMPSE_NEAR := 48.0
var _glimpse: Node3D


## Wreck Reef (chapter 2): the far rocks all round, drawn about the hole being played.
var _reef_far: ReefFar
## The Club Forge (chapter 5): its cavern and molten lake, the same way.
var _forge_far: ForgeFar

func _sync_reef_far() -> void:
	var h := layout.hole(active)
	if not layout.reef or h == null:
		return
	if layout.forge:
		if layout.theme_of(active) != layout.theme:
			if _forge_far:
				_forge_far.visible = false   # in the great hall
			return
		if _forge_far == null:
			_forge_far = ForgeFar.make(hash([layout.sources.get(0, ""), "far"]))
			add_child(_forge_far)
		_forge_far.visible = true
		_forge_far.show_round(h.tee, layout)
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
	if _thread and _thread_hole == k:
		_take_thread()
	var holder := Node3D.new()
	holder.name = "Hole%d" % k
	add_child(holder)
	built[k] = HoleBuilder.build(layout.hole(k), holder, theme_for(k))
	built[k]["holder"] = holder
	_hush_boss(layout.hole(k), built[k])


## A boss's field seen from the hole before it: only the first phase's flag
## and guards stand there, as when the fight begins (CombatPlay._sync_boss
## takes over from then on). The rest cost some forty draws from afar.
func _hush_boss(h: HoleData, b: Dictionary) -> void:
	if h.clear != "boss" or (b.boss == null and b.eagle == null and b.get("forge") == null):
		return
	for i in (b.flags as Array).size():
		(b.flags[i] as Node3D).visible = i == 0
	for i in b.enemies:
		var q: Dictionary = h.objects[i].get("params", {})
		if int(q.get("stage", 1)) > 1 or int(q.get("min_players", 1)) > 1:
			(b.enemies[i] as Cutout).set_dormant(true)
	for i in b.pickups:
		(b.pickups[i] as Node3D).visible = int((h.objects[i].get("params", {}) as Dictionary).get("stage", 1)) <= 1


func _free_hole(k: int) -> void:
	var b: Dictionary = built[k]
	if is_instance_valid(b.holder):
		(b.holder as Node).queue_free()
	built.erase(k)
	_asleep.erase(k)
	_lowered.erase(k)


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
	for id in scenery_nodes.keys():
		var e: Dictionary = scenery_nodes[id].get_meta("entry")
		if not want.has(id) and (String(e.kind) == "course" or not (e.holes as Array).any(func(k): return keeps(int(k)))):
			if is_instance_valid(scenery_nodes[id]):
				(scenery_nodes[id] as Node).queue_free()
			scenery_nodes.erase(id)
	for id in want:
		if scenery_nodes.has(id):
			continue
		if guest and keep_all and not layout.scenery_built.has(id) and String(want[id].kind) != "course" \
				and (want[id].holes as Array).all(func(k): return int(k) > active):
			continue   # _pump_scenery makes it
		_add_scenery(want[id])
	if _outside < 0.0 and not scenery_nodes.is_empty():
		_outside = 1.0 if _camera_outside() else 0.0
		_apply_mood()


func _add_scenery(e: Dictionary) -> void:
	if _thread and _thread_entry == e.id:
		_take_thread()
	if not layout.scenery_built.has(e.id):
		layout.scenery_built[e.id] = MoundBuilder.build(layout.build_input(e))   # not built ahead (co-op guest, tests)
	var n: Node3D
	if String(e.kind) == "course":
		_wait_land()
		n = make_course(e, layout, _land if _land_key == _land_holes(e) else {})
		if n == null:
			return
		_land_key = _land_holes(e)
		_land = {}
	else:
		n = MoundBuilder.make_node(layout.scenery_built[e.id])
	n.set_meta("entry", e)
	n.set_meta("rev", int(layout.scenery_built[e.id].get("rev", 0)))
	add_child(n)
	scenery_nodes[e.id] = n


## The course backdrop (Course) for a "course" scenery entry, placed at the
## arranged block's origin, its ground under every placed green, dropping
## away where the barrow chain stands (the stand-in barrow only shows when
## there is no chain). Null if the course scene is missing.
## `land`: {built, pads} made ahead for the holes known now (_pump_land).
static func make_course(e: Dictionary, lay: ChapterLayout, land := {}) -> Course:
	var c := Course.instance(String(e.course))
	if c == null:
		return null
	c.name = "Course"
	c.show_spots = false
	c.show_arrival = bool(e.get("arrival", false))
	c.keep_out = e.get("keep", [])
	c.keep_low = e.get("keep_low", [])
	c.keep_y = float(e.get("keep_y", 0.0))
	c.position = e.origin
	if land.is_empty():
		c.pads = Course.pads_from(_course_holes(e, lay))
	else:
		c.pads = land.pads
		c.made_ahead = land.built
	return c


## The holes on the course that are known, in course space.
static func _course_holes(e: Dictionary, lay: ChapterLayout) -> Array:
	var origin: Vector3 = e.origin
	var placed: Array = []
	for k in e.holes:
		if lay.arranged.has(int(k)):
			placed.append(lay.arranged[int(k)].hole)   # arrangement space = course space
			continue
		var h := lay.hole(int(k))   # co-op guest: only the holes made so far
		if h:
			placed.append(ChapterLayout.shifted(h, Vector3i(-roundi(origin.x / TileCatalog.CELL), -roundi(origin.y / TileCatalog.STEP), -roundi(origin.z / TileCatalog.CELL))))
	return placed


# The course's land is made on a thread (2026-12-24): as soon as the course is
# in the layout, a hole or two before anyone gets there (building it then
# stopped the game for a second, far longer on Quest), and again whenever a
# co-op guest hears of another hole on it (its later greens lay under the
# valley's own ground).
var _land := {}              # {built, pads} of the last finished build not shown yet
var _land_key: Array = []    # the holes that build (or the standing course) was made for
var _land_task := -1
var _land_box := {}


## Which of the course's holes are known.
func _land_holes(e: Dictionary) -> Array:
	return (e.holes as Array).filter(func(k): return layout.arranged.has(int(k)) or layout.hole(int(k)) != null)


func _pump_land() -> void:
	if _land_task >= 0:
		if WorkerThreadPool.is_task_completed(_land_task):
			_wait_land()
		return
	for e in layout.scenery:
		if String(e.kind) != "course" or _land_key == _land_holes(e):
			continue
		var c := Course.instance(String(e.course))   # for its plan; not kept
		if c == null:
			return
		c.show_spots = false
		c.show_arrival = bool(e.get("arrival", false))
		c.keep_out = e.get("keep", [])
		c.keep_low = e.get("keep_low", [])
		c.keep_y = float(e.get("keep_y", 0.0))
		var plan := c.read_plan()
		var opts := c._opts()
		c.free()
		var placed := _course_holes(e, layout)
		var box := {"key": _land_holes(e), "id": e.id}
		_land_box = box
		_land_task = WorkerThreadPool.add_task(func():
			opts.pads = Course.pads_from(placed)
			box.pads = opts.pads
			box.built = Course.build(plan, opts), false, "course land ahead")
		return


func _wait_land() -> void:
	if _land_task < 0:
		return
	ThreadJoin.wait_task(_land_task)
	_land_task = -1
	_land_key = _land_box.key
	_land = {"built": _land_box.built, "pads": _land_box.pads}
	var stands := scenery_nodes.get(_land_box.id) as Course
	_land_box = {}
	if stands:
		stands.show_land(_land.built, _land.pads)
		_land = {}


## How low the ball may fall at hole `i` when generated scenery stands round
## it, else NAN. The earth is level with the green (the ball, which never
## touches scenery, drops through it), so this is the bottom of the hole's
## stone base, hidden under the floor.
func scenery_floor_y(i: int) -> float:
	for e in layout.scenery:
		if (e.holes as Array).any(func(k): return int(k) == i):
			return layout.hole(i).min_floor_y() - HoleBuilder.BASE_THICKNESS
	return NAN


## Seconds between two looks round (`look`), and between two things built ahead.
const LOOK_EVERY := 0.1
const JOB_EVERY := 0.25


func _process(delta: float) -> void:
	if active >= 0:
		_next_look -= delta
		if _next_look <= 0.0 or _jumped():
			_next_look = LOOK_EVERY
			look()
		_next_job -= delta
		if keep_all and _next_job <= 0.0 and quiet.is_valid() and quiet.call():
			_next_job = JOB_EVERY
			if _build_ahead():
				look()
		if keep_all:
			_pump_scenery()
		_pump_land()
	if scenery_nodes.is_empty() or _outside < 0.0:
		return
	var target := 1.0 if _camera_outside() else 0.0
	if absf(target - _outside) < 0.001:
		return
	_outside = move_toward(_outside, target, delta * 0.8)
	_apply_mood()


## Has the viewer jumped since the last look (a teleport, back to the ball)?
## Then look at once, or the ground out there is missing for a moment.
const JUMP := 1.0

func _jumped() -> bool:
	var cam := get_viewport().get_camera_3d()
	return cam != null and cam.global_position.distance_to(_view.eye) > JUMP


## The mound the viewer was last inside ("" before the first).
var _room_id := ""

## Is the viewer outside every built mound?
func _camera_outside() -> bool:
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	var p := cam.global_position if cam else (layout.hole(active).tee if layout.hole(active) else Vector3.ZERO)
	var c := Vector2i(roundi(p.x / TileCatalog.CELL), roundi(p.z / TileCatalog.CELL))
	var any_surface := false
	for id in scenery_nodes:
		var b: Dictionary = layout.scenery_built.get(id, {})
		if b.get("kind", "") in ["surface", "course", "forest"]:
			any_surface = any_surface or _entry_near(scenery_nodes[id].get_meta("entry"))
		elif (b.get("room", {}) as Dictionary).has(c) and p.y < float(b.ceil_y) + 0.5:
			_room_id = id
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
		var here: bool = id == _room_id if _room_id != "" else (b.holes as Array).any(func(k): return int(k) == active)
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
	# The dungeon's outdoors is the dusk valley (themes with moods of their own
	# keep the sky and fog build_environment gave them).
	var dusk := lit == null or lit.mood("outdoor").is_empty()
	if we and we.environment:
		var e := we.environment
		e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		e.ambient_light_color = (a.ambient_color as Color).lerp(o.ambient_color, t)
		e.ambient_light_energy = lerpf(a.ambient_energy, o.ambient_energy, t)
		if dusk:
			_dusk(e, a, t)
		else:
			if e.background_mode == Environment.BG_COLOR:
				e.background_color = (a.background_color as Color).lerp(o.background_color, t)
			e.fog_light_color = (a.fog_color as Color).lerp(o.fog_color, t)
			e.fog_density = lerpf(a.fog_density, o.fog_density, t)
	var moon := parent.get_node_or_null("Moonlight") as DirectionalLight3D
	if moon:
		moon.light_energy = lerpf(a.moon_energy, o.moon_energy, t)
		if dusk:
			HoleTheme.dusk_key(moon, t)


## The barrow run's sky and fog at `t` (0 inside a mound, 1 out of doors).
## Hole 1 is indoors, so main starts the run on a flat dark background with
## thick fog and a fog floor under the hole; until 2026-12-23 it stayed that
## way outside too, and the whole valley (its sunset, mountains and fjord)
## was lost in purple murk. Now the sky hangs there from the start (dim while
## you are inside, seen through the door), the mound's fog thins to nothing by
## halfway out and the valley's distance haze takes over from there.
func _dusk(e: Environment, inside: Dictionary, t: float) -> void:
	if e.background_mode != Environment.BG_SKY:
		e.background_mode = Environment.BG_SKY
		e.sky = HoleTheme.dusk_sky()
		e.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	e.background_energy_multiplier = lerpf(SKY_FROM_INSIDE, 1.0, t)
	if t >= 0.5:
		e.fog_height_density = 0.0
		HoleTheme.dusk_haze(e, t * 2.0 - 1.0)
	else:
		e.fog_mode = Environment.FOG_MODE_EXPONENTIAL
		e.fog_light_color = inside.fog_color
		e.fog_density = float(inside.fog_density) * (1.0 - t * 2.0)
		e.fog_height_density = FOG_FLOOR * (1.0 - t * 2.0)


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
	var stone := theme.material("stone_dark")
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
		_slab_at(root, body, Transform3D(basis, mid - y * WALK_THICKNESS * 0.5), Vector3(WALK_WIDTH, WALK_THICKNESS, along.length()), stone, FLAG_RISE)
		_flags(root, basis, mid, along.length(), theme)
		_box_at(root, Transform3D(basis, mid + y * 0.003), Vector3(0.05, 0.006, along.length()), gold)
		# A level square where the walkway turns, so the corner has no gap.
		if k > 0:
			var before := a - pts[k - 1]
			if absf(before.normalized().dot(z)) < 0.99:
				_slab(root, body, a, Vector3(WALK_WIDTH, WALK_THICKNESS, WALK_WIDTH), stone, FLAG_RISE * 1.5)
	HoleBuilder.merge_static(root)
	return root


## The paving of a stretch of walkway: rows of two flagstones of uneven
## width and shade, their tops at the walked height, over the darker slab
## that shows in the joints (it was one bare plank of colour, 2026-12-23).
const FLAG_RISE := 0.02      # how far the flagstones stand over the slab
const FLAG_LENGTH := 0.62
static func _flags(root: Node3D, basis: Basis, mid: Vector3, length: float, theme: HoleTheme) -> void:
	var dice := RandomNumberGenerator.new()
	dice.seed = hash(Vector3i((mid * 8.0).round()))
	var rows := maxi(1, roundi(length / FLAG_LENGTH))
	var deep := length / rows
	const GAP := 0.03
	for i in rows:
		var split := dice.randf_range(-0.22, 0.22)
		for side: float in [-1.0, 1.0]:
			var edge := side * (WALK_WIDTH * 0.5 - dice.randf_range(0.0, 0.05))
			var w := absf(edge - split) - GAP
			var at := Vector3((edge + split) * 0.5, -FLAG_RISE * 0.5 - dice.randf_range(0.0, 0.006), -length * 0.5 + deep * (i + 0.5))
			_box_at(root, Transform3D(basis, mid + basis * at), Vector3(w, FLAG_RISE, deep - GAP), theme.material("stone_light", dice.randi_range(0, 2)))


## `sunk`: how far the drawn slab lies under the walked height (the
## flagstones on it make that up); the collision stays level.
static func _slab_at(root: Node3D, body: StaticBody3D, xf: Transform3D, size: Vector3, mat: Material, sunk := 0.0) -> void:
	_box_at(root, xf.translated_local(Vector3(0, -sunk, 0)), size, mat)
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


static func _slab(root: Node3D, body: StaticBody3D, top_centre: Vector3, size: Vector3, mat: Material, sunk := 0.0) -> void:
	var c := top_centre - Vector3(0, size.y * 0.5, 0)
	_box(root, c - Vector3(0, sunk, 0), size, mat)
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
