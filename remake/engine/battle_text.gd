class_name BattleText
extends RefCounted
## The battle's big texts (docs/05 4.5): the round call (BATTLE n / FINAL BATTLE / SUDDEN DEATH / EXTRA BATTLE, then FIGHT!!),
## the round end's K.O. texts and phase 5's results (WINS / YOU WIN / YOU LOSE / DRAW, the GAME OVER letters), each the game's
## task class of the 0x1f0000 module (B03 addresses; A10 = B03 + 0x4e8, data + 0x600) on a model of the task scheduler
## sc3_task_run [B03 0x128500] (`step`).  A frame's output is `draws` (the visit order: type-6 sprite quads and the text
## engine's runs, SysFont.run) and `sounds` (the key-ons the tasks asked for; RoundFlow plays them).  The text engine's state
## `st` is the game's one global (DAT_00392ec0): a task's draw changes it for the next task's unless it resets it.
## [C code: the classes' methods from the B03 image (decompiled 2026-11-24); the visit order, the scheduler's rules and the
## ordering-table layers (`ordered`): C]  The flow's own texts (GameFlow.text): the GAME OVER letters and NEW CHALLENGER!!.
## Unreachable in the arcade, so not ported [C code]: the result banner's class draw of the modes 0x15 / 0x16 (FUN_001f6310 sets
## +0x32; B03 sets no such mode), the round call's name banner (+0x6c, never set) and the phases 0x22 / 0x23's K.O. text (no
## phase change names them).  The winner's name is the profile record's hand-kerned one (FUN_001f0b20, SysFont.profile_name).

const SOUND_SYSTEM := 0                    # sounds: (SOUND_SYSTEM, id, delay) FUN_0027c480 [B03], the system bank's key-on
const SOUND_NARRATOR := 1                  # (SOUND_NARRATOR, line, 0) FUN_00276d60(n, 1) [B03] (FUN_00277318 in A10): the narrator's
                                           # line n streamed (voice.afs 24800 + n) at SoundBus.narrator_vol under the gate FUN_00277b38
                                           # [B03]: the K.O. texts' 0x8000 sounds (FUN_001f6928), the letters' kind 2 (FUN_001f7460:
                                           # GAME OVER's 2), phase 6's and the K.O. replay's lines (RoundFlow.narrator), the flow's NAMCO
                                           # and title lines
const SOUND_OWN := 2                       # (SOUND_OWN, side, entry) FUN_0027cbf8: an entry of the side's own bank
const SOUND_NUMBER := 3                    # (SOUND_NUMBER, n, delay) FUN_0027c568: the number's system entries (SoundSE.number_keys)
const SOUND_GLOBAL := 4                    # (SOUND_GLOBAL, sub-bank, entry) FUN_0027d318: the global bank's entry (SoundSE.global_request)
const SOUND_SUB0 := 5                      # (SOUND_SUB0, n, 0) FUN_0027c8c8(0, n) [B03 0x27c310]: the global bank's sub-bank 0 entry n
                                           # (SoundSE.sub0_request; the curtain's, the challenger's, the menus', the rankings', Legend's)
const SOUND_MUSIC := 6                     # (SOUND_MUSIC, line, 0) FUN_00276e48 [B03]: the narrator's line n streamed at the fixed level
                                           # 0.81 (SoundBus.music_vol), no gate (LegendResult.MusicLine)
const SOUND_NONE := -1                     # a letter task's kind +0xd0 0: no sound (FUN_001f7460)

const TEXT := 0x6000000                    # the system text bank's ids (TextBank: string n - 1)
const T_BATTLE := 0xa4
const T_FINAL := 0xa5
const T_FIGHT := 0xa6
const T_SUDDEN := 0xdb
const T_EXTRA := 0xc0
const T_BATTLE_N := 0xc2                   # "BATTLE %d"
const T_WINS := 0xb1
const T_YOU_WIN := 0xdc
const T_YOU_LOSE := 0xdd
const T_DRAW := 0xad
const T_GAME_OVER := 0x14b
## FUN_001f6ae8's tables by the round result's copy DAT_0041a6e8: the text and the sound (bit 0x8000 a narrator line).
const KO_TEXTS := [0, 0xab, 0xac, 0xb9, 0xaa, 0, 0, 0xab, 0xb9, 0xb9, 0xae, 0xb9]
const KO_SOUNDS := [0, 0xf, 0x15, 0x13, 0x12, 0x8005, 0x8006, 0, 0, 0x13, 0x11, 0x13]
const NARRATOR_BIT := 0x8000

const CENTRE_X := 320.0
const FIT_W := 608.0                       # FUN_001f3148 / FUN_001f4c10: the scale cap 608 / the text's width
const ROUND_Y := 150.0                     # FUN_001f5800: the round text's y, FIGHT!!'s
const FIGHT_Y := 226.0
const ROUND_SLEEP := 9                     # FUN_001f5cf0: the round task's visits asleep (x DAT_00398f74 + 0.5)
const ROUND_FIGHT_KEY := 0xe               # ... and the system sound 0xe 80 frames later
const ROUND_FIGHT_DELAY := 80
const ROUND_SOUND := 0                     # BATTLE n's system sound, then the number (FUN_0027c568(n, 0x24)) outside mode 8
const ROUND_SOUND_SUDDEN := 0xd
const ROUND_SOUND_FINAL := 0xc
const ROUND_SOUND_EXTRA := 0x33
const ROUND_NUMBER_DELAY := 0x24
const KIND_SUDDEN := -1                    # the round task's +0x54: n > 0 the battle n
const KIND_FINAL := -2
const KIND_EXTRA := -3
const KO_Y := 308.0                        # FUN_001f6928 [B03]: the K.O. banner's y, 268 under the rule 0x23, 240 in mode 7
const KO_Y_RULE := 268.0
const KO_Y_DEMO := 240.0
const KO_LIFE := 300                       # its visits (+0x26 with +0x25 = 4)
const RESULT_Y := 340.0                    # FUN_001f6580 / FUN_001f8260: the result banner's y, 276 in the modes 3 / 0x19
const RESULT_Y_HIGH := 276.0
const RESULT_WAIT := 24.0                  # the result task's time before the banner
const RESULT_LATE_SOUND := 0x18            # the WINS text's silent system sound, 53 or 68 frames later
const RESULT_LATE := 53.0
const RESULT_LATE_LONG := 68.0
## FUN_001f6310's fighter ids of the 68-frame wait (the id +0x2320; ranges as [first, count]).
const LATE_LONG_IDS := [0x17, 0x24, 2, 0x1a, 0x14, 0x27, 0x2e, 0x2b, 0x2c, 0xee]
const LATE_LONG_RANGES := [[0xa0, 0x22], [0x87, 3], [0x60, 0x20]]
const DRAW_SOUND := 0x1a
const GAME_OVER_Y := 200.0
const GAME_OVER_LINE := 2                  # FUN_001f7c88: the narrator's GAME OVER
const LETTER_GAP := 4.0
const LETTER_MAX := 0x16
const PALETTE_TEXT := 8                    # the codes `#c` of the texts
const PALETTE_SHADOW := 0xc
const PALETTE_GOLD := 0xe
const PALETTE_RED := 10
const PALETTE_GAME_OVER := 0xf

const MODE_DEMO := 7
const MODE_NO_NUMBER := 8
const MODE_NO_BANNER := 0xc
const HIGH_MODES := [3, 0x19]
const HIGH_CODE := 0xe
const RULE_KO_HIGH := 0x23

const G_EXTRA := 0x419d0f                  # FUN_001a1ed0 [B03]: the extra battle
const G_SUDDEN := 0x41a6f4                 # FUN_001a1ec0 [B03]: the sudden death
const F_SIDE_HUMAN := 0x22c6               # fighter: 0 a player's side

# the scheduler's task states (+0xe) and ends (+0x25)
const NEW := 2
const RUN := 3
const DYING := 4
const END_NOW := 1
const END_ORPHAN := 2
const END_NOW_3 := 3
const END_TIMED := 4
const SLEEP := 5

const UV_GRID := 4                         # FUN_001f2650's grid table 0x43a120: 4 x 4 cells
const SPRITE_Y_ASPECT := 1.0999999         # DAT_00391fa0 (1, 1.1, 1, 0.909): the sprite's half height x 1.1
const SPRITE_ENTRY := 0x1ffe               # the sprites' ordering-table entry (FUN_00110c58 on a depth of 1 or more)
const ALPHA_MIN := 1.0 / 128.0

var vm: MotionVM
var m: EeMem
var fighters: PackedInt32Array
var font: SysFont
var st := SysFont.State.new()
var dt := 1.0                              # DAT_00398f70: the frame's time (1 at 60 Hz)
var rate := 1.0                            # DAT_00398f74: the frame-time scale of the waits
var rng: GameRng                           # the draws' generator (a Callable does not keep its object alive)
var rand_float: Callable                   # FUN_00154f98 (GameRng.pm_float)
var rand_int: Callable                     # FUN_00154ad8 (GameRng.taus_int)
var root := Task.new()                     # the battle task (the phase code's, never visited here)
var tasks: Array[Task] = []                # the scheduler's list: depth first, a parent before its children
var current: Task                          # DAT_70000020: the task being visited (a new task's parent)
var last_result: Task                      # DAT_0042b7ac [B03 0x42b1ac]: the last result task
var draws: Array = []                      # this frame's output in visit order: {sprite: {...}} or {text: run}
var sounds: Array[Vector3i] = []           # the key-ons asked for since the last `take_sounds`, in order


