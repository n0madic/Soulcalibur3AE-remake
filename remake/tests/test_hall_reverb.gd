extends SceneTree
## Tests of remake/engine/hall_reverb.gd (the SPU2's reverb with the Hall preset, docs/05 5.1 "The voices") and of the parts of
## engine/hall_room.gd that need no sound device.  The player's timing: tests/play_hall.gd.
##
##   godot --headless --path remake --script res://tests/test_hall_reverb.gd

const RATE := 24000
const NEAR := 1e-5

var failures := 0


func _init() -> void:
	_first_echoes()
	_sides()
	_decay()
	_blocks()
	_early()
	_other_rate()
	_filters()
	_tops()
	_thin()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


## The network's answer (HallReverb.network, without the half-band filters) to one frame `at` 0 over `seconds`.
static func answer(r: HallReverb, at: Vector2, seconds: float) -> PackedVector2Array:
	var x := PackedVector2Array()
	x.resize(int(seconds * r.rate))
	x[0] = at
	var out := PackedVector2Array()
	for k in range(0, x.size(), HallReverb.BLOCK):
		out.append_array(r.network(x.slice(k, k + HallReverb.BLOCK)))
	return out


## The first taps, from the registers by hand: the input inverted, 0.75 of it into the filter, the tap's volume, the two all-passes'
## direct ways.
func _first_echoes() -> void:
	var y := answer(HallReverb.new(), Vector2.ONE, 0.1)
	var direct := 0.75 * (0x5c00 / 32768.0)
	var l1 := (0x15ba - 0x14c2) * 4
	var r1 := (0x11bb - 0x10bd) * 4
	check(absf(l1 * 1000.0 / RATE - 41.333) < 0.001 and absf(HallReverb.FIRST_ECHO * RATE - l1) < 1e-6, "the first echo after 41.3 ms")
	var silent := true
	for i in l1:
		silent = silent and y[i] == Vector2.ZERO
	check(silent and y[l1].y == 0.0, "nothing before it")
	check(absf(y[l1].x + 0.75 * 0.625 * direct) < NEAR, "the left one: %f" % y[l1].x)
	check(absf(y[r1].y + 0.75 * 0.625 * direct) < NEAR, "the right one, 1 ms on: %f" % y[r1].y)
	check(absf(y[l1 + 1].x - 0.25 * y[l1].x) < NEAR, "the filter keeps a quarter a frame")
	var l3 := (0x11c0 - 0x0bc4) * 4                       # the cross side's first tap, inverted: 0.75 x 0.5625
	l3 = (HallReverb.PRESET[HallReverb.L_DIFF] - HallReverb.PRESET[HallReverb.L_COMB3]) * 4
	check(absf(y[l3].x - y[l3 - 1].x * 0.25 - 0.75 * 0.5625 * direct) < 1e-3, "the cross side's tap turns the sign: %f" % y[l3].x)


## A sound on the left reaches the right through the cross side's feedback alone, 170 ms and a tap later.
func _sides() -> void:
	var y := answer(HallReverb.new(), Vector2(1, 0), 0.5)
	var first := 0
	while first < y.size() and y[first].y == 0.0:
		first += 1
	var want := (HallReverb.PRESET[HallReverb.L_DIFF] - HallReverb.PRESET[HallReverb.DL_DIFF]
			+ HallReverb.PRESET[HallReverb.R_DIFF] - HallReverb.PRESET[HallReverb.R_COMB3]) * 4
	check(first == want, "the right channel from frame %d, not %d" % [want, first])


## The energy left falls by 30 dB in 1.11 s and by 60 in 2.0 (the network computed apart from this port).
func _decay() -> void:
	var y := answer(HallReverb.new(), Vector2.ONE, 3.0)
	var left := PackedFloat64Array()
	left.resize(y.size() + 1)
	for i in range(y.size() - 1, -1, -1):
		left[i] = left[i + 1] + y[i].length_squared()
	for c: Array in [[-30.0, 1.110], [-60.0, 1.999]]:
		var i := 0
		while 10.0 * log(left[i] / left[0]) / log(10.0) > c[0]:
			i += 1
		check(absf(float(i) / RATE - c[1]) < 0.02, "%d dB after %.3f s, not %.3f" % [c[0], float(i) / RATE, c[1]])
	check(left[int(HallReverb.TAIL * RATE)] < 1.01e-6 * left[0], "the tail is over after TAIL")


