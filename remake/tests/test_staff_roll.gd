extends SceneTree
## Tests of remake/engine/staff_roll.gd (StaffRoll: the staff roll's script, its layout, the picture schedule, the slide tasks and
## sprites, the interpreter's lines, Start and the end, docs/03 2.4 "The staff roll") on synthetic scripts and, with
## res://assets/staff_roll.glb (make import), on the shipped script (a2/0303); with
## SC3_STAFF_CAPTURE=<absolute path of work/captures/staff_roll1.json> (tools/staff_capture.py) every polled record of the game's roll
## (the clock, the schedule, the slide tasks, the pictures' sprites and the logo's) against the port's frame, whichever of the roll's,
## the slide tasks' and the sprites' updates it fell between.
##
##   godot --headless --path remake --script res://tests/test_staff_roll.gd

const REQUESTS := [660, 1025, 1390, 1754, 2119, 2484, 2848, 3213, 3577, 3942, 4307, 4671]   # staff_roll1.json: the clocks `next` counts the slots 305 .. 316
const FADES := [1207, 1572, 1937, 2301, 2666, 3030, 3395, 3760, 4124, 4489, 4854, 5218]   # ... and `gone` counts (FUN_00201600's calls)

var failures := 0


func _initialize() -> void:
	_parse()
	_layout()
	_kinds()
	_sprite()
	_sprite_place()
	_slides()
	_mixed_case()
	_box()
	_end_and_start()
	_logo()
	var script := _shipped()
	if not script.is_empty():
		_view_assets()
		_shipped_layout(script)
		_shipped_schedule(script)
		_shipped_lines(script)
		var cap := OS.get_environment("SC3_STAFF_CAPTURE")
		if cap != "":
			_capture(cap, script)
	await process_frame                            # the root enters the tree after _initialize returns
	_arcade()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


## A script's bytes from [kind, value or text, second text] records.
static func bytes(recs: Array) -> PackedByteArray:
	var b := PackedByteArray()
	for r in recs:
		var body := PackedByteArray()
		for v in r.slice(1):
			if v is String:
				for c in v:
					body.append(c.unicode_at(0) & 0xff)
				body.append(0)
			else:
				body.resize(body.size() + 2)
				body.encode_s16(body.size() - 2, v)
		if body.size() & 1:
			body.append(0)
		var o := b.size()
		b.resize(o + 4)
		b.encode_u16(o, r[0])
		b.encode_u16(o + 2, 4 + body.size())
		b.append_array(body)
	b.append_array(PackedByteArray([0, 0, 0, 0]))
	return b


static func font() -> SysFont:
	var rects := []
	var widths := []
	for c in 256:
		rects.append_array([0, 0, 1, 1])
		widths.append_array([0, 10])
	var cell := {cell = [10, 12], rects = rects, widths = widths}
	var f := SysFont.new()
	f.set_data([], [cell, cell, cell])
	return f


func _roll_of(recs: Array, mode := StaffRoll.MODE_STANDARD) -> StaffRoll:
	return StaffRoll.new(StaffRoll.parse(bytes(recs)), mode)


## Frames of `roll` on `f` (no Start); returns the frames run.
func _run(roll: StaffRoll, frames: int, f: SysFont = null, start_at := -1) -> int:
	var st := SysFont.State.new()
	var n := 0
	for i in frames:
		roll.step(f if f else SysFont.new(), st, i == start_at)
		n += 1
		if roll.finished != StaffRoll.END_NONE:
			break
	return n


func _parse() -> void:
	var r := StaffRoll.parse(bytes([[2, "SOULCALIBUR III"], [5, 10], [1, "ARCADE EDITION"], [6], [9, "LEFT", "RIGHT"], [0x10, 0]]))
	check(r.size() == 6, "six records: %d" % r.size())
	check(r[0].kind == 2 and r[0].text == "SOULCALIBUR III" and r[0].size == 20, "kind 2 'SOULCALIBUR III', its size 20: %s" % [r[0]])
	check(r[1].kind == 5 and r[1].value == 10 and r[1].size == 6, "kind 5 value 10, size 6")
	check(r[2].text == "ARCADE EDITION" and r[2].size == 20, "a text with its NUL padded to an even size")
	check(r[3].kind == 6 and r[3].size == 4, "kind 6 has no payload")
	check(r[4].text == "LEFT" and r[4].text2 == "RIGHT", "kind 9: the second string follows the first's NUL")
	check(r[5].kind == 0x10 and r[5].value == 0, "kind 0x10")
	var z := StaffRoll.parse(bytes([[1, "A"], [0xa, 5]]) + PackedByteArray([1, 0, 4, 0]))
	check(z.size() == 2, "a kind 0 ends the list: %d" % z.size())
	var l := StaffRoll.parse(bytes([[1, "æ"]]))
	check(l[0].text == "æ", "a byte of the text is a Latin-1 character")
	check(StaffRoll.parse(PackedByteArray()).is_empty(), "no bytes, no records")


