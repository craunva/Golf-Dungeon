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
## Rails, posts, floor edges, pits and tee in Blender stonework (TileKit)
## instead of grey-box boxes. Looks only. Casey approved the look 2026-12-21.
var tile_kit := false
## Another set of the kit's pieces by its models' prefix (TileKit.piece):
## "ship_" is ship's timber. "" = the stonework.
var kit_set := ""
## Enemy kind -> the look its cutouts wear in this theme (Cutout.LOOK_BASE);
## kinds not listed wear their own picture.
var enemy_looks := {}
## What a ball sounds like off its rails: "stone" or "wood" (GameSound).
var wall_sound := "stone"
## For tools and tests: every theme in the old grey-box boxes, to compare.
static var grey_box := false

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
		"deep":
			return _deep()
		"yule":
			return _yule()
		"reef":
			return _reef()
		"fleet":
			return _fleet()
		"forge":
			return _forge()
		"forge_hall":
			return _forge_hall()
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
	t.tile_kit = false   # (the style tests keep their own flat or painted boxes)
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
	t.tile_kit = false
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
	t.tile_kit = not grey_box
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


## "The Drowned Hall" (bonus chapter, 2026-12-20): under the sea, in the
## realm of Ran and Aegir. Sea-grass felt, barnacled blue-grey stone, drift
## wood, and Aegir's gold (his hall is lit by gold, not fire). The same
## palette roles as the dungeon, so every tile and prop builds unchanged;
## the `env_*` keys give the water colours to build_environment and `mood`.
static func _deep() -> HoleTheme:
	var t := _dungeon()
	t.id = "deep"
	t.palette.merge({
		"felt": Color("#3F8F6A"),
		"stone_light": Color("#8FA3A6"),
		"stone_dark": Color("#34464F"),
		"torch": Color("#FFD27A"),
		"shadow": Color("#061620"),
		"gold": Color("#E8C24A"),
		"accent": Color("#62E0C8"),
		"wood": Color("#8C7A62"),
		"wood_dark": Color("#4E4436"),
		"iron": Color("#3E5258"),
		"clay": Color("#8E6A58"),
		"bone": Color("#D6D2BE"),
		"wax": Color("#E4E2CC"),
		# Water (open sky = looking up at the surface far above).
		"env_sky_top": Color("#0B3550"),
		"env_sky_horizon": Color("#1E6670"),   # = env_fog, so the far sea floor has no seam
		"env_ground": Color("#1E6670"),
		"env_fog": Color("#1E6670"),
		"env_ambient": Color("#6FB6BC"),
		"env_key": Color("#C8F2EC"),
	}, true)
	return t


## "The Longest Night" (bonus chapter, 2026-12-20): the Christmas village of
## Holly Haven on the longest night. Felt stays green (the Christmas colour
## that makes snow read); the base is snow-dusted cobble; rails are dark
## timber with snow lying along the top and the corner posts are candy canes
## (`rail_material`, `post_material`: one shader each, no extra geometry).
## `env_night` makes build_environment hang a night sky with stars and a green
## aurora whatever the hole's enclosure, with slow snowfall round the camera.
static func _yule() -> HoleTheme:
	var t := _dungeon()
	t.id = "yule"
	t.wall_sound = "wood"
	t.tile_kit = false   # its own timber rails and candy-cane posts
	t.palette.merge({
		"felt": Color("#4C8A46"),
		"stone_light": Color("#AEB6C2"),
		"stone_dark": Color("#434A5A"),
		"torch": Color("#FFC56E"),
		"shadow": Color("#0A1024"),
		"gold": Color("#EFC04A"),
		"danger": Color("#C4322E"),
		"accent": Color("#7FE3C8"),
		"wood": Color("#8A5D38"),
		"wood_dark": Color("#4E3524"),
		"iron": Color("#3C4150"),
		"timber": Color("#5A3E2A"),
		"snow": Color("#EEF2F8"),
		"candy": Color("#C4322E"),
		"env_night": true,
		"env_sky_top": Color("#070B1F"),
		"env_sky_horizon": Color("#1B2A4E"),
		"env_fog": Color("#18244A"),
		"env_ambient": Color("#8FA2D8"),
		"env_key": Color("#C4D4FF"),
		"env_aurora": Color("#4FE0A0"),
		"env_aurora_high": Color("#7A6CE0"),
	}, true)
	return t


