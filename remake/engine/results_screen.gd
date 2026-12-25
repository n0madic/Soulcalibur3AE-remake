class_name ResultsScreen
extends RefCounted
## The results scene 0x36's screen (ResuMana, FUN_002bbe48 [B03]): the parchment of the human's fighter and the text of its
## task, RankStan (a cleared Standard run: the eight stages' records, the line, FINAL STAGE and the clear time counting up,
## FUN_002bd398) or RankTrai (the training's six rows, FUN_002bdc30).  Each row slides in from the right in state 0 (the
## timer / 50 x the span, less the row's offset, at least 0) and stands from state 1 on; the flow (GameFlow._rank) keeps the
## states, the count-up and the rows' lines (`starts` / `lands`).  The texts go through FUN_00190bd8 (left-aligned at the pen)
## or FUN_00191218 (right-aligned on it), each with a black copy 3 pixels lower right behind it.  docs/03 "The results".
## [C code; B03 addresses]

const PARCHMENT := 0x15c                   # FUN_002bc0e8: the a2 slot of the first fighter's parchment (a2 0348 .. 0374)
const NO_PARCHMENT := 10                   # FUN_002bbe48: the index when the fighter's (FUN_001b1ac0) is below 0
const SETUP := "#F#Z#z#W#P#p"              # 0x4d7598 after the reset (FUN_00190990): font 1, depth 0.081, scale 1, pitch on, layer 1
const SETUP_ARGS := [1, 0.08099999, 1.0, 1.0, 0, 1, 1]
const GREY := 0xffe0e0e0                   # FUN_001905d8(0xff): the reset's `#C` and the one after each shadow
const BLACK := 0xff000000                  # the shadow's `#C` (0x4c0598)
const SHADOW := Vector2(3, 3)
const PITCH := "#P"                        # 0x4d75c8: 0 around the numbers (fixed pitch), 1 after
const SPEED := 50.0                        # FUN_002bd270 / FUN_002bdb20: state 0's t = the timer / 50

# RankStan (FUN_002bd398): P = t x 1040; each row at its x + max(P - its offset, 0).
const STAN_SPAN := 1040.0
const STAN_TITLE := [0x600005e, "CLEAR TIME"]
const STAN_TITLE_AT := Vector2(192, 96)
const STAN_TITLE_OFF := 400.0
const STAN_TITLE_CODE := "$c15"            # 0x4d75b0 (the title's palette), `$c0` (0x4d75b8) and `#F` 0 (0x4d75c0) after it
const STAN_ROWS := 8                       # STAGE 1 .. 8: battle n's record DAT_0041a6a0 + 4 n (StandardRun.lap)
const STAN_ROW := [0x60000bb, "STAGE"]
const STAN_ROW_Y := 128.0
const STAN_ROW_STEP := 24.0
const STAN_ROW_X := [208.0, 280.0, 316.0]  # the word, the number ("%d" 0x4d7588), the record
const STAN_ROW_OFF := 9.0                  # row i: (9 - i) x 40
const STAN_TIME := "%02d'%02d\"%02d"       # 0x4d75d0
const STAN_LINE := Rect2(88, 324, 448, 1)  # FUN_002d8fa0 (offset 40): the rule, its outline and its shadow
const STAN_LINE_OFF := 40.0
const STAN_FINAL := [0x600005f, "FINAL STAGE"]
const STAN_FINAL_AT := Vector2(96, 336)    # after `#F#z` 2, 0.5, 0.5 (0x4d75e0); offset 0
const STAN_FINAL_CODE := "#F#z"
const STAN_FINAL_ARGS := [2, 0.5, 0.5]
const STAN_TOTAL_X := 320.0
const STAN_TOTAL := "%02d'%02d'$P1/'$P0/%02d"   # 0x4d75e8: the shown count (+0x74), minutes / seconds / hundredths
const STAN_LINES := 11                     # FUN_002bd000 / FUN_002bd0a8: the eleven offsets 400 - 40 i
const STAN_STEP := 0.04807692              # 50 / 1040 (f32 0x3d44ec4e)

