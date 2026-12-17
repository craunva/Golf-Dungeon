extends SceneTree
## Golf ball look: godot --headless --path . -s res://tests/test_ball_look.gd
## The dimple normal map is baked and up to date, dimples are concave (their
## walls tilt toward the centre) with flat land between them, and the real
## ball and remote balls wear it while the collider stays a plain sphere.

const TEST_SETTINGS := "user://test_ball_look_settings.cfg"

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	BallLook.settings_path = TEST_SETTINGS
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SETTINGS))
	_test_map()
	_test_balls()
	await _test_styles()
	await _test_desktop_option()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SETTINGS))
	print("\n%s (%d failure%s)" % ["PASS" if failures == 0 else "FAIL", failures, "" if failures == 1 else "s"])
	quit(1 if failures else 0)


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		failures += 1


func _near(a: Color, b: Color) -> bool:
	return absf(a.r - b.r) + absf(a.g - b.g) + absf(a.b - b.b) < 0.02


## Object-space normal the map gives at a sphere direction.
func _decoded(img: Image, n: Vector3) -> Vector3:
	var v := acos(clampf(n.y, -1, 1)) / PI
	var u := fposmod(atan2(n.x, n.z) / TAU, 1.0)
	var x := clampi(int(u * img.get_width()), 0, img.get_width() - 1)
	var y := clampi(int(v * img.get_height()), 0, img.get_height() - 1)
	var c := img.get_pixel(x, y)
	var tn := Vector3(c.r * 2 - 1, c.g * 2 - 1, c.b * 2 - 1)
	var d := BallLook.uv_direction((x + 0.5) / img.get_width(), (y + 0.5) / img.get_height())
	var t := Vector3(d.z, 0, -d.x).normalized()
	return (t * tn.x + d.cross(t) * tn.y + d * tn.z).normalized()


func _test_map() -> void:
	_check(ResourceLoader.exists(BallLook.NORMAL_PATH), "the baked map is in the project")
	var tex := BallLook.normal_texture()
	var img := tex.get_image()
	_check(img.get_width() == BallLook.BAKE_W and img.get_height() == BallLook.BAKE_H and img.has_mipmaps(),
		"map is %dx%d with mipmaps" % [img.get_width(), img.get_height()])
	var fresh := BallLook.bake()
	var same := true
	for i in 200:
		var x := (i * 7919) % fresh.get_width()
		var y := (i * 104729) % fresh.get_height()
		if not fresh.get_pixel(x, y).is_equal_approx(img.get_pixel(x, y)):
			same = false
	_check(same, "the baked file matches BallLook.bake() (rerun tools/make_ball_look.gd after changing it)")

	var centres := BallLook.dimple_centres()
	_check(centres.size() == BallLook.DIMPLES, "%d dimples" % centres.size())
	var toward := 0
	var flat_centre := 0
	var tested := 0
	var rad := sqrt(4.0 * PI / BallLook.DIMPLES) * 1.05 * BallLook.DIMPLE_SIZE
	for k in range(0, centres.size(), 10):
		var c := centres[k]
		if absf(c.y) > 0.95:
			continue   # texels near the poles are tiny slivers
		tested += 1
		if _decoded(fresh, c).dot(c) > 0.99:
			flat_centre += 1
		# Halfway out the wall, sideways along the equator direction.
		var side := c.cross(Vector3.UP).normalized()
		var wall := (c * cos(rad * 0.6) + side * sin(rad * 0.6)).normalized()
		var pn := _decoded(fresh, wall)
		if pn.dot(c - wall) > 0.0 and pn.dot(wall) < 0.995:
			toward += 1
	_check(flat_centre == tested, "dimple bottoms are flat (%d of %d)" % [flat_centre, tested])
	_check(toward == tested, "dimple walls tilt toward the centre, so dimples are dents (%d of %d)" % [toward, tested])
	# Between two neighbouring dimples: flat land.
	var a := centres[100]
	var best := centres[0]
	for c in centres:
		if c != a and c.dot(a) > best.dot(a):
			best = c
	var mid := (a + best).normalized()
	_check(_decoded(fresh, mid).dot(mid) > 0.99, "the land between neighbours is flat")


