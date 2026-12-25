class_name NameEntry
extends RefCounted
## The ranking name entry (FUN_001a2750, armed by FUN_001a3010; docs/03-engine-and-game-flow.md 2.4.1 "The ranking name entry";
## B03 addresses): an overlay of the player's fighter (+0x2344 .. +0x5240) that shows ENTER YOUR NAME and the list it ranks in,
## takes up to ten characters from the pad, and shows the name for 240 frames.  The owner steps it once a frame with the side's
## pad, writes the rows on the frame `step` reports the name taken (FUN_001a3078) and waits until `active` is false.
## The word filter FUN_00205378 is WordFilter (`blocked`, the shared one by default); the cursor, delete and take sounds
## (FUN_0019f3a0 / FUN_0019f368 / FUN_0019f330: the global bank's sub-bank 0 entries) come out in `lines`, the overlay's draws in `runs`.

enum { INTRO, ENTRY, SHOWN }               # +0x521c
const LENGTH := 10                         # +0x5240's characters
## The character set (pointers 0x421c08): `_` stands for the space it writes, 0x2c is a font glyph (0x0f), DEL and END are glyphs
## 0x9f / 0x8f.
const CHARS := ["_", "A", "B", "C", "D", "E", "F", "G", "H", "I", "J", "K", "L", "M", "N", "O", "P", "Q", "R", "S", "T", "U", "V",
	"W", "X", "Y", "Z", "&", "!", "?", ".", "-", ":", "'", "1", "2", "3", "4", "5", "6", "7", "8", "9", "0", "\u000f", "DEL", "END"]
const SPACE := 0                           # written as " " (0x4c1940)
const FIRST := 1                           # the cursor after a taken character: A
const DEL := 0x2d
const END := 0x2e
const INTRO_LAST := 0x81                   # the intro's frame that starts the entry
const SHOWN_LAST := 0xf1                   # the shown name's frame that ends it
const SECONDS := 60                        # +0x522c
const TICKS := 60                          # +0x5230
const TIMEOUT_TICKS := 5                   # +0x5230 once the count ran out
const REPEAT_DELAY := -10                  # +0x5238 at a press; each held frame adds one, above REPEAT_MAX it steps again
const REPEAT_MAX := 5
const PLACE_MAX := 9                       # FUN_001a3010: min(place, 9)
const PLACES := [" 1ST", " 2ND", " 3RD", " 4TH", " 5TH", " 6TH", " 7TH", " 8TH", " 9TH", "10TH", "11TH", "12TH"]
const MASK_MODE := 1                       # a place in the mode's own list (FUN_001a3078 -> DAT_0041a098)
const MASK_VS := 2                         # a VS place (DAT_0041a09c)
## DAT_00421d20[mask x 4 + (frame & 0x60) >> 5]: 1 ENTER YOUR NAME, 2 the mode's list, 3 VS.
const BANNER_ORDER := [[0, 0, 0, 0], [1, 2, 1, 2], [1, 3, 1, 3], [1, 2, 1, 3]]
const ENTER := "ENTER YOUR NAME"
const VS_RANK := "VS RANK IN"
## The mode's list by DAT_0041971e (2 / 4 / 6 are console leftovers).
const MODE_RANK := {1: "STANDARD RANK IN", 2: "TIME ATTACK RANK IN", 4: "TEAM BATTLE RANK IN", 6: "SURVIVAL RANK IN",
	0x1b: "LEGEND RANK IN"}
const BLINK := 0x10                        # the banner and the shown name show while frame & 0x10
const UNDERLINE := "     __________    "   # 0x4c1978: the second line, 2 pixels under the name's
const START := "$s$P0"                     # 0x4c18a0: the small font, fixed pitch
const BANNER_CODE := "$P1"                 # 0x4c1288: the intro's label, proportional, after `#C` (0x4c18a8)
const LINE_FMT := "#C$P0%4s$P0#C%s#C%s%s#C%02d"   # 0x4c1958: the place, the name, the cursor's character, blanks, the seconds
const SHOWN_FMT := "#C$P0%4s$P0#C%s   "    # 0x4c1990
const BLANKS := "          "               # *0x421d18: FUN_001a26f8(n) points n into it (10 - n blanks)
const UNDER_Y := 2.0
const GREEN := 0xff00ff00                  # the colour words (red in the low byte)
const WHITE := 0xffffffff
const RED := 0xff0000ff                    # the cursor's character, white while the vsync count & 2
const YELLOW := 0xff00ffff                 # the intro's label while frame & 2, else cyan
const CYAN := 0xffffff00
const CURSOR_BLINK := 2
const FLIP := 2
## The glyphs drawn for the characters (0x421c08's strings): 0x2c, DEL and END are the font's codes 0x0f, 0x9f and 0x8f.
const GLYPH := {0x2c: "\u000f", 0x2d: "\u009f", 0x2e: "\u008f"}
## The global bank's sub-bank 0 entries (FUN_0027c310(0, n)) by side: FUN_0019f3a0 the cursor moved (line 1 in the mode select, scene 7),
## FUN_0019f368 DEL, FUN_0019f330 a character or END.
const LINE_MOVE := [7, 10]
const LINE_MOVE_MENU := 1
const MENU_SCENE := 7
const LINE_DEL := [9, 0xc]
const LINE_TAKE := [8, 0xb]
const MINA := 2                            # FUN_001a2750: fighter 2's fallback name is a literal of its own (ten letters)

