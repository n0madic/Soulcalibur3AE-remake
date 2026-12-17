extends SceneTree
## Tests of remake/engine/weapon_effects.gd (WeaponEffects: the weapon effect data WP10 and FUN_001e04a8, docs/09 4).
##
##   godot --headless --path remake --script res://tests/test_weapon_effects.gd
##
## A synthetic table: the records' fields and padding (FUN_001ff048), the step over the records before the weapon index, the
## flags of the bits 0x11 / 0x12, the effect modes against the others (a reset alone), a fighter without records.  A bout's
## spawn applies the table in mode 9 (FighterMotion.spawn after the loadout).  With the viewer's hud.glb (make import) the real
## data: Amy's weapon 1 gives the defence ratio 1 / 1.428 and field 9 0.05, Mitsurugi's weapons 0, 1 and 7 nothing.

var failures := 0


func _initialize() -> void:
	_decode_checks()
	_mode_checks()
	_real_checks()                                       # before the spawn's, which sets the table for its bouts
	_spawn_checks()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


## A table with fighter 2's 8 records: weapon 0 empty, weapon 1 the fields 0 and 3 (1200, 100; two s16 = 4 bytes, no pad), weapon
## 2 the field 1 alone (1428: padded) with the flag bit 0x11, weapon 3 field 0x10 (5) and field 9 (50), the rest empty.
static func _table() -> PackedByteArray:
	var t := PackedByteArray()
	t.resize(WeaponEffects.OFFSETS + 2 * WeaponEffects.IDS)
	t.encode_u32(0, 0x30315057)                          # "WP10"
	var recs := [[0, []], [0x9, [1200, 100]], [0x20002, [1428]], [0x10200, [50, 5]]]
	t.encode_u16(WeaponEffects.OFFSETS + 2 * 2, t.size())
	for k in WeaponEffects.WEAPONS:
		var r: Array = recs[k] if k < recs.size() else [0, []]
		var at := t.size()
		t.resize(at + 4)
		t.encode_u32(at, r[0])
		for v in r[1]:
			at = t.size()
			t.resize(at + 2)
			t.encode_s16(at, v)
		if t.size() & 3:
			t.resize(t.size() + 2)
	return t


func _vm(mode: int) -> MotionVM:
	var m := EeMem.new()
	m.alloc(MotionVM.P1, MotionVM.FIGHTER_SIZE)
	m.alloc(MotionVM.g(0x419c80), 0x424a90 - 0x419c80)
	var vm := MotionVM.new(m)
	m.w16(MotionVM.g(HitReact.G_MODE_ID), mode)
	return vm


func _field(vm: MotionVM, n: int) -> float:
	return vm.m.f32(MotionVM.P1 + WeaponEffects.BLOCK + Legend.BLOCK_FIELDS + 4 * n)


func _decode_checks() -> void:
	var t := _table()
	var vm := _vm(9)
	var at := t.decode_u16(WeaponEffects.OFFSETS + 4)
	var next := WeaponEffects.decode(vm, t, at, -1)
	check(next == at + 4, "an empty record is its mask (%d)" % (next - at))
	var n2 := WeaponEffects.decode(vm, t, next, -1)
	check(n2 == next + 8, "two fields: mask and two s16, no pad (%d)" % (n2 - next))
	var n3 := WeaponEffects.decode(vm, t, n2, -1)
	check(n3 == n2 + 8, "one field: mask, s16 and the pad (%d)" % (n3 - n2))
	check(WeaponEffects.decode(vm, t, t.size() - 2, -1) == -1, "a record past the table's end")


