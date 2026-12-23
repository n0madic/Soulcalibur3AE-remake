class_name Pad
extends RefCounted
## The game pad's bits (the pad word a fighter's port reads, DAT_00398494 + its +0x22c2; the flow's pads, docs/03 2.2) and the
## remake's devices of the two pads: a keyboard map and a joypad per side, and the touch controls (TouchView) as P1's too.  A
## leaf script: the screens' and the flow's constants refer to it, so no script's constants depend on GameFlow while GameFlow
## loads that script (such a constant cycle left the scripts alive at a test's exit).
## The touch controls are the device TOUCH_DEVICE of side TOUCH_SIDE: their bits (`touch`, a TouchLatch: each reader takes
## their changes on its own polls) join that side's keys and joypad in `held`, and their presses come to the screens that wait
## for events as that device's joypad buttons (`press`).  With `displaced` (the touch controls ON: TouchView) they keep P1 for
## themselves and joypad 0 plays P2, so a phone and a joypad play versus.

const UP := 0x2000
const DOWN := 0x1000
const LEFT := 0x800
const RIGHT := 0x400
const A := 0x200
const B := 0x100
const K := 0x20
const G := 0x40
const START := 0x8000
const BUTTONS := 0x3a0                     # the buttons that commit a menu (sc3_modeselect_update): A, B, K and 0x80
const PREV := 0x4                          # the select's variant step back (FUN_002612a8; G steps on): on no map here
const WEAPON := 0x10000                    # the remake's weapon step on the select, above the pad word's 16 bits
## The keyboard's pads: P1 the arrows, Z / X / C / V for A / B / K / G and 1 for Start; P2 I / K / J / L, Y / U / O / P and 2.
const P1_KEYS := {KEY_UP: UP, KEY_DOWN: DOWN, KEY_LEFT: LEFT, KEY_RIGHT: RIGHT, KEY_Z: A, KEY_X: B, KEY_C: K, KEY_V: G,
	KEY_1: START}
const P2_KEYS := {KEY_I: UP, KEY_K: DOWN, KEY_J: LEFT, KEY_L: RIGHT, KEY_Y: A, KEY_U: B, KEY_O: K, KEY_P: G, KEY_2: START}
const KEYS := [P1_KEYS, P2_KEYS]           # per side
## The joypads, device N for side N, in the series' PlayStation layout: Square A, Triangle B, Circle K, Cross G, Options Start,
## the D-pad; the left stick gives the directions from STICK_THRESHOLD of its throw.
const JOY_BUTTONS := {JOY_BUTTON_DPAD_UP: UP, JOY_BUTTON_DPAD_DOWN: DOWN, JOY_BUTTON_DPAD_LEFT: LEFT,
	JOY_BUTTON_DPAD_RIGHT: RIGHT, JOY_BUTTON_X: A, JOY_BUTTON_Y: B, JOY_BUTTON_B: K, JOY_BUTTON_A: G, JOY_BUTTON_START: START}
const STICK_THRESHOLD := 0.5
## The repeat word's timings (`Repeat`): the frames to the first repeat and from one to the next.  FUN_0012fc00 sets the two (0:
## 18 / 2.5, the boot's): the mode select's init FUN_00292c28 and the select's set-up 0x265028 20 / 12, their ends (FUN_00292e98,
## FUN_00265b80) back.
const REPEAT_DEFAULT := Vector2(18.0, 2.5)
const REPEAT_MENU := Vector2(20.0, 12.0)
const NO_PRESS := Vector2i(-1, 0)
const TOUCH_DEVICE := 0x100                # the touch controls' device id: above Godot's joypads (16 at most)
const TOUCH_SIDE := 0


## A pad's repeat word (FUN_001307a0, pad +0xc): the new bits, or while none is new the held ones once every `timing.y` frames
## after the first `timing.x`.  [C code]
class Repeat:
	extends RefCounted
	var t := 0.0                           # the counter +0x70 (float)

	## One frame: a new bit restarts the counter at the first delay; without one it runs down a frame and, at 0 or below, the
	## held bits repeat and the period is added.
	func step(pressed: int, held: int, timing: Vector2) -> int:
		if pressed != 0:
			t = timing.x
			return pressed
		t -= 1.0
		if t > 0.0:
			return 0
		t += timing.y
		return held


static var touch := TouchLatch.new()       # the touch controls' bits (TouchView sets them)
static var displaced := false              # joypad 0 plays P2 (side 1), the touch controls P1
static var devices := true                 # false: no key and no joypad plays (`unplug`)


