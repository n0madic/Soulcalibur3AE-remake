extends SceneTree
## Tests of the pads (engine/pad.gd): the stick's directions, what a key, a joypad button or a stick motion presses and on which
## side, a side's held bits from its keys and joypad, and a player's directions in the bout, the screen's (MotionVM.read_pad); the
## touch controls as P1's device (Pad.touch, TouchLatch: each reader's polls, the displaced joypad).
##
##   godot --headless --path remake --script res://tests/test_pad.gd

var failures := 0


func _initialize() -> void:
	_stick()
	_presses()
	_screen()
	_player_words()
	_latch()
	_repeat()
	_touch_sides()
	await process_frame
	_held()
	_unplugged()
	_touch_held()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


func _stick() -> void:
	var t := Pad.STICK_THRESHOLD
	for c in [[Vector2.ZERO, 0], [Vector2(t - 0.01, -(t - 0.01)), 0], [Vector2(1, 0), Pad.RIGHT], [Vector2(-1, 0), Pad.LEFT],
			[Vector2(0, -1), Pad.UP], [Vector2(0, 1), Pad.DOWN], [Vector2(t, t), Pad.RIGHT | Pad.DOWN],
			[Vector2(-0.7, -0.7), Pad.LEFT | Pad.UP]]:
		check(Pad.stick_bits(c[0]) == c[1], "stick %v: 0x%x (0x%x)" % [c[0], c[1], Pad.stick_bits(c[0])])


func _button(device: int, button: JoyButton, pressed := true) -> InputEventJoypadButton:
	var e := InputEventJoypadButton.new()
	e.device = device
	e.button_index = button
	e.pressed = pressed
	return e


func _motion(device: int, axis: JoyAxis, value: float) -> InputEventJoypadMotion:
	var e := InputEventJoypadMotion.new()
	e.device = device
	e.axis = axis
	e.axis_value = value
	return e


func _key(code: Key, physical := KEY_NONE, pressed := true) -> InputEventKey:
	var e := InputEventKey.new()
	e.keycode = code
	e.physical_keycode = physical
	e.pressed = pressed
	return e


func _presses() -> void:
	var sticks := {}
	# the series' PlayStation layout: Square A, Triangle B, Circle K, Cross G
	for c in [[JOY_BUTTON_X, Pad.A], [JOY_BUTTON_Y, Pad.B], [JOY_BUTTON_B, Pad.K], [JOY_BUTTON_A, Pad.G],
			[JOY_BUTTON_START, Pad.START], [JOY_BUTTON_DPAD_UP, Pad.UP], [JOY_BUTTON_DPAD_DOWN, Pad.DOWN],
			[JOY_BUTTON_DPAD_LEFT, Pad.LEFT], [JOY_BUTTON_DPAD_RIGHT, Pad.RIGHT]]:
		for s in 2:
			var p := Pad.press(_button(s, c[0]), sticks)
			check(p == Vector2i(s, c[1]), "joypad %d button %d: %v" % [s, c[0], p])
	check(Pad.press(_button(0, JOY_BUTTON_X, false), sticks) == Pad.NO_PRESS, "a release presses nothing")
	check(Pad.press(_button(2, JOY_BUTTON_X), sticks) == Pad.NO_PRESS, "a third joypad has no side")
	check(Pad.press(_key(KEY_Z), sticks) == Vector2i(0, Pad.A) and Pad.press(_key(KEY_J), sticks) == Vector2i(1, Pad.LEFT),
			"the keys of both sides")
	check(Pad.press(_key(KEY_W, KEY_Z), sticks) == Vector2i(0, Pad.A), "the physical key, not the layout's label")
	check(Pad.press(_key(KEY_Z, KEY_NONE, false), sticks) == Pad.NO_PRESS and Pad.press(_key(KEY_T), sticks) == Pad.NO_PRESS,
			"a release and an unmapped key press nothing")
	# the stick presses once on entering a direction
	check(Pad.press(_motion(0, JOY_AXIS_LEFT_X, 0.9), sticks) == Vector2i(0, Pad.RIGHT), "the stick to the right")
	check(Pad.press(_motion(0, JOY_AXIS_LEFT_X, 1.0), sticks) == Pad.NO_PRESS, "held: no second press")
	check(Pad.press(_motion(0, JOY_AXIS_LEFT_Y, 0.8), sticks) == Vector2i(0, Pad.DOWN), "then down: only the new direction")
	check(Pad.press(_motion(0, JOY_AXIS_LEFT_X, 0.0), sticks) == Pad.NO_PRESS, "back to the middle")
	check(Pad.press(_motion(0, JOY_AXIS_LEFT_X, -0.9), sticks) == Vector2i(0, Pad.LEFT), "and to the left")
	check(Pad.press(_motion(1, JOY_AXIS_LEFT_X, 0.9), sticks) == Vector2i(1, Pad.RIGHT), "the other side's stick apart")
	check(Pad.press(_motion(0, JOY_AXIS_RIGHT_X, 1.0), sticks) == Pad.NO_PRESS
			and Pad.press(_motion(0, JOY_AXIS_TRIGGER_RIGHT, 1.0), sticks) == Pad.NO_PRESS, "the right stick and triggers: nothing")


