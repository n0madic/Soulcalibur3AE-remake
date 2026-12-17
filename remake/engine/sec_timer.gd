class_name SecTimer
extends RefCounted
## The seconds timer task (class 0x4d81f8 "Timer", vtable 0x4bb4e8 [B03]: create FUN_002d9098 with the block FUN_002d9078, init
## FUN_002d9120, set FUN_002d9168, update FUN_002d9188, draw FUN_002d91d8): its seconds (+0x5c, at most 99) count down once
## every 61 frames (the frame timer +0x2c from 60 down by DAT_00398f70 = 1; below 0 a second off unless at 0, the timer 60 again)
## while its stop byte +0x60 is clear; it draws the two digits in the font 2 at 0.75 (`#F#Z#z#W#P` 0x4d8200 with 2, the block's
## depth +0x58 (0.2 by default), 0.75, 0.75, 0, 0 after FUN_00190990's reset): the tens right-aligned on x + 4 (FUN_00191018),
## the ones from x - 4 (FUN_00190a00), both 16.875 above y.  The Legend screens' timers: the name entry's at (320, 384) (99), the
## BATTLE RESULT's at (320, 104) (20 or 99).  [C code]

const TICKS := 60.0                        # +0x2c's start
const MAX := 99                            # FUN_002d9168's clamp
const DEPTH := 0.2                         # FUN_002d9078: the block's +8 (0x3e4ccccc)
const FORMAT := "#F#Z#z#W#P"               # 0x4d8200
const FONT := 2
const SCALE := 0.75
const DIGITS := Vector2(4.0, 16.875)       # the tens' right edge x + 4, the ones from x - 4, y - 16.875
const GREY := 0xffe0e0e0                   # FUN_00190990's `#C`

var at := Vector2.ZERO                     # +0x50 / +0x54
var depth := DEPTH                         # +0x58
var seconds := 0                           # +0x5c
var tick := TICKS                          # +0x2c
var paused := false                        # +0x60


func _init(p := Vector2.ZERO, s := 0) -> void:
	at = p
	set_seconds(s)


## FUN_002d9168: the seconds, at most 99 (an unsigned compare: below 0 is 99 too).
func set_seconds(s: int) -> void:
	seconds = MAX if s < 0 or s > MAX else s


## FUN_002d9188.
func step() -> void:
	if paused:
		return
	tick -= 1.0
	if tick < 0.0:
		if seconds != 0:
			seconds -= 1
		tick = TICKS


## FUN_002d91d8's text runs on the font `sf` (BattleText's {text: run} draws), on the text state `st` when given (the game's
## text state is one for all the frame's draws: the timer leaves its font, depth and scale to the next).
func draws(sf: SysFont, st: SysFont.State = null) -> Array:
	var out := []
	if st == null:
		st = SysFont.State.new()
	for r in sf.apply(st, "#C", [GREY]) + sf.apply(st, FORMAT, [FONT, depth, SCALE, SCALE, 0, 0]):
		out.append({text = r})
	var tens := "%d" % ((seconds - seconds % 10) / 10)
	var y := at.y - DIGITS.y
	for r in sf.apply(st, "#X#Y", [at.x + DIGITS.x - sf.advance(st, tens).x, y]) + sf.apply(st, tens) \
			+ sf.apply(st, "#X#Y%d", [at.x - DIGITS.x, y, seconds % 10]):
		out.append({text = r})
	return out