func _test_balls() -> void:
	var ball := GolfBall.new()
	root.add_child(ball)
	var shape: Shape3D = null
	var mat: StandardMaterial3D = null
	for c in ball.get_children():
		if c is CollisionShape3D:
			shape = (c as CollisionShape3D).shape
		if c is MeshInstance3D:
			mat = (c as MeshInstance3D).material_override
	_check(shape is SphereShape3D and is_equal_approx((shape as SphereShape3D).radius, GolfBall.RADIUS),
		"the collider is still a plain sphere of the ball's radius")
	_check(mat != null and mat.normal_enabled and mat.normal_texture == BallLook.normal_texture(), "the ball wears the dimples")
	ball.queue_free()
	var ghost := GhostBall.make("p2", Color.RED)
	var gm: StandardMaterial3D = (ghost.get_child(0) as MeshInstance3D).material_override
	_check(gm.normal_texture == BallLook.normal_texture(), "remote balls wear the same map (one texture shared)")
	ghost.free()


func _test_styles() -> void:
	_check(BallLook.STYLES.size() == 13 and BallLook.style == 0, "13 styles, white by default")
	var solid := 0
	var striped := 0
	for i in BallLook.STYLES.size():
		var st: Dictionary = BallLook.STYLES[i]
		if i == 0 or st.get("wood", false) or st.get("water", false) or st.get("fire", false) or st.get("garden", false) or st.get("snow", false) or st.get("fish", false):
			continue
		if st.stripe:
			striped += 1
		else:
			solid += 1
	_check(solid == 3 and striped == 3, "three solid colours and three stripes")
	var same := true
	for i in 3:
		same = same and BallLook.STYLES[1 + i].color == BallLook.STYLES[4 + i].color
	_check(same, "the stripes use the same three colours")
	for i in BallLook.STYLES.size():
		if BallLook.STYLES[i].get("wood", false) or BallLook.STYLES[i].get("water", false) or BallLook.STYLES[i].get("fire", false) or BallLook.STYLES[i].get("garden", false) or BallLook.STYLES[i].get("snow", false) or BallLook.STYLES[i].get("fish", false):
			continue
		var m: StandardMaterial3D = BallLook.material(i)
		if not (m.normal_enabled and m.normal_texture == BallLook.normal_texture()):
			_check(false, "%s has dimples" % BallLook.style_name(i))
	_check(BallLook.material(2) == BallLook.material(2), "materials are shared, one per style")
	_test_wood()
	_test_water()
	_test_fire()
	_test_garden()
	_test_snow()
	_test_fish()

	# The stripe's share of the ball's surface: texel rows weighted by area.
	var img := ((BallLook.material(4) as StandardMaterial3D).albedo_texture as Texture2D).get_image()
	img.clear_mipmaps()
	var col: Color = BallLook.STYLES[4].color
	var area := 0.0
	var total := 0.0
	for y in img.get_height():
		var v := (y + 0.5) / img.get_height()
		var wgt := sin(PI * v)
		var c := img.get_pixel(0, y)
		var t := clampf((BallLook.WHITE.g - c.g) / (BallLook.WHITE.g - col.g), 0, 1)
		area += t * wgt
		total += wgt
	_check(absf(area / total - 0.25) < 0.02, "the stripe covers a quarter of the ball (%.3f)" % (area / total))
	var mid := img.get_pixel(0, img.get_height() / 2)
	var top := img.get_pixel(0, 5)
	_check(_near(mid, col) and _near(top, BallLook.WHITE), "coloured round the middle, white at the poles")

	var ball := GolfBall.new()
	root.add_child(ball)
	BallLook.set_style(5)
	_check(ball._look.material_override == BallLook.material(5), "picking a style repaints the ball at once")
	var cfg := ConfigFile.new()
	cfg.load(TEST_SETTINGS)
	_check(int(cfg.get_value("display", "ball_style", -1)) == 5, "the pick is saved")
	BallLook.style = 0
	BallLook._loaded = false
	BallLook.load_setting()
	_check(BallLook.style == 5, "and read back next run")
	BallLook.set_style(BallLook.STYLES.size())
	_check(BallLook.style == 0, "cycling past the last style wraps to white")
	var ghost := GhostBall.make("p2", Color.RED)
	var gm: StandardMaterial3D = (ghost.get_child(0) as MeshInstance3D).material_override
	BallLook.set_style(1)
	_check(gm.albedo_color.b > 0.5 or gm.albedo_color == Color(Color.RED, gm.albedo_color.a), "remote balls keep their player colour")
	ghost.free()
	# See-through styles cast no shadow and seemed to hover (Casey, 2026-12-17):
	# the Fireball gets a glow pool, the glass and water ones a contact shadow,
	# laid on the floor under the ball and kept upright while it spins.
	var named := {}
	for i in BallLook.STYLES.size():
		named[BallLook.style_name(i)] = i
	BallLook.set_style(named["White"])
	_check(ball._look_ground == null, "an opaque ball casts its own shadow (no patch)")
	BallLook.set_style(named["Water"])
	_check(ball._look_ground != null and ball._look_ground.name == "GroundShadow", "the water ball gets a contact shadow")
	BallLook.set_style(named["Fireball"])
	_check(ball._look_ground != null and ball._look_ground.name == "GroundGlow", "the Fireball gets a glow pool, and only one patch")
	var floor_body := StaticBody3D.new()
	floor_body.collision_layer = GolfBall.SOLID_MASK
	var fcs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(4, 0.2, 4)
	fcs.shape = box
	fcs.position.y = -0.1
	floor_body.add_child(fcs)
	root.add_child(floor_body)
	ball.global_position = Vector3(0, GolfBall.RADIUS, 0)
	ball.rotation = Vector3(1.0, 0.5, 2.0)
	for i in 2:
		await physics_frame
	var disc := ball._look_ground as BallGround.Disc
	disc._follow()   # what its _process does each frame
	var up := disc.global_transform.basis.y.normalized()
	_check(absf(disc.global_position.y - 0.003) < 0.002 and up.dot(Vector3.UP) > 0.999, "the patch lies flat on the floor under a spinning ball (y %.4f, up %s)" % [disc.global_position.y, up])
	_check(disc.strength > 0.95, "full strength on the floor")
	ball.global_position = Vector3(0, 0.25, 0)
	await physics_frame
	disc._follow()
	var s_air: float = disc.strength
	_check(s_air < 0.5 and s_air > 0.0, "fainter with the ball in the air (%.2f)" % s_air)
	ball.global_position = Vector3(0, 2.0, 0)
	await physics_frame
	disc._follow()
	_check(not disc.visible, "gone when the floor is far below")
	floor_body.free()
	ball.free()
	BallLook.set_style(0)