## "Wreck Reef" (chapter 2 "The Ascent", 2026-12-21): wrecked longships
## snagged on floating rocks, at night under the cloud the fleet sails above.
## Felt stays green. With the tile kit (the default) rails and stones are
## the dungeon's Blender stonework recoloured to the reef's grey rock
## (`kit_stone`, see kit_material; oak was tried and read as wooden blocks:
## real ship's-timber pieces belong to the reef scenery step). In grey-box
## the rails are weathered oak and the posts tarred timber (`rail`, `post`
## roles). `env_night` with `env_cloud` hangs a still, overcast night sky: a
## cloud ceiling with one warm rift, a sea of cloud below, no stars, no
## aurora, no snowfall (as the concept picture, chapter2/1-wreck-reef.jpg).
## Wind lanes read against it (pale gusts). First pass.
static func _reef() -> HoleTheme:
	var t := _dungeon()
	t.id = "reef"
	t.enemy_looks = {CombatRules.SHIELD: "oarsmen", CombatRules.CASTER: "raven", CombatRules.BOWLER: "barrel_roller",
			CombatRules.RUNE_STONE: "great_horn"}
	t.palette.merge({
		"felt": Color("#4F8C4A"),
		"stone_light": Color("#7C7F8C"),
		"stone_dark": Color("#3A3D4A"),
		"rail": Color("#7A6046"),
		"kit_stone": Color("#7C7F8C"),
		"post": Color("#3B2E28"),
		"torch": Color("#FFB45E"),
		"shadow": Color("#070A14"),
		"gold": Color("#E8BC46"),
		"accent": Color("#7FD8D0"),
		"wood": Color("#806042"),
		"wood_dark": Color("#463428"),
		"iron": Color("#454A56"),
		"env_night": true,
		"env_cloud": true,
		"env_sky_top": Color("#222C52"),
		"env_sky_horizon": Color("#141C40"),
		"env_fog": Color("#141C40"),
		"env_ambient": Color("#93A4CC"),
		"env_key": Color("#CBD6FF"),
		"env_aurora": Color("#4A5690"),      # the cloud's paler bellies and the heaps below
		"env_aurora_high": Color("#D2B08E"),  # the rift where the dawn above shows through
	}, true)
	return t


## "The Fleet" (chapter 2's handcrafted half, 2026-12-21): the living fleet
## above the cloud at dawn. Felt a fresher green in the low gold light; the
## tile kit in ship's timber (`kit_set`): strapped and lashed rails, bollards,
## planked sides. `env_dawn` hangs the dawn sky whatever the hole's enclosure
## (`DAWN_SKY`: the sun low in the east over a lit sea of cloud, the dark
## banked up in the north over Golfhalla), a warm key light from the sun's
## side and a far haze. Enemies keep the reef's looks.
static func _fleet() -> HoleTheme:
	var t := _dungeon()
	t.id = "fleet"
	t.wall_sound = "wood"
	t.kit_set = "ship_"   # rails, posts and blocks in ship's timber, not stonework
	t.enemy_looks = {CombatRules.SHIELD: "oarsmen", CombatRules.CASTER: "raven", CombatRules.BOWLER: "barrel_roller",
			CombatRules.RUNE_STONE: "great_horn"}
	t.palette.merge({
		"felt": Color("#5FA050"),
		"stone_light": Color("#8A6A46"),
		"stone_dark": Color("#5E4630"),
		"rail": Color("#B08A58"),
		"post": Color("#5A4030"),
		"torch": Color("#FFC878"),
		"shadow": Color("#2A2438"),
		"gold": Color("#E8BC46"),
		"accent": Color("#7FD8D0"),
		"wood": Color("#9A7448"),
		"wood_dark": Color("#5A4030"),
		"iron": Color("#4A4E5A"),
		"env_dawn": true,
		"env_sky_top": Color("#3F6FB4"),
		"env_sky_horizon": Color("#F2C79A"),
		"env_fog": Color("#E6C4AA"),
		"env_ambient": Color("#C2CCE6"),
		"env_key": Color("#FFDDB0"),
		"env_sun": Color("#FFB868"),          # the glow round the sun
		"env_cloud_lit": Color("#F4E2D0"),    # the sea of cloud below, where the sun catches it
		"env_cloud_shade": Color("#8E9CC4"),  # and in its hollows
		"env_dark": Color("#3A3350"),         # the dark over Golfhalla, to the north
	}, true)
	return t


## "The Old Workings" (chapter 5 "The Club Forge", 2026-12-24): the dwarves'
## worked-out caverns over a lake of molten metal. The same stonework in dark
## basalt, felt a shade smokier than the dungeon's, soot-black iron.
## `env_cave` makes build_environment fill the cavern with warm dark whatever
## the hole's enclosure; `molten` puts metal in the pits instead of stakes.
static func _forge() -> HoleTheme:
	var t := _dungeon()
	t.id = "forge"
	t.enemy_looks = {CombatRules.SLIME: "slag", CombatRules.SHIELD: "strikers", CombatRules.CASTER: "stoker", CombatRules.BOWLER: "slag_roller"}
	t.palette.merge({
		"felt": Color("#4F8347"),
		"stone_light": Color("#6E6C70"),
		"stone_dark": Color("#343034"),
		"kit_stone": Color("#6E6C70"),
		"torch": Color("#F0913A"),
		"shadow": Color("#150E0D"),
		"gold": Color("#E2B044"),
		"accent": Color("#D9A05A"),
		"wood": Color("#7C5534"),
		"wood_dark": Color("#48311F"),
		"iron": Color("#4C484B"),
		"molten": true,
		"env_cave": true,
		"env_fog": Color("#21140F"),
		"env_ambient": Color("#A0989C"),
		"env_key": Color("#FFEAD6"),
		"env_haze": Vector2(16.0, 125.0),
	}, true)
	t.kit_set = "soot_"   # soot where the barrow's stones carry moss
	return t