# RankTrai (FUN_002bdc30): P = t x 840; row k's offset 200 - 40 k.
const TRAIN_SPAN := 840.0
const TRAIN_TEXTS := [0x6000060, 0x6000061, 0x6000062, 0x6000063, 0x6000064, 0x6000065]
const TRAIN_Y := [128.0, 164.0, 200.0, 236.0, 272.0, 308.0]
const TRAIN_LABEL_X := 64.0
const TRAIN_VALUE_X := 548.0               # FUN_00191218: the value's right edge
const TRAIN_OFF := 200.0                   # row k's offset 200 - 40 k (the last one's max(P, 0))
const TRAIN_OFF_STEP := 40.0
const TRAIN_LINES := 6                     # FUN_002bd9d0 / FUN_002bda78: the six offsets 200 - 40 i
const TRAIN_STEP := 0.059523806            # 50 / 840 (f32 0x3d73cf3c)

# RankKarm (FUN_002becb0): P = t x 920 (LegendSummary.slide_of); each block at its x + max(P - its offset, 0).
const LEGEND_SPAN := 920.0
const LEGEND_NAME_CODE := "$l$c14$z0.5/0.5/$P1"   # 0x4d76a0: the run's name (0x540cde) in the large font at 0.5, palette 14,
const LEGEND_NAME_AT := Vector2(64, 96)    # ... by "#X#Y%s" (0x4d76b8) at (64, 96), then "$c0#C" black (0x4d76c0) at (67, 99),
const LEGEND_NAME_OFF := 280.0
const LEGEND_AFTER_NAME := "#C$m$z1.0/1.0" # ... then the grey, the medium font at 1 (0x4d76c8)
const LEGEND_LV := [0x6000066, "Lv."]
const LEGEND_LV_AT := Vector2(64, 128)     # the level (FUN_002fe7c0 of the EXP) by "%d" at x 104, between `$P0` and `$P1`
const LEGEND_LV_VALUE_X := 104.0
const LEGEND_LV_OFF := 240.0
const LEGEND_RULE := Rect2(56, 152, 120, 1)   # FUN_002d8fa0 with the level's offset
const LEGEND_STATS := [[0x600002a, "STR"], [0x600002b, "DEX"], [0x600002c, "VIT"], [0x600002d, "LUC"]]
const LEGEND_STAT_Y := [162.0, 182.0, 202.0, 222.0]   # after `#F` 0; each value right-aligned on x 176 (FUN_00191218)
const LEGEND_STAT_OFF := [200.0, 160.0, 120.0, 80.0]
const LEGEND_STAT_X := 64.0
const LEGEND_STAT_VALUE_X := 176.0
const LEGEND_POINTS := [0x600005a, "SOUL POINTS"]   # after `#F` 1; the shown count right-aligned on x 382
const LEGEND_POINTS_AT := Vector2(64, 264)
const LEGEND_POINTS_VALUE_X := 382.0
const LEGEND_DIAGRAM := Vector2(496, 212)  # the diagram's place (FUN_002c2a70) at the offset 0

