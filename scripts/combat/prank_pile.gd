class_name PrankPile
extends Node3D
## The heap of prank presents under Holly Haven's great tree, with the Yule
## Lads on it: the boss of The Longest Night (PrankFight) to look at. There is
## nothing here to hit; the heap is solid like a rail and the fight is out on
## the square. Built by HoleBuilder for the hole's "prank_pile" object, whose
## forward (-Z) is the way the heap faces.
##
## The object's params:
##   tree     how far behind the heap the great tree stands (m; 0 for none).
##            It stands off the green on the forest's ground (ForestPlan keeps
##            its pines off that spot).
##   strings  [[x, z], ...] metres from the heap in its own frame (they turn
##            with it): where the poles of the strings of lights stand, off
##            the green. The strings run from the top of the
##            tree down to them and are dark until the fight is won.
##
## The Lads are three painted boards with three pictures each. PEEK: over the
## top of a box, watching. THROW: a present held up (a wave is on its way, or
## a snowball is). DISMAY: hands to their cheeks (the cup is found). When the
## fight is won they tumble off the heap and run for the forest, the star on
## the tree lights and then the strings of lights, one after another.

const HEAP := "yule_prank_presents"
const TREE := "yule_great_tree"
## The heap's collision: a drum this wide and tall round its middle.
const HEAP_RADIUS := 2.35
const HEAP_WALL := 1.2
## The tree's star, and where the strings are tied on, above its foot.
const STAR_UP := 10.9
const TIE_UP := 9.6
const POLE_HEIGHT := 3.4
const BULBS := 11
const PEEK := "peek"
const THROW := "throw"
const DISMAY := "dismay"
const LAD_WIDTH := 0.95
const WARM := Color(1.0, 0.8, 0.4)
const BULB_COLORS := [Color(1.0, 0.78, 0.35), Color(0.95, 0.3, 0.25), Color(0.4, 0.85, 0.45), Color(0.45, 0.65, 1.0)]
## Where the Lads perch, from the heap's middle (x across, z towards its
## front, which is -Z): their height is the heap's own there.
const PERCHES := [Vector2(-1.15, -0.5), Vector2(0.35, 0.2), Vector2(1.45, -0.85)]

static var _textures := {}

var mood := PEEK
var won := false
var tree_back := 0.0

var _lads: Array[MeshInstance3D] = []
var _homes: Array[Vector3] = []
var _star: Node3D
var _star_light: OmniLight3D
var _strings: Array[MeshInstance3D] = []
var _tween: Tween


## `ground`: the forest's ground below the heap's foot (m, 0 or less).
## `poles`: the strings' poles, in the pile's own space.
static func make(tree_distance: float, ground: float, poles: Array) -> PrankPile:
	var p := PrankPile.new()
	p.name = "PrankPile"
	p.tree_back = tree_distance
	p.set_meta("no_merge", true)
	p._build(ground, poles)
	return p


