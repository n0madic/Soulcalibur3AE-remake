class_name VoiceSeq
extends RefCounted
## The voice sequences of a side: a port of FUN_00278588 (command 2015) and the `voiceseq` task's update FUN_00277fa8 (A10;
## state 0x130 bytes a side at 0x53c698: 24 slots of {s16 countdown, s16 voice id, s16 variant, fighter}, the vtb pointers
## +0x120 / +0x124 / +0x128, on +0x12c).  The fighter's vtb (CHAR chunk 8, tools/se_export.voice_package): groups
## {first, cursor, count} and sequences of up to 16 steps {delay (frames at DAT_00399570 = 1), voice id, variant}.
## request(group, variant): variant -1 takes the group's cursor (then cursor + 1 mod count), -2 a random one, else the given;
## the sequence first + variant puts its steps into the free slots; every frame each running slot counts down and at -1 its
## line plays (FUN_0027bc90(fighter, id, variant, 7): `due` hands them to the caller).  The random variant is MT19937's
## int % count (unsigned: A10 0x278658 / 0x278664 `divu`) [C].

const SLOTS := 24

var groups: Array = []                  # [[first, cursor, count]]
var seqs: Array = []                    # [[[delay, id, variant]]]
var slots: Array = []                   # [{count, id, variant}]
var rng: GameRng


func _init(group_list: Array, seq_list: Array, generator: GameRng = null) -> void:
	for g in group_list:
		groups.append([int(g[0]), 0, int(g[1])])
	seqs = seq_list
	rng = generator if generator else GameRng.seeded(0)
	for i in SLOTS:
		slots.append({count = -1, id = 0, variant = 0})


## FUN_00278588.
func request(group: int, variant: int, frames_per_tick := 1.0) -> void:
	if group < 0 or group >= groups.size():
		return
	var g: Array = groups[group]
	var n: int = g[2]
	if n == 0:
		return
	var v := variant
	if variant == -2:
		v = rng.mt_int() % n
	elif variant == -1:
		v = g[1]
		g[1] = (int(g[1]) + 1) % n
	var k: int = g[0] + v
	if k < 0 or k >= seqs.size():
		return
	for step in seqs[k]:
		for sl in slots:
			if sl.count == -1:
				sl.count = int(float(step[0]) / frames_per_tick)
				sl.id = int(step[1])
				sl.variant = int(step[2])
				break


## FUN_00278ae0, the side's sound stop's part on the sequences (FUN_0027cd98: the K.O. replay's end, RoundFlow.sounds_stop):
## with the side's vtb loaded (+0x12c, the port's object), all 24 slots to {countdown -1, voice id 0, variant 0, fighter 0}, so
## none of their lines comes due.  [C code]
func stop() -> void:
	for sl in slots:
		sl.count = -1
		sl.id = 0
		sl.variant = 0


## FUN_00277fa8: one frame; returns the lines due now as [[id, variant]].
func tick() -> Array:
	var due := []
	for sl in slots:
		if sl.count != -1:
			sl.count -= 1
			if sl.count == -1:
				due.append([sl.id, sl.variant])
	return due
