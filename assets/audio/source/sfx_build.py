"""Premium cartoon sound effects for Hell Let Loose, synthesized and exported as OGG Vorbis.

Run from the repository root:  python assets/audio/source/sfx_build.py

Every sound is layered: a sharp transient (click, crack, slap), a body (thump, tone, buzz)
and a tail (room, sparkle, drip). Sounds the game plays often ship as round-robin sets
(`<id>_1.ogg`, `<id>_2.ogg`, ...) with different seeds, pitches and timings, and HllAudio
also nudges the pitch on every play, so no two footsteps, hits or notes sound the same.
Baby giggle and cry are cut from the recorded babble (assets/audio/voice/babble), so they
match the babies' voices. Fixed seeds: the output is reproducible.

Writes assets/audio/sfx/*.ogg and assets/audio/sfx/sfx.json (id -> variant count).
"""

from __future__ import annotations

import json
import subprocess
import sys
import tempfile
from pathlib import Path

import numpy as np
from scipy.signal import resample_poly

sys.path.insert(0, str(Path(__file__).parent))
from synth import (  # noqa: E402
    BELL,
    MARIMBA,
    MUSIC_BOX,
    SR,
    TOY_PIANO,
    bandpass,
    fade_edges,
    highpass,
    lowpass,
    mtof,
    reverb_ir,
    sat,
    sfx_defeat_sting,
    sfx_victory_sting,
    tvec,
    voice,
    write_wav,
)

OUT = Path(__file__).resolve().parent.parent / "sfx"
VOICE = Path(__file__).resolve().parent.parent / "voice"


# --- building blocks -------------------------------------------------------------------------


def place(parts: list[tuple[float, np.ndarray]], total: float | None = None) -> np.ndarray:
    end = max(int(at * SR) + len(sig) for at, sig in parts)
    out = np.zeros(int(total * SR) if total else end)
    for at, sig in parts:
        s = int(at * SR)
        n = min(len(sig), len(out) - s)
        if n > 0:
            out[s:s + n] += sig[:n]
    return out


def mix(*sigs: np.ndarray) -> np.ndarray:
    """Sum mono signals of any lengths, all starting at 0."""
    return place([(0.0, s) for s in sigs])


def sweep(f0: float, f1: float, dur: float, shape: float = 1.0) -> np.ndarray:
    """Sine with an exponential pitch glide (cartoon boings and drops)."""
    t = tvec(dur)
    k = (t / dur) ** shape
    f = f0 * (f1 / f0) ** k
    return np.sin(2 * np.pi * np.cumsum(f) / SR)


def env(dur: float, attack: float, decay: float) -> np.ndarray:
    t = tvec(dur)
    return np.minimum(t / max(attack, 1e-4), 1.0) * np.exp(-t * decay)


def noise(rng, dur: float) -> np.ndarray:
    return rng.standard_normal(len(tvec(dur)))


def thump(f0: float, f1: float, dur: float, decay: float) -> np.ndarray:
    return sweep(f0, f1, dur, 0.5) * env(dur, 0.001, decay)


def slap(rng, dur: float = 0.06, lo: float = 1800, hi: float = 7000, decay: float = 70) -> np.ndarray:
    return bandpass(noise(rng, dur), lo, hi) * env(dur, 0.0005, decay)


def click(freq: float = 3000, dur: float = 0.012) -> np.ndarray:
    t = tvec(dur)
    return np.sin(2 * np.pi * freq * t) * np.exp(-t * 400)


def ping(freq: float, dur: float, decay: float = 18) -> np.ndarray:
    return voice(freq, dur, [(1, 1.0, decay), (2.76, 0.35, decay * 2), (5.4, 0.15, decay * 3)], release=0.05)


