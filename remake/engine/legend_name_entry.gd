class_name LegendNameEntry
extends RefCounted
## Legend's name entry NameEntr (task class 0x4d7190, vtable 0x4b69b0: init FUN_002b3748, update FUN_002b38b8 [B03]), which the
## Legend summary's state 4 (LegendSummary, RankKarm FUN_002be378 -> FUN_002be238) makes for the registration (docs/03 2.4.1
## "Legend's name entry").  The summary polls it each frame (FUN_002b46f0): once its state (+0x84) is DONE it copies the slots'
## characters into the run's name (0x540cde, LegendRun.entry_name) with the trailing blanks and NULs cut, and ends the task.
##
## The screen (a2/0030, the sheet of six sprites: 0 the background, 1 the name's frame, 3 a key, 4 a wide key, 5 the END key):
## * the first frame fades in from black (60 frames), shows the background and the frame, starts the timer (99 seconds of 61
##   frames, "Timer" FUN_002d9098 at (320, 384) under the results pack's sprite 3) and makes the ten name slots (INMa); the next
##   one makes the keyboard (KeMa: 4 rows of 12 keys from the table 0x4d7248, the last of each row a wide one: SPACE, BS and the
##   END key, which stands over rows 2 and 3 as keys 35 and 47) and waits 40 frames (state 0);
## * state 1 takes the pad: B / A / K (0x20 | 0x80) press the key under the cursor (its arg 2 / 3 / 1: the press effect), the repeat
##   word's G presses BS, Start (or the timer at 0) presses END; the repeat word's directions move the cursor (diagonals vertical
##   first) with sound 0.  Held G with B or A instead throws the key off the board (the flight below; its "COMBO DAMAGE" count
##   grows by the presses it takes in the air);
## * END builds the name, cut after its last non-blank; the filter callback (+0x8c) is null in the arcade, so the name is taken; a
##   name the word filter FUN_00205378 blocks (WordFilter, the blank one too) becomes the fighter's (SEONG MINA for id 2), the
##   sub-bank 0's entry 0 sounds and 60 frames later (state 3) the entry is DONE (state 4).
## The rejected path (state 2: the box NaEnMeBo with text 0x6000153 and sound 4) needs a filter callback and is never taken; the
## Yes / No question FUN_002b49b8 (vtable 0x4b6740), the title FUN_002b4438 (NAME ENTRY, 0x6000152) and the key class of vtable
## 0x4b6528 (RANDOM, 0x600014f) are not made by anything in B03 [L].
##
## `step` runs the frame's tasks in the scheduler's order (NameEntr, the timer, INMa and its slots, KeMa and its keys, the press
## effects and their pieces); `draws` gives the frame's draws once a frame (the sparks draw random angles, as the game's do):
## `sprites` for ResultsView (the sheet's, the results pack's, the font's halves), the triangles and texts as BattleText draws.
## Sounds (FUN_0027d318: the global bank's sub-bank, entry) go to `sounds`, the sub-bank 0 entries (FUN_0027c310) to `lines`.
## [C code, B03 addresses]

enum { WAIT, INPUT, REJECTED, CLOSING, DONE }        # +0x84
enum { NORMAL, SPACE, BACK, END }                    # the key classes: vtables 0x4b6688, 0x4b6630, 0x4b65d8, 0x4b6580
enum { SHEET_ENTRY, SHEET_RESULTS, SHEET_FONT }      # where a sprite's texture comes from (a2/0030, the results pack, the font)

