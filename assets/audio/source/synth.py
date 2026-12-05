"""Original music and sound-effect generator for Hell Let Loose.

Run from the repository root:  python assets/audio/source/synth.py

Everything is synthesized from oscillators, noise and filters with fixed seeds,
so the output is byte-for-byte reproducible. Writes 44.1 kHz 16-bit stereo WAVs
to assets/audio/music and assets/audio/sfx, plus assets/audio/beatmap_battle_01.json.
"""

from __future__ import annotations

import json
import wave
from pathlib import Path

import numpy as np

SR = 44100
OUT = Path(__file__).resolve().parent.parent
BATTLE_BPM = 120
BAR_COUNT = 32


# --------------------------------------------------------------------------
# Low-level helpers
# --------------------------------------------------------------------------


def mtof(midi: float) -> float:
    return 440.0 * 2.0 ** ((midi - 69.0) / 12.0)


def tvec(seconds: float) -> np.ndarray:
    return np.arange(int(round(seconds * SR))) / SR


def fft_filter(x: np.ndarray, gain_fn) -> np.ndarray:
    """Zero-phase filter: gain_fn maps frequency array (Hz) to linear gain."""
    spec = np.fft.rfft(x)
    freqs = np.fft.rfftfreq(len(x), 1.0 / SR)
    return np.fft.irfft(spec * gain_fn(freqs), n=len(x))


def lowpass(x: np.ndarray, cutoff: float, order: int = 2) -> np.ndarray:
    return fft_filter(x, lambda f: 1.0 / np.sqrt(1.0 + (f / cutoff) ** (2 * order)))


def highpass(x: np.ndarray, cutoff: float, order: int = 2) -> np.ndarray:
    return fft_filter(
        x, lambda f: 1.0 / np.sqrt(1.0 + (cutoff / np.maximum(f, 1e-3)) ** (2 * order))
    )


def bandpass(x: np.ndarray, lo: float, hi: float) -> np.ndarray:
    return highpass(lowpass(x, hi), lo)


def sat(x: np.ndarray, drive: float = 1.5) -> np.ndarray:
    return np.tanh(x * drive) / np.tanh(drive)


def fade_edges(x: np.ndarray, attack: float = 0.002, release: float = 0.01) -> np.ndarray:
    n = len(x)
    a = min(int(attack * SR), n)
    r = min(int(release * SR), n)
    env = np.ones(n)
    if a > 0:
        env[:a] = np.linspace(0, 1, a)
    if r > 0:
        env[n - r :] *= np.linspace(1, 0, r)
    return x * env


def voice(
    freq: float,
    dur: float,
    partials: list[tuple[float, float, float]],
    release: float = 0.08,
    attack: float = 0.003,
    detune_cents: float = 0.0,
    vibrato: float = 0.0,
    vib_rate: float = 5.5,
    phase0: float = 0.0,
) -> np.ndarray:
    """Additive voice. partials are (ratio, amplitude, decay_per_second)."""
    total = dur + release
    t = tvec(total)
    f = freq * 2.0 ** (detune_cents / 1200.0)
    if vibrato:
        inst = f * (1.0 + vibrato * np.sin(2 * np.pi * vib_rate * t))
        phase = 2 * np.pi * np.cumsum(inst) / SR
    else:
        phase = 2 * np.pi * f * t
    out = np.zeros_like(t)
    for ratio, amp, decay in partials:
        if ratio * f > SR * 0.45:
            continue
        out += amp * np.sin(phase * ratio + phase0 * ratio) * np.exp(-decay * t)
    env = np.minimum(t / max(attack, 1e-4), 1.0)
    gate = np.where(t > dur, np.clip(1.0 - (t - dur) / release, 0.0, 1.0), 1.0)
    return out * env * gate


def harmonics(count: int, rolloff: float = 1.0, decay: float = 4.0, decay_k: float = 0.5):
    return [(h, 1.0 / h**rolloff, decay + decay_k * h) for h in range(1, count + 1)]


# Instrument presets -------------------------------------------------------

TOY_PIANO = [(1, 1.0, 5.0), (2, 0.55, 7.5), (3, 0.3, 10.0), (4.02, 0.22, 14.0), (5.97, 0.12, 20.0)]
MARIMBA = [(1, 1.0, 7.0), (3.93, 0.45, 22.0), (9.2, 0.12, 40.0)]
MUSIC_BOX = [(1, 1.0, 3.2), (2.76, 0.28, 6.0), (5.4, 0.16, 9.0), (8.9, 0.07, 14.0)]
PLUCK_BASS = harmonics(7, 1.0, 5.0, 1.6)
SAW_LEAD = harmonics(10, 1.0, 2.0, 0.35)
SQUARE_LEAD = [(h, 1.0 / h, 2.4 + 0.3 * h) for h in (1, 3, 5, 7, 9)]
PAD = [(1, 1.0, 0.0), (2, 0.35, 0.0), (3, 0.18, 0.0)]
BELL = [(1, 1.0, 2.0), (2.4, 0.5, 3.0), (3.0, 0.3, 4.0), (5.2, 0.25, 6.0), (6.8, 0.12, 8.0)]


def pan_gains(pan: float) -> tuple[float, float]:
    ang = (pan + 1.0) * np.pi / 4.0
    return float(np.cos(ang)), float(np.sin(ang))


