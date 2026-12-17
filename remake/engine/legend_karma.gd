class_name LegendKarma
extends RefCounted
## KARMANBO, the Legend bout's bonus texts and its combo bonus (B03 addresses; docs/06-combat-logic.md section 12): the task
## FUN_002fcb78 / FUN_002fcc28 watching the human fighter, its child MsgMan (FUN_002fca20, the queue FUN_002fc918) and the text
## tasks (FUN_002fcf08 init, FUN_002fd358 update, FUN_002fd4a8 draw), all at priority 0: `step` runs at the head of a tick, so it
## reads the previous tick's statistics words (BattleStats).  In phases 2 and 3 each newly set event bit (+0x46ec) queues a
## text, and an ended combo adds its bonus to `counter`, the soul-point row 9 (DAT_00540a30 + 0x48 x battle, LegendRun.score);
## each round's phase-1 frame 0 clears it.  MsgMan lets one text out every GAP frames; a text eases in from the side of the
## human fighter (the other side for the opponent's bonuses), and slides out and fades after LIFE frames or after two newer
## texts' messages.  [C code]; the queue, the places and the timers equal `legend_karma1.json` (test_legend_karma.gd).

const COMBO := 0                          # the kind of the combo bonus (its value given by the message)
## [bit of +0x46ec, kind], in FUN_002fcc28's order.
const HIT_KINDS := [[0x80, 7], [1, 5], [2, 6], [8, 4], [0x10, 1], [0x20, 2], [0x40, 3], [0x800, 8], [0x1000, 9], [0x2000, 10],
	[0x4000, 11]]
## kind -> [text id (FUN_002fe538), English, the record word counting the events (-1: a fixed value), the first value, the step, the
## cap] (FUN_00301550: the n-th event's value, LegendRun.nth_value).
const KINDS := [
	[0x6000084, "Combo Bonus", -1, 0, 0, 0],
	[0x6000021, "Counter Hit Bonus", 0x44, 300, 100, 1000],
	[0x6000083, "Stun Bonus", -1, 500, 0, 0],
	[0x6000073, "Wall Hit Bonus", 0x4c, 1000, 100, 1500],
	[0x6000074, "Guard Break Bonus", 0x40, 500, 100, 1000],
	[0x6000020, "Impact Bonus", 0x34, 1000, 200, 3000],
	[0x6000071, "Just Impact Bonus", 0x38, 5000, 1000, 10000],
	[0x600001f, "First Attack Bonus", -1, 3000, 0, 0],
	[0x6000075, "Ukemi Bonus", -1, 200, 0, 0],
	[0x6000085, "Just Ukemi Bonus", -1, 3000, 0, 0],
	[0x6000070, "Throw-escape Bonus", -1, 1000, 0, 0],
	[0x6000086, "Stun Recovery Bonus", -1, 3000, 0, 0]]
const OPPONENT_KINDS := 8                 # the kinds from here show on the other side

const QUEUE := 8
const ROWS := 3                           # the places a text takes in turn, from y ROW_Y, ROW_STEP apart
const ROW_Y := 154.0
const ROW_STEP := 44.0
const GAP := 12                           # MsgMan's frames between two texts
const LIFE := 60                          # +0x7c: frames before a text slides out ...
const MESSAGES := 2                       # ... or at once once it saw more than this many messages (its own and two newer)
const SCALE := Vector2(0.7, 1.0)          # "#z" (the doubles B03 0x4d8be0 / 0x4d8c08)
const HEIGHT := 20.0                      # FUN_001908c0(20.0): the line height
const SIDE_X := [460.0, 180.0]            # the name's start, half its width left of this, by side (0 right, 1 left)
const SLIDE := 60.0                       # the targets from the start, out by as much again at the end
const SCREEN_MIN := 16.0
const SCREEN_MAX := Vector2(624.0, 432.0)
const KEEP := 4.0                         # the name's x = (KEEP x + target) x EASE a frame ...
const EASE := 0.19999999
const VALUE_KEEP := 6.0                   # ... and the value's
const VALUE_EASE := 0.14285713
const FADE := 0.79999995                  # fading: alpha x FADE, +0x9c grows by GROW (not drawn); out at or below OUT
const GROW := 0.19999999
const OUT := 0.049999997

