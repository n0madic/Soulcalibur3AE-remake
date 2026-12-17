class_name ProfilePanel
extends RefCounted
## The attract bout's profile panel (docs/09 9.1 "The PROFILE panel"): the task FUN_001ebcb0 [B03 0x1eb7c8] makes for a fighter
## at the director's request (AttractDirector: P2 for 300 frames at phase 2's frame 480, P1 for 600 at phase 5's frame 0), a child
## of the director's task, so its first update runs in the frame that makes it [C state: its update counter +0x58 is the phase
## timer - 479 in the six save states that hold one].  Two kinds:
## * PROFILE (update A10 FUN_001ebdc0 [B03 0x1eb8d8]): the fighter's name, its reading, a line and three rows (birthplace,
##   weapon, weapon name) of the profile texts 0x60001a8 .. 0x60001ae + 4 i;
## * PROFILEK (update A10 FUN_001ec3b8 [B03 0x1ebed0]) when the Legend rank DAT_0041a7f0 is set and the fighter's +0x22c6 is 1:
##   P1 of the attract's Legend boss bout (FUN_0019f0a0 [B03 0x19f0e0] sets the rank 3, 2, 1 in turn and +0x22c6 1 / 2 on
##   P1 / P2): the Legend record's name, the fighter's name, a line in the rank's colour, its medal (the results pack's sprites
##   4 .. 7), two slanted boxes with "Lv. n" and the record's wins under the trophy of the HUD pack (FUN_002dac58, the ranking's
##   RankingView.trophy_of), and a Diagram of the record's stats at the scale 0.75.
## The update slides three parts in (a, b, c; state 1), holds them (state 2), slides them out (state 3) and dies; it draws in
## the same call.  `draws` gives the texts and the line in the call order (BattleText's {text} / {tri}), `boxes` PROFILEK's
## slanted boxes, `sprites` its medal ({sheet, index, ...}: ResultsView.draw_sprites) and trophy ({hud: the HUD pack's index, at,
## half, colour}), `diagram_at` its Diagram's place.
## [C code A10, B03 addresses equal (b03_function_map: exact); the arcade's language word DAT_00419e3c 1 is English]

enum { START, SLIDE_IN, HOLD, SLIDE_OUT }  # +0x54