## FUN_001ffef8: start / length / tail in frames, the gap and the rest, the first picture's due time and slot.
func _layout() -> void:
	var r := _roll_of([[0xa, 10], [0xd, 1], [0xe, 2], [1, "A"], [1, "B"], [2, "C"], [6], [6], [6], [6], [5, 15]])
	check(r.start == 60.0 and r.length == 600.0 and r.tail == 120.0, "start 60, length 600, tail 120 frames")
	# the span 600 x 2 = 1200; the fixed height 3 x 20 + 15; four gaps: int(1125 / 4) = 281, the rest 1200 - (75 + 1124) = 1
	check(r.gap == 281.0 and r.rest == 1.0, "gap 281, rest 1: %s %s" % [r.gap, r.rest])
	check(r.due == 660.0 and r.slot0 == 0x131 and r.t == 0.0 and r.next == 0 and r.gone == 0, "the first picture is due 600 frames after the start")
	var a := _roll_of([[0xa, 10], [5, 0], [7, "X"], [3, "Y"], [8, "L", "R"], [9, "L", "R"], [6]])
	check(a.gap == 1200.0 - 100.0 and a.rest == 0.0, "kind 5 of 0 is 20; 7, 3, 8 and 9 are 20 each: %s" % a.gap)
	var e := _roll_of([[0xa, 10], [1, "A"], [6], [0xb, 4], [1, "B"], [5, 100], [6]])
	check(e.gap == 1200.0 - 20.0 - 260.0, "a kind 0xb adds its value + 256 and counts nothing after it (not a later gap): %s" % e.gap)
	var d := _roll_of([[1, "A"], [6]])
	check(d.length == 0.0 and d.start == 0.0, "no kind 0xa / 0xd leaves them 0")
	var g := _roll_of([[0xa, 100], [0x10, 0], [6]])
	check(g.gap == 12000.0 - (48.0 + 20.0), "a logo's height + 20 (kind 0x10): %s" % g.gap)
	check(StaffRoll.first_slot(1) == 0x131 and StaffRoll.first_slot(0xf) == 0x149 and StaffRoll.first_slot(0x15) == 0x13d
			and StaffRoll.first_slot(0x16) == 0x13d and StaffRoll.first_slot(0x13) == 0x131 and StaffRoll.first_slot(0x1b) == 0x131,
			"the first picture's slot by mode")
	check(_roll_of([[0xa, 20]]).step_frames() == StageAnim.chop(600.0 / 13.0), "the schedule's step (1200 - 600) / 13 rounded toward zero")