func _init(machine: MotionVM, sides := PackedInt32Array([MotionVM.P1, MotionVM.P2]), sys_font: SysFont = null) -> void:
	vm = machine
	m = machine.m if machine else null
	fighters = sides
	font = sys_font if sys_font else SysFont.shared()
	current = root
	share(machine.rng if machine else GameRng.seeded(0))


## The draws from `gen` (the bout's or the flow's generator: the game's one state).
func share(gen: GameRng) -> void:
	rng = gen
	rand_float = gen.pm_float
	rand_int = gen.taus_int


func mode() -> int:
	return vm.gs16(HitReact.G_MODE_ID)


func text_of(n: int) -> String:
	return TextBank.shared().text(TEXT + n, "")


# ---------------------------------------------------------------- the scheduler

## A task: the scheduler's words and the class's methods (init, step, draw: the vtable's +0x14 .. +0x24).
class Task:
	extends RefCounted
	var parent: Task                       # +0x8 (cleared when the task ends: RoundTask keeps its child plate, a cycle else)
	var depth := 0                         # +0xf
	var prio := 0
	var children := 0                      # +0x30
	var index := 0                         # +0x33: the parent's child count when it was made
	var state := NEW                       # +0xe
	var end := 0                           # +0x25
	var counter := 0                       # +0x26
	var inited := false                    # +0x24
	var dead := false
	var n28 := 0                           # +0x28 (the classes' own counter)
	var class_draw := false                # +0x32
	var sprites: Array = []                # type 6's entries (+0x70, FUN_001f2650)

	## The game's sine and cosine of an angle in turns, the clamp to 0 .. 1 (FUN_0012f658(v, 0, 1)).
	static func sn(t: float) -> float:
		return sin(t * TAU)

	static func cs(t: float) -> float:
		return cos(t * TAU)

	static func c01(v: float) -> float:
		return clampf(v, 0.0, 1.0)

	func init(_bt: BattleText) -> void:
		pass

	func step(_bt: BattleText) -> void:
		pass

	func draw(_bt: BattleText) -> void:
		pass

	func destroy(_bt: BattleText) -> void:
		pass


## A word another task reads through a pointer (the round task's +0x50, the banners' owners).
class Word:
	extends RefCounted
	var v := 0


## sc3_task_create(parent, ...) [C]: the new task one level below `parent`, right after it, or, when the parent has children,
## after the following tasks deeper than it or at its depth with a priority up to its own (siblings by priority, each with its
## subtree).  The new task is visited this frame when it lands after the task being visited.
func create(parent: Task, t: Task, prio := 0) -> Task:
	t.parent = parent
	t.depth = parent.depth + 1
	t.prio = prio
	t.index = parent.children
	var at := 0 if parent == root else tasks.find(parent) + 1
	if parent.children > 0:
		while at < tasks.size():
			var n := tasks[at]
			if n.dead or n.depth > t.depth or (n.depth == t.depth and n.prio <= t.prio):
				at += 1
			else:
				break
	parent.children += 1
	tasks.insert(at, t)
	return t


## A child of the task being visited (or of the battle task outside the visits).
func spawn(t: Task, prio := 0) -> Task:
	return create(current, t, prio)


## The task and its subtree off the list (their destroy methods run).
func kill(t: Task) -> void:
	if t.dead:
		return
	var i := tasks.find(t)
	t.dead = true
	t.destroy(self)
	if t.parent:
		t.parent.children -= 1
		t.parent = null
	if i < 0:
		return
	i += 1
	while i < tasks.size() and tasks[i].depth > t.depth:
		var c := tasks[i]
		if not c.dead:
			c.dead = true
			c.destroy(self)
		c.parent = null
		i += 1


## The bout's end (Bout.dispose): every task dropped with its links (a task that keeps its child, RoundTask's plate, is a cycle).
func clear() -> void:
	for t in tasks:
		t.dead = true
		t.parent = null
	tasks.clear()
	last_result = null
	current = root


## One frame of the list (sc3_task_run for each task in order).
func step() -> void:
	draws.clear()
	var i := 0
	while i < tasks.size():
		var t := tasks[i]
		i += 1
		if not t.dead:
			_visit(t)
	current = root
	var live: Array[Task] = []
	for t in tasks:
		if not t.dead:
			live.append(t)
	tasks = live


## sc3_task_run [B03 0x128500] for one task: asleep (+0x25 = 5) while its counter +0x26 is above 0, else the state's method
## (new: init, then the step in the same visit unless the init ended it; running: the step; dying: the end); the counter one
## nearer 0 (asleep too); the end by +0x25 (1 / 3 now, 2 without children, 4 when the counter reaches 0); then, once inited,
## the class's draw (+0x32) and the type's (6: the sprites).  An ended task draws nothing.
func _visit(t: Task) -> void:
	current = t
	if t.counter == 0 or t.end != SLEEP:
		match t.state:
			NEW:
				t.inited = true
				t.init(self)
				t.state = RUN
				if t.end != END_NOW and not t.dead:
					t.step(self)
			RUN:
				t.step(self)
			DYING:
				t.counter = 0
				t.end = END_NOW
	if t.dead:
		return
	var after := t.counter
	if after > 0:
		after -= 1
	elif after < 0:
		after += 1
	var ended := false
	match t.end:
		END_NOW, END_NOW_3:
			ended = true
		END_ORPHAN:
			ended = t.children == 0
		END_TIMED:
			ended = after == 0
	if ended:
		kill(t)
		return
	if t.inited:
		if t.class_draw:
			t.draw(self)
		if not t.sprites.is_empty():
			_draw_sprites(t)
	t.counter = after


# ---------------------------------------------------------------- output

func text_reset() -> void:
	st.reset()


func text_apply(fmt: String, args := []) -> void:
	for r in font.apply(st, fmt, args):
		draws.append({text = r})


func text_centred(at: Vector2, text: String, args := []) -> void:
	for r in font.centred(st, at, text, args):
		draws.append({text = r})


## FUN_0011fa78's width of `text` (at least 1: the callers divide by it).
func text_width(fmt: String, args := []) -> float:
	return maxf(font.advance(st, fmt, args).x, 1.0)


func kern(text: String) -> String:
	return font.kern(text)


func sound(kind: int, id: int, delay := 0) -> void:
	sounds.append(Vector3i(kind, id, delay))


## The key-ons asked for since the last call (the round call's at phase 1's frame 0 and the tasks' this frame).
func take_sounds() -> Array[Vector3i]:
	var out := sounds.duplicate()
	sounds.clear()
	return out


## The frame's draws in the screen's order, the ordering table's (DAT_004e4d54: a higher entry drawn later, each packet
## prepended to its entry, so a later one draws first) [C code]: the triangles (NEW CHALLENGER's, draw context 3, FUN_00120990:
## entries 0x1fea .. 0x1ff6, behind its text at priority 4 even at 0x1ff6, as they are linked after it), the text runs by their
## priority (FUN_0011cb58 'p': the entry 0x1ff3 + p - 1), then the sprites (type 6, link mode 2 by the object's +0x5a,
## FUN_00110c58: the depth is minus the entry's +0x38, the creating task's view +0x5c (FUN_001f2650), 1.0 from FUN_0012c988,
## so the entry SPRITE_ENTRY over every text), the later quad first.
func ordered() -> Array:
	return order(draws)


## `list` (draws in the call order) in the screen's order.
static func order(list: Array) -> Array:
	var out := []
	var runs := {}
	var sprites := []
	for d in list:
		if d.has("text"):
			var p := clampi(int(d.text.priority) - 1, 0, 3)
			if not runs.has(p):
				runs[p] = []
			runs[p].push_front(d)
		elif d.has("sprite"):
			sprites.push_front(d)
		else:
			out.append(d)
	for p in 4:
		out.append_array(runs.get(p, []))
	out.append_array(sprites)
	return out


## A type-6 entry (FUN_001f2650's 0x50 bytes at +0x70).
class Entry:
	extends RefCounted
	var pos := Vector2.ZERO                # +0 / +4
	var offset := Vector2.ZERO             # +0x10 / +0x14
	var colour := Color(1, 1, 1, 1)        # +0x20 (floats, 1 = 0x80)
	var half := Vector2.ONE                # +0x30 / +0x34
	var turn := 0.0                        # +0x3c
	var scale := Vector2.ONE               # +0x40 / +0x44
	var cell := 0                          # +0x48: the grid's UV cell
	var order := 0                         # +0x4d: the corners' UV order
	var visible := true                    # +0x4c

	func copy_from(e: Entry) -> void:
		pos = e.pos
		offset = e.offset
		colour = e.colour
		half = e.half
		turn = e.turn
		scale = e.scale
		cell = e.cell
		order = e.order
		visible = e.visible