## FUN_001b1a38's table (A10 0x4c2ca0, B03 0x4c2680): FUN_001b1a80(id) counts the ids 0 .. id that it holds, less 1.
const IDS := [36, 35, 34, 9, 30, 48, 1, 3, 11, 23, 18, 5, 21, 7, 17, 12, 22, 13, 4, 2, 26, 6, 20, 37, 8, 15, 14]
const NO_INDEX := 10                       # a negative index (no table id up to the fighter's)
const STEP_A := 0x3cf5c28f                 # 0.03 a frame
const STEP_B := 0x3d3851ec                 # 0.045 (0.044999998)
const STEP_C := 0x3d75c28f                 # 0.06
const HALF := 0.5                          # b moves from a >= 0.5, c from b >= 0.5 (out: from c <= 0.5, b <= 0.5)
const TINT := Color(1.0, 1.0, 1.15)        # the texts' and the line's colour (0x3f933333 blue) x the slide's alpha
const SETUP := "$P1#b"                     # 0x4c4de8 with 1, on both text engines, after FUN_00190990's reset
const SETUP_ARGS := [1]
const GREY := 0xffe0e0e0                   # FUN_00190990's `#C`
## PROFILE
const NAME_FMT := "#C$l$z0.5/0.5/"         # 0x4c4df0
const READING_FMT := "#C$m$z0.75/0.75/"    # 0x4c4e00
const SMALL_FMT := "$s"                    # 0x4c4e18: the values with the language set
const LABEL_FMT := "#C$z1.0/1.0/"          # 0x4c4e20
const VALUE_FMT := "#C"                    # 0x4c4e30
const NAME_X := 320.0                      # right-aligned at 320 - 320 (1 - a)
const NAME_Y := 232.0
const READING_Y := 274.0
const SLIDE_A := 320.0
const LINE := Rect2(0, 264, 320, 2)        # FUN_002d9410 at x -320 (1 - a): depth 0.2, draw context 2
const LINE_OUTLINE := 0xff404040           # its outline 1 pixel out (FUN_001905f0(0xff)), drawn under it
const LABEL_X := 32.0                      # 32 - 160 (1 - b)
const SLIDE_B := 160.0
const VALUE_X := 128.0                     # 128 - 32 (1 - c), 192 with the language set
const VALUE_X_LANGUAGE := 192.0
const SLIDE_C := 32.0
const ROWS := [296.0, 328.0, 360.0]
const LABELS := [[0x60001a8, "Birthplace:"], [0x60001a9, "Weapon:"], [0x60001aa, "Weapon Name:"]]
const READING := 0x60001ab
const VALUES := 0x60001ac                  # + row
const TEXT_STEP := 4                       # x the index
## PROFILEK
const K_NAME_FMT := "$c14#C$l$z0.5/0.5/"   # 0x4c4e48: the record's name (kerned, FUN_001f0d28)
const K_FIGHTER_FMT := "$c0#C$m$z0.75/0.75/"   # 0x4c4e60: sc3_profile_name_upper, not kerned
const K_BOX_FMT := "$z1.0/1.0/"            # 0x4c4e78
const K_LV := [0x6000066, "Lv."]
const K_LV_FMT := "%s %d"                  # 0x4c4e88
const K_WINS_FMT := "%d"                   # 0x4c4e90
## The line's colour by the rank (the medal's ribbon): 1 red, 2 blue, else green.
const K_LINE := {1: Color(1.0, 0.25, 0.25), 2: Color(0.25, 0.25, 1.0)}
const K_LINE_OTHER := Color(0.25, 1.0, 0.25)
const K_BOXES := [Rect2(-8, 316, 200, 20), Rect2(-8, 364, 168, 20)]   # FUN_002c7540 at x -160 (1 - b): the second with wins
const K_BOX_COLOUR := Color(0, 0, 0, 1)
const K_BOX_K := 0.75
const K_LV_AT := Vector2(96, 312)          # + -160 (1 - b)
const K_WINS_AT := Vector2(88, 360)
const K_MEDAL_AT := Vector2(64, 328)       # FUN_002da2a8's sprites (half 16 x 32), white, not faded
const K_TROPHY_AT := Vector2(64, 372)
const K_SPRITE_HALF := Vector2(16, 32)
const K_MEDALS := {1: 4, 2: 5, 3: 6}       # the results pack's sprite by the rank (FUN_002bbba0's pool), else 7
const K_MEDAL_OTHER := 7
const K_DIAGRAM_AT := Vector2(512, 320)    # FUN_002c3028 at x + 320 (1 - c)
const K_DIAGRAM_SCALE := 0.75              # FUN_002bc218's 1 replaced

var id := 0                                # +0x50: the fighter's id (+0x2320)
var state := START                         # +0x54
var count := 0                             # +0x58: the updates so far
var hold := 0                              # +0x5c: the frames to hold
var a := 0.0                               # +0x60 / +0x64 / +0x68: the slides (float32)
var b := 0.0
var c := 0.0
var dead := false                          # +0x25
var legend := false                        # PROFILEK
var rank := 0                              # DAT_0041a7f0 (PROFILEK)
var record := {}                           # PROFILEK: the Legend table's record of the rank (FUN_002ff4b0(1, 0): name, lv, wins, stats)
var language := 1                          # DAT_00419e3c: 1 (English) on the arcade board the port follows (no Japanese)


## FUN_001ebcb0: the panel of fighter `id` for `frames`; `legend`: the PROFILEK test (the rank set and the fighter's +0x22c6 1),
## with the rank and its record.
func _init(fighter_id: int, frames: int, k := false, legend_rank := 0, legend_record := {}, lang := 1) -> void:
	id = fighter_id
	hold = frames
	legend = k
	rank = legend_rank
	record = legend_record
	language = lang