func _build(ground: float, poles: Array) -> void:
	var pm := PaletteMesher.new(7)
	pm.model(Transform3D.IDENTITY, HEAP)
	var tree_at := Vector3(0, ground, tree_back)
	if tree_back > 0.0:
		# The tree and the poles stand off the green on the snow, a mesh of their own
		# that casts no shadow (6,700 triangles less in every shadow pass).
		var tm := PaletteMesher.new(8)
		tm.model(Transform3D(Basis.IDENTITY, tree_at + Vector3(0, 0.12, 0)), TREE)
		for q: Vector3 in poles:
			tm.box(Transform3D(Basis.IDENTITY, Vector3(q.x, ground + POLE_HEIGHT / 2, q.z)), Vector3(0.09, POLE_HEIGHT, 0.09), "wood_dark", 1, ["-y"])
			tm.box(Transform3D(Basis.IDENTITY, Vector3(q.x, ground + POLE_HEIGHT + 0.03, q.z)), Vector3(0.17, 0.06, 0.17), "snow", 2, ["-y"])
		var tree := MeshInstance3D.new()
		tree.name = "Tree"
		tree.mesh = PaletteMesher.make_mesh(tm.commit())
		tree.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(tree)
	var heap := MeshInstance3D.new()
	heap.name = "Heap"
	heap.mesh = PaletteMesher.make_mesh(pm.commit())
	add_child(heap)
	# Solid for the ball, like a rail.
	var body := StaticBody3D.new()
	body.name = "Wall"
	body.collision_layer = 1
	body.collision_mask = 0
	body.physics_material_override = BallPhysics.wall_material()
	var cs := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = HEAP_RADIUS
	cyl.height = HEAP_WALL
	cs.shape = cyl
	cs.position.y = HEAP_WALL / 2
	body.add_child(cs)
	add_child(body)
	# The Lads.
	var size := Vector2(LAD_WIDTH, LAD_WIDTH)
	for k in PERCHES.size():
		var at: Vector2 = PERCHES[k]
		var home := Vector3(at.x, _heap_top(at) - 0.12, at.y)
		var lad := MeshInstance3D.new()
		lad.name = "Lad%d" % k
		var qm := QuadMesh.new()
		qm.size = size
		qm.center_offset = Vector3(0, size.y / 2, 0)
		lad.mesh = qm
		var mat := StandardMaterial3D.new()
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		mat.alpha_scissor_threshold = 0.5
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mat.roughness = 0.9
		mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		mat.albedo_texture = texture(PEEK)
		lad.material_override = mat
		lad.position = home
		lad.rotation.y = PI   # the picture faces the heap's front
		lad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(lad)
		_lads.append(lad)
		_homes.append(home)
	if tree_back <= 0.0:
		return
	# The star's light and the strings, dark until the fight is won.
	_star = Node3D.new()
	_star.name = "StarGlow"
	_star.position = tree_at + Vector3(0, STAR_UP, 0)
	_star.visible = false
	var gm := PaletteMesher.new(11)
	gm.halo(Vector3.ZERO, 2.6, Color(WARM.r, WARM.g, WARM.b, 0.9))
	var glow := MeshInstance3D.new()
	glow.mesh = PaletteMesher.make_mesh(gm.commit())
	glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_star.add_child(glow)
	_star_light = OmniLight3D.new()
	_star_light.light_color = WARM
	_star_light.light_energy = 0.0
	_star_light.omni_range = 22.0
	_star_light.shadow_enabled = false
	_star.add_child(_star_light)
	add_child(_star)
	var tie := tree_at + Vector3(0, TIE_UP, 0)
	for k in poles.size():
		var q: Vector3 = poles[k]
		_strings.append(_string(tie, Vector3(q.x, ground + POLE_HEIGHT, q.z), k))


## The heap's height at a spot (the highest point of the model near it).
static func _heap_top(at: Vector2) -> float:
	var m := PaletteModels.arrays(HEAP)
	var top := 0.4
	if m.is_empty():
		return top
	for v: Vector3 in m.pos:
		if absf(v.x - at.x) < 0.3 and absf(v.z - at.y) < 0.3:
			top = maxf(top, v.y)
	return top


## A sagging string of bulbs from `a` down to `b`: one mesh, dark for now.
func _string(a: Vector3, b: Vector3, k: int) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var sag := a.distance_to(b) * 0.12
	var prev := a
	for i in range(1, BULBS + 2):
		var u := float(i) / (BULBS + 1)
		var p := a.lerp(b, u) - Vector3(0, sag * 4.0 * u * (1.0 - u), 0)
		_wire(st, prev, p)
		if i <= BULBS:
			_bulb(st, p - Vector3(0, 0.09, 0), 0.085, BULB_COLORS[(i + k) % BULB_COLORS.size()])
		prev = p
	var mi := MeshInstance3D.new()
	mi.name = "Lights%d" % k
	mi.mesh = st.commit()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.16, 0.17, 0.2)   # unlit glass
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return mi


static func _wire(st: SurfaceTool, a: Vector3, b: Vector3) -> void:
	var side := (b - a).cross(Vector3.UP).normalized() * 0.008
	var up := Vector3(0, 0.008, 0)
	st.set_color(Color(0.25, 0.25, 0.25))
	for quad in [[a - side, a + side, b + side, b - side], [a - up, a + up, b + up, b - up]]:
		for i in [0, 1, 2, 0, 2, 3, 2, 1, 0, 3, 2, 0]:
			st.set_normal(Vector3.UP)
			st.add_vertex(quad[i])