def room(x: np.ndarray, seed: int, wet: float = 0.18, seconds: float = 0.45, bright: float = 6000,
         width: float = 0.6) -> np.ndarray:
    tail = int(seconds * SR)
    padded = np.concatenate([x, np.zeros(tail)])
    ir = reverb_ir(np.random.default_rng(seed), seconds, seconds / 4, bright)
    wetbuf = np.stack([np.fft.irfft(np.fft.rfft(padded) * np.fft.rfft(ir[c], n=len(padded)), n=len(padded))
                       for c in range(2)])
    dry = np.stack([padded, padded])
    mid = wetbuf.mean(axis=0, keepdims=True)
    wetbuf = mid + (wetbuf - mid) * width
    return dry * (1 - wet * 0.3) + wetbuf * wet


def buzz(f: np.ndarray, rng, rough: float = 0.4) -> np.ndarray:
    """Sawtooth from an instantaneous frequency track, with jitter (raspberries, toots)."""
    f = f * (1 + rough * 0.05 * lowpass(rng.standard_normal(len(f)), 40, 1))
    ph = np.cumsum(f) / SR
    return 2 * (ph - np.floor(ph + 0.5))


def stretch_pitch(x: np.ndarray, ratio: float) -> np.ndarray:
    """Resample (pitch and length together, like tape): ratio > 1 is higher and shorter."""
    idx = np.arange(0, len(x) - 1, ratio)
    return np.interp(idx, np.arange(len(x)), x)


# --- sounds: (rng, v) -> mono or stereo; v is the variant index ------------------------------


def s_ui_click(rng, v):
    f = [1700, 1900, 1550][v]
    x = mix(sweep(f * 1.6, f, 0.05) * env(0.05, 0.0005, 70), 0.35 * click(f * 2.4), 0.2 * slap(rng, 0.02, 3000, 9000, 220))
    return room(sat(x, 1.6), 11 + v, 0.08, 0.15)


def s_ui_confirm(rng, v):
    parts = [(0.0, voice(mtof(72), 0.09, MARIMBA, 0.12)), (0.07, voice(mtof(76), 0.09, MARIMBA, 0.12)),
             (0.14, voice(mtof(79), 0.12, MARIMBA, 0.2)), (0.14, voice(mtof(84), 0.25, MUSIC_BOX, 0.3) * 0.5),
             (0.0, click(4200) * 0.3)]
    sparkle = highpass(noise(rng, 0.5), 9000) * env(0.5, 0.05, 9) * 0.05
    return room(place(parts, 0.6) + np.pad(sparkle, (int(0.12 * SR), 0))[:int(0.6 * SR)], 12, 0.2, 0.4)


PENTA = [0, 2, 4, 7, 9]


def s_note_hit_perfect(rng, v):
    base = 84 + PENTA[v % 5]
    parts = [(0.0, voice(mtof(base), 0.4, BELL, 0.2)), (0.0, voice(mtof(base + 7), 0.4, BELL, 0.2) * 0.6),
             (0.035, voice(mtof(base + 12), 0.45, BELL, 0.25) * 0.45), (0.0, voice(mtof(base - 12), 0.08, TOY_PIANO, 0.1) * 0.7),
             (0.0, slap(rng, 0.03, 4000, 12000, 140) * 0.5)]
    x = place(parts, 0.8)
    x += highpass(noise(rng, 0.8), 8500) * env(0.8, 0.03, 12) * 0.1
    return room(sat(x * 0.7, 1.3), 13 + v, 0.25, 0.55)


def s_note_hit_good(rng, v):
    base = 79 + PENTA[v % 5]
    parts = [(0.0, voice(mtof(base), 0.3, BELL, 0.15)), (0.0, voice(mtof(base + 7), 0.3, BELL, 0.15) * 0.45),
             (0.0, click(3500) * 0.25)]
    return room(place(parts, 0.5) * 0.8, 14 + v, 0.2, 0.35)


def s_note_hit_ok(rng, v):
    x = mix(voice(mtof(69 + PENTA[v % 5]), 0.12, TOY_PIANO, 0.1) * 0.8, 0.2 * click(2500))
    return room(place([(0, x)], 0.3), 15 + v, 0.12, 0.2)


def s_note_miss(rng, v):
    t = tvec(0.42)
    f = mtof(55 - v) * (1 - 0.28 * (t / 0.42) ** 0.8)
    x = lowpass(buzz(f, rng, 0.3), 1400, 2) * env(0.42, 0.01, 4) * 0.6
    x += thump(140, 70, 0.42, 14) * 0.5
    return room(sat(x, 1.4), 16 + v, 0.12, 0.25)


