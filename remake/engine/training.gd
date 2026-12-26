class_name Training
extends RefCounted
## The training mode (game mode 0x1a; docs/03-engine-and-game-flow.md 2.4.1 "Training", docs/08 phase 5 stage F; B03 addresses):
## the game's time left (DAT_0041a0c0), its statistics block (0x4821b0, FUN_002f9720) that the results' RankTrai shows, and the
## training task TRAINI (FUN_002fa318 / FUN_002fa368, update FUN_002fa430) that runs at the start of every frame of a training
## bout: the computer's movement (the CPU modes, cycled with Start + left / right), the quickest K.O. time, each round's win / loss
## / draw, the damage dealt and taken (FUN_002fa1e0 from the damage pool), the combo damage, the hit labels and the score.  The
## game flow keeps the object for the whole game (GameFlow.training); each bout takes it in (Bout.set_training).
## The CPU mode sets the computer's side (FUN_002f9dc8, `apply_mode`: at each round's phase-1 frame 0 and at each change): the
## AI's levels for EASY / NORMAL / HARD, the dummies (AiDummy) for STAND and RANDOM GUARD.
## The hit labels, the combo test and the score read the human's
## statistics block (BattleStats: the event bits, the combo words, the guards of its total record).

const MODE := 0x1a
const SETTING := 300                       # ROUND TIME <TRAINING> (DAT_0055b75e, docs/04 5): below SETTING_MIN the game takes 300
const SETTING_MIN := 200
const RESUME_MIN := 60                     # FUN_001a22e0: the time a resumed game starts with, at least 60 s
const ROUNDS := 999999                     # FUN_001a0868 case 0x1a: the rounds to win
const G_TIME := 0x41a6c0                   # DAT_0041a0c0 (A10 0x41a6c0): the time left, the round time of the next set-up

enum { CPU_EASY, CPU_NORMAL, CPU_HARD, CPU_STAND, CPU_RANDOM_GUARD }
const CPU_MODES := 5
const CPU_LEVELS := [1, 2, 4]              # EASY / NORMAL / HARD: the AI's level and second level (FUN_002f9dc8)
const CPU_TEXTS := [0x600003f, 0x6000040, 0x6000041, 0x6000042, 0x6000043]     # FUN_002f9f38: CPU EASY .. CPU RANDOM GUARD
const CPU_NAMES := ["CPU EASY", "CPU NORMAL", "CPU HARD", "CPU STAND", "CPU RANDOM GUARD"]
const FLASH := 0x3c                        # +0x6c: frames the mode's text flashes after a change
const FLASH_BIT := 4                       # ... in the flash colour (0xff1999ff) while +0x6c & 4
const LEVER_FROM := 0x1f                   # phase 1's frames before the lever changes the mode

# The labels (FUN_002f9c38 into the message task MsgMan, FUN_002f9cc0, label tasks FUN_002faca8 / FUN_002faee0).
const LABEL_TEXTS := [0x6000037, 0x6000038, 0x6000039, 0x600003a, 0x600003c, 0x600003b, 0x600003d, 0x600003e]
const LABEL_NAMES := ["COMBO DAMAGE", "COUNTER", "STUN", "WALL HIT", "BREAK", "GUARD BREAK", "GUARD IMPACT", "JUST IMPACT"]
const LABEL_QUEUE := 8
const LABEL_GAP := 0x1e                    # frames between two labels leaving the queue
const LABEL_LIFE := 0x96
const LABEL_FADE := 0.59999996             # the fading label's alpha factor a frame, out at or below LABEL_OUT
const LABEL_OUT := 0.049999997
const LABEL_GROW := 0.19999999             # ... and its scale's step
## FUN_002faca8 / FUN_002faee0 by the human's side: the label's first x, where it eases to (x = (2 x + target) x LABEL_EASE a
## frame) while it lives and once it fades.
const LABEL_START := [-300.0, 740.0]
const LABEL_TARGET := [60.0, 380.0]
const LABEL_FADE_TARGET := [76.0, 364.0]
const LABEL_EASE := 0.33332998
## The human's hit bits (+0x46ec) in the order FUN_002fa430 tests them: [bit, label].
const HIT_LABELS := [[1, 6], [2, 7], [4, 4], [8, 5], [0x10, 1], [0x20, 2], [0x40, 3]]