## Two players' fighters in a bare VM, P1 at x = -1 and P2 at x = 1: seen from +z P1 is on the screen's left.
func _two() -> MotionVM:
	var vm := MotionVM.new()
	var m := vm.m
	m.alloc(MotionVM.P1, MotionVM.FIGHTER_SIZE)
	m.alloc(MotionVM.P2, MotionVM.FIGHTER_SIZE)
	m.alloc(MotionVM.g(MotionVM.G_PADS), 2 * MotionVM.PAD_STRIDE)
	m.alloc(MotionVM.g(0x5239c0), 0x80)
	for s in 2:
		var f: int = [MotionVM.P1, MotionVM.P2][s]
		m.w8(f + MotionVM.F_SLOT, s)
		m.w8(f + 0x22c2, s)
		m.w32(f + MotionVM.F_OPP, [MotionVM.P2, MotionVM.P1][s])
		m.w32(f + 0x2318, 1)
		m.w8(f + 0x22c7, 1 - s)
		m.wf(f + 0x4450, -1.0 if s == 0 else 1.0)
	return vm


## The facing-relative digit (+0x2304: 8 toward the opponent, 2 away, 4 / 6 the side steps) of side `s`'s port holding `bits`.
func _digit(vm: MotionVM, s: int, bits: int) -> int:
	var f: int = [MotionVM.P1, MotionVM.P2][s]
	vm.m.w32(MotionVM.g(MotionVM.G_PADS) + MotionVM.PAD_STRIDE * s, bits)
	vm.read_pad(f)
	return vm.m.u32(f + 0x2304)


func _digits(vm: MotionVM, s: int, want: Array, what: String) -> void:
	var got := []
	for bits in [Pad.RIGHT, Pad.LEFT, Pad.UP, Pad.DOWN, Pad.UP | Pad.RIGHT]:
		got.append(_digit(vm, s, bits))
	check(got == want, "%s: right, left, up, down, up-right give %s (%s)" % [what, want, got])


## A player's decoded word (MotionVM.player_buttons, sc3_pad_remap_buttons) keeps the raw word's Start and directions beside the
## buttons, a computer's (MotionVM.pad_buttons) holds the buttons alone.
func _player_words() -> void:
	for c in [[Pad.RIGHT | Pad.A, Pad.RIGHT | 1], [Pad.LEFT | Pad.B, Pad.LEFT | 2], [Pad.UP | Pad.K, Pad.UP | 4],
			[Pad.DOWN | Pad.G, Pad.DOWN | 8], [0x10, 7], [0x20, 4], [0x8000, 0x8000], [0x400000, 1], [0x2000000, 2], [0x4000, 0], [0, 0]]:
		for port in 2:
			check(MotionVM.player_buttons(port, c[0]) == c[1], "port %d, raw 0x%x: 0x%x" % [port, c[0], c[1]])
	check(MotionVM.player_buttons(2, Pad.RIGHT | Pad.A) == 0, "a port without assignments decodes to nothing")
	check(MotionVM.pad_buttons(Pad.RIGHT | Pad.A | Pad.G) == 9, "a computer's word: no directions")
	var vm := _two()
	var m := vm.m
	for c in [[1, Pad.RIGHT | 1], [2, 1], [5, 1], [0x60, 1]]:          # the control types +0x2318: a player, the computers, the dummies
		m.w32(MotionVM.P1 + 0x2318, c[0])
		m.w32(MotionVM.P1 + 0x22d8, Pad.RIGHT | Pad.A)
		m.w32(MotionVM.g(MotionVM.G_PADS), Pad.RIGHT | Pad.A)
		vm.read_pad(MotionVM.P1)
		check(m.u32(MotionVM.P1 + 0x22e8) == c[1], "control type %d: the word 0x%x (0x%x)" % [c[0], m.u32(MotionVM.P1 + 0x22e8), c[1]])


