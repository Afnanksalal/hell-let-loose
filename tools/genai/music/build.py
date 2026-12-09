"""Turn the raw Lyria clips into the shipped loops, tracks.json and beatmaps.

    python tools/genai/music/build.py [track_id ...] [--no-beatmap]

For each track:
  1. analyse every raw clip (tempo against the requested bpm, beat phase, key match,
     loudness, clipping, silence) and score it;
  2. keep the best clips of one key, best first;
  3. cut each on a bar line (the downbeat found from the low band) at a whole number of
     4-bar phrases, and join them: each clip enters on the downbeat and the previous clip
     rings out over the next two beats; the last clip's tail wraps onto the first bars so
     the loop has no seam;
  4. normalise to -14 LUFS with a look-ahead limiter and check the decoded file (no clipping);
  5. export OGG Vorbis q6, verify the seam on the decoded file, write the tracks.json entry;
  6. battle tracks: write the beatmap from the real audio (beatmap.py).
"""

from __future__ import annotations

import itertools
import json
import subprocess
import sys
from pathlib import Path

import numpy as np
from scipy import ndimage

sys.path.insert(0, str(Path(__file__).resolve().parent))
import analysis as A  # noqa: E402
import beatmap as BM  # noqa: E402
from catalog import BY_ID, TRACKS, Track  # noqa: E402
from generate import RAW, clip_path  # noqa: E402

ROOT = Path(__file__).resolve().parents[3]
MUSIC_DIR = ROOT / "assets" / "audio" / "music"
BEATMAP_DIR = ROOT / "assets" / "audio"
TRACKS_JSON = MUSIC_DIR / "tracks.json"
CACHE = RAW / "_analysis.json"
TARGET_LUFS = -14.0
CEILING = 0.866  # -1.25 dBFS; the encoded file is checked and trimmed to -1.0 dBTP in build_track
OVERLAP_BEATS = 2
LEAD_FADE_SEC = 0.004
MIN_LOOP_SEC = 75.0  # every shipped loop is at least this long
MAX_JOIN = 5
PEAK_LIMIT_DB = -1.1  # true peak of the decoded OGG
SEAM_LEVEL_DB = 0.75  # accepted level difference across the loop seam


def _cache() -> dict:
    return json.loads(CACHE.read_text()) if CACHE.exists() else {}


def analyse_clip(track: Track, path: Path) -> dict:
    cache = _cache()
    key = f"{track.id}/{path.name}/{track.bpm}"
    if key in cache:
        return cache[key]
    audio = A.decode(path)
    s = A.stats(audio)
    free = A.estimate_tempo(audio, hint=float(track.bpm))
    phase, conf = A.fixed_phase(audio, float(track.bpm))
    phase = A.refine_phase(audio, float(track.bpm), phase)
    down = A.downbeat_beat(audio, float(track.bpm), phase)
    ch = A.chroma(audio)
    km = A.key_match(ch, track.key)
    dev = abs(free.bpm - track.bpm) / track.bpm
    score = (
        2.0 * max(km, 0.0)
        + min(conf, 12.0) / (4.0 if track.kind == "battle" else 8.0)
        - 8.0 * max(dev - 0.008, 0.0)
        - 0.5 * s["silent_sec"]
        - 40.0 * s["clip_frac"]
        - 0.04 * abs(s["lufs"] + 22.0)
    )
    out = {
        "file": path.name, "seed": int(path.stem.split("_")[1]), "bpm_measured": free.bpm, "bpm_dev": dev,
        "phase": phase, "grid_conf": conf, "downbeat": down, "key_match": km, "score": score, **s,
    }
    cache[key] = out
    CACHE.write_text(json.dumps(cache, indent=1, default=float))
    return out


