extends SceneTree
## Tests of remake/engine/cross_fade.gd (CrossFade, the X-Fade FUN_0014e368; docs/05 3.3 "The picture cross-fade") and its
## callers: sc3_battle_set_phase (RoundFlow.set_phase), the entrances, Night Terror's return, the battle load's end, the
## format-0 camera track's cut (ThrowCamera._play_keys) and the continue / ending (GameFlow).
##
##   godot --headless --path remake --script res://tests/test_cross_fade.gd
##
## Without assets.  With SC3_XFADE_CAPTURE=<absolute path of tools/xfade_capture.py json> the captured fades' frames (the copy
## one frame after the start, alpha 1 then 1 - n / 30, the busy flag's end 31 frames after the start) are compared too, and
## with a capture that reads the render context's brightness (xfade_attract5.json) its value under every fade.

const P1 := MotionVM.P1
const P2 := MotionVM.P2
const ROOT := 0x100000
const FILE := 0x200000
const KEY := 0x18                          # a format-0 key's size
const MIN_POLLS := 20                      # of a captured fade's 30 frames (xfade_attract3.json's picture reads drop up to 7)

var failures := 0


func _initialize() -> void:
	_steps()
	_two()
	_refused()
	_phases()
	_entrance()
	_ring_return()
	_load_end()
	_track_cut()
	_flow()
	_view()
	_capture()
	check(EeMem.missing.is_empty(), "no read outside the memory regions: %s" % [EeMem.missing.keys().map(func(a): return "0x%x" % a)])
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


## One frame of the X-Fade tasks and the frame's end.
static func _frame(x: CrossFade) -> void:
	x.step()
	x.frame_end()


## The start's frame: the init sets the busy flag and the hold, the first update asks for the copy, which the frame's end makes
## (one copy, the host's on_copy called); the next frame the sprite at alpha 1 with the hold off, then 1 - n / 30 up to the
## frame 30 (alpha 0), the end at elapsed 31 clears the busy flag (31 frames after the start, xfade_attract1.json).
func _steps() -> void:
	var x := CrossFade.new()
	var copied := [0]
	x.on_copy = func() -> void: copied[0] += 1
	check(x.start(), "an idle renderer takes the cross-fade")
	check(not x.busy and not x.hold and x.alphas().is_empty(), "nothing before the task's first pass")
	x.step()
	check(x.busy and x.hold and x.copy_state == CrossFade.COPY_ASKED and x.alphas().is_empty(),
			"its first pass: busy, the display held, the copy asked for, no sprite")
	x.frame_end()
	check(x.copy_now and x.copy_state == CrossFade.COPY_DONE and x.copies == 1 and copied[0] == 1,
			"the frame's end makes the copy (the host's on_copy once)")
	var alphas := PackedFloat32Array()
	var ends := -1
	for n in range(1, 40):
		_frame(x)
		check(not x.copy_now, "one copy only (frame %d)" % n)
		var a := x.alphas()
		if a.size() == 1:
			alphas.append(a[0])
		if not x.busy and ends < 0:
			ends = n
	check(alphas.size() == 30 and alphas[0] == 1.0 and is_equal_approx(alphas[1], 1.0 - 2.0 / 30.0)
			and is_equal_approx(alphas[28], 1.0 / 30.0) and alphas[29] == 0.0,
			"alpha 1, then 1 - n / 30 to 0 at n = 30 (%s)" % [alphas])
	check(ends == 31 and x.tasks.is_empty() and not x.hold, "the task ends 31 frames after its start (%d)" % ends)
	check(copied[0] == 1, "no second copy")


