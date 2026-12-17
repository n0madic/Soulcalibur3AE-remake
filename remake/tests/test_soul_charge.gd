extends SceneTree
## The Soul Charge (A + B + K; docs/09-hit-resolution-and-stun.md 3.1) on the viewer assets (make import: fighter_0158 /
## motions_0656, Zasalamel, against fighter_0152 / motions_0654), against the arcade's training (B03, polled through PINE,
## work/captures/train_charge2, 2026-11-26):
## * held: channel 1 runs motion 0x8f; its script gives value 19 (+0x259a) 3 for 25 ticks, 2 for 30, 1 for 25 (the frame ranges
##   0 .. 24 / 25 .. 54 of native 37), then BEGIN_STUN makes it the state 4 and channel 1 ends;
## * pressed again every few ticks (as the capture driver's pad writes did: tools/legend_capture.py `pad` writes the held and the
##   pressed words, the frames between them read the hardware pad 0): channel 1 starts 0x13b 4 ticks after the state 4, and
##   0x8f comes back at the next press 70 .. 73 ticks after value 19 returns to 0 (the game: 70 .. 71).
## Regression: a scratch run sampled the bout once per drawn frame (4 VM ticks) and the capture's re-presses read as a hold,
## which together looked like a port divergence (steps of 23 / 29 / 27 frames, no 0x13b); the port equals the game.
##
##   godot --headless --path remake --script res://tests/test_soul_charge.gd

const P1 := MotionVM.P1
const VALUE_19 := 0x259a
const CH1_MOTION := 0x412                                 # channel 1's motion id (+0x0a of the second 0x408 block)
const CHARGE := 0x8f
const CHARGED_ATTACK := 0x13b
const ABK := FighterMotion.PAD_A | FighterMotion.PAD_B | FighterMotion.PAD_K
const ASSETS := ["fighter_0158.glb", "motions_0656.glb", "fighter_0152.glb", "motions_0654.glb"]
const WARM := 60                                          # ticks before the input

var failures := 0
var holder := Node3D.new()


func _initialize() -> void:
	var missing := ASSETS.filter(func(n: String) -> bool: return not ResourceLoader.exists(BoutHarness.ASSETS + n))
	if not missing.is_empty():
		print("soul charge test skipped (no %s; run make import)" % [missing])
		holder.free()
		_done()
		return
	root.add_child(holder)
	process_frame.connect(func() -> void:                 # the fighters' models need the tree
		_held()
		_pressed_again()
		_done(), CONNECT_ONE_SHOT)


func _done() -> void:
	BoutHarness.dispose_all()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		printerr("FAIL: ", what)


## The changes of (value 19, channel 1's motion) over `ticks` ticks of `pad(k)` (k from 0), as [tick, value 19, motion].
func _run(ticks: int, pad: Callable) -> Array:
	var bh := BoutHarness.new(holder)
	var t := bh.bout([ASSETS[0], ASSETS[1]], [ASSETS[2], ASSETS[3]], 2.0)
	var m: EeMem = (t[0] as Bout).m
	var out := []
	var last := []
	for k in WARM + ticks:
		BoutHarness.tick(t, pad.call(k - WARM) if k >= WARM else 0, 0)
		var now := [m.s16(P1 + VALUE_19), m.s16(P1 + CH1_MOTION)]
		if now != last:
			out.append([k - WARM, now[0], now[1]])
			last = now
	BoutHarness.free_bout(t)
	return out


## The first change at or after tick `from` whose value 19 (or motion, with `motion`) is `want`: its tick, or -1.
static func _first(changes: Array, from: int, want: int, motion := false) -> int:
	for c in changes:
		if c[0] >= from and c[2 if motion else 1] == want:
			return c[0]
	return -1


func _held() -> void:
	var ch := _run(300, func(_k: int) -> int: return ABK)
	var three := _first(ch, 0, 3)
	var two := _first(ch, three, 2)
	var one := _first(ch, two, 1)
	var four := _first(ch, one, 4)
	check(three >= 0 and _first(ch, 0, CHARGE, true) == three, "A + B + K starts 0x8f with value 19 = 3 (%s)" % [ch])
	check(two - three == 25 and one - two == 30 and four - one == 25,
			"value 19 = 3 / 2 / 1 for 25 / 30 / 25 ticks, then the state 4 (%d / %d / %d)" % [two - three, one - two, four - one])
	check(_first(ch, four, -1, true) == four, "channel 1 ends with the state 4")
	check(_first(ch, four, CHARGED_ATTACK, true) < 0 and _first(ch, four + 1, CHARGE, true) < 0,
			"held without a new press: no 0x13b, no second charge")


func _pressed_again() -> void:
	var ch := _run(500, func(k: int) -> int: return ABK if k % 3 != 2 else 0)
	var four := _first(ch, 0, 4)
	var attack := _first(ch, four, CHARGED_ATTACK, true)
	check(four > 0 and attack - four == 4, "pressed again: 0x13b 4 ticks after the state 4 (%d)" % (attack - four))
	var zero := _first(ch, four, 0)
	var again := _first(ch, zero, CHARGE, true)
	# the next charge waits for a new press (an edge every 3 ticks here, every 1 .. 3 frames in the capture)
	check(zero > 0 and again - zero >= 70 and again - zero <= 73,
			"0x8f again 70 .. 73 ticks after value 19 returns to 0 (%d)" % (again - zero))