## "The Great Forge" (chapter 5's handcrafted half): the hall the dwarves
## still work in. Paler dressed stone, more light from the hearths, and air
## one can see a long way through.
static func _forge_hall() -> HoleTheme:
	var t := _forge()
	t.id = "forge_hall"
	t.palette.merge({
		"felt": Color("#53894A"),
		"stone_light": Color("#8C8078"),
		"stone_dark": Color("#433B38"),
		"kit_stone": Color("#8C8078"),
		"env_fog": Color("#2E1E16"),
		"env_ambient": Color("#AFA29C"),
		"env_haze": Vector2(30.0, 210.0),
		"base_in": 0.09,   # the course's own piers stand round the greens
	}, true)
	return t


## The forge's light (themes with `env_cave`). GUESSes.
const CAVE_AMBIENT := 0.8
const CAVE_KEY := 0.85


## Where the dawn sun stands (the fleet theme): low in the east, a little
## south. The key light comes from the same side but higher (DAWN_KEY), or
## every rail would throw a shadow right across the felt.
const DAWN_SUN := Vector3(1.0, 0.17, 0.42)
const DAWN_KEY := Vector3(1.0, 0.62, 0.42)
const DAWN_AMBIENT := 0.9
const DAWN_KEY_ENERGY := 1.15


## Rails (straight, curved, thin, corner posts): the wall stone, a theme's
## own "rail" colour, or for a theme with a "timber" role dark wood with snow
## on every face that looks up.
func rail_material(shade := 0) -> Material:
	if palette.has("rail"):
		return material("rail")   # one material whatever the shade: one draw
	if not palette.has("timber"):
		return material("stone_light", shade)
	# One material whatever the shade: every rail of a hole merges into one
	# mesh (three shades were three draws, and three more in every shadow pass).
	if not _mats.has("rail"):
		_mats["rail"] = _snow_topped(palette.timber, false)
	return _mats["rail"]


## The tile kit's material: the shared palette swatches, or for a theme with
## other colours a copy whose stone, wood and metal columns are the theme's
## (each keeps its four tones).
func kit_material() -> Material:
	var base: StandardMaterial3D = load(PaletteMesher.MAT_PATH)
	if id != "deep" and not palette.has("kit_stone"):
		return base
	if not _mats.has("kit"):
		var img := base.albedo_texture.get_image()
		if img.is_compressed():
			img.decompress()
		img.convert(Image.FORMAT_RGBA8)
		var tones := img.get_height() / 4
		var wide := img.get_width() / PaletteMesher.KEYS.size()
		for pair in [["stone", "stone_light"], ["wood", "wood"], ["wood_dark", "wood_dark"], ["iron", "iron"], ["clay", "clay"], ["gold", "gold"], ["moss", "felt"], ["flame", "torch"]]:
			var x := PaletteMesher.KEYS.find(pair[0]) * wide
			var mid := img.get_pixel(x + wide / 2, tones + tones / 2)
			for t in 4:
				var was := img.get_pixel(x + wide / 2, t * tones + tones / 2)
				var c: Color = palette[pair[1]]
				if pair[0] == "stone" and palette.has("kit_stone"):
					c = palette.kit_stone   # the kit's rails and stones in the theme's own colour
				img.fill_rect(Rect2i(x, t * tones, wide, tones), Color(minf(1.0, c.r * was.r / maxf(mid.r, 0.01)), minf(1.0, c.g * was.g / maxf(mid.g, 0.01)), minf(1.0, c.b * was.b / maxf(mid.b, 0.01))))
		var m: StandardMaterial3D = base.duplicate()
		m.albedo_texture = ImageTexture.create_from_image(img)
		_mats["kit"] = m
	return _mats["kit"]


## The sides and underside of the floor slabs: with the tile kit they only
## show between the foundation stones, as dark mortar.
func base_material() -> Material:
	return material("stone_dark", 1) if tile_kit else material("stone_light", 1)


## Corner posts: as the rails, or candy canes (red and white stripes, snow on top).
func post_material() -> Material:
	if palette.has("post"):
		return material("post")
	if not palette.has("candy"):
		return material("stone_light", 2)
	if not _mats.has("post"):
		_mats["post"] = _snow_topped(palette.candy, true)
	return _mats["post"]


func _snow_topped(c: Color, stripes: bool) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = SNOW_TOP
	m.set_shader_parameter("base", c)
	m.set_shader_parameter("snow", palette.get("snow", Color.WHITE))
	m.set_shader_parameter("stripes", 1.0 if stripes else 0.0)
	return m


static var SNOW_TOP: Shader = _snow_top_shader()

