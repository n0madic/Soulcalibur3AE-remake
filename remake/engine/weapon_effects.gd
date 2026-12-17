class_name WeaponEffects
## The weapon effect data `WP10` (a2 slot 5 chunk 4, 武器効果データ "weapon effect data"; docs/09 4, formats/root-a2.md 4.2) and the
## fighter init that applies it, FUN_001e04a8 [B03 FUN_001e04a0]: the weapon loader FUN_001dffa8 calls it with the fighter's
## resource id (+0x2322, an Olcadan's pick) and weapon index (+0x235a) once its files are in, the round init
## sc3_fighter_init_round with id 1 and weapon 0 before.  It resets the ability block (fighter +0x26f0, Legend.reset_block) and
## in the game modes 8, 9, 0xb, 0xf, 0x12, 0x14 and 0x19 then decodes the record of (id, weapon) into it (FUN_001ff678 [A10
## FUN_001ffb60]), all behind DAT_0041a770 [A10 0x41ad70], which the boot's set-up (scene 2) sets to 1 for good.
## The table: "WP10" and a build stamp, then 85 u16 offsets at +0xe from the chunk's start indexed by the fighter id (0: none),
## each to 8 records, one per weapon index, a record being a u32 field mask and an s16 per set bit 0 .. 0x10, padded to 4 bytes
## (FUN_001ff048).  Of the arcade's modes only 9 (the attract bouts) is among the eight, and of the fighters the attract plays
## (GameFlow.ROTATION, the computer picks' weapon index k & 1, an Olcadan's pick 7) only Amy's weapon 1 has a record: field 1
## (the defence ratio, 1 / 1.428) and field 9 (+0x30, 0.05) [C data, 2026-11-23].

const MODES := [8, 9, 0xb, 0xf, 0x12, 0x14, 0x19]
const MAGIC := "WP10"
const OFFSETS := 0xe                      # u16 x 85 by fighter id
const IDS := 85
const WEAPONS := 8                        # records per fighter
const FIELDS := 0x11                      # the bits 0 .. 0x10 carry an s16 each
const FLAG_BITS := {0x11: 0x100000, 0x12: 0x80000}   # bits that set the block's flag word (no s16); 0x13 an event alone
const PATH := "res://assets/hud.glb"      # tools/convert.py 'hud': extras.sc3_weapon_effects (a2/0005 chunk 4)
const BLOCK := 0x26f0                     # fighter: the ability block (+0x26ec points to it)
const EVENTS := 4                         # block: the frame's ability event bits (docs/06 section 12)
const PENDING := 8                        # block: the events waiting for the feet task's hit test

static var table := PackedByteArray()     # the chunk as loaded (a test may set it); empty: every block is only reset
static var _loaded := false


## The table from hud.glb, once (empty without the file or the key).
static func data() -> PackedByteArray:
	if not _loaded:
		_loaded = true
		if table.is_empty() and ResourceLoader.exists(PATH):
			var sc := (load(PATH) as PackedScene).instantiate()
			for c in [sc] + sc.find_children("*", "", true, false):   # the node that carries the key (as BoutHud finds sc3_hud)
				var e = c.get_meta("extras") if c.has_meta("extras") else null
				if e is Dictionary and e.has("sc3_weapon_effects"):
					table = Marshalls.base64_to_raw(str(e.sc3_weapon_effects))
					break
			sc.free()
	return table


## FUN_001e04a0: fighter `f`'s ability block reset and, in the effect modes, the record of fighter id `id` and weapon index
## `w` (below 0: 0) of `t` decoded into it.  Returns the block.
static func init_block(vm: MotionVM, f: int, id: int, w: int, t := data()) -> int:
	var block := f + BLOCK
	vm.m.w32(f + Legend.ABILITY, block)
	Legend.reset_block(vm.m, block)
	if vm.gs16(HitReact.G_MODE_ID) not in MODES or t.size() < OFFSETS + 2 * IDS or t.slice(0, 4).get_string_from_ascii() != MAGIC:
		return block
	if id < 0 or id >= IDS:
		return block
	var at := t.decode_u16(OFFSETS + 2 * id)
	if at == 0:
		return block
	for _k in maxi(w, 0):                                # FUN_001ff678 steps over the records before w (into a scratch block)
		at = decode(vm, t, at, -1)
		if at < 0:
			return block
	decode(vm, t, at, block)
	return block


## FUN_001ffa60: event bit `bit` in fighter `f`'s block, this frame's or `pending` until the feet task's promotion.
static func event(m: EeMem, f: int, bit: int, pending := false) -> void:
	var at := f + BLOCK + (PENDING if pending else EVENTS)
	m.w32(at, m.u32(at) | 1 << bit)


## FUN_001ffac0 (third argument 0): a pending event `bit` of `f` becomes this frame's.
static func promote(m: EeMem, f: int, bit: int) -> void:
	var block := f + BLOCK
	m.w32(block + EVENTS, m.u32(block + EVENTS) | m.u32(block + PENDING) & 1 << bit)


## FUN_001ffab0: the scene's update drops both words at the head of every frame.
static func clear_events(m: EeMem, f: int) -> void:
	m.w32(f + BLOCK + PENDING, 0)
	m.w32(f + BLOCK + EVENTS, 0)


## FUN_001ff048: the record at `at` of `t` into the block at `block` (-1: read only): per set mask bit 0 .. 0x10 the next s16
## as that field (Legend.store_field), the bits 0x11 / 0x12 the block's flags; the next record's offset (-1 past the table).
## (Its event word, which FUN_001ff678 hands a local that nobody reads, is left out.)
static func decode(vm: MotionVM, t: PackedByteArray, at: int, block: int) -> int:
	if at + 4 > t.size():
		return -1
	var mask := t.decode_u32(at)
	at += 4
	var n := 0
	while mask != 0:
		if mask & 1:
			if n < FIELDS:
				if at + 2 > t.size():
					return -1
				if block >= 0:
					Legend.store_field(vm, n, t.decode_s16(at), block)
				at += 2
			elif FLAG_BITS.has(n) and block >= 0:
				vm.m.w32(block, vm.m.u32(block) | int(FLAG_BITS[n]))
		mask >>= 1
		n += 1
	return at if at & 3 == 0 else at + 2