class Mix:
    """Stereo loop buffer. Anything that runs past the end wraps to the start."""

    def __init__(self, n: int):
        self.n = n
        self.buf = np.zeros((2, n))

    def add(self, start: int, sig: np.ndarray, gain: float = 1.0, pan: float = 0.0) -> None:
        gl, gr = pan_gains(pan)
        n = self.n
        start %= n
        sig = sig[:n]
        first = min(len(sig), n - start)
        self.buf[0, start : start + first] += sig[:first] * gain * gl
        self.buf[1, start : start + first] += sig[:first] * gain * gr
        rest = len(sig) - first
        if rest > 0:
            self.buf[0, :rest] += sig[first:] * gain * gl
            self.buf[1, :rest] += sig[first:] * gain * gr


def reverb_ir(rng: np.random.Generator, seconds: float, tau: float, bright: float) -> np.ndarray:
    n = int(seconds * SR)
    t = np.arange(n) / SR
    ir = np.zeros((2, n))
    for ch in range(2):
        noise = rng.standard_normal(n) * np.exp(-t / tau)
        noise = lowpass(noise, bright, 1)
        noise[: int(0.012 * SR)] = 0.0
        ir[ch] = noise
    ir /= np.sqrt(np.sum(ir**2, axis=1, keepdims=True))
    return ir


def circular_reverb(buf: np.ndarray, ir: np.ndarray, wet: float) -> np.ndarray:
    n = buf.shape[1]
    out = np.zeros_like(buf)
    for ch in range(2):
        spec_ir = np.fft.rfft(ir[ch], n=n)
        # Mix both channels into each ear so the room is wide but even.
        src = np.fft.rfft(buf[0] * 0.5 + buf[1] * 0.5)
        out[ch] = np.fft.irfft(src * spec_ir, n=n)
    return buf * (1.0 - wet * 0.3) + out * wet


def finish(buf: np.ndarray, peak: float = 0.89, drive: float = 1.15) -> np.ndarray:
    buf = sat(buf / max(np.max(np.abs(buf)), 1e-9) * 1.0, drive)
    return buf / max(np.max(np.abs(buf)), 1e-9) * peak


def write_wav(path: Path, stereo: np.ndarray) -> None:
    """stereo is (2, n) float in [-1, 1]."""
    path.parent.mkdir(parents=True, exist_ok=True)
    data = np.clip(stereo.T, -1.0, 1.0)
    pcm = np.round(data * 32767).astype("<i2")
    with wave.open(str(path), "wb") as w:
        w.setnchannels(2)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(pcm.tobytes())


# --------------------------------------------------------------------------
# Drum and percussion one-shots (mono)
# --------------------------------------------------------------------------


def kick(rng: np.random.Generator, punch: float = 1.0) -> np.ndarray:
    t = tvec(0.34)
    freq = 46.0 + 120.0 * np.exp(-t * 28.0)
    phase = 2 * np.pi * np.cumsum(freq) / SR
    body = np.sin(phase) * np.exp(-t * 9.0)
    click = lowpass(rng.standard_normal(len(t)), 3500, 1) * np.exp(-t * 180.0) * 0.35
    return sat(fade_edges(body + click * punch, 0.0, 0.01), 2.2)


def snare(rng: np.random.Generator) -> np.ndarray:
    t = tvec(0.28)
    noise = bandpass(rng.standard_normal(len(t)), 1400, 9000) * np.exp(-t * 20.0)
    tone = np.sin(2 * np.pi * (185 + 40 * np.exp(-t * 40)) * t) * np.exp(-t * 26.0)
    return sat(fade_edges(noise * 0.9 + tone * 0.7, 0.0, 0.02), 1.8)


def hat(rng: np.random.Generator, open_: bool = False) -> np.ndarray:
    t = tvec(0.3 if open_ else 0.06)
    noise = highpass(rng.standard_normal(len(t)), 7000, 2)
    return fade_edges(noise * np.exp(-t * (14.0 if open_ else 70.0)) * 0.6, 0.0, 0.005)


def crash(rng: np.random.Generator) -> np.ndarray:
    t = tvec(1.6)
    noise = highpass(rng.standard_normal(len(t)), 4500, 2)
    return fade_edges(noise * np.exp(-t * 2.6) * 0.5, 0.0, 0.05)


def wood_block(freq: float = 1200.0) -> np.ndarray:
    return fade_edges(voice(freq, 0.02, [(1, 1.0, 55.0), (2.3, 0.4, 80.0)], 0.04), 0.0, 0.01)


def shaker(rng: np.random.Generator) -> np.ndarray:
    t = tvec(0.09)
    n = bandpass(rng.standard_normal(len(t)), 5000, 11000)
    return fade_edges(n * np.minimum(t / 0.02, 1.0) * np.exp(-t * 30.0) * 0.5, 0.0, 0.01)


# --------------------------------------------------------------------------
# Music
# --------------------------------------------------------------------------


class Track:
    def __init__(self, bpm: float, bars: int):
        self.bpm = bpm
        self.bars = bars
        self.spb = SR * 60.0 / bpm  # samples per beat
        self.n = int(round(self.spb * 4 * bars))
        self.mix = Mix(self.n)
        self.dry_drums = Mix(self.n)

    def at(self, beat: float) -> int:
        return int(round(beat * self.spb))

    def note(
        self,
        beat: float,
        midi: float,
        dur_beats: float,
        partials,
        gain: float = 1.0,
        pan: float = 0.0,
        release: float = 0.08,
        **kw,
    ) -> None:
        sig = voice(mtof(midi), dur_beats * 60.0 / self.bpm, partials, release=release, **kw)
        self.mix.add(self.at(beat), sig, gain, pan)


def progression(bar: int, chords: list[list[int]]) -> list[int]:
    return chords[bar % len(chords)]


