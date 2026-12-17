extends SceneTree
## Tests of remake/engine/stage_sound.gd (the stage's loop voices FUN_0027c690 / FUN_00279958, the sound slots and the type-68
## objects FUN_0015ed60 / FUN_0015f238; docs/formats/stage-geometry.md 3.3 "Stage sounds").
##
##   godot --headless --path remake --script res://tests/test_stage_sound.gd
##
## The loop table: stage 18 (0324) keys on 0xbe / 0xc0 / 0xca / 0xcc in list order; mode 0 = A x the bus 11's word (0.9 without
## buses, the word's ramp from 0 with them: FUN_0027c690, SoundBus.loops_start), mode 1 = B (DAT_00464ae4 = 0), mode 2 = B + A /
## distance to the look-at point, at most 1; the bus 11 rises over 120 frames.  The objects: mode 0
## plays every x s from its first timer (restart at 0 with position x != 0), mode 1 on a reversal of the matrix's rotation,
## mode 3 takes the point nearest the eye, mode 4 travels from point 0 to point 1 over x s through 0.4 / 0.5 / 0.6 at the ramp
## ends and the middle; the meteor puts slot 3 at its flight x 0.018 and slot 2 on segments in the box of FUN_0016b710.

var failures := 0


func _init() -> void:
	_loops()
	_timer()
	_swing()
	_nearest_and_travel()
	_meteor()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


static func _rec(mode: int, k: int, pts: Array, x := 0.0) -> Dictionary:
	var m := [1.0, 0, 0, 0, 0, 1.0, 0, 0, 0, 0, 1.0, 0, x, 0, 0, 1.0]
	return {type = 68, a = float(mode), b = float(k), matrix = m, points = pts, textures = []}


func _loops() -> void:
	var ss := StageSound.new(18)
	var keyed := ss.start().map(func(v): return v.index)
	check(keyed == [0xbe, 0xc0, 0xca, 0xcc], "stage 18 keys on its four voices (%s)" % [keyed])
	var eye := Vector3(0, 1, 5)
	var tgt := Vector3(0, 1, 0)
	check(is_equal_approx(ss.mix(0, eye, tgt).volume, 0.9), "mode 0: A x 0.9")
	check(ss.mix(1, eye, tgt).volume == 0.0, "mode 1: B (0 here)")
	ss.slots[2] = Vector3(0, 1, -20)
	check(is_equal_approx(ss.mix(2, eye, tgt).volume, 0.5) and ss.mix(2, eye, tgt).pan == 0, "mode 2: 10 / 20 m ahead, pan 0")
	ss.slots[3] = Vector3(0, 1, -2)
	check(ss.mix(3, eye, tgt).volume == 1.0, "mode 2: at most 1")
	var moved := ss.mix(2, eye, tgt, Transform3D(Basis.IDENTITY, Vector3(0, 0, 30)))
	check(is_equal_approx(moved.volume, 1.0) and moved.pan == -128, "the slot follows the instance motion (behind the eye now)")
	ss.buses = SoundBus.new()
	ss.start()                                      # with buses: the bus 11's ramp from 0 (its word too)
	check(ss.buses.gain(SoundBus.LOOPS) == 0.0, "the loops start silent: the bus 11 at 0 (its word until the first step)")
	for i in 60:
		ss.buses.tasks()
		ss.buses.frame()
	check(is_equal_approx(ss.buses.words[SoundBus.LOOPS], 0.45), "the word rises over 120 frames (%f)" % ss.buses.words[SoundBus.LOOPS])
	check(is_equal_approx(ss.mix(0, eye, tgt).volume, 0.45), "mode 0 reads the word: A x 0.45")
	for i in 61:
		ss.buses.tasks()
		ss.buses.frame()
	check(ss.buses.ramps.is_empty() and ss.buses.words[SoundBus.LOOPS] == EeMem.f(SoundBus.WORDS[SoundBus.LOOPS]), "the ramp ends on the word 0.9")
	check(StageSound.new(42).start().is_empty() and StageSound.new(42).slots.size() == StageSound.SLOTS, "no row: no voices, 8 slots")


