extends SceneTree
## Tests of remake/engine/screen_fade.gd (ScreenFade: the screen's dim FUN_001a6028 / FUN_001a60c8 and colour fade FUN_001a5d38 /
## FUN_001a5ec0, docs/05 3.3 "The screen fades"); GameFlow's use of it is in test_game_flow.gd.
##
##   godot --headless --path remake --script res://tests/test_screen_fade.gd
##
## The frame counts and levels are those of the EE's float32 add.s (rounding toward zero), worked out by hand from the code.  With
## SC3_DIM_CAPTURE=<absolute path of tools/dim_capture.py json> (work/captures/dim_attract1.json) the dims at two attract bouts'
## ends too, brightness by brightness, with the display's hold; with SC3_LEGEND_SCREENS_CAPTURE=<tools/legend_capture.py json that
## holds `dim`> (legend_player2_full.json, legend_player2_weaken.json, legend_names1.json) every dim of a Legend run: into the title's
## scenes, the mode select (two steps a frame) and the select, into each next battle and into the results (two steps once their
## task's files are in).

var failures := 0


func _initialize() -> void:
	_from_color()
	_to_color()
	_keep()
	_dim()
	_hold()
	_captured()
	_captured_run()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


## Steps until `step` returns false; the shares drawn on the way.
func _run(s: ScreenFade) -> Array:
	var shown := []
	var n := 0
	while true:
		n += 1
		var going := s.step()
		shown.append(s.shown)
		if not going or n > 1000:
			break
	return [n, shown]


func _from_color() -> void:
	var s := ScreenFade.new()
	s.brightness = 0.0
	s.start(0.0, 0.0, 0.0, ScreenFade.FROM_COLOR, 30)
	check(s.mode == ScreenFade.FROM_COLOR and s.level == 1.0 and s.rate == -EeMem.f(1.0 / 30.0), "mode 2: from 1 by -1/30")
	check(s.shown == 0.0, "the share drawn moves at the step, not at the start")
	var r := _run(s)
	var shown: Array = r[1]
	check(s.brightness == 1.0, "mode 2 puts the brightness back")
	check(shown[0] == 1.0 and shown[1] == EeMem.f(0.9666666984558105), "the first frames draw 1, then 1 - 1/30: %s" % [shown.slice(0, 2)])
	check(shown[29] == EeMem.f(0.03333302214741707) and shown[30] == 0.0, "toward zero: 0.03333302 at frame 29, 0 at 30 (%.9f)" % shown[29])
	check(r[0] == 32 and s.mode == 0 and not s.done, "30 frames, 0 held 2 more, the end at the 32nd step (%d)" % r[0])
	var t := ScreenFade.new()
	t.brightness = 0.5
	t.start(0.0, 0.0, 0.0, ScreenFade.FROM_COLOR, 60)
	r = _run(t)
	check(r[0] == 63 and r[1][59] == EeMem.f(0.016666973009705544) and r[1][60] == EeMem.f(3.0547380447387695e-07) and r[1][61] == 0.0,
			"60 frames: still 3e-7 at frame 60 (rounding toward zero), the end at the 63rd step (%d)" % r[0])
	var z := ScreenFade.new()
	z.brightness = 0.0
	z.start(0.0, 0.0, 0.0, ScreenFade.FROM_COLOR, 0)
	check(z.rate == -1.0, "frames 0: one frame")


func _to_color() -> void:
	var s := ScreenFade.new()
	s.start(1.0, 1.0, 1.0, ScreenFade.TO_COLOR, 30)
	check(s.color == Color(1, 1, 1) and s.level == 0.0 and s.white == 2, "mode 1 to white: from 0, the white draw (DAT_0041a778 2)")
	var r := _run(s)
	var shown: Array = r[1]
	check(shown[30] == EeMem.f(0.9999995231628418) and shown[31] == 1.0, "toward zero: 0.9999995 at frame 30, 1 at 31")
	check(r[0] == 33 and s.done and s.mode == 0 and s.level == 1.0, "the end at the 33rd step with done, the colour left over the picture")
	s.start(0.0, 0.0, 0.0, ScreenFade.TO_COLOR, 10)
	check(s.white == 0 and s.level == 0.0 and not s.done, "a colour passed starts from 0 again")
	s.level = 0.5
	s.start(ScreenFade.KEEP, 0.0, 0.0, ScreenFade.TO_COLOR, 10)
	check(s.level == 0.5 and s.color == Color(0, 0, 0), "no colour: the fade goes on from where it is")