# ---- Day theme: C major, toy piano and marimba, 128 BPM -------------------

DAY_CHORDS = [  # (bass root midi, chord tones)
    (36, [60, 64, 67]),  # C
    (33, [57, 60, 64]),  # Am
    (41, [60, 65, 69]),  # F
    (43, [59, 62, 67]),  # G
    (36, [60, 64, 67]),  # C
    (40, [59, 64, 67]),  # Em
    (41, [60, 65, 69]),  # F
    (43, [59, 62, 67]),  # G
]
DAY_P1 = [
    (0, 76, 0.5), (0.5, 79, 0.5), (1, 84, 1), (2, 79, 0.5), (2.5, 76, 0.5), (3, 72, 1),
    (4, 76, 0.5), (4.5, 81, 0.5), (5, 81, 1), (6, 76, 0.5), (6.5, 72, 0.5), (7, 69, 1),
    (8, 77, 0.5), (8.5, 81, 0.5), (9, 84, 1), (10, 81, 0.5), (10.5, 77, 0.5), (11, 72, 1),
    (12, 74, 0.5), (12.5, 77, 0.5), (13, 79, 1), (14, 77, 0.5), (14.5, 74, 0.5), (15, 71, 1),
]  # fmt: skip
DAY_P2 = [
    (0, 72, 0.5), (0.5, 76, 0.5), (1, 79, 1), (2, 76, 0.5), (2.5, 79, 0.5), (3, 84, 1),
    (4, 83, 0.5), (4.5, 79, 0.5), (5, 76, 1), (6, 79, 0.5), (6.5, 83, 0.5), (7, 79, 1),
    (8, 81, 0.5), (8.5, 77, 0.5), (9, 72, 1), (10, 77, 0.5), (10.5, 81, 0.5), (11, 84, 1),
    (12, 83, 0.5), (12.5, 79, 0.5), (13, 74, 0.5), (13.5, 71, 0.5), (14, 72, 2),
]  # fmt: skip


def make_day() -> np.ndarray:
    rng = np.random.default_rng(1001)
    tr = Track(128, BAR_COUNT)
    spb = tr.spb
    shk = shaker(rng)
    blk_hi, blk_lo = wood_block(1500), wood_block(1050)
    for bar in range(BAR_COUNT):
        section = bar // 8
        root, tones = DAY_CHORDS[bar % 8]
        b0 = bar * 4
        # Bouncy bass: root, octave, root, fifth.
        for i, (off, semis) in enumerate([(0, 0), (1.5, 12), (2, 0), (3.5, 7)]):
            tr.note(b0 + off, root + semis, 0.4, PLUCK_BASS, 0.55, -0.1, release=0.06)
        # Marimba off-beat comping.
        for off in (0.5, 1.5, 2.5, 3.5):
            for k, m in enumerate(tones):
                tr.note(b0 + off + k * 0.015, m - 12 + (12 if k == 2 else 0), 0.25,
                        MARIMBA, 0.2, -0.45 + 0.4 * k)  # fmt: skip
        # Light percussion: woodblock on 2 and 4, shaker on 8ths.
        tr.mix.add(tr.at(b0 + 1), blk_hi, 0.35, 0.25)
        tr.mix.add(tr.at(b0 + 3), blk_lo, 0.35, -0.25)
        for e in range(8):
            tr.mix.add(tr.at(b0 + e * 0.5), shk, 0.22 if e % 2 else 0.14, 0.4)
    # Melody: 4 sections of 8 bars (P1 then P2), orchestration changes each time.
    for section in range(4):
        for half, phrase in enumerate((DAY_P1, DAY_P2)):
            base = section * 32 + half * 16
            for beat, midi, dur in phrase:
                if section in (0, 1, 3):
                    tr.note(base + beat, midi, dur * 0.9, TOY_PIANO, 0.5, 0.15, vibrato=0.0)
                if section == 1:
                    tr.note(base + beat, midi + 12, dur * 0.8, MUSIC_BOX, 0.18, 0.5)
                if section in (2, 3):
                    tr.note(base + beat, midi - 12, dur * 0.95, MARIMBA, 0.45, -0.2)
                if section == 2:
                    tr.note(base + beat + 0.25, midi - 5, dur * 0.4, TOY_PIANO, 0.18, 0.6)
                if section == 3:
                    tr.note(base + beat, midi + 12, dur * 0.8, MUSIC_BOX, 0.14, 0.5)
    ir = reverb_ir(np.random.default_rng(1002), 1.3, 0.35, 5500)
    out = circular_reverb(tr.mix.buf, ir, 0.28)
    return finish(out, 0.86, 1.1)


# ---- Night theme: E minor, plucky bass, detuned music box, 120 BPM --------

NIGHT_CHORDS = [
    (40, [64, 67, 71]),  # Em
    (36, [64, 67, 72]),  # C
    (33, [60, 64, 69]),  # Am
    (35, [63, 66, 69, 71]),  # B7
    (40, [64, 67, 71]),  # Em
    (36, [64, 67, 72]),  # C
    (33, [60, 64, 69]),  # Am
    (35, [63, 66, 69, 71]),  # B7
]
NIGHT_Q1 = [
    (0, 76, 0.5), (0.5, 79, 0.5), (1, 83, 1), (2, 79, 0.5), (2.5, 76, 0.5), (3, 75, 1),
    (4, 76, 0.5), (4.5, 79, 0.5), (5, 84, 1), (6, 79, 0.5), (6.5, 76, 0.5), (7, 72, 1),
    (8, 76, 0.5), (8.5, 81, 0.5), (9, 84, 1), (10, 81, 0.5), (10.5, 76, 0.5), (11, 72, 1),
    (12, 75, 0.5), (12.5, 78, 0.5), (13, 81, 1), (14, 78, 0.5), (14.5, 75, 0.5), (15, 71, 1),
]  # fmt: skip
NIGHT_Q2 = [
    (0, 83, 1), (1, 79, 0.5), (1.5, 76, 0.5), (2, 79, 2),
    (4, 84, 1), (5, 79, 0.5), (5.5, 76, 0.5), (6, 79, 2),
    (8, 81, 1), (9, 76, 0.5), (9.5, 72, 0.5), (10, 76, 1), (11, 81, 1),
    (12, 78, 0.5), (12.5, 75, 0.5), (13, 71, 1), (14, 76, 2),
]  # fmt: skip