func _screen() -> void:
	var on_left := [8, 2, 4, 6, 7]                     # two turn steps
	var on_right := [2, 8, 6, 4, 3]                    # six: up and down trade too
	var vm := _two()
	var m := vm.m
	_digits(vm, 0, on_left, "no eye, P1 as the round starts")
	_digits(vm, 1, on_right, "no eye, P2 as the round starts")
	var eye := [Vector3(0, 1, 5)]
	vm.view_eye = func() -> Vector3: return eye[0]
	_digits(vm, 0, on_left, "P1 on the left")
	_digits(vm, 1, on_right, "P2 on the right")
	eye[0] = Vector3(0, 1, -5)                         # the view from the other side of the line
	_digits(vm, 0, on_right, "the camera behind: P1 on the right")
	_digits(vm, 1, on_left, "the camera behind: P2 on the left")
	eye[0] = Vector3(0, 1, 5)
	m.wf(MotionVM.P1 + 0x4450, 1.0)                    # the fighters trade places
	m.wf(MotionVM.P2 + 0x4450, -1.0)
	_digits(vm, 0, on_right, "swapped: P1 on the right")
	_digits(vm, 1, on_left, "swapped: P2 on the left")
	m.wf(MotionVM.P1 + 0x4450, -1.0)
	m.wf(MotionVM.P2 + 0x4450, 1.0)
	m.w32(MotionVM.g(MotionVM.G_NEAR), 1)              # nearer than 0.3 m: P1 keeps the side it had
	_digits(vm, 0, on_right, "near: P1's side is kept")
	m.w32(MotionVM.g(MotionVM.G_NEAR), 0)
	_digits(vm, 0, on_left, "apart again: it follows")
	m.w8(MotionVM.P1 + 0x237a, 1)                      # backturned
	check(_digit(vm, 0, Pad.RIGHT) == 2, "backturned: right is away")
	m.w8(MotionVM.P1 + 0x237a, 0)
	m.w32(MotionVM.P2 + 0x2318, 2)                     # a computer's side: its own words, relative to the opponent
	m.w32(MotionVM.P2 + 0x22d8, Pad.RIGHT)
	m.w32(MotionVM.g(MotionVM.G_PADS) + MotionVM.PAD_STRIDE, Pad.LEFT)
	vm.read_pad(MotionVM.P2)
	check(m.u32(MotionVM.P2 + 0x2304) == 8 and m.u8(MotionVM.P2 + 0x22c7) == 0,
			"a computer on the right: right is still toward the opponent")
	vm.m.w32(MotionVM.g(MotionVM.G_PADS), Pad.RIGHT | Pad.A)
	vm.pad_frame(MotionVM.P1, true)
	check(m.u32(MotionVM.P1 + 0x22d8) == Pad.RIGHT | Pad.A and m.u32(MotionVM.P1 + 0x2304) == 8 and m.u32(MotionVM.P1 + 0x22e8) == Pad.RIGHT | 1,
			"a player's words come back from the pad table after the frame's clear")
	vm.pad_frame(MotionVM.P1, false)
	check(m.u32(MotionVM.P1 + 0x22d8) == 0 and m.u32(MotionVM.P1 + 0x2304) == 0, "a fighter out of the action takes none")


func _send(e: InputEvent) -> void:
	Input.parse_input_event(e)
	Input.flush_buffered_events()


