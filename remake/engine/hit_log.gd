class_name HitLog
extends RefCounted
## The bout's hit log (docs/09-hit-resolution-and-stun.md 9.1): one entry per frame and fighter whose 2ND task applied a hit type
## (+0x3acc, written by FUN_001dacc0 and cleared by the next frame's contact pass) or whose life +0x3a0c changed since the frame
## before.  An entry holds FIELDS at the end of the tick, the same ones tools/hit_log.py reads from a capture (keep the two tables
## equal), so the port's log compares with the game's field by field.  `frame` is the fighter's task counter +0x4388 (the
## captures' `counter`).

## name, fighter offset, kind: "i" s32, "u" u32, "h" u16, "f" float
const FIELDS := [
	["type", 0x3acc, "i"],                  # the applied hit type (09 section 5)
	["contact", 0x3ac8, "i"],               # the contact pass's result
	["record", 0x3b50, "u"],                # the attacker's attack record (address)
	["hit_side", 0x3b4c, "i"],              # 0 front, 1 right, 2 left, 3 back
	["cls", 0x3a68, "i"],                   # the hit-strength class at the hit (09 section 4)
	["ratio", 0x3a70, "f"],                 # the damage ratio
	["pool0", 0x3a20, "f"],                 # the damage pools
	["pool1", 0x3a24, "f"],
	["pool2", 0x3a28, "f"],
	["life", 0x3a0c, "f"],
	["stun", 0x3a48, "f"],                  # the stun clock and its previous value (09 section 3)
	["stun_prev", 0x3a4c, "f"],
	["hits", 0x3a58, "i"],                  # the hits since the last neutral state
	["combo", 0x3a5c, "i"],                 # the juggle / combo counter
	["value9", 0x2586, "h"],                # the reaction state selector (09 section 5.2)
	["motion0", 0x0a, "h"],                 # the channels' motion ids
	["motion1", 0x412, "h"],
	["kb_x", 0x3ab0, "f"],                  # the knockback (09 section 6)
	["kb_y", 0x3ab4, "f"],
	["kb_z", 0x3ab8, "f"],
]
const F_COUNTER := 0x4388
const F_TYPE := 0x3acc                    # the FIELDS' "type" and "life": all an event needs
const F_LIFE := 0x3a0c
const TOL := 1e-4

var entries: Array = []                   # [{frame, side, FIELDS...}] in the order they happened
var _life := [NAN, NAN]                   # each side's life at the last record
var _frame := [-1, -1]                    # each side's counter at the last record


## FIELDS of a fighter object `b` (bytes, offset 0 = the fighter).
static func entry(b: PackedByteArray) -> Dictionary:
	var e := {}
	for fd in FIELDS:
		var o: int = fd[1]
		match fd[2]:
			"i":
				e[fd[0]] = b.decode_s32(o)
			"u":
				e[fd[0]] = b.decode_u32(o)
			"h":
				e[fd[0]] = b.decode_u16(o)
			_:
				e[fd[0]] = b.decode_float(o)
	return e


## An entry is an event: a hit type, or another life than `life_before` (NAN: the frame before is not known).
static func is_event(e: Dictionary, life_before: float) -> bool:
	return occurred(int(e.type), float(e.life), life_before)


## The event rule on the two fields it reads.
static func occurred(type: int, life: float, life_before: float) -> bool:
	return type != 0 or (not is_nan(life_before) and life != life_before)


## The names of the fields of `a` and `b` that differ (floats beyond TOL; a NAN differs from every number).
static func diff(a: Dictionary, b: Dictionary) -> PackedStringArray:
	var out := PackedStringArray()
	for fd in FIELDS:
		var n: String = fd[0]
		if fd[2] == "f":
			var x := float(a[n])
			var y := float(b[n])
			if not absf(x - y) <= TOL and not (is_nan(x) and is_nan(y)):
				out.append(n)
		elif a[n] != b[n]:
			out.append(n)
	return out


## One field list of `e` for a report.
static func show(e: Dictionary) -> String:
	var parts := PackedStringArray()
	for fd in FIELDS:
		var v: Variant = e[fd[0]]
		parts.append("%s %s" % [fd[0], ("%.4f" % v) if fd[2] == "f" else ("0x%x" % v)])
	return " ".join(parts)


## The end of side `side`'s tick: its fighter object `b`; keeps an entry when it is an event.  A counter that does not go up
## starts a round (as tools/hit_log.py splits them): the life before it is not known, so the round's reset is no event.
func record(side: int, b: PackedByteArray) -> void:
	if b.size() < F_COUNTER + 4:
		return
	var frame := b.decode_u32(F_COUNTER)
	var life := b.decode_float(F_LIFE)
	if occurred(b.decode_s32(F_TYPE), life, _life[side] if frame > _frame[side] else NAN):
		var e := entry(b)                                 # the 20 fields only for an event: this runs every tick
		e.frame = frame
		e.side = side
		entries.append(e)
	_life[side] = life
	_frame[side] = frame