static func _snow_top_shader() -> Shader:
	var sh := Shader.new()
	sh.code = """shader_type spatial;
render_mode cull_disabled;
uniform vec3 base : source_color = vec3(0.35, 0.24, 0.16);
uniform vec3 snow : source_color = vec3(0.93, 0.95, 0.97);
uniform float stripes = 0.0;
varying vec3 wn;
varying vec3 wp;
void vertex() {
	wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}
void fragment() {
	float up = smoothstep(0.55, 0.75, wn.y);
	vec3 c = base;
	if (stripes > 0.5) {
		float t = fract((wp.y + (wp.x + wp.z) * 0.7) / 0.085);
		c = mix(base, vec3(0.95, 0.94, 0.92), step(0.5, t));
	}
	ALBEDO = mix(c, snow, up);
	ROUGHNESS = mix(0.8, 0.95, up);
}
"""
	return sh


## Overrides for the chapter scenery's moods (ChapterStage._apply_mood,
## MoundBuilder.mood keys): "inside" a sunken mound or "outdoor" on the
## sea floor. {} for the dungeon, which keeps the mound moods as they are.
func mood(kind: String) -> Dictionary:
	if palette.has("env_dawn"):
		# The same out on every deck, and the numbers build_environment sets.
		return {"ambient_color": palette.env_ambient, "ambient_energy": DAWN_AMBIENT, "background_color": palette.env_sky_horizon,
				"fog_color": palette.env_fog, "fog_density": 1.0, "moon_energy": DAWN_KEY_ENERGY, "light": palette.torch}
	if palette.has("env_cave"):
		return {"ambient_color": palette.env_ambient, "ambient_energy": CAVE_AMBIENT, "background_color": palette.env_fog,
				"fog_color": palette.env_fog, "fog_density": 1.0, "moon_energy": CAVE_KEY, "light": palette.torch}
	if palette.has("env_night"):
		# The longest night: the same all through the forest (it has no
		# mounds), and the same numbers build_environment sets.
		return {"ambient_color": palette.env_ambient, "ambient_energy": NIGHT_AMBIENT, "background_color": palette.env_sky_horizon,
				"fog_color": palette.env_fog, "fog_density": NIGHT_FOG, "moon_energy": NIGHT_MOON, "light": palette.torch}
	if id != "deep":
		return {}
	if kind == "outdoor":
		return {"ambient_color": Color("#5FA4AE"), "ambient_energy": 0.85, "background_color": Color("#0E3E4A"),
				"fog_color": Color("#1E6670"), "fog_density": 0.02, "moon_energy": 1.0, "light": Color("#9CF0E0")}
	return {"ambient_color": Color("#4E8890"), "ambient_energy": 0.8, "background_color": Color("#041218"),
			"fog_color": Color("#0E3340"), "fog_density": 0.034, "moon_energy": 0.35, "light": Color("#FFD48A")}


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


## The winter night (theme "yule"): ambient and moon bright enough that snow
## and felt read, thin fog so the trees fade into the dark. GUESSes.
const NIGHT_AMBIENT := 0.95
const NIGHT_MOON := 1.0
const NIGHT_FOG := 0.011