func _timer() -> void:
	# 0270's records: 40 s, first timers 0 / 10 s; the first restarts at 0 (position x = 1), sound 0xca (b = 0)
	var p0 := [0.0, 0.0, 0.0, 1.0, 40.0 / 360.0, 0.0, 0.0, 0.0]
	var p1 := [5.0, 0.0, 0.0, 1.0, 40.0 / 360.0, 10.0 / 360.0, 0.0, 0.0]
	var ss := StageSound.new(15, [_rec(0, 0, [p0], 1.0), _rec(0, 1, [p1])])
	check(ss.objects.size() == 2 and ss.objects[0].reset and not ss.objects[1].reset, "two timers, the first restarts at 0")
	var dt := 0.5
	var heard := []
	for i in 200:
		ss.step(dt, Vector3.ZERO)
		for e in ss.sounds:
			heard.append([i + 1, e[0], e[1]])
		ss.sounds.clear()
	check(heard.size() == 4 and heard[0] == [60, 0xcc, Vector3(5, 0, 0)] and heard[1] == [80, 0xca, Vector3.ZERO]
			and heard[2] == [140, 0xcc, Vector3(5, 0, 0)] and heard[3] == [160, 0xca, Vector3.ZERO], "every 40 s from the first timer (%s)" % [heard])


func _swing() -> void:
	# a matrix swinging about z: flag 0x10 = z rising after falling (the low turn), sound at the point
	var pt := [1.0, 2.0, 3.0, 1.0, 1.0 / 360.0, 16.0 / 360.0, 0.0, 0.0]
	var ss := StageSound.new(13, [_rec(1, 0, [pt])], [0, 0x100])
	var world := {}
	var turns := []
	for i in 240:
		var a := sin(float(i) / 60.0 * TAU) * 0.3
		world[0x100] = Transform3D(Basis(Vector3(0, 0, 1), a), Vector3.ZERO)
		ss.step(1.0 / 60.0, Vector3.ZERO, world)
		for e in ss.sounds:
			check(e[0] == 0xca and e[1] == Vector3(1, 2, 3), "the swing's sound at its point")
			turns.append(i)
		ss.sounds.clear()
	check(turns.size() == 4 and absi(turns[0] - 46) <= 1 and absi(turns[1] - turns[0] - 60) <= 1, "once a swing at the low turn (%s)" % [turns])


func _nearest_and_travel() -> void:
	var pts := [[0.0, 0.0, -10.0, 1.0, 0, 0, 0, 0], [20.0, 0.0, 0.0, 1.0, 0, 0, 0, 0], [-5.0, 0.0, 3.0, 1.0, 0, 0, 0, 0]]
	var travel := [[0.0, 0.0, 0.0, 1.0, 0, 0, 0, 0], [100.0, 0.0, 0.0, 1.0, 0, 0, 0, 0], [30.0, 10.0, 0.0, 1.0, 0, 0, 0, 0]]
	var ss := StageSound.new(17, [_rec(3, 1, pts), _rec(4, 2, travel)])
	ss.step(1.0 / 59.94, Vector3(-4, 1, 2))
	check(ss.slots[1] == Vector3(-5, 0, 3), "mode 3: slot 1 at the point nearest the eye")
	var o: Dictionary = ss.objects[1]
	var at := func(t: float) -> float:
		o.t = t
		return StageSound.travel(o)
	check(is_equal_approx(at.call(10.0), 0.4) and is_equal_approx(at.call(15.0), 0.5) and is_equal_approx(at.call(20.0), 0.6)
			and is_equal_approx(at.call(30.0), 1.0) and at.call(0.0) == 0.0, "mode 4: 0 / 0.4 / 0.5 / 0.6 / 1 at 0 / 10 / 15 / 20 / 30 s")
	o.t = 15.0
	ss.step(1.0 / 59.94, Vector3.ZERO)
	check(ss.slots[2].is_equal_approx(Vector3(50, 0, 0)), "mode 4: slot 2 halfway at 15 s (%s)" % ss.slots[2])


func _meteor() -> void:
	var ss := StageSound.new(18, [], [], 3)
	for i in 600:
		ss.meteor_slots(Vector3(100, 200, -300), 1.0 / 59.94)
		var s2: Vector3 = ss.slots[2]
		check(s2.x >= -30.0 - 1e-4 and s2.x <= 35.0 + 1e-4 and s2.y >= -15.0 - 1e-4 and s2.y <= 15.0 + 1e-4 and s2.z >= -17.0 - 1e-4
				and s2.z <= -10.0 + 1e-4, "slot 2 inside the segments' box (%s)" % s2)
	check((ss.slots[3] as Vector3).is_equal_approx(Vector3(1.8, 3.6, -5.4)), "slot 3 = the meteor x 0.018")
