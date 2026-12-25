extends SceneTree
## Tests of remake/engine/wind.gd (the EE stage wind port, docs/formats/model.md 5.6).
##
##   godot --headless --path remake --script res://tests/test_wind.gd
##
## Always: unit tests.  With SC3_WIND_STAGE=<stage glb from tools/sc3_gltf.py> and SC3_WIND_CAPTURE=<swing_capture.py JSON>
## recorded on that stage: the emitter's smoothing is inverted on the captured wind (`T_n = (W_n - (1 - a) W_n-1) / a`) and
## every target must be a calm (zero) or lie inside the Para emitter's envelope (angles, shaped magnitude); the calm share and
## the median magnitude of a long simulated run must match the capture.  Reference: work/captures/swing_p2.json on stage 0358
## (the P1 captures carry wind from emitters the port does not drive, model.md 5.6).
## With SC3_WIND_ROOT_CAPTURE=<tools/wind_capture.py JSON>: every fighter's wind of frame n is rebuilt from the emitters of
## frame n-1 (Para, Ring x the ring-edge level of frame n-1, the port's gust and blast forces at the fighter position of frame n-1).
## With SC3_WIND_STAGE too: the captured Para emitter is the one StageWind builds from that stage's wind record (base angles,
## strength, calm, the oscillators' frequencies, jitters and amplitudes; the phases are random): the character select's
## background, `wind_select1.json` on select_bg_0038.glb, the Legend select's `wind_select2.json` on select_bg_0039.glb, the
## training stage select's on its RANDOM cell `wind_select3.json` on select_bg_0040.glb (docs/04 2.2.2 "The 3D background").

const ANGLE_TOL := 2e-3             # turns; the EE angles run through VU0 polynomials
const MAG_TOL := 0.02               # relative
const SIM_FRAMES := 20000
const ROOT_TOL := 1e-5              # m per frame
const ROOT_SHARE := 0.995           # the rest (10 of 2992): rebuilds, scene transitions, one torn sample (model.md 5.6)
const VTABLES := {"B03": {0x4b2b28: "Para", 0x4b2ab8: "Spot", 0x4b2a80: "Shok", 0x4b2af0: "Ring", 0x4b2a48: "LBom"},
	"A10": {0x4b3128: "Para", 0x4b30b8: "Spot", 0x4b3080: "Shok", 0x4b30f0: "Ring", 0x4b3048: "LBom"}}
const EMITTER_SIZE := 0x190

var failures := 0


func _init() -> void:
	_unit_tests()
	var stage := OS.get_environment("SC3_WIND_STAGE")
	var cap := OS.get_environment("SC3_WIND_CAPTURE")
	if stage != "" and cap != "":
		_capture_tests(stage, cap)
	else:
		print("capture tests skipped (set SC3_WIND_STAGE and SC3_WIND_CAPTURE)")
	var root_cap := OS.get_environment("SC3_WIND_ROOT_CAPTURE")
	if root_cap != "":
		_root_capture_tests(root_cap)
		if stage != "":
			_root_para_tests(stage, root_cap)
	else:
		print("root capture test skipped (set SC3_WIND_ROOT_CAPTURE)")
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


func near(a: Vector3, b: Vector3, tol: float) -> bool:
	return a.distance_to(b) <= tol


# --- unit tests -----------------------------------------------------------------------------------------------------------