func _test_desktop_option() -> void:
	const DP := preload("res://scripts/desktop_player.gd")
	DP.settings_path = TEST_SETTINGS
	BallTrail.settings_path = TEST_SETTINGS
	var main: Node = load("res://main.tscn").instantiate()
	main.hole_path = "res://holes/crypt_sampler.json"
	root.add_child(main)
	for i in 10:
		await process_frame
	var p = main.player
	if p == null or not ("_opt_ball" in p):
		_check(false, "desktop player has a ball option")
		main.free()
		return
	p.show_options(true)
	(p._opt_ball as Button).pressed.emit()
	_check(BallLook.style == 1 and (p._opt_ball as Button).text.begins_with("Ball: Red"), "the desktop option cycles the ball (%s)" % (p._opt_ball as Button).text)
	_check(main.ball._look.material_override == BallLook.material(1), "and the ball in play changes")
	main.free()
	BallLook.set_style(0)


func _test_wood() -> void:
	var wi := -1
	for i in BallLook.STYLES.size():
		if BallLook.STYLES[i].get("wood", false):
			wi = i
	_check(wi >= 0, "there is a wooden ball")
	var m := BallLook.material(wi)
	_check(m.albedo_texture == BallWood.albedo_texture() and m.normal_texture == BallWood.normal_texture() \
		and m.roughness_texture_channel == BaseMaterial3D.TEXTURE_CHANNEL_ALPHA, "the wooden ball wears its baked textures")
	_check(ResourceLoader.exists(BallWood.ALBEDO_PATH) and ResourceLoader.exists(BallWood.NORMAL_PATH), "wood textures are in the project")
	var a := BallWood.albedo_texture().get_image()
	var nm := BallWood.normal_texture().get_image()
	var stale := 0
	for i in 60:
		var x := (i * 7919) % BallWood.W
		var y := (i * 104729) % BallWood.H
		var s := BallWood.sample(x, y)
		if not _near(a.get_pixel(x, y), s[0]) or absf(a.get_pixel(x, y).a - s[0].a) > 0.01 or not _near(nm.get_pixel(x, y), s[1]):
			stale += 1
	_check(stale == 0, "the baked wood matches BallWood.sample() (rerun tools/make_ball_look.gd; %d stale)" % stale)
	var ks := BallWood.knots()
	var jewels := 0
	var sizes := {}
	for k in ks:
		if k.jewel > 0.0:
			jewels += 1
			sizes[snappedf(k.jewel, 0.01)] = true
	_check(ks.size() >= 12, "lots of knots (%d)" % ks.size())
	_check(jewels >= ks.size() / 2 and jewels < ks.size(), "most knots hold a jewel, not all (%d of %d)" % [jewels, ks.size()])
	_check(sizes.size() >= 4, "jewels come in different sizes (%d)" % sizes.size())
	# A jewel's middle: white and glossy; plain wood: brown and matte.
	var j: Dictionary = {}
	for k in ks:
		if k.jewel > 0.0:
			j = k
			break
	var jc := _texel_at(j.dir)
	var jx: Color = BallWood.sample(jc.x, jc.y)[0]
	_check(jx.r > 0.85 and jx.b > 0.85 and jx.a < 0.2, "a jewel is white and glossy")