func build_environment(parent: Node, hole: HoleData) -> void:
	var env := WorldEnvironment.new()
	env.name = "Environment"
	var e := Environment.new()
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var shadow: Color = palette.shadow
	if palette.has("env_night"):
		# A night sky whatever the enclosure: every hole of the chapter is
		# out of doors. The sky is still (no TIME), so it is drawn once.
		var sky := Sky.new()
		var sm := ShaderMaterial.new()
		sm.shader = CLOUD_SKY if palette.has("env_cloud") else NIGHT_SKY
		sm.set_shader_parameter("top", palette.env_sky_top)
		sm.set_shader_parameter("horizon", palette.env_sky_horizon)
		sm.set_shader_parameter("aurora_low", palette.env_aurora)
		sm.set_shader_parameter("aurora_high", palette.env_aurora_high)
		sky.sky_material = sm
		sky.radiance_size = Sky.RADIANCE_SIZE_32
		e.background_mode = Environment.BG_SKY
		e.sky = sky
		e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		e.ambient_light_color = palette.env_ambient
		e.ambient_light_energy = NIGHT_AMBIENT
		e.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
		e.fog_enabled = true
		e.fog_light_color = palette.env_fog
		e.fog_density = NIGHT_FOG
		e.fog_sky_affect = 0.0
		if palette.has("snow"):
			var fall := Snowfall.new()
			fall.name = "Snowfall"
			parent.add_child(fall)
	elif palette.has("env_dawn"):
		# Dawn above the cloud, whatever the enclosure. Still, like the night skies.
		var sky := Sky.new()
		var sm := ShaderMaterial.new()
		sm.shader = DAWN_SKY
		sm.set_shader_parameter("top", palette.env_sky_top)
		sm.set_shader_parameter("horizon", palette.env_sky_horizon)
		sm.set_shader_parameter("sun_glow", palette.env_sun)
		sm.set_shader_parameter("cloud_lit", palette.env_cloud_lit)
		sm.set_shader_parameter("cloud_shade", palette.env_cloud_shade)
		sm.set_shader_parameter("dark", palette.env_dark)
		sm.set_shader_parameter("sun_dir", DAWN_SUN.normalized())
		sky.sky_material = sm
		sky.radiance_size = Sky.RADIANCE_SIZE_32
		e.background_mode = Environment.BG_SKY
		e.sky = sky
		e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		e.ambient_light_color = palette.env_ambient
		e.ambient_light_energy = DAWN_AMBIENT
		e.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
		# Far ships, the bridge and Golfhalla melt into the morning haze.
		e.fog_enabled = true
		e.fog_mode = Environment.FOG_MODE_DEPTH
		e.fog_light_color = palette.env_fog
		e.fog_density = 1.0
		e.fog_depth_begin = 90.0
		e.fog_depth_end = 700.0
		e.fog_depth_curve = 0.9
		e.fog_sky_affect = 0.0
	elif palette.has("env_cave"):
		# The forge's caverns: warm dark on every side, closing in with distance.
		e.background_mode = Environment.BG_COLOR
		e.background_color = palette.env_fog
		e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		e.ambient_light_color = palette.env_ambient
		e.ambient_light_energy = CAVE_AMBIENT
		e.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
		e.fog_enabled = true
		e.fog_mode = Environment.FOG_MODE_DEPTH
		e.fog_light_color = palette.env_fog
		e.fog_density = 1.0
		e.fog_depth_begin = (palette.env_haze as Vector2).x
		e.fog_depth_end = (palette.env_haze as Vector2).y
		e.fog_depth_curve = 0.8
	elif hole.enclosure == "open_sky":
		# Dusk courtyard: purple to amber sky, same palette.
		var sky := dusk_sky()
		var deep := palette.has("env_fog")
		if deep:
			sky = Sky.new()
			var sm := ProceduralSkyMaterial.new()
			sm.sky_top_color = palette.env_sky_top
			sm.sky_horizon_color = palette.env_sky_horizon
			sm.ground_horizon_color = palette.env_ground
			sm.ground_bottom_color = shadow
			sm.sun_angle_max = 1.0   # no sun disc down here
			sm.sky_curve = 0.25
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
		dusk_haze(e)
		if deep:
			# Under water: the murk closes in much nearer than the dusk haze,
			# so the far sea floor melts into the water colour (the far land
			# and mountains of the barrow valley are not built down here).
			e.ambient_light_color = palette.env_ambient
			e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
			e.ambient_light_energy = 0.85
			e.fog_light_color = palette.env_fog
			e.fog_density = 1.0
			e.fog_depth_begin = 28.0
			e.fog_depth_end = 150.0
			e.fog_depth_curve = 1.4
			e.fog_sky_affect = 1.0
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
		if palette.has("env_fog"):
			e.ambient_light_color = palette.env_ambient
			e.fog_light_color = (palette.env_fog as Color).darkened(0.5)
			e.fog_density = 0.03
	env.environment = e
	parent.add_child(env)

	# Cool, dim key light from above so shapes read; torches add the warmth.
	var moon := DirectionalLight3D.new()
	moon.name = "Moonlight"
	moon.rotation_degrees = KEY_ANGLES
	moon.light_color = palette.get("env_key", Color("#B9B6E8"))
	moon.light_energy = 0.7 if hole.enclosure == "indoor" else 0.9
	if palette.has("env_night"):
		moon.light_energy = NIGHT_MOON
	if palette.has("env_dawn"):
		moon.basis = Basis.looking_at(-DAWN_KEY.normalized(), Vector3.UP)
		moon.light_energy = DAWN_KEY_ENERGY
	if palette.has("env_cave"):
		moon.light_energy = CAVE_KEY
	if hole.enclosure == "open_sky" and not (palette.has("env_cave") or palette.has("env_night") or palette.has("env_dawn") or palette.has("env_fog")):
		dusk_key(moon, 1.0)
	moon.shadow_enabled = true
	moon.directional_shadow_max_distance = 25.0
	apply_shadow_quality(moon)
	parent.add_child(moon)


## The dusk haze's strength at its far end (ChapterStage fades it in with this).
const DUSK_FOG := 0.7
const DUSK_FOG_COLOR := Color("#8A6A80")

## The distance haze of every dusk outdoors (open-sky holes, and chapter 1's
## run once the camera is out of the barrows: ChapterStage._apply_mood).
static func dusk_haze(e: Environment, strength := 1.0) -> void:
	e.fog_mode = Environment.FOG_MODE_DEPTH
	e.fog_light_color = DUSK_FOG_COLOR
	e.fog_density = DUSK_FOG * strength
	e.fog_depth_begin = 120.0
	e.fog_depth_end = 1900.0
	e.fog_depth_curve = 0.8
	e.fog_sky_affect = 0.0


## The key light's usual angles: high and cool, so shapes read indoors.
const KEY_ANGLES := Vector3(-62, 35, 0)
const KEY_COOL := Color("#B9B6E8")
## Out at dusk it is the last of the sun: low from over the fjord (+Z), warm.
const DUSK_KEY_ANGLES := Vector3(-34, 24, 0)
const DUSK_KEY_COLOR := Color("#EBC9B4")

## Turns the key light from the indoor one (`t` 0) to the low warm dusk (1).
static func dusk_key(light: DirectionalLight3D, t: float) -> void:
	light.light_color = KEY_COOL.lerp(DUSK_KEY_COLOR, t)
	light.rotation_degrees = KEY_ANGLES.lerp(DUSK_KEY_ANGLES, t)


