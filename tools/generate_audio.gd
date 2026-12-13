extends SceneTree
## Slice 7.10 original audio generator (procedural synthesis, no samples).
## Run headless: godot --headless --path . -s res://tools/generate_audio.gd
## Writes mono 22050 Hz 16-bit WAVs under assets/audio/. Deterministic
## (seeded noise). Music loops seamlessly (8-bar cycle, C-Am-F-G family).

const SR := 22050

func _midi(m: int) -> float:
	return 440.0 * pow(2.0, float(m - 69) / 12.0)

func _put_ascii(bytes: PackedByteArray, offset: int, text: String) -> void:
	for i in text.length():
		bytes.encode_u8(offset + i, text.unicode_at(i))

func _write_wav(path: String, samples: PackedFloat32Array) -> void:
	var abs_path := ProjectSettings.globalize_path("res://" + path)
	var dir := abs_path.get_base_dir()
	if not DirAccess.dir_exists_absolute(dir):
		DirAccess.make_dir_recursive_absolute(dir)
	var data_len := samples.size() * 2
	var bytes := PackedByteArray()
	bytes.resize(44 + data_len)
	bytes.encode_s32(4, 36 + data_len)
	_put_ascii(bytes, 0, "RIFF")
	_put_ascii(bytes, 8, "WAVE")
	_put_ascii(bytes, 12, "fmt ")
	bytes.encode_s32(16, 16)
	bytes.encode_s16(20, 1)
	bytes.encode_s16(22, 1)
	bytes.encode_s32(24, SR)
	bytes.encode_s32(28, SR * 2)
	bytes.encode_s16(32, 2)
	bytes.encode_s16(34, 16)
	_put_ascii(bytes, 36, "data")
	bytes.encode_s32(40, data_len)
	for i in samples.size():
		var v := clampf(tanh(samples[i] * 1.15) * 0.82, -1.0, 1.0)
		bytes.encode_s16(44 + i * 2, int(round(v * 32767.0)))
	var f := FileAccess.open(abs_path, FileAccess.WRITE)
	if f == null:
		push_error("cannot write " + path)
		return
	f.store_buffer(bytes)
	f.close()
	_validate_wav(abs_path, path, data_len)
	print("AUDIO ", path, " ", samples.size(), " samples")

func _validate_wav(abs_path: String, rel_path: String, data_len: int) -> void:
	var f := FileAccess.open(abs_path, FileAccess.READ)
	if f == null:
		push_error("VALIDATION cannot reopen " + rel_path)
		return
	var total := int(f.get_length())
	var head := f.get_buffer(mini(total, 44))
	f.close()
	var ok := total == 44 + data_len
	ok = ok and head.decode_s32(4) == total - 8
	ok = ok and head.decode_s32(40) == data_len
	ok = ok and head.decode_s16(34) == 16
	if not ok:
		push_error("WAV INVALID " + rel_path + " total=" + str(total) + " data_len=" + str(data_len))
	else:
		print("WAV-OK ", rel_path)

func _add_tone(buf: PackedFloat32Array, start_sec: float, dur_sec: float, freq: float, gain: float, kind: int, attack: float = 0.05, release: float = 0.25) -> void:
	var s0 := int(start_sec * SR)
	var s1 := mini(buf.size(), int((start_sec + dur_sec) * SR))
	for i in range(s0, s1):
		var t := float(i - s0) / SR
		var env := 1.0
		if t < attack:
			env = t / maxf(attack, 0.001)
		var remain := dur_sec - t
		if remain < release:
			env = minf(env, clampf(remain / maxf(release, 0.001), 0.0, 1.0))
		var ph := TAU * freq * t
		var v := sin(ph)
		if kind == 1:
			v += 0.3 * sin(ph * 3.0)
		elif kind == 2:
			v += 0.3 * sin(ph * 2.0) + 0.08 * sin(ph * 3.0)
		buf[i] += v * gain * env