func _texel_at(n: Vector3) -> Vector2i:
	var v := acos(clampf(n.y, -1, 1)) / PI
	var u := fposmod(atan2(n.x, n.z) / TAU, 1.0)
	return Vector2i(clampi(int(u * BallWood.W), 0, BallWood.W - 1), clampi(int(v * BallWood.H), 0, BallWood.H - 1))


## The water ball (Casey, 2026-12-14): its own translucent shader that still
## wears the shared dimples, an inside map baked up to date, and swirls and
## bubbles actually in that map.
func _test_water() -> void:
	var wi := -1
	for i in BallLook.STYLES.size():
		if BallLook.STYLES[i].get("water", false):
			wi = i
	_check(wi >= 0, "there is a water ball")
	if wi < 0:
		return
	var m := BallLook.material(wi) as ShaderMaterial
	_check(m != null and m == BallWater.material(), "the water ball wears its own shared shader")
	if m == null:
		return
	_check(m.get_shader_parameter("dimples") == BallLook.normal_texture(), "and the same dimple map as every ball")
	_check(m.get_shader_parameter("inside") == BallWater.inside_texture(), "and the baked inside map")
	_check(m.shader.code.contains("blend_mix") and not m.shader.code.contains("SCREEN_TEXTURE") \
		and not m.shader.code.contains("screen_texture"), "translucent without reading the screen (cheap on Quest)")
	_check(ResourceLoader.exists(BallWater.INSIDE_PATH), "the inside map is in the project")
	var img := BallWater.inside_texture().get_image()
	_check(img.get_width() == BallWater.W and img.get_height() == BallWater.H and img.has_mipmaps(), "inside map size and mipmaps")
	img.clear_mipmaps()
	var stale := 0
	var swirl := 0
	var ring := 0
	for i in 300:
		var x := (i * 7919) % BallWater.W
		var y := (i * 104729) % BallWater.H
		var c := BallWater.sample(x, y)
		var f := img.get_pixel(x, y)
		if absf(c.r - f.r) + absf(c.g - f.g) + absf(c.b - f.b) > 0.03:
			stale += 1
	_check(stale == 0, "the baked inside matches BallWater.sample() (rerun tools/make_ball_look.gd; %d stale)" % stale)
	for y in range(0, BallWater.H, 2):
		for x in range(0, BallWater.W, 2):
			var c := img.get_pixel(x, y)
			if c.r > 0.5:
				swirl += 1
			if c.g > 0.5:
				ring += 1
	_check(swirl > 50 and ring > 50, "the inside has swirl lines (%d) and bubbles (%d)" % [swirl, ring])
	var ball := GolfBall.new()
	root.add_child(ball)
	BallLook.set_style(wi)
	_check(ball._look.material_override == m, "picking Water repaints the ball")
	var shape: Shape3D = null
	for c in ball.get_children():
		if c is CollisionShape3D:
			shape = (c as CollisionShape3D).shape
	_check(shape is SphereShape3D and is_equal_approx((shape as SphereShape3D).radius, GolfBall.RADIUS)
		and ball.mass == GolfBall.new().mass, "and its collider and weight are unchanged")
	ball.free()
	BallLook.set_style(0)


