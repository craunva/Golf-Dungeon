# Golf Dungeon handover

Read this first in every session and update it before you finish (what changed, new decisions, new known issues). **Keep it short**: a few bullets per system, the current state only, no dated change logs, no measurements past the one number you need. Detail, history and the reasons behind numbers live in `HANDOVER_HISTORY.md` (two frozen snapshots: 2026-12-11 and 2026-12-23, about 470 KB): Grep it for a system or constant name, don't read it whole. `README.md` is the player-facing guide, `CAPTURE.md` the capture kit's keys.

Last updated: 2026-12-28 (enemy art redone as carved wooden boards, all twenty enemies, bosses to come, see Enemy art under Combat; 2026-12-27: Crypt Hall and the KayKit pack deleted; 2026-12-26: the desktop aim camera sees through walls, see Desktop player; boss cover as big as its shelter, see Bosses; multiplayer rooms gather in the mead hall and the host picks there, see Multiplayer; falls off the course cost no heart, only traps do, see `CombatRules`; hole workshop and multiplayer menu tidied, see Hole workshop and Multiplayer; 2026-12-25: viking helmets, sheets and clubs, see Ghost bodies and Club looks; random holes start in four ways, see Generator; 2026-12-24: chapter 5, the Club Forge, built whole, see its section; bug hunt over whole runs and co-op, see Runs and chapters, Multiplayer and `play_through` under Tools; Steam page draft and `store_shots`, see Tools; 2026-12-23: tech-debt pass: handover condensed again from 228 KB, the old text is the history file's second snapshot; same day: all nine random holes stay standing, see Kept holes; quality check before marketing, see Look and quality check).

## State of the game

A playable prototype for desktop and PC VR (Casey tests on Quest 3 over Virtual Desktop), plus a standalone Quest APK that runs on his Quest 3 (`tools/export_quest.ps1`); Quest 2 standalone is the last target. You can:
- start in the mead hall (the main menu): Continue, campaign map, practice green (its cup opens Free play: the flat hole list, generator and workshop), guest stone (lobby), options, cosmetics;
- play chapters of 18 holes (9 random, then 9 handcrafted, as one walkable space with scenery), 9-hole runs, single holes, practice runs (`--back9`, `--hole18`);
- chapter 1 "The Barrow" (barrow chain, back nine round the barrow valley course, the Mound-King boss), chapter 2 "The Ascent" (preview: Wreck Reef random nine, fleet back nine, Wind-Eagle boss), chapter 5 "The Club Forge" (preview, built before 3 and 4: cavern random nine, great hall back nine, the Forge-Master), bonus "The Drowned Hall" (sea) and bonus "The Longest Night" (Christmas, snow, Pile of Prank Presents boss);
- combat built into holes, co-op over LAN or online (EOS; PC to Quest cross-play works), VR and desktop together;
- build holes in the workshop (VR tabletop and full desktop mouse and keyboard) and arrange a chapter in the chapter map;
- putt replay, capture kit for trailer footage, ball, ghost, sheet, helmet and club cosmetics.

Not built yet: Steam sign-in and invites, saving a run in progress, cosmetic unlocks, rolling sound.

Design docs (Casey's decisions are in these):
- Hole generator: https://claude.ai/artifact/TGMxJFN7ptxiPFRQkLMghV
- Map designer, themes, save format, multiplayer: https://claude.ai/artifact/EUZQf2SCEu92rnwL8JgnHJ
- Hole building tools: https://claude.ai/artifact/WTR5mFyWLLKLAKN2gXy9Xk
- Desktop putting feel: https://claude.ai/artifact/8DAgLMLJpCkaUqkVLFUdgZ
- Dungeon combat and co-op: https://claude.ai/artifact/UvAv55abxBQVSdAMtFKA1u
- Hub lobby (Claude Doc, read with the Claude Docs connector): https://claude.ai/artifact/GRe5bAxJkdZ7QS6urk9BGQ
- Scenery generation for random holes: https://claude.ai/artifact/1TAaAJJBQkqWw1dM3gTjrW
- Back-nine course concept: https://claude.ai/artifact/N8n1D925gwru8x8CvpZbAJ
- Chapter 1 boss: https://claude.ai/artifact/JVzLZtQyorMY4Q7BrUuif9
- Christmas chapter: https://claude.ai/artifact/89thhKnM5GDUzDxBaju1wz
- Chapter 2 plan: https://claude.ai/artifact/EeGeZBzKXJSQvsYitMBVrt; its boss: https://claude.ai/artifact/KGZGZNPJqSkKYEM9E2ikf5

Engine: Godot 4.7.2 standard (GDScript, not .NET), Jolt physics at 90 ticks/s, mobile renderer, OpenXR.

## Working rules

- Tests: quick suite after every change, full suite before every push, never push with failures (commands below). Write a small test per new kind of mechanic, not per tile, hole or set piece (Casey wants the suite lean and on a fixed hole set). Tests must not pin hand-edited content (Casey, 2026-12-16): check that a saved hole or layout works, not that it equals a value.
- After big changes, render or screenshot the game and look at the pictures yourself.
- Several sessions may share this folder: stage only your own files, `git pull` before pushing, push to `main`.
- When `class_name` scripts are added outside the editor, run the tests with `-Import`. If the open editor shows "Could not find script for class" errors after a pull, restart it; the files are fine.
- Content writer tools (`tools/make_*.gd`) overwrite hand edits to what they write: check `git log` on the target before rerunning one.
- Never print timings from a windowed game piped to a shell: each `print` costs about 15 ms. Collect timings and print them at the end.
- Threads: never make or free nodes with visuals on a thread (crashes). Plain data, Images, `CpuMesh`, off-tree CSG bakes are fine; free their nodes on the main thread. On the main thread wait with `ThreadJoin.wait` / `wait_task`, never plain `wait_to_finish` on a running thread: a thread that reads a mesh needs the main thread to answer, and the game stood still for good.
- `surface_get_arrays` / `PrimitiveMesh.get_mesh_arrays` read back from the GPU (about 100 ms a hole with a window open). Meshes the builder makes keep a CPU copy (`HoleBuilder.kept_mesh`, `add_kept_surface`).
- The test runner fails a suite whose log contains "script error" in any case: never put those words in a check's text.
- Blender models (`assets/blender/*.glb`) and PNGs are git LFS: only the PC can commit them. A cloud thread may build them to look, never stage them. A new glb needs tangents, LODs, shadow meshes and compression turned off in its `.import` (copy another's `[params]`), then `godot --headless --import`.
- godot-ai MCP drives Casey's editor only in sessions on his PC. Blender MCP: open Blender, sidebar (N) > "MCP for Blender" > Connect. Headless Blender scripts (`C:\games\Blender\blender.exe -b -P tools/blender/<x>.py`) are the reproducible source.

## Decisions

- Minigolf with walls, short holes, par 2 to 5; hard holes may leave edges open. Falling costs one stroke and puts the ball back where it was hit; a heart only when it was into a trap (Casey, 2026-12-26).
- Platforms: desktop and PC VR first (Steam), standalone Quest 2 last. Keep Quest 2 limits in mind: few lights, merged meshes, about 100 draw calls (GUESS).
- Holes are JSON (`golfdungeon.hole`), never `.tres`/`.tscn`, so loading a stranger's hole cannot run code. `HoleData` is the only reader and writer. Bump its `VERSION` and add a migration for any format change.
- Tiles come from a code catalog; a theme changes looks only, never collision.
- Floors: collision is the CSG union baked to a trimesh at build time (in runs, ahead on the director's thread); the visible floor is plain slab meshes. Static hole meshes are merged per material.
- Ball physics feel is settled (Walkabout-measured, Casey 2026-12-06 to 12-08). Optimisation and cleanup passes must not change physics constants, the VR swing or the cup. Speed-dependent rails were tried and reverted: don't redo without asking.
- Nothing ever upgrades ball, putter or player power (desktop inputs, combat items, cosmetics, wind all included). Enemies never touch a rolling ball (the Door-Slammer's door is a moving wall, not an attack); cutouts keep the facing they were placed with.
- Generator: seeded guided random walk with planner and physics-bot checks. A chapter is 9 random holes then 9 handcrafted (Casey, 2026-11-28); difficulty ramps up within and across chapters; each chapter has its own generator profile.
- Multiplayer: the host owns the rules, each shooter simulates their own ball (Jolt is not deterministic across machines). Online is Epic Online Services for everyone (lobbies, P2P, relays; PC and Quest), Steam only as a sign-in later; ENet LAN stays as the fallback (Casey, 2026-12-13). The whole campaign must be playable in co-op.
- Runs are one connected space: holes placed by shifting or turning their data. All of a chapter's random holes stand and stay (Casey, 2026-12-23); the handcrafted half builds only nearby ones. You walk to the next hole over the scenery's own ground; a stone walkway only where no scenery stands round both holes (Casey, 2026-12-19).
- Art: style A palette low-poly (Casey, 2026-12-11), props modelled in Blender in the palette (Casey prefers that to generated models). Barrow props stay subtle: stone, earth, wood and moss, corruption glow only where a design calls for it (Casey: the first runestone "looked like a casino").
- Avatars: bedsheet ghosts (four bodies, no arms, the club floats beside), never shown in your own first-person view. Cosmetics = sheets, helmets, clubs, ball styles (all built, all free to pick), trails later; to be unlocked by achievements.
- Hand-built holes get par by hand; bot and suggested par are for the generator. The validator is lax for custom holes.
- No bright or glowy scenery (Casey, 2026-12-23).
- HUD is minimal: no text over the flag, no hole names in the game; details behind H / the pause menu (Casey, 2026-12-01 and 12-20).
- Nothing moves under the player's feet (VR comfort).
- Quest-only quality settings go in project.godot as `.android` overrides (PC keeps its settings).
- Ask Casey before relying on later chapter names (he recalls chapter 2 as "the climb", which it is).

## Systems

Each section says where the code lives and what you need to know before changing it. Grep `HANDOVER_HISTORY.md` for how each piece came to be.

### Game flow (`scripts/main.gd`, `scripts/hole_menu.gd`, `menu.tscn`, `main.tscn`, `hub.tscn`)
- `menu.tscn` is the main scene; its first `_ready` opens the mead hall (`hole_menu.boots_to_hub`; not with `--menu`, `--hole=` or headless). The flat menu lists `res://holes/**` and `user://holes/**` by folder, Generate (difficulty 1-5, bot-checked) and the run picker.
- `main.gd` builds the hole, spawns the ball, picks VR or desktop, counts strokes, reset (R / VR B), the HUD. `take_putt(dir, speed, cap)` is the only way any player hits the ball. `hub.gd` extends it.
- Run args: `--hole=res://holes/x.json`, `--desktop` (forces desktop with a headset connected), `--hub`, `--menu`, `--back9[=N]`, `--hole18[=N]`, `--restore=N`.

### Ball physics (`scripts/ball.gd`, `scripts/ball_physics.gd`)
- 42.7 mm, 45.9 g. Every feel number lives in `ball_physics.gd`: felt drag `felt_decel(v)` (0.3 + 0.6 v to 2 m/s, then +0.15 per m/s), `MAX_PUTT_SPEED` 5.5 (planner's comfortable putt; real caps are 12 m/s), `WALL_BOUNCE` 0.65, `LANDING_BOUNCE` 0.7, slow-stop `SLOW_SPEED` 0.2 / `SLOW_DECEL` 0.9, `REST_TIME` 0.15. Rests only under 2°, freezes at rest.
- Cup (`cup_outcome`, `CUP_*`, `HoleBuilder.CUP_RADIUS` 0.072): plain physics capture; clean drop, rattle-in, lip-out or skim (collisions off during lip-out/skim; a skim clips the far rim).
- Engine gotchas: Jolt adds both materials' bounce, so the ball is bounce 0 / friction 1 and surfaces decide; `bounce_velocity_threshold` 0.05; `speculative_contact_distance` 0.002; the ball is raycast and lifted each step (it sinks into felt); the CSG floor can't take a material, so steep floor faces bounce in script (`_bounce_off_floor_faces`, never adding upward speed); kickers get rail-material skins.
- Pipes (`pipe` object): the ball drops in, hides, rolls out of a hood elsewhere.
- Stuck ball: within `STUCK_RADIUS` 0.15 m for `STUCK_TIME` 3 s without settling goes back with the stroke refunded (`unstick`; combat voids the stroke).
- Out: 2 m below the lowest floor, or just below the scenery floor (`scenery_floor_y`).
- Snow (`ball.snow`, a `SnowField`) and wind (`ball.wind`, a `WindField`) are set by whoever makes a ball (main, HoleBot, the workshop's test ball).

### Ball look and trail (`scripts/ball_look.gd`, `ball_*.gd`, `ball_trail.gd`, `trail_style.gd`)
- `BallLook.STYLES`: plain colours, stripes, jewelled oak (`BallWood`), water, fireball, flower globe, snow globe, goldfish; shared dimple normal map. Textures are baked by `tools/make_ball_look.gd` into `assets/ball/*.res` (`test_ball_look` fails if stale). `BallLook.extra(radius)` adds an upright child (garden, snow, fish); `BallLook.ground` gives see-through styles a contact shadow or glow pool (`BallGround`). Picked in options, the VR pause menu and the hall's cosmetics; only your own ball wears it.
- Trail: a ribbon behind a moving ball, looks in `TrailStyle`; option to turn it off.

### Generator (`scripts/hole_generator.gd`, `hole_planner.gd`, `hole_bot.gd`)
- `generate(difficulty, seed, attempts, progress, opts)` returns `HoleData` or null: a walk from the tee adding straights, corners, ramps, rooms, features, forks and set pieces, checked by `HoleValidator` and the planner; par 2-5. Same seed, same hole.
- `HolePlanner`: waypoints, straight putts with clearance, a 1D roll model over slopes, jumps, snow and wind (`wind_shot`, level felt only). Par = round(0.75 × lay-up putts) + 1. It never banks, times gates or knocks enemies, so par runs high on such holes. It counts a banked wall's bank as wall.
- `HoleBot`: a real ball in its own World3D. `speed_up(k)` must always be paired with `restore()`.
- Profiles (`chapters/profiles/*.json`, merged over `DEFAULT_PROFILE` by `profile_from`): moves, turns, features, rooms, pieces, combat, theme, snow, lanterns, enemy_set, wind, open edges. Defaults keep the menu and plain runs as they were. Chapter 1 `rolling_barrow`, Longest Night `holly_path` (no open edges), chapter 2 `wreck_reef`, Drowned Hall `sea_currents`.
- Hole plans (`scripts/hole_plans.gd`, Casey 2026-12-24: each chapter's random holes much more its own): a profile's `"plans"` lists 9 or more hole ideas as steps (climb, slide, terraces, leap, plank, waves, chamber ...); `HolePlans.deal` gives a run's nine holes different ones by run seed. A plan that never fits gives way to another, then to the free walk. `"roster"` `{kind: [joins at, weight]}` sets the chapter's enemies; a plan's `guards` makes a combat hole. Barrow: round chambers, mounds, graves, guards. Ascent: climbs, terraces, leaps, wind. Drowned Hall: gates, sliding walls, currents. Longest Night: sledge runs, deep snow, crowds. Weights, sizes and enemy counts are GUESSes until Casey plays them; par runs high on the Ascent (mostly 5).
- How a hole starts (Casey, 2026-12-25: every hole began in "a little pocket" and then opened up, "very samey"): `HolePlans.OPENINGS`: pocket (the old one-lane tee, about 1 hole in 4 now), room (the tee stands on the floor of the first room), deck (a wide floor that narrows to the lane), perch (a wide ledge you putt off). `deal_opening` mixes them over a run by the profile's `"openings"` weights; `"deck"` holds the look of the wide floor. A plan's own `"openings"` limits it to the ones that fit (long plans and big pieces: 12 cells is the most a hole may span). After `OPENING_TRIES` 6 it falls back to the pocket. Off the pocket the tee is a `tee_spot` object, not the tee tile, always in the near row so the walk can come up behind it. Free walks know pocket and deck. Weights are GUESSes.
- For plans: room tiles `knoll` and `basin`; the planner goes through timed sliding walls as it does gates; stone faces on steps down (`_add_step_face`). `GOLF_NO_PLANS=1` gives the old free walk, to compare.
- Signature pieces (`setpieces/signature/`, drawn by `tools/make_signature_pieces.gd`, run again after a change): two large free-drawn shapes a chapter (Twin Mounds, Barrow Crown; Spiral Stair, Sky Bridge; The Swell, Scallop Shell; Toboggan Chute, Yule Star). A plan asks for one by name with the step `"piece"`; they never join the ordinary random pool and are entered by their first lane only (`one_way`), as drawn or mirrored. Lanes are 0.97 wide each side: exactly 1.0 lies on the fine grid and breaks the stones below. A slope needs level spots to rest on or the planner finds no way. GUESSes until Casey plays them: how often they come (`weight` 2.0) and par.
- Co-op turn timer (2026-12-24): a putt that crosses with the end of a golfer's time is refused. The host ignores its start (`CombatReferee.shot_started` checks the round) and the golfer's ball goes back so they putt again (`CombatPlay._too_late`); before, everyone waited for good. This was `test_net`'s now-and-then failure in the late join part.
- Known issue: in the Drowned Hall the walk to hole 10 can cross a bare stretch with no ground between the last barrow and the back nine (run seed 20). There is a way round, so nobody is stuck.
- A barrow's door passage is walked on in half-metre slabs (`_mound_colliders`): one a cell made 0.75 m steps out of a hole that ends low, and a player gets up 0.6 m.
- The Longest Night's Door-Slammer needs a plain lane tile at least two from the tee, so its plans keep some leads 2 to 3 long (about one door a run).
- `tools/nine_sheet.gd`: a chapter's nine holes on one picture (`--eye`, `--plan=<name>`), averages (`--stats`), or whether every plan fits at each difficulty (`--fit`). `test_hole_plans` is a content suite.
- Enemies by campaign progress (`combat_plan`), sealed or "either" combat holes, co-op scaling (`COOP_*`, the host makes holes). `YulePlacer` and `WindPlacer` place the Christmas pieces and wind lanes by rule. Enemies stand only on level floor (`CombatRules.level_floor`). Enemies and lanes are kept only if par stays in range.
- Set pieces with Random on join the pool; tests pin it empty (`GOLF_TEST_NO_LIBRARY=1`).
- Floor holes (pits, gaps) are cut to their rect exactly; curved tiles end at their curve; banked walls cut the floor and rails behind them (`bank_cuts`).
- `tools/profile_bot.gd`, `gen_render.gd`, `gen_timing.gd`, `chain_timing.gd` measure the generator.

### Hole workshop (`scripts/editor/hole_edit.gd`, `scripts/editor/workshop*.gd`, `workshop.tscn`)
- `HoleEdit` is the undoable edit layer (no VR). Its read-only views (`get_layout`, `get_sculpt`) are cached per change; mutations must call `_invalidate` (a stale `_square_map` once froze mirror).
- Five scripts extend each other: `workshop_base` → `_ball` → `_tools` → `_palette` → `workshop`. A lower layer calling up needs a stub in the base; static vars must be set on the base script.
- Tools in three rows (`TOOL_ROWS`, also the Tab order): Build (Paint, Erase, Rails = `edges`, Wall, Snow), Ground (Slope, Raise/Lower, Smooth, Flatten, Ramp), More (Shape, Select, Test ball = `ball`, Paste). Pages: Tiles, Objects, Pieces, Hole, Open (folded sections; a name opens the hole).
- The vellum note (`_status`) says what the tool or the thing under the pointer does, and what just happened: a new tool or an unclear object needs a line in `TOOL_NOTES` / `OBJECT_NOTES`. Undo, Redo, Save and Play sit under every page. Controls: H or the button (desktop), ? page (VR). A page may need at most 300 px of height (`test_workshop`), or it runs under the bottom buttons.
- Desktop: orbit camera, ray picking, right click carries, `DESK_TOOL_KEYS`, H help, Esc twice to leave. Palette buttons need `focus_mode` none.
- The bench model rebuilds in 2 m pieces by fingerprint.
- Saves to `res://holes` (editor) or `user://holes`, into a theme folder. Autosave `user://workshop_autosave.json`.
- Chapter work on the Hole page: "Use in a chapter", the terrace edge guide, Course on (land follows edits on a worker). `guard_unsaved(then)` must wrap any new button that replaces the hole or layout.
- VR panels can't grow (fit `PANEL_SIZE`); size labels on scaled tables with `Course.size_labels`.
- Moving parts (`scripts/moving_part.gd`): gate (also held by a boss), sliding wall, piston on one shared clock (`MovingPart.now()`); they wake a resting ball before moving.
- Set pieces (`set_piece.gd`, format v2). Small tiles (`SmallTiles`).
- Not handled: tee spots in generator/set piece checks; selections and set pieces don't carry snow; the boss objects aren't in the palette.

### Small floor / sculpt layer (`scripts/tiles/sculpt.gd`)
- 0.25 m squares with four corner heights, optional `cut` and `layer` (0 ground, 1-3 bridge decks). No rails by default (Casey); `sculpt_rails` by hand.
- Built as closed regions in the floor CSG, no seams with tiles. Round floor edges (`floor_edge` object) cut squares to polygons; use `Sculpt._triangulate` for clipped polygons (Geometry2D refuses slivers). Clipped polygons must lose points a few mm apart before the CSG union or it drops the piece.
- `HoleLayout.sculpt_layers()` is made once per layout (a snapshot: make a new layout after editing).

### Tile kit and hole files (`scripts/hole_data.gd`, `scripts/tiles/*`, `scripts/hole_builder.gd`)
- Format `golfdungeon.hole` v7: tiles, objects, `rails`, `open_edges`, `sculpt`, `sculpt_rails`, `clear` (hole_out, either, sealed, boss), `scenery`, `snow`. Grid: 2 m cells, 0.5 m height steps, n = -Z, `r` = degrees around +Y.
- `HoleBuilder.build(data, parent, theme, opts)` builds everything and returns a dict (enemies, cups, cup_sensors, flags, seals, snow, wind, boss/eagle boards, prank, held_gates, beacons); finishes with `merge_static` (moving, transparent or `no_merge` stays separate). `opts.preview` is the workshop model. `bake_floor` / `release_bake` for threads.
- Tile meshes: `HoleTheme.tile_kit` lays Blender stonework (`TileKit`, `assets/blender/tile_*.glb`, `tools/blender/tile_kit.py`) in dungeon, deep and reef themes; looks only (`test_tile_kit` compares collision, and that no rail or post in any theme shows past what the ball hits: posts are the rail's own width, set just inside its end, only a little higher; Casey, 2026-12-24). New piece: add at the END of `MAKE`. `HoleTheme.grey_box` turns it off.
- One felt colour everywhere (`felt_material`, lit level; only slope stripes show a slope).
- The flag: ash stick, crimson swallow-tailed pennant facing the tee (`build_flag`).
- Bridges over streams: layer-1 deck plus a `bridge` decor object (Blender timber).

### Themes (`scripts/themes/hole_theme.gd`)
- The green has a faint turf texture (Casey, 2026-12-24: "just a tiny bit"): `felt_grain.gdshader` lays `assets/felt/grain.png` (`python -I tools/make_felt_grain.py`) over the felt colour of every theme, blades up close and soft patches further off. Strengths are `HoleBuilder.FELT_BLADES` and `FELT_PATCHES` (GUESSes); no measurable GPU cost on the PC, not measured on a Quest.
- dungeon, deep (sea), yule (night, snow, timber rails), reef (night over cloud), fleet (dawn), plus the style tests. A theme gives materials, `mood()`, `build_environment`, `enemy_looks`, `kit_material()` (recolours the palette for themes with `kit_stone`), and may lay its own set of tile kit pieces (`kit_set`: the fleet's `ship_*` timber from `tools/blender/ship_kit.py`; `TileKit.piece` falls back to the stonework for a piece the set lacks). Key lights call `HoleTheme.apply_shadow_quality`.

### Combat (`scripts/combat/*`)
- `CombatRules` (plain data, host-only changes, `to_dict`): player phase (everyone putts at once), enemy phase (marked zones fire on resting balls), new marks. Hearts 3 on Normal; lose one for resting in a zone, each fall into a trap (plus the stroke any fall costs), reaching par + 3. An enemy shoving you off an edge is a plain fall too: a stroke, no heart unless into a trap (Casey, 2026-12-26: "just a delay in strokes"). Traps are `built.traps` (tiles with `spikes`, prank pits; `GolfBall.is_in_trap`, `fell_in_trap`); open edges, gaps, half gaps and crumbled floor are plain falls (Claude's reading). A new kind of trap only has to add itself to `traps` in `HoleBuilder.build`. Never more than one heart a round, whatever hits you (Casey, 2026-12-26, all in `CombatRules._hurt`). At 0 you fall and leave a cairn; a teammate's ball in its ring revives. Clear: hole out, either, sealed (rune seal on the cup until all enemies are down), boss.
- Everything a ball touches goes through `CombatRules.touch(id, by)` (enemies, lanterns, presents).
- Enemies (`HoleBuilder.ENEMY_TYPES`): slime, caster, patroller, shield wall, troll bowler, rune stone, snowman, nutcracker (falls only from behind), Door-Slammer (`door.gd`: the swinging leaf carries the ball, `Door.swept`), Lad in the presents (`present.gd`), bellows dwarf (pushes, see the Club Forge). Zones hug the floor and stop at rails.
- Items: heal spot, Mead Horn, Brazier, lantern (lights when passed, heals in its ring, no limit). They only heal.
- `Cutout`: a board with rail bounce, collision = the hull of its picture's silhouette; a theme can dress a kind in a "look" (`LOOK_BASE`, within 5 cm of the kind's height).
- Enemy art (Casey, 2026-12-27: the pictures painted in code were "very AI drawn"; shown the carved barrow set: "I like them"): an enemy is a plank sawn to shape, carved in low relief and painted in a few earth pigments. A figure is one function in `tools/enemy_art/figures.py` (pieces in cm: outline, how far it stands out, paint; `carve.py` does the wood, tool marks, wear and baking; looks that share a body share a function, such as `_hooded`, `_troll`, `_lad_head`). `C:\games\Blender\5.3\python\bin\python.exe -I tools/enemy_art/make.py [--only=a,b] [--preview=<dir>]` writes `assets/enemies/<look>_front.png`, `_back.png` (a bare plank at half size), `_normal.png` and `outlines.json` (collision outline and the sawn edge), then run `godot --headless --import`. The pictures are compressed for the graphics card (`compress/mode=2` in the `.import` make.py writes first; read pixels with `Cutout.pixels`). `Cutout` wears them when they are there (`is_carved`): a plank 4 cm thick like its collision, a real sawn edge, the relief as a normal map in `cutout.gdshader`. A board carved on its back too (the nutcracker and his key) has a second figure in `figures.BACKS`, same outline, baked to `_back.png` and `_back_normal.png` (`carved_behind`). Keep a figure standing down to y = 0, as tall as the old one and its widest points where the old one's were (`--preview` with `old_outlines.json` says how far the outline moved). Pictures: `tools/enemy_shots.gd -- --desktop --out=<prefix> --theme=reef --kinds=a,b` (`GOLF_OLD_ENEMIES=1` shows the painted ones). **Carved so far: all twenty enemy pictures** (barrow, reef, forge and Christmas); the four bosses and the Yule animals are still painted in code (`MoundKing`, `WindEagle`, `ForgeMaster`, `PrankPile`, `yule_animals`, through `Cutout._paint`), and so `Cutout`'s old painting code is still there.
- `CombatReferee` runs it over time (settle 0.4 s, enemy phase 1.1 s, last-golfer timer 30 s with cues at start and 10 s). `CombatPlay` is the glue on every hole (zones, cairns, HUD lines, ghosts, co-op streaming).
- Combat test holes (2026-12-24, `holes/combat_test_1..3.json`, `tools/make_combat_tests.gd`): Casey found clearing enemies a chore (one a turn, zones easy to live with) or too hard on par, and said yes to three holes that each try one idea. 1 Skittle Hall: rows that fall on each other. 2 The Crossroads: the spot with every line burns. 3 The Summoner's Hall: both, plus the summoner. Par goes by good shots, not enemy count. **Only these holes use the new rules**; random holes, chapters and the workshop palette don't, until Casey has played them and picked.
  - `params.topples` on an enemy: it takes down any other `topples` enemy its board lands on, like dominoes (`CombatRules.topple_chain`: as long as it is tall, as wide as its foot, each link 0.22 s later), so set rows out one behind another, a little turned for a bend. All of them count as knocked at once.
  - Every cutout on every hole falls flat on its face or its back, never sideways, whichever way it is hit (Casey, 2026-12-26, `CombatRules.fall_dir`). Casey likes the toppling and the clusters.
  - `params.ward` [x, z] and `ward_radius` on a caster: it burns that spot every round in place of following a ball.
  - `summoner` (enemy): on even rounds rings the nearest fallen enemy in blue and stands it up in the enemy phase, unless he is toppled first or a ball rests in the ring. The blocking ball and the blue are Claude's additions, not Casey's.
  - The tool plays putts for real: `--sweep=N` tries a fan of putts and lists what falls, `--play=N` plays the solve. Keep putts at 5.5 m/s or less, the most the desktop club gives.
- Test holes: Troll Hall (`holes/combat_puzzle.json`), Yule Lads Test Green, snow test, boss/eagle test arenas.

### Bosses (`boss_fight.gd`, `prank_fight.gd`, `eagle_fight.gd`)
- `BossFight extends CombatRules` (picked by `CombatReferee.setup` when clear is "boss"): three phases, each a sealed cup opened by knocking that phase's guards; a hit = every living golfer holed (holed balls wait in the cup); no par or stroke limit; a wipe restarts the whole fight from the tee with the hearts the hole began with. After defeat an optional lane cup (stage 4) through a held gate; beacons light. Hole objects: `boss`, staged `cup`s, `rune_step`s, guards with `stage`/`min_players`, `cover`, `gather_ring`.
- Chapter 1, the Mound-King (`MoundKing` boards, hole 18 by `tools/make_golfhalla.gd`): wedge, gale with cover shadows, slam with gold rings. Topples forward.
- Longest Night, the Pile of Prank Presents (`PrankFight`, `prank_present.gd`, `prank_pile.gd`, hole 18 "The Village Square"): waves of presents popped by the ball, holding enemies, pits, snow, lanterns or the cup.
- Chapter 2, the Wind-Eagle (`EagleFight`, `WindEagle` boards, hole 18 by `tools/make_eagles_field.gd`): turns four wind lanes each round (across, round, out as a storm, calm when freed); gust, gale, wingbeat; great horns still their lanes from the next round. Hole 18's arrangement offset is set by hand: put it back after a `fit_course` refit.
- Cover is as wide as its safe strip (Casey, 2026-12-26): `BossFight.cover_stands` gives each `cover` object its width and the way the attack blows, `HoleBuilder` lays `TileKit.cover` stones or `cover_anvil` (`tools/blender/boss_cover.py`) across it, so a new `cover` value resizes the model by itself. Looks only: collision still comes from `radius` / the anvil's box, and the model's foot matches it below a ball's height, then swells out. The Mound-King's strips are 20 cm wider since the same day (Casey: hard to aim into from the side; 1.4 m boulders, 0.9 m stones) and his stones' collision grew with them. `test_boss` checks the fit; `tools/boss_cover_shots.gd` draws it.
- Only the current phase's flag shows. Boss sounds are recorded (`audio/sfx/boss_*`, `combat_*`).

### The Club Forge (chapter 5, built 2026-12-24, nothing in it played by Casey yet)
- Machines, all hole objects and all in the workshop's palette: `hammer` (`MovingPart`: drops across the lane on a beat; a ball under it is batted on at `HAMMER_KICK`, never squeezed), `belt` (`WindField.belts`, drawn by `BeltLane`: carries a ball towards its own speed until it is off the end; no enemies on one, `HolePlanner.on_belt`), `wind` with `bellows` and `pulse` [period, share, phase] (puffs), `anvil` (a block to bank off). The player and moving floor never mix: belts carry the ball only.
- The planner aims off for belts and treats hammers and puffs like gates; `HoleBot` waits for hammers but not for puffs, so it falls on the bellows holes more than a person would.
- Random nine: profile `old_workings`, 16 hole plans; its own steps are in `scripts/forge_steps.gd` (`"machines"`, and chamber decor `carousel`, `line`, `press`, `anvils`), signature pieces Cog Wheel and Crucible. Scenery "forge": the reef's rock shell built as basalt (`ForgeBuilder`) in a molten lake (`ForgeFar`, `MoltenLake`).
- Back nine: holes by `tools/make_club_forge.gd` (10-17) and `make_forge_masters_floor.gd` (18), then the hall and the arrangement by `make_forge_hall.gd` (`ForgeCourse`, style "forge"): run it after either. All three overwrite hand edits.
- Boss (`ForgeFight`, `ForgeMaster`): four belts in a ring turn about each round and run faster each phase; hammer blows left, right, middle; then bellows with shelter behind the anvils; then molten pours, middle and rim. Freed, the belts stand still and the grate to the last lane opens.
- Its own enemy, the bellows dwarf (`BELLOWS_DWARF`, Casey 2026-12-24): each enemy phase a yellow cone (`PUFF_RADIUS`, `PUFF_HALF`) rolls a resting ball `PUFF_PUSH` m straight away from him, a stroke if it goes over an edge. In the roster and on hole 16. The other enemies wear forge pictures (`enemy_looks`: slag, strikers, stoker, slag roller).
- Any pushed ball that lands on a running belt rides to its end (`CombatRules.carry_fn`, `CombatPlay.carry`), and every push now shows the ball rolling (`GolfBall.roll_in`, picture only). Props by `tools/blender/forge_props.py` (32; five remodelled and six added 2026-12-24: ore cart, stamp mill, crane, winding tower, the slag roller's ball, the boss's mask plate; re-export with `--only=`, a full run shuffles the others' random wear), sounds by `tools/make_forge_sfx.py` (made in code), music borrowed from chapter 1.
- Its light (polish asked for by Casey, 2026-12-25): fires burn in the hearths and `ForgeCourse._fires` colours the stone near them (baked in the mesh, no lights), soot towards the roof; `MoltenPour` draws the streams from tapped ladles, `ForgeSmoke` the far hearths' smoke, `ForgeFar` the cavern's rock roof (one draw each). Cracks and rubble by `ForgeBuilder`. Tile set `soot_` (sooty for mossy rail stones); `base_in` in the hall's theme sets the tiles' foundation stones back behind the course's piers.
- `test_forge` covers it; `forge_boss_shots` draws the fight. JSON key `number` gives a chapter its campaign number when it is not its place in the list.

### Wind lanes (`scripts/wind_field.gd`, `scripts/wind_lane.gd`)
- `wind` object: a steady push (`strength`, default `WIND_ACCEL` 1.0) toward local -Z inside its box, on the felt and in the air; a resting ball is never moved; above `SLOW_DECEL` the slow-stop brake is skipped. Shown only by gust ribbons and a horn or weather vane (the floor stays plain felt, Casey 2026-12-22). `set_wind` turns a lane in play.
- Keep cross lanes 1 to 1.5 m deep per 2 m of width; never on ramps (the planner refuses).

### Snow (`scripts/snow_field.gd`, `scripts/snow_layer.gd`)
- Fresh snow slows a ball `SNOW_DRAG` 2.5 times as hard as felt and packs a 5 cm track to each side that then rolls like felt (Casey likes both numbers). Never steers. Saved as rects; laid by the generator as bands and patches cut to flat square tiles; the snowman throws more. Co-op: each machine keeps its own field and ploughs others' lines.

### Runs and chapters (`scripts/run/*`, `scripts/chapter/*`, `chapters/*.json`)
- `RunState` (plain data: hearts, results, difficulty and progress per hole, chapters). `RunDirector` (`/root/Run`) makes holes on a thread ahead of play (bakes floors, paints cutouts), keeps making the chapter's holes in the background, records results, counts down between holes. `_prefetch` must not remake the hole the thread is making.
- `ChapterLayout` places holes (`shifted`, `placed`), plans walks and the scenery entries (barrow mounds, forest, reef, course); `ChapterStage` builds only nearby holes, walks and scenery, lights and shadows for the active hole.
- `ChapterDef` (`chapters/chapter_N.json`, `bonus_*.json`): title, theme, difficulty and progress, generator profile, scenery, 9 handcrafted hole paths, `arrangement`, `course`, `course_theme` (a second place, a cut), `bonus`, `preview` (chapter 2: take it out when done). Clearing marks `user://progress.cfg`. `practice()` and `subset()` for partial runs.
- Chapter map (`chapter_map.gd`): move, turn, raise holes, Fit to terraces, play from any hole. Don't fit chapter 1's back nine (its holes are drawn for their spots by `make_chapter1_back9.gd`).
- Chapter 1 holes 10-17 by `tools/make_chapter1_back9.gd`, 18 by `make_golfhalla.gd`. Longest Night 10-18 by `make_longest_night.gd` (free-shape holes, no tiles; a green may not reach behind its tee or no walk onto it exists). Chapter 2 10-17 by `make_chapter2_back9.gd`. Drowned Hall by `make_bonus_deep.gd`. Pars are hand-set GUESSes.
- Scoreboard: 18-hole golf card on desktop, a panel in VR.
- A run never stops for want of room: `RunDirector.place` tries three other holes, then sets the hole down past everything, without a walk (the party is put on its tee). A walk leaves a green only where its floor reaches the side (`ChapterLayout.shut_sides`: curves, cuts, banks) and a barrow's door never opens into a closed pocket (`MoundPlan._doors`).
- `HoleData.duplicate_hole()` copies field by field. Never send a hole that stands in the world through `to_dict` / `from_dict`: the size cap drops its tiles without a word.
- A shot that never comes to rest (the Eagle's storm) is stopped after `SHOT_TIMEOUT` 40 s (`GolfBall.halt`).
- Kept holes (Casey, 2026-12-23): `ChapterStage.keeps(k)` keeps every hole before `ChapterLayout.random_count()` (all of a plain run). Later ones are built one at a time between holes (`_build_ahead`, `main._between_holes`), so the switch itself doesn't hitch. A kept hole away from the party (`_near`) is out of the ball's way (feet still stand on it), casts no shadow, lowers its flag once finished (`HoleBuilder.lower_flag`), pauses its moving parts while hidden.
  - `StageView` (`scripts/chapter/stage_view.gd`) decides 10 times a second what the player could see, by lines over the cells: barrow walls hide all but what shows through a door. A mound is two meshes, `Mesh` (room) and `Outer` (dome, kerbs, passages). It errs toward seeing.
  - Quest only: `golf/quality/kept_hole_view.android=20` (metres a kept outdoor hole is still drawn; 0 on PC = no limit).
  - One landscape: when the last barrow is placed, `_join_land` rebuilds the outdoor stretches (`rev` 1) with heights from the whole chain (`MoundBuilder._share_land`), swapped in while the player is inside a barrow. On the back nine only the random half's last barrow is drawn; chapter 2 still drops the reef at the cut. Co-op guests build further scenery on a thread (`_pump_scenery`). `ChapterStage.keep_all = false` is the old behaviour. Probe: `tools/kept_holes_probe.gd -- --desktop [--quest] [--window] [--chapter=]`.
  - Shadow-only boxes (`TileKit.shadow_box`, casting `SHADOWS_ONLY`) must be hidden, never set to casting off: off means drawn, and they carry the whole palette (rainbow stripes on torch posts and between rail stones of finished holes, fixed 2026-12-26 in `_sync_shadows` and the workshop's carried piece).

### Scenery (`scripts/scenery/*`, `scenery/*`)
- Backdrop rooms by id (`Scenery.add`: walk collision, at most 2 lights, merged meshes): `barrow` (plus the style test rooms). The KayKit Crypt Hall and its asset pack were deleted 2026-12-27 (Casey); holes naming `crypt_hall` just play without a backdrop.
- Barrow chain (chapter 1 and the Drowned Hall's random half, `MoundPlan`, `MoundBuilder`, `PaletteMesher`): mound of 2 / outdoor hole / mound of 2 / outdoor hole / chieftain's barrow of 3. Holes built into the floor; cups cut through any ground (`cut_quad`). Mounds build on threads; `RANK_TRI_CAP` limits each.
- Forest (Longest Night, `ForestPlan`, `ForestBuilder`): paths up to a raised tee are sloped snow drifts (`_bank_of`, `_drift`), long enough to climb (`ChapterLayout.CLIMB_CELLS`); one entry per hole on one level, ridge, pines, village houses from hole 10, the square round hole 18.
- Wreck Reef (chapter 2, `ReefPlan`, `ReefBuilder`, `ReefFar`): a floating rock shell round each hole (no shoulder past an open edge, no collision), in ledges with grass, crags, wrecks and wreckage from Blender (`tools/blender/reef_props.py`), far rocks in seeded squares. About 7,000 triangles an entry.
- Courses for the back nine (`Course`, `CourseShape` markers in `scenery/courses/*.tscn`): `barrow_valley` (chapter 1), `aegir_reef` (seabed), `sky_fleet` (style `fleet`: longships, pier, Eagle's Field and harbour gate, `FleetCourse`; decks planked and flagged by `_lay`, stone edges by `_masonry`; far ships and Golfhalla on its floating mountain from `tools/blender/fleet_far.py`, the mountain in a mesh of its own with `haze_material`, because the dawn's fog turned it into a cream cut-out). Move markers in the editor and it rebuilds. Ground is forced under every green (`pads_from`) and under the random half's (`keep_low`). The land is made on a thread as soon as the course is planned (`ChapterStage._pump_land`), and again when a co-op guest hears of another hole on it. The course is the only ground outside the last barrow (no "surface" entry there: it buried hole 11), and a barrow chain's ground is only solid while it is shown.
- Blender props via `tools/blender/*.py` into `assets/blender/`, read by `PaletteModels` into the palette surface (no extra draw). Every prop keeps its code-made stand-in when its glb is missing.
- Crypt bone props (`CryptProps`): skull, bones, sleeping skeleton, wall niche.

### Look and quality check (2026-12-23, Casey: "seams closed and issues cleaned up", ready for marketing)
- Check a chapter the way it is played with `tools/qa_shots.gd -- --out=<prefix> [--chapter=chapter_1] [--seed=21] [--random=N] [--holes=a-b]` (no HUD; tee, cup, side, draw calls). Other shot tools build their own environment per hole, while a run builds it once from its first hole: that hid the back nine's flat purple sky for days. `--random=0` starts at the handcrafted half (then the sky comes from hole 10).
- Dungeon sky: `ChapterStage._dusk` gives the run the dusk sky (`HoleTheme.dusk_sky`) and swaps the barrow's close fog for far haze outdoors; `HoleTheme.dusk_key` makes the moon a low warm light (`DUSK_KEY_*`, GUESSes). Sky shaders use a hash without sin() (it cut clouds along straight lines on the GPU).
- Valley: ridged snow-capped mountains into the sea (`_peak`), boulders under overhanging greens (`_footings`), the stream as single triangles, grass and flowers round greens (`_undergrowth`).
- Barrows: dark backing over ceiling planks and behind footings so no sky shows; weaker torch halos, no blue doorway glow. `MoundPlan.half_covered`: ground goes on under curved and cut green cells (barrow outdoors, reef, forest).
- Attack warnings (2026-12-24, Casey: they "still look like a WIP"): `ZonePatch` (`scripts/combat/zone_patch.gd`, shader `attack_zone.gdshader`) draws every zone as one mesh: dark burnt ground, a worn chalk line, runes round the edge, moving arrows the way a push goes, four closing arrows (no floating "!") on one aimed at a golfer; heal, revive and gold rings are light, not burnt. `shown` draws it in and burns it away, `strike` flares it. A boss's field is trimmed in the shader (at most 16 cut-outs). Pictures: `tools/make_zone_art.gd` bakes, `tools/zone_shots.gd -- --desktop --out=<prefix> [--theme=]` shows every kind. `make_boss_test` and `make_eagle_test` rewrite their hole file: check it out again.
- Walkways are uneven flagstones (`ChapterStage._flags`, collision unchanged). Hall: carved title board on chains, a dusk fjord shader pane in the door (`OUTSIDE`), station names are on boards (see Hub).
- Second pass (Casey, 2026-12-24: "less AI built", "a little less perfectly geometric"): barrow props (`tools/blender/barrow_props.py`, `barrow_*`) and the big stones (`mound_stones.py`, `mound_*`: kerbs, door uprights, lintels, pillars; also `Course._stone`) are Blender models, uneven on purpose. `tools/barrow_props.gd -- --out=<png>` draws them all on one sheet.
- Third pass, chapter 2 (2026-12-24): looks, seams and draw calls only, no change to how its holes or boss play. Before and after are compared with `qa_shots` (`--chapter=chapter_2`, with `--random=0` for holes 10-18).
- Casey's calls: no bone piles in the barrows (skeletons lie only in the wall niches), no glowing mushrooms (plain brown), only flames glow. The "roots" barrow has warm light now, not green. `test_polish` checks every named prop has a model and none but candles is emissive.

### Hub mead hall (`scripts/hub/*`, `hub.tscn`, `tools/make_hub.gd`)
- The main menu (Casey, 2026-12-14): Continue, campaign map table, practice green (sinking a putt opens Free play), guest stone, options, cosmetics (Ghost, Sheet, Helmet, Club and Ball tabs with live previews, `cosmetics_panel.gd`), hearth and challenge board (placeholders). Desktop E at a station, VR A. Restoration steps 0-3 by cleared chapters (`set_restore`).
- **Stations are moved in the editor**; `make_hub.gd` keeps their places, `--reset` puts them back (never without asking). The shell and furniture are Blender (`tools/blender/hall.py`, `hub_props.py`).
- No floating text (Casey, 2026-12-24): `HubStation` cuts its title into wooden boards at run time (`BOARDS`: place, turn, post, letter height per station id; `sign_props.py` for the wood, `CarvedText` for the letters, A to Z only). `sign_height` is unused. In VR the blurb shows only at the station you stand at; on the desktop the HUD names the station you look at. The free play words show only at the green.
- `make_hub.gd` rewrites every `assets/hub/*.res` and `hub.tscn` even when nothing changed: commit only the files you meant to change.

### Multiplayer (`scripts/net/*`, `lobby.tscn`)
- `NetSession` at `/root/NetSession` (not an autoload, so `-s` test scripts work; null in single player). `PROTOCOL` 15 (PC and Quest builds must match). Every match is combat co-op; each machine putts its own ball and streams it; other golfers are `GhostBall`s and ghost avatars. Late join and rejoin by player key. A guest makes the next hole's floor and scenery on a thread (`ChapterStage.guest`, `_pump_next`, `_pump_scenery`), not while the hole switches.
- Lobby (`lobby.gd`; Casey, 2026-12-26: local hosting tucked away): one room name field to host or join online; "Same network (LAN)" folds out under it (`show_lan`; in VR it takes the online part's place, the board has no room for both). A LAN host is shown its IP. It only connects: there is no game picker in it any more.
- The room lives in the mead hall (Casey, 2026-12-26: joining "simply drops you in the mead hall and whatever the host picks from there is simply selected for multiplayer"). Hosting or joining goes to `hub.tscn` (`go_to_hall`), and so does the end of a run or hole (`back_to_hall`). `scripts/hub/hub_party.gd` shows the others' ghosts and clubs; practice balls are not shared. The host's picks at any station or in the flat menu (Free play) go through `NetSession.play_run` / `play_hole`; everyone waits in the hall while it builds (`noticed` tells them). Anything new that starts a game must do the same when `room()` is set. Guests are refused (`HOST_PICKS`). The guest stone shows the room (name, players, leave). The hall's restoration follows each player's own progress, so host and guest may see different furniture. A guest whose host drops mid-hole still lands on the multiplayer menu, to join again; in the hall they just stay.
- Playing a hole from the workshop while hosting is still solo.
- Transports: `EnetTransport` (LAN, port 24680, waits 20 s for a machine that stands still loading), `eos_transport.gd` (online rooms, no class_name, loaded by path), `ChunkedPeer` (splits and zstd-packs big messages for EOS's 1170-byte packets). EOSG 3.0.0 plugin with only 4 autoloads (turning the plugin off and on re-adds all 10: remove them again). Credentials in `eos_credentials.cfg` (git-ignored).
- Same PC, two copies: LAN `-- --desktop --name=A --host` / `--name=B --join=127.0.0.1`; online needs `--eos-new-user` on the second. `tools/eos_smoke.gd` tests the real internet.

### Desktop player (`scripts/desktop_player.gd`)
- Aiming, walls never pull the camera in (Casey, 2026-12-26): `player/sight_cut.gd` opens a round, soft-edged window through walls (and floors, when one is really in the way) between camera and ball. The walls are merged meshes, so the meshes in the way wear a cut copy of their material (`cut_material`; a StandardMaterial3D feature it doesn't know, like rim or detail, is lost while worn) and get their own back once the view is clear. The follow camera still keeps in front of walls (`_clear_of_walls`), and Tab from behind a wall starts on the ball's side. VR has none of it. Pictures: `tools/sight_shots.gd`.
- Mouse swing default (drag meter optional, tempo wobble), crouch to read, follow cam then you walk as your ghost from where you putted (Tab, Space, Enter, Esc or a click back to the ball; a walk never starts off the hole), mouse locked while walking, O options (settings in `user://settings.cfg`).

### VR player (`scripts/vr_player.gd`, `scripts/putter_model.gd`)
- The putter is rigid on the controller (only `AUTO_LENGTH` changes it), `SHAFT_PITCH_DEG` -27, `LIE_DEG` 22, `FACE_YAW_DEG` 6, `VR_POWER_SCALE` 1.1, ball mostly along the face. Your club is see-through while you can't putt. Stick walks along the drawn club. Wrist card shows the hole card. `VRFade` over hole loads. `VRPanel` / `VRPointer` / `UIStyle` for menus. Constants marked GUESS need headset tuning.

### HUD (`scripts/hole_card.gd`, `scripts/player/wrist_card.gd`)
- `HoleCard` (desktop top left, VR wrist card): HOLE / PAR / STROKES, hearts, a coloured clear line, status lines. Help (H) and the VR pause menu hold the rest.
- It is drawn as a paper scorecard, like the end-of-run `RunScoreboard` (green ring = under par, red box = over).

### Menu look (`scripts/ui_style.gd`, `scripts/ui/*`, 2026-12-24)
- Carved oak, picked by Casey on 2026-12-24 over a green mini-golf look ("a bit cartoony", the drawn flag above all), which is deleted. Boards in a carved knotwork frame with iron corners, planed board buttons, vellum scorecards, a bronze serpent beside titles.
- Build menus only from `UIStyle.frame`, `button` (red with `primary`), `paper`, `cell`, `heading`, `title`; colours are `UIStyle.GOLD` and so on.
- `UIBox` is the StyleBox that draws every box in one draw call, from pieces of `assets/ui/oak.png`, rendered by `blender -b -P tools/blender/ui_oak.py` (layout at its top). `UIStyle.theme()` covers sliders, fields, lists and scroll bars; `KeyList` is the controls list; `UIKnot` the serpent; `MenuBackdrop` is behind the desktop lobby.
- Title lettering is our own, from the hall signs' strokes: `python -I tools/make_font.py` writes `golfhalla_cut.ttf`. Body text is still Godot's default font.
- Pictures of every menu: `tools/ui_shots.gd -- --desktop --out=<prefix> [--only=hub,menu,lobby,lan,game,score,edit,vr,vrlobby]`; the builder's pages: `tools/desk_builder_shots.gd` (`--vr` for the wrist panel), in two or more runs (one process with every group runs out of D3D12 descriptors). `test_ui` checks that panels fit the screen and the VR boards. Not yet seen in a headset.

### Ghost bodies (`scripts/player/ghost_*.gd`, `see_through.gd`, `tools/blender/ghosts.py`)
- Four Blender bodies with a cloth-sway vertex shader; a look is `{body, cloth, hat, club}` in `GhostLook` (`pick`, `next`, `choices`), saved under `[look]` and sent to other players; an unknown id falls back to the default, so new ones need no `PROTOCOL` bump. Other golfers' ghosts follow their avatar pose; your own desktop ghost shows only from far cameras. `SeeThrough.apply` fades through materials (the Mobile renderer ignores `transparency`).
- Sheets: plain, argyle, sail, Norse knit (`tools/blender/ghost_cloths.py` draws the PNGs). Helmets: horned, spectacled, jarl's (`tools/blender/helmets.py`, fitted to all four bodies; `test_ghost` fails if one covers an eye). A new one = its picture or glb plus a line in `CLOTHS` or `HATS`.

### Club looks (`putter_model.gd`, `tools/blender/clubs.py`)
- `PutterModel.STYLES`: steel, bearded axe, war hammer, longship. Looks only: hit box, length and lie are the same for all, and `test_ghost` checks that the drawn face is within 3 mm of the hit box.
- Helmets and clubs are painted in vertex colours by `tools/blender/smithy.py`. The glb import leaves those switched off, so `GhostLook.show_colours` turns them on; without it they are white.
- Not yet seen in a headset.

### Sound (`scripts/game_sound.gd`, `putt_sound.gd`, `combat/combat_sound.gd`, `audio/`)
- Recorded effects from the Sonniss bundles (`tools/make_sfx.py`, `audio/CREDITS.md`), Casey's own cup recordings. Combat cues (`CombatSound`, `combat_*.wav`): twelve are library recordings Casey picked by ear (2026-12-25: mark, hit, knock, clack, bell, snowball, door, pop, wingbeat, veer, heal, screech); horn stays code-made by Casey's choice; turn (the knock twice) and gust (the veer wind, shorter and stronger) reuse two of those, on trial since 2026-12-25. Choose sounds by Casey's ear only. No sound at 10 s left (ticking clock removed), only the banner or toast. `make_sfx.py --only <prefix>` recuts some; extras `speed`, `lowcut`, `drive`, `again`. Buses made in code; volumes saved. No rolling sound yet.

### Music (`scripts/game_music.gd`, `audio/music/`)
- `GameMusic` is one node at `/root/Music` (made by `main` and `hole_menu`, not an autoload) that outlives scenes and looks at the current scene 5 times a second (`wanted`): the hall's tune in the hub, menus, lobby and workshop, else by the hole's theme (`THEME_TRACKS`). A place change fades out, then in; the same tune plays on across holes. Silent in headless runs unless `headless_too`.
- A track is `<name>_calm.ogg` plus layers of exactly the same length, played as one `AudioStreamSynchronized`; only volumes move. `_combat` is up while enemies stand and you have reached the ball; `_phase2` / `_phase3` follow a boss's stage (waves for the presents), and the chapter's tune returns 12 s after the boss hole is done.
- Swap a tune: replace its files under the same names (Loop on in the import settings; `test_music` checks loop and lengths). Loudness: `MUSIC_DB` -3, `COMBAT_DB` -3 (GUESSes). Music has its own volume in the options (O) and the VR pause menu.
- Casey has only heard and liked the Mead Hall tune; the chapter and boss tunes and the levels wait for his ears.

### Putt replay and capture kit (`putt_replay.gd`, `scripts/capture/capture_kit.gd`)
- Replay: ball only, V on desktop, a floating screen in VR. Capture kit: F9-F12 (see CAPTURE.md), off until a key is pressed, never in the H help.

### Performance (`tools/perf_probe.gd`, `tests/test_perf.gd`)
- Probe (needs a window): `godot --path . -s res://tools/perf_probe.gd -- --desktop [--only=busy,moving,vr,run,coop,chapter,barrow] [--quest] [--grey-box] [--from=N]`. Compare draws, primitives, script and physics step times; GPU times on Casey's PC are noisy.
- Budget about 100 draws. Most holes measure 60-100 on PC settings; the worst views (Longest Night village holes, the barrow chain from outside) reach 120-270 draws or 200-370k primitives and have not been probed with `--quest` or on a device. Chapter 2 on Quest settings: at most 93 draws (was 188) and 224k triangles, all 18 holes. The Club Forge's cavern (2026-12-26, seeds 42 and 21): at most 86 draws (was 128) and 209k triangles; about 20 of those are the desktop's flat HUD, which a headset doesn't draw.
- What a built hole draws (`HoleBuilder.merge_static`, 2026-12-26): one mesh a material, every plain colour in one (`plain.gdshader`: colour, glow, metal and roughness in the corners), and all its shadows from one mesh only lights see (`Shadow`, casting `SHADOWS_ONLY`; the drawn meshes then cast nothing). A cutout is one draw (`cutout.gdshader`) plus its shadow quad, a heal spot or mead horn one. New shaders on merged parts that cut pixels or move points keep their own shadow (`_casts_plainly`).
- Hole parts whose material is only a dull colour share one mesh, the colour in its vertices (`HoleBuilder._plain_colour`, `plain_material`). `ChapterStage._hush_boss` hides a boss's later flags, guards and pickups until the fight starts.
- `kept_holes_probe` takes `--random=0` (the handcrafted half) and `--list` (what is drawn in each hole's worst view, with materials, and how much of it is shadows).
- Quest shadow splits: `golf/quality/shadow_splits` = 4 with `.android=2`. The open editor can drop the `[golf]` lines; `test_perf` and the export script catch it.

### Quest build (`export_presets.cfg`, `tools/export_quest.ps1`)
- `tools/export_quest.ps1 [-Release] [-Install] [-NoBuild]` builds `builds/quest/*.apk` from a mirrored copy without godot_ai, tests, tools and docs, using a self-contained Godot in `C:\Android\godot` (JDK, SDK, NDK, keystore all in `C:\Android`). It patches the Gradle template for EOS. `GRADLE_OPTS=-Dorg.gradle.daemon=false` or the script never returns.

## Tests

```powershell
powershell -ExecutionPolicy Bypass -File tools/run_tests.ps1 -Quick
powershell -ExecutionPolicy Bypass -File tools/run_tests.ps1
```
- Quick about 70 s; full about 85 s (adds `test_generator`, `test_sculpt_bot`). `-Content` adds the tile, set piece, pipe, mound, crypt prop, profile, hole plan and tile kit suites. A word runs matching suites (`run_tests.ps1 physics`). `-Import` refreshes the class cache. `-Jobs` (default 6, more slows `test_generator` past its time check). Logs and `times.csv` in `.godot/test_logs/`. `$env:GODOT` overrides the Godot path.
- Every `tests/test_*.gd` runs headless at `--fixed-fps 90`. A suite fails on any FAIL check, a `SCRIPT ERROR` or a `String formatting error`, or if it changes the real `user://settings.cfg` (the runner puts it back). Suites that touch settings point `settings_path` at scratch. `test_net` runs alone at the end.
- Fixed hole set: default suites play only the sampler and lab holes plus generated ones; new content is never picked up automatically.
- Running the suite while another session runs it in the same folder fails suites with "file in use"; rerun them.

## Tools (`tools/`)
- Pictures (most need a window, take `--out=<prefix>`): `hole_render`, `screenshot`, `vr_screenshot`, and per system `*_shots.gd` (chapter, run, combat, desktop, hud, course, forest, reef, mound, barrow_chain, ghost, cosmetic, replay, hub, tile_kit, flag, capture ...); `qa_shots` for a chapter as played (see Look and quality check).
- Steam page (2026-12-24, draft, nothing posted): text, tags, AI disclosure and trailer shot list are in https://claude.ai/artifact/EEvgqLp8WfJUUrnfQmppyV. `tools/store_shots.gd -- --desktop --out=<prefix> [--only=a,b] [--size=1920x1080]` retakes the screenshot set from `tools/store_shots.json` (chapter, hole, camera, staged friends, optional putt frozen mid-roll). The friends are staged through the referee, not a second machine.
- Content writers (overwrite hand edits): `make_chapter1` / `make_chapter1_back9` / `make_golfhalla`, `make_longest_night`, `make_chapter2_back9` / `make_eagles_field` / `make_sky_fleet`, `make_bonus_deep` / `make_aegir_reef`, `make_hub`, `make_barrow`, `make_ball_look`, test-hole writers (`make_*_test`, `make_*_sampler`, `make_wind_lab`, `make_combat_puzzle`).
- Checks: `perf_probe`, `kept_holes_probe`, `piece_bot`, `profile_bot`, `walk_ground_probe`, `fit_course`, `eos_smoke`, timing tools.
- Blender sources: `tools/blender/*.py` (palette export in `palette.py`).
- Long runs: `play_through -- --chapter=chapter_1 --seed=N [--from= --to=]` plays a chapter without a person (planner's putts, some fuzz), checks each walk, floor and buried green, prints `PROBLEM` lines; `--role=host|guest --port=N [--leave=K]` for co-op on one PC, `--slow=MS` reports frames that long. Not in the suite (minutes a run). Headless it can crash Godot about once in 50 runs: the headless renderer's meshes aren't thread-safe; with a window (`--windowed --position 6000,3000`) it never did.
- Parse check for a tool: `godot --headless --path . --check-only -s tools/<x>.gd`.

## Known issues and open questions

Almost everything built since 2026-11-28 waits on Casey's playtest or a headset check; the constants marked GUESS in each script are the ones to tune from his feedback. Open items:
- Left from the quality check: station words overlap seen from the hall's far end; the new look hasn't been seen in a headset or on a Quest.
- Kept holes: worst views went up outdoors (chapter 1 hole 6 128k to 191k triangles on Quest settings); not measured on a Quest.
- Exporting: `tools/export_quest.ps1` leaves out godot_ai (its autoload `_mcp_game_helper` runs in every launch), tests, tools and docs and checks the shadow override; a Steam export will need the same.
- Quest: never probed on a Quest 2; the heavy views above are unmeasured with Quest settings. A chapter's start keeps one worker thread busy for 10-20 s making holes.
- Planner and bot never bank, time gates or knock enemies: generator par runs high and the bot is no judge of combat, gate or banked holes.
- Soft locks: a ball resting in an enclosed pocket of a hand-built hole; R is refused in runs and matches.
- Chapters: hearts carry straight from hole 9 into 10. A co-op guest's PC doesn't mark the chapter cleared. A ball falling off an upper hole can land on a lower one when both are built. Dropping out and coming back on a later hole works between two games on one PC, untried on two machines.
- Chapter 1: the boss ends at the jetty cup (Casey's question about a walk to a boat is unanswered). Hole 18's banked back corners still have floor behind them. A golfer down when the others land a hit stays down into the next phase.
- Longest Night: everything past step 1 is first GUESSes; open rims have no marking; raised holes stand on plain snow skirts; VR swings at 12 m/s beat the Door-Slammer; the Door-Slammer's hold rule is Claude's addition (tell Casey if it changes); step 7 (polish, sound, music) not started.
- Chapter 2: wind strengths untested by a person; the reef-to-fleet change is a cut; open rails on the decks drop the ball into the deck, not over the side; hole 15 the bot can't play; the feel pass of the Wind-Eagle in a headset is all that's left of its build.
- Club Forge: hammer beats, belt speeds, puffs, the bellows dwarf's reach and push, and the boss's timing are all GUESSes, untested in a headset; the cavern to hall change is a cut; no tune of its own; draws measured on the PC with Quest settings, never on a Quest 2 (cavern at most 86; hall 37-99 and 230-325k primitives before the merging of 2026-12-26). A few holes give the bot no way to judge par (12, 17).
- Combat test holes: which of the three ideas goes into the real holes waits on Casey; reach, ward size, the every-second-round beat and the pars are GUESSes. Co-op on them is untried (a guest sees a chain through each knock as it lands).
- Drowned Hall: the figurehead reads as a log; gold under the sea wash looks olive.
- VR: hard swings over about 1.65 m/s launch the ball slower than the head (the club can visibly pass through). The VR name can't be typed in the headset.
- Multiplayer: no Steam; online tried on one PC and PC-to-Quest; the shooter is trusted; bandwidth unmeasured.
- Builder: Paste's clipboard is lost when leaving the workshop; curved walls fold on very tight bends.
- Fixed 2026-12-26 (Casey: ball stuck "in the wall" on the forge's hole 12): the 2-3 cm of floor behind a curved wall could hold a ball for good. `CurveWall._lip_faces` puts an unseen slope on any such lip under 12 cm, so the ball drops off and goes back. Rails of tiles were not checked for the same thing.
- Editor: it once crashed (access violation) right after the godot_ai addon files were replaced on disk while it was open; restart the editor after updating that addon. It sometimes shows stale "Could not find script for class" errors after pulls: restart it.
