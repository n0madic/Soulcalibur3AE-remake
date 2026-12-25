extends SceneTree
## Tests of remake/engine/legend_name_entry.gd (LegendNameEntry: Legend's name entry NameEntr, docs/03 2.4.1 "Legend's name
## entry").
##
##   godot --headless --path remake --script res://tests/test_legend_name_entry.gd
##
## Without assets: the keyboard's layout and neighbours, the start (the fade, the slots, the keys, 40 frames of wait), the pad
## (B / A / K type with their effects, held G throws, the repeat word's G backspaces and its directions move with sound 0, Start
## ends), SPACE and BS, the end (the name cut, the narrator's line 0, 60 frames to DONE; a blocked name becomes the fighter's),
## the timer (61 frames a second, its end presses END), the flight (up, the floor, the slide and the hop home, the air hits),
## the effects' and pieces' 20 frames, the draws (the sprites, the boxes, the effects' triangles), the dim.

var failures := 0


func _initialize() -> void:
	_layout()
	_start()
	_typing()
	_moves()
	_space_back()
	_end()
	_blocked()
	_timer()
	_flight()
	_effects()
	_draws()
	_dim()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


## An entry of fighter `id` stepped to its first input frame (42 frames: the slots, the keys, the wait).
static func _ready_entry(id := 1) -> LegendNameEntry:
	var e := LegendNameEntry.new(id, GameRng.new())
	e.blocked = func(_n: String) -> bool: return false
	for _i in 42:
		e.step(0)
	return e


## The name's slots as text (NUL as `_`).
static func _slots(e: LegendNameEntry) -> String:
	var s := ""
	for c in e.slots:
		s += char(c) if c != 0 else "_"
	return s


func _layout() -> void:
	var e := _ready_entry()
	check(e.keys.size() == 48, "48 keys (%d)" % e.keys.size())
	var cases := [[0, LegendNameEntry.NORMAL, "A", Vector2(61, 203)], [1, LegendNameEntry.NORMAL, "B", Vector2(95, 203)],
		[10, LegendNameEntry.NORMAL, "K", Vector2(401, 203)], [11, LegendNameEntry.SPACE, " ", Vector2(507, 203)],
		[12, LegendNameEntry.NORMAL, "L", Vector2(61, 240)], [23, LegendNameEntry.BACK, " ", Vector2(507, 240)],
		[24, LegendNameEntry.NORMAL, "W", Vector2(61, 277)], [35, LegendNameEntry.END, " ", Vector2(507, 293)],
		[36, LegendNameEntry.NORMAL, "1", Vector2(61, 314)], [45, LegendNameEntry.NORMAL, "0", Vector2(367, 314)],
		[47, LegendNameEntry.END, " ", Vector2(507, 293)]]
	for c in cases:
		var k := e.keys[c[0]]
		check(k.kind == c[1] and char(k.ch) == c[2] and k.home == c[3] and k.pos == c[3],
				"key %d: kind %d %s at %s (%d %s %s)" % [c[0], c[1], c[2], c[3], k.kind, char(k.ch), k.home])
	check(e.keys[46].ch == 0x0f, "key 46: the font's glyph 0x0f")
	var links := [[0, "up", 36], [36, "down", 0], [0, "left", 11], [11, "right", 0], [35, "down", 11], [47, "up", 23],
		[23, "down", 35], [11, "up", 47], [13, "left", 12], [13, "right", 14], [13, "up", 1], [13, "down", 25]]
	for l in links:
		check(e.keys[l[0]].get(l[1]) == l[2], "key %d's %s: %d (%d)" % [l[0], l[1], l[2], e.keys[l[0]].get(l[1])])


## The first frame: the fade from black, the timer on, the slots; the second: the keys and the cursor on key 0; input from the
## 43rd.
func _start() -> void:
	var e := LegendNameEntry.new(1, GameRng.new())
	e.step(Pad.B)
	check(e.fade and not e.clock.paused and e.slots.size() == LegendNameEntry.LENGTH and e.keys.is_empty() and _slots(e) == "          ",
			"frame 1: the fade, the timer on, ten blank slots, no keys")
	e.step(Pad.B)
	check(not e.fade and e.keys.size() == 48 and e.cursor == 0 and e.state == LegendNameEntry.WAIT and e.timer == 39.0,
			"frame 2: the keys, the cursor on A, 40 frames of wait")
	for _i in 40:
		e.step(Pad.B)
	check(e.state == LegendNameEntry.INPUT and _slots(e) == "          " and e.sounds.is_empty(), "nothing typed up to frame 42")
	e.step(Pad.B)
	check(_slots(e) == "A         " and e.cur == 1, "frame 43 takes the pad (%s)" % _slots(e))