## The damage numbers over the fighters (B03 FUN_00251c30 / FUN_00251a80 a hit's, FUN_00251dd0 / FUN_0037c860 the combo's).
const NUMBER_X := [152.0, 440.0]           # the computer on the left / right of the picture (HitSparks.screen_order)
const HIT_Y := 114.0
const HIT_ROW := 32.0                      # three rows in turn (DAT_00453660)
const HIT_ROWS := 3
const HIT_SPEED := -10.0                   # px a frame outward, slowing by HIT_SLOW; from HIT_CREEP on it fades
const HIT_SLOW := 0.5
const HIT_CREEP := -1.0
const HIT_LIFE := 0x24
const HIT_STRONG := 120                    # the hit's damage scale in %, from which its number is red
const NUMBER_FADE := 10                    # alpha steps a frame
const HIT_SCALE := 0.65
const TOTAL_Y := 150.0
const TOTAL_PALETTE := 8                   # `$c8`
const TOTAL_HOLD := 30
const TOTAL_SCALE := 0.79999995            # the size it shrinks to in 4 frames
const TOTAL_SHRINK := [0.20000005, 0.25]
const COUNT_MAX := 999
const DAMAGE_MAX := 99999
const ROUND_MAX := 99
const SCORE_MAX := 9999
const KO_NONE := [99, 59, 99]              # FUN_002f9698: 99'59"99, shown as --'--"--

const PAD_LEFT := 0x800
const PAD_RIGHT := 0x400
const PAD_START := 0x8000
const CURSOR_SOUND := 7                   # FUN_0019f3a0(0) outside the mode select's scene 7: sub-bank 0's entry 7

# The statistics block 0x4821b0 (FUN_002f9698 clears it at the game's start).
var ko := KO_NONE.duplicate()              # +1 .. +3: the quickest K.O. time (minutes, seconds, hundredths)
var damage := 0                            # +0x04 Total Damage
var received := 0                          # +0x08 Damage Received
var max_combo := 0                         # +0x0c Max Combo Damage
var impacts := 0                           # +0x10 guard and just impacts
var just := 0                              # +0x14 just impacts
var wins := 0                              # +0x18
var losses := 0                            # +0x1c
var draws := 0                             # +0x20
var mode_frames := PackedInt32Array([0, 0, 0, 0, 0])   # +0x24 .. +0x34: phase-2 frames in each CPU mode
var frames := 0                            # +0x38
var score := 0                             # +0x3c (the bookkeeping's, FUN_0026af90; RankTrai does not show it)
var stats := PackedByteArray()             # the human's statistics block of a bout a challenger stopped (Bout.set_training)

var setting := SETTING                     # the operator's ROUND TIME <TRAINING>
var seconds := SETTING:                    # DAT_0041a0c0: in a bout its global (the round writes it every fight frame), so a
	get:                                   # stopped or finished bout leaves the time it had
		return vm.gs32(G_TIME) if vm else seconds
	set(v):
		seconds = v
		if vm:
			vm.m.w32(MotionVM.g(G_TIME), v)

