# Golf Dungeon (prototype)

3D mini golf in Godot 4.7 that runs on desktop (mouse and keyboard) and in VR (OpenXR, putter held in hand). Holes are built from a modular dungeon tile kit and saved as JSON files in `holes/`.

![Test hole built from tiles](docs/tiles_test_hole_play.png)

## Run it

1. Open the folder in Godot 4.7 (standard build, not .NET) and press Play. A menu lists every hole file in `holes/` (and player-made ones in `user://holes/`) with a live preview; pick one to play it. Press M in a hole to come back to the menu.
2. With a headset connected and an OpenXR runtime active (SteamVR, Meta Quest Link, WMR), it starts in VR. Otherwise it starts in desktop mode. In VR the hole list floats in front of you with a turning model of the highlighted hole beside it: point with the right controller's laser and pull the trigger.
3. To skip the menu and go straight into a hole, add `--hole=res://holes/crypt_sampler.json` to the run args (or `godot --path . -- --hole=...`). The editor's run args do this already.
4. To look at a hole without playing it, run `tools/hole_preview.tscn` (1 to 9 pick a hole, A/D orbit, W/S tilt, Q/E zoom). It also shows validation errors and warnings.
5. To force desktop mode with a headset plugged in, add `--desktop` under Project > Project Settings > Editor > Run > Main Run Args, or run `godot --path . -- --desktop`.

## Controls

**Desktop**
- Mouse swing (default): hold the left mouse button, pull the mouse toward you to draw the putter back, then push it forward through the ball. The ball's speed comes from how fast the head is moving when it reaches the ball, through the same curve as the VR putter; a short backswing caps how hard you can push. A jerky push (jabbing or easing off just before the ball) turns the face up to 3 degrees, which you can switch off in the options. Let go before the head reaches the ball (or press Esc) to cancel.
- Drag meter (option): hold the left button, drag toward you to fill the power meter, release to putt (a full meter is 12 m/s, like the hardest VR swing).
- Right-drag or A/D (arrow keys): aim. The camera orbits the ball.
- Hold C or the middle mouse button: crouch to ball height and read the line.
- Tab: walk around (WASD or arrows, Shift to hurry, right-drag to look) to look at the hole from anywhere; Tab, Enter, Space or a click: back to your ball.
- After a putt the camera follows the ball (pulls back for jumps, closes in near the cup, briefly slows down for a near miss or lip-out, watches a fall from the edge).
- Every putt clicks: a soft tick for gentle putts up to a solid clack for hard ones. Hard hits give the camera a small nod.
- Slopes carry light stripes across them; the steeper the slope, the closer the stripes. Same on desktop and in VR.
- H or the "? Help" button (top right): shows the controls and the details the HUD leaves out (full scoreboard, enemies, news). The HUD card top left only shows hole, par, strokes, hearts, what clears the hole and whose turn it is.
- O: putting options (stroke mode, swing sensitivity, tempo wobble, camera kick, camera after a putt: follow (default) / stay at the ball / overhead / walk after it, aim line, ball, club, ghost body, sheet, helmet). When the ball stops you walk as your ghost from where you putted (the mouse looks around; "walk after it" starts the walk right after the hit); Tab, Space or a click takes you back to the ball. L toggles the aim line (off by default).
- Mouse wheel: zoom. R: reset the hole. M: back to the hole menu.
- V: replay your last putt from another angle (side, from the cup, chase, overhead). V again: next view, Space: from the start, Up/Down: slow motion, Esc: back. The game waits while you watch (except in a multiplayer match).

**VR** (right-handed by default)
- Swing the putter. The ball leaves at the head's speed x 1.25, in the direction of the swing.
Everything works with the putter hand alone:
- Putter-hand stick forward/back: walk the way that controller points (when it points down to putt, the way its top faces). Left/right: 30 degree snap turn.
- A (or X): jump beside the ball where it lies, side-on to the cup. The left trigger does this too.
- B (or Y): reset the hole.
- Look at your other wrist (raise it like a watch): the hole card shows hole, par, strokes, hearts and what clears the hole.
- Click the putter-hand stick: open the menu (Resume, Reset hole, Replay last putt, Comfort vignette, Swap putter hand, Choose another hole). Replay last putt plays it on a screen floating in front of you; A: next view, B: back. The putter is put away and the same hand gets a laser pointer; trigger picks, stick click closes. The left controller's menu button opens it too.
- Click the other stick: comfort vignette (darkened edges while moving) on/off.
- The other hand's stick walks in any direction, including sideways, relative to where that controller points.
- Squeeze both grips: swap the putter to the other hand.
- The club stretches or shrinks so its head always rests on the floor, however high you hold your hand (turn off with `AUTO_LENGTH`).
- Putter steadiness (`putter_stability`, 0 to 1), grip angle, walk speed, vignette size and warp distance are values at the top of `scripts/vr_player.gd`, marked GUESS until tuned on a headset.