## Blocks of any size give the same frames, and `clear` forgets.
func _blocks() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var x := PackedVector2Array()
	for i in 18000:
		x.append(Vector2(rng.randf_range(-1, 1), rng.randf_range(-1, 1)))
	var one := HallReverb.new()
	var whole := one.process(x)
	var parts := PackedVector2Array()
	var other := HallReverb.new()
	var at := 0
	while at < x.size():
		var n := 2 * rng.randi_range(1, 1300)
		parts.append_array(other.process(x.slice(at, at + n)))
		at += n
	var most := 0.0
	for i in whole.size():
		most = maxf(most, (whole[i] - parts[i]).length())
	check(whole.size() == parts.size() and most < 1e-6, "the blocks' sizes do not matter (%f millionths)" % (most * 1e6))
	one.clear()
	check(whole.size() == x.size() and one.process(x) == whole, "cleared it starts afresh")


## A lead moves the whole answer forward, no further than the first echo.
func _early() -> void:
	var lead := 0.040
	var y := answer(HallReverb.new(), Vector2.ONE, 0.6)
	var z := answer(HallReverb.new(2 * RATE, lead), Vector2.ONE, 0.6)
	var d := int(lead * RATE)
	check(z.slice(0, z.size() - d) == y.slice(d), "the same frames, %d early" % d)
	check(answer(HallReverb.new(2 * RATE, 1.0), Vector2.ONE, 0.01)[0].x != 0.0, "the first echo at once at most")


## At another rate the echoes keep their times.
func _other_rate() -> void:
	var y := answer(HallReverb.new(44100.0), Vector2.ONE, 0.1)
	var first := 0
	while y[first].x == 0.0:
		first += 1
	check(absf(first / 22050.0 - HallReverb.FIRST_ECHO) < 0.5 / 22050.0 + 1e-9, "at 22050 Hz the first echo after %.4f s" % (first / 22050.0))


## The half-band filters: a sine well below the network's 12 kHz passes both whole, LATE frames late, one above them not at all; the
## taps are the ones of the documentation, whose sum is one.
func _filters() -> void:
	var sum := 0x4000
	for t in HallReverb.HALF_BAND:
		sum += 2 * t
	check(HallReverb.HALF_BAND.size() == 10 and sum == 0x7ffe, "the taps' sum %x" % sum)
	for c: Array in [[1000.0, 1.0], [6000.0, 1.0], [17000.0, 0.0], [20000.0, 0.0]]:
		var r := HallReverb.new()
		var x := PackedVector2Array()
		for i in 2000:
			var a := 0.5 * sin(TAU * c[0] * i / (2.0 * RATE))
			x.append(Vector2(a, -a))
		var y := r._double(r._halve(x))
		var off := 0.0
		for i in range(200, 2000):
			off = maxf(off, (y[i] - x[i - HallReverb.LATE] * c[1]).length())
		check(off < 0.004, "%d Hz: %.4f off" % [c[0], off])


## Every stored value is held to 16 bits [C state: 32767 stands in the lines of a state].
func _tops() -> void:
	var r := HallReverb.new()
	var x := PackedVector2Array()
	for i in 4 * RATE:
		x.append(Vector2.ONE * (4.0 if (i / 2000) % 2 else -4.0))
	var y := r.process(x)
	var most := 0.0
	for v in y:
		most = maxf(most, maxf(absf(v.x), absf(v.y)))
	var held := true
	for line: PackedFloat32Array in [r._sl, r._sr, r._dl, r._dr, r._a1l, r._a1r, r._a2l, r._a2r]:
		for v in line:
			held = held and absf(v) <= 1.0
	check(held and most <= 1.0 and most > 0.5, "the lines and the output within the top (%.3f)" % most)


func _thin() -> void:
	var x := PackedVector2Array([Vector2(1, 0), Vector2(0, 1), Vector2(3, 3), Vector2(1, 5), Vector2(2, 2), Vector2(4, 4)])
	check(HallRoom.thin(x, 1) == x and HallRoom.thin(x, 2) == PackedVector2Array([Vector2(0.5, 0.5), Vector2(2, 4), Vector2(3, 3)])
			and HallRoom.thin(x, 3)[1].is_equal_approx(Vector2(7, 11) / 3.0), "frames taken together")
	check(HallRoom.LEAD <= HallReverb.FIRST_ECHO, "the player holds the echoes back no longer than the first one takes")