var fighter := 0                          # DAT_004197d0: the human fighter it watches
var counter := 0                          # the combo bonus of this round (soul-point row 9)
var texts: Array = []                     # the text tasks, oldest first: {kind, value, name, side, messages, timer, x, y, to,
                                          # value_x, value_to, fading, alpha, scale}
var queue: Array = []                     # MsgMan's ring of {kind, value, y}
var head := 0
var count := 0
var delay := 0
var row := 0
var measure := Callable()                 # (name, scale) -> float: the width in the game's font (SysFont by default)
var eye := Callable()                     # () -> Vector3: the view camera's eye (DAT_00445230 + 0x10; the root's by default)


func _init(human: int) -> void:
	fighter = human
	queue.resize(QUEUE)
	for k in QUEUE:
		queue[k] = {"kind": 0, "value": 0, "y": 0.0}


## One tick of the three tasks, in their order: the watcher, MsgMan, the texts.
func step(vm: MotionVM) -> void:
	var phase := vm.gs32(MotionVM.G_PHASE)
	var time := vm.gs32(RoundFlow.G_PHASE_TIME)
	if phase == 1:
		if time == 0:
			counter = 0
	elif phase == 2 or phase == 3:
		_watch(vm.m)
	var sent := _manage(vm, phase, time)
	if vm.gs32(RoundFlow.G_RESULT_LOCK) == 0:
		_update(sent)


## FUN_002fcc28's phases 2 and 3: the newly set event bits' texts, then the bonus of a combo of two hits or more that ended
## (its bit newly cleared) or that this frame's damage restarted (the ended one's words).
func _watch(m: EeMem) -> void:
	var bits := m.u32(fighter + BattleStats.EVENTS_ON)
	for e in HIT_KINDS:
		if bits & e[0]:
			_enqueue(e[1])
	var restarted := bits & BattleStats.E_RESTART != 0
	var hits := m.u32(fighter + BattleStats.COMBO_HITS)
	if m.u32(fighter + BattleStats.EVENTS_OFF) & BattleStats.E_COMBO == 0 or hits < 2:
		if not restarted or m.u32(fighter + BattleStats.PREV_HITS) < 2:
			return
	var damage := m.f32(fighter + BattleStats.COMBO_DAMAGE)
	if restarted:
		damage = m.f32(fighter + BattleStats.PREV_DAMAGE)
		hits = m.u32(fighter + BattleStats.PREV_HITS)
	var points := combo_points(int(damage), hits)
	counter += points * 100
	_enqueue(COMBO, EeMem.s16v(points * 100))


## FUN_002fcc28's combo bonus in hundreds: from the damage and the hits (past ten each takes one off).
static func combo_points(damage: int, hits: int) -> int:
	var extra := 0
	if hits > 10:
		extra = 10 - hits
		hits = 10
	@warning_ignore("integer_division")
	var p := damage / hits * 2 + hits * hits / 2 + extra
	if hits > 3:
		@warning_ignore("integer_division")
		p = maxi(p, hits + damage / 3 * 2 + 1)
	if hits == 2:
		@warning_ignore("integer_division")
		p /= 2
	return p


## FUN_002fc918: a message at the tail (dropped when the ring is full); the row moves on either way.
func _enqueue(kind: int, value := 0) -> void:
	if count < QUEUE:
		queue[(head + count) % QUEUE] = {"kind": kind, "value": value, "y": row * ROW_STEP + ROW_Y}
		count += 1
	row += 1
	if row >= ROWS:
		row = 0


## FUN_002fca20: the next queued text once the gap passed; true when its message went to the text tasks.
func _manage(vm: MotionVM, phase: int, time: int) -> bool:
	var sent := false
	if delay >= 1:
		delay -= 1
	elif count > 0:
		var e: Dictionary = queue[head]
		head = (head + 1) % QUEUE
		count -= 1
		texts.append(_text(vm, e))
		sent = true
		delay = GAP
	if phase == 1 and time == 0:
		row = 0
	return sent


