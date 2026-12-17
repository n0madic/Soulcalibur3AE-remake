class_name NowLoading
extends RefCounted
## NOW LOADING (FUN_00191e70 [B03], docs/05 4.1 "NOW LOADING"): text 0x600014c in the medium system font at the proportional
## pitch, scaled (0.7, 0.84375), pulsing over its frames t with p = (sin(0.02 t turns) + 1) / 2 (FUN_00100ae0 takes turns: a
## period of 50 frames).  t counts from the first draw after a gap of 21 frames or more (DAT_003dd110 / DAT_003dd114 against the
## frame counter DAT_00398f88; the game keeps one pair, each host here its own).  The text's pass: `$m#z$P1#C$b1#A#Z` with
## the colour word g << 24 | g << 16 | g << 8 | int(0.875 g) (g = min(int(255 p), 255); red is the low byte, so the text is a
## little cyan), blend 1 and the alpha sqrt(p) (FUN_00100e58 / FUN_00100d88: log, exp); then its shadow 2 px lower, `$c12$I23#A`:
## the colour code 12, black, the alpha p^1.25 / 2, queued after the text and so drawn under it (the ordering table prepends);
## then `$b0`.  Mode 1 draws centred on the point (FUN_0011f6c8: FUN_00192260, the select's confirmed RANDOM box), mode 2
## right-aligned on it (FUN_00191018: FUN_00192280, the battle load and the curtain).  [C code, 2026-11-27; the colour code the
## text's pass inherits is the select's reset 0 (FUN_00190990 before its box) and taken as 0 for the others: L]

const TEXT_ID := 0x600014c
const TEXT_FALLBACK := "NOW LOADING"
const CENTRED := 1                        # FUN_00192260
const RIGHT := 2                          # FUN_00192280
const GAP := 21                           # a gap this long restarts the pulse (sltiu 0x15)
const RATE := 0.02                        # turns a frame (0x3ca3d70a)
const RED := 0.875                        # the colour word's low byte (0x3f600000)
const SCALE := Vector2(0.7, 0.84375)      # `#z`: the double 0.7f and 0x3feb000000000000
const DEPTH := 0.08                       # `#Z`: DAT_003dd118, which the draw sets to 0.08 after
const TEXT_CODE := "$m#z$P1#C$b1#A#Z"     # B03 0x4c05b8
const SHADOW_CODE := "$c12$I23#A"         # B03 0x4c05d0
const END_CODE := "$b0"                   # B03 0x4c05e0
const SHADOW_DY := 2.0
const SHADOW_POW := 1.25
const SHADOW_ALPHA := 0.5

var _start := 0
var _last := -1000000


## The pulse's frame at the game frame `now` (DAT_00398f88 - DAT_003dd110): a draw `GAP` frames or more after the last one, or
## before it, starts it over.
func frames(now: int) -> int:
	if now < _last or now - _last >= GAP:
		_start = now
	_last = now
	return now - _start


## p after `t` frames: (sin(0.02 t turns) + 1) / 2, the angle a float32 product.
static func pulse(t: int) -> float:
	var turns := StageAnim.f32(StageAnim.f32(float(t)) * StageAnim.f32(RATE))
	return StageAnim.f32((StageAnim.f32(sin(TAU * turns)) + 1.0) * 0.5)


## The `#C` word for p: g = min(int(255 p), 255) in the alpha, blue and green bytes, int(0.875 g) in the red.
static func colour_word(p: float) -> int:
	var g := mini(int(StageAnim.f32(p * 255.0)), 255)
	var r := int(StageAnim.f32(float(g) * RED))
	return (g << 24) | (g << 16) | (g << 8) | r


## The text's `#A` (sqrt p) and the shadow's (p^1.25 / 2), 0 for p 0.
static func alphas(p: float) -> Vector2:
	if p <= 0.0:
		return Vector2.ZERO
	return Vector2(sqrt(p), pow(p, SHADOW_POW) * SHADOW_ALPHA)


## The runs of one draw at pulse frame `t`, `mode` CENTRED or RIGHT on `at` (the game's 640 x 448 frame), in the order to draw
## them (the shadow first); empty without the font.
static func runs(sf: SysFont, text: String, at: Vector2, mode: int, t: int) -> Array:
	if not sf.ok:
		return []
	var p := pulse(t)
	var a := alphas(p)
	var st := SysFont.State.new()
	sf.apply(st, TEXT_CODE, [SCALE.x, SCALE.y, colour_word(p), a.x, DEPTH])
	var body := _place(sf, st, text, at, mode)
	sf.apply(st, SHADOW_CODE, [a.y])
	var shadow := _place(sf, st, text, at + Vector2(0, SHADOW_DY), mode)
	sf.apply(st, END_CODE)
	return shadow + body


static func _place(sf: SysFont, st: SysFont.State, text: String, at: Vector2, mode: int) -> Array:
	if mode == CENTRED:
		return sf.centred(st, at, text)
	st.pen = Vector2(at.x - (sf.advance(st, text).x if mode == RIGHT else 0.0), at.y)
	return sf.apply(st, text)


## Draws NOW LOADING on `ci` (its transform the 640 x 448 frame) at pulse frame `t`.
static func draw(ci: CanvasItem, sf: SysFont, at: Vector2, mode: int, t: int) -> void:
	for r in runs(sf, TextBank.shared().text(TEXT_ID, TEXT_FALLBACK), at, mode, t):
		sf.draw_run(ci, r, r.modulate)
