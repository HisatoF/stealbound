class_name SfxBank
extends Node
## Synthesized sound effects: all waveforms are generated in code at
## startup (no audio assets). A small round-robin player pool lets
## effects overlap. Action feel first: swings, hits, just-dodge chime,
## pillar boom, steal arpeggio.

const RATE := 22050

var _players: Array[AudioStreamPlayer] = []
var _idx := 0
var _streams: Dictionary = {}
var _rng := RandomNumberGenerator.new()
var _bgm_player: AudioStreamPlayer
var _amb_player: AudioStreamPlayer
var bgm_mood := ""

func _ready() -> void:
	_rng.randomize()
	_ensure_bus("BGM")
	_ensure_bus("SFX")
	for i in 10:
		var p := AudioStreamPlayer.new()
		p.bus = "SFX"
		add_child(p)
		_players.append(p)
	_streams["swing"] = _make_swing(700.0, 260.0, 0.13, 0.5)
	_streams["swing2"] = _make_swing(500.0, 180.0, 0.15, 0.55)
	_streams["swing3"] = _make_swing(420.0, 120.0, 0.22, 0.7)
	_streams["hit"] = _make_hit(150.0, 0.09, 0.6)
	_streams["hit3"] = _make_hit(110.0, 0.18, 0.9)
	_streams["just"] = _make_just()
	_streams["hurt"] = _make_hurt()
	_streams["dodge"] = _make_dodge()
	_streams["pillar"] = _make_pillar()
	_streams["slam"] = _make_hit(75.0, 0.28, 1.0)
	_streams["steal"] = _make_steal()
	_streams["die"] = _make_die()
	_streams["enrage"] = _make_enrage()
	_streams["step"] = _make_hit(65.0, 0.07, 0.35)
	_streams["thunder"] = _make_thunder()
	_streams["zap"] = _make_zap()
	_streams["counter"] = _make_counter()
	_streams["just_ring"] = _make_just_ring()
	_streams["warn"] = _make_warn()
	_streams["part_break"] = _make_part_break()
	_bgm_player = AudioStreamPlayer.new()
	_bgm_player.bus = "BGM"
	add_child(_bgm_player)
	_amb_player = AudioStreamPlayer.new()
	_amb_player.bus = "BGM"
	_amb_player.stream = _make_wind_loop()
	_amb_player.volume_db = -24.0
	add_child(_amb_player)
	_amb_player.play()
	set_bgm_mood("map")

func play(sound_name: String, vol_db := 0.0, pitch := 1.0) -> void:
	if not _streams.has(sound_name):
		return
	var p := _players[_idx]
	_idx = (_idx + 1) % _players.size()
	p.stream = _streams[sound_name]
	p.volume_db = vol_db
	p.pitch_scale = pitch * randf_range(0.97, 1.03)
	p.stop()
	p.play()

# ---------------------------------------------------------------- synthesis

func _wav(samples: PackedFloat32Array) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(samples.size() * 2)
	for i in samples.size():
		var v := clampf(samples[i], -1.0, 1.0)
		var s := int(v * 32767.0)
		if s < 0:
			s += 65536
		data[i * 2] = s & 0xFF
		data[i * 2 + 1] = (s >> 8) & 0xFF
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.data = data
	return w

func _noise() -> float:
	return _rng.randf_range(-1.0, 1.0)

## Whoosh: noise through a sweeping one-pole lowpass + faint pitch sweep.
func _make_swing(f0: float, f1: float, dur: float, gain: float) -> AudioStreamWAV:
	var n := int(RATE * dur)
	var out := PackedFloat32Array()
	out.resize(n)
	var lp := 0.0
	var phase := 0.0
	for i in n:
		var t := float(i) / RATE
		var k := float(i) / float(n)
		var cutoff := lerpf(0.5, 0.06, k)
		lp += cutoff * (_noise() - lp)
		var freq := lerpf(f0, f1, k)
		phase += TAU * freq / RATE
		var env := sin(PI * clampf(k * 1.15, 0.0, 1.0))
		out[i] = (lp * 1.6 + sin(phase) * 0.25) * env * gain
	return _wav(out)

## Thump: pitch-dropping sine + click of noise.
func _make_hit(f0: float, dur: float, gain: float) -> AudioStreamWAV:
	var n := int(RATE * dur)
	var out := PackedFloat32Array()
	out.resize(n)
	var phase := 0.0
	for i in n:
		var k := float(i) / float(n)
		var freq := lerpf(f0, f0 * 0.4, k)
		phase += TAU * freq / RATE
		var env := pow(1.0 - k, 2.0)
		var click := _noise() * pow(1.0 - k, 6.0) * 0.5
		out[i] = (sin(phase) + click) * env * gain
	return _wav(out)

## Bright two-note chime for a successful just dodge.
func _make_just() -> AudioStreamWAV:
	var dur := 0.34
	var n := int(RATE * dur)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t := float(i) / RATE
		var v := 0.0
		v += sin(TAU * 1318.5 * t) * exp(-t * 14.0) * 0.5
		if t > 0.07:
			v += sin(TAU * 1975.5 * (t - 0.07)) * exp(-(t - 0.07) * 11.0) * 0.45
			v += sin(TAU * 2637.0 * (t - 0.07)) * exp(-(t - 0.07) * 16.0) * 0.2
		out[i] = v * 0.8
	return _wav(out)