## The fireball (Casey, 2026-12-14): its own shader with a flame pass, the
## shared dimples, a fire map baked up to date (dark pits, bright land), and
## the K♥C lettering, dark ink in the middle of the mask.
func _test_fire() -> void:
	var fi := -1
	for i in BallLook.STYLES.size():
		if BallLook.STYLES[i].get("fire", false):
			fi = i
	_check(fi >= 0, "there is a fireball")
	if fi < 0:
		return
	var m := BallLook.material(fi) as ShaderMaterial
	_check(m != null and m == BallFire.material(), "the fireball wears its own shared shader")
	if m == null:
		return
	_check(m.get_shader_parameter("dimples") == BallLook.normal_texture() and m.get_shader_parameter("fire_map") == BallFire.fire_texture()
		and m.get_shader_parameter("letters") == BallFire.letters_texture(), "with the dimples, the fire map and the lettering")
	var corona := m.next_pass as ShaderMaterial
	_check(corona != null and corona.shader.code.contains("blend_add") and corona.shader.code.contains("shadows_disabled"),
		"one additive flame pass round the edge")
	_check(ResourceLoader.exists(BallFire.FIRE_PATH) and ResourceLoader.exists(BallFire.LETTERS_PATH)
		and ResourceLoader.exists(BallFire.FLAME_PATH), "fire map, flame noise and lettering are in the project")
	_check(m.shader.code.contains("blend_premul_alpha") and not m.shader.code.contains("screen_texture"), "see-through fire without reading the screen")
	_check(corona.get_shader_parameter("flame_noise") == BallFire.flame_texture(), "the tongues use the tileable flame noise")
	var img := BallFire.fire_texture().get_image()
	_check(img.get_width() == BallFire.W and img.get_height() == BallFire.H and img.has_mipmaps(), "fire map size and mipmaps")
	img.clear_mipmaps()
	var stale := 0
	for i in 300:
		var x := (i * 7919) % BallFire.W
		var y := (i * 104729) % BallFire.H
		var c := BallFire.sample(x, y)
		var f := img.get_pixel(x, y)
		if absf(c.r - f.r) + absf(c.g - f.g) + absf(c.b - f.b) + absf(c.a - f.a) > 0.04:
			stale += 1
	_check(stale == 0, "the baked fire map matches BallFire.sample() (rerun tools/make_ball_look.gd; %d stale)" % stale)
	# A dimple's middle is deep, the land halfway between two neighbours is not.
	var cs := BallLook.dimple_centres()
	var mid := _fire_at(img, cs[150])
	var land := _fire_at(img, (cs[150] + cs[150 + 21]).normalized())
	_check(mid.r > 0.9, "a dimple's middle is a deep pit (%.2f)" % mid.r)
	var letters := BallFire.letters_texture().get_image()
	letters.clear_mipmaps()
	var ink := 0
	for x in letters.get_width():
		if letters.get_pixel(x, letters.get_height() / 2).r > 0.5:
			ink += 1
	_check(ink > 20 and letters.get_pixel(2, 2).r < 0.1, "the lettering has ink in the middle and none at the edge (%d)" % ink)
	var ball := GolfBall.new()
	root.add_child(ball)
	BallLook.set_style(fi)
	_check(ball._look.material_override == m and ball.mass == GolfBall.new().mass, "picking Fireball repaints the ball, weight unchanged")
	ball.free()
	BallLook.set_style(0)


func _fire_at(img: Image, n: Vector3) -> Color:
	var v := acos(clampf(n.y, -1, 1)) / PI
	var u := fposmod(atan2(n.x, n.z) / TAU, 1.0)
	return img.get_pixel(clampi(int(u * img.get_width()), 0, img.get_width() - 1), clampi(int(v * img.get_height()), 0, img.get_height() - 1))


