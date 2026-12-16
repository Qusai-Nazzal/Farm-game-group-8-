extends Node

const CLICK = preload("res://assets/audio/sfx/click.wav")
const MELODY := [60, 64, 67, 0, 69, 67, 64, 0, 57, 60, 64, 67, 64, 0, 0, 0,
	53, 60, 65, 69, 72, 69, 67, 0, 55, 62, 67, 64, 62, 0, 0, 0]
var note_index := 0
var pluck := AudioStreamPlayer.new()

static func apply_volume(game: Node):
	for channel in ["Music", "SFX"]:
		if AudioServer.get_bus_index(channel) < 0:
			AudioServer.add_bus()
			AudioServer.set_bus_name(AudioServer.bus_count - 1, channel)
		var volume: float = game._cfg_float("audio", channel, 0.65)
		AudioServer.set_bus_volume_linear(AudioServer.get_bus_index(channel), volume)

static func click(source: Node, pitch := 1.0):
	if AudioServer.get_driver_name() == "Dummy":
		return
	var sound := AudioStreamPlayer.new()
	source.get_tree().root.add_child(sound)
	sound.process_mode = Node.PROCESS_MODE_ALWAYS
	sound.stream = CLICK
	sound.bus = "SFX"
	sound.pitch_scale = pitch
	sound.finished.connect(sound.queue_free)
	sound.play()

func _ready():
	apply_volume(get_node("/root/GameManager"))
	add_child(pluck)
	if AudioServer.get_driver_name() == "Dummy":
		return
	# Short decaying pluck, synthesized once. Pitch changes play the melody.
	var wave := AudioStreamWAV.new()
	wave.mix_rate = 12000
	wave.format = AudioStreamWAV.FORMAT_16_BITS
	var samples := PackedByteArray()
	samples.resize(24000)
	for i in 12000:
		var t := i / 12000.0
		var phase := TAU * 261.63 * t
		var amplitude := minf(t * 100, 1) * exp(-6 * t)
		samples.encode_s16(i * 2, int(2800 * amplitude * (sin(phase) + 0.22 * sin(phase * 2))))
	wave.data = samples
	pluck.stream = wave
	pluck.max_polyphony = 3
	pluck.bus = "Music"
	var beat := Timer.new()
	add_child(beat)
	beat.timeout.connect(_next_note)
	beat.start(0.48)

func _exit_tree():
	pluck.stop()

func _next_note():
	var note: int = MELODY[note_index]
	note_index = (note_index + 1) % MELODY.size()
	if note:
		pluck.pitch_scale = pow(2.0, (note - 60) / 12.0)
		pluck.play()

func play_sfx(cue: String):
	click(self, {"cluck": 0.65, "thunder": 0.2, "egg_pop": 1.4}.get(cue, 1.0))