const PAD_UP := 0x2000
const PAD_DOWN := 0x1000
const PAD_G := 0x40
const PAD_START := 0x8000
const PAD_TAKE := 0x3a0

var mask := 0                              # +0x2344: > 0 while it runs, -1 once done
var place := 0                             # +0x5214
var fighter := 0                           # +0x5218: the fighter whose name replaces a blocked one
var mode := 1                              # DAT_0041971e
var state := INTRO
var frame := 0                             # +0x5220
var index := 0                             # +0x5224: the character under the cursor
var shown_char := FIRST                    # the character drawn at the cursor this frame
var name := ""                             # +0x5240
var seconds := SECONDS
var ticks := TICKS
var repeat_dir := 0                        # +0x5234
var repeat := 0                            # +0x5238
var blocked := Callable()                  # (name) -> bool: the word filter (none: WordFilter.shared)
var side := 0                              # +0x22c0: the side of the lines
var scene := 0                             # DAT_0041a708 at the step (the cursor's line in the mode select)
var lines: Array[int] = []                 # the sub-bank 0 entries asked for this frame
var drawn := -1                            # the state the frame draws (-1 none: the name taken this frame) and its frame
var drawn_frame := 0


## FUN_001a3010: armed with the lists it ranks in (MASK_*), the place (0-based) and the fighter.
func arm(m: int, p: int, id: int, game_mode := 1) -> void:
	mask = m
	place = mini(p, PLACE_MAX)
	fighter = id
	mode = game_mode
	name = ""
	state = INTRO
	frame = 0
	index = 0                                          # (FIRST with the entry's start)
	shown_char = FIRST
	seconds = SECONDS
	ticks = TICKS
	repeat_dir = 0
	repeat = 0


## FUN_001a2708: it still runs.
func active() -> bool:
	return mask > 0


## One frame with the side's new (`pressed`) and held pad bits; true on the frame the name is taken (the owner writes the rows).
func step(pressed: int, held: int) -> bool:
	lines.clear()
	drawn = -1
	if mask <= 0:
		return false
	var taken := false
	drawn = state
	drawn_frame = frame
	match state:
		INTRO:
			if frame >= INTRO_LAST:
				state = ENTRY
				index = FIRST
				frame = 0
		ENTRY:
			taken = _entry(pressed, held)
			if taken:
				drawn = -1
		SHOWN:
			if frame >= SHOWN_LAST:
				mask = -1
	frame += 1
	return taken


func _entry(pressed: int, held: int) -> bool:
	var steps := 0
	if pressed & PAD_UP:
		repeat_dir = PAD_UP
		steps = PAD_UP
		repeat = REPEAT_DELAY
	if pressed & PAD_DOWN:
		repeat_dir = PAD_DOWN
		steps = PAD_DOWN
		repeat = REPEAT_DELAY
	if held & repeat_dir:
		repeat += 1
		if repeat > REPEAT_MAX:
			repeat = 0
			steps |= repeat_dir
	var was := index
	if steps & PAD_DOWN:
		index += 1
	if steps & PAD_UP:
		index -= 1
	if index != was:
		lines.append(LINE_MOVE_MENU if scene == MENU_SCENE else LINE_MOVE[side & 1])
	var lowest := DEL if name.length() == LENGTH else 0
	if index < lowest:
		index = END
	var ch := index
	if index > END:
		index = lowest
		ch = lowest
	ticks -= 1
	if ticks < 0:
		seconds -= 1
		if seconds < 0:                                   # the count ran out: END
			seconds = 0
			ticks = TIMEOUT_TICKS
			pressed = PAD_TAKE
			ch = END
		else:
			ticks = TICKS
	var del := pressed & PAD_G
	if pressed & PAD_START:
		ch = END
		pressed = PAD_TAKE
		del = 0
	pressed &= PAD_TAKE
	if del:
		ch = DEL
		pressed = PAD_TAKE
	shown_char = ch
	if pressed == 0:
		return false
	if ch == DEL:                                         # FUN_001a26d8
		if not name.is_empty():
			name = name.left(-1)
		lines.append(LINE_DEL[side & 1])
		return false
	if ch == END:
		_end()
		lines.append(LINE_TAKE[side & 1])
		return true
	name += " " if ch == SPACE else CHARS[ch]
	index = FIRST
	lines.append(LINE_TAKE[side & 1])
	return false


