class_name HoleTheme
extends RefCounted
## How a hole looks. Themes never change how a hole plays: the builder makes
## the same collision for every theme and only asks the theme for materials,
## decor and the environment. First pass is flat colours (greybox in the
## theme palette), as the design doc suggests, before real meshes are modelled.

var id := "dungeon"
var palette := {}
var _mats := {}
## Art style test themes (2026-12-11, tools/make_style_tests.gd): roles whose
## material gets a tiling painted texture (world triplanar), role -> path.
var textures := {}
var texture_scale := 0.6

## Project setting for the key light's shadow splits. 4 on PC; project.godot
## overrides it to 2 for Android (Quest) with `.android`, because 4 splits
## roughly double the draw calls and triangles (HANDOVER, Performance).
const SHADOW_SPLITS_SETTING := "golf/quality/shadow_splits"


static func get_theme(theme_id: String) -> HoleTheme:
	match theme_id:
		"dungeon_palette":
			return _palette_style()
		"dungeon_painted":
			return _painted_style()
		"dungeon_diorama":
			return _diorama_style()
	# Unknown ids fall back to the dungeon so maps still load.
	if theme_id != "dungeon":
		push_warning("Unknown theme '%s', using dungeon" % theme_id)
	return _dungeon()


## Art style test A (2026-12-11): the palette colours, which Casey picked, so
## since then the same as the dungeon itself.
static func _palette_style() -> HoleTheme:
	var t := _dungeon()
	t.id = "dungeon_palette"
	return t


## Art style test C (2026-12-11): the diorama, bright toy paint.
static func _diorama_style() -> HoleTheme:
	var t := _dungeon()
	t.id = "dungeon_diorama"
	t.palette.merge({
		"felt": Color("#6DAE48"),
		"stone_light": Color("#C4B49A"),
		"stone_dark": Color("#5E5068"),
		"shadow": Color("#2A2338"),
		"gold": Color("#F2C440"),
	}, true)
	return t


## Art style test B (2026-12-11): stone and felt get tiling hand-painted
## textures made by tools/make_style_tests.gd; colours stay the dungeon's.
static func _painted_style() -> HoleTheme:
	var t := _dungeon()
	t.id = "dungeon_painted"
	t.palette.merge({
		"felt": Color("#55813A"),
		"stone_light": Color("#B0A493"),
		"stone_dark": Color("#5A5058"),
		"shadow": Color("#1C1512"),
	}, true)
	var dir := "res://assets/style_test/"
	if ResourceLoader.exists(dir + "hole_stone.png"):
		t.textures = {"stone_light": dir + "hole_stone.png", "stone_dark": dir + "hole_stone.png",
				"felt": dir + "hole_felt.png", "wood": dir + "hole_wood.png", "wood_dark": dir + "hole_wood.png"}
	return t


## "Cozy crypt": chunky toy stone, warm torchlight, moss felt, gold for goals.
static func _dungeon() -> HoleTheme:
	var t := HoleTheme.new()
	t.id = "dungeon"
	# Palette low-poly colours (Casey picked art style A, 2026-12-11), matched
	# to the swatches of the generated barrow (tools/make_barrow.gd).
	t.palette = {
		"felt": Color("#5E8F3E"),
		"stone_light": Color("#A39684"),
		"stone_dark": Color("#4A4148"),
		"torch": Color("#F2A541"),
		"shadow": Color("#1A1420"),
		"gold": Color("#E8B83C"),
		"danger": Color("#C8402E"),
		"accent": Color("#3FC1B0"),
		# Props (2026-12-03): planks, barrels, crates, coffins, candles, bones.
		"wood": Color("#8A5D38"),
		"wood_dark": Color("#553923"),
		"iron": Color("#4A4850"),
		"clay": Color("#A0603E"),
		"bone": Color("#D8CDB2"),
		"wax": Color("#E9DFC4"),
	}
	return t


## Shared material for a palette role. `shade` picks one of a few tints so
## stone blocks are not all identical.
func material(role: String, shade := 0) -> StandardMaterial3D:
	var key := "%s:%d" % [role, shade]
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	var c: Color = palette.get(role, Color.MAGENTA)
	match shade:
		1: c = c.darkened(0.08)
		2: c = c.lightened(0.07)
	m.albedo_color = c
	m.roughness = 0.95 if role == "felt" else 0.8
	if textures.has(role):
		m.albedo_texture = load(textures[role])
		m.uv1_triplanar = true
		m.uv1_world_triplanar = true
		m.uv1_scale = Vector3.ONE * texture_scale
		m.roughness = 1.0
	if role == "gold":
		m.metallic = 0.6
		m.roughness = 0.35
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = 0.35
	elif role == "torch" or role == "accent":
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mats[key] = m
	return m