func _unit_tests() -> void:
	# FUN_001f09e0 angles, with the |(x^2, 0, z^2)| elevation divisor
	check(StageWind.angles(Vector3(0, 0, 1)).is_equal_approx(Vector2.ZERO), "angles +z")
	check(StageWind.angles(Vector3(1, 0, 0)).is_equal_approx(Vector2(0, 0.25)), "angles +x")
	var a := StageWind.angles(Vector3(0, -0.5, sqrt(0.75)))
	check(absf(a.x - atan2(0.5, 0.75) / TAU) < 1e-6, "elevation quirk %f" % a.x)          # 33.7 deg, not 30
	# direction = FUN_00101638(el, az, 0) applied to +z
	check(near(StageWind.direction(0.0, 0.25), Vector3(1, 0, 0), 1e-6), "direction az")
	check(near(StageWind.direction(0.25, 0.0), Vector3(0, -1, 0), 1e-6), "direction el")
	var d := Vector3(-0.6, 0.0, 0.8)
	a = StageWind.angles(d)
	check(near(StageWind.direction(a.x, a.y), d, 1e-6), "horizontal direction round trip")
	# gust shaping: continuous at 2, smooth start
	check(StageWind.shape(0.0) == 0.0 and StageWind.shape(-1.0) == 0.0, "shape <= 0")
	check(absf(StageWind.shape(2.0) - 2.0) < 1e-6 and absf(StageWind.shape(1.99999) - 2.0) < 1e-4, "shape at 2")
	check(absf(StageWind.shape(1.0) - (1.0 - sqrt(0.5))) < 1e-6, "shape(1)")
	check(absf(StageWind.shape(10.0) - (pow(9.0, StageWind.GUST_POW) + 1.0)) < 1e-6, "shape(10)")

	# FUN_001ed010 set-up: strength 6, period 5 s
	var r := GameRng.seeded(0)
	var e := StageWind.make_para(6.0, 0.1, -0.2, 5.0, false, r)
	check(e.el0 == 0.1 and e.az0 == -0.2 and e.strength == 6.0 and e.calm == 0.66599995, "para base (+0xfc 0x3f2a7ef9)")
	var want_f := [1.0 / 60, 5.0 / 60, 1.0 / 30, 5.0 / 30, 1.0 / 300, 5.0 / 300]
	var want_j := [0.67, 0.67 * 1.4142135, 0.55, 0.55 * 1.4142153, 0.71, 1.0]
	var want_a := [0.13, 0.13, 0.13, 0.13, 0.78999996, 0.78999996]   # the strength's 0x3f4a3d70
	for k in 6:
		check(absf(e.freq[k] - want_f[k]) < 1e-9 and absf(e.jitter[k] - want_j[k]) < 1e-6 and absf(e.amp[k] - want_a[k]) < 1e-9,
			"para oscillator %d: %f %f %f" % [k, e.freq[k], e.jitter[k], e.amp[k]])
	check(StageWind.make_para(6.0, 0.0, 0.0, 0.0, true, r).calm == 1.0, "special mode never calms")
	# FUN_001f09e0 in the game modes 10 / 0x10 (dead in the arcade): the strength's excess over 6 / 3 counts a quarter, after
	# the special override; the other modes keep it
	check(StageWind.compressed(8.0, 10) == 6.5 and StageWind.compressed(5.0, 10) == 5.0, "mode 10: knee 6")
	check(StageWind.compressed(7.0, 0x10) == 4.0 and StageWind.compressed(3.0, 0x10) == 3.0, "mode 0x10: knee 3")
	check(StageWind.compressed(8.0, 1) == 8.0 and StageWind.compressed(8.0, -1) == 8.0, "other modes keep the strength")
	check(StageWind.new({"dir": [0, 0, 1], "strength": 8.0}, 0, false, 10).para.strength == 6.5, "the stage record compressed")
	check(StageWind.new({}, 0, true, 10).para.strength == 9.5, "the special override's 20 compressed too")
	check(StageWind.new({"dir": [0, 0, 1], "strength": 8.0}).para.strength == 8.0, "without a mode: the record's strength")
	var g := StageWind.make_ring(4.0, -0.2, 0.0, r)
	check(g.calm == 0.77699995 and absf(g.amp[0] - 0.17) < 1e-9 and absf(g.amp[2] - 0.35) < 1e-9 and g.jitter[4] == 0.77, "ring set-up")
	check(absf(g.freq[4] - 1.0 / 22.589998) < 1e-9, "ring period")

	# update: oscillators frozen (frequency 0); strength phase 0.75 = sin -1 -> negative -> calm (probability 1)
	e = _frozen(1.0, 0.75)
	e.out = Vector3(0, 0, 1)
	StageWind.update(e, r)
	check(e.mag == 0.0 and near(e.out, Vector3(0, 0, 1.0 - StageWind.SMOOTH), 1e-6), "calm decays the output %s" % e.out)
	# strength phase 0.25 = sin 1: s = 2/3 (0.79 + 0.395) + 1 = 1.79; target along the base angles
	e = _frozen(1.0, 0.25)
	StageWind.update(e, r)
	var m := StageWind.shape(6.0 * 1.79)
	check(absf(e.mag - m) < 1e-4, "magnitude %f vs %f" % [e.mag, m])
	check(near(e.out, StageWind.direction(0.1, -0.2) * (m * StageWind.PER_FRAME * StageWind.SMOOTH), 1e-6), "smoothed target")
	# elevation / azimuth oscillators: phase 0.25 -> base + 2/3 (a + a / 2)
	e = _frozen(1.0, 0.25)
	e.phase[0] = 0.25
	e.phase[1] = 0.25
	e.phase[3] = 0.75
	StageWind.update(e, r)
	check(absf(e.el - (0.1 + 0.13)) < 1e-6 and absf(e.az - (-0.2 - 0.13 * 0.5 * StageWind.AVG)) < 1e-6, "angles %f %f" % [e.el, e.az])

	# WindRoot: clamp to 12, scale, switch, ring by ring-edge level, no wind object
	var w := StageWind.new({"dir": [0, 0, 1], "strength": 3.0, "period": 4.0})
	w.para.out = Vector3(20, 0, 0)
	w.ring.out = Vector3(0, 1, 0)
	check(near(w.step(), Vector3(12, 0, 0), 1e-5), "clamp 12")
	w.para.out = Vector3(1, 0, 0)
	w.ring.out = Vector3(0, 1, 0)
	w.scale = 0.2
	check(near(w.step(StageWind.FAR_POINT, 2), Vector3(0.2, 0.1, 0), 1e-6), "scale and ring level")
	w.enabled = false
	check(w.step(StageWind.FAR_POINT, 3) == Vector3.ZERO, "disabled")
	check(StageWind.new({}).para == null and StageWind.new({}).step() == Vector3.ZERO, "stage without wind object")
	# the output stays inside the envelope over a long run
	w = StageWind.new({"dir": [0.3, -0.2, -0.9], "strength": 10.0, "period": 1.5}, 7)
	var env := w.para.envelope()
	var top := 0.0
	for i in 5000:
		top = maxf(top, w.step().length())
		check(absf(w.para.el - w.para.el0) <= env.el + 1e-6 and absf(w.para.az - w.para.az0) <= env.az + 1e-6, "angle envelope")
		if failures:
			break
	check(top <= env.mag.y * StageWind.PER_FRAME + 1e-6, "magnitude envelope %f" % top)
	_transient_tests()
	_root_tests()
	_generator_tests()