## The battle load's end in an attract bout: the 60-frame fade and phase 1's 30-frame one in one frame share the copy; the first
## to end clears the busy flag while the other runs on (alpha 0.5 at its frame 30) [C capture xfade_attract1.json].
func _two() -> void:
	var x := CrossFade.new()
	check(x.start(CrossFade.LOAD_FRAMES) and x.start(), "two in one frame")
	_frame(x)
	check(x.copies == 1, "one copy for both")
	var at30 := PackedFloat32Array()
	for n in 30:
		_frame(x)
		at30 = x.alphas()
	check(at30.size() == 2 and at30[0] == 0.5 and at30[1] == 0.0, "frame 30: the 60-frame one at 0.5, the other at 0 (%s)" % [at30])
	_frame(x)
	check(not x.busy and x.tasks.size() == 1, "the 30-frame one's end clears the busy flag, the other runs on")
	check(x.start(), "a new one while the 60-frame one runs (the copy state done)")
	_frame(x)
	_frame(x)
	check(x.copies == 2 and x.alphas().size() == 2, "the new one's own copy")
	_tail()


## Regression (the view drew the float alpha): the 60-frame one's tail: the VS picture it copied still shows at its frame 59,
## over the intro's black bands as well, at the GS alpha 2 / 128 (a save state 61 frames into an attract intro: its top band
## is the VS picture at that alpha on 97.8 % of the pixels, docs/05 3.3 "Status of the open parts" (3)); it ends after its
## frame 60.
func _tail() -> void:
	var x := CrossFade.new()
	check(x.start(CrossFade.LOAD_FRAMES) and x.start(), "the load end's pair")
	_frame(x)
	var at := {}
	for n in range(1, 62):
		_frame(x)
		at[n] = x.alphas()
	check(at[30].size() == 2 and at[31].size() == 1, "the 30-frame one gone after its frame 30 (%s, %s)" % [at[30], at[31]])
	check(at[59].size() == 1 and is_equal_approx(at[59][0], 1.0 / 60.0) and CrossFade.gs_alpha(at[59][0]) == 2.0 / 128.0,
			"frame 59: the copy at 1 / 60, drawn at the GS alpha 2 (%s)" % [at[59]])
	# FUN_00110128's packing: x 128, clamped to 0 .. 255, truncated
	for c in [[1.0, 1.0], [0.5, 0.5], [29.0 / 30.0, 123.0 / 128.0], [1.0 / 60.0, 2.0 / 128.0], [0.0, 0.0], [-0.1, 0.0], [3.0, 255.0 / 128.0]]:
		check(CrossFade.gs_alpha(c[0]) == c[1], "gs_alpha(%f) = %f (%f)" % [c[0], c[1], CrossFade.gs_alpha(c[0])])
	check(at[60] == PackedFloat32Array([0.0]) and at[61].is_empty() and x.tasks.is_empty(), "frame 60 at 0, then the end (%s, %s)"
			% [at[60], at[61]])


## FUN_0014e368's gate: no new task while the renderer's copy is asked for by something else (+0xef 5, no X-Fade busy).
func _refused() -> void:
	var x := CrossFade.new()
	x.copy_state = CrossFade.COPY_ASKED
	check(not x.start() and x.tasks.is_empty(), "a copy pending without a cross-fade refuses it")
	x.busy = true
	check(x.start(), "while a cross-fade runs it is taken")
	x.clear()
	check(x.tasks.is_empty() and not x.busy and not x.hold, "clear")


## Two model-less fighters in a bout of `mode` with one player on side 0.
func _pair(mode := GameFlow.MODE_STANDARD, humans := [true, false]) -> Bout:
	var b := Bout.new()
	b.add({}, Vector3(-1, 0, 0), 0.25)
	b.add({}, Vector3(1, 0, 0), 0.75)
	b.set_mode(mode)
	b.set_humans(humans)
	b.legs_on = false
	return b