## The sprite type's draw (DAT_00392028[6], FUN_001106c0 [B03]) as quads: each visible entry a rectangle of its half size x
## its scale (the height x SPRITE_Y_ASPECT) turned by its turn about its position + offset, its UVs a cell of the 4 x 4 grid or
## the whole texture in the corner order +0x4d, its colour the GS's (each byte min(int(c x 128), 255)), drawn additively
## (blend 0x48).
func _draw_sprites(t: Task) -> void:
	var s := t as SpriteTask
	for e: Entry in s.sprites:
		if not e.visible:
			continue
		var hx := e.half.x * e.scale.x
		var hy := e.half.y * e.scale.y * SPRITE_Y_ASPECT
		var c := Task.cs(e.turn)
		var sv := Task.sn(e.turn)
		var o := e.pos + e.offset
		var corners := PackedVector2Array()
		for k in [Vector2(-hx, -hy), Vector2(hx, -hy), Vector2(-hx, hy), Vector2(hx, hy)]:
			corners.append(o + Vector2(k.x * c - k.y * sv, k.x * sv + k.y * c))
		draws.append({sprite = {tex = s.tex, corners = corners, uvs = sprite_uvs(s.grid, e.cell, e.order),
			modulate = SysFont.rgbaq(e.colour, 1)}})


## The UVs of the corners [top left, top right, bottom left, bottom right]: the grid's cell `cell` (u = (n % 4) / 4,
## v = (n / 4) / 4, a quarter wide) or the whole texture, in the order 0 as is, 1 mirrored across, 2 up and down, 3 both.
static func sprite_uvs(grid: bool, cell: int, order: int) -> PackedVector2Array:
	var a := Vector2.ZERO
	var size := 1.0
	if grid:
		size = 1.0 / UV_GRID
		a = Vector2(cell % UV_GRID, (cell / UV_GRID) % UV_GRID) * size
	var c := [a, a + Vector2(size, 0), a + Vector2(0, size), a + Vector2(size, size)]
	var idx: Array = [[0, 1, 2, 3], [1, 0, 3, 2], [2, 3, 0, 1], [3, 2, 1, 0]][order & 3]
	return PackedVector2Array([c[idx[0]], c[idx[1]], c[idx[2]], c[idx[3]]])


# ---------------------------------------------------------------- the round call

## FUN_001f5cf0 [B03] (phase 1's frame 0 while the result lock is clear, not in mode 7; mode 0x12's FUN_001f6050 is the
## console's): the system sound and the round task (class 0x4b2cf0) by the round: the extra battle (0x33, "EXTRA BATTLE"), the
## sudden death (0xd), the final round (0xc: both sides one win short, the modes 6 / 8 never, Legend past battle 7), else
## BATTLE n (0, n the round's copy, Legend's battle, at most 99) with the number's sounds 0x24 frames later outside mode 8;
## the task asleep 9 visits, the system sound 0xe 80 frames later.
func round_call() -> void:
	var r := RoundTask.new()
	var md := mode()
	if vm.gs8(G_EXTRA) != 0:
		sound(SOUND_SYSTEM, ROUND_SOUND_EXTRA, 0)
		r.kind = KIND_EXTRA
	elif vm.gs32(G_SUDDEN) != 0:
		sound(SOUND_SYSTEM, ROUND_SOUND_SUDDEN, 0)
		r.kind = KIND_SUDDEN
	elif final_round():
		sound(SOUND_SYSTEM, ROUND_SOUND_FINAL, 0)
		r.kind = KIND_FINAL
	else:
		var n := mini(vm.gs16(RoundFlow.G_BATTLE if md == RoundFlow.MODE_LEGEND else RoundFlow.G_ROUND_SHOWN), 99)
		r.kind = n
		sound(SOUND_SYSTEM, ROUND_SOUND, 0)
		if md != MODE_NO_NUMBER:
			sound(SOUND_NUMBER, n, ROUND_NUMBER_DELAY)
	create(root, r)
	r.end = SLEEP
	r.counter = int(rate * ROUND_SLEEP + 0.5)
	sound(SOUND_SYSTEM, ROUND_FIGHT_KEY, int(rate * ROUND_FIGHT_DELAY))


## FUN_001a1e18(0) [B03]: never in the modes 6 / 8, Legend past its battle 7, else both sides one round short of the match.
func final_round() -> bool:
	match mode():
		6, MODE_NO_NUMBER:
			return false
		RoundFlow.MODE_LEGEND:
			return vm.gs16(RoundFlow.G_BATTLE) > 7
	for f in fighters:
		if m.s16(f + RoundFlow.WINS) < m.s32(f + RoundFlow.NEEDED) - 1:
			return false
	return true


## The round task (0x4b2cf0: init FUN_001f5800, step FUN_001f5ad8 [B03]).
class RoundTask:
	extends Task
	var kind := 0                          # +0x54
	var done := Word.new()                 # +0x50: the texts fade out once set
	var t := 0.0                           # +0x60
	var fight_made := false                # +0x58
	var plate: Task                        # +0x74

	func init(bt: BattleText) -> void:
		var s := ""
		match kind:
			KIND_SUDDEN:
				s = bt.text_of(T_SUDDEN)
			KIND_FINAL:
				s = bt.text_of(T_FINAL)
			KIND_EXTRA:
				s = bt.text_of(T_EXTRA)
			_:
				s = bt.text_of(T_BATTLE) if bt.mode() == MODE_NO_NUMBER else bt.text_of(T_BATTLE_N).replace("%d", str(kind))
		plate = bt.spawn(Task.new(), 9)                  # class 0x4b2f90 (flags 0x800d): drawn by no one
		var tt := TextTask.new()
		tt.setup(plate, done, bt.kern(s), ROUND_Y)
		bt.spawn(tt, 3)
		t = 0.0

	func step(bt: BattleText) -> void:
		t += bt.dt
		if t > 60.0 and not fight_made:
			var f := FightTask.new()
			f.setup(plate, done, bt.kern(bt.text_of(T_FIGHT)), FIGHT_Y)
			bt.spawn(f, 4)
			fight_made = true
		if t > 122.0:
			done.v = 1
			if children == 1:
				end = END_NOW


## TextTask's fields, which its sprites and glows read through their parent: they cast it to this base, not to TextTask,
## which makes them (a reference cycle of inner classes kept the scripts alive at a test's exit when GameFlow loaded first).
class TextVars:
	extends Task
	var plate: Task                        # +0x50
	var owner: Word                        # +0x54
	var code := PALETTE_TEXT               # +0x58
	var x := CENTRE_X                      # +0x60
	var y := 0.0                           # +0x64
	var x7c := 0.0                         # the leading sprite's x
	var p80 := 0.0                         # the frame's time
	var p84 := 0.0                         # in
	var p88 := 0.0                         # out
	var p8c := 0                           # the glow made (its life)
	var text := ""                         # +0xa4
	var max_scale := 16.0                  # FightTask's +0x134
	var flares := 0                        # FightTask's +0x130


## The round text (0x4b2f60: init FUN_001f3d78, step FUN_001f3e50): in over 48 frames with its sprites, at 0.16 the red streak
## and the glow (the drawn text), out over 18 frames once the round task's word is set.
class TextTask:
	extends TextVars

	func setup(pl: Task, w: Word, s: String, at_y: float) -> void:
		plate = pl
		owner = w
		text = s
		y = at_y

	func init(bt: BattleText) -> void:
		bt.spawn(SweepSprite.new(SweepSprite.F30))
		bt.spawn(SweepSprite.new(SweepSprite.F00))

	func step(bt: BattleText) -> void:
		p80 = bt.dt
		if p84 < 1.0:
			p84 += bt.dt * 0.020833332
			if p84 > 0.16 and p8c == 0:
				bt.spawn(StreakSprite.new(), 1)
				var g := Glow.new()
				bt.spawn(g)
				g.setup(bt, 0.00029999999, self)
				p8c = 1
		elif owner.v > 0:
			p88 = c01(p88 + bt.dt * 0.055555552)
			if p88 >= 1.0:
				end = END_NOW


## FIGHT!! (0x4b2e40: init FUN_001f3d78's pair, step FUN_001f5540): in over 40 frames, its glow at 0.06, from 0.16 four
## flares (the first with the ring, the bar and the burst), out over 18 frames once the word is set.
class FightTask:
	extends TextTask

	func step(bt: BattleText) -> void:
		p80 = bt.dt
		if p84 >= 1.0:
			if owner.v >= 1:
				p88 = c01(p88 + bt.dt * 0.055555552)
				if p88 >= 1.0:
					end = END_NOW
			return
		p84 += bt.dt * 0.024999999
		if p84 > 0.06 and p8c == 0:
			var g := FightGlow.new()
			bt.spawn(g)
			g.setup(bt, 0.00097, max_scale, self)
			p8c = 1
		if p84 > 0.16 and flares < 4:
			if flares == 0:
				bt.spawn(RingSprite.new())
				bt.spawn(BarSprite.new(BarSprite.DB0))
				bt.spawn(BarSprite.new(BarSprite.D80))
			bt.spawn(FlareSprite.new())
			flares += 1


# ---------------------------------------------------------------- the sprites (type 6)