## The lines each kind draws, at the rows the interpreter gives them, on a synthetic font (each glyph 10 wide, 12 tall).
func _kinds() -> void:
	var f := font()
	var r := _roll_of([[0xa, 10], [0xd, 0], [1, "AB"], [2, "CD"], [3, "EF"], [7, "GH"], [5, 30], [1, "IJ"], [6]])
	_run(r, 7, f)
	# t = 7: the first row is at 480 - 7 x 2 = 466 (its box at 467, 20 high: the cull wants y - h <= 448), the next at 486 (not drawn)
	check(r.t == 7.0, "the clock reads 7 on the seventh frame")
	var boxes := r.items.filter(func(i: Dictionary) -> bool: return i.kind == StaffRoll.ITEM_BOX)
	check(boxes.size() == 1, "one box: the second row is below the screen: %d" % boxes.size())
	check(r.runs.size() > 0, "the first line's text is drawn")
	var box: Dictionary = boxes[0]
	check(box.at == Vector2(320.0, 467.0), "a name's box is centred 1 below its row: %s" % box.at)
	check(box.size == Vector2(2 * 10 + 20, 12 + 8), "the box is the text's advance + (20, 8): %s" % box.size)
	check(box.radius == 6.0 and box.z == StaffRoll.BOX_Z, "radius 6, depth 0.2")
	var r2 := _roll_of([[0xa, 10], [0xd, 0], [1, "AB"], [2, "CD"], [3, "EF"], [7, "GH"], [5, 30], [1, "IJ"], [6]])
	_run(r2, 40, f)
	var ys := r2.items.filter(func(i: Dictionary) -> bool: return i.kind == StaffRoll.ITEM_BOX).map(func(i: Dictionary) -> float: return i.at.y)
	# t = 40: the rows at 480 - 80 = 400, 420 (kind 2: box at the row), 440 (kind 3 + 1), 460 (kind 7), 480 culled by the loop
	check(ys.size() >= 4, "four lines on the screen at t = 40: %d" % ys.size())
	check(is_equal_approx(ys[0], 401.0) and is_equal_approx(ys[1], 420.0) and is_equal_approx(ys[2], 441.0) and is_equal_approx(ys[3], 460.0),
			"the boxes' rows (kind 1 and 3 at +1, 2 and 7 at +0): %s" % [ys])
	# a pair at 200 and 440, a sides line
	var p := _roll_of([[0xa, 10], [0xd, 0], [9, "L", "R"]])
	_run(p, 7, f)
	var xs := p.items.filter(func(i: Dictionary) -> bool: return i.kind == StaffRoll.ITEM_BOX).map(func(i: Dictionary) -> float: return i.at.x)
	check(xs.size() == 2 and xs[0] == 200.0 and xs[1] == 440.0, "kind 9: boxes at x = 200 and 440: %s" % [xs])
	var sd := _roll_of([[0xa, 10], [0xd, 0], [8, "ABC", "DE"]])
	_run(sd, 7, f)
	xs = sd.items.filter(func(i: Dictionary) -> bool: return i.kind == StaffRoll.ITEM_BOX).map(func(i: Dictionary) -> float: return i.at.x)
	check(xs.size() == 2 and is_equal_approx(xs[0], 300.0 - 30.0 * 0.5) and is_equal_approx(xs[1], 340.0 + 10.0),
			"kind 8: the boxes of both sides (the format's $P1/ eats the slash): %s" % [xs])
	# kind 5's skip, kind 4's style, kind 0xf's rest
	var s := _roll_of([[0xa, 10], [0xd, 0], [4, 5], [3, "A"], [3, "B"], [0xf], [1, "C"], [6]])
	_run(s, 30, f)
	check(s.style == -1, "a kind 3 puts the style back to -1")
	var y1 := s.items.filter(func(i: Dictionary) -> bool: return i.kind == StaffRoll.ITEM_BOX).map(func(i: Dictionary) -> float: return i.at.y)
	check(y1.size() == 3 and is_equal_approx(y1[0], 421.0) and is_equal_approx(y1[1], 441.0) and is_equal_approx(y1[2], 461.0),
			"kinds 3, 3 and 1 stacked 20 apart (the rest 0 after the 0xf): %s" % [y1])
	# nothing above the screen is drawn
	var t := _roll_of([[0xa, 10], [0xd, 0], [1, "A"], [6]])
	_run(t, 249, f)
	check(not t.runs.is_empty() and not t.items.is_empty(), "the line at y = -18 (t = 249) is drawn")
	_run(t, 1, f)
	check(t.items.is_empty() and t.runs.is_empty(), "the line at y = -20 (t = 250) is not: -20 < y is the test")


## Regression: the roll's sprites are art for a 16:9 screen (FUN_001ffef8 / FUN_002013a8 set the task's +0x6f bit 0x80 and the
## record's 0xc0, the captured sprites' `flags` / `flags2`): 1.2444 times as wide on the 4:3 one, the pictures cut at its sides.
func _sprite_place() -> void:
	var q := StaffView.sprite_place({at = Vector2(320, 224), size = StaffRoll.PICTURE_SIZE}, StaffRoll.PICTURE_SIZE)
	var seen := 640.0 / BoutHud.WIDE_ART
	check(q[0] == Rect2(0, 0, 640, 448) and is_equal_approx(q[1].size.x, seen) and is_equal_approx(q[1].position.x, (640.0 - seen) * 0.5)
			and q[1].size.y == 448.0, "a picture fills the frame with its middle 514 columns (%s)" % [q])
	q = StaffView.sprite_place({at = Vector2(320, 400), size = Vector2(352, 48)}, Vector2(352, 48))
	check(q[0].is_equal_approx(Rect2(320.0 - 176.0 * BoutHud.WIDE_ART, 376, 352.0 * BoutHud.WIDE_ART, 48))
			and q[1].is_equal_approx(Rect2(0, 0, 352, 48)), "the logo whole, 438 wide (%s)" % [q])
	q = StaffView.sprite_place({at = Vector2(320, 460), size = Vector2(352, 48)}, Vector2(352, 48))
	check(q[0].end.y == 448.0 and q[1].is_equal_approx(Rect2(0, 0, 352, 12)), "its part below the frame cut (%s)" % [q])
	check(not StaffView.sprite_place({at = Vector2(320, 500), size = Vector2(352, 48)}, Vector2(352, 48))[0].has_area(), "none off the frame")