## sc3_battle_set_phase's cases: 1 without the curtain, 2 only in an attract bout (DAT_00419d1c not 0), 4, 5, 0x1d and 0x1f;
## none for the others.
func _phases() -> void:
	var b := _pair()
	var r := b.round
	for c in [[1, 1], [2, 0], [3, 0], [4, 1], [5, 1], [6, 0], [7, 0], [RoundFlow.RING_RETURN, 0], [RoundFlow.RING_RESTART, 1],
			[0x1f, 1]]:
		r.xfade.clear()
		r.set_phase(c[0])
		check(r.xfade.tasks.size() == c[1], "phase 0x%x: %d cross-fade(s) (%d)" % [c[0], c[1], r.xfade.tasks.size()])
	r.xfade.clear()
	b.m.w8(MotionVM.g(RoundFlow.G_SPECIAL), 1)
	r.set_phase(2)
	check(r.xfade.tasks.size() == 1, "phase 2 of an attract bout")
	r.xfade.clear()
	var sf := ScreenFade.new()
	sf.curtain = Curtain.new()
	r.screen = sf
	r.set_phase(1)
	check(r.xfade.tasks.size() == 1, "phase 1 with the curtain open")
	r.xfade.clear()
	sf.curtain.start()
	if sf.curtain.state() != Curtain.State.NONE:
		r.set_phase(1)
		check(r.xfade.tasks.is_empty(), "phase 1 under the curtain: none (FUN_001f1068() != 0)")
	else:
		check(false, "the curtain's start leaves State.NONE")
	b.dispose()


## Each entrance's state 0 (FUN_001ab8e8's start of an entrant) starts one.
func _entrance() -> void:
	var b := _pair()
	var r := b.round
	for fi in [P1, P2]:
		b.m.w32(fi + RoundFlow.F_ENTER, 1)                 # both enter (FUN_001ab8e8's -1 at the phase's frame 0)
	r.set_phase(7)
	r.xfade.clear()
	b.m.w32(MotionVM.g(RoundFlow.G_PHASE_TIME), 0)
	r.entrances()
	check(r.xfade.tasks.size() == 1, "an entrance's start: one cross-fade (%d)" % r.xfade.tasks.size())
	r.xfade.clear()
	b.m.w32(MotionVM.g(RoundFlow.G_PHASE_TIME), 1)
	r.entrances()
	check(r.xfade.tasks.is_empty(), "none while it runs (state 1)")
	b.dispose()


## Night Terror's return: its frame 0 (FUN_001aa140) starts one, the later frames none.
func _ring_return() -> void:
	var b := _pair()
	var r := b.round
	r.set_phase(RoundFlow.RING_RETURN)
	r.xfade.clear()
	b.m.w32(MotionVM.g(RoundFlow.G_PHASE_TIME), 0)
	r.ring_return()
	check(r.xfade.tasks.size() == 1, "the return's frame 0: one cross-fade")
	r.xfade.clear()
	b.m.w32(MotionVM.g(RoundFlow.G_PHASE_TIME), 1)
	r.ring_return()
	check(r.xfade.tasks.is_empty(), "frame 1: none")
	b.dispose()