## FUN_001b1a80: the profile index of `fighter_id` (NO_INDEX when it is negative).
static func index_of(fighter_id: int) -> int:
	var n := -1
	for i in range(0, fighter_id + 1):
		if IDS.has(i):
			n += 1
	return NO_INDEX if n < 0 else n


## One update's slides and states (both kinds; PROFILEK's first update also makes its children: the medal, the trophy and the
## Diagram, here `legend` alone).
func step() -> void:
	if dead:
		return
	if state == START:
		state = SLIDE_IN
	if state == SLIDE_IN:
		a = _add(a, STEP_A)
		if a >= HALF:
			b = _add(b, STEP_B)
			if b >= HALF:
				c = _add(c, STEP_C)
		if a >= 1.0 and b >= 1.0 and c >= 1.0:
			state = HOLD
		a = minf(a, 1.0)
		b = minf(b, 1.0)
		c = minf(c, 1.0)
	elif state == HOLD:
		hold -= 1
		if hold < 1:
			state = SLIDE_OUT
	elif state == SLIDE_OUT:
		c = _add(c, STEP_C, -1.0)
		if c <= HALF:
			b = _add(b, STEP_B, -1.0)
			if b <= HALF:
				a = _add(a, STEP_A, -1.0)
		if a <= 0.0 and b <= 0.0 and c <= 0.0:
			dead = true
		a = maxf(a, 0.0)
		b = maxf(b, 0.0)
		c = maxf(c, 0.0)
	count += 1


## x + or - the float32 `bits` on the EE's FPU.
static func _add(x: float, bits: int, sign := 1.0) -> float:
	return StageAnim.fpu_add(x, sign * LegendTable.bits(bits))


## FUN_0011ac50 of the tint at alpha `alpha`: the colour word (each channel int(x 256), clamped).
static func colour_word(col: Color, alpha: float) -> int:
	var w := KanjiFont.colour_bytes(Color(col.r, col.g, col.b, alpha))
	return w.r8 | (w.g8 << 8) | (w.b8 << 16) | (w.a8 << 24)


## -320 (1 - a) as the EE computes it (float32).
static func _slide(v: float, by: float) -> float:
	return EeMem.f(EeMem.f(1.0 - v) * -by)


## The frame's texts and pieces in the call order ({text} runs, {tri}); none once it is dead.
func draws(f: SysFont) -> Array:
	if dead or state == START:
		return []
	var w := ResultsScreen._Writer.new(f)
	var st := SysFont.State.new()
	w.apply(st, "#C", [GREY])                      # FUN_00190990
	w.apply(st, SETUP, SETUP_ARGS)
	var xa := _slide(a, SLIDE_A)
	var name_x := EeMem.f(xa + NAME_X)
	var ca := colour_word(TINT, a)
	var bank := TextBank.shared()
	if legend:
		w.apply(st, K_NAME_FMT, [ca])
		w.plain(st, Vector2(name_x, NAME_Y), f.kern(str(record.get("name", ""))), true)
		w.apply(st, K_FIGHTER_FMT, [ca])
		w.plain(st, Vector2(name_x, READING_Y), fighter_name(id), true)
		_line(w, xa, K_LINE.get(rank, K_LINE_OTHER))
		w.apply(st, K_BOX_FMT)
		var xb := _slide(b, SLIDE_B)
		w.plain(st, K_LV_AT + Vector2(xb, 0), K_LV_FMT % [bank.text(K_LV[0], K_LV[1]), int(record.get("lv", 0))])
		var wins := int(record.get("wins", 0))
		if wins >= 1:
			w.plain(st, K_WINS_AT + Vector2(xb, 0), K_WINS_FMT % wins)
		var out: Array = w.out
		out.append_array(ResultsScreen.diagram_texts(f, diagram_at(), stats(), K_DIAGRAM_SCALE))   # the Diagram's own texts
		return out
	var i := index_of(id)
	w.apply(st, NAME_FMT, [ca])
	w.plain(st, Vector2(name_x, NAME_Y), f.kern(fighter_name(id)), true)
	w.apply(st, READING_FMT, [ca])
	w.plain(st, Vector2(name_x, READING_Y), bank.text(READING + TEXT_STEP * i, ""), true)
	_line(w, xa, TINT)
	var value_x := VALUE_X
	if language != 0:
		value_x = VALUE_X_LANGUAGE
		w.apply(st, SMALL_FMT)
	w.apply(st, LABEL_FMT, [colour_word(TINT, b)])
	var xl := EeMem.f(_slide(b, SLIDE_B) + LABEL_X)
	for r in ROWS.size():
		w.plain(st, Vector2(xl, ROWS[r]), bank.text(LABELS[r][0], LABELS[r][1]))
	w.apply(st, VALUE_FMT, [colour_word(TINT, c)])
	var xv := EeMem.f(_slide(c, SLIDE_C) + value_x)
	for r in ROWS.size():
		w.plain(st, Vector2(xv, ROWS[r]), bank.text(VALUES + r + TEXT_STEP * i, ""))
	return w.out