## Metallic ring layered under the JUST chime (v11): the ear learns
## this pitch as "the timing was right" before the eye reads text.
func _make_just_ring() -> AudioStreamWAV:
	var dur := 0.3
	var n := int(RATE * dur)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t := float(i) / RATE
		var v := sin(TAU * 2349.0 * t) * exp(-t * 16.0) * 0.4
		v += sin(TAU * 3520.0 * t) * exp(-t * 22.0) * 0.18
		out[i] = v * 0.8
	return _wav(out)

## Two low pulses: "this part is about to break" (v11). Deliberately
## dull and low so it never competes with the JUST ring.
func _make_warn() -> AudioStreamWAV:
	var dur := 0.34
	var n := int(RATE * dur)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t := float(i) / RATE
		var on := (t < 0.09) or (t >= 0.17 and t < 0.26)
		if on:
			var lt := t if t < 0.09 else t - 0.17
			out[i] = sin(TAU * 196.0 * t) * exp(-lt * 18.0) * 0.55
	return _wav(out)

## Crunch of a part core shattering (v11): a noise burst over a
## falling body tone, distinct from the clean counter ring.
func _make_part_break() -> AudioStreamWAV:
	var dur := 0.32
	var n := int(RATE * dur)
	var out := PackedFloat32Array()
	out.resize(n)
	var phase := 0.0
	for i in n:
		var t := float(i) / RATE
		var k := float(i) / float(n)
		phase += TAU * lerpf(320.0, 60.0, k) / RATE
		var crackle := _noise() * pow(1.0 - k, 2.4) * (0.7 if i % 3 != 0 else 1.0)
		out[i] = (crackle * 0.6 + sin(phase) * pow(1.0 - k, 1.5) * 0.5) * 0.9
	return _wav(out)

func _make_hurt() -> AudioStreamWAV:
	var dur := 0.2
	var n := int(RATE * dur)
	var out := PackedFloat32Array()
	out.resize(n)
	var phase := 0.0
	for i in n:
		var k := float(i) / float(n)
		var freq := lerpf(130.0, 55.0, k)
		phase += TAU * freq / RATE
		out[i] = (sin(phase) * 0.8 + _noise() * 0.25) * pow(1.0 - k, 1.6) * 0.8
	return _wav(out)

func _make_dodge() -> AudioStreamWAV:
	var dur := 0.18
	var n := int(RATE * dur)
	var out := PackedFloat32Array()
	out.resize(n)
	var lp := 0.0
	for i in n:
		var k := float(i) / float(n)
		lp += 0.25 * (_noise() - lp)
		out[i] = lp * sin(PI * k) * 1.4 * 0.6
	return _wav(out)

func _make_pillar() -> AudioStreamWAV:
	var dur := 0.5
	var n := int(RATE * dur)
	var out := PackedFloat32Array()
	out.resize(n)
	var lp := 0.0
	var phase := 0.0
	for i in n:
		var k := float(i) / float(n)
		lp += 0.1 * (_noise() - lp)
		var freq := lerpf(95.0, 30.0, k)
		phase += TAU * freq / RATE
		var env := pow(1.0 - k, 1.4)
		out[i] = (lp * 2.2 + sin(phase) * 0.7) * env * 0.85
	return _wav(out)

## Rising arpeggio for the steal moment.
func _make_steal() -> AudioStreamWAV:
	var dur := 0.7
	var n := int(RATE * dur)
	var out := PackedFloat32Array()
	out.resize(n)
	var notes := [523.25, 659.25, 783.99, 1046.5, 1318.5]
	for i in n:
		var t := float(i) / RATE
		var v := 0.0
		for j in notes.size():
			var start := 0.09 * j
			if t > start:
				var lt := t - start
				v += sin(TAU * notes[j] * lt) * exp(-lt * 5.0) * 0.3
				v += sin(TAU * notes[j] * 2.0 * lt) * exp(-lt * 9.0) * 0.1
		out[i] = v * 0.9
	return _wav(out)

func _make_die() -> AudioStreamWAV:
	var dur := 0.9
	var n := int(RATE * dur)
	var out := PackedFloat32Array()
	out.resize(n)
	var lp := 0.0
	var phase := 0.0
	for i in n:
		var k := float(i) / float(n)
		lp += 0.08 * (_noise() - lp)
		var freq := lerpf(190.0, 28.0, k)
		phase += TAU * freq / RATE
		out[i] = (sin(phase) * 0.8 + lp * 1.6) * pow(1.0 - k, 1.2) * 0.9
	return _wav(out)