# The Diagram (task class 0x4d74a0, FUN_002c2830 / FUN_002c28a0 / FUN_002c2d50 / FUN_002c2da0 / FUN_002c2f18): at (x, y) with
# the scale 1 (FUN_002c2ab8), the centre c = (x, y) - 8: the diamond (the results pack's sprite 0, half 96, FUN_002c28d8), each
# stat i at the turn (i + 1) / 4 (STR up, DEX left, VIT down, LUC right; FUN_0012f688 of the sum): its label 88 out (8 higher;
# FUN_00190ce8 centred, the setup 0x4d7890), its corner (v x 76 / 100 + 8) out or 84 at 100 and more, where its crown (sprite 2,
# half 16) shows 88 out and 8 lower with its value ("$s%d" 0x4d78a8) 16 lower; the polygon a fan from c (FUN_00125128, depth
# 0.3): c grey at alpha 0, the corners red, blue, green, yellow at alpha 1 (x 255).
const DIAGRAM_SETUP := "#F#Z#W#P#p"
const DIAGRAM_SETUP_ARGS := [0, 0.08099999, 0, 1, 1]
const DIAGRAM_VALUE := "$s%d"
const DIAGRAM_SHIFT := 8.0
const DIAGRAM_REACH := 88.0
const DIAGRAM_FULL := 84.0
const DIAGRAM_SPAN := 76.0
const DIAGRAM_BASE := 8.0
const DIAGRAM_MAX := 100.0
const DIAGRAM_LABEL_UP := 8.0
const DIAGRAM_VALUE_DOWN := 16.0
const DIAGRAM_CROWN_DOWN := 8.0
const DIAGRAM_HALF := 96.0
const DIAGRAM_CROWN_HALF := 16.0
const DIAGRAM_SPRITE := 0
const DIAGRAM_CROWN := 2
const DIAGRAM_CENTRE_COLOUR := Color(0.5, 0.5, 0.5, 0.0)
const DIAGRAM_COLOURS := [Color(1, 0, 0, 1), Color(0, 0, 1, 1), Color(0, 1, 0, 1), Color(1, 1, 0, 1)]

## The results task's kind (FUN_0030a2a8 by the mode DAT_0041971e: 0x1a training, 0x1b Legend, else Standard).
enum { KIND_STANDARD, KIND_TRAINING, KIND_LEGEND }
## Each kind's title window (FUN_002bcb90 from its init, FUN_002bcb68): the block x 82, y 30, w 478, h 48, depth 0.081, style 6,
## the large font at 0.75, proportional, centred both ways, screen mode 2, rounding 0xc0; the text its vtable +0x3c (RankStan
## FUN_002bcda8, RankTrai FUN_002bd7e0, RankKarm FUN_002be328: NAME ENTRY in its state 4, which no code asks for after the
## window's creation, so it shows LEGEND MODE throughout).
const TITLE_RECT := Rect2(82, 30, 478, 48)
const TITLE_SCALE := Vector2(0.75, 0.75)
const TITLES := [[0x6000001, "STANDARD MODE"], [0x6000002, "TRAINING MODE"], [0x6000003, "LEGEND MODE"]]

## The panels of the Legend screens (FUN_002d8498 / FUN_002d8100 / FUN_002c6f88), _Writer.band / slant.
const BAND_INSET := 4.0                    # the fan's rectangle, 4 pixels in
const BAND_OUT := 32.0                     # FUN_002d8498: the ring's outer corners this far out left and right (FUN_002d8100: 0)
const PANEL_COLOUR := Color(0, 0, 0, 0.67249995)  # the screens' colour A (0x3f2c28f5), B transparent black
const SLANT_LEAN := 4.0                    # FUN_002c6f88: each quad's top this far right of its bottom (flags bit 1: left)
const SLANT_GAP := 3.0                     # the stubs after the bar
const SLANT_FADE := [1.0, 0.75, 0.5]       # the bar's and the stubs' alphas (x k)
const LINE_COLOUR := Color(0xe0 / 255.0, 0xe0 / 255.0, 0xe0 / 255.0, 1.0)   # FUN_0011ae08(FUN_001905d8(0xff))
const LINE_OUTLINE := Color(0x40 / 255.0, 0x40 / 255.0, 0x40 / 255.0, 1.0)  # FUN_002d8e58's FUN_001905f0(0xff)
const LINE_SHADOW := Color(0, 0, 0, 1)    # FUN_002d8fa0's copy at + 3


