class_name VsTexts
extends RefCounted
## The battle load's texts over the VS picture (docs/03 2.4.1 "The VS texts"): FUN_0019fd40 [B03] (FUN_0019fd00 [A10]), which scene 8's
## step (FUN_001a7e70's case 2 [B03], `BattleLoad._scene`) calls every frame once the stage is in, after the not-shown jingle block and
## before the dim's wait: from the load's first frame to the frame that ends it, whether the fighters are ready or not.  [C code, B03;
## C capture: the window shots of an attract bout's load (the title, the names, the logo)]
##
## * **The title** (skipped while the curtain closes, FUN_001f1068() = 1 [`Curtain.State.CLOSING`], or the white fade's copy word
##   DAT_0041a774 is 1 [`Curtain.copy_armed`]; the names then draw whatever the mode): after the reset and `$P1`, an attract bout
##   (DAT_00419d1c 1 .. 2) shows DEMONSTRATION (text 0x6000148; with the mode 0x13 nothing and no names), else by the mode copy
##   DAT_00419e48 [A10] (FUN_001a8b10's copy of the mode DAT_00419d1e; the port reads the mode): 1 STANDARD MODE (text 0x6000001)
##   over STAGE %d (0x60000b4, the battle DAT_00419d20) or FINAL STAGE (0x60000bd) at battle 9, 0xd VERSUS, 0x1a TRAINING MODE,
##   0x1b LEGEND MODE (0x6000003) over FINAL BATTLE (0x60000a5) when FUN_001a1e18(1) (battle > 7) or BATTLE %d (0x60000c2); 7 /
##   10 / 0x10 / 0x13 nothing and no names; 3 / 8 / 0xb / 0x12 / 0x15 / 0x16 / 0x19 and 0x14 text 0 (bank 0's string 0 [open: the
##   banks' index starts at 0x6000001; they are the console's modes], 0x14 with DAT_00419d24 = 1 the STAGE %d line too, else no
##   names); any other mode draws `$m#z#C` (1, 1, white) and "STAGE %d" centred on (320, 30) without shadows.  A line is the medium
##   font centred on x 320 (the title at y 30, the subtitle at 60): white at priority 3 (`#C$p3%s$p0`, the subtitle's `#z#C$p3%s$p0`
##   with 1, 1, white), then under `$b1` three black copies (`#z#C%s`) at priority 2: scale 1.01 / 1.03 / 1.05 (B03 0x4c13f0 .. 0x4c1418,
##   doubles), 2 / 4 / 7 px lower, the colour words 0xd8000000 / 0x80000000 / 0x20000000.
## * **The names** (per side, from a reset, `$P1$m`): in versus (the mode copy 0xd) the incumbent DAT_004197d4's win count (+0x51e8, at
##   most 999) as `#z#C%d WIN` / `WINS` centred on (120 / 520, 300); then `$P0` and the fighter's hand-kerned profile name (FUN_001f0b20
##   [B03] on the id +0x2320, or 0x80, the Legend record's name FUN_002ffac8, for the computer's side DAT_00419d15 while DAT_0041a1f0 [B03]
##   is set) in the large font at 0.65, centred (FUN_001f0c90's mode 1 [B03]: the measure `$l#z$P1/%s`, x less half its width, y less
##   half its height) on (160 / 480, 379), y 299 when a boss fights (FUN_0022c100); a name whose half width crosses x 296 / 344 moves
##   out, and one that then crosses x 20 / 620 is squeezed to 276 px at x 158 / 482.  It draws four times, each from a reset
##   (`#X#Y#c%C$l#z#b$P1`, blend 1): the palette 0xe with (1.25, 1.125, 1, 1), then the palette 0xc in black at alpha 0.75 / 0.4 / 0.2, 1 /
##   2 / 4 steps of 2 px outward (the left one -2) and 2 / 4 / 7 px lower.
## * **The logo** (side 0's pass, with the names): the scene task's +0x2c steps by 0.016666666 modulo 1 (`pulse`; FUN_0012f688), p =
##   0.75 + 0.25 sin(pulse turns); SOULCALIBUR III (B03 0x4c1320: kerned, the glyph 2 the numeral III) in the small font centred on
##   (320, 432.25) additive (`$s%C$b2%i$b0`, (1.5, 1.55, 1.75, 0.19999999 p)), on (322, 434) blended ((1.2, 1.25, 0.9, 0.85 p)), and
##   black at 0.45 p on (322 + 4 p, 435) and (322 - 4 p, 435).
## * Each fighter's eye target +0x44d0 = (the opponent's head (slot 5 of its current array, +0x5640 / +0x5644) x 1.0999999, its y +
##   0.099999994 + 20, 0.29999998) is written every call; the VS set-up's eye mode 3 (BattleLoad.VS_VALUES) puts the head there.
## The 16:9 places (x 191.4214 / 448.57858 when FUN_0012cfb8 is set) are the renderer's wide-screen type, which the port has nowhere (its
## 4:3 fit, as the HUD's and the windows'; docs/03 2.4.1).  FUN_0019fd40 is called by the profile 4's step too (scene 8's case 4: then
## FUN_00199238), but the memory profile 4 is only set for the game mode 0x13, which the arcade never stores (docs/03 2.3) [C code].