## Thunderclap: a crack of broadband noise over a rolling low rumble.
func _make_thunder() -> AudioStreamWAV:
	var dur := 0.65
	var n := int(RATE * dur)
	var out := PackedFloat32Array()
	out.resize(n)
	var lp := 0.0
	var phase := 0.0
	for i in n:
		var k := float(i) / float(n)
		lp += lerpf(0.9, 0.05, k) * (_noise() - lp)
		var freq := lerpf(70.0, 32.0, k)
		phase += TAU * freq / RATE
		var crack := _noise() * pow(1.0 - k, 7.0) * 0.7
		out[i] = (lp * 1.5 + sin(phase) * 0.55 + crack) * pow(1.0 - k, 1.1) * 0.9
	return _wav(out)

## Electric zap: a fast descending saw sweep with grit.
func _make_zap() -> AudioStreamWAV:
	var dur := 0.22
	var n := int(RATE * dur)
	var out := PackedFloat32Array()
	out.resize(n)
	var phase := 0.0
	for i in n:
		var k := float(i) / float(n)
		var freq := lerpf(2100.0, 240.0, k * k)
		phase += TAU * freq / RATE
		var saw := 2.0 * fmod(phase / TAU, 1.0) - 1.0
		out[i] = (saw * 0.4 + _noise() * 0.3) * pow(1.0 - k, 1.5) * 0.7
	return _wav(out)

## Rising charge-up sweep while the boss coils for its charge.
func _make_counter() -> AudioStreamWAV:
	var dur := 0.4
	var n := int(RATE * dur)
	var out := PackedFloat32Array()
	out.resize(n)
	var partials := [1244.0, 1866.0, 2513.0, 3390.0]
	for i in n:
		var t := float(i) / RATE
		var v := _noise() * exp(-t * 60.0) * 0.5
		for j in partials.size():
			v += sin(TAU * partials[j] * t) * exp(-t * (10.0 + 4.0 * j)) * (0.32 - 0.05 * j)
		out[i] = v * 0.9
	return _wav(out)

func _make_enrage() -> AudioStreamWAV:
	var dur := 0.55
	var n := int(RATE * dur)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t := float(i) / RATE
		var k := float(i) / float(n)
		var trem := 0.7 + 0.3 * sin(TAU * 22.0 * t)
		var saw := 2.0 * fmod(82.4 * t, 1.0) - 1.0
		var saw2 := 2.0 * fmod(110.0 * t, 1.0) - 1.0
		out[i] = (saw * 0.35 + saw2 * 0.25 + sin(TAU * 55.0 * t) * 0.4) * trem * sin(PI * clampf(k * 1.1, 0.0, 1.0)) * 0.7
	return _wav(out)


# ---------------------------------------------------------------- v22 BGM / ambience
## All synthesized, no audio assets: a slow minor pad whose root
## shifts with the mood (map / battle / final) over a storm-wind
## loop. Frequencies are snapped to whole cycles over the loop so
## it repeats without a click.
func _ensure_bus(bus_name: String) -> void:
	if AudioServer.get_bus_index(bus_name) < 0:
		AudioServer.add_bus()
		var idx := AudioServer.bus_count - 1
		AudioServer.set_bus_name(idx, bus_name)
		AudioServer.set_bus_send(idx, "Master")

func set_bgm_mood(mood: String) -> void:
	if mood == bgm_mood or _bgm_player == null:
		return
	bgm_mood = mood
	var root := 55.0
	var gain := -20.0
	match mood:
		"battle":
			root = 65.41
			gain = -17.0
		"final":
			root = 49.0
			gain = -15.0
	_bgm_player.stream = _make_pad_loop(root)
	_bgm_player.volume_db = gain
	_bgm_player.play()

func _loop_wav(samples: PackedFloat32Array) -> AudioStreamWAV:
	var w := _wav(samples)
	w.loop_mode = AudioStreamWAV.LOOP_FORWARD
	w.loop_begin = 0
	w.loop_end = samples.size()
	return w

func _make_pad_loop(root: float) -> AudioStreamWAV:
	var dur := 8.0
	var n := int(RATE * dur)
	var out := PackedFloat32Array()
	out.resize(n)
	var ratios := [1.0, 1.5, 2.0, 2.378, 3.0]
	var gains := [0.42, 0.20, 0.16, 0.10, 0.07]
	for i in n:
		var t := float(i) / RATE
		var v := 0.0
		for j in ratios.size():
			var cycles := roundf(root * ratios[j] * dur)
			var swell := 0.72 + 0.28 * sin(TAU * (float(j) + 1.0) * t / dur)
			v += sin(TAU * cycles * t / dur) * gains[j] * swell
		out[i] = v * 0.8
	return _loop_wav(out)

func _make_wind_loop() -> AudioStreamWAV:
	var dur := 6.0
	var n := int(RATE * dur)
	var out := PackedFloat32Array()
	out.resize(n)
	var lp := 0.0
	var raw := PackedFloat32Array()
	raw.resize(n)
	for i in n:
		lp += 0.045 * (_noise() - lp)
		raw[i] = lp
	# Crossfade the tail into the head so the loop has no seam.
	var fade := RATE / 2
	for i in n:
		var gust := 0.65 + 0.35 * sin(TAU * 2.0 * float(i) / float(n))
		var v := raw[i]
		if i < fade:
			var k := float(i) / float(fade)
			v = lerpf(raw[n - fade + i], raw[i], k)
		out[i] = v * gust * 1.5
	return _loop_wav(out)
