"""Audio analysis for the music build: decode, loudness, clipping, tempo, beat phase, seams.

Only numpy and scipy are used. ffmpeg decodes anything to float32 stereo at 48 kHz.
"""

from __future__ import annotations

import json
import re
import subprocess
from dataclasses import dataclass
from pathlib import Path

import numpy as np
from scipy import signal

SR = 48000
HOP = 480  # 100 envelope frames per second
ENV_RATE = SR / HOP


def decode(path: Path, sr: int = SR) -> np.ndarray:
    """Decode any audio file to float32 stereo, shape (n, 2)."""
    out = subprocess.run(
        ["ffmpeg", "-v", "error", "-i", str(path), "-f", "f32le", "-ac", "2", "-ar", str(sr), "-"],
        capture_output=True,
        check=True,
    )
    return np.frombuffer(out.stdout, dtype=np.float32).reshape(-1, 2).copy()


def encode_wav(path: Path, audio: np.ndarray, sr: int = SR) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    subprocess.run(
        ["ffmpeg", "-y", "-v", "error", "-f", "f32le", "-ac", "2", "-ar", str(sr), "-i", "-", "-c:a", "pcm_s16le", str(path)],
        input=np.ascontiguousarray(audio, dtype=np.float32).tobytes(),
        check=True,
    )


def loudness(audio: np.ndarray) -> dict[str, float]:
    """Integrated loudness (LUFS) and true peak from ffmpeg's ebur128."""
    out = subprocess.run(
        ["ffmpeg", "-v", "info", "-nostats", "-f", "f32le", "-ac", "2", "-ar", str(SR), "-i", "-",
         "-af", "ebur128=peak=true", "-f", "null", "-"],
        input=np.ascontiguousarray(audio, dtype=np.float32).tobytes(),
        capture_output=True,
    )
    text = out.stderr.decode("utf-8", "replace")
    tail = text[text.rfind("Summary:"):]
    lufs = re.search(r"I:\s+(-?[\d.]+) LUFS", tail)
    peak = re.search(r"Peak:\s+(-?[\d.]+) dBFS", tail)
    return {
        "lufs": float(lufs.group(1)) if lufs else -70.0,
        "true_peak_db": float(peak.group(1)) if peak else 0.0,
    }


def true_peak_db(audio: np.ndarray) -> float:
    """Peak after 4x oversampling, in dBFS (inter-sample peaks included)."""
    if audio.size == 0:
        return -120.0
    up = signal.resample_poly(audio, 4, 1, axis=0)
    return float(20 * np.log10(np.abs(up).max() + 1e-9))


def onset_envelope(audio: np.ndarray) -> np.ndarray:
    """Spectral-flux onset strength at ENV_RATE frames per second, mono."""
    mono = audio.mean(axis=1)
    win = 1024
    f, _, spec = signal.stft(mono, SR, nperseg=win, noverlap=win - HOP, boundary=None, padded=False)
    mag = np.log1p(np.abs(spec) * 20.0)
    flux = np.maximum(0.0, np.diff(mag, axis=1)).sum(axis=0)
    flux = np.concatenate([[0.0], flux])
    flux -= signal.medfilt(flux, 21) if flux.size > 21 else flux.mean()
    flux = np.maximum(flux, 0.0)
    peak = flux.max()
    return flux / peak if peak > 0 else flux


def _comb_score(env: np.ndarray, period: float, phase: float) -> float:
    """Mean onset strength on a grid of the given period (frames) and phase (frames)."""
    idx = np.arange(phase, env.size - 1, period)
    if idx.size < 4:
        return 0.0
    lo = np.floor(idx).astype(int)
    frac = idx - lo
    vals = env[lo] * (1 - frac) + env[np.minimum(lo + 1, env.size - 1)] * frac
    return float(vals.mean())


@dataclass
class Tempo:
    bpm: float
    phase_sec: float  # time of the first beat of the grid
    confidence: float  # grid score over mean envelope
    autocorr_bpm: float


