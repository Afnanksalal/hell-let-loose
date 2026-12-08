# Performance

Targets, how they are measured, and what was measured. Issue [#50](https://github.com/Afnanksalal/hell-let-loose/issues/50).

## Reference hardware

All targets are stated for one named machine, the lowest hardware the project treats as supported.

| Part | Reference machine |
| --- | --- |
| CPU | AMD Ryzen 5 5600H, 6 cores, 12 threads |
| GPU | NVIDIA GeForce GTX 1650 (laptop), 4 GB, driver 32.0.16.1742 |
| RAM | 16 GB |
| OS | Windows 11 |
| Display | 960x540 canvas scaled into a 1920x1080 window, vsync off while measuring |
| Renderer | Compatibility (OpenGL 3) |

The record of a run on this machine is `releases/performance/reference-gtx1650.json`. A machine that is not this one is not evidence about the targets.

## Targets

The numbers live in `game/runtime/diagnostics/hll_perf_targets.gd` and the benchmark checks them.

| Measure | Target | Applies to |
| --- | --- | --- |
| Frame time p95 | 16.7 ms (60 fps) | Windowed run on the reference machine |
| Frame time p99 | 25 ms | Windowed run on the reference machine |
| Frame time p95 and p99, CPU only | 8.3 ms and 16.7 ms | Headless run (no drawing); half the frame budget is left for the GPU |
| Engine static memory | 512 MB | Any scene |
| Video memory | 512 MB | Windowed run |
| Host upload, average | 256 KiB/s | Host and three clients, a whole night |
| Client download, average | 48 KiB/s | The same |
| Busiest one-second window of any peer (sent plus received) | 256 KiB/s | The same |
| Time for a client to hold any change the host published | 1.5 s (good link), 4 s (poor), 8 s (bad) | Replay over the named links |

The target party is the host plus three clients (4 players). The design target is 2 to 8 players ([design brief](../design-brief.md)); the battle engine seats at most 6, so 7 and 8 players are not measurable yet (see [known issues](known-issues.md)).

## Network conditions

One-way conditions, applied between the host and every client. Loopback on one machine cannot add delay or loss, so the benchmark replays what the host published over the fake transport.

| Name | Delay | Jitter | Loss | Duplicates | Reordered |
| --- | --- | --- | --- | --- | --- |
| good | 40 ms | 10 ms | 0.5% | 0% | 0% |
| poor | 120 ms | 40 ms | 3% | 1% | 5% |
| bad | 250 ms | 80 ms | 8% | 3% | 15% |

## What the benchmark does

`tests/release/benchmark.tscn` runs three parts and writes one JSON report with the build id (`HllBuildInfo`), the machine and the numbers.

1. **Scenes.** The title, the lobby, the house by day (a solo game) and the night battle with the demo party are built as the game builds them. Each runs 30 warm-up frames and 240 measured frames at a fixed 60 frames a second (`--fixed-fps 60`, so every frame simulates 1/60 s and the time is what the engine spent). Reported per scene: frame time mean, p50, p95, p99 and max, static memory, video memory, object and node counts.
2. **A co-op night over real sockets.** The host and three clients join on loopback in one process and play a whole session: the lobby, a 10 s day in the house with each client sending house requests every 0.4 s and the host changing story state, sunset, a night battle that every seat plays to its end with honest hit logs, dawn and the result. The run is paced at 60 frames a second, rounds start 3 s apart and seats answer 0.3 s apart. Bytes come from ENet's own counters per peer (payload and ENet framing, not UDP or IP headers).
3. **Replay over lossy links.** Everything the host published during the night goes through the production replica classes (`HllReplicaHost`, `HllReplicaClient`) over the fake transport, once for each named link, with a fixed seed. It reports the slowest and the 95th percentile time for a client to hold each change, resyncs, and the encoded size of every message.

The battle is deterministic: the same seed gives the same rounds, outcome and log digest on every run. The report compares those exactly. Times and bytes follow real time and are compared with a tolerance.

## Run it

Headless, as CI does:

```powershell
$env:HLL_BUILD_COMMIT = (git rev-parse HEAD)
& $env:GODOT_BIN --headless --fixed-fps 60 --path . res://tests/release/benchmark.tscn -- `
  --out=reports/benchmark.json --baseline=releases/performance/baseline.json --targets
```

Windowed on the reference machine (this is what produces the frame and video numbers for the GPU):

```powershell
& $env:GODOT_BIN --path . --rendering-driver opengl3 --fixed-fps 60 --disable-vsync --resolution 1920x1080 `
  res://tests/release/benchmark.tscn -- --out=reports/benchmark-windowed.json --targets
```

Options: `--out=PATH`, `--baseline=PATH` (exit 1 on a regression), `--targets` (exit 1 on a missed target), `--frames=N`, `--day=SECONDS`. The exit code is 0 only when the run passed; the output lines start with `BENCH`.

## Regression gate

`releases/performance/baseline.json` is a headless report. CI runs the same command and compares each time, memory and network figure with the baseline value times a ratio plus a slack, and the battle outcome, rounds, log digest and each link's convergence exactly.

| Kind | Fails above |
| --- | --- |
| Time | baseline x 3 + 4 ms |
| Memory | baseline x 1.3 + 32 MB |
| Network | baseline x 1.5 + 16 KiB |

The tolerance is wide on purpose. The baseline was measured on the reference machine and the CI runner is a different, shared machine, so only a large regression is a failure. After the first CI run, read the `benchmark-report` artifact; if the runner's figures sit well above or below the baseline, replace the baseline with the artifact (a deliberate change in its own commit, with the reason). The baseline must always be a headless report, and the report refuses a comparison across modes.

## Measured numbers

Commit `c6b697d59`, build id `0.1.0+c6b697d59`, on the reference machine, December 2026. The reports in `releases/performance/` are the record; these tables summarize them. A run varies a little, because the co-op night follows real time.

Windowed (GTX 1650, `reference-gtx1650.json`), milliseconds per frame:

| Scene | mean | p95 | p99 | max | Static MB | Video MB |
| --- | --- | --- | --- | --- | --- | --- |
| Title | 1.56 | 2.14 | 2.32 | 2.41 | 55.8 | 46.8 |
| Lobby | 1.40 | 1.63 | 1.72 | 1.81 | 61.6 | 52.1 |
| House, day | 1.66 | 2.09 | 2.39 | 2.54 | 66.0 | 90.2 |
| Night battle | 2.27 | 2.67 | 14.44 | 48.75 | 71.5 | 118.0 |

The night battle has a spike: p99 14.4 ms and a worst frame of 48.8 ms (32 ms in an earlier run), in the first moments after the scene starts. It meets the p99 target of 25 ms because the spike is rare, but the worst frame is a visible hitch. This is the number closest to its limit and the first thing to profile.

Headless (CPU only, `baseline.json`), milliseconds per frame:

| Scene | mean | p95 | p99 | max | Static MB |
| --- | --- | --- | --- | --- | --- |
| Title | 0.07 | 0.08 | 0.11 | 0.13 | 75.4 |
| Lobby | 0.00 | 0.01 | 0.01 | 0.01 | 77.4 |
| House, day | 0.09 | 0.10 | 0.12 | 0.14 | 104.9 |
| Night battle | 0.38 | 0.45 | 1.06 | 6.37 | 127.3 |

Headless frames do not draw, so these figures say what the scripts cost, not what the game costs on screen.

The headless baseline was measured again at commit `26cfbf684` (wave 3 integration), because the merged engine changed it on purpose. Static memory rose by about 10 MB in every scene (65.6 to 75.4 MB on the title): the rewards, memory, aging and generation code (`game/runtime/progression`, `HllMemoryBook`, `HllGrowthFront`, the workshop) and the identity engine are now loaded by the live game instead of only by tests. Host bytes sent rose by 1.6 percent and the busiest one-second window from 92.3 to 108.9 KiB: the host now replicates the `growth` domain, sends each player a reward notice when a night ends and adds the parent's next room to the household view. Frame times did not change. The windowed figures above are from `c6b697d59` and were not measured again.

It was measured again at commit `6221bb1de` (wave 5 integration), headless, on the reference machine. Static memory rose by about 26 MB in every scene (75.4 to 101.4 MB on the title, 127.3 to 155.3 MB in the night battle): the content registry now also loads the wave 5 data (bosses and their parts, body states, the item catalogue, line packs, world parts and unlock rules, endings and stage data) and the live game holds the life, world and battle layers. Headless frame times moved by at most 0.2 ms at p95 (night battle 0.45 to 0.62 ms; its worst frame 6.4 to 8.9 ms). Host bytes sent changed by less than 1 percent (1,416,466) and the busiest window rose to 111.6 KiB: the host also replicates the `world` and `arena` domains. The battle is still won in 4 rounds and every link converged. The baseline was replaced with this report.

It was measured again after the wave 5 merge of the live world, the growth fix and the generation handoff (this branch, eng/wave5), headless on the reference machine. Static memory rose by 1.0 to 1.3 MB in every scene (title 101.4 to 102.4 MB, night battle 155.3 to 156.6 MB): the room art data, the visiting neighbour, the scene picker and the epilogue boss reader are now loaded. Host bytes sent rose by 3.4 percent (1,416,466 to 1,464,802) and the busiest window from 111.6 to 112.5 KiB: the household view now carries the neighbour. The battle is still won in 4 rounds with the same digest and every link converged. Headless frame times were lower in this run (night battle p95 0.62 to 0.44 ms), which is machine noise, not a change in the code. The baseline was replaced with this report.

A co-op night with four players (host and three clients), 32.5 s, 91 accepted house requests and none refused:

| Measure | Windowed run | Headless run | Target |
| --- | --- | --- | --- |
| Host bytes sent | 1,378,908 | 1,429,338 | |
| Host upload, average | 41.4 KiB/s | 42.9 KiB/s | 256 KiB/s |
| Client download, average | 13.8 KiB/s | 14.3 KiB/s | 48 KiB/s |
| Busiest one-second window of any peer | 91.7 KiB | 108.9 KiB | 256 KiB |
| Frame time p95, all four peers in one process | 2.15 ms | 1.75 ms | |
| Battle | won in 4 rounds | won in 4 rounds | |

The busiest window is the battle: each accepted move republishes the battle view to every client. It is an upper bound for a real night because rounds here are 3 s apart and a person takes longer.

Replay over lossy links (windowed run; the headless run is within the same range):

| Link | Slowest change to reach a client | p95 | Resyncs | Messages lost | Bytes host to clients | Target |
| --- | --- | --- | --- | --- | --- | --- |
| good | 50 ms | 50 ms | 3 | 0 | 309,468 | 1.5 s |
| poor | 1.8 s | 0.8 s | 11 | 9 | 329,884 | 4 s |
| bad | 2.3 s | 2.1 s | 17 | 19 | 329,280 | 8 s |

Every client held the host's state at the end of every replay.

## What is not measured yet

- Six players (the battle engine's maximum) and 7 to 8 players. Only 4 players are measured.
- A real network between machines. The two-process test (`tests/net/test_two_process.gd`) proves two processes interoperate, not their timing.
- A longer session than one night, memory growth over several days, and the full 20 to 30 minute target length ([#8](https://github.com/Afnanksalal/hell-let-loose/issues/8)).
- Other hardware: no integrated GPU, no laptop on battery, no Linux desktop. The Linux export is built and started headless in CI only.
- Load time of the first night battle on a cold disk.