const TITLE_AT := Vector2(320.0, 30.0)
const SUBTITLE_AT := Vector2(320.0, 60.0)
const PLAIN_SETUP := "$m#z#C"              # B03 0x4c12a8 (the default case)
const PREFIX := "$P1"                      # B03 0x4c1288
const MEDIUM := "$m"                       # B03 0x4c12b0
const LINE_MAIN := "#C$p3%s$p0"            # B03 0x4c12b8
const LINE_SUB := "#z#C$p3%s$p0"           # B03 0x4c12e0
const LINE_SHADOW := "#z#C%s"              # B03 0x4c12d0
const BLEND_ON := "$b1"                    # B03 0x4c12c8
const BLEND_OFF := "$b0"                   # B03 0x4c12d8
const PROP_OFF := "$P0"                    # B03 0x4c12f0
const SIDE_SETUP := "$P1$m"                # B03 0x4c12f8
const SHADOW_DY := [2.0, 4.0, 7.0]         # the black copies' y less the line's: 32 / 34 / 37 on 30, 62 / 64 / 67 on 60
const SHADOW_SX := [1.01, 1.03, 1.05]      # B03 0x4c13f0 .. 0x4c1418 (doubles)
const SHADOW_WORDS := [0xd8000000, 0x80000000, 0x20000000]
const WHITE := -1
const TITLE_STANDARD := 0x6000001
const TITLE_LEGEND := 0x6000003
const DEMONSTRATION := 0x6000148
const STAGE_LINE := 0x60000b4              # STAGE %d
const FINAL_STAGE := 0x60000bd
const FINAL_STAGE_BATTLE := 9
const BATTLE_LINE := 0x60000c2             # BATTLE %d
const FINAL_BATTLE := 0x60000a5
const FINAL_BATTLE_AFTER := 7              # FUN_001a1e18(1) in mode 0x1b: DAT_00419720 > 7
const VERSUS := "VERSUS"                   # B03 0x4c12a0
const TRAINING := "TRAINING MODE"          # B03 0x4c1290
const MODE_STAGE_LINE := 0x14              # the case with DAT_00419d24 (BattleLoad.G_TEXT_IF)
const NO_NAMES_MODES := [7, 10, 0x10, 0x13]
const TEXT0_MODES := [3, 8, 0xb, 0x12, 0x15, 0x16, 0x19]
const MODE_PRACTICE := 0x13

const NAME_X := [160.0, 480.0]
const NAME_Y := 379.0
const NAME_Y_BOSS := 299.0
const NAME_SCALE := 0.65                   # 0x3f266666
const NAME_INNER := [296.0, 344.0]
const NAME_OUTER := [20.0, 620.0]
const NAME_SQUEEZED_X := [158.0, 482.0]
const NAME_SQUEEZED_W := 276.0
const NAME_STEP := [-2.0, 2.0]
const NAME_SHADOWS := [[1.0, 2.0, 0.75], [2.0, 4.0, 0.39999998], [4.0, 7.0, 0.19999999]]   # [steps out, y, alpha]
const NAME_CODE := 0xe
const SHADOW_CODE := 0xc
const NAME_COLOUR := Color(1.25, 1.125, 1.0, 1.0)
const NAME_MEASURE := "$l#z$P1/"           # of "$l#z$P1/%s" (B03 0x4c71d8)
const NAME_DRAW := "#X#Y#c%C$l#z#b$P1"     # B03 0x4c71e8
const NAME_BLEND := 1
const NAME_LAST_ID := 0xef                 # FUN_001f0c90 draws no id above it
const LEGEND_ID := 0x80                    # the Legend record's name (FUN_002ffac8)
const WINS_X := [120.0, 520.0]
const WINS_Y := 300.0
const WINS_MAX := 999
const WIN_ONE := "#z#C%d WIN"              # B03 0x4c1300
const WIN_MORE := "#z#C%d WINS"            # B03 0x4c1310