func _add_sweep(buf: PackedFloat32Array, start_sec: float, dur_sec: float, f0: float, f1: float, gain: float, attack: float = 0.02, release: float = 0.08) -> void:
	var s0 := int(start_sec * SR)
	var s1 := mini(buf.size(), int((start_sec + dur_sec) * SR))
	var phase := 0.0
	for i in range(s0, s1):
		var t := float(i - s0) / SR
		var frac := clampf(t / maxf(dur_sec, 0.001), 0.0, 1.0)
		var freq := lerpf(f0, f1, frac)
		phase += TAU * freq / SR
		var env := 1.0
		if t < attack:
			env = t / maxf(attack, 0.001)
		var remain := dur_sec - t
		if remain < release:
			env = minf(env, clampf(remain / maxf(release, 0.001), 0.0, 1.0))
		buf[i] += sin(phase) * gain * env

func _add_noise(buf: PackedFloat32Array, start_sec: float, dur_sec: float, gain: float, lp: float, seed_val: int, attack: float = 0.01, release: float = 0.08) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val
	var s0 := int(start_sec * SR)
	var s1 := mini(buf.size(), int((start_sec + dur_sec) * SR))
	var prev := 0.0
	for i in range(s0, s1):
		var t := float(i - s0) / SR
		var n := rng.randf_range(-1.0, 1.0)
		prev += lp * (n - prev)
		var env := 1.0
		if t < attack:
			env = t / maxf(attack, 0.001)
		var remain := dur_sec - t
		if remain < release:
			env = minf(env, clampf(remain / maxf(release, 0.001), 0.0, 1.0))
		buf[i] += prev * gain * env

func _music(bpm: float, gameplay: bool) -> PackedFloat32Array:
	var spb := 60.0 / bpm
	var bars := 8
	var total := bars * 4.0 * spb
	var buf := PackedFloat32Array()
	buf.resize(int(total * SR))
	# Chords per bar (MIDI): C G Am F C G Am F roots + triads.
	var roots: Array[int] = [48, 43, 45, 41, 48, 43, 45, 41]
	var thirds: Array[int] = [52, 47, 48, 45, 52, 47, 48, 45]
	var fifths: Array[int] = [55, 50, 52, 48, 55, 50, 52, 48]
	for bar in bars:
		var t0 := float(bar) * 4.0 * spb
		var chord_dur := 4.0 * spb + 0.8
		for tone_midi in [roots[bar], thirds[bar], fifths[bar]]:
			_add_tone(buf, t0, chord_dur, _midi(tone_midi), 0.045 if gameplay else 0.06, 0, 0.7, 0.8)
		if gameplay:
			# eighth-note bass pulse + gentle arp
			for e in 8:
				var et := t0 + float(e) * spb * 0.5
				var bass_midi: int = roots[bar] if e % 4 != 2 else roots[bar] + 7
				_add_tone(buf, et, spb * 0.42, _midi(bass_midi - 12), 0.075, 1, 0.02, 0.1)
				var arp_notes: Array[int] = [roots[bar] + 12, thirds[bar] + 12, fifths[bar] + 12, thirds[bar] + 12]
				_add_tone(buf, et, spb * 0.4, _midi(arp_notes[e % 4]), 0.038, 2, 0.02, 0.12)
		else:
			_add_tone(buf, t0, 4.0 * spb, _midi(roots[bar] - 12), 0.07, 0, 0.3, 0.5)
	# Melody phrases (beat_within_loop, midi, beats). Menu: sparse halves.
	# Gameplay: light quarters. Both end on/near tonic for a clean loop.
	var menu_melody: Array = [
		[0.0, 76, 2.0], [2.0, 79, 2.0], [4.0, 74, 2.0], [6.0, 71, 2.0],
		[8.0, 72, 2.0], [10.0, 76, 2.0], [12.0, 77, 2.0], [14.0, 76, 2.0],
		[16.0, 79, 2.0], [18.0, 81, 2.0], [20.0, 79, 2.0], [22.0, 74, 2.0],
		[24.0, 76, 2.0], [26.0, 72, 2.0], [28.0, 74, 4.0],
	]
	var game_melody: Array = [
		[0.0, 76, 1.0], [1.0, 79, 1.0], [2.0, 81, 1.0], [3.0, 79, 1.0],
		[4.0, 74, 1.0], [5.0, 76, 1.0], [6.0, 79, 2.0], [8.0, 72, 1.0],
		[9.0, 74, 1.0], [10.0, 76, 1.0], [11.0, 72, 1.0], [12.0, 77, 1.0],
		[13.0, 76, 1.0], [14.0, 81, 2.0], [16.0, 79, 1.0], [17.0, 81, 1.0],
		[18.0, 84, 1.0], [19.0, 81, 1.0], [20.0, 79, 1.0], [21.0, 76, 1.0],
		[22.0, 74, 2.0], [24.0, 76, 1.0], [25.0, 72, 1.0], [26.0, 74, 2.0],
		[28.0, 76, 4.0],
	]
	var melody: Array = game_melody if gameplay else menu_melody
	for note in melody:
		var start := float(note[0]) * spb
		var dur := float(note[2]) * spb
		var gain := 0.11 if gameplay else 0.13
		_add_tone(buf, start, dur, _midi(int(note[1])), gain, 2, 0.06, 0.3)
	return buf

