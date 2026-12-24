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
| boss_sweep | GDC 2026 | David Dumais Audio - Melee Weapons Sound Effects Pack 2 / SWSH_SWING IMPACTS Quick Heavy Weapon Swing To Thud Impact Var 01_DDUMAIS_MWP2.wav |
| boss_gale | GDC 2024 | Rescopic Sound - Distinct Whooshes / WHSH_Airy-Whoosh Wind Gust 11_RSCPC_DW.wav |
| boss_slam | GDC 2024 | BluezoneCorp - Modern Cinematic Impact / Bluezone_BC0294_modern_cinematic_impact_boom_003.wav |
| boss_crumble | GDC 2024 | BluezoneCorp - Alien Tripod / Bluezone_BC0292_alien_tripod_debris_rock_collapse_earthquake_rumble_large_005.wav |
| boss_lift | GDC 2024 | Orbital Emitter - Cinematic Transitions for Editors Volume 2 / 112,StringsSectionRiser.wav |
| boss_grind | GDC 2026 | 344 Audio - Extreme Winds Vol. 1 / METLFric_Large Metal Box, Drag, Geofon_344 Audio_Extreme Winds Vol 1.wav |
| boss_catch | GDC 2026 | Epic Stock Media - Elemental Mutation Whooshes and Impacts / FIREWhsh_Whoosh Fire Deep Growl Monster Saturated Crisp 03_ESM_EMWI.wav |
| combat_mark | GDC 2026 | Epic Stock Media - Elemental Mutation Whooshes and Impacts / FIREWhsh_Whoosh Fire Deep Growl Monster Saturated Crisp 03_ESM_EMWI.wav |
| combat_hit | GDC 2026 | 344 Audio - Cinematic Fight Vol. 1 / FGHTImpt_4 x Punch, Body 02_344 Audio_Cinematic Fight Vol 1.wav |

`cup_1`, `cup_2`, `cup_3` are Casey's own recordings of a ball dropping into a cup (2026-12-18, phone
m4a decoded with Windows' transcoder), cleaned with
`python -I tools/clean_recording.py IN.wav OUT.wav --lp 3000` (trim, rumble filter, soft noise gate,
3 kHz low-pass to soften the clicks; Casey picked these "warm" versions). Originals are kept on his PC
in `C:\Games\Sounds\Recordings`.

`combat_mark` and `combat_hit` are from the library (Casey liked them, 2026-12-24). The other `combat_*.wav` are our own code-made sounds, saved as files: Casey turned down the first library picks for them.

The `boss_*` sounds (the Mound-King, 2026-12-18) were picked by Claude by name and level, not yet by Casey's ear: alternates are in `C:\Games\Sounds\Audition\i_boss_*` (`1_` is the one in the game).
