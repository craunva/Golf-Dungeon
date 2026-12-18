# Sound credits

The recorded sound effects in `audio/sfx` are cut from the free Sonniss #GameAudioGDC bundles
(https://sonniss.com/gameaudiogdc). Licence (the bundle's `License - GDC Game Audio.pdf`, the same for
2024 and 2026): royalty-free, worldwide, unlimited projects, personal and commercial use, may be
modified, **no attribution required**. You may not resell the sounds on their own, claim authorship of
the original recordings, or use them to train AI.

`tools/make_sfx.py` makes every file from the bundles (start and end times are there). Casey picked
them by ear on 2026-12-17 from the audition folders in `C:\Games\Sounds\Audition`.

| File | Bundle | Source file (folder / name) |
|---|---|---|
| putt_1, putt_2, putt_3 | GDC 2024 | UberDuo - Game Night Audio Props / GAMEBoard_Chess, Contact, King Takes_UberDuo_Game.wav |
| wall_1, wall_2 | GDC 2024 | BluezoneCorp - Stone Impact / Bluezone_BC0297_stone_impact_015.wav |
| wall_3, wall_4 | GDC 2024 | BluezoneCorp - Stone Impact / Bluezone_BC0297_stone_impact_041.wav |
| land_1 | GDC 2024 | InMotionAudio - Wood / WOODImpt_Drops20_InMotionAudio_Wood.wav |
| land_2 | GDC 2024 | Sonic Bat - Videogame Foley Essentials Vol. II / SBvfe2_Medium Rock Dropping 011.wav |
| lip_1 | GDC 2024 | UberDuo - Game Night Audio Props / GAMEBoard_Dice, Contact, Die, Roll, On Table_UberDuo_Game.wav |
| lip_2 | GDC 2024 | UberDuo - Game Night Audio Props / GAMEBoard_Scrabble, Shotgun, Tiles, Drop_UberDuo_Game.wav |
| fall | GDC 2026 | Cinematic Sound Design - Ultra Transitions & Impacts / Woosh Sweep Slide Infographics Basic.wav |
| stinger_under | GDC 2026 | CB_Sounddesign - Applicable Sounds - Organic UI and Building Games SFX / UIMisc_Kalimba 3 Up_CB Sounddesign_APPlicable Sounds.wav |
| stinger_par | GDC 2026 | Cinematic Sound Design - Interface & Infographics / Interface Pop High Short.wav |
| stinger_over | GDC 2026 | Cinematic Sound Design - System & UI Feedback Elements / Interface Deny Low Fat Dark.wav |

`cup_1`, `cup_2`, `cup_3` are Casey's own recordings of a ball dropping into a cup (2026-12-18, phone
m4a decoded with Windows' transcoder), cleaned with
`python -I tools/clean_recording.py IN.wav OUT.wav --lp 3000` (trim, rumble filter, soft noise gate,
3 kHz low-pass to soften the clicks; Casey picked these "warm" versions). Originals are kept on his PC
in `C:\Games\Sounds\Recordings`.

The combat cues (`scripts/combat/combat_sound.gd`) are made in code.