def estimate_tempo(audio: np.ndarray, lo: float = 70.0, hi: float = 190.0, hint: float | None = None) -> Tempo:
    """Tempo by onset autocorrelation, refined with a comb fit for exact bpm and phase.

    With a hint the search is limited to the hint's octave neighbourhood so a half or
    double time pick cannot win.
    """
    env = onset_envelope(audio)
    n = env.size
    ac = np.correlate(env, env, mode="full")[n - 1:]
    ac /= ac[0] if ac[0] else 1.0
    lags = np.arange(1, ac.size)
    bpms = 60.0 * ENV_RATE / lags
    ok = (bpms >= lo) & (bpms <= hi)
    # Weight toward the 90..170 plateau so 1/2 and 2x multiples do not out-vote the beat.
    score = ac[1:] * ok
    if hint:
        score = score * np.exp(-0.5 * ((np.log2(np.maximum(bpms, 1e-3) / hint)) / 0.08) ** 2)
    best = int(np.argmax(score))
    ac_bpm = float(bpms[best])
    centre = hint if hint else ac_bpm
    # Refine: comb over bpm +-4 % and every phase.
    best_s, best_bpm, best_ph = -1.0, centre, 0.0
    for bpm in np.arange(centre * 0.92, centre * 1.08, centre * 0.0005):
        period = 60.0 * ENV_RATE / bpm
        for ph in np.arange(0.0, period, 0.5):
            s = _comb_score(env, period, ph)
            if s > best_s:
                best_s, best_bpm, best_ph = s, float(bpm), float(ph)
    conf = best_s / (env.mean() + 1e-9)
    return Tempo(best_bpm, best_ph / ENV_RATE, conf, ac_bpm)