static func dusk_sky() -> Sky:
	var sky := Sky.new()
	var sm := ShaderMaterial.new()
	sm.shader = DUSK_SKY
	sky.sky_material = sm
	sky.radiance_size = Sky.RADIANCE_SIZE_32
	return sky


static var DUSK_SKY: Shader = _dusk_sky_shader()

## Dusk over the barrow valley (2026-12-23): amber along the horizon, deepest
## where the sun went down over the fjord (+Z), through rose up to indigo,
## with a few long flat clouds lit from below. No sun disc and nothing that
## glows: Casey wants the scenery calm. Below the horizon it is the haze's own
## colour, so land that ends melts into it. Still (no TIME), drawn once.
static func _dusk_sky_shader() -> Shader:
	var sh := Shader.new()
	sh.code = """shader_type sky;
uniform vec3 top : source_color = vec3(0.165, 0.14, 0.31);
uniform vec3 mauve : source_color = vec3(0.4, 0.28, 0.46);
uniform vec3 rose : source_color = vec3(0.71, 0.43, 0.45);
uniform vec3 horizon : source_color = vec3(0.86, 0.58, 0.39);
uniform vec3 haze : source_color = vec3(0.54, 0.415, 0.5);
uniform vec3 cloud_lit : source_color = vec3(0.87, 0.57, 0.46);
uniform vec3 cloud_shade : source_color = vec3(0.4, 0.29, 0.44);
uniform vec2 sun_way = vec2(0.2, 0.98);
float hash(vec2 p) {
	// No sin(): the GPU rounded it differently from call to call, which cut the clouds along the noise grid.
	vec3 q = fract(vec3(p.xyx) * 0.1031);
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}
float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
float fbm(vec2 p) {
	return noise(p) * 0.55 + noise(p * 2.1 + 3.7) * 0.3 + noise(p * 4.3 + 9.1) * 0.15;
}
void sky() {
	vec3 d = normalize(EYEDIR);
	float sunward = dot(normalize(d.xz + vec2(0.00001)), normalize(sun_way)) * 0.5 + 0.5;
	// The band of warm light stands higher toward the sunset.
	float h = max(d.y, 0.0) / mix(0.62, 1.15, sunward * sunward);
	vec3 low = mix(mix(rose, horizon, 0.45), horizon, sunward);
	vec3 c = mix(low, rose, smoothstep(0.0, 0.16, h));
	c = mix(c, mauve, smoothstep(0.1, 0.4, h));
	c = mix(c, top, smoothstep(0.3, 0.95, h));
	// Long flat clouds, thin near the horizon and gone overhead.
	vec2 uv = d.xz / (max(d.y, 0.0) + 0.16);
	float n = fbm(uv * vec2(0.55, 1.5) + vec2(4.0, 7.0));
	float body = smoothstep(0.54, 0.66, n) * smoothstep(0.03, 0.12, d.y) * (1.0 - smoothstep(0.35, 0.7, d.y));
	float under = smoothstep(0.02, -0.05, fbm((uv + vec2(0.0, 0.22)) * vec2(0.55, 1.5) + vec2(4.0, 7.0)) - n);
	vec3 cloud = mix(cloud_lit, cloud_shade, clamp(under * 0.7 + (1.0 - sunward) * 0.55, 0.0, 1.0));
	c = mix(c, mix(cloud, c, smoothstep(0.1, 0.6, d.y) * 0.5), body * 0.7);
	COLOR = mix(c, haze, smoothstep(0.004, -0.03, d.y));
}
"""
	return sh


static var NIGHT_SKY: Shader = _night_sky_shader()
static var DAWN_SKY: Shader = _dawn_sky_shader()

