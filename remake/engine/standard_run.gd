class_name StandardRun
extends RefCounted
## The Standard mode's run (mode 1, docs/04-content-tables.md 2.2.3, docs/03 2.4.1): nine battles against the opponents of a course,
## Inferno and a final opponent that the run's time and score pick, a continue that fights the lost battle again.  The game keeps
## this state in globals and in the human's fighter block (the course DAT_0041a1ee, the final opponent DAT_0041a1ef, the Legend boss
## flag DAT_0041a1f0, the battle DAT_0041a0dc, the caches 0x54097f / 0x540988, the continue count +0x39bc, the run clock +0x517c and
## the statistics block +0x46c8 with the score +0x4e84); here it lives in the game flow (GameFlow.run), which outlives the bouts,
## and each bout takes the clock and the block in (Bout.set_run) and gives them back (Bout.run_state).  `rand` draws are
## FUN_00155298's floats (GameRng.mrg_float).

const BATTLES := 9                         # DAT_0041a0e0 in mode 1
const COURSE_COUNT := 15                   # FUN_002fd9b8: floor(rand x 15), at most 14
const INFERNO := 0x13                      # battle 8
const OLCADAN := 0x25                      # a course entry equal to the human's fighter (the random-fighter id, docs/04 2.2.1)
const ABYSS := 0x26
const NIGHT_TERROR := 0x27
const CHAOS := 0x19                        # FUN_002fde10: the stage against a Legend character
const FAST_SECONDS := 240                  # battle 9: T < FIGHT COUNT x 240 s meets Abyss or Night Terror
const ABYSS_SCORE := 320.0                 # ... Abyss when the score is below FIGHT COUNT x 320
const COSTUMES := 6                        # FUN_002fda58: floor(rand x 6), ^ 1 when it equals the human's
const TICKS := 60                          # DAT_00398f5f: frames a second (the clock's +0x517c)
## The 15 courses, battles 1 .. 7 (B03 0x482210, 105 bytes; FUN_002fdb18 reads 0x48220f[n + course x 7]).
const COURSES := [
	[0x02, 0x05, 0x03, 0x1e, 0x01, 0x06, 0x14], [0x01, 0x02, 0x06, 0x08, 0x09, 0x03, 0x07],
	[0x0c, 0x03, 0x04, 0x09, 0x0e, 0x0b, 0x11], [0x0d, 0x01, 0x12, 0x02, 0x06, 0x14, 0x07],
	[0x17, 0x0c, 0x15, 0x14, 0x03, 0x0f, 0x11], [0x16, 0x05, 0x1a, 0x0b, 0x0d, 0x01, 0x12],
	[0x22, 0x04, 0x23, 0x1a, 0x12, 0x02, 0x24], [0x09, 0x15, 0x17, 0x04, 0x30, 0x0b, 0x24],
	[0x24, 0x0e, 0x1e, 0x16, 0x0f, 0x0c, 0x14], [0x15, 0x06, 0x05, 0x22, 0x08, 0x1a, 0x24],
	[0x08, 0x23, 0x16, 0x0e, 0x0d, 0x09, 0x11], [0x30, 0x1a, 0x08, 0x23, 0x04, 0x0e, 0x07],
	[0x1e, 0x0f, 0x22, 0x15, 0x0c, 0x17, 0x07], [0x05, 0x16, 0x12, 0x30, 0x1e, 0x0f, 0x11],
	[0x23, 0x17, 0x30, 0x03, 0x0d, 0x22, 0x0b]]

# The result codes of sc3_round_end_decide for mode 1 (docs/03 2.4.1).
const WIN := 3                             # the next battle (FUN_001acce8)
const LOSS := 4                            # phase 8, the continue
const CLEARED := 5                         # the ending

# The clock struct (fighter +0x517c, sc3_clock_add): its words.
enum { C_PER, C_HOURS, C_MINUTES, C_SECONDS, C_TICKS, C_OVER, C_ELAPSED }
const CLOCK_WORDS := 7

