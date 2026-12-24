"""Cuts the game's sound effects out of the Sonniss GDC bundles.

Run on Casey's PC (plain Python 3, no packages):
    python -I tools/make_sfx.py [--src C:/Games/Sounds] [--out audio/sfx]

Each entry below takes a stretch of one bundle file, mixes it to mono,
resamples it to 48 kHz, fades its ends, normalises the peak and writes a
16-bit WAV. audio/CREDITS.md lists the same sources. Rerunning overwrites
the WAVs in audio/sfx.
"""
import argparse, array, math, os, struct, sys

B24 = "Sonniss.com - GDC 2024 - Game Audio Bundle"
B26 = "Sonniss.com-GDC2026-GameAudioBundle"

# name: (bundle, path in bundle, start s, end s, fade-out s, peak dBFS[, extras])
# extras: speed (under 1 plays it slower and lower), lowcut (Hz: takes out rumble
# small speakers can't play), drive (dB pushed into a soft limit: evens out spikes)
CUTS = {
    # Putter: wooden chess pieces knocking, three separate knocks.
    "putt_1": (B24, "UberDuo - Game Night Audio Props/GAMEBoard_Chess, Contact, King Takes_UberDuo_Game.wav", 0.080, 0.330, 0.12, -1.0),
    "putt_2": (B24, "UberDuo - Game Night Audio Props/GAMEBoard_Chess, Contact, King Takes_UberDuo_Game.wav", 0.900, 1.130, 0.10, -1.0),
    "putt_3": (B24, "UberDuo - Game Night Audio Props/GAMEBoard_Chess, Contact, King Takes_UberDuo_Game.wav", 1.985, 2.230, 0.12, -1.0),
    # Wall / rail: single stone knocks.
    "wall_1": (B24, "BluezoneCorp - Stone Impact/Bluezone_BC0297_stone_impact_015.wav", 0.000, 0.105, 0.05, -1.0),
    "wall_2": (B24, "BluezoneCorp - Stone Impact/Bluezone_BC0297_stone_impact_015.wav", 0.262, 0.335, 0.035, -1.0),
    "wall_3": (B24, "BluezoneCorp - Stone Impact/Bluezone_BC0297_stone_impact_041.wav", 0.326, 0.388, 0.03, -1.0),
    "wall_4": (B24, "BluezoneCorp - Stone Impact/Bluezone_BC0297_stone_impact_041.wav", 0.000, 0.105, 0.05, -1.0),
    # Landing after a hop: a wood drop and a small rock tick.
    "land_1": (B24, "InMotionAudio - Wood/WOODImpt_Drops20_InMotionAudio_Wood.wav", 0.040, 0.200, 0.08, -1.0),
    "land_2": (B24, "Sonic Bat - Videogame Foley Essentials Vol. II/SBvfe2_Medium Rock Dropping 011.wav", 0.000, 0.180, 0.10, -1.0),
    # Cup: cup_1..3 are Casey's own recordings (tools/clean_recording.py), not made here.
    # Lip-out: quick rattles.
    "lip_1": (B24, "UberDuo - Game Night Audio Props/GAMEBoard_Dice, Contact, Die, Roll, On Table_UberDuo_Game.wav", 0.125, 0.420, 0.12, -1.0),
    "lip_2": (B24, "UberDuo - Game Night Audio Props/GAMEBoard_Scrabble, Shotgun, Tiles, Drop_UberDuo_Game.wav", 0.180, 0.560, 0.15, -1.0),
    # Ball off the course (Casey picked this one).
    "fall": (B26, "Cinematic Sound Design - Ultra Transitions & Impacts/Woosh Sweep Slide Infographics Basic.wav", 0.0, 0.50, 0.12, -1.0),
    # Hole finished.
    "stinger_under": (B26, "CB_Sounddesign - Applicable Sounds - Organic UI and Building Games SFX/UIMisc_Kalimba 3 Up_CB Sounddesign_APPlicable Sounds.wav", 0.0, 0.55, 0.15, -1.0),
    "stinger_par": (B26, "Cinematic Sound Design - Interface & Infographics/Interface Pop High Short.wav", 0.0, 0.65, 0.2, -1.0),
    "stinger_over": (B26, "Cinematic Sound Design - System & UI Feedback Elements/Interface Deny Low Fat Dark.wav", 0.0, 0.74, 0.2, -1.0),
    # The Mound-King (boss step 6, 2026-12-18; picked by me, Casey to audition:
    # alternates in C:/Games/Sounds/Audition/i_boss_*). CombatSound plays these
    # in place of its code-made cues when the file is there.
    "boss_sweep": (B26, "David Dumais Audio - Melee Weapons Sound Effects Pack 2/SWSH_SWING IMPACTS Quick Heavy Weapon Swing To Thud Impact Var 01_DDUMAIS_MWP2.wav", 0.0, 0.75, 0.25, -2.0),
    "boss_gale": (B24, "Rescopic Sound - Distinct Whooshes/WHSH_Airy-Whoosh Wind Gust 11_RSCPC_DW.wav", 0.2, 4.3, 1.2, -2.0),
    "boss_slam": (B24, "BluezoneCorp - Modern Cinematic Impact/Bluezone_BC0294_modern_cinematic_impact_boom_003.wav", 0.0, 3.0, 1.2, -1.0),
    "boss_crumble": (B24, "BluezoneCorp - Alien Tripod/Bluezone_BC0292_alien_tripod_debris_rock_collapse_earthquake_rumble_large_005.wav", 0.2, 3.2, 1.2, -2.0),
    "boss_lift": (B24, "Orbital Emitter - Cinematic Transitions for Editors Volume 2/112,StringsSectionRiser.wav", 3.0, 8.8, 1.6, -4.0),
    "boss_grind": (B26, "344 Audio - Extreme Winds Vol. 1/METLFric_Large Metal Box, Drag, Geofon_344 Audio_Extreme Winds Vol 1.wav", 2.0, 4.6, 0.6, -2.0),
    "boss_catch": (B26, "Epic Stock Media - Elemental Mutation Whooshes and Impacts/FIREWhsh_Whoosh Fire Deep Growl Monster Saturated Crisp 03_ESM_EMWI.wav", 0.0, 2.0, 0.7, -3.0),
    # The rest of combat (2026-12-24, Casey: swap the code-made cues for the
    # library; picked by name and measured shape, Casey to audition).
    "combat_mark": (B26, "Epic Stock Media - Elemental Mutation Whooshes and Impacts/FIREWhsh_Whoosh Fire Deep Growl Monster Saturated Crisp 03_ESM_EMWI.wav", 0.08, 1.30, 0.7, -3.0, {"speed": 0.95, "lowcut": 260, "drive": 5}),
    "combat_hit": (B26, "344 Audio - Cinematic Fight Vol. 1/FGHTImpt_4 x Punch, Body 02_344 Audio_Cinematic Fight Vol 1.wav", 0.12, 0.55, 0.2, -1.5, {"drive": 4}),
    "combat_knock": (B24, "Mechanical Wave - Cardboard and Paper/OBJPack_Big Cardboard Box Impact_ 02_MWSFX_CDAP.wav", 0.0, 0.62, 0.15, -2.0),
    "combat_heal": (B26, "Cinematic Sound Design - User Interface/Interface Plucks Happy.wav", 0.0, 0.84, 0.3, -3.0, {"drive": 2}),
    "combat_turn": (B26, "CB_Sounddesign - Applicable Sounds - Organic UI and Building Games SFX/UIMisc_Xylophone Ringtone 2_CB Sounddesign_APPlicable Sounds.wav", 0.0, 0.95, 0.35, -2.0, {"drive": 7}),
    "combat_hurry": (B26, "344 Audio - Antique Clocks/CLOCKTick_You're Running Late _344 Audio_Antique Clocks.wav", 0.0, 1.62, 0.15, -1.0, {"drive": 16}),
    "combat_bell": (B24, "Mechanical Wave - Sound Effects Collection/BELLHand_Metallic Bell_ 22_MWSFX_SEC.wav", 0.04, 1.40, 0.8, -3.0, {"drive": 6}),
    "combat_snowball": (B26, "InMotionAudio - Foley T-Shirt/FOLYClth_SinglePats04_InMotionAudio_FoleyT-Shirt.wav", 0.05, 0.50, 0.2, -2.0),
    "combat_clack": (B26, "344 Audio - Historical Weapons Vol. 2/WEAPBlnt_Spear And Stick Impact, Wooden MKH 2_344 Audio_Medieval Weapons Vol 2.wav", 0.68, 0.98, 0.15, -1.0, {"drive": 3}),
    "combat_door": (B24, "Rogue Waves - Creaking Door/DOORCreak_Wooden Door, Door Slams, Impacts, 3_RogueWaves_CreakingDoor.wav", 0.0, 0.60, 0.3, -1.0),
    "combat_pop": (B26, "InMotionAudio - Christmas Cracker/OBJMisc_CrackerPull_WithBang_Effected_03_InMotionAudio_ChristmasCracker.wav", 0.0, 0.45, 0.2, -2.0, {"drive": 2}),
    "combat_gust": (B26, "344 Audio - Elemental Palette Designed Vol. 1/WINDDsgn_Wind, Rush, Whoosh, Long x5 01_344 Audio_Elemental Palette Designed Vol 1.wav", 0.0, 1.04, 0.45, -2.0, {"drive": 4}),
    "combat_wingbeat": (B24, "Rescopic Sound - Distinct Whooshes/WHSH_Deviant-Whoosh Flabby Slow 09_RSCPC_DW.wav", 1.05, 3.05, 0.6, -7.0),
    "combat_screech": (B24, "Jake Fielding - Red Kite/BIRDPrey_Red Kite Call, Screech, Bird of Prey, Hawk,_Jake Fielding_Red Kite_02.wav", 0.14, 1.75, 0.6, -3.0, {"speed": 0.62, "drive": 2}),
    "combat_veer": (B24, "Rescopic Sound - Distinct Whooshes/WHSH_Watery-Whoosh FIzzy Fast 03_RSCPC_DW.wav", 0.55, 2.30, 0.7, -3.0),
    "combat_horn": (B24, "Mechanical Wave - Cinematic Feel/DSGNBram_Cinematic Horn_MWSFX_CF 05.wav", 4.40, 6.70, 1.4, -5.0),
}