## Every wind draw comes from the game's generators (docs/formats/model.md 5.6): the set-up's TT800 angles, taus88 strength and
## MRG / taus88 / Park-Miller phases (FUN_001ed010 / FUN_001ee500), the update's TT800 phase steps and MRG calm test
## (FUN_001ed7e8), the rebuild's ring azimuth (FUN_001f03f8) and the blasts' MT19937 (FUN_001ef218 / FUN_001ef368).
func _generator_tests() -> void:
	var r := GameRng.seeded(9)
	var want := r.copy()
	var e := StageWind.make_para(-1.0, 2.0, 2.0, 0.0, false, r)
	var el0 := -(want.tt_float() * 0.049999997)
	var az0 := want.tt_float()
	var st := want.taus_float() * 0.015 + 1.0
	var ph := [want.mrg_float(), want.mrg_float(), want.taus_float(), want.taus_float(), want.pm_float(), want.pm_float()]
	var same := true
	for k in 6:
		same = same and e.phase[k] == ph[k]
	check(e.el0 == el0 and e.az0 == az0 and e.strength == st and same and want.same_state(r),
			"regression: the set-up draws TT800 angles, a taus88 strength, MRG / taus88 / Park-Miller phases")
	for k in 6:
		e.freq[k] = 0.0
	e.amp[4] = 0.0
	e.amp[5] = 0.0
	StageWind.update(e, r)
	for k in 6:
		want.tt_float()
	check(want.same_state(r), "an update steps each phase on TT800; no calm test while the strength sum is not negative")
	e.amp[4] = 1.0
	e.phase[4] = 0.75
	e.phase[5] = 0.75
	StageWind.update(e, r)
	for k in 6:
		want.tt_float()
	want.mrg_float()
	check(want.same_state(r), "a negative strength sum draws the calm test from the MRG")
	var w := StageWind.new({}, 5)
	var g := GameRng.seeded(5)
	var az := g.pm_float() * (g.taus_float() - 0.5) * 0.049999997
	check(w.ring.az0 == az, "the rebuild without a Para: the ring's azimuth Park-Miller x (taus88 - 1/2) x 0.05")
	g = w.rng.copy()
	var b := w.add_blast(Vector3.ZERO)
	check(b.u_az == g.mt_float() and b.u_el == g.mt_float() and g.same_state(w.rng), "a blast starts on two MT19937 draws, azimuth first")
	g = w.rng.copy()
	var gu := w.add_gust(-1.0, 40.0, 40.0, 10.0, 0.0, 0.0, Vector3.ZERO, false)
	var gel := -(g.tt_float() * 0.049999997)
	var gaz := g.tt_float()
	var gst := g.taus_float() * 0.015 + 9.0
	var gph := [g.mrg_float(), g.mrg_float(), g.taus_float(), g.pm_float(), g.pm_float()]
	same = true
	for k in 5:
		same = same and gu.phase[k] == gph[k]
	check(gu.el0 == gel and gu.az0 == gaz and gu.strength == gst and same and g.same_state(w.rng),
			"a gust's set-up: TT800 angles, a taus88 strength, MRG / taus88 / Park-Miller phases")