const LOGO := "$P1S$l2O$l1U$l1L$l2C$l1A$l1L$l1I$l1B$l2U$l1R\u0002$P0"   # B03 0x4c1320
const LOGO_GLOW := "$s%C$b2%i$b0"          # B03 0x4c1358
const LOGO_TEXT := "$s%C$b1%i$b0"          # B03 0x4c1368
const LOGO_GLOW_AT := Vector2(320.0, 432.25)
const LOGO_AT := Vector2(322.0, 434.0)
const LOGO_SHADOW_Y := 435.0
const LOGO_SHADOW_DX := 4.0
const LOGO_GLOW_RGB := Color(1.5, 1.55, 1.75)
const LOGO_GLOW_ALPHA := 0.19999999
const LOGO_RGB := Color(1.1999999, 1.25, 0.9)
const LOGO_ALPHA := 0.84999996
const LOGO_SHADOW_ALPHA := 0.45
const PULSE_STEP := 0.016666666            # the scene task's +0x2c a call
const PULSE_BASE := 0.75
const PULSE_DEPTH := 0.25

const F_EYE_TARGET := 0x44d0               # fighter: the look target the VS puts on the opponent's head
const HEAD_AT := 0x170                     # slot 5 of the array: 0x54d0 + 0x170 = +0x5640 (x), +0x5644 (y)
const EYE_X := 1.0999999
const EYE_Y_ADD := 0.099999994
const EYE_Y_RAISE := 20.0
const EYE_Z_WORD := 0x3e999999             # 0.29999998
const F_VERSUS_WINS := 0x51e8

var shown := false                         # a call happened (the load's scene step ran)
var title := ""                            # the title line ("" none: the texts of the open cases are not drawn)
var subtitle := ""
var plain := ""                            # the default case's centred line (no shadows), a format taking the battle
var names := false
var ids: Array[int] = [0, 0]               # the name ids (+0x2320, LEGEND_ID)
var wins: Array[int] = [0, 0]              # versus: the incumbent's win count (0 none)
var battle := 0
var low := false                           # FUN_0022c100: a boss fights, the names at NAME_Y_BOSS
var pulse := 0.0                           # the scene task's +0x2c
var record_name := ""                      # FUN_002ffac8: the Legend opponent's record name (the host's), for LEGEND_ID


## One call of FUN_0019fd40 for the load `ld`: what it draws, the logo's pulse and the eye targets.
func frame(ld: BattleLoad) -> void:
	var vm := ld.vm
	var m := ld.m
	var round := ld.round
	shown = true
	title = ""
	subtitle = ""
	plain = ""
	names = true
	battle = vm.gs16(Bout.G_BATTLE)
	var mode := vm.gs16(HitReact.G_MODE_ID)
	var kind := vm.gs8(RoundFlow.G_SPECIAL)
	var curtain: Curtain = round.screen.curtain if round.screen else null
	var skip := curtain != null and (curtain.state() == Curtain.State.CLOSING or curtain.copy_armed)
	if not skip:
		_choose(vm, mode, kind)
	low = ld.boss()
	var inc := vm.gs32(MotionVM.G_INCUMBENT)
	var legend := vm.gs8(RoundFlow.G_LEGEND_RANK) != 0
	var side := vm.gs8(Bout.G_COMPUTER_SIDE)
	for k in 2:
		var f: int = round.fighters[k]
		var id := m.s16(f + MotionVM.F_ID)
		if legend and side == k:
			id = LEGEND_ID
		ids[k] = id
		wins[k] = 0
		if mode == GameFlow.MODE_VERSUS and f == inc and m.has(f + F_VERSUS_WINS, 2):
			wins[k] = mini(m.s16(f + F_VERSUS_WINS), WINS_MAX)
		if names and k == 0:
			pulse = _fmod1(EeMem.f(pulse + EeMem.f(PULSE_STEP)))
		_eyes(m, f)