## FUN_001b1ac0 on the roster table DAT_004c26a0 (Rankings.ROSTER): how many of the ids 0 .. `id` are in it, less 1; ResuMana
## shows the parchment PARCHMENT + that, or + NO_PARCHMENT when it is below 0.
static func parchment(id: int) -> int:
	var n := -1
	for i in id + 1:
		if Rankings.ROSTER.has(i):
			n += 1
	return PARCHMENT + (n if n >= 0 else NO_PARCHMENT)


## The title window of the results task of kind `kind` (FUN_002bcb90); it opens on its first step (ANIM_HEIGHT, the block's
## default anim kind 2).
static func title_window(kind: int) -> GameWindow:
	var w := GameWindow.new(TITLE_RECT, [GameWindow.UNSET, GameWindow.UNSET], GameWindow.ANIM_HEIGHT, GameWindow.STYLE_TITLE)
	w.set_text(_text(TITLES[kind]), SysFont.LARGE, true, true, true)
	w.text_scale = TITLE_SCALE
	return w


## State 0's slide (FUN_002bd270 / FUN_002bdb20: the timer / 50 in state 0, else 0) times the span (mul.s, rounded toward zero).
static func slide(state: int, timer: int, training: bool) -> float:
	var t := EeMem.f(timer / SPEED) if state == 0 else 0.0
	return StageAnim.chop(t * (TRAIN_SPAN if training else STAN_SPAN))


## The timer values at which a row's slide starts on the screen (its x + 640: line 0x29, FUN_002bd000 / FUN_002bd9d0) and lands
## (line 0x2a, FUN_002bd0a8 / FUN_002bda78): (span - 40 i) x 50 / span and (span - 640 - 40 i) x 50 / span, the factor the
## code's f32 and the product mul.s's (rounded toward zero).
static func starts(training: bool) -> Array[float]:
	return _marks(TRAIN_SPAN if training else STAN_SPAN, training)


static func lands(training: bool) -> Array[float]:
	return _marks((TRAIN_SPAN if training else STAN_SPAN) - 640.0, training)


static func _marks(top: float, training: bool) -> Array[float]:
	var out: Array[float] = []
	for i in (TRAIN_LINES if training else STAN_LINES):
		out.append(StageAnim.chop(EeMem.f(top - i * 40.0) * EeMem.f(TRAIN_STEP if training else STAN_STEP)))
	return out


static func _off(p: float, off: float) -> float:
	return maxf(EeMem.f(p - off), 0.0)


## The draws of the frame (BattleText's {text: run} and {tri: ...}) of RankStan with the slide `p` (`slide`), the run's records
## and the shown count `shown` (hundredths).
static func standard(f: SysFont, p: float, run: StandardRun, shown: int) -> Array:
	var w := _Writer.new(f)
	var st := w.start()
	w.apply(st, STAN_TITLE_CODE)
	w.text(st, Vector2(_off(p, STAN_TITLE_OFF) + STAN_TITLE_AT.x, STAN_TITLE_AT.y), _text(STAN_TITLE))
	w.apply(st, "$c0")
	w.apply(st, "#F", [0])
	for i in STAN_ROWS:
		var x := _off(p, EeMem.f((STAN_ROW_OFF - i) * 40.0))
		var y := i * STAN_ROW_STEP + STAN_ROW_Y
		w.text(st, Vector2(x + STAN_ROW_X[0], y), _text(STAN_ROW))
		w.apply(st, PITCH, [0])
		w.text(st, Vector2(x + STAN_ROW_X[1], y), "%d" % (i + 1))
		var l := run.lap(i + 1) if run else Vector3i.ZERO
		w.text(st, Vector2(x + STAN_ROW_X[2], y), STAN_TIME % [l.x, l.y, l.z])
		w.apply(st, PITCH, [1])
	w.line(STAN_LINE, _off(p, STAN_LINE_OFF))
	w.apply(st, STAN_FINAL_CODE, STAN_FINAL_ARGS)
	var q := _off(p, 0.0)
	w.text(st, Vector2(q + STAN_FINAL_AT.x, STAN_FINAL_AT.y), _text(STAN_FINAL))
	w.apply(st, PITCH, [0])
	w.text(st, Vector2(q + STAN_TOTAL_X, STAN_FINAL_AT.y), total_text(shown))
	w.apply(st, PITCH, [1])
	return w.out


