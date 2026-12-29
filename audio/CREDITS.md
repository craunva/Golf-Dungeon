# Sound credits

The recorded sound effects in `audio/sfx` are cut from the free Sonniss #GameAudioGDC bundles
(https://sonniss.com/gameaudiogdc). Licence (the bundle's `License - GDC Game Audio.pdf`, the same for
2024 and 2026): royalty-free, worldwide, unlimited projects, personal and commercial use, may be
modified, **no attribution required**. You may not resell the sounds on their own, claim authorship of
the original recordings, or use them to train AI.

`tools/make_sfx.py` cuts the files in the table from the bundles (start and end times are there).

Everything else that knocks, rolls, falls or breaks is our own, made in code by `tools/make_sounds.py`
(2026-12-29, no samples): `putt_*`, `wall_*`, `land_*`, `lip_*`, `roll_*`, `combat_knock`,
`topple`, `clack`, `turn`, `door`, `pop`, `snowball`, `anvil`, `hammer`, `plate`, and `boss_slam`,
`crumble`, `grind`. `combat_pour` and `combat_puff` are made by `tools/make_forge_sfx.py`.

| File | Bundle | Source file (folder / name) |
|---|---|---|
| boss_sweep | GDC 2026 | David Dumais Audio - Melee Weapons Sound Effects Pack 2 / SWSH_SWING IMPACTS Quick Heavy Weapon Swing To Thud Impact Var 01_DDUMAIS_MWP2.wav |
| boss_gale | GDC 2024 | Rescopic Sound - Distinct Whooshes / WHSH_Airy-Whoosh Wind Gust 11_RSCPC_DW.wav |
| boss_lift | GDC 2024 | Orbital Emitter - Cinematic Transitions for Editors Volume 2 / 112,StringsSectionRiser.wav |
| boss_catch | GDC 2026 | Epic Stock Media - Elemental Mutation Whooshes and Impacts / FIREWhsh_Whoosh Fire Deep Growl Monster Saturated Crisp 03_ESM_EMWI.wav |
| combat_mark | GDC 2026 | Epic Stock Media - Elemental Mutation Whooshes and Impacts / FIREWhsh_Whoosh Fire Deep Growl Monster Saturated Crisp 03_ESM_EMWI.wav |
| combat_hit | GDC 2026 | 344 Audio - Cinematic Fight Vol. 1 / FGHTImpt_4 x Punch, Body 02_344 Audio_Cinematic Fight Vol 1.wav |
| combat_bell | GDC 2024 | UberDuo - The Wood Stove Audio Prop Set / FIREMisc_Fire Crackling In A Woodstove_UberDuo_WOOD.wav |
| combat_wingbeat | GDC 2026 | Epic Stock Media - Fantasy Game 2 - Sound Kit for Enchanted Realms / CLOTHFlp_Action Inventory Open Flip Cloth Canvas Bag Slide Light 02_ESM_FG2.wav |
| combat_veer | GDC 2026 | Epic Stock Media - Synthesized Nature Loops and Sounds / WINDInt_Loop Weather Wind Whipping Constricted Flow Turbulent 01_ESM_SNLS.wav |
| combat_heal | GDC 2024 | Eiravaein Works - Flask / OBJCont_Flask,glass,figuredbottle,realcork,liquid,remove,squeak,slosh,alt4_EWKR.wav |
| combat_screech | GDC 2026 | InMotionAudio - The Death Whistle / CREAEthr_Aztec Death Whistle DryPitch12_IMA_Death Whistle Samples.wav |
| combat_gust | GDC 2026 | same file as combat_veer |

`cup_1`, `cup_2`, `cup_3` are Casey's own recordings of a ball dropping into a cup (2026-12-18, phone
m4a decoded with Windows' transcoder), cleaned with
`python -I tools/clean_recording.py IN.wav OUT.wav --lp 3000` (trim, rumble filter, soft noise gate,
3 kHz low-pass to soften the clicks; Casey picked these "warm" versions). Originals are kept on his PC
in `C:\Games\Sounds\Recordings`.

The `combat_*` sounds in the table were picked by Casey by ear (2026-12-24 and 25). `combat_gust` reuses one of those recordings, and `combat_horn` is our own code-made sound by Casey's choice.

The `boss_*` sounds in the table (the Mound-King, 2026-12-18) were picked by Claude by name and level, not yet by Casey's ear but for the sweep, which Casey chose over a code-made one (2026-12-29): alternates are in `C:\Games\Sounds\Audition\i_boss_*` (`1_` is the one in the game).
