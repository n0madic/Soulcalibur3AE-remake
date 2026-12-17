class_name VersusRecord
extends RefCounted
## A fighter's versus record (+0x51e8, 40 bytes; docs/05-rendering-audio-ui.md 4.4 "The trophy count"; B03 addresses): the wins
## (+0, the credit overlay's CHAMPION line and the VS ranking's count), the streak (+6, the HUD's trophy count) and the ids of the
## last 32 beaten opponents (+8, newest first).  The words +2 / +4 are cleared with the wins; their use was not found.

const BEATEN := 32
const INFERNO := 0x13

var wins := 0
var streak := 0
var beaten := PackedInt32Array()


func _init() -> void:
	beaten.resize(BEATEN)


## FUN_001e59c0 (sc3_round_end_decide, the versus winner): one more win and streak, the beaten fighter `id` first in the list (for
## Inferno the fighter it copies, `copied`, +0x2322).
func add_win(id: int, copied := -1) -> void:
	wins += 1
	streak += 1
	beaten = PackedInt32Array([copied if id == INFERNO and copied >= 0 else id]) + beaten.slice(0, BEATEN - 1)


## FUN_001e5920: the streak and the list cleared, and the wins unless `keep_wins` (FUN_001e59a0, an interrupted champion's; the
## versus loser and a continue clear it all, FUN_001e5980).
func clear(keep_wins := false) -> void:
	streak = 0
	beaten.fill(0)
	if not keep_wins:
		wins = 0


# ---------------------------------------------------------------- the record in a bout's fighter memory

const AT := 0x51e8                        # the fighter's record: +0 wins, +2 / +4 cleared with them, +6 streak, +8 the ids (bytes)
const WINS := 0
const STREAK := 6
const IDS := 8
const F_OPP := 0x22cc                     # MotionVM.F_OPP / F_ID: the opponent and its id (+0x2322: Inferno's copied fighter)
const F_ID := 0x2320
const F_COPIED := 0x2322


## The record into fighter `f`'s memory (the flow's copy for a bout: the HUD's trophy and the scripts' query 0x51e8 read it).
func write(m: EeMem, f: int) -> void:
	m.w16(f + AT + WINS, wins)
	m.w16(f + AT + 2, 0)
	m.w16(f + AT + 4, 0)
	m.w16(f + AT + STREAK, streak)
	for i in BEATEN:
		m.w8(f + AT + IDS + i, beaten[i] & 0xff)


## FUN_001e5a88 -> FUN_001e59c0 on fighter `f`'s memory: one more win and streak, its opponent's id (Inferno's copied one) first.
static func add_win_at(m: EeMem, f: int) -> void:
	m.w16(f + AT + WINS, m.s16(f + AT + WINS) + 1)
	m.w16(f + AT + STREAK, m.s16(f + AT + STREAK) + 1)
	for i in range(BEATEN - 1, 0, -1):
		m.w8(f + AT + IDS + i, m.u8(f + AT + IDS + i - 1))
	var o := m.u32(f + F_OPP)
	var id := m.u8(o + F_ID)
	m.w8(f + AT + IDS, m.u8(o + F_COPIED) if id == INFERNO else id)


## FUN_001e5920 on fighter `f`'s memory: the streak and the ids cleared, the wins and the words +2 / +4 unless `keep_wins`
## (FUN_001e5980 the versus loser's, FUN_001e59a0 an interrupted champion's).
static func clear_at(m: EeMem, f: int, keep_wins := false) -> void:
	for i in BEATEN:
		m.w8(f + AT + IDS + i, 0)
	m.w16(f + AT + STREAK, 0)
	if not keep_wins:
		m.w16(f + AT + WINS, 0)
		m.w16(f + AT + 4, 0)
		m.w16(f + AT + 2, 0)


## The streak +0x51ee of fighter `f` (the HUD's trophy count, FUN_001e5aa8).
static func streak_at(m: EeMem, f: int) -> int:
	return m.s16(f + AT + STREAK)