def make_night() -> np.ndarray:
    rng = np.random.default_rng(2001)
    tr = Track(120, BAR_COUNT)
    thump = kick(rng, 0.2)
    snap = highpass(snare(rng), 2500) * 0.5
    for bar in range(BAR_COUNT):
        section = bar // 8
        root, tones = NIGHT_CHORDS[bar % 8]
        b0 = bar * 4
        # Plucky bass: root/fifth eighths with a staccato bounce.
        pattern = [0, None, 12, None, 7, None, 12, 0]
        for i, semis in enumerate(pattern):
            if semis is not None:
                tr.note(b0 + i * 0.5, root + semis, 0.28, PLUCK_BASS, 0.6, -0.1, release=0.05)
        # Slow detuned pad.
        if section >= 1:
            for m in tones:
                for cents, pan in ((-7, -0.5), (7, 0.5)):
                    tr.note(b0, m - 12, 4.0, PAD, 0.05, pan, release=0.8, attack=0.6,
                            detune_cents=cents)  # fmt: skip
        # Heartbeat thump and finger snaps.
        if section != 0 or bar >= 2:
            tr.mix.add(tr.at(b0), thump, 0.5, 0.0)
            tr.mix.add(tr.at(b0 + 0.75), thump, 0.3, 0.0)
            tr.mix.add(tr.at(b0 + 2), snap, 0.35, 0.3)
            tr.mix.add(tr.at(b0 + 3.5), snap, 0.25, -0.3)
        # Drip bell on the last beat of every other bar.
        if bar % 2 == 1:
            tr.note(b0 + 3.25, tones[-1] + 24, 0.5, BELL, 0.08, rng.uniform(-0.8, 0.8))
    for section in range(4):
        for half, phrase in enumerate((NIGHT_Q1, NIGHT_Q2)):
            base = section * 32 + half * 16
            if section == 0 and half == 0:
                gain = 0.28
            else:
                gain = 0.42
            for beat, midi, dur in phrase:
                # Two music-box voices, detuned so the lead wobbles.
                tr.note(base + beat, midi, dur * 0.9, MUSIC_BOX, gain, -0.25, detune_cents=-11)
                tr.note(base + beat, midi, dur * 0.9, MUSIC_BOX, gain, 0.25, detune_cents=11)
                if section >= 2:
                    tr.note(base + beat + 0.5, midi + 12, dur * 0.4, MUSIC_BOX, 0.12, 0.6,
                            detune_cents=9)  # fmt: skip
    ir = reverb_ir(np.random.default_rng(2002), 2.2, 0.7, 4200)
    out = circular_reverb(tr.mix.buf, ir, 0.4)
    return finish(out, 0.86, 1.2)


# ---- Battle 01: A minor, exactly 120 BPM ------------------------------------

BATTLE_CHORDS = [
    (33, [57, 60, 64]),  # Am
    (29, [57, 60, 65]),  # F
    (36, [55, 60, 64]),  # C
    (31, [55, 59, 62]),  # G
]
# The hook runs over four bars, one chord per bar. (beat, midi, length in beats)
BATTLE_HOOK = [
    (0, 69, 0.5), (0.5, 72, 0.5), (1.5, 76, 0.5), (2, 74, 0.5), (3, 72, 1),
    (4, 69, 0.5), (4.5, 72, 0.5), (5.5, 77, 0.5), (6, 76, 0.5), (7, 72, 1),
    (8, 72, 0.5), (8.5, 76, 0.5), (9.5, 79, 0.5), (10, 76, 0.5), (11, 72, 1),
    (12, 71, 0.5), (12.5, 74, 0.5), (13.5, 79, 0.5), (14, 77, 0.5), (14.5, 76, 0.5), (15, 74, 1),
]  # fmt: skip
HOOK_BEATS = 16
LEAD_FIRST_BAR = 4
BREAKDOWN = range(16, 20)