## The fleet's dawn (chapter 2): seen from above the cloud. Below the
## horizon a sea of cloud in lit heaps and blue hollows; above it peach up
## to blue, a glow and the sun's disc low in `sun_dir`, thin high streaks,
## and in the north (-Z, where the course runs to) a low dark bank: the
## evil over Golfhalla. Still (no TIME), so it is drawn once.
static func _dawn_sky_shader() -> Shader:
	var sh := Shader.new()
	sh.code = """shader_type sky;
uniform vec3 top : source_color = vec3(0.25, 0.44, 0.7);
uniform vec3 horizon : source_color = vec3(0.95, 0.78, 0.6);
uniform vec3 sun_glow : source_color = vec3(1.0, 0.72, 0.4);
uniform vec3 cloud_lit : source_color = vec3(0.96, 0.89, 0.82);
uniform vec3 cloud_shade : source_color = vec3(0.56, 0.61, 0.77);
uniform vec3 dark : source_color = vec3(0.23, 0.2, 0.31);
uniform vec3 sun_dir = vec3(0.91, 0.15, 0.38);
float hash(vec2 p) {
	// No sin(): the GPU rounded it differently from call to call, which cut the clouds along the noise grid.
	vec3 q = fract(vec3(p.xyx) * 0.1031);
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}
float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
float fbm(vec2 p) {
	return noise(p) * 0.5 + noise(p * 2.1 + 3.7) * 0.3 + noise(p * 4.3 + 9.1) * 0.2;
}
void sky() {
	vec3 d = normalize(EYEDIR);
	vec2 flat_d = normalize(d.xz + vec2(0.00001));
	float sunward = max(dot(flat_d, normalize(sun_dir.xz)), 0.0);
	vec3 c;
	if (d.y < 0.0) {
		// The sea of cloud: heaps that catch the sun, hollows in shade.
		vec2 uv = d.xz / (0.22 - d.y);
		float heaps = fbm(uv * 1.7 + vec2(2.0, 8.0));
		vec3 sea = mix(cloud_shade, cloud_lit, smoothstep(0.32, 0.72, heaps));
		sea = mix(sea, sun_glow, pow(sunward, 5.0) * 0.3 * (1.0 - smoothstep(0.0, 0.5, -d.y)));
		sea = mix(sea, cloud_shade * 0.9, smoothstep(0.35, 1.0, -d.y) * 0.5);
		c = mix(horizon, sea, smoothstep(0.0, 0.07, -d.y));
	} else {
		c = mix(horizon, top, pow(clamp(d.y, 0.0, 1.0), 0.42));
		c = mix(c, sun_glow, pow(sunward, 4.0) * (1.0 - smoothstep(0.0, 0.5, d.y)) * 0.7);
		vec2 uv = d.xz / (d.y + 0.22);
		float streak = fbm(uv * vec2(0.5, 2.0) + vec2(5.0, 1.0));
		c = mix(c, mix(horizon, vec3(1.0), 0.4), smoothstep(0.55, 0.85, streak) * 0.4 * smoothstep(0.03, 0.3, d.y));
		// The dark over Golfhalla, low in the north.
		float north = max(-flat_d.y, 0.0);
		float bank = pow(north, 2.5) * (1.0 - smoothstep(0.04, 0.42, d.y));
		float rag = fbm(uv * 0.8 + vec2(9.0, 3.0));
		c = mix(c, dark, clamp(bank * smoothstep(0.2, 0.62, rag + bank * 0.5), 0.0, 1.0) * 0.85);
		float s = dot(d, normalize(sun_dir));
		c = mix(c, vec3(1.0, 0.94, 0.8), smoothstep(0.9988, 0.9995, s));
	}
	COLOR = c;
}
"""
	return sh

static func _night_sky_shader() -> Shader:
	var sh := Shader.new()
	sh.code = """shader_type sky;
uniform vec3 top : source_color = vec3(0.03, 0.04, 0.12);
uniform vec3 horizon : source_color = vec3(0.1, 0.16, 0.3);
uniform vec3 aurora_low : source_color = vec3(0.3, 0.9, 0.6);
uniform vec3 aurora_high : source_color = vec3(0.5, 0.4, 0.9);
float hash(vec2 p) {
	// No sin(): the GPU rounded it differently from call to call, which cut the clouds along the noise grid.
	vec3 q = fract(vec3(p.xyx) * 0.1031);
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}
float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
void sky() {
	vec3 d = normalize(EYEDIR);
	vec3 c = mix(horizon, top, pow(clamp(d.y, 0.0, 1.0), 0.45));
	if (d.y < 0.0) {
		c = horizon * (1.0 + d.y * 0.5);
	} else {
		// Stars: one in some squares of a grid laid on the dome.
		vec2 uv = d.xz / (d.y + 0.4) * 46.0;
		vec2 g = floor(uv);
		float s = hash(g);
		vec2 f = fract(uv) - 0.5 - (vec2(hash(g + 3.1), hash(g + 7.7)) - 0.5) * 0.6;
		float star = step(0.93, s) * smoothstep(0.16 * (0.5 + hash(g + 1.3)), 0.0, length(f));
		c += vec3(0.9, 0.93, 1.0) * star * smoothstep(0.02, 0.25, d.y);
		// The aurora: a curtain across the northern half (-Z), a sharp
		// lower hem fading upward, in rays.
		float az = atan(d.x, -d.z);
		float hem = 0.2 + 0.07 * sin(az * 2.3 + 1.0) + 0.06 * noise(vec2(az * 3.0, 4.0));
		float band = d.y - hem;
		float curtain = smoothstep(0.0, 0.025, band) * smoothstep(0.42, 0.03, band);
		float rays = 0.45 + 0.55 * noise(vec2(az * 26.0, 1.7));
		float north = smoothstep(2.6, 1.3, abs(az));
		c += mix(aurora_low, aurora_high, clamp(band * 3.2, 0.0, 1.0)) * curtain * rays * north * 0.4;
	}
	COLOR = c;
}
"""
	return sh


static var CLOUD_SKY: Shader = _cloud_sky_shader()