const SHEET := 0x1e                        # a2/0030 (profile +0x78, screens.glb `sc3_sheets`, LoadScreen.sheet)
const LENGTH := 10                         # INMa +0x54: the name's characters
const WAIT_FRAMES := 40.0                  # FUN_002b3748: +0x2c
const CLOSE_FRAMES := 60.0                 # FUN_002b7a48: state 3's +0x2c
const FADE := 0x3c                         # FUN_001a5d38(0, 0, 0, 2, 0x3c): the first frame's fade from black
const TIMER_SECONDS := 99                  # the timer task's +0x5c (FUN_002d9168: at most 99)
const TIMER_AT := Vector2(320, 384)
const GREY := 0xffe0e0e0                   # FUN_00190990's `#C`
const ORNAMENT := [3, Vector2(320, 390), Vector2(64, 64)]   # FUN_002d9cf0: the results pack's sprite 3, depth 0.999
const BACKGROUND := [0, Vector2(320, 224), Vector2(320, 224)]   # NaEnBaGr: art for a 16:9 screen (FUN_002b38b8, BoutHud.widened)
const FRAME := [1, Vector2(320, 127), Vector2(320, 60)]         # NaEnINFr, depth 0.999
## The keys' characters (0x4d7248, 48 bytes): the wide keys' entries are blanks, 0x0f a glyph of the system font.
const CHARS := "ABCDEFGHIJK LMNOPQRSTUV WXYZ&!?.-:' 1234567890\u000f "
const COLS := 12
const ROWS := 4
const SPACE_KEY := 11
const BACK_KEY := 23                       # FUN_002b51e0(0x17): the repeat word's G
const END_KEY := 35                        # FUN_002b51e0(0x23): Start, the timer's end
const END_LOW := 47                        # the END key's second entry (row 3), at the same place
const KEY_ORIGIN := Vector2(61, 203)       # FUN_002b5578: the first key's centre, x + the key's width + 2, y + 37 a row
const KEY_GAP := 2.0
const ROW_STEP := 37.0
const WIDE_GAP := 72.0                     # a row's wide key: x + 72 more
const END_SHIFT := [16.0, -21.0]           # keys 35 / 47: y + 16 / - 21 (both at y 293)
const KEY_HALF := [Vector2(16, 16), Vector2(88, 16), Vector2(88, 16), Vector2(88, 32)]   # by class
const KEY_SPRITE := [3, 4, 4, 5]
const KEY_SHADOW := Vector2(2, 2)          # each key's second sprite: + 2, + 2, the depth + 1, colour 0xffc0c0c0
const SHADOW_COLOUR := 0xffc0c0c0
const CURSOR_COLOUR := 0xffb260ff          # KeMa's sprite
const CURSOR_SWELL := 8.0                  # FUN_002b69e8: the key's size + 8 sin(t / 30 x 0.5 turn), halved
const CYCLE := 30.0                        # KeMa's and INMa's +0x2c
const PULSE := 10.0                        # a slot's +0x2c and KeMa's +200 on a press
const PRESS := 20.0                        # a key's +0x150 on a press (its character fades back in over 20 frames)
const SLOT_ORIGIN := Vector2(100, 120)     # FUN_002b4f70: x + 40 a slot, depth 0.997
const SLOT_STEP := 40.0
const SLOT_RISE := 24.0                    # FUN_002b54b8: a new character rises 24 px as it fades in
const SLOT_FORMAT := "#c#z#A#b#Z%c"        # 0x4d7228 with 14, 0.875, 1.0, the alpha, 1, SLOT_DEPTH
const SLOT_DEPTH := 0.997999907            # the doubles 0x4d7238 / 0x4d7240, of the float 0x3f7f7cec
const SLOT_PALETTE := 14
const SLOT_SCALE := Vector2(0.875, 1.0)
const SLOT_BOX := Rect2(-20, -24, 40, 48)  # FUN_002b5248: the current slot's box, alpha 0.125 - sin(t / 30 turn) x 0.125
const SLOT_LINE := Rect2(-16, 20, 32, 3)   # each slot's underline, 0xff808080
const KEY_FORMAT := "#p#c#z#b#A#Z%c"       # 0x4d7308 with 1, 0, 0.5, 0.5, 1, the alpha, 1.75
const KEY_SCALE := 0.5
const WIDE_FORMAT := ["#Z#A#b", "#p#c#z#b"]   # 0x4d7318 / 0x4d7320 (SPACE 0.375 x 0.375, BS 0.3125 x 0.375)
const SPACE_TEXT := [0x600014e, "Space"]
const BACK_TEXT := [0x6000151, "Backspace"]
const END_TEXT := [0x6000150, "Enter"]     # at y - 16, scale 0.375 ("#p#c#Z#z#A#b", 0x4d7340)
const END_BUTTON := [0x6000156, "START BUTTON"]   # at y + 14, scale 0.375 or 136 px wide
const END_FIT := 136.0
const LABEL_SCALE := 0.375
const COMBO_TEXT := [0x6000037, "COMBO DAMAGE"]
const COMBO_AT := Vector2(64, 336)         # FUN_002b69e8: "$s#p#c#z#b#A#Z" then "#X#Y%s%d", then "#F#z" 2, 0.5, 0.5
const COMBO_FROM := 2                      # shown above 2
## The flight (FUN_002b6bd0, the key's +0x154: 1 thrown, 2 off the ceiling, 3 on the floor sliding home, 4 the hop back up).
const GRAVITY := 0.25
const FLOOR := 424.0
const RIGHT := 640.0
const TILT := 0.25                         # the sprite's turn: vx x 0.25
const HOME_NEAR := 8.0
const HOME_EASE := 30.0
const THROW := [Vector2(2, -8), Vector2(4, -2)]   # B / A: vx = +-k (r + 0.5), vy = v (r + 0.5)
const HITS := [5, 1, 2, 2]                 # FUN_002b6ed0: a press in the air counts 5 (arg 0), 1 (K), else 2
## The press effects by arg (vtables 0x4b6940 NEKeEfNo, 0x4b68d0 K, 0x4b6858 V, 0x4b67e0 H): the pieces' half size (+0x44 /
## +0x4c), their speeds (+0x54 / +0x5c), the late mark (+0x64) and the glyph's split (0 left / right, 1 top / bottom).
const EFFECTS := [[Vector2(8, 8), Vector2(0.0, -1.0), 15.0, 0], [Vector2(8, 8), Vector2(0.5, -1.0), 15.0, 1],
	[Vector2(6, 12), Vector2(0.75, -1.0), 8.0, 0], [Vector2(12, 6), Vector2(0.5, -2.0), 8.0, 1]]