# The task of the running bout (FUN_002fa368).
var cpu_mode := CPU_EASY                   # +0x54
var flash := 0                             # +0x6c
var combo := 0.0                           # +0x60: the combo's damage so far
var dealt := 0.0                           # +0x64 / +0x68: the damage dealt / taken as floats
var taken := 0.0
var last_result := 0                       # +0x74: the round result FUN_002faaf0 saw last
var queue: Array = []                      # MsgMan's queue: [label, value]
var queue_wait := 0                        # MsgMan +0x78
var labels: Array = []                     # the label tasks: {label, value, left, fading, alpha, scale, x, target, draw}
## The width of a label's text at a scale (TrainingHud's system font), by which the right side's fading label keeps its right
## edge; unset (headless): no shift.
var measure := Callable()
var eye := Callable()                      # () -> Vector3: the drawn eye (the viewer's); the numbers' side of the picture
var measure_total := Callable()            # (text) -> Vector2: its size in the numbers' font at scale 1 (the HUD's)
var hits: Array = []                       # the hits' numbers: {value, percent, x, y, dir, speed, frame, alpha}
var hit_row := 0                           # the next one's row; goes on from bout to bout (DAT_00453660 is never cleared)
var total := {}                            # the running combo's: {value, x, y, frame, alpha}, empty while hidden
var label_cut := false                     # DAT_004821ac
var moves := 0                             # CPU mode changes whose CURSOR_SOUND is still to play (BoutSound)
var _held := 0                             # the human's pad last frame (the pressed word's edge)
var vm: MotionVM
var ai: Ai = null                          # the bout's computer players (Bout.enable_ai): apply_mode sets the computer's side


## FUN_0019f920's case 0x1a at the game's start: the time from the setting (below 200: 300) and the block cleared (FUN_002f9698).
func _init(round_time := SETTING) -> void:
	setting = round_time
	seconds = round_time if round_time >= SETTING_MIN else SETTING
	reset_stats()


## FUN_002f9698.
func reset_stats() -> void:
	ko = KO_NONE.duplicate()
	damage = 0
	received = 0
	max_combo = 0
	impacts = 0
	just = 0
	wins = 0
	losses = 0
	draws = 0
	mode_frames = PackedInt32Array([0, 0, 0, 0, 0])
	frames = 0
	score = 0
	stats = PackedByteArray()


## The time a resumed game starts with (FUN_001a22e0 for mode 0x1a: max(DAT_0041a0c0, 60), then FUN_0019f688).
func resume() -> void:
	seconds = maxi(seconds, RESUME_MIN)


## The training task's start (FUN_002fa368) in bout `machine`: the mode EASY, the float totals from the block, nothing queued;
## then the round's phase-1 frame 0 that the port's round 1 skips (RoundFlow.skip_intro): the mode applied (with the AI in, else
## Bout.enable_ai applies it) and the human's clock words cleared.
func begin_bout(machine: MotionVM) -> void:
	vm = machine
	cpu_mode = CPU_EASY
	flash = 0
	combo = 0.0
	dealt = float(damage)
	taken = float(received)
	last_result = 0
	queue = []
	queue_wait = 0
	labels = []
	label_cut = false
	hits = []
	total = {}
	_held = 0
	apply_mode()
	_clear_clock()


## The human's fighter (DAT_00419dd0) and the computer's (its +0x22cc).
func human() -> int:
	return vm.gs32(MotionVM.G_HUMAN)


func computer() -> int:
	return vm.gs32(MotionVM.G_COMPUTER)


func human_side() -> int:
	return vm.m.u8(MotionVM.g(Bout.G_HUMAN_SIDE))