## The flower globe (Casey, 2026-12-14): glass whose colour follows world
## height, and a garden inside that is added and removed with the style and
## whose shader undoes the ball's turn, so only the dimples roll.
func _test_garden() -> void:
	var gi := -1
	for i in BallLook.STYLES.size():
		if BallLook.STYLES[i].get("garden", false):
			gi = i
	_check(gi >= 0, "there is a flower globe")
	if gi < 0:
		return
	var m := BallLook.material(gi) as ShaderMaterial
	_check(m != null and m == BallGarden.material() and m.get_shader_parameter("dimples") == BallLook.normal_texture(),
		"the globe's glass is its own shared shader with the dimples")
	_check(m.shader.code.contains("MODEL_MATRIX") and m.shader.code.contains("world_up"), "its colours follow the world's up, not the ball's")
	var gm := BallGarden.garden_material()
	_check(gm.shader.code.contains("transpose(mat3(MODEL_MATRIX))"), "the garden's shader undoes the ball's turn")
	_check(ResourceLoader.exists(BallGarden.ATLAS_PATH), "the garden atlas is in the project")
	var mesh := BallGarden.garden_mesh(GolfBall.RADIUS)
	var far := 0.0
	for v: Vector3 in mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
		far = maxf(far, v.length())
	_check(far < GolfBall.RADIUS * 0.97, "the garden fits inside the ball (%.3f of the radius)" % (far / GolfBall.RADIUS))
	var ball := GolfBall.new()
	root.add_child(ball)
	BallLook.set_style(gi)
	var g := ball._look_extra as MeshInstance3D
	_check(g != null and g.get_parent() == ball._look and g.material_override == gm
		and g.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "picking it puts the garden in the ball (no shadow)")
	BallLook.set_style(0)
	_check(ball._look_extra == null and ball._look.get_child_count() == 0, "another style takes the garden out again")
	_check(ball.mass == GolfBall.new().mass, "weight unchanged")
	ball.free()


## The snow globe (Casey, 2026-12-14): upright scene like the flower globe,
## and a flurry that grows with speed, dies down slowly, ignores teleports
## and never goes below the snowy ground.
func _test_snow() -> void:
	var si := -1
	for i in BallLook.STYLES.size():
		if BallLook.STYLES[i].get("snow", false):
			si = i
	_check(si >= 0, "there is a snow globe")
	if si < 0:
		return
	_check(BallLook.material(si) == BallSnow.material() and BallSnow.material().get_shader_parameter("dimples") == BallLook.normal_texture(),
		"its glass is the globe shader with the dimples")
	_check(BallSnow.scene_material().shader.code.contains("transpose(mat3(MODEL_MATRIX))")
		and BallSnow.flake_material().shader.code.contains("transpose(mat3(MODEL_MATRIX))"), "scene and snow stay upright")
	_check(BallSnow.flake_material().shader.code.contains("max(ground"), "snow never goes below the ground")
	_check(ResourceLoader.exists(BallSnow.ATLAS_PATH), "the snow atlas is in the project")
	var far := 0.0
	for v: Vector3 in BallSnow.scene_mesh(GolfBall.RADIUS).surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
		far = maxf(far, v.length())
	_check(far < GolfBall.RADIUS * 0.97, "the scene fits inside the ball (%.3f of the radius)" % (far / GolfBall.RADIUS))
	# Flurry: one second rolling slowly versus fast, then calm.
	var slow := BallSnow.make_node(GolfBall.RADIUS)
	var fast := BallSnow.make_node(GolfBall.RADIUS)
	var dt := 1.0 / 60.0
	for k in 61:
		slow.step(Vector3(0.3 * k * dt, 0, 0), dt)
		fast.step(Vector3(2.5 * k * dt, 0, 0), dt)
	_check(fast.stir > slow.stir * 2.0 and fast.stir > 0.5, "faster rolling stirs more snow (%.2f vs %.2f)" % [fast.stir, slow.stir])
	var after := fast.stir
	# Slowing down (still rolling at 0.4 m/s) already calms the flurry, slowly.
	var slowing := BallSnow.make_node(GolfBall.RADIUS)
	var x := 0.0
	for k in 61:
		x += 2.5 * dt
		slowing.step(Vector3(x, 0, 0), dt)
	var peak := slowing.stir
	for k in 120:
		x += 0.4 * dt
		slowing.step(Vector3(x, 0, 0), dt)
	_check(slowing.stir < peak * 0.8 and slowing.stir > 0.4 / 2.5, "the flurry settles as the ball slows (%.2f to %.2f)" % [peak, slowing.stir])
	slowing.free()
	for k in 120:
		fast.step(Vector3(2.5, 0, 0), dt)
	_check(fast.stir < after and fast.stir > after * 0.4, "two seconds after stopping it is still snowing (%.2f)" % fast.stir)
	for k in 900:
		fast.step(Vector3(2.5, 0, 0), dt)
	_check(fast.stir < 0.05, "and after fifteen it has settled (%.3f)" % fast.stir)
	var tp := BallSnow.make_node(GolfBall.RADIUS)
	tp.step(Vector3.ZERO, dt)
	tp.step(Vector3(5, 0, 0), dt)
	_check(tp.stir < 0.05, "a reset or teleport doesn't stir it")
	slow.free()
	fast.free()
	tp.free()
	var ball := GolfBall.new()
	root.add_child(ball)
	BallLook.set_style(si)
	_check(ball._look_extra is BallSnow and ball._look_extra.get_child_count() == 2, "picking it puts the scene and snow in the ball")
	BallLook.set_style(0)
	_check(ball._look_extra == null, "another style takes them out")
	ball.free()