func _typing() -> void:
	var e := _ready_entry()
	e.step(Pad.B)
	check(_slots(e) == "A         " and e.cur == 1 and e.slot_pulse[0] == 9.0 and e.press_pulse == 9.0 and e.keys[0].pulse == 19.0,
			"B types the key's letter: the slot's pulse 10, the cursor's 10, the key's 20 (each one frame on)")
	check(e.sounds == [LegendNameEntry.SOUNDS[1]] and e.lines == [LegendNameEntry.LINE_TYPE],
			"... with the character's sound (2, 10) and the narrator's line 7 (%s %s)" % [e.sounds, e.lines])
	check(e.effects.size() == 1 and e.effects[0].arg == 2 and e.pieces.size() == 1, "B's press effect: V (arg 2) and the pieces")
	e.step(Pad.A | Pad.B)
	check(_slots(e) == "AAA       " and e.cur == 3 and e.effects.map(func(x: LegendNameEntry.Effect) -> int: return x.arg) == [2, 2, 3],
			"B and A in one frame type twice (V then H)")
	e.step(Pad.K)
	check(_slots(e) == "AAAA      " and e.effects[-1].arg == 1, "K types with the effect K (arg 1)")
	e.step(0x80)
	check(_slots(e) == "AAAAA     ", "the pad's 0x80 too")
	for _i in 6:
		e.step(Pad.B)
	check(_slots(e) == "AAAAAAAAAA" and e.cur == LegendNameEntry.LENGTH - 1, "the last slot stays current (%s)" % _slots(e))


func _moves() -> void:
	var e := _ready_entry()
	e.step(0, 0, Pad.RIGHT)
	check(e.cursor == 1 and e.sounds == [LegendNameEntry.SOUNDS[0]], "the repeat word's right: key 1, sound (0, 17)")
	e.step(0, 0, Pad.LEFT | Pad.RIGHT)
	check(e.cursor == 0 and e.sounds.size() == 1, "left wins over right, one sound")
	e.step(0, 0, Pad.UP | Pad.LEFT)
	check(e.cursor == 47, "up then left: key 36, then its left 47 (%d)" % e.cursor)
	e.step(0, 0, Pad.UP)
	check(e.cursor == 23, "the lower END's up is BS (%d)" % e.cursor)
	e.step(0, 0, Pad.DOWN | Pad.RIGHT)
	check(e.cursor == 24, "down then right: key 35, then its right 24 (%d)" % e.cursor)
	e.step(Pad.DOWN)
	check(e.cursor == 24 and e.sounds.is_empty(), "the pressed bits alone do not move")


func _space_back() -> void:
	var e := _ready_entry()
	e.step(Pad.B)
	e.step(0, 0, Pad.RIGHT)
	e.step(Pad.B)
	check(_slots(e) == "AB        " and e.cur == 2, "AB typed")
	e.step(0, 0, Pad.G)
	check(_slots(e) == "A         " and e.cur == 1 and e.sounds == [LegendNameEntry.SOUNDS[2]] and e.keys[23].pulse == 19.0,
			"the repeat word's G: BS on a blank slot goes back and clears (sound (2, 5), the BS key's pulse)")
	e.cursor = 11
	e.step(Pad.B)
	check(_slots(e) == "A         " and e.cur == 2 and e.sounds == [LegendNameEntry.SOUNDS[1]] and e.effects.size() == 2,
			"SPACE writes a blank and goes on, no effect of its own")
	e.cursor = 23
	e.step(Pad.B)
	e.step(Pad.B)
	check(_slots(e) == "          " and e.cur == 0, "BS twice: back to the start (%s %d)" % [_slots(e), e.cur])
	e.step(Pad.B)
	check(e.cur == 0 and e.sounds.is_empty() and e.keys[23].pulse == 19.0, "BS at the first slot: only its pulse")
	e.cursor = 0
	e.step(Pad.B)
	e.step(Pad.B)
	e.cur = 0
	e.cursor = 23
	e.step(Pad.B)
	check(_slots(e) == "AA        " and e.cur == 0, "BS at the first slot does not clear it")
	e.cur = 1
	e.step(Pad.B)
	check(_slots(e) == "A         " and e.cur == 1, "BS on a written slot clears it and stays")