## A type-6 task: FUN_001f2650(x, y, half w, half h, task, count, texture, grid, colour) [B03] (flags 0x306, blend 0x48).
class SpriteTask:
	extends Task
	var tex := 0                           # the effect set's sprite (fx_0000.glb)
	var grid := false
	var p120 := 0.0
	var p124 := 0.0
	var p128 := 0.0
	var p12c := 0.0
	var p130 := 0.0
	var p134 := 0.0

	func make(x: float, y: float, hw: float, hh: float, count: int, texture: int, uv_grid: bool, colour: Color) -> void:
		tex = texture
		grid = uv_grid
		sprites.clear()
		for i in count:
			var e := Entry.new()
			e.pos = Vector2(x, y)
			e.half = Vector2(hw, hh)
			e.colour = colour
			sprites.append(e)

	func e0() -> Entry:
		return sprites[0]

	## The steps' "copy e0 to e1" (the whole entry).
	func trail() -> Entry:
		sprites[1].copy_from(sprites[0])
		return sprites[1]


## The round text's two sweeping lights (FUN_001f3d78's classes: F30 the flare, tex 3 on the grid; F00 the glow, tex 6): from
## left of the screen to right of it as the text comes in, each with a trail (e1 = last frame's e0 at half alpha).
class SweepSprite:
	extends SpriteTask
	const F30 := 0
	const F00 := 1
	var kind := F30

	func _init(k := F30) -> void:
		kind = k

	func init(bt: BattleText) -> void:
		var p := parent as TextVars
		if kind == F30:
			p120 = -95.549995
			p124 = 735.55
			make(p120, p.y, 63.699997, 63.699997, 2, 3, true, Color(1.5, 0.38, 0.25, 0.7))
		else:
			p120 = -110.25
			p124 = 750.25
			make(p120, p.y, 73.5, 73.5, 2, 6, false, Color(1.0, 0.75, 0.79999995, 0.77699995))
		e0().turn = bt.rand_float.call()
		e0().pos.x = p120

	func step(_bt: BattleText) -> void:
		var p := parent as TextVars
		var e1 := trail()
		e1.colour.a *= 0.5
		if kind == F00:
			e1.scale *= 1.125
		var x := lerpf(p120, p124, clampf(p.p84 / 0.35, 0.0, 1.0999999))
		e0().pos.x = x
		if kind == F30:
			p.x7c = x
			e0().turn += p.p80 * 0.005
		else:
			e0().turn += p.p80 * 0.0765


## The round text's red streak (ED0: the screen-wide bar under the text, opening from a line).
class StreakSprite:
	extends SpriteTask
	var tx := 290.0

	func init(_bt: BattleText) -> void:
		var p := parent as TextVars
		p128 = p.p84
		p12c = 1.0 / (1.0 - p.p84)
		make(p.x7c, p.y, 640.0, 183.75, 2, 3, true, Color(0.79999995, 0.08, 0.13499999, 1.0))
		e0().scale.y = 0.0
		e0().turn = 0.0

	func step(bt: BattleText) -> void:
		var e1 := trail()
		e1.scale *= 1.125
		e1.colour.a *= 0.75
		var e := e0()
		e.pos.x = tx * 0.02 + e.pos.x * 0.97999996
		n28 += 1
		if n28 == 1:
			e1.colour.a *= 0.25
			e1.scale.y = 0.125
			return
		e.scale.y += bt.dt * (0.5 if e.scale.y < 1.0 else 0.049999997)
		e.colour.a *= 0.84999996
		p130 = clampf(p130 + bt.dt * 0.32999998, 0.0, 15.0)
		e.cell = int(p130)
		if e.colour.a < ALPHA_MIN:
			end = END_NOW


## FIGHT!!'s flares (E10): four growing rings, each bigger and turning faster by its place among the task's children.
class FlareSprite:
	extends SpriteTask

	func init(bt: BattleText) -> void:
		var p := parent as TextVars
		p130 = 0.33299997
		p124 = CENTRE_X
		p128 = CENTRE_X
		var half := (index - 3) * 64.0 + 64.0
		make(CENTRE_X, p.y, half, half, 1, 6, false, Color(1.0, 0.65, 0.14999999, 0.33299997))
		e0().turn = bt.rand_float.call()
		e0().scale = Vector2.ZERO
		p12c = -0.00125 - clampf(index - 3, 0.0, 9.0) * 0.0016666666

	func step(bt: BattleText) -> void:
		var e := e0()
		if p120 < 0.5:
			p120 += bt.dt / 12.0
		else:
			p120 = c01(p120 + bt.dt / 48.0)
			e.colour.a = p130 * (1.5 - p120)
		e.scale = Vector2.ONE * sn(p120 * 0.5)
		e.turn += p12c * bt.dt


## FIGHT!!'s ring (DE0): opens, then fades through the grid's cells.
class RingSprite:
	extends SpriteTask

	func init(bt: BattleText) -> void:
		var p := parent as TextVars
		p130 = 1.0
		make(CENTRE_X, p.y, 150.0, 150.0, 1, 3, true, Color(1, 1, 1, 1))
		var e := e0()
		e.turn = bt.rand_float.call()
		e.offset.y = 2.0
		e.scale = Vector2.ZERO
		p12c = 0.0009765625

	func step(bt: BattleText) -> void:
		var e := e0()
		if p120 < 0.5:
			p120 += bt.dt / 12.0
			e.scale = Vector2.ONE * sn(p120 * 0.5)
		else:
			p120 = c01(p120 + bt.dt / 48.0)
			e.colour.a = 2.0 * p130 * (1.0 - p120)
			e.cell = int(p120 * 15.9)
		e.turn += p12c * bt.dt


## FIGHT!!'s bar (DB0: tex 3 on the grid, cycling its cells) and burst (D80: tex 7): they open from the leading flare's x
## toward the centre, then close.
class BarSprite:
	extends SpriteTask
	const DB0 := 0
	const D80 := 1
	var kind := DB0

	func _init(k := DB0) -> void:
		kind = k

	func init(bt: BattleText) -> void:
		var p := parent as TextVars
		p124 = CENTRE_X
		if kind == DB0:
			p128 = p.p84
			p12c = 1.0 / (1.0 - p.p84)
			make(p.x7c, p.y, 512.0, 147.0, 1, 3, true, Color(1.0, 0.25, 0.125, 1.0))
		else:
			make(p.x7c, p.y, 260.0, 245.0, 1, 7, false, Color(1.0, 0.25, 0.125, 0.29999998))
		var e := e0()
		e.turn = 0.0
		e.scale.y = 0.0
		e.offset.y = 2.0
		e.order = int(bt.rand_int.call()) & 3

	func step(bt: BattleText) -> void:
		var e := e0()
		e.pos.x = p124 * 0.25 + e.pos.x * 0.75
		if p134 < 0.5:
			p134 += bt.dt * (0.25 if kind == DB0 else 1.0 / 6.0)
			var v := sn(p134 * 0.5)
			e.colour.a = v
			e.scale = Vector2(v, v)
		else:
			p134 = c01(p134 + bt.dt * (1.0 / 70.0 if kind == DB0 else 0.0062499996))
			var v := (sn(p134 - 0.25) + 1.0) * 0.5
			e.scale.y = v
			e.colour.a = sqrt(v)
			if e.colour.a < ALPHA_MIN:
				end = END_NOW
		if kind == DB0:
			p130 = clampf(p130 + bt.dt * 0.25, 0.0, 15.0)
			e.cell = int(p130)


# ---------------------------------------------------------------- the glows (the drawn texts) and their echoes

## The round text's glow (0x4b2e70: set up by FUN_001f3148, step FUN_001f3238, draw FUN_001f3c88 [B03]): the text itself,
## flashing from twice white down to white, growing from 1 to at most 608 / its width, with its shadow swinging under it and
## echoes drifting off it; once the text fades out, the echoes fly off left and right.  Asleep for its first 2 visits.
class Glow:
	extends Task
	var x := CENTRE_X                      # +0x58
	var host: TextTask                     # +0x50
	var from := 0.0                        # +0x5c
	var span := 1.0                        # +0x60
	var text := ""                         # +0x54
	var rgb := 2.0                         # +0x90 .. +0x98
	var alpha := 0.0                       # +0x9c
	var grow := 0.0                        # +0x68
	var scale := 1.0                       # +0x64
	var max_scale := 1.0                   # +0x6c
	var code := PALETTE_TEXT               # +0x8c
	var vx := 17.0                         # +0x84
	var shadow := Vector2.ZERO             # +0x78 / +0x7c
	var shadow_a := 0.0                    # +0x80
	var out := false                       # +0x88

	func setup(bt: BattleText, g: float, p: TextTask) -> void:
		host = p
		from = p.p84
		span = 1.0 / (1.0 - p.p84)
		text = p.text
		grow = g
		code = p.code
		class_draw = true
		bt.text_reset()
		max_scale = FIT_W / bt.text_width("$l#i", [text])
		end = SLEEP
		counter = 2

	func step(bt: BattleText) -> void:
		if host.p8c == 0:
			end = END_NOW
			return
		var t := (host.p84 - from) * span
		var f5 := clampf(t, 0.0, 2.0)
		var f14 := c01(t)
		alpha = c01(4.0 * f14)
		if f5 > 0.25:
			rgb = sn(c01((f5 - 0.25) * 1.111111) * 0.25 + 0.5) + 2.0
		scale = clampf(scale + grow, 0.0, max_scale)
		var q := (sn(c01(0.79999995 * f5) * 0.5 - 0.25) + 1.0) * 0.5
		var s := sqrt(q) if q > 0.0 else 0.0
		var f15 := sn(f14) if f14 < 0.25 else 1.0
		shadow_a = (sn(f14 * 0.5 - 0.25) + 1.0) * 0.5
		shadow = Vector2(cs(s * 0.27777776) * 16.0 * f15, sn(s * 0.27777776) * 4.0 * f15)
		if f5 < 1.0:
			var e := alpha * (sn(f5 * 0.47 + 0.25) + 1.0) * 0.375
			bt.spawn(Echo.new(text, Vector2(x, host.y), scale, 0.0069999998, 0.02, vx, e, 0))
			vx += bt.dt * 0.5
		elif host.p88 > 0.0:
			if not out:
				vx = 100.0
				out = true
			else:
				vx += bt.dt * 24.0
			f5 = (sn(c01(host.p88 * 1.1764706) * 0.25 + 0.5) + 1.0) * 0.5
			alpha = pow(f5, 1.25) if f5 > 0.0 else 0.0
			shadow_a *= pow(f5, 1.5) if f5 > 0.0 else 0.0
			var d := bt.dt * 6.0
			var k := 0
			for p in [[0.19999999, 0.5], [0.21, 0.7], [0.22, 0.9], [0.22999999, 1.0999999]]:
				for sgn in [1.0, -1.0]:
					bt.spawn(Echo.new(text, Vector2(x, host.y), scale, 0.0, p[0], sgn * (vx + d * k), f5 * p[1], 1))
				k += 1

	func draw(bt: BattleText) -> void:
		bt.text_reset()
		bt.text_apply("$l$P1#c%C#z$b1", [code, Color(rgb, rgb, rgb, alpha), scale, scale])
		bt.text_centred(Vector2(x, host.y), text)
		bt.text_apply("$l$P1#c%C#z$b1", [PALETTE_SHADOW, Color(0, 0, 0, shadow_a * 0.7), scale, scale])
		bt.text_centred(Vector2(x, host.y) + shadow, text)