static func _bulb(st: SurfaceTool, c: Vector3, r: float, col: Color) -> void:
	var tips := [Vector3(0, r * 1.3, 0), Vector3(0, -r * 1.3, 0)]
	var ring := [Vector3(r, 0, 0), Vector3(0, 0, r), Vector3(-r, 0, 0), Vector3(0, 0, -r)]
	st.set_color(col)
	for t in 2:
		for i in 4:
			var p: Vector3 = ring[i]
			var q: Vector3 = ring[(i + 1) % 4]
			var tri := [c + tips[t], c + q, c + p] if t == 0 else [c + tips[t], c + p, c + q]
			for v: Vector3 in tri:
				st.set_normal((v - c).normalized())
				st.add_vertex(v)


## The Lads' picture for the state of the fight.
func set_mood(m: String) -> void:
	if m == mood or won:
		return
	mood = m
	for k in _lads.size():
		var lad := _lads[k]
		(lad.material_override as StandardMaterial3D).albedo_texture = texture(m)
		if not is_inside_tree():
			continue
		# A hop as the picture changes.
		var tw := lad.create_tween()
		tw.tween_interval(0.07 * k)
		tw.tween_property(lad, "position:y", _homes[k].y + 0.22, 0.1).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.tween_property(lad, "position:y", _homes[k].y, 0.14).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)


## The fight is won: the Lads tumble off the heap and run for the forest, the
## star lights and then every string of lights. `now`: already won when we
## got here (a late state), so show the end of it.
func celebrate(now := false) -> void:
	if won:
		return
	set_mood(DISMAY)
	won = true
	if _tween:
		_tween.kill()
	if now or not is_inside_tree():
		for lad in _lads:
			lad.visible = false
		_light_star(1.0)
		for s in _strings:
			_light_string(s)
		return
	_tween = create_tween()
	_tween.set_parallel(true)
	for k in _lads.size():
		var lad := _lads[k]
		var side := -1.0 if _homes[k].x < 0.2 else 1.0
		var down := Vector3(_homes[k].x + side * 2.2, 0.0, _homes[k].z + 0.6)
		var off := Vector3(side * 9.0, 0.0, tree_back + 5.0)
		var t := 0.5 + 0.18 * k
		_tween.tween_property(lad, "position", down, 0.5).set_delay(t).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		_tween.tween_property(lad, "rotation:z", TAU * side, 0.5).set_delay(t)
		_tween.tween_property(lad, "position", off, 1.3).set_delay(t + 0.55).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
		_tween.tween_callback(func(): lad.visible = false).set_delay(t + 1.9)
	_tween.tween_method(_light_star, 0.0, 1.0, 1.2).set_delay(1.6)
	_tween.tween_callback(func():
		if is_inside_tree():
			CombatSound.play(self, _star.global_position if _star else global_position, "catch", 0.0)).set_delay(1.6)
	for k in _strings.size():
		var s := _strings[k]
		_tween.tween_callback(func():
			_light_string(s)
			if is_inside_tree():
				CombatSound.play(self, global_position + Vector3(0, 4, 0), "bell", -10.0)).set_delay(2.9 + 0.3 * k)


func _light_star(u: float) -> void:
	if _star == null:
		return
	_star.visible = u > 0.0
	_star.scale = Vector3.ONE * lerpf(0.3, 1.0, u)
	_star_light.light_energy = 2.2 * u


func _light_string(s: MeshInstance3D) -> void:
	(s.material_override as StandardMaterial3D).albedo_color = Color(1.6, 1.6, 1.6)


## The fight starts over (or the hole does): the Lads are back on the heap
## and every light is dark.
func reset() -> void:
	if _tween:
		_tween.kill()
	won = false
	mood = ""
	for k in _lads.size():
		_lads[k].visible = true
		_lads[k].position = _homes[k]
		_lads[k].rotation = Vector3(0, PI, 0)
	set_mood(PEEK)
	_light_star(0.0)
	for s in _strings:
		(s.material_override as StandardMaterial3D).albedo_color = Color(0.16, 0.17, 0.2)


# ---------------------------------------------------------------- the pictures

static func texture(pose: String) -> Texture2D:
	if not _textures.has(pose):
		_textures[pose] = ImageTexture.create_from_image(paint(pose))
	return _textures[pose]