func build_environment(parent: Node, hole: HoleData) -> void:
	var env := WorldEnvironment.new()
	env.name = "Environment"
	var e := Environment.new()
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var shadow: Color = palette.shadow
	if hole.enclosure == "open_sky":
		# Dusk courtyard: purple to amber sky, same palette.
		var sky := Sky.new()
		var sm := ProceduralSkyMaterial.new()
		sm.sky_top_color = Color("#3A2E5C")
		sm.sky_horizon_color = Color("#E0915A")
		sm.ground_horizon_color = Color("#E0915A").darkened(0.3)
		sm.ground_bottom_color = shadow
		sky.sky_material = sm
		e.background_mode = Environment.BG_SKY
		e.sky = sky
		e.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
		e.ambient_light_energy = 0.6
		# Distance haze (Casey, 2026-12-15: the back-nine valley felt like a
		# diorama): only past 120 m, so holes are untouched and far hills and
		# mountains fade toward the dusk horizon and read as big and far away.
		e.fog_enabled = true
		e.fog_mode = Environment.FOG_MODE_DEPTH
		e.fog_light_color = Color("#8A6A80")
		e.fog_density = 0.7
		e.fog_depth_begin = 120.0
		e.fog_depth_end = 1900.0
		e.fog_depth_curve = 0.8
		e.fog_sky_affect = 0.0
	else:
		# Indoor crypt: deep indigo void and fog, so the hole edges fade out
		# and the drop below feels deep. No ceiling yet (guess: keeps the
		# desktop orbit camera clear; add one once VR clearance rules land).
		e.background_mode = Environment.BG_COLOR
		e.background_color = shadow
		e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		e.ambient_light_color = Color("#6A6390")
		e.ambient_light_energy = 0.8
		e.fog_enabled = true
		e.fog_light_color = shadow.lightened(0.05)
		e.fog_density = 0.02
		e.fog_height = hole.min_floor_y() - 0.6
		e.fog_height_density = 0.6
	env.environment = e
	parent.add_child(env)

	# Cool, dim key light from above so shapes read; torches add the warmth.
	var moon := DirectionalLight3D.new()
	moon.name = "Moonlight"
	moon.rotation_degrees = Vector3(-62, 35, 0)
	moon.light_color = Color("#B9B6E8")
	moon.light_energy = 0.7 if hole.enclosure == "indoor" else 0.9
	moon.shadow_enabled = true
	moon.directional_shadow_max_distance = 25.0
	apply_shadow_quality(moon)
	parent.add_child(moon)


## Shadow splits for this platform (see SHADOW_SPLITS_SETTING). Every scene's
## key light goes through here: holes, workshop, chapter map, VR menus.
static func shadow_mode() -> DirectionalLight3D.ShadowMode:
	match int(ProjectSettings.get_setting(SHADOW_SPLITS_SETTING, 4)):
		1:
			return DirectionalLight3D.SHADOW_ORTHOGONAL
		2:
			return DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	return DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS


static func apply_shadow_quality(light: DirectionalLight3D) -> void:
	light.directional_shadow_mode = shadow_mode()


## Wall torch: iron bracket, flame and a warm light. Decor only, no collision.
func make_torch(with_light: bool) -> Node3D:
	var root := Node3D.new()
	root.name = "Torch"
	var post := MeshInstance3D.new()
	var pm := BoxMesh.new()
	pm.size = Vector3(0.14, 0.7, 0.14)
	post.mesh = pm
	post.position = Vector3(0, 0.35, 0)
	post.material_override = material("stone_dark")
	root.add_child(post)
	var bowl := MeshInstance3D.new()
	var bm := CylinderMesh.new()
	bm.top_radius = 0.11
	bm.bottom_radius = 0.06
	bm.height = 0.08
	bm.radial_segments = 16   # the default 64 is about 1k triangles for an 11 cm bowl
	bm.rings = 1
	bowl.mesh = bm
	bowl.position = Vector3(0, 0.74, 0)
	bowl.material_override = material("stone_dark", 1)
	root.add_child(bowl)
	var flame := MeshInstance3D.new()
	var fm := SphereMesh.new()
	fm.radius = 0.07
	fm.height = 0.2
	fm.radial_segments = 12   # the default 64 x 32 is 4k triangles for a 7 cm glow
	fm.rings = 6
	flame.mesh = fm
	flame.position = Vector3(0, 0.84, 0)
	flame.material_override = material("torch")
	flame.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF   # it is the light
	root.add_child(flame)
	if with_light:
		var light := OmniLight3D.new()
		light.light_color = palette.torch
		light.light_energy = 2.2
		light.omni_range = 5.0
		light.omni_attenuation = 1.4
		light.position = Vector3(0, 0.95, 0)
		root.add_child(light)
	return root