func _sfx_buffer(dur: float) -> PackedFloat32Array:
	var buf := PackedFloat32Array()
	buf.resize(int(dur * SR))
	return buf

func _make_sfx() -> void:
	# till: lowpassed noise thud + pitch-dropping thump
	var till := _sfx_buffer(0.22)
	_add_noise(till, 0.0, 0.16, 0.5, 0.25, 11, 0.005, 0.08)
	_add_sweep(till, 0.0, 0.13, 110.0, 55.0, 0.4, 0.005, 0.06)
	_write_wav("assets/audio/sfx/till.wav", till)
	# plant: soft pat
	var plant := _sfx_buffer(0.16)
	_add_sweep(plant, 0.0, 0.1, 200.0, 95.0, 0.35, 0.01, 0.05)
	_add_noise(plant, 0.0, 0.04, 0.12, 0.6, 12, 0.002, 0.02)
	_write_wav("assets/audio/sfx/plant.wav", plant)
	# water: noise wash + droplet pings
	var water := _sfx_buffer(0.45)
	_add_noise(water, 0.0, 0.4, 0.3, 0.45, 13, 0.03, 0.15)
	for i in 3:
		_add_tone(water, 0.06 + float(i) * 0.1, 0.08, _midi(76 - i * 3), 0.1, 0, 0.005, 0.05)
	_write_wav("assets/audio/sfx/water.wav", water)
	# harvest: pop + sparkle ding
	var harvest := _sfx_buffer(0.35)
	_add_sweep(harvest, 0.0, 0.11, 300.0, 680.0, 0.38, 0.005, 0.05)
	_add_tone(harvest, 0.07, 0.22, _midi(88), 0.12, 0, 0.005, 0.18)
	_write_wav("assets/audio/sfx/harvest.wav", harvest)
	# coin: two square-ish dings
	var coin := _sfx_buffer(0.3)
	_add_tone(coin, 0.0, 0.08, _midi(83), 0.2, 1, 0.003, 0.03)
	_add_tone(coin, 0.07, 0.2, _midi(88), 0.2, 1, 0.003, 0.14)
	_write_wav("assets/audio/sfx/coin.wav", coin)
	# UI click / hover / confirm
	var click := _sfx_buffer(0.07)
	_add_tone(click, 0.0, 0.05, 660.0, 0.22, 0, 0.003, 0.03)
	_write_wav("assets/audio/sfx/click.wav", click)
	var hover := _sfx_buffer(0.04)
	_add_tone(hover, 0.0, 0.025, 1150.0, 0.08, 0, 0.002, 0.015)
	_write_wav("assets/audio/sfx/hover.wav", hover)
	var confirm := _sfx_buffer(0.18)
	_add_tone(confirm, 0.0, 0.07, 659.0, 0.2, 0, 0.005, 0.03)
	_add_tone(confirm, 0.06, 0.11, 880.0, 0.2, 0, 0.005, 0.08)
	_write_wav("assets/audio/sfx/confirm.wav", confirm)
	# panel swooshes
	var popen := _sfx_buffer(0.22)
	_add_noise(popen, 0.0, 0.18, 0.16, 0.4, 14, 0.02, 0.08)
	_add_sweep(popen, 0.0, 0.16, 300.0, 540.0, 0.05, 0.02, 0.07)
	_write_wav("assets/audio/sfx/panel_open.wav", popen)
	var pclose := _sfx_buffer(0.2)
	_add_noise(pclose, 0.0, 0.16, 0.14, 0.3, 15, 0.02, 0.08)
	_add_sweep(pclose, 0.0, 0.14, 520.0, 280.0, 0.05, 0.02, 0.07)
	_write_wav("assets/audio/sfx/panel_close.wav", pclose)
	# objective fanfare arpeggio
	var obj := _sfx_buffer(0.8)
	for i in 4:
		_add_tone(obj, float(i) * 0.09, 0.45, _midi([72, 76, 79, 84][i]), 0.17, 2, 0.01, 0.3)
	_write_wav("assets/audio/sfx/objective.wav", obj)
	# dialogue blips
	var blip := _sfx_buffer(0.08)
	_add_tone(blip, 0.0, 0.05, 860.0, 0.14, 0, 0.005, 0.03)
	_write_wav("assets/audio/sfx/blip.wav", blip)
	var send := _sfx_buffer(0.12)
	_add_sweep(send, 0.0, 0.08, 500.0, 760.0, 0.16, 0.005, 0.04)
	_write_wav("assets/audio/sfx/send.wav", send)
	# day chime: two soft bells
	var chime := _sfx_buffer(1.3)
	_add_tone(chime, 0.0, 1.0, _midi(76), 0.14, 0, 0.005, 0.8)
	_add_tone(chime, 0.0, 1.0, _midi(76) * 2.76, 0.04, 0, 0.005, 0.7)
	_add_tone(chime, 0.16, 1.0, _midi(71), 0.12, 0, 0.005, 0.8)
	_add_tone(chime, 0.16, 1.0, _midi(71) * 2.76, 0.035, 0, 0.005, 0.7)
	_write_wav("assets/audio/sfx/day_chime.wav", chime)
	# error tick (rejected actions only; never a success sound)
	var err := _sfx_buffer(0.12)
	_add_tone(err, 0.0, 0.08, 145.0, 0.22, 1, 0.003, 0.05)
	_write_wav("assets/audio/sfx/error.wav", err)
	# chicken cluck: two descending chirps (pet feedback, all peers)
	var cluck := _sfx_buffer(0.34)
	_add_sweep(cluck, 0.0, 0.08, 720.0, 430.0, 0.30, 0.004, 0.05)
	_add_sweep(cluck, 0.11, 0.09, 690.0, 400.0, 0.26, 0.004, 0.06)
	_write_wav("assets/audio/sfx/cluck.wav", cluck)
	# egg pop: soft rising blip (collection feedback, all peers)
	var egg_pop := _sfx_buffer(0.22)
	_add_sweep(egg_pop, 0.0, 0.09, 380.0, 720.0, 0.24, 0.004, 0.06)
	_add_tone(egg_pop, 0.05, 0.14, _midi(84), 0.08, 0, 0.004, 0.12)
	_write_wav("assets/audio/sfx/egg_pop.wav", egg_pop)
	# rain loop: 2.5s of soft filtered noise (looped by WeatherManager)
	var rain_loop := _sfx_buffer(2.5)
	_add_noise(rain_loop, 0.0, 2.5, 0.16, 0.22, 31, 0.4, 0.4)
	_write_wav("assets/audio/sfx/rain_loop.wav", rain_loop)
	# thunder: long low rumble burst (storm flashes, all peers)
	var thunder := _sfx_buffer(1.4)
	_add_noise(thunder, 0.0, 1.3, 0.5, 0.08, 41, 0.01, 1.1)
	_add_tone(thunder, 0.0, 1.0, 55.0, 0.20, 0, 0.01, 0.9)
	_write_wav("assets/audio/sfx/thunder.wav", thunder)

func _init() -> void:
	_write_wav("assets/audio/music/menu.wav", _music(92.0, false))
	_write_wav("assets/audio/music/gameplay.wav", _music(104.0, true))
	_make_sfx()
	print("AUDIO-GENERATION-DONE")
	quit()
