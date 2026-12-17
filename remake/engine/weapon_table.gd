class_name WeaponTable
extends RefCounted
## The weapon slots' parent table of the pose step (B03 FUN_001df440 = A10 FUN_001df448, formats/animation.md 2.2): every frame,
## before the pose evaluation, the step writes fighter +0x1d64 .. +0x1d6c (pose object +0xbe4), the matrix-array slot each
## weapon slot 23 + k (buki_1 .. buki_9) hangs on, by the style: the resource id +0x2322, Night Terror's (id 0x27) +0x2324; the
## styles 7 / 0x11 / 0x15 put buki_1 in the right hand while status flag 0x40 (+0x23b0) is set, else in the left.  The evaluator
## re-expresses each layer's weapon into that slot's frame and the world build puts the weapon on the slot's final matrix
## (FighterPose).  Slots: 1 the root, 2 + b body bone b (9 te_r, 0xd te_l, 0xe koshi), 23 + k weapon joint k (the chains).
## [C capture: the tables of motion_world3..6.json and nt_ring_vm2.json, 70 k fighter frames of 14 styles, equal this switch
## but on 9 frames read across a flag change.]

const F_TABLE := 0x1d64
const COUNT := 9
const NIGHT_TERROR := 0x27
const F_LAYER_ID := 0x2324               # the second resource id (B03 FUN_001d5fa8): the weapon layer's entry (FUN_001e0448,
                                          # FighterPose.use_layer) and Night Terror's style.  The setter writes the fighter's own
                                          # id into +0x2322 and here and remaps only this word, for 0x28 / 0x29 / 0x2a (-> 0x54 /
                                          # 0x46 / 0x17): Abyss and Night Terror hold their own ids in both (only the KH11 lookup
                                          # sc3_motion_slot maps them to their donors) [C code; C capture: nt_ring_vm2.json, all
                                          # four id words 0x27], Olcadan the pick's
const FLAG_HAND := 0x40                   # status flag 0x40: buki_1 in the right hand on the styles of HAND_STYLES
const ROOT := 1
const RIGHT := 9                          # te_r (body bone 7)
const LEFT := 0xd                         # te_l (body bone 11)
const HIP := 0xe                          # koshi (body bone 12)
const DEFAULT := [RIGHT, HIP]
const HAND_STYLES := [7, 0x11, 0x15]      # [buki_1 by flag 0x40, koshi]
## Style -> the table's first entries (the rest stay ROOT), the switch's cases.
const STYLES := {
	3: [RIGHT, HIP, 3, HIP],
	4: [RIGHT, 0x17],
	5: [RIGHT, LEFT], 6: [RIGHT, LEFT], 0x17: [RIGHT, LEFT], 0x2a: [RIGHT, LEFT], 0x4e: [RIGHT, LEFT], 0x4f: [RIGHT, LEFT],
	0xb: [RIGHT, 0x17, 0x18, 0x19, 0x1a, 0x1b, 0x1c, 0x1d, 0x1e], 0x4b: [RIGHT, 0x17, 0x18, 0x19, 0x1a, 0x1b, 0x1c, 0x1d, 0x1e],
	0xc: [RIGHT], 0x26: [RIGHT], 0x4a: [RIGHT],
	0xe: [LEFT, RIGHT], 0x16: [LEFT, RIGHT], 0x28: [LEFT, RIGHT], 0x54: [LEFT, RIGHT],
	0xf: [RIGHT, 3], 0x43: [RIGHT, 3],
	0x14: [LEFT, RIGHT, ROOT],
	0x1c: [8, 0xc],
	0x1e: [RIGHT, RIGHT, LEFT, LEFT],
	0x22: [LEFT, LEFT, 0x18],
	0x23: [2], 0x47: [2], 0x48: [2],
	0x27: [LEFT, 3, 0x18, 0x19, 3, 0x1b, 0x1c, ROOT, ROOT],
	0x29: [0x12, 0x16, 0x11, 0x15], 0x46: [0x12, 0x16, 0x11, 0x15],
	0x30: [LEFT],
	0x31: [RIGHT, LEFT], 0x42: [RIGHT, LEFT],
	0x51: [RIGHT, RIGHT, HIP, HIP],
}


## The table of `style` (flag 0x40 = `right` for HAND_STYLES).
static func parents(style: int, right: bool) -> PackedInt32Array:
	var t := PackedInt32Array()
	t.resize(COUNT)
	t.fill(ROOT)
	var head: Array = [RIGHT if right else LEFT, HIP] if style in HAND_STYLES else STYLES.get(style, DEFAULT)
	for k in head.size():
		t[k] = head[k]
	return t


## The table of fighter `f` by its style and flag 0x40 now.
static func of(m: EeMem, f: int) -> PackedInt32Array:
	var style := m.s16(f + F_LAYER_ID) if m.s16(f + MotionVM.F_ID) == NIGHT_TERROR else m.s16(f + MotionVM.F_RES_ID)
	return parents(style, m.u8(f + MotionVM.F_FLAGS + FLAG_HAND) != 0)


## The pose step's write for fighter `f`: its table into +0x1d64 .. +0x1d6c; returns it.
static func step(m: EeMem, f: int) -> PackedInt32Array:
	var t := of(m, f)
	for k in COUNT:
		m.w8(f + F_TABLE + k, t[k])
	return t