## One frame of FUN_002fa430, at the frame's start: `pads` are both sides' held pads; while Start is held the human's left /
## right bits are taken out (the fighters read the rest).
func step(pads: PackedInt32Array) -> PackedInt32Array:
	if flash > 0:
		flash -= 1
	var h := human()
	if h == 0:
		return pads
	var m := vm.m
	var hs := human_side() & 1
	var held := pads[hs]
	var pressed := held & ~_held
	_held = held
	var ph := vm.gs32(MotionVM.G_PHASE)
	var stopped := vm.gs32(RoundFlow.G_RESULT_LOCK) != 0      # a challenger's stop (DAT_0041974c)
	if ph < 1 or ph > 3:
		_messages(stopped)                                    # MsgMan and its labels run in every phase
		return pads
	var t := vm.gs32(RoundFlow.G_PHASE_TIME)
	if ph == 1 and t == 0:
		if not stopped:
			apply_mode()
		_clear_clock()
	if ph == 3 and t == 0 and not stopped:
		if m.s32(computer() + RoundFlow.RESULT) == 1:
			_ko_time(h)
		if vm.gs16(RoundFlow.G_RESULT) == 0xc:
			score = compute_score(m.s32(h + BattleStats.TOTAL + BattleStats.R_GUARDS))
	if not (ph == 1 and t < LEVER_FROM) and not stopped and held & PAD_START:
		if pressed & PAD_RIGHT:                            # FUN_0019f3a0(0): the cursor sound (`moves`)
			moves += 1
			change_mode(1)
			apply_mode()
		if pressed & PAD_LEFT:
			moves += 1
			change_mode(-1)
			apply_mode()
	if held & PAD_START:
		pads = pads.duplicate()
		pads[hs] = held & ~(PAD_LEFT | PAD_RIGHT)
	var c := computer()
	m.w32(c + 0x3db0, 1)                                   # the computer's hit-class override (MotionVM.hit_class): none
	if cpu_mode == CPU_RANDOM_GUARD and combo == 0.0:      # FUN_002f9bf0: a counter-hit class or none at random
		var r := vm.rng.ai_rand(2)
		if r == 0:
			m.w32(c + 0x3db0, 6)
		elif r == 1:
			m.w32(c + 0x3db0, 1)
	_rounds(h, c)
	_hit_labels(h)
	_combo(h)
	_messages(stopped)
	if ph == 2:
		mode_frames[cpu_mode] += 1
		frames += 1
	return pads


## FUN_002f9d98: the next (+1) or previous (-1) CPU mode, wrapping; the text flashes (+0x6c = 60).
func change_mode(by: int) -> void:
	cpu_mode += by
	if cpu_mode > CPU_MODES - 1:
		cpu_mode = 0
	if cpu_mode < 0:
		cpu_mode = CPU_MODES - 1
	flash = FLASH


## FUN_002f9dc8 on the computer's fighter (the human's +0x22cc): EASY / NORMAL / HARD set the brain's levels (FUN_0022c8a0 and
## FUN_0022c918) and the control type 2; STAND the type 5 and RANDOM GUARD 0x60, each with its dummy reset (FUN_00237b18).
## Nothing without the AI.
func apply_mode() -> void:
	if ai == null:
		return
	var c := computer()
	if c == 0:
		return
	var side := vm.m.s8(c + AiBrain.F_SIDE)
	if cpu_mode <= CPU_HARD:
		var b := AiBrain.brain(side)
		ai.brains.set_level(b, CPU_LEVELS[cpu_mode])
		ai.brains.set_level2(b, CPU_LEVELS[cpu_mode])
		vm.m.w32(c + AiBrain.F_TYPE, Ai.TYPE_AI)
	else:
		vm.m.w32(c + AiBrain.F_TYPE, AiBrain.DUMMY_STAND if cpu_mode == CPU_STAND else AiBrain.DUMMY_GUARD)
		ai.brains.input_reset(side)


## The mode's text is in its flash colour this frame (FUN_002f9f38's colour: 0xff1999ff while +0x6c & 4, else white).
func flashing() -> bool:
	return flash & FLASH_BIT != 0


## The human's clock words +0x5180 .. +0x51ac at 0 (FUN_002fa430 in phase 1's frame 0: each round's K.O. time starts at 0).
func _clear_clock() -> void:
	var h := human()
	if h == 0:
		return
	for a in range(0x5180, 0x51b0, 4):
		vm.m.w32(h + a, 0)