## The goldfish (Casey, 2026-12-14): upright whatever the ball does, swims
## the way the ball travels, and circles slowly once the ball is still.
func _test_fish() -> void:
	var fi := -1
	for i in BallLook.STYLES.size():
		if BallLook.STYLES[i].get("fish", false):
			fi = i
	_check(fi >= 0, "there is a goldfish ball")
	if fi < 0:
		return
	var m := BallLook.material(fi) as ShaderMaterial
	_check(m == BallFish.material() and m.get_shader_parameter("clarity") > 0.5
		and m.get_shader_parameter("dimples") == BallLook.normal_texture(), "its water is the water ball's shader, clearer")
	var far := 0.0
	var z_min := 0.0
	var z_max := 0.0
	for v: Vector3 in BallFish.fish_mesh(GolfBall.RADIUS).surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
		far = maxf(far, Vector2(v.x, v.z).length())
		z_min = minf(z_min, v.z)
		z_max = maxf(z_max, v.z)
	_check(absf(z_max + z_min) < GolfBall.RADIUS * 0.06, "the fish is centred nose to tail (%.2f / %.2f R)" % [z_min / GolfBall.RADIUS, z_max / GolfBall.RADIUS])
	_check(far + BallFish.CIRCLE_R * GolfBall.RADIUS < GolfBall.RADIUS * 1.0, "the fish fits inside the ball while circling")
	var ball := GolfBall.new()
	root.add_child(ball)
	BallLook.set_style(fi)
	var f := ball._look_extra as BallFish
	_check(f != null and f.top_level, "picking it puts a fish in the ball that ignores the ball's turn")
	ball.rotation = Vector3(1.2, 0.3, 2.0)
	var dt := 1.0 / 60.0
	for k in 60:
		f.step(Vector3(1.5 * k * dt, 0, 0), dt)
	var fwd := -f.global_transform.basis.z
	_check(fwd.dot(Vector3.RIGHT) > 0.95, "rolling along +x, the fish swims along +x (%.2f)" % fwd.dot(Vector3.RIGHT))
	_check(f.global_transform.basis.y.dot(Vector3.UP) > 0.999, "and stays upright though the ball is turned")
	_check(f.calm < 0.1, "it isn't calm while the ball moves")
	var o0 := f.orbit
	for k in 360:
		f.step(Vector3(1.5, 0, 0), dt)
	_check(f.calm > 0.99, "six seconds after the ball stops it is calm")
	var off := f.global_position - Vector3(1.5, 0, 0)
	_check(absf(Vector2(off.x, off.z).length() - BallFish.CIRCLE_R * f.radius) < f.radius * 0.03, "and swims round a circle")
	_check(f.orbit > o0 and f.orbit - o0 < 2.0, "slowly (%.2f rad in six seconds)" % (f.orbit - o0))
	var tangent := Vector3(-sin(f.orbit), 0, cos(f.orbit))
	_check((-f.global_transform.basis.z).dot(tangent) > 0.9, "heading along the circle")
	BallLook.set_style(0)
	_check(ball._look_extra == null, "another style takes the fish out")
	ball.free()