## FUN_001fe628: the fades and the commands.
func _sprite() -> void:
	var s := StaffRoll.Sprite.new()
	s.mode = 3
	s.limit = 240
	s.target = Vector3(320, 224, 2.0)
	for k in 242:
		s.update()
		if k == 0:
			check(s.alpha == 0 and s.count == 1 and s.vis and s.pos == s.target, "fade in: alpha 0 at count 0")
		if k == 1:
			check(s.alpha == 1 and s.count == 2, "... 1 at count 1 (255 / 240)")
		if k == 239:
			check(s.alpha == 253 and s.mode == 3 and s.count == 240, "... 253 at count 239 (239 x 255 / 240)")
		if k == 240:
			check(s.mode == 0 and s.alpha == 255 and s.count == 241, "the 241st update (count 240 is not below the limit): shown, count 241")
	s.commands.append([5, 240])
	s.update()
	check(s.mode == 4 and s.count == 1 and s.alpha == 255 and s.limit == 240, "command 5: fade out, count 0 -> 1, alpha 255")
	for k in 238:
		s.update()
	check(s.alpha == 3 and s.count == 239, "fade out: alpha 3 at count 238: %d %d" % [s.alpha, s.count])
	s.update()
	check(s.alpha == 2 and s.count == 240 and s.vis, "alpha 2 at count 239")
	s.update()
	check(s.alpha == 0 and s.mode == 1 and not s.vis and s.count == 241 and not s.dead, "the end of the fade out hides it (mode 1)")
	var k := StaffRoll.Sprite.new()
	k.mode = 4
	k.limit = 2
	k.count = 5
	k.update()
	check(k.mode == 1 and not k.vis, "a fade past its limit: hidden")
	k.mode = 5
	k.update()
	check(k.dead, "mode 5 past its limit: kill")
	var c := StaffRoll.Sprite.new()
	c.commands.append([2, 0])
	c.update()
	check(c.mode == 1 and not c.vis, "command 2: hide")
	c.commands.append([1, 0])
	c.update()
	check(c.mode == 0 and c.vis and c.alpha == 255, "command 1: show")
	c.commands.append([3, 0])
	c.update()
	check(c.mode == 2 and c.dead, "command 3: kill")
	var t := StaffRoll.Sprite.new()
	t.logo = 0
	t.target = Vector3(320, 100, 1)
	t.mode = 1
	t.update()
	check(t.pos == Vector3(1000, 1000, 1) and not t.vis, "a hidden sprite stays where it was")
	t.mode = 0
	t.update()
	check(t.pos == Vector3(320, 100, 1) and t.vis, "a shown one moves to its target")


## FUN_002013a8: a slide task from the request to the next one, frame by frame.
func _slides() -> void:
	var r := _roll_of([[0xa, 10]])
	var s: StaffRoll.Slide = r.slides[0]
	s.request = 305
	r.slide_tasks()
	check(s.state == 1 and s.request == -1 and s.slot == 305, "state 0 takes the request and starts the read")
	for i in StaffRoll.LOAD_FRAMES - 1:
		r.slide_tasks()
		check(s.state == 1, "the read takes %d frames: %d" % [StaffRoll.LOAD_FRAMES, i])
	r.slide_tasks()
	check(s.state == 2 and s.sprite != null, "the sprite once the read is done")
	check(s.sprite.slot == 305 and s.sprite.target == Vector3(320, 224, 2.0) and s.sprite.size == Vector2(640, 448)
			and s.sprite.mode == 3 and s.sprite.limit == 240 and s.sprite.centre() == Vector2(320, 224), "a 640 x 448 sprite at (320, 224, 2.0) fading in")
	r.slide_tasks()
	check(s.sprite.target.z == StageAnim.fpu_add(2.0, StaffRoll.Z_DRIFT), "its depth drifts 0.005 a frame")
	r.sprite_tasks()
	r.slide_tasks()
	check(s.sprite.target.z == StageAnim.fpu_add(StageAnim.fpu_add(2.0, StaffRoll.Z_DRIFT), StaffRoll.Z_DRIFT), "... on every frame")
	r._end_picture(s)
	check(s.state == 5, "told to end: state 5")
	r.slide_tasks()
	check(s.state == 3 and s.sprite.commands.size() == 1, "state 5 queues the fade out and waits (state 3)")
	r.sprite_tasks()                                       # the frame's sprite update takes the command
	var guard := 1
	while s.state == 3 and guard < 400:
		r.slide_tasks()
		r.sprite_tasks()
		guard += 1
	check(s.state == 4 and s.sprite == null and s.wait == 4, "the sprite gone: wait 4 (after %d frames)" % guard)
	check(guard == 242, "state 4 comes 242 frames after state 5 (t 1207 .. 1448 in the game): %d" % guard)
	for i in 4:
		r.slide_tasks()
		check(s.state == 4, "wait %d" % i)
	r.slide_tasks()
	check(s.state == 0 and s.wait == -1, "after the wait: state 0")
	s.request = 306
	r.slide_tasks()
	check(s.state == 1, "the next request is taken")
	r._end_picture(s)
	check(s.state == 4 and s.wait == 4, "a picture told to end while it is read: dropped (state 4)")
	var q: StaffRoll.Slide = r.slides[1]
	q.state = 2
	q.sprite = StaffRoll.Sprite.new()
	q.request = 310
	r.slide_tasks()
	check(q.state == 3 and q.sprite.commands.size() == 1, "a request while the picture is shown also fades it out")