## The battle load's end: a Standard load starts the 60-frame one alone (phase 6 has no case); an attract bout's (kind 1) ends in
## phase 1 in the same frame, the two together [C capture xfade_attract1.json: both at vsync 1737].
func _load_end() -> void:
	for c in [[0, [CrossFade.LOAD_FRAMES]], [1, [CrossFade.FRAMES, CrossFade.LOAD_FRAMES]]]:
		var b := _pair()
		b.set_incumbent(0)
		b.m.w8(MotionVM.g(RoundFlow.G_SPECIAL), c[0])
		b.battle_load()
		var got := []
		var older_from := -1                                  # the first tick with the copy asked for the picture before the last
		var lift_at := -1                                     # the tick of the lift (state 2, count 2)
		var older_before := false                             # the request just before the tick that starts the cross-fade
		var cleared := false                                  # ... and the copy made in that tick cleared it
		for n in 400:
			var asked: bool = b.round.xfade.older
			b.step(PackedInt32Array([0, 0]), [])
			b.world_step()
			if older_from < 0 and b.round.xfade.older:
				older_from = n
			if lift_at < 0 and b.m.f32(b.round.fighters[0] + MotionVM.F_POS + 4) == BattleLoad.LIFT:
				lift_at = n
			if not b.round.xfade.tasks.is_empty() and got.is_empty():
				older_before = asked
				cleared = b.round.xfade.copies == 1 and not b.round.xfade.older
				for t in b.round.xfade.tasks:
					got.append(t.frames)
			if not b.round.loading():
				break
		got.sort()
		check(got == c[1], "kind %d: the load's end starts %s (%s)" % [c[0], c[1], got])
		# the game's render shows the lift a frame after its word: the copy asked for at the load's end is the picture before the
		# last (CrossFade.older, set when the task reaches state 2, cleared by the copy), two renders kept before the lift's
		b.dispose()
		if c[0] == 0:
			check(older_from >= 0 and lift_at > older_from, "the picture before the last is asked for from state 2 (%d), before the lift (%d)"
					% [older_from, lift_at])
			check(older_before and cleared, "the tick that starts the cross-fade copies the older picture and clears the request")
	check(not CrossFade.new().older, "a fresh cross-fade asks for the last picture")
	var x := CrossFade.new()
	x.older = true
	x.copy_state = CrossFade.COPY_ASKED
	x.frame_end()
	check(not x.older and x.copies == 1, "the copy clears the request")
	# the attract's cut from the intro to the fight holds the bands alone (all 6 captured copies); the other phases' copies hold the lines
	var pb := _pair()
	for c in [[2, 1, true], [2, 0, false], [5, 1, false], [1, 1, false]]:
		pb.round.xfade.clear()
		pb.round.xfade.bands_only = false
		pb.m.w8(MotionVM.g(RoundFlow.G_SPECIAL), c[1])
		pb.round.set_phase(c[0])
		check(pb.round.xfade.bands_only == c[2], "phase %d, attract kind %d: bands only %s" % [c[0], c[1], c[2]])
	pb.dispose()
	var bx := CrossFade.new()
	bx.bands_only = true
	bx.copy_state = CrossFade.COPY_ASKED
	bx.frame_end()
	check(not bx.bands_only, "the copy clears bands_only")
	var wide := Image.create(640, 480, false, Image.FORMAT_RGBA8)
	wide.fill(Color.WHITE)
	CrossFadeView.blank(wide, AttractDirector.BANDS)
	check(wide.get_pixel(5, 5) == Color.BLACK and wide.get_pixel(5, 68) == Color.BLACK and wide.get_pixel(5, 69) == Color.WHITE
			and wide.get_pixel(5, 410) == Color.WHITE and wide.get_pixel(5, 413) == Color.BLACK and wide.get_pixel(639, 479) == Color.BLACK,
			"blank: the top band 64 lines and the bottom one from 384 on the 4:3 fit (x 480 / 448)")
	var a := Image.create(2, 2, false, Image.FORMAT_RGBA8)
	var o := Image.create(2, 2, false, Image.FORMAT_RGBA8)
	check(CrossFadeView.pick(false, a, o) == a and CrossFadeView.pick(true, a, o) == o and CrossFadeView.pick(true, a, null) == a,
			"the view takes the older picture when asked and one is kept, else the last")


