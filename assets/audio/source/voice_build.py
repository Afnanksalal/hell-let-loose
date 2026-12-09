"""Builds every voice asset of Hell Let Loose: script, cast, TTS, processing, visemes, manifest.

Run from the repo root:

    set HLL_WORKER=v & set HLL_WORKER_CAP_USD=15
    python assets/audio/source/voice_build.py script     # write the voice script (no cost)
    python assets/audio/source/voice_build.py cost       # print the TTS cost of what is missing
    python assets/audio/source/voice_build.py synth      # paid: TTS every missing take (raw WAV cache)
    python assets/audio/source/voice_build.py process    # ffmpeg: clean, FX, -16 LUFS, OGG + visemes
    python assets/audio/source/voice_build.py manifest   # write assets/audio/voice/manifest.json

Raw TTS takes are cached in D:\\hll-genai\\voice-raw (outside the repo), keyed by voice and text,
so a re-run never pays twice for the same take. See docs/audio/voice-cast.md for the cast and
docs/audio/voice-system.md for the runtime contract.
"""

from __future__ import annotations

import hashlib
import json
import os
import re
import subprocess
import sys
import wave
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tools" / "genai"))

VOICE_DIR = ROOT / "assets" / "audio" / "voice"
LOCALE = ROOT / "game" / "data" / "locale" / "en.json"
LINES_DIR = ROOT / "game" / "data" / "lines"
RAW_DIR = Path(os.environ.get("HLL_VOICE_RAW", r"D:\hll-genai\voice-raw"))
SCRIPT = VOICE_DIR / "script.json"
MANIFEST = VOICE_DIR / "manifest.json"
SAMPLE_RATE = 44100
TARGET_LUFS = -16.0
VISEME_FPS = 24.0
MOUTHS = ["closed", "open", "o", "wide", "smile", "frown"]