func _mixed_case() -> void:
	var cases := {"PRODUCER": false, "SOUND DESIGNER": false, "Special Thanks": true, "A very": true, "AB very": false, "lower": true,
			"": false, "A1 b": true, "NAMCO  Hi": false, "123": false}
	for k in cases:
		check(StaffRoll._mixed_case(k) == cases[k], "kind 7's palette rule on '%s' is %s" % [k, cases[k]])


## FUN_00126b50's polygon: 17 points, flat top and bottom, the fan and the ring.
func _box() -> void:
	var tr := StaffRoll.box_triangles(Vector2(320, 100), Vector2(120, 28), 6.0)
	check(tr.size() == 16 + 32, "16 fan triangles and 32 ring triangles: %d" % tr.size())
	var lo := Vector2(1e9, 1e9)
	var hi := Vector2(-1e9, -1e9)
	for t in tr:
		for p in t.points:
			lo = lo.min(p)
			hi = hi.max(p)
	check(is_equal_approx(lo.x, 260.0) and is_equal_approx(hi.x, 380.0), "the outline spans the width: %s .. %s" % [lo.x, hi.x])
	check(is_equal_approx(lo.y, 86.0) and is_equal_approx(hi.y, 114.0), "... and the height (the sine x2 clamped): %s .. %s" % [lo.y, hi.y])
	check(tr[0].points[0] == Vector2(320, 100) and is_equal_approx(tr[0].colours[0].a, 0.875) and is_equal_approx(tr[0].colours[1].a, 0.4375),
			"the fan runs from the centre (alpha 0.875) to the rim (0.4375)")
	check(is_equal_approx(tr[16].colours[0].a, 0.4375) and tr[16].colours[1].a == 0.0, "the ring runs from 0.4375 to 0 at the outline")
	var ring := tr.slice(16)
	var inner_lo := 1e9
	var inner_hi := -1e9
	for t in ring:
		for k in 3:
			if t.colours[k].a > 0.0:
				inner_lo = minf(inner_lo, t.points[k].x)
				inner_hi = maxf(inner_hi, t.points[k].x)
	check(is_equal_approx(inner_lo, 266.0) and is_equal_approx(inner_hi, 374.0), "the inner polygon is inset by the radius: %s .. %s" % [inner_lo, inner_hi])
	check(StaffRoll.box_visible(100.0, 28.0) and not StaffRoll.box_visible(-29.0, 28.0) and StaffRoll.box_visible(-28.0, 28.0)
			and StaffRoll.box_visible(476.0, 28.0) and not StaffRoll.box_visible(477.0, 28.0), "the box's cull: -h <= y <= 448 + h")


## The natural end, Start's window and its 60 frames.
func _end_and_start() -> void:
	var r := _roll_of([[0xa, 10], [0xd, 1], [0xe, 2], [1, "A"], [6]])      # start 60, length 600, tail 120: the end after 780
	var n := _run(r, 2000)
	check(n == 781 and r.finished == StaffRoll.END_ROLL, "the roll ends at t = 781 (> start + length + tail = 780): %d" % n)
	var s := _roll_of([[0xa, 10], [0xd, 1], [0xe, 2], [1, "A"], [6]])
	var st := SysFont.State.new()
	var f := SysFont.new()
	for i in 60:
		s.step(f, st, true)                                # t = 1 .. 60: not past the start (t > 60 needed)
	check(not s.skip_flag, "Start before the script's start does nothing")
	s.step(f, st, true)                                    # t = 61: taken
	check(s.skip_flag and s.skipped and s.skip_t == 0, "Start inside the window (start < t < start + length) is taken")
	var k := 0
	while s.finished == StaffRoll.END_NONE and k < 200:
		s.step(f, st, true)
		k += 1
		check(not s.skipped, "Start is taken once")
	check(k == 61 and s.finished == StaffRoll.END_SKIP, "the end 61 frames after Start's frame: %d" % k)
	var late := _roll_of([[0xa, 10], [0xd, 1], [0xe, 2], [1, "A"], [6]])
	for i in 660:
		late.step(f, st, false)
	late.step(f, st, true)                                 # t = 661 >= start + length (660): no more
	check(not late.skip_flag and not late.skipped, "Start in the tail is ignored")
	_run(late, 300)
	check(late.finished == StaffRoll.END_ROLL and late.t == 781.0, "the tail runs out at t = 781: %s" % late.t)
	var dead := late.t
	late.step(f, st, false)
	check(late.t == dead and late.items.is_empty() and late.runs.is_empty(), "after the end the roll draws and counts nothing")