## PROFILEK's slanted boxes (FUN_002c7540 [B03 FUN_002c6f88], ResultsScreen._Writer.slant, at -160 (1 - b)): under "Lv. n" and,
## with wins, under the wins; drawn before the texts' call between them, at the depth 0.26 behind the sprites and texts (0.081),
## so under both [L: the ordering table's depth order].  [{tri}]
func boxes(f: SysFont) -> Array:
	if dead or not legend or state == START:
		return []
	var w := ResultsScreen._Writer.new(f)
	var xb := _slide(b, SLIDE_B)
	for n in (2 if int(record.get("wins", 0)) >= 1 else 1):
		w.slant(Rect2(K_BOXES[n].position + Vector2(xb, 0), K_BOXES[n].size), K_BOX_COLOUR, K_BOX_K, 0)
	return w.out


## FUN_002d9410: the line at x `x` in `col` at the slide's alpha: its outline (1 pixel out, FUN_001905f0(0xff)) under it (the
## ordering table's prepend draws the later call first).
func _line(w: ResultsScreen._Writer, x: float, col: Color) -> void:
	var r := Rect2(LINE.position + Vector2(x, 0), LINE.size)
	w._rect(r.grow(1.0), LegendNameEntry._box_colour(LINE_OUTLINE))
	w._rect(r, LegendNameEntry._box_colour(colour_word(col, a)))


## sc3_profile_name_upper(id, 0): the fighter's name in capitals (the profile record's +4, Roster.name_of).
static func fighter_name(fighter_id: int) -> String:
	return Roster.name_of(fighter_id)


## PROFILEK's medal and trophy (FUN_002da2a8's sprites, half 16 x 32, at -160 (1 - b)); the trophy only with wins.
func sprites() -> Array:
	if dead or not legend or state == START:
		return []
	var xb := _slide(b, SLIDE_B)
	var out := [{sheet = LegendNameEntry.SHEET_RESULTS, index = K_MEDALS.get(rank, K_MEDAL_OTHER),
		at = K_MEDAL_AT + Vector2(xb, 0), half = K_SPRITE_HALF, colour = Color.WHITE}]
	var wins := int(record.get("wins", 0))
	if wins >= 1:
		out.append({hud = RankingView.trophy_of(wins), at = K_TROPHY_AT + Vector2(xb, 0), half = K_SPRITE_HALF,
			colour = Color.WHITE})
	return out


## PROFILEK's Diagram's place (FUN_002c3028: 512 + 320 (1 - c), 320).
func diagram_at() -> Vector2:
	return Vector2(EeMem.f(EeMem.f(EeMem.f(1.0 - c) * SLIDE_A) + K_DIAGRAM_AT.x), K_DIAGRAM_AT.y)


## The record's STR, DEX, VIT, LUC (FUN_002ff790(1, 0 .. 3)).
func stats() -> PackedByteArray:
	return PackedByteArray(record.get("stats", PackedByteArray([1, 1, 1, 1])))


## The Diagram shows (PROFILEK, from its first update until it dies).
func diagram_shown() -> bool:
	return legend and not dead and state != START
