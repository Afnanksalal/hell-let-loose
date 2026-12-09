"""Automated listening QA for every shipped sound: the music loops, the voice set and the SFX set.

    python tools/genai/music/qa.py [music|voice|sfx ...] [--json report.json]

Music (assets/audio/music/tracks.json), per track:
  loudness      integrated LUFS within 1 LU of -14 and true peak at or under -1 dBTP
  clipping      no sample at full scale (a run of 3 or more samples at |x| >= 0.999)
  silence       no dropout (a 100 ms window under -60 dBFS) and no more than 0.3 s of quiet in all
  length        at least 75 s, a whole number of 4-beat bars, and the same as tracks.json says
  tempo         the loop's tempo against tracks.json, and the first half against the second half
  seam          the last 2 s against the first 2 s: level within 1.5 dB, spectral shape within
                9 dB (RMS over 16 bands), and no click (the jump across the join against the
                typical sample step)
  beatmap       battle tracks: the beatmap exists, validates and covers the loop length
Voice and SFX, per file: decodes, is not silent, no clipping, true peak at or under -0.3 dBTP,
no DC offset, no long leading or trailing silence; voice clips sit within 3 LU of -16 LUFS
(babble excepted) and have a viseme file that starts at 0 and ends closed.

Exit code 1 when any check fails.
"""

from __future__ import annotations

import json
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import numpy as np
from scipy import signal

sys.path.insert(0, str(Path(__file__).resolve().parent))
import analysis as A  # noqa: E402
import beatmap as BM  # noqa: E402

ROOT = Path(__file__).resolve().parents[3]
AUDIO = ROOT / "assets" / "audio"
MUSIC = AUDIO / "music"

TARGET_LUFS = -14.0
LUFS_TOL = 1.0
PEAK_MAX_DB = -1.0
MIN_LOOP_SEC = 75.0
SEAM_LEVEL_MAX_DB = 1.5
SEAM_SPECTRAL_MAX_DB = 9.0
SEAM_JUMP_MAX = 6.0
TEMPO_TOL = 0.01
TEMPO_HALVES_TOL = 0.01
VOICE_TARGET = -16.0
VOICE_TOL = 3.0
CLIP_LEVEL = 0.999
SFX_PEAK_MAX_DB = -0.3
EDGE_SILENCE_MAX = 0.6


def clip_runs(audio: np.ndarray) -> int:
    """How many places hold 3 or more samples in a row at full scale."""
    hot = (np.abs(audio) >= CLIP_LEVEL).any(axis=1)
    if not hot.any():
        return 0
    padded = np.concatenate([[0], hot.astype(np.int8), [0]])
    edges = np.diff(padded)
    starts, ends = np.where(edges == 1)[0], np.where(edges == -1)[0]
    return int(np.sum((ends - starts) >= 3))


def quiet_seconds(audio: np.ndarray, win_sec: float = 0.1, floor_db: float = -60.0) -> tuple[float, float, float]:
    """(total quiet seconds, leading quiet seconds, trailing quiet seconds) in 100 ms windows."""
    w = int(win_sec * A.SR)
    n = audio.shape[0] // w
    if n == 0:
        return 0.0, 0.0, 0.0
    mono = audio.mean(axis=1)[: n * w].reshape(n, w)
    rms = 20 * np.log10(np.sqrt((mono**2).mean(axis=1)) + 1e-9)
    quiet = rms < floor_db
    lead = trail = 0
    for q in quiet:
        if not q:
            break
        lead += 1
    for q in quiet[::-1]:
        if not q:
            break
        trail += 1
    return float(quiet.sum() * win_sec), lead * win_sec, trail * win_sec


def narrow_tempo(audio: np.ndarray, bpm: float, span: float = 0.03) -> float:
    """Tempo of `audio` by comb fit, searched only within +-span of `bpm` so a sub-beat pattern
    (off-beat hats, swing) cannot pull it to another grid."""
    env = A.onset_envelope(audio)
    best_s, best_bpm = -1.0, bpm
    for b in np.arange(bpm * (1 - span), bpm * (1 + span) + 1e-9, bpm * 0.001):
        period = 60.0 * A.ENV_RATE / b
        s = max(A._comb_score(env, period, ph) for ph in np.arange(0.0, period, 0.5))
        if s > best_s:
            best_s, best_bpm = s, float(b)
    return best_bpm