## Kind 0x10: the logo sprite follows its line and hides off the screen.
func _logo() -> void:
	var r := _roll_of([[0xa, 10], [0xd, 0], [0x10, 0], [6]])
	var f := font()
	_run(r, 1, f)
	var lg: StaffRoll.Sprite = r.sprites[0]
	check(lg.logo == 0 and lg.target == Vector3(320.0, 478.0, 1.0) and lg.mode == 0 and lg.vis and lg.pos == lg.target, "t = 1: the logo at (320, 478), shown")
	var items := r.items.filter(func(i: Dictionary) -> bool: return i.kind == StaffRoll.ITEM_LOGO)
	check(items.size() == 1 and items[0].at == Vector2(320.0, 478.0 + 24.0) and items[0].size == Vector2(352, 48) and items[0].z == 1.0,
			"its rectangle is centred 24 below the line: %s" % [items])
	var boxes := r.items.filter(func(i: Dictionary) -> bool: return i.kind == StaffRoll.ITEM_BOX)
	check(boxes.size() == 1 and boxes[0].size == Vector2(364, 60) and boxes[0].radius == 16.0 and boxes[0].z == StaffRoll.LOGO_BOX_Z, "and its box (w + 12, h + 12, radius 16, depth 1.2)")
	check(r.items[0].kind == StaffRoll.ITEM_BOX and r.items[1].kind == StaffRoll.ITEM_LOGO, "the box is behind the logo")
	var a := _roll_of([[0xa, 10], [0xd, 30], [0x10, 0], [6]])
	_run(a, 1, f)
	check(a.sprites[0].mode == 1 and not a.sprites[0].vis, "t = 1 < start: the line is at 480: the logo stays hidden")
	check(a.items.filter(func(i: Dictionary) -> bool: return i.kind == StaffRoll.ITEM_LOGO).is_empty(), "... and is not drawn")


## The shipped script from the glb (null: no file).
func _shipped() -> Array:
	if not ResourceLoader.exists(StaffRoll.ASSETS):
		print("skip: no %s (make import)" % StaffRoll.ASSETS)
		return []
	return StaffRoll.shipped_script()


## StaffView's textures: the twelve pictures of a2/0305 .. 0316 and the logos of the table's sizes
## (a size of 0 is never shown).
func _view_assets() -> void:
	check(StaffView.available(), "the view's textures are there")
	for i in StaffRoll.PICTURES:
		var tex := StaffView.picture(StaffRoll.FIRST_SLOT + i)
		check(tex != null and tex.get_size() == StaffRoll.PICTURE_SIZE, "picture %d is a 640 x 448 texture" % i)
	for i in StaffRoll.LOGO_SIZES.size():
		var sz: Vector2 = StaffRoll.LOGO_SIZES[i]
		var tex := StaffView.logo(i)
		if sz != Vector2.ZERO:                       # sprite 5 of a2/0304 (240 x 72) has no size in the table: the game never shows it
			check(tex != null and tex.get_size() == sz, "logo %d: its texture is of the table's size %s" % [i, sz])


func _shipped_layout(script: Array) -> void:
	var r := StaffRoll.new(script)
	check(script.size() == 449, "the script has 449 records: %d" % script.size())
	check(r.start == 60.0 and r.length == 5340.0 and r.tail == 300.0, "start 60, length 5340 (89 s), tail 300 frames")
	check(r.gap == 47.0 and r.rest == 59.0, "gap 47 and rest 59 (the capture's): %s %s" % [r.gap, r.rest])
	check(r.due == 660.0 and r.step_frames() == 364.6153564453125, "the first picture at 660, the step 364.6153564453125")