RATE = 48000


def read_wav(path):
    with open(path, "rb") as f:
        head = f.read(12)
        assert head[:4] == b"RIFF" and head[8:12] == b"WAVE", path
        fmt = None
        while True:
            h = f.read(8)
            if len(h) < 8:
                raise ValueError("no data chunk: " + path)
            cid, size = h[:4], struct.unpack("<I", h[4:])[0]
            if cid == b"fmt ":
                b = f.read(size)
                tag, ch, sr, _, _, bits = struct.unpack("<HHIIHH", b[:16])
                if tag == 0xFFFE:
                    tag = struct.unpack("<H", b[24:26])[0]
                fmt = (tag, ch, sr, bits)
                if size & 1:
                    f.read(1)
            elif cid == b"data":
                return fmt, f.read(size)
            else:
                f.seek(size + (size & 1), 1)


def mono(fmt, raw, start, end):
    tag, ch, sr, bits = fmt
    bps = bits // 8
    frame = bps * ch
    a, b = int(start * sr), int(end * sr)
    raw = raw[a * frame:b * frame]
    n = len(raw) // frame
    if tag == 3 and bits == 32:
        vals = array.array("f"); vals.frombytes(raw[:n * frame])
    elif bits == 16:
        vals = array.array("h"); vals.frombytes(raw[:n * frame]); vals = [v / 32768 for v in vals]
    elif bits == 24:
        vals = [int.from_bytes(raw[i:i + 3], "little", signed=True) / 8388608 for i in range(0, n * frame, 3)]
    elif bits == 32:
        vals = array.array("i"); vals.frombytes(raw[:n * frame]); vals = [v / 2147483648 for v in vals]
    else:
        raise ValueError("unsupported format %s" % (fmt,))
    return [sum(vals[i * ch:(i + 1) * ch]) / ch for i in range(n)], sr


