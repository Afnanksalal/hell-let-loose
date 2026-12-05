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

Build `0.1.0+` the commit named in each file, on the reference machine, December 2026. The reports in `releases/performance/` are the record; this table is their summary.

Windowed (GTX 1650, `reference-gtx1650.json`), milliseconds per frame:

| Scene | mean | p95 | p99 | max | Static MB | Video MB |
| --- | --- | --- | --- | --- | --- | --- |
| Title | 1.62 | 2.31 | 2.59 | 2.66 | 55.7 | 46.4 |
| Lobby | 1.43 | 1.76 | 2.01 | 2.16 | 61.4 | 51.7 |
| House, day | 1.90 | 2.60 | 2.88 | 6.89 | 65.8 | 91.2 |
| Night battle | 2.31 | 2.73 | 16.93 | 32.31 | 71.4 | 119.0 |

The night battle has a spike: p99 16.9 ms and a worst frame of 32 ms, in the first seconds after the scene starts (resources and the first synthesized sounds are created then). It stays inside the 25 ms p99 target only because the spike is rare; a longer measurement would show whether it recurs. This is the one number close to its limit.

Headless (CPU only, `baseline.json`), milliseconds per frame:

| Scene | mean | p95 | p99 | max | Static MB |
| --- | --- | --- | --- | --- | --- |
| Title | 0.08 | 0.09 | 0.18 | 0.20 | 65.2 |
| Lobby | 0.00 | 0.01 | 0.01 | 0.02 | 67.1 |
| House, day | 0.10 | 0.14 | 0.17 | 0.21 | 93.6 |
| Night battle | 0.43 | 0.59 | 1.23 | 7.48 | 116.1 |

Headless frames do not draw, so these figures say what the scripts cost, not what the game costs on screen.

A co-op night with four players (host and three clients), 32.5 s, 91 accepted house requests and none refused:

| Measure | Windowed run | Headless run | Target |
| --- | --- | --- | --- |
| Host bytes sent | 1,385,448 | 1,365,748 | |
| Host upload, average | 41.5 KiB/s | 41.0 KiB/s | 256 KiB/s |
| Client download, average | 13.8 KiB/s | 13.7 KiB/s | 48 KiB/s |
| Busiest one-second window of any peer | 85.5 KiB | 92.3 KiB | 256 KiB |
| Frame time p95, all four peers in one process | 2.64 ms | 2.29 ms | |
| Battle | won in 4 rounds | won in 4 rounds | |

The busiest window is the battle: each accepted move republishes the battle view to every client. It is an upper bound for a real night because rounds here are 3 s apart and a person takes longer.

Replay over lossy links (the same trace in both runs):

| Link | Slowest change to reach a client | p95 | Resyncs | Messages lost | Bytes host to clients | Target |
| --- | --- | --- | --- | --- | --- | --- |
| good | 50 ms | 50 ms | 3 to 6 | 0 | 309,468 to 333,276 | 1.5 s |
| poor | 1.8 s | 1.1 s | 11 | 9 | 342,084 | 4 s |
| bad | 2.9 s | 2.2 s | 19 | 19 | 352,844 | 8 s |

Every client held the host's state at the end of every replay. The two runs differ a little because the host's household updates follow real time.

## What is not measured yet

- Six players (the battle engine's maximum) and 7 to 8 players. Only 4 players are measured.
- A real network between machines. The two-process test (`tests/net/test_two_process.gd`) proves two processes interoperate, not their timing.
- A longer session than one night, memory growth over several days, and the full 20 to 30 minute target length ([#8](https://github.com/Afnanksalal/hell-let-loose/issues/8)).
- Other hardware: no integrated GPU, no laptop on battery, no Linux desktop. The Linux export is built and started headless in CI only.
- Load time of the first night battle on a cold disk.