## The schedule's requests and fades over the whole roll: the frames the capture saw.
func _shipped_schedule(script: Array) -> void:
	var r := StaffRoll.new(script)
	var f := SysFont.new()
	var st := SysFont.State.new()
	var requests := []
	var fades := []
	var prev_req := [-1, -1]
	var prev_state := [0, 0]
	while r.finished == StaffRoll.END_NONE:
		r.roll(f, st, false)
		if r.finished != StaffRoll.END_NONE:
			break
		for k in 2:
			var s: StaffRoll.Slide = r.slides[k]
			if s.request >= 0 and s.request != prev_req[k]:
				requests.append([int(r.t), s.request])
			prev_req[k] = s.request
			if s.state == 5 and prev_state[k] != 5:
				fades.append(int(r.t))
			prev_state[k] = s.state
		r.slide_tasks()
		r.sprite_tasks()
		for k in 2:
			prev_state[k] = r.slides[k].state
	check(r.t == 5701.0, "the roll ends at t = 5701: %s" % r.t)
	check(requests.size() == 12, "twelve pictures are asked for: %d" % requests.size())
	for i in mini(requests.size(), 12):
		check(requests[i][0] == REQUESTS[i] and requests[i][1] == 305 + i, "picture %d: t = %d, slot %d (game: %d, %d)" % [i, requests[i][0], requests[i][1], REQUESTS[i], 305 + i])
	check(fades == FADES, "the fades out begin at %s (game: %s)" % [fades, FADES])
	check(r.next == 13 and r.gone == 12 or r.next == 14, "the schedule ran its 13 steps: next %d gone %d" % [r.next, r.gone])


func _shipped_lines(script: Array) -> void:
	var f := font()
	var r := StaffRoll.new(script)
	var st := SysFont.State.new()
	var maxbox := 0
	var logos := 0
	var pics := 0
	while r.finished == StaffRoll.END_NONE:
		r.step(f, st, false)
		for i in r.items:
			if i.kind == StaffRoll.ITEM_LOGO:
				logos += 1
			elif i.kind == StaffRoll.ITEM_PICTURE:
				pics += 1
		maxbox = maxi(maxbox, r.items.filter(func(i: Dictionary) -> bool: return i.kind == StaffRoll.ITEM_BOX).size())
	check(logos == 454, "the namco logo is up from t = 5247 to the end (5701): %d frames" % logos)
	check(pics > 4000, "a picture is up for most of the roll: %d" % pics)
	check(maxbox >= 10 and maxbox <= 30, "a screenful of boxes: %d" % maxbox)


## The game's polled records against the port.  A poll reads the object while the EE runs, so it can fall between the roll's update,
## the slide tasks' and the sprites' (the order of the frame) or even inside the roll's update (its clock new, its schedule old): each
## group of a record (the schedule, the slide tasks, each picture's sprite, the logo) must equal the port's after one of the three
## updates of the frames t - 1 .. t + 1 of its clock, and the clocks of the schedule's steps (`next`, `gone`) must be exact.
func _capture(path: String, script: Array) -> void:
	var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	if d.is_empty():
		check(false, "no capture at %s" % path)
		return
	var r := StaffRoll.new(script)
	r.load_delay = {316: 7}                                # the capture's last read took 7 frames, the others 5
	var f := SysFont.new()
	var st := SysFont.State.new()
	var snaps := {}                                        # the clock -> the snapshots after the roll, the slide tasks, the sprites
	var steps := {next = {}, gone = {}}                    # the clock a value of `next` / `gone` first holds
	snaps[0] = [_snapshot(r)]
	steps.next[0] = 0
	steps.gone[0] = 0
	while r.finished == StaffRoll.END_NONE:
		r.roll(f, st, false)
		if r.finished != StaffRoll.END_NONE:
			break
		var key := int(r.t)
		var list := [_snapshot(r)]
		r.slide_tasks()
		list.append(_snapshot(r))
		r.sprite_tasks()
		list.append(_snapshot(r))
		snaps[key] = list
		if not steps.next.has(r.next):
			steps.next[r.next] = key
		if not steps.gone.has(r.gone):
			steps.gone[r.gone] = key
	var seen := 0
	var bad := 0
	var first := ""
	var game_steps := {next = {}, gone = {}}
	var kinds := {}
	for rec in d.records:
		var o: Dictionary = rec.obj
		if o.state != 1 or not rec.clean or o.t == 0.0 and o.next == 0 and o.due == 0.0:
			continue
		var key := int(o.t)
		if not snaps.has(key):
			continue
		for k in ["next", "gone"]:
			if not game_steps[k].has(int(o[k])):
				game_steps[k][int(o[k])] = key
		var window := []
		for k in range(key - 1, key + 2):
			window.append_array(snaps.get(k, []))
		var got := _record(rec)
		seen += 1
		for g in _groups():
			var diff := _group_diff(g, window, got)
			if diff != "":
				bad += 1
				kinds[diff] = kinds.get(diff, 0) + 1
				if OS.get_environment("SC3_STAFF_VERBOSE") != "":
					var b := "%s @%d" % [diff, int(o.t) / 250 * 250]
					kinds[b] = kinds.get(b, 0) + 1
				if first == "":
					first = "t=%s group %s: game %s; port %s" % [key, diff, got, snaps[key][2]]
	if bad > 0:
		print("differing fields: ", kinds)
	check(seen > 18000, "the capture's records are checked: %d" % seen)
	check(bad == 0, "%d groups of %d records differ from the port's frames around their clock; the first %s" % [bad, seen, first])
	for k in ["next", "gone"]:
		var ok: bool = game_steps[k].size() == steps[k].size()
		for v in game_steps[k]:
			ok = ok and steps[k].get(v, -1) == game_steps[k][v]
		check(ok, "`%s` takes each value at the game's clock: game %s, port %s" % [k, game_steps[k], steps[k]])
	print("staff capture: %d records, %d group differences" % [seen, bad])