def make_battle() -> np.ndarray:
    rng = np.random.default_rng(3001)
    tr = Track(BATTLE_BPM, BAR_COUNT)
    assert tr.n == BAR_COUNT * 4 * 22050
    drum = Mix(tr.n)
    k, sn = kick(rng), snare(rng)
    hh_c, hh_o = hat(rng), hat(rng, True)
    cr = crash(rng)
    for bar in range(BAR_COUNT):
        b0 = bar * 4
        root, tones = BATTLE_CHORDS[bar % 4]
        breakdown = bar in BREAKDOWN
        last_bar_of_phrase = bar % 4 == 3
        if not breakdown:
            for beat in range(4):
                drum.add(tr.at(b0 + beat), k, 0.95, 0.0)
            drum.add(tr.at(b0 + 1), sn, 0.8, 0.05)
            drum.add(tr.at(b0 + 3), sn, 0.8, -0.05)
            if last_bar_of_phrase and bar % 8 == 7:
                for i in range(8):  # snare fill into the next section
                    drum.add(tr.at(b0 + 3 + i * 0.125), sn, 0.35 + 0.08 * i, 0.0)
        for e in range(8):
            open_ = e % 2 == 1 and not breakdown
            drum.add(tr.at(b0 + e * 0.5), hh_o if open_ else hh_c,
                     0.28 if open_ else (0.34 if e % 2 == 0 else 0.2), 0.3 if e % 2 else -0.3)  # fmt: skip
        if bar in (4, 12, 20, 28, 0):
            drum.add(tr.at(b0), cr, 0.5, 0.0)
        # Driving 8th bass with octave jumps.
        for e in range(8):
            semis = 12 if e in (3, 7) else 0
            tr.note(b0 + e * 0.5, root + semis, 0.4, PLUCK_BASS, 0.62, 0.0, release=0.04)
        # Off-beat stabs on a square-ish synth.
        if bar >= 2 and not breakdown:
            for beat in (0.5, 1.5, 2.5, 3.0):
                for m in tones:
                    tr.note(b0 + beat, m, 0.25, SQUARE_LEAD, 0.07, 0.0, release=0.05)
        if breakdown:  # pad and bells in the breakdown
            for m in tones:
                tr.note(b0, m, 4.0, PAD, 0.07, 0.0, release=0.5, attack=0.3, detune_cents=6)
    # Lead hook, bars 4 to 31, doubled up an octave in the last section.
    for start_bar in range(LEAD_FIRST_BAR, BAR_COUNT, 4):
        base = start_bar * 4
        for beat, midi, dur in BATTLE_HOOK:
            tr.note(base + beat, midi, dur * 0.9, SAW_LEAD, 0.34, -0.1, release=0.06,
                    detune_cents=-6, vibrato=0.004 if dur >= 1 else 0.0)  # fmt: skip
            tr.note(base + beat, midi, dur * 0.9, SAW_LEAD, 0.34, 0.1, release=0.06,
                    detune_cents=6)  # fmt: skip
            if start_bar >= 20:
                tr.note(base + beat, midi + 12, dur * 0.8, SQUARE_LEAD, 0.12, 0.3, release=0.05)
    # Sidechain-style pump on everything that is not a drum.
    t_beat = (np.arange(tr.n) % int(tr.spb)) / tr.spb
    duck = 1.0 - 0.45 * np.exp(-t_beat * 7.0)
    melodic = tr.mix.buf * duck
    ir = reverb_ir(np.random.default_rng(3002), 0.9, 0.22, 6000)
    wet = circular_reverb(melodic, ir, 0.18)
    out = wet + drum.buf
    return finish(out, 0.9, 1.3)


def build_beatmap() -> dict:
    """Charts follow the lead hook. Beats count from 0 at the first downbeat."""

    def lane_of(midi: int) -> int:
        if midi <= 70:
            return 0
        if midi <= 73:
            return 1
        if midi <= 76:
            return 2
        return 3

    easy, normal, hard = [], [], []
    for start_bar in range(LEAD_FIRST_BAR, BAR_COUNT, 4):
        base = start_bar * 4
        occupied = {beat for beat, _, _ in BATTLE_HOOK}
        for beat, midi, _ in BATTLE_HOOK:
            entry = {"beat": base + beat, "lane": lane_of(midi)}
            normal.append(entry)
            hard.append(entry)
            if float(beat).is_integer():
                easy.append(entry)
        # Hard fills the empty 8th slots of the odd bars with off-beat notes.
        for bar_in_hook in (1, 3):
            for e in range(8):
                beat = bar_in_hook * 4 + e * 0.5
                if beat not in occupied and e % 2 == 1:
                    lane = (lane_of(BATTLE_HOOK[int(beat) % len(BATTLE_HOOK)][1]) + 2) % 4
                    hard.append({"beat": base + beat, "lane": lane})
    for chart in (easy, normal, hard):
        chart.sort(key=lambda n: (n["beat"], n["lane"]))
    return {
        "bpm": BATTLE_BPM,
        "beats_per_bar": 4,
        "offset_sec": 0.0,
        "length_beats": BAR_COUNT * 4,
        "charts": {"easy": easy, "normal": normal, "hard": hard},
    }


# --------------------------------------------------------------------------
# Sound effects
# --------------------------------------------------------------------------


def stereo_from_mono(x: np.ndarray, width: float = 0.0, seed: int = 0, delay_ms: float = 0.0):
    out = np.stack([x, x])
    if width > 0:
        d = int(delay_ms * SR / 1000.0)
        out[1] = np.concatenate([np.zeros(d), x])[: len(x)] * (1 - width * 0.3)
        out[0] = x * (1 - width * 0.1)
    return out


def sfx_reverb(x: np.ndarray, seed: int, wet: float = 0.2, seconds: float = 0.5) -> np.ndarray:
    """Pad with a tail, then add a short stereo room."""
    tail = int(seconds * SR)
    padded = np.concatenate([x, np.zeros(tail)])
    ir = reverb_ir(np.random.default_rng(seed), seconds, seconds / 4, 5500)
    stereo = np.stack([padded, padded])
    wetbuf = np.zeros_like(stereo)
    for ch in range(2):
        wetbuf[ch] = np.fft.irfft(
            np.fft.rfft(padded) * np.fft.rfft(ir[ch], n=len(padded)), n=len(padded)
        )
    return stereo * (1 - wet * 0.3) + wetbuf * wet