def half_tempos(audio: np.ndarray, bpm: float) -> tuple[float, float]:
    h = audio.shape[0] // 2
    return narrow_tempo(audio[:h], bpm), narrow_tempo(audio[h:], bpm)


def check_track(entry: dict) -> dict:
    fails: list[str] = []
    path = MUSIC / entry["file"]
    audio = A.decode(path)
    seconds = audio.shape[0] / A.SR
    bpm = float(entry["bpm"])
    loud = A.loudness(audio)
    peak = A.true_peak_db(audio)
    clips = clip_runs(audio)
    quiet, lead, trail = quiet_seconds(audio)
    seam = A.seam_match(audio)
    err = A.seam_error(audio)
    tempo = narrow_tempo(audio, bpm)
    a, b = half_tempos(audio, bpm)
    beats = seconds * bpm / 60.0

    if abs(loud["lufs"] - TARGET_LUFS) > LUFS_TOL:
        fails.append(f"loudness {loud['lufs']:.2f} LUFS, target {TARGET_LUFS} +-{LUFS_TOL}")
    if peak > PEAK_MAX_DB:
        fails.append(f"true peak {peak:.2f} dBTP over {PEAK_MAX_DB}")
    if clips:
        fails.append(f"{clips} clipped runs")
    if quiet > 0.3 or lead > 0.2 or trail > 0.2:
        fails.append(f"silence {quiet:.1f}s total, {lead:.1f}s lead, {trail:.1f}s trail")
    if seconds < MIN_LOOP_SEC:
        fails.append(f"only {seconds:.1f}s, needs {MIN_LOOP_SEC:.0f}s")
    if abs(beats - round(beats)) > 0.06 or round(beats) % 4:
        fails.append(f"{beats:.2f} beats is not a whole number of bars")
    if abs(seconds - float(entry["length_sec"])) > 0.05:
        fails.append(f"length {seconds:.3f}s but tracks.json says {entry['length_sec']}")
    if abs(tempo - bpm) / bpm > TEMPO_TOL:
        fails.append(f"tempo {tempo:.2f} against {bpm}")
    if abs(a - b) / bpm > TEMPO_HALVES_TOL:
        fails.append(f"tempo drifts {a:.2f} to {b:.2f}")
    if abs(seam["level_db"]) > SEAM_LEVEL_MAX_DB:
        fails.append(f"seam level step {seam['level_db']:+.2f} dB")
    if seam["spectral_db"] > SEAM_SPECTRAL_MAX_DB:
        fails.append(f"seam spectral gap {seam['spectral_db']:.1f} dB")
    if err["jump_ratio"] > SEAM_JUMP_MAX:
        fails.append(f"seam click {err['jump_ratio']:.1f}x the normal sample step")
    if entry.get("kind") == "battle":
        fails += check_beatmap(entry, seconds)
    return {
        "id": entry["id"], "seconds": round(seconds, 2), "lufs": round(loud["lufs"], 2), "true_peak_db": round(peak, 2),
        "clip_runs": clips, "quiet_sec": round(quiet, 2), "bpm": bpm, "tempo": round(tempo, 2),
        "tempo_halves": [round(a, 2), round(b, 2)], "seam_level_db": round(seam["level_db"], 2),
        "seam_spectral_db": round(seam["spectral_db"], 2), "seam_jump_ratio": round(err["jump_ratio"], 2), "fails": fails,
    }


def check_beatmap(entry: dict, seconds: float) -> list[str]:
    name = str(entry.get("beatmap", "")).replace("res://assets/audio/", "")
    path = AUDIO / name
    if not name or not path.exists():
        return ["beatmap missing"]
    data = json.loads(path.read_text(encoding="utf-8"))
    problems = BM.validate(data)
    out = [f"beatmap: {p}" for p in problems[:3]]
    beats = float(entry["length_beats"])
    if abs(float(data.get("length_beats", -1)) - beats) > 0.01:
        out.append(f"beatmap covers {data.get('length_beats')} beats, loop has {beats:.0f}")
    if abs(float(data.get("bpm", 0)) - float(entry["bpm"])) > 0.01:
        out.append(f"beatmap bpm {data.get('bpm')} against {entry['bpm']}")
    last = max((float(n["beat"]) for chart in data.get("charts", {}).values() for n in chart), default=0.0)
    if last > beats:
        out.append(f"beatmap has a note at beat {last:.1f}, loop has {beats:.0f}")
    return out