## A group of a snapshot as a flat array of its fields (null: no sprite).
func _fields(g: String, c: Dictionary) -> Variant:
	match g:
		"schedule":
			return [c.next, c.gone, c.due, c.skip]
		"slides":
			var out := []
			for s in c.slides:
				out.append_array([s[0], s[1]])
			return out
		"sprite0":
			return c.sprites[0]
		"sprite1":
			return c.sprites[1]
	return c.logo


## "" when every field of the record's group equals the same field of some snapshot of the window (a poll can read a task's fields
## before and after some of its writes: a field is checked on its own), else the group and the fields that differ.
func _group_diff(g: String, window: Array, got: Dictionary) -> String:
	var want: Variant = _fields(g, got)
	var cands := []
	var null_ok := false
	for c in window:
		var v: Variant = _fields(g, c)
		if v == null:
			null_ok = true
		else:
			cands.append(v)
	if want == null:
		return "" if null_ok else "%s[null]" % g
	if cands.is_empty():
		return "%s[no sprite]" % g
	var bad := []
	for i in (want as Array).size():
		var hit := false
		for v in cands:
			# a sprite's count is read between a command (mode, count 0) and the count's increment one update later
			if is_equal_approx(float(v[i]), float(want[i])) or g.begins_with("sprite") and i == 2 and float(v[i]) - 1.0 == float(want[i]):
				hit = true
				break
		if not hit:
			bad.append(i)
	return "" if bad.is_empty() else "%s%s" % [g, bad]


func _groups() -> Array:
	return ["schedule", "slides", "sprite0", "sprite1", "logo"]


## The comparable state of the roll: the schedule, the slide tasks, their sprites and the logo.
func _snapshot(r: StaffRoll) -> Dictionary:
	var out := {t = r.t, next = r.next, gone = r.gone, due = r.due, skip = int(r.skip_flag), slides = [], sprites = []}
	for s in r.slides:
		out.slides.append([s.state, s.request, s.wait])
		out.sprites.append(null if s.sprite == null else _sprite_fields(s.sprite))
	out.logo = _sprite_fields(r.sprites[0]) if r.sprites.size() > 0 and r.sprites[0].logo == 0 else null
	return out


static func _sprite_fields(s: StaffRoll.Sprite) -> Array:
	return [s.alpha, s.mode, s.count, s.limit, int(s.vis), s.pos.x, s.pos.y, s.pos.z, s.target.x, s.target.y, s.target.z]


func _record(rec: Dictionary) -> Dictionary:
	var o: Dictionary = rec.obj
	var out := {t = o.t, next = o.next, gone = o.gone, due = o.due, skip = o.start_flag, slides = [], sprites = []}
	for s in rec.slides:
		out.slides.append([s.state, s.slot, s.wait])
	for s in rec.sprites:
		out.sprites.append(null if s == null else [s.alpha, s.mode, s.count, s.limit, s.vis, s.x, s.y, s.z, s.tx, s.ty, s.tz])
	var lg = rec.logo
	out.logo = null if lg == null else [lg.alpha, lg.mode, lg.count, lg.limit, lg.vis, lg.x, lg.y, lg.z, lg.tx, lg.ty, lg.tz]
	return out


## The arcade (game/arcade.gd _staff_frame) makes the roll's view while scene 0x2f runs, over the pictures and under the texts, and
## drops it with the scene; its placeholder text stays only without the glb.
func _arcade() -> void:
	var arc: Node = (load("res://game/arcade.gd") as GDScript).new()
	root.add_child(arc)
	arc.start()
	var f: GameFlow = arc.flow
	f.scene = GameFlow.STAFF
	arc._staff_frame()
	check(arc._staff == null, "no view without the roll's object")
	f.staff = StaffRoll.new(_shipped() if ResourceLoader.exists(StaffRoll.ASSETS) else [])
	arc._staff_frame()
	var view: StaffView = arc._staff
	check(view != null and view.get_index() == arc._art.get_index() + 1 and view.get_index() < arc._text.get_index(),
			"the scene makes the view over the pictures and under the letters")
	arc._staff_frame()
	check(arc._staff == view, "the view stays through the scene")
	f.scene = GameFlow.NAMCO
	arc._staff_frame()
	check(arc._staff == null, "the view is dropped with the scene")
	root.remove_child(arc)
	arc.free()
