class_name SkillDisplay
extends RefCounted
## DispSkEx, the names of the skills that acted in a Legend bout (B03 addresses; docs/06-combat-logic.md 12.1): phase 1's frame 1
## (sc3_phase1_round_intro) makes one watcher per side in the effects' shared group (FUN_002bbab8, step FUN_002c6da8), which every
## clear of that group ends (FUN_002101a8(pool, 0): RoundFlow._clear_effects), so they live from the round call to the K.O.
## replay, the round's result or the next round.  The effects run after the feet task (their master's priority 500 against 0x15e),
## so a watcher reads the ability events of its own frame, before the next scene update clears them: `step` runs between
## BattleStats.feet_events and Bout.scene_update.  An event of EVENTS makes a display (FUN_002bba08, a child task: step
## FUN_002c69b0, draw FUN_002c6b48) with the names of all of the frame's skills, and closes the one before; it slides in from the
## fighter's side over SLIDE_IN frames, stands until its watcher's HOLD frames are over and slides on inwards, fading, over
## SLIDE_OUT.  [C code]

## event bit -> [the display's row (its flag byte), text id (FUN_002fe1f8), English].  FUN_002c6da8 asks the bits 0 .. 0x13; no
## caller of FUN_001ffa60 raises 0xf and 0x10.
const EVENTS := {
	0x6: [1, 0x600000e, "Auto-Counter"],
	0x7: [2, 0x6000012, "Counter Prevention"],
	0x3: [3, 0x600000f, "Guard Damage"],
	0x2: [4, 0x6000077, "Life Drain"],
	0xb: [8, 0x6000076, "Impact Recovery"],
	0xc: [9, 0x6000011, "Auto-Break"],
	0xd: [10, 0x6000014, "Auto-Throw Escape"],
	0xe: [11, 0x6000015, "Ring Out Prevention"],
	0xf: [15, 0x6000079, "Regeneration"],
	0x10: [19, 0x6000078, "Poison"],
}
const HOLD := 80.0                         # the watcher's +0x2c: frames before it closes its display
const SLIDE_IN := 20.0                     # the display's +0x2c in state 0 ...
const STANDING := 60.0                     # ... from state 1 on, where nothing reads it, ...
const SLIDE_OUT := 6.0                     # ... and in state 2
const TRAVEL := 160.0
const REST := [8.0, 632.0]                 # its x at rest: the names' left end (slot 0), their right end (slot 1)
const TOP := 96.0                          # +0x54: the first name's y
const ROW := 20.0
const BAR_DOWN := 10.0                     # the bar under a name (FUN_002c6f88), as wide as it
const BAR_HEIGHT := 6.0
const BAR_COLOUR := Color(0.5, 0, 0, 1)
const FORMAT := "#A#b$P1$z1.0/1.0/"        # 0x4d7a00: the alpha, the blend byte, the proportional pitch, scale 1
const BLEND := 1                           # mixed, with the alpha (0 forces it to 1)

enum { IN, STAND, OUT }

var vm: MotionVM
var watchers := [Watcher.new(), Watcher.new()]   # of the human's fighter (DAT_004197d0) and the computer's (DAT_004197cc)


## A display (0x4b6b60's words).
class Display:
	extends RefCounted
	var slot := 0                          # +0x5e: its fighter's screen slot (+0x22c0), 0 left
	var names: Array = []                  # [text id, English], in the rows' order
	var state := IN                        # +0x5c
	var timer := SLIDE_IN                  # +0x2c
	var x := 0.0                           # +0x50
	var alpha := 0.0                       # +0x58
	var dead := false

	## FUN_002c69b0.
	func step() -> void:
		var share := 0.0                   # of the way off its place
		timer -= 1.0
		var inward := 1.0 if slot == 0 else -1.0
		if state == IN:
			share = timer / SLIDE_IN
			x = REST[slot] - inward * share * TRAVEL
			if timer < 0.0:
				x = REST[slot]
				state = STAND
				timer = STANDING
		elif state == OUT:
			share = 1.0 - timer / SLIDE_OUT
			x = REST[slot] + inward * share * TRAVEL
			dead = timer < 0.0
		alpha = clampf(1.0 - share, 0.0, 1.0)

	## FUN_002c6d50.
	func close() -> void:
		if state != OUT:
			state = OUT
			timer = SLIDE_OUT


## A side's watcher (0x4b6b30's words) and the displays it made, its child tasks, oldest first.
class Watcher:
	extends RefCounted
	var timer := 0.0                       # +0x2c
	var shown: Display = null              # +0x54: the display it will close
	var displays: Array[Display] = []

	func _close() -> void:
		if shown != null:
			shown.close()
			shown = null

	## FUN_002c6da8 for the fighter `f`, then its displays' steps (the children run behind it in the same frame).
	func step(m: EeMem, f: int) -> void:
		timer -= 1.0
		if timer < 0.0:
			timer = 0.0
			_close()
		var rows := {}
		for bit: int in EVENTS:
			if BattleStats.ability_event(m, f, bit):
				rows[EVENTS[bit][0]] = EVENTS[bit].slice(1)
		if not rows.is_empty():
			_close()
			shown = Display.new()
			shown.slot = m.s8(f + MotionVM.F_SLOT) & 1
			var order := rows.keys()
			order.sort()
			shown.names = order.map(func(r: int) -> Array: return rows[r])
			displays.append(shown)
			timer = HOLD
		for d in displays:
			d.step()
		displays.assign(displays.filter(func(d: Display) -> bool: return not d.dead))


func _init(machine: MotionVM) -> void:
	vm = machine


## One frame of both watchers and their displays.
func step() -> void:
	for k in 2:
		var f := vm.gs32(MotionVM.G_HUMAN if k == 0 else MotionVM.G_COMPUTER)
		if f != 0:
			(watchers[k] as Watcher).step(vm.m, f)


## This frame's draws (FUN_002c6b48) in the call order (BattleText.order gives the screen's: the bars, draw context 2 at the
## depth 0.4 and so the ordering table's entry 0x1fef, under the texts, 0x1ff3 and up).
func draws(font: SysFont) -> Array:
	var out := ResultsScreen._Writer.new(font)
	for w: Watcher in watchers:
		for d in w.displays:
			var st := SysFont.State.new()
			out.apply(st, "#C", [ResultsScreen.GREY])
			out.apply(st, FORMAT, [d.alpha, BLEND])
			var at := Vector2(d.x, TOP)
			for n: Array in d.names:
				var t := TextBank.shared().text(n[0], n[1])
				var width := font.advance(st, t).x
				out.slant(Rect2(at.x - (width if d.slot == 1 else 0.0), at.y + BAR_DOWN, width, BAR_HEIGHT), BAR_COLOUR,
						d.alpha, d.slot)
				out.plain(st, at, t, d.slot == 1)
				at.y += ROW
	return out.out