## No device plays the run from here on: neither the pads (`held`) nor the events of the window `vp`.  For a --screenshot run,
## whose picture must hang on its command line alone and not on what is typed while its window has the focus.
static func unplug(vp: Viewport) -> void:
	devices = false
	vp.set_disable_input(true)


## The side the device `device` plays (its joypad events'), -1 none: the touch controls TOUCH_SIDE (P1), joypad N side N but
## with `displaced`, when joypad 0 plays side 1 (P2) and joypad 1 none.
static func side_of(device: int) -> int:
	if device == TOUCH_DEVICE:
		return TOUCH_SIDE
	if displaced:
		return 1 if device == 0 else -1
	return device if device >= 0 and device < KEYS.size() else -1


## The joypad that plays side `s`, -1 none (`side_of`'s inverse).
static func joy_of(s: int) -> int:
	if displaced:
		return 0 if s == 1 else -1
	return s


## The direction bits of a stick position (the joypad axes: x to the right, y down).
static func stick_bits(v: Vector2) -> int:
	var p := 0
	if v.x <= -STICK_THRESHOLD:
		p |= LEFT
	elif v.x >= STICK_THRESHOLD:
		p |= RIGHT
	if v.y <= -STICK_THRESHOLD:
		p |= UP
	elif v.y >= STICK_THRESHOLD:
		p |= DOWN
	return p


## Joypad `device`'s left stick now.
static func stick_of(device: int) -> Vector2:
	return Vector2(Input.get_joy_axis(device, JOY_AXIS_LEFT_X), Input.get_joy_axis(device, JOY_AXIS_LEFT_Y))


## The joypads' sticks now (by device), for `press`: a stick already held when a screen opens presses nothing.
static func sticks_now() -> Dictionary:
	return {0: stick_of(0), 1: stick_of(1)}


## Side `s`'s held bits: its keys, its joypad and on TOUCH_SIDE the touch controls, as `reader` takes them (TouchLatch: every
## poller of the pads has its own name; the empty name reads the fingers now).
static func held(s: int, reader := &"") -> int:
	var p := 0
	var keys: Dictionary = KEYS[s]
	for k in keys:
		if devices and Input.is_physical_key_pressed(k):
			p |= keys[k]
	var d := joy_of(s) if devices else -1
	if d >= 0:
		p |= stick_bits(stick_of(d))
		for b in JOY_BUTTONS:
			if Input.is_joy_button_pressed(d, b):
				p |= JOY_BUTTONS[b]
	if s == TOUCH_SIDE:
		p |= touch.read(reader, Time.get_ticks_msec())
	return p


## The physical key of a key event (its keycode for an event made without one).
static func key_of(e: InputEventKey) -> Key:
	return e.physical_keycode if e.physical_keycode != KEY_NONE else e.keycode


## A joypad's Back (Select, Share, View) pressed: Esc's step (the arcade opens the pause menu, the menus step back), as the
## touch controls' pause button and Android's Back.  No pad bit: the game's pads have no such button.
static func back_pressed(e: InputEvent) -> bool:
	return e is InputEventJoypadButton and e.pressed and e.button_index == JOY_BUTTON_BACK


## What event `e` newly presses, Vector2i(side, bits), NO_PRESS for nothing: a key of a side's map, a button of the side's joypad
## (`side_of`: the touch controls' too), or its left stick entering a direction (`sticks`: device -> the stick's last position,
## updated here).
static func press(e: InputEvent, sticks: Dictionary) -> Vector2i:
	if e is InputEventKey:
		if e.pressed and not e.echo:
			var key := key_of(e)
			for s in KEYS.size():
				if KEYS[s].has(key):
					return Vector2i(s, KEYS[s][key])
	elif e is InputEventJoypadButton:
		var s := side_of(e.device)
		if e.pressed and s >= 0 and JOY_BUTTONS.has(e.button_index):
			return Vector2i(s, JOY_BUTTONS[e.button_index])
	elif e is InputEventJoypadMotion and side_of(e.device) >= 0 and e.axis in [JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y]:
		var was: Vector2 = sticks.get(e.device, Vector2.ZERO)
		var now := Vector2(e.axis_value, was.y) if e.axis == JOY_AXIS_LEFT_X else Vector2(was.x, e.axis_value)
		sticks[e.device] = now
		var bits := stick_bits(now) & ~stick_bits(was)
		if bits:
			return Vector2i(side_of(e.device), bits)
	return NO_PRESS