# --- cast ------------------------------------------------------------------------------------
# Each cast member: TTS voice, speaking rate, ffmpeg colour (after cleanup, before loudnorm).
GB = "en-GB-Chirp3-HD-"
US = "en-US-Chirp3-HD-"
CAST: dict[str, dict] = {
    "narrator": {"voice": GB + "Sadaltager", "rate": 0.96, "fx": "", "role": "Narrator: theatrical, warm, dry-sarcastic storyteller"},
    "mum": {"voice": US + "Sulafat", "rate": 1.02, "fx": "", "role": "Mum: warm, quick, over-tired, sees everything"},
    "dad": {"voice": US + "Umbriel", "rate": 0.98, "fx": "", "role": "Dad: easy-going, sleepy, coffee-powered"},
    "neighbour_a": {"voice": GB + "Gacrux", "rate": 1.0, "fx": "", "role": "Neighbour (Mrs. Hedge): nosy, mature, gossipy"},
    "neighbour_b": {"voice": US + "Orus", "rate": 0.98, "fx": "", "role": "Neighbour (Mr. Gnome): firm, prickly, hedge-war veteran"},
    "elder_gran": {"voice": GB + "Vindemiatrix", "rate": 0.9, "fx": "", "role": "Elder (Gran): gentle, slow, sweet"},
    "elder_gramps": {"voice": GB + "Schedar", "rate": 0.88, "fx": "", "role": "Elder (Gramps): even, low, kind"},
    "mentor_grumpy_grandpa": {"voice": GB + "Algenib", "rate": 0.9, "fx": "", "role": "Grumpy Grandpa: gravelly"},
    "mentor_sneaky_aunt": {"voice": US + "Despina", "rate": 1.04, "fx": "", "role": "Sneaky Aunt: smooth, conspiratorial"},
    "mentor_dog_whisperer": {"voice": US + "Achird", "rate": 1.0, "fx": "", "role": "Dog Whisperer Next Door: friendly"},
    "mentor_drill_nanny": {"voice": GB + "Kore", "rate": 1.06, "fx": "", "role": "Drill Nanny: firm, clipped"},
    "mentor_gossip_granny": {"voice": US + "Pulcherrima", "rate": 1.08, "fx": "", "role": "Gossip Granny: forward, fast talker"},
    "boss_generic": {"voice": US + "Alnilam", "rate": 0.92, "fx": "rubberband=pitch=0.8,aecho=0.8:0.6:60:0.3", "role": "Any monster (story asides): deep and echoing"},
    "boss_bathtime_kraken": {"voice": US + "Charon", "rate": 0.95, "fx": "rubberband=pitch=0.78,chorus=0.6:0.9:40|55:0.4|0.32:0.3|0.5:1.5|2.2,aecho=0.7:0.5:30:0.3", "role": "Bathtime Kraken: gurgling, bubbly"},
    "boss_lullaby_banshee": {"voice": GB + "Leda", "rate": 0.92, "fx": "rubberband=pitch=1.12,vibrato=f=5.5:d=0.35,aecho=0.8:0.85:140|300:0.45|0.3", "role": "Lullaby Banshee: wavering, haunted"},
    "boss_dust_bunny_queen": {"voice": GB + "Aoede", "rate": 1.0, "fx": "rubberband=pitch=1.2,aecho=0.8:0.4:25:0.25", "role": "Dust Bunny Queen: regal, squeaky"},
    "boss_mirror_baby": {"voice": US + "Puck", "rate": 1.05, "fx": "rubberband=pitch=1.3,chorus=0.7:0.9:20|35:0.5|0.45:0.4|0.6:1|1.7,aphaser=type=t:speed=0.6", "role": "Mirror Baby: doubled, glassy"},
    "boss_dentist_phantom": {"voice": GB + "Iapetus", "rate": 0.94, "fx": "rubberband=pitch=0.9,highpass=f=180,aecho=0.8:0.8:200:0.4", "role": "Dentist Phantom: thin, cold, cavernous"},
    "boss_broccoli_lich": {"voice": GB + "Enceladus", "rate": 0.86, "fx": "rubberband=pitch=0.74,lowpass=f=5000,aecho=0.8:0.7:90|180:0.4|0.25", "role": "Broccoli Lich: breathy, ancient"},
    "boss_vacuum_wraith": {"voice": US + "Fenrir", "rate": 1.02, "fx": "rubberband=pitch=0.85,flanger=delay=3:depth=4:speed=0.8,tremolo=f=14:d=0.3", "role": "Vacuum Wraith: whirring"},
    "boss_mismatched_sock_monster": {"voice": US + "Zubenelgenubi", "rate": 0.92, "fx": "rubberband=pitch=0.7,lowpass=f=3800", "role": "Mismatched Sock Monster: lumpy, low"},
}
# Babies never speak words: TTS gibberish pitched up (pitch, tempo per voice).
BABIES: dict[str, dict] = {
    "baby_a": {"voice": US + "Leda", "pitch": 1.55, "tempo": 1.08},
    "baby_b": {"voice": US + "Zephyr", "pitch": 1.45, "tempo": 1.0},
    "baby_c": {"voice": US + "Puck", "pitch": 1.75, "tempo": 1.1},
    "baby_d": {"voice": US + "Fenrir", "pitch": 1.68, "tempo": 0.96},
}
BABBLE: dict[str, list[str]] = {
    "happy": ["Ba ba! Dada goo!", "Ah-boo! Bah bah bah!", "Mmm, gaga! Ba!"],
    "sneaky": ["Shh. Bup bup... dee.", "Hee. Psst, ba-ba.", "Mm-hm. Dub dub."],
    "scared": ["Uh-oh... mama?", "Ehh? Nuh... nuh-uh.", "Ooh... wah?"],
    "battle_cry": ["BAAAH! Ga-ga-GA!", "Yaaah! Boo-BAH!", "Dadadada-DAH!"],
    "hurt": ["Owwie! Wah!", "Eep! Ow-ow.", "Ah! Waah."],
    "victory": ["Yay! Ba-ba-BAH!", "Woo! Gaga-goo!", "Tada! Hee hee!"],
    "giggle": ["Hee hee hee!", "Ha ha! Hee-hee!", "Teehee hee!"],
    "cry": ["Waaah! Waaah!", "Wah-hah-haaah!", "Uwaaah! Mama!"],
}
# Short voiced barks for combinatorial lines: situation -> takes. Shared by grown-up cast;
# bosses get their own growls.
BARKS_HUMAN: dict[str, list[str]] = {
    "reaction": ["Hmm. I see.", "Huh!", "Oh, really?", "Well, well."],
    "greeting": ["Hello there!", "Oh, hi!", "Look who it is!"],
    "alarm": ["What was that?!", "Hey! Hey!", "Oh no. No no no."],
    "laugh": ["Ha ha ha!", "Heh heh.", "Oh, ha!"],
}
BARKS_NARRATOR: dict[str, list[str]] = {
    "reaction": ["Hmm. Indeed.", "Well. Quite.", "Ah. Of course."],
    "greeting": ["Ahem. Where were we?", "And so, dear listener..."],
    "alarm": ["Oh dear.", "Oh, this will not end well."],
    "laugh": ["Ha! Marvellous.", "Heh. Naturally."],
}
BARKS_BOSS: dict[str, list[str]] = {
    "reaction": ["Hrrm.", "Hmm? What is this?", "Graah."],
    "greeting": ["Welcome, tiny ones.", "Ahh. Visitors."],
    "alarm": ["WHAT?!", "Impossible!"],
    "laugh": ["Mwa ha ha ha!", "Heh heh heh."],
}
PARENT_GAGS = {"dad_coffee": "dad", "mom_laundry": "mum"}
HOUSEHOLD_SEEN_LINES = ["I SAW that!", "Hey! Little gremlin!", "Gotcha!", "Nope. Back to bed.", "Whose baby is that? Mine!"]