## The title switch: the lines, and whether the names draw.
func _choose(vm: MotionVM, mode: int, kind: int) -> void:
	var bank := TextBank.shared()
	if kind > 0 and kind < 3:
		if mode == MODE_PRACTICE:
			names = false
		else:
			title = bank.text(DEMONSTRATION, "DEMONSTRATION")
		return
	match mode:
		GameFlow.MODE_STANDARD:
			title = bank.text(TITLE_STANDARD, "STANDARD MODE")
			subtitle = bank.text(FINAL_STAGE, "FINAL STAGE") if battle == FINAL_STAGE_BATTLE \
					else _fmt(bank.text(STAGE_LINE, "STAGE %d"), battle)
		GameFlow.MODE_VERSUS:
			title = VERSUS
		GameFlow.MODE_TRAINING:
			title = TRAINING
		GameFlow.MODE_LEGEND:
			title = bank.text(TITLE_LEGEND, "LEGEND MODE")
			subtitle = bank.text(FINAL_BATTLE, "FINAL BATTLE") if battle > FINAL_BATTLE_AFTER \
					else _fmt(bank.text(BATTLE_LINE, "BATTLE %d"), battle)
		MODE_STAGE_LINE:
			names = vm.gs32(BattleLoad.G_TEXT_IF) == 1
			if names:
				subtitle = _fmt(bank.text(STAGE_LINE, "STAGE %d"), battle)
		_:
			if mode in NO_NAMES_MODES:
				names = false
			elif not mode in TEXT0_MODES:
				plain = bank.text(STAGE_LINE, "STAGE %d")


static func _fmt(t: String, n: int) -> String:
	return t.replace("%d", str(n))


## The eye target +0x44d0 from the opponent's head (slot 5 of its current array).
static func _eyes(m: EeMem, f: int) -> void:
	var o := m.u32(f + MotionVM.F_OPP)
	if o == 0 or not m.has(o + 0xb90, 4) or not m.has(f + F_EYE_TARGET, 12):
		return
	var head := o + WorldStep.ARRAYS + m.s32(o + 0xb90) * WorldStep.ARRAY_STRIDE + HEAD_AT
	if not m.has(head, 8):
		return
	m.w32(f + F_EYE_TARGET + 8, EYE_Z_WORD)
	m.wf(f + F_EYE_TARGET, EeMem.f(m.f32(head) * EeMem.f(EYE_X)))
	m.wf(f + F_EYE_TARGET + 4, EeMem.f(EeMem.f(m.f32(head + 4) + EeMem.f(EYE_Y_ADD)) + EYE_Y_RAISE))


## FUN_0012f688(x, 1.0) for x >= 0: x less its whole part.
static func _fmod1(x: float) -> float:
	return EeMem.f(x - floorf(x)) if x >= 1.0 else x


## The logo's brightness: 0.75 + 0.25 sin(pulse turns) (FUN_001009b8).
func glow() -> float:
	return EeMem.f(BoutCamera.sin_t(pulse) * PULSE_DEPTH + PULSE_BASE)


## This frame's runs ({text: run}, BattleText.draws' form) on the system fonts `f`, in the game's call order.
func draws(f: SysFont) -> Array:
	var out := []
	if not shown or not f.ok:
		return out
	var st := SysFont.State.new()
	if title != "" or subtitle != "" or plain != "":
		_runs(out, f.apply(st, PREFIX))
	if plain != "":
		_runs(out, f.centred(st, TITLE_AT, PLAIN_SETUP, [1.0, 1.0, WHITE]))
		_runs(out, f.centred(st, TITLE_AT, plain, [battle]))
	if title != "":
		_line(f, st, out, TITLE_AT, title, false)
	if subtitle != "":
		_line(f, st, out, SUBTITLE_AT, subtitle, true)
	_runs(out, f.apply(st, PROP_OFF))
	for k in 2:
		st.reset()
		_runs(out, f.apply(st, SIDE_SETUP))
		if wins[k] > 0:
			_runs(out, f.centred(st, Vector2(WINS_X[k], WINS_Y), WIN_ONE if wins[k] == 1 else WIN_MORE,
					[1.0, 1.0, WHITE, wins[k]]))
		_runs(out, f.apply(st, PROP_OFF))
		if names:
			_name(f, st, out, k)
			if k == 0:
				_logo(f, st, out)
	return out


## A title line: `$m`, the white line at priority 3, then `$b1` and the three black copies, `$b0`.
func _line(f: SysFont, st: SysFont.State, out: Array, at: Vector2, t: String, sub: bool) -> void:
	_runs(out, f.apply(st, MEDIUM))
	if sub:
		_runs(out, f.centred(st, at, LINE_SUB, [1.0, 1.0, WHITE, t]))
	else:
		_runs(out, f.centred(st, at, LINE_MAIN, [WHITE, t]))
	_runs(out, f.apply(st, BLEND_ON))
	for i in 3:
		_runs(out, f.centred(st, at + Vector2(0.0, SHADOW_DY[i]), LINE_SHADOW, [SHADOW_SX[i], 1.0, SHADOW_WORDS[i], t]))
	_runs(out, f.apply(st, BLEND_OFF))