func _mode_checks() -> void:
	var t := _table()
	var f := MotionVM.P1
	var vm := _vm(9)
	var block := WeaponEffects.init_block(vm, f, 2, 1, t)
	check(block == f + WeaponEffects.BLOCK and vm.m.u32(f + Legend.ABILITY) == block, "the block and its pointer")
	check(_field(vm, 0) == StageAnim.chop(1200.0 * Legend.THOUSANDTH) and _field(vm, 3) == StageAnim.chop(100.0 * Legend.THOUSANDTH),
			"weapon 1: field 0 1.2 and field 3 0.1 (%f, %f)" % [_field(vm, 0), _field(vm, 3)])
	check(_field(vm, 1) == 1.0 and _field(vm, 4) == 1.0 and _field(vm, 5) == 1.0 and _field(vm, 7) == 0.0, "the other fields as the reset leaves them")
	WeaponEffects.init_block(vm, f, 2, 2, t)
	check(is_equal_approx(_field(vm, 1), 1.0 / 1.428) and _field(vm, 0) == 1.0 and vm.m.u32(block) & 0x100000 != 0,
			"weapon 2: field 1 the inverse, field 0 back at 1, bit 0x11's flag (%f, 0x%x)" % [_field(vm, 1), vm.m.u32(block)])
	WeaponEffects.init_block(vm, f, 2, 3, t)
	check(_field(vm, 0x10) == -5.0 and _field(vm, 9) == StageAnim.chop(50.0 * Legend.THOUSANDTH) and vm.m.u32(block) == 0,
			"weapon 3: field 0x10 minus the s16, field 9, the flags reset (%f, %f)" % [_field(vm, 0x10), _field(vm, 9)])
	WeaponEffects.init_block(vm, f, 2, -1, t)
	check(_field(vm, 0) == 1.0 and _field(vm, 3) == 0.0, "a weapon index below 0 is 0 (an empty record)")
	WeaponEffects.init_block(vm, f, 3, 1, t)
	check(_field(vm, 0) == 1.0 and _field(vm, 3) == 0.0, "a fighter without records: the reset")
	for mode in [1, 0xd, 0x1a, 0x1b]:
		var o := _vm(mode)
		WeaponEffects.init_block(o, f, 2, 1, t)
		check(_field(o, 0) == 1.0 and _field(o, 3) == 0.0, "mode 0x%x: the reset alone" % mode)
	for mode in WeaponEffects.MODES:
		var o := _vm(mode)
		WeaponEffects.init_block(o, f, 2, 1, t)
		check(_field(o, 3) != 0.0, "mode 0x%x applies the record" % mode)


## The bout's spawn (the weapon loader) applies it in the attract mode and resets it elsewhere.
func _spawn_checks() -> void:
	var keep := WeaponEffects.data()
	WeaponEffects.table = _table()
	for mode in [9, 1]:
		var b := Bout.new()
		b.set_mode(mode)
		b.add({"fighter_id": 2, "variant": 1, "weapon": 1}, Vector3.ZERO, 0.0)
		var v := b.m.f32(MotionVM.P1 + WeaponEffects.BLOCK + Legend.BLOCK_FIELDS + 4 * 3)
		check(v == (StageAnim.chop(100.0 * Legend.THOUSANDTH) if mode == 9 else 0.0), "mode %d: a spawned fighter's field 3 %f" % [mode, v])
		b.dispose()
	WeaponEffects.table = keep


func _real_checks() -> void:
	var t := WeaponEffects.data()
	if t.is_empty():
		print("real weapon effect checks skipped (no sc3_weapon_effects in %s: make assets, make import)" % WeaponEffects.PATH)
		return
	var vm := _vm(9)
	var f := MotionVM.P1
	WeaponEffects.init_block(vm, f, 0x30, 1, t)
	check(_field(vm, 1) == EeMem.f(1.0 / StageAnim.chop(1428.0 * Legend.THOUSANDTH)) and _field(vm, 9) == StageAnim.chop(50.0 * Legend.THOUSANDTH),
			"Amy's weapon 1: the defence ratio 1 / 1.428 and field 9 0.05 (%f, %f)" % [_field(vm, 1), _field(vm, 9)])
	for w in [0, 1, 7]:
		WeaponEffects.init_block(vm, f, 1, w, t)
		var all_reset := true
		for n in WeaponEffects.FIELDS:
			if _field(vm, n) != (1.0 if Legend.BLOCK_ONES.has(Legend.BLOCK_FIELDS + 4 * n) else 0.0):
				all_reset = false
		check(all_reset, "Mitsurugi's weapon %d: no effect" % w)
