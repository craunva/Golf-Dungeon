"""Cleans up a phone recording of a sound effect (Casey's own recordings).

    python -I tools/clean_recording.py IN.wav OUT.wav [--pre 0.015] [--tail 0.15] [--hp 90] [--gate 8] [--max 2.0] [--lp 0]

Plain Python 3, no packages. Steps: mix to mono, high-pass (rumble and
handling thumps, --hp Hz), trim from just before the first hit (--pre s) to
where the sound sinks back into the room noise (plus --tail s, faded out,
at most --max s long), a soft noise gate that pulls the hiss between hits
down (opens --gate dB over the measured noise floor), 2 ms fade in, peak
normalised to -1 dBFS, 48 kHz 16-bit mono WAV. --lp Hz adds a low-pass to
soften a bright, clicky recording.

m4a files from a phone: decode them to WAV first (Windows can, with its
built-in transcoder; see HANDOVER "Sound").
"""
import argparse, math, os, sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from make_sfx import read_wav, mono, resample, write, RATE   # noqa: E402


def highpass(s, hz):
    # 2nd-order Butterworth biquad.
    w = 2 * math.pi * hz / RATE
    c, sn = math.cos(w), math.sin(w)
    alpha = sn / math.sqrt(2)
    b0, b1, b2 = (1 + c) / 2, -(1 + c), (1 + c) / 2
    a0, a1, a2 = 1 + alpha, -2 * c, 1 - alpha
    b0, b1, b2, a1, a2 = b0 / a0, b1 / a0, b2 / a0, a1 / a0, a2 / a0
    out, x1, x2, y1, y2 = [], 0.0, 0.0, 0.0, 0.0
    for x in s:
        y = b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
        x2, x1, y2, y1 = x1, x, y1, y
        out.append(y)
    return out


def lowpass(s, hz):
    # 2nd-order Butterworth biquad (warms up bright clicks).
    w = 2 * math.pi * hz / RATE
    c, sn = math.cos(w), math.sin(w)
    alpha = sn / math.sqrt(2)
    b0, b1, b2 = (1 - c) / 2, 1 - c, (1 - c) / 2
    a0, a1, a2 = 1 + alpha, -2 * c, 1 - alpha
    b0, b1, b2, a1, a2 = b0 / a0, b1 / a0, b2 / a0, a1 / a0, a2 / a0
    out, x1, x2, y1, y2 = [], 0.0, 0.0, 0.0, 0.0
    for x in s:
        y = b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
        x2, x1, y2, y1 = x1, x, y1, y
        out.append(y)
    return out


def rms_db(seg):
    return 20 * math.log10(math.sqrt(sum(v * v for v in seg) / max(1, len(seg))) + 1e-12)


def clean(s, pre, tail, gate_db, max_len):
    w = int(0.02 * RATE)   # 20 ms frames
    frames = [rms_db(s[i:i + w]) for i in range(0, len(s) - w, w)]
    floor = sorted(frames)[len(frames) // 5]   # the quiet fifth: room noise
    loud = max(frames)
    on = floor + max(12.0, (loud - floor) * 0.4)
    first = next(i for i, f in enumerate(frames) if f > on)
    # End: the last frame clearly over the noise.
    last = max(i for i, f in enumerate(frames) if f > floor + gate_db)
    a = max(0, first * w - int(pre * RATE))
    b = min(len(s), (last + 1) * w + int(tail * RATE), a + int(max_len * RATE))
    s = s[a:b]
    # Soft gate: an envelope follower; under the threshold the gain falls with
    # the square of the level, so hiss between hits drops but decays stay smooth.
    thr = 10 ** ((floor + gate_db) / 20)
    att, rel = math.exp(-1 / (0.001 * RATE)), math.exp(-1 / (0.06 * RATE))
    env, g, gs = 0.0, 1.0, 1.0
    out = []
    gsm = math.exp(-1 / (0.01 * RATE))
    for v in s:
        x = abs(v)
        env = att * env + (1 - att) * x if x > env else rel * env + (1 - rel) * x
        g = 1.0 if env >= thr else (env / thr) ** 2
        gs = gsm * gs + (1 - gsm) * g
        out.append(v * gs)
    s = out
    n = len(s)
    fi, fo = int(0.002 * RATE), min(n, int(tail * RATE))
    for i in range(fi):
        s[i] *= i / fi
    for i in range(fo):
        s[n - fo + i] *= 0.5 + 0.5 * math.cos(math.pi * i / fo)
    pk = max(abs(v) for v in s)
    g = 10 ** (-1 / 20) / pk
    return [v * g for v in s], floor, loud, a / RATE, b / RATE


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("inp")
    ap.add_argument("out")
    ap.add_argument("--pre", type=float, default=0.015)
    ap.add_argument("--tail", type=float, default=0.15)
    ap.add_argument("--hp", type=float, default=90.0)
    ap.add_argument("--gate", type=float, default=8.0)
    ap.add_argument("--max", type=float, default=2.0)
    ap.add_argument("--lp", type=float, default=0.0, help="low-pass Hz (0 = off), softens bright clicks")
    a = ap.parse_args()
    fmt, raw = read_wav(a.inp)
    s, sr = mono(fmt, raw, 0, 1e9)
    s = highpass(resample(s, sr), a.hp)
    if a.lp > 0:
        s = lowpass(s, a.lp)
    s, floor, loud, t0, t1 = clean(s, a.pre, a.tail, a.gate, a.max)
    write(a.out, s)
    print("%s: kept %.2f-%.2f s (%.2f s), noise floor %.0f dB, loudest %.0f dB (%.0f dB over the noise)"
          % (os.path.basename(a.inp), t0, t1, t1 - t0, floor, loud, loud - floor))


if __name__ == "__main__":
    sys.exit(main())