## END: the name padded to ten characters (FUN_001a26f8), a blocked one replaced by the fighter's name, then shown.
func _end() -> void:
	frame = 0
	state = SHOWN
	name = _pad(name)
	var filter := blocked if blocked.is_valid() else WordFilter.shared().blocked
	if filter.call(name):
		name = _pad(fallback_name(fighter))


## FUN_001a2750's literal for fighter 2 (TextBank.mina: the executable's), else its name.
static func mina_name() -> String:
	var n := TextBank.shared().mina()
	return n if n != "" else Roster.name_of(MINA)


## The name a blocked entry falls back to: the fighter's name in capitals, fighter 2's literal (FUN_001a2750).
static func fallback_name(fighter: int) -> String:
	return mina_name() if fighter == MINA else Roster.name_of(fighter)


static func _pad(s: String) -> String:
	return s.left(LENGTH) + " ".repeat(maxi(LENGTH - s.length(), 0))


## FUN_001a2750's draw of the frame `step` ran (`drawn`), centred on the side's anchor `at` (+0x2350 / +0x2354) in the system font
## on the state `st` (`START` first; the game leaves the rest of the text state as it stands [L: the port starts it reset]):
## the intro's label while frame & 0x10 (yellow / cyan by frame & 2, proportional), the entry's line (green place, white name,
## the cursor's character red or white by the vsync count `ticks` & 2, the blanks, white seconds) or the shown name's (while frame
## & 0x10), each over the underline 2 pixels lower.  Nothing on the frame the name is taken.
func runs(f: SysFont, st: SysFont.State, at: Vector2, ticks: int) -> Array:
	if drawn < 0 or f == null or not f.ok:
		return []
	var out := f.apply(st, START)
	match drawn:
		INTRO:
			if drawn_frame & BLINK:
				out += f.apply(st, "#C", [YELLOW if drawn_frame & FLIP else CYAN])
				out += f.apply(st, BANNER_CODE)
				out += f.centred(st, at, _label(drawn_frame))
		ENTRY:
			var cursor := WHITE if ticks & CURSOR_BLINK else RED
			out += f.centred(st, at, LINE_FMT, [GREEN, PLACES[place], WHITE, name, cursor, glyph(shown_char),
				BLANKS.substr(mini(name.length(), LENGTH)), WHITE, seconds])
			out += f.centred(st, at + Vector2(0, UNDER_Y), UNDERLINE)
		SHOWN:
			if drawn_frame & BLINK:
				out += f.centred(st, at, SHOWN_FMT, [GREEN, PLACES[place], WHITE, name])
			out += f.centred(st, at + Vector2(0, UNDER_Y), UNDERLINE)
	return out


## The string 0x421c08 draws for character `c`.
static func glyph(c: int) -> String:
	return GLYPH.get(c, CHARS[c])


## DAT_00421d20[mask x 4 + (frame & 0x60) >> 5]'s text.
func _label(f: int) -> String:
	match BANNER_ORDER[clampi(mask, 0, 3)][(f & 0x60) >> 5]:
		1:
			return ENTER
		2:
			return MODE_RANK.get(mode, "")
		3:
			return VS_RANK
	return ""


## The intro's text this frame ("" while it blinks off).
func banner() -> String:
	if state != INTRO or not (frame & BLINK):
		return ""
	return _label(frame)


## The entry's line (format 0x4c1958: place, name, the cursor's character, the rest blank, the seconds) or the shown name's
## (0x4c1990, blinking); "" in the intro.
func line() -> String:
	match state:
		ENTRY:
			var rest := " ".repeat(maxi(LENGTH - name.length(), 0))       # FUN_001a26f8(length)
			return "%s  %s%s%s  %02d" % [PLACES[place], name, CHARS[shown_char], rest, seconds]
		SHOWN:
			return "%s  %s" % [PLACES[place], name] if frame & BLINK else ""
	return ""