def chime(freq: float, dur: float = 0.4, gain: float = 1.0) -> np.ndarray:
    return voice(freq, dur, BELL, release=0.1) * gain


def place(parts: list[tuple[float, np.ndarray]], total: float) -> np.ndarray:
    out = np.zeros(int(total * SR))
    for at, sig in parts:
        s = int(at * SR)
        n = min(len(sig), len(out) - s)
        if n > 0:
            out[s : s + n] += sig[:n]
    return out


def sfx_ui_click(rng):
    t = tvec(0.07)
    x = np.sin(2 * np.pi * (1500 + 700 * np.exp(-t * 60)) * t) * np.exp(-t * 55)
    x += 0.3 * lowpass(rng.standard_normal(len(t)), 5000, 1) * np.exp(-t * 200)
    return sfx_reverb(sat(fade_edges(x, 0, 0.01), 1.6), 11, 0.1, 0.15)


def sfx_ui_confirm(rng):
    parts = [(0.0, voice(mtof(72), 0.1, MARIMBA, 0.15)), (0.09, voice(mtof(76), 0.1, MARIMBA, 0.15)),
             (0.18, voice(mtof(79), 0.2, MARIMBA, 0.25)), (0.18, voice(mtof(84), 0.2, MUSIC_BOX, 0.25) * 0.4)]  # fmt: skip
    return sfx_reverb(place(parts, 0.6), 12, 0.2, 0.4)


def sfx_note_hit_perfect(rng):
    parts = [(0.0, chime(mtof(84), 0.5)), (0.0, chime(mtof(91), 0.5, 0.7)),
             (0.04, chime(mtof(96), 0.5, 0.5)), (0.0, voice(mtof(72), 0.1, TOY_PIANO, 0.1) * 0.8)]  # fmt: skip
    x = place(parts, 0.9)
    sparkle = highpass(rng.standard_normal(len(x)), 8000) * np.exp(-tvec(0.9) * 18) * 0.12
    return sfx_reverb(sat(x * 0.6 + sparkle, 1.3), 13, 0.25, 0.5)


def sfx_note_hit_good(rng):
    parts = [(0.0, chime(mtof(79), 0.35)), (0.0, chime(mtof(86), 0.35, 0.5))]
    return sfx_reverb(place(parts, 0.6) * 0.7, 14, 0.2, 0.35)


def sfx_note_hit_ok(rng):
    x = voice(mtof(69), 0.12, TOY_PIANO, 0.1) * 0.8
    return sfx_reverb(place([(0, x)], 0.35), 15, 0.12, 0.2)


def sfx_note_miss(rng):
    t = tvec(0.35)
    f = 150 * np.exp(-t * 3.0)
    x = sum(np.sin(2 * np.pi * np.cumsum(f * h) / SR) / h for h in (1, 2, 3))
    x = lowpass(x, 700, 2) * np.exp(-t * 8.0) * 0.7
    x += 0.2 * lowpass(rng.standard_normal(len(t)), 600, 1) * np.exp(-t * 30)
    return sfx_reverb(sat(fade_edges(x, 0.001, 0.05), 1.5), 16, 0.1, 0.2)


def _impact(rng, dur, low, hi_noise, decay, thump_decay):
    t = tvec(dur)
    f = low * (1 + 2.5 * np.exp(-t * 35))
    thump = np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t * thump_decay)
    noise = bandpass(rng.standard_normal(len(t)), 300, hi_noise) * np.exp(-t * decay)
    return sat(fade_edges(thump * 0.9 + noise * 0.7, 0.0, 0.02), 2.0)


def sfx_hit_light(rng):
    return sfx_reverb(_impact(rng, 0.22, 110, 6000, 38, 20), 17, 0.1, 0.2)


def sfx_hit_heavy(rng):
    x = _impact(rng, 0.5, 65, 4500, 14, 8)
    return sfx_reverb(x, 18, 0.2, 0.4)


def sfx_crit(rng):
    heavy = _impact(rng, 0.6, 70, 7000, 11, 7)
    zing = place([(0, voice(mtof(96), 0.35, BELL, 0.2) * 0.4), (0, voice(mtof(103), 0.3, BELL, 0.2) * 0.3)], 0.6)
    sweep_t = tvec(0.25)
    sweep = np.sin(2 * np.pi * np.cumsum(500 + 5000 * sweep_t / 0.25) / SR) * np.exp(-sweep_t * 10) * 0.25
    x = place([(0, heavy), (0.02, zing), (0, sweep)], 1.0)
    return sfx_reverb(sat(x, 1.4), 19, 0.28, 0.6)


def sfx_heal(rng):
    notes = [72, 76, 79, 84, 88]
    parts = [(0.07 * i, voice(mtof(m), 0.15, MUSIC_BOX, 0.2) * 0.8) for i, m in enumerate(notes)]
    parts.append((0.3, chime(mtof(96), 0.5, 0.35)))
    return sfx_reverb(place(parts, 1.1), 20, 0.3, 0.6)


def sfx_status_apply(rng):
    t = tvec(0.55)
    f = 700 * np.exp(-t * 2.2) + 120
    mod = np.sin(2 * np.pi * 14 * t) * 40
    x = np.sin(2 * np.pi * np.cumsum(f + mod) / SR) * np.exp(-t * 4.0)
    x += 0.4 * np.sin(2 * np.pi * np.cumsum(f * 1.5 + mod) / SR) * np.exp(-t * 7.0)
    return sfx_reverb(sat(fade_edges(x * 0.8, 0.003, 0.05), 1.5), 21, 0.25, 0.4)


