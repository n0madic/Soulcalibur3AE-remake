extends SceneTree
## Tests of the game's own arithmetic in the fighters' root motion: the EE's rounding (StageAnim.chop, its missing denormals), the
## VU trigonometry's turn about y (VuTrig.turn_y, euler_rows) and the root slot's stored keys (engine/root_keys.gd, FUN_001c39c8;
## docs/formats/animation.md 2.2 "The root in the game's arithmetic").  The expected words were computed apart from the port, on
## exact fractions cut to float32 toward zero; the captures check the same functions on the game (test_motion_vm.gd, EXACT_WORDS).
##
##   godot --headless --path remake --script res://tests/test_ee_exact.gd

const TURN := 0.3
const YAWS: Array[int] = [29491, -30146, -12001]     # x 2^-16 turns: the first two lie half a turn apart by the short way

var failures := 0


func _init() -> void:
	_rounding()
	_turns()
	_yaws()
	_positions()
	_clip()
	print("OK" if failures == 0 else "%d failures" % failures)
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


func _word(v: float) -> int:
	return PackedFloat32Array([v]).to_byte_array().decode_u32(0)


func _is(v: float, want: int, what: String) -> void:
	check(_word(v) == want, "%s: %08x, expected %08x" % [what, _word(v), want])


## Regression: a halved speed stayed a denormal where the EE has a signed zero (a capture's +0x4470, stats_pads1.json).
func _rounding() -> void:
	_is(StageAnim.chop(VuTrig.word(0x80a1580b) * 0.5), 0x80000000, "a result below 2^-126 is a zero with its sign")
	_is(StageAnim.chop(VuTrig.word(0x00a1580b) * 0.5), 0x00000000, "... a positive one")
	_is(StageAnim.chop(VuTrig.word(0x01215000) * 0.5), 0x00a15000, "2^-126 and above stay")
	_is(StageAnim.chop(0.1), 0x3dcccccc, "toward zero")
	_is(StageAnim.chop(-0.1), 0xbdcccccc, "toward zero, negative")


## Regression: a turn by 0 was taken as the identity; the programs' cosine of 0 is one step above 1.
func _turns() -> void:
	var sc := VuTrig.sincos(0.0)
	_is(sc.x, 0x00000000, "sine of 0")
	_is(sc.y, 0x3f800001, "cosine of 0")
	sc = VuTrig.sincos(StageAnim.chop(TURN))
	_is(sc.x, 0x3f737873, "sine of 0.3 turns")
	_is(sc.y, 0xbe9e376f, "cosine of 0.3 turns")
	var rows := VuTrig.euler_rows(Vector3.ZERO)
	check(VuTrig.rows_mul(rows, Vector3(0.12, -0.5, 3.0)).distance_to(Vector3(0.12, -0.5, 3.0)) < 1e-6, "the angles 0 leave a vector")
	rows = VuTrig.euler_rows(Vector3(0.0, 0.25, 0.0))
	var v := VuTrig.rows_mul(rows, Vector3(0.0, 0.0, 1.0))
	check(v.distance_to(Vector3(1.0, 0.0, 0.0)) < 1e-6, "a quarter turn about y takes z to x: %s" % v)
	check(VuTrig.turn_y(0.25, Vector3(0.0, 0.0, 1.0)).distance_to(v) < 1e-6, "turn_y turns the same way")


## The two keys around the time, moved by a turn where they lie more than half a turn apart; clips stored every 2nd / 4th frame.
func _yaws() -> void:
	var turns := PackedFloat32Array()
	for s in YAWS:
		turns.append(s / 65536.0)
	var pos := PackedVector3Array([Vector3.ZERO, Vector3.ZERO, Vector3.ZERO])
	var base := StageAnim.chop(TURN)
	for c in [[1, 1.0 / 3.0, 0xbe614778], [2, 1.0, 0xbe51eace], [2, 0.7, 0xbe5fbe34], [4, 6.0, 0xbcb09670],
			[4, 100.0, 0x3def5e64]]:
		var k := RootKeys.made(pos, turns, false, c[0])
		_is(k.yaw_at(StageAnim.chop(c[1]), base), c[2], "yaw at frame %s of a clip stored every %d" % [c[1], c[0]])
	_is(RootKeys.wrap_round(0.5), 0x3f000000, "half a turn stays")
	_is(RootKeys.wrap_round(-0.5), 0x3f000000, "minus half a turn is half a turn")
	_is(RootKeys.wrap_round(1.25), 0x3e800000, "a whole turn is taken off")


func _positions() -> void:
	var a := Vector3(120, -37, 801)
	var b := Vector3(131, -40, 777)
	for c in [[false, 0.0, 0.0, [0x3df5c291, 0xbd178d51, 0x3f4d0e58]], [false, 0.25, TURN, [0x3f37d933, 0xbd1a9fbc, 0xbeb98ddc]],
			[true, 0.5, -0.2, [0xbd362b88, 0xbb1db22a, 0x3cb9f1aa]]]:
		var k := RootKeys.made([a, b], [0.0, 0.0], c[0])
		var p := k.pos_at(c[1], StageAnim.chop(c[2]))
		for i in 3:
			_is(p[i], c[3][i], "root %s at %s, turned by %s, axis %d" % ["fine" if c[0] else "coarse", c[1], c[2], i])


## The shorts come back from an imported clip (its keys resampled to every frame, in metres and quaternions).
func _clip() -> void:
	for fine: bool in [false, true]:
		var unit := RootKeys.FINE * (1 if fine else RootKeys.COARSE)
		var stored := [Vector3(120, -37, 801), Vector3(131, -40, 777), Vector3(-9, 3, 12)]
		var a := Animation.new()
		var tp := a.add_track(Animation.TYPE_POSITION_3D)
		var tr := a.add_track(Animation.TYPE_ROTATION_3D)
		for t in [tp, tr]:
			a.track_set_path(t, "fighter/root_motion")
		a.length = 1.0
		for i in 5:
			var from: Vector3 = stored[i / 2]
			var to: Vector3 = stored[mini(i / 2 + 1, 2)]
			a.position_track_insert_key(tp, i / 60.0, from.lerp(to, 0.5 * (i % 2)) * unit)
			a.rotation_track_insert_key(tr, i / 60.0, Quaternion(Vector3.UP, YAWS[i / 2] / 65536.0 * TAU))
		var k := RootKeys.of(a, {"step": 2})
		check(k.step == 2 and k.pos == PackedVector3Array(stored), "%s shorts: %s" % ["fine" if fine else "coarse", k.pos])
		for i in 3:
			check(k.yaw[i] == YAWS[i] / 65536.0, "yaw short %d: %s" % [i, k.yaw[i] * 65536.0])
		check(RootKeys.of(a, {"step": 2}) == k, "the keys are kept on the animation")
	var bare := Animation.new()
	check(RootKeys.of(bare, {}) == null, "a clip without the root slot has no keys")