## FUN_002fcf08: a text task's init from the message.
func _text(vm: MotionVM, e: Dictionary) -> Dictionary:
	var kind: int = e.kind
	var info: Array = KINDS[kind]
	var value: int = e.value
	if kind != COMBO:
		value = info[3]
		if info[2] >= 0:
			# the record of the run's battle n (DAT_00419d20)
			var record: int = BattleStats.RECORDS + BattleStats.RECORD_SIZE * vm.gs16(RoundFlow.G_BATTLE) + info[2]
			value = EeMem.s16v(LegendRun.nth_value(vm.m.s32(fighter + record), info[3], info[4], info[5]))
	var name := TextBank.shared().text(info[0], info[1])
	var w := _width(name)
	var vw := _width(str(value))
	var side := 1 if int(_first_is_ordered(vm.m)) != vm.gs8(RoundFlow.G_HUMAN_SIDE) else 0
	if kind >= OPPONENT_KINDS:
		side ^= 1
	var at := StageAnim.fpu_add(SIDE_X[side], -StageAnim.chop(w * 0.5))
	var t := {"kind": kind, "value": value, "name": name, "side": side, "messages": 0, "timer": LIFE,
		"x": at, "y": StageAnim.fpu_add(e.y, -HEIGHT * 0.5), "to": 0.0, "value_x": at, "value_to": 0.0,
		"fading": false, "alpha": 1.0, "scale": 1.0}
	if side == 0:
		t.to = StageAnim.fpu_add(at, SLIDE)
		t.value_to = StageAnim.fpu_add(StageAnim.fpu_add(t.to, w), -vw)
	else:
		t.to = StageAnim.fpu_add(at, -SLIDE)
		t.value_to = t.to
		t.value_x = StageAnim.fpu_add(StageAnim.fpu_add(at, w), -vw)
	if t.to < SCREEN_MIN:
		t.to = SCREEN_MIN
	if StageAnim.fpu_add(t.to, w) > SCREEN_MAX.x:
		t.to = StageAnim.fpu_add(SCREEN_MAX.x, -w)
	if t.y < SCREEN_MIN:
		t.y = SCREEN_MIN
	if StageAnim.fpu_add(t.y, HEIGHT) > SCREEN_MAX.y:
		t.y = StageAnim.fpu_add(SCREEN_MAX.y, -HEIGHT)
	return t


## FUN_002fd358 of each text, oldest first (`sent`: MsgMan sent a message this tick); a faded one's task goes.
func _update(sent: bool) -> void:
	for t in texts:
		if sent:
			t.messages += 1
		if t.messages > MESSAGES:
			t.timer = 0
		var to: float = t.to
		var value_to: float = t.value_to
		t.x = StageAnim.chop(StageAnim.fpu_add(StageAnim.chop(t.x * KEEP), to) * EeMem.f(EASE))
		t.value_x = StageAnim.chop(StageAnim.fpu_add(StageAnim.chop(t.value_x * VALUE_KEEP), value_to) * EeMem.f(VALUE_EASE))
		if t.fading:
			t.alpha = StageAnim.chop(t.alpha * EeMem.f(FADE))
			t.scale = StageAnim.fpu_add(t.scale, EeMem.f(GROW))
		if t.timer < 1 and not t.fading:
			t.fading = true
			var slide := SLIDE if t.side == 0 else -SLIDE
			t.value_to = StageAnim.fpu_add(value_to, slide)
			t.to = StageAnim.fpu_add(to, slide)
		t.timer -= 1
	texts = texts.filter(func(d: Dictionary) -> bool: return not (d.fading and d.alpha <= EeMem.f(OUT)))


## A name's or value's width: `measure`, or the system small font at the fixed pitch.
func _width(s: String) -> float:
	if measure.is_valid():
		return measure.call(s, SCALE)
	var sf := SysFont.shared()
	if not sf.ok:
		return 0.0
	return pitch_width(s.length(), sf.measure("0", SysFont.SMALL, false, Vector2.ONE).x, SCALE.x)


## The pen's advance over `n` glyphs at the fixed pitch `cell` (the EE's single precision, a glyph at a time).
static func pitch_width(n: int, cell: float, scale: float) -> float:
	var w := 0.0
	var advance := StageAnim.chop(cell * EeMem.f(scale))
	for _i in n:
		w = StageAnim.fpu_add(w, advance)
	return w


## FUN_0022c5b0(P1, P2): the cross product of P1 - P2 and the camera's eye - P2 on the ground is above 0 (HitSparks).
func _first_is_ordered(m: EeMem) -> bool:
	return HitSparks.screen_order(m, HitSparks.camera_eye(m, eye))