var fight_count := RoundFlow.FIGHT_COUNT  # the operator's FIGHT COUNT <STANDARD> (DAT_00437910)
var human := 0                             # the human's fighter (+0x2368) and costume (+0x236a)
var human_k := 0
var course := 0                            # DAT_0041a1ee
var final_id := ABYSS                      # DAT_0041a1ef
var boss := false                          # DAT_0041a1f0 != 0: the final opponent is a Legend character
var battle := 1                            # DAT_0041a0dc, 1-based
var continues := 0                         # the human's +0x39bc
var adjust := 0                            # the computer brain's +0x1a10: its level lowered by it (Bout.set_cpu_run)
var opponents := PackedInt32Array()        # 0x54097f[n] (-1 = 0xff; bit 0x80 = a Legend boss)
var costumes := PackedInt32Array()         # 0x540988[n]
var clock := PackedInt32Array()            # the human's +0x517c .. +0x5194
var stats := PackedByteArray()             # the human's statistics block after its last bout (BattleStats.read_block)
var score := 0.0                           # its +0x4e84 at the last battle's end
var laps := PackedInt32Array()             # DAT_0041a6a0 + 4 n: the clock at battle n's match end (minutes, seconds, hundredths)
var legend_table: LegendTable              # FUN_002ff7a0 / FUN_002ff970: the Legend table's rank 1
var rand := Callable()                     # () -> float in [0, 1)


func _init(r: Callable = Callable(), table: LegendTable = null) -> void:
	rand = r
	legend_table = table
	opponents.resize(BATTLES + 1)
	costumes.resize(BATTLES + 1)
	laps.resize(3 * (BATTLES + 1))
	opponents.fill(-1)
	costumes.fill(-1)
	clock = new_clock()


## A clock struct at zero (sc3_set_game_mode clears +0x5180 .. +0x51ac; the system init sets +0x517c = 60).
static func new_clock() -> PackedInt32Array:
	var c := PackedInt32Array()
	c.resize(CLOCK_WORDS)
	c[C_PER] = TICKS
	return c


## FUN_002fd9b8 (the select's confirm FUN_00264ac8): on the first credit (no continue counted) the caches are cleared, the final
## opponent is Abyss and the course is drawn; a continue keeps them.  `id` / `k` are the human's pick.
func begin(id: int, k: int) -> void:
	human = id
	human_k = k
	if continues != 0:
		return
	opponents.fill(-1)
	costumes.fill(-1)
	final_id = ABYSS
	course = mini(int(_rand() * COURSE_COUNT), COURSE_COUNT - 1)


## FUN_002fdb18: battle n's opponent, cached: the course's entry (Olcadan for the human's own fighter) for n = 1 .. 7, Inferno for
## n = 8, and for n = 9 by the run's time and score (Night Terror, Abyss, or the Legend table's rank 1).
func opponent() -> int:
	var v := opponents[battle]
	if v < 0:
		v = INFERNO
		if battle == BATTLES:
			if fast():
				v = NIGHT_TERROR if score >= float(fight_count) * ABYSS_SCORE else ABYSS
			else:
				boss = true
				v = _legend_id()
			final_id = v
		elif battle < BATTLES - 1:
			var e: int = COURSES[course][battle - 1]
			v = OLCADAN if e == human else e
		opponents[battle] = v | (0x80 if boss else 0)
	if v & 0x80:
		boss = true
	return v & 0x7f


## FUN_002fda58: battle n's costume, cached: 0 for Inferno, the Legend character's for a Legend boss (else 0) in battle 9, else
## floor(rand x 6) flipped when it equals the human's.
func costume() -> int:
	var v := costumes[battle]
	if v < 0:
		v = 0
		if battle == BATTLES:
			if boss:
				v = _legend_k()
		elif battle != BATTLES - 1:
			v = int(_rand() * COSTUMES)
			if v == human_k:
				v ^= 1
		costumes[battle] = v
	return v


## FUN_002fde10: the opponent's home stage, Chaos against a Legend character.
func stage() -> int:
	return CHAOS if boss else Roster.home_stage(opponent())


## FUN_002fdb18's battle-9 time test: (minutes x 60 + seconds + hundredths) x 60 frames below FIGHT COUNT x 60 x 240 (99:59.99
## once the clock overflowed, written back into it as the game does).
func fast() -> bool:
	var cs := 99
	var f := 0.98999995
	if clock[C_OVER] == 0:
		cs = clock[C_TICKS] * 100 / clock[C_PER]
		f = EeMem.f(float(cs) / 100.0)
	else:
		clock[C_MINUTES] = 99
		clock[C_SECONDS] = 0x3b
	return int(EeMem.f((float(clock[C_MINUTES] * 60 + clock[C_SECONDS]) + f) * TICKS)) < TICKS * fight_count * FAST_SECONDS