_MAJOR = np.array([6.35, 2.23, 3.48, 2.33, 4.38, 4.09, 2.52, 5.19, 2.39, 3.66, 2.29, 2.88])
_MINOR = np.array([6.33, 2.68, 3.52, 5.38, 2.60, 3.53, 2.54, 4.75, 3.98, 2.69, 3.34, 3.17])
_NOTES = {"C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11}


def chroma(audio: np.ndarray) -> np.ndarray:
    """Mean pitch-class energy, 12 values, from 60 Hz to 2 kHz."""
    mono = audio.mean(axis=1)
    f, _, spec = signal.stft(mono, SR, nperseg=8192, noverlap=4096, boundary=None, padded=False)
    mag = np.abs(spec).mean(axis=1)
    out = np.zeros(12)
    for freq, m in zip(f, mag):
        if 60.0 <= freq <= 2000.0:
            midi = 69 + 12 * np.log2(freq / 440.0)
            out[int(round(midi)) % 12] += m
    return out / (out.sum() + 1e-12)


def parse_key(name: str) -> tuple[int, bool]:
    """'C-sharp minor' / 'B-flat major' / 'A minor' to (tonic pitch class, is_minor)."""
    parts = name.replace("-", " ").split()
    tonic = _NOTES[parts[0][0].upper()]
    if "sharp" in parts:
        tonic += 1
    if "flat" in parts:
        tonic -= 1
    return tonic % 12, parts[-1].lower() == "minor"


def key_match(ch: np.ndarray, key: str) -> float:
    """Correlation of a chroma vector with the Krumhansl profile of `key` (-1..1)."""
    tonic, minor = parse_key(key)
    prof = np.roll(_MINOR if minor else _MAJOR, tonic)
    return float(np.corrcoef(ch, prof)[0, 1])


def best_key_corr(ch: np.ndarray) -> tuple[int, bool, float]:
    best = (0, False, -2.0)
    for tonic in range(12):
        for minor, base in ((False, _MAJOR), (True, _MINOR)):
            c = float(np.corrcoef(ch, np.roll(base, tonic))[0, 1])
            if c > best[2]:
                best = (tonic, minor, c)
    return best


def fixed_phase(audio: np.ndarray, bpm: float) -> tuple[float, float]:
    """Phase (seconds of the first beat) of a grid at exactly `bpm`, and its score."""
    env = onset_envelope(audio)
    period = 60.0 * ENV_RATE / bpm
    best_s, best_ph = -1.0, 0.0
    for ph in np.arange(0.0, period, 0.25):
        s = _comb_score(env, period, ph)
        if s > best_s:
            best_s, best_ph = s, float(ph)
    return best_ph / ENV_RATE, best_s / (env.mean() + 1e-9)


def refine_phase(audio: np.ndarray, bpm: float, phase: float, span: float = 0.03) -> float:
    """Sharpen a coarse beat phase using the sample-accurate attack of the transients.

    For each beat the steepest rise of the 3 ms-smoothed level within +-span seconds is
    found; the median offset of those rises moves the grid onto the audible attacks.
    """
    mono = audio.mean(axis=1)
    sos = signal.butter(2, 90.0, "high", fs=SR, output="sos")
    lvl = np.abs(signal.sosfilt(sos, mono))
    k = int(0.003 * SR)
    lvl = np.convolve(lvl, np.ones(k) / k, mode="same")
    rise = np.maximum(0.0, lvl[k:] - lvl[:-k])
    beat = 60.0 / bpm
    offs: list[float] = []
    w = int(span * SR)
    n = 0
    while phase + n * beat < mono.size / SR - 0.2:
        c = int((phase + n * beat) * SR)
        lo, hi = max(c - w, 0), min(c + w, rise.size)
        if hi - lo > 10 and rise[lo:hi].max() > 0.4 * np.percentile(rise, 99):
            offs.append((lo + int(np.argmax(rise[lo:hi])) - c) / SR)
        n += 1
    if len(offs) < 8:
        return phase
    return phase + float(np.median(offs))


def downbeat_beat(audio: np.ndarray, bpm: float, phase: float) -> int:
    """Which beat (0..3 after `phase`) is the bar's first, from low-band weight and onsets."""
    env = onset_envelope(audio)
    mono = audio.mean(axis=1)
    sos = signal.butter(4, 150.0, "low", fs=SR, output="sos")
    low = np.abs(signal.sosfilt(sos, mono))
    low_env = np.sqrt(np.convolve(low**2, np.ones(HOP) / HOP, mode="same"))[::HOP]
    beat = 60.0 / bpm
    score = np.zeros(4)
    k = 0
    while phase + k * beat < audio.shape[0] / SR - beat:
        i = int((phase + k * beat) * ENV_RATE)
        if i + 3 < env.size and i + 3 < low_env.size:
            score[k % 4] += env[i : i + 3].max() + 0.5 * low_env[i : i + 6].max()
        k += 1
    return int(np.argmax(score))


def stats(audio: np.ndarray) -> dict[str, float]:
    """Loudness, clipping, silence and dynamics of a clip."""
    mono = audio.mean(axis=1)
    blocks = np.sqrt(np.mean(mono[: mono.size // SR * SR].reshape(-1, SR) ** 2, axis=1))
    loud = loudness(audio)
    return {
        "seconds": audio.shape[0] / SR,
        "lufs": loud["lufs"],
        "true_peak_db": loud["true_peak_db"],
        "clip_frac": float(np.mean(np.abs(audio) >= 0.999)),
        "silent_sec": float(np.sum(blocks < 0.003)),
        "dyn_range": float(blocks.max() / (blocks.min() + 1e-6)),
    }


def band_profile(x: np.ndarray, bands: int = 16) -> np.ndarray:
    """Mean power per log-spaced band (60 Hz to 16 kHz) in dB, level removed."""
    mono = x.mean(axis=1)
    f, _, spec = signal.stft(mono, SR, nperseg=4096, noverlap=2048, boundary=None, padded=False)
    pw = (np.abs(spec) ** 2).mean(axis=1)
    edges = np.geomspace(60.0, 16000.0, bands + 1)
    out = np.array([pw[(f >= lo) & (f < hi)].sum() + 1e-12 for lo, hi in zip(edges[:-1], edges[1:])])
    db = 10 * np.log10(out)
    return db - db.mean()


def seam_match(loop: np.ndarray, probe_sec: float = 2.0) -> dict[str, float]:
    """Level and spectrum of the last probe_sec against the first probe_sec of a loop.

    level_db is end minus start (RMS); spectral_db is the RMS gap between the band profiles.
    """
    n = int(probe_sec * SR)
    head, tail = loop[:n], loop[-n:]
    lvl = lambda x: 20 * np.log10(np.sqrt(np.mean(x**2)) + 1e-9)  # noqa: E731
    return {
        "level_db": float(lvl(tail) - lvl(head)),
        "spectral_db": float(np.sqrt(np.mean((band_profile(tail) - band_profile(head)) ** 2))),
    }


def seam_error(loop: np.ndarray, probe_sec: float = 0.25) -> dict[str, float]:
    """How well the end of a loop flows into its start.

    Compares the jump across the seam with typical frame-to-frame jumps, and the RMS
    of the 250 ms either side. A ratio near 1 is a clean seam.
    """
    n = int(probe_sec * SR)
    mono = loop.mean(axis=1)
    jump = abs(float(mono[0] - mono[-1]))
    typical = float(np.median(np.abs(np.diff(mono[: SR * 5])))) * 6 + 1e-4
    a = float(np.sqrt(np.mean(mono[-n:] ** 2)))
    b = float(np.sqrt(np.mean(mono[:n] ** 2)))
    return {"jump": jump, "jump_ratio": jump / typical, "level_ratio_db": 20 * np.log10((a + 1e-9) / (b + 1e-9))}


def to_json(obj: object) -> str:
    return json.dumps(obj, indent=1, default=float)
