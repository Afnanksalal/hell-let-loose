class_name HllPerfTargets
extends RefCounted
## The performance targets, the reference hardware they are stated for and the network
## conditions the party is expected to survive. The numbers are decision D090 (see
## docs/release/performance.md); a benchmark report is checked against them by
## HllBenchReport.check_targets.

## The one machine the targets are stated for and measured on. The project's lowest
## supported discrete GPU is a GTX 1650; anything faster is expected to do better.
const REFERENCE_HARDWARE: Dictionary = {
	"name": "reference-low",
	"cpu": "AMD Ryzen 5 5600H (6 cores, 12 threads)",
	"gpu": "NVIDIA GeForce GTX 1650 Laptop (4 GB)",
	"ram_gb": 16,
	"os": "Windows 11",
	"display": "960x540 canvas, 1920x1080 window, vsync off while measuring",
}

## The party the targets are stated for: host plus three clients. The engine allows up to
## six in a battle; the design target is two to eight (docs/design-brief.md).
const TARGET_PARTY_SIZE: int = 4
const STRESS_PARTY_SIZE: int = 6

## Frame time on the reference machine with a window and a GPU, in milliseconds.
const FRAME_P95_MS: float = 16.7
const FRAME_P99_MS: float = 25.0
## CPU-only frame cost (headless, no rendering): half of the 60 fps budget, so the other
## half is left for drawing on the reference GPU.
const HEADLESS_FRAME_P95_MS: float = 8.3
const HEADLESS_FRAME_P99_MS: float = 16.7
## Engine static memory and video memory, in megabytes.
const STATIC_MEMORY_MB: float = 512.0
const VIDEO_MEMORY_MB: float = 512.0

## Network load of a co-op night at the target party size, in bytes a second. Payload plus
## ENet framing; UDP and IP headers are not counted.
const HOST_UPLOAD_AVG_BPS: float = 256.0 * 1024.0
const CLIENT_DOWNLOAD_AVG_BPS: float = 48.0 * 1024.0
## The busiest one-second window of any peer.
const PEAK_WINDOW_BPS: float = 256.0 * 1024.0

## Named network conditions, one-way. `converge_msec` is how long after the host's last
## change every client must hold the host's state, with the replica protocol repairing loss.
const LINKS: Array[Dictionary] = [
	{
		"name": "good",
		"delay_msec": 40,
		"jitter_msec": 10,
		"drop": 0.005,
		"duplicate": 0.0,
		"reorder": 0.0,
		"converge_msec": 1500,
	},
	{
		"name": "poor",
		"delay_msec": 120,
		"jitter_msec": 40,
		"drop": 0.03,
		"duplicate": 0.01,
		"reorder": 0.05,
		"converge_msec": 4000,
	},
	{
		"name": "bad",
		"delay_msec": 250,
		"jitter_msec": 80,
		"drop": 0.08,
		"duplicate": 0.03,
		"reorder": 0.15,
		"converge_msec": 8000,
	},
]


## The target for one link profile name, or an empty dictionary.
static func link(name: String) -> Dictionary:
	for entry in LINKS:
		if entry["name"] == name:
			return entry
	return {}
