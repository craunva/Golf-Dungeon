# Capture kit

Tools for trailer footage, store screenshots and devlog clips. They are in every PC build (`scripts/capture/capture_kit.gd`, autoload `CaptureKitRuntime`) and do nothing until you press one of their keys. They never change physics, scores or the rules. Off on Quest.

## Keys (any scene: holes, runs, the hub, the workshop)

| Key | What it does |
|---|---|
| F9 | Clean mode, three steps: **off**, **clean** (no help button, help panel, prompts such as "Tab: back to your ball" or "R: play again", and no mouse cursor; the hole, strokes and hearts stay), **bare** (no 2D HUD at all and no text over the cup: for capsule art and B-roll) |
| Shift+F9 | Brightness boost: off, x1.4, x2. Lifts the exposure so dark barrow shots read on a phone. In VR it brightens only the spectator window, never the headset |
| F10 | Photo camera: fly free from where the view is. F10 or Esc puts the game back exactly as it was |
| F11 | VR spectator window: smoothed first person, over the shoulder, off |
| F12 | Still: draws the current view again at 2160 px high (4K at 16:9), 3D only, no HUD, 4x MSAA |
| Shift+F12 | Screenshot of the window exactly as shown, HUD and all |

Files go to `%APPDATA%\Godot\app_userdata\Golf\captures\` (`golf_still_<date>.png`, `golf_shot_<date>.png`). The full path is printed and shown top left for 3 seconds.

## Photo camera (F10)

- WASD move, Q / E down and up, Shift 4x faster, Ctrl 4x slower, mouse look.
- Wheel: zoom (FOV 12 to 100). Ctrl+wheel: focus distance. Alt+wheel: blur (0 = no depth of field).
- F: focus on whatever is in the middle of the view (turns a little blur on if there was none).
- P: pause the game (the ball and enemies freeze, the camera still flies). Leaving the photo camera unpauses.
- The desktop player is switched off while you fly (no stray swings), and comes back where it was.
- In VR, F10 flies the spectator window's camera instead; the headset is untouched.

Shot recipe: line up a putt, F9 twice (bare), F10, fly low behind the ball, wheel in to about 35, F on the ball, Alt+wheel up a few clicks, F12.

## VR spectator window (F11)

While playing in the headset, F11 opens a second window (1280 x 720, resize it freely) with its own camera. The desktop mirror window still shows the raw headset view; capture the spectator window in OBS (Window Capture).
- **Smoothed first person**: follows the head with the shake taken out, horizon always level (no roll), FOV 80.
- **Over the shoulder**: behind and right of the head, looking ahead or at the ball when it is within 7 m.
- The comfort vignette and the little messages in front of the eyes are left out of it.
- It is one more render of the scene, so expect some cost on the PC. The keys work when either window has focus.
- The smoothing numbers (`FP_POS_RATE`, `FP_TURN_RATE`, `SHOULDER_*` in the script) are guesses until tried in the headset.

## Video

**Live play:** record the window with OBS (or Windows Game Bar, Win+Alt+R). Use clean mode, and for VR the spectator window.

**Scripted flythrough of a hole** (smooth, at a perfect 60 fps however slow the PC is), using Godot's Movie Maker:

```powershell
powershell -ExecutionPolicy Bypass -File tools/capture_flythrough.ps1 -Hole res://holes/crypt_sampler.json -Seconds 10
```

It opens the hole in a window, hides the HUD, flies from low behind the tee, up past the middle, to high beyond the cup looking down, and quits. Options: `-Size 3840x2160`, `-Out C:\clips\pass.avi` (MJPEG, large) or `-Out C:\clips\pass.png` (numbered PNG frames, lossless). Recording runs slower than real time; the clip plays at full speed.

By hand, the same thing is:

```powershell
C:\Games\Godot\Godot_v4.7.2-stable_win64_console.exe --path . --write-movie C:\clips\fly.avi --fixed-fps 60 -- --desktop --hole=res://holes/crypt_sampler.json --capture-fly=10
```

Movie Maker records at the project's viewport size (1152 x 648 unless changed); the script sets the size with a temporary `override.cfg` that it deletes afterwards. Movie Maker can also record ordinary play (leave out `--capture-fly`): every frame is kept, so it suits short gameplay clips with audio, but the game runs slowly while recording.

## For developers

- Nodes the clean mode fades: group `CaptureKit.GROUP_DEV` (`capture_dev`). Add help prompts and hints to it. Bare mode hides every `CanvasLayer` in the scene and group `capture_hud3d`.
- Things only the headset should see: visual layer `CaptureKit.HEADSET_LAYER` (layer 20).
- Visual check: `godot --path . -s res://tools/capture_shots.gd` saves a played, clean, bare and photo still. Test: `tests/test_capture.gd`.