def check_clip(path: Path, kind: str) -> dict:
    fails: list[str] = []
    try:
        audio = A.decode(path)
    except Exception as exc:  # decode failure is a QA failure, not a crash
        return {"file": str(path.relative_to(AUDIO)), "fails": [f"does not decode: {exc}"]}
    if audio.shape[0] < int(0.05 * A.SR):
        return {"file": str(path.relative_to(AUDIO)), "fails": ["empty or under 50 ms"]}
    seconds = audio.shape[0] / A.SR
    rms_db = float(20 * np.log10(np.sqrt(np.mean(audio**2)) + 1e-9))
    peak = A.true_peak_db(audio)
    dc = float(np.abs(audio.mean(axis=0)).max())
    quiet, lead, trail = quiet_seconds(audio, 0.05)
    rel = path.relative_to(AUDIO)
    out: dict = {"file": str(rel).replace("\\", "/"), "seconds": round(seconds, 2), "rms_db": round(rms_db, 1), "true_peak_db": round(peak, 2)}
    if rms_db < -60.0:
        fails.append("silent")
    if clip_runs(audio):
        fails.append("clipped")
    if peak > SFX_PEAK_MAX_DB:
        fails.append(f"true peak {peak:.2f} dBTP")
    if dc > 0.02:
        fails.append(f"DC offset {dc:.3f}")
    if seconds > 0.4 and (lead > EDGE_SILENCE_MAX or trail > EDGE_SILENCE_MAX):
        fails.append(f"silence {lead:.2f}s lead, {trail:.2f}s trail")
    if kind == "voice":
        lufs = A.loudness(audio)["lufs"] if seconds >= 0.5 else None
        out["lufs"] = None if lufs is None else round(lufs, 1)
        if lufs is not None and "babble" not in path.parts and abs(lufs - VOICE_TARGET) > VOICE_TOL:
            fails.append(f"{lufs:.1f} LUFS, target {VOICE_TARGET} +-{VOICE_TOL}")
        fails += check_visemes(path)
    out["fails"] = fails
    return out


def check_visemes(path: Path) -> list[str]:
    side = path.with_suffix(".json")
    if not side.exists():
        return ["no viseme file"]
    data = json.loads(side.read_text(encoding="utf-8"))
    frames = data.get("frames", [])
    if not frames or float(frames[0][0]) != 0.0 or frames[-1][1] != "closed":
        return ["visemes must start at 0.0 and end closed"]
    times = [float(f[0]) for f in frames]
    if times != sorted(times):
        return ["visemes not sorted"]
    return []


def run_music() -> list[dict]:
    data = json.loads((MUSIC / "tracks.json").read_text(encoding="utf-8"))
    entries = data["tracks"]
    with ThreadPoolExecutor(4) as pool:
        return list(pool.map(check_track, entries))


def run_folder(kind: str) -> list[dict]:
    files = sorted((AUDIO / kind).rglob("*.ogg"))
    with ThreadPoolExecutor(8) as pool:
        return list(pool.map(lambda p: check_clip(p, kind), files))


def main(argv: list[str]) -> int:
    report_path = None
    if "--json" in argv:
        i = argv.index("--json")
        report_path = Path(argv[i + 1])
        argv = argv[:i] + argv[i + 2 :]
    which = argv or ["music", "voice", "sfx"]
    report: dict[str, list[dict]] = {}
    failed = 0
    for name in which:
        rows = run_music() if name == "music" else run_folder(name)
        report[name] = rows
        bad = [r for r in rows if r["fails"]]
        failed += len(bad)
        print(f"{name}: {len(rows)} checked, {len(bad)} failed")
        if name == "music":
            for r in rows:
                print(
                    f"  {r['id']:30s} {r['seconds']:6.1f}s {r['lufs']:6.2f} LUFS {r['true_peak_db']:6.2f} dBTP "
                    f"tempo {r['tempo']:7.2f}/{r['bpm']:<7} seam {r['seam_level_db']:+5.2f} dB {r['seam_spectral_db']:4.1f} spec "
                    f"jump {r['seam_jump_ratio']:4.1f} {'OK' if not r['fails'] else 'FAIL'}"
                )
        for r in bad[:60]:
            print(f"  FAIL {r.get('id') or r.get('file')}: {'; '.join(r['fails'])}")
    if report_path:
        report_path.write_text(json.dumps(report, indent=1), encoding="utf-8")
    print("QA " + ("FAILED" if failed else "passed"))
    return 1 if failed else 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