func _transient_tests() -> void:
	# WindShok set-up (FUN_001ee500 + presets): strength 6, moving along +z
	var w := StageWind.new({})
	var g := w.add_gust(6.0, 0.05, 0.1, 10.0, 0.0, 0.0, Vector3(1, 1, 1), false)
	check(absf(g.amp[0] - 0.042) < 1e-7 and absf(g.amp[2] - 0.026) < 1e-7 and absf(g.amp[3] - 0.29) < 1e-9, "gust amplitudes")
	check(absf(g.freq[2] - 1.0 / 30) < 1e-6 and absf(g.freq[4] - 5.0 / 22.589998) < 1e-7, "gust frequencies")
	check(absf(g.jitter[0] - 0.67) < 1e-6 and absf(g.jitter[2] - 0.55) < 1e-6 and absf(g.jitter[4] - 1.0) < 1e-9, "gust jitter")
	check(g.fc == 1.5 and g.f0 == 0.049999997 and g.f4 == 0.39999998 and g.reach == 1.0 and g.left == 10.0, "horizontal preset")
	check(near(g.vel, Vector3(0, 0, 6.0 * StageWind.GUST_SPEED), 1e-6), "gust velocity %s" % g.vel)
	check(w.gust_force(g, g.pos) == Vector3.ZERO, "no force before the first update")
	StageWind.update_gust(g, w.rng)
	check(near(g.pos, Vector3(1, 1, 1.12), 1e-5) and absf(g.reach - (1.0 + 0.12 * 0.9)) < 1e-5 and g.count == 1, "gust moves")
	check(g.mag > 0.0 and g.out != Vector3.ZERO, "young gusts never calm")
	# the cone is the wake (local -z); outside it, the near field (1 - d / fc)^0.765
	check(near(StageWind.gust_force(g, g.pos + Vector3(0, 0, -0.5)), g.out, 1e-7), "inside the cone")
	var f := StageWind.gust_force(g, g.pos + Vector3(0, 0, 0.5))
	check(near(f, g.out * pow(1.0 - 0.5 / 1.5, 0.765), 1e-6), "near field %s" % f)
	check(StageWind.gust_force(g, g.pos + Vector3(0, 0, 5)) == Vector3.ZERO, "far from the gust")
	# horizontal preset: |x| < 0.95, |y| < 0.6 of the normalised local offset
	check(near(StageWind.gust_force(g, g.pos + Vector3(0.49, 0, -0.5)), g.out, 1e-7), "wide cone")
	var d := Vector3(0, 0.49, -0.5).length()
	check(near(StageWind.gust_force(g, g.pos + Vector3(0, 0.49, -0.5)), g.out * pow(1.0 - d / 1.5, 0.765), 1e-6), "flat cone")
	for i in 20:
		w.step()
	check(w.gusts.is_empty(), "gust dies after its life")
	check(w.add_gust(6.0, 0.0, 0.0, 10.0, 0.4, 0.0, Vector3.ZERO, true).fc == 1.6999999, "vertical preset (+0xfc 0x3fd99999)")

	# WindLBom: defaults 8 / 30 / 10, muted when another young blast is near, radius grows by speed / 60 then x 0.94
	w = StageWind.new({})
	var b := w.add_blast(Vector3.ZERO)
	check(b.strength == 8.0 and b.life == 30.0 and absf(b.grow - 10.0 / 60.0) < 1e-9, "blast defaults")
	check(w.add_blast(Vector3(0.3, 0, 0)).left == 0.0 and w.add_blast(Vector3(2, 0, 0)).left == 30.0, "blast muting")
	StageWind.update_blast(b, w.rng)
	check(absf(b.radius - 10.0 / 60.0) < 1e-9 and absf(b.amp - 8.0 / 60.0) < 1e-9 and b.left == 29.0, "blast update")
	f = StageWind.blast_force(b, Vector3(0.1, 0, 0))
	var want := 8.0 / 60.0 * (b.dir.x + 1.0999999) * 0.5
	check(absf(f.x - want) < 1e-6 and f.y == 0.0, "blast pushes outwards %s" % f)
	var lift := 0.75 * 8.0 / 60.0 * (b.dir.y + 1.0999999) * 0.5
	f = StageWind.blast_force(b, Vector3(0, 0.1, 0))
	check(absf(f.y - lift) < 1e-6 and f.x == 0.0 and f.z == 0.0, "less lift: y x 0.75 %s" % f)
	check(StageWind.blast_force(b, Vector3(1, 0, 0)) == Vector3.ZERO, "outside the radius")

	# EnbuWind: a weapon tip moving 12 m/s starts one horizontal gust; slow limbs start none
	w = StageWind.new({})
	var prev := {21: Transform3D.IDENTITY, 7: Transform3D.IDENTITY}
	var cur := {21: Transform3D(Basis(), Vector3(0.2, 0, 0)), 7: Transform3D(Basis(), Vector3(0.05, 0, 0))}
	w.enbu(prev, cur, StageWind.enbu_points(1))
	check(w.gusts.size() == 1, "enbu gust count %d" % w.gusts.size())
	if w.gusts.size() == 1:
		g = w.gusts[0]
		check(absf(g.strength - 12.0 * 0.5 * 0.75) < 1e-4 and g.life == 5.0 and g.fc == 1.5, "enbu gust strength / preset")
		check(near(g.pos, Vector3(1.2, 0, 0), 1e-6) and absf(g.az0) < 1e-9, "enbu gust at the tip, azimuth atan2(z, x)")
	check(StageWind.enbu_points(0xc)[1][1] == Vector3(-1, 0, 0) and StageWind.enbu_points(5)[1][0] == 22, "enbu styles")

	# attacks (FUN_001e8190): strength (max + 100) / 15, life 6 per unit, direction table + facing
	w = StageWind.new({})
	g = w.attack_gust([20, 50, 10], 4, 0.25, Vector3(0, 1, 0), true)
	check(absf(g.strength - 150.0 * 0.06666666) < 1e-5 and absf(g.life - g.strength * 6.0) < 1e-4, "attack strength / life")
	check(absf(g.el0 - 0.0555555522441864) < 1e-9 and absf(g.az0 - 0.25) < 1e-9 and g.fc == 1.6999999, "attack direction")
	# regression: the move azimuth was taken from the base azimuth; the captured gusts move along the facing only
	g = w.attack_gust([20, 50, 10], 1, 0.25, Vector3.ZERO, false)
	check(absf(g.az0 - (0.25 - 0.1111111044883728)) < 1e-9 and near(g.vel.normalized(), Vector3(1, 0, 0), 1e-6), "attack gust moves along the facing")
	check(absf(w.attack_gust([999, 0, 0], 0, 0.0, Vector3.ZERO, false).strength - 20.0) < 1e-4, "attack strength cap")
	w.enabled = false
	check(w.attack_gust([0, 0, 0], 0, 0.0, Vector3.ZERO, false) == null, "no attack gusts while the wind is off")
	# attack records (motions glb extras.sc3_attacks): origin slot by hit-zone mask, class, preset
	check(StageWind.attack_slot(0x100c30) == 0x17 and StageWind.attack_slot(0x400000) == 0x18, "weapon slots")
	check(StageWind.attack_slot(0x2000000) == 1 and StageWind.attack_slot(0x20000) == 0x11 and StageWind.attack_slot(0x80) == 0x15, "root / foot slots")
	check(StageWind.attack_slot(0x10) == 9 and StageWind.attack_slot(0x8) == 0xd, "hand slots")
	var rec := {"mask": 0x100c30, "level": 9, "kind": 2, "yaw0": 60, "pitch0": 0, "speeds": [90, 40, 100]}
	check(StageWind.attack_class(rec) == 1, "weapon attack, low level: class 1")
	check(StageWind.attack_class(rec.merged({"level": 0x4012}, true)) == 2, "level word & 0xbfff >= 0x10: class 2")
	check(StageWind.attack_class(rec.merged({"level": -1}, true)) == 1, "no level word: class 1")
	check(StageWind.attack_class(rec.merged({"mask": 0x80}, true)) == 3, "no weapon zone: class 3")
	check(StageWind.attack_class(rec.merged({"kind": 0x10, "yaw0": 0, "pitch0": -19}, true)) == 4, "kind 0x10 straight: class 4")
	w = StageWind.new({})
	g = w.attack_gust_record(rec, 0.0, {0x17: Vector3(1, 2, 3)})
	check(g != null and absf(g.strength - 200.0 * 0.06666666) < 1e-4 and g.pos == Vector3(1, 2, 3) and g.fc == 1.5, "record gust")
	check(w.attack_gust_record(rec, 0.0, {9: Vector3.ZERO}) == null, "no origin for the slot: no gust")
	check(w.attack_gust_record(rec.merged({"level": 0x10}, true), 0.0, {0x17: Vector3.ZERO}).fc == 1.6999999, "class 2: vertical preset")
	# the root adds the gusts at the sample point
	w = StageWind.new({})
	g = w.add_gust(6.0, 0.0, 0.0, 30.0, 0.0, 0.0, Vector3.ZERO, false)
	w.step()
	var p := g.pos + Vector3(0, 0, -0.3)
	var want_w := StageWind.gust_force(g, p)
	check(near(w.step(p), want_w, 1e-7) and want_w != Vector3.ZERO, "root sums the gust")