PLACEHOLDER = re.compile(r"\{[a-z_]+\}|%[sd]")
SENTENCE = re.compile(r"(?<=[.!?])[\"”']?\s+")


def clean(text: str) -> str:
    text = re.sub(r"\[/?[a-z]+[^\]]*\]", "", text)
    return re.sub(r"\s+", " ", text).strip()


def norm(text: str) -> str:
    """The matching key the runtime uses too (HllVoice.normalize): lower, letters, digits, spaces."""
    return re.sub(r"\s+", " ", re.sub(r"[^a-z0-9 ]+", " ", clean(text).lower().replace("'", "").replace("’", ""))).strip()


def segments(text: str) -> list[dict]:
    """A whole fixed line is one take; a templated line is split into sentences and only the
    sentences without a placeholder are voiced."""
    text = clean(text)
    if not PLACEHOLDER.search(text):
        return [{"text": text, "voiced": True}]
    out = []
    for part in SENTENCE.split(text):
        part = part.strip()
        if part:
            out.append({"text": part, "voiced": not PLACEHOLDER.search(part) and len(norm(part)) >= 3})
    return out


def _pack_fragments(pack: str) -> list[dict]:
    raw = (LINES_DIR / f"{pack}.tres").read_text(encoding="utf-8")
    out = []
    for m in re.finditer(r"\{([^{}]*(?:\{[a-z_]+\}[^{}]*)*)\}", raw):
        body = m.group(1)
        fid = re.search(r'"id": "([a-z0-9_]+)"', body)
        role = re.search(r'"role": "([a-z]+)"', body)
        text = re.search(r'"text": "((?:[^"\\]|\\.)*)"', body)
        if fid and role and text:
            gag = re.search(r'"gag": "([a-z_]+)"', body)
            tone = re.search(r'"tone": "([a-z]+)"', body)
            out.append({"id": fid.group(1), "role": role.group(1), "text": text.group(1).replace('\\"', '"'),
                        "gag": gag.group(1) if gag else "", "tone": tone.group(1) if tone else ""})
    return out