func _keep() -> void:
	var s := ScreenFade.new()
	s.color = Color(0.2, 0.4, 0.6)
	s.start(ScreenFade.KEEP, ScreenFade.KEEP, ScreenFade.KEEP, ScreenFade.FROM_COLOR, 30)
	check(s.mode == 0, "mode 2 without a colour does nothing over a clear picture (share 0, brightness 1)")
	s.brightness = 0.0
	s.start(ScreenFade.KEEP, ScreenFade.KEEP, ScreenFade.KEEP, ScreenFade.FROM_COLOR, 30)
	check(s.mode == ScreenFade.FROM_COLOR and s.color == Color(0.2, 0.4, 0.6) and s.level == 1.0, "... and keeps the colour under a dim")
	s.stop()
	check(s.mode == 0 and s.rate == 0.0 and s.level == 1.0, "stop: where it is")
	s.clear()
	check(s.mode == 0 and s.level == 0.0, "clear: no colour")


func _dim() -> void:
	var s := ScreenFade.new()
	s.start(0.0, 0.0, 0.0, ScreenFade.TO_COLOR, 30)
	s.color = Color(1, 0, 0)
	s.dim(30)
	check(s.dimming and s.white == 1 and s.mode == 0 and s.dim_rate == EeMem.f(-1.0 / 30.0), "dim: -1/30 a frame, the colour's fade stopped")
	var n := 0
	var at := -1
	while s.dim_step():
		n += 1
		if s.brightness == 0.0 and at < 0:
			at = n
	n += 1
	check(at == 30 and n == 32, "below 0 at the 30th step, black held to the 32nd (%d, %d)" % [at, n])
	check(s.brightness == 0.0 and s.color == Color(0, 0, 0) and not s.dimming and s.black() == 1.0, "the dim ends black")
	var t := ScreenFade.new()
	t.brightness = 2.0
	t.dim(0)
	check(t.brightness == 1.0 and t.dim_rate == -1.0, "the brightness is at most 1 and the frames at least 1")
	t.brightness = 0.0
	t.dim(10)
	check(t.brightness == ScreenFade.DIM_MIN, "... and at least 0.001")
	t.end_dim()
	check(t.brightness == 0.0 and not t.dimming, "end_dim: black at once")
	t.undim()
	check(t.brightness == 1.0 and t.black() == 0.0, "undim: the full picture")


## Regression: the port went on drawing the scene under a dim; the game shows no new picture until the dim is over
## (DAT_00398f5c, FUN_001a6028: with more than one frame).
func _hold() -> void:
	var s := ScreenFade.new()
	s.dim(1)
	check(not s.hold, "a dim of one frame holds nothing")
	s.dim(30)
	check(s.hold, "a dim holds the picture")
	while s.dim_step():
		check(s.hold, "... to the black (%.3f)" % s.brightness)
	check(not s.hold, "... and lets it go with its end")
	s.undim()
	s.dim(30)
	s.end_dim()
	check(not s.hold, "end_dim lets it go")
	s.dim(30)
	s.undim()
	check(not s.hold, "undim lets it go")