## FIGHT!!'s glow (0x4b2d20: set up by FUN_001f4c10, step FUN_001f4d18, draw FUN_001f5358 [B03]): the text zooming in from
## 1 by its growth (the height lagging), flashing in, its shadow swinging, echoes while it flashes, and when it fades out
## it grows faster with two last echoes.
class FightGlow:
	extends Task
	var x := CENTRE_X                      # +0x58
	var host: TextTask                     # +0x50
	var text := ""                         # +0x54
	var phase := -0.25                     # +0x5c
	var sx := 1.0                          # +0x68
	var sy := 0.0                          # +0x6c
	var grow := 0.0                        # +0x70
	var cap := 1.0                         # +0x74
	var vx := 17.0                         # +0x8c
	var code := PALETTE_TEXT               # +0x9c
	var rgb := 0.0                         # +0xa0 .. +0xa8
	var alpha := 0.0                       # +0xac
	var shadow_a := 0.0                    # +0x88
	var swing := 0.0                       # +0x94
	var shadow := Vector2.ZERO             # +0x80 / +0x84

	func setup(bt: BattleText, g: float, most: float, p: TextTask) -> void:
		host = p
		text = p.text
		code = p.code
		class_draw = true
		grow = g * bt.dt
		bt.text_reset()
		cap = minf(FIT_W / bt.text_width("$l#i", [text]), most)

	func step(bt: BattleText) -> void:
		sx = clampf(sx + grow, 0.0, cap)
		sy = 0.32999998 * sx + 0.67 * sy
		var a := 1.0
		var c := 1.0
		if phase < 0.25:
			phase += bt.dt * 0.049999997
			c = sn(phase) + 1.0
			a = c * 0.5
		elif phase < 0.75:
			phase += bt.dt * 0.00862069
			c = (sn(phase) + 1.0) * 0.5 + 1.0
		var g2 := 1.0
		if host.p88 > 0.0:
			var g := sn(c01(host.p88) * 0.25 + 0.5) + 1.0
			c *= g
			g2 = g * g if g != 0.0 else 0.0
			a *= g2
		rgb = c
		alpha = a
		shadow_a = (sn(clampf(phase, 0.0, 0.5) * 0.5 + 0.75) + 1.0) * g2
		swing = c01(swing + bt.dt * 0.026315788)
		var th := pow((sn(swing * 0.5 - 0.25) + 1.0) * 0.5, 1.5)
		shadow = Vector2(cs(th * 0.27777776) * 14.0, sn(th * 0.27777776) * 4.0)
		if phase < 0.5:
			var e := (sn(2.0 * phase * 0.47 + 0.25) * alpha + alpha) * 0.5625
			bt.spawn(Echo.new(text, Vector2(x, host.y), sx, float(code), 0.02, vx, e, 0))
			vx += bt.dt * 0.5
		if host.p88 > 0.0:
			sx = clampf(sx + 4.0 * grow, 0.0, cap)
			sy = 0.75 * sx + 0.25 * sy
			grow *= 1.25 * bt.dt
			if host.p88 < 0.25:
				var e1 := Echo.new(text, Vector2(x, host.y), sx, 0.06999999, 0.055, 0.0, alpha * 0.33299997, 1)
				e1.late = true
				e1.code = code
				bt.spawn(e1)
				var e2 := Echo.new(text, Vector2(x, host.y), sx, 0.049999997, -0.03, 0.0, alpha * 0.33299997, 0)
				e2.late = true
				e2.code = code
				bt.spawn(e2)

	func draw(bt: BattleText) -> void:
		bt.text_reset()
		bt.text_apply("$l$P1#c%C#z$b1", [code, Color(rgb, rgb, rgb, alpha), sx, sy])
		bt.text_centred(Vector2(x, host.y), text)
		bt.text_apply("$l$P1#c%C#z$b1", [PALETTE_SHADOW, Color(0, 0, 0, shadow_a * 0.7), sx, sy])
		bt.text_centred(Vector2(x, host.y) + shadow, text)


## An echo of a glow's text (0x4b2ea0: step FUN_001f2f40, additive; `late`: 0x4b2d50, step FUN_001f4990, on the layer 3): it
## drifts by vx (slowing by one a frame), grows by its steps, its green and blue (mode 1: green and red) fade, its alpha x 0.55
## a frame (the late one: its alpha 1 - t over 11 frames, its growth x 1.25 a frame).  It draws without a reset.
class Echo:
	extends Task
	var text := ""
	var at := Vector2.ZERO                 # +0x60 / +0x64
	var size := Vector2.ONE                # +0x68 / +0x6c
	var grow := Vector2.ZERO               # +0x74 / +0x78
	var vx := 0.0                          # +0x7c
	var colour := Color(1, 1, 1, 0)        # +0x50 .. +0x5c
	var a70 := 0.0                         # +0x70
	var mode := 0                          # +0x88
	var code := PALETTE_TEXT               # +0x8c
	var late := false
	var t80 := 0.0                         # the late one's +0x80

	func _init(s: String, p: Vector2, sc: float, dsx: float, dsy: float, v: float, a: float, md: int) -> void:
		text = s
		at = p
		size = Vector2(sc, sc)
		grow = Vector2(dsx, dsy)
		vx = v
		a70 = a
		colour.a = a
		mode = md
		class_draw = true

	func step(bt: BattleText) -> void:
		if not late and a70 < ALPHA_MIN:
			end = END_NOW
			return
		at.x += vx
		vx += -bt.dt if vx > 0.0 else bt.dt
		size += grow
		if mode == 0:
			colour.g *= 0.84999996
			colour.b *= 0.79999995
		elif late:
			colour.g *= 0.91999996
			colour.r *= 0.83
		else:
			colour.g *= 0.9
			colour.r *= 0.84999996
		if n28 == 0:
			n28 = 1
			grow *= bt.dt
			vx *= bt.dt
			if not late:
				a70 *= 0.54999995
		elif late:
			grow *= 1.25 * bt.dt
		else:
			a70 *= bt.rate * 0.54999995
		if late:
			t80 = c01(t80 + bt.dt * 0.090909086)
			if t80 >= 1.0:
				end = END_NOW
				return
			colour.a = a70 * (1.0 - t80)
		else:
			colour.a = a70

	func draw(bt: BattleText) -> void:
		bt.text_apply("$l$P1#c%C#z$b2$p3" if late else "$l$P1#c%C#z$b2", [code, colour, size.x, size.y])
		bt.text_centred(at, text)


# ---------------------------------------------------------------- the banner (K.O., the results, the letters)