## The bout of battle n is over: its clock and statistics (Bout.run_state) and whether the human won.  Returns the result code
## (3 a win and battle n + 1, 5 the last battle won, 4 a loss) as sc3_round_end_decide gives it in mode 1.
func finish(won: bool, state: Dictionary) -> int:
	if state.has("clock"):
		clock = state.clock
	_lap()
	if state.has("stats"):
		stats = state.stats
		score = BattleStats.score_of(stats)
	if not won:
		return LOSS
	if battle + 1 > BATTLES:
		return CLEARED
	battle += 1
	adjust = 0                             # FUN_001ad488, the match code 3: the computer brain's +0x1a10 cleared
	return WIN


## The continue (the join FUN_0019ea20 with the offer set in phase 8): one more counted, the same battle again (whose round 1
## clears its record, FUN_002fb6d0).
func continue_run() -> void:
	continues += 1
	adjust = mini(adjust + 1, AiBrain.ADJUST_MAX)   # FUN_00231378 on the computer's brain


## The run's time in hundredths (FUN_002b9b78 for the rankings: minutes, seconds and hundredths, 99 hundredths on overflow).
func time_cs() -> int:
	var cs := 99 if clock[C_OVER] != 0 else clock[C_TICKS] * 100 / clock[C_PER]
	return clock[C_MINUTES] * 6000 + clock[C_SECONDS] * 100 + cs


## FUN_001a3988 from phase 5's first frame (sc3_phase5_handler, mode 1, won or lost) and from the cleared run's decision: battle
## n's record DAT_0041a6a0 + 4 n takes the clock's minutes, seconds and hundredths (99 on overflow); a continue's attempt writes
## it again.  [C code]
func _lap() -> void:
	var b := clampi(battle, 0, BATTLES)
	laps[b * 3] = clock[C_MINUTES]
	laps[b * 3 + 1] = clock[C_SECONDS]
	laps[b * 3 + 2] = 99 if clock[C_OVER] != 0 else clock[C_TICKS] * 100 / maxi(clock[C_PER], 1)


## Battle n's record (RankStan's STAGE rows, its total from battle 9's): minutes, seconds, hundredths.
func lap(b: int) -> Vector3i:
	b = clampi(b, 0, BATTLES)
	return Vector3i(laps[b * 3], laps[b * 3 + 1], laps[b * 3 + 2])


## The record in hundredths (FUN_002bcd28: minutes x 6000 + seconds x 100 + hundredths).
func lap_cs(b: int) -> int:
	var l := lap(b)
	return l.x * 6000 + l.y * 100 + l.z


## The time as the credit overlay prints it (FUN_001ea228, format 0x4c4728 [B03] `%2d'%02d"%02d`).
func time_text() -> String:
	return clock_text(clock)


## FUN_001ea228 on a clock struct: minutes, seconds and the ticks in hundredths (ticks x 100 / the ticks a second), 99'59"99 once
## it overflowed (written into the struct in the game).  [C code]
static func clock_text(c: PackedInt32Array) -> String:
	if c.size() < CLOCK_WORDS:
		c = new_clock()
	if c[C_OVER] != 0:
		return "%2d'%02d\"%02d" % [99, 0x3b, 99]
	return "%2d'%02d\"%02d" % [c[C_MINUTES], c[C_SECONDS], c[C_TICKS] * 100 / maxi(c[C_PER], 1)]


func _rand() -> float:
	return float(rand.call()) if rand.is_valid() else 0.0


## FUN_002ff7a0 with DAT_0041a1f0 = 1: the Legend table's record of rank 1 (the default table's first without a table [L]).
func _legend_id() -> int:
	if legend_table and not legend_table.records.is_empty():
		return legend_table.records[0].id
	return GameFlow.ROTATION[0]


func _legend_k() -> int:
	if legend_table and not legend_table.records.is_empty():
		return legend_table.records[0].k
	return 0