## The night under the cloud (theme "reef"): a low overcast ceiling in slow
## rolls, paler where it is thin, with one rift where the dawn above the
## cloud leaks through; darker toward the horizon and below it, where the
## reef hangs over a second sea of cloud. Still (no TIME), so it is drawn
## once. The same uniforms as NIGHT_SKY: aurora_low is the cloud's pale
## bellies, aurora_high the light in the one rift to the north.
static func _cloud_sky_shader() -> Shader:
	var sh := Shader.new()
	sh.code = """shader_type sky;
uniform vec3 top : source_color = vec3(0.1, 0.13, 0.21);
uniform vec3 horizon : source_color = vec3(0.04, 0.06, 0.12);
uniform vec3 aurora_low : source_color = vec3(0.34, 0.38, 0.48);
uniform vec3 aurora_high : source_color = vec3(0.56, 0.63, 0.78);
float hash(vec2 p) {
	// No sin(): the GPU rounded it differently from call to call, which cut the clouds along the noise grid.
	vec3 q = fract(vec3(p.xyx) * 0.1031);
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}
float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
float fbm(vec2 p) {
	return noise(p) * 0.5 + noise(p * 2.1 + 3.7) * 0.3 + noise(p * 4.3 + 9.1) * 0.2;
}
void sky() {
	vec3 d = normalize(EYEDIR);
	vec3 c;
	if (d.y < 0.0) {
		// Below the reef: a second sea of cloud far down, in soft heaps.
		vec2 uv = d.xz / (0.3 - d.y);
		float heaps = fbm(uv * 1.6 + vec2(2.0, 8.0));
		float down = smoothstep(0.0, 0.3, -d.y);
		c = mix(horizon, horizon * 0.62, down);
		c = mix(c, aurora_low * 0.6, smoothstep(0.42, 0.78, heaps) * down * 0.55);
	} else {
		// The ceiling as a flat sheet far overhead, seen in perspective.
		vec2 uv = d.xz / (d.y + 0.18);
		float rolls = fbm(uv * 1.1 + vec2(4.0, 1.5));
		float up = smoothstep(0.0, 0.5, d.y);
		c = mix(horizon, top, pow(clamp(d.y, 0.0, 1.0), 0.35));
		c = mix(c, aurora_low, smoothstep(0.35, 0.8, rolls) * 0.5 * up);
		// One rift, to the north (-Z), where the dawn above leaks through.
		vec2 r = (uv - vec2(0.35, -1.5)) * vec2(0.55, 1.0);
		// Torn: a thin, ragged glow between the rolls, dusky at its rim.
		float rag = fbm(uv * vec2(0.9, 3.2) + vec2(1.0, 6.0));
		float rift = smoothstep(1.0, 0.1, length(r) + (rolls - 0.5) * 0.9);
		rift *= smoothstep(0.72, 0.28, rag);
		vec3 leak = mix(aurora_low * 1.15, aurora_high, smoothstep(0.35, 0.95, rift));
		c = mix(c, leak, rift * 0.42 * smoothstep(0.05, 0.4, d.y));
	}
	// A grain of noise: the dark gradients band in 8 bits without it.
	c += (hash(d.xz * 937.0 + d.y * 211.0) - 0.5) * 0.005;
	COLOR = max(c, vec3(0.0));
}
"""
	return sh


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
	if palette.has("timber"):
		return _make_lamp(with_light)
	var root := Node3D.new()
	root.name = "Torch"
	if tile_kit:
		TileKit.use(self)
		var model := TileKit.scaled("tile_torch", Vector3.ONE, Transform3D.IDENTITY)
		model.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF   # the flame is the light
		root.add_child(model)
		root.add_child(TileKit.shadow_box(Vector3(0.12, 0.78, 0.12), Transform3D(Basis.IDENTITY, Vector3(0, 0.37, 0))))
		if with_light:
			root.add_child(_torch_light())
		return root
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
		root.add_child(_torch_light())
	return root


func _torch_light() -> OmniLight3D:
	var light := OmniLight3D.new()
	light.light_color = palette.torch
	light.light_energy = 2.2
	light.omni_range = 5.0
	light.omni_attenuation = 1.4
	light.position = Vector3(0, 0.95, 0)
	return light


## The winter village's corner lamp, where the dungeon has a wall torch: a
## short timber post with a glowing box lantern under a little snow cap.
## Decor only, no collision; the same light budget as the torch.
func _make_lamp(with_light: bool) -> Node3D:
	var root := Node3D.new()
	root.name = "Torch"
	# Post, plates and roof are the rails' own timber (its snow lies on the
	# roof by itself), so a lamp adds no draw of its own but the glass.
	for part in [[Vector3(0.09, 0.62, 0.09), 0.31, rail_material()],
			[Vector3(0.2, 0.03, 0.2), 0.635, rail_material()],
			[Vector3(0.13, 0.16, 0.13), 0.73, material("torch")],
			[Vector3(0.24, 0.05, 0.24), 0.835, rail_material()]]:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = part[0]
		mi.mesh = bm
		mi.position = Vector3(0, part[1], 0)
		mi.material_override = part[2]
		if part[2] == material("torch"):
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF   # it is the light
		root.add_child(mi)
	if with_light:
		var light := OmniLight3D.new()
		light.light_color = palette.torch
		light.light_energy = 2.4
		light.omni_range = 5.5
		light.omni_attenuation = 1.3
		light.position = Vector3(0, 0.95, 0)
		root.add_child(light)
	return root
