extends SceneTree
## Tests of remake/engine/game_rng.gd (the game's random generators, A10 0x154008..0x155a00) against reference values of the
## published algorithms computed independently (newlib rand, MT19937 1998 with sgenrand, Park-Miller, TT800, taus88,
## L'Ecuyer's combined MRG), plus the boot seeding chain FUN_00155838.
##
##   godot --headless --path remake --script res://tests/test_game_rng.gd

var failures := 0


func _init() -> void:
	_references()
	_seeding()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


func _references() -> void:
	var r := GameRng.new()
	r.srand(1)
	check(r.rand() == 1481765933, "newlib rand after srand(1)")
	r.mt_seed(4357)
	var mt := []
	for i in 5:
		mt.append(r.mt_int())
	check(mt == [2867219139, 1585203162, 3113124129, 2953900839, 2463794868], "MT19937 sgenrand(4357): %s" % [mt])
	var x := 1
	for i in 10000:
		x = GameRng.pm_step(x)
	check(x == 1043618065, "Park-Miller 10000th value from 1 (%d)" % x)
	for i in GameRng.TT_N:
		r.tt[i] = GameRng._pow32(101, i + 1)
	r.tti = GameRng.TT_N
	var tt := [r.tt_int(), r.tt_int(), r.tt_int()]
	for i in 26:
		r.tt_int()
	check(tt == [435945479, 2181641480, 2090222665] and r.tt_int() == 1598438922, "TT800 seeded 101^(i+1): %s" % [tt])
	r.taus = PackedInt64Array([101 * 101, 101 * 101 * 101, GameRng._pow32(101, 4)])
	var ts := [r.taus_int(), r.taus_int(), r.taus_int()]
	check(ts == [2680643046, 2690293831, 3261084099], "taus88, 4 steps a draw: %s" % [ts])
	r.mrg = PackedInt64Array([12345, 23456, 34567, 45678, 56789, 67890])
	var mg := [r.mrg_int(), r.mrg_int(), r.mrg_int()]
	check(mg == [567054517, 2444576379, 1598865125], "combined MRG, 4 steps a draw: %s" % [mg])
	check(GameRng.is_prime(2) and GameRng.is_prime(3) and GameRng.is_prime(101) and not GameRng.is_prime(99)
			and not GameRng.is_prime(121) and not GameRng.is_prime(1000), "FUN_001554a8 trial division")
	check(GameRng.tdiv(-7, 2) == -3 and GameRng.tmod(-7, 2) == -1 and GameRng.w32(0x80000000) == -0x80000000, "C int32 helpers")


func _seeding() -> void:
	var a := GameRng.new()
	var b := GameRng.new()
	a.seed_all(0x5a3)
	b.seed_all(0x5a3)
	var v := int(round(sqrt(float(a.mrg[0]))))
	check(v >= 99 and v <= 1023 and GameRng.is_prime(v) and a.mrg[0] == v * v and a.mrg[1] == GameRng.w32(v * v * v),
			"MRG seeded with v^2, v^3 .. for a prime v in 99..1023 (%d)" % v)
	var same := true
	for i in 50:
		same = same and a.tt_float() == b.tt_float() and a.mrg_float() == b.mrg_float() and a.libc_float() == b.libc_float()
	check(same, "the chain is deterministic for a seed")
	var c := GameRng.new()
	c.seed_all(0x5a4)
	check(c.tt_int() != a.tt_int() or c.pm != a.pm, "another seed, another stream")
	for i in 200:
		var f := a.mt_float()
		check(f >= 0.0 and f < 1.0, "floats in [0, 1)")