def s_hit_light(rng, v):
    p = [1.0, 1.12, 0.9, 1.05][v]
    x = mix(slap(rng, 0.07, 1500 * p, 6500, 60) * 0.9, thump(220 * p, 90 * p, 0.12, 30) * 0.8)
    x = mix(x, sweep(900 * p, 300 * p, 0.05) * env(0.05, 0.0005, 60) * 0.35)
    return room(sat(np.pad(x, (0, 2000)), 2.0), 20 + v, 0.1, 0.2)


def s_hit_heavy(rng, v):
    p = [1.0, 0.9, 1.1][v]
    body = thump(120 * p, 38 * p, 0.38, 9) * 1.1
    crunch = bandpass(noise(rng, 0.18), 400, 3000) * env(0.18, 0.001, 22) * 0.7
    snap = slap(rng, 0.05, 2500, 9000, 90) * 0.8
    x = place([(0, snap), (0, crunch), (0.004, body)])
    return room(sat(x, 2.4), 24 + v, 0.16, 0.4, 4500)


def s_crit(rng, v):
    x = s_hit_heavy(rng, 0)[0]
    shine = place([(0.05, voice(mtof(96), 0.3, BELL, 0.3) * 0.5), (0.09, voice(mtof(103), 0.3, BELL, 0.3) * 0.35)])
    whistle = sweep(1200, 3800, 0.18, 1.2) * env(0.18, 0.02, 6) * 0.15
    return room(place([(0, x), (0, shine), (0.0, whistle)]), 27, 0.22, 0.5)


def s_heal(rng, v):
    parts = [(0.07 * i, voice(mtof(n), 0.4, BELL, 0.3) * (0.7 - 0.08 * i)) for i, n in enumerate([76, 79, 83, 88, 91])]
    shimmer = highpass(noise(rng, 1.0), 7000) * env(1.0, 0.25, 4) * 0.06
    return room(place(parts, 1.0) + shimmer, 30, 0.3, 0.6)


def s_status_apply(rng, v):
    t = tvec(0.45)
    f = 330 * (1 + 0.35 * np.sin(2 * np.pi * 11 * t) * np.exp(-t * 4))
    x = np.sin(2 * np.pi * np.cumsum(f) / SR) * env(0.45, 0.003, 6)
    x += np.sin(2 * np.pi * np.cumsum(f * 2.01) / SR) * env(0.45, 0.003, 9) * 0.3
    return room(mix(sat(x * 0.8, 1.3), 0.3 * click(2000)), 31, 0.18, 0.35)


def s_vase_wobble(rng, v):
    t = tvec(0.75)
    rattle = np.zeros_like(t)
    for k in range(7):
        at = 0.08 * k + rng.uniform(0, 0.03)
        hit = ping(rng.uniform(1700, 2600), 0.08, 40) * (0.6 - 0.06 * k)
        s = int(at * SR)
        n = min(len(hit), len(t) - s)
        rattle[s:s + n] += hit[:n]
    body = np.sin(2 * np.pi * 620 * t) * np.exp(-t * 5) * (0.5 + 0.5 * np.sin(2 * np.pi * 9 * t)) * 0.3
    return room(rattle + body, 32 + v, 0.18, 0.3)


def s_vase_crash(rng, v):
    crack = slap(rng, 0.03, 2500, 12000, 160) * 1.2
    thud = thump(160, 60, 0.25, 14) * 0.7
    shards = np.zeros(int(1.1 * SR))
    for _ in range(46):
        at = abs(rng.normal(0.08, 0.18))
        hit = ping(rng.uniform(2200, 7500), 0.05, rng.uniform(35, 80)) * rng.uniform(0.1, 0.45)
        s = int(min(at, 1.0) * SR)
        n = min(len(hit), len(shards) - s)
        shards[s:s + n] += hit[:n]
    x = place([(0, crack), (0, thud), (0.01, shards)])
    return room(sat(x, 1.5), 34, 0.22, 0.5)