**Hole workshop** (hole menu > "Hole workshop"; the hole stands on a stone bench as a model)
- On a PC without a headset everything works with mouse and keyboard (press H in the workshop for the list). Left click or drag uses the tool, right click picks a tile, object or selection up and the next click puts it down, right drag orbits, middle drag (or Shift + right drag) pans, the wheel zooms to the mouse. Keys 1-9, 0, -, = and \ pick the tools (point at a tool to read what it does and its key), Q / E turn (or size a brush), R / F change height, WASD pans, Home resets the view, Ctrl+Z / Y / S / C / V undo, redo, save, copy and paste, Delete removes the selection or the object under the mouse, M mirrors, P plays, Esc cancels (twice: main menu). The palette is clicked like any window; the naming page takes the real keyboard.
- Right grip on a tile or object: pick it up and carry it over the grid (green ghost fits, red is taken; a red drop goes back). While holding, the right stick turns it 90 degrees (left/right) or raises/lowers it a step (up/down).
- Grip on empty space: slide the hole. Both grips: pull apart to zoom, push together to shrink, twist to turn. Zoom snaps at 1:20, 1:5 and 1:1; letting go at life size plays the hole.
- Right trigger uses the tool picked on the left-wrist palette: Paint (drag the palette tile into empty cells; neighbours join, outside edges get rails; objects are placed at the tip, snapped to 0.25 m / 15 degrees unless Snap is off), Erase, Rails (flip the nearest edge between rail and open). The note under the tools says what the picked tool does; Undo, Redo, Save and Play are always at the bottom, and ? shows the controls.
- B: next tool. A: play at life size (the in-hole menu's "Back to workshop" returns). Left X: undo. Left Y: redo. Point at the palette and pull the trigger to click it (tabs: Tiles, Objects, Hole for name/par/chapter/new/generate, Open for editing or copying a hole file: press a section to fold it out, then a name to edit it).
- Small floor (palette, second tile): paints 0.25 m squares for intricate holes. Stick left/right sets the brush width (1 to 8 squares), up/down its height (0.125 m steps). Squares join each other and tiles at the same height and have no rails until you place them; a tile keeps its rail only where no square meets it. Erase removes squares under the brush. Edges over squares draws thin rails along the edges you drag across (start on a rail to rub rails out instead). Suggested par does not work on holes with small floor yet.
- Test ball: pull the trigger to pick up a test ball at the tip, let go to drop it, or flick to roll it. It rolls with the real game physics and leaves a trail on the model.
- Select: trigger-drag a box over the grid. Grip inside the box to move everything in it (stick left/right turns it 90 degrees, up/down raises it); Rails on the palette rails every open edge of the small floor in it; Copy on the palette puts a copy in your hand and each trigger pull stamps one down (grip or B stops); Delete removes it all.
- Slope: on small floor, pull the trigger near a point and lift or lower your hand to pull it up or down; points around it follow smoothly. Stick left/right sets the radius (0 to 4 m). Heights snap to 5 cm while Snap is on. Rises show as lighter moss.
- Shape: drag the trigger to draw any outline on the floor. Pull the trigger inside it and lift to raise it, with a flat top and a smooth skirt (stick sets the skirt width) or a dome (palette). Fill floor / Fill on ground fill the outline with small floor, flat or draped over what is there; squares on the outline are cut diagonally so the edge follows it at 45 degrees.
- Height (Objects page): "free" puts objects at your hand's height, even floating (5 cm steps while Snap is on); a thin line shows the floor below. The cup always sits on the floor.
- Cup (Objects page): place the hole anywhere on floor, not only as the Cup tile. It needs flat floor with the rim at least 10 cm from a rail or edge; the ghost turns red where it can't go.
- Bridge (Tiles page, after Small floor): paints small floor as a deck half a metre up, so floor can pass under it (it needs 25 cm clear underneath). The tools work on the bridge when the tip is near its height and on the floor below otherwise.
- Hole page: Rename opens a keyboard on the palette. Open page: Delete (press twice) removes a hole file. With the Ball tool and a test ball dropped, A plays from where the ball lies instead of the tee (reset goes back there).
- Smooth / Flatten: on small floor, hold the trigger and sweep. Flatten holds everything it passes at the height where you pressed (5 cm steps with Snap on), so ledges line up; Smooth evens out bumps and melts steps into slopes (Heights), and rounds blocky edges and fills notches with diagonal half squares (Round edges); both can be switched on the palette. Stick left/right sets the brush size.
- Par on hand-built holes is yours: set it with - / + on the Hole page (the test bot only rates random holes). Saving only refuses a hole with no tee (or two); no cup or no path are just notes.
- Desktop (for checks): left click/drag tool, right drag carries, Q/E turn, PgUp/PgDn height, wheel zoom, middle drag pans, Ctrl+Z/Y/S, P plays, Esc leaves.

### Multiplayer (online or the same network, 2-4 players)

- Main menu > Multiplayer. Online: one player types a room name (6 letters or numbers, or empty for a random one) and presses Host this room; the others type the same name and press Join this room.
- Without the internet: open "Same network (LAN)". One player presses Host on this network and the hall shows the IP address the others type (on the same PC use 127.0.0.1). Let the game through the Windows firewall when it asks.
- Everyone lands in the mead hall together, as ghosts. The guest stone there shows the room's name and who is in. Whatever the host picks starts for the whole room: the Continue stone, the campaign map, or Free play (single holes, random holes, 9-hole runs). Guests can look round, putt on the practice green and change their looks while they wait.
- Everyone putts at the same time; when every ball has stopped, the hole's enemies act. Other balls are shown in each player's colour with their name and do not collide with yours.
- M leaves the game (for a guest in the hall: the room). When the hole or run is finished the host presses Enter to take everyone back to the mead hall and pick again.
- Two windows on one PC from the command line: `godot --path . res://lobby.tscn -- --desktop --name=A --host` and `godot --path . res://lobby.tscn -- --desktop --name=B --join=127.0.0.1`.

### Enemies and hearts

- Every hole has hearts, and a hole can hold cardboard cutout enemies: place them in the hole workshop (Objects: Slime, Caster; turn them like any object) or let the generator add them (more of them later in the campaign; some random holes are built around a fight). The workshop's Hole page sets how the hole is cleared: hole out, or hole out or knock every enemy over.
- Cutouts never turn: they are flat boards that bounce the ball like a rail, so you can bank off them at an angle.
- Everyone putts at the same time (player phase). When every ball has stopped, the enemies act (enemy phase): any ball resting in a red zone loses a heart. Zones are marked before you putt, so you can always see the danger. A rolling ball is never hurt or pushed.
- The slime marks a circle round itself; the rune caster marks a circle round the healthiest golfer's ball. Hit a cardboard cutout with your ball to knock it over; its zone goes with it.
- You have 3 hearts. Falling into a trap (a spike pit, or a pit under a prank present) and reaching the stroke limit (par + 3) also cost a heart. Falling off the course, or being shoved off it by an enemy, only costs a stroke. At 0 you fall and leave a cairn with a white ring: a friend whose ball stops in the ring brings you back with 1 heart. Finishing under par gives a heart back.
- Solo: R starts the hole over. Co-op: at the end the host presses Enter (back to the mead hall, or play again after a wipe).

### 9-hole run

- Main menu: "9-hole run" with Easy (5 hearts), Normal (3) or Hard (1). In multiplayer the host picks it on the mead hall's campaign map ("Quick play") or in Free play.
- Nine random holes in a row, getting harder (difficulty 1 up to 5, more enemies later in the run). Your hearts carry from hole to hole; finishing a hole under par gives one back. There are no restarts: if everyone falls, the run is over.
- The nine holes sit side by side in one space, joined by stone walkways with a gold line. After each hole the next one opens by itself after 5 seconds (Enter: go now; in co-op the host's Enter): your ball waits on its tee. In VR walk there along the walkway (or press A to jump to the ball); on desktop you start walking from the cup (Tab or a click takes you straight to your ball). In co-op the 30 s last-golfer timer waits until you have reached your ball (you get 90 s to walk over). A golfer who fell while the others finished comes back for the next hole with 1 heart.
- At the end (or after a wipe) a scoreboard shows every hole, the totals against par and the hearts left. Enter or M goes back to the menu (co-op: the host's Enter goes back to the mead hall). M during a run leaves it.

## How it works

| File | What it does |
|---|---|
| `scripts/main.gd` | Builds the hole, spawns the ball, picks VR or desktop, keeps score and the HUD |
| `scripts/hole_data.gd` | A hole as data: tiles, objects, open edges, par, theme. Loads and saves versioned JSON (strict loader with a size cap) |
| `scripts/tiles/tile_catalog.gd` | The logical tile kit: footprint, floor shape and sockets for each tile, plus grid and rotation helpers |
| `scripts/tiles/hole_layout.gd` | Works out how placed tiles join: world sockets, links, which edges get rails, open drops |
| `scripts/tiles/hole_validator.gd` | One tee, a cup, no overlaps, a fairway path from tee to cup; warns about open edges |
| `scripts/hole_builder.gd` | Turns `HoleData` into geometry. All tile floors go into one CSG combiner, so collision is one merged mesh (no seams) and the cup is a real hole |
| `scripts/themes/hole_theme.gd` | The look: palette materials, torches, sky/fog/lighting. Dungeon ("cozy crypt") is the only theme so far |
| `scripts/hole_menu.gd` | Start menu (`menu.tscn`, the main scene): lists hole files, previews the highlighted one, loads the pick. Desktop panel or VR panel + tabletop model |
| `scripts/vr_panel.gd` | A 2D UI on a floating quad in VR (SubViewport); turns pointer hits into mouse events |
| `scripts/vr_pointer.gd` | VR laser pointer on a controller's aim pose: trigger clicks, stick scrolls |
| `scripts/ui_style.gd` | Shared menu look (panel frame, labels, buttons) |
| `tools/vr_screenshot.gd` | Renders the VR menus from a standing eye without a headset |
| `tools/hole_preview.gd` | Overview camera for any hole file |
| `tools/screenshot.gd` | Renders a scene and saves a PNG (used for the docs screenshots) |
| `scripts/ball.gd` | Real size and mass golf ball (42.7 mm, 45.9 g). Constant rolling resistance, rest detection, out of bounds reset |
| `scripts/desktop_player.gd` | Orbit camera, mouse swing (or drag meter), crouch to read, follow cam, putting options |
| `scripts/putter_model.gd` | The putter mesh. The club is the player's only visible body in both modes, so the club looks (`STYLES`) are made here |
| `scripts/vr_player.gd` | XR origin, controllers, putter model, swept hit test between putter head and ball |
| `tests/test_game.gd` | Headless test of putting, cup detection, stroke counting, reset and a simulated VR swing |
| `tests/test_lab.gd` | Physics Lab hole: grinding round curved rails, jumping off the kicker, pillar bounce |
| `tests/test_cup.gd` | Cup lip: clean drops, rattles, lip-outs and skims at the test hole's cup |
| `tests/test_physics.gd` | Ball physics: roll-out distance, rail rebounds head-on and at angles (always reflect, never gain speed, no hop) |
| `tests/test_holes.gd` | Hole format, loader, validator and tile tests, plus ramp climbing and falling off an open edge |

Physics notes:
- Jolt physics at 90 ticks per second (matches most headsets).
- Jolt caps spin at 47 rad/s by default. A real size ball rolling at 2 m/s spins at about 94 rad/s, so the cap is raised to 600 in project settings. Without it the ball brakes hard.
- The ball is frozen while at rest so contact jitter can't make it creep.
- All ball feel numbers live in `scripts/ball_physics.gd` (roll-out, max putt speed, wall bounce and friction, floor). Tune there, then run `tests/test_physics.gd`.
- Rolling resistance is a constant 0.75 m/s^2 deceleration: a 1 m/s putt rolls about 0.65 m, 2 m/s about 2.5 m, a full 4 m/s putt about 9.5 m.
- Jolt adds the two materials' bounce together (clamped to 1) and takes the lower friction, so the ball's own material is bounce 0, friction 1 and the surface decides.
- Rails return 70% of the speed going into them and have no friction (friction made a spinning ball hop off the rail).
- Jolt lets a resting ball sink a few hundredths of a millimetre into the felt on every roll and never pushes it back, and the drag grows with it. The ball lifts itself back onto the surface each step, and `test_physics.gd` checks that stroke 30 rolls as far as stroke 1.
- Rolling resistance is the same on ramps as on flat felt. The ball only counts as stopped on flat ground, so a soft putt up a ramp always rolls back down. Ramps slope over their first cell (14°) and then level out, and a ball rolling uphill feels 70% of gravity (`RAMP_CLIMB_GRAVITY`), so cresting the sampler ramp from just before its foot takes about 3.3 m/s.
- Jolt ignores bounce below `bounce_velocity_threshold`, 1 m/s by default, which made slow balls slide along rails. Project settings lower it to 0.05 m/s.

![Hole menu](docs/menu.png)

![VR hole menu](docs/vr_menu.png)

## Tile kit and hole files

![Crypt sampler hole](docs/tiles_crypt_sampler.png)

- Grid: 2 m x 2 m cells, heights in 0.5 m steps. Directions: n = -Z, e = +X, s = +Z, w = -X. Rotation `r` is degrees around +Y, so `r: 90` turns a tile's north edge to face west.
- Tiles: `tee`, `cup`, `straight`, `corner` (with a 45 degree bank block in the outer corner), `curve` (turns round a quarter-circle rail), `t_junction`, `cross`, `dead_end`, `plaza` (open floor; tile several into a room) and `ramp` (1 x 2 cells, up one step: slope in the first cell, flat landing in the second).
- Each tile edge has a socket: open (fairway continues) or wall. Two open sockets join when they face each other at the same height. Any edge that does not join gets a 15 cm stone rail automatically.
- `open_edges` lists edges that should have no rail, so the ball can fall off there (hard holes). `rails` (version 2) lists edges that always get a rail, even where two tiles join. Falling 2 m below the lowest floor costs one stroke and puts the ball back where it was hit from.
- Objects sit on top of tiles: `block` (stone bumper, `params.size` and `params.offset` in metres), `kicker` (jump wedge, `params.size` = [width, height, run]), `pillar` (round post, `params.radius`) and `torch` (decor with a light; at most 3 lights per hole for Quest 2).
- A theme only changes the look, never collision, so any hole can switch themes.

```json
{
  "format": "golfdungeon.hole", "version": 3, "name": "Test Hole", "theme": "dungeon", "enclosure": "indoor", "par": 2,
  "tiles": [
    {"t":"tee","x":0,"y":0,"z":0,"r":0},
    {"t":"straight","x":0,"y":0,"z":-1,"r":0},
    {"t":"cup","x":0,"y":0,"z":-2,"r":0}
  ],
  "objects": [{"type":"block","x":0,"y":0,"z":-1,"r":0,"params":{"offset":[0.45,-0.4],"size":[0.7,0.12,0.3]}}],
  "open_edges": [{"x":0,"y":0,"z":-1,"d":"e"}]
}
```

## Tests

Run every suite with one command (prints PASS/FAIL per suite, exits 1 on any failure):

```
powershell -ExecutionPolicy Bypass -File tools/run_tests.ps1
```

Or one suite directly: `godot --headless --fixed-fps 90 --path . -s res://tests/test_game.gd`. See `HANDOVER.md` for what each suite covers.

## Planned later

- Desktop putting: gamepad swing and rumble, replays (milestones 2-4), see the "Desktop putting feel" doc.

## Not tuned yet (needs a headset)

- Putter angle in the hand (`SHAFT_PITCH_DEG` in `vr_player.gd`) and length (0.85 m).
- Hit gain and whether to use the putter face direction instead of swing direction.
- Comfort options (smooth turn, vignette) and seated play.

## Development on Windows

- Headless tests: `C:\Games\Godot\Godot_v4.7.2-stable_win64_console.exe --headless --fixed-fps 90 --path . -s res://tests/test_game.gd` (and the same with `test_holes.gd`)
- Claude drives the editor through the godot-ai addon (run, screenshot, simulated input, restart).
- After adding new `class_name` scripts from outside the editor, rescan the filesystem (godot-ai `filesystem_manage` scan) before running headless tests.
- `.claude/settings.local.json` is local to this PC and is not committed.