const EFFECT_FRAMES := 20.0
const PIECE_FALL := 0.125                  # FUN_002b9990: vy + 0.125 a frame, alpha sin(t / 4 / 20 turn)
const PIECE_TURN := 0.125                  # piece 0's turn (r - 0.5) x 0.125 (piece 1 keeps 0)
const SPARK_END := Color(0.5, 0.375, 0.0625, 0.0)
## FUN_0027d318's table 0x4d59e0: (sub-bank, entry) of the global bank: 0 the cursor, 1 a character, 2 BS, 3 -, 4 the rejection.
const SOUNDS := [Vector2i(0, 17), Vector2i(2, 10), Vector2i(2, 5), Vector2i(0, 2), Vector2i(2, 11)]
const LINE_TYPE := 7                       # FUN_002b6ed0: FUN_0027c310(0, 7)
const LINE_TAKE := 0                       # FUN_002b7a48: FUN_0019f310 = FUN_0027c310(0, 0)
const PAD_PRESS := [Pad.B, Pad.A]   # args 2 / 3; K (0x20) and 0x80 press with arg 1
const PAD_K := 0xa0


## A key (0x160-byte tasks of class 0x4d7280 .. 0x4d72a0).
class KeyCap:
	extends RefCounted
	var index := 0
	var kind := NORMAL
	var ch := 0x20                         # +0x158
	var home := Vector2.ZERO               # +0x120
	var pos := Vector2.ZERO                # +0x110
	var vel := Vector2.ZERO                # +0x130
	var turn := 0.0                        # +0xac (the shadow's +0xfc the same)
	var pulse := 0.0                       # +0x150
	var flight := 0                        # +0x154
	var hits := 0                          # +0x156
	var up := 0                            # +0x140 .. +0x14c: the neighbours' indices
	var down := 0
	var left := 0
	var right := 0


## A press effect (NEKeEf*, FUN_002b7fd8 / FUN_002b8598) and its pieces (NaEnKFGr, vtable 0x4b67b0: the key's glyph cut in two).
class Effect:
	extends RefCounted
	var arg := 0
	var at := Vector2.ZERO                 # +0xd0
	var ch := 0x20                         # +0x120
	var timer := EFFECT_FRAMES             # +0x2c
	var late := false                      # +0x121
	var dead := false


class Pieces:
	extends RefCounted
	var pos: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO]
	var vel: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO]
	var half := Vector2.ONE
	var ch := 0x20
	var split := 0
	var turn := 0.0
	var timer := EFFECT_FRAMES             # +0x2c (+0x170 the length)
	var alpha := 0                         # the colour's alpha byte
	var dead := false


var state := WAIT                          # +0x84
var timer := WAIT_FRAMES                   # +0x2c
var fighter := 0                           # DAT_004197d0 +0x2320: the run's fighter (the blocked name's stand-in)
var blocked := Callable()                  # (name) -> bool: the word filter (none: WordFilter.shared)
var rng: GameRng
var first := true                          # +0x85
var slots := PackedInt32Array()            # INMa's NaEnInNa +0x60: the characters (0 NUL)
var slot_pulse := PackedFloat32Array()     # their +0x2c
var cur := 0                               # INMa +0x58: the current slot
var blink := CYCLE                         # INMa +0x2c
var keys: Array[KeyCap] = []                  # KeMa's children (empty until the second frame)
var cursor := 0                            # KeMa +0xc0: the key under it
var cycle := CYCLE                         # KeMa +0x2c
var press_pulse := 0.0                     # KeMa +200
var clock := SecTimer.new(TIMER_AT, TIMER_SECONDS)   # the timer task (stopped until the first frame)
var effects: Array[Effect] = []
var pieces: Array[Pieces] = []
var sounds: Array[Vector2i] = []           # this frame's (sub-bank, entry) key-ons
var lines: Array[int] = []                 # this frame's sub-bank 0 entries (FUN_0027c310)
var fade := false                          # the first frame asked for the fade from black
var sprites := []                          # the last `draws`' sprites for the view


func _init(fighter_id := 0, r: GameRng = null) -> void:
	fighter = fighter_id
	rng = r if r else GameRng.new()
	clock.paused = true


## One frame with the side's pad: its new bits `pressed`, held bits `held` and repeat word `rep` (FUN_001307a0); NameEntr's own
## update waits while the screen dims (`dim`, FUN_001a60c8), its children run.
func step(pressed: int, held := 0, rep := 0, dim := false) -> void:
	sounds.clear()
	lines.clear()
	fade = false
	if not dim:
		_update(pressed, held, rep)
	clock.step()                                       # the timer task (FUN_002d9188)
	if not slots.is_empty():
		if state != REJECTED:                          # INMa (FUN_002b5190) and its slots (FUN_002b5490)
			blink = blink - 1.0 if blink > 0.0 else blink + CYCLE
		for i in LENGTH:
			if slot_pulse[i] > 0.0:
				slot_pulse[i] -= 1.0
	if not keys.is_empty():
		if state != REJECTED:                          # KeMa (FUN_002b6980)
			cycle = cycle - 1.0 if cycle > 0.0 else CYCLE
			press_pulse = maxf(press_pulse - 1.0, 0.0)
		for k in keys:
			_key_update(k)
	for e in effects:
		_effect_update(e)
	for p in pieces:
		_pieces_update(p)
	effects = effects.filter(func(e: Effect) -> bool: return not e.dead)
	pieces = pieces.filter(func(p: Pieces) -> bool: return not p.dead)