## The banner (0x4b2fc0: set up by FUN_001f1c38, init FUN_001f1ca0, step FUN_001f1d80, draw FUN_001f1f60 [B03]): the text
## zooms down from (e8 + 5) times its size in 12 frames, two ghosts behind it; then it flashes in, grows slowly (by `grow`, at
## most 2 %, the width cut to 564.7 pixels) with its shadow under it; once its owner's word is set it fades out redder.
class Banner:
	extends Task
	var code := 0                          # +0xd4
	var grow := 0.0                        # +0x100
	var at := Vector2.ZERO                 # +0xd8 / +0xdc
	var dir := Vector2.ZERO                # +0xe0 / +0xe4
	var e8 := 0.0
	var owner: Word                        # +0xd0
	var text := ""
	var cap := 0.02                        # +0x104
	var fit := 1.0                         # +0x108
	var ec := 0.0
	var f0 := 0.0
	var f4 := 0.0
	var f8 := 0.0
	var fc := 0.0
	var prev: Array[float] = [0.0, 0.0, 0.0, 0.0]   # +0x110 .. +0x11c
	var prev_ec := 0.0                     # +0x10c
	var colour := Color(1, 1, 1, 0)        # +0x130 .. +0x13c

	const WIDE := 564.7058
	const FULL := 575.99994

	func _init(p: Vector2, d: Vector2, g: float, big: float, palette: int, s: String, w: Word) -> void:
		at = p
		dir = d
		grow = g
		e8 = big
		code = palette
		text = "$P1/" + s + "$P0$b0"
		owner = w if w else Word.new()
		class_draw = true

	func init(bt: BattleText) -> void:
		bt.text_reset()
		bt.text_apply("$l")
		var w := bt.text_width(text)
		if w > WIDE:
			cap = 0.02
			fit = WIDE / w
		else:
			fit = 1.0
			cap = minf(FULL / w - 1.0, 0.02)
		colour = Color(1, 1, 1, 0)

	func step(bt: BattleText) -> void:
		prev = [f0, f4, f8, fc]
		prev_ec = ec
		ec = c01(ec + bt.dt / 12.0)
		if ec >= 1.0:
			f0 = c01(f0 + bt.dt * 0.049999997)
			f4 = clampf(f4 + bt.dt * 0.07142857, 0.0, 2.0)
		if f0 > 0.0:
			if owner.v < 1:
				f8 = clampf(f8 + grow, 0.0, cap)
			else:
				if fc >= 1.0:
					end = END_NOW
				fc = c01(fc + bt.dt / 12.0)
				colour.r *= 0.83
				colour.g *= 0.91999996

	func draw(bt: BattleText) -> void:
		bt.text_reset()
		bt.text_apply("#c", [code])
		if prev[0] < 1.0:
			var w0 := (sn(f0 / 4.0 + 0.75) + 1.0)
			bt.text_apply("$b2#A$l#z", [ec * (1.0 - f0) * 0.75, ((1.0 - ec) * (e8 + 4.0) + 1.0 + w0 * 0.5) * fit,
				(1.0 - ec) * 4.0 + 1.0 + w0 * 0.25])
			bt.text_centred(at, text)
			var w1 := (sn(prev[0] / 4.0 + 0.75) + 1.0)
			bt.text_apply("$b2#A$l#z", [prev_ec * (1.0 - prev[0]) * 0.5, ((1.0 - prev_ec) * (e8 + 4.0) + 1.0 + w1 * 0.35) * fit,
				(1.0 - prev_ec) * 4.0 + 1.0 + w1 * 0.29999998])
			bt.text_centred(at, text)
		var g := ((sn(fc / 4.0 + 0.75) + 1.0) * 0.59999996 + f8) * 4.0
		var s := g + 1.0
		var pos := at + g * dir
		if f0 > 0.0 and owner.v < 1:
			var c := (sn(f4 / 4.0 + 0.25) + 1.0) * 0.5 + 1.0
			bt.text_apply("$b1$l#z%C", [s * fit, s, Color(c, c, c, f0)])
			bt.text_centred(pos, text)
			if ec >= 1.0 and f4 < 2.0:
				var w2 := (sn(f4 / 8.0 + 0.75) + 1.0)
				bt.text_apply("$b2#A$l#z", [2.0 * (sn(f4 / 8.0 + 0.5) + 1.0), ((1.0 - prev_ec) * (e8 + 4.0) + 1.0 + w2 * 0.12) * fit,
					(1.0 - prev_ec) * 4.0 + 1.0 + w2 * 0.42])
				bt.text_centred(at, text)
			bt.text_apply("#c$b1#z%C", [PALETTE_SHADOW, s * fit, s, Color(0, 0, 0, f0 * 0.75)])
			bt.text_centred(Vector2(pos.x, pos.y + 2.0 * f4 * s), text)
			bt.text_apply("#c#C", [code, -1])
			return
		if owner.v >= 1:
			colour.a = sn(fc / 4.0 + 0.5) + 1.0
			bt.text_apply("$b2%C$l#z", [colour, s * fit, s])
			bt.text_centred(pos, text)
			var s2: float = ((sn(prev[3] / 4.0 + 0.75) + 1.0) * 0.59999996 + prev[2]) * 4.0 + 1.0
			colour.a = (sn(prev[3] / 4.0 + 0.5) + 1.0) * 0.5
			bt.text_apply("$b2%C$l#z", [colour, s2 * fit, s2])
			bt.text_centred(at, text)


# ---------------------------------------------------------------- the K.O. text

## FUN_001f6ae8 [B03] (phase 3's frame 0 outside the attract's sub-modes; the phases 0x22 / 0x23 too): the K.O. task.
func ko_text() -> void:
	create(root, KoTask.new())


## The K.O. task (init FUN_001f68a0, step FUN_001f6928 [B03]): the result's text and sound; its banner after 12 frames; it
## lives 300 visits, or 2 more once the phase changed.
class KoTask:
	extends Task
	var text := ""                         # +0x50
	var t := 0.0                           # +0xd4
	var phase := 0                         # +0xd8
	var sounded := false                   # +0xdc
	var res := 0
	var owner := Word.new()                # +0xd0: never set

	func init(bt: BattleText) -> void:
		res = bt.vm.gs32(RoundFlow.G_RESULT_COPY)
		var id: int = KO_TEXTS[res] if res >= 0 and res < KO_TEXTS.size() else 0
		text = bt.kern(bt.text_of(id)) if id != 0 else ""
		counter = KO_LIFE
		end = END_TIMED
		phase = bt.vm.gs32(RoundFlow.G_PHASE)

	func step(bt: BattleText) -> void:
		t += bt.dt
		var y := KO_Y
		if BattleRules.on(bt.vm, 0, RULE_KO_HIGH) or BattleRules.on(bt.vm, 1, RULE_KO_HIGH):
			y = KO_Y_RULE
		if bt.mode() == MODE_DEMO:
			y = KO_Y_DEMO
		if children == 0 and t > 12.0 and text != "":
			bt.spawn(Banner.new(Vector2(CENTRE_X, y), Vector2.ZERO, 0.00012, 3.0, PALETTE_GOLD, text, owner))
		if not sounded:
			var s: int = KO_SOUNDS[res] if res >= 0 and res < KO_SOUNDS.size() else 0
			if s & NARRATOR_BIT:
				bt.sound(SOUND_NARRATOR, s & ~NARRATOR_BIT)
			elif s != 0:
				bt.sound(SOUND_SYSTEM, s)
			sounded = true
		if bt.vm.gs32(RoundFlow.G_PHASE) != phase:
			if n28 > 1:
				end = END_NOW
			n28 += 1


# ---------------------------------------------------------------- the results

## FUN_001f6828(1) [B03] (phase 5's frame 0 unless the attract's sub-mode, the result lock or Legend): the result task.
func result() -> void:
	create(root, ResultTask.new())


## ResultTask's time, which its winner task reads through its parent (a base, as TextVars).
class ResultVars:
	extends Task
	var t := 0.0                           # +0x2c


## The result task (init FUN_001f7d78, step FUN_001f67d0, destroy FUN_001f67a8 [B03]): it ends the last one and starts the
## draw's letters (the result 10 .. 12, unless a named match code has a winner) or the winner's banner task; it ends with
## the result lock or out of phase 5.
class ResultTask:
	extends ResultVars

	func init(bt: BattleText) -> void:
		if bt.last_result and not bt.last_result.dead:
			bt.last_result.state = DYING
		bt.last_result = self
		var banner := bt.mode() != MODE_NO_BANNER
		var res := bt.vm.gs16(RoundFlow.G_RESULT)
		if bt.vm.gs8(RoundFlow.G_MATCH_CODE) in RoundFlow.RESULT_NAMED_CODES and bt.vm.gs8(RoundFlow.G_WINNER) != -1:
			res = -1
		if res in RoundFlow.RESULT_DRAWS:
			var l := LetterTask.new()
			l.setup(bt.result_y(), 0.0, 0.0, SOUND_SYSTEM, banner, DRAW_SOUND, T_DRAW, PALETTE_RED, LETTER_GAP)
			bt.spawn(l)
		else:
			var r := WinnerTask.new()
			r.banner = banner
			bt.spawn(r)

	func step(bt: BattleText) -> void:
		t += bt.dt
		if bt.vm.gs32(RoundFlow.G_RESULT_LOCK) != 0 or bt.vm.gs32(RoundFlow.G_PHASE) != 5:
			end = END_NOW

	func destroy(bt: BattleText) -> void:
		if bt.last_result == self:
			bt.last_result = null


## The result banner's y: 276 in the modes 3 / 0x19 with the match code 0xe, else 340.
func result_y() -> float:
	return RESULT_Y_HIGH if mode() in HIGH_MODES and vm.gs8(RoundFlow.G_MATCH_CODE) == HIGH_CODE else RESULT_Y