## The arcade's one WindRoot (StageWind.new_root / rebuild, docs/formats/model.md 5.6 "WindRoot"): created without emitters at
## the scale 0 (sc3_wind_root_create), each stage's wind record kills every emitter and makes its Para and a Ring (FUN_001f05c0
## -> FUN_001f0148 + FUN_001f03f8), the scale and the switch stay.
func _root_tests() -> void:
	var r := StageWind.new_root(5)
	check(r.para == null and r.ring == null and r.scale == StageWind.SCALE_NEW and r.scale == 0.0, "a new root: no emitter, scale 0")
	check(r.step(Vector3(1, 1, 1), 3) == Vector3.ZERO, "a new root blows nothing")
	r.rebuild({"dir": [1, 0, 0], "strength": 4.0, "period": 6.0})
	check(r.para != null and r.para.strength == 4.0 and r.ring != null and r.ring.strength == StageWind.RING_STRENGTH,
			"a record: its Para and a Ring")
	check(r.scale == 0.0, "the record keeps the scale (only a battle's set-up writes it)")
	for i in 30:
		r.step()
	check(r.sample(StageWind.FAR_POINT) == Vector3.ZERO, "scale 0: no wind before a battle set the scale")
	r.scale = StageWind.SCALE_BATTLE
	check(r.sample(StageWind.FAR_POINT) == r.para.out, "scale 1: the Para's output at the default point")
	r.add_gust(6.0, 0.0, 0.0, 30.0, 0.0, 0.0, Vector3.ZERO, false)
	r.add_blast(Vector3.ZERO)
	var old_para := r.para
	r.enabled = false
	r.rebuild({"dir": [0, 0, 1], "strength": 7.0, "period": 0.0})
	check(r.gusts.is_empty() and r.blasts.is_empty(), "the next record kills the gusts and blasts (the root's children)")
	check(r.para != old_para and r.para.strength == 7.0 and r.para.out == Vector3.ZERO and r.ring.out == Vector3.ZERO,
			"the next record's Para, the new emitters' outputs at 0")
	check(r.scale == StageWind.SCALE_BATTLE and not r.enabled, "the scale and the switch stay")
	r.rebuild({})
	check(r.para == null and r.ring != null, "an empty record: the Ring alone")
	check(StageWind.new({"dir": [1, 0, 0], "strength": 4.0}, 3).para.az0 == StageWind.angles(Vector3(1, 0, 0)).y,
			"_init is the rebuild of a fresh root")