## FUN_002b38b8 (its screen's load and the gates +0x90 .. +0x9c taken as done [L]).
func _update(pressed: int, held: int, rep: int) -> void:
	if first:                                          # the fade, the frame and the background, the timer on
		first = false
		fade = true
		clock.paused = false
	if slots.is_empty():                               # INMa (FUN_002b4f70), the frame's end
		slots.resize(LENGTH)
		slots.fill(0x20)
		slot_pulse.resize(LENGTH)
		slot_pulse.fill(0.0)
		cur = 0
		blink = CYCLE
		return
	if keys.is_empty():
		_make_keys()
	match state:
		WAIT:
			timer -= 1.0
			if timer < 0.0:
				state = INPUT
			return
		CLOSING, DONE:
			if state == CLOSING:
				timer -= 1.0
				if timer < 0.0:
					state = DONE
			clock.paused = true
			return
		REJECTED:
			return
	timer = maxf(timer - 1.0, 0.0)
	_input(pressed, held, rep)


## State 1's pad (FUN_002b38b8).
func _input(pressed: int, held: int, rep: int) -> void:
	var done := false
	if held & Pad.G:
		for i in PAD_PRESS.size():
			if pressed & PAD_PRESS[i]:
				_throw(keys[cursor], i)
				done = true
				break
	else:
		for i in PAD_PRESS.size():
			if pressed & PAD_PRESS[i]:
				press_pulse = PULSE
				_press(keys[cursor], i + 2)
				done = true
	if pressed & PAD_K:
		done = true
		press_pulse = PULSE
		_press(keys[cursor], 1)
	if not done:
		if clock.seconds == 0:
			_press(keys[END_KEY], 0)
		elif rep & Pad.G:
			_press(keys[BACK_KEY], 0)
		elif pressed & Pad.START:
			_press(keys[END_KEY], 0)
	_move(rep)


## Held G with B (`i` 0) or A (1): the key under the cursor flies off (FUN_00154740's side, FUN_00154d30 twice), unless it is
## already sliding home.
func _throw(k: KeyCap, i: int) -> void:
	var side := rng.rand() & 1
	var r := rng.libc_float() + 0.5
	var vx: float = r * THROW[i].x * (1.0 if side == 0 else -1.0)
	var vy: float = (rng.libc_float() + 0.5) * THROW[i].y
	if k.flight < 2:
		k.flight = 1
		k.vel = Vector2(vx, vy)


## The repeat word's directions: the vertical move first, then the horizontal one, sound 0 once.
func _move(rep: int) -> void:
	var v := 0
	if rep & Pad.UP:
		v = -1
	elif rep & Pad.DOWN:
		v = 1
	var h := 0
	if rep & Pad.LEFT:
		h = -1
	elif rep & Pad.RIGHT:
		h = 1
	if v == 0 and h == 0:
		return
	_sound(0)
	var k := keys[cursor]
	if v != 0:
		cursor = k.up if v < 0 else k.down
		k = keys[cursor]
	if h != 0:
		cursor = k.left if h < 0 else k.right


## A key's press (vtable +0x2c) with `arg` (0 Start / BS / END, 1 K, 2 B, 3 A).
func _press(k: KeyCap, arg: int) -> void:
	match k.kind:
		NORMAL:                                        # FUN_002b6ed0
			_line(LINE_TYPE)
			_write(k.ch)
			_sound(1)
			_effect(k, arg)
			k.pulse = PRESS
			if k.flight == 1:
				k.hits += HITS[arg]
		SPACE:                                         # FUN_00385bf0
			_sound(1)
			_write(0x20)
			k.pulse = PRESS
		BACK:                                          # FUN_00386010
			if cur > 0:
				_sound(2)
				if slots[cur] == 0x20 or slots[cur] == 0:
					cur -= 1
				slots[cur] = 0x20
				slot_pulse[cur] = PULSE
			k.pulse = PRESS
		END:                                           # FUN_002b7a48
			_end()
			k.pulse = PRESS


## The current slot takes `c` (its pulse 10) and the next one becomes current (the last one stays).
func _write(c: int) -> void:
	slots[cur] = c
	slot_pulse[cur] = PULSE
	if cur < LENGTH - 1:
		cur += 1


## FUN_002b7a48: the name cut after its last non-blank, accepted (no callback); a blocked one becomes the fighter's, padded
## with NULs into the slots (the current slot the first NUL, else the last); sub-bank 0's entry 0; state 3 for 60 frames.
func _end() -> void:
	var filter := blocked if blocked.is_valid() else WordFilter.shared().blocked
	if filter.call(_buffer()):
		var n := NameEntry.fallback_name(fighter)
		var set_cur := false
		for i in LENGTH:
			slots[i] = n.unicode_at(i) if i < n.length() else 0
			slot_pulse[i] = PULSE
			if not set_cur and (slots[i] == 0 or i == LENGTH - 1):
				cur = i
				set_cur = true
	_line(LINE_TAKE)
	timer = CLOSE_FRAMES
	state = CLOSING


