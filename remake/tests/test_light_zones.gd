extends SceneTree
## Tests of remake/engine/light_zones.gd (FUN_001bddf0 / FUN_001f0648, docs/formats/stage-geometry.md 6 "Light zones").
##
##   godot --headless --path remake --script res://tests/test_light_zones.gd
##
## Always: the ramps into and out of a dark and a bright zone, the rows of the stages 19 and 24, the falls' levels against the
## game's save states, and a bout's world step running them for the fighters with a model.
## With SC3_ZONE_CAPTURE=<a tools/motion_capture.py --world capture on 0414, unpacked: `dark_zone`> each step of both sides' words
## against the game, bit for bit.

const F := MotionVM.P1

var failures := 0


func _init() -> void:
	_ramps()
	_falls()
	_start()
	_world()
	var path := OS.get_environment("SC3_ZONE_CAPTURE")
	if path != "":
		_capture(path)
	else:
		print("capture test skipped (set SC3_ZONE_CAPTURE)")
	BoutHarness.dispose_all()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


func _mem(level := 1.0) -> EeMem:
	var m := EeMem.new()
	m.alloc(MotionVM.g(LightZones.MGR), LightZones.SIZE)
	m.wf(MotionVM.g(LightZones.MGR) + LightZones.LEVEL, level)
	return m


## `n` steps of side 0 on the ground of `zone`; -> the levels.
func _run(m: EeMem, zone: int, n: int, stage := 0) -> Array:
	var at := MotionVM.g(LightZones.MGR)
	m.w32(at + LightZones.ZONE, zone)
	var out := []
	for i in n:
		LightZones.step(m, 0, stage)
		out.append(m.f32(at + LightZones.LEVEL))
	return out


func _ramps() -> void:
	var m := _mem()
	check(_run(m, 0, 5) == [1.0, 1.0, 1.0, 1.0, 1.0], "common ground leaves the level alone")
	var into := _run(m, LightZones.DARK, 400)
	check(absf(into[0] - 0.95) < 1e-6 and absf(into[1] - 0.905) < 1e-6, "a tenth of the way to 0.5 a frame (%s, %s)" % [into[0], into[1]])
	var low: float = into.min()
	check(low >= 0.5 and low < 0.51 and into.find(low) == 37, "the dark's extreme, then the way back (%s at %d)" % [low, into.find(low)])
	check(into[399] > 0.885 and into[399] <= 0.9, "the dark's rest 0.9 (%s)" % into[399])
	var out := _run(m, 0, 700)
	var high: float = out.max()
	check(high > 1.189 and high < 1.2 and out.find(high) < 40, "out of the dark the level overshoots to 1.2 (%s)" % high)
	check(out[699] >= 1.0 and out[699] < 1.001, "and comes back to 1 (%s)" % out[699])
	var bright := _run(m, LightZones.BRIGHT, 500)
	check(bright.max() > 1.739 and absf(bright[499] - 1.25) < 0.01, "a bright zone: 1.75, then 1.25 (%s, %s)" % [bright.max(), bright[499]])
	var back := _run(m, 0, 700)
	check(back.min() < 0.811 and back.min() >= 0.8 and back[699] > 0.999, "out of the bright: under 0.81, then 1 (%s)" % back.min())
	check(_run(_mem(), LightZones.DARK, 200, 24).min() >= 0.9, "stage 24's dark is 0.9")
	check(_run(_mem(), LightZones.DARK, 200, 19).min() < 0.861, "stage 19's dark is 0.85")


## The save states' evaluators: states_stages/s0564_900 (stage 33, both at -39 m: 0.5), states_commands/c_dome_2 (stage 2 at
## -10.16 m: 0) and the states of 0074 and 0428 with a body 0.57 m and 0.35 m under the floor's height (1).
func _falls() -> void:
	check(LightZones.fall(-39.28, 33, 2) == 0.5, "0564's fall keeps half the level")
	check(LightZones.fall(-10.16, 2, 3) == 0.0, "stage 2's fall takes the whole level")
	check(LightZones.fall(-0.57, 2, 0) < 0.0 and LightZones.fall(-0.35, 25, 0) < 0.0, "a lying fighter is no fall")
	check(absf(LightZones.fall(-6.0, 2, 0) - 0.5) < 1e-6, "half way down")
	check(absf(LightZones.fall(-20.0, 9, 0) - 0.05) < 1e-6 and LightZones.fall(-1.5, 9, 0) > 0.9, "the near row")
	check(absf(LightZones.fall(-0.6, 16, 1) - 0.5) < 1e-6 and LightZones.fall(-0.6, 16, 0) < 0.0, "0x110: the shallow row on that layout alone")