## Side k's name: the fit (FUN_001f0ba8's width at 0.65), then FUN_001f0c90 four times.
func _name(f: SysFont, st: SysFont.State, out: Array, k: int) -> void:
	st.reset()
	var name := name_text(f, ids[k])
	if name == "":
		return
	var w := measure(f, name, Vector2(NAME_SCALE, NAME_SCALE)).x
	var half := EeMem.f(w * 0.5)
	if w <= 0.0:
		w = 1.0
	var x: float = NAME_X[k]
	var sx := NAME_SCALE
	if k == 0:
		if NAME_INNER[0] < x + half:
			x = EeMem.f(x - EeMem.f(x + half - NAME_INNER[0]))
			if x - half < NAME_OUTER[0]:
				x = NAME_SQUEEZED_X[0]
				sx = EeMem.f(EeMem.f(NAME_SQUEEZED_W / w) * EeMem.f(NAME_SCALE))
	elif x - half < NAME_INNER[1]:
		x = EeMem.f(x + EeMem.f(NAME_INNER[1] - (x - half)))
		if NAME_OUTER[1] < x + half:
			x = NAME_SQUEEZED_X[1]
			sx = EeMem.f(EeMem.f(NAME_SQUEEZED_W / w) * EeMem.f(NAME_SCALE))
	var y := NAME_Y_BOSS if low else NAME_Y
	var step: float = NAME_STEP[k]
	_name_at(f, st, out, name, Vector2(x, y), sx, NAME_CODE, NAME_COLOUR)
	for sh in NAME_SHADOWS:
		_name_at(f, st, out, name, Vector2(x + step * sh[0], y + sh[1]), sx, SHADOW_CODE, Color(0.0, 0.0, 0.0, EeMem.f(sh[2])))


## FUN_001f0c90's mode 1: `name` centred on `at` at the scale (sx, 0.65), then `#X#Y#c%C$l#z#b$P1` and the name, from a reset.
func _name_at(f: SysFont, st: SysFont.State, out: Array, name: String, at: Vector2, sx: float, code: int, colour: Color) -> void:
	st.reset()
	var size := measure(f, name, Vector2(sx, NAME_SCALE))
	var pen := Vector2(at.x - EeMem.f(size.x * 0.5), at.y - EeMem.f(size.y * 0.5))
	_runs(out, f.apply(st, NAME_DRAW, [pen.x, pen.y, code, colour, sx, NAME_SCALE, NAME_BLEND]))
	_runs(out, f.apply(st, name))


## FUN_001f0ba8: the pen's advance over `$l#z$P1/` + the name at `scale` from a reset state.
static func measure(f: SysFont, name: String, scale: Vector2) -> Vector2:
	return f.advance(SysFont.State.new(), NAME_MEASURE + name, [scale.x, scale.y])


## FUN_001f0b20: the profile record's kerned name, or the Legend record's (LEGEND_ID); "" for none or an id past NAME_LAST_ID.
func name_text(f: SysFont, id: int) -> String:
	if id < 0 or id > NAME_LAST_ID:
		return ""
	if id == LEGEND_ID:
		return f.kern(record_name) if record_name != "" else ""
	return f.profile_name(id, Roster.name_of(id))


## The logo: the additive glow, the gold text, the two black copies apart by 4 p.
func _logo(f: SysFont, st: SysFont.State, out: Array) -> void:
	var p := glow()
	st.reset()
	var c := LOGO_GLOW_RGB
	_runs(out, f.centred(st, LOGO_GLOW_AT, LOGO_GLOW, [Color(c.r, c.g, c.b, EeMem.f(p * EeMem.f(LOGO_GLOW_ALPHA))), LOGO]))
	c = LOGO_RGB
	_runs(out, f.centred(st, LOGO_AT, LOGO_TEXT, [Color(c.r, c.g, c.b, EeMem.f(p * EeMem.f(LOGO_ALPHA))), LOGO]))
	var black := Color(0.0, 0.0, 0.0, EeMem.f(p * EeMem.f(LOGO_SHADOW_ALPHA)))
	var dx := EeMem.f(p * LOGO_SHADOW_DX)
	for sx in [1.0, -1.0]:
		_runs(out, f.centred(st, Vector2(LOGO_AT.x + sx * dx, LOGO_SHADOW_Y), LOGO_TEXT, [black, LOGO]))


static func _runs(out: Array, runs: Array) -> void:
	for r in runs:
		out.append({text = r})