## Regression: a --screenshot run read the keyboard while its window had the focus, so a key held on the machine moved P1 and
## two runs of one command line gave two pictures (the likely cause of tools/test_render_thread.py's failures off and on).
func _unplugged() -> void:
	var key := InputEventKey.new()
	key.physical_keycode = KEY_LEFT
	key.pressed = true
	_send(key)
	_send(_button(1, JOY_BUTTON_X))
	check(Pad.held(0) == Pad.LEFT and Pad.held(1) == Pad.A, "a key and a joypad's button are held")
	Pad.unplug(root)
	check(Pad.held(0) == 0 and Pad.held(1) == 0, "unplugged: no device plays")
	check(root.is_input_disabled(), "unplugged: no event reaches the scene")
	Pad.devices = true
	root.set_disable_input(false)
	key.pressed = false
	_send(key)
	var up := _button(1, JOY_BUTTON_X)
	up.pressed = false
	_send(up)
	check(Pad.held(0) == 0 and Pad.held(1) == 0, "released")


func _held() -> void:
	check(Pad.held(0) == 0 and Pad.held(1) == 0, "nothing held at the start")
	_send(_button(0, JOY_BUTTON_X))
	_send(_button(1, JOY_BUTTON_DPAD_LEFT))
	_send(_motion(0, JOY_AXIS_LEFT_Y, -1.0))
	check(Pad.held(0) == Pad.A | Pad.UP and Pad.held(1) == Pad.LEFT, "the joypads' buttons and stick (0x%x 0x%x)" % [Pad.held(0),
			Pad.held(1)])
	check(Pad.sticks_now()[0] == Vector2(0, -1), "the sticks now")
	_send(_key(KEY_V, KEY_V))
	check(Pad.held(0) == Pad.A | Pad.UP | Pad.G, "the keys with them (0x%x)" % Pad.held(0))
	for e in [_button(0, JOY_BUTTON_X, false), _button(1, JOY_BUTTON_DPAD_LEFT, false), _motion(0, JOY_AXIS_LEFT_Y, 0.0),
			_key(KEY_V, KEY_V, false)]:
		_send(e)
	check(Pad.held(0) == 0 and Pad.held(1) == 0, "released")


## A pad's repeat word (FUN_001307a0): the new bit at once, the held ones after the first delay and then every period (the menus' and
## the select's 20 / 12 frames, the default's 18 / 2.5 float ones); a new bit starts the delay again.
func _repeat() -> void:
	for c in [[Pad.REPEAT_MENU, [0, 20, 32, 44, 56]], [Pad.REPEAT_DEFAULT, [0, 18, 21, 23, 26, 28, 31]]]:
		var r := Pad.Repeat.new()
		var on := []
		for i in int(c[1].back()) + 1:
			if r.step(Pad.LEFT if i == 0 else 0, Pad.LEFT, c[0]) == Pad.LEFT:
				on.append(i)
		check(on == c[1], "held, timing %v: %s" % [c[0], on])
	var r2 := Pad.Repeat.new()
	r2.step(Pad.LEFT, Pad.LEFT, Pad.REPEAT_MENU)
	for i in 15:
		check(r2.step(0, Pad.LEFT, Pad.REPEAT_MENU) == 0, "not yet")
	check(r2.step(Pad.UP, Pad.LEFT | Pad.UP, Pad.REPEAT_MENU) == Pad.UP, "a second direction: it alone")
	for i in 19:
		check(r2.step(0, Pad.LEFT | Pad.UP, Pad.REPEAT_MENU) == 0, "the delay from it on")
	check(r2.step(0, Pad.LEFT | Pad.UP, Pad.REPEAT_MENU) == Pad.LEFT | Pad.UP, "then both held ones")


