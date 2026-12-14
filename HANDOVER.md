# Golf Dungeon handover

Read this first in every session and update it before you finish (what changed, new decisions, new known issues). Keep it short: one bullet per fact, the current state only. Measurements, history and the reasons behind old numbers live in `HANDOVER_HISTORY.md` (frozen 2026-12-11, about 240 KB): Grep it for a system or constant when you need the detail, don't read it whole. `README.md` is the player-facing guide.

Last updated: 2026-12-13 (online play over EOS works between two copies on one PC (EOSG 3.0.0 installed, Casey's portal product "Golfholla"); stuck-ball reset with stroke refund, Crater Cup's slope kept off the rails; before that generator profiles per chapter, sealed-cup combat holes, co-op scaling of random holes; before that palette bone props).

## State of the game

A playable prototype for desktop and PC VR (Casey tests on Quest 3 over Virtual Desktop), with standalone Quest 2 as the last target. You can:
- play hand-made holes from a menu grouped by folder, or a random hole at difficulty 1-5;
- play 9-hole runs, or campaign chapters of 18 holes (9 random, then 9 handcrafted). Hearts carry over between holes, and the holes form one connected space you walk through;
- play combat: enemies are cardboard cutouts built into the holes;
- play LAN co-op with VR and desktop together;
- build holes in a hole workshop (VR tabletop, plus full mouse and keyboard on desktop) with free-shape tools;
- arrange a chapter's holes in a chapter map;
- play in backdrop rooms (the barrow for chapter 1);
- walk a generated burial mound round 3 random holes and out its door to a 4th hole on the surface (menu run row: "Barrow mound (prototype)");
- compare two candidate art styles in the "Style Test holes" menu section (see Art style test).

Not built yet: online play between two real PCs and on Quest (tested only as two copies on one PC), Steam sign-in and invites, saving a campaign beyond "chapter cleared", a second theme, the spirit avatar, generated scenery beyond the one-mound prototype, a Quest build.

Design docs (Casey's decisions are in these):
- Hole generator: https://claude.ai/artifact/TGMxJFN7ptxiPFRQkLMghV
- Map designer, themes, save format, multiplayer: https://claude.ai/artifact/EUZQf2SCEu92rnwL8JgnHJ
- Hole building tools (VR builder phases 1-5): https://claude.ai/artifact/WTR5mFyWLLKLAKN2gXy9Xk
- Desktop putting feel (milestones 1-4): https://claude.ai/artifact/8DAgLMLJpCkaUqkVLFUdgZ
- Dungeon combat and co-op: https://claude.ai/artifact/UvAv55abxBQVSdAMtFKA1u
- Scenery generation for the random chapter holes (mounds of 3 holes, outdoor links; Casey will mark it up after walking the prototype): https://claude.ai/artifact/1TAaAJJBQkqWw1dM3gTjrW

Engine: Godot 4.7.2 standard (GDScript, not .NET), Jolt physics at 90 ticks/s, mobile renderer, OpenXR.

## Working rules

- Tests: quick suite after every change, full suite before every push, never push with failures (commands below). Write a small test per new kind of mechanic, not per tile, hole or set piece (Casey wants the suite lean and on a fixed hole set).
- After big changes, render or screenshot the game and look at the pictures yourself.
- Several sessions may share this folder: stage only your own files, `git pull` before pushing, push to `main`.
- When `class_name` scripts are added outside the editor, run the tests with `-Import`. If the open editor shows "Could not find script for class" errors after a pull, restart it; the files are fine.
- Never print timings from a windowed game piped to a shell: each `print` costs about 15 ms. Collect timings and print them at the end.
- Threads: never make or free nodes with visuals on a thread (crashes). Plain data, Images, `CpuMesh`, off-tree CSG bakes are fine; free their nodes on the main thread.
- `surface_get_arrays` / `PrimitiveMesh.get_mesh_arrays` read back from the GPU (about 100 ms a hole with a window open). Meshes the builder makes keep a CPU copy (`HoleBuilder.kept_mesh`, `add_kept_surface`).
- The test runner fails a suite whose log contains "script error" in any case: never put those words in a check's text.
- godot-ai MCP drives Casey's editor only in sessions on his PC.

## Decisions

- Minigolf with walls, short holes, par 2 to 5; hard holes may leave edges open. Falling costs one stroke and puts the ball back where it was hit.
- Platforms: desktop and PC VR first (Steam), standalone Quest 2 last. Keep Quest 2 limits in mind: few lights, merged meshes, about 100 draw calls (GUESS).
- Holes are JSON (`golfdungeon.hole`), never `.tres`/`.tscn`, so loading a stranger's hole cannot run code. `HoleData` is the only reader and writer. Bump its `VERSION` and add a migration for any format change.
- Tiles are procedural from a code catalog with flat palette materials, not GridMap/MeshLibrary. A theme changes looks only, never collision.
- Floors: collision is the CSG union baked to a trimesh at build time (in runs, ahead on the director's thread); the visible floor is plain slab meshes. Static hole meshes are merged per material.
- Ball physics feel is settled (Walkabout-measured, Casey 2026-12-06 to 12-08). Optimisation and cleanup passes must not change physics constants, the VR swing or the cup. Speed-dependent rails were tried and reverted: don't redo without asking.
- Nothing ever upgrades ball, putter or player power (desktop inputs, combat items, cosmetics all included). Enemies never touch a rolling ball; cutouts keep the facing they were placed with.
- Generator: seeded guided random walk with planner and physics-bot checks. A campaign chapter is 9 random holes then 9 handcrafted (Casey, 2026-11-28); difficulty ramps up within and across chapters.
- Multiplayer: the host owns the rules, and each shooter simulates their own ball (Jolt is not deterministic across machines). Online play is Epic Online Services for everyone (lobbies, P2P, relays; PC and Quest cross-play), with Steam only as a sign-in (EOS Connect with a Steam ticket) and later friends and invites; ENet LAN stays as the fallback (Casey, 2026-12-13). Plugin: EOSG (3ddelano/epic-online-services-godot 3.x), picked over GD-EOS (4.3 only, no Steam login). The whole campaign must be playable in co-op.
- Runs are one connected space: holes placed by shifting or turning their data, walkways between, only nearby holes built.
- Scenery is backdrop rooms around holes (looks and walk collision only, never touched by the ball). Chapter 1 uses the barrow, built from generated shapes (Casey found KayKit too castle-like); warm amber means safe, green-purple means corruption. Meshy showpieces are planned for the placeholders.
- Avatars: only the club for now. Casey is choosing a spirit avatar (bedsheet ghost leading); don't build one until he decides.
- Hand-built holes get par by hand; bot and suggested par are for the generator. The validator is lax for custom holes.
- Quest-only quality settings go in project.godot as `.android` overrides (PC keeps its settings).

## Systems

Each bullet says where the system lives and what you need to know before changing it. See the history file for measurements and how each piece came to be.

### Game flow (`scripts/main.gd`, `scripts/hole_menu.gd`, `menu.tscn`, `main.tscn`)
- `menu.tscn` is the main scene. It lists `res://holes/**` and `user://holes/**` in foldable sections by folder (`HoleMenu.group_holes`; fold state is static, not saved). Generate (difficulty 1-5, thread, then the bot test-plays it at 8x and retries up to 8 times), and the run row "< 9-hole run / Chapter N >" with Easy 5♥ / Normal 3♥ / Hard 1♥.
- In VR the same list is on a `VRPanel` with a turning tabletop model of the highlighted hole.
- `main.gd` builds the hole, spawns the ball, picks VR or desktop, counts strokes, handles reset (R / VR B) and the HUD. `take_putt(dir, speed, cap)` is the only way any player hits the ball.
- Run args: `--hole=res://holes/x.json` skips the menu, and `--desktop` forces desktop with a headset connected.

### Ball physics (`scripts/ball.gd`, `scripts/ball_physics.gd`)
- 42.7 mm, 45.9 g ball. Every feel number lives in `ball_physics.gd`; tune there and run the physics suites. Casey's numbers:
  - Felt drag `felt_decel(v)` = 0.3 + 0.6 v up to 2 m/s, then +0.15 per extra m/s. `roll_distance()` / `speed_for_distance()` are the model and its inverse.
  - `MAX_PUTT_SPEED` 5.5 is the planner's comfortable putt; every real cap is 12 m/s (VR, mouse swing, drag meter).
  - `WALL_BOUNCE` 0.65 with no friction, `LANDING_BOUNCE` 0.7, `GRAVITY_SCALE` 1.0, slow-stop `SLOW_SPEED` 0.2 / `SLOW_DECEL` 0.9, `REST_TIME` 0.15.
  - The ball only rests on ground under 2°, and freezes at rest.
- Cup (`GolfBall.cup_outcome`, `CUP_*`): capture is plain physics: the ball must drop its radius before the far rim. The cup is Walkabout-size, `HoleBuilder.CUP_RADIUS` 0.072. Outcomes are a clean drop, a rattle-in, a lip-out or a skim; during a lip-out or skim collisions are off (Jolt's speculative contacts launched the ball off the cut edge).
- Ramps: same felt everywhere. The ramp tile's slope is all in its first cell. Crests launch hard putts (Casey wants that).
- Engine gotchas, all measured:
  - Jolt adds the two materials' bounce together, so the ball is bounce 0 / friction 1 and surfaces decide.
  - `bounce_velocity_threshold` 0.05; `speculative_contact_distance` 0.002 (at 0.02 the ball flew off kicker lips); max angular velocity 600.
  - The ball sinks into the felt a few microns per roll, so it is raycast and lifted each step.
  - The CSG floor cannot take a material: steep floor faces bounce in script (`_bounce_off_floor_faces`). Kickers get rail-material skins (`_add_kicker_skins`).
- Hidden pipes (object `pipe`, `params.to` exit offset, `speed`, `spread`): the mouth is cut like a cup; the ball falls, hides, waits and rolls out of a hood at `pipe_exit_speed`. In multiplayer, watchers hide the ball while it is in a pipe (`hidden` in ball samples).
- Falling 2 m below the lowest floor (or to the room floor with scenery) costs a stroke and puts the ball back.
- Stuck ball (Casey, 2026-12-13): a moving ball that stays within `STUCK_RADIUS` 0.15 m of one spot for `STUCK_TIME` 3 s without settling (wedged, creeping along a rail on a slope) goes back where it was hit from, `got_stuck` fires, then `came_to_rest`; the stroke is refunded. main takes it off `strokes`; CombatPlay voids the stroke (`CombatRules.shot_void`: no stroke, shoot again this round, knocks stay, falls still cost; co-op guests send it to the host as `report_combat_void`); the bot stops with "ball got stuck". A ball a moving part woke (`wake`) goes back where it lay, with no refund. `unstick()` does the reset (tests call it). Not while the cup code has the ball. Both numbers GUESSes.

### Ball look (`scripts/ball_look.gd`)
- Dimples (Casey, 2026-12-14): the same SphereMesh with a tangent-space normal map of 300 Fibonacci-spaced dents, measured in 3D so poles and seam are clean. Baked by `tools/make_ball_look.gd` to `assets/ball/golf_ball_normal.res` (1024x512, mipmaps, no import step); `test_ball_look` fails if the file is stale. One texture shared by the real ball and remote ghosts; one extra texture sample, fine for Quest 2. Collider and physics untouched. `tools/ball_shots.gd` renders close-ups. From standing VR height the dimples are mostly a texture; they read from about half a metre in.
- Ball styles (Casey, 2026-12-14): `BallLook.STYLES` is White, Red, Blue, Pink, then the same three as one equator stripe on white covering a quarter of the surface (band |y| < 0.25 R). Picked with "Ball:" in the desktop options (O) and the VR pause menu, saved as [display] ball_style, repaints at once (balls are in group `ball_look`). One shared material per style; a stripe is a 4x256 texture with emission set to multiply (add washed it out). Only your own ball wears it; remote balls keep their player colour. The colours were my pick, Casey only asked for three.
- Jewelled oak (Casey, 2026-12-14, a test of what ball looks can do): `BallWood`, the 8th style. Burl wood turned along X with 16 seeded knots of random size and place, 9 holding a faceted white jewel of random size in a dark setting. Baked by `tools/make_ball_look.gd` (2.4 s) to `assets/ball/wood_albedo.res` (RGBA, alpha = roughness so jewels are glossy) and `wood_normal.res` (grain grooves, raised knots, jewel facets); no dimples. `test_ball_look` spot-checks the files against `BallWood.sample()`.

### Ball trail (`scripts/ball_trail.gd`, `scripts/trail_style.gd`)
- A ribbon behind a moving ball, one draw while moving. Its looks are in `TrailStyle` (a Resource, so trails can become cosmetic unlocks later; Casey wants that). There is an option to turn it off (saved).

### Generator (`scripts/hole_generator.gd`, `hole_planner.gd`, `hole_bot.gd`)
- `HoleGenerator.generate(difficulty, seed, attempts, progress)` returns `HoleData` or null. It walks from a tee facing north and adds straights, corners, ramps, rooms (small, open, loop, pit, divider, cup rooms) and features (hill, bump, rock, chicane, gap jump, wall jump, drop, set pieces). Every kicker belongs to a jump. Difficulty knobs are in `params()`. Each attempt is checked by `HoleValidator` and the planner; par is 2-5.
- `HolePlanner` works on any hole: waypoints, straight putts with clearance, a 1D roll model over slopes and jumps, and small floor. Par = round(0.75 × lay-up putts) + 1, clamped 2-5. It never banks, times gates or knocks enemies, so par runs high and it misjudges such holes.
- `HoleBot` is the physics check: a real ball in its own World3D, replanning from where it stops. `speed_up(k)` must always be paired with `restore()`.
- Set pieces with Random on join the generator's pool (`SetPiece.random_ok`, filtered by difficulty, theme folder and campaign progress for combat pieces). Tests pin the pool empty (`GOLF_TEST_NO_LIBRARY=1`).
- Enemies: `combat_plan(progress, rng, profile.combat, players)` decides none, a few or a combat-focused hole by campaign progress; `CombatRules.place_enemies` and `place_extras` place them. A combat hole is "sealed" (share `combat.sealed`, default 0.5; par + 1 per two enemies, max 5) or "either". All chances are GUESSes.
- Generator profiles (Casey, 2026-12-13: chapters should feel distinct): `HoleGenerator.profile_from(src)` merges a profile (dict, or a name in `chapters/profiles/*.json`) over `DEFAULT_PROFILE`, one level deep, numbers clamped. Keys: `moves`, `turns` (corner / curve / diagonal bank), `features` and `rooms` (multipliers on `params()` weights), `bumps`, `room_decor`, `rooms_extra`, `cup_room`, `cup_v`, `branches`, `open_edges`, `bobsled_bank`, `pieces` (weight, cup_weight, only, never, weights by name), `combat` (focus, enemies, sealed, kinds). The default is the generator as before: the new kinds (features bumpy, lane_walls, hazard; rooms bank, curve, bobsled, bumpy; diagonal corners; dip and bowl room decor) are 0 unless a profile turns them on, so the hole menu and plain runs are unchanged. A chapter names one with `"generator"`; `RunState.gen_options()` passes {profile, players} through `make_hole` to `generate(..., opts)`. Profiles: `rolling_barrow` (chapter 1: bumpy greens, curves, curved and bobsled walls), `bank_shots` (diagonal corners, bank rooms, lane walls, V cups), `crumbling_crypt` (hazards, open edges, more sealed combat holes). All weights GUESSes.
- Co-op scaling (Casey, 2026-12-13): each golfer past the first adds `COOP_*`: combat-hole chance x1.3, +1 enemy on combat holes (max `MAX_ENEMIES` 7), +30% chance of a second enemy, +0.1 progress when picking kinds; half of co-op holes get an extra room and more loop / divider rooms. The host makes holes, so peers always match. The lobby's single random hole and chapter runs pass the party size; the hole menu is solo.
- The planner counts a banked curved wall's bank as wall (it can't roll on it).
- Curved tiles end at their curve (Casey, 2026-12-13: no corner of floor behind it): `TileCatalog.curve_arc(def)` gives the arc (centre = the footprint's inner corner, radius = its width); `HoleBuilder._curve_slab_mesh` cuts each cell's slab to that disc, and the straight rails on the curve corner's outer sides are left out unless floor carries on past them. New 2x2 tile `bend` (a wide quarter turn, radius 4 m; Walls palette; no small version) is what the generator's bobsled turn lays now; a banked one gets a 0.1 m curved wall laid over the tile's rail. Straight banks too: `HoleBuilder.floor_cut(def)` (the corner tile's `bank` block, the diagonal's `cut` wall) cuts the floor at the bank's back face and stops the side rails where they meet it.
- `tools/profile_bot.gd -- [--profiles=a,b] [--kinds] [--count=6] [--save=user://x]` has the bot play holes per profile or per new kind; `gen_render.gd` takes `--profile=` and `--progress=`.

### Hole workshop (`scripts/editor/hole_edit.gd`, `scripts/editor/workshop*.gd`, `workshop.tscn`)
- `HoleEdit` is the undoable edit layer (no VR): tiles, small floor, edges, objects, selections, clips (copy, turn, mirror), set pieces, par, save. Undo is zstd-compressed snapshots, 200 deep. The read-only views (`get_layout`, `get_sculpt`) are cached per change; mutations must call `_invalidate` (a stale `_square_map` once froze mirror).
- The workshop is five scripts that extend each other: `workshop_base` → `_ball` → `_tools` → `_palette` → `workshop`. A lower layer calling up needs a stub in the base, and static vars must be set on the base script.
- Tools (VR trigger, desktop left mouse): Paint, Erase, Edges, Ball (drop test), Select (box, carry, copy, paste, mirror, Save piece), Slope, Shape (outline fill, pull, dome, round edges), Smooth, Flatten, Wall (curved walls, banked "bobsled" walls), Raise/Lower, Ramp. Palette pages: Tiles, Objects (category tabs and picture icons), Hole, Open, Pieces.
- Desktop builder (2026-12-08): orbit camera, ray picking on floors, right click carries, keys in `DESK_TOOL_KEYS`, H for help, Esc twice for the main menu. Palette buttons need `focus_mode` none, or presses get cancelled.
- The bench model is built in 2 m pieces with fingerprints, so an edit rebuilds only what changed.
- Saves go to `res://holes` (editor) or `user://holes` (build), into a theme folder (`dungeon`, `neutral`). Autosave is `user://workshop_autosave.json`; tests redirect it.
- Moving parts (`scripts/moving_part.gd`): gate, sliding wall, piston on one shared clock (`MovingPart.now()`, restarted per hole). They wake a resting ball before moving, and use the rail material.
- Set pieces (`scripts/editor/set_piece.gd`, format `golfdungeon.setpiece` v2: difficulty, combat, theme folder). There's "Try in generator" and Play 1-3. Small tiles (`SmallTiles`) are half-size tiles made of small floor.
- Objects of note: `cup` and `tee_spot` (place the cup or tee anywhere), freestanding `rail`, `curve_wall` (handles, `bank`), `floor_edge` (round edge cutting small floor), crypt props (plank, barrel, crate, urn, coffin, candles, skull, bones, `skeleton`, `crypt_niche`), `torch` (at most `MAX_TORCH_LIGHTS` 3 lit per hole).

### Small floor / sculpt layer (`scripts/tiles/sculpt.gd`)
- Format v3 `sculpt`: 0.25 m squares (`Sculpt.Q`) with four corner heights, an optional `cut` (half square) and `layer` (0 = ground, 1-3 = bridge decks with `HEADROOM` 0.25). `sculpt_rails` are placed by hand; squares get no rails by default (Casey).
- Squares join neighbours at matching edge heights and join tiles at the same height. A tile side joined by squares keeps its rail only across the gaps.
- Built as closed regions added to the floor CSG (no seams). Round floor edges cut squares to polygons (`clip_of`). `Sculpt._triangulate` must be used for clipped polygons: Geometry2D refuses near-degenerate slivers far from the origin (Serpent's Back in a chapter run, fixed 2026-12-10).
- The planner and validator understand squares and decks.

### Tile kit and hole files (`scripts/hole_data.gd`, `scripts/tiles/*`, `scripts/hole_builder.gd`)
- Format `golfdungeon.hole` v4: tiles, objects, `rails`, `open_edges`, `sculpt`, `sculpt_rails`, `clear`, `scenery`. Grid: 2 m cells, 0.5 m height steps, n = -Z, `r` = degrees around +Y.
- `TileCatalog` defines footprints, floors (`mesh` grids for shaped floors, `holes`, `walls`) and sockets. `HoleLayout` joins sockets and decides rails and open drops. `HoleValidator.check(h, strict)` is strict for the generator and lax for custom holes.
- `HoleBuilder.build(data, parent, theme, opts)` builds everything procedurally and finishes with `merge_static` (anything moving, transparent or meta `no_merge` stays separate). `opts.preview` is the quick workshop model. `bake_floor` / `release_bake` make the floor collision ahead of time (run director thread).
- Slope lines: contour stripes from `felt_grain.gdshader` on shaped felt, small floor and ramps (always on, VR too).
- One felt colour (Casey, 2026-12-12): every felt surface (slab tops, slope overlays, small floor, curved banks) uses `HoleBuilder.felt_material(theme)`, the grain shader lit as if level (`level_light`), so slopes never shade differently and tiles never show as squares; only the stripes show a slope. A theme with a felt texture (style test B) keeps its own material. `test_perf` checks it.
- No seams where small floor meets the floor around it (Casey, 2026-12-12): with a layout, `Sculpt.trim_mesh` puts no stone trim, and `floor_meshes` puts wall faces in the felt surface, along edges whose `edge_kind` is square, tile or cross (they stood a hair proud as light lines). The small-floor felt overlay is a smooth Catmull-Rom patch through each region's corner heights (`OVERLAY_SUB` 3, 18 triangles a square; only where the 4 x 4 corners around a square are not one plane), never below the slab; its stripe height rides in UV2 (`UV2.x` = 1), so stripes no longer zigzag square by square. Stripes start at slope 0.05 (was 0.03) to keep stray dashes off near-flat crests. `test_sculpt` `_test_seams` checks it.

### Combat (`scripts/combat/*`)
- `CombatRules` (plain data, host-only changes, `to_dict`): a round is a player phase (everyone putts at once), then an enemy phase (marked zones fire on resting balls), then new marks.
  - Hearts: 3 on Normal. You lose one for resting in a zone, for each fall (plus a stroke) and for reaching the stroke limit par + 3.
  - At 0 hearts you fall and leave a cairn; a teammate's ball resting in its ring revives you with 1 heart.
  - Clear conditions: `hole_out`, `either` (knock every enemy over) or `sealed` (Casey's "defeat all monsters" holes, 2026-12-13: a purple rune seal covers the cup until every enemy is down, then you hole out; the flag shows from the start so you can plan the order). Hole format v5 adds `sealed`; `clear_from_hole` plays a sealed hole with no enemies as hole out. HoleBuilder lays `_build_seal` (flush floor-layer collider, no_merge) and returns `seals`; CombatPlay keeps the ball's cup list empty while `should_seal()` (rules say sealed and some cutout still standing), then shrinks the seal away. The bot frees seals (it never knocks enemies). The workshop's Clear button cycles the three.
- Enemies are hole objects (`HoleBuilder.ENEMY_TYPES`):
  - slime: red circle round itself;
  - caster: circle round the healthiest golfer's ball;
  - patroller: purple strip along its track, steps 0.5 m;
  - shield wall: yellow push 1 m;
  - troll bowler: red lane on odd rounds.
  Zones hug the floor and stop at rails (`reach`, 48 spokes).
- Heal spot (green, charges), Mead Horn (heals the collector), Brazier (heals everyone; handcrafted holes only). They only heal.
- `Cutout` (StaticBody3D): a thin board with rail bounce, pictures painted in code (`paint_images`; `prepare(kinds)` paints ahead on the director's thread). Knocked down by a ball, then it crumbles. Two pictures plus a one-mesh stand; only the front casts a shadow.
  - Its collision (and touch sensor, 1.5 cm bigger) is the convex hull of the painted silhouette plus the foot (`outline`, cached per kind, warmed in `prepare`), 4 cm thick, so it is as tall as the picture: slime 0.46 m, caster 0.71, patroller 0.72, shield 0.63, bowler 0.78 (Casey, 2026-12-13: it was a 0.3 m box, so balls in the air flew through the top half). The hull fills gaps such as between the patroller's spear and head. Fast rolling balls (up to 12 m/s) do not tunnel. The planner's height is `Cutout.height_of`.
- `CombatReferee` runs the rules over time: settle 0.4 s, `enemy_phase_time` 1.1 s, last-golfer timer 30 s (90 s walk allowance in connected runs).
- `CombatPlay` is the glue on every hole: cutouts, zones, cairns, the HUD lines, streaming balls in co-op, R restarts a solo hole.
- Troll Hall (`holes/combat_puzzle.json`, `tools/make_combat_puzzle.gd --play`): a combat puzzle hole where the order you knock enemies over matters.

### Runs, connected runs and chapters (`scripts/run/*`, `scripts/chapter/*`, `chapters/*.json`)
- `RunState` (plain data): mode, hearts carried, per-hole results, `difficulty_for` / `progress_for`, chapters (`setup_chapter`: 18 holes, `is_polished(i)`, `make_polished` loads a handcrafted hole and keeps its hand-set par, or makes a placeholder).
- `RunDirector` (`/root/Run`): makes hole i on a Thread, prefetches the next, bakes the floor and paints cutout pictures on that thread, records results, counts down 5 s between holes, and moves on through `advance`. `walkable` (default) uses `ChapterLayout`.
- `ChapterLayout`: places holes in world space (`shifted`, `placed` with turns), plans walkways (Dijkstra over cells, flat or ramped between heights), keeps `HOLE_GAP` 2 cells. `ChapterStage` builds only holes i, i+1 (and i-1 until the first putt), walkways on `WALK_LAYER` (the ball never sees them), torch lights only on the active hole. Co-op clients get each hole's own JSON plus its placement.
- `ChapterDef` (`chapters/chapter_N.json`): title, theme, difficulty and progress ranges, 9 handcrafted hole paths, optional `arrangement` from the chapter map. Clearing marks `user://progress.cfg`; the next chapter unlocks.
- Chapter map (`scripts/editor/chapter_map.gd`, `chapter_map.tscn`, opened from the workshop's Hole page): move, turn and raise each handcrafted hole, see walkways and problems, save the arrangement, play from any hole. Chapter 1 has no saved arrangement yet, so it plays chained.
- Chapter 1 "The Barrow" (`holes/dungeon/c1_10..18_*.json`, written by `tools/make_chapter1.gd`; running it again overwrites hand edits): Longship, Barrow Steps, Rune Pipes, Portcullis, Troll Bridge, Serpent's Back, Valkyrie Leap, Draugr Crypt, Gates of Golfhalla. Pars are hand-set GUESSes, not played by Casey yet.
- Scoreboard: an 18-hole golf card (Out / In) on desktop, text in VR.

### Multiplayer (`scripts/net/*`, `lobby.tscn`)
- `NetSession` at `/root/NetSession` (not an autoload, so `-s` test scripts work; `NetSession.current(tree)` is null in single player): lobby, `PROTOCOL` 9 (7 sealed cups, 8 void strokes, 9 room names / late join / rejoin, turn RPCs gone), `start_match(h, entries, chapter_at)`, state broadcasts, `back_to_lobby`. `EnetTransport` is LAN/IP on port 24680 with up to 4 players. When `lobby.tscn` is the first scene the lobby waits a frame before making the session (the root refuses children while it is still adding the scene).
- Every match is combat co-op (rounds, hearts, the host's `CombatReferee`); each machine putts its own ball and streams it 30 times a second. The turn-based mode (`TurnManager`, `NetPlay`, `tools/net_shots.gd`) was removed 2026-12-13; other golfers' balls are `GhostBall.make` (`scripts/net/ghost_ball.gd`).
- Late join and rejoin (Casey, 2026-12-13): `_hello` is accepted during a match. A newcomer is added to the referee (`CombatRules.add_player`: at the tee, sits out a player phase already under way, plays from the next round) and the run (`RunState.add_player`, full hearts), and gets `_begin(..., late = true)` with the current hole or chapter payload, which loads the game scene even mid-chapter. The hello carries a key (`NetSession.player_key`: an install id in `user://settings.cfg` [net] install_id plus the typed name); a player who drops mid-match is remembered by key in `_dropped` (cleared at the lobby), and the same key coming back takes their place under the new peer id (`CombatRules.rejoin_player` / `RunState.rename_player`: strokes, hearts, ball spot and run scores kept; sits out the phase under way; dropped on an earlier hole: joins this one like a late joiner). CombatPlay frees ghosts whose id left the rules. Not tried yet: late join into a later hole of a chapter on two machines.
- Online (`scripts/net/eos_transport.gd`, kind "eos", 2026-12-13; host, room, join and hello work between two copies on one PC): `NetSession.host_async(room, name)` / `join_async(room)`. Rooms: the host types a 6-character room name (letters and digits, upper-cased; blank = random from `OnlineRooms.CODE_ALPHABET`, no 0/O/1/I); a name already in use is refused ("Room X is already in use"). The room is an EOS lobby with bucket `golfdungeon-p<PROTOCOL>-<NAME>`; then an `EOSGMultiplayerPeer` server on socket `GolfDungeon`; a guest finds the bucket, joins the lobby and connects a client to `owner_product_user_id`. Sign-in is anonymous device id unless the credentials file says `login="steam"` and GodotSteam runs (untested). Plugin calls are typed: autoloads through their preloaded scripts (`_lobbies()`, `_auth()`, `_platform()`), `EOS.*`, `HCredentials`, `HLobby`, `EOSGMultiplayerPeer` by name. **eos_transport.gd has no class_name and is loaded by path in `NetTransport.create`:** the plugin's scripts name its autoloads, and a `-s` script (the tests) is compiled before autoload names exist, so naming it from the lobby or a test broke compiling there. Room names, buckets and the credentials file live in `OnlineRooms` (`scripts/net/online_rooms.gd`, no plugin needed). Credentials: `eos_credentials.cfg` in the project root (git-ignored; copy `eos_credentials.example.cfg`), passed to `HCredentials` in memory only. Lobby: "Host online" button, a Room field (`--room=NAME`), the join field takes an IP or a room name (`Lobby.is_join_code`), the room box shows "Room: NAME"; `--host-online` on the command line. VR keypad: digits, A-Z, dot, Del; it types into the field last pointed at (room or join).
- Plugin: EOSG 3.0.0 in `addons/epic-online-services-godot` (Windows and Android binaries only, C# folder left out), committed to git LFS. Only 4 of its autoloads are registered (`EOSGRuntime`, `HPlatform`, `HAuth`, `HLobbies`; the other 6 were removed 2026-12-13 since nothing used them). **Turning the plugin off and on again in Project Settings re-adds all 10**: remove HAchievements, HFriends, HStats, HLeaderboards, HP2P, HSessions again. Its online docs describe the unreleased 3.1: trust the installed sources (`heos/*.gd`, `eos.gd`).
- The editor writes `.godot/extension_list.cfg`; without that line the plugin does not load and its scripts fail to parse. An editor opened before the plugin arrived removes it: restart the editor.
- EOS P2P packets hold 1170 bytes and `EOSGMultiplayerPeer` refuses bigger ones, so the EOS peer is wrapped in `ChunkedPeer` (`scripts/net/chunked_peer.gd`, a `MultiplayerPeerExtension`): messages over `chunk_size` 1024 go as numbered pieces and are joined on arrival. Messages over `COMPRESS_OVER` 1024 bytes are zstd-compressed first when that shrinks them (16 MB cap on unpack); hole JSON packs about 7x smaller. ENet is not wrapped.
- A new lobby takes a few seconds to be searchable: `join_async` searches `SEARCH_TRIES` 5 times, 2 s apart. A host's own search never finds its lobby.
- Same PC, two copies: the second needs `--eos-new-user` (a new device id; otherwise both are the same EOS user and the guest sees "Could not connect to the host"; `join_async` refuses a lobby owned by your own user with a message). `tools/eos_smoke.gd -- --host [--room=NAME]` and `-- --join=NAME --eos-new-user` test the handshake and big messages (up to 60 KB) on the real internet (not in the suite). In the editor: Debug > Customize Run Instances, 2 instances, tick Override Main Run Args, args `-- --desktop --name=A` and `-- --desktop --name=B --eos-new-user`.
- Next: two PCs over the internet, a full co-op match online, then a Quest build (Android needs Godot 4.5+, min SDK 23). Steam sign-in waits for a real Steam app and the Steam identity provider in the portal.
- VR lobby on a `VRMenuRoom` (520 x 700) with the keypad; VR and desktop cross-play works (Casey tested it).
- Two copies on one PC (LAN): `godot --path . res://lobby.tscn -- --desktop --name=A --host` and `... --name=B --join=127.0.0.1`.
- Tests: `test_net` covers rooms, late join / rejoin rules, a full combat run against `tests/net_peer.gd`, and a guest that joins mid-match, drops (`--leave-after=1 --rejoin`) and comes back.

### Desktop player (`scripts/desktop_player.gd`)
- Mouse swing is the default stroke (hold left, draw back, push through; capped by the backswing), with an optional drag meter (12 m/s full). Tempo wobble turns the face up to 3° (option). Crouch to read (C / middle mouse). The follow cam has follow, stay and overhead modes. Near-miss slow-down is 0.8x (single player only). Tab is free walking (eye 0.9 m, WASD). O opens options (saved in `user://settings.cfg`). Putt sounds and camera kick are made in code.

### VR player (`scripts/vr_player.gd`, `scripts/putter_model.gd`)
- The club is the player's only body. `SHAFT_PITCH_DEG` -27 (Casey confirmed it in the headset). `LOCK_TWIST` removes controller roll. `FACE_YAW_DEG` 4 turns the head face counterclockwise (Casey, 2026-12-13: it felt twisted a few degrees clockwise; mirrored for the left hand; turns the drawn head, hit box and face aim, GUESS). `HEAD_SIZE.x` 0.135.
- The hit test sweeps the blade box. Ball speed uses the swing curve shared with desktop (`BallPhysics.swing_ball_speed`), capped at 12 m/s. The ball starts mostly along the putter face (`FACE_AIM_WEIGHT` 0.85).
- One-handed controls: the stick walks or snap turns, A/X warps beside the ball, B/Y resets, stick click opens the menu. Grip + stick near the ball orbits it. Putter smoothing is speed-aware. Floor-follow and auto length read `FLOOR_LAYER` only.
- `VRFade` fades to black over hole loads (`VRFade.change`).
- `VRPanel` puts Controls on a quad (UI layer 20); `VRPointer` is a ray pointer (`read_hand` is the shared controller read). `UIStyle` holds the shared button and label styles.
- Constants marked GUESS still need headset tuning.

### HUD
- Minimal: hole, par, strokes, hearts, phase and timer. Everything else is behind H / the "? Help" button (desktop) or the pause menu (VR) (Casey, 2026-12-01).

### Scenery (`scripts/scenery/scenery.gd`, `scenery/*.tscn`)
- A hole names a room by id (`HoleData.scenery`). `Scenery.add` centres it on the hole, then `prepare()`:
  - adds walk collision (floors on `WALK_LAYER`, walls on `WALL_LAYER` 16, from file names or meta `collide`);
  - keeps at most 2 lights;
  - merges meshes per material (cached per room file in `_merged`).
- Room mood comes from metas on the room root.
- Rooms:
  - `crypt_hall` (KayKit Dungeon Remastered, CC0, `assets/kaykit_dungeon/` with one shared material; a new kit piece needs the same three import edits);
  - `barrow` (`tools/make_barrow.gd`, which extends `make_style_tests.gd` and builds in its style A since Casey picked palette low-poly on 2026-12-11; running it again overwrites hand edits). 22 x 26 m, props kept outside the middle 12 x 20 m where every chapter 1 hole fits: longship and runestones north, store and weapon rack west, brazier and firewood east, doorway south, standing stones in the corners. One mesh (`assets/barrow/room.res`, swatch + glow surfaces, meta `no_merge` so Scenery leaves it alone), 34k triangles, 2 real lights plus 10 baked into vertex colours and floor pools. Every face also has painted-atlas coordinates in UV2, so a later painted look is a material swap (sample UV2 with `painted_atlas.png`), or rebuild with style "b" for baked light. Chapter holes in it: about 34-84 draws on PC, barrow finale 96 on Quest settings.
- Connected runs build no scenery yet. Rooms are a fixed size centred on the hole.
- `scripts/scenery/flicker_light.gd`: optional slow flicker on a room's OmniLight (meta `flicker`).

### Generated mounds (2026-12-11 prototype, `scripts/scenery/mound_plan.gd`, `mound_builder.gd`, `palette_mesher.gd`)
- **Chapter 1's random half is now the barrow chain (Casey, 2026-12-13):** mound (holes 1-2), outdoor hole 3, mound (4-5), outdoor hole 6, the chieftain's barrow (7-9); then the handcrafted block goes on at ground level. `MoundPlan.chain_groups(9)` sets `mound_groups` for any chapter run with 9 random holes. The menu run kind "Barrow mound (prototype)" still makes one mound of 3 plus a surface hole.
- Dug mounds (groups that don't start the run): when the outdoor hole before one is kept, `_plan_scenery` sets `dig_levels` (its holes go 2 steps under the ground) and `reserve` (everything placed, grown by margin + shell + 1, so the mound can't cover it); the outdoor hole's surface is planned only once that mound exists (`plan_surface(..., next)` merges both mounds' walls and the walk in), so RunDirector `_needed` makes the whole next group before an outdoor hole is shown. `_plan_entry` picks an open entrance passage (2 cells, never the door) nearest the outdoor cup and replaces that connector's cells/ys: round on the surface, down the passage, across the room to the first tee. The builder draws it with the door code (`_as_passage`). All outdoor ground is one level. Rank (0, 1, 2) scales wall torches (every 4th / 5th / 6th edge) and the lights and ambient (1.0 / 0.85 / 0.72); a room margin per rank exists (`RANK_MARGIN`) but stays 1 (2 cost 20k more triangles). Caps per rank `RANK_TRI_CAP` 60k / 70k / 80k (the finale runs about 66k, its walls alone about 45k; a rank 1 mound hit 61k; clutter still stops by `TRI_CAP`).
- Holes first, room grown round them: `ChapterLayout.add` calls `_plan_scenery`; when a group's last hole is placed `MoundPlan.plan_mound` makes the entry (room = hole and walk cells grown 1 with notches filled, 2-cell shell, door on the edge nearest the last cup with a clear path out, sealed entrance behind the first tee, theme from warrior / hoard / roots, floor (`SINK` 3 cm under the lowest green), ceiling = highest floor + 3.2 m, ground 2 steps above the lowest hole, `dome` skirt cells). `blocking()` merges into `blocked_extra` (walks keep off shell and dome except the door) and `near_extra` (holes keep a cell further off). The next hole sits on the ground level (`ground_levels`); its walk gets per-cell `ys` (flat to the door, ramp up the passage, ramp to the tee). `plan_surface` makes the entry for the hole after a mound. Entries live in `layout.scenery` (plain data, sent to co-op guests via `to_dict`).
- `MoundBuilder.build(entry)` is thread-safe (mesh arrays + collider boxes); `make_node` makes the node on the main thread. RunDirector builds a group's scenery on a thread before its first hole is shown; ChapterStage `_sync_scenery` adds / frees scenery nodes for holes i-1..i+1, hangs `MoundLight` over the active hole and `NextLight` over the next, and blends the mood (ambient, sky, fog, moon) by whether the camera is inside a mound. `main.gd` sets the ball's kill height to the bottom of the hole's stone base (`scenery_floor_y`): the ball never touches scenery, so it drops through the earth floor and is out just below it.
- Look: style A palette low-poly through `PaletteMesher` (its `KEYS` must stay in step with `make_style_tests.gd`'s `COLS`); every face carries painted-atlas UV2. Mound: earth banks on dry-stone footings with world-noise lumps, root pillars at corners, a wall torch every 4th edge, plank ceiling with beams and roots, holes set into the floor (below), themed set pieces (at most 6) and clutter kept 0.6 m off play and 0.1 m off walks, door passage with lintels and a cool halo, earth dome outside with kerb stones (2026-12-14: the dome's outline is closed by 2 cells so bays fill in, and its heights are smoothed 4 passes on the vertex grid while staying 0.4 m over the ceiling, so it reads as one barrow; bank stones are wide flat stones bedded face-out a few cm proud, not loose nubs). Surface: flat round play, low hills, trees, rocks, runestones and a far barrow beyond hole 4. Grass (2026-12-14, Casey: less patchy): one swatch, coloured per vertex by `_grass_tint` (slow warm/cool drift, lighter on rises, a brown wash fading in on slopes; `PaletteMesher.tint`), bare earth only on faces steeper than about 57 degrees; worn earth patches along the walk, flowers and tufts within 4 cells of play.
- Cost (seed 21, PC settings): mound 35-38k triangles in 2 draws; whole views 31-96 draws, 40-114k primitives (door from outside is the worst at 88-96). Build about 0.4 s on a thread; first hole ready about 1.5 s. Not probed on Quest settings yet. Two real lights per mound (the doc said one).
- **Holes are built into the floor (Casey, 2026-12-12):** every room cell's floor (`MoundBuilder.fh`) is level with the green of the nearest hole or walkway cell (3 cm under it, lower on a tie), so the stone base is buried and only rails show. Under a hole cell whose green dips lower (dip and bowl tiles, small floor; `MoundPlan.lowest_in_cell` samples 5 x 5 points, plinth entry 4) the earth drops to 3 cm under the lowest point, so dips never sink into the floor. Where the floor steps between cells (a raised hole, a walkway ramp) a dry-stone retaining wall faces the step; walk collision is one box row per floor height. Hole 4's ground is level with its green too. Props, torches, niches and pools stand on the local floor.
- Casey's doc answers (2026-12-12): outdoor links are always a hole, a short hop; one dusk sky for every outdoor stretch; mounds keep ceilings; the 2 m margin is fine; no more mound themes; the 9 handcrafted holes get one hand-built course scene, not generated mounds.
- Crypt niches: up to `MAX_NICHES` 2 a mound (chance per theme in `NICHE_CHANCE`), on every 4th plain wall edge (offset from the torches) with a straight run either side and a plain floor cell in front. The bank is pushed back 0.55 m behind a niche and its footing and bank stones are left out, so nothing pokes into the recess. The candle gets a halo there (`glow`).
- Tests: `test_mound` (plan, dome clear of play, build, floor level with every green, co-op copy, stage) and `test_barrow_chain` (chapter 1's nine holes on 2 seeds: no mound covers another's holes, the walks in go down open entrances and cross no wall, one ground level, the finale biggest, triangle caps) are kept out of the default run like the content suites; run them by name or with `-Content`. Shots: `tools/mound_shots.gd -- --desktop --seed=N --out=<prefix>`, `tools/barrow_chain_shots.gd -- --seed=N --out=<prefix>` (inside every mound, both outdoor holes, the entrances, high views).
- Chain cost (perf_probe `chapter --quest`, 2026-12-13): holes 1-9 at 62-87 draws but 95-190k primitives (outdoor hole 6 worst: ground + mound 2 + the finale's dome in view; the interiors are drawn from outside too, one mesh with the dome). Primitives are the open Quest risk; splitting interior and dome so the interior hides outside is the obvious next cut. `_process` keeps making a barrow group's holes in the background (`_needed(index + 1)`); the probe still waited 1.4 s and 3.3 s at two walks because it holes out in seconds.
- Known: from high up the mounds read as raised fields edged with kerb stones more than domes; the door/entrance cool halo looks like a glowing portal from outside. A chain's three mounds each get a different theme (warrior, hoard, roots in a run-wide rotation).


### Palette bone props (2026-12-12, `scripts/scenery/crypt_props.gd`)
- `CryptProps` draws into a `PaletteMesher` (style A palette, painted-atlas UV2): `skull` (eye sockets are real holes into a hollow head: both head shells are drawn finely over the eyes, every face touching a socket is cut, a 24-sided tunnel 7 cm deep lines the hole, a flush collar on the true surface covers the cut edge, and an inward-facing shell of half-lit bone (tone 3, dim 0.5; Casey found near-black too dark) inside the head shows through; no shading tricks or rims, Casey 2026-12-12; heart nose, teeth, jaw), `long_bone`, `floor_bone`, `bone_pile`, `floor_skull`, `nightcap`, `sleeping_skeleton` (on its back on a pillow, hands folded, blue and cream nightcap flopping towards the viewer, about 1.44 m) and `wall_niche` (dressed stone block 1.94 x 1.8 x 0.62 m with the skeleton in a dark slot, rune plaque, candle stub; Casey had the cheekbones and floating Zs taken out). `PaletteMesher.dim` darkens the recess.
- Hole objects `skull`, `bones` (rebuilt with these), `skeleton` (decoration) and `crypt_niche` (solid wall block, a planner obstacle, opening faces +z at r = 0) each make one palette mesh that `merge_static` folds into the hole's one palette surface; the merge now keeps UV2. Decor tab in the builder; the niche icon frames the whole block.
- Cost: skeleton 5.6k triangles, niche with skeleton 6.0k, skull 1.7k (most of it the fine band round the eye holes). Shots: `tools/prop_shots.gd -- --out=<prefix>` (window needed); `mound_shots.gd` also shoots each niche. Test: `test_crypt_props` (a content suite, run with `-Content` or by name).
- Casey asked for these to be higher quality than the old skull and bones (2026-12-12); not yet approved by him.
### Art style test (2026-12-11, `tools/make_style_tests.gd`, `tools/style_shots.gd`)
- **Casey picked A, palette low-poly (2026-12-11), "for now".** The dungeon theme now uses A's colours and the chapter 1 barrow is built in it. B and C stay in the menu as references.
- The test: one look before lots of decor gets made. One barrow chamber (19 x 17 m: longhouse hearth, burial ship with shields, runestone corner with altar, candles, corruption mushrooms and wisps, store corner, weapon rack, banners, torches) round the Barrow Mound hole, built twice from the same layout:
  - A `style_a_palette`: palette-texture low-poly. One 128 x 16 swatch texture (32 colours x 4 tones) plus a matching emission swatch, flat-shaded faces, lit live by the room's 2 real lights; floor light pools fake the other torches; vertex colours carry soft AO. Hole theme `dungeon_palette` (flat colours).
  - B `style_b_painted`: hand-painted. Props sample one 1024 px atlas of 16 painted regions (`assets/style_test/painted_atlas.png`, paintable by hand), floor and earth walls a tiling `painted_earth.png` (an atlas bleeds between regions on big surfaces). Unshaded: every light (12 sources) is baked into vertex colours, so lights are free; the 2 real lights only light the hole and ball. Hole theme `dungeon_painted` (world-triplanar painted fieldstone, felt and wood textures).
  - C `style_c_diorama` (added the same day at Casey's ask): the A pipeline with a brighter toy palette (`diorama.png`), shown as a model: the room sits on a cut earth block with layered sides and a grass lip, only the back (north, west) walls stand, no ceiling or beams, dusky backdrop. Hole theme `dungeon_diorama`. C reuses A and B's layout by running the dropped parts "muted" (shapes run, no faces), so the random placement stays identical.
- Room cost: A 27.5k triangles in 2 draws (swatch + glow), B 29.7k in 3 (atlas, terrain, glow), C 25.3k in 2. Whole scene at the tee, PC / Quest settings: A 31 / 35 draws, 67k / 54k primitives; B 32 / 36 draws, 69k / 56k (barrow finale 94 / 98 draws). `perf_probe --only=style_a,style_b`.
- Rebuild: `--textures`, `godot --headless --import`, `--textures` again (fixes import settings: mipmaps, VRAM compression), then `--build`. Running it overwrites hand edits. Shots: `style_shots.gd --out=<prefix>` writes A/B/C trios from the same angles with draws per view.
- Kept out of the test suites (only the theme ids are checked in test_scenery). The menu lists `holes/style_test` via `HoleMenu.EXTRA_FOLDERS` (not a save folder). New rooms in the chosen look: extend `make_style_tests.gd` like `make_barrow.gd` (set `W`, `L`, posts, `dual_uv`, override `_layout`, `_light_sources`, `_torch_spots`, `_real_lights`, `_colliders`, `_in_hole`).

### Performance (`tools/perf_probe.gd`, `tests/test_perf.gd`)
- Probe (needs a window): `godot --path . -s res://tools/perf_probe.gd -- --desktop [--only=busy,moving,vr,run,coop,chapter,barrow] [--quest] [--from=N] [--out=user://x.json]`. `--quest` applies the Quest settings, `chapter` plays all 18 holes of chapter 1 (`--from=N` only handcrafted N..9). Compare draw calls, primitives, script and physics step times; GPU and frame times on Casey's PC are noisy (other games running).
- Current numbers (2026-12-10, desktop, draws / triangles per frame, PC then Quest settings):

  | Scenario | PC | Quest settings |
  |---|---|---|
  | Busy combat hole | 80 / 55k | 84 / 39k |
  | Barrow finale | 94 / 102k | 98 / 82k |
  | Worst chapter 1 hole | 113 / 94k | 113 / 94k |

  Physics step 0.2 ms a tick; scripts 0.05-0.1 ms.
- Quest shadow splits: `golf/quality/shadow_splits` = 4 with `.android=2` in project.godot. `HoleTheme.apply_shadow_quality` sets every key light from it. The open editor can drop the `[golf]` lines when it saves project settings; `test_perf` catches that.
- Open for Quest:
  - Holes 17-18 and the barrow sit at about 90-115 draws.
  - Arriving at hole 14 of chapter 1 builds Serpent's Back on the main thread, about 76 ms (its small-floor overlays, cup cut and banked walls could move to the director's thread).
  - The first hole of a session hitches 50-170 ms (shader and sound first use).
  - Never measured on a device.

## Tests

```powershell
powershell -ExecutionPolicy Bypass -File tools/run_tests.ps1 -Quick
powershell -ExecutionPolicy Bypass -File tools/run_tests.ps1
```
- Quick: 25 suites, about 90 s. Full: adds `test_generator` and `test_sculpt_bot`. `-Content` adds `test_new_tiles`, `test_set_pieces`, `test_pipes`, `test_mound`, `test_crypt_props` and `test_gen_profiles` (about 80 s alone; run it when generator profile code changes). A word runs only matching suites (`run_tests.ps1 physics`). `-Import` refreshes the class cache. Logs go to `.godot/test_logs/`. Override the Godot path with `$env:GODOT`.
- The runner runs every `tests/test_*.gd` headless at `--fixed-fps 90`. A suite fails on any FAIL check, a `SCRIPT ERROR` or a `String formatting error`. A new suite prints `  ok   ` / `  FAIL ` per check and ends with `PASS (0 failures)` / `FAIL (...)` and `quit(1 if failures else 0)`.
- Fixed hole set: the default suites only play Test Hole, Crypt Sampler, The V, Moving Sampler, Physics Lab, Bounce Lab, Tile Showroom, Sculpt Sampler and Bridge Sampler, plus built-in generated holes. New content is never picked up automatically; put new tiles in the New Tiles Showroom (content suite).
- Suites by system: game / desktop / vr_menu / vr_fade / trail (players), physics / cup / lab / ball_look / tiles / holes / rooms (ball and kit), workshop / workshop_desktop / curve_wall / sculpt / moving_parts (builder), generator / sculpt_bot (slow), gen_profiles (content), combat / enemies / sealed_cup, net (two real headless copies), run / chapter / chapter_map, scenery, perf (merge, baked floor, Quest settings).
- Running the suite while another session runs it in the same folder fails suites with "file in use" on the logs; rerun them. One generator check (`Generate hole makes a difficulty 1 hole`) has been flaky once.

## Tools (`tools/`)
- Pictures: `hole_render.gd` (any hole or set piece at an angle), `screenshot.gd`, `vr_screenshot.gd`, and per-system shot tools (`chapter_shots`, `chapter_map_shots`, `run_shots`, `combat_shots`, `variety_shots`, `desktop_shots`, `desk_builder_shots`, `hud_shots`, `trail_shots`, `grain_shots`, `pipe_drop_shots`, `scenery_shots`, `gen_render`). Most need a window and take `--out=<prefix>`.
- Content writers (running one overwrites hand edits): `make_chapter1` (with `--bot`, `--solve`, `--probe`), `make_barrow`, `make_crypt_hall`, `make_combat_puzzle`, `make_free_pieces`, `make_sample_pieces`, `make_new_tiles_showroom`, `make_*_sampler`.
- Checks: `perf_probe.gd`, `piece_bot.gd` (set pieces in random holes with the bot), `putt_sound_wav.gd`, `hole_preview.tscn`.
- All tool scripts parsed clean on 2026-12-10 (`godot --headless --path . --check-only -s tools/<x>.gd`).

## Known issues and open questions

Everything built since 2026-11-28 is still waiting on Casey's playtest or headset check unless it says otherwise; the constants marked GUESS in each script are the ones to tune from his feedback. Open items:
- Exporting: the godot_ai plugin's autoload `_mcp_game_helper` runs in every launch. Leave it, `addons/godot_ai`, `tests/` and `tools/` out of Quest and Steam exports, and check the `.android` shadow override is still in project.godot.
- Chapters: hearts carry straight from hole 9 into 10 (no rest stop). A co-op guest's PC doesn't mark the chapter cleared. Handcrafted holes in a run get no scenery. A ball falling off an upper hole can land on a lower one when both are built. Chapter 1's difficulty 1-4 / progress 0-0.3 are GUESSes. Casey hasn't answered how chapters should pick their holes (a chapter file was my pick).
- Generator profiles and sealed cups (2026-12-13) are untested by Casey: profile weights, the seal look, sealed par (+1 per two enemies) and co-op numbers are GUESSes. Only chapter 1 has a profile; the other two are examples for later chapters. A sealed combat hole sometimes gets only 2 enemies (placement fits fewer than planned).
- Planner and bot never bank, time gates or knock enemies: generator par runs high (difficulty 4-5 nearly always par 5), and the bot is no judge of combat or gate holes. The bot is marginal on the Tile Showroom (9 of 10 strokes).
- Soft locks: nothing checks for enclosed pockets in hand-built holes, and R is refused in runs and matches. A ball that rests in such a pocket (it settles, so the stuck rule doesn't fire) is still a soft lock.
- Set pieces: a free-shape slope must stop a square short of a rail (rail faces stand 0.15 m inside the cell edge). Crater Cup's slope ran into its rails and wedged balls (fixed 2026-12-13: rim 1.1 m, back to tile height at 1.75 m). Nothing checks this for hand-made pieces; the stuck rule catches what slips through.
- Editor crash (2026-12-12 9:05 pm, while Casey's ball was wedged in Crater Cup): the Windows crash record shows the editor process itself (running since 7:14 pm) died with an access violation, not only the game. The game log was overwritten by a test run, so there's no backtrace. A wedged ball crept quietly in a headless repro (no errors or log spam), so the ball alone shouldn't take down the editor. The godot_ai addon files were replaced on disk at 9:02 pm (4.4.2 to 4.5.3, still uncommitted) while that editor was open, which is the likelier cause. If it happens again, copy `%APPDATA%\Godot\app_userdata\Golf\logs` before running tests.
- VR: hard swings over about 1.65 m/s launch the ball slower than the head, so the club can visibly pass through (fixes were offered: fade the club briefly, or start the ball in front of the blade). Remote clubs don't show the VR head's levelling. The VR name can't be typed in the headset.
- Multiplayer: online (EOS) tried only on one PC, peer ids from EOS are large numbers (fine for Godot), no Steam, no rejoin or late join, "farthest" uses straight-line distance, the shooter is trusted, bandwidth isn't measured.
- Scenery: a hole bigger than the room pokes through its walls. Orbit cameras can end up behind a wall. Barrow stones can look loose.
- Mound prototype: waiting on Casey's walk-through. A raised hole's terrace hasn't been seen in a screenshot yet (seeds 7 and 21 put every hole on one level). only one mound and one link (no second mound, no outdoor walk link, no difficulty ramp, no flooded crypt theme); no Quest probe; the dome skirt is visual only (no collider).
- Builder: tee spots aren't known to the generator or set piece checks. Paste's clipboard is lost when leaving the workshop. Curved walls fold on very tight bends. Round edges aren't used by the generator.
- Pipes: no sound in the pipe. Two pipes can feed each other.
- The editor sometimes shows stale "Could not find script for class" errors after pulls: restart it.