def build_script() -> dict:
    strings: dict[str, str] = json.loads(LOCALE.read_text(encoding="utf-8"))["strings"]
    lines: list[dict] = []

    def add(line_id: str, speaker: str, text: str, kind: str, group: str) -> None:
        lines.append({"id": line_id, "speaker": speaker, "group": group, "kind": kind, "text": clean(text),
                      "segments": segments(text)})

    for key, text in sorted(strings.items()):
        p = key.split(".")
        if p[0] in ("storylet", "narration", "epilogue_beat", "clue") and p[-1] == "text":
            add(key, "narrator", text, p[0], "narrator")
        elif p[0] == "ending" and (p[-1].startswith("core_") or p[-1] == "title"):
            add(key, "narrator", text, "ending", "narrator")
        elif p[0] == "enemy" and p[-1] == "flavor":
            add(key, "narrator", text, "enemy", "narrator")
        elif p[0] == "boss" and len(p) == 3:
            boss = "boss_" + p[1]
            if boss not in CAST:
                continue
            if p[2].startswith("bark_") or re.fullmatch(r"phase_\d+_move_\d+_flavor", p[2]):
                add(key, boss, text, "boss_bark", boss)
            elif p[2] == "flavor" or re.fullmatch(r"phase_\d+_line", p[2]):
                add(key, "narrator", text, "boss_narration", "narrator")
        elif p[0] == "effect_grammar" and p[1] == "narration":
            add(key, "narrator", text, "effect_narration", "narrator")
        elif p[0] == "social" and p[1] == "mentor" and p[-1] == "quote":
            add(key, "mentor_" + p[2], text, "mentor", "mentor_" + p[2])
        elif p[0] == "elder" and p[1] == "voice" and not p[-1].startswith("body"):
            for who in ("elder_gran", "elder_gramps"):
                add(key + "@" + who, who, text, "elder", "elders")
    packs = {"narrator": ["narrator"], "parents": ["mum", "dad"], "neighbours": ["neighbour_a", "neighbour_b"],
             "bosses": ["boss_generic"]}
    for pack, speakers in packs.items():
        for frag in _pack_fragments(pack):
            if frag["role"] not in ("open", "core", "close"):
                continue
            key = f"linepack.{pack}.{frag['id']}"
            text = strings.get(key, frag["text"])
            who = [PARENT_GAGS[frag["gag"]]] if frag["gag"] in PARENT_GAGS else speakers
            for s in who:
                add(key + ("@" + s if len(speakers) > 1 else ""), s, text, "fragment", pack)
    for i, text in enumerate(HOUSEHOLD_SEEN_LINES):
        for s in ("mum", "dad"):
            add(f"household.seen_{i}@{s}", s, text, "household", "parents")
    barks = []
    for who in CAST:
        table = BARKS_NARRATOR if who == "narrator" else BARKS_BOSS if who.startswith("boss_") else BARKS_HUMAN
        for situation, takes in table.items():
            for n, text in enumerate(takes):
                barks.append({"id": f"bark.{who}.{situation}.{n}", "speaker": who, "situation": situation, "text": text})
    babble = []
    for baby in BABIES:
        for emotion, takes in BABBLE.items():
            for n, text in enumerate(takes):
                babble.append({"id": f"babble.{baby}.{emotion}.{n}", "baby": baby, "emotion": emotion, "text": text})
    return {"version": 1, "lines": lines, "barks": barks, "babble": babble}


# --- takes -----------------------------------------------------------------------------------


def take_key(voice: str, rate: float, text: str) -> str:
    return hashlib.sha1(f"{voice}|{rate}|{text}".encode()).hexdigest()[:12]


def slug(text: str) -> str:
    return re.sub(r"_+", "_", re.sub(r"[^a-z0-9]+", "_", text.lower()))[:28].strip("_") or "line"