## The touch controls' bits through TouchLatch: one change a poll for each reader, a tap shorter than a poll held for one poll, a
## quick double tap two presses, a reader's own cursor, the time-out and the reset.
func _latch() -> void:
	var l := TouchLatch.new()
	check(l.read(&"a", 0) == 0, "nothing at the start")
	l.set_bits(Pad.RIGHT, 10)
	l.set_bits(0, 12)                                  # a tap between two polls
	check(l.read(&"a", 20) == Pad.RIGHT and l.read(&"a", 36) == 0, "a tap shorter than a poll is held for one poll")
	l.set_bits(Pad.RIGHT, 40)                          # 6, n, 6, n between two polls: the double tap stays two presses
	l.set_bits(0, 42)
	l.set_bits(Pad.RIGHT, 44)
	l.set_bits(0, 46)
	var seen := []
	for i in 5:
		seen.append(l.read(&"a", 50 + i * 16))
	check(seen == [Pad.RIGHT, 0, Pad.RIGHT, 0, 0], "a double tap between two polls: %s" % [seen])
	check(l.read(&"b", 200) == 0, "a new reader starts at the end: no old tap")
	l.set_bits(Pad.A, 210)
	check(l.read(&"b", 220) == Pad.A and l.read(&"b", 236) == Pad.A, "a held press stays held")
	check(l.read(&"a", 240) == Pad.A, "each reader on its own cursor")
	l.set_bits(0, 250)
	l.set_bits(Pad.G, 260)
	l.set_bits(0, 262)
	check(l.read(&"b", 2000) == 0, "a reader that fell behind skips the changes older than the time-out")
	l.set_bits(Pad.K, 2010)
	l.set_bits(0, 2012)
	l.reset()
	check(l.read(&"a", 2020) == 0 and l.read(&"b", 2020) == 0 and l.bits == 0, "the reset drops the changes not yet taken")
	check(l.read(&"", 2020) == 0, "the empty name reads the bits now")
	l.set_bits(Pad.B, 2030)
	check(l.read(&"", 2031) == Pad.B and l.read(&"", 2032) == Pad.B, "the empty name moves no cursor")
	for i in TouchLatch.LOG_MAX + 10:
		l.set_bits(Pad.UP if i % 2 == 0 else 0, 3000 + i)
	check(l.read(&"a", 3100) == Pad.UP and l.read(&"a", 3101) == 0, "the log keeps the last LOG_MAX changes (from the 11th)")
	_latch_tremble()
	_latch_wrap()
	_latch_restart()


## A menu's start and end (TouchLatch.restart): every reader starts again at the log's end, so the presses made in a menu (the
## stick that moved its cursor, the A that chose CONTINUE) are no presses of a game reader that did not poll meanwhile.
func _latch_restart() -> void:
	var l := TouchLatch.new()
	l.read(&"bout", 0)
	l.read(&"pause", 0)
	l.set_bits(Pad.DOWN, 10)
	l.set_bits(0, 30)
	l.set_bits(Pad.A, 50)
	l.restart()
	check(l.read(&"pause", 60) == Pad.A and l.read(&"pause", 76) == Pad.A, "restart: a reader takes the bits now (A held)")
	l.set_bits(0, 80)
	l.restart()
	check(l.read(&"bout", 90) == 0 and l.read(&"bout", 106) == 0, "restart: the menu's DOWN and A are none of the bout's")
	l.set_bits(Pad.RIGHT, 110)
	l.set_bits(0, 112)
	check(l.read(&"bout", 120) == Pad.RIGHT, "after a restart a tap shorter than a poll is held again")


## Regression: the changes' times were kept in a Vector2i's 32 bits: past 2^31 ms of uptime (24.8 days) every change counted as
## timed out, and a tap shorter than a poll was lost.
func _latch_wrap() -> void:
	var l := TouchLatch.new()
	var t := 1 << 31
	l.read(&"a", t)
	l.set_bits(Pad.RIGHT, t + 10)
	l.set_bits(0, t + 12)
	check(l.read(&"a", t + 20) == Pad.RIGHT and l.read(&"a", t + 36) == 0,
			"past 2^31 ms: a tap shorter than a poll is held for one poll")