def s_dog_bark(rng, v):
    p = [1.0, 1.15, 0.88][v]
    t = tvec(0.24)
    f = 420 * p * (1 + 0.6 * np.exp(-t * 30)) * (1 - 0.25 * t / 0.24)
    src = buzz(f, rng, 0.8) + 0.35 * noise(rng, 0.24)
    x = bandpass(src, 500, 2600) * env(0.24, 0.006, 10)
    x = 0.6 * x + 0.4 * bandpass(src, 1200 * p, 1800 * p) * env(0.24, 0.006, 12)
    return room(sat(x * 1.4, 2.0), 36 + v, 0.15, 0.3)


def s_cookie_crunch(rng, v):
    x = np.zeros(int(0.32 * SR))
    for _ in range(26 + 6 * v):
        at = rng.uniform(0, 0.22) ** 1.3
        g = bandpass(noise(rng, 0.012), rng.uniform(1500, 4000), 9000) * env(0.012, 0.0003, 300) * rng.uniform(0.3, 1)
        s = int(at * SR)
        x[s:s + len(g)] += g[:len(x) - s]
    x += thump(180, 90, 0.32, 20) * 0.35
    return room(sat(x, 1.6), 40 + v, 0.08, 0.15)


def s_footstep_soft(rng, v):
    p = [1.0, 0.92, 1.08, 0.97][v]
    pad = lowpass(noise(rng, 0.11), 700 * p, 2) * env(0.11, 0.004, 32) * 1.4
    knock = thump(130 * p, 80 * p, 0.09, 40) * 0.6
    rustle = bandpass(noise(rng, 0.09), 2500, 7000) * env(0.09, 0.01, 40) * 0.12
    return room(place([(0, pad), (0, knock), (0.012 * v, rustle)]), 44 + v, 0.06, 0.12)


def s_parent_alert(rng, v):
    stab = sum(voice(mtof(n), 0.18, [(h, 1 / h, 6 + h) for h in range(1, 9)], 0.1) for n in (62, 66, 69, 74)) * 0.3
    whistle = sweep(900, 2400, 0.25, 0.7) * env(0.25, 0.005, 4) * 0.35
    hit = mix(thump(150, 60, 0.3, 12) * 0.5, slap(rng, 0.04) * 0.4)
    return room(sat(place([(0, hit), (0, stab), (0.02, whistle)]), 1.6), 48, 0.2, 0.45)