## The name as the END key builds it: the slots up to the first NUL, cut after the last non-blank when the last slot is blank.
func _buffer() -> String:
	var s := ""
	for c in slots:
		if c == 0:
			break
		s += char(c)
	if s.length() == LENGTH and s[LENGTH - 1] != " ":
		return s
	var end := s.length()
	for i in range(LENGTH - 2, -1, -1):
		if i < s.length() and s[i] != " ":
			end = i + 1
			break
	return s.substr(0, end)


func _sound(n: int) -> void:
	sounds.append(SOUNDS[n])


func _line(n: int) -> void:
	lines.append(n)


## FUN_002b46f0's test: the name is taken.
func taken() -> bool:
	return state == DONE


## FUN_002b46f0's copy: the slots' characters with the trailing blanks and NULs cut.
func name() -> String:
	var n := ""
	for c in slots:
		n += char(c) if c != 0 else " "
	return n.rstrip(" ")


## KeMa's init (FUN_002b5578): 4 rows of 12 keys, the wide ones 72 px further, the END key twice; the neighbours wrap round the
## rows and columns, but for key 35's down (SPACE) and key 47's up (BS).
func _make_keys() -> void:
	var y := KEY_ORIGIN.y
	for row in ROWS:
		var x := KEY_ORIGIN.x
		for col in COLS:
			var k := KeyCap.new()
			k.index = row * COLS + col
			k.ch = CHARS.unicode_at(k.index)
			k.kind = NORMAL
			var at := Vector2(x, y)
			if col == COLS - 1:
				x += WIDE_GAP
				k.kind = [SPACE, BACK, END, END][row]
				at = Vector2(x, y + (END_SHIFT[row - 2] if row >= 2 else 0.0))
			k.home = at
			k.pos = at
			keys.append(k)
			x += KEY_HALF[k.kind].x * 2.0 + KEY_GAP
		y += ROW_STEP
	for row in ROWS:
		for col in COLS:
			var k := keys[row * COLS + col]
			k.up = posmod(row - 1, ROWS) * COLS + col
			k.down = posmod(row + 1, ROWS) * COLS + col
			k.left = row * COLS + posmod(col - 1, COLS)
			k.right = row * COLS + posmod(col + 1, COLS)
	keys[END_KEY].down = SPACE_KEY
	keys[END_LOW].up = BACK_KEY
	cursor = 0
	cycle = CYCLE
	press_pulse = 0.0


## A key's update: FUN_002b6bd0 (a normal key: the pulse and the flight), FUN_002b7530 / 72f0 / 7778 / 7d58 (the wide ones: the
## pulse and an ease home by a 30th a frame).
func _key_update(k: KeyCap) -> void:
	k.pulse = maxf(k.pulse - 1.0, 0.0)
	if k.kind != NORMAL:
		k.vel = (k.home - k.pos) / HOME_EASE
		k.pos += k.vel
		return
	match k.flight:
		1, 2:
			k.vel.y += GRAVITY
			k.turn = k.vel.x * TILT
			k.pos += k.vel
			if k.pos.y > FLOOR:
				k.pos.y = FLOOR
				k.flight = 3
				k.vel.y = 0.0
			elif k.flight == 1 and k.pos.y < 0.0:
				k.pos.y = 0.0
				k.flight = 2
				k.vel.y = -k.vel.y
			if k.pos.x < 0.0:
				k.pos.x = 0.0
				k.vel.x = -k.vel.x
			elif k.pos.x > RIGHT:
				k.pos.x = RIGHT
				k.vel.x = -k.vel.x
		3:
			k.pos.x += k.vel.x
			k.turn = k.vel.x * TILT
			var d := k.home.x - k.pos.x
			if absf(d) >= HOME_NEAR:
				k.vel.x = d / HOME_EASE
			else:
				k.flight = 4
				k.pos.x = k.home.x
				k.turn = 0.0
				k.vel.x = 0.0
				k.vel.y = -sqrt(absf((k.home.y - k.pos.y) * 0.5))   # the EE's sqrt.s takes |x|: a hop up to the home row
		4:
			var vy := k.vel.y
			k.pos.y += vy
			if absf(k.home.y - k.pos.y) < 1.0 and vy > 0.0:
				k.pos.y = k.home.y
				k.hits = 0
				k.flight = 0
			k.vel.y = vy + GRAVITY