## The count (hundredths) printed with STAN_TOTAL: minutes v / 6000, seconds ((v - v % 100) / 100) % 60, hundredths v % 100.
static func total_text(v: int) -> String:
	return STAN_TOTAL % [v / 6000, ((v - v % 100) / 100) % 60, v % 100]


## RankTrai's draws with the slide `p`: the six labels left at 64 and the values (Training.rows) right-aligned on 548.
static func training(f: SysFont, p: float, rows: Array) -> Array:
	var w := _Writer.new(f)
	var st := w.start()
	for k in TRAIN_TEXTS.size():
		var x := _off(p, TRAIN_OFF - TRAIN_OFF_STEP * k)
		var row: Array = rows[k] if k < rows.size() else ["", ""]
		w.text(st, Vector2(x + TRAIN_LABEL_X, TRAIN_Y[k]), TextBank.shared().text(TRAIN_TEXTS[k], row[0]))
		w.apply(st, PITCH, [0])
		w.text(st, Vector2(x + TRAIN_VALUE_X, TRAIN_Y[k]), row[1], true)
		w.apply(st, PITCH, [1])
	return w.out


## RankKarm's draws (FUN_002becb0) with the slide `p`: the run's name, Lv. and the level, the rule, the four stats, SOUL POINTS
## and the shown count `shown`.
static func legend(f: SysFont, p: float, name: String, level: int, stats: PackedByteArray, shown: int) -> Array:
	var w := _Writer.new(f)
	var st := w.start()
	var x := _off(p, LEGEND_NAME_OFF)
	w.apply(st, LEGEND_NAME_CODE)
	w.apply(st, "#X#Y%s", [x + LEGEND_NAME_AT.x, LEGEND_NAME_AT.y, name])
	w.apply(st, "$c0#C", [BLACK])
	w.apply(st, "#X#Y%s", [x + LEGEND_NAME_AT.x + SHADOW.x, LEGEND_NAME_AT.y + SHADOW.y, name])
	w.apply(st, LEGEND_AFTER_NAME, [GREY])
	x = _off(p, LEGEND_LV_OFF)
	w.text(st, Vector2(x + LEGEND_LV_AT.x, LEGEND_LV_AT.y), _text(LEGEND_LV))
	w.apply(st, "$P0")
	w.text(st, Vector2(x + LEGEND_LV_VALUE_X, LEGEND_LV_AT.y), "%d" % level)
	w.apply(st, "$P1")
	w.line(LEGEND_RULE, x)
	w.apply(st, "#F", [0])
	for i in LEGEND_STATS.size():
		x = _off(p, LEGEND_STAT_OFF[i])
		w.text(st, Vector2(x + LEGEND_STAT_X, LEGEND_STAT_Y[i]), _text(LEGEND_STATS[i]))
		w.apply(st, PITCH, [0])
		w.text(st, Vector2(x + LEGEND_STAT_VALUE_X, LEGEND_STAT_Y[i]), "%d" % (stats[i] if i < stats.size() else 0), true)
		w.apply(st, PITCH, [1])
	w.apply(st, "#F", [1])
	x = _off(p, 0.0)
	w.text(st, Vector2(x + LEGEND_POINTS_AT.x, LEGEND_POINTS_AT.y), _text(LEGEND_POINTS))
	w.apply(st, PITCH, [0])
	w.text(st, Vector2(x + LEGEND_POINTS_VALUE_X, LEGEND_POINTS_AT.y), "%d" % shown, true)
	w.apply(st, PITCH, [1])
	return w.out