func _end() -> void:
	var e := _ready_entry()
	e.step(Pad.B)
	e.step(0, 0, Pad.RIGHT)
	e.cursor = 11
	e.step(Pad.B)
	e.cursor = 1
	e.step(Pad.B)
	e.cursor = 11
	e.step(Pad.B)
	e.step(Pad.START)
	check(e.state == LegendNameEntry.CLOSING and not e.clock.paused and e.lines == [LegendNameEntry.LINE_TAKE] and e.keys[35].pulse == 19.0,
			"Start presses END: state 3, the narrator's line 0 (the timer runs out the frame)")
	check(e.name() == "A B" and not e.taken(), "the name: the slots without the trailing blanks (%s)" % e.name())
	e.step(Pad.B)
	check(_slots(e) == "A B       " and e.clock.paused, "no input while closing, the timer paused")
	var n := 1
	while not e.taken() and n < 100:
		e.step(0)
		n += 1
	check(n == 61 and e.state == LegendNameEntry.DONE, "DONE 61 frames after the press (%d)" % n)
	var b := _ready_entry()
	b.cursor = 35
	b.step(Pad.A)
	check(b.state == LegendNameEntry.CLOSING, "A on END ends too")
	var w := _ready_entry()
	for _i in LegendNameEntry.LENGTH:
		w.step(Pad.B)
	check(w._buffer() == "AAAAAAAAAA", "a full name is kept whole")
	w.slots[3] = 0x20
	w.slots[9] = 0x20
	check(w._buffer() == "AAA AAAAA", "the trailing blank cut, the inner one kept (%s)" % w._buffer())


## FUN_00205378: a blocked name becomes the fighter's, padded with NULs, the current slot the first NUL (else the last).
func _blocked() -> void:
	var e := _ready_entry(1)
	e.blocked = func(_n: String) -> bool: return true
	e.step(Pad.START)
	var want := Roster.name_of(1).to_upper()
	check(e.name() == want and e.cur == want.length() and e.slots[e.cur] == 0 and e.slot_pulse[0] == 9.0,
			"blocked: the fighter's name in the slots (%s, current %d)" % [e.name(), e.cur])
	var m := _ready_entry(NameEntry.MINA)
	m.blocked = func(_n: String) -> bool: return true
	m.step(Pad.START)
	check(m.name() == NameEntry.mina_name() and m.cur == mini(NameEntry.mina_name().length(), LegendNameEntry.LENGTH - 1),
			"fighter 2's: its literal, the slot after it current (the last one for ten letters)")
	var d := LegendNameEntry.new(1, GameRng.new())
	for _i in 42:
		d.step(0)
	d.step(Pad.START)
	check(d.name() == want, "the word filter blocks the blank name (%s)" % d.name())


## The timer: 99 seconds of 61 frames from the first frame (the first 60); at 0 the frame's spare pad presses END (the timer
## steps after NameEntr: the frame after).
func _timer() -> void:
	var e := LegendNameEntry.new(1, GameRng.new())
	e.blocked = func(_n: String) -> bool: return false
	for _i in 60:
		e.step(0)
	check(e.clock.seconds == 99, "99 for 60 frames")
	e.step(0)
	check(e.clock.seconds == 98, "98 on frame 61")
	var n := 61
	while e.state == LegendNameEntry.INPUT or e.state == LegendNameEntry.WAIT:
		e.step(0)
		n += 1
	check(n == 99 * 61 + 1 and e.clock.seconds == 0 and e.state == LegendNameEntry.CLOSING, "the time's end presses END (frame %d)" % n)
	var p := _ready_entry()
	p.clock.seconds = 0
	p.step(Pad.B)
	check(p.state == LegendNameEntry.INPUT and _slots(p) == "A         ", "a handled press wins over the time's end")


## Held G with B throws the key: up, gravity, the floor at 424, the slide home and the hop back to its row.
func _flight() -> void:
	var e := _ready_entry()
	e.step(Pad.B, Pad.G)
	var k := e.keys[0]
	check(_slots(e) == "          " and k.flight == 1 and k.vel.y < 0.0 and k.vel.y >= -12.0 and absf(k.vel.x) >= 1.0
			and absf(k.vel.x) <= 3.0, "held G + B: no letter, the key flies (%s)" % k.vel)
	e.step(Pad.B)
	check(k.hits == 2 and _slots(e) == "A         ", "B on the key in the air: a letter and 2 hits")
	e.step(Pad.K)
	check(k.hits == 3, "K: 1 more (%d)" % k.hits)
	e.step(Pad.A, Pad.G)
	check(k.flight == 1 and k.hits == 3, "a second throw does not count")
	var seen := [1]
	var n := 0
	while k.flight != 0 and n < 3000:
		e.step(0)
		if k.flight != seen[-1]:
			seen.append(k.flight)
		check(k.pos.x >= 0.0 and k.pos.x <= LegendNameEntry.RIGHT and k.pos.y <= LegendNameEntry.FLOOR, "the key stays in the frame")
		n += 1
	check(k.flight == 0 and k.pos == k.home and k.hits == 0 and k.turn == 0.0 and seen.slice(-3) == [3, 4, 0],
			"it lands, slides home and hops back up to its row (%s, %d frames)" % [seen, n])
	var g := _ready_entry()
	g.keys[0].flight = 3
	g.keys[0].pos.x += 100.0
	g.step(Pad.B, Pad.G)
	check(g.keys[0].flight == 3 and is_equal_approx(g.keys[0].vel.x, -100.0 / 30.0) and g.keys[0].vel.y == 0.0,
			"no throw while it slides home (%s)" % g.keys[0].vel)
	var w := _ready_entry()
	w.cursor = 11
	w.step(Pad.B, Pad.G)
	check(w.keys[11].flight == 1, "a wide key takes the throw's flag ...")
	w.step(0)
	check(w.keys[11].pos == w.keys[11].home, "... but eases home, never flying")