## A Para emitter (strength 6, base 0.1 / -0.2) whose oscillators do not move; calm probability `calm`.
func _frozen(calm: float, strength_phase: float) -> StageWind.Emitter:
	var e := StageWind.make_para(6.0, 0.1, -0.2, 5.0, false, GameRng.seeded(0))
	for k in 6:
		e.freq[k] = 0.0
		e.phase[k] = 0.0
	e.phase[4] = strength_phase
	e.phase[5] = strength_phase
	e.calm = calm
	return e


# --- capture tests --------------------------------------------------------------------------------------------------------

## extras.sc3_wind of the scene's root node, read from the glb's JSON chunk.
func _stage_wind(path: String) -> Dictionary:
	var b := FileAccess.get_file_as_bytes(path)
	var n := b.decode_u32(12)
	var j: Dictionary = JSON.parse_string(b.slice(20, 20 + n).get_string_from_utf8())
	var root: Dictionary = j.nodes[int(j.scenes[0].nodes[0])]
	return root.get("extras", {}).get("sc3_wind", {})


func _root_para_tests(stage_path: String, cap_path: String) -> void:
	var extras := _stage_wind(stage_path)
	check(not extras.is_empty(), "stage has a wind object")
	if extras.is_empty():
		return
	var want := StageWind.new(extras).para
	var cap: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(cap_path))
	var vt: Dictionary = VTABLES[cap.build]
	var checked := 0
	for fr in cap.frames:
		var em := Marshalls.base64_to_raw(fr.blocks.emitters)
		for o in range(0, em.size(), 4 + EMITTER_SIZE):
			var raw := em.slice(o + 4, o + 4 + EMITTER_SIZE)
			if vt.get(raw.decode_u32(0x4c), "") != "Para":
				continue
			var ok := absf(raw.decode_float(0xf0) - want.el0) < 1e-5 and absf(raw.decode_float(0xf4) - want.az0) < 1e-5 \
					and is_equal_approx(raw.decode_float(0xf8), want.strength) and absf(raw.decode_float(0xfc) - want.calm) < 1e-6
			for k in 6:
				var at := 0x90 + 16 * k
				ok = ok and absf(raw.decode_float(at + 4) - want.freq[k]) < 1e-6 * maxf(1.0, want.freq[k]) \
						and absf(raw.decode_float(at + 8) - want.jitter[k]) < 1e-5 and absf(raw.decode_float(at + 12) - want.amp[k]) < 1e-5
			check(ok, "frame %d: the Para emitter is the stage record's (el %f az %f strength %f)" % [int(fr.counter),
					raw.decode_float(0xf0), raw.decode_float(0xf4), raw.decode_float(0xf8)])
			checked += 1
	print("root para: %d frames' Para emitters against %s" % [checked, stage_path.get_file()])
	check(checked > 0, "the capture holds a Para emitter")