## Phase 3's frame 0 after the computer was knocked out: the human's clock (minutes, seconds, hundredths; 99 hundredths when
## +0x5190 is set) is the quickest K.O. time when it beats the block's.
func _ko_time(h: int) -> void:
	var m := vm.m
	var per := m.s32(h + RoundFlow.RUN_CLOCK)
	var cs := 99
	if m.s32(h + 0x5190) == 0 and per != 0:
		cs = GameRng.tdiv(m.s32(h + 0x518c) * 100, per)
	var mi := m.s32(h + 0x5184)
	var s := m.s32(h + 0x5188)
	if mi * 10000 + s * 100 + cs < ko[0] * 10000 + ko[1] * 100 + ko[2]:
		ko = [_s8(mi), _s8(s), _s8(cs)]


static func _s8(v: int) -> int:
	v &= 0xff
	return v - 0x100 if v >= 0x80 else v


## The time-up score (FUN_002fa430 with the result 0xc, single precision): (int(damage x 0.12) + wins x 10 + the human's +0x4e70
## + (impacts + just impacts x 2) x 9) x (the share of frames in EASY x 2/3 + 0.1 + NORMAL + HARD x 5/3) x 300 / the setting,
## at most 9999.  `guards` is the human's +0x4e70: the attacks it guarded, in its total record.
func compute_score(guards: int) -> int:
	if frames <= 0:
		return 0
	var f := EeMem.f(1.0 / float(frames))
	var setting_s := setting if setting >= SETTING_MIN else SETTING
	var e := EeMem.f(float(mode_frames[CPU_EASY]) * f)
	var w := EeMem.f(EeMem.f(e + e) / 3.0)
	w = EeMem.f(w + 0.099999994)
	w = EeMem.f(w + EeMem.f(float(mode_frames[CPU_NORMAL]) * f))
	w = EeMem.f(w + EeMem.f(EeMem.f(EeMem.f(float(mode_frames[CPU_HARD]) * f) * 5.0) / 3.0))
	var base := int(EeMem.f(float(damage) * 0.12)) + wins * 10 + guards + (impacts + just * 2) * 9
	var v := int(EeMem.f(EeMem.f(float(base) * w) * EeMem.f(300.0 / float(setting_s))))
	return mini(v, SCORE_MAX)


## FUN_002faaf0 once a round, when its result is set: 0xa / 0xb (double K.O., double ring out) a draw, else the human's loss when
## it kept its result and a win when the computer did (the decision clears the winner's).
func _rounds(h: int, c: int) -> void:
	var r := vm.gs16(RoundFlow.G_RESULT) & 0xffff
	if r != 0 and last_result == 0:
		if r - 10 >= 0 and r - 10 < 2:
			draws = mini(draws + 1, ROUND_MAX)
		else:
			if vm.m.s32(h + RoundFlow.RESULT) != 0:
				losses = mini(losses + 1, ROUND_MAX)
			if vm.m.s32(c + RoundFlow.RESULT) != 0:
				wins = mini(wins + 1, ROUND_MAX)
	last_result = vm.gs16(RoundFlow.G_RESULT)


## The hit labels of the human's bits +0x46ec; a guard impact counts an impact, a just impact one of each.
func _hit_labels(h: int) -> void:
	var b := vm.m.u32(h + BattleStats.EVENTS_ON)
	for e in HIT_LABELS:
		if b & int(e[0]) == 0:
			continue
		label(int(e[1]), 0)
		if e[0] == 1 or e[0] == 2:
			impacts = mini(impacts + 1, COUNT_MAX)
		if e[0] == 2:
			just = mini(just + 1, COUNT_MAX)


## FUN_002fabd0: once the human's combo is over (FUN_002fc310) its damage (rounded) is the maximum when it beats it (at most 999),
## with the COMBO DAMAGE label from two hits (+0x46d0, or +0x46d8 with bit 0x20000 of +0x46ec: the combo that one frame ended).
func _combo(h: int) -> void:
	if BattleStats.combo_running(vm, h):
		return
	var v := int(combo + 0.5)
	if v >= 1:
		var m := vm.m
		var restarted := m.u32(h + BattleStats.EVENTS_ON) & BattleStats.E_RESTART != 0
		var hits := m.s32(h + (BattleStats.PREV_HITS if restarted else BattleStats.COMBO_HITS))
		if hits >= 2:
			label(0, v)
		max_combo = mini(maxi(max_combo, v), COUNT_MAX)
	combo = 0.0