def _formant(source: np.ndarray, centers: list[tuple[float, float, float]]) -> np.ndarray:
    out = np.zeros_like(source)
    for c, bw, g in centers:
        out += g * bandpass(source, max(c - bw, 40), c + bw)
    return out


def sfx_baby_giggle(rng):
    parts = []
    for i in range(6):
        d = 0.09
        t = tvec(d)
        f0 = 620 + 90 * np.sin(i * 0.9) - i * 10
        f = f0 * (1 + 0.25 * np.exp(-t * 25)) * (1 + 0.02 * np.sin(2 * np.pi * 30 * t))
        ph = 2 * np.pi * np.cumsum(f) / SR
        src = sum(np.sin(ph * h) / h**0.8 for h in range(1, 14))
        voiced = _formant(src, [(900, 250, 1.0), (2600, 500, 0.5)])
        env = np.sin(np.pi * np.minimum(t / d, 1.0)) ** 0.8
        parts.append((0.115 * i + (0.02 if i > 3 else 0), voiced * env * (0.9 - 0.08 * i)))
    x = place(parts, 1.0)
    return sfx_reverb(sat(x / np.max(np.abs(x)) * 0.9, 1.3), 22, 0.15, 0.3)


def sfx_baby_cry(rng):
    d = 1.3
    t = tvec(d)
    contour = 480 + 160 * np.sin(np.pi * np.minimum(t / d, 1.0)) ** 0.7 - 50 * t
    wob = 1 + 0.035 * np.sin(2 * np.pi * 6.5 * t)
    ph = 2 * np.pi * np.cumsum(contour * wob) / SR
    src = sum(np.sin(ph * h) / h**0.7 for h in range(1, 18))
    src += 0.05 * rng.standard_normal(len(t))
    voiced = _formant(src, [(850, 280, 1.0), (1900, 400, 0.6), (3200, 600, 0.3)])
    env = np.minimum(t / 0.06, 1.0) * np.exp(-((t - 0.1) / 1.4) ** 2 * 0.2) * (0.75 + 0.25 * np.sin(2 * np.pi * 3.2 * t))
    env *= np.clip((d - t) / 0.2, 0, 1)
    x = voiced * env
    return sfx_reverb(sat(x / np.max(np.abs(x)) * 0.9, 1.4), 23, 0.2, 0.35)


def sfx_vase_wobble(rng):
    parts = []
    times = [0.0, 0.16, 0.29, 0.39, 0.47, 0.53, 0.58]
    for i, at in enumerate(times):
        f = 1480 + 25 * (i % 2)
        x = voice(f, 0.03, [(1, 1.0, 40), (2.32, 0.5, 60), (4.1, 0.25, 90)], 0.04) * (0.5 + 0.08 * i)
        parts.append((at, x))
    return sfx_reverb(place(parts, 0.9), 24, 0.25, 0.4)


def sfx_vase_crash(rng):
    d = 1.3
    t = tvec(d)
    thud = np.sin(2 * np.pi * (140 * np.exp(-t * 10) + 50) * t) * np.exp(-t * 14) * 0.7
    burst = highpass(rng.standard_normal(len(t)), 1800) * np.exp(-t * 16) * 0.8
    shards = []
    for _ in range(26):
        at = float(rng.exponential(0.12)) + 0.01
        f = float(rng.uniform(1800, 5800))
        shards.append((at, voice(f, 0.02, [(1, 1.0, 45), (2.3, 0.4, 70)], 0.05) * float(rng.uniform(0.15, 0.5))))
    x = thud + burst + place(shards, d)
    return sfx_reverb(sat(fade_edges(x, 0.0, 0.1), 1.5), 25, 0.3, 0.6)


def sfx_dog_bark(rng):
    parts = []
    for at, base in ((0.0, 340), (0.26, 300)):
        d = 0.17
        t = tvec(d)
        f = base * (1.0 - 0.45 * t / d) + 40 * np.exp(-t * 40)
        ph = 2 * np.pi * np.cumsum(f) / SR
        src = sum(np.sin(ph * h) / h**0.6 for h in range(1, 20)) + 0.3 * rng.standard_normal(len(t))
        v = _formant(src, [(700, 200, 1.0), (1500, 300, 0.7), (2800, 500, 0.3)])
        env = np.minimum(t / 0.008, 1.0) * np.exp(-t * 11) * np.clip((d - t) / 0.03, 0, 1)
        parts.append((at, v * env))
    x = place(parts, 0.6)
    return sfx_reverb(sat(x / np.max(np.abs(x)) * 0.9, 1.6), 26, 0.2, 0.35)


def sfx_cookie_crunch(rng):
    parts = []
    for at in (0.0, 0.07, 0.15, 0.2, 0.31):
        d = 0.05
        t = tvec(d)
        n = bandpass(rng.standard_normal(len(t)), 1200, 7000)
        crackle = (rng.random(len(t)) > 0.97) * rng.standard_normal(len(t)) * 2
        parts.append((at, (n * 0.8 + crackle * 0.3) * np.exp(-t * 60) * float(rng.uniform(0.6, 1.0))))
    return sfx_reverb(sat(place(parts, 0.45), 1.8), 27, 0.1, 0.2)


def sfx_footstep_soft(rng):
    t = tvec(0.16)
    thump = np.sin(2 * np.pi * (95 * np.exp(-t * 20) + 55) * t) * np.exp(-t * 30)
    scuff = lowpass(rng.standard_normal(len(t)), 1800, 1) * np.exp(-t * 40) * 0.35
    return sfx_reverb(fade_edges(thump + scuff, 0.001, 0.03) * 0.7, 28, 0.08, 0.15)