## The winner's banner task (0x4b2cc0: init FUN_001f6310, step FUN_001f6580 [B03]).  With DAT_00419d13 set outside mode
## 0x15: "<NAME> WINS!!" in gold, the winner's own bank entry 0, the silent system sound 0x18 53 or 68 frames later; else YOU
## WIN!! (gold, 0x16) for the human's fighter or (mode 0x15) a player's side, YOU LOSE!! (red, 0x17).  The banner after 24
## frames of the result task.
class WinnerTask:
	extends Task
	var banner := true                     # +0x6c
	var voice := true                      # +0x68
	var shown := false                     # +0x50
	var owner := Word.new()                # +0x5c: never set
	var late := 0.0                        # +0x64
	var code := PALETTE_GOLD               # +0x54
	var grow := 0.0                        # +0x58
	var text := ""                         # +0x70

	func init(bt: BattleText) -> void:
		var w := bt.vm.gs8(RoundFlow.G_WINNER)
		if w < 0 or w > 1:
			end = END_NOW
			return
		var f := bt.fighters[w]
		var md := bt.mode()
		var snd := -1
		if bt.vm.gs8(RoundFlow.G_NO_HUMAN_START) != 0 and md != RoundFlow.MODE_RESULT_SIDES:
			code = PALETTE_GOLD
			if voice:
				bt.sound(SOUND_OWN, w, RoundFlow.RESULT_VOICE_ENTRY)
			var id := bt.m.s16(f + MotionVM.F_ID)
			late = RESULT_LATE_LONG if long_wait(id) else RESULT_LATE
			text = "%s %s" % [bt.font.profile_name(id, Roster.name_of(id)), bt.kern(bt.text_of(T_WINS))]
			grow = 0.000057499998
		elif (md == RoundFlow.MODE_RESULT_SIDES and bt.m.u8(f + F_SIDE_HUMAN) == 0) or (md != RoundFlow.MODE_RESULT_SIDES and bt.vm.gs32(MotionVM.G_HUMAN) == f):
			code = PALETTE_GOLD
			snd = RoundFlow.RESULT_WIN_SOUND
			text = bt.kern(bt.text_of(T_YOU_WIN))
			grow = 0.00014999999
		else:
			code = PALETTE_RED
			snd = RoundFlow.RESULT_LOSE_SOUND
			text = bt.kern(bt.text_of(T_YOU_LOSE))
			grow = 1e-4
		if snd > 0 and voice:
			bt.sound(SOUND_SYSTEM, snd)

	func step(bt: BattleText) -> void:
		var p := parent as ResultVars
		if not shown and p.t > RESULT_WAIT:
			shown = true
			if banner:
				bt.spawn(Banner.new(Vector2(CENTRE_X, bt.result_y()), Vector2.ZERO, grow, 0.0, code, text, owner))
		if late > 0.0:
			late -= bt.dt
			if late <= 0.0:
				bt.sound(SOUND_SYSTEM, RESULT_LATE_SOUND)

	## FUN_001f6310's 68-frame ids.  (In the class: an inner class's call of the outer script's static by its class_name kept
	## the scripts alive at a test's exit when GameFlow loaded first.)
	static func long_wait(id: int) -> bool:
		if id in LATE_LONG_IDS:
			return true
		for r in LATE_LONG_RANGES:
			if id - r[0] >= 0 and id - r[0] < r[1]:
				return true
		return false


## GAME OVER (FUN_001f7c88 [B03]): the letters at y 200 with the narrator's line 2.
func game_over() -> void:
	var l := LetterTask.new()
	l.setup(GAME_OVER_Y, 0.0, 0.0, SOUND_NARRATOR, true, GAME_OVER_LINE, T_GAME_OVER, PALETTE_GAME_OVER, LETTER_GAP)
	create(root, l)


## A text letter by letter (0x4b2c30: set up by FUN_001f73d0, init FUN_001f7460, step FUN_001f7628 [B03]): the kerned text
## split into its letters (each with the codes before it, at most 0x16), laid out centred by their widths; a banner for each
## letter every `gap` frames from frame 12.
class LetterTask:
	extends Task
	var y := 0.0                           # +0x68
	var grow := 0.0                        # +0x70
	var e8 := 0.0                          # +0x74
	var kind := SOUND_SYSTEM               # +0xd0
	var banner := true                     # +0xd1
	var snd := 0                           # +0x54
	var text_id := 0                       # +0x58
	var code := 0                          # +0xd3
	var gap := LETTER_GAP                  # +0xd5
	var letters: Array[String] = []
	var widths: Array[float] = []          # +0x78
	var x := 0.0                           # +0x60
	var wait := 12.0                       # +0x6c
	var next := 0                          # +0xd2
	var t := 0.0                           # +0x2c
	var owner := Word.new()                # +0x50

	func setup(at_y: float, g: float, big: float, k: int, b: bool, s: int, id: int, palette: int, every: float) -> void:
		y = at_y
		grow = g
		e8 = big
		kind = k
		banner = b
		snd = s
		text_id = id
		code = palette
		gap = every

	func init(bt: BattleText) -> void:
		letters = split_letters(bt.kern(bt.text_of(text_id)))
		widths.clear()
		var total := 0.0
		for l in letters:
			var w := bt.font.advance(bt.st, "$l$P1%i", [l]).x
			widths.append(w)
			total += w
		x = CENTRE_X - total * 0.5 + (widths[0] * 0.5 if widths.size() > 0 else 0.0)
		if kind == SOUND_SYSTEM:
			bt.sound(SOUND_SYSTEM, snd)
		elif kind != SOUND_NONE and snd != 0:
			bt.sound(SOUND_NARRATOR, snd)
		wait = 12.0

	func step(bt: BattleText) -> void:
		if next < letters.size():
			if wait <= 0.0:
				if banner:
					bt.spawn(Banner.new(Vector2(x, y), Vector2.ZERO, grow, e8, code, letters[next], owner))
				x += (widths[next] + (widths[next + 1] if next + 1 < widths.size() else 0.0)) * 0.5
				next += 1
				wait = gap
			else:
				wait -= bt.dt
			return
		t += 1.0 / 60.0
		if t > 1.0:
			n28 = 1

	## FUN_001f7460's split: each source letter with the kerning codes before it, at most LETTER_MAX.  (In the class: see
	## WinnerTask.long_wait.)
	static func split_letters(s: String) -> Array[String]:
		var out: Array[String] = []
		var cur := ""
		var i := 0
		while i < s.length() and out.size() < LETTER_MAX:
			if s[i] == "$" and i + 1 < s.length() and s[i + 1] == "l":
				var j := i + 2
				while j < s.length() and s[j].is_valid_int():
					j += 1
				if j < s.length() and s[j] == "/":
					j += 1
				cur += s.substr(i, j - i)
				i = j
				continue
			out.append(cur + s[i])
			cur = ""
			i += 1
		return out


## The Legend summary's "Congratulations!" (EffeCong, FUN_002bbc08 / FUN_002c5ed8 [B03]: text 0x5b at y 224, done after 264
## frames past its banner): the text task under the battle task.
func congratulations() -> CongTask:
	return create(root, CongTask.new()) as CongTask


## BATTLE RESULT's "LEVEL UP" (EffeLeve, FUN_002bbb28 / FUN_002c59f8 [B03]: the same text task with the text 0x26 at y 322, done
## 54 frames past its banner; EffeLeve's update FUN_002c5aa8 ends it once FUN_001f7928 reports it done).
func level_up() -> CongTask:
	return create(root, CongTask.new(CongTask.LEVEL_UP_ID, CongTask.LEVEL_UP_Y, CongTask.LEVEL_UP_LIFE)) as CongTask


## EffeCong's text task (vtable 0x4b3020: init FUN_001f7938, step FUN_001f7a98 [B03]): the letters (a letter task without a sound,
## FUN_001f73d0(y, 0, 5, .., 0, 1, 0, text, 7, 1): palette 7, one letter a frame), after 36 frames the whole text's banner at
## (320, y) in palette 14 growing by 5e-5 (FUN_001f1c38), then the letters' owner word set (they fade out) and the task done
## (+0x28) once its count passes its life (264); EffeCong's update (FUN_002c5f88) ends it on its next visit, its children with
## it.  EffeLeve makes the same task with its own text, y and life.
class CongTask:
	extends Task
	const TEXT_ID := 0x5b                  # +0x6c: 0x600005b "Congratulations!"
	const Y := 224.0                       # +0x60
	const LIFE := 264.0                    # +0x78
	const LEVEL_UP_ID := 0x26              # EffeLeve's: 0x6000026 "LEVEL UP", y 322 (0x43a10000), life 54 (0x42580000)
	const LEVEL_UP_Y := 322.0
	const LEVEL_UP_LIFE := 54.0
	const WAIT := 36.0                     # +0x58
	const LETTER_BIG := 5.0
	const LETTER_PALETTE := 7              # +100
	const LETTER_GAP := 1.0
	const PALETTE := 0xe                   # +0x68
	const GROW := 5.0e-05                  # +0x74 (0x3851b717)
	var wait := WAIT
	var t := 0.0                           # +0x5c
	var letters: LetterTask                # +0x54
	var text := ""                         # +0x80
	var owner := Word.new()                # +0x50
	var text_id := TEXT_ID
	var y := Y
	var life := LIFE

	func _init(id := TEXT_ID, at_y := Y, frames := LIFE) -> void:
		text_id = id
		y = at_y
		life = frames

	func init(bt: BattleText) -> void:
		letters = LetterTask.new()
		letters.setup(y, 0.0, LETTER_BIG, SOUND_NONE, true, 0, text_id, LETTER_PALETTE, LETTER_GAP)
		bt.spawn(letters)
		text = bt.kern(bt.text_of(text_id))

	func step(bt: BattleText) -> void:
		if n28 != 0:                           # FUN_002c5f88 [L: its visit before this task's]
			end = END_NOW
			return
		if wait > 0.0:
			wait -= bt.dt
			if wait <= 0.0:
				bt.spawn(Banner.new(Vector2(CENTRE_X, y), Vector2.ZERO, GROW, 0.0, PALETTE, text, owner))
			return
		letters.owner.v = 1
		t += bt.dt
		if life < t:
			n28 = 1