## The Diagram's texts at `at` (FUN_002c2da0): the four labels, then the values of 100 and more (FUN_002c2f18).
static func diagram_texts(f: SysFont, at: Vector2, values: PackedByteArray, scale := 1.0) -> Array:
	var w := _Writer.new(f)
	var st := SysFont.State.new()
	w.apply(st, "#C", [GREY])                      # FUN_00190990
	w.apply(st, DIAGRAM_SETUP, DIAGRAM_SETUP_ARGS)
	var c := diagram_centre(at, scale)
	var r := EeMem.f(scale * DIAGRAM_REACH)
	var spots := [Vector2(c.x, c.y - r - DIAGRAM_LABEL_UP), Vector2(c.x - r, c.y - DIAGRAM_LABEL_UP),
		Vector2(c.x, c.y + r - DIAGRAM_LABEL_UP), Vector2(c.x + r, c.y - DIAGRAM_LABEL_UP)]
	for i in LEGEND_STATS.size():
		w.centred(st, spots[i], _text(LEGEND_STATS[i]))
	for i in LEGEND_STATS.size():
		var v := float(values[i]) if i < values.size() else 0.0
		if v >= DIAGRAM_MAX:
			w.centred(st, diagram_spot(at, i, scale) + Vector2(0, DIAGRAM_VALUE_DOWN), DIAGRAM_VALUE % int(v))
	return w.out


## The diagram's centre: its place less 8 x the scale.
static func diagram_centre(at: Vector2, scale := 1.0) -> Vector2:
	return at + Vector2.ONE * EeMem.f(scale * -DIAGRAM_SHIFT)


## Stat i's turn: (i + 1) / 4 wrapped into [0, 1) (0.25, 0.5, 0.75, 0).
static func diagram_turn(i: int) -> float:
	return fposmod((i + 1) * 0.25, 1.0)


## Stat i's spot 88 out (the crown's centre 8 above, FUN_002c2b10; the value's text 16 below it).
static func diagram_spot(at: Vector2, i: int, scale := 1.0) -> Vector2:
	var c := diagram_centre(at, scale)
	var a := diagram_turn(i)
	return Vector2(c.x + cos(a * TAU) * DIAGRAM_REACH * scale, c.y - sin(a * TAU) * DIAGRAM_REACH * scale)


## Stat i's crown centre (FUN_002c2b10): its spot, 8 lower.
static func crown_at(at: Vector2, i: int, scale := 1.0) -> Vector2:
	return diagram_spot(at, i, scale) + Vector2(0, DIAGRAM_CROWN_DOWN)


## FUN_002c2d50: stat i's crown shows at 100 and more.
static func crowned(values: PackedByteArray, i: int) -> bool:
	return i < values.size() and values[i] >= DIAGRAM_MAX


## The polygon's points (FUN_002c2f18): the centre, then the four corners.
static func diagram_points(at: Vector2, values: PackedByteArray, scale := 1.0) -> PackedVector2Array:
	var c := diagram_centre(at, scale)
	var out := PackedVector2Array([c])
	for i in LEGEND_STATS.size():
		var v := float(values[i]) if i < values.size() else 0.0
		var r := EeMem.f(EeMem.f(EeMem.f(EeMem.f(v * DIAGRAM_SPAN) / DIAGRAM_MAX) + DIAGRAM_BASE) * scale) if v < DIAGRAM_MAX \
				else EeMem.f(scale * DIAGRAM_FULL)
		var a := diagram_turn(i)
		out.append(Vector2(c.x + r * cos(a * TAU), c.y - r * sin(a * TAU)))
	return out


## A colour of FUN_00124d88 / FUN_00125128, its alpha x `k`, as the GS takes it (FUN_0011a9c8: the channels x 255, the alpha
## x 128, truncated, 255 at most) in the `tri` convention (alpha 1 = the GS's 0x80).
static func gs(c: Color, k := 1.0) -> Color:
	return Color(mini(int(c.r * 255.0), 255) / 255.0, mini(int(c.g * 255.0), 255) / 255.0, mini(int(c.b * 255.0), 255) / 255.0,
			mini(int(c.a * k * 128.0), 255) / 128.0)