## A Lad's picture for a pose, painted like the cutouts (pure image work).
static func paint(pose: String) -> Image:
	var k := Cutout.PAINT_SCALE
	var img := Image.create(128 * k, 128 * k, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var shapes := _shapes(pose)
	for s in shapes:
		if s.get("body", false):
			Cutout._paint(img, s, 6.0, Cutout.CARD)
	for s in shapes:
		if s.get("body", false):
			Cutout._paint(img, s, 2.0, Color(0.1, 0.08, 0.1))
	for s in shapes:
		Cutout._paint(img, s, 0.0, s.col)
	img.generate_mipmaps()
	return img


static func _shapes(pose: String) -> Array:
	var skin := Color(0.93, 0.74, 0.6)
	var tunic := Color(0.2, 0.46, 0.27)
	var dark := Color(0.07, 0.05, 0.08)
	var out: Array = []
	match pose:
		THROW:
			# Head and shoulders, both arms up holding a small present.
			out = [
				{"t": "trap", "y0": 104.0, "y1": 128.0, "cx": 64.0, "w0": 26.0, "w1": 32.0, "col": tunic, "body": true},
				{"t": "line", "a": Vector2(42, 110), "b": Vector2(30, 46), "w": 11.0, "col": tunic, "body": true},
				{"t": "line", "a": Vector2(86, 110), "b": Vector2(98, 46), "w": 11.0, "col": tunic, "body": true},
				{"t": "rect", "a": Vector2(34, 6), "b": Vector2(94, 40), "col": Color(0.72, 0.14, 0.14), "body": true},
				{"t": "rect", "a": Vector2(59, 6), "b": Vector2(69, 40), "col": Color(0.95, 0.8, 0.35)},
				{"t": "rect", "a": Vector2(34, 19), "b": Vector2(94, 27), "col": Color(0.95, 0.8, 0.35)},
				{"t": "ellipse", "c": Vector2(30, 42), "r": Vector2(8, 8), "col": skin, "body": true},
				{"t": "ellipse", "c": Vector2(98, 42), "r": Vector2(8, 8), "col": skin, "body": true},
			]
			out.append_array(Cutout._lad_head(32.0))
		DISMAY:
			# Hands to his cheeks, mouth a round O.
			out = [
				{"t": "trap", "y0": 104.0, "y1": 128.0, "cx": 64.0, "w0": 26.0, "w1": 32.0, "col": tunic, "body": true},
				{"t": "line", "a": Vector2(40, 122), "b": Vector2(30, 92), "w": 11.0, "col": tunic, "body": true},
				{"t": "line", "a": Vector2(88, 122), "b": Vector2(98, 92), "w": 11.0, "col": tunic, "body": true},
			]
			out.append_array(Cutout._lad_head(24.0))
			out.append_array([
				{"t": "ellipse", "c": Vector2(32, 90), "r": Vector2(9, 10), "col": skin, "body": true},
				{"t": "ellipse", "c": Vector2(96, 90), "r": Vector2(9, 10), "col": skin, "body": true},
				{"t": "ellipse", "c": Vector2(64, 101), "r": Vector2(13, 9), "col": Color(0.72, 0.72, 0.74)},
				{"t": "ellipse", "c": Vector2(64, 101), "r": Vector2(6, 7), "col": dark},
				{"t": "line", "a": Vector2(47, 72), "b": Vector2(58, 76), "w": 5.0, "col": skin},
				{"t": "line", "a": Vector2(81, 72), "b": Vector2(70, 76), "w": 5.0, "col": skin},
				{"t": "line", "a": Vector2(48, 76), "b": Vector2(58, 72), "w": 3.0, "col": dark},
				{"t": "line", "a": Vector2(80, 76), "b": Vector2(70, 72), "w": 3.0, "col": dark},
			])
		_:
			# Peeking: his head and two hands on the edge he looks over.
			out = Cutout._lad_head(40.0)
			out.append_array([
				{"t": "ellipse", "c": Vector2(26, 120), "r": Vector2(9, 8), "col": skin, "body": true},
				{"t": "ellipse", "c": Vector2(102, 120), "r": Vector2(9, 8), "col": skin, "body": true},
			])
	return out