## A normal key's press effect by `arg` (FUN_002b7fd8: the timer 20, the pieces' places and speeds (+0x2c), their UVs (+0x34)
## and the pieces' task FUN_002b8380 unless the character is a blank).
func _effect(k: KeyCap, arg: int) -> void:
	var e := Effect.new()
	e.arg = arg
	e.at = k.pos
	e.ch = k.ch
	effects.append(e)
	var t: Array = EFFECTS[arg]
	var half: Vector2 = t[0]
	var speed: Vector2 = t[1]
	var p := Pieces.new()
	p.half = half
	p.ch = k.ch
	p.split = t[3]
	var x := e.at.x
	var y := e.at.y
	match arg:
		0:                                             # FUN_002b8060
			var cx := x + (rng.libc_float() - 0.5) * half.x
			var cy := y + (rng.libc_float() - 0.5) * 2.0 * half.y
			p.pos = [Vector2(cx - half.x, cy), Vector2(cx + half.x, cy + (rng.libc_float() - 0.5) * 0.5 * half.y)]
			for i in 2:
				var r := rng.libc_float() + 0.5
				p.vel[i] = Vector2(float(2 * i - 1) * r * speed.x, speed.y)
		1:                                             # FUN_002b8620
			var cx := x - (rng.libc_float() + 0.5) * half.x
			var cy := y + (rng.libc_float() - 0.5) * half.y
			p.pos = [Vector2(cx, cy - half.y), Vector2(cx + (rng.libc_float() - 0.5) * 0.5 * half.x, cy + half.y)]
			var vx := -(speed.x * rng.libc_float())
			p.vel = [Vector2(vx, speed.y), Vector2(vx, speed.y)]
		2:                                             # FUN_002b8ac8
			p.pos = [Vector2(x - half.x, y), Vector2(x + half.x, y)]
			var r1 := rng.libc_float()
			var r2 := rng.libc_float()
			p.vel = [Vector2(-(r1 + 0.5) * speed.x, r2 * speed.y), Vector2((r1 + 0.5) * speed.x, (r2 - 1.0) * speed.y)]
		3:                                             # FUN_002b9230
			p.pos = [Vector2(x, y - half.y), Vector2(x, y + half.y)]
			for i in 2:
				var vx := rng.libc_float() * speed.x
				p.vel[i] = Vector2(vx, float(1 - i) * (rng.libc_float() + 0.5) * speed.y)
	if k.ch != 0x20:
		p.turn = (rng.libc_float() - 0.5) * PIECE_TURN
		pieces.append(p)


## FUN_002b8598: the timer down, the end at 0, the late mark.
func _effect_update(e: Effect) -> void:
	e.timer -= 1.0
	if e.timer <= 0.0:
		e.timer = 0.0
		e.dead = true
	if not e.late and e.timer < float(EFFECTS[e.arg][2]):
		e.late = true


## FUN_002b9990: the timer down (the end at 0), the alpha sin(t / 4 / 20 turn) x 255, each piece falls 0.125 more a frame.
func _pieces_update(p: Pieces) -> void:
	p.timer -= 1.0
	if p.timer <= 0.0:
		p.timer = 0.0
		p.dead = true
	p.alpha = int(sin(TAU * p.timer * 0.25 / EFFECT_FRAMES) * 255.0)
	for i in 2:
		p.vel[i].y += PIECE_FALL
		p.pos[i] += p.vel[i]


## The frame's draws on the font `sf`, in the scheduler's order: `sprites` (kept for the view: {sheet, index, at, half, colour,
## turn, wide: the widened art} and the glyph halves {sheet SHEET_FONT, uv}) and the returned BattleText draws (the triangles, the boxes and the texts).
func draws(sf: SysFont) -> Array:
	sprites = []
	var out := []
	sprites.append(_sprite(SHEET_ENTRY, BACKGROUND, 0xffffffff).merged({wide = true}))
	sprites.append(_sprite(SHEET_ENTRY, FRAME, 0xffffffff))
	sprites.append(_sprite(SHEET_RESULTS, ORNAMENT, 0xffffffff))
	var st := SysFont.State.new()
	out.append_array(clock.draws(sf, st))              # the timer (FUN_002d91d8)
	if not slots.is_empty():
		_slots_draws(sf, st, out)
	if not keys.is_empty():
		_keys_draws(sf, st, out)
	for e in effects:
		_effect_draws(e, out)
	for p in pieces:
		for i in 2:
			sprites.append({sheet = SHEET_FONT, at = p.pos[i], half = p.half, uv = _half_uv(sf, p.ch, p.split, i),
				colour = _gs_colour((p.alpha << 24) | 0xffffff), turn = p.turn if i == 0 else 0.0})
	return out


## INMa (FUN_002b5248): the current slot's box and the current key's character in it, both at the blink's alpha, the
## underlines; then each slot's character (FUN_002b54b8), rising 24 px as it fades in.
func _slots_draws(sf: SysFont, st: SysFont.State, out: Array) -> void:
	var a := 0.125 - sin(TAU * blink / CYCLE) * 0.125
	var at := _slot_at(cur)
	if not keys.is_empty():
		_box(out, Rect2(at + SLOT_BOX.position, SLOT_BOX.size), (int(a * 255.0) << 24) | 0x808080)
		_text(out, sf.centred(st, at, SLOT_FORMAT, [SLOT_PALETTE, SLOT_SCALE.x, SLOT_SCALE.y, a, 1, SLOT_DEPTH,
			keys[cursor].ch]))
	for i in LENGTH:
		var u := _slot_at(i)
		_box(out, Rect2(u + SLOT_LINE.position, SLOT_LINE.size), 0xff808080)
	for i in LENGTH:
		var t := slot_pulse[i] / PULSE
		_text(out, sf.centred(st, _slot_at(i) - Vector2(0, t * SLOT_RISE), SLOT_FORMAT, [SLOT_PALETTE, SLOT_SCALE.x,
			SLOT_SCALE.y, 1.0 - t, 1, SLOT_DEPTH, slots[i]]))