## FUN_00225388: a format-0 track's cut from a segment of record type 2 while the heaviest sub-camera is a MotionCamera (type 7)
## starts one; a cut from another record type or with another camera on top does not.
func _track_cut() -> void:
	for c in [[2, 7, 1], [0, 7, 0], [2, 3, 0]]:
		var m := EeMem.new()
		m.alloc(FILE, 0x48 + 2 * (0x20 + 3 * KEY))
		m.w32(FILE, 1)
		m.w32(FILE + 4, 2)                                   # two segments
		m.w16(FILE + 8 + 2, c[0])                            # segment 0's record type
		m.w32(FILE + 8 + 4, 0x20 + 3 * KEY)
		m.w32(FILE + 0x10 + 4, 0x20 + 3 * KEY)
		for s in 2:
			m.w16(FILE + 0x48 + s * (0x20 + 3 * KEY) + 4, 3)    # three keys each
		m.alloc(BoutCamera.g(0x399500), 0x100)
		m.wf(BoutCamera.g(BoutCamera.STEP), 1.0)           # the frame step the track advances by
		var o := ThrowCamera.setup_track(m, ROOT, FILE)
		var tc := ThrowCamera.new(CameraDirector.new(m))
		tc.xfade = CrossFade.new()
		m.w32(ROOT + 0x1400 + 0x20, c[1])                    # the heaviest view's type
		check(tc.heaviest_type() == c[1], "heaviest_type: the weighted view's +0x20 (%d)" % tc.heaviest_type())
		var starts := []
		for i in 6:
			m.w32(BoutCamera.g(ThrowCamera.FRAME_COUNT), i + 1)
			var before := tc.xfade.tasks.size()
			tc.track_slot(o)
			if tc.xfade.tasks.size() > before:
				starts.append(i)
		check(starts.size() == c[2] and (c[2] == 0 or starts[0] == 3),
				"record type %d, camera type %d: %d cross-fade(s), at the cut to segment 1 (frame 3) (%s)" % [c[0], c[1], c[2], starts])


## GameFlow: the continue (sc3_battle_set_phase(8)) starts one (the ending's, FUN_001ad488's after set_phase(0x19), is the bout's:
## RoundFlow.next_round), which the flow steps while no bout holds it (RoundFlow.use_xfade binds it, `release` gives it back).
func _flow() -> void:
	var r := GameRng.new()
	r.seed_all(0x123)
	var f := GameFlow.new(r)
	for p in [GameFlow.PHASE_CONTINUE, GameFlow.PHASE_GAME_OVER]:
		f.xfade.clear()
		f._set_phase(p)
		check(f.xfade.tasks.size() == (0 if p == GameFlow.PHASE_GAME_OVER else 1), "GameFlow phase 0x%x" % p)
	f.xfade.clear()
	f.xfade.start()
	f.step(PackedInt32Array([0, 0]))
	check(f.xfade.hold and f.xfade.copies == 1, "the flow steps its cross-fade when no bout holds it")
	var b := _pair()
	b.round.use_xfade(f.xfade)
	check(b.round.xfade == f.xfade and f.xfade.bound, "a bout of the game takes the flow's")
	f.step(PackedInt32Array([0, 0]))
	check(f.xfade.hold, "the flow leaves a bound one to the bout")
	b.round.release()
	check(not f.xfade.bound, "release gives it back")
	f.step(PackedInt32Array([0, 0]))
	check(not f.xfade.hold and f.xfade.alphas().size() == 1, "the flow steps it again")
	b.dispose()


## The host's view: `bind` hooks the copy, a new bind or none unhooks it.
func _view() -> void:
	var v := CrossFadeView.new()
	var a := CrossFade.new()
	var c := CrossFade.new()
	v.bind(a)
	check(a.on_copy.is_valid(), "bind hooks the copy")
	v.bind(c)
	check(not a.on_copy.is_valid() and c.on_copy.is_valid(), "a new bind unhooks the old one")
	v.bind(null)
	check(not c.on_copy.is_valid(), "bind(null) unhooks")
	a.start()
	a.step()
	a.frame_end()
	check(v.picture == null, "no picture outside the tree")
	v.free()
	# regression: a headless run's dummy renderer has no viewport texture; every copy read it and printed "Parameter "t" is null"
	check(CrossFadeView.grab(null) == null, "grab: no viewport, no picture")
	check(DisplayServer.get_name() != "headless" or CrossFadeView.grab(root) == null, "grab: a headless run reads no texture")