def resample(s, sr):
    if sr == RATE:
        return s
    if sr % RATE == 0:
        k = sr // RATE   # box filter then decimate
        return [sum(s[i:i + k]) / k for i in range(0, len(s) - k + 1, k)]
    out, step, i = [], sr / RATE, 0.0
    while i < len(s) - 1:
        j = int(i); t = i - j
        out.append(s[j] * (1 - t) + s[j + 1] * t)
        i += step
    return out


def tone(s, x):
    if "lowcut" in x:   # two one-pole high-passes
        a = 1.0 / (1.0 + 2 * math.pi * x["lowcut"] / RATE)
        for _ in range(2):
            y = last = 0.0
            for i, v in enumerate(s):
                y = a * (y + v - last)
                last = v
                s[i] = y
    if "drive" in x:
        g = 10 ** (x["drive"] / 20) / max(1e-9, max(abs(v) for v in s))
        s = [math.tanh(v * g) for v in s]
    return s


def shape(s, fade_out, peak_db):
    n = len(s)
    fi = int(0.002 * RATE)
    fo = min(n, int(fade_out * RATE))
    for i in range(min(fi, n)):
        s[i] *= i / fi
    for i in range(fo):
        s[n - fo + i] *= 0.5 + 0.5 * math.cos(math.pi * i / fo)
    pk = max(1e-9, max(abs(v) for v in s))
    g = 10 ** (peak_db / 20) / pk
    return [max(-1.0, min(1.0, v * g)) for v in s]


def write(path, s):
    data = array.array("h", (int(round(v * 32767)) for v in s)).tobytes()
    with open(path, "wb") as f:
        f.write(b"RIFF" + struct.pack("<I", 36 + len(data)) + b"WAVE")
        f.write(b"fmt " + struct.pack("<IHHIIHH", 16, 1, 1, RATE, RATE * 2, 2, 16))
        f.write(b"data" + struct.pack("<I", len(data)) + data)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--src", default="C:/Games/Sounds")
    ap.add_argument("--out", default=os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "audio", "sfx"))
    ap.add_argument("--only", default="", help="only names that start with this")
    args = ap.parse_args()
    os.makedirs(args.out, exist_ok=True)
    total = 0
    for name, (bundle, rel, a, b, fo, pk, *extra) in CUTS.items():
        if args.only and not name.startswith(args.only):
            continue
        fmt, raw = read_wav(os.path.join(args.src, bundle, rel))
        s, sr = mono(fmt, raw, a, b)
        x = extra[0] if extra else {}
        s = shape(tone(resample(s, int(sr * x.get("speed", 1.0))), x), fo, pk)
        path = os.path.join(args.out, name + ".wav")
        write(path, s)
        total += os.path.getsize(path)
        print("%-14s %5.2f s" % (name, len(s) / RATE))
    print("total %.0f KB" % (total / 1024))


if __name__ == "__main__":
    sys.exit(main())
