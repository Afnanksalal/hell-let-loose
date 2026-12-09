# Music build

Editable source for every shipped track (D270 to D279).

| File | Job |
| --- | --- |
| `catalog.py` | One entry per track: prompt, bpm, key, seed, use. Edit a prompt here to remake a track. |
| `generate.py` | Makes the raw 30 s Lyria clips into `D:\hll-genai\music-raw\<track>\`. Existing clips are never regenerated. Needs `HLL_WORKER=m` and `HLL_WORKER_CAP_USD`. |
| `analysis.py` | Decode, loudness, tempo (onset autocorrelation plus comb fit), beat phase, downbeat, key match, seam checks. numpy and scipy only. |
| `build.py` | Scores clips, joins the best into a loop, normalises to -14 LUFS, writes `assets/audio/music/*.ogg`, `tracks.json` and the beatmaps. `--beatmaps-only` redoes only the beatmaps. |
| `beatmap.py` | Beatmap from the decoded loop, in the `HllBeatmap` format. |

```powershell
python tools/genai/music/generate.py            # paid, needs the spend env vars
python tools/genai/music/build.py               # all tracks, or name some: build.py battle_01
python tools/genai/music/build.py --beatmaps-only
```