## KeMa (FUN_002b69e8: the cursor over the current key, its COMBO DAMAGE) and the keys (their two sprites, FUN_002b7190 / 73c8 /
## 7608 / 7850: the character or the labels, fading back in after a press; the plate's grey (1 - sin(t / 2 turn) / 4) x 255).
## The press pulse's alpha 1 - sin(t / 2 turn) goes to the cursor record's +0x2c, which the packed colour's draw does not read:
## only COMBO DAMAGE fades with it.  The sprites of one depth draw last-queued first [L]: the shadows, the keys from the last,
## the cursor (queued before its keys) over them.
func _keys_draws(sf: SysFont, st: SysFont.State, out: Array) -> void:
	var k := keys[cursor]
	var swell := sin(TAU * cycle / CYCLE * 0.5) * CURSOR_SWELL
	var alpha := 1.0 - sin(TAU * press_pulse / PULSE * 0.5)
	var cursor_sprite := {sheet = SHEET_ENTRY, index = KEY_SPRITE[k.kind], at = k.pos,
		half = (KEY_HALF[k.kind] * 2.0 + Vector2.ONE * swell) * 0.5, colour = _gs_colour(CURSOR_COLOUR), turn = k.turn}
	if k.hits > COMBO_FROM:
		_text(out, sf.apply(st, "$s#p#c#z#b#A#Z", [1, 0, 1.0, 1.0, 1, alpha, 1.75]))
		_text(out, sf.apply(st, "#X#Y%s%d", [COMBO_AT.x, COMBO_AT.y, _t(COMBO_TEXT), k.hits]))
		_text(out, sf.apply(st, "#F#z", [2, KEY_SCALE, KEY_SCALE]))
	for i in range(keys.size() - 1, -1, -1):
		var key := keys[i]
		sprites.append({sheet = SHEET_ENTRY, index = KEY_SPRITE[key.kind], at = key.pos + KEY_SHADOW, half = KEY_HALF[key.kind],
			colour = _gs_colour(SHADOW_COLOUR), turn = key.turn, shadow = true})
	for i in range(keys.size() - 1, -1, -1):
		var key := keys[i]
		var g := int((1.0 - sin(TAU * key.pulse / PRESS * 0.5) * 0.25) * 255.0) & 0xff
		sprites.append({sheet = SHEET_ENTRY, index = KEY_SPRITE[key.kind], at = key.pos, half = KEY_HALF[key.kind],
			colour = _gs_colour(0xff000000 | g << 16 | g << 8 | g), turn = key.turn})
	for key in keys:
		var t := key.pulse / PRESS
		match key.kind:
			NORMAL:
				_text(out, sf.centred(st, key.pos, KEY_FORMAT, [1, 0, KEY_SCALE, KEY_SCALE, 1, 1.0 - t, 1.75, key.ch]))
			SPACE, BACK:
				_text(out, sf.apply(st, WIDE_FORMAT[0], [0.99899995, 1.0 - t, 1]))
				var sx := LABEL_SCALE if key.kind == SPACE else 0.3125
				_text(out, sf.apply(st, WIDE_FORMAT[1], [1, 0, sx, LABEL_SCALE, 1]))
				_text(out, sf.centred(st, key.pos, _t(SPACE_TEXT if key.kind == SPACE else BACK_TEXT)))
			END:
				_text(out, sf.apply(st, "#p#c#Z#z#A#b", [1, 0, 0.99899995, LABEL_SCALE, LABEL_SCALE, 1.0 - t, 1]))
				_text(out, sf.centred(st, key.pos + Vector2(0, -16), _t(END_TEXT)))
				var button := _t(END_BUTTON)
				var w := sf.advance(st, button).x
				var s := LABEL_SCALE * END_FIT / w if w > END_FIT else LABEL_SCALE
				_text(out, sf.apply(st, "#z", [s, LABEL_SCALE]))
				_text(out, sf.centred(st, key.pos + Vector2(0, 14), button))
	sprites.append(cursor_sprite)