## The captured fades (SC3_XFADE_CAPTURE): each start's copy one frame later at elapsed 1 alpha 1, then 1 - n / 30, the busy flag's
## end 31 frames after the start; the port's sequence is the same.
func _capture() -> void:
	var path := OS.get_environment("SC3_XFADE_CAPTURE")
	if path == "":
		print("capture comparison skipped (set SC3_XFADE_CAPTURE)")
		return
	var cap: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	var frames: Array = cap.get("frames", [])
	check(not frames.is_empty(), "the capture has frames")
	var by := {}
	for fr in frames:
		by[int(fr.frame)] = fr
	var starts := []
	var was := false
	for fr in frames:
		var busy := int(fr.busy) != 0
		if busy and not was:
			starts.append(int(fr.frame))
		was = busy
	check(starts.size() >= 3, "at least three fades captured (%d)" % starts.size())
	var x := CrossFade.new()
	x.start()
	_frame(x)
	var port := {0: [0.0]}
	for n in range(1, 31):
		_frame(x)
		port[n] = x.alphas()
	var checked := 0
	for s0 in starts:
		var first: Dictionary = by.get(s0, {})
		var ends := -1
		for n in range(1, 40):
			if by.has(s0 + n) and int(by[s0 + n].busy) == 0:
				ends = n
				break
		var lag := 0                                       # a copy that took two vsyncs (a slow frame: phase 5's)
		while by.has(s0 + lag + 1) and _waiting(by[s0 + lag + 1]):
			lag += 1
		for n in range(lag + 1, 8):                        # or whose polls were torn: the first fade poll's elapsed frames say how many
			var tasks: Array = by.get(s0 + n, {}).get("tasks", [])
			if not tasks.is_empty() and int(tasks[0].stage) == 3:
				lag = n - int(tasks[0].elapsed)
				break
		if first.is_empty() or ends < 0:
			continue
		var seen := 0                                      # polls with the fade's task read (a torn poll or a picture's read drops some)
		var ok := ends == 31 + lag
		for n in range(1, 31):
			var a := _alphas_of(by.get(s0 + n + lag, {}))
			if not a.is_empty():
				seen += 1
				ok = ok and _near(a, port[n][0])
		check(ok and seen >= MIN_POLLS, "fade at vsync %d: the copy, alphas and end as the port's (end +%d, lag %d, %d polls)"
				% [s0, ends, lag, seen])
		checked += 1
	check(checked >= 3, "%d fades compared" % checked)
	print("%d captured fades compared" % checked)
	_brightness(frames)


## A capture with the render context's brightness (xfade_capture.py's `bright`, `scale`, `xfades`): no live X-Fade task's
## frame has it below 1, so the sprite's RGBA packs with 128 (`CrossFade.gs_alpha`, docs/05 3.3 "The sprite's alpha").
func _brightness(frames: Array) -> void:
	var read := 0
	var dim := 0
	for fr in frames:
		if not fr.has("bright"):
			continue
		read += 1
		var busy := int(fr.busy) != 0 or not (fr.get("tasks", []) as Array).is_empty()
		if float(fr.bright) != 1.0:
			dim += 1
			check(not busy and int(fr.get("xfades", 0)) == 0, "vsync %d: brightness %.4f under an X-Fade (phase %d frame %d)"
					% [int(fr.frame), float(fr.bright), int(fr.phase), int(fr.time)])
		elif busy:
			check(float(fr.scale[1]) == 128.0, "vsync %d: the sprite factor 128 under an X-Fade (%s)" % [int(fr.frame), fr.scale])
	if read:
		print("brightness: %d frames read, %d below 1" % [read, dim])


## A poll whose tasks all still wait for the copy (FUN_0014e030).
static func _waiting(fr: Dictionary) -> bool:
	var ts: Array = fr.get("tasks", [])
	return not ts.is_empty() and ts.all(func(t): return int(t.stage) == 2)


static func _alphas_of(fr: Dictionary) -> Array:
	var out := []
	for t in fr.get("tasks", []):
		if int(t.stage) == 3:
			out.append(float(t.alpha))
	return out


static func _near(a: Array, v: float) -> bool:
	for w in a:
		if absf(float(w) - v) < 1e-5:
			return true
	return false