# ---------------------------------------------------------------- NEW CHALLENGER!!

## FUN_001f87d8 [B03] (a challenger's join: scene 8's window FUN_001a88d8 at its frame 0, the mode select's
## sc3_modeselect_versus_join at its frame 0, the select's join FUN_00261418): the banner task, a child of the task running.
func challenger_banner(scene: int, incumbent: int) -> ChallengerBanner:
	return create(root, ChallengerBanner.new(scene, incumbent)) as ChallengerBanner


## NEW CHALLENGER!! (0x4b2bd0: init FUN_001f7f30, step FUN_001f8038, draw FUN_001f8240 [B03]): from the challenger's edge (the
## incumbent DAT_00419718 ^ 1: 0 the left, else the right) a ribbon reaches out 960 pixels in 48 frames, its middle vertex
## sweeping out every 30 frames, drawn subtractively (0x42) in the colour (0.893, 0.537, 0.433) on four triangles of six
## vertices; the text slides in from beyond that edge to the centre in 18 frames (its alpha with it), blinking every 4 frames
## between the palettes 0xe and 7 with a pulse of its scale that dies away past 0.7 s, and a subtractive ghost trailing it that
## drifts out 256 pixels a second.  It lives 180 visits on the select (scene 0xb), else 1200.  The text's codes come from
## sprintf (FUN_0036f7a8, "%%C" -> "%C"); its draw at the text priority 4 (`#Z#p`).  [C code; the ribbon's place in the frame's
## order (before the texts): H]
class ChallengerBanner:
	extends Task
	var side := 0                          # +0x98
	var x0 := 0.0                          # +0xa0: the ribbon's edge
	var width := 0.0                       # +0xc4: the text's width (FUN_0011fa78)
	var reach_t := 0.0                     # +0x90: the ribbon, in over 48 frames
	var last_t := 0.0                      # +0xd0: +0x90 before this step
	var slide := 0.0                       # +0x94: the text's slide and alpha, in over 18 frames
	var reach := 0.0                       # +0xac
	var near_h := 0.0                      # +0xb4: the ribbon's half height at its edge
	var far_h := 0.0                       # +0xb8: ... at its end
	var offset := 0.0                      # +0xb0: the text's distance from the centre
	var far := 0.0                         # +0xc0
	var sweep := 0.0                       # +0xbc: the middle vertex's share of the reach (mod 1)
	var x := 0.0                           # +0xd4: the text's centre
	var trail := 0.0                       # +0xcc: its lagging copy (the ghost's)
	var frames := 0                        # +0x9c
	var seconds := 0.0                     # +0xe4: DAT_00398f6c a draw
	var wave := 0.0                        # +0xd8: the ghost's drift (mod 1)
	var pulse := 1.0                       # +0xdc / +0xe0
	var life := 0

	const TEXT := "$l#z#b#c#A%C$P1/NE$l6W C$l2HAL$l4L$l4E$l2N$l3GE$l4R!!$P0$b0"   # after sprintf of B03 0x4c73b0
	const Y := 250.0                       # +0xa4
	const SCREEN_W := 640.0
	const LIFE_SELECT := 0xb4
	const LIFE := 0x4b0
	const SELECT_SCENE := 0xb
	const REACH_FRAMES := 0.0208333320915699     # 1 / 48
	const SLIDE_FRAMES := 0.0555555522441864     # 1 / 18
	const SWEEP_FRAMES := 0.03333333134651184    # 1 / 30
	const REACH := 960.0
	const HEIGHT := 26.0
	const FAR_POW := 0.765                       # FUN_00100d88(FUN_00100e58(x) x 0.765)
	const SECOND := 0.01668335                   # DAT_00398f6c at 59.94 Hz (FUN_0012d1d8)
	const GHOST := 256.0
	const PRIORITY := 4
	const TRIS := [0, 1, 3, 4, 3, 1, 1, 2, 4, 5, 4, 2]     # B03 0x4c73f0
	const COLOUR := Color(0.8929999470710754, 0.5369999408721924, 0.43299999833106995)
	const EDGE_A := 0.325
	const MID_A := 0.8969999551773071
	const PALETTES := [7, 0xe]
	const GREENS := [1.0499999523162842, 1.0999999046325684]
	const BLUES := [0.6000000238418579, 1.0]
	const PULSES := [1.0124999284744263, 1.0]
	const RED := 1.149999976158142
	const PULSE_KEEP := 0.7
	const PULSE_FROM := 0.7                      # seconds before the pulse dies away over 1.5 s
	const PULSE_OVER := 1.5

	func _init(scene: int, incumbent: int) -> void:
		side = 0 if (incumbent ^ 1) == 0 else 1
		life = LIFE_SELECT if scene == SELECT_SCENE else LIFE
		class_draw = true

	func init(bt: BattleText) -> void:
		x0 = 0.0 if side == 0 else SCREEN_W
		bt.text_reset()
		width = bt.font.advance(bt.st, TEXT, [1.0, 1.0, 1, 0, 1.0, Color(1, 1, 1, 1)]).x
		last_t = 0.0
		counter = life
		end = END_TIMED
		pulse = 1.0

	func step(bt: BattleText) -> void:
		last_t = reach_t
		reach_t = c01(reach_t + bt.dt * REACH_FRAMES)
		slide = c01(slide + bt.dt * SLIDE_FRAMES)
		var s := sn(slide * 0.25 + 0.25)
		reach = reach_t * REACH
		near_h = reach_t * HEIGHT
		offset = (width * 0.5 + SCREEN_W * 0.5) * s
		var f := sn(reach_t * 0.25 + 0.75) + 1.0
		far = 0.0 if f == 0.0 else exp(log(f) * FAR_POW)
		far_h = far * HEIGHT
		if n28 != 0:
			trail = trail * 0.75 + x * 0.25
		x = SCREEN_W * 0.5 - offset if side == 0 else SCREEN_W * 0.5 + offset
		if n28 == 0:
			trail = x
		n28 += 1
		sweep = fmod(sweep + bt.dt * SWEEP_FRAMES, 1.0)
		frames += 1

	## The ribbon's six vertices: [positions, colours].
	func ribbon() -> Array:
		var dir := 1.0 if side == 0 else -1.0
		var xs := [x0, x0 + dir * reach * sweep, x0 + dir * reach]
		var pts := PackedVector2Array()
		var cols := PackedColorArray()
		for i in 6:
			var a := -near_h if i < 3 else near_h
			var b := -far_h if i < 3 else far_h
			var y: float = [a, (a + b) * 0.5, b][i % 3]
			pts.append(Vector2(xs[i % 3], Y + y))
			cols.append(Color(COLOUR, [reach_t * EDGE_A, far * MID_A, far * EDGE_A][i % 3]))
		return [pts, cols]

	func draw(bt: BattleText) -> void:
		var blink := (frames >> 2) & 1
		bt.text_reset()
		bt.text_apply("#Z#p", [0, PRIORITY])
		var lit := Color(RED, GREENS[blink], BLUES[blink], slide)
		seconds += SECOND
		wave = fmod(wave + SECOND, 1.0)
		var drift := sn(wave * 0.25 + 0.75) + 1.0
		var ghost := Color(RED, GREENS[blink], BLUES[blink], last_t * 0.59999996 * drift)
		if side == 0:
			drift = -drift
		pulse = PULSES[blink] * 0.29999998 + pulse * PULSE_KEEP
		var sc := pulse
		if seconds > PULSE_FROM and sc > 1.0:
			var k := clampf(seconds - PULSE_FROM, 0.0, PULSE_OVER)
			sc = (sc - 1.0) * (sn(k * 0.3333333134651184 + 0.25) + 1.0) * 0.5 + 1.0
		var pal: int = PALETTES[blink]
		bt.text_centred(Vector2(x, Y), TEXT, [sc, sc, 1, pal, slide, lit])
		bt.text_centred(Vector2(trail * 0.75 + x * 0.25 + drift * GHOST, Y), TEXT, [sc, sc, 3, pal, last_t * 0.59999996, ghost])
		bt.text_apply("#Z#p", [0, 0])
		var r := ribbon()
		for k in range(0, TRIS.size(), 3):
			var i: int = TRIS[k]
			var j: int = TRIS[k + 1]
			var l: int = TRIS[k + 2]
			bt.draws.append({tri = {points = PackedVector2Array([r[0][i], r[0][j], r[0][l]]),
				colors = PackedColorArray([r[1][i], r[1][j], r[1][l]]), blend = SysFont.BLEND_SUB}})