static func _text(t: Array) -> String:
	return TextBank.shared().text(t[0], t[1])


## The text and rule calls of a results draw, in the game's call order.
class _Writer:
	var f: SysFont
	var out := []

	func _init(font: SysFont) -> void:
		f = font

	## FUN_00190990 (the reset and `#C` grey) and SETUP.
	func start() -> SysFont.State:
		var st := SysFont.State.new()
		apply(st, "#C", [GREY])
		apply(st, SETUP, SETUP_ARGS)
		return st

	func apply(st: SysFont.State, fmt: String, args := []) -> void:
		_runs(f.apply(st, fmt, args))

	## FUN_00190ce8 on one line: `t` centred on `at` (no copy).
	func centred(st: SysFont.State, at: Vector2, t: String) -> void:
		_runs(f.centred(st, at, t))

	## FUN_00190bd8: `text` at the pen (FUN_00190a00: `#X#Y`), black at + 3, then `#C` grey; `right_aligned` FUN_00191218 (its
	## FUN_00191018: the pen x less the text's measure on the state).  The texts are one line each.
	func text(st: SysFont.State, at: Vector2, t: String, right_aligned := false) -> void:
		for k in 2:
			var d := at + SHADOW * k
			apply(st, "#X#Y", [d.x - (f.advance(st, t).x if right_aligned else 0.0), d.y])
			apply(st, t)
			apply(st, "#C", [GREY if k else BLACK])

	## FUN_002d8fa0 with its slide `dx`: the rule (FUN_002d8e58: the rect, then its outline 1 pixel wider each side) and the same
	## black 3 pixels lower right; the packets are prepended, so drawn back to front: the shadow's outline and rect, the outline,
	## the rect.  All of it under the texts (entries 0x1ff3 .. 0x1ff6), as `BattleText.order` draws triangles: FUN_00120990 links
	## RankStan's by the depth 1 in the table's far part (mode 1, 0.12 of it) and RankKarm's by 0.4 at 0x1ff0 (mode 2) [C code].
	func line(r: Rect2, dx: float) -> void:
		var at := r.position + Vector2(dx, 0)
		var main := Rect2(at, r.size)
		var shadow := Rect2(at + SHADOW, r.size)
		for q in [[shadow.grow(1.0), LINE_SHADOW], [shadow, LINE_SHADOW], [main.grow(1.0), LINE_OUTLINE], [main, LINE_COLOUR]]:
			_rect(q[0], q[1])

	## FUN_00190a00 (`right_aligned`: FUN_00191018, the pen less the text's measure): `t` at `at` without a shadow.
	func plain(st: SysFont.State, at: Vector2, t: String, right_aligned := false) -> void:
		apply(st, "#X#Y", [at.x - (f.advance(st, t).x if right_aligned else 0.0), at.y])
		apply(st, t)

	## FUN_002d8498 (`out` BAND_OUT) / FUN_002d8100 (`out` 0) over `r`: a fan of `ca` from the centre over the rectangle
	## BAND_INSET in (centre, its corners clockwise, the first again), and a strip of ten from the outer corners (`out` further
	## out left and right) in `cb` to the inner ones in `ca`, round once; the alphas x `k` (`gs`).
	func band(r: Rect2, ca: Color, cb: Color, k := 1.0, out := BAND_OUT) -> void:
		var a := ResultsScreen.gs(ca, k)
		var b := ResultsScreen.gs(cb, k)
		var i0 := r.position + Vector2.ONE * BAND_INSET
		var i1 := r.end - Vector2.ONE * BAND_INSET
		var inner := [i0, Vector2(i1.x, i0.y), i1, Vector2(i0.x, i1.y)]
		var outer := [r.position - Vector2(out, 0), Vector2(r.end.x + out, r.position.y), r.end + Vector2(out, 0),
			Vector2(r.position.x - out, r.end.y)]
		var fp := PackedVector2Array([(r.position + r.end) * 0.5])
		var fc := PackedColorArray([a])
		for q in 5:
			fp.append(inner[q % 4])
			fc.append(a)
		fan(fp, fc)
		var sp := PackedVector2Array()
		var sc := PackedColorArray()
		for q in 5:
			sp.append_array([outer[q % 4], inner[q % 4]])
			sc.append_array([b, a])
		strip(sp, sc)

	## FUN_002c6f88: a bar of three slanted quads in `c` (its alpha x k x SLANT_FADE): the bar over `r`'s width and two stubs
	## SLANT_GAP apart after it, h / 2 and h / 4 long, to the right (flags bit 0 clear) or the left; each quad's top SLANT_LEAN
	## right of its bottom (bit 0 or bit 1 alone: left).
	func slant(r: Rect2, c: Color, k: float, flags: int) -> void:
		var lean := SLANT_LEAN * (-1.0 if flags & 1 else 1.0) * (-1.0 if flags & 2 else 1.0)
		var spans := [Vector2(r.position.x, r.end.x)]
		var half := r.size.y * 0.5
		for n in 2:
			var last: Vector2 = spans[-1]
			if flags & 1:
				spans.append(Vector2(last.x - SLANT_GAP - half, last.x - SLANT_GAP))
			else:
				spans.append(Vector2(last.y + SLANT_GAP, last.y + SLANT_GAP + half))
			half *= 0.5
		for n in 3:
			var col := ResultsScreen.gs(c, k * SLANT_FADE[n])
			var sp: Vector2 = spans[n]
			strip(PackedVector2Array([Vector2(sp.x + lean, r.position.y), Vector2(sp.x - lean, r.end.y),
				Vector2(sp.y + lean, r.position.y), Vector2(sp.y - lean, r.end.y)]), PackedColorArray([col, col, col, col]))

	## A triangle strip (FUN_00124d88): triangles (i, i + 1, i + 2), mixed.
	func strip(p: PackedVector2Array, c: PackedColorArray) -> void:
		for i in p.size() - 2:
			_tri(PackedVector2Array([p[i], p[i + 1], p[i + 2]]), PackedColorArray([c[i], c[i + 1], c[i + 2]]))

	## A triangle fan (FUN_00125128): triangles (0, i, i + 1), mixed.
	func fan(p: PackedVector2Array, c: PackedColorArray) -> void:
		for i in range(1, p.size() - 1):
			_tri(PackedVector2Array([p[0], p[i], p[i + 1]]), PackedColorArray([c[0], c[i], c[i + 1]]))

	func _tri(p: PackedVector2Array, c: PackedColorArray) -> void:
		out.append({tri = {points = p, colors = c, blend = SysFont.BLEND_MIX}})

	## `t`'s lines on the second text engine (FUN_00190618(1): KanjiFont.line_pieces with its codes) from `at` with `st`: the
	## glyph runs ({kanji}) and the icons as the system font's runs (SysFont.icon_run, palette 0).
	func kanji(at: Vector2, t: String, st: KanjiFont.State) -> void:
		var kf := KanjiFont.shared()
		if not kf.ok:
			return
		for piece in kf.line_pieces(t, at, st):
			if piece.has("icon"):
				var r := f.icon_run(piece.icon, 0, SysFont.PRIORITY)
				if not r.is_empty():
					out.append({text = r})
			elif piece.has("quads"):              # a `%@` cell draws nothing itself
				out.append({kanji = piece})

	func _rect(r: Rect2, c: Color) -> void:
		var pts := [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]
		for t in [[0, 1, 2], [0, 2, 3]]:
			out.append({tri = {points = PackedVector2Array([pts[t[0]], pts[t[1]], pts[t[2]]]),
				colors = PackedColorArray([c, c, c]), blend = SysFont.BLEND_MIX}})

	func _runs(r: Array) -> void:
		for x in r:
			out.append({text = x})