def all_takes(script: dict) -> list[dict]:
    """Every distinct recorded take: {clip, voice, rate, text, fx, speaker, pitch?, tempo?}."""
    takes: dict[str, dict] = {}
    for line in script["lines"]:
        cast = CAST[line["speaker"]]
        for seg in line["segments"]:
            if not seg["voiced"]:
                continue
            key = take_key(cast["voice"], cast["rate"], seg["text"])
            clip = f"{line['speaker']}/{slug(seg['text'])}_{key[:8]}"
            seg["clip"] = clip
            takes.setdefault(clip, {"clip": clip, "voice": cast["voice"], "rate": cast["rate"], "text": seg["text"],
                                    "fx": cast["fx"], "speaker": line["speaker"]})
    for bark in script["barks"]:
        cast = CAST[bark["speaker"]]
        clip = f"barks/{bark['speaker']}/{bark['situation']}_{bark['id'].rsplit('.', 1)[1]}"
        bark["clip"] = clip
        takes[clip] = {"clip": clip, "voice": cast["voice"], "rate": cast["rate"], "text": bark["text"],
                       "fx": cast["fx"], "speaker": bark["speaker"]}
    for b in script["babble"]:
        baby = BABIES[b["baby"]]
        n = int(b["id"].rsplit(".", 1)[1])
        clip = f"babble/{b['baby']}/{b['emotion']}_{n}"
        b["clip"] = clip
        # Each take varies in tempo and pitch a little, so repeats never sound identical.
        takes[clip] = {"clip": clip, "voice": baby["voice"], "rate": 1.0, "text": b["text"], "speaker": b["baby"],
                       "pitch": baby["pitch"] * (1.0 + 0.04 * (n - 1)), "tempo": baby["tempo"] * (1.0 + 0.06 * (1 - n)),
                       "emotion": b["emotion"]}
    return list(takes.values())


def raw_path(t: dict) -> Path:
    return RAW_DIR / f"{take_key(t['voice'], t['rate'], t['text'])}.wav"


def synth(script: dict, workers: int = 6) -> None:
    import genai

    todo = [t for t in all_takes(script) if not raw_path(t).exists()]
    print(f"{len(todo)} takes to synthesize, {sum(len(t['text']) for t in todo)} chars")
    RAW_DIR.mkdir(parents=True, exist_ok=True)
    stop = {"budget": False}

    def one(t: dict) -> None:
        if stop["budget"]:
            return
        try:
            genai.speech(t["text"], t["voice"], raw_path(t), rate=t["rate"], label=f"voice {t['clip']}")
        except genai.BudgetExceeded as e:
            stop["budget"] = True
            print("BUDGET:", e)
        except Exception as e:  # noqa: BLE001 - report and continue with the rest
            print("FAIL", t["clip"], str(e)[:200])

    with ThreadPoolExecutor(workers) as pool:
        list(pool.map(one, todo))
    print("spent total", genai.spent_usd())


# --- processing ------------------------------------------------------------------------------


def _ffmpeg(args: list[str]) -> None:
    subprocess.run(["ffmpeg", "-hide_banner", "-loglevel", "error", "-y", *args], check=True, timeout=120)