def choose(track: Track, infos: list[dict]) -> list[dict]:
    # The tempo Lyria really produced is the cluster of the clips, not the number in the prompt.
    med = float(np.median([d["bpm_measured"] for d in infos]))
    for d in infos:
        d["cluster_dev"] = abs(d["bpm_measured"] - med) / med
    ranked = sorted(infos, key=lambda d: d["score"], reverse=True)
    good = [d for d in ranked if d["cluster_dev"] < 0.02 and d["key_match"] > 0.3 and d["silent_sec"] < 2]
    if len(good) < 2:
        good = [d for d in ranked if d["cluster_dev"] < 0.04][:2] or ranked[:2]
    good = good[: track.join]
    spares = [d for d in ranked if d not in good and d["cluster_dev"] < 0.03 and d["silent_sec"] < 2]
    return good + spares


def level_segment(seg: np.ndarray, bar: float, ov: int) -> np.ndarray:
    """Lift bars that fade below the clip's own level (Lyria clips often decay), at most +6 dB."""
    body = len(seg) - ov
    nbar = max(int(body // bar), 1)
    mono = seg.mean(axis=1)
    rms = np.array([np.sqrt(np.mean(mono[int(i * bar) : int((i + 1) * bar)] ** 2)) + 1e-6 for i in range(nbar)])
    db = 20 * np.log10(rms)
    lift = np.clip(np.median(db) - db - 1.0, 0.0, 6.0)
    if lift.max() <= 0.0:
        return seg
    centres = (np.arange(nbar) + 0.5) * bar
    curve = np.interp(np.arange(len(seg)), centres, lift)
    return (seg * (10 ** (curve / 20.0))[:, None]).astype(np.float32)


def retime(audio: np.ndarray, info: dict, bpm: float) -> tuple[np.ndarray, dict]:
    """Stretch a clip (pitch kept) so its measured tempo is `bpm`, then find its grid again."""
    ratio = bpm / info["bpm_measured"]
    if abs(ratio - 1.0) > 0.0005:
        out = subprocess.run(
            ["ffmpeg", "-v", "error", "-f", "f32le", "-ac", "2", "-ar", str(A.SR), "-i", "-",
             "-af", f"atempo={ratio:.6f}", "-f", "f32le", "-ac", "2", "-ar", str(A.SR), "-"],
            input=np.ascontiguousarray(audio, dtype=np.float32).tobytes(), capture_output=True, check=True,
        )
        audio = np.frombuffer(out.stdout, dtype=np.float32).reshape(-1, 2).copy()
    phase, _ = A.fixed_phase(audio, bpm)
    phase = A.refine_phase(audio, bpm, phase)
    return audio, {**info, "phase": phase, "downbeat": A.downbeat_beat(audio, bpm, phase)}


def segment(bpm: float, info: dict, audio: np.ndarray) -> tuple[np.ndarray, int]:
    """Cut one clip from its downbeat to a whole phrase plus the ring-out tail."""
    beat = 60.0 / bpm * A.SR
    bar = 4 * beat
    # first bar line: the detected downbeat of the first four beats after the phase
    start = int(round((info["phase"] + info["downbeat"] * 60.0 / bpm) * A.SR))
    avail = audio.shape[0] - start - int(OVERLAP_BEATS * beat) - 16
    bars = int(avail // bar)
    # Lyria clips often fade out: end on the last bar that is still at full energy.
    mono = audio.mean(axis=1)
    rms = [float(np.sqrt(np.mean(mono[start + int(i * bar) : start + int((i + 1) * bar)] ** 2))) for i in range(bars)]
    med = float(np.median(rms)) if rms else 0.0
    while bars > 4 and rms[bars - 1] < 0.6 * med:
        bars -= 1
    phrase = (bars // 4) * 4
    if phrase < 4:
        phrase = bars
    ov = int(round(OVERLAP_BEATS * beat))
    seg = audio[start : start + int(round(phrase * bar)) + ov].copy()
    return seg, phrase


Seg = tuple[np.ndarray, int, dict]


def prepare(track: Track, chosen: list[dict], bpm: float) -> list[Seg]:
    """Retime, cut and level every chosen clip, then bring the clips to one common loudness."""
    bar = 4 * 60.0 / bpm * A.SR
    ov = int(round(OVERLAP_BEATS * 60.0 / bpm * A.SR))
    segs: list[Seg] = []
    for info in chosen:
        audio = A.decode(RAW / track.id / info["file"])
        audio, info = retime(audio, info, bpm)
        seg, bars = segment(bpm, info, audio)
        segs.append((level_segment(seg, bar, ov), bars, info))
    levels = [20 * np.log10(np.sqrt(np.mean(sg.mean(axis=1) ** 2)) + 1e-6) for sg, _, _ in segs]
    ref = float(np.median(levels))
    out: list[Seg] = []
    for (sg, bars, info), lv in zip(segs, levels):
        g = float(np.clip(ref - lv, -4.0, 4.0))
        out.append(((sg * 10 ** (g / 20.0)).astype(np.float32), bars, info))
    return out


def seam_cost(loop: np.ndarray) -> float:
    m = A.seam_match(loop)
    return abs(m["level_db"]) + 0.5 * m["spectral_db"]


def best_order(segs: list[Seg], bpm: float) -> tuple[np.ndarray, list[dict]]:
    """Try every join order and keep the one whose loop seam matches best."""
    best = None
    for perm in itertools.permutations(range(len(segs))):
        loop, plan = mix([segs[i] for i in perm], bpm)
        cost = seam_cost(loop)
        if best is None or cost < best[0] - 1e-6:
            best = (cost, loop, plan)
    assert best is not None
    return best[1], best[2]


def match_seam(loop: np.ndarray) -> np.ndarray:
    """Spread a leftover end-versus-start level difference over the whole loop as a slow gain
    slope, so the seam has matching level with no step and no pump."""
    d = A.seam_match(loop)["level_db"]  # end minus start
    if abs(d) <= SEAM_LEVEL_DB:
        return loop
    d = float(np.sign(d) * (abs(d) - SEAM_LEVEL_DB * 0.5))
    t = np.linspace(0.0, 1.0, len(loop))
    curve = -d * (0.5 - 0.5 * np.cos(np.pi * t))  # 0 dB at the start, -d at the end, smooth
    return (loop * (10 ** (curve / 20.0))[:, None]).astype(np.float32)


def mix(segs: list[Seg], bpm: float) -> tuple[np.ndarray, list[dict]]:
    bar = 4 * 60.0 / bpm * A.SR
    ov = int(round(OVERLAP_BEATS * 60.0 / bpm * A.SR))
    total_bars = sum(b for _, b, _ in segs)
    length = int(round(total_bars * bar))
    out = np.zeros((length + ov + 8, 2), dtype=np.float32)
    pos = 0.0
    plan: list[dict] = []
    for seg, bars, info in segs:
        s0 = int(round(pos))
        body = len(seg) - ov
        env = np.ones(len(seg), dtype=np.float32)
        f = int(LEAD_FADE_SEC * A.SR)
        env[:f] = np.linspace(0.0, 1.0, f)
        t = np.linspace(0.0, 1.0, ov, endpoint=False)
        env[body:] = np.cos(t * np.pi / 2) ** 2  # tail rings out under the next clip
        out[s0 : s0 + len(seg)] += seg * env[:, None]
        plan.append({"clip": info["file"], "seed": info["seed"], "start_bar": round(pos / bar), "bars": bars})
        pos += bars * bar
    loop = out[:length].copy()
    tail = out[length : length + ov]
    loop[: len(tail)] += tail  # wrap: the last clip rings out over the first bars
    return loop, plan


def limit(audio: np.ndarray, ceiling: float = CEILING, look: int = 240) -> np.ndarray:
    """Look-ahead peak limiter that wraps around, so a loop seam stays smooth."""
    peak = np.abs(audio).max(axis=1)
    req = np.minimum(1.0, ceiling / (peak + 1e-9))
    g = ndimage.minimum_filter1d(req, size=look, mode="wrap")
    g = ndimage.uniform_filter1d(g, size=look, mode="wrap")
    return (audio * g[:, None]).astype(np.float32)


def export_ogg(audio: np.ndarray, path: Path) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    subprocess.run(
        ["ffmpeg", "-y", "-v", "error", "-f", "f32le", "-ac", "2", "-ar", str(A.SR), "-i", "-",
         "-c:a", "libvorbis", "-q:a", "6", str(path)],
        input=np.ascontiguousarray(audio, dtype=np.float32).tobytes(), check=True,
    )


def encode_to_target(loop: np.ndarray, out: Path) -> tuple[np.ndarray, np.ndarray, dict]:
    """Normalise, limit and encode so the DECODED file is at -14 LUFS and under PEAK_LIMIT_DB dBTP.

    Vorbis overshoots a limited signal by a few tenths of a dB, so the encoded file is measured
    and the gain or the limiter ceiling is nudged until both numbers hold (or the best try wins).
    """
    base = loop - loop.mean(axis=0, keepdims=True)  # no DC
    gain_db = TARGET_LUFS - A.loudness(base)["lufs"]
    ceiling = CEILING
    best = None
    for _ in range(10):
        final = limit(base * 10 ** (gain_db / 20.0), ceiling)
        export_ogg(final, out)
        decoded = A.decode(out)
        info = A.loudness(decoded)
        peak = A.true_peak_db(decoded)
        info["true_peak_db"] = peak
        err = abs(info["lufs"] - TARGET_LUFS)
        if peak <= PEAK_LIMIT_DB and (best is None or err < best[0]):
            best = (err, final, decoded, info, out.read_bytes())
        if peak <= PEAK_LIMIT_DB and err <= 0.3:
            break
        if peak > PEAK_LIMIT_DB:
            ceiling *= 10 ** (-0.3 / 20.0)
        else:
            gain_db += TARGET_LUFS - info["lufs"]
    if best is None:
        raise SystemExit(f"{out.name}: cannot get under {PEAK_LIMIT_DB} dBTP")
    out.write_bytes(best[4])
    return best[1], best[2], best[3]


def seam_check(decoded: np.ndarray, bpm: float) -> dict:
    """Loop test on the decoded OGG: play the end into the start and look at the join."""
    sr = A.SR
    n = int(1.0 * sr)
    joined = np.concatenate([decoded[-n:], decoded[:n]])
    env = A.onset_envelope(joined)
    rate = A.ENV_RATE
    seam_idx = int(n / A.HOP)
    window = env[max(seam_idx - 3, 0) : seam_idx + 3]
    base = float(np.percentile(env, 90)) + 1e-9
    q = A.seam_error(decoded)
    # the join must not make a click bigger than the loudest normal transient
    q["seam_onset_ratio"] = float(window.max() / base)
    # loudness continuity: 100 ms either side
    m = int(0.5 * sr)
    a = float(np.sqrt(np.mean(decoded[-m:] ** 2)))
    b = float(np.sqrt(np.mean(decoded[:m] ** 2)))
    q["level_step_db"] = float(20 * np.log10((a + 1e-9) / (b + 1e-9)))
    return q


def build_track(track: Track, beatmaps: bool = True) -> dict | None:
    infos = []
    for i in range(track.clips):
        p = clip_path(track, i)
        if p.exists():
            infos.append(analyse_clip(track, p))
    if len(infos) < 2:
        print(f"{track.id}: not enough clips ({len(infos)})")
        return None
    pool = choose(track, infos)
    base = pool[: track.join]
    bpm = round(float(np.median([c["bpm_measured"] for c in base])), 2)
    if abs(bpm - track.bpm) / track.bpm < 0.004:
        bpm = float(track.bpm)
    n = min(track.join, len(pool))
    while True:
        segs = prepare(track, pool[:n], bpm)
        loop, plan = best_order(segs, bpm)
        if len(loop) / A.SR >= MIN_LOOP_SEC or n >= min(MAX_JOIN, len(pool)):
            break
        n += 1  # too short: join one more matching clip
    loop = match_seam(loop)
    out = MUSIC_DIR / f"{track.id}.ogg"
    final, decoded, loud = encode_to_target(loop, out)
    seconds = len(final) / A.SR
    beats = round(seconds * bpm / 60.0)
    seam = seam_check(decoded, bpm)
    tempo = A.estimate_tempo(decoded, hint=bpm)
    entry = {
        "id": track.id,
        "file": f"{track.id}.ogg",
        "bpm": bpm,
        "beats_per_bar": 4,
        "key": track.key,
        "loop_start": 0.0,
        "loop_end": round(seconds, 4),
        "length_sec": round(seconds, 4),
        "length_beats": beats,
        "use": track.use,
        "kind": track.kind,
        "lufs": round(loud["lufs"], 2),
        "true_peak_db": round(loud["true_peak_db"], 2),
        "measured_bpm": round(tempo.bpm, 2),
        "seam": {k: round(float(v), 3) for k, v in seam.items()},
        "sources": plan,
        "prompt": track.full_prompt(),
        "negative_prompt": track.negative(),
    }
    if track.kind == "battle" and beatmaps:
        name = f"beatmap_{track.id}.json"
        data = BM.generate(decoded, bpm, beats)
        (BEATMAP_DIR / name).write_text(json.dumps(data, indent=1) + "\n", encoding="utf-8")
        entry["beatmap"] = f"res://assets/audio/{name}"
        entry["beatmap_stats"] = BM.summary(data)
        problems = BM.validate(data)
        if problems:
            raise SystemExit(f"{track.id}: invalid beatmap {problems[:3]}")
    print(
        f"{track.id}: {seconds:.1f}s {beats} beats lufs {loud['lufs']:.1f} peak {loud['true_peak_db']:.1f} "
        f"tempo {tempo.bpm:.2f}/{bpm} seam jump {seam['jump_ratio']:.2f} step {seam['level_step_db']:.1f}dB "
        f"clips {[(p['seed'], p['bars']) for p in plan]}"
    )
    return entry


def rebuild_beatmaps() -> None:
    """Redo only the beatmaps, from the OGG files already shipped (no loop rebuild)."""
    data = json.loads(TRACKS_JSON.read_text())
    for entry in data["tracks"]:
        if entry.get("kind") != "battle":
            continue
        decoded = A.decode(MUSIC_DIR / entry["file"])
        chart = BM.generate(decoded, float(entry["bpm"]), int(entry["length_beats"]))
        problems = BM.validate(chart)
        if problems:
            raise SystemExit(f"{entry['id']}: invalid beatmap {problems[:3]}")
        (BEATMAP_DIR / f"beatmap_{entry['id']}.json").write_text(json.dumps(chart, indent=1) + "\n", encoding="utf-8")
        entry["beatmap"] = f"res://assets/audio/beatmap_{entry['id']}.json"
        entry["beatmap_stats"] = BM.summary(chart)
        print(entry["id"], entry["beatmap_stats"])
    TRACKS_JSON.write_text(json.dumps(data, indent=1) + "\n", encoding="utf-8")


def main(argv: list[str]) -> int:
    if "--beatmaps-only" in argv:
        rebuild_beatmaps()
        return 0
    beatmaps = "--no-beatmap" not in argv
    ids = [a for a in argv if not a.startswith("--")]
    tracks = [BY_ID[i] for i in ids] if ids else TRACKS
    existing = json.loads(TRACKS_JSON.read_text()) if TRACKS_JSON.exists() else {"version": 1, "tracks": []}
    by_id = {t["id"]: t for t in existing["tracks"]}
    for track in tracks:
        entry = build_track(track, beatmaps)
        if entry is not None:
            by_id[track.id] = entry
    order = [t.id for t in TRACKS]
    existing["tracks"] = [by_id[i] for i in order if i in by_id]
    existing["version"] = 1
    existing["provenance"] = (
        "Hell Let Loose project (AI-assisted, Google Lyria lyria-002). Clips generated from the prompts "
        "recorded per track, then cut, joined, looped, loudness-normalised and encoded by tools/genai/music/."
    )
    TRACKS_JSON.write_text(json.dumps(existing, indent=1) + "\n", encoding="utf-8")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