## Regression: the viewer's bare bout, which runs no stage set-up, drew its fighters black at the level 0.
func _start() -> void:
	var m := EeMem.new()
	StagePush.map_globals(m)
	for s in 2:
		check(m.f32(MotionVM.g(LightZones.MGR) + LightZones.LEVEL + 4 * s) == 1.0, "side %d's level before a stage set-up" % s)


## Regression: a bout's world step moved no level.  Both fighters stand on ground of the dark nibble; a side without a model keeps
## its level.
func _world() -> void:
	var m := EeMem.new()
	m.alloc(MotionVM.P1, MotionVM.FIGHTER_SIZE)
	m.alloc(MotionVM.P2, MotionVM.FIGHTER_SIZE)
	m.alloc(MotionVM.g(0x419c80), 0x41b000 - 0x419c80)
	m.alloc(MotionVM.g(LightZones.MGR), LightZones.SIZE)
	var at := MotionVM.g(LightZones.MGR)
	m.w8(MotionVM.P2 + 0x22c0, 1)
	m.w32(MotionVM.P1 + BattleLoad.F_LOADED, 1)
	for s in 2:
		m.wf(at + LightZones.LEVEL + 4 * s, 1.0)
		m.w32(at + LightZones.ZONE + 4 * s, LightZones.DARK)
	m.w32(MotionVM.g(RoundFlow.G_STAGE), 24)
	var world := WorldStep.new(MotionVM.new(m))
	world.light_zones(MotionVM.P1, MotionVM.P2)
	check(absf(m.f32(at + LightZones.LEVEL) - 0.99) < 1e-6 and m.f32(at + LightZones.LEVEL + 4) == 1.0,
			"the zones step for the side with a model (%s, %s)" % [m.f32(at + LightZones.LEVEL), m.f32(at + LightZones.LEVEL + 4)])
	m.wf(MotionVM.P1 + 0x4454, -10.5)
	check(LightZones.level(m, 0, m.f32(MotionVM.P1 + 0x4454)) == 0.5, "a fall's level goes over the zone's")
	check(LightZones.level(m, 1, 0.9) == 1.0, "and leaves the other side's")


func _capture(path: String) -> void:
	var cap: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not cap is Dictionary:
		check(false, "no capture at %s" % path)
		return
	var frames: Array = cap.frames
	var words := [LightZones.LEVEL, LightZones.ARRIVED, LightZones.LAST, LightZones.BEFORE]
	var n := {steps = 0, moved = 0, dark = 0, off = 0}
	var was: EeMem = null
	for i in frames.size():
		var now := BoutHarness.frame_mem(cap, frames[i])
		var next: bool = i > 0 and int(frames[i].counter) == int(frames[i - 1].counter) + 1 and int(frames[i].set) == int(frames[i - 1].set)
		var vm := MotionVM.new(now)
		if next and vm.gs16(RoundFlow.G_WORLD) != 0 and vm.gs32(RoundFlow.G_PHASE_TIME) > 1:
			for s in 2:
				var at := MotionVM.g(LightZones.MGR) + 4 * s
				was.w32(at + LightZones.ZONE, now.s32(at + LightZones.ZONE))       # this step's ground pass set it before
				LightZones.step(was, s, vm.gs32(RoundFlow.G_STAGE))
				n.steps += 1
				n.moved += int(now.f32(at + LightZones.LEVEL) != 1.0)
				n.dark += int(now.s32(at + LightZones.ZONE) == LightZones.DARK)
				for o in words:
					if was.u32(at + o) != now.u32(at + o):
						n.off += 1
						if n.off <= 5:
							print("frame %d side %d +0x%x: port %s, game %s" % [i, s, o, was.f32(at + o) if o == LightZones.LEVEL else was.s32(at + o),
									now.f32(at + o) if o == LightZones.LEVEL else now.s32(at + o)])
		was = now
	print("%s: %s" % [path.get_file(), n])
	check(n.steps > 100 and n.dark > 100 and n.moved > 100 and n.off == 0, "every step's level equals the game's (%s)" % n)