## Regression: a finger trembling on a border of the stick's sectors changed the bits 120 times a second while a slow phone's
## bout polled 35 times: one change a poll, the reader fell behind up to the time-out (half a second of old directions after
## the finger was still).  A reader keeps its last MAX_BEHIND changes only: it is on the finger's state MAX_BEHIND polls after.
## A tap stays a press for a reader that polls late (a hitch), and a double tap stays two presses.
func _latch_tremble() -> void:
	var late := TouchLatch.new()
	late.read(&"bout", 0)
	late.set_bits(Pad.RIGHT, 10)
	late.set_bits(0, 30)
	check(late.read(&"bout", 180) == Pad.RIGHT and late.read(&"bout", 200) == 0, "a tap reaches a reader that polls 150 ms late")
	for t in [210, 230, 250, 270]:
		late.set_bits(Pad.RIGHT if t % 40 == 10 else 0, t)
	var two := []
	for i in 5:
		two.append(late.read(&"bout", 280 + i))
	check(two == [Pad.RIGHT, 0, Pad.RIGHT, 0, 0], "a double tap between two polls stays two presses: %s" % [two])
	var l := TouchLatch.new()
	l.read(&"bout", 5000)
	var t := 5000
	var poll := 5000
	var states := [Pad.RIGHT, Pad.RIGHT | Pad.DOWN]
	var i := 0
	while t < 8000:                                    # a change every 8 ms for 3 s, a poll every 29 ms
		l.set_bits(states[i % 2], t)
		i += 1
		t += 8
		while poll <= t:
			l.read(&"bout", poll)
			poll += 29
	var still: int = states[(i - 1) % 2]               # the finger still from 8000 on
	var settled := -1
	while poll < 9000:
		if l.read(&"bout", poll) != still:
			settled = -1
		elif settled < 0:
			settled = poll
		poll += 29
	check(settled >= 0 and settled <= 8000 + (TouchLatch.MAX_BEHIND + 1) * 29,
			"a trembling finger: the bout's reader on the finger's state MAX_BEHIND polls after its stop (at %d)" % settled)


## The touch controls' device: its joypad events play P1; displaced, joypad 0 plays P2 and joypad 1 none.
func _touch_sides() -> void:
	var sticks := {}
	check(Pad.side_of(Pad.TOUCH_DEVICE) == 0 and Pad.side_of(0) == 0 and Pad.side_of(1) == 1 and Pad.side_of(2) == -1,
			"the devices' sides")
	check(Pad.press(_button(Pad.TOUCH_DEVICE, JOY_BUTTON_X), sticks) == Vector2i(0, Pad.A)
			and Pad.press(_button(Pad.TOUCH_DEVICE, JOY_BUTTON_DPAD_RIGHT), sticks) == Vector2i(0, Pad.RIGHT),
			"the touch controls' presses are P1's")
	Pad.displaced = true
	check(Pad.side_of(0) == 1 and Pad.side_of(1) == -1 and Pad.side_of(Pad.TOUCH_DEVICE) == 0, "displaced: joypad 0 plays P2")
	check(Pad.joy_of(0) == -1 and Pad.joy_of(1) == 0, "displaced: P1 has no joypad, P2 joypad 0")
	check(Pad.press(_button(0, JOY_BUTTON_Y), sticks) == Vector2i(1, Pad.B) and Pad.press(_button(1, JOY_BUTTON_Y), sticks)
			== Pad.NO_PRESS, "displaced: joypad 0's button is P2's, joypad 1's nobody's")
	check(Pad.press(_motion(0, JOY_AXIS_LEFT_X, -0.9), sticks) == Vector2i(1, Pad.LEFT), "displaced: joypad 0's stick is P2's")
	Pad.displaced = false
	check(Pad.joy_of(0) == 0 and Pad.joy_of(1) == 1, "back: joypad N plays side N")


## The touch controls' bits in P1's held bits (each reader's), never in P2's; a displaced joypad 0 holds P2's.
func _touch_held() -> void:
	Pad.touch.reset()
	Pad.touch.set_bits(Pad.A, Time.get_ticks_msec())
	check(Pad.held(0, &"t1") == Pad.A and Pad.held(0) == Pad.A, "a new reader: the bits held now")
	Pad.touch.set_bits(Pad.A | Pad.RIGHT, Time.get_ticks_msec())
	check(Pad.held(0, &"t1") == Pad.A | Pad.RIGHT and Pad.held(1, &"t1") == 0, "P1's, not P2's")
	Pad.touch.set_bits(0, Time.get_ticks_msec())
	check(Pad.held(0, &"t1") == 0 and Pad.held(0, &"t2") == 0, "let go")
	_send(_button(0, JOY_BUTTON_X))
	check(Pad.held(0) == Pad.A and Pad.held(1) == 0, "joypad 0 plays P1")
	Pad.displaced = true
	check(Pad.held(0) == 0 and Pad.held(1) == Pad.A, "displaced: joypad 0 plays P2")
	Pad.displaced = false
	_send(_button(0, JOY_BUTTON_X, false))
	Pad.touch.reset()