## The press effects: 20 frames (the late mark at 15 / 8), the pieces' 20 frames.
func _effects() -> void:
	var e := _ready_entry()
	e.step(Pad.B)
	var fx := e.effects[0]
	var p := e.pieces[0]
	check(fx.timer == 19.0 and not fx.late and p.timer == 19.0 and p.split == 0 and p.half == Vector2(6, 12),
			"V: the timer 20, made and stepped in the frame; its pieces split left / right, 6 x 12")
	for _i in 11:
		e.step(0)
	check(fx.timer == 8.0 and not fx.late, "not late at 8")
	e.step(0)
	check(fx.late, "late below 8")
	for _i in 6:
		e.step(0)
	check(e.effects.size() == 1 and e.pieces.size() == 1, "alive at 1")
	e.step(0)
	check(e.effects.is_empty() and e.pieces.is_empty() and fx.dead and p.dead, "both end at 0")
	var h := _ready_entry()
	h.step(Pad.A)
	check(h.pieces[0].split == 1 and h.pieces[0].pos[0] == h.keys[0].home + Vector2(0, -6) + h.pieces[0].vel[0],
			"H: the pieces top / bottom from the key's centre")


func _draws() -> void:
	var sf := SysFont.shared()
	var e := LegendNameEntry.new(1, GameRng.new())
	e.step(0)
	var out := e.draws(sf)
	var tris := out.filter(func(d: Dictionary) -> bool: return d.has("tri"))
	check(e.sprites.size() == 3 and tris.size() == 20, "frame 1: the background, the frame, the ornament, the underlines (%d, %d)"
			% [e.sprites.size(), tris.size()])
	check(e.sprites[0].get("wide", false) and not e.sprites[1].has("wide") and not e.sprites[2].has("wide"),
			"the background is art for a 16:9 screen (FUN_002b38b8: +0x6f bit 0x80), the frame and the ornament are not")
	var seen := BoutHud.on_screen(BoutHud.widened(BoutHud.sprite_rect(e.sprites[0].at, e.sprites[0].half, BoutHud.CENTRED)), Rect2(0, 0, 640, 448))
	check(seen[0] == Rect2(0, 0, 640, 448) and absf(seen[1].size.x - 514.0) < 1.0, "its middle 514 texels fill the screen (%s)" % [seen])
	for _i in 42:
		e.step(0)
	e.step(Pad.K)
	out = e.draws(sf)
	tris = out.filter(func(d: Dictionary) -> bool: return d.has("tri"))
	check(e.sprites.size() == 3 + 96 + 1 + 2, "the keys' shadows and plates, the cursor, the pieces (%d)" % e.sprites.size())
	check(tris.size() == 22 + 2, "the box, the underlines and K's wedge (%d)" % tris.size())
	var cur: Dictionary = e.sprites[3 + 96]
	check(cur.at == e.keys[0].pos and cur.index == 3 and not cur.has("shadow"), "the cursor over the plates on its key")
	var plate: Dictionary = e.sprites[3 + 96 - 1]
	check(plate.at == e.keys[0].pos and plate.colour.r < 1.0, "key 0's plate last, greyed by its press")
	var v := _ready_entry()
	v.step(Pad.B)
	tris = v.draws(sf).filter(func(d: Dictionary) -> bool: return d.has("tri"))
	check(tris.size() == 22 + 2 + 6, "V before its mark: the blade and three sparks (%d)" % tris.size())


func _dim() -> void:
	var e := _ready_entry()
	e.step(Pad.B)
	e.step(Pad.B, 0, 0, true)
	check(_slots(e) == "A         " and e.keys[0].pulse == 18.0 and e.clock.seconds == 99,
			"dim: NameEntr waits, its children run (%s)" % _slots(e))