func _capture_tests(stage_path: String, cap_path: String) -> void:
	var extras := _stage_wind(stage_path)
	check(not extras.is_empty(), "stage has a wind object")
	if extras.is_empty():
		return
	var cap: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(cap_path))
	var prev := Vector3.INF
	var prev_counter := -2
	var targets: Array = []
	for fr in cap.frames:
		var raw := Marshalls.base64_to_raw(fr.blocks.wind)
		var wv := Vector3(raw.decode_float(0), raw.decode_float(4), raw.decode_float(8))
		if int(fr.counter) == prev_counter + 1:
			targets.append((wv - prev * (1.0 - StageWind.SMOOTH)) / StageWind.SMOOTH)
		prev = wv
		prev_counter = int(fr.counter)
	var e := StageWind.new(extras).para
	var env := e.envelope()
	var calms := 0
	var outside := 0
	var mags: Array = []
	for t: Vector3 in targets:
		if t.length() < 1e-6:
			calms += 1
			continue
		var el := StageWind._atan2_turns(-t.y, Vector2(t.x, t.z).length())
		var az := StageWind._atan2_turns(t.x, t.z)
		var daz := fposmod(az - e.az0 + 0.5, 1.0) - 0.5
		var mag := t.length() / StageWind.PER_FRAME
		mags.append(mag)
		if absf(el - e.el0) > env.el + ANGLE_TOL or absf(daz) > env.az + ANGLE_TOL \
				or mag < env.mag.x * (1.0 - MAG_TOL) or mag > env.mag.y * (1.0 + MAG_TOL):
			outside += 1
	print("capture: %d targets, %d calm, %d outside the envelope (el %.4f az %.4f mag %.2f..%.2f)" % [
		targets.size(), calms, outside, env.el, env.az, env.mag.x, env.mag.y])
	check(targets.size() > 100 and calms > 0, "capture has calms (exact zeros confirm the 0.765 smoothing)")
	check(outside == 0, "every captured target inside the Para envelope (%d outside)" % outside)
	# statistics of a long simulated run against the capture
	var w := StageWind.new(extras, 1)
	var sim_calms := 0
	var sim_mags: Array = []
	for i in SIM_FRAMES:
		w.step()
		if w.para.mag == 0.0:
			sim_calms += 1
		else:
			sim_mags.append(w.para.mag)
	var cap_share := float(calms) / targets.size()
	var sim_share := float(sim_calms) / SIM_FRAMES
	mags.sort()
	sim_mags.sort()
	var cap_med: float = mags[mags.size() / 2]
	var sim_med: float = sim_mags[sim_mags.size() / 2]
	print("calm share capture %.3f sim %.3f; median magnitude capture %.2f sim %.2f" % [cap_share, sim_share, cap_med, sim_med])
	check(absf(cap_share - sim_share) < 0.08, "calm share")
	check(absf(cap_med - sim_med) < 0.2 * sim_med, "median magnitude")


