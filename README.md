# Golf Dungeon (prototype)

3D mini golf in Godot 4.6 that runs on desktop (mouse and keyboard) and in VR (OpenXR, putter held in hand). One test hole, par 2.

![Desktop view](docs/desktop.png)

## Run it

1. Open the folder in Godot 4.6 (standard build, not .NET) and press Play.
2. With a headset connected and an OpenXR runtime active (SteamVR, Meta Quest Link, WMR), it starts in VR. Otherwise it starts in desktop mode.
3. To force desktop mode with a headset plugged in, add `--desktop` under Project > Project Settings > Editor > Run > Main Run Args, or run `godot --path . -- --desktop`.

## Controls

**Desktop**
- Left mouse: press, drag toward you to fill the power meter (the putter draws back with it), release to putt. Esc cancels.
- Right-drag or A/D (arrow keys): aim. The camera orbits the ball.
- Mouse wheel: zoom. R: reset the hole.

**VR** (right-handed by default)
- Swing the putter. The ball leaves at the head's speed x 1.25, in the direction of the swing.
- Left trigger: jump beside the ball, side-on to the cup.
- Right thumbstick left/right: 30 degree snap turn.
- B / Y: reset the hole.
- Squeeze both grips: swap the putter to the other hand.

## How it works

| File | What it does |
|---|---|
| `scripts/main.gd` | Builds the hole, spawns the ball, picks VR or desktop, keeps score and the HUD |
| `scripts/hole_data.gd` | A hole as plain data (tee, cup, floor rects, obstacles, par). The future random generator and map designer output this |
| `scripts/hole_builder.gd` | Turns `HoleData` into geometry. The floor is CSG so the cup is a real hole the ball drops into |
| `scripts/ball.gd` | Real size and mass golf ball (42.7 mm, 45.9 g). Constant rolling resistance, rest detection, out of bounds reset |
| `scripts/desktop_player.gd` | Orbit camera and pull-back putting |
| `scripts/putter_model.gd` | The putter mesh. The club is the player's only visible body in both modes, so cosmetic putters swap this |
| `scripts/vr_player.gd` | XR origin, controllers, putter model, swept hit test between putter head and ball |
| `tests/test_game.gd` | Headless test of putting, cup detection, stroke counting, reset and a simulated VR swing |

Physics notes:
- Jolt physics at 90 ticks per second (matches most headsets).
- Jolt caps spin at 47 rad/s by default. A real size ball rolling at 2 m/s spins at about 94 rad/s, so the cap is raised to 600 in project settings. Without it the ball brakes hard.
- The ball is frozen while at rest so contact jitter can't make it creep.
- `roll_resistance` on the ball (0.5 m/s^2) sets green speed: a 2 m/s putt rolls about 4 m.

## Tests

```
godot --headless --fixed-fps 90 --path . -s res://tests/test_game.gd
```

## Planned later

- Desktop: swing the club with the mouse instead of the power meter.
- Cosmetic putter customisation.

## Not tuned yet (needs a headset)

- Putter angle in the hand (`SHAFT_PITCH_DEG` in `vr_player.gd`) and length (0.85 m).
- Hit gain and whether to use the putter face direction instead of swing direction.
- Comfort options (smooth turn, vignette) and seated play.

## Development on Windows

- Headless tests: `C:\Games\Godot\Godot_v4.7.2-stable_win64_console.exe --headless --fixed-fps 90 --path . -s res://tests/test_game.gd`
- Claude drives the editor through the godot-ai addon (run, screenshot, simulated input, restart).
- After adding new `class_name` scripts from outside the editor, rescan the filesystem (godot-ai `filesystem_manage` scan) before running headless tests.
- `.claude/settings.local.json` is local to this PC and is not committed.