def s_phase_whoosh(rng, v):
    dur = 0.9
    t = tvec(dur)
    n = noise(rng, dur)
    centre = 400 * (12 ** (t / dur))
    out = np.zeros_like(t)
    win = 2048
    for s in range(0, len(t), win // 2):
        seg = n[s:s + win]
        if len(seg) < 16:
            continue
        c = centre[min(s + win // 2, len(t) - 1)]
        f = bandpass(seg * np.hanning(len(seg)), c * 0.7, c * 1.4)
        out[s:s + len(f)] += f
    shape = np.sin(np.pi * t / dur) ** 1.5
    return room(out * shape * 1.4, 50, 0.25, 0.5, width=1.0)


def s_victory_sting(rng, v):
    return sfx_victory_sting(rng)


def s_defeat_sting(rng, v):
    return sfx_defeat_sting(rng)


# New systems -------------------------------------------------------------------------------


def s_diaper_splat(rng, v):
    p = [1.0, 0.85, 1.15][v]
    t = tvec(0.42)
    wet = lowpass(noise(rng, 0.42), 1200 * p, 2) * env(0.42, 0.002, 12)
    plop = thump(320 * p, 70 * p, 0.2, 18)
    drips = place([(0.16 + 0.06 * k, sweep(900 * p + 150 * k, 1700 * p, 0.04) * env(0.04, 0.001, 70) * 0.25) for k in range(3)])
    return room(sat(place([(0, wet * 1.2), (0, plop), (0, drips)]), 1.8), 60 + v, 0.12, 0.25)


def s_toot(rng, v):
    dur = [0.55, 0.32, 0.8, 0.22][v]
    t = tvec(dur)
    f = [92, 130, 75, 160][v] * (1 + 0.12 * np.sin(2 * np.pi * (6 + 3 * v) * t)) * (1 - 0.15 * t / dur)
    x = buzz(f, rng, 1.2)
    flutter = 0.65 + 0.35 * np.sin(2 * np.pi * (24 + 5 * v) * t)
    x = lowpass(x, 900, 2) * flutter * env(dur, 0.015, 2.5)
    x = fade_edges(x, 0.01, 0.06)
    return room(sat(x * 1.3, 2.2), 64 + v, 0.08, 0.2)


def s_unlock(rng, v):
    lock = place([(0, click(2600) * 0.8), (0.05, click(1800) * 0.6), (0.05, thump(400, 200, 0.06, 50) * 0.4)])
    fan = place([(0.1 + 0.08 * i, voice(mtof(n), 0.3, BELL, 0.3) * 0.6) for i, n in enumerate([72, 76, 79, 84])])
    sparkle = highpass(noise(rng, 1.0), 8000) * env(1.0, 0.3, 5) * 0.08
    return room(place([(0, lock), (0, fan), (0.1, sparkle)]), 68, 0.25, 0.6)


def s_craft_hammer(rng, v):
    p = [1.0, 1.07, 0.94][v]
    metal = sum(ping(f * p, 0.25, d) * a for f, d, a in ((1850, 14, 0.6), (2930, 22, 0.35), (4410, 30, 0.2)))
    knock = place([(0, slap(rng, 0.03, 1500, 8000, 120)), (0, thump(260, 120, 0.08, 40) * 0.6)])
    return room(sat(place([(0, knock), (0, metal)]), 1.5), 70 + v, 0.15, 0.3)


def s_craft_success(rng, v):
    parts = [(0.0, s_craft_hammer(rng, 0)[0] * 0.6)]
    parts += [(0.12 + 0.07 * i, voice(mtof(n), 0.18, MARIMBA, 0.2) * 0.7) for i, n in enumerate([79, 83, 86, 91])]
    parts += [(0.4, voice(mtof(96), 0.5, BELL, 0.4) * 0.4)]
    return room(place(parts), 73, 0.22, 0.5)


def s_craft_fail(rng, v):
    t = tvec(0.5)
    sputter = lowpass(noise(rng, 0.5), 2500, 1) * (np.sin(2 * np.pi * 18 * t) > 0) * env(0.5, 0.01, 5) * 0.6
    droop = sweep(600, 180, 0.5, 0.7) * env(0.5, 0.01, 4) * 0.4
    return room(place([(0, sputter), (0, droop), (0.42, thump(200, 90, 0.1, 30) * 0.5)]), 74, 0.12, 0.25)


# Boss moves.


def s_boss_telegraph(rng, v):
    t = tvec(0.9)
    f = 220 * (1 + 0.06 * np.sin(2 * np.pi * 7 * t))
    horn = sum(np.sin(2 * np.pi * np.cumsum(f * h) / SR) / h for h in range(1, 7)) * env(0.9, 0.04, 2.5) * 0.4
    flash = highpass(noise(rng, 0.2), 5000) * env(0.2, 0.001, 20) * 0.3
    return room(sat(place([(0, flash), (0, horn)]), 1.5), 80, 0.2, 0.5)


def s_boss_surge(rng, v):
    t = tvec(1.6)
    n = noise(rng, 1.6)
    rise = (lowpass(n, 500, 1) * (1 - (t / 1.6) ** 2) + lowpass(n, 2800, 1) * (t / 1.6) ** 2)
    rise = rise * np.minimum(t / 1.2, 1.0) ** 2 * 0.8
    rumble = sweep(45, 60, 1.6) * np.minimum(t / 1.0, 1.0) * 0.6
    crash = place([(1.2, s_hit_heavy(rng, 1)[0] * 1.1), (1.2, slap(rng, 0.4, 800, 9000, 8) * 0.6)])
    return room(sat(place([(0, rise), (0, rumble), (0, crash)]), 1.8), 81, 0.28, 0.9, 4000, 1.0)


def s_boss_phase(rng, v):
    gong = sum(ping(f, 2.0, d) * a for f, d, a in ((110, 1.2, 0.8), (167, 1.6, 0.5), (243, 2.2, 0.35), (391, 3.0, 0.2)))
    riser = sweep(200, 1600, 1.0, 1.5) * env(1.0, 0.6, 0.5) * 0.15
    hit = thump(90, 40, 0.5, 6) * 0.8
    return room(sat(place([(0, riser), (0.95, hit), (0.95, gong)]), 1.3), 82, 0.3, 1.2, 4000)


def s_boss_weak_open(rng, v):
    crack = place([(0.03 * k, slap(rng, 0.03, 3000, 12000, 120) * (1 - 0.2 * k)) for k in range(4)])
    tings = place([(0.1 + 0.05 * i, voice(mtof(n), 0.3, BELL, 0.3) * 0.5) for i, n in enumerate([88, 95, 100])])
    return room(place([(0, crack), (0, tings)]), 83, 0.22, 0.5)


def s_boss_defeat(rng, v):
    t = tvec(1.1)
    f = 260 * (1 - 0.7 * (t / 1.1) ** 0.7) * (1 + 0.05 * np.sin(2 * np.pi * 9 * t))
    deflate = lowpass(buzz(f, rng, 0.6), 2000, 2) * env(1.1, 0.01, 1.5) * 0.6
    poof = lowpass(noise(rng, 0.5), 1500, 1) * env(0.5, 0.02, 8) * 0.8
    return room(place([(0, deflate), (1.0, poof), (1.0, voice(mtof(84), 0.4, BELL, 0.3) * 0.4)]), 84, 0.25, 0.6)


# The eight fight types (battle sequences): a start cue and a hit set each.


def s_fight_rhythm_start(rng, v):
    return room(place([(0.07 * i, mix(thump(180 - 20 * i, 70, 0.12, 25), slap(rng, 0.04) * 0.4)) for i in range(4)]), 90, 0.15, 0.3)


def s_fight_rhythm_hit(rng, v):
    f = [1100, 1250, 980][v]
    return room(mix(ping(f, 0.08, 45), 0.4 * click(f * 2)), 91 + v, 0.1, 0.15)


def s_fight_chord_start(rng, v):
    strum = place([(0.025 * i, voice(mtof(n), 0.6, [(h, 1 / h, 4 + h) for h in range(1, 10)], 0.2) * 0.3)
                   for i, n in enumerate([55, 59, 62, 67, 71])])
    return room(strum, 94, 0.2, 0.5)


def s_fight_chord_hit(rng, v):
    root = [60, 65, 67][v]
    return room(place([(0.012 * i, voice(mtof(root + o), 0.25, [(h, 1 / h, 7 + 2 * h) for h in range(1, 8)], 0.1) * 0.35)
                       for i, o in enumerate((0, 4, 7))]), 95 + v, 0.15, 0.3)


def s_fight_crawl_start(rng, v):
    return room(place([(0.05 * i, s_footstep_soft(rng, i % 4)[0] * 0.8) for i in range(6)]), 98, 0.1, 0.2)


def s_fight_crawl_hit(rng, v):
    x = s_footstep_soft(rng, v)[0] * 0.9
    tap = click(1500 + 200 * v) * 0.2
    return room(place([(0, x), (0, tap)]), 99 + v, 0.05, 0.1)


def s_fight_dodge_start(rng, v):
    return s_phase_whoosh(rng, 0)[:, : int(0.6 * SR)] * np.linspace(1, 0.2, int(0.6 * SR))


def s_fight_dodge_hit(rng, v):
    t = tvec(0.22)
    x = bandpass(noise(rng, 0.22), 1500 + 900 * v, 7000) * np.sin(np.pi * t / 0.22) ** 2 * 0.9
    return room(x + sweep(700 + 100 * v, 2200, 0.22) * np.sin(np.pi * t / 0.22) * 0.12, 102 + v, 0.1, 0.15, width=1.0)


def s_fight_mash_start(rng, v):
    roll = place([(0.035 * i, mix(slap(rng, 0.05, 800, 6000, 60) * (0.4 + 0.04 * i), thump(200, 120, 0.05, 50) * 0.3)) for i in range(16)])
    return room(roll, 105, 0.12, 0.25)


def s_fight_mash_hit(rng, v):
    f = [600, 700, 540][v]
    return room(mix(sweep(f * 1.8, f, 0.06) * env(0.06, 0.0005, 50), 0.3 * click(3000)), 106 + v, 0.05, 0.1)


def s_fight_needle_start(rng, v):
    return room(sweep(800, 4200, 0.35, 1.4) * env(0.35, 0.01, 4) * 0.4 + ping(4200, 0.3, 10) * 0.3, 109, 0.25, 0.4)


def s_fight_needle_hit(rng, v):
    return room(mix(ping([3500, 4000, 3200][v], 0.15, 25) * 0.6, click(6000) * 0.2), 110 + v, 0.18, 0.25)


def s_fight_simon_start(rng, v):
    return room(place([(0.12 * i, voice(mtof(n), 0.1, MARIMBA, 0.1) * 0.6) for i, n in enumerate([72, 76, 79, 84])]), 113, 0.2, 0.35)


def s_fight_simon_hit(rng, v):
    return room(voice(mtof([72, 76, 79][v]), 0.16, [(1, 1, 6), (2, 0.4, 9), (3, 0.2, 12)], 0.08) * 0.7, 114 + v, 0.15, 0.25)


def s_fight_throw_start(rng, v):
    t = tvec(0.6)
    windup = sweep(300, 1400, 0.6, 1.8) * np.minimum(t / 0.5, 1) * 0.3
    spin = bandpass(noise(rng, 0.6), 1200, 5000) * (0.5 + 0.5 * np.sin(2 * np.pi * (6 + 14 * t) * t)) * np.minimum(t / 0.5, 1) * 0.3
    return room(windup + spin, 117, 0.15, 0.3)


def s_fight_throw_hit(rng, v):
    x = s_hit_light(rng, v)[0] * 0.8
    zip_ = sweep(1600, 500, 0.08) * env(0.08, 0.001, 30) * 0.3
    return room(place([(0, zip_), (0.05, x)]), 118 + v, 0.1, 0.2)


def babble_clip(emotion: str, n: int):
    """Baby giggle and cry: cut from the recorded babble so they match the babies' voices."""
    babies = ["baby_a", "baby_b", "baby_c", "baby_d"]

    def make(rng, v):
        src = VOICE / "babble" / babies[v % len(babies)] / f"{emotion}_{v % 3}.ogg"
        pcm = subprocess.run(["ffmpeg", "-hide_banner", "-loglevel", "error", "-i", str(src), "-f", "s16le", "-ac", "1",
                              "-ar", str(SR), "-"], capture_output=True, check=True).stdout
        return np.frombuffer(pcm, dtype=np.int16).astype(np.float64) / 32768.0

    return make, n


# id -> (function, variant count)
SFX: dict[str, tuple] = {
    "ui_click": (s_ui_click, 3),
    "ui_confirm": (s_ui_confirm, 1),
    "note_hit_perfect": (s_note_hit_perfect, 5),
    "note_hit_good": (s_note_hit_good, 5),
    "note_hit_ok": (s_note_hit_ok, 3),
    "note_miss": (s_note_miss, 3),
    "hit_light": (s_hit_light, 4),
    "hit_heavy": (s_hit_heavy, 3),
    "crit": (s_crit, 1),
    "heal": (s_heal, 1),
    "status_apply": (s_status_apply, 1),
    "baby_giggle": babble_clip("giggle", 4),
    "baby_cry": babble_clip("cry", 4),
    "vase_wobble": (s_vase_wobble, 2),
    "vase_crash": (s_vase_crash, 1),
    "dog_bark": (s_dog_bark, 3),
    "cookie_crunch": (s_cookie_crunch, 3),
    "footstep_soft": (s_footstep_soft, 4),
    "parent_alert": (s_parent_alert, 1),
    "victory_sting": (s_victory_sting, 1),
    "defeat_sting": (s_defeat_sting, 1),
    "phase_whoosh": (s_phase_whoosh, 1),
    "diaper_splat": (s_diaper_splat, 3),
    "toot": (s_toot, 4),
    "unlock": (s_unlock, 1),
    "craft_hammer": (s_craft_hammer, 3),
    "craft_success": (s_craft_success, 1),
    "craft_fail": (s_craft_fail, 1),
    "boss_telegraph": (s_boss_telegraph, 1),
    "boss_surge": (s_boss_surge, 1),
    "boss_phase": (s_boss_phase, 1),
    "boss_weak_open": (s_boss_weak_open, 1),
    "boss_defeat": (s_boss_defeat, 1),
}
for _kind in ("rhythm", "chord", "crawl", "dodge", "mash", "needle", "simon", "throw"):
    SFX[f"fight_{_kind}_start"] = (globals()[f"s_fight_{_kind}_start"], 1)
    SFX[f"fight_{_kind}_hit"] = (globals()[f"s_fight_{_kind}_hit"], 3)


def to_stereo(x: np.ndarray) -> np.ndarray:
    return x if x.ndim == 2 else np.stack([x, x])


def finish(x: np.ndarray, peak: float = 0.89) -> np.ndarray:
    x = to_stereo(np.asarray(x, dtype=np.float64))
    mag = np.max(np.abs(x), axis=0)
    idx = np.nonzero(mag > 0.002 * max(float(mag.max()), 1e-9))[0]
    end = int(idx[-1]) + 1 if len(idx) else x.shape[1]
    x = x[:, :end]
    fade = min(int(0.02 * SR), x.shape[1])
    x[:, -fade:] *= np.linspace(1, 0, fade)
    return x / max(float(np.max(np.abs(x))), 1e-9) * peak


def export(stereo: np.ndarray, out: Path) -> None:
    with tempfile.TemporaryDirectory() as tmp:
        wav = Path(tmp) / "x.wav"
        write_wav(wav, stereo)
        subprocess.run(["ffmpeg", "-hide_banner", "-loglevel", "error", "-y", "-i", str(wav), "-c:a", "libvorbis",
                        "-q:a", "6", str(out)], check=True, timeout=60)


def decoded_true_peak_db(path: Path) -> float:
    """True peak (4x oversampled) of the encoded file as the game decodes it."""
    pcm = subprocess.run(["ffmpeg", "-hide_banner", "-loglevel", "error", "-i", str(path), "-f", "f32le", "-ac", "2",
                          "-ar", str(SR), "-"], capture_output=True, check=True).stdout
    x = np.frombuffer(pcm, dtype=np.float32).reshape(-1, 2)
    up = resample_poly(x, 4, 1, axis=0)
    return float(20 * np.log10(np.abs(up).max() + 1e-9))


def export_under_ceiling(raw: np.ndarray, target: Path, ceiling_db: float = -0.5, peak: float = 0.89) -> None:
    """Vorbis overshoots a hot signal by up to 1.3 dB, so lower the pre-encode peak until the
    decoded file stays under `ceiling_db` dBTP. Quiet clips keep the standard 0.89."""
    for _ in range(8):
        export(finish(raw, peak), target)
        if decoded_true_peak_db(target) <= ceiling_db:
            return
        peak *= 10 ** (-0.5 / 20.0)
    raise SystemExit(f"{target.name}: cannot get under {ceiling_db} dBTP")


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    counts = {}
    for i, (name, (fn, n)) in enumerate(sorted(SFX.items())):
        for v in range(n):
            rng = np.random.default_rng(9000 + 31 * i + v)
            raw = fn(rng, v)
            target = OUT / (f"{name}.ogg" if n == 1 else f"{name}_{v + 1}.ogg")
            export_under_ceiling(raw, target)
        counts[name] = n
        print("wrote", name, n)
    (OUT / "sfx.json").write_text(json.dumps({"version": 1, "variants": counts}, indent=1) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
