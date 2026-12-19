extends SceneTree
## Sound-effect generator: builds every game sound from simple waveforms and saves it as a WAV.
## No downloads, no licenses: these sounds are made by this code, so they're ours.
##
## Run it (from the project folder) whenever you change a recipe below:
##   Godot --headless --path . -s res://tools/generate_sfx.gd
## Then reopen/import the project so Godot picks up the new files.
##
## A "recipe" is a list of layers mixed together. Each layer:
##   wave      "square" | "saw" | "sine" | "triangle" | "noise"
##   from, to  start / end pitch in Hz (slides smoothly between them)
##   len       length in seconds
##   vol       loudness 0..1
##   delay     start later (seconds), default 0
##   duty      square-wave width (0.5 = hollow, 0.125 = thin/buzzy), default 0.5
##   curve     how fast it fades (1 = steady fade, 3 = sharp pluck), default 2
##   attack    fade-in time (seconds), default 0.003
##   lowpass   0..1, smaller = more muffled, default 1 (off)
##   vibrato   [speed Hz, depth 0..1] wobble, optional

const RATE := 22050
const OUT_DIR := "res://assets/audio/sfx/"


func _note(name: String) -> float:
	# Note name like "C5" -> frequency in Hz.
	var names := ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
	var octave := int(name.right(1))
	var semitone := names.find(name.left(name.length() - 1))
	return 440.0 * pow(2.0, (semitone - 9 + (octave - 4) * 12) / 12.0)


func _arpeggio(notes: Array, step: float, last: float, vol: float, wave := "square", duty := 0.5) -> Array:
	var layers := []
	for n in notes.size():
		var f := _note(notes[n])
		var is_last: bool = n == notes.size() - 1
		layers.append({wave = wave, from = f, to = f, len = last if is_last else step * 1.4,
			vol = vol, delay = n * step, duty = duty, curve = 1.5})
	return layers


func _recipes() -> Dictionary:
	return {
		"shoot": [
			{wave = "square", from = 1500, to = 650, len = 0.07, vol = 0.3, duty = 0.25, curve = 2.5},
		],
		"hit": [
			{wave = "noise", from = 4000, to = 2000, len = 0.045, vol = 0.35, curve = 3},
			{wave = "square", from = 320, to = 180, len = 0.04, vol = 0.2, curve = 3},
		],
		"pop": [
			{wave = "square", from = 750, to = 110, len = 0.13, vol = 0.4, duty = 0.5, curve = 2},
			{wave = "noise", from = 3000, to = 800, len = 0.09, vol = 0.3, curve = 3, lowpass = 0.5},
		],
		"gem": [
			{wave = "sine", from = 1300, to = 1950, len = 0.08, vol = 0.35, curve = 1.5},
			{wave = "triangle", from = 2600, to = 3900, len = 0.05, vol = 0.12, curve = 2},
		],
		"level_up": _arpeggio(["C5", "E5", "G5", "C6"], 0.07, 0.3, 0.32, "square", 0.25),
		"click": [
			{wave = "square", from = 950, to = 900, len = 0.035, vol = 0.25, curve = 3},
		],
		"hurt": [
			{wave = "saw", from = 320, to = 70, len = 0.22, vol = 0.45, curve = 1.5},
			{wave = "noise", from = 2000, to = 400, len = 0.18, vol = 0.35, curve = 2, lowpass = 0.4},
		],
		"slam": [
			{wave = "sine", from = 150, to = 38, len = 0.4, vol = 0.9, curve = 1.6},
			{wave = "noise", from = 1500, to = 200, len = 0.35, vol = 0.5, curve = 2, lowpass = 0.15},
			{wave = "square", from = 90, to = 50, len = 0.12, vol = 0.25, curve = 3},
		],
		"cannon": [
			{wave = "square", from = 230, to = 70, len = 0.16, vol = 0.45, curve = 2},
			{wave = "noise", from = 1800, to = 300, len = 0.14, vol = 0.45, curve = 2.5, lowpass = 0.3},
		],
		"stomp_warn": [
			{wave = "saw", from = 70, to = 260, len = 1.0, vol = 0.25, curve = 0.3, attack = 0.3, vibrato = [14.0, 0.08]},
		],
		"stomp": [
			{wave = "sine", from = 95, to = 28, len = 0.7, vol = 1.0, curve = 1.4},
			{wave = "noise", from = 1200, to = 100, len = 0.6, vol = 0.6, curve = 1.8, lowpass = 0.1},
		],
		"alert": [
			{wave = "square", from = 660, to = 660, len = 0.13, vol = 0.3, duty = 0.25, curve = 1},
			{wave = "square", from = 880, to = 880, len = 0.2, vol = 0.3, duty = 0.25, curve = 1.2, delay = 0.14},
		],
		# The Scrap King doesn't roar, he burps.
		"boss_roar": [
			{wave = "saw", from = 110, to = 62, len = 1.4, vol = 0.7, curve = 1.0, attack = 0.05, lowpass = 0.35, vibrato = [18.0, 0.25]},
			{wave = "square", from = 220, to = 125, len = 1.2, vol = 0.22, duty = 0.3, curve = 1.0, attack = 0.05, lowpass = 0.3, vibrato = [18.0, 0.25]},
			{wave = "noise", from = 700, to = 250, len = 1.0, vol = 0.25, curve = 1.2, lowpass = 0.2},
		],
		"burp": [
			{wave = "saw", from = 140, to = 90, len = 0.45, vol = 0.6, curve = 1.2, attack = 0.03, lowpass = 0.35, vibrato = [20.0, 0.2]},
			{wave = "noise", from = 600, to = 300, len = 0.35, vol = 0.2, curve = 1.5, lowpass = 0.2},
		],
		# Farts: a low buzzy tone with fast wobble ("flutter"), muffled, plus a bit of air noise.
		"fart": [
			{wave = "square", from = 150, to = 85, len = 0.28, vol = 0.55, duty = 0.35, curve = 1.2, attack = 0.01, lowpass = 0.25, vibrato = [32.0, 0.3]},
			{wave = "noise", from = 600, to = 250, len = 0.25, vol = 0.35, curve = 1.5, lowpass = 0.2},
		],
		"fart_long": [
			{wave = "square", from = 130, to = 70, len = 0.75, vol = 0.6, duty = 0.3, curve = 1.0, attack = 0.02, lowpass = 0.22, vibrato = [26.0, 0.35]},
			{wave = "noise", from = 500, to = 200, len = 0.7, vol = 0.35, curve = 1.2, lowpass = 0.18},
		],
		"fart_epic": [
			{wave = "square", from = 170, to = 45, len = 2.6, vol = 0.6, duty = 0.3, curve = 0.8, attack = 0.03, lowpass = 0.2, vibrato = [22.0, 0.4]},
			{wave = "saw", from = 85, to = 30, len = 2.4, vol = 0.3, curve = 0.9, lowpass = 0.3, vibrato = [11.0, 0.3]},
			{wave = "noise", from = 400, to = 150, len = 2.5, vol = 0.3, curve = 1.0, lowpass = 0.15},
		],
		"victory": _arpeggio(["C5", "E5", "G5", "C6", "E6", "G6"], 0.11, 0.7, 0.3, "square", 0.25),
		"defeat": _arpeggio(["G4", "E4", "C4", "G3"], 0.18, 0.7, 0.3, "triangle"),
	}


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	var recipes := _recipes()
	for sound_name: String in recipes:
		var samples := _render(recipes[sound_name])
		var path := ProjectSettings.globalize_path(OUT_DIR + sound_name + ".wav")
		var err := _to_wav(samples).save_to_wav(path)
		print("%-12s %5d ms  %s" % [sound_name, samples.size() * 1000 / RATE, "ok" if err == OK else "ERROR %d" % err])
	quit()