## FUN_002fa1e0 (from the damage pool in mode 0x1a): damage `d` to side `side`: the human's adds to Damage Received, the computer's
## to the combo and to Total Damage (both rounded, at most 99999).
func on_damage(d: float, side: int) -> void:
	if side == human_side():
		taken = EeMem.f(taken + d)
		received = mini(int(taken + 0.5), DAMAGE_MAX)
	else:
		_numbers(d)
		combo = EeMem.f(combo + d)
		dealt = EeMem.f(dealt + d)
		damage = mini(int(dealt + 0.5), DAMAGE_MAX)


## FUN_00251c30 (the hit's damage `d` and the scale +0x3a70 it was dealt at, 1 while the computer's flag 0x14 or the human's 0x1c is
## set) and, from a combo's second hit on, FUN_00251dd0 (its damage so far, which starts the number anew).
func _numbers(d: float) -> void:
	var m := vm.m
	var flagged := m.u8(computer() + MotionVM.F_FLAGS + 0x14) != 0 or m.u8(human() + MotionVM.F_FLAGS + 0x1c) != 0
	var scale := 1.0 if flagged else m.f32(computer() + 0x3a70)
	var order := int(HitSparks.screen_order(m, eye.call())) if eye.is_valid() else 0   # 1: P1 on the right
	var right := int(order == human_side())
	hits.append({"value": _rounded(d), "percent": _rounded(StageAnim.chop(scale * 100.0)), "x": NUMBER_X[right], "y": HIT_Y + HIT_ROW * hit_row,
			"dir": -1.0 if right else 1.0, "speed": HIT_SPEED, "frame": 0, "alpha": 0xff})
	hit_row = (hit_row + 1) % HIT_ROWS
	if combo > 0.0 and EeMem.f(combo + d) >= 0.5:
		total = {"value": _rounded(EeMem.f(combo + d)), "x": NUMBER_X[right], "y": TOTAL_Y, "frame": 0, "alpha": 0xff}


static func _rounded(v: float) -> int:
	return int(v) + int(v - float(int(v)) > 0.5)


## The numbers' tasks for a frame, after the fighters': what they draw, [{value, x, y, scale, colour (0xAABBGGRR), palette}], then their
## step.  The K.O. replay's playback ends them.
func step_numbers() -> Array:
	var out: Array = []
	if vm.gs16(MotionVM.G_REPLAY) == KoReplay.PLAYING:
		hits.clear()
		total = {}
		return out
	for h: Dictionary in hits:
		var rgb := 0xffffff if h.frame & 4 else (0xffff if h.percent < HIT_STRONG else 0xff)
		out.append({"value": h.value, "x": h.x, "y": h.y, "scale": HIT_SCALE, "colour": h.alpha << 24 | rgb, "palette": 0})
		h.frame += 1
		h.x += h.speed * h.dir
		h.speed += HIT_SLOW
		if h.speed > HIT_CREEP:
			h.speed = HIT_CREEP
			h.alpha = (h.alpha - NUMBER_FADE) & 0xff
		else:
			h.alpha = 0xff
	hits = hits.filter(func(h: Dictionary) -> bool: return h.frame < HIT_LIFE)
	if total.is_empty():
		return out
	var s := EeMem.f(1.0 - float(total.frame) * TOTAL_SHRINK[0] * TOTAL_SHRINK[1]) if total.frame < 4 else TOTAL_SCALE
	var size: Vector2 = measure_total.call(str(total.value)) if measure_total.is_valid() else Vector2.ZERO
	var shift := size * (s - TOTAL_SCALE) * 0.5          # it shrinks about its middle
	out.append({"value": total.value, "x": total.x - shift.x, "y": total.y - shift.y, "scale": s,
			"colour": total.alpha << 24 | (0xffffff if total.frame & 4 else 0xffcccc), "palette": TOTAL_PALETTE})
	total.frame += 1
	total.y -= 1.0
	if total.frame > TOTAL_HOLD:
		total.alpha -= NUMBER_FADE
	if total.alpha < 0:
		total = {}
	return out


