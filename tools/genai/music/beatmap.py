"""Beatmaps from real audio, in the format of game/runtime/audio/hll_beatmap.gd.

The grid is the track's bpm from beat 0 (every loop starts on a downbeat, so offset_sec is 0).
Onset strength is measured on the decoded loop; a note may sit only on a 16th-note slot with a
real onset. The lane follows the spectral centroid at that onset (low sounds left, bright
sounds right), so the chart plays the music's contour. Three tiers:

  easy    whole beats with a clear onset, at most one note per beat
  normal  8th-note slots with onsets, plus the clear beats
  hard    16th-note slots with onsets, plus normal
"""

from __future__ import annotations

import numpy as np
from scipy import signal

SR = 48000
HOP = 240
LANES = 4


def _features(audio: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    mono = audio.mean(axis=1)
    f, _, spec = signal.stft(mono, SR, nperseg=1024, noverlap=1024 - HOP, boundary=None, padded=False)
    mag = np.abs(spec)
    logm = np.log1p(mag * 20.0)
    flux = np.maximum(0.0, np.diff(logm, axis=1))
    w = np.where(f < 4000.0, 1.0, 0.5)[:, None]
    env = np.concatenate([[0.0], (flux * w).sum(axis=0)])
    cent = (mag * f[:, None]).sum(axis=0) / (mag.sum(axis=0) + 1e-9)
    return env, cent


def generate(audio: np.ndarray, bpm: float, length_beats: int) -> dict:
    env, cent = _features(audio)
    env = env / (np.percentile(env, 99) + 1e-9)
    fps = SR / HOP
    spb = 60.0 / bpm
    slots = length_beats * 4
    strength = np.zeros(slots)
    centroid = np.zeros(slots)
    half = int(0.025 * fps)
    for s in range(slots):
        c = int(round(s * spb / 4.0 * fps))
        lo, hi = max(c - half, 0), min(c + half + 1, env.size)
        if hi <= lo:
            continue
        peak = lo + int(np.argmax(env[lo:hi]))
        strength[s] = env[peak]
        centroid[s] = float(np.mean(cent[peak : min(peak + 4, cent.size)]))
    live = strength > 0.12
    cuts = np.percentile(centroid[live], [25, 50, 75]) if live.sum() > 8 else [500, 1000, 2000]

    def lane_of(s: int) -> int:
        return int(np.searchsorted(cuts, centroid[s]))

    beat_slots = np.array([s % 4 == 0 for s in range(slots)])
    eighth = np.array([s % 2 == 0 for s in range(slots)])
    every = np.ones(slots, dtype=bool)

    def pct(mask: np.ndarray, q: float) -> float:
        v = strength[mask & live]
        return float(np.percentile(v, q)) if v.size else 1.0

    def pick(mask: np.ndarray, thr: float) -> set[int]:
        return {int(s) for s in np.nonzero(mask & (strength >= thr))[0]}

    easy = pick(beat_slots, pct(beat_slots, 35))
    normal = pick(eighth, pct(eighth, 50)) | pick(beat_slots, pct(beat_slots, 25))
    hard = pick(every, pct(every, 62)) | normal
    # The battle pads short move charts from the easy chart: every 16 beats needs notes.
    for seg in range(0, length_beats, 16):
        have = [s for s in easy if seg * 4 <= s < (seg + 16) * 4]
        if len(have) < 6:
            extra = sorted(
                (s for s in range(seg * 4, min((seg + 16) * 4, slots)) if beat_slots[s] and s not in easy),
                key=lambda s: -strength[s],
            )
            easy.update(extra[: 6 - len(have)])
    easy |= set()
    normal |= easy
    hard |= normal
    charts = {}
    for name, chosen in (("easy", easy), ("normal", normal), ("hard", hard)):
        # Quartiles of this tier's own notes, so every tier uses all four lanes evenly.
        own = np.array([centroid[s] for s in chosen])
        tier_cuts = np.percentile(own, [25, 50, 75]) if own.size > 8 else cuts
        charts[name] = _notes(sorted(chosen), lambda s, c=tier_cuts: int(np.searchsorted(c, centroid[s])))
    return {"bpm": bpm, "beats_per_bar": 4, "offset_sec": 0.0, "length_beats": float(length_beats), "charts": charts}


def _notes(slots: list[int], lane_of) -> list[dict]:
    notes: list[dict] = []
    last_at: dict[int, int] = {}
    run, prev = 0, -1
    for s in slots:
        lane = lane_of(s)
        run = run + 1 if lane == prev else 1
        if run >= 3:
            lane = lane + 1 if lane < LANES - 1 else lane - 1
            run = 1
        if last_at.get(lane, -9) >= s - 1:
            lane = (lane + 2) % LANES
        last_at[lane] = s
        prev = lane
        notes.append({"beat": s / 4.0, "lane": lane})
    return notes


def validate(data: dict) -> list[str]:
    """The checks of HllBeatmap.validate, in Python."""
    errors: list[str] = []
    if data["bpm"] <= 0 or data["length_beats"] <= 0:
        errors.append("bpm and length_beats must be positive")
    for name in ("easy", "normal", "hard"):
        chart = data["charts"].get(name)
        if not chart:
            errors.append(f"{name}: empty")
            continue
        seen, last = set(), -1.0
        for n in chart:
            if not 0 <= n["lane"] < LANES:
                errors.append(f"{name}: lane {n['lane']}")
            if not 0 <= n["beat"] < data["length_beats"]:
                errors.append(f"{name}: beat {n['beat']} outside")
            if n["beat"] < last:
                errors.append(f"{name}: unsorted at {n['beat']}")
            if (n["beat"], n["lane"]) in seen:
                errors.append(f"{name}: duplicate {n['beat']}")
            seen.add((n["beat"], n["lane"]))
            last = n["beat"]
    return errors


def summary(data: dict) -> dict:
    return {k: {"notes": len(c), "per_beat": round(len(c) / data["length_beats"], 2)} for k, c in data["charts"].items()}