def process_take(t: dict) -> None:
    src = raw_path(t)
    if not src.exists():
        return
    out = VOICE_DIR / f"{t['clip']}.ogg"
    if (not os.environ.get("HLL_VOICE_FORCE") and out.exists() and out.stat().st_mtime > src.stat().st_mtime
            and (VOICE_DIR / f"{t['clip']}.json").exists()):
        return
    out.parent.mkdir(parents=True, exist_ok=True)
    chain = ["silenceremove=start_periods=1:start_threshold=-45dB:start_silence=0.02",
             "areverse", "silenceremove=start_periods=1:start_threshold=-45dB:start_silence=0.05", "areverse",
             "highpass=f=70"]
    if "pitch" in t:
        chain.append(f"rubberband=pitch={t['pitch']:.3f}:tempo={t['tempo']:.3f}:formant=shifted")
        chain.append("equalizer=f=3200:t=q:w=1.2:g=3")
    elif t.get("fx"):
        chain.append(t["fx"])
    # The pitch shifter and the FX add a little pre-roll: trim the head again before the fixed 30 ms lead.
    chain += ["silenceremove=start_periods=1:start_threshold=-45dB:start_silence=0.02"]
    chain += ["adelay=30", "apad=pad_dur=0.08", f"aresample={SAMPLE_RATE}"]
    stage = RAW_DIR / "stage" / (t["clip"].replace("/", "__") + ".wav")
    stage.parent.mkdir(parents=True, exist_ok=True)
    _ffmpeg(["-i", str(src), "-af", ",".join(chain), "-ac", "1", "-c:a", "pcm_s16le", str(stage)])
    # Two stages: measure integrated loudness, then one static gain and a true-peak limiter, so
    # short barks land on target too (single-pass loudnorm undershoots clips under ~3 s).
    gain = TARGET_LUFS - measure_lufs(stage)
    limited = stage.with_suffix(".lim.wav")
    for _ in range(3):
        _ffmpeg(["-i", str(stage), "-af", f"volume={gain:.2f}dB,alimiter=limit=0.84:attack=2:release=40:level=false",
                 "-c:a", "pcm_s16le", str(limited)])
        short = TARGET_LUFS - measure_lufs(limited)
        if abs(short) < 0.8:
            break
        gain += short  # the limiter ate some loudness on a peaky clip: push the gain and limit again
    _ffmpeg(["-i", str(limited), "-ac", "1", "-c:a", "libvorbis", "-q:a", "5", str(out)])
    limited.unlink(missing_ok=True)
    stage.unlink(missing_ok=True)
    visemes = make_visemes(out, t["text"], t.get("emotion", ""))
    (VOICE_DIR / f"{t['clip']}.json").write_text(json.dumps(visemes, separators=(",", ":")), encoding="utf-8")


def measure_lufs(path: Path) -> float:
    """Integrated loudness (EBU R128). Clips too short for the gate fall back to RMS."""
    err = subprocess.run(["ffmpeg", "-hide_banner", "-nostats", "-i", str(path), "-af", "ebur128=framelog=quiet",
                          "-f", "null", "-"], capture_output=True, text=True, timeout=60).stderr
    found = re.findall(r"I:\s+(-?[\d.]+) LUFS", err)
    value = float(found[-1]) if found else -70.0
    if value <= -60.0:
        audio = decode(path)
        value = 20 * np.log10(float(np.sqrt(np.mean(audio ** 2))) + 1e-9) - 0.7
    return value


def decode(path: Path) -> np.ndarray:
    pcm = subprocess.run(["ffmpeg", "-hide_banner", "-loglevel", "error", "-i", str(path), "-f", "s16le", "-ac", "1",
                          "-ar", "24000", "-"], capture_output=True, check=True, timeout=60).stdout
    return np.frombuffer(pcm, dtype=np.int16).astype(np.float32) / 32768.0


def _vowel_track(text: str) -> list[str]:
    """Mouth shapes implied by the letters, in reading order (one per vowel or lip consonant)."""
    out = []
    t = re.sub(r"[^a-z ]", "", text.lower())
    i = 0
    while i < len(t):
        c = t[i]
        two = t[i:i + 2]
        if two in ("oo", "ou", "ow", "oh") or c in "ou":
            out.append("o")
        elif two in ("ee", "ea") or c == "e":
            out.append("smile")
        elif c in "iy":
            out.append("wide")
        elif c == "a":
            out.append("open")
        elif c in "mbp":
            out.append("closed")
        i += 2 if two in ("oo", "ou", "ow", "oh", "ee", "ea") else 1
    return out or ["open"]