func _captured() -> void:
	var path := OS.get_environment("SC3_DIM_CAPTURE")
	if path == "":
		print("capture comparison skipped (set SC3_DIM_CAPTURE)")
		return
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	check(data is Array and not data.is_empty(), "the capture %s reads" % path)
	for d in data if data is Array else []:
		var want := [[1.0, true]]
		for p in d.polls:
			var e := [EeMem.f(float(p.bright)), int(p.hold) != 0]   # (Godot's JSON reads some floats a bit off)
			if e[0] != want[-1][0] or int(p.dimming) == 0:
				want.append(e)
			if int(p.dimming) == 0:
				break
		var s := ScreenFade.new()
		s.dim(30)
		var got := [[s.brightness, s.hold]]
		while true:
			var on := s.dim_step()
			if not on or s.brightness != got[-1][0]:
				got.append([s.brightness, s.hold])
			if not on:
				break
		check(got == want, "the dim's brightnesses and hold as the game's (%d steps, the game's %d)" % [got.size(), want.size()])


const D_ON := 0                            # a capture frame's `dim`: dimming, brightness, hold
const D_BRIGHT := 1
const D_HOLD := 2
const LOAD_STALL := 4                      # the frames a next battle's load may hold the main loop up in its first frame


## Each captured dim against the port's run of the same change: a frame's brightness is one of the port's at that frame or beside it
## (the poll reads before, in or after the update), and the lengths differ by the two ends' polls at most.
func _captured_run() -> void:
	var path := OS.get_environment("SC3_LEGEND_SCREENS_CAPTURE")
	if path == "":
		print("the Legend run's dims skipped (set SC3_LEGEND_SCREENS_CAPTURE)")
		return
	var frames: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	check(frames is Array and not frames.is_empty() and frames[0].has("dim"), "the capture %s holds the dims" % path)
	if failures:
		return
	var seen := {}
	var i := 1
	while i < frames.size():
		if int(frames[i].dim[D_ON]) == 0 or int(frames[i - 1].dim[D_ON]) != 0:
			i += 1
			continue
		var end := i
		while end < frames.size() and int(frames[end].dim[D_ON]) != 0:
			end += 1
		if end == frames.size():
			break
		var from := int(frames[i].scene)
		var to := int(frames[end].scene)
		var port := _port_dim(from, to)
		var n := int(frames[end].frame - frames[i].frame)
		var stall := 0
		if from == to and to == GameFlow.BATTLE and n > port.size() + 1:
			stall = LOAD_STALL
		check(n - stall in [port.size() - 2, port.size() - 1, port.size()], "frame %d, scene %x -> %x: the dim takes %d frames (%d a stall), the port's %d"
				% [frames[i].frame, from, to, n, stall, port.size()])
		var off := 0
		var held := true
		for j in range(i, end):
			var k := int(frames[j].frame - frames[i].frame) - stall
			var b := float(frames[j].dim[D_BRIGHT])
			var near := false
			for m in range(maxi(k - 1, -1), k + 3):
				for v in [1.0] if m < 0 else port[mini(m, port.size() - 1)]:
					near = near or is_equal_approx(b, v)
			off += 0 if near or k < 0 and b == 1.0 else 1
			held = held and int(frames[j].dim[D_HOLD]) != 0
		check(off == 0 and held, "frame %d, scene %x -> %x: %d brightnesses off, the picture held %s" % [frames[i].frame, from, to, off, held])
		seen[to] = seen.get(to, 0) + 1
		i = end
	print("  the Legend run's dims by the scene they lead to: %s" % seen)
	check(seen.get(GameFlow.MODE_SELECT, 0) > 0 and seen.get(GameFlow.BATTLE, 0) > 0, "the menu's and the battles' dims are in the capture")


## The port's brightnesses in each frame of a dim, one per step: the next battle's (the scene stays) or the flow's change to scene `to`.
func _port_dim(from: int, to: int) -> Array:
	var out := []
	if from == to and to == GameFlow.BATTLE:
		var s := ScreenFade.new()
		s.dim(GameFlow.FADE)
		var on := true
		while on:
			on = s.dim_step()
			out.append([s.brightness])
		return out
	var f := GameFlow.new(GameRng.new())
	f.goto(to, GameFlow.FADE)
	while f.screen.dimming:
		var now := []
		for _n in f._dim_steps():
			f.screen.dim_step()
			now.append(f.screen.brightness)
		out.append(now)
		f.fade_frame += 1
	return out