def sfx_parent_alert(rng):
    d = 1.0
    t = tvec(d)
    trem = 0.75 + 0.25 * np.sin(2 * np.pi * 9 * t)
    parts = []
    for at, m in ((0.0, 52), (0.38, 51)):
        sig = voice(mtof(m), 0.45, harmonics(9, 0.9, 1.0, 0.1), 0.15, 0.02, detune_cents=8)
        sig += voice(mtof(m), 0.45, harmonics(9, 0.9, 1.0, 0.1), 0.15, 0.02, detune_cents=-8)
        parts.append((at, lowpass(sig, 1400, 2) * 0.5))
    x = place(parts, d) * trem
    stab = place([(0.0, voice(mtof(88), 0.12, [(1, 1.0, 8), (1.5, 0.4, 10)], 0.1) * 0.3)], d)
    return sfx_reverb(sat(x + stab, 1.5), 29, 0.3, 0.6)


def sfx_victory_sting(rng):
    notes = [(0.0, 72), (0.14, 76), (0.28, 79), (0.42, 84)]
    parts = []
    for at, m in notes:
        parts.append((at, voice(mtof(m), 0.2, MARIMBA, 0.1) * 0.8))
        parts.append((at, voice(mtof(m), 0.2, TOY_PIANO, 0.1) * 0.5))
    for m in (72, 76, 79, 84):
        parts.append((0.6, voice(mtof(m), 0.7, TOY_PIANO, 0.5) * 0.4))
    parts.append((0.6, chime(mtof(96), 1.0, 0.4)))
    parts.append((0.6, chime(mtof(91), 1.0, 0.3)))
    return sfx_reverb(place(parts, 2.0), 30, 0.3, 0.8)


def sfx_defeat_sting(rng):
    d = 1.6
    parts = []
    for at, m, dur in ((0.0, 67, 0.3), (0.35, 65, 0.3), (0.7, 63, 0.3), (1.05, 59, 0.5)):
        sig = voice(mtof(m), dur, harmonics(8, 1.0, 1.5, 0.2), 0.1, 0.02, vibrato=0.012, vib_rate=6)
        parts.append((at, lowpass(sig, 900, 2) * 0.6))
    return sfx_reverb(sat(place(parts, d), 1.4), 31, 0.25, 0.6)


def sfx_phase_whoosh(rng):
    d = 1.0
    t = tvec(d)
    noise = rng.standard_normal(len(t))
    chunks = []
    n = len(t)
    segs = 24
    for i in range(segs):
        s, e = i * n // segs, (i + 1) * n // segs
        center = 250 * (14.0 ** (np.sin(np.pi * (i + 0.5) / segs)))
        chunks.append(bandpass(noise[s:e], center * 0.6, center * 1.5))
    x = np.concatenate(chunks)
    x = x * np.sin(np.pi * np.minimum(t / d, 1.0)) ** 1.5
    x = x / np.max(np.abs(x))
    return sfx_reverb(sat(x * 0.8, 1.3), 32, 0.3, 0.5)


SFX = {
    "ui_click": sfx_ui_click,
    "ui_confirm": sfx_ui_confirm,
    "note_hit_perfect": sfx_note_hit_perfect,
    "note_hit_good": sfx_note_hit_good,
    "note_hit_ok": sfx_note_hit_ok,
    "note_miss": sfx_note_miss,
    "hit_light": sfx_hit_light,
    "hit_heavy": sfx_hit_heavy,
    "crit": sfx_crit,
    "heal": sfx_heal,
    "status_apply": sfx_status_apply,
    "baby_giggle": sfx_baby_giggle,
    "baby_cry": sfx_baby_cry,
    "vase_wobble": sfx_vase_wobble,
    "vase_crash": sfx_vase_crash,
    "dog_bark": sfx_dog_bark,
    "cookie_crunch": sfx_cookie_crunch,
    "footstep_soft": sfx_footstep_soft,
    "parent_alert": sfx_parent_alert,
    "victory_sting": sfx_victory_sting,
    "defeat_sting": sfx_defeat_sting,
    "phase_whoosh": sfx_phase_whoosh,
}


def trim_tail(stereo: np.ndarray, floor: float = 0.002) -> np.ndarray:
    mag = np.max(np.abs(stereo), axis=0)
    idx = np.nonzero(mag > floor)[0]
    end = int(idx[-1]) + 1 if len(idx) else stereo.shape[1]
    out = stereo[:, :end].copy()
    fade = min(int(0.03 * SR), out.shape[1])
    out[:, -fade:] *= np.linspace(1, 0, fade)
    return out


def main() -> None:
    for name, fn in (("day_theme", make_day), ("night_theme", make_night), ("battle_01", make_battle)):
        write_wav(OUT / "music" / f"{name}.wav", fn())
        print("wrote music", name)
    for name, fn in SFX.items():
        rng = np.random.default_rng(5000 + sorted(SFX).index(name))
        stereo = fn(rng)
        stereo = trim_tail(stereo)
        peak = float(np.max(np.abs(stereo)))
        stereo = stereo / max(peak, 1e-9) * 0.9
        write_wav(OUT / "sfx" / f"{name}.wav", stereo)
        print("wrote sfx", name)
    (OUT / "beatmap_battle_01.json").write_text(
        json.dumps(build_beatmap(), indent=1) + "\n", encoding="utf-8"
    )
    print("wrote beatmap")


if __name__ == "__main__":
    main()