def make_visemes(path: Path, text: str, emotion: str = "") -> dict:
    """{"fps", "length", "frames": [[t_seconds, mouth_frame], ...]} from the envelope and the text vowels.
    Silence closes the mouth, loud peaks open it wide, voiced frames follow the vowels in order."""
    audio = decode(path)
    hop = int(24000 / VISEME_FPS)
    n = max(1, len(audio) // hop)
    rms = np.array([float(np.sqrt(np.mean(audio[i * hop:(i + 1) * hop] ** 2) + 1e-12)) for i in range(n)])
    peak = float(rms.max()) or 1.0
    level = rms / peak
    voiced = level > 0.12
    track = _vowel_track(text)
    total_voiced = int(voiced.sum()) or 1
    frames: list[list] = []
    seen = 0
    last = ""
    for i in range(n):
        if not voiced[i]:
            mouth = "closed"
        else:
            mouth = track[min(len(track) - 1, seen * len(track) // total_voiced)]
            seen += 1
            if mouth == "closed" and level[i] > 0.5:
                mouth = "open"
            if level[i] > 0.85 and mouth in ("open", "smile"):
                mouth = "wide"
            if emotion in ("cry", "hurt", "scared") and mouth in ("open", "smile"):
                mouth = "frown"
        if mouth != last:
            frames.append([round(i / VISEME_FPS, 3), mouth])
            last = mouth
    if last != "closed":
        frames.append([round(n / VISEME_FPS, 3), "closed"])
    return {"fps": VISEME_FPS, "length": round(len(audio) / 24000.0, 3), "frames": frames}


def process(script: dict, workers: int = 6) -> None:
    takes = all_takes(script)
    with ThreadPoolExecutor(workers) as pool:
        list(pool.map(process_take, takes))
    missing = [t["clip"] for t in takes if not (VOICE_DIR / f"{t['clip']}.ogg").exists()]
    print(f"processed {len(takes) - len(missing)} of {len(takes)}; missing {len(missing)}")


def write_manifest(script: dict) -> None:
    all_takes(script)  # fills seg["clip"]
    def ok(clip: str) -> bool:
        return (VOICE_DIR / f"{clip}.ogg").exists()

    lines = {}
    for line in script["lines"]:
        segs = []
        for seg in line["segments"]:
            entry = {"text": seg["text"], "key": norm(seg["text"])}
            if seg.get("clip") and ok(seg["clip"]):
                entry["clip"] = seg["clip"]
            segs.append(entry)
        if any("clip" in s for s in segs):
            lines[line["id"]] = {"speaker": line["speaker"], "group": line["group"], "kind": line["kind"], "segments": segs}
    barks: dict = {}
    for b in script["barks"]:
        if ok(b["clip"]):
            barks.setdefault(b["speaker"], {}).setdefault(b["situation"], []).append(b["clip"])
    babble: dict = {}
    for b in script["babble"]:
        if ok(b["clip"]):
            babble.setdefault(b["baby"], {}).setdefault(b["emotion"], []).append(b["clip"])
    cast = {k: {"voice": v["voice"], "role": v["role"]} for k, v in CAST.items()}
    cast.update({k: {"voice": v["voice"], "role": f"Baby babble, pitch x{v['pitch']}"} for k, v in BABIES.items()})
    manifest = {"version": 1, "root": "res://assets/audio/voice/", "lufs": TARGET_LUFS, "viseme_fps": VISEME_FPS,
                "mouths": MOUTHS, "cast": cast, "lines": lines, "barks": barks, "babble": babble}
    MANIFEST.write_text(json.dumps(manifest, indent=1, ensure_ascii=False) + "\n", encoding="utf-8")
    print(f"manifest: {len(lines)} lines, {sum(len(x) for v in barks.values() for x in v.values())} barks, "
          f"{sum(len(x) for v in babble.values() for x in v.values())} babble takes")


def main() -> None:
    cmd = sys.argv[1] if len(sys.argv) > 1 else "script"
    script = build_script()
    if cmd == "script":
        SCRIPT.parent.mkdir(parents=True, exist_ok=True)
        SCRIPT.write_text(json.dumps(script, indent=1, ensure_ascii=False) + "\n", encoding="utf-8")
        print(f"{len(script['lines'])} lines, {len(script['barks'])} barks, {len(script['babble'])} babble")
    elif cmd == "cost":
        takes = [t for t in all_takes(script) if not raw_path(t).exists()]
        chars = sum(len(t["text"]) for t in takes)
        print(f"{len(takes)} takes missing, {chars} chars, ${chars * 0.00003:.2f}")
    elif cmd == "synth":
        synth(script)
    elif cmd == "process":
        process(script)
    elif cmd == "manifest":
        write_manifest(script)
    else:
        raise SystemExit(f"unknown command {cmd}")


if __name__ == "__main__":
    main()