## The press effects' triangles (FUN_00124bb8, blend 0x44): K's wedge (FUN_002b8920), V's and H's blade and its sparks before the
## late mark (FUN_002b8d88 / FUN_002b94d8, the sparks FUN_002b8ff0 / FUN_002b9740 at three random angles).
func _effect_draws(e: Effect, out: Array) -> void:
	var t := e.timer / EFFECT_FRAMES
	var x := e.at.x
	var y := e.at.y
	var lit := Color(1, 1, 1, t)
	var none := Color(1, 1, 1, 0)
	match e.arg:
		1:
			var a := t * 8.0 - 8.0
			var b := t * 32.0 + 1.0
			var p0 := Vector2(x + a, y - t * 4.0)
			var p1 := Vector2(x + a, y + t * 4.0)
			var p2 := Vector2(x + b, y - 16.0)
			var p3 := Vector2(x + b, y + 16.0)
			_tri(out, [p0, p2, p3], [lit, none, none])
			_tri(out, [p0, p3, p1], [lit, none, lit])
		2, 3:
			var late_at: float = EFFECTS[e.arg][2]
			var s := 0.0
			var along := 0.0
			if not e.late:
				s = (e.timer - late_at) / (EFFECT_FRAMES - late_at)
				along = (1.0 - s) * 16.0 - (32.0 if e.arg == 2 else 28.0)
				_sparks(e, s, out)
			else:
				along = (1.0 - e.timer / late_at) * 64.0
			if e.arg == 2:
				var c := Vector2(x, y + along)
				for tip in [c + Vector2(0, -64), c + Vector2(0, 32)]:
					_tri(out, [tip, c + Vector2(-2.5, 0), c + Vector2(2.5, 0)], [none, lit, lit])
			else:
				var c := Vector2(x + along, y)
				for tip in [c + Vector2(-64, 0), c + Vector2(32, 0)]:
					_tri(out, [tip, c + Vector2(0, -2.5), c + Vector2(0, 2.5)], [none, lit, lit])


func _sparks(e: Effect, s: float, out: Array) -> void:
	var lit := Color(1, 1, 1, s)
	var base := e.at + (Vector2(0, (1.0 - s) * 24.0 - 16.0) if e.arg == 2 else Vector2((1.0 - s) * 20.0 - 16.0, 0))
	for _i in 3:
		var turn := rng.libc_float()
		var sn := sin(TAU * turn)
		var cs := absf(cos(TAU * turn))
		if e.arg == 2:
			var pa := base + Vector2(cs * 3.0, -sn * 3.0)
			var pb := base + Vector2(-cs * 2.0, sn * 2.0)
			for k in [1.0, -1.0]:
				_tri(out, [pb, pa, base + Vector2(k * sn * 32.0, -cs * 64.0)], [lit, lit, SPARK_END])
		else:
			var pa := base + Vector2(-sn * 3.0, cs * 3.0)
			var pb := base + Vector2(sn * 2.0, -cs * 2.0)
			for k in [1.0, -1.0]:
				_tri(out, [pb, pa, base + Vector2(-cs * 64.0, k * sn * 32.0)], [lit, lit, SPARK_END])


static func _slot_at(i: int) -> Vector2:
	return SLOT_ORIGIN + Vector2(SLOT_STEP * i, 0)


## The large font's glyph rectangle of `c` (DAT_00392fd0 = the UV table of font 2), its half `i` along `split`.
static func _half_uv(sf: SysFont, c: int, split: int, i: int) -> Rect2:
	var r := sf.glyph_rect(SysFont.LARGE, c)
	if split == 0:
		return Rect2(r.position + Vector2(r.size.x * 0.5 * i, 0), Vector2(r.size.x * 0.5, r.size.y))
	return Rect2(r.position + Vector2(0, r.size.y * 0.5 * i), Vector2(r.size.x, r.size.y * 0.5))


func _sprite(sheet: int, s: Array, colour: int) -> Dictionary:
	return {sheet = sheet, index = s[0], at = s[1], half = s[2], colour = _gs_colour(colour), turn = 0.0}


## A sprite record's packed ABGR colour (+0x20, its flags +0x4a & 6 clear) as the modulate: FUN_001106c0 sends each byte as
## ((b + 1) x the global factor DAT_00398408 +0x390) >> 8, the factor 0x80 [L] making 0xff the GS's 1.0.
static func _gs_colour(w: int) -> Color:
	return Color(((w & 0xff) + 1) / 256.0, (((w >> 8) & 0xff) + 1) / 256.0, (((w >> 16) & 0xff) + 1) / 256.0,
		(((w >> 24) & 0xff) + 1) / 256.0)


## FUN_001234e0's colour of an untextured box: the colour bytes as they are, the alpha (a + 1) >> 1 (the GS's 0x80 opaque).
static func _box_colour(w: int) -> Color:
	return Color((w & 0xff) / 255.0, ((w >> 8) & 0xff) / 255.0, ((w >> 16) & 0xff) / 255.0, (((w >> 24) & 0xff) + 1) / 256.0)


static func _t(t: Array) -> String:
	return TextBank.shared().text(t[0], t[1])


static func _text(out: Array, runs: Array) -> void:
	for r in runs:
		out.append({text = r})


static func _tri(out: Array, pts: Array, cols: Array) -> void:
	out.append({tri = {points = PackedVector2Array(pts), colors = PackedColorArray(cols), blend = SysFont.BLEND_MIX}})


## FUN_001234e0's box (blend 0x44) as two triangles of the packed colour.
static func _box(out: Array, r: Rect2, colour: int) -> void:
	var c := _box_colour(colour)
	var pts := [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]
	_tri(out, [pts[0], pts[1], pts[2]], [c, c, c])
	_tri(out, [pts[0], pts[2], pts[3]], [c, c, c])