## FUN_002f9c38: a label into MsgMan's queue (eight at most).
func label(kind: int, value: int) -> void:
	if queue.size() < LABEL_QUEUE:
		queue.append([kind, value])


## MsgMan (FUN_002f9cc0) and the label tasks (FUN_002faee0) for a frame: a label leaves the queue every 30 frames; each lives 150
## frames, then fades; a newer one ends the older ones (DAT_004821ac at its frames 0x91 / 0x8f); nothing moves or is drawn during
## a challenger's stop.  A task draws itself ("draw": x, alpha, scale) before it moves: eased to its target and, fading, dimmed,
## grown and on the right side moved left by the text's growth.
func _messages(stopped: bool) -> void:
	var right := int(human_side() == 1)
	if queue_wait < 1:
		if not queue.is_empty():
			var e: Array = queue.pop_front()
			labels.append({"label": e[0], "value": e[1], "left": LABEL_LIFE, "fading": false, "alpha": 1.0, "scale": 1.0,
					"x": LABEL_START[right], "target": LABEL_TARGET[right], "draw": {}})
			queue_wait = LABEL_GAP
	else:
		queue_wait -= 1
	if stopped:
		for l in labels:
			l.draw = {}
		return
	for l in labels:
		l.draw = {"x": l.x, "alpha": l.alpha, "scale": l.scale}
		l.x = EeMem.f(EeMem.f(EeMem.f(l.x + l.x) + l.target) * LABEL_EASE)
		if l.fading:
			var wide := _width(l)
			l.alpha = EeMem.f(l.alpha * LABEL_FADE)
			l.scale = EeMem.f(l.scale + LABEL_GROW)
			if right == 1:
				var grown := EeMem.f(_width(l) - wide)
				l.target = EeMem.f(l.target - grown)
				l.x = EeMem.f(l.x - grown)
		l.left -= 1
		if l.left < 1:
			l.fading = true
			l.target = LABEL_FADE_TARGET[right]
		if l.left == 0x91:
			label_cut = true
		if l.left == 0x8f:
			label_cut = false
		if l.left < 0x8c and label_cut:
			l.left = 0
	labels = labels.filter(func(l: Dictionary) -> bool: return l.alpha > LABEL_OUT)


## The label's width at its scale by `measure` (0 without it).
func _width(l: Dictionary) -> float:
	return float(measure.call(label_text(l), l.scale)) if measure.is_valid() else 0.0


## A label's text (format 0x4d8b28 "%s %3d" for the combo damage).
static func label_text(l: Dictionary) -> String:
	if l.label == 0:
		return "%s %3d" % [LABEL_NAMES[0], l.value]
	return LABEL_NAMES[l.label]


## The quickest K.O. time as RankTrai prints it (0x4d75d0, or 0x4d7610 while it is 99'59"99).
func ko_text() -> String:
	if ko == KO_NONE:
		return "--'--\"--"
	return "%02d'%02d\"%02d" % ko


## RankTrai's six rows (FUN_002bdc30: texts 0x6000060 .. 65 with %d, %d, %d, %d(%d), the K.O. time, %d/%d/%d).
func rows() -> Array:
	return [["Total Damage", "%d" % damage], ["Damage Received", "%d" % received], ["Max Combo Damage", "%d" % max_combo],
		["Just Impact Success", "%d(%d)" % [impacts, just]], ["Quickest K.O. Time", ko_text()],
		["Win/Lose/Draw", "%d/%d/%d" % [wins, losses, draws]]]