# --- wind root capture -----------------------------------------------------------------------------------------------------

static func _v3at(b: PackedByteArray, o: int) -> Vector3:
	return Vector3(b.decode_float(o), b.decode_float(o + 4), b.decode_float(o + 8))


## The force of one captured emitter at p (FUN_001eda68 / FUN_001eda98 / FUN_001eee18 / FUN_001ef4b0 through the port).
static func emitter_force(kind: String, raw: PackedByteArray, p: Vector3, level: int) -> Vector3:
	var out := _v3at(raw, 0x70)
	match kind:
		"Para":
			return out
		"Ring":
			return out * (0.25 * level)
		"Shok":
			var g := StageWind.Gust.new()
			g.pos = _v3at(raw, 0x110)
			g.out = out
			g.axes = Basis(_v3at(raw, 0x140), _v3at(raw, 0x150), _v3at(raw, 0x160))
			g.framed = g.axes != Basis(Vector3.ZERO, Vector3.ZERO, Vector3.ZERO)
			g.f0 = raw.decode_float(0xf0)
			g.f4 = raw.decode_float(0xf4)
			g.reach = raw.decode_float(0xf8)
			g.fc = raw.decode_float(0xfc)
			return StageWind.gust_force(g, p)
		"LBom":
			var b := StageWind.Blast.new()
			b.pos = _v3at(raw, 0x90)
			b.dir = _v3at(raw, 0x130)
			b.radius = raw.decode_float(0x144)
			b.amp = raw.decode_float(0x154)
			return StageWind.blast_force(b, p)
	return Vector3.ZERO


func _root_capture_tests(path: String) -> void:
	var cap: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	var vt: Dictionary = VTABLES[cap.build]
	var prev: Dictionary = {}
	var pairs := 0
	var ok := 0
	var kinds := {}
	for fr in cap.frames:
		var b: Dictionary = {}
		for k in fr.blocks:
			b[k] = Marshalls.base64_to_raw(fr.blocks[k])
		var n := int(fr.counter)
		if not prev.is_empty() and int(prev.counter) == n - 1 and prev.b.has("root_obj"):
			var pb: Dictionary = prev.b
			var scale: float = (pb.root_obj as PackedByteArray).decode_float(0x54)
			var em: PackedByteArray = pb.emitters
			var music: PackedByteArray = pb.music          # ring-edge levels, updated after the root; 0 without a table (`music_on`)
			for p in 2:
				var side: int = (pb["side%d" % p] as PackedByteArray)[0]
				var level: int = music.decode_s32(4 * (side & 1)) if (pb.music_on as PackedByteArray)[0] != 0 else 0
				var pos := _v3at(pb["pos%d" % p], 0)
				var w := Vector3.ZERO
				for o in range(0, em.size(), 4 + EMITTER_SIZE):
					var raw := em.slice(o + 4, o + 4 + EMITTER_SIZE)
					var kind: String = vt.get(raw.decode_u32(0x4c), "?")
					kinds[kind] = true
					w += emitter_force(kind, raw, pos, level)
				w *= scale
				if w.length() > StageWind.CLAMP:
					w *= StageWind.CLAMP / w.length()
				pairs += 1
				if w.distance_to(_v3at(b["wind%d" % p], 0)) <= ROOT_TOL:
					ok += 1
		prev = {"counter": n, "b": b}
	print("root capture: %d of %d fighter-frames rebuilt within %s m (emitters %s)" % [ok, pairs, str(ROOT_TOL), kinds.keys()])
	check(pairs > 100 and float(ok) / pairs >= ROOT_SHARE, "wind root rebuilt from its emitters (%d of %d)" % [ok, pairs])
