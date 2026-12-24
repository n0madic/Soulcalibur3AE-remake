extends SceneTree
## The reverb's echoes on a real sound device (run it with one, not on the Dummy driver of --headless; it plays muted; exits 1 on
## a failure):
##   /Applications/Godot.app/Contents/MacOS/Godot --display-driver headless --audio-driver CoreAudio --path remake --script res://tests/play_hall.gd
## or in a movie, whose sound the program mixes itself (with a display; the movie is silent):
##   ... --always-on-top --resolution 320x240 --fixed-fps 60 --write-movie /tmp/hall.avi --path remake --script res://tests/play_hall.gd
## A click on HallRoom's bus comes back after HallReverb.FIRST_ECHO and the half-band filters' LATE, the SPU2's 42.1 ms, whatever the
## device's chunks, as loud as the reverb's own answer to it: again after the player slept.  Regression: Godot's own reverb stood in
## for the preset, whose first echo came after 25 ms.

const LEVEL := 0.5
const NEAR := 0.0002                       # s
const RUNS := 3
const WIDTH := 8                           # frames of the click
const TO_FIRST := 0.055                    # s of the answer looked at

var failed := 0


func _init() -> void:
	_run.call_deferred()


func _wait(seconds: float) -> void:
	await create_timer(seconds).timeout


func _run() -> void:
	if not HallRoom.heard():
		print("FAILED: no sound device")
		quit(1)
		return
	AudioServer.set_bus_volume_db(0, -80.0)
	var heard := AudioEffectCapture.new()
	heard.buffer_length = 2.0
	AudioServer.add_bus_effect(0, heard)
	var rate := int(AudioServer.get_mix_rate())
	var data := PackedByteArray()
	data.resize(4 * rate)
	for i in WIDTH:
		data.encode_s16(4 * (2000 + i), 32767)
		data.encode_s16(4 * (2000 + i) + 2, 32767)
	var click := AudioStreamWAV.new()
	click.format = AudioStreamWAV.FORMAT_16_BITS
	click.stereo = true
	click.mix_rate = rate
	click.data = data
	var p := AudioStreamPlayer.new()
	p.stream = click
	root.add_child(p)
	var alone := PackedVector2Array()                                # the reverb's own answer, without a room
	alone.resize(int(TO_FIRST * rate) / 2 * 2)
	for i in WIDTH:
		alone[i] = Vector2.ONE
	alone = HallReverb.new(rate).process(alone)
	var want := 0.0
	var want_at := 0
	for i in alone.size():
		if absf(alone[i].x) > want:
			want = absf(alone[i].x)
			want_at = i
	HallRoom.set_reverb(LEVEL)
	await _wait(0.2)
	for run in RUNS:
		heard.clear_buffer()
		p.bus = HallRoom.bus()
		p.play()
		await _wait(0.7)
		var got := heard.get_buffer(heard.get_frames_available())
		var at := 0
		while at < got.size() and got[at].x < 0.5:
			at += 1
		var top := 0.0
		var echo := 0
		for i in range(at + int(0.01 * rate), mini(at + alone.size(), got.size())):
			if absf(got[i].x) > top:
				top = absf(got[i].x)
				echo = i
		var after := float(echo - at) / rate
		if absf(after - float(want_at) / rate) > NEAR or absf(top / (want * LEVEL) - 1.0) > 0.02:
			failed += 1
			print("FAIL: run %d: the first echo after %.2f ms at %.4f, not %.2f at %.4f" % [run, after * 1000.0, top,
					want_at * 1000.0 / rate, want * LEVEL])
		if run == 0:
			await _wait(HallReverb.TAIL + 1.0)
			if HallRoom._one._on:
				failed += 1
				print("FAIL: awake after the tail")
	if HallRoom._one.restarts:
		failed += 1
		print("FAIL: %d underruns" % HallRoom._one.restarts)
	print("OK" if failed == 0 else "FAILED (%d)" % failed)
	quit(1 if failed else 0)