func _render(layers: Array) -> PackedFloat32Array:
	var total := 0.0
	for layer: Dictionary in layers:
		total = maxf(total, layer.get("delay", 0.0) + layer.len)
	var out := PackedFloat32Array()
	out.resize(int(total * RATE) + 1)

	var rng := RandomNumberGenerator.new()
	rng.seed = 12345  # same sound every time we regenerate
	for layer: Dictionary in layers:
		var start := int(layer.get("delay", 0.0) * RATE)
		var length := int(layer.len * RATE)
		var duty: float = layer.get("duty", 0.5)
		var curve: float = layer.get("curve", 2.0)
		var attack: float = layer.get("attack", 0.003)
		var lowpass: float = layer.get("lowpass", 1.0)
		var vibrato: Array = layer.get("vibrato", [0.0, 0.0])
		var phase := 0.0
		var noise_value := 0.0
		var filtered := 0.0
		for n in length:
			var t := float(n) / RATE
			var progress := float(n) / length
			# Exponential slide sounds more natural than a straight line.
			var freq: float = layer.from * pow(float(layer.to) / layer.from, progress)
			freq *= 1.0 + sin(TAU * vibrato[0] * t) * vibrato[1]
			var prev_phase := phase
			phase = fmod(phase + freq / RATE, 1.0)

			var v := 0.0
			match layer.wave:
				"square": v = 1.0 if phase < duty else -1.0
				"saw": v = phase * 2.0 - 1.0
				"sine": v = sin(TAU * phase)
				"triangle": v = 1.0 - 4.0 * absf(phase - 0.5)
				"noise":
					if phase < prev_phase:  # new random value once per cycle, so `freq` sets the noise color
						noise_value = rng.randf_range(-1.0, 1.0)
					v = noise_value

			filtered += (v - filtered) * lowpass
			var envelope := minf(t / attack, 1.0) * pow(1.0 - progress, curve)
			out[start + n] += filtered * envelope * layer.vol
	return out


func _to_wav(samples: PackedFloat32Array) -> AudioStreamWAV:
	var bytes := PackedByteArray()
	bytes.resize(samples.size() * 2)
	for n in samples.size():
		bytes.encode_s16(n * 2, int(clampf(samples[n], -1.0, 1.0) * 32000.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = RATE
	wav.stereo = false
	wav.data = bytes
	return wav
