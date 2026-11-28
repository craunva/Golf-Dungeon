# Golf Dungeon handover

Read this first in every session, and update it before you finish (what changed, new decisions, new known issues). `README.md` is the player-facing guide (controls, hole format example); this file is for whoever works on the code next.

Last updated: 2026-11-28 (random hole generator v1).

## State of the game

A playable prototype: pick a hand-made hole from a menu, or generate a random one at difficulty 1-5, and putt it on desktop or in VR (Quest 3 over Virtual Desktop is Casey's test setup). Not built yet: map designer, courses and campaign (including hooking the generator up to chapters), multiplayer, a second theme.

Design docs (Casey's decisions are in these):
- Hole generator: https://claude.ai/artifact/TGMxJFN7ptxiPFRQkLMghV
- Map designer, themes, save format, multiplayer: https://claude.ai/artifact/EUZQf2SCEu92rnwL8JgnHJ

Engine: Godot 4.7.2 standard (not .NET), GDScript, Jolt physics at 90 ticks/s.

## Systems

### Game flow (`scripts/main.gd`, `scripts/hole_menu.gd`, `menu.tscn`, `main.tscn`)
- `menu.tscn` is the main scene. It lists `res://holes/*.json` and `user://holes/*.json`, previews the highlighted hole, and loads the pick into `main.tscn`. M in a hole returns to the menu (desktop); in VR the in-hole menu's "Choose another hole" does.
- In VR the same list is built on a `VRPanel` floating in front of the headset (placed once tracking reports a pose, and again on A/X), with the highlighted hole as a turning tabletop model on a pedestal beside it (`_make_model`: scaled, collision off, torch lights removed). Both hands have a `VRPointer`; the right one is active, pulling the left trigger hands it over. A small dungeon floor and fog surround the player.
- `main.gd` builds the hole, spawns the ball, picks VR (OpenXR starts) or desktop, counts strokes, handles reset (R / VR B) and the HUD. `take_putt(dir, speed, cap)` is the one entry point both players use to hit the ball.
- Run args: `--hole=res://holes/x.json` skips the menu (the editor's main run args set this to the sampler), `--desktop` forces desktop with a headset connected.

### Ball and putting physics (`scripts/ball.gd`, `scripts/ball_physics.gd`)
- Real ball: 42.7 mm, 45.9 g. Every feel number lives in `ball_physics.gd`; tune there and run the physics suite.
- Rolling resistance is `ROLL_DECEL` 0.8 m/s² plus `ROLL_DRAG` 0.15/s x speed, along the floor slope (ramps included). The speed part does most of the drag. `BallPhysics.roll_distance()` gives the expected roll-out. Script forces spin to match roll. The ball freezes at rest so contact jitter cannot make it creep, and it only counts as stopped on ground flatter than `MAX_REST_SLOPE_DEG` 2° (or a slope too gentle for gravity to beat the felt, none in the kit), so it never parks on a ramp.
- Landing bounce (`LANDING_BOUNCE` 0.4, `LANDING_MIN_SPEED` 0.3 m/s): the felt has zero bounce in the engine, so `ball.gd` adds one. After at least 3 steps in the air, a ball coming down onto the floor faster than 0.3 m/s goes back up with 40% of that speed (checked against both the current and last step's velocity, because the ground probe finds the floor a step before the engine's contact). Off the Physics Lab kicker: 20 mm bounce, then 1 mm, then it rolls. Rolling onto or off ramps never counts as a landing (no air time), and cup drops are skipped.
- Cup lip (`GolfBall.cup_outcome`, `_update_cup`; numbers `CUP_*` in `ball_physics.gd`): when the ball's centre first crosses the rim, its speed and how far its path is off centre pick one outcome. Capture speed is `CUP_CAPTURE_SPEED` 2.0 m/s through the centre, shrinking off centre as (1 - (d/R)²)^`CUP_OFFSET_FALLOFF` 0.3 (a real cup is about 1.6 m/s with falloff 0.5; Casey found that too hard to sink, 2026-11-28). Under 70% of it: clean drop. 70-100%: hits the back of the cup, pops and drops (rattle). Up to 1.8x: lip-out, swings 70° (just too fast) to 12° round the rim to the ball's own side and keeps 60% of its speed. Faster: skims straight over keeping 90%. Any ball crawling over the hole (< 0.15 m/s) drops. While dropping or rattling, collisions are off until the ball has sunk below the rim (rattles bounce off the back of the cup in script), then it is tucked clear of the cup wall and collisions return. During a lip-out or skim the ball is carried level across the opening with collisions off (`collision_mask` 0) until it clears the far edge, because Jolt's speculative contacts treat the sharp cut edge as a wall and launched it (1.35 m/s straight up at 3.3 m/s). Balls whose centre stays outside the rim are left to the engine. `main.gd` gives the ball the cup positions (`HoleBuilder.build` returns `cups`).
- Ramps: the felt drag is the same everywhere (Casey did not want ramps to feel slippery). Two things make them playable instead: the ramp tile's slope is all in its first cell (0.5 m over 2 m, 14°) with a flat landing cell, so there is half as much slope to drag over and gravity clearly beats the felt on the way back; and `RAMP_CLIMB_GRAVITY` 0.7 means a ball rolling uphill feels 70% of gravity's pull (100% rolling down). Result on the sampler: the softest putt that crests from 0.5 m out is 3.3 m/s (73% desktop power, was a full 4.5), and a stalled ball is back at the foot within 2 s (was up to 8). Tradeoff: the climb assist is not real physics (a ball comes back down faster than it went up); set it to 1.0 for pure physics, which needs about 3.6 m/s. The sharp crest is softened in script (`CREST_HOLD_SPEED`, see backlog item 6): 5 mm hop at 4.5 m/s, about 11 cm at the 12 m/s VR cap. `test_holes` checks the hop never beats real ballistics.
- Putt speed caps: desktop 4.5 m/s, VR 12 m/s (`MAX_VR_PUTT_SPEED`, raised 9 -> 12 at Casey's request 2026-11-28; reached only by a ~12.6 m/s head slam).
- Rails return 70% of the incoming speed with zero friction. Floor is friction 1, bounce 0.
- Falling 2 m below the lowest floor costs one stroke and puts the ball back where it was hit from.
- Jolt gotchas that drove these choices (all measured, see `README.md` physics notes): bounce combines as the SUM of both materials, so the ball is bounce 0 / friction 1 and surfaces decide; `bounce_velocity_threshold` lowered from 1 to 0.05 m/s; max angular velocity raised to 600 rad/s; rail friction makes a spinning ball hop; a resting ball sinks a few microns into the felt every roll, so `ball.gd` raycasts the floor and lifts it back each step.

### Random hole generator (`scripts/hole_generator.gd`, `scripts/hole_planner.gd`, `scripts/hole_bot.gd`)
- v1 built 2026-11-28 from the design doc and Casey's answers that day: each campaign chapter will be 9 random holes then 9 hand-made ones (18 total); difficulty ramps within and across chapters; a cleansed area in quick play gives a fresh random set each time. v1 scope (done): "Generate hole" in the hole picker (desktop and VR) with a difficulty 1-5 input, every hole proven playable and given par 2-5. Campaign hookup comes later.
- `HoleGenerator.generate(difficulty, seed)` returns plain `HoleData` (saves/loads/edits like any hole) or null. Each attempt (`generate_attempt(d, seed, attempt)`, RNG seeded from `hash([seed, attempt])`) is a guided random walk from a tee facing north: straights, corners or curves (50/50), ramps up/down (2 cells), 2x2 plaza rooms, then T-junction + dead-end spurs, pillars and bumper blocks (on straights, off centre or in the middle, and in rooms), kickers on straights, open edges (difficulty 4-5 only) and 3 torches. The cell before the cup is always a plain straight. New cells may not touch earlier fairway except the cell they come from, so separate parts never join or run side by side (no accidental shortcuts, no validator warnings). Max footprint 12x12 cells (`MAX_SPAN`). Attempts that fail `HoleValidator`, the planner, or the par range are thrown away (up to 400 sub-seeds; typically 1-10).
- Difficulty knobs live in `HoleGenerator.params()`: par range, fairway length, ramps, max height, rooms, objects, kickers, branch chance, share of open side rails (0 below 4, 0.3 at 4, 0.55 at 5). Measured over 12 seeds each: length 3 / 6.6 / 7.6 / 8.8 / 10 cells, ramps 0 / 0.4 / 0.8 / 0.8 / 1.3, objects 0.5 / 1.3 / 2.3 / 3.3 / 5, average par 2.8 / 3.8 / 3.9 / 4.8 / 4.9. Generation takes 50 ms (difficulty 1) to about 1 s (difficulty 5) per hole.
- `HolePlanner` (works on any hole, hand-made too): waypoints (5 per flat cell, `WAYPOINT_OFFSET` 0.55 m), straight putts between them that keep `MARGIN` (ball radius + 5 cm) from rails, bank blocks, curved rails and objects and 30 cm from open drops, and that a desktop putt (90% of 4.5 m/s) can stop at. Rolls are simulated in 1D with ball.gd's felt drag, slope pull and climb assist, so ramps are judged properly. Kickers count as obstacles (flying is not modelled). Clearance is precomputed per cell on a 5 cm grid (exact values near the threshold) because exact checks took seconds. The graph is built with `PLAN_MARGIN` (2.5 cm more) so planned putts still work from a few cm off a waypoint. Par = `par_for(lay-up putts)` = round(0.75 x putts) + 1, clamped 2-5 (1 -> 2, 2-3 -> 3, 4 -> 4, 5-6 -> 5); more than 6 putts is rejected. The planner gives the straight Test Hole 1 putt and Crypt Sampler 5.
- `HoleBot` is the physics check: it builds the hole and a real `GolfBall` in a SubViewport with its own World3D (own physics space, so it can run beside the menu preview), putts what the planner suggests, replans from wherever the ball really stops (a looser margin, then ball-width clearance if it is stuck against something), and counts falls as a stroke. Pass = holed within par + 2. Planned putts get 2% extra speed on the flat and 8% over ramps (`SLOPE_SPARE`), and a putt down a ramp may run up to 2 m past its target (`DOWNHILL_SLACK`), because the speed that only just crests a ramp stalls on the top. `HoleBot.speed_up(k)` runs physics k times faster with the same 1/90 s step (ticks per second x k, time_scale x k, more steps per frame); always `restore()` it.
- Menu (`hole_menu.gd`): a row with difficulty - / + (plain buttons so the VR pointer works) and "Generate hole". Generating runs on a Thread (the VR menu keeps drawing), then the bot test-plays it at 8x speed; a hole that fails is replaced by a new one (up to 8 tries). The result goes at the top of the list as "Random hole (difficulty N)" and is kept in `last_generated` (static), so it is still there after playing it. `main.gd` takes it via `hole_data` instead of a path. The desktop orbit and the VR model spin divide by `Engine.time_scale` so they do not race while the bot runs.
- Seeds stay internal (tests, later multiplayer sync); the menu uses `randi()`. The hole's `meta("generator")` holds seed, attempt and stats (not saved to JSON).
- `tools/gen_render.gd` renders generated holes to PNGs: `godot --path . -s res://tools/gen_render.gd -- --difficulties=1,3,5 --seed=3 --out=<path prefix>` (needs a window).

### Desktop player (`scripts/desktop_player.gd`)
Orbit camera around the ball. Left mouse press and drag back fills a power meter (putter draws back with it), release putts, Esc cancels. Right-drag or A/D aims, wheel zooms. Aim line is hidden by default. Mouse-swing control is planned to replace the meter later.

### VR player (`scripts/vr_player.gd`, `scripts/putter_model.gd`)
- XR origin, two controllers, putter on the putter hand (right by default, both grips swap). The club is the player's only visible body in both modes; `putter_model.gd` builds it, so cosmetic putters swap that.
- Hit test (`head_sweep_touches`) sweeps the blade's oriented box (`HEAD_SIZE`, `HIT_MARGIN` 2 mm) along the head's path this step and checks it against the ball sphere, so hits match the model. Ball speed comes from `hit_speed()`: `HIT_GAIN` 1.15 x head speed ^ `HIT_CURVE` 0.72 up to 2 m/s, then +0.95 m/s ball per 1 m/s head (`HIT_SLAM_GAIN`). History: a plain 1.25x was too touchy; 1.53 x h^0.58 made tiny taps too strong and max power too easy (Casey 2026-11-28). Now a 0.2 m/s tap rolls ~8 cm, 0.5 m/s ~0.3 m, 1 m/s ~0.7 m, 2 m/s ~1.8 m, a hard 6 m/s swing gives 5.7 m/s ball. Capped at `BallPhysics.MAX_VR_PUTT_SPEED` (12 m/s), with a cooldown.
- Direction comes mostly from the putter face (`aim_direction`): the ball starts `FACE_AIM_WEIGHT` 0.85 of the way from the swing path to the face direction, at most `FACE_AIM_MAX_DEG` 30° off the path. Either side of the blade hits. Both are GUESSes; if VR putts fly off sideways, `FACE_ROLL_DEG` is probably wrong, and `FACE_AIM_WEIGHT = 0` restores path-only aim.
- Putter smoothing (`putter_stability`, 0.8 since Casey still saw shake at 0.6) is speed-aware: filtered head speed under `STABILITY_JITTER_SPEED` 0.12 m/s counts as jitter and gets full smoothing, fading out by `STABILITY_FULL_SPEED` 0.6 m/s. Rotation is filtered harder than position, since wrist tremble is what the shaft magnifies. Tests: jitter cut by about 87%, a 1.5 m/s swing within 1 cm and a 0.4 m/s tap within 2 cm of the hand. `AUTO_LENGTH` stretches the shaft each frame so the head rests on the floor; it raycasts `HoleBuilder.FLOOR_LAYER` only, so rails and blocks never lift the head (or the player).
- Everything is playable one-handed with the putter hand (Casey's request): stick forward/back walks the way the controller points, left/right snap turns 30°, A/X warps beside the ball side-on to the cup, B/Y resets, stick click opens the in-hole menu. Off-hand stick walks in any direction; off-hand stick click toggles the comfort vignette; left trigger also warps; left menu button also opens the menu. Floor-follow keeps the origin on steps and ramps.
- In-hole menu (`open_menu`/`close_menu`): a `VRPanel` 0.75 m in front of the headset with Resume, Reset hole, Comfort vignette, Swap putter hand (one-handed alternative to both grips), Choose another hole. While open the putter is hidden, hits, walking, turning, warp and A/B are off, and the putter hand gets the `VRPointer`. Closing re-snaps the putter and sets the hit cooldown so the jump back is not a swing. Menu buttons connect deferred because they fire while the pointer is feeding the panel.
- Constants at the top of `vr_player.gd` marked GUESS are untested on a headset. Tune them from Casey's feedback rather than restructuring.

### VR menus (`scripts/vr_panel.gd`, `scripts/vr_pointer.gd`, `scripts/ui_style.gd`)
- `VRPanel`: ordinary Controls in a SubViewport drawn on a quad (faces +Z). Laid out at a logical size and drawn at 2x (`UI_SCALE`, via the content Control's scale) so it is sharp and desktop sizes carry over. Its collision box is on physics layer 20 (`UI_LAYER`) only. `pointer_move/button/scroll/exit` push mouse events into the viewport, so hover, buttons and ScrollContainers work as on desktop.
- `VRPointer` extends XRController3D on the "aim" pose. Raycasts layer 20 up to 4 m, draws a gold ray and a dot, analog trigger (0.6 press / 0.3 release) = left click, stick up/down = wheel notches. `enabled` hides it; an inactive pointer only emits `activated`. `step(trigger, stick, delta)` is the whole update, so tests drive it directly.
- `UIStyle`: shared panel frame, labels, and buttons with strong gold hover/focus (also used by the desktop menu now).

### Tile kit and hole files (`scripts/hole_data.gd`, `scripts/tiles/*`, `scripts/hole_builder.gd`, `holes/*.json`)
- Format `golfdungeon.hole` v1 (example in `README.md`). `HoleData` is the only reader/writer: strict loader (format and version check, size cap, unknown tiles skipped with warnings). Bump `VERSION` and add a migration step for any format change; the generator, designer and multiplayer must all use this format.
- Grid: 2 m cells, 0.5 m height steps; n = -Z, e = +X; `r` is degrees around +Y (r 90 turns north to face west).
- `TileCatalog` defines each tile's footprint, floor and sockets (tee, cup, straight, corner with bank block, curve with a quarter-circle rail, t_junction, cross, dead_end, plaza, ramp).
- Curve tile (`curve`, def key `curve: "nw"`): `HoleBuilder._add_curved_rail` builds a quarter-circle rail centred on the inner corner, 32 facets, as one trimesh (`ConcavePolygonShape3D`, backface collision on) so there are no box joints to snag on; its face meets the straight rails' inner faces. The straight rails on the walled edges stay behind it. The visual is double-sided because triangle winding flips with tile rotation.
- Objects: `block` (box bumper), `kicker` (jump wedge, `params.size` [width, height, run], default [0.8, 0.15, 0.45] = 18°; climbs towards local -Z; own body with no bounce or friction; its front edge is buried 3 cm below the floor because Jolt treated a floor-level edge as a wall and killed half the ball's speed), `pillar` (round post, `params.radius`, `params.height`), `torch` (decor). `HoleLayout` joins sockets and decides rails and open drops. `HoleValidator` checks one tee, a cup, no overlaps and a tee-to-cup path; warns on open edges.
- `HoleBuilder` builds geometry procedurally. All floors go into one CSG combiner, so collision is one seamless mesh and the cup is a real hole. Unjoined edges get 15 cm rails; `open_edges` leaves them off.
- Objects: `block` bumper and `torch` (max 3 lights per hole, for Quest 2).

### Themes (`scripts/themes/hole_theme.gd`)
Only "dungeon" (cozy crypt): palette materials, torches, sky, fog, lighting. A theme changes looks only, never collision.

### Tools
- `tools/hole_preview.tscn`: orbit view of any hole with validation messages.
- `tools/screenshot.gd`: renders a scene to a PNG (docs screenshots in `docs/`).
- `tools/vr_screenshot.gd`: renders the VR start menu (`--what=menu`) or in-hole menu (`--what=pause`) from a standing eye, no headset needed.
- `tools/run_tests.ps1`: runs every test suite (below).

## Tests

Run all suites after every change, and don't push with failures:

```powershell
powershell -ExecutionPolicy Bypass -File tools/run_tests.ps1
```

- Runs every `tests/test_*.gd` headless at `--fixed-fps 90`, prints PASS/FAIL per suite with the failing checks, and exits 1 on any failure. Full logs land in `.godot/test_logs/`. About 5 s in total.
- Add `-Import` after creating new `class_name` scripts outside the editor (refreshes the class cache), and a word to run only matching suites (`... run_tests.ps1 physics`).
- Godot path defaults to `C:\Games\Godot\Godot_v4.7.2-stable_win64_console.exe`; override with `$env:GODOT`.
- New suite: add `tests/test_<name>.gd` (extends SceneTree, print `  ok   ` / `  FAIL ` per check, end with `PASS (0 failures)` or `FAIL (...)` and `quit(1 if failures else 0)`). The runner picks it up automatically.

Suites:
- `test_game.gd`: straight putts and cup detection, strokes, reset, VR cap and no tunnelling, simulated VR swing, putter face aim (unit and a turned-face swing), warp, walking, putter smoothing, auto length, stick mapping, desktop swing and aim line.
- `test_lab.gd`: Physics Lab validates and is listed, grinding round a curved rail (no snag, no hop, exits on line), jumping off the kicker (airborne, lands past it, no higher than ballistics), landing bounce (one clear bounce that dies away), no bounce rolling off a ramp, soft putt rolls back off the kicker, pillar bounce.
- `test_cup.gd`: cup outcome map, slow putts near the centre always drop, a firm centred putt rattles in, a slightly fast off-centre putt lips out to its own side and slower, a very fast putt skims straight over.
- `test_physics.gd`: roll-out distances, soft stop (no braking jolt, ready within REST_TIME), rail rebounds head-on and at angles, rest against a wall, stroke 30 rolls as far as stroke 1.
- `test_vr_menu.gd`: panel pixel mapping and facing, pointer click/miss/inactive/disabled, stick scroll, VR start menu (panel placement, tabletop model without collision, hand switching, picking a hole loads it), in-hole menu (open/close buttons, no hits while open, vignette, swap hand, resume, reset, back to the list).
- `test_generator.gd` (about 40 s, most of the suite's time): planner on the hand-made holes and a blocked fairway, 12 seeds per difficulty (valid, no warnings except open edges, par in range, inside 12x12, height cap, no open edges below 4, torch cap, under 1.5 s), the difficulty ramp (longer, more objects, more ramps and open edges), same seed same hole, JSON round trip, the physics bot holing 3 holes per difficulty within par + 2, physics speed restored, menu Generate (top of list, replaced on regenerate, plays it, ball on its tee, kept after returning).
- `test_holes.gd`: rotation helpers, every hole file loads and validates, round trip, strict loader, validator cases, sampler layout, ramp climb and roll-back, no hops at tile seams, ramp crest hop limits, falling off an open edge, menu listing and loading, menu skip.

Mechanics without tests yet: VR snap turn, grip hand swap, vignette toggle, VR B/Y reset button and left-trigger warp (the warp itself is tested), VR floor-follow on ramps, `user://holes` listing in the menu, theme rules (torch light cap), the corner bank block's rebound.

## Working rules

- After big changes, take screenshots (godot-ai `editor_screenshot` / running game, or `tools/screenshot.gd`) and look at them for visual problems.
- godot-ai MCP drives Casey's editor only in sessions on the PC, not in cloud chat.
- Several sessions may share this folder: stage only your own files, pull before pushing, push to `main`.

## Decisions

- Minigolf: walls, short holes, par 2 to 5; hard holes may leave edges open to fall off. Penalty for falling: one stroke, back to where it was hit (guess, from the designer doc).
- Platforms: desktop and PC VR first (Steam), standalone Quest 2 last. Keep Quest 2 limits in mind (3 lights, merged collision).
- Holes are JSON, never `.tres`/`.tscn`, so loading a stranger's hole cannot run code.
- Tiles are procedural from a code catalog with flat palette materials, not a GridMap/MeshLibrary as the design doc says. Swap in modelled meshes per theme later.
- Floors merged through CSG rather than baked; bake for Quest 2.
- No ceiling on indoor holes yet, to keep the desktop orbit camera clear.
- Generator: seeded guided random walk (not WFC), graph check then physics bot for solvability; no seed sharing for now. Campaign chapter = 9 random holes then 9 hand-made polished ones (Casey, 2026-11-28); difficulty ramps up within a chapter and across chapters; quick play's cleansed areas give a fresh random set each time.
- Generator v1 par comes from the planner's straight lay-up putts (see par_for), not from per-tile shot costs as the design doc says: it was simpler and matches the hand-made holes. Refit from playtest strokes later.
- Multiplayer: turn-based, host owns match state, the shooter simulates their own ball (Jolt is not deterministic across machines). ENet first, GodotSteam for internet play. Local hot-seat first.
- Avatars are only the club; cosmetic putters later.
- Ball physics changes after Casey's playtest are done; Casey is working through the polish backlog below, one item at a time with a headset check.

## Casey's to-do from the headset (2026-11-28), tackle one at a time

1. ~~More ground resistance~~ Done 2026-11-28, waiting for headset feel: felt drag is now 0.8 m/s² plus 0.15/s x speed (was 0.75 constant), so medium and long putts roll 25-35% shorter. Desktop max raised 4.0 -> 4.5 m/s. Side effect: the sampler ramp needed a full desktop putt from its foot (fixed by item 3).
2. ~~Putter hits before the models touch~~ Done 2026-11-28: the hit test treated the head as a 6 cm-radius disc, so the ball went when the face was still up to 5 cm away. Now `head_sweep_touches` sweeps the real blade box (12 x 2.2 x 3 cm, 2 mm margin) in 4 mm steps, using the smoothed head the player sees.
3. ~~Auto length reaches for rail tops~~ Done 2026-11-28 (Casey's pick, floor only): the tile floor CSG is also on physics layer 3 (`HoleBuilder.FLOOR_LAYER`), and the putter's floor ray and the player's floor-follow only look at that layer, so rails and blocks are ignored.

## Next up: physics polish backlog

Casey wants all of these, in this order (item 1 done 2026-11-28, waiting for headset feel):
1. ~~VR aim from the putter face angle.~~ Done, see VR player above.
2. ~~Cup lip and capture~~ Done 2026-11-28, waiting for headset feel, see Cup lip above. Not done: balls brushing the edge with their centre outside the rim get no horseshoe deflection, and nothing visual marks a lip-out beyond the ball's path.
3. ~~Ramp steepness~~ Done 2026-11-28, waiting for headset feel: shorter steeper slope plus a climb assist, see Ramps above.
4. ~~The stop~~ Done 2026-11-28, waiting for headset feel: below `SLOW_SPEED` 0.3 m/s the drag eases up to `SLOW_DECEL` 1.6 m/s² (smoothstep, `GolfBall.slow_decel`) instead of jumping to 2.4 at 0.12 m/s; same stopping distance. `REST_TIME` 0.35 -> 0.15 s, so the ball is ready to hit about 0.2 s sooner.
5. ~~Speed-dependent rails~~ Tried 2026-11-28 (75% back from a tap easing to 50% from a slam, plus a little grip along the rail) and reverted the same day: Casey felt the flat 70% bounce played better. Do not redo without asking.
6. ~~Seams and ramp edges~~ Done 2026-11-28: flat tile seams were already smooth (merged CSG floor, 0 mm hop at 12 m/s, now tested). The ramp crest is still a sharp edge in the mesh, but `ball.gd` folds up to `CREST_HOLD_SPEED` 1.2 m/s of take-off speed back along the new floor (keeping the ball's speed), like a rounded crest: full desktop putt 14 -> 5 mm hop, 9 m/s 173 -> 27 mm, 12 m/s 348 -> 113 mm. Hard VR slams can still clear a rail off the crest. A real rounded crest in the mesh would need the slab mesh to support more than one plane per cell.

## Known issues and open questions

- Generator v1 (2026-11-28): par skews high (difficulty 1 is mostly par 3, 4 and 5 mostly par 5) because the planner never uses bank shots or rail grinds; tune `par_for` or the length ranges after Casey plays some. The planner and bot never use kickers on purpose, so kickers are only hazards. No narrow bridges, gap jumps or theme hazards yet (not in the tile kit). Open edges are only on plain straights and rooms. Holes are always indoor dungeon, tee facing north. Not tested on a headset: the VR Generate row and how long the thread + bot check feels (a few seconds on desktop).
- The test suite now takes about 47 s, 40 of it `test_generator` (bot runs and 60 generated holes). Run `run_tests.ps1 <name>` for quick checks while working on other systems.
- VR GUESS constants (grip pitch, face roll, stability, warp offset, walk speed, vignette, hit gain) need headset tuning.
- VR menus are untested on a headset. GUESSes: panel distances and sizes (`VR_PANEL_*`, `MENU_DISTANCE`, `MENU_DROP`), using the aim pose for the ray, putter-hand stick click as the menu button (easy to press by accident while walking? fallback idea: long-press B), Virtual Desktop reporting `menu_button` on the left controller.
- `--import` from the test runner hung once with Casey's editor open (the editor already refreshes the class cache, so plain runs worked).
- The CSG floor cannot take a PhysicsMaterial, so it is always friction 1 / bounce 0.
- The felt-sinking fix is a workaround for Jolt behaviour; watch for long-session roll changes.
- Desktop and VR fairness (real swing vs meter) is not addressed yet.
