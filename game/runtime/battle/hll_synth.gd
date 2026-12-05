class_name HllSynth
extends RefCounted
## Tiny code-made sound effects. Original, generated at runtime, no files.

const RATE := 22050


## A decaying tone. `slide` is the fractional pitch change across the sound.
static func tone(
	freq: float,
	duration: float,
	volume: float = 0.5,
	decay: float = 6.0,
	noise: float = 0.0,
	slide: float = 0.0
) -> AudioStreamWAV:
	var count := int(RATE * duration)
	var bytes := PackedByteArray()
	bytes.resize(count * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = int(freq * 31.0) + count
	var phase := 0.0
	for i in count:
		var t := float(i) / RATE
		var frac := t / duration
		var env := exp(-decay * frac) * minf(1.0, t * 300.0)
		phase += TAU * freq * (1.0 + slide * frac) / RATE
		var v := sin(phase) * (1.0 - noise) + rng.randf_range(-1.0, 1.0) * noise
		bytes.encode_s16(i * 2, int(clampf(v * env * volume, -1.0, 1.0) * 32767.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = RATE
	wav.stereo = false
	wav.data = bytes
	return wav
